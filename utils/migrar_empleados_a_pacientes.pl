#!/usr/bin/perl
use strict;
use warnings;
use utf8;
use open qw(:std :utf8);
use Getopt::Long;
use JSON::PP;
use Encode qw(decode_utf8 is_utf8);
use Fcntl qw(:flock);
use File::Spec;
use File::Path qw(make_path);
use File::Copy qw(copy);
use FindBin;
use POSIX qw(strftime);

use lib File::Spec->catdir($FindBin::Bin, '..');
use utils::pacientes_repo qw(resolver_rutas_pacientes reconstruir_indice_portal);
require File::Spec->catfile($FindBin::Bin, 'sync_empleadosmun_utils.pl');

my $clue    = 'QTSMP000116';
my $org_id  = '723800';
my $dry_run = 0;
my $apply   = 0;
my $usuario = 'MigracionMasiva';

GetOptions(
    'clue=s'    => \$clue,
    'org=s'     => \$org_id,
    'dry-run!'  => \$dry_run,
    'apply!'    => \$apply,
    'usuario=s' => \$usuario,
) or die "Uso: perl utils/migrar_empleados_a_pacientes.pl --clue QTSMP000116 --org 723800 [--dry-run | --apply]\n";

if (!$dry_run && !$apply) {
    $dry_run = 1;
}

my $root_dir = File::Spec->rel2abs(File::Spec->catdir($FindBin::Bin, '..'));
my $dat_dir  = File::Spec->catdir($root_dir, 'dat');
my $docs_dir = File::Spec->catdir($root_dir, 'docs', '02_data_and_rules');
my $clue_dir = File::Spec->catdir($dat_dir, 'catalogos_CLUE', $clue);

my $emp_file      = File::Spec->catfile($clue_dir, "empleadosmun_${clue}.dat");
my $dep_file      = File::Spec->catfile($clue_dir, "dependencia_${clue}.dat");
my $rutas_p       = resolver_rutas_pacientes($org_id, dat_dir => $dat_dir);
my $pac_file      = $rutas_p->{pacientes};
my $ant_file      = $rutas_p->{antecedentes};
my $contador_file = $rutas_p->{contador};
my $audit_file    = File::Spec->catfile($dat_dir, 'audit_logs.dat');

die "No existe el padrón fuente: $emp_file\n" unless -e $emp_file;
die "No existe pacientes.dat: $pac_file\n"    unless -e $pac_file;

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

sub sanitizar_pipe {
    my ($s) = @_;
    $s //= '';
    $s =~ s/\|/ /g;
    $s =~ s/\r?\n/ /g;
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    return $s;
}

sub esc_md {
    my ($s) = @_;
    $s //= '';
    $s =~ s/\|/\\|/g;
    $s =~ s/\r?\n/ /g;
    return $s;
}

# 1. Cargar mapa de dependencias del CLUE
my %dep_map = ();
if (-e $dep_file && open(my $dfh, '<:encoding(UTF-8)', $dep_file)) {
    while (my $dl = <$dfh>) {
        $dl =~ s/\r?\n$//;
        next if $dl =~ /^\s*$/;
        my @df = split /!/, $dl, -1;
        my $did = $df[0] // ''; $did =~ s/^\s+|\s+$//g;
        my $dn  = $df[1] // ''; $dn  =~ s/^\s+|\s+$//g;
        next if $did eq '' || $did =~ /^\$/ || $dn eq '';
        $dep_map{$did} = $dn;
    }
    close($dfh);
}

# 2. Auditar y depurar empleadosmun_<CLUES>.dat
my @inconsistencias = (); # { linea, num_emp, nombre, relacion, categoria, motivo, raw }
my @candidatos      = ();
my $total_leidos    = 0;

