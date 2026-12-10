#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use CGI::Carp qw(fatalsToBrowser);
use File::Spec;
use FindBin;
use JSON qw(decode_json);
use open qw(:std :utf8);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
use Digest::SHA qw(sha256_hex);
use Encode qw(encode_utf8);

my $q = CGI->new;
my $session_data = check_session($q);

unless ($session_data->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $id_consulta = $q->param('id_consulta') || $q->param('folio') || '';
$id_consulta =~ s/^\s+|\s+$//g;

print $q->header(-type => 'text/html', -charset => 'UTF-8');

if (!$id_consulta) {
    print "<html><head><title>Error</title></head><body style='font-family: sans-serif; padding: 2rem; text-align: center;'>";
    print "<h3 style='color: #dc2626;'>Falta el Folio o ID de Consulta</h3>";
    print "<p>No se especificó ningún comprobante para visualizar.</p>";
    print "</body></html>";
    exit;
}

my $ses_org = $session_data->{id_empresa} // '';
my $ses_role = $session_data->{role} // '';

# 1. Localizar Recibo en folios_recibos_privados.dat con Aislamiento Multitenant
my $recibo = {};
my $recibos_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'folios_recibos_privados.dat');

if (-e $recibos_file && open(my $fh, '<:encoding(UTF-8)', $recibos_file)) {
    my $header = <$fh>;
    while (my $line = <$fh>) {
        chomp $line;
        next if $line =~ /^\s*$/;
        my @c = split /\|/, $line, -1;
        
        my $c_id    = $c[0] // '';
        my $c_folio = $c[1] // '';
        my $c_neg   = $c[2] // '';
        my $c_cons  = $c[4] // '';

        # Aislamiento por organización: Solo el Administrador Global puede ver otros tenants
        if ($ses_role ne 'Administrador Global' && defined $ses_org && $ses_org ne '') {
            my $match_org = ($c_neg eq $ses_org) || (($c_neg eq '0' || $c_neg eq '') && ($ses_org eq '0' || $ses_org eq ''));
            next unless $match_org;
        }

        # Coincidencia exacta de Folio, ID de recibo o ID de Consulta
        my $param_folio_raw = $q->param('folio') // '';
        $param_folio_raw =~ s/^\s+|\s+$//g;

        my $match = 0;
        if ($c_folio eq $id_consulta || $c_id eq $id_consulta || $c_cons eq $id_consulta) {
            $match = 1;
        } elsif ($param_folio_raw ne '' && ($c_folio eq $param_folio_raw || $c_id eq $param_folio_raw)) {
            $match = 1;
        } elsif ($c_folio =~ /^\d+$/ && $id_consulta =~ /^\d+$/ && int($c_folio) == int($id_consulta)) {
            $match = 1;
        }

        if ($match) {
            $recibo = {
                id_recibo     => $c[0],
                folio         => $c[1],
                id_negocio    => $c[2],
                id_sucursal   => $c[3],
                id_consulta   => $c[4],
                id_paciente   => $c[5],
                fecha         => $c[6],
                hora          => $c[7],
                total_cargos  => $c[8] || 0,
                total_abonos  => $c[9] || 0,
                metodo_pago   => $c[10] || 'Efectivo',
                elaborado_por => $c[11] || '',
                concepto      => $c[12] || '',
                items_json    => $c[13] || '[]',
                estatus       => $c[14] || 'Cobrado',
                id_medico     => $c[15] || ''
            };
            last;
        }
    }
    close $fh;
}

