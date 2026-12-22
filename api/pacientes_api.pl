#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP;
use lib '..';
use utils::db_manager qw(leer_tabla);
use POSIX qw(strftime);

require '../auth/check_session.pl';
my $sd = check_session();
unless ($sd->{session_ok}) {
    print "Content-Type: application/json; charset=UTF-8\n\n";
    print JSON::PP->new->utf8(0)->encode({ok => 0, msg => "Sesión inválida"});
    exit;
}

my $q = $sd->{q};
my $accion = $q->param('accion') // '';
my $id_paciente = $q->param('id') // '';

sub calcular_edad {
    my ($fecha_nac) = @_;
    return "N/A" unless $fecha_nac && $fecha_nac =~ /^(\d{4})-(\d{2})-(\d{2})$/;
    my ($a_nac, $m_nac, $d_nac) = ($1, $2, $3);
    my ($sec,$min,$hour,$mday,$mon,$year,$wday,$yday,$isdst) = localtime(time);
    $year += 1900;
    $mon += 1;
    my $edad = $year - $a_nac;
    if ($mon < $m_nac || ($mon == $m_nac && $mday < $d_nac)) {
        $edad--;
    }
    return $edad;
}

if ($accion eq 'get_perfil') {
    my $registros = leer_tabla('../dat/pacientes.dat', '\|');
    my $perfil;
    foreach my $p (@$registros) {
        if ($p->[0] && $p->[0] eq $id_paciente) {
            my $tenant_pac = $p->[13] // '';
            my ($org_pac, $suc_pac) = split(/:/, $tenant_pac);
            my $mi_org = $sd->{id_empresa} || 'X';
            my $mi_sucursal = $sd->{id_sucursal} // 0;
            my $role = $sd->{role};
            my $id_medico = $sd->{id_medico};
            
            my $acceso_permitido = 0;
            if ($role eq 'Administrador Global') {
                $acceso_permitido = 1;
            } elsif ($org_pac && $org_pac eq $mi_org) {
                # Si el paciente pertenece a esta organización, todos los de la org pueden verlo
                # (Admin Org, Médico, Recepción, etc)
                $acceso_permitido = 1;
            } elsif (!$org_pac) {
                # Paciente legado sin org
                if ($role =~ /Administrador Organizacion|Soporte/i) {
                    $acceso_permitido = 1;
                } elsif ($role eq 'Medico' && $p->[1] eq $id_medico) {
                    $acceso_permitido = 1;
                }
            }
            
            unless ($acceso_permitido) {
                print "Content-Type: application/json; charset=UTF-8\n\n";
                print JSON::PP->new->utf8(0)->encode({ok => 0, msg => "Acceso denegado"});
                exit;
            }
            $perfil = {
                id => $p->[0],
                id_medico => $p->[1],
                nombre => $p->[2],
                rfc => $p->[3],
                curp => $p->[4],
                correo => $p->[5] || 'No registrado',
                fecha_nac => $p->[6],
                edad => calcular_edad($p->[6]),
                sexo => $p->[7],
                ocupacion => $p->[8],
                estado_civil => $p->[9],
                nacionalidad => $p->[10],
                tipo_sangre => $p->[11] || 'No definido',
                telefono => $p->[12] || 'No registrado',
                tutor => '',
                antecedentes => {}
            };

            # Cargar tutor y antecedentes desde pacientes_antecedentes.dat
            my $ant_file = '../dat/pacientes_antecedentes.dat';
            if (-e $ant_file && open(my $fha, '<:encoding(UTF-8)', $ant_file)) {
                while (my $aline = <$fha>) {
                    chomp $aline;
                    next if $aline =~ /^\s*$/;
                    my @av = split /\|/, $aline, -1;
                    if (@av >= 3 && $av[0] eq $id_paciente) {
                        $perfil->{tutor} = $av[1] || '';
                        my $json_raw = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : $av[2];
                        eval {
                            $perfil->{antecedentes} = JSON::PP->new->decode($json_raw);
                        } || eval {
                            $perfil->{antecedentes} = JSON::PP->new->utf8(1)->decode($json_raw);
                        };
                        if (ref $perfil->{antecedentes} eq 'HASH') {
                            $perfil->{dependencia}         = $perfil->{antecedentes}->{dependencia} // '';
                            $perfil->{id_dependencia}      = $perfil->{antecedentes}->{id_dependencia} // '';
                            $perfil->{num_empleado_estado} = $perfil->{antecedentes}->{num_empleado_estado} // '';
                            $perfil->{relacion_municipio}  = $perfil->{antecedentes}->{relacion_municipio} // '';
                        }
                        last;
                    }
                }
                close $fha;
            }

            # Cargar domicilio desde pacientes_domicilio.dat
            my $dom_file = '../dat/pacientes_domicilio.dat';
            $perfil->{domicilio} = {
                cp => '', entidad => '', municipio => '', colonia => '', calle => '', num_ext => '', num_int => ''
            };
            if (-e $dom_file && open(my $fhd, '<:encoding(UTF-8)', $dom_file)) {
                while (my $dline = <$fhd>) {
                    chomp $dline;
                    next if $dline =~ /^\s*$/ || $dline =~ /^ID_PACIENTE/i;
                    my @dv = split /\|/, $dline, -1;
                    if (@dv >= 8 && $dv[0] eq $id_paciente) {
                        $perfil->{domicilio} = {
                            cp        => $dv[1] // '',
                            entidad   => $dv[2] // '',
                            municipio => $dv[3] // '',
                            colonia   => $dv[4] // '',
                            calle     => $dv[5] // '',
                            num_ext   => $dv[6] // '',
                            num_int   => $dv[7] // ''
                        };
                        last;
                    }
                }
                close $fhd;
            }

            last;
        }
    }
    
    if ($perfil) {
        # Cargar métricas financieras
        my ($saldo_total, $cargos_sum, $abonos_sum) = (0, 0, 0);
        my $ec_file = '../dat/estado_cuenta.dat';
        if (-e $ec_file) {
            open(my $fh, "<:encoding(UTF-8)", $ec_file); <$fh>;
            while (my $line = <$fh>) {
                chomp $line;
                my @v = split /\|/, $line;
                if (@v >= 11 && $v[2] eq $id_paciente) {
                    my $tot = $v[7] + 0;
                    my $tipo = $v[3] || '';
                    my $notas = $v[10] || '';
                    my $is_cotizacion = ($tipo =~ /Cargo/i && $notas =~ /Presupuesto|Cotizacion/i) ? 1 : 0;
                    
                    if ($is_cotizacion) {
                        # Cargo legado tipo presupuesto — excluir del balance real
                    } elsif ($tipo =~ /Cargo/i) { $saldo_total += $tot; $cargos_sum += $tot; }
                    else { $saldo_total -= $tot; $abonos_sum += $tot; }
                }
            }
            close $fh;
        }
        $perfil->{saldo} = $saldo_total;
        $perfil->{cargos} = $cargos_sum;
        $perfil->{abonos} = $abonos_sum;
        # Cotizaciones desde cotizaciones.dat (fuente canónica)
        my $cot_file_path = '../dat/cotizaciones.dat';
        my $cotizaciones_sum = 0;
        if (-e $cot_file_path) {
            open(my $fhc, '<:encoding(UTF-8)', $cot_file_path);
            <$fhc>; # saltar cabecera
            while (my $cline = <$fhc>) {
                chomp $cline;
                next if $cline =~ /^\s*$/;
                my @cv = split /\|/, $cline, -1;
                # ID_COT|ID_PACIENTE|NOMBRE|TOTAL|FECHA|ID_MEDICO|ESTADO
                next unless @cv >= 4;
                my $estado_cot = $cv[6] // 'Pendiente';
                next if $estado_cot =~ /Convertida|Cerrada/i;
                if ($cv[1] eq $id_paciente) {
                    $cotizaciones_sum += ($cv[3] + 0);
                }
            }
            close $fhc;
        }
        $perfil->{cotizaciones} = $cotizaciones_sum;

        # Obtener Historial Médico
        my $citas_db = leer_tabla('../dat/citas.dat', '\|');
        my @historial;
        foreach my $c (@$citas_db) {
            next if @$c < 9;
            if ($c->[2] eq $id_paciente) {
                my @partes_fecha = split(/-/, $c->[3]);
                my $fecha_corta = "N/A";
                if (@partes_fecha == 3) {
                    my @meses = qw(ENE FEB MAR ABR MAY JUN JUL AGO SEP OCT NOV DIC);
                    my $mes = $meses[$partes_fecha[1] - 1];
                    $fecha_corta = $partes_fecha[2] . "<br/>" . $mes;
                }

                push @historial, {
                    id_cita => $c->[0],
                    fecha_real => $c->[3],
                    fecha_corta => $fecha_corta,
                    hora => $c->[4],
                    motivo => $c->[6],
                    estado => $c->[8],
                    notas => $c->[7]
                };
            }
        }
        
        # Sort descendente
        @historial = sort { $b->{fecha_real} cmp $a->{fecha_real} } @historial;

        print "Content-Type: application/json; charset=UTF-8\n\n";
        binmode STDOUT, ":raw";
        print JSON::PP->new->utf8(1)->encode({ok => 1, perfil => $perfil, historial => \@historial});
        exit;
    } else {
        print "Content-Type: application/json; charset=UTF-8\n\n";
        binmode STDOUT, ":raw";
        print JSON::PP->new->utf8(1)->encode({ok => 0, msg => "Paciente no encontrado"});
        exit;
    }
}

print "Content-Type: application/json; charset=UTF-8\n\n";
binmode STDOUT, ":raw";
print JSON::PP->new->utf8(1)->encode({ok => 0, msg => "Acción inválida"});
exit;