open(my $efh, '<:encoding(UTF-8)', $emp_file) or die "No se pudo abrir $emp_file: $!\n";
my $line_no = 0;
while (my $line = <$efh>) {
    $line_no++;
    $line =~ s/\r?\n$//;
    next if $line =~ /^\s*$/;
    next if $line_no == 1 && $line =~ /^\$/;

    $total_leidos++;
    my @f = split /!/, $line, -1;
    my $num_cols = scalar(@f);

    my $num_emp = $f[0] // ''; $num_emp =~ s/^\s+|\s+$//g;
    my $nom_raw = $f[1] // ''; $nom_raw =~ s/^\s+|\s+$//g;
    my $rel_raw = $f[2] // ''; $rel_raw =~ s/^\s+|\s+$//g;
    my $mun_raw = $f[3] // ''; $mun_raw =~ s/^\s+|\s+$//g;
    my $dep_id  = $f[4] // ''; $dep_id  =~ s/^\s+|\s+$//g;
    my $tel_raw = $f[5] // ''; $tel_raw =~ s/^\s+|\s+$//g;
    my $cor_raw = $f[6] // ''; $cor_raw =~ s/^\s+|\s+$//g;
    my $est_raw = $f[7] // ''; $est_raw =~ s/^\s+|\s+$//g;
    my $fec_raw = $f[8] // ''; $fec_raw =~ s/^\s+|\s+$//g;
    my $usu_raw = $f[9] // ''; $usu_raw =~ s/^\s+|\s+$//g;

    # Regla A: Estatus Baja
    if ($est_raw =~ /baja/i) {
        push @inconsistencias, {
            linea     => $line_no,
            num_emp   => $num_emp || '(vacío)',
            nombre    => $nom_raw || '(vacío)',
            relacion  => $rel_raw || '(vacío)',
            categoria => 'Estatus Baja',
            motivo    => "Registro con estatus '$est_raw' excluido del padrón activo",
            raw       => $line,
        };
        next;
    }

    # Regla B: Estructura corrupta / columnas truncadas o desfasadas
    if ($num_cols < 14 || $num_cols > 15 || $est_raw !~ /^Activo$/i) {
        push @inconsistencias, {
            linea     => $line_no,
            num_emp   => $num_emp || '(vacío)',
            nombre    => $nom_raw || '(vacío)',
            relacion  => $rel_raw || '(vacío)',
            categoria => 'Columnas corruptas / delimitador roto',
            motivo    => "Estructura inválida ($num_cols columnas; estatus='$est_raw')",
            raw       => $line,
        };
        next;
    }

    # Regla C: Número de empleado inválido
    if ($num_emp eq '' || $num_emp =~ /^0+$/ || $num_emp =~ /[^A-Za-z0-9\-]/) {
        push @inconsistencias, {
            linea     => $line_no,
            num_emp   => $num_emp || '(vacío)',
            nombre    => $nom_raw || '(vacío)',
            relacion  => $rel_raw || '(vacío)',
            categoria => 'Número de empleado inválido',
            motivo    => "Número de empleado '$num_emp' no válido (vacío, ceros o caracteres ilegales)",
            raw       => $line,
        };
        next;
    }

    # Regla D: Nombre incompleto / no alfabético
    my $nom_limpio = limpiar_nombre_paciente($nom_raw);
    if (length($nom_limpio) < 4) {
        push @inconsistencias, {
            linea     => $line_no,
            num_emp   => $num_emp,
            nombre    => $nom_raw || '(vacío)',
            relacion  => $rel_raw || '(vacío)',
            categoria => 'Nombre inválido / incompleto',
            motivo    => "Nombre '$nom_raw' insuficiente para crear expediente clínico",
            raw       => $line,
        };
        next;
    }

    my $rel_clean = ($rel_raw ne '') ? $rel_raw : 'Empleado';
    my $es_tit    = ($rel_clean =~ /^Empleado$/i) ? 1 : 0;
    my $nk        = norm_key_nombre($nom_limpio);

    push @candidatos, {
        linea      => $line_no,
        num_emp    => $num_emp,
        nombre     => $nom_limpio,
        nombre_raw => $nom_raw,
        norm       => $nk,
        relacion   => $rel_clean,
        es_tit     => $es_tit,
        municipio  => ($mun_raw ne '' ? $mun_raw : '1'),
        id_dep     => $dep_id,
        dep_nombre => $dep_map{$dep_id} || ($dep_id ne '' ? "Dependencia #$dep_id" : ''),
        telefono   => limpiar_telefono($tel_raw),
        correo     => $cor_raw,
        fecha_alta => $fec_raw,
        usu_alta   => $usu_raw,
        raw        => $line,
    };
}
close($efh);

