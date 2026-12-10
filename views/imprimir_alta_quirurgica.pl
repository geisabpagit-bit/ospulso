#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use JSON qw(decode_json);
use File::Spec;
use FindBin;

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
use Digest::SHA qw(sha256_hex);
use Encode qw(encode_utf8);

my $q  = CGI->new;
my $sd = check_session($q);
binmode STDOUT, ":utf8";
print $q->header(-type => 'text/html; charset=UTF-8');

unless ($sd && $sd->{session_ok}) {
    print "<h3>Sesión expirada. Inicie sesión nuevamente.</h3>";
    exit;
}

my $id_cirugia = $q->param('id_cirugia') || '';
$id_cirugia =~ s/[^a-zA-Z0-9_\-]//g;

my $path_json = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'quirofano', "cirugia_${id_cirugia}.json");
my $dossier = {};
if (-e $path_json && open my $fh, '<:encoding(UTF-8)', $path_json) {
    local $/;
    my $raw = <$fh>;
    close $fh;
    $dossier = eval { decode_json($raw) } || {};
}

unless ($dossier->{id_cirugia}) {
    print "<h3>No se encontró el dossier quirúrgico #$id_cirugia.</h3>";
    exit;
}

my $trm = $dossier->{tramites_ingreso}   || {};
my $sv  = $dossier->{signos_vitales_preop} || {};
my $nq  = $dossier->{nota_quirurgica}    || {};
my $ucp = $dossier->{recuperacion_ucpa}  || {};
my $rec = $dossier->{receta_alta}        || {};
my $liq = $dossier->{liquidacion_insumos}|| {};
my $cns = $dossier->{consumos_3nf}       || [];

my $meds_rows = '';
foreach my $m (@{$rec->{medicamentos} || []}) {
    $meds_rows .= qq{
        <tr>
            <td><strong>$m->{farmaco}</strong></td>
            <td>$m->{dosis}</td>
            <td>$m->{via}</td>
            <td>$m->{frecuencia}</td>
            <td>$m->{duracion}</td>
        </tr>
    };
}
if (!$meds_rows) {
    $meds_rows = qq{<tr><td colspan="5" class="td-empty">Sin medicamentos prescritos en lista.</td></tr>};
}

my $insumos_rows = '';
foreach my $c (@$cns) {
    my $pu  = sprintf("%.2f", ($c->{precio_unitario_snapshot} || 0) + 0);
    my $sub = sprintf("%.2f", ($c->{subtotal} || 0) + 0);
    $insumos_rows .= qq{
        <tr>
            <td><span class="badge">$c->{etapa_clinica}</span></td>
            <td>$c->{codigo_sku}</td>
            <td>$c->{nombre}</td>
            <td class="td-center">$c->{cantidad} $c->{unidad}</td>
            <td class="td-right">\$$pu</td>
            <td class="td-right"><strong>\$$sub</strong></td>
        </tr>
    };
}
if (!$insumos_rows) {
    $insumos_rows = qq{<tr><td colspan="6" class="td-empty">Sin insumos registrados.</td></tr>};
}

my $sub_3nf  = sprintf("%.2f", ($liq->{subtotal_insumos_3nf} || 0) + 0);
my $sub_sala = sprintf("%.2f", ($liq->{subtotal_renta_sala} || 0) + 0);
my $tot_brut = sprintf("%.2f", ($liq->{total_calculado} || 0) + 0);
my $dep_apli = sprintf("%.2f", ($liq->{deposito_aplicado} || 0) + 0);
my $sal_fin  = sprintf("%.2f", ($liq->{saldo_a_liquidar} || 0) + 0);
my $folio_pase = $rec->{folio_pase_salida} || "PASE-PENDIENTE";
my $hash_nom   = $rec->{hash_firma_electronica} || "NOM151-SHA256-PENDIENTE";
my $cie10      = $rec->{diagnostico_egreso_cie10} || $nq->{diagnostico_postop} || $dossier->{procedimiento};
my $indic      = $rec->{indicaciones_generales} || 'Sin indicaciones adicionales registradas.';
my $org_qx     = utils::org_branding_utils::cargar_branding_org($dossier->{id_org} || $sd->{id_empresa} || '', $sd->{id_sucursal} || '', '../');
my $ret_alta   = utils::org_branding_utils::sanear_return_url($q->param('return_url') || ($ENV{HTTP_REFERER} || ''), $dossier->{id_paciente} ? "../views/render_expediente_clinico.pl?id=$dossier->{id_paciente}#tab12" : '../views/quirofano_kanban.pl');
$ret_alta =~ s{^\.\./views/}{};
my $qr_hash_aq = ($hash_nom && $hash_nom =~ /^[A-Fa-f0-9]{16,64}$/) ? uc($hash_nom) : uc(sha256_hex(encode_utf8("ALTA_QX|$dossier->{id_cirugia}|" . ($dossier->{id_paciente} || '') . "|" . ($dossier->{fecha} || ''))));
my $qr_url_aq  = utils::org_branding_utils::construir_url_qr_publico('ALTA_QX', $dossier->{id_cirugia}, $dossier->{id_paciente} || '', $qr_hash_aq);
my $qr_enc_aq  = $qr_url_aq;
$qr_enc_aq =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
my $qr_img_aq  = "https://api.qrserver.com/v1/create-qr-code/?size=68x68&data=$qr_enc_aq";

