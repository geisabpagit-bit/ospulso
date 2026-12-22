#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use JSON::PP;
use Encode qw(decode_utf8 is_utf8);
use Digest::SHA qw(sha256_hex);
use Fcntl qw(:flock);
use POSIX qw(strftime);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

use utils::db_manager qw(leer_tabla obtener_nuevo_id guardar_registro);
use utils::audit_manager qw(log_audit);
use utils::pacientes_repo qw(
    resolver_rutas_pacientes
    leer_pacientes_tenant
    obtener_siguiente_id_paciente
    guardar_paciente_tenant
    guardar_antecedentes_tenant
);
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sync_empleadosmun_utils.pl');

binmode STDOUT, ":utf8";

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');

my $q  = CGI->new;
my $sd = check_session($q);

sub json_reply {
    my ($data) = @_;
    print "Content-Type: application/json; charset=UTF-8\n\n";
    print JSON::PP->new->utf8(0)->encode($data);
    exit;
}

unless ($sd->{session_ok}) {
    json_reply({ ok => 0, msg => 'Sesión expirada. Recarga la página.' });
}

# --- GOBERNANZA RBAC ---
my $role       = $sd->{role} // '';
my $usuario    = $sd->{usuario} // 'Sistema';
my $id_empresa = $sd->{id_empresa} // '0';
my $id_suc     = $sd->{id_sucursal} // '0';

if ($role =~ /Administrador Global/i || $role =~ /^Paciente$/i || $role !~ /Administrador|Recepcion|Medico|Asistente|Soporte/i) {
    json_reply({ ok => 0, msg => 'Acceso denegado: tu perfil no tiene permisos para importar expedientes clínicos.' });
}

# --- VERIFICAR CAPACIDAD SAAS (PACIENTES_ESTADO) Y CLUES ---
my $dat_dir        = File::Spec->catfile($FindBin::Bin, '..', 'dat');
my $negocios_file  = File::Spec->catfile($dat_dir, 'negocios.dat');
my $config_file    = File::Spec->catfile($dat_dir, 'negocios_config.dat');
my $rutas_pac      = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir);
my $pacientes_file = $rutas_pac->{pacientes};
my $ant_file       = $rutas_pac->{antecedentes};
my $contador_file  = $rutas_pac->{contador};
my $usuarios_file  = File::Spec->catfile($dat_dir, 'usuarios.dat');

my $org_clues = $q->param('clues') // '';
$org_clues =~ s/^\s+|\s+$//g;

if (!$org_clues && -e $negocios_file && open(my $fn, '<:raw', $negocios_file)) {
    while (my $ln = <$fn>) {
        chomp($ln);
        my @f = split(/\|/, $ln, -1);
        my $row_id = $f[0] // '';
        $row_id =~ s/\x00//g; $row_id =~ s/^\s+|\s+$//g;
        if ($row_id eq $id_empresa || ($id_empresa eq '0' && ($row_id eq '0' || $row_id eq ''))) {
            my $c_val = $f[18] // '';
            $c_val =~ s/\x00//g; $c_val =~ s/^\s+|\s+$//g;
            $org_clues = $c_val if $c_val;
            last;
        }
    }
    close($fn);
}

my $has_pacientes_estado   = 0;
my $found_pacientes_estado = 0;
my $portal_paciente_activo = 1;

if (-e $config_file && open(my $cf, '<:encoding(UTF-8)', $config_file)) {
    while (my $line = <$cf>) {
        $line =~ s/\r?\n$//;
        next if $line =~ /^#|^\s*$/;
        my ($biz_id, $key, $val) = split(/\|/, $line);
        next unless defined $biz_id && defined $key;
        $biz_id =~ s/^\s+|\s+$//g;
        $key    =~ s/^\s+|\s+$//g;
        $val    = defined($val) ? $val : '';
        $val    =~ s/^\s+|\s+$//g;
        if ($biz_id eq $id_empresa && $key eq 'PACIENTES_ESTADO') {
            $has_pacientes_estado   = ($val eq '1') ? 1 : 0;
            $found_pacientes_estado = 1;
        }
        if ($biz_id eq $id_empresa && $key eq 'PORTAL_PACIENTE') {
            $portal_paciente_activo = ($val eq '1') ? 1 : 0;
        }
    }
    close($cf);
}
if (!$found_pacientes_estado && ($id_empresa eq '0' || $id_empresa eq '') && length($org_clues)) {
    $has_pacientes_estado = 1;
}