# Regla E: Duplicados intra-rama y validación de titularidad por rama
my %ramas_tmp = ();
my @orden_emp = ();
for my $c (@candidatos) {
    if (!exists $ramas_tmp{$c->{num_emp}}) {
        $ramas_tmp{$c->{num_emp}} = { miembros => [], seen_nk => {} };
        push @orden_emp, $c->{num_emp};
    }
    my $rt = $ramas_tmp{$c->{num_emp}};
    if ($rt->{seen_nk}->{$c->{norm}}) {
        push @inconsistencias, {
            linea     => $c->{linea},
            num_emp   => $c->{num_emp},
            nombre    => $c->{nombre_raw},
            relacion  => $c->{relacion},
            categoria => 'Duplicado intra-rama',
            motivo    => "Persona repetida dentro de la misma rama #$c->{num_emp}",
            raw       => $c->{raw},
        };
        next;
    }
    $rt->{seen_nk}->{$c->{norm}} = 1;
    push @{$rt->{miembros}}, $c;
}

# Verificar ramas sin titular o con múltiples titulares
my @limpios_stage2 = ();
for my $num_emp (@orden_emp) {
    my $ms = $ramas_tmp{$num_emp}->{miembros};
    my @tits = grep { $_->{es_tit} } @$ms;

    if (scalar(@tits) == 0) {
        for my $m (@$ms) {
            push @inconsistencias, {
                linea     => $m->{linea},
                num_emp   => $m->{num_emp},
                nombre    => $m->{nombre_raw},
                relacion  => $m->{relacion},
                categoria => 'Rama sin Titular (huérfanos)',
                motivo    => "Rama #$num_emp no tiene registro activo con relación 'Empleado'",
                raw       => $m->{raw},
            };
        }
        next;
    }

    if (scalar(@tits) > 1) {
        # Conservar el primer titular y enviar el/los titulares duplicados conflictivos a inconsistencias
        my $tit_kept = 0;
        for my $m (@$ms) {
            if ($m->{es_tit}) {
                if (!$tit_kept) {
                    $tit_kept = 1;
                    push @limpios_stage2, $m;
                } else {
                    push @inconsistencias, {
                        linea     => $m->{linea},
                        num_emp   => $m->{num_emp},
                        nombre    => $m->{nombre_raw},
                        relacion  => $m->{relacion},
                        categoria => 'Rama con múltiples Titulares',
                        motivo    => "Rama #$num_emp tiene más de un registro con relación 'Empleado'",
                        raw       => $m->{raw},
                    };
                }
            } else {
                push @limpios_stage2, $m;
            }
        }
        next;
    }

    push @limpios_stage2, @$ms;
}

# Regla F: Duplicados entre ramas distintas (mismo nombre normalizado en 2 números de empleado distintos)
# Priorizar conservar el registro donde es Titular ('Empleado'); el duplicado se mueve a inconsistencias.
my %by_norm_global = ();
for my $m (@limpios_stage2) {
    push @{$by_norm_global{$m->{norm}}}, $m;
}

my %excluir_linea = ();
for my $nk (keys %by_norm_global) {
    my $arr = $by_norm_global{$nk};
    next unless @$arr > 1;
    my @ordered = sort {
        ($b->{es_tit} <=> $a->{es_tit})
        || ($a->{linea} <=> $b->{linea})
    } @$arr;
    my $keeper = shift @ordered;
    for my $dup (@ordered) {
        $excluir_linea{$dup->{linea}} = 1;
        push @inconsistencias, {
            linea     => $dup->{linea},
            num_emp   => $dup->{num_emp},
            nombre    => $dup->{nombre_raw},
            relacion  => $dup->{relacion},
            categoria => 'Duplicado entre ramas distintas',
            motivo    => "Mismo nombre ya registrado en rama #$keeper->{num_emp} ($keeper->{relacion})",
            raw       => $dup->{raw},
        };
    }
}

