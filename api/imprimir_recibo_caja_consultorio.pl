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
use Encode qw(encode_utf8 decode_utf8);
use MIME::Base64 qw(decode_base64);
use File::Path qw(make_path);
use JSON::PP ();

$CGI::POST_MAX = 12 * 1024 * 1024;

my $q = CGI->new;
my $session_data = check_session($q);
my $accion = $q->param('accion') || '';

unless ($session_data->{session_ok}) {
    if ($accion eq 'send_email') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '401 Unauthorized');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'Sesión expirada. Recargue e inicie sesión nuevamente.' });
        exit;
    }
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $id_consulta = $q->param('id_consulta') || $q->param('folio') || '';
$id_consulta =~ s/^\s+|\s+$//g;

if (!$id_consulta) {
    if ($accion eq 'send_email') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '400 Bad Request');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'Falta el folio o ID de consulta del recibo.' });
        exit;
    }
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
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
    if ($accion eq 'send_email') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '404 Not Found');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => "Recibo no encontrado ($id_consulta)." });
        exit;
    }
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    print "<html><head><title>Recibo No Encontrado</title></head><body style='font-family: sans-serif; padding: 3rem; text-align: center;'>";
    print "<div style='max-width: 500px; margin: auto; padding: 2rem; border-radius: 12px; background: #fff; box-shadow: 0 4px 12px rgba(0,0,0,0.1);'>";
    print "<h3 style='color: #0A2A66; margin-bottom: 0.5rem;'>Recibo no encontrado</h3>";
    print "<p style='color: #64748b;'>No se localizó ningún comprobante con el folio <strong>$id_consulta</strong> en su consultorio.</p>";
    print "<button onclick='window.close()' style='padding: 8px 18px; border-radius: 8px; background: #0A2A66; color: white; border: none; cursor: pointer;'>Cerrar</button>";
    print "</div></body></html>";
    exit;
}

# 2. Obtener Datos del Paciente (Nombre, Correo y Teléfono registrados)
my $paciente_nombre   = 'Público General';
my $paciente_correo   = '';
my $paciente_telefono = '';
if ($recibo->{id_paciente} && $recibo->{id_paciente} ne 'PAC-GENERICO') {
    my $pacientes_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');
    if (-e $pacientes_file && open(my $fhp, '<:encoding(UTF-8)', $pacientes_file)) {
        <$fhp>; # Salta header
        while (my $lp = <$fhp>) {
            chomp $lp;
            next if $lp =~ /^\s*$/;
            my @p = split /\|/, $lp, -1;
            if ($p[0] eq $recibo->{id_paciente}) {
                $paciente_nombre   = $p[2] // $recibo->{id_paciente};
                $paciente_correo   = $p[5] // '';
                $paciente_telefono = $p[12] // '';
                $paciente_correo   =~ s/^\s+|\s+$//g;
                $paciente_telefono =~ s/^\s+|\s+$//g;
                last;
            }
        }
        close $fhp;
    }
}