unless ($has_pacientes_estado) {
    json_reply({ ok => 0, msg => 'La capacidad SaaS "Pacientes del Estado" no está habilitada para esta organización.' });
}

unless ($org_clues) {
    json_reply({ ok => 0, msg => 'La organización no cuenta con una CLUES configurada para consultar el padrón municipal.' });
}

# --- HELPERS DE NORMALIZACIÓN ---
sub asegurar_utf8 {
    my ($s) = @_;
    return '' unless defined $s;
    return is_utf8($s) ? $s : eval { decode_utf8($s) } // $s;
}

sub limpiar_nombre_paciente {
    my ($raw) = @_;
    my $s = asegurar_utf8($raw);
    $s =~ s/[^a-zA-ZáéíóúÁÉÍÓÚñÑüÜ\s]/ /g;
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    return uc($s);
}

sub norm_key_nombre {
    my ($raw) = @_;
    my $s = limpiar_nombre_paciente($raw);
    $s =~ tr/ÁÉÍÓÚÜÑáéíóúüñ/AEIOUUNAEIOUUN/;
    return uc($s);
}

sub limpiar_telefono {
    my ($raw) = @_;
    my $t = $raw // '';
    $t =~ s/[^0-9\+]//g;
    return '' if $t eq '' || $t =~ /^0+$/ || length($t) < 7;
    return $t;
}

sub es_paciente_de_mi_tenant {
    my ($tenant_pac) = @_;
    $tenant_pac //= '';
    my ($org_pac, $suc_pac) = split(/:/, $tenant_pac);
    if ($org_pac && $org_pac eq $id_empresa) {
        return 1;
    } elsif (!$org_pac) {
        return 1; # Compatibilidad legado
    }
    return 0;
}

# --- CARGAR MAPA DE DEPENDENCIAS ---
my $rutas    = catalogo_org_utils::obtener_rutas_por_clue($org_clues);
my $emp_file = $rutas->{empleadosmun};
my $dep_file = $rutas->{dependencia};

my %dep_map = ();
if ($dep_file && -e $dep_file && open(my $dfh, '<:encoding(UTF-8)', $dep_file)) {
    while (my $dline = <$dfh>) {
        chomp $dline;
        next if $dline =~ /^\s*$/;
        my @df = split /!/, $dline, -1;
        if (defined $df[0] && length($df[0])) {
            my $dn = $df[1] // '';
            $dn =~ s/^\s+|\s+$//g;
            $dep_map{$df[0]} = $dn;
        }
    }
    close $dfh;
}