# Reagrupar ramas finales limpias (y re-validar que ninguna rama se haya quedado sin titular tras Regla F)
my %ramas_finales = ();
my @orden_final   = ();
for my $m (@limpios_stage2) {
    next if $excluir_linea{$m->{linea}};
    if (!exists $ramas_finales{$m->{num_emp}}) {
        $ramas_finales{$m->{num_emp}} = { miembros => [] };
        push @orden_final, $m->{num_emp};
    }
    push @{$ramas_finales{$m->{num_emp}}->{miembros}}, $m;
}

my @ramas_validas = ();
my $total_registros_limpios = 0;
for my $num_emp (@orden_final) {
    my $ms = $ramas_finales{$num_emp}->{miembros};
    my @tits = grep { $_->{es_tit} } @$ms;
    if (scalar(@tits) == 0) {
        for my $m (@$ms) {
            push @inconsistencias, {
                linea     => $m->{linea},
                num_emp   => $m->{num_emp},
                nombre    => $m->{nombre_raw},
                relacion  => $m->{relacion},
                categoria => 'Rama sin Titular (cascada duplicado)',
                motivo    => "Rama #$num_emp quedó sin titular tras depurar duplicado entre ramas",
                raw       => $m->{raw},
            };
        }
        next;
    }

    my @sorted_m = sort {
        ($b->{es_tit} <=> $a->{es_tit})
        || ($a->{nombre} cmp $b->{nombre})
    } @$ms;

    my $titular = $sorted_m[0];
    my $tel_tit = $titular->{telefono} // '';
    my $dep_tit = $titular->{dep_nombre} // '';
    my $id_dep_tit = $titular->{id_dep} // '';

    for my $m (@sorted_m) {
        $m->{telefono_efectivo} = ($m->{telefono} ne '') ? $m->{telefono} : $tel_tit;
        $m->{dep_nombre}        = $dep_tit    if $m->{dep_nombre} eq '' && $dep_tit ne '';
        $m->{id_dep}            = $id_dep_tit if ($m->{id_dep} eq '' || $m->{id_dep} eq '0') && $id_dep_tit ne '';
    }

    push @ramas_validas, {
        num_empleado   => $num_emp,
        titular_nombre => $titular->{nombre},
        miembros       => \@sorted_m,
    };
    $total_registros_limpios += scalar(@sorted_m);
}

# 3. Leer estado actual de pacientes.dat, pacientes_antecedentes.dat y contador_pacientes.dat
my @pac_lines_all     = ();
my %exist_org_by_norm = (); # norm => { id, nombre }
my $max_id_pac        = 0;

