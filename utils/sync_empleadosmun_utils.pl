#!/usr/bin/perl
package utils::sync_empleadosmun_utils;

use strict;
use warnings;
use utf8;
use JSON::PP;
use Encode qw(decode_utf8 is_utf8);
use Fcntl qw(:flock);
use File::Spec;
use File::Copy qw(move);
use FindBin;
use POSIX qw(strftime);
use Exporter 'import';
use utils::pacientes_repo qw(resolver_rutas_pacientes);

our @EXPORT_OK = qw(
    sincronizar_empleadosmun_desde_pacientes
);

sub _resolver_dat_dir {
    my ($override) = @_;
    return $override if defined $override && $override ne '' && -d $override;

    my ($vol, $dirs, $f) = File::Spec->splitpath(__FILE__);
    my $this_dir = File::Spec->catpath($vol, $dirs, '');
    my $d1 = File::Spec->catdir($this_dir, '..', 'dat');
    return $d1 if -d $d1;

    my $d2 = File::Spec->catdir($FindBin::Bin, '..', 'dat');
    return $d2 if -d $d2;

    return File::Spec->catdir($FindBin::Bin, 'dat');
}

sub _asegurar_utf8 {
    my ($s) = @_;
    return '' unless defined $s;
    return is_utf8($s) ? $s : eval { decode_utf8($s) } // $s;
}

sub _limpiar_bang {
    my ($s) = @_;
    $s = _asegurar_utf8($s);
    $s =~ s/!/ /g;
    $s =~ s/\r?\n/ /g;
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    return $s;
}

sub _norm_key {
    my ($s) = @_;
    $s = _asegurar_utf8($s);
    $s =~ s/[^a-zA-ZáéíóúÁÉÍÓÚñÑüÜ0-9\s]/ /g;
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    $s =~ tr/ÁÉÍÓÚÜÑáéíóúüñ/AEIOUUNAEIOUUN/;
    return uc($s);
}

sub _fmt_fecha_ddmmyyyy {
    my ($raw) = @_;
    $raw //= '';
    if ($raw =~ /^(\d{4})-(\d{2})-(\d{2})/) {
        return "$3/$2/$1";
    }
    if ($raw =~ /^(\d{2})\/(\d{2})\/(\d{4})/) {
        return "$1/$2/$3";
    }
    return strftime("%d/%m/%Y", localtime);
}

sub _resolver_clues_y_capacidad {
    my ($dat_dir, $id_empresa, $clues_in) = @_;
    $id_empresa //= '';
    $clues_in   //= '';
    $clues_in =~ s/[^A-Za-z0-9_-]//g;

    my $clues = $clues_in;
    if ($clues eq '') {
        my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');
        if (-e $neg_file && open(my $fn, '<:raw', $neg_file)) {
            while (my $ln = <$fn>) {
                chomp($ln);
                my @f = split(/\|/, $ln, -1);
                my $row_id = $f[0] // '';
                $row_id =~ s/\x00//g; $row_id =~ s/^\s+|\s+$//g;
                if ($row_id eq $id_empresa || ($id_empresa eq '0' && ($row_id eq '0' || $row_id eq ''))) {
                    my $c_val = $f[18] // '';
                    $c_val =~ s/\x00//g; $c_val =~ s/^\s+|\s+$//g;
                    $clues = $c_val if $c_val;
                    last;
                }
            }
            close($fn);
        }
        $clues =~ s/[^A-Za-z0-9_-]//g;
    }

    my $has_cap   = 0;
    my $found_cap = 0;
    my $cfg_file  = File::Spec->catfile($dat_dir, 'negocios_config.dat');
    if (-e $cfg_file && open(my $cf, '<:encoding(UTF-8)', $cfg_file)) {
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
                $has_cap   = ($val eq '1') ? 1 : 0;
                $found_cap = 1;
                last;
            }
        }
        close($cf);
    }
    if (!$found_cap && ($id_empresa eq '0' || $id_empresa eq '') && length($clues)) {
        $has_cap = 1;
    }

    return ($clues, $has_cap);
}