# --- CARGAR ESTADO ACTUAL DEL PADRÓN Y CRUCE CON PACIENTES VIGENTES ---
sub cargar_estado_importacion {
    # 1. Leer pacientes VIGENTES del tenant desde bóveda multitenant (con fallback)
    my $pac_rows = leer_pacientes_tenant($id_empresa, dat_dir => $dat_dir);
    my %vivos_tenant_ids   = (); # id_paciente => { nombre => ..., norm => ... }
    my %existentes_by_norm = (); # norm_name   => id_paciente
    my $max_id             = 0;

    if (ref $pac_rows eq 'ARRAY') {
        foreach my $r (@$pac_rows) {
            next unless @$r >= 3;
            my $pid = $r->[0] // '';
            next if $pid eq '' || $pid =~ /ID_PACIENTE/i;
            $max_id = $pid if ($pid =~ /^\d+$/ && $pid > $max_id);
            my $tenant_pac = $r->[13] // '';
            if (es_paciente_de_mi_tenant($tenant_pac)) {
                my $nk = norm_key_nombre($r->[2] // '');
                $vivos_tenant_ids{$pid} = {
                    id     => $pid,
                    nombre => $r->[2] // '',
                    norm   => $nk,
                };
                $existentes_by_norm{$nk} = $pid if $nk ne '' && !exists $existentes_by_norm{$nk};
            }
        }
    }

    # 2. Leer pacientes_antecedentes.dat SOLO para IDs vivos del tenant (ignora huérfanos)
    my %imported_source_keys = (); # "num|NORM_NAME" => id_paciente
    my %titular_id_por_emp   = (); # num_empleado    => id_paciente del titular si ya existe
    if (-e $ant_file && open(my $afh, '<:encoding(UTF-8)', $ant_file)) {
        while (my $aline = <$afh>) {
            chomp $aline;
            next if $aline =~ /^\s*$/ || $aline =~ /^ID_PACIENTE/i;
            my @av = split /\|/, $aline, -1;
            next unless @av >= 3;
            my $pid = $av[0] // '';
            next unless exists $vivos_tenant_ids{$pid};
            my $json_raw = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : $av[2];
            my $obj = eval { JSON::PP->new->decode($json_raw) } || eval { JSON::PP->new->utf8(1)->decode($json_raw) };
            next unless ref $obj eq 'HASH';

            my $num_est = $obj->{num_empleado_estado} // '';
            $num_est =~ s/^\s+|\s+$//g;
            my $src_key = $obj->{emp_source_key} // '';
            if ($src_key ne '') {
                $src_key =~ s/\|/::/g;
                $imported_source_keys{$src_key} = $pid;
            }
            if ($num_est ne '') {
                my $nk = $vivos_tenant_ids{$pid}->{norm};
                $imported_source_keys{"${num_est}::${nk}"} = $pid if $nk ne '';
                if (($obj->{relacion_municipio} // '') =~ /^Empleado$/i) {
                    $titular_id_por_emp{$num_est} = $pid;
                }
            }
        }
        close $afh;
    }

    # 3. Leer padrón fuente vigente (excluyendo BAJA y cabeceras) y agrupar por rama
    my %ramas = (); # num_empleado => { ... }
    my @orden_ramas = ();

    if ($emp_file && -e $emp_file && open(my $efh, '<:encoding(UTF-8)', $emp_file)) {
        while (my $line = <$efh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @f = split /!/, $line, -1;
            my $num_emp = $f[0] // '';
            $num_emp =~ s/^\s+|\s+$//g;
            next if $num_emp eq '' || $num_emp =~ /^\$/ || $num_emp =~ /^0+$/;

            my $estatus = $f[7] // '';
            $estatus =~ s/^\s+|\s+$//g;
            next if $estatus =~ /baja/i; # Regla 2: Excluir BAJA dinámicamente

            my $nombre_raw = $f[1] // '';
            my $nombre_limpio = limpiar_nombre_paciente($nombre_raw);
            next if $nombre_limpio eq '';

            my $relacion = $f[2] // 'Empleado';
            $relacion =~ s/^\s+|\s+$//g;
            $relacion = 'Empleado' if $relacion eq '';

            my $id_dep  = $f[4] // '';
            $id_dep =~ s/^\s+|\s+$//g;
            my $nom_dep = $dep_map{$id_dep} || ($id_dep ne '' ? "Dependencia #$id_dep" : '');

            my $tel_clean = limpiar_telefono($f[5] // '');
            my $correo    = $f[6] // '';
            $correo =~ s/^\s+|\s+$//g;

            my $nk      = norm_key_nombre($nombre_limpio);
            my $src_key = "${num_emp}::${nk}";

            if (!exists $ramas{$num_emp}) {
                $ramas{$num_emp} = {
                    num_empleado     => $num_emp,
                    miembros         => [],
                    seen_norms       => {},
                    titular_nombre   => '',
                    dependencia      => '',
                    telefono_titular => '',
                };
                push @orden_ramas, $num_emp;
            }

            my $rama = $ramas{$num_emp};
            # Evitar duplicados internos dentro de la misma rama
            next if $rama->{seen_norms}->{$nk};
            $rama->{seen_norms}->{$nk} = 1;

            my $ya_importado = (exists $imported_source_keys{$src_key} || exists $existentes_by_norm{$nk}) ? 1 : 0;
            my $id_existente = $imported_source_keys{$src_key} // $existentes_by_norm{$nk} // '';

            my $miembro = {
                num_empleado   => $num_emp,
                nombre         => $nombre_limpio,
                nombre_raw     => $nombre_raw,
                norm           => $nk,
                source_key     => $src_key,
                relacion       => $relacion,
                es_titular     => ($relacion =~ /^Empleado$/i) ? 1 : 0,
                id_dependencia => $id_dep,
                dependencia    => $nom_dep,
                telefono       => $tel_clean,
                correo         => $correo,
                estatus        => $estatus || 'Activo',
                ya_importado   => $ya_importado,
                id_paciente    => $id_existente,
            };

            if ($miembro->{es_titular}) {
                $rama->{titular_nombre}   = $nombre_limpio if !$rama->{titular_nombre};
                $rama->{dependencia}      = $nom_dep       if !$rama->{dependencia} && $nom_dep ne '';
                $rama->{telefono_titular} = $tel_clean     if !$rama->{telefono_titular} && $tel_clean ne '';
            }
            push @{$rama->{miembros}}, $miembro;
        }
        close $efh;
    }

    # 4. Post-procesar ramas: ordenar (Titular primero), heredar teléfono y dependencia, y calcular KPIs
    my $empleados_totales    = 0;
    my $empleados_importados = 0;
    my $ramas_parciales      = 0;
    my $registros_totales    = 0;
    my $registros_importados = 0;

    foreach my $num_emp (@orden_ramas) {
        my $rama = $ramas{$num_emp};
        my @sorted = sort {
            ($b->{es_titular} <=> $a->{es_titular})
            || ($a->{nombre} cmp $b->{nombre})
        } @{$rama->{miembros}};
        $rama->{miembros} = \@sorted;

        # Fallbacks si no había fila Empleado o si el titular no tenía dependencia/teléfono
        if (!$rama->{titular_nombre} && @sorted) {
            $rama->{titular_nombre} = $sorted[0]->{nombre};
        }
        if (!$rama->{dependencia}) {
            for my $m (@sorted) {
                if ($m->{dependencia} ne '') {
                    $rama->{dependencia} = $m->{dependencia};
                    last;
                }
            }
        }
        # Regla 5: Heredar teléfono del titular si el miembro viene vacío o en ceros
        my $tel_tit = $rama->{telefono_titular} // '';
        my ($pend_cnt, $imp_cnt) = (0, 0);
        for my $m (@sorted) {
            $m->{telefono_efectivo} = ($m->{telefono} ne '') ? $m->{telefono} : $tel_tit;
            $m->{telefono_heredado} = ($m->{telefono} eq '' && $tel_tit ne '') ? 1 : 0;
            $m->{dependencia}       = $rama->{dependencia} if $m->{dependencia} eq '' && $rama->{dependencia} ne '';
            if ($m->{ya_importado}) {
                $imp_cnt++;
            } else {
                $pend_cnt++;
            }
        }

        $rama->{total_miembros}      = scalar(@sorted);
        $rama->{ya_importados_count} = $imp_cnt;
        $rama->{pendientes_count}    = $pend_cnt;
        $rama->{completamente_importada} = ($pend_cnt == 0 && scalar(@sorted) > 0) ? 1 : 0;
        $rama->{es_actualizacion}    = ($imp_cnt > 0 && $pend_cnt > 0) ? 1 : 0;

        $empleados_totales++;
        $registros_totales    += scalar(@sorted);
        $registros_importados += $imp_cnt;

        if ($rama->{completamente_importada}) {
            $empleados_importados++;
        } elsif ($rama->{es_actualizacion}) {
            $ramas_parciales++;
        }
    }

    my $pct_empleados = $empleados_totales > 0
        ? sprintf('%.2f', ($empleados_importados / $empleados_totales) * 100) + 0
        : 0;
    my $pct_registros = $registros_totales > 0
        ? sprintf('%.2f', ($registros_importados / $registros_totales) * 100) + 0
        : 0;

    return {
        ramas              => \%ramas,
        orden_ramas        => \@orden_ramas,
        existentes_by_norm => \%existentes_by_norm,
        titular_id_por_emp => \%titular_id_por_emp,
        max_id             => $max_id,
        avance             => {
            empleados_importados => $empleados_importados,
            empleados_totales    => $empleados_totales,
            empleados_pendientes => $empleados_totales - $empleados_importados,
            ramas_parciales      => $ramas_parciales,
            pct_empleados        => $pct_empleados,
            registros_importados => $registros_importados,
            registros_totales    => $registros_totales,
            registros_pendientes => $registros_totales - $registros_importados,
            pct_registros        => $pct_registros,
        },
    };
}

sub sanitizar_pipe {
    my ($s) = @_;
    $s //= '';
    $s =~ s/\|/ /g;
    $s =~ s/\r?\n/ /g;
    return $s;
}

sub guardar_antecedentes_append {
    my ($id_paciente, $tutor, $antecedentes_obj) = @_;
    my $json_str = eval { JSON::PP->new->encode($antecedentes_obj || {}) } || '{}';
    $json_str =~ s/\r?\n//g;
    my $tutor_clean = sanitizar_pipe($tutor // '');
    my $fecha_actual = strftime("%Y-%m-%d %H:%M:%S", localtime);

    if (!-e $ant_file || -z $ant_file) {
        if (open(my $fh_init, '>:encoding(UTF-8)', $ant_file)) {
            flock($fh_init, LOCK_EX);
            print $fh_init "ID_PACIENTE|TUTOR|ANTECEDENTES_JSON|FECHA_ACTUALIZACION\n";
            close($fh_init);
        }
    }
    guardar_registro($ant_file, "$id_paciente|$tutor_clean|$json_str|$fecha_actual");
}

# --- ENRUTADOR DE ACCIONES ---
my $accion = $q->param('accion') // 'resumen_avance';

# 1. RESUMEN DE AVANCE (2 KPIs al 100%)
if ($accion eq 'resumen_avance') {
    my $estado = cargar_estado_importacion();
    json_reply({
        ok     => 1,
        clues  => $org_clues,
        avance => $estado->{avance},
    });
}

# 2. BUSCAR RAMAS PENDIENTES (Solo ramas con >= 1 miembro pendiente - Opción B)
if ($accion eq 'buscar_ramas') {
    my $q_raw = asegurar_utf8($q->param('q') // '');
    $q_raw =~ s/^\s+|\s+$//g;
    my $mostrar_pendientes = $q->param('mostrar_pendientes') // '0';

    my $estado = cargar_estado_importacion();

    if ($mostrar_pendientes ne '1' && length($q_raw) < 2) {
        json_reply({
            ok     => 1,
            ramas  => [],
            avance => $estado->{avance},
            msg    => 'Ingresa al menos 2 caracteres o dígitos.',
        });
    }

    my $q_norm = norm_key_nombre($q_raw);
    my @matches = ();

    foreach my $num_emp (@{$estado->{orden_ramas}}) {
        my $rama = $estado->{ramas}->{$num_emp};
        # Bloqueo Opción B: nunca mostrar ramas 100% importadas
        next if $rama->{completamente_importada};

        my $score = 0;
        if ($mostrar_pendientes eq '1' && $q_raw eq '') {
            $score = 1;
        } else {
            if ($num_emp eq $q_raw) {
                $score = 100;
            } elsif ($num_emp =~ /^\Q$q_raw\E/i) {
                $score = 80;
            } elsif ($q_norm ne '') {
                for my $m (@{$rama->{miembros}}) {
                    if (index($m->{norm}, $q_norm) >= 0) {
                        $score = $m->{es_titular} ? 60 : 40;
                        last;
                    }
                }
            }
        }
        next unless $score > 0;

        my @miembros_out = map {
            {
                nombre            => $_->{nombre},
                relacion          => $_->{relacion},
                es_titular        => $_->{es_titular} ? JSON::PP::true : JSON::PP::false,
                dependencia       => $_->{dependencia},
                telefono          => $_->{telefono_efectivo},
                telefono_heredado => $_->{telefono_heredado} ? JSON::PP::true : JSON::PP::false,
                correo            => $_->{correo},
                estatus           => $_->{estatus},
                ya_importado      => $_->{ya_importado} ? JSON::PP::true : JSON::PP::false,
            }
        } @{$rama->{miembros}};

        push @matches, {
            score               => $score,
            num_sort            => ($num_emp =~ /^\d+$/) ? int($num_emp) : 99999999,
            num_empleado        => $num_emp,
            titular_nombre      => $rama->{titular_nombre},
            dependencia         => $rama->{dependencia},
            telefono_titular    => $rama->{telefono_titular},
            total_miembros      => $rama->{total_miembros},
            pendientes_count    => $rama->{pendientes_count},
            ya_importados_count => $rama->{ya_importados_count},
            es_actualizacion    => $rama->{es_actualizacion} ? JSON::PP::true : JSON::PP::false,
            miembros            => \@miembros_out,
        };
    }

    @matches = sort {
        ($b->{score} <=> $a->{score})
        || ($a->{num_sort} <=> $b->{num_sort})
    } @matches;

    my $total_coincidencias = scalar(@matches);
    my $max_show = 30;
    if (@matches > $max_show) {
        @matches = @matches[0 .. ($max_show - 1)];
    }

    # Limpiar llaves internas de ordenamiento
    for my $m (@matches) {
        delete $m->{score};
        delete $m->{num_sort};
    }

    json_reply({
        ok                  => 1,
        ramas               => \@matches,
        total_coincidencias => $total_coincidencias,
        avance              => $estado->{avance},
    });
}

# 3. IMPORTAR RAMA FAMILIAR COMPLETA EN UN SOLO CLIC
if ($accion eq 'importar_rama') {
    my $num_emp = $q->param('num_empleado') // '';
    $num_emp =~ s/^\s+|\s+$//g;

    if ($num_emp eq '' || $num_emp =~ /^0+$/) {
        json_reply({ ok => 0, msg => 'Número de empleado inválido.' });
    }

    my $estado = cargar_estado_importacion();
    my $rama   = $estado->{ramas}->{$num_emp};

    unless ($rama) {
        json_reply({
            ok     => 0,
            msg    => "No se localizó una rama activa para el número de empleado #$num_emp en el padrón vigente.",
            avance => $estado->{avance},
        });
    }

    if ($rama->{completamente_importada}) {
        json_reply({
            ok               => 0,
            already_imported => 1,
            msg              => "La rama familiar #$num_emp ya se encuentra completamente importada y no puede volver a importarse.",
            avance           => $estado->{avance},
        });
    }

    # Asegurar cabecera de pacientes.dat si por alguna razón no existiera
    if (!-e $pacientes_file || -z $pacientes_file) {
        if (open(my $fh_p, '>:encoding(UTF-8)', $pacientes_file)) {
            flock($fh_p, LOCK_EX);
            print $fh_p "ID_PACIENTE|ID_MEDICO|NOMBRE|RFC|CURP|CORREO|FECHA_NAC|SEXO|OCUPACION|ESTADO_CIVIL|NACIONALIDAD|TIPO_SANGRE|TELEFONO|TENANT\n";
            close($fh_p);
        }
    }

    # Cargar correos existentes en usuarios.dat si PORTAL_PACIENTE está activo
    my %correos_usuarios = ();
    if ($portal_paciente_activo) {
        my $usrs = leer_tabla($usuarios_file, '!');
        if (ref $usrs eq 'ARRAY') {
            for my $u (@$usrs) {
                my $c = lc($u->[2] // '');
                $c =~ s/^\s+|\s+$//g;
                $correos_usuarios{$c} = 1 if $c ne '';
            }
        }
    }

    my $extra_tenant      = "${id_empresa}:${id_suc}";
    my $max_id            = $estado->{max_id};
    my $id_titular_creado = $estado->{titular_id_por_emp}->{$num_emp} // '';
    my $titular_nombre    = $rama->{titular_nombre} // '';

    my @ids_creados       = ();
    my @miembros_creados  = ();
    my @miembros_omitidos = ();

    foreach my $m (@{$rama->{miembros}}) {
        if ($m->{ya_importado}) {
            push @miembros_omitidos, {
                nombre      => $m->{nombre},
                relacion    => $m->{relacion},
                id_paciente => $m->{id_paciente},
                motivo      => 'Ya existía en el directorio clínico',
            };
            $id_titular_creado = $m->{id_paciente} if $m->{es_titular} && $m->{id_paciente} ne '';
            next;
        }

        # Doble verificación en memoria por nombre normalizado dentro del mismo lote
        if (exists $estado->{existentes_by_norm}->{$m->{norm}}) {
            push @miembros_omitidos, {
                nombre      => $m->{nombre},
                relacion    => $m->{relacion},
                id_paciente => $estado->{existentes_by_norm}->{$m->{norm}},
                motivo      => 'Nombre ya registrado en el directorio',
            };
            next;
        }

        # Asignación atómica de ID único (contador global monotónico)
        my $id_paciente = obtener_siguiente_id_paciente($id_empresa, $dat_dir);
        $max_id = $id_paciente if $id_paciente > $max_id;

        $id_titular_creado = $id_paciente if $m->{es_titular} && $id_titular_creado eq '';

        my $dep_txt = sanitizar_pipe($m->{dependencia} // '');
        my $ocupacion = $m->{es_titular}
            ? ($dep_txt ne '' ? "Servidor Público Municipal - $dep_txt" : 'Servidor Público Municipal')
            : ($dep_txt ne '' ? "Beneficiario - $dep_txt" : 'Beneficiario Municipal');

        my $tel_efectivo = sanitizar_pipe($m->{telefono_efectivo} // '');
        my $correo_clean = sanitizar_pipe($m->{correo} // '');
        my $nombre_clean = sanitizar_pipe($m->{nombre});

        # Regla 4: Todos con ID_MEDICO = 0 (Abierto)
        my $nueva_linea = join('|',
            $id_paciente,
            '0',
            $nombre_clean,
            '',
            '',
            $correo_clean,
            '',
            '',
            sanitizar_pipe($ocupacion),
            '',
            'Mexicana',
            '',
            $tel_efectivo,
            $extra_tenant,
            'ACTIVO'
        );

        guardar_paciente_tenant($id_empresa, $nueva_linea, dat_dir => $dat_dir);

        my $antecedentes_base = {
            heredofamiliares => {
                hipertension => 'No', diabetes => 'No', cardiopatias => 'No',
                cancer => 'No', cancer_tipo => '', enfermedades => 'No',
                enfermedades_especificar => '', alergias => 'No', alergias_especificar => '',
            },
            personales_patologicos => {
                cronicas => 'No', cronicas_especificar => '', cirugias => 'No',
                cirugias_especificar => '', hospitalizaciones => 'No',
                hospitalizaciones_especificar => '', alergias => 'No',
                alergias_especificar => '', tratamientos => 'No', tratamientos_especificar => '',
            },
            personales_no_patologicos => {
                tabaquismo => 'No', tabaquismo_cantidad => '', alcohol => 'No',
                alcohol_frecuencia => '', drogas => 'No', drogas_tipo => '',
                actividad_fisica => 'No', actividad_fisica_tipo => '',
                alimentacion => 'Balanceada', alimentacion_otro => '',
            },
            domicilio => {
                cp => '', entidad => '', municipio => '', colonia => '',
                calle => '', num_ext => '', num_int => '',
            },
            dependencia          => $dep_txt,
            id_dependencia       => $m->{id_dependencia} // '',
            num_empleado_estado  => $num_emp,
            relacion_municipio   => $m->{relacion},
            municipio_estado     => '1',
            emp_source_key       => $m->{source_key},
            id_titular_paciente  => $id_titular_creado,
            origen_importacion   => 'rama_familiar_municipio',
        };

        my $tutor_val = (!$m->{es_titular} && $titular_nombre ne '') ? $titular_nombre : '';
        guardar_antecedentes_tenant($id_empresa, $id_paciente, $tutor_val, $antecedentes_base, dat_dir => $dat_dir, append_only => 1);

        # Portal Paciente (solo si tiene correo válido y aún no existe cuenta)
        if ($portal_paciente_activo && $correo_clean =~ /\@/) {
            my $c_lc = lc($correo_clean);
            if (!$correos_usuarios{$c_lc}) {
                my $clave_hash = sha256_hex('Ospulso2026!');
                my $user_line  = join('!', $id_paciente, $nombre_clean, $c_lc, $clave_hash, '1', 'Paciente', '0:0', '0', '0', '0', '', '');
                guardar_registro($usuarios_file, $user_line);
                $correos_usuarios{$c_lc} = 1;
            }
        }

        $estado->{existentes_by_norm}->{$m->{norm}} = $id_paciente;
        push @ids_creados, $id_paciente;
        push @miembros_creados, {
            id_paciente => $id_paciente,
            nombre      => $nombre_clean,
            relacion    => $m->{relacion},
            telefono    => $tel_efectivo,
            dependencia => $dep_txt,
        };
    }

    my $n_creados  = scalar(@miembros_creados);
    my $n_omitidos = scalar(@miembros_omitidos);

    log_audit(
        'Pacientes',
        'ImportarRamaFamiliar',
        "Rama #$num_emp ($titular_nombre): $n_creados expediente(s) creado(s), $n_omitidos omitido(s). IDs: " . join(',', @ids_creados),
        $num_emp,
        $usuario
    );

    # Proyección SSOT al vuelo hacia empleadosmun_<CLUES>.dat si ya existe migración completa
    if ($n_creados > 0) {
        my $estado_check = cargar_estado_importacion();
        if (($estado_check->{avance}->{empleados_pendientes} // 1) == 0 && ($estado_check->{avance}->{registros_pendientes} // 1) == 0) {
            eval {
                utils::sync_empleadosmun_utils::sincronizar_empleadosmun_desde_pacientes(
                    id_empresa => $id_empresa,
                    clues      => $org_clues,
                    usuario    => $usuario,
                    dat_dir    => $dat_dir,
                    force_full => 1,
                );
            };
        }
    }

    # Recalcular avance real inmediatamente tras la importación
    my $estado_post = cargar_estado_importacion();

    my $msg = "Rama #$num_emp importada: $n_creados expediente(s) creado(s)";
    $msg .= " ($n_omitidos ya existía(n) y fue(ron) omitido(s))" if $n_omitidos > 0;
    $msg .= ".";

    json_reply({
        ok                => 1,
        num_empleado      => $num_emp,
        titular_nombre    => $titular_nombre,
        importados        => $n_creados,
        omitidos          => $n_omitidos,
        ids_creados       => \@ids_creados,
        miembros_creados  => \@miembros_creados,
        miembros_omitidos => \@miembros_omitidos,
        msg               => $msg,
        avance            => $estado_post->{avance},
    });
}

json_reply({ ok => 0, msg => "Acción no reconocida: $accion" });
1;
