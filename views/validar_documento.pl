#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use open qw(:std :utf8);
use CGI;
use JSON::PP ();
use Digest::SHA qw(sha256_hex);
use Encode qw(encode_utf8 decode_utf8);
use Time::Local qw(timelocal);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
use utils::db_manager qw(leer_tabla);
use utils::pacientes_repo qw(buscar_paciente_por_id);
use utils::tenant_vault qw(listar_rutas_tabla_todas_bovedas);

# ==============================================================================
# OSpulso - Validador Público Aislado de Documentos Clínicos por Código QR
# Dominio: https://ospulso.com/views/validar_documento.pl?tipo=...&folio=...&v=...
# Política: Cero login (de momento), cero navegación al ERP, anti-enumeración v=<16-hex>,
#           Privacy-by-Design (LFPDPPP / NOM-004-SSA3-2012).
# ==============================================================================

my $q = CGI->new;
binmode(STDOUT, ':encoding(UTF-8)');

sub esc { return utils::org_branding_utils::escape_html($_[0]); }

sub _json_decode_safe {
    my ($raw) = @_;
    return undef unless defined $raw && $raw =~ /\S/;
    my $clean = $raw;
    $clean =~ s/\\n/\n/g;
    my $res = eval { JSON::PP->new->utf8(0)->decode($clean) };
    $res = eval { JSON::PP->new->utf8(1)->decode(encode_utf8($clean)) } unless $res;
    return $res;
}

sub _cargar_paciente_basico {
    my ($id_pac) = @_;
    my %p = (nombre => '', curp => '', tenant => '');
    return \%p unless defined $id_pac && $id_pac ne '';
    my $c = buscar_paciente_por_id($id_pac);
    if ($c) {
        $p{nombre} = $c->[2] // '';
        $p{curp}   = $c->[4] // '';
        $p{tenant} = $c->[13] // '';
    }
    return \%p;
}

my $tipo  = uc($q->param('tipo') || '');
my $folio = $q->param('folio') || '';
my $token = uc($q->param('v') || '');

$tipo  =~ s/[^A-Z0-9_]//g;
$folio =~ s/[^\w\-\.]//g;
$token =~ s/[^A-F0-9]//g;

my %tipos_permitidos = (
    RECETA         => 'Receta Médica Digital',
    NOTA_SOAP      => 'Nota Médica Clínica SOAP',
    CONSENTIMIENTO => 'Carta de Consentimiento Informado',
    NOTA_QX        => 'Nota Quirúrgica Oficial',
    ALTA_QX        => 'Alta Quirúrgica y Pase de Salida',
    RECIBO_CONS    => 'Comprobante de Consultorio Privado',
);

my $estado_validacion = 'INVALID'; # VALID | EXPIRED | INVALID
my $titulo_doc        = $tipos_permitidos{$tipo} || 'Documento Clínico';
my $mensaje_estado    = 'No fue posible verificar la autenticidad del documento. El folio o el código de verificación no coincide con nuestros registros.';
my $org               = {};
my $kv_items          = [];
my $meds_public       = [];
my $hash_verificado   = '';