# =====================================================================
# sincronizar_empleadosmun_desde_pacientes(%args)
# Proyecta al vuelo dat/catalogos_CLUE/<CLUES>/empleadosmun_<CLUES>.dat
# usando dat/pacientes.dat + dat/pacientes_antecedentes.dat como SSOT.
# =====================================================================
sub sincronizar_empleadosmun_desde_pacientes {
    my (%args) = @_;
    my $id_empresa = $args{id_empresa} // '';
    my $usuario    = _limpiar_bang($args{usuario} // 'Sistema');
    $usuario = 'Sistema' if $usuario eq '';
    my $dat_dir    = _resolver_dat_dir($args{dat_dir});

    my ($clues, $has_cap) = _resolver_clues_y_capacidad($dat_dir, $id_empresa, $args{clues});
    if (!$has_cap || $clues eq '') {
        return {
            ok      => 1,
            skipped => 1,
            reason  => 'Organización sin capacidad PACIENTES_ESTADO o sin CLUES configurado',
        };
    }

    my $clue_dir = File::Spec->catdir($dat_dir, 'catalogos_CLUE', $clues);
    unless (-d $clue_dir) {
        return {
            ok      => 1,
            skipped => 1,
            reason  => "Directorio de catálogo CLUES no existe: $clue_dir",
        };
    }

    my $emp_file = File::Spec->catfile($clue_dir, "empleadosmun_${clues}.dat");
    my $dep_file = File::Spec->catfile($clue_dir, "dependencia_${clues}.dat");
    my $rutas_p  = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir);
    my $pac_file = $rutas_p->{pacientes};
    my $ant_file = $rutas_p->{antecedentes};
    my $pub_file = File::Spec->catfile($dat_dir, 'folios_recibos_publicos.dat');

    return { ok => 0, msg => "Archivo pacientes.dat no encontrado" } unless -e $pac_file;

    # 0. Verificar si el padrón ya opera en modo SSOT (contiene marcador PAC-* en col 12)
    #    Si aún es un padrón fuente legado sin migrar al 100% y no se pasa force_full => 1,
    #    evitar sobrescribir registros pendientes por importar.
    my $ya_es_ssot = (!-e $emp_file || -z $emp_file) ? 1 : 0;
    if (!$ya_es_ssot && !$args{force_full} && open(my $chk_fh, '<:encoding(UTF-8)', $emp_file)) {
        while (my $cl = <$chk_fh>) {
            next if $cl =~ /^\$/ || $cl =~ /^\s*$/;
            my @cf = split /!/, $cl, -1;
            if (@cf >= 13 && defined $cf[12] && $cf[12] =~ /^PAC-\d+$/) {
                $ya_es_ssot = 1;
                last;
            }
        }
        close($chk_fh);
    }
    if (!$ya_es_ssot && !$args{force_full}) {
        return {
            ok      => 1,
            skipped => 1,
            reason  => 'Padrón aún en fase de importación progresiva (sin marcador SSOT); se preserva archivo fuente',
        };
    }

    # 1. Mapa de dependencias (nombre normalizado -> ID)
    my %dep_id_by_norm = ();
    if (-e $dep_file && open(my $dfh, '<:encoding(UTF-8)', $dep_file)) {
        while (my $dl = <$dfh>) {
            $dl =~ s/\r?\n$//;
            next if $dl =~ /^\s*$/;
            my @df = split /!/, $dl, -1;
            my $did = $df[0] // ''; $did =~ s/^\s+|\s+$//g;
            my $dn  = $df[1] // ''; $dn  =~ s/^\s+|\s+$//g;
            next if $did eq '' || $did =~ /^\$/ || $dn eq '';
            my $nk = _norm_key($dn);
            $dep_id_by_norm{$nk} = $did if $nk ne '' && !exists $dep_id_by_norm{$nk};
        }
        close($dfh);
    }

    # 2. Leer pacientes del tenant (ACTIVO e INACTIVO)
    my %pac_org = ();
    if (open(my $pfh, '<:encoding(UTF-8)', $pac_file)) {
        flock($pfh, LOCK_SH);
        while (my $line = <$pfh>) {
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/ || $line =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $line, -1;
            next unless @f >= 6;
            my $pid = $f[0] // '';
            next if $pid eq '';

            my $tenant = $f[13] // '';
            my ($org_pac) = split /:/, $tenant;
            $org_pac //= '';
            next unless ($org_pac eq $id_empresa || ($id_empresa eq '0' && $org_pac eq ''));

            my $est = (defined $f[14] && uc($f[14]) eq 'INACTIVO') ? 'INACTIVO' : 'ACTIVO';
            $pac_org{$pid} = {
                id       => $pid,
                nombre   => _limpiar_bang($f[2] // ''),
                correo   => _limpiar_bang($f[5] // ''),
                telefono => _limpiar_bang($f[12] // ''),
                estatus  => $est,
            };
        }
        close($pfh);
    }

    # 3. Leer metadatos municipales en pacientes_antecedentes.dat (solo IDs del tenant)
    my %proyectados = (); # "num::NORM_NAME" => row hash
    my %nums_presentes = ();
    my $hoy_ddmm = strftime("%d/%m/%Y", localtime);

    if (%pac_org && -e $ant_file && open(my $afh, '<:encoding(UTF-8)', $ant_file)) {
        flock($afh, LOCK_SH);
        my $json_dec = JSON::PP->new;
        while (my $line = <$afh>) {
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/ || $line =~ /^ID_PACIENTE\|/i;
            my @av = split /\|/, $line, -1;
            next unless @av >= 3;
            my $pid = $av[0] // '';
            next unless exists $pac_org{$pid};

            my $json_raw = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : $av[2];
            my $obj = eval { $json_dec->decode($json_raw) } || eval { JSON::PP->new->utf8(1)->decode($json_raw) };
            next unless ref $obj eq 'HASH';

            my $num_emp = _limpiar_bang($obj->{num_empleado_estado} // '');
            next if $num_emp eq '' || $num_emp =~ /^0+$/;

            my $pac = $pac_org{$pid};
            my $nombre = $pac->{nombre};
            next if $nombre eq '';

            my $rel = _limpiar_bang($obj->{relacion_municipio} // '');
            $rel = 'Empleado' if $rel eq '';

            my $mun = _limpiar_bang($obj->{municipio_estado} // '1');
            $mun = '1' if $mun eq '';

            my $id_dep = _limpiar_bang($obj->{id_dependencia} // '');
            if ($id_dep eq '' || $id_dep !~ /^\d+$/) {
                my $dep_nom = _limpiar_bang($obj->{dependencia} // '');
                my $dep_nk  = _norm_key($dep_nom);
                if ($dep_nk ne '' && exists $dep_id_by_norm{$dep_nk}) {
                    $id_dep = $dep_id_by_norm{$dep_nk};
                } elsif ($dep_nom =~ /#(\d+)/) {
                    $id_dep = $1;
                } else {
                    $id_dep = '0';
                }
            }

            my $estatus_emp = ($pac->{estatus} eq 'INACTIVO') ? 'Baja' : 'Activo';
            my $fecha_alta  = _fmt_fecha_ddmmyyyy($obj->{fecha_alta_emp} // $av[3] // '');
            my $usu_alta    = _limpiar_bang($obj->{usu_alta_emp} // 'SSOT');
            my $key         = "${num_emp}::" . _norm_key($nombre);

            my $row = {
                num_emp    => $num_emp,
                num_int    => ($num_emp =~ /^(\d+)/ ? int($1) : 999999999),
                nombre     => $nombre,
                relacion   => $rel,
                es_tit     => ($rel =~ /^Empleado$/i) ? 1 : 0,
                municipio  => $mun,
                id_dep     => $id_dep,
                telefono   => $pac->{telefono},
                correo     => $pac->{correo},
                estatus    => $estatus_emp,
                fecha_alta => $fecha_alta,
                usu_alta   => $usu_alta,
                usu_mod    => $usuario,
                fecha_mod  => $hoy_ddmm,
                libre1     => "PAC-$pid",
                libre2     => '',
            };

            # Si existiera duplicado de llave, priorizar Activo sobre Baja
            if (!exists $proyectados{$key} || ($proyectados{$key}->{estatus} ne 'Activo' && $estatus_emp eq 'Activo')) {
                $proyectados{$key} = $row;
            }
            $nums_presentes{$num_emp} = 1;
        }
        close($afh);
    }

    # 4. Salvaguarda financiera histórica: preservar en 'Baja' cualquier EMP-<num>
    #    que tenga recibos en folios_recibos_publicos.dat y no esté en pacientes.dat
    my %emp_en_recibos = ();
    if (-e $pub_file && open(my $rfh, '<:encoding(UTF-8)', $pub_file)) {
        flock($rfh, LOCK_SH);
        while (my $rl = <$rfh>) {
            $rl =~ s/\r?\n$//;
            next if $rl =~ /^\s*$/ || $rl =~ /^ID_RECIBO\|/i;
            my @rf = split /\|/, $rl, -1;
            next unless @rf >= 6;
            my $r_org = $rf[2] // '';
            next if $r_org ne '' && $r_org ne $id_empresa;
            my $r_pac = $rf[5] // '';
            if ($r_pac =~ /^EMP-(.+)$/) {
                my $en = $1;
                $en =~ s/^\s+|\s+$//g;
                $emp_en_recibos{$en} = 1 if $en ne '';
            }
        }
        close($rfh);
    }

    my $preservados_hist = 0;
    if (%emp_en_recibos && -e $emp_file && open(my $efh_old, '<:encoding(UTF-8)', $emp_file)) {
        flock($efh_old, LOCK_SH);
        while (my $ol = <$efh_old>) {
            $ol =~ s/\r?\n$//;
            next if $ol =~ /^\s*$/ || $ol =~ /^\$/;
            my @of = split /!/, $ol, -1;
            next unless @of >= 8;
            my $en = _limpiar_bang($of[0] // '');
            next if $en eq '' || !$emp_en_recibos{$en} || $nums_presentes{$en};

            my $nom = _limpiar_bang($of[1] // '');
            next if $nom eq '';
            my $key = "${en}::" . _norm_key($nom);
            next if exists $proyectados{$key};

            my $rel = _limpiar_bang($of[2] // 'Empleado') || 'Empleado';
            $proyectados{$key} = {
                num_emp    => $en,
                num_int    => ($en =~ /^(\d+)/ ? int($1) : 999999999),
                nombre     => $nom,
                relacion   => $rel,
                es_tit     => ($rel =~ /^Empleado$/i) ? 1 : 0,
                municipio  => _limpiar_bang($of[3] // '1') || '1',
                id_dep     => _limpiar_bang($of[4] // '0') || '0',
                telefono   => _limpiar_bang($of[5] // ''),
                correo     => _limpiar_bang($of[6] // ''),
                estatus    => 'Baja',
                fecha_alta => _limpiar_bang($of[8] // $hoy_ddmm) || $hoy_ddmm,
                usu_alta   => _limpiar_bang($of[9] // 'HIST'),
                usu_mod    => 'SSOT_HIST',
                fecha_mod  => $hoy_ddmm,
                libre1     => 'HIST_FIN',
                libre2     => '',
            };
            $preservados_hist++;
        }
        close($efh_old);
    }

    # 5. Ordenar determinísticamente y escribir atómicamente (15 columnas delimitadas por !)
    my @sorted = sort {
        ($a->{num_int} <=> $b->{num_int})
        || ($a->{num_emp} cmp $b->{num_emp})
        || ($b->{es_tit} <=> $a->{es_tit})
        || (uc($a->{nombre}) cmp uc($b->{nombre}))
    } values %proyectados;

    # Proteger contra sobreescritura accidental en blanco si no hubo ningún paciente municipal aún
    if (scalar(@sorted) == 0 && !$args{allow_empty}) {
        return {
            ok      => 1,
            skipped => 1,
            reason  => 'Sin registros municipales en pacientes.dat; se preserva padrón fuente actual',
        };
    }

    my $header = '$c_clinumempleado!$c_nombreCompleto!$c_clirelacion!$c_climunicipio!$c_cliiddependencia!$c_clitelefono!$c_cliemail!$c_clistatus!$c_clifecha!$c_cliusualta!$c_cliusumod!$c_clifechamod!$c_libre1!$c_libre2!';
    my $lock_file = "${emp_file}.lock";
    my $tmp_file  = "${emp_file}.tmp.$$." . int(rand(100000));

    open(my $lfh, '>', $lock_file) or return { ok => 0, msg => "No se pudo bloquear $lock_file: $!" };
    flock($lfh, LOCK_EX);

    my $ok_write = 0;
    if (open(my $out, '>:encoding(UTF-8)', $tmp_file)) {
        print $out "$header\n";
        my ($cnt_activos, $cnt_bajas) = (0, 0);
        for my $r (@sorted) {
            if ($r->{estatus} eq 'Activo') { $cnt_activos++; } else { $cnt_bajas++; }
            print $out join('!',
                $r->{num_emp},
                $r->{nombre},
                $r->{relacion},
                $r->{municipio},
                $r->{id_dep},
                $r->{telefono},
                $r->{correo},
                $r->{estatus},
                $r->{fecha_alta},
                $r->{usu_alta},
                $r->{usu_mod},
                $r->{fecha_mod},
                $r->{libre1},
                $r->{libre2},
                ''
            ) . "\n";
        }
        close($out);
        if (rename($tmp_file, $emp_file) || move($tmp_file, $emp_file)) {
            $ok_write = 1;
            close($lfh);
            unlink($lock_file);
            return {
                ok                 => 1,
                skipped            => 0,
                clues              => $clues,
                archivo            => $emp_file,
                total_proyectados  => scalar(@sorted),
                activos            => $cnt_activos,
                bajas              => $cnt_bajas,
                preservados_hist   => $preservados_hist,
            };
        }
        unlink($tmp_file) if -e $tmp_file;
    }

    close($lfh);
    unlink($lock_file);
    return { ok => 0, msg => "Error al escribir proyección atómica en $emp_file" };
}

1;