# 1.1 Si no se encontró directo, intentar asociar por dat/consultas_clinicas.dat (ej. id_consulta tipo CONS-...)
if (!keys %$recibo) {
    my $cons_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consultas_clinicas.dat');
    if (-e $cons_file && open(my $fhc, '<:encoding(UTF-8)', $cons_file)) {
        my $hc = <$fhc>;
        while (my $lc = <$fhc>) {
            chomp $lc;
            next if $lc =~ /^\s*$/;
            my @c = split /\|/, $lc, -1;
            if (@c >= 6 && ($c[0] eq $id_consulta || ($c[2] && $c[2] eq $id_consulta))) {
                my $cid_cons = $c[0];
                my $cid_pac  = $c[1];
                my $cid_cita = $c[2];
                my $cid_med  = $c[3];
                my $cts      = $c[4] || time();
                my ($c_sec,$c_min,$c_hour,$c_mday,$c_mon,$c_year) = localtime($cts);
                my $c_fec = sprintf("%04d-%02d-%02d", $c_year+1900, $c_mon+1, $c_mday);
                my $c_hor = sprintf("%02d:%02d", $c_hour, $c_min);
                
                # Intentar buscar en folios_recibos_privados.dat por id_cita
                if ($cid_cita && -e $recibos_file && open(my $fhr2, '<:encoding(UTF-8)', $recibos_file)) {
                    <$fhr2>;
                    while (my $lr2 = <$fhr2>) {
                        chomp $lr2;
                        my @cr = split /\|/, $lr2, -1;
                        if (($cr[4] && $cr[4] eq $cid_cita) || ($cr[1] && $cr[1] eq $cid_cita) || ($cr[0] && $cr[0] eq $cid_cita)) {
                            $recibo = {
                                id_recibo     => $cr[0],
                                folio         => $cr[1],
                                id_negocio    => $cr[2],
                                id_sucursal   => $cr[3],
                                id_consulta   => $cr[4],
                                id_paciente   => $cr[5],
                                fecha         => $cr[6],
                                hora          => $cr[7],
                                total_cargos  => $cr[8] || 0,
                                total_abonos  => $cr[9] || 0,
                                metodo_pago   => $cr[10] || 'Efectivo',
                                elaborado_por => $cr[11] || '',
                                concepto      => $cr[12] || '',
                                items_json    => $cr[13] || '[]',
                                estatus       => $cr[14] || 'Cobrado',
                                id_medico     => $cr[15] || ''
                            };
                            last;
                        }
                    }
                    close $fhr2;
                }
                
                # Si aún no existe en folios_recibos_privados, reconstruir desde payload_json de la consulta
                if (!keys %$recibo) {
                    my $pdata = {};
                    eval { $pdata = decode_json($c[5]); };
                    my @cargos_items;
                    my $raw_items = $pdata->{caja_items_json} || $pdata->{caja_items};
                    if ($raw_items) {
                        my $arr = ref($raw_items) eq 'ARRAY' ? $raw_items : eval { decode_json($raw_items) };
                        if (ref($arr) eq 'ARRAY') {
                            foreach my $it (@$arr) {
                                my $nom = $it->{nombre} || $it->{concepto} || 'Consulta Médica';
                                my $pu  = $it->{precio} // 0;
                                my $cnt = $it->{cantidad} // 1;
                                push @cargos_items, {
                                    concepto => $nom,
                                    precio   => $pu + 0,
                                    cantidad => $cnt + 0,
                                    subtotal => ($pu * $cnt) + 0
                                };
                            }
                        }
                    }
                    if (!@cargos_items) {
                        push @cargos_items, {
                            concepto => 'Consulta Médica de Especialidad',
                            precio   => 0,
                            cantidad => 1,
                            subtotal => 0
                        };
                    }
                    
                    my $tot_c = 0;
                    foreach my $ci (@cargos_items) { $tot_c += $ci->{subtotal}; }
                    my $abono_val = $pdata->{caja_monto_abono} // $tot_c;
                    my $metodo_val = $pdata->{caja_metodo_pago} // 'Efectivo';
                    use JSON qw(encode_json);
                    
                    $recibo = {
                        id_recibo     => 'REC-' . ($cid_cita || 'CONS'),
                        folio         => ($cid_cita || '1'),
                        id_negocio    => $ses_org || '0',
                        id_sucursal   => '0',
                        id_consulta   => $cid_cons,
                        id_paciente   => $cid_pac,
                        fecha         => $c_fec,
                        hora          => $c_hor,
                        total_cargos  => $tot_c,
                        total_abonos  => $abono_val,
                        metodo_pago   => $metodo_val,
                        elaborado_por => $cid_med,
                        concepto      => $cargos_items[0]->{concepto},
                        items_json    => encode_json(\@cargos_items),
                        estatus       => 'Cobrado',
                        id_medico     => $cid_med
                    };
                }
                last;
            }
        }
        close $fhc;
    }
}