open(my $pfh, '<:encoding(UTF-8)', $pac_file) or die "No se pudo abrir $pac_file: $!\n";
my $pac_header = '';
while (my $ln = <$pfh>) {
    $ln =~ s/\r?\n$//;
    next if $ln =~ /^\s*$/;
    if ($ln =~ /^ID_PACIENTE\|/i) {
        $pac_header = $ln;
        next;
    }
    push @pac_lines_all, $ln;
    my @f = split /\|/, $ln, -1;
    my $pid = $f[0] // '';
    $max_id_pac = int($pid) if $pid =~ /^\d+$/ && int($pid) > $max_id_pac;
    my ($p_org) = split /:/, ($f[13] // '');
    $p_org //= '';
    if ($p_org eq $org_id) {
        my $nk = norm_key_nombre($f[2] // '');
        $exist_org_by_norm{$nk} = { id => $pid, nombre => $f[2] // '' } if $nk ne '';
    }
}
close($pfh);
$pac_header ||= "ID_PACIENTE|ID_MEDICO|NOMBRE|RFC|CURP|CORREO|FECHA_NAC|SEXO|OCUPACION|ESTADO_CIVIL|NACIONALIDAD|TIPO_SANGRE|TELEFONO|TENANT|ESTATUS";

my $cnt_actual = 0;
if (-e $contador_file && open(my $cfh, '<:encoding(UTF-8)', $contador_file)) {
    my $cln = <$cfh>;
    close($cfh);
    if (defined $cln) {
        $cln =~ s/\r?\n$//;
        $cnt_actual = int($cln) if $cln =~ /^\d+$/;
    }
}

my $next_id = ($cnt_actual > $max_id_pac ? $cnt_actual : $max_id_pac);

# Leer antecedentes existentes
my %ant_lines_by_pid = ();
my @ant_order        = ();
if (-e $ant_file && open(my $afh, '<:encoding(UTF-8)', $ant_file)) {
    while (my $ln = <$afh>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
        my @av = split /\|/, $ln, -1;
        next unless @av >= 3;
        my $pid = $av[0] // '';
        next if $pid eq '';
        push @ant_order, $pid unless exists $ant_lines_by_pid{$pid};
        $ant_lines_by_pid{$pid} = $ln;
    }
    close($afh);
}

# Simular / preparar migración
my $nuevos_creados    = 0;
my $exist_enriquecidos = 0;
my @nuevas_pac_lines  = ();
my %nuevos_ant_map    = ();
my @nuevos_ant_order  = ();
my $ts_now            = strftime("%Y-%m-%d %H:%M:%S", localtime);
my $json_enc          = JSON::PP->new->canonical(1);

for my $rama (@ramas_validas) {
    my $num_emp   = $rama->{num_empleado};
    my $tit_nom   = $rama->{titular_nombre};
    my $id_tit_pac = '';

    for my $m (@{$rama->{miembros}}) {
        my $nk = $m->{norm};
        my $src_key = "${num_emp}::${nk}";
        my $dep_txt = sanitizar_pipe($m->{dep_nombre} // '');

        if (exists $exist_org_by_norm{$nk}) {
            my $pid = $exist_org_by_norm{$nk}->{id};
            $id_tit_pac = $pid if $m->{es_tit} && $id_tit_pac eq '';
            $exist_enriquecidos++;

            # Enriquecer antecedentes del paciente ya existente en org 723800
            my $prev_line = $ant_lines_by_pid{$pid} // '';
            my $tutor_prev = '';
            my $obj = {};
            if ($prev_line ne '') {
                my @av = split /\|/, $prev_line, -1;
                $tutor_prev = $av[1] // '';
                my $jr = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : ($av[2] // '{}');
                my $dec = eval { JSON::PP->new->decode($jr) } || eval { JSON::PP->new->utf8(1)->decode($jr) };
                $obj = $dec if ref $dec eq 'HASH';
            }
            $obj->{dependencia}         = $dep_txt;
            $obj->{id_dependencia}      = $m->{id_dep} // '';
            $obj->{num_empleado_estado} = $num_emp;
            $obj->{relacion_municipio}  = $m->{relacion};
            $obj->{municipio_estado}    = $m->{municipio} || '1';
            $obj->{emp_source_key}      = $src_key;
            $obj->{id_titular_paciente} = $id_tit_pac;
            $obj->{origen_importacion}  ||= 'migracion_masiva_clue';
            $obj->{fecha_alta_emp}      = $m->{fecha_alta} if $m->{fecha_alta} ne '';
            $obj->{usu_alta_emp}        = $m->{usu_alta}   if $m->{usu_alta} ne '';

            my $tutor_val = $tutor_prev ne '' ? $tutor_prev : ((!$m->{es_tit} && $tit_nom ne '') ? sanitizar_pipe($tit_nom) : '');
            my $jstr = $json_enc->encode($obj);
            $jstr =~ s/\r?\n//g;
            $ant_lines_by_pid{$pid} = "$pid|$tutor_val|$jstr|$ts_now";
            push @ant_order, $pid unless grep { $_ eq $pid } @ant_order;
            next;
        }

        $next_id++;
        my $pid = $next_id;
        $id_tit_pac = $pid if $m->{es_tit} && $id_tit_pac eq '';

        my $ocupacion = $m->{es_tit}
            ? ($dep_txt ne '' ? "Servidor Público Municipal - $dep_txt" : 'Servidor Público Municipal')
            : ($dep_txt ne '' ? "Beneficiario - $dep_txt" : 'Beneficiario Municipal');

        my $pac_line = join('|',
            $pid,
            '0',
            sanitizar_pipe($m->{nombre}),
            '',
            '',
            sanitizar_pipe($m->{correo} // ''),
            '',
            '',
            sanitizar_pipe($ocupacion),
            '',
            'Mexicana',
            '',
            sanitizar_pipe($m->{telefono_efectivo} // ''),
            "${org_id}:0",
            'ACTIVO'
        );
        push @nuevas_pac_lines, $pac_line;

        my $ant_obj = {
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
            id_dependencia       => $m->{id_dep} // '',
            num_empleado_estado  => $num_emp,
            relacion_municipio   => $m->{relacion},
            municipio_estado     => $m->{municipio} || '1',
            emp_source_key       => $src_key,
            id_titular_paciente  => $id_tit_pac,
            origen_importacion   => 'migracion_masiva_clue',
            fecha_alta_emp       => $m->{fecha_alta} || '',
            usu_alta_emp         => $m->{usu_alta}   || '',
        };

        my $tutor_val = (!$m->{es_tit} && $tit_nom ne '') ? sanitizar_pipe($tit_nom) : '';
        my $jstr = $json_enc->encode($ant_obj);
        $jstr =~ s/\r?\n//g;
        $nuevos_ant_map{$pid} = "$pid|$tutor_val|$jstr|$ts_now";
        push @nuevos_ant_order, $pid;

        $exist_org_by_norm{$nk} = { id => $pid, nombre => $m->{nombre} };
        $nuevos_creados++;
    }
}

# Resumen por categoría de inconsistencia
my %cat_counts = ();
$cat_counts{$_->{categoria}}++ for @inconsistencias;

print "=============================================================\n";
print " MIGRACIÓN MASIVA PADRÓN MUNICIPAL -> EXPEDIENTES (OSpulso)\n";
print " Modo: " . ($apply ? "APPLY (EJECUCIÓN REAL)" : "DRY-RUN (SIMULACIÓN)") . "\n";
print " CLUE: $clue | ORG: $org_id\n";
print "=============================================================\n";
print "Total filas fuente leídas       : $total_leidos\n";
print "Total inconsistencias removidas : " . scalar(@inconsistencias) . "\n";
for my $cat (sort keys %cat_counts) {
    print "  - $cat : $cat_counts{$cat}\n";
}
print "-------------------------------------------------------------\n";
print "Ramas familiares limpias        : " . scalar(@ramas_validas) . "\n";
print "Registros limpios totales       : $total_registros_limpios\n";
print "Expedientes nuevos a crear      : $nuevos_creados\n";
print "Expedientes org ya existentes   : $exist_enriquecidos (enriquecidos con metadato municipal)\n";
print "ID inicial -> ID final          : " . (($cnt_actual > $max_id_pac ? $cnt_actual : $max_id_pac) + 1) . " -> $next_id\n";
print "=============================================================\n";

if (!$apply) {
    print "\n[DRY-RUN] Listado de inconsistencias detectadas (primeras 60):\n";
    my $idx = 0;
    for my $inc (@inconsistencias) {
        $idx++;
        printf "  %2d. #%s | %s | %s | [%s]\n", $idx, $inc->{num_emp}, $inc->{nombre}, $inc->{relacion}, $inc->{categoria};
        last if $idx >= 60;
    }
    print "\nEjecute con --apply para aplicar la migración.\n";
    exit 0;
}

# =====================================================================
# MODO --apply: BACKUP + ESCRITURA ATÓMICA + REPORTES + PROYECCIÓN SSOT
# =====================================================================
my $stamp      = strftime("%Y%m%d_%H%M%S", localtime);
my $backup_dir = File::Spec->catdir($dat_dir, 'backups', "migracion_${clue}_${stamp}");
make_path($backup_dir);

for my $pair (
    [$pac_file,      'pacientes.dat'],
    [$ant_file,      'pacientes_antecedentes.dat'],
    [$contador_file, 'contador_pacientes.dat'],
    [$audit_file,    'audit_logs.dat'],
    [$emp_file,      "empleadosmun_${clue}.dat"],
) {
    if (-e $pair->[0]) {
        copy($pair->[0], File::Spec->catfile($backup_dir, $pair->[1]))
            or die "Fallo al respaldar $pair->[0]: $!\n";
    }
}
print "[OK] Respaldo creado en: $backup_dir\n";

# Escribir dat/pacientes.dat (preservando intactos otros tenants)
{
    my $tmp = "${pac_file}.tmp.$$";
    open(my $out, '>:encoding(UTF-8)', $tmp) or die "No se pudo escribir $tmp: $!\n";
    flock($out, LOCK_EX);
    print $out "$pac_header\n";
    print $out "$_\n" for @pac_lines_all;
    print $out "$_\n" for @nuevas_pac_lines;
    close($out);
    rename($tmp, $pac_file) or die "No se pudo reemplazar $pac_file: $!\n";
}

# Escribir dat/pacientes_antecedentes.dat
{
    my $tmp = "${ant_file}.tmp.$$";
    open(my $out, '>:encoding(UTF-8)', $tmp) or die "No se pudo escribir $tmp: $!\n";
    flock($out, LOCK_EX);
    print $out "ID_PACIENTE|TUTOR|ANTECEDENTES_JSON|FECHA_ACTUALIZACION\n";
    for my $pid (@ant_order) {
        print $out "$ant_lines_by_pid{$pid}\n" if exists $ant_lines_by_pid{$pid};
    }
    for my $pid (@nuevos_ant_order) {
        print $out "$nuevos_ant_map{$pid}\n";
    }
    close($out);
    rename($tmp, $ant_file) or die "No se pudo reemplazar $ant_file: $!\n";
}

# Actualizar dat/contador_pacientes.dat al max_id final
{
    open(my $out, '>:encoding(UTF-8)', $contador_file) or die "No se pudo escribir $contador_file: $!\n";
    flock($out, LOCK_EX);
    print $out "$next_id\n";
    close($out);
}
eval { reconstruir_indice_portal($dat_dir); } if $rutas_p->{es_tenant};

# Escribir asiento único en dat/audit_logs.dat
if (-e $audit_file && open(my $af, '>>:encoding(UTF-8)', $audit_file)) {
    flock($af, LOCK_EX);
    my $aid = time() . int(rand(999));
    print $af join('|',
        $aid, $ts_now, $usuario, 'MigracionMasiva', 'Pacientes', $clue,
        "Migración masiva CLUE $clue (ORG $org_id): " . scalar(@ramas_validas) . " ramas / $nuevos_creados expedientes creados, $exist_enriquecidos enriquecidos, " . scalar(@inconsistencias) . " inconsistencias removidas. Contador final: $next_id"
    ) . "\n";
    close($af);
}

# Proyectar al vuelo empleadosmun_<CLUES>.dat directamente desde pacientes.dat (SSOT)
my $sync_res = utils::sync_empleadosmun_utils::sincronizar_empleadosmun_desde_pacientes(
    id_empresa => $org_id,
    clues      => $clue,
    usuario    => $usuario,
    dat_dir    => $dat_dir,
    force_full => 1,
);
die "Error al proyectar SSOT empleadosmun: " . ($sync_res->{msg} // 'desconocido') . "\n" unless $sync_res && $sync_res->{ok};
print "[OK] Proyección SSOT generada: $sync_res->{archivo}\n";
print "     Activos proyectados : $sync_res->{activos}\n";
print "     Bajas/Históricos    : $sync_res->{bajas} (históricos preservados por recibos: $sync_res->{preservados_hist})\n";

# Generar docs/02_data_and_rules/empleados_inconsistentes_<CLUE>.md (listado limpio para re-alta)
make_path($docs_dir);
my $lista_inc_file = File::Spec->catfile($docs_dir, "empleados_inconsistentes_${clue}.md");
{
    open(my $out, '>:encoding(UTF-8)', $lista_inc_file) or die "No se pudo escribir $lista_inc_file: $!\n";
    my $fecha_hoy = strftime("%Y-%m-%d %H:%M", localtime);
    print $out "# Listado de Empleados Inconsistentes Removidos — CLUE `$clue`\n\n";
    print $out "**Fecha de depuración:** $fecha_hoy  \n";
    print $out "**Organización:** `$org_id` | **Tabla origen depurada:** `dat/catalogos_CLUE/$clue/empleadosmun_${clue}.dat`  \n";
    print $out "**Total de registros removidos de la tabla normalizada:** " . scalar(@inconsistencias) . "\n\n";
    print $out "> Estos registros fueron eliminados de la tabla normalizada `empleadosmun_${clue}.dat` antes de la migración masiva para garantizar 100% de integridad clínica y financiera. El personal administrativo puede utilizar este listado para darlos de alta limpiamente bajo el nuevo esquema directamente en **Directorio de Pacientes (`views/pacientes.pl`)**.\n\n";
    print $out "| # | No. Empleado | Nombre Completo | Relación | Categoría / Motivo |\n";
    print $out "| :---: | :---: | :--- | :---: | :--- |\n";
    my $i = 0;
    for my $inc (@inconsistencias) {
        $i++;
        printf $out "| %d | `%s` | %s | %s | **%s**: %s |\n",
            $i, esc_md($inc->{num_emp}), esc_md($inc->{nombre}), esc_md($inc->{relacion}),
            esc_md($inc->{categoria}), esc_md($inc->{motivo});
    }
    close($out);
}
print "[OK] Listado limpio de inconsistencias creado en: $lista_inc_file\n";

# Actualizar docs/02_data_and_rules/inconsistencias.md (auditoría técnica completa)
my $audit_inc_file = File::Spec->catfile($docs_dir, 'inconsistencias.md');
{
    open(my $out, '>:encoding(UTF-8)', $audit_inc_file) or die "No se pudo escribir $audit_inc_file: $!\n";
    my $fecha_hoy = strftime("%Y-%m-%d %H:%M", localtime);
    print $out "# Reporte de Auditoría e Inconsistencias — Padrón Municipal (`$clue`)\n\n";
    print $out "**Última depuración ejecutada:** $fecha_hoy  \n";
    print $out "**Organización:** `$org_id` (`CLINICA MEDICA DE ESPECIALIDADES JUAN PABLO II`)  \n";
    print $out "**Archivo normalizado (SSOT proyectado):** `dat/catalogos_CLUE/$clue/empleadosmun_${clue}.dat`  \n";
    print $out "**Listado operativo para re-alta:** [empleados_inconsistentes_${clue}.md](empleados_inconsistentes_${clue}.md)\n\n";
    print $out "## Resumen Ejecutivo de la Depuración y Migración\n\n";
    print $out "| Métrica | Cantidad |\n";
    print $out "| :--- | ---: |\n";
    print $out "| Filas leídas del padrón fuente previo | $total_leidos |\n";
    print $out "| Registros inconsistentes / Baja removidos | " . scalar(@inconsistencias) . " |\n";
    print $out "| Ramas familiares limpias migradas | " . scalar(@ramas_validas) . " |\n";
    print $out "| Total de registros limpios migrados | $total_registros_limpios |\n";
    print $out "| Expedientes electrónicos nuevos creados | $nuevos_creados |\n";
    print $out "| Expedientes existentes enriquecidos | $exist_enriquecidos |\n";
    print $out "| Registros históricos preservados en `Baja` por recibos previos | $sync_res->{preservados_hist} |\n\n";

    print $out "## Desglose por Categoría de Inconsistencia\n\n";
    print $out "| Categoría | Cantidad |\n";
    print $out "| :--- | ---: |\n";
    for my $cat (sort keys %cat_counts) {
        print $out "| $cat | $cat_counts{$cat} |\n";
    }
    print $out "\n## Detalle Completo de Líneas Removidas\n\n";
    print $out "| Línea | No. Empleado | Nombre | Relación | Categoría | Motivo |\n";
    print $out "| :---: | :---: | :--- | :---: | :--- | :--- |\n";
    for my $inc (@inconsistencias) {
        printf $out "| %d | `%s` | %s | %s | %s | %s |\n",
            $inc->{linea}, esc_md($inc->{num_emp}), esc_md($inc->{nombre}),
            esc_md($inc->{relacion}), esc_md($inc->{categoria}), esc_md($inc->{motivo});
    }
    print $out "\n## Respaldo Raw de Filas Removidas (Trazabilidad)\n\n```text\n";
    for my $inc (@inconsistencias) {
        print $out "[L$inc->{linea}][$inc->{categoria}] $inc->{raw}\n";
    }
    print $out "```\n";
    close($out);
}
print "[OK] Auditoría completa actualizada en: $audit_inc_file\n";
print "\n[COMPLETADO] Migración masiva y proyección SSOT finalizadas exitosamente.\n";
exit 0;