if ($tipos_permitidos{$tipo} && $folio ne '' && length($token) == 16) {
    my $dat_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat');

    # ------------------------------------------------------------------
    # 1. RECETA MÉDICA DIGITAL (Vigencia + Org + Médico + Fármacos SIN Dx)
    # ------------------------------------------------------------------
    if ($tipo eq 'RECETA') {
        my $row;
        REC_QR: for my $rec_file (@{ listar_rutas_tabla_todas_bovedas('recetas.dat', dat_dir => $dat_dir) }) {
            next unless -e $rec_file && open(my $fh, '<:encoding(UTF-8)', $rec_file);
            <$fh>;
            while (my $l = <$fh>) {
                chomp $l;
                next if $l =~ /^\s*$/;
                my @c = split /\|/, $l, -1;
                if (($c[5] // '') eq $folio || ($c[0] // '') eq $folio) {
                    $row = \@c;
                    close($fh);
                    last REC_QR;
                }
            }
            close($fh);
        }

        if ($row) {
            my ($id_rec, $id_cons, $id_pac, $id_med, $fecha_em, $fol_real, $dx_ign, $payload_raw) = @$row;
            my $pac = _cargar_paciente_basico($id_pac);
            my $med = utils::org_branding_utils::cargar_datos_medico($id_med, '', '../');
            my ($pac_org) = split(/:/, $pac->{tenant} || '');
            $org = utils::org_branding_utils::cargar_branding_org($med->{id_negocio} || $pac_org || '', '', '../');

            # Buscar hash_nom151 si existe en consultas_clinicas.dat (bóvedas multitenant)
            my $hash_cand = '';
            if ($id_cons) {
                CONS_QR_H: for my $cons_file (@{ listar_rutas_tabla_todas_bovedas('consultas_clinicas.dat', dat_dir => $dat_dir) }) {
                    next unless -e $cons_file && open(my $fhc, '<:encoding(UTF-8)', $cons_file);
                    <$fhc>;
                    while (my $lc = <$fhc>) {
                        chomp $lc;
                        my @cc = split /\|/, $lc, -1;
                        if (($cc[0] // '') eq $id_cons) {
                            my $cd = _json_decode_safe($cc[5] // '{}') || {};
                            $hash_cand = uc($cd->{hash_nom151}) if ($cd->{hash_nom151} // '') =~ /^[A-Fa-f0-9]{16,64}$/;
                            close($fhc);
                            last CONS_QR_H;
                        }
                    }
                    close($fhc);
                }
            }

            my $anio_doc = ($fecha_em =~ /^(\d{4})/) ? $1 : ((localtime())[5] + 1900);
            my $cad = "||NOM-024|$anio_doc|$fol_real|" . ($pac->{curp} || "EXP-$id_pac") . "|" . ($med->{cedula_prof} || $med->{id}) . "|$fecha_em||";
            my $hash_calc = uc(sha256_hex(encode_utf8($cad)));

            my $tok_ok = 0;
            for my $h_try (grep { $_ ne '' } ($hash_cand, $hash_calc)) {
                if (utils::org_branding_utils::generar_token_qr_doc('RECETA', $fol_real, $id_pac, $h_try) eq $token) {
                    $hash_verificado = $h_try;
                    $tok_ok = 1;
                    last;
                }
            }

            if ($tok_ok) {
                # Calcular vigencia de 30 días (Art. 226 LGS)
                my $es_vencida = 0;
                my $vence_str  = '30 días desde emisión';
                if ($fecha_em =~ /^(\d{4})-(\d{2})-(\d{2})$/) {
                    my $ts_em = eval { timelocal(0, 0, 12, $3, $2 - 1, $1) } || time();
                    my $ts_v  = $ts_em + (30 * 86400);
                    $es_vencida = (time() > $ts_v) ? 1 : 0;
                    my @vl = localtime($ts_v);
                    $vence_str = sprintf('%04d-%02d-%02d', $vl[5]+1900, $vl[4]+1, $vl[3]);
                }

                $estado_validacion = $es_vencida ? 'EXPIRED' : 'VALID';
                $mensaje_estado = $es_vencida
                    ? "Receta médica auténtica emitida por $org->{nombre_negocio}, pero su vigencia legal de 30 días naturales ha expirado ($vence_str)."
                    : "Receta médica auténtica y vigente emitida conforme a NOM-004-SSA3-2012 y NOM-072-SSA1-2012.";

                my $parsed_m = _json_decode_safe($payload_raw);
                if (ref($parsed_m) eq 'ARRAY') {
                    $meds_public = $parsed_m;
                } elsif (ref($parsed_m) eq 'HASH' && ref($parsed_m->{medicamentos}) eq 'ARRAY') {
                    $meds_public = $parsed_m->{medicamentos};
                }

                $kv_items = [
                    { lbl => 'Folio Oficial',      val => $fol_real },
                    { lbl => 'Fecha de Emisión',   val => $fecha_em },
                    { lbl => 'Vigencia (LGS)',     val => $vence_str },
                    { lbl => 'Organización',       val => $org->{nombre_negocio} . ($org->{clues} ? " (CLUES: $org->{clues})" : '') },
                    { lbl => 'Médico Prescriptor', val => $med->{nombre_con_titulo} . ' · ' . $med->{especialidad} },
                    { lbl => 'Cédula Profesional', val => $med->{cedula_prof} || 'Registrada en expediente' },
                    { lbl => 'Paciente (LFPDPPP)', val => utils::org_branding_utils::enmascarar_nombre_paciente($pac->{nombre}) },
                    { lbl => 'CURP (Parcial)',     val => utils::org_branding_utils::enmascarar_curp($pac->{curp}) },
                ];
            }
        }
    }

    # ------------------------------------------------------------------
    # 2. NOTA MÉDICA SOAP (Solo Constancia de Autenticidad NOM-151, CERO PHI)
    # ------------------------------------------------------------------
    elsif ($tipo eq 'NOTA_SOAP') {
        SOAP_QR: for my $cons_file (@{ listar_rutas_tabla_todas_bovedas('consultas_clinicas.dat', dat_dir => $dat_dir) }) {
            next unless -e $cons_file && open(my $fh, '<:encoding(UTF-8)', $cons_file);
            <$fh>;
            while (my $l = <$fh>) {
                chomp $l;
                next if $l =~ /^\s*$/;
                my @c = split /\|/, $l, -1;
                next unless ($c[0] // '') eq $folio;

                my ($id_cons, $id_pac, $id_cita, $id_med, $ts, $raw_j) = @c;
                my $d   = _json_decode_safe($raw_j // '{}') || {};
                my $pac = _cargar_paciente_basico($id_pac);
                my $med = utils::org_branding_utils::cargar_datos_medico($id_med, '', '../');
                my ($pac_org) = split(/:/, $pac->{tenant} || '');
                $org = utils::org_branding_utils::cargar_branding_org($med->{id_negocio} || $pac_org || '', '', '../');

                my @lt = localtime($ts || time());
                my $fecha_fmt = sprintf('%04d-%02d-%02d %02d:%02d', $lt[5]+1900, $lt[4]+1, $lt[3], $lt[2], $lt[1]);
                my $anio_doc  = $lt[5] + 1900;
                my $cad = "||NOM-024|$anio_doc|$id_cons|" . ($pac->{curp} || "EXP-$id_pac") . "|" . ($med->{cedula_prof} || $med->{id}) . "|$fecha_fmt||";
                my $hash_calc = uc(sha256_hex(encode_utf8($cad)));
                my $hash_nom  = (($d->{hash_nom151} // '') =~ /^[A-Fa-f0-9]{16,64}$/) ? uc($d->{hash_nom151}) : '';

                for my $h_try (grep { $_ ne '' } ($hash_nom, $hash_calc)) {
                    if (utils::org_branding_utils::generar_token_qr_doc('NOTA_SOAP', $id_cons, $id_pac, $h_try) eq $token) {
                        $hash_verificado   = $h_try;
                        $estado_validacion = 'VALID';
                        $mensaje_estado    = 'Constancia de autenticidad verificada. El contenido clínico permanece protegido bajo confidencialidad NOM-004-SSA3-2012 y LFPDPPP.';
                        $kv_items = [
                            { lbl => 'Folio Consulta',     val => $id_cons },
                            { lbl => 'Fecha y Hora',       val => $fecha_fmt },
                            { lbl => 'Organización',       val => $org->{nombre_negocio} . ($org->{clues} ? " (CLUES: $org->{clues})" : '') },
                            { lbl => 'Médico Tratante',    val => $med->{nombre_con_titulo} . ' · ' . $med->{especialidad} },
                            { lbl => 'Cédula Profesional', val => $med->{cedula_prof} || 'Registrada' },
                            { lbl => 'Paciente (LFPDPPP)', val => utils::org_branding_utils::enmascarar_nombre_paciente($pac->{nombre}) . ' · ' . utils::org_branding_utils::enmascarar_curp($pac->{curp}) },
                        ];
                        last;
                    }
                }
                close($fh);
                last SOAP_QR;
            }
            close($fh);
        }
    }

    # ------------------------------------------------------------------
    # 3. CONSENTIMIENTO INFORMADO (Solo Constancia Legal NOM-004, CERO PHI/Firmas)
    # ------------------------------------------------------------------
    elsif ($tipo eq 'CONSENTIMIENTO') {
        CONSENT_QR: for my $cons_file (@{ listar_rutas_tabla_todas_bovedas('consentimientos.dat', dat_dir => $dat_dir) }) {
            next unless -e $cons_file && open(my $fh, '<:encoding(UTF-8)', $cons_file);
            <$fh>;
            while (my $l = <$fh>) {
                chomp $l;
                next if $l =~ /^\s*$/;
                my @c = split /\|/, $l, -1;
                next unless ($c[0] // '') eq $folio;

                my ($id_cns, $id_cons, $id_pac, $id_med, $fecha_cns, $proc_ign, $raw_j) = @c;
                my $cd  = _json_decode_safe($raw_j // '{}') || {};
                my $pac = _cargar_paciente_basico($id_pac);
                my $med = utils::org_branding_utils::cargar_datos_medico($id_med, '', '../');
                my ($pac_org) = split(/:/, $pac->{tenant} || '');
                $org = utils::org_branding_utils::cargar_branding_org($med->{id_negocio} || $pac_org || '', '', '../');

                my $cad = "||NOM-004|CONSENTIMIENTO|$id_cns|$id_pac|" . ($med->{cedula_prof} || $med->{id}) . "|$fecha_cns||";
                my $hash_calc = uc(sha256_hex(encode_utf8($cad)));

                if (utils::org_branding_utils::generar_token_qr_doc('CONSENTIMIENTO', $id_cns, $id_pac, $hash_calc) eq $token) {
                    $hash_verificado   = $hash_calc;
                    $estado_validacion = 'VALID';
                    $mensaje_estado    = 'Consentimiento informado auténtico y registrado conforme a la NOM-004-SSA3-2012. Firmas y detalles clínicos resguardados por privacidad.';
                    my $amb = (($cd->{ambito_uso} // '') eq 'USO_QUIROFANO') ? 'Quirófano / Cirugía' : 'Atención en Consulta';
                    $kv_items = [
                        { lbl => 'Folio Legal',        val => $id_cns },
                        { lbl => 'Fecha de Registro',  val => $fecha_cns },
                        { lbl => 'Ámbito / Estatus',   val => "$amb · Firmado" },
                        { lbl => 'Organización',       val => $org->{nombre_negocio} . ($org->{clues} ? " (CLUES: $org->{clues})" : '') },
                        { lbl => 'Médico Responsable', val => $med->{nombre_con_titulo} . ' · Céd. ' . ($med->{cedula_prof} || 'Registrada') },
                        { lbl => 'Paciente (LFPDPPP)', val => utils::org_branding_utils::enmascarar_nombre_paciente($pac->{nombre}) . ' · ' . utils::org_branding_utils::enmascarar_curp($pac->{curp}) },
                    ];
                }
                close($fh);
                last CONSENT_QR;
            }
            close($fh);
        }
    }

    # ------------------------------------------------------------------
    # 4. DOCUMENTOS QUIRÚRGICOS (NOTA_QX / ALTA_QX — Constancia sin PHI)
    # ------------------------------------------------------------------
    elsif ($tipo eq 'NOTA_QX' || $tipo eq 'ALTA_QX') {
        my $qx_json = File::Spec->catfile($dat_dir, 'quirofano', "cirugia_${folio}.json");
        my $dossier = {};
        if (-e $qx_json && open(my $fh, '<:encoding(UTF-8)', $qx_json)) {
            local $/;
            my $raw = <$fh>;
            close($fh);
            $dossier = _json_decode_safe($raw) || {};
        }
        if ($dossier->{id_cirugia}) {
            my $id_pac = $dossier->{id_paciente} || '';
            my $pac    = _cargar_paciente_basico($id_pac);
            $org       = utils::org_branding_utils::cargar_branding_org($dossier->{id_org} || '', '', '../');
            my $rec_a  = $dossier->{receta_alta} || {};
            my $h_alt  = (($rec_a->{hash_firma_electronica} // '') =~ /^[A-Fa-f0-9]{16,64}$/) ? uc($rec_a->{hash_firma_electronica}) : '';
            my $h_calc = uc(sha256_hex(encode_utf8("${tipo}|$dossier->{id_cirugia}|$id_pac|" . ($dossier->{fecha} || ''))));

            for my $h_try (grep { $_ ne '' } ($h_alt, $h_calc)) {
                if (utils::org_branding_utils::generar_token_qr_doc($tipo, $dossier->{id_cirugia}, $id_pac, $h_try) eq $token) {
                    $hash_verificado   = $h_try;
                    $estado_validacion = 'VALID';
                    $mensaje_estado    = 'Documento quirúrgico auténtico registrado en expediente electrónico. Datos intraoperatorios protegidos bajo NOM-004.';
                    $kv_items = [
                        { lbl => 'Folio Quirúrgico',   val => "QX-$dossier->{id_cirugia}" },
                        { lbl => 'Fecha',              val => ($dossier->{fecha} || '') . ' ' . ($dossier->{hora} || '') },
                        { lbl => 'Organización',       val => $org->{nombre_negocio} . ($org->{clues} ? " (CLUES: $org->{clues})" : '') },
                        { lbl => 'Cirujano Titular',   val => $dossier->{nombre_medico} || 'Médico Cirujano' },
                        { lbl => 'Modalidad',          val => $dossier->{tipo_cirugia} || 'Quirúrgica' },
                        { lbl => 'Paciente (LFPDPPP)', val => utils::org_branding_utils::enmascarar_nombre_paciente($pac->{nombre} || $dossier->{nombre_paciente}) },
                    ];
                    last;
                }
            }
        }
    }

    # ------------------------------------------------------------------
    # 5. RECIBO DE CONSULTORIO PRIVADO (RECIBO_CONS — Comprobante sin historial)
    # ------------------------------------------------------------------
    elsif ($tipo eq 'RECIBO_CONS') {
        my $rec_file = File::Spec->catfile($dat_dir, 'folios_recibos_privados.dat');
        if (-e $rec_file && open(my $fh, '<:encoding(UTF-8)', $rec_file)) {
            <$fh>;
            while (my $l = <$fh>) {
                chomp $l;
                next if $l =~ /^\s*$/;
                my @c = split /\|/, $l, -1;
                next unless (($c[1] // '') eq $folio || ($c[0] // '') eq $folio);

                my ($id_r, $fol_r, $id_neg, $id_suc, $id_cons, $id_pac, $fec, $hor, $tot_c, $tot_a, $met, $elab, $conc, $items_j, $est, $id_med) = @c;
                my $seed = "RECIBO_CONS|$fol_r|$id_pac|$fec|$tot_a";
                my $h_calc = uc(sha256_hex(encode_utf8($seed)));

                if (utils::org_branding_utils::generar_token_qr_doc('RECIBO_CONS', $fol_r, $id_pac, $h_calc) eq $token) {
                    my $pac = _cargar_paciente_basico($id_pac);
                    my $med = utils::org_branding_utils::cargar_datos_medico($id_med, $elab, '../');
                    $org    = utils::org_branding_utils::cargar_branding_org($id_neg, $id_suc, '../');
                    $hash_verificado   = $h_calc;
                    $estado_validacion = 'VALID';
                    $mensaje_estado    = 'Comprobante de cobro en consultorio privado verificado auténtico.';
                    my $imp_fmt = sprintf('$%.2f MXN', ($tot_a || 0) + 0);
                    $kv_items = [
                        { lbl => 'Folio Comprobante',  val => "#$fol_r" },
                        { lbl => 'Fecha y Hora',       val => "$fec $hor" },
                        { lbl => 'Consultorio Emisor', val => $org->{nombre_negocio} . ($org->{rfc} ? " (RFC: $org->{rfc})" : '') },
                        { lbl => 'Médico',             val => $med->{nombre_con_titulo} . ($med->{cedula_prof} ? " · Céd. $med->{cedula_prof}" : '') },
                        { lbl => 'Importe Cobrado',    val => "$imp_fmt ($met)" },
                        { lbl => 'Estatus / Paciente', val => ($est || 'Cobrado') . ' · ' . utils::org_branding_utils::enmascarar_nombre_paciente($pac->{nombre}) },
                    ];
                    last;
                }
            }
            close($fh);
        }
    }
}

# ------------------------------------------------------------------
# RENDERIZADO DE VISTA PÚBLICA 100% AISLADA (CERO ENLACES INTERNOS)
# ------------------------------------------------------------------
my $status_class = $estado_validacion eq 'VALID'   ? 'is-valid'
                 : $estado_validacion eq 'EXPIRED' ? 'is-expired'
                 : 'is-invalid';
my $status_icon  = $estado_validacion eq 'VALID'   ? 'bi-patch-check-fill'
                 : $estado_validacion eq 'EXPIRED' ? 'bi-clock-history'
                 : 'bi-shield-x';
my $status_title = $estado_validacion eq 'VALID'   ? 'DOCUMENTO AUTÉNTICO Y VERIFICADO'
                 : $estado_validacion eq 'EXPIRED' ? 'DOCUMENTO AUTÉNTICO (VIGENCIA EXPIRADA)'
                 : 'DOCUMENTO NO VERIFICABLE';

my $org_header_name = ($org && $org->{nombre_negocio}) ? esc($org->{nombre_negocio}) : 'Verificación Oficial de Documentos';
my $org_header_sub  = ($org && $org->{domicilio}) ? esc($org->{domicilio}) : 'Sistema de Verificación Criptográfica NOM-004 / NOM-024';

my $kv_html = '';
if (@$kv_items) {
    $kv_html = '<div class="qr-kv-grid">';
    for my $item (@$kv_items) {
        $kv_html .= '<div class="qr-kv-item"><div class="qr-kv-lbl">' . esc($item->{lbl}) . '</div><div class="qr-kv-val">' . esc($item->{val}) . '</div></div>';
    }
    $kv_html .= '</div>';
}

my $meds_html = '';
if ($tipo eq 'RECETA' && @$meds_public) {
    $meds_html = '<div class="mt-3"><div class="small fw-bold text-uppercase text-muted mb-2"><i class="bi bi-capsule-pill me-1"></i>Medicamentos Prescritos (Validación Farmacia)</div><div class="table-responsive"><table class="table table-sm table-bordered mb-0" style="font-size:0.8rem;"><thead class="table-light"><tr><th>#</th><th>Fármaco</th><th>Presentación / Vía</th><th>Duración</th></tr></thead><tbody>';
    my $idx = 1;
    for my $m (@$meds_public) {
        my $g = esc($m->{generico} || $m->{farmaco} || '');
        next if $g eq '';
        my $c = esc($m->{concentracion} || $m->{dosis} || '');
        my $f = esc($m->{forma} || $m->{presentacion} || '');
        my $v = esc($m->{via} || 'Oral');
        my $d = esc($m->{duracion} || 'Según receta');
        $meds_html .= "<tr><td>$idx</td><td><strong>$g</strong> $c</td><td>$f ($v)</td><td>$d</td></tr>";
        $idx++;
    }
    $meds_html .= '</tbody></table></div></div>';
}

my $hash_box_html = $hash_verificado ne ''
    ? qq{<div class="mt-3 p-2 rounded border bg-light font-monospace text-muted" style="font-size:0.68rem;word-break:break-all;"><strong>SHA-256 Verificado:</strong> @{[esc($hash_verificado)]}</div>}
    : '';

print $q->header(
    -type              => 'text/html',
    -charset           => 'UTF-8',
    -X_Robots_Tag      => 'noindex, nofollow, noarchive',
    -Referrer_Policy   => 'no-referrer',
    -Cache_Control     => 'no-store, no-cache, must-revalidate',
);

print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <meta name="robots" content="noindex, nofollow, noarchive">
    <meta name="referrer" content="no-referrer">
    <title>Verificación Oficial | @{[esc($titulo_doc)]}</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght\@400;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
</head>
<body class="doc-viewer-body">
    <main class="qr-public-wrap">
        <section class="qr-public-card" aria-live="polite">
            <header class="qr-public-header">
                <div>
                    <div class="small text-white-50 fw-bold text-uppercase" style="letter-spacing:0.5px;">@{[esc($titulo_doc)]}</div>
                    <h1 class="h5 fw-bold mb-0 text-white">$org_header_name</h1>
                    <div class="small text-white-50 mt-1" style="font-size:0.74rem;">$org_header_sub</div>
                </div>
                <i class="bi bi-qr-code-scan fs-2" style="color:#00C0B5;"></i>
            </header>

            <div class="qr-public-status $status_class">
                <i class="bi $status_icon fs-3 flex-shrink-0"></i>
                <div>
                    <div class="fw-bold" style="font-size:0.9rem;">$status_title</div>
                    <div class="small">@{[esc($mensaje_estado)]}</div>
                </div>
            </div>

            <div class="qr-public-body">
                $kv_html
                $meds_html
                $hash_box_html
                <div id="qrCloseHint" class="alert alert-info small mt-3 mb-0 d-none" role="status">
                    Esta vista es independiente. Puedes cerrar esta pestaña del navegador de forma segura.
                </div>
            </div>

            <footer class="qr-public-footer">
                <span class="small text-muted"><i class="bi bi-lock-fill me-1"></i>Vista pública aislada &bull; LFPDPPP / NOM-004</span>
                <button type="button" class="btn btn-sm btn-dark rounded-pill px-4 fw-bold" onclick="cerrarVistaAislada()">
                    <i class="bi bi-x-circle me-1"></i>Cerrar Vista
                </button>
            </footer>
        </section>
    </main>
HTML

print <<'JS';
    <script>
    function cerrarVistaAislada() {
        try {
            window.close();
        } catch (e) {
            console.info('[OSpulso::QR] Cierre programático delegado al navegador:', e.message);
        }
        setTimeout(() => {
            const hint = document.getElementById('qrCloseHint');
            if (hint) hint.classList.remove('d-none');
        }, 250);
    }
    </script>
JS

print <<'HTML';
</body>
</html>
HTML

1;
