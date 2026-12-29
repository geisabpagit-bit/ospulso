#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON;
use File::Spec;
use FindBin;
use lib $FindBin::Bin . '/..';
require "$FindBin::Bin/../auth/check_session.pl";
use utils::db_manager qw(leer_tabla);
use utils::pacientes_repo qw(leer_pacientes_para_sesion);
use utils::finanzas_control_utils qw(
    reparar_utf8
    es_categoria_reembolso_control
    es_origen_caja_fisica
    clasificar_recibo_deposito_control
    construir_indice_reembolsos_control
    normalizar_folio_corto
);

my $q = CGI->new;
print $q->header(-type => 'application/json', -charset => 'UTF-8');

my $session_data = check_session();

# 1. Validar RBAC
if (!$session_data->{session_ok} || $session_data->{role} !~ /Administrador|Caja|Recepcionista|Director|Medico/i) {
    print encode_json({ error => 1, msg => 'Acceso denegado. Se requiere perfil financiero autorizado.' });
    exit;
}

# 2. Leer Parámetros
my ($sec,$min,$hour,$mday,$mon,$year) = localtime();
my $hoy_fecha = sprintf("%04d-%02d-%02d", $year+1900, $mon+1, $mday);

my $f_inicio = $q->param('f_inicio') || $hoy_fecha;
my $f_fin    = $q->param('f_fin')    || $hoy_fecha;

# 3. Datos de la Organización
my $dat_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat');
my $id_empresa = $session_data->{id_empresa} // '';

# Obtener datos del negocio, logo y dirección estructurada de sucursal
my $negocio_nombre = 'Sucursal Clínica';
my $negocio_domicilio = '';
my $negocio_logo_url = '';
my $org_clues = '';

my %neg_map = ();
my $negocios_file = File::Spec->catfile($dat_dir, 'negocios.dat');
if (-e $negocios_file && open(my $fhn, '<:encoding(UTF-8)', $negocios_file)) {
    my $hn = <$fhn>;
    while (my $ln = <$fhn>) {
        chomp $ln;
        my @n = split /\|/, $ln, -1;
        $neg_map{$n[0]} = \@n;
    }
    close $fhn;
}