if (!keys %$recibo) {
    print "<html><head><title>Recibo No Encontrado</title></head><body style='font-family: sans-serif; padding: 3rem; text-align: center;'>";
    print "<div style='max-width: 500px; margin: auto; padding: 2rem; border-radius: 12px; background: #fff; box-shadow: 0 4px 12px rgba(0,0,0,0.1);'>";
    print "<h3 style='color: #0A2A66; margin-bottom: 0.5rem;'>Recibo no encontrado</h3>";
    print "<p style='color: #64748b;'>No se localizó ningún comprobante con el folio <strong>$id_consulta</strong> en su consultorio.</p>";
    print "<button onclick='window.close()' style='padding: 8px 18px; border-radius: 8px; background: #0A2A66; color: white; border: none; cursor: pointer;'>Cerrar</button>";
    print "</div></body></html>";
    exit;
}

# 2. Obtener Datos del Paciente
my $paciente_nombre = 'Público General';
if ($recibo->{id_paciente} && $recibo->{id_paciente} ne 'PAC-GENERICO') {
    my $pacientes_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');
    if (-e $pacientes_file && open(my $fhp, '<:encoding(UTF-8)', $pacientes_file)) {
        <$fhp>; # Salta header
        while (my $lp = <$fhp>) {
            chomp $lp;
            next if $lp =~ /^\s*$/;
            my @p = split /\|/, $lp, -1;
            if ($p[0] eq $recibo->{id_paciente}) {
                $paciente_nombre = $p[2] // $recibo->{id_paciente};
                last;
            }
        }
        close $fhp;
    }
}

# 3. Obtener Datos del Médico Tratante (Cédula y Especialidad)
my $es_servicio_paso = ($recibo->{concepto} && $recibo->{concepto} =~ /servicio/i && (!$recibo->{id_medico} || $recibo->{id_medico} eq 'N/D'));
my $medico_nombre = '';
my $medico_cedula = '';
my $medico_esp_id = '';
my $medico_especialidad = '';

if (!$es_servicio_paso) {
    my $usuarios_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $usuarios_file && open(my $fhu, '<:encoding(UTF-8)', $usuarios_file)) {
        <$fhu>;
        while (my $lu = <$fhu>) {
            chomp $lu;
            next if $lu =~ /^\s*$/;
            my @u = split /!/, $lu, -1;
            if ($recibo->{id_medico} && ($u[0] eq $recibo->{id_medico} || $u[2] eq $recibo->{id_medico})) {
                $medico_nombre = $u[1] // '';
                $medico_esp_id = $u[7] // '';
                $medico_cedula = $u[9] // '';
                last;
            } elsif (!$recibo->{id_medico} && $recibo->{elaborado_por} && ($u[0] eq $recibo->{elaborado_por} || lc($u[2] // '') eq lc($recibo->{elaborado_por})) && $u[4] && $u[4] =~ /Medico/i) {
                # Solo usar elaborado_por si el usuario realmente tiene rol de Medico
                $medico_nombre = $u[1] // '';
                $medico_esp_id = $u[7] // '';
                $medico_cedula = $u[9] // '';
                last;
            }
        }
        close $fhu;
    }
}

# Resolver nombre de Especialidad si existe
if ($medico_esp_id ne '' && $medico_esp_id ne '0') {
    my $esp_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'especialidades.dat');
    if (-e $esp_file && open(my $fhe, '<:encoding(UTF-8)', $esp_file)) {
        <$fhe>;
        while (my $le = <$fhe>) {
            chomp $le;
            next if $le =~ /^\s*$/;
            my @e = split /\|/, $le, -1;
            if ($e[0] eq $medico_esp_id) {
                $medico_especialidad = $e[1] // $medico_especialidad;
                last;
            }
        }
        close $fhe;
    }
}