print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Resumen de Alta Quirúrgica - $dossier->{id_cirugia} | $org_qx->{nombre_negocio}</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght\@400;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <link rel="stylesheet" href="../css/quirofano_print.css?v=$^T">
</head>
<body class="doc-viewer-body qx-print-body">
    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$ret_alta" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>Volver</span></a>
                <div class="doc-t1-identity">
                    <div class="doc-t1-title-row">
                        <i class="bi bi-hospital" style="color:#00C0B5;"></i>
                        <h1 class="doc-t1-title">Alta Quirúrgica y Pase de Salida</h1>
                        <span class="doc-t1-folio">$dossier->{id_cirugia}</span>
                    </div>
                    <div class="doc-t1-sub">$dossier->{nombre_paciente} &bull; $org_qx->{nombre_negocio}</div>
                </div>
            </div>
            <div class="doc-t1-actions">
                <button type="button" onclick="window.print()" class="doc-btn-t1 doc-btn-t1-primary">
                    <i class="bi bi-printer-fill"></i><span>Imprimir / PDF</span>
                </button>
            </div>
        </div>
        <div class="doc-mt-tier2">
            <div class="doc-t2-pills">
                <span class="doc-meta-pill is-norm"><i class="bi bi-shield-check"></i> NOM-004 &bull; NOM-024</span>
                <span class="doc-meta-pill is-info"><i class="bi bi-calendar3"></i> $dossier->{fecha} $dossier->{hora}</span>
                <span class="doc-meta-pill">Pase: $folio_pase</span>
            </div>
        </div>
    </header>

    <div class="print-sheet">
        <!-- Encabezado Legal Real de la Organización -->
        <header class="print-header">
            <div style="display:flex;align-items:center;gap:12px;">
                <img src="$org_qx->{logo_url}" alt="$org_qx->{nombre_negocio}" class="doc-org-logo" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                <div>
                    <h1 class="org-title">$org_qx->{nombre_negocio}</h1>
                    <p class="org-sub">@{[$org_qx->{clues} ? "CLUES: $org_qx->{clues} &bull; " : '']}@{[$org_qx->{rfc} ? "RFC: $org_qx->{rfc} &bull; " : '']}$org_qx->{domicilio}</p>
                    <p class="org-sub">Unidad Quirúrgica &bull; Expediente Clínico conforme a NOM-004-SSA3-2012 y NOM-024-SSA3-2012</p>
                </div>
            </div>
            <div class="folio-box">
                <div><strong>FOLIO QX:</strong> $dossier->{id_cirugia}</div>
                <div><strong>EXP. FÍSICO:</strong> $dossier->{expediente_fisico_folio}</div>
                <div><strong>MODALIDAD:</strong> $dossier->{tipo_cirugia}</div>
                <div><strong>FECHA:</strong> $dossier->{fecha} $dossier->{hora}</div>
            </div>
        </header>

        <!-- 1. Identificación y Resumen Clínico -->
        <section class="print-section">
            <h2 class="sec-title">1. RESUMEN CLÍNICO DE ALTA QUIRÚRGICA</h2>
            <table class="info-grid">
                <tr>
                    <td><strong>Paciente:</strong> $dossier->{nombre_paciente} (#$dossier->{id_paciente})</td>
                    <td><strong>Sala Quirúrgica:</strong> $dossier->{sala} (Renta: $dossier->{id_sala_renta})</td>
                    <td><strong>Habitación:</strong> $dossier->{habitacion_asignada}</td>
                </tr>
                <tr>
                    <td><strong>Cirujano Titular:</strong> $dossier->{nombre_medico}</td>
                    <td><strong>Anestesiólogo:</strong> $dossier->{nombre_anestesio}</td>
                    <td><strong>Puntaje Aldrete UCPA:</strong> $ucp->{aldrete_total} / 10 pts</td>
                </tr>
                <tr>
                    <td colspan="2"><strong>Procedimiento Realizado:</strong> $dossier->{procedimiento}</td>
                    <td><strong>Signos Vitales:</strong> TA $sv->{ta} | FC $sv->{fc} | SpO2 $sv->{spo2}%</td>
                </tr>
                <tr>
                    <td colspan="3"><strong>Diagnóstico de Egreso (CIE-10):</strong> $cie10</td>
                </tr>
            </table>
        </section>

        <!-- 2. Receta Médica de Alta -->
        <section class="print-section">
            <h2 class="sec-title">2. RECETA MÉDICA DE ALTA</h2>
            <table class="data-table">
                <thead>
                    <tr>
                        <th>Fármaco / Sustancia Activa</th>
                        <th>Dosis</th>
                        <th>Vía</th>
                        <th>Frecuencia</th>
                        <th>Duración</th>
                    </tr>
                </thead>
                <tbody>
                    $meds_rows
                </tbody>
            </table>
            <div class="indicaciones-box">
                <strong>Indicaciones Generales y Cuidados Postoperatorios:</strong><br>
                $indic
            </div>
            <div class="hash-box">
                <strong>Sello Digital / Hash e.firma (NOM-151):</strong> <code>$hash_nom</code>
            </div>
        </section>

        <!-- 3. Estado de Cuenta e Insumos 3NF (Corte de Caja Automático) -->
        <section class="print-section">
            <h2 class="sec-title">3. CORTE DE CAJA AUTOMÁTICO Y DESGLOSE DE INSUMOS (3NF)</h2>
            <table class="data-table">
                <thead>
                    <tr>
                        <th>Etapa</th>
                        <th>SKU</th>
                        <th>Concepto / Insumo 3NF</th>
                        <th>Cantidad</th>
                        <th>P. Unit Snapshot</th>
                        <th>Subtotal</th>
                    </tr>
                </thead>
                <tbody>
                    $insumos_rows
                </tbody>
            </table>

            <div class="totals-wrapper">
                <table class="totals-table">
                    <tr><td>Subtotal Insumos Consumidos (3NF):</td><td>\$$sub_3nf</td></tr>
                    <tr><td>Derecho / Renta de Sala Quirúrgica ($liq->{horas_sala} hrs):</td><td>\$$sub_sala</td></tr>
                    <tr><td><strong>Total Bruto de Cirugía:</strong></td><td><strong>\$$tot_brut</strong></td></tr>
                    <tr><td>(-) Depósito en Caja ($trm->{folio_recibo_caja}):</td><td>-\$$dep_apli</td></tr>
                    <tr class="grand-total"><td>SALDO A LIQUIDAR:</td><td>\$$sal_fin</td></tr>
                </table>
            </div>
        </section>

        <!-- 4. Firmas Reglamentarias -->
        <section class="signatures-row">
            <div class="sig-block">
                <div class="sig-line"></div>
                <strong>$dossier->{nombre_medico}</strong><br>
                <span>Médico Cirujano Tratante</span>
            </div>
            <div class="sig-block">
                <div class="sig-line"></div>
                <strong>$trm->{nombre_firmante}</strong><br>
                <span>Paciente o Familiar Responsable ($trm->{parentesco_firmante})</span>
            </div>
        </section>

        <!-- 5. Talón Desprendible: Pase de Salida -->
        <section class="pase-salida-box">
            <div class="d-flex-between">
                <div>
                    <h3 class="pase-title">PASE DE SALIDA HOSPITALARIO — MÓDULO QUIRÚRGICO</h3>
                    <p class="pase-sub">Entregar en Control de Enfermería y Vigilancia al egresar el paciente.</p>
                </div>
                <div class="pase-folio">$folio_pase</div>
            </div>
            <div class="pase-meta">
                <strong>Paciente:</strong> $dossier->{nombre_paciente} |
                <strong>Sala:</strong> $dossier->{sala} |
                <strong>Habitación:</strong> $dossier->{habitacion_asignada} |
                <strong>Estado Kanban:</strong> $dossier->{estado} |
                <strong>Autorizó:</strong> $dossier->{nombre_medico}
            </div>
        </section>

        <div class="doc-qr-strip">
            <div class="small">
                <strong>Constancia de Integridad Alta Quirúrgica (NOM-151)</strong><br>
                <span class="font-monospace" style="font-size:0.68rem;">SHA-256: $qr_hash_aq</span>
            </div>
            <img src="$qr_img_aq" alt="QR Validación Alta Quirúrgica" class="doc-qr-img">
        </div>
    </div>
</body>
</html>
HTML
1;