if ($id_empresa && $neg_map{$id_empresa}) {
    my $n = $neg_map{$id_empresa};
    $negocio_nombre    = $n->[1] // '';
    $negocio_domicilio = ($n->[3] // '') . ', ' . ($n->[4] // '') . ', ' . ($n->[7] // '') . ', ' . ($n->[8] // '');
    $negocio_logo_url  = $n->[9] // '';
    my $clue_val = $n->[18] // '';
    $clue_val =~ s/^\s+|\s+$//g;
    # Si la sucursal no tiene CLUE propia, heredar de la matriz (id_padre = n[2])
    if (!$clue_val && $n->[2] && $neg_map{$n->[2]}) {
        $clue_val = $neg_map{$n->[2]}->[18] // '';
        $clue_val =~ s/^\s+|\s+$//g;
    }
    $org_clues = $clue_val;
}

if (!$org_clues) {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
    $org_clues = catalogo_org_utils::resolver_clue_empresa($id_empresa) || 'QTSMP000116';
}

# Resolver logo_url
my $uploads_dir = File::Spec->catdir($FindBin::Bin, '..', 'uploads');
if ($org_clues && -e File::Spec->catfile($uploads_dir, 'logos', "logo_${org_clues}.jpg")) {
    $negocio_logo_url = "../uploads/logos/logo_${org_clues}.jpg";
} elsif ($org_clues && -e File::Spec->catfile($dat_dir, 'logos', "logo_${org_clues}.jpg")) {
    $negocio_logo_url = "../dat/logos/logo_${org_clues}.jpg";
} elsif ($org_clues eq 'QTSMP000116') {
    $negocio_logo_url = "../uploads/logos/logo_${org_clues}.jpg";
} elsif ($negocio_logo_url) {
    $negocio_logo_url = "../$negocio_logo_url" unless $negocio_logo_url =~ /^\.\.\//;
}

# Dirección estructurada de la sucursal (Idéntica a api/imprimir_recibo_caja.pl)
my $clue_encontrada = 0;
my ($pie_calle_no, $pie_colonia, $pie_municipio, $pie_entidad, $pie_telefono, $pie_cp) = ('', '', '', '', '', '');

if ($org_clues) {
    my $cat_clues_file = File::Spec->catfile($dat_dir, 'catalogosOF', 'CAT_CLUES.dat');
    if (-e $cat_clues_file && open(my $fh_clue, '<:encoding(UTF-8)', $cat_clues_file)) {
        <$fh_clue>;
        while (my $line = <$fh_clue>) {
            chomp $line;
            next unless $line;
            my @c = split /\|/, $line, -1;
            if (@c > 32 && $c[0] eq $org_clues) {
                my $vialidad_tipo = $c[20] // '';
                my $vialidad_nom  = $c[21] // '';
                my $num_ext       = $c[22] // '';
                
                my $dir_calle = join(' ', grep { $_ ne '' } ($vialidad_tipo, $vialidad_nom, $num_ext));
                $pie_calle_no  = $dir_calle || ($c[28] // '');
                $pie_colonia   = $c[26] || $c[8] || '';
                $pie_municipio = $c[6] // '';
                $pie_entidad   = $c[4] // '';
                $pie_telefono  = $c[32] // '';
                $pie_cp        = $c[27] // '';
                
                $clue_encontrada = 1;
                last;
            }
        }
        close $fh_clue;
    }
}

if (!$clue_encontrada && $id_empresa && -e $negocios_file && open(my $fn_suc, '<:encoding(UTF-8)', $negocios_file)) {
    <$fn_suc>;
    while (my $line = <$fn_suc>) {
        chomp $line;
        my @n = split /\|/, $line, -1;
        if ($n[0] eq $id_empresa) {
            $pie_calle_no  = $n[6] // '';
            $pie_colonia   = $n[17] // '';
            $pie_municipio = $n[16] // '';
            $pie_entidad   = $n[15] // '';
            $pie_telefono  = $n[7] // '';
            $pie_cp        = $n[14] // '';
            last;
        }
    }
    close $fn_suc;
}

foreach ($pie_calle_no, $pie_colonia, $pie_municipio, $pie_entidad, $pie_telefono, $pie_cp) {
    s/[\(\)]//g;
    s/^\s+|\s+$//g;
}

my @pie_partes;
push @pie_partes, $pie_calle_no        if $pie_calle_no ne '';
push @pie_partes, $pie_colonia         if $pie_colonia ne '';
push @pie_partes, $pie_municipio       if $pie_municipio ne '';
push @pie_partes, $pie_entidad         if $pie_entidad ne '';
push @pie_partes, "Tel. $pie_telefono" if $pie_telefono ne '';
push @pie_partes, "C.P. $pie_cp"       if $pie_cp ne '';

my $direccion_sucursal = join(", ", @pie_partes) || $negocio_domicilio || 'Dirección de sucursal no registrada';

# Responsable de la persona con sesión activa
my $responsable_login = $session_data->{usuario} // 'Responsable de Caja';

# Fecha y hora larga de generación
my @dias_es = qw(Domingo Lunes Martes Miércoles Jueves Viernes Sábado);
my @meses_es = qw(Enero Febrero Marzo Abril Mayo Junio Julio Agosto Septiembre Octubre Noviembre Diciembre);
my ($s_c, $m_c, $h_c, $mday_c, $mon_c, $year_c, $wday_c) = localtime();
my $ampm_c = $h_c >= 12 ? 'PM' : 'AM';
my $h12_c = $h_c % 12; $h12_c = 12 if $h12_c == 0;
my $fecha_hora_larga = sprintf("%s %d de %s de %d, %02d:%02d:%02d %s",
    $dias_es[$wday_c], $mday_c, $meses_es[$mon_c], $year_c + 1900, $h12_c, $m_c, $s_c, $ampm_c);

# Diccionario de médicos y usuarios para resolver ID a Nombre
my %medicos = ();
my %items_catalogo = ();
my %usuarios_nombres = ();

# 1. Cargar usuarios del sistema (médicos, recepcionistas y administradores)
my $u_file = File::Spec->catfile($dat_dir, 'usuarios.dat');
if (-e $u_file) {
    my $u_data = leer_tabla($u_file, '!');
    foreach my $u (@$u_data) {
        if ($u->[0]) {
            my $id_u  = $u->[0];
            my $nom_u = $u->[1] || $u->[0];
            my $cor_u = $u->[2] || '';
            $medicos{$id_u}  = $nom_u;
            $medicos{$cor_u} = $nom_u if $cor_u;
            $usuarios_nombres{$id_u}  = $nom_u;
            $usuarios_nombres{$cor_u} = $nom_u if $cor_u;
            $usuarios_nombres{$nom_u} = $nom_u;
        }
    }
}

if ($org_clues) {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
    my $med_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{medicos};
    if (-e $med_file) {
        my $m_data = leer_tabla($med_file);
        foreach my $m (@$m_data) {
            # Índice 2 suele ser el Nombre_Completo en medicos_CLUE.dat
            $medicos{$m->[0]} = $m->[2] || $m->[1] || $m->[0];
        }
    }
    my $it_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{items};
    if (-e $it_file) {
        my $i_data = leer_tabla($it_file);
        foreach my $it (@$i_data) {
            $items_catalogo{$it->[0]} = $it->[3] || '';
        }
    }
}

# Diccionario de pacientes para resolver ID a Nombre (bóveda multitenant)
my %pacientes = ();
my $p_data = leer_pacientes_para_sesion($session_data, dat_dir => $dat_dir);
foreach my $p (@$p_data) {
    $pacientes{$p->[0]} = $p->[2] || $p->[0];
}
if ($org_clues) {
    my $priv_file = File::Spec->catfile($dat_dir, 'catalogos_CLUE', $org_clues, "pacientes_privados_${org_clues}.dat");
    if (-e $priv_file) {
        my $priv_data = leer_tabla($priv_file);
        foreach my $p (@$priv_data) {
            # Índice 1 es NOMBRE_COMPLETO
            $pacientes{$p->[0]} = $p->[1] || $p->[0];
        }
        my %dependencias = ();
        my %empleados = ();

        # Dependencias del Municipio
        my $dep_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{dependencia};
        if (-e $dep_file && open(my $dfh, '<:encoding(UTF-8)', $dep_file)) {
            <$dfh>; # Omitir header
            while (my $line = <$dfh>) {
                chomp $line;
                my @d = split(/!/, $line, -1);
                if (@d >= 2) {
                    $dependencias{$d[0]} = $d[1] // '';
                }
            }
            close($dfh);
        }

        # Empleados Públicos (Estado) para Cuentas por Cobrar
        my $emp_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{empleadosmun};
        if (-e $emp_file && open(my $efh, '<:encoding(UTF-8)', $emp_file)) {
            while (my $line = <$efh>) {
                chomp $line;
                my @f = split(/!/, $line);
                if (scalar(@f) >= 2 && $f[0] ne '$c_clinumempleado') {
                    my $num_emp = $f[0];
                    my $nombre_emp = $f[1] || '';
                    my $tipo_emp = $f[2] || '';
                    my $id_dep = $f[4] || '';

                    if ($tipo_emp eq 'Empleado' || !exists $empleados{$num_emp}) {
                        $empleados{$num_emp} = {
                            num        => $num_emp,
                            nombre     => $nombre_emp,
                            id_dep     => $id_dep,
                            dep_nombre => $dependencias{$id_dep} || ''
                        };
                    }

                    my $key = 'EMP-' . $num_emp;
                    if (!exists $pacientes{$key}) {
                        $pacientes{$key} = $nombre_emp;
                    }
                }
            }
            close($efh);
        }
    }
}

sub resolver_nombre_medico_recibo {
    my ($id_med, $items_raw) = @_;
    my $nombre_med = '';

    # 1. Extraer directamente de items_json si viene explícito 'medico' o 'nombre_medico' en el objeto del carrito
    if ($items_raw && $items_raw ne '[]') {
        eval {
            my $its = decode_json($items_raw);
            if (ref($its) eq 'ARRAY') {
                foreach my $it (@$its) {
                    if ($it->{medico} || $it->{nombre_medico}) {
                        $nombre_med = uc($it->{medico} || $it->{nombre_medico});
                        last;
                    }
                    my $conc = $it->{concepto} || $it->{nombre} || $it->{descripcion} || '';
                    if ($conc =~ /CONSULTA\s+([^-]+)\s+-\s+(.+)/i) {
                        my $cand = $2;
                        $cand =~ s/\s*\(.*?\)//g;
                        $cand =~ s/^\s+|\s+$//g;
                        $nombre_med = uc($cand);
                        last;
                    } elsif ($conc =~ /-\s*(DRA?\.?\s+[^-\(\)]+)/i) {
                        my $cand = $1;
                        $cand =~ s/\s*\(.*?\)//g;
                        $cand =~ s/^\s+|\s+$//g;
                        $nombre_med = uc($cand);
                        last;
                    }
                }
            }
        };
    }

    # 2. Si $id_med es un ID_ITEM de catalogo_items_${clues}.dat (Caja Rápida)
    if ((!$nombre_med || $nombre_med eq "NO ESPECIFICADO" || $nombre_med =~ /^\d+$/) && $id_med && exists $items_catalogo{$id_med}) {
        my $conc = $items_catalogo{$id_med} || '';
        if ($conc =~ /CONSULTA\s+([^-]+)\s+-\s+(.+)/i) {
            my $cand = $2;
            $cand =~ s/\s*\(.*?\)//g;
            $cand =~ s/^\s+|\s+$//g;
            $nombre_med = uc($cand);
        } elsif ($conc =~ /-\s*(.+)$/) {
            my $cand = $1;
            $cand =~ s/\s*\(.*?\)//g;
            $cand =~ s/^\s+|\s+$//g;
            $nombre_med = uc($cand);
        }
    }

    # 3. Si no es ítem de catálogo ni del carrito, buscar en plantilla de médicos (Citas de Agenda)
    if ((!$nombre_med || $nombre_med eq "NO ESPECIFICADO" || $nombre_med =~ /^\d+$/) && $id_med && exists $medicos{$id_med}) {
        $nombre_med = uc($medicos{$id_med});
    }

    if (!$nombre_med && $id_med && $id_med !~ /^\d+$/) {
        $nombre_med = uc($id_med);
    }

    $nombre_med ||= 'N/D';
    $nombre_med =~ s/^\s+|\s+$//g;
    return $nombre_med;
}

sub resolver_concepto_recibo {
    my ($concepto_hdr, $items_raw) = @_;
    my @conceptos = ();
    if ($items_raw && $items_raw ne '[]') {
        eval {
            my $its = decode_json($items_raw);
            if (ref($its) eq 'ARRAY') {
                foreach my $it (@$its) {
                    my $c = $it->{concepto} || $it->{nombre} || $it->{descripcion} || '';
                    if ($c) {
                        $c =~ s/^\s+|\s+$//g;
                        push @conceptos, $c;
                    }
                }
            }
        };
    }
    my $res = join(" / ", @conceptos);
    if (!$res || $res =~ /^\s*$/) {
        $res = $concepto_hdr || '';
        $res =~ s/Paciente:\s*[^\|]+//i;
        $res =~ s/^\s*\|+\s*|\s*\|+\s*$//g;
        $res =~ s/^\s+|\s+$//g;
    }
    return $res || 'Servicio General';
}

# 4. Procesar Ingresos (Recibos Privados) segregando Depósitos de Control (Ingresos Temporales Aislados)
my $archivo_ingresos = File::Spec->catfile($dat_dir, 'folios_recibos_privados.dat');
my @ingresos_filtrados = ();
my @depositos_control_filtrados = ();
my $total_ingresos = 0;
my $total_depositos_control = 0;
my $total_depositos_efectivo = 0;
my $total_depositos_tarjeta = 0;
my $total_depositos_otros = 0;
my %monto_deposito_rec_map = ();

my $es_admin_global_cc = (($session_data->{role} // '') eq 'Administrador Global') ? 1 : 0;
my $target_org_cc = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';

if (-e $archivo_ingresos) {
    my $ing_data = leer_tabla($archivo_ingresos);
    # Pre-mapa de montos de depósitos de control históricos para índice de compensación exacto
    foreach my $f (@$ing_data) {
        my $id_neg = $f->[2] // ''; $id_neg =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global_cc) {
            next if $id_neg ne $id_empresa;
        }
        next if (($f->[14] // '') =~ /Cancelado/i);
        my $cls_pre = clasificar_recibo_deposito_control($f->[12] // '', $f->[13] // '', $f->[9] || 0);
        if ($cls_pre->{es_deposito_control} && $cls_pre->{monto_control} > 0) {
            my $fc = normalizar_folio_corto($f->[1] // '');
            $monto_deposito_rec_map{$fc} = $cls_pre->{monto_control} if $fc ne '';
        }
    }

    my $idx_reemb_cc = construir_indice_reembolsos_control(
        dat_dir          => $dat_dir,
        id_empresa       => $target_org_cc,
        es_admin_global  => $es_admin_global_cc,
        monto_recibo_map => \%monto_deposito_rec_map
    );

    foreach my $f (@$ing_data) {
        my $id_negocio = $f->[2] // '';
        $id_negocio =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global_cc) {
            next if $id_negocio ne $id_empresa;
        }

        # Filtro RBAC Recepcionista / Medico
        my $elaborado_por = $f->[11] || '';
        if ($session_data->{role} eq 'Recepcionista') {
            my $mi_user = $session_data->{usuario};
            my $mi_uid = $session_data->{uid};
            my $mi_nombre = $session_data->{nombre_completo} || $medicos{$mi_user} || $mi_user;
            next unless ($elaborado_por eq $mi_user || $elaborado_por eq $mi_nombre || $elaborado_por eq $mi_uid);
        } elsif ($session_data->{role} eq 'Medico') {
            my $mi_med = $session_data->{id_medico};
            my $mi_user = $session_data->{usuario};
            my $id_med = $f->[15] || '';
            next unless (($mi_med && $id_med eq $mi_med) || ($mi_user && $elaborado_por eq $mi_user));
        }

        my $fecha = $f->[6] || '';
        my $estatus = $f->[14] || '';
        my $is_cancelado = ($estatus =~ /Cancelado/i) ? 1 : 0;

        # Filtro de fechas (YYYY-MM-DD string comp)
        if ($fecha ge $f_inicio && $fecha le $f_fin) {
            my $abono = $f->[9] || 0;
            $abono =~ s/[^\d\.]//g; # limpiar
            $abono = ($abono eq '') ? 0 : ($abono + 0);

            # Resolver nombre del médico
            my $id_med = $f->[15] || '';
            my $items_raw = $f->[13] || '';
            my $nombre_med = resolver_nombre_medico_recibo($id_med, $items_raw);

            # Simplificar Folio (Extraer el último segmento)
            my $folio_raw = $f->[1] || '';
            my $folio_corto = normalizar_folio_corto($folio_raw) || $folio_raw;

            # Resolver nombre del paciente
            my $id_pac = $f->[5] || '';
            my $nombre_pac = ($id_pac eq 'PAC-GENERICO') ? 'Público General' : ($pacientes{$id_pac} || $id_pac || 'Público General');
            if (($nombre_pac eq 'Público General' || $nombre_pac =~ /^PAC-/) && $f->[12] && $f->[12] =~ /Paciente:\s*([^\|]+)/i) {
                my $cand = $1;
                $cand =~ s/^\s+|\s+$//g;
                $nombre_pac = $cand if $cand;
            }

            # Determinar origen del recibo privado
            my $id_consulta = $f->[4] || '';
            my $origen = 'Caja Rápida';
            if ($id_consulta =~ /^CONS-/ || ($id_pac !~ /^PRIV-/ && $id_consulta && $id_consulta ne $folio_raw && $id_consulta ne $folio_corto)) {
                $origen = 'Consulta Médica';
            }

            my $concepto_rec = resolver_concepto_recibo($f->[12] || '', $items_raw);
            my $hora_reg = $f->[7] || '';
            my $nom_recep = '';
            if ($elaborado_por) {
                $nom_recep = $usuarios_nombres{$elaborado_por} || $medicos{$elaborado_por} || $elaborado_por;
            } else {
                $nom_recep = 'Recepción General';
            }
            my $forma_pago_rec = $f->[10] || 'Efectivo';

            # Clasificación Canónica: Ingreso Operativo vs Depósito de Control (Custodia Temporal)
            my $cls_ctrl = clasificar_recibo_deposito_control($f->[12] || '', $items_raw, $abono);

            if ($cls_ctrl->{es_deposito_control}) {
                my $m_ctrl = $cls_ctrl->{monto_control};
                if (!$is_cancelado) {
                    $total_depositos_control += $m_ctrl;
                    my $fp_l = lc($forma_pago_rec);
                    if ($fp_l =~ /efectivo/) {
                        $total_depositos_efectivo += $m_ctrl;
                    } elsif ($fp_l =~ /tarjeta/) {
                        $total_depositos_tarjeta += $m_ctrl;
                    } else {
                        $total_depositos_otros += $m_ctrl;
                    }
                }
                my $r_info = $idx_reemb_cc->{$folio_corto};
                my $ya_dev = $r_info ? ($r_info->{monto_reembolsado} + 0) : 0;
                my $saldo_p = $m_ctrl - $ya_dev;
                $saldo_p = 0 if $saldo_p < 0.005;
                my $est_custodia = $is_cancelado ? 'CANCELADO' : ($saldo_p <= 0.009 ? 'COMPENSADO' : ($ya_dev > 0.009 ? 'PARCIAL' : 'PENDIENTE'));

                push @depositos_control_filtrados, {
                    folio              => $folio_corto,
                    folio_raw          => $folio_raw,
                    fecha              => $fecha . ' ' . $hora_reg,
                    hora               => $hora_reg,
                    paciente           => reparar_utf8($nombre_pac),
                    habitacion         => reparar_utf8($cls_ctrl->{habitacion}),
                    concepto           => reparar_utf8($cls_ctrl->{detalle} || $concepto_rec),
                    forma_pago         => reparar_utf8($forma_pago_rec),
                    monto              => $m_ctrl,
                    monto_reembolsado  => sprintf("%.2f", $ya_dev) + 0,
                    saldo_pendiente    => sprintf("%.2f", $saldo_p) + 0,
                    estatus            => $is_cancelado ? 'Cancelado' : 'Activo',
                    estatus_custodia   => $est_custodia,
                    gastos_vinculados  => $r_info ? $r_info->{gastos} : [],
                    recepcionista      => reparar_utf8($nom_recep),
                    recepcionista_user => $elaborado_por,
                    es_mixto           => $cls_ctrl->{es_mixto}
                };
            }

            # Incluir en Ingresos Operativos si NO es depósito de control puro (o su porción operativa si es mixto)
            if (!$cls_ctrl->{es_deposito_control} || $cls_ctrl->{es_mixto}) {
                my $m_op = $cls_ctrl->{es_deposito_control} ? $cls_ctrl->{monto_operativo} : $abono;
                if (!$is_cancelado) {
                    $total_ingresos += $m_op;
                }
                push @ingresos_filtrados, {
                    folio              => $folio_corto,
                    folio_raw          => $folio_raw,
                    fecha              => $fecha . ' ' . $hora_reg,
                    hora               => $hora_reg,
                    origen             => $origen,
                    paciente           => reparar_utf8($nombre_pac),
                    medico             => reparar_utf8($nombre_med),
                    concepto           => reparar_utf8($concepto_rec),
                    forma_pago         => reparar_utf8($forma_pago_rec),
                    monto              => $m_op,
                    estatus            => $is_cancelado ? 'Cancelado' : 'Activo',
                    motivo             => $is_cancelado ? reparar_utf8($f->[16] || $f->[15] || 'Sin motivo registrado') : '',
                    recepcionista      => reparar_utf8($nom_recep),
                    recepcionista_user => $elaborado_por
                };
            }
        }
    }
}

# 4.5. Procesar Cuentas por Cobrar (Recibos Públicos)
my $archivo_publicos = File::Spec->catfile($dat_dir, 'folios_recibos_publicos.dat');
my @cxc_filtrados = ();
my $total_cxc = 0;

# Indexar ALIAS de pacientes desde estado_cuenta.dat verificando coincidencia por empleado
my %pacientes_edc = ();
my %pacientes_edc_folio = ();
my $edc_file = File::Spec->catfile($dat_dir, 'estado_cuenta.dat');
if (-e $edc_file && open(my $fhe, '<:encoding(UTF-8)', $edc_file)) {
    my $he = <$fhe>;
    while (my $le = <$fhe>) {
        $le =~ s/\r//g;
        chomp $le;
        my @e = split /\|/, $le, -1;
        next if ($e[3] && $e[3] =~ /Cancelac/i) || ($e[4] && $e[4] =~ /Cancelac/i);
        my $id_os = $e[0] // '';
        my $id_mov = $e[1] // '';
        my $id_pac_edc = $e[2] // '';
        my $num_emp_edc = '';
        if ($id_pac_edc =~ /^EMP-(.+)/) { $num_emp_edc = $1; }
        
        my $nom_edc = '';
        if ($le =~ /Paciente:\s*([^\|]+)/i) {
            $nom_edc = $1;
            $nom_edc =~ s/^\s+|\s+$//g;
        } elsif (defined $e[-1] && $e[-1] ne '' && $e[-1] !~ /^(?:Cargo|Abono|Metodo:|Cobrado)/i) {
            $nom_edc = $e[-1];
            $nom_edc =~ s/^\s+|\s+$//g;
        } elsif (defined $e[11] && $e[11] ne '') {
            $nom_edc = $e[11];
            $nom_edc =~ s/.*Paciente:\s*//i;
            $nom_edc =~ s/^\s+|\s+$//g;
        }
        
        if ($nom_edc && $nom_edc !~ /^Metodo:/i) {
            if ($id_os) {
                if ($num_emp_edc) {
                    $pacientes_edc{$id_os . '_' . $num_emp_edc} = $nom_edc;
                    $pacientes_edc_folio{$id_os} = { nombre => $nom_edc, num_emp => $num_emp_edc };
                } else {
                    $pacientes_edc_folio{$id_os} = { nombre => $nom_edc, num_emp => '' };
                }
            }
            if ($id_mov) {
                if ($num_emp_edc) {
                    $pacientes_edc{$id_mov . '_' . $num_emp_edc} = $nom_edc;
                    $pacientes_edc_folio{$id_mov} = { nombre => $nom_edc, num_emp => $num_emp_edc };
                } else {
                    $pacientes_edc_folio{$id_mov} = { nombre => $nom_edc, num_emp => '' };
                }
            }
        }
    }
    close($fhe);
}

# Definir variables de contexto para CxC (Trabajadores y Dependencias)
my %dependencias = ();
my %empleados = ();
my %beneficiarios_por_emp = ();
my %bens_info = ();
if ($org_clues) {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
    my $dep_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{dependencia};
    if (-e $dep_file && open(my $dfh, '<:encoding(UTF-8)', $dep_file)) {
        <$dfh>;
        while (my $line = <$dfh>) {
            chomp $line;
            my @d = split(/!/, $line, -1);
            if (@d >= 2) { $dependencias{$d[0]} = $d[1] // ''; }
        }
        close($dfh);
    }
    my $emp_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{empleadosmun};
    if (-e $emp_file && open(my $efh, '<:encoding(UTF-8)', $emp_file)) {
        while (my $line = <$efh>) {
            chomp $line;
            my @f = split(/!/, $line);
            if (scalar(@f) >= 2 && $f[0] ne '$c_clinumempleado') {
                my $num_emp = $f[0];
                my $nom_emp = $f[1] || '';
                my $rel_emp = $f[2] || '';
                my $id_dep  = $f[4] || '';

                # Preservar al TRABAJADOR TITULAR (Relación == Empleado)
                if ($rel_emp eq 'Empleado' || !exists $empleados{$num_emp}) {
                    $empleados{$num_emp} = {
                        num        => $num_emp,
                        nombre     => $nom_emp,
                        dep_nombre => $dependencias{$id_dep} || ''
                    };
                }
                if ($rel_emp eq 'Beneficiario' && $nom_emp) {
                    push @{$beneficiarios_por_emp{$num_emp}}, $nom_emp;
                    push @{$bens_info{$num_emp}}, {
                        nombre      => $nom_emp,
                        parentesco  => $f[9] || '',
                        parentesco2 => $f[10] || ''
                    };
                }
            }
        }
        close($efh);
    }
}

if (-e $archivo_publicos) {
    my $pub_data = leer_tabla($archivo_publicos);
    foreach my $f (@$pub_data) {
        my $id_negocio = $f->[2] // '';
        $id_negocio =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && $session_data->{role} ne 'Administrador Global') {
            next if $id_negocio ne $id_empresa;
        }

        # Desempaquetado tolerante a columnas desplazadas por pipes en concepto
        my ($items_raw, $estatus, $id_med, $concepto_raw);
        if ($f->[13] && $f->[13] =~ /^\s*\[/) {
            $items_raw    = $f->[13];
            $estatus      = $f->[14] || '';
            $id_med       = $f->[15] || '';
            $concepto_raw = $f->[12] || '';
        } elsif ($f->[14] && $f->[14] =~ /^\s*\[/) {
            # Desplazamiento por pipe en concepto
            $items_raw    = $f->[14];
            $estatus      = $f->[15] || '';
            $id_med       = $f->[16] || '';
            $concepto_raw = ($f->[12] || '') . ' - ' . ($f->[13] || '');
        } else {
            $items_raw    = $f->[13] || '';
            $estatus      = $f->[14] || '';
            $id_med       = $f->[15] || '';
            $concepto_raw = $f->[12] || '';
        }

        # Filtro RBAC Recepcionista / Medico
        my $elaborado_por = $f->[11] || '';
        if ($session_data->{role} eq 'Recepcionista') {
            my $mi_user = $session_data->{usuario};
            my $mi_uid = $session_data->{uid};
            my $mi_nombre = $session_data->{nombre_completo} || $medicos{$mi_user} || $mi_user;
            next unless ($elaborado_por eq $mi_user || $elaborado_por eq $mi_nombre || $elaborado_por eq $mi_uid);
        } elsif ($session_data->{role} eq 'Medico') {
            my $mi_med = $session_data->{id_medico};
            my $mi_user = $session_data->{usuario};
            next unless (($mi_med && $id_med eq $mi_med) || ($mi_user && $elaborado_por eq $mi_user));
        }

        my $fecha = $f->[6] || '';
        my $is_cancelado = ($estatus =~ /Cancelado/i) ? 1 : 0;
        
        if ($fecha ge $f_inicio && $fecha le $f_fin) {
            my $cargo = $f->[8] || 0;
            $cargo =~ s/[^\d\.]//g;
            my $abono = $f->[9] || 0;
            $abono =~ s/[^\d\.]//g;
            
            # Para Cuentas por Cobrar de Municipio, el importe del servicio es TOTAL_CARGOS (o abono si cargo es 0)
            my $monto_cxc = ($cargo > 0) ? $cargo : ($abono || 0);
            
            if (!$is_cancelado) {
                $total_cxc += $monto_cxc;
            }
            
            my $nombre_med = resolver_nombre_medico_recibo($id_med, $items_raw);

            my $folio_raw = $f->[1] || '';
            my $id_recibo = $f->[0] || '';
            my $id_consulta = $f->[4] || '';

            my $folio_corto = $folio_raw;
            if ($folio_raw =~ /([^-]+)$/) {
                $folio_corto = $1;
                $folio_corto =~ s/^0+//;
            }

            my $id_pac = $f->[5] || '';

            # Extraer número de empleado del ID_PACIENTE
            my $num_emp = '';
            if ($id_pac =~ /^EMP-(.+)/) { $num_emp = $1; } else { $num_emp = $id_pac; }

            # 1. Obtener Nombre del TRABAJADOR TITULAR
            my $trabajador_nom = ($num_emp && $empleados{$num_emp}) ? $empleados{$num_emp}->{nombre} : '';
            my $dep_nom = ($num_emp && $empleados{$num_emp}) ? $empleados{$num_emp}->{dep_nombre} : '';

            # 2. Obtener Nombre del PACIENTE REAL que recibió la consulta/servicio
            my $nombre_pac = '';
            my $id_cons_clean = $id_consulta;
            $id_cons_clean =~ s/^0+// if $id_cons_clean;

            # 2.1 Búsqueda prioritaria y blindada en estado_cuenta.dat verificando coincidencia de empleado
            if ($num_emp && $folio_raw && $pacientes_edc{$folio_raw . '_' . $num_emp}) {
                $nombre_pac = $pacientes_edc{$folio_raw . '_' . $num_emp};
            } elsif ($num_emp && $folio_corto && $pacientes_edc{$folio_corto . '_' . $num_emp}) {
                $nombre_pac = $pacientes_edc{$folio_corto . '_' . $num_emp};
            } elsif ($num_emp && $id_recibo && $pacientes_edc{$id_recibo . '_' . $num_emp}) {
                $nombre_pac = $pacientes_edc{$id_recibo . '_' . $num_emp};
            } elsif ($num_emp && $id_consulta && $pacientes_edc{$id_consulta . '_' . $num_emp}) {
                $nombre_pac = $pacientes_edc{$id_consulta . '_' . $num_emp};
            } elsif ($num_emp && $id_cons_clean && $pacientes_edc{$id_cons_clean . '_' . $num_emp}) {
                $nombre_pac = $pacientes_edc{$id_cons_clean . '_' . $num_emp};
            } elsif ($folio_raw && $pacientes_edc_folio{$folio_raw} && (!$pacientes_edc_folio{$folio_raw}->{num_emp} || $pacientes_edc_folio{$folio_raw}->{num_emp} eq $num_emp)) {
                $nombre_pac = $pacientes_edc_folio{$folio_raw}->{nombre};
            } elsif ($folio_corto && $pacientes_edc_folio{$folio_corto} && (!$pacientes_edc_folio{$folio_corto}->{num_emp} || $pacientes_edc_folio{$folio_corto}->{num_emp} eq $num_emp)) {
                $nombre_pac = $pacientes_edc_folio{$folio_corto}->{nombre};
            }

            # 2.2 Búsqueda en columna CONCEPTO de folios_recibos_publicos.dat (Paciente: ...)
            if (!$nombre_pac && $concepto_raw && $concepto_raw =~ /Paciente:\s*([^\|-]+)/i) {
                my $nom = $1;
                $nom =~ s/^\s+|\s+$//g;
                $nombre_pac = $nom if ($nom && $nom !~ /^Metodo:/i);
            }

            # 2.3 Búsqueda de coincidencia textual de beneficiarios del empleado en ítems o concepto
            if (!$nombre_pac && $num_emp && exists $beneficiarios_por_emp{$num_emp}) {
                my $bens = $beneficiarios_por_emp{$num_emp};
                my $texto_busqueda = ($concepto_raw || '') . ' ' . ($items_raw || '');
                foreach my $b (@$bens) {
                    if (index(uc($texto_busqueda), uc($b)) != -1) {
                        $nombre_pac = $b;
                        last;
                    }
                }
            }

            # 2.4 Contexto clínico de especialidad pediátrica (un empleado adulto no consulta pediatría; consulta el beneficiario menor)
            if (!$nombre_pac && $num_emp && (($items_raw && $items_raw =~ /PEDIATR/i) || ($concepto_raw && $concepto_raw =~ /PEDIATR/i))) {
                if ($bens_info{$num_emp}) {
                    for my $bi (@{$bens_info{$num_emp}}) {
                        if (($bi->{parentesco} && $bi->{parentesco} eq '6') || ($bi->{parentesco2} && $bi->{parentesco2} eq '6')) {
                            $nombre_pac = $bi->{nombre};
                            last;
                        }
                    }
                    if (!$nombre_pac && @{$bens_info{$num_emp}} > 0) {
                        $nombre_pac = $bens_info{$num_emp}->[-1]->{nombre};
                    }
                }
            }

            # 2.5 Búsqueda en catálogo de pacientes si no coincide con el trabajador
            if (!$nombre_pac && $pacientes{$id_pac} && $pacientes{$id_pac} ne $trabajador_nom) {
                $nombre_pac = $pacientes{$id_pac};
            }

            # 2.6 Fallback final: Si el paciente fue el trabajador titular
            if (!$nombre_pac || $nombre_pac eq $id_pac || $nombre_pac =~ /^Metodo:/i || $nombre_pac =~ /Desconocido/i) {
                $nombre_pac = $trabajador_nom || ($num_emp ? ("Empleado " . $num_emp) : 'Empleado Estatal');
            }

            my $origen_pub = 'Convenio Municipio';
            if ($id_consulta =~ /^CONS-/) {
                $origen_pub = 'Consulta Municipio';
            }

            my $concepto_cxc = resolver_concepto_recibo($concepto_raw || '', $items_raw);

            my $motivo_cxc = '';
            if ($is_cancelado) {
                $motivo_cxc = ($f->[14] && $f->[14] =~ /^\s*\[/) ? ($f->[17] || $f->[16] || '') : ($f->[16] || $f->[15] || '');
                $motivo_cxc = reparar_utf8($motivo_cxc || 'Sin motivo registrado');
            }

            push @cxc_filtrados, {
                folio             => $folio_corto || $folio_raw,
                folio_raw         => $folio_raw,
                fecha             => $fecha . ' ' . ($f->[7] || ''),
                origen            => $origen_pub,
                paciente          => reparar_utf8($nombre_pac),
                num_empleado      => $num_emp,
                trabajador_nombre => reparar_utf8($trabajador_nom),
                dependencia       => reparar_utf8($dep_nom || 'Municipio'),
                medico            => reparar_utf8($nombre_med),
                concepto          => reparar_utf8($concepto_cxc),
                forma_pago        => reparar_utf8($f->[10] || 'Crédito CxC'),
                monto             => $monto_cxc,
                estatus           => $is_cancelado ? 'Cancelado' : 'Activo',
                motivo            => $motivo_cxc
            };
        }
    }
}

# 5. Procesar Egresos (Gastos Operativos vs Reembolsos de Control + Segregación Caja Física vs Administración)
my $archivo_egresos = File::Spec->catfile($dat_dir, 'gastos.dat');
my @egresos_filtrados = ();
my @reembolsos_control_filtrados = ();
my $total_egresos = 0;
my $total_egresos_caja_fisica = 0;
my $total_egresos_administracion = 0;
my $total_reembolsos_control = 0;
my $total_reembolsos_caja_fisica = 0;
my $total_reembolsos_administracion = 0;

if (-e $archivo_egresos) {
    my @cat = @{ leer_tabla(File::Spec->catfile($dat_dir, 'categorias.dat')) };
    my (%c_map, %c_fb);
    for my $c (@cat) {
        my $biz = $c->[3] // '0'; $biz =~ s/^\s+|\s+$//g;
        $c_fb{$c->[0]} ||= reparar_utf8($c->[1] // '');
        $c_map{$c->[0]} = reparar_utf8($c->[1] // '') if ($es_admin_global_cc || $biz eq $target_org_cc);
    }
    for my $k (keys %c_fb) { $c_map{$k} = $c_fb{$k} unless exists $c_map{$k}; }

    my $od_file = File::Spec->catfile($dat_dir, 'origen_dinero.dat');
    my (%o_map, %o_fb);
    if (-e $od_file) {
        my $od_data = leer_tabla($od_file);
        for my $o (@$od_data) {
            my $biz = $o->[3] // '0'; $biz =~ s/^\s+|\s+$//g;
            $o_fb{$o->[0]} ||= reparar_utf8($o->[1] // '');
            $o_map{$o->[0]} = reparar_utf8($o->[1] // '') if ($es_admin_global_cc || $biz eq $target_org_cc);
        }
        for my $k (keys %o_fb) { $o_map{$k} = $o_fb{$k} unless exists $o_map{$k}; }
    }

    my $egr_data = leer_tabla($archivo_egresos);
    foreach my $f (@$egr_data) {
        my $fecha = $f->[1] || '';
        my ($solo_fecha) = split(/\s+/, $fecha);
        $solo_fecha = '' unless defined $solo_fecha;

        if ($solo_fecha ge $f_inicio && $solo_fecha le $f_fin) {
            # Filtro multi-tenant por ID_NEGOCIO real (columna 11)
            my $g_negocio = $f->[11] // '0';
            $g_negocio =~ s/^\s+|\s+$//g;
            my $creador = $f->[10] // '';
            if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global_cc) {
                next if ($g_negocio ne $id_empresa);
            }

            if ($session_data->{role} eq 'Recepcionista') {
                next unless ($creador eq $session_data->{usuario} || $creador eq $session_data->{uid});
            }

            my $monto = $f->[6] || 0;
            $monto =~ s/[^\d\.]//g; # limpiar
            $monto = ($monto eq '') ? 0 : ($monto + 0);

            my $id_cat = $f->[2] || '';
            my $cat_nombre = $c_map{$id_cat} || 'Gasto Operativo';
            my $concepto = reparar_utf8($f->[5] || '');
            my $proveedor = reparar_utf8($f->[7] || '');
            my $id_origen = $f->[9] // '';
            $id_origen =~ s/^\s+|\s+$//g;
            my $origen_nombre = $id_origen ? ($o_map{$id_origen} || 'Desconocido') : 'No Especificado';
            my $es_caja = es_origen_caja_fisica($origen_nombre);
            my $rec_asc = $f->[14] // '';

            my $row_obj = {
                folio             => $f->[0],
                folio_egr         => ($f->[0] =~ /^\d+$/) ? sprintf("EGR-%05d", $f->[0]) : "EGR-$f->[0]",
                fecha             => $fecha,
                categoria         => $cat_nombre,
                responsable       => $proveedor || 'N/A',
                concepto          => $concepto,
                monto             => $monto,
                id_origen         => $id_origen,
                origen_nombre     => $origen_nombre,
                es_caja_fisica    => $es_caja,
                recibos_asociados => $rec_asc
            };

            if (es_categoria_reembolso_control($cat_nombre)) {
                $total_reembolsos_control += $monto;
                if ($es_caja) {
                    $total_reembolsos_caja_fisica += $monto;
                } else {
                    $total_reembolsos_administracion += $monto;
                }
                push @reembolsos_control_filtrados, $row_obj;
            } else {
                $total_egresos += $monto;
                if ($es_caja) {
                    $total_egresos_caja_fisica += $monto;
                } else {
                    $total_egresos_administracion += $monto;
                }
                push @egresos_filtrados, $row_obj;
            }
        }
    }
}

# 6. Responder JSON
print encode_json({
    ok                              => JSON::true,
    ingresos                        => \@ingresos_filtrados,
    egresos                         => \@egresos_filtrados,
    cxc                             => \@cxc_filtrados,
    depositos_control               => \@depositos_control_filtrados,
    reembolsos_control              => \@reembolsos_control_filtrados,
    total_ingresos                  => $total_ingresos,
    total_egresos                   => $total_egresos,
    total_egresos_caja_fisica       => $total_egresos_caja_fisica,
    total_egresos_administracion    => $total_egresos_administracion,
    total_depositos_control         => $total_depositos_control,
    total_depositos_efectivo        => $total_depositos_efectivo,
    total_depositos_tarjeta         => $total_depositos_tarjeta,
    total_depositos_otros           => $total_depositos_otros,
    total_reembolsos_control        => $total_reembolsos_control,
    total_reembolsos_caja_fisica    => $total_reembolsos_caja_fisica,
    total_reembolsos_administracion => $total_reembolsos_administracion,
    total_cxc                       => $total_cxc,
    responsable_login               => $responsable_login,
    es_admin                        => ($session_data->{role} =~ /Administrador/i) ? 1 : 0,
    role                            => $session_data->{role} || '',
    logo_url                        => $negocio_logo_url,
    negocio_nombre                  => $negocio_nombre,
    direccion_sucursal              => $direccion_sucursal,
    fecha_hora_larga                => $fecha_hora_larga
});
1;