# Consultar último envío de este recibo en dat/historial_correos.dat (persistencia de pill Tier-2)
my $ultimo_destinatario_enviado = '';
my $hist_mail_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'historial_correos.dat');
if (-e $hist_mail_file && open(my $fhm, '<:encoding(UTF-8)', $hist_mail_file)) {
    my $folio_pat = quotemeta("Folio #$recibo->{folio}");
    while (my $lm = <$fhm>) {
        chomp $lm;
        next if $lm =~ /^\s*$/;
        my @mc = split /\|/, $lm, -1;
        next unless @mc >= 5;
        if (($recibo->{id_paciente} && ($mc[1] // '') eq $recibo->{id_paciente})
            && ($mc[3] // '') =~ /Recibo.*$folio_pat/i) {
            if (($mc[4] // '') =~ /Destinatario:\s*([^\s|<;,]+@[^\s|<;,]+)/i) {
                $ultimo_destinatario_enviado = $1;
            } elsif ($paciente_correo ne '') {
                $ultimo_destinatario_enviado = $paciente_correo;
            }
        }
    }
    close $fhm;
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

# Construir Filas de Ítems (idénticas en pantalla y en correo WYSIWYG)
my $items_html = '';
my $items_email_html = '';
my $items_txt_resumen = '';
foreach my $it (@$items) {
    my $desc = $it->{concepto} // $it->{nombre} // 'Servicio Médico';
    my $cant = $it->{cantidad} // 1;
    my $pu   = sprintf('%.2f', $it->{precio} // 0);
    my $sub  = sprintf('%.2f', $it->{subtotal} // ($cant * ($it->{precio} // 0)));
    my $desc_e = utils::org_branding_utils::escape_html($desc);
    $items_html .= qq{
        <tr>
            <td style="text-align: center; padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem;">$cant</td>
            <td style="padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem; font-weight: 500;">$desc_e</td>
            <td style="text-align: right; padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem;">\$$pu</td>
            <td style="text-align: right; padding: 6px 4px; border-bottom: 1px dashed #cbd5e1; font-size: 0.85rem; font-weight: 600;">\$$sub</td>
        </tr>
    };
    $items_email_html .= qq{
        <tr>
            <td style="text-align:center;padding:8px 6px;border-bottom:1px dashed #cbd5e1;font-size:13px;color:#0f172a;">$cant</td>
            <td style="padding:8px 6px;border-bottom:1px dashed #cbd5e1;font-size:13px;font-weight:600;color:#0f172a;">$desc_e</td>
            <td style="text-align:right;padding:8px 6px;border-bottom:1px dashed #cbd5e1;font-size:13px;color:#334155;">\$$pu</td>
            <td style="text-align:right;padding:8px 6px;border-bottom:1px dashed #cbd5e1;font-size:13px;font-weight:700;color:#0f172a;">\$$sub</td>
        </tr>
    };
    $items_txt_resumen .= "- ${cant}x $desc (\$$sub)\n";
}

# ==============================================================================
# 6. ACCIÓN POST: ENVÍO WYSIWYG POR CORREO CON PDF ADJUNTO (LO QUE VEO = LO QUE ENVÍO = LO QUE ADJUNTO)
# ==============================================================================
if ($accion eq 'send_email') {
    my $para = $q->param('para') || $paciente_correo || '';
    $para =~ s/^\s+|\s+$//g;

    unless ($para =~ /^[^\s\@]+\@[^\s\@]+\.[^\s\@]+$/) {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '400 Bad Request');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'Capture un correo electrónico válido para el destinatario.' });
        exit;
    }

    my $asunto = $q->param('asunto') || "Recibo de Consultorio - Folio #$recibo->{folio} | $negocio_nombre";
    $asunto =~ s/[\r\n]+/ /g;

    my $pdf_b64_raw = $q->param('pdf_base64') || '';
    my $pdf_fname_in = $q->param('pdf_filename') || "Recibo_Consultorio_Folio_$recibo->{folio}.pdf";
    $pdf_fname_in =~ s/[^A-Za-z0-9_\-\.]/_/g;
    $pdf_fname_in .= '.pdf' unless $pdf_fname_in =~ /\.pdf$/i;

    my $pdf_path = '';
    my $pdf_saved = 0;
    if ($pdf_b64_raw ne '') {
        $pdf_b64_raw =~ s/^data:application\/pdf[^,]*,//i;
        $pdf_b64_raw =~ s/\s+//g;
        my $pdf_bytes = eval { decode_base64($pdf_b64_raw) } || '';
        if (length($pdf_bytes) > 100 && length($pdf_bytes) <= 8 * 1024 * 1024 && substr($pdf_bytes, 0, 5) eq '%PDF-') {
            my $pac_dir_id = ($recibo->{id_paciente} && $recibo->{id_paciente} =~ /^[\w\-]+$/) ? $recibo->{id_paciente} : 'general';
            my $dest_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat', 'adjuntos_crm', $pac_dir_id);
            make_path($dest_dir) unless -d $dest_dir;
            my $cand_path = File::Spec->catfile($dest_dir, $pdf_fname_in);
            if (open(my $fhp_out, '>:raw', $cand_path)) {
                print $fhp_out $pdf_bytes;
                close($fhp_out);
                $pdf_path = $cand_path;
                $pdf_saved = 1;
            }
        }
    }

    my $e_org_nom  = utils::org_branding_utils::escape_html($negocio_nombre);
    my $e_org_raz  = utils::org_branding_utils::escape_html($negocio_razon);
    my $e_org_dir  = utils::org_branding_utils::escape_html($negocio_dir);
    my $e_org_tel  = utils::org_branding_utils::escape_html($negocio_tel);
    my $e_org_rfc  = utils::org_branding_utils::escape_html($negocio_rfc);
    my $e_med_nom  = utils::org_branding_utils::escape_html($medico_nombre);
    my $e_med_esp  = utils::org_branding_utils::escape_html($medico_especialidad);
    my $e_med_ced  = utils::org_branding_utils::escape_html($medico_cedula);
    my $e_pac_nom  = utils::org_branding_utils::escape_html($paciente_nombre);
    my $e_fol      = utils::org_branding_utils::escape_html($recibo->{folio});
    my $e_fec      = utils::org_branding_utils::escape_html("$recibo->{fecha} $recibo->{hora}");
    my $e_met      = utils::org_branding_utils::escape_html($recibo->{metodo_pago});
    my $e_conc     = utils::org_branding_utils::escape_html($concepto_cabecera);
    my $e_est      = utils::org_branding_utils::escape_html($estatus_recibo);
    my $e_qr_url   = utils::org_branding_utils::escape_html($qr_public_url);
    my $e_qr_img   = utils::org_branding_utils::escape_html($qr_img_src);
    my $saldo_col  = $saldo_remanente_val > 0 ? '#b91c1c' : '#0f766e';
    my $saldo_tag  = $saldo_remanente_val <= 0 ? ' (Liquidado)' : '';

    my $abonos_ant_row = ($es_recibo_tratamiento && $abonos_anteriores_trat > 0)
        ? qq{<tr><td style="padding:3px 0;font-size:13px;color:#64748b;">Abonos Anteriores:</td><td style="padding:3px 0;font-size:13px;color:#64748b;text-align:right;">-\$$abonos_anteriores_fmt</td></tr>}
        : '';
    my $abonos_acum_row = ($es_recibo_tratamiento && $abonos_anteriores_trat > 0)
        ? qq{<tr><td style="padding:3px 0;font-size:13px;color:#0f766e;font-weight:700;">Total Pagado Acumulado:</td><td style="padding:3px 0;font-size:13px;color:#0f766e;font-weight:700;text-align:right;">\$$abonos_acumulados_fmt</td></tr>}
        : '';

    my $cuerpo_html = qq{<!DOCTYPE html>
<html lang="es-MX">
<head><meta charset="UTF-8"><title>Recibo Folio #$e_fol</title></head>
<body style="margin:0;padding:24px 12px;background:#EEF2F7;font-family:'Segoe UI',Arial,Helvetica,sans-serif;color:#0F172A;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
    <tr>
      <td align="center">
        <table role="presentation" width="520" cellspacing="0" cellpadding="0" border="0" style="max-width:520px;width:100%;background:#FFFFFF;border-radius:16px;border:1px solid #E2E8F0;overflow:hidden;box-shadow:0 8px 24px rgba(10,42,102,0.08);">
          <tr>
            <td style="background:#0A2A66;padding:18px 22px;text-align:center;color:#FFFFFF;">
              <div style="font-size:18px;font-weight:800;letter-spacing:-0.2px;margin:0;">$e_org_nom</div>
              @{[($e_org_raz ne '' && lc($e_org_raz) ne lc($e_org_nom)) ? qq{<div style="font-size:12px;color:#CBD5E1;margin-top:2px;">$e_org_raz</div>} : '']}
              @{[$e_med_nom ne '' ? qq{<div style="font-size:13px;font-weight:700;color:#5EEAD4;margin-top:6px;">$e_med_nom</div><div style="font-size:11px;color:#E2E8F0;">$e_med_esp@{[$e_med_ced ne '' ? " | Céd. Prof. $e_med_ced" : '']}</div>} : '']}
              @{[$e_org_dir ne '' ? qq{<div style="font-size:11px;color:#CBD5E1;margin-top:4px;">$e_org_dir</div>} : '']}
              @{[($e_org_tel ne '' || $e_org_rfc ne '') ? qq{<div style="font-size:11px;color:#CBD5E1;margin-top:2px;">@{[$e_org_tel ne '' ? "Tel. $e_org_tel" : '']}@{[($e_org_tel ne '' && $e_org_rfc ne '') ? ' · ' : '']}@{[$e_org_rfc ne '' ? "RFC: $e_org_rfc" : '']}</div>} : '']}
              <div style="display:inline-block;margin-top:10px;background:rgba(0,192,181,0.2);border:1px solid rgba(0,192,181,0.6);color:#CCFBF1;padding:4px 14px;border-radius:999px;font-size:12px;font-weight:800;letter-spacing:0.5px;">FOLIO: #$e_fol</div>
            </td>
          </tr>
          <tr>
            <td style="padding:18px 22px;">
              <table width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:10px 14px;margin-bottom:14px;">
                <tr><td style="padding:4px 0;font-size:12px;color:#64748B;font-weight:600;">Fecha y Hora:</td><td style="padding:4px 0;font-size:12px;color:#0F172A;font-weight:700;text-align:right;">$e_fec</td></tr>
                <tr><td style="padding:4px 0;font-size:12px;color:#64748B;font-weight:600;">Paciente:</td><td style="padding:4px 0;font-size:12px;color:#0F172A;font-weight:700;text-align:right;">$e_pac_nom</td></tr>
                <tr><td style="padding:4px 0;font-size:12px;color:#64748B;font-weight:600;">Método de Pago:</td><td style="padding:4px 0;font-size:12px;color:#0F766E;font-weight:700;text-align:right;">$e_met</td></tr>
                @{[$e_conc ne '' ? qq{<tr><td style="padding:4px 0;font-size:12px;color:#64748B;font-weight:600;">Nota / Concepto:</td><td style="padding:4px 0;font-size:12px;color:#0F172A;font-weight:700;text-align:right;">$e_conc</td></tr>} : '']}
              </table>

              <table width="100%" cellspacing="0" cellpadding="0" border="0" style="border-collapse:collapse;margin-bottom:14px;">
                <thead>
                  <tr style="background:#F1F5F9;border-bottom:2px solid #CBD5E1;">
                    <th style="padding:7px 6px;font-size:11px;text-transform:uppercase;color:#475569;text-align:center;">Cant.</th>
                    <th style="padding:7px 6px;font-size:11px;text-transform:uppercase;color:#475569;text-align:left;">Concepto</th>
                    <th style="padding:7px 6px;font-size:11px;text-transform:uppercase;color:#475569;text-align:right;">Precio</th>
                    <th style="padding:7px 6px;font-size:11px;text-transform:uppercase;color:#475569;text-align:right;">Importe</th>
                  </tr>
                </thead>
                <tbody>$items_email_html</tbody>
              </table>

              <table width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;">
                <tr>
                  <td style="padding:3px 0;font-size:13px;color:#64748B;font-weight:600;">Total Servicios / Tratamiento:</td>
                  <td style="padding:3px 0;font-size:13px;color:#0F172A;font-weight:700;text-align:right;">\$$total_cargos_fmt</td>
                </tr>
                $abonos_ant_row
                <tr>
                  <td style="padding:8px 0 4px 0;font-size:15px;color:#0A2A66;font-weight:800;">IMPORTE COBRADO:</td>
                  <td style="padding:8px 0 4px 0;font-size:16px;color:#0A2A66;font-weight:900;text-align:right;">\$$total_abonos_fmt</td>
                </tr>
                $abonos_acum_row
                <tr>
                  <td style="padding:8px 0 3px 0;border-top:1px dashed #CBD5E1;font-size:13px;color:$saldo_col;font-weight:700;">Saldo Remanente:</td>
                  <td style="padding:8px 0 3px 0;border-top:1px dashed #CBD5E1;font-size:14px;color:$saldo_col;font-weight:800;text-align:right;">\$$saldo_remanente_fmt$saldo_tag</td>
                </tr>
                <tr>
                  <td style="padding:3px 0;font-size:12px;color:#0F766E;font-weight:700;">Estatus:</td>
                  <td style="padding:3px 0;font-size:12px;color:#0F766E;font-weight:800;text-align:right;">$e_est</td>
                </tr>
              </table>

              <table width="100%" cellspacing="0" cellpadding="0" border="0" style="margin-top:14px;border:1px solid #E2E8F0;border-radius:10px;padding:10px 12px;background:#FFFFFF;">
                <tr>
                  <td style="vertical-align:middle;padding-right:10px;">
                    <div style="font-size:12px;font-weight:800;color:#0A2A66;">Verificación de Comprobante</div>
                    <div style="font-size:11px;color:#64748B;margin:3px 0 8px 0;">Este correo coincide 1:1 con el recibo en pantalla y el archivo PDF adjunto.</div>
                    <a href="$e_qr_url" style="display:inline-block;background:#0A2A66;color:#FFFFFF;text-decoration:none;font-size:11px;font-weight:700;padding:6px 14px;border-radius:999px;">Verificar autenticidad en ospulso.com</a>
                  </td>
                  <td width="64" align="right" style="vertical-align:middle;">
                    <img src="$e_qr_img" width="60" height="60" alt="QR Verificación" style="display:block;border-radius:6px;border:1px solid #E2E8F0;">
                  </td>
                </tr>
              </table>
            </td>
          </tr>
          <tr>
            <td style="background:#F8FAFC;border-top:1px solid #E2E8F0;padding:12px 20px;text-align:center;font-size:11px;color:#64748B;">
              Comprobante emitido por <strong style="color:#0F172A;">$e_org_nom</strong> para control de cobro en consultorio privado.<br>
              <strong style="color:#0A2A66;">¡Gracias por su visita y preferencia médica!</strong>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>};

    my $cuerpo_txt = "Comprobante de Consultorio Privado - Folio #$recibo->{folio}\n"
        . "Consultorio: $negocio_nombre\n"
        . "Paciente: $paciente_nombre\n"
        . "Fecha: $recibo->{fecha} $recibo->{hora}\n"
        . "Método de pago: $recibo->{metodo_pago}\n\n"
        . "Conceptos:\n$items_txt_resumen\n"
        . "Total Servicios: \$$total_cargos_fmt\n"
        . "Importe Cobrado: \$$total_abonos_fmt\n"
        . "Saldo Remanente: \$$saldo_remanente_fmt\n"
        . "Estatus: $estatus_recibo\n\n"
        . "Verificar autenticidad en ospulso.com:\n$qr_public_url\n";

    my $enc_url = sub {
        my ($s) = @_;
        $s = '' unless defined $s;
        my $b = encode_utf8($s);
        $b =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
        return $b;
    };
    my $mailto_url = 'mailto:' . $enc_url->($para)
        . '?subject=' . $enc_url->($asunto)
        . '&body='    . $enc_url->($cuerpo_txt);

    my $from_addr = ($org_b->{email} && $org_b->{email} =~ /^[^\s\@]+\@[^\s\@]+\.[^\s\@]+$/)
        ? $org_b->{email}
        : 'administracion@ospulso.com';

    my $has_mime_lite = eval { require MIME::Lite; 1; };
    my $send_ok = 0;
    my $send_err = '';

    if ($has_mime_lite) {
        eval {
            my $msg = MIME::Lite->new(
                From    => $from_addr,
                To      => $para,
                Subject => encode_utf8($asunto),
                Type    => 'multipart/mixed',
            );
            $msg->attach(
                Type     => 'text/html; charset=UTF-8',
                Data     => encode_utf8($cuerpo_html),
                Encoding => 'quoted-printable',
            );
            if ($pdf_saved && $pdf_path ne '' && -f $pdf_path) {
                $msg->attach(
                    Type        => 'application/pdf',
                    Path        => $pdf_path,
                    Filename    => $pdf_fname_in,
                    Disposition => 'attachment',
                );
            }
            $msg->send;
            $send_ok = 1;
        };
        $send_err = $@ ? "$@" : '';
    } else {
        $send_err = 'El servidor local (XAMPP) no tiene instalado MIME::Lite / SMTP.';
    }

    if ($send_ok) {
        my @lt = localtime();
        my $f_env = sprintf('%04d-%02d-%02d %02d:%02d:%02d', $lt[5]+1900, $lt[4]+1, $lt[3], $lt[2], $lt[1], $lt[0]);
        my $id_cor = time();
        my $s_asunto = $asunto; $s_asunto =~ s/\|/ /g;
        my $s_body = "Destinatario: $para | Recibo Folio #$recibo->{folio} · Cobrado \$$total_abonos_fmt ($recibo->{metodo_pago})";
        $s_body =~ s/\|/ - /g;
        if (open(my $fhl, '>>:encoding(UTF-8)', $hist_mail_file)) {
            print $fhl "$id_cor|" . ($recibo->{id_paciente} || '0') . "|$f_env|$s_asunto|$s_body|$pdf_fname_in\n";
            close($fhl);
        }
        print $q->header(-type => 'application/json', -charset => 'UTF-8');
        print JSON::PP->new->utf8(0)->encode({
            ok           => 1,
            sent         => 1,
            recipient    => $para,
            pdf_attached => $pdf_saved ? 1 : 0,
            pdf_filename => $pdf_fname_in,
            msg          => "Recibo enviado correctamente a $para" . ($pdf_saved ? " con PDF adjunto ($pdf_fname_in)." : '.'),
        });
        exit;
    }

    print $q->header(-type => 'application/json', -charset => 'UTF-8');
    print JSON::PP->new->utf8(0)->encode({
        ok             => 0,
        local_fallback => 1,
        recipient      => $para,
        pdf_saved      => $pdf_saved ? 1 : 0,
        pdf_filename   => $pdf_fname_in,
        mailto_url     => $mailto_url,
        msg            => "No se pudo despachar por SMTP ($send_err). Se descargará el PDF exacto del recibo para que puedas adjuntarlo desde tu cliente de correo.",
    });
    exit;
}

# Escapados seguros para data-* y Tier-2
my $pac_correo_e  = utils::org_branding_utils::escape_html($paciente_correo);
my $pac_tel_e     = utils::org_branding_utils::escape_html($paciente_telefono);
my $pac_nom_e     = utils::org_branding_utils::escape_html($paciente_nombre);
my $org_nom_e     = utils::org_branding_utils::escape_html($negocio_nombre);
my $folio_e       = utils::org_branding_utils::escape_html($recibo->{folio});
my $id_cons_e     = utils::org_branding_utils::escape_html($recibo->{id_consulta} || $id_consulta);
my $qr_url_e      = utils::org_branding_utils::escape_html($qr_public_url);
my $ultimo_dest_e = utils::org_branding_utils::escape_html($ultimo_destinatario_enviado);

my $pill_email_html = '';
if ($ultimo_destinatario_enviado ne '') {
    $pill_email_html = qq{<button type="button" id="pill-email-recibo" class="doc-meta-pill doc-pill-action is-sent" onclick="abrirModalCorreoRecibo()" title="Enviado por correo con PDF adjunto. Clic para reenviar o cambiar destinatario."><i class="bi bi-envelope-check-fill"></i><span id="pill-email-texto">Enviado a $ultimo_dest_e</span></button>};
} elsif ($paciente_correo ne '') {
    $pill_email_html = qq{<button type="button" id="pill-email-recibo" class="doc-meta-pill doc-pill-action is-email-ready" onclick="abrirModalCorreoRecibo()" title="Enviar este recibo con PDF adjunto al correo del paciente"><i class="bi bi-envelope-paper-fill"></i><span id="pill-email-texto">Enviar a $pac_correo_e</span></button>};
} else {
    $pill_email_html = qq{<button type="button" id="pill-email-recibo" class="doc-meta-pill doc-pill-action is-warn" onclick="abrirModalCorreoRecibo()" title="Capturar correo del paciente para enviar recibo y PDF adjunto"><i class="bi bi-envelope-plus-fill"></i><span id="pill-email-texto">Enviar por Correo</span></button>};
}

print $q->header(-type => 'text/html', -charset => 'UTF-8');

print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Recibo de Cobro - Folio $folio_e | $org_nom_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght\@400;600;700;900&family=Plus+Jakarta+Sans:wght\@400;500;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2pdf.js/0.10.1/html2pdf.bundle.min.js" defer></script>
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
                        <span class="doc-t1-folio">#$folio_e</span>
                    </div>
                    <div class="doc-t1-sub">$pac_nom_e &bull; $org_nom_e</div>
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
                $pill_email_html
            </div>
            <div class="doc-t2-controls">
                <span class="doc-meta-pill">Cobrado: <strong>\$$total_abonos_fmt</strong></span>
                <button type="button" id="btn-wa-recibo" class="doc-btn-t2-wa" onclick="enviarReciboWhatsApp()">
                    <i class="bi bi-whatsapp"></i><span>Enviar por WhatsApp</span>
                </button>
            </div>
        </div>
    </header>

    <main class="ticket-stage">
        <div class="ticket-wrapper" id="recibo-wysiwyg-card">
            <div class="ticket-header-negocio">
                <img src="$negocio_logo" alt="$org_nom_e" class="ticket-logo" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                <h1 class="ticket-title">$org_nom_e</h1>
                @{[($negocio_razon ne '' && lc($negocio_razon) ne lc($negocio_nombre)) ? qq{<p class="ticket-meta" style="font-weight:700;color:#334155;">$negocio_razon</p>} : '']}
                @{[$medico_nombre ? qq{
                    <div class="ticket-medico-sub">$medico_nombre</div>
                    <p class="ticket-meta">$medico_especialidad@{[ $medico_cedula ? " | Céd. Prof. $medico_cedula" : "" ]}</p>
                } : ""]}
                @{[$negocio_dir ? qq{<p class="ticket-meta">$negocio_dir</p>} : ""]}
                @{[$negocio_tel ? qq{<p class="ticket-meta">Tel. $negocio_tel</p>} : ""]}
                @{[$negocio_rfc ? qq{<p class="ticket-meta">RFC: $negocio_rfc</p>} : ""]}
                <div class="ticket-badge-folio">FOLIO: #$folio_e</div>
            </div>

            <div class="ticket-info-grid">
                <div class="ticket-info-row">
                    <span class="ticket-info-label">Fecha y Hora:</span>
                    <span class="ticket-info-val">$recibo->{fecha} $recibo->{hora}</span>
                </div>
                <div class="ticket-info-row">
                    <span class="ticket-info-label">Paciente:</span>
                    <span class="ticket-info-val" title="$pac_nom_e">$pac_nom_e</span>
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
                <img id="recibo-qr-img" crossorigin="anonymous" src="$qr_img_src" alt="QR Validación Recibo" class="doc-qr-img" style="width:54px;height:54px;">
            </div>

            <div class="ticket-footer">
                <p style="margin:0 0 4px 0;">Comprobante emitido por <strong>$org_nom_e</strong> para control de cobro en consultorio privado.</p>
                <p style="margin:0;font-weight:600;">¡Gracias por su visita y preferencia médica!</p>
            </div>
        </div>
    </main>

    <!-- Metadatos seguros para JS aislado -->
    <div id="recibo-meta" style="display:none;"
         data-id-consulta="$id_cons_e"
         data-folio="$folio_e"
         data-paciente-nombre="$pac_nom_e"
         data-paciente-correo="$pac_correo_e"
         data-paciente-tel="$pac_tel_e"
         data-org-nombre="$org_nom_e"
         data-total-cobrado="\$$total_abonos_fmt"
         data-metodo-pago="$recibo->{metodo_pago}"
         data-fecha="$recibo->{fecha} $recibo->{hora}"
         data-qr-url="$qr_url_e"
         data-ultimo-dest="$ultimo_dest_e"></div>

    <!-- Modal WYSIWYG Envío de Correo con PDF Adjunto -->
    <div id="modalCorreoRecibo" class="doc-share-modal-backdrop no-print" role="dialog" aria-modal="true" aria-labelledby="modalCorreoReciboTitle">
        <div class="doc-share-modal">
            <div class="doc-share-modal-head">
                <h2 id="modalCorreoReciboTitle" class="doc-share-modal-title"><i class="bi bi-envelope-paper-fill" style="color:#5EEAD4;"></i> Enviar Recibo por Correo (PDF)</h2>
                <button type="button" class="doc-share-modal-close" onclick="cerrarModalCorreoRecibo()" aria-label="Cerrar"><i class="bi bi-x-lg"></i></button>
            </div>
            <div class="doc-share-modal-body">
                <div class="doc-share-field">
                    <label for="inpReciboEmailDest">Correo del destinatario (Paciente)</label>
                    <input type="email" id="inpReciboEmailDest" value="@{[$ultimo_dest_e ne '' ? $ultimo_dest_e : $pac_correo_e]}" placeholder="paciente\@correo.com" required>
                </div>
                <div class="doc-share-field">
                    <label for="inpReciboEmailAsunto">Asunto</label>
                    <input type="text" id="inpReciboEmailAsunto" value="Recibo de Consultorio - Folio #$folio_e | $org_nom_e">
                </div>
                <div class="doc-share-note">
                    <strong>Regla WYSIWYG activa:</strong> se enviará el recibo visual exactamente igual al mostrado en pantalla junto con el archivo <strong>Recibo_Consultorio_Folio_$folio_e.pdf</strong> adjunto.
                </div>
            </div>
            <div class="doc-share-modal-foot">
                <button type="button" class="doc-share-btn-cancel" onclick="cerrarModalCorreoRecibo()">Cancelar</button>
                <button type="button" id="btnConfirmarEnvioCorreoRecibo" class="doc-share-btn-submit" onclick="confirmarEnvioCorreoRecibo()">
                    <i class="bi bi-send-fill"></i><span>Enviar Recibo + PDF</span>
                </button>
            </div>
        </div>
    </div>

    <div id="reciboToast" class="doc-toast no-print" role="status" aria-live="polite"></div>
HTML

print <<'JS';
    <script>
        (function() {
            let toastTimer = null;

            function getReciboMeta() {
                const el = document.getElementById('recibo-meta');
                return el ? el.dataset : {};
            }

            function mostrarToastRecibo(mensaje, tipo) {
                const toast = document.getElementById('reciboToast');
                if (!toast) return;
                toast.className = 'doc-toast no-print is-visible' + (tipo ? (' is-' + tipo) : '');
                const icon = tipo === 'success' ? 'bi-check-circle-fill'
                           : tipo === 'warn'    ? 'bi-exclamation-triangle-fill'
                           : tipo === 'error'   ? 'bi-x-octagon-fill'
                           : 'bi-info-circle-fill';
                toast.innerHTML = '<i class="bi ' + icon + '" style="font-size:1rem;margin-top:1px;"></i><div>' + mensaje + '</div>';
                clearTimeout(toastTimer);
                toastTimer = setTimeout(function() {
                    toast.classList.remove('is-visible');
                }, 5500);
            }

            async function generarPdfWysiwygRecibo() {
                const card = document.getElementById('recibo-wysiwyg-card');
                const meta = getReciboMeta();
                const folioSafe = (meta.folio || 'RECIBO').replace(/[^A-Za-z0-9_\-]/g, '_');
                const filename = 'Recibo_Consultorio_Folio_' + folioSafe + '.pdf';

                if (!card || typeof window.html2pdf === 'undefined') {
                    return { blob: null, base64: '', filename: filename };
                }

                // Calcular dimensiones exactas del recibo en pantalla (mm) para 0 recortes y 1:1 WYSIWYG
                const rect = card.getBoundingClientRect();
                const pdfWidthMm = 110;
                const pdfHeightMm = Math.max(145, Math.ceil((rect.height / Math.max(rect.width, 1)) * pdfWidthMm) + 12);

                const opt = {
                    margin: [5, 5, 5, 5],
                    filename: filename,
                    image: { type: 'jpeg', quality: 0.98 },
                    html2canvas: { scale: 2, useCORS: true, backgroundColor: '#ffffff', logging: false },
                    jsPDF: { unit: 'mm', format: [pdfWidthMm, pdfHeightMm], orientation: 'portrait' }
                };

                const worker = window.html2pdf().set(opt).from(card);
                const blob = await worker.outputPdf('blob');
                const dataUri = await worker.outputPdf('datauristring');
                return { blob: blob, base64: dataUri, filename: filename };
            }

            function descargarBlobPdf(blob, filename) {
                if (!blob) return;
                const url = URL.createObjectURL(blob);
                const a = document.createElement('a');
                a.href = url;
                a.download = filename;
                document.body.appendChild(a);
                a.click();
                document.body.removeChild(a);
                setTimeout(function() { URL.revokeObjectURL(url); }, 4000);
            }

            function actualizarPillEnviado(destinatario) {
                const pill = document.getElementById('pill-email-recibo');
                const txt = document.getElementById('pill-email-texto');
                if (!pill || !txt) return;
                pill.classList.remove('is-email-ready', 'is-warn');
                pill.classList.add('is-sent');
                const icon = pill.querySelector('i');
                if (icon) icon.className = 'bi bi-envelope-check-fill';
                txt.textContent = 'Enviado a ' + destinatario;
            }

            function abrirModalCorreoRecibo() {
                const modal = document.getElementById('modalCorreoRecibo');
                if (modal) modal.classList.add('is-open');
                const inp = document.getElementById('inpReciboEmailDest');
                if (inp) inp.focus();
            }

            function cerrarModalCorreoRecibo() {
                const modal = document.getElementById('modalCorreoRecibo');
                if (modal) modal.classList.remove('is-open');
            }

            async function confirmarEnvioCorreoRecibo() {
                const meta = getReciboMeta();
                const inpDest = document.getElementById('inpReciboEmailDest');
                const inpAsunto = document.getElementById('inpReciboEmailAsunto');
                const btn = document.getElementById('btnConfirmarEnvioCorreoRecibo');

                const para = inpDest ? inpDest.value.trim() : '';
                const asunto = inpAsunto ? inpAsunto.value.trim() : '';
                if (!para || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(para)) {
                    mostrarToastRecibo('Ingrese un correo electrónico válido para el destinatario.', 'error');
                    if (inpDest) inpDest.focus();
                    return;
                }

                const origHtml = btn ? btn.innerHTML : '';
                if (btn) {
                    btn.disabled = true;
                    btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Generando PDF y enviando...</span>';
                }

                try {
                    const pdfRes = await generarPdfWysiwygRecibo();
                    const fd = new FormData();
                    fd.append('accion', 'send_email');
                    fd.append('id_consulta', meta.idConsulta || '');
                    fd.append('folio', meta.folio || '');
                    fd.append('para', para);
                    fd.append('asunto', asunto);
                    if (pdfRes.base64) fd.append('pdf_base64', pdfRes.base64);
                    if (pdfRes.filename) fd.append('pdf_filename', pdfRes.filename);

                    const res = await fetch('imprimir_recibo_caja_consultorio.pl', {
                        method: 'POST',
                        body: fd
                    });
                    const data = await res.json();

                    if (data && data.ok) {
                        cerrarModalCorreoRecibo();
                        actualizarPillEnviado(data.recipient || para);
                        mostrarToastRecibo(data.msg || ('Recibo enviado a ' + para + ' con PDF adjunto.'), 'success');
                    } else if (data && data.local_fallback) {
                        cerrarModalCorreoRecibo();
                        if (pdfRes.blob) descargarBlobPdf(pdfRes.blob, pdfRes.filename);
                        mostrarToastRecibo(
                            (data.msg || 'SMTP local no disponible.') +
                            (data.mailto_url ? ' <a href="' + data.mailto_url + '" style="color:#CCFBF1;font-weight:800;text-decoration:underline;">Abrir cliente de correo</a>' : ''),
                            'warn'
                        );
                    } else {
                        mostrarToastRecibo((data && data.msg) ? data.msg : 'No fue posible enviar el recibo por correo.', 'error');
                    }
                } catch (err) {
                    console.error('[OSpulso::ReciboConsultorio] Error enviando correo:', err);
                    mostrarToastRecibo('Error de conexión al enviar el correo con PDF adjunto.', 'error');
                } finally {
                    if (btn) {
                        btn.disabled = false;
                        btn.innerHTML = origHtml;
                    }
                }
            }

            async function enviarReciboWhatsApp() {
                const meta = getReciboMeta();
                const btn = document.getElementById('btn-wa-recibo');
                const origHtml = btn ? btn.innerHTML : '';

                if (btn) {
                    btn.disabled = true;
                    btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Preparando PDF...</span>';
                }

                try {
                    const pdfRes = await generarPdfWysiwygRecibo();
                    const texto = 'Hola ' + (meta.pacienteNombre || 'Paciente')
                        + ', te compartimos tu Recibo de Consultorio (Folio #' + (meta.folio || '')
                        + ') emitido por ' + (meta.orgNombre || 'Consultorio')
                        + ' por ' + (meta.totalCobrado || '') + ' (' + (meta.metodoPago || '') + '). '
                        + 'Verificación oficial: ' + (meta.qrUrl || window.location.href);

                    // 1. Si el navegador/dispositivo soporta Web Share con archivo PDF adjunto (móvil/tablet/SO compatible)
                    if (pdfRes.blob && typeof File !== 'undefined' && navigator.share && navigator.canShare) {
                        const pdfFile = new File([pdfRes.blob], pdfRes.filename, { type: 'application/pdf' });
                        if (navigator.canShare({ files: [pdfFile] })) {
                            await navigator.share({
                                title: 'Recibo Folio #' + (meta.folio || '') + ' - ' + (meta.orgNombre || ''),
                                text: texto,
                                files: [pdfFile]
                            });
                            mostrarToastRecibo('Recibo PDF compartido correctamente.', 'success');
                            return;
                        }
                    }

                    // 2. Fallback escritorio: descargar el PDF exacto 1:1 y abrir WhatsApp Web hacia el número del paciente
                    let tel = (meta.pacienteTel || '').replace(/[^0-9]/g, '');
                    if (tel.length === 10) tel = '52' + tel;
                    if (!tel) {
                        const capturado = window.prompt('El paciente no tiene teléfono registrado. Ingrese el número de WhatsApp (10 dígitos o con código de país):', '52');
                        if (!capturado) return;
                        tel = capturado.replace(/[^0-9]/g, '');
                        if (tel.length === 10) tel = '52' + tel;
                    }

                    if (pdfRes.blob) {
                        descargarBlobPdf(pdfRes.blob, pdfRes.filename);
                    }
                    const waUrl = 'https://wa.me/' + tel + '?text=' + encodeURIComponent(texto);
                    window.open(waUrl, '_blank', 'noopener');
                    mostrarToastRecibo(
                        pdfRes.blob
                            ? ('PDF exacto descargado (' + pdfRes.filename + '). Arrástralo en el chat de WhatsApp que se acaba de abrir.')
                            : 'Chat de WhatsApp abierto con el resumen y enlace oficial del recibo.',
                        'success'
                    );
                } catch (err) {
                    if (err && err.name === 'AbortError') return;
                    console.error('[OSpulso::ReciboConsultorio] Error al compartir por WhatsApp:', err);
                    mostrarToastRecibo('No se pudo preparar el envío por WhatsApp.', 'error');
                } finally {
                    if (btn) {
                        btn.disabled = false;
                        btn.innerHTML = origHtml;
                    }
                }
            }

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

            window.abrirModalCorreoRecibo = abrirModalCorreoRecibo;
            window.cerrarModalCorreoRecibo = cerrarModalCorreoRecibo;
            window.confirmarEnvioCorreoRecibo = confirmarEnvioCorreoRecibo;
            window.enviarReciboWhatsApp = enviarReciboWhatsApp;
            window.cerrarORegresar = cerrarORegresar;

            const modalBackdrop = document.getElementById('modalCorreoRecibo');
            if (modalBackdrop) {
                modalBackdrop.addEventListener('click', function(e) {
                    if (e.target === modalBackdrop) cerrarModalCorreoRecibo();
                });
            }
        })();
    </script>
JS

print <<'HTML';
</body>
</html>
HTML

1;