# 4. Obtener Datos del Consultorio / Negocio vía Single Source of Truth (org_branding_utils)
my $org_b = utils::org_branding_utils::cargar_branding_org($recibo->{id_negocio} || $ses_org, $recibo->{id_sucursal} || '', '../');
my $negocio_nombre = $org_b->{nombre_negocio};
my $negocio_razon  = $org_b->{razon_social} || '';
my $negocio_dir    = $org_b->{domicilio} || '';
my $negocio_tel    = $org_b->{telefono} || '';
my $negocio_rfc    = $org_b->{rfc} || '';
my $negocio_logo   = $org_b->{logo_url} || '../favicon/favicon.svg';

my $return_url_raw = $q->param('return_url') || '';
my $default_ret = ($recibo->{id_paciente} && $recibo->{id_paciente} ne 'PAC-GENERICO')
    ? "../views/render_expediente_clinico.pl?id=$recibo->{id_paciente}#tab10"
    : '../views/caja_consultorio.pl';
my $return_url = utils::org_branding_utils::sanear_return_url($return_url_raw || ($ENV{HTTP_REFERER} || ''), $default_ret);
my $ret_label  = ($return_url =~ /#tab10\b/i) ? 'Volver al Hub de Consultas'
               : ($return_url =~ /caja_consultorio/i) ? 'Volver a Caja'
               : 'Volver al Origen';

my $qr_seed_rec = "RECIBO_CONS|$recibo->{folio}|$recibo->{id_paciente}|$recibo->{fecha}|$recibo->{total_abonos}";
my $qr_hash_rec = uc(sha256_hex(encode_utf8($qr_seed_rec)));
my $qr_public_url = utils::org_branding_utils::construir_url_qr_publico('RECIBO_CONS', $recibo->{folio}, $recibo->{id_paciente}, $qr_hash_rec);
my $qr_enc = $qr_public_url;
$qr_enc =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
my $qr_img_src = "https://api.qrserver.com/v1/create-qr-code/?size=68x68&data=$qr_enc";

# 5. Parsear Ítems Vendidos
my $items = [];
eval {
    $items = decode_json($recibo->{items_json});
};
$items = [] unless ref($items) eq 'ARRAY';

# Si items_json estaba vacío, crear concepto genérico a partir del campo concepto
if (@$items == 0) {
    push @$items, {
        concepto => ($recibo->{concepto} || 'Consulta y Servicios Médicos'),
        cantidad => 1,
        precio   => $recibo->{total_cargos},
        subtotal => $recibo->{total_cargos}
    };
}

my $total_cargos_val = $recibo->{total_cargos} + 0;
my $total_abonos_val = $recibo->{total_abonos} + 0;
my $saldo_remanente_val = $total_cargos_val - $total_abonos_val;

# Detección y amortización dinámica de tratamiento vinculado
my $es_recibo_tratamiento = 0;
my $id_tratamiento_recibo = '';
my $trat_total_cargos = 0;
my $abonos_anteriores_trat = 0;
my $abonos_acumulados_trat = 0;

my $edc_path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'estado_cuenta.dat');
if (-e $edc_path && $recibo->{id_consulta}) {
    if (open(my $fhedc, '<:encoding(UTF-8)', $edc_path)) {
        <$fhedc>; # header
        my @movs_edc;
        while (my $l = <$fhedc>) {
            chomp $l;
            next if $l =~ /^\s*$/;
            my @c = split /\|/, $l, -1;
            push @movs_edc, {
                id_os    => $c[0] // '',
                id_mov   => $c[1] // '',
                tipo     => $c[3] // '',
                total    => ($c[7] || 0) + 0,
                raw_line => $l
            };
            if ($c[0] =~ /^TX-/ && ($l =~ /Consulta #\s*\Q$recibo->{id_consulta}\E\b/i || ($recibo->{id_consulta} =~ /^CONS-/ && $l =~ /\Q$recibo->{id_consulta}\E/))) {
                $id_tratamiento_recibo = $c[0];
            }
        }
        close $fhedc;

        if ($id_tratamiento_recibo) {
            $es_recibo_tratamiento = 1;
            foreach my $m (@movs_edc) {
                if ($m->{id_os} eq $id_tratamiento_recibo && $m->{tipo} eq 'Cargo') {
                    $trat_total_cargos += $m->{total};
                }
            }
            foreach my $m (@movs_edc) {
                next unless ($m->{id_os} eq $id_tratamiento_recibo && $m->{tipo} eq 'Abono');
                my $match_este = ($m->{raw_line} =~ /Consulta #\s*\Q$recibo->{id_consulta}\E\b/i || ($recibo->{id_consulta} =~ /^CONS-/ && $m->{raw_line} =~ /\Q$recibo->{id_consulta}\E/));
                if ($match_este) {
                    $abonos_acumulados_trat += $m->{total};
                    last;
                } else {
                    $abonos_anteriores_trat += $m->{total};
                    $abonos_acumulados_trat += $m->{total};
                }
            }
            if ($trat_total_cargos > 0) {
                $total_cargos_val = $trat_total_cargos;
                $saldo_remanente_val = $trat_total_cargos - $abonos_acumulados_trat;
            }
        }
    }
}

$saldo_remanente_val = 0 if $saldo_remanente_val < 0.005;

# Sanitización antimultiplicación: Si la lista de items contiene cargos clínicos y además un renglón artificial de abono:
my $tot_servicios_clinicos = 0;
my $tiene_abono_fantasma = 0;
foreach my $it (@$items) {
    if (($it->{concepto} // '') =~ /Abono a Cuenta|Liquidaci[oó]n de Tratamiento/i) {
        $tiene_abono_fantasma = 1;
    } else {
        $tot_servicios_clinicos += ($it->{subtotal} // 0);
    }
}
if ($tiene_abono_fantasma && $tot_servicios_clinicos > 0 && abs($tot_servicios_clinicos - $total_cargos_val) < 0.05) {
    @$items = grep { ($_->{concepto} // '') !~ /Abono a Cuenta|Liquidaci[oó]n de Tratamiento/i } @$items;
}

# Formatear el concepto en la tabla cuando se trata de abonos/liquidaciones subsecuentes a un tratamiento
if ($es_recibo_tratamiento && $abonos_anteriores_trat > 0) {
    if (@$items == 1 && abs(($items->[0]{subtotal} // 0) - $trat_total_cargos) < 0.05) {
        my $orig_c = $items->[0]{concepto} // 'Tratamiento';
        my $prefijo = ($saldo_remanente_val <= 0.005) ? "Liquidación de Tratamiento: " : "Abono a Tratamiento: ";
        $items->[0]{concepto} = $prefijo . $orig_c;
        $items->[0]{precio}   = $total_abonos_val;
        $items->[0]{subtotal} = $total_abonos_val;
    }
}

my $total_cargos_fmt      = sprintf('%.2f', $total_cargos_val);
my $total_abonos_fmt      = sprintf('%.2f', $total_abonos_val);
my $saldo_remanente_fmt   = sprintf('%.2f', $saldo_remanente_val);
my $abonos_anteriores_fmt = sprintf('%.2f', $abonos_anteriores_trat);
my $abonos_acumulados_fmt = sprintf('%.2f', $abonos_acumulados_trat);

my $estatus_recibo = ($saldo_remanente_val <= 0.005) ? 'Liquidado' : ($recibo->{estatus} || 'Cobrado');

# Concepto canónico para visualización en cabecera
my $concepto_cabecera = $recibo->{concepto} || '';
if (@$items > 1 && $items->[0]->{concepto} && $concepto_cabecera eq $items->[0]->{concepto}) {
    my $son_piezas = (grep { ($_->{concepto} // '') =~ /Pieza\s*#\d+/i } @$items) == scalar(@$items);
    if ($son_piezas) {
        $concepto_cabecera = "Tratamiento Odontológico (" . scalar(@$items) . " procedimientos)";
    } elsif ($medico_especialidad =~ /Odontolog/i) {
        $concepto_cabecera = "Tratamiento Odontológico";
    }
}

# Construir Filas de Ítems
my $items_html = '';
foreach my $it (@$items) {
    my $desc = $it->{concepto} // $it->{nombre} // 'Servicio Médico';
    my $cant = $it->{cantidad} // 1;
    my $pu   = sprintf('%.2f', $it->{precio} // 0);
    my $sub  = sprintf('%.2f', $it->{subtotal} // ($cant * ($it->{precio} // 0)));
    $items_html .= qq{
        <tr>
            <td style="text-align: center; padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem;">$cant</td>
            <td style="padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem; font-weight: 500;">$desc</td>
            <td style="text-align: right; padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem;">\$$pu</td>
            <td style="text-align: right; padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem; font-weight: 600;">\$$sub</td>
        </tr>
    };
}

print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Recibo de Cobro - Folio $recibo->{folio} | $negocio_nombre</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght\@400;600;700;900&family=Plus+Jakarta+Sans:wght\@400;500;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
</head>
<body class="doc-viewer-body">
    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$return_url" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>$ret_label</span></a>
                <div class="doc-t1-identity">
                    <div class="doc-t1-title-row">
                        <i class="bi bi-receipt" style="color:#00C0B5;"></i>
                        <h1 class="doc-t1-title">Recibo de Consultorio</h1>
                        <span class="doc-t1-folio">#$recibo->{folio}</span>
                    </div>
                    <div class="doc-t1-sub">$paciente_nombre &bull; $negocio_nombre</div>
                </div>
            </div>
            <div class="doc-t1-actions">
                <button type="button" class="doc-btn-t1 doc-btn-t1-primary" onclick="window.print()">
                    <i class="bi bi-printer-fill"></i><span>Imprimir / PDF</span>
                </button>
            </div>
        </div>
        <div class="doc-mt-tier2">
            <div class="doc-t2-pills">
                <span class="doc-meta-pill is-norm"><i class="bi bi-check-circle-fill"></i> $estatus_recibo</span>
                <span class="doc-meta-pill is-info"><i class="bi bi-wallet2"></i> $recibo->{metodo_pago}</span>
                <span class="doc-meta-pill"><i class="bi bi-calendar3"></i> $recibo->{fecha} $recibo->{hora}</span>
            </div>
            <div class="doc-t2-controls">
                <span class="doc-meta-pill">Cobrado: <strong>\$$total_abonos_fmt</strong></span>
            </div>
        </div>
    </header>

    <main class="ticket-stage">
        <div class="ticket-wrapper">
            <div class="ticket-header-negocio">
                <img src="$negocio_logo" alt="$negocio_nombre" class="ticket-logo" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                <h1 class="ticket-title">$negocio_nombre</h1>
                @{[($negocio_razon ne '' && lc($negocio_razon) ne lc($negocio_nombre)) ? qq{<p class="ticket-meta" style="font-weight:700;color:#334155;">$negocio_razon</p>} : '']}
                @{[$medico_nombre ? qq{
                    <div class="ticket-medico-sub">$medico_nombre</div>
                    <p class="ticket-meta">$medico_especialidad@{[ $medico_cedula ? " | Céd. Prof. $medico_cedula" : "" ]}</p>
                } : ""]}
                @{[$negocio_dir ? qq{<p class="ticket-meta">$negocio_dir</p>} : ""]}
                @{[$negocio_tel ? qq{<p class="ticket-meta">Tel. $negocio_tel</p>} : ""]}
                @{[$negocio_rfc ? qq{<p class="ticket-meta">RFC: $negocio_rfc</p>} : ""]}
                <div class="ticket-badge-folio">FOLIO: #$recibo->{folio}</div>
            </div>

            <div class="ticket-info-grid">
                <div class="ticket-info-row">
                    <span class="ticket-info-label">Fecha y Hora:</span>
                    <span class="ticket-info-val">$recibo->{fecha} $recibo->{hora}</span>
                </div>
                <div class="ticket-info-row">
                    <span class="ticket-info-label">Paciente:</span>
                    <span class="ticket-info-val" title="$paciente_nombre">$paciente_nombre</span>
                </div>
                <div class="ticket-info-row">
                    <span class="ticket-info-label">Método de Pago:</span>
                    <span class="ticket-info-val" style="color:#0f766e;">$recibo->{metodo_pago}</span>
                </div>
                @{[$concepto_cabecera ? qq{
                <div class="ticket-info-row">
                    <span class="ticket-info-label">Nota / Concepto:</span>
                    <span class="ticket-info-val">$concepto_cabecera</span>
                </div>
                } : ""]}
            </div>

            <table class="ticket-table-items">
                <thead>
                    <tr>
                        <th style="width:35px;text-align:center;">Cant.</th>
                        <th>Concepto</th>
                        <th style="width:75px;text-align:right;">Precio</th>
                        <th style="width:80px;text-align:right;">Importe</th>
                    </tr>
                </thead>
                <tbody>$items_html</tbody>
            </table>

            <div class="ticket-totales-box">
                <div class="ticket-total-row">
                    <span style="color:#64748b;font-weight:600;">Total Servicios / Tratamiento:</span>
                    <span style="font-weight:700;">\$$total_cargos_fmt</span>
                </div>
                @{[$es_recibo_tratamiento && $abonos_anteriores_trat > 0 ? qq{
                <div class="ticket-total-row" style="font-size:0.82rem;color:#64748b;">
                    <span>Abonos Anteriores:</span>
                    <span>-\$$abonos_anteriores_fmt</span>
                </div>
                } : '']}
                <div class="ticket-total-row ticket-total-principal">
                    <span>IMPORTE COBRADO:</span>
                    <span>\$$total_abonos_fmt</span>
                </div>
                @{[$es_recibo_tratamiento && $abonos_anteriores_trat > 0 ? qq{
                <div class="ticket-total-row" style="font-size:0.82rem;color:#0f766e;font-weight:700;">
                    <span>Total Pagado Acumulado:</span>
                    <span>\$$abonos_acumulados_fmt</span>
                </div>
                } : '']}
                <div class="ticket-total-row" style="margin-top:6px;padding-top:6px;border-top:1px dashed #cbd5e1;">
                    <span style="font-weight:700;color:@{[$saldo_remanente_val > 0 ? '#b91c1c' : '#0f766e']};">Saldo Remanente:</span>
                    <span style="font-weight:800;font-size:0.95rem;color:@{[$saldo_remanente_val > 0 ? '#b91c1c' : '#0f766e']};">\$$saldo_remanente_fmt @{[$saldo_remanente_val <= 0 ? '(Liquidado)' : '']}</span>
                </div>
                <div class="ticket-total-row" style="margin-top:4px;font-size:0.78rem;">
                    <span style="color:#0f766e;font-weight:700;"><i class="bi bi-check-circle-fill me-1"></i>Estatus:</span>
                    <span style="font-weight:800;color:#0f766e;">$estatus_recibo</span>
                </div>
            </div>

            <div class="doc-qr-strip" style="margin-top:10px;padding:8px 10px;">
                <div style="font-size:0.65rem;color:#64748b;line-height:1.3;">
                    <strong style="color:#0A2A66;">Verificación de Comprobante</strong><br>
                    Escanea el QR para validar este recibo en ospulso.com.
                </div>
                <img src="$qr_img_src" alt="QR Validación Recibo" class="doc-qr-img" style="width:54px;height:54px;">
            </div>

            <div class="ticket-footer">
                <p style="margin:0 0 4px 0;">Comprobante emitido por <strong>$negocio_nombre</strong> para control de cobro en consultorio privado.</p>
                <p style="margin:0;font-weight:600;">¡Gracias por su visita y preferencia médica!</p>
            </div>
        </div>
    </main>
HTML

print <<'JS';
    <script>
        function cerrarORegresar() {
            if (window.opener && !window.opener.closed) {
                window.opener.focus();
                window.close();
            } else if (window.history.length > 1) {
                window.history.back();
            } else {
                window.close();
            }
        }
    </script>
JS

print <<'HTML';
</body>
</html>
HTML

1;
