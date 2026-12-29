#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use CGI::Carp qw(fatalsToBrowser);
use FindBin;
use File::Spec;
use POSIX qw(strftime);
use open qw(:std :utf8);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla_hashes
);

my $sd = check_session();
my $q  = $sd->{q};

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_cobranza', 'R');
unless ($ok_rbac) {
    print $q->header(-type => 'text/html', -charset => 'UTF-8', -status => '403 Forbidden');
    print "<!DOCTYPE html><html lang='es'><body style='font-family:sans-serif;padding:2rem;'><h3>Acceso denegado</h3><p>$msg_rbac</p></body></html>";
    exit;
}

asegurar_repositorio_crm();
my $id_pago = $q->param('id_pago') // '';
$id_pago =~ s/[^A-Za-z0-9\-_]//g;

my $pagos    = leer_crm_tabla_hashes('crm_pagos.dat');
my ($pago)   = grep { ($_->{ID_PAGO} // '') eq $id_pago } @$pagos;

unless ($pago) {
    print $q->header(-type => 'text/html', -charset => 'UTF-8', -status => '404 Not Found');
    print "<!DOCTYPE html><html lang='es'><body style='font-family:sans-serif;padding:2rem;'><h3>Comprobante no encontrado</h3><p>El folio de pago solicitado no existe.</p></body></html>";
    exit;
}

my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
my ($cli)    = grep { ($_->{ID_CLIENTE} // '') eq ($pago->{ID_CLIENTE} // '') } @$clientes;

my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
if ($role ne 'Administrador Global' && $cli && ($cli->{ID_EJECUTIVO} // '') ne $id_usuario) {
    print $q->header(-type => 'text/html', -charset => 'UTF-8', -status => '403 Forbidden');
    print "<!DOCTYPE html><html lang='es'><body style='font-family:sans-serif;padding:2rem;'><h3>Acceso restringido</h3><p>No tiene permiso para consultar comprobantes de este cliente.</p></body></html>";
    exit;
}

my $apps   = leer_crm_tabla_hashes('crm_aplicaciones_pago.dat');
my $cargos = leer_crm_tabla_hashes('crm_cargos.dat');
my %cg_map = map { $_->{ID_CARGO} => $_ } @$cargos;
my @apps_pg = grep { ($_->{ID_PAGO} // '') eq $id_pago } @$apps;

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $cli_nom   = _esc($cli ? $cli->{NOMBRE_COMERCIAL} : $pago->{ID_CLIENTE});
my $cli_razon = _esc($cli ? ($cli->{RAZON_SOCIAL} || $cli->{NOMBRE_COMERCIAL}) : '');
my $cli_rfc   = _esc($cli ? ($cli->{RFC} || 'No registrado') : 'No registrado');
my $cli_mail  = _esc($cli ? ($cli->{CORREO} || '') : '');
my $folio_esc = _esc($pago->{ID_PAGO});
my $f_pago    = _esc($pago->{FECHA_PAGO});
my $metodo    = _esc($pago->{METODO_PAGO});
my $ref       = _esc($pago->{REFERENCIA} || 'N/A');
my $recibido  = sprintf('%.2f', ($pago->{IMPORTE_TOTAL} // 0) + 0);
my $aplicado  = sprintf('%.2f', ($pago->{IMPORTE_APLICADO} // 0) + 0);
my $favor     = sprintf('%.2f', ($pago->{SALDO_FAVOR} // 0) + 0);
my $notas     = _esc($pago->{NOTAS} || 'Pago recibido para servicios SaaS OSpulso.');
my $emitido   = strftime('%Y-%m-%d %H:%M', localtime());

my $filas_html = '';
if (@apps_pg) {
    foreach my $a (@apps_pg) {
        my $cg   = $cg_map{$a->{ID_CARGO} // ''} || {};
        my $conc = _esc($cg->{CONCEPTO} || 'Cargo SaaS');
        my $sub  = _esc($cg->{ID_SUSCRIPCION} || '—');
        my $imp  = sprintf('%.2f', ($a->{IMPORTE_APLICADO} // 0) + 0);
        my $cid  = _esc($a->{ID_CARGO});
        $filas_html .= qq{
            <tr>
                <td class="font-monospace fw-bold">$cid</td>
                <td>$conc</td>
                <td class="font-monospace">$sub</td>
                <td class="text-end fw-bold">\$$imp MXN</td>
            </tr>
        };
    }
} else {
    $filas_html = qq{
        <tr>
            <td colspan="3" class="text-muted">Anticipo comercial registrado como Saldo a Favor del cliente</td>
            <td class="text-end fw-bold">\$$favor MXN</td>
        </tr>
    };
}

print $q->header(-type => 'text/html', -charset => 'UTF-8');

print <<HTML;
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Comprobante de Pago SaaS $folio_esc — OSpulso</title>
    <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons@1.11.3/font/bootstrap-icons.min.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/ospulso_master_v2.css?v=$^T">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
</head>
<body class="bg-light">
    <div class="container py-3">
        <!-- BARRA SUPERIOR CONTROLADA (.no-print) -->
        <div class="no-print d-flex flex-wrap justify-content-between align-items-center gap-2 bg-white border rounded-4 p-3 shadow-sm mb-3">
            <div class="d-flex align-items-center gap-2">
                <span class="badge bg-primary rounded-pill px-3 py-2"><i class="bi bi-receipt me-1"></i>Comprobante $folio_esc</span>
                <span class="small text-muted d-none d-sm-inline">Ajuste 1 Hoja Carta (WYSIWYG)</span>
            </div>
            <div class="d-flex flex-wrap gap-2">
                <button type="button" id="btnDescargarPdfCrm" class="btn btn-sm btn-success rounded-pill px-3 fw-bold">
                    <i class="bi bi-file-earmark-pdf-fill me-1"></i>Descargar PDF Carta
                </button>
                <button type="button" id="btnImprimirCompCrm" class="btn btn-sm btn-primary rounded-pill px-3 fw-bold">
                    <i class="bi bi-printer-fill me-1"></i>Imprimir
                </button>
                <button type="button" id="btnCerrarCompCrm" class="btn btn-sm btn-light border rounded-pill px-3 fw-semibold">
                    Cerrar
                </button>
            </div>
        </div>

        <!-- LIENZO WYSIWYG 1:1 PARA IMPRESIÓN Y PDF CARTA -->
        <article id="crmComprobanteSheet" class="doc-card bg-white border rounded-4 shadow-sm p-4 mx-auto" style="max-width: 820px;"
                 data-folio="$folio_esc">
            <div class="d-flex justify-content-between align-items-start flex-wrap gap-3 pb-3 mb-3 border-bottom border-2" style="border-color: #19B7A5 !important;">
                <div>
                    <div class="fw-bold fs-4" style="color:#0A2A66;">OSpulso SaaS</div>
                    <div class="small text-muted">Comprobante Interno de Pago de Suscripci&oacute;n</div>
                    <div class="small text-muted">Documento comercial no fiscal (Modo documental previo a PAC)</div>
                </div>
                <div class="text-end">
                    <div class="small text-uppercase text-muted fw-bold">Folio de Pago</div>
                    <div class="fs-5 fw-bold font-monospace" style="color:#0A2A66;">$folio_esc</div>
                    <div class="small text-muted">Fecha pago: <strong>$f_pago</strong></div>
                </div>
            </div>

            <div class="row g-3 mb-4">
                <div class="col-md-7">
                    <div class="p-3 rounded-3 bg-light border">
                        <div class="small text-uppercase fw-bold text-muted mb-1">Titular / Cliente</div>
                        <div class="fw-bold" style="color:#0A2A66;">$cli_nom</div>
                        <div class="small text-secondary">Raz&oacute;n Social: $cli_razon</div>
                        <div class="small text-secondary">RFC: <span class="font-monospace">$cli_rfc</span></div>
                        <div class="small text-secondary">Correo: $cli_mail</div>
                    </div>
                </div>
                <div class="col-md-5">
                    <div class="p-3 rounded-3 bg-light border h-100">
                        <div class="small text-uppercase fw-bold text-muted mb-1">Datos de Operaci&oacute;n</div>
                        <div class="small"><strong>M&eacute;todo:</strong> $metodo</div>
                        <div class="small"><strong>Referencia:</strong> <span class="font-monospace">$ref</span></div>
                        <div class="small"><strong>Emitido:</strong> $emitido</div>
                    </div>
                </div>
            </div>

            <div class="table-responsive mb-4">
                <table class="table table-bordered align-middle mb-0 small">
                    <thead style="background:#0A2A66;color:#ffffff;">
                        <tr>
                            <th>CARGO</th>
                            <th>CONCEPTO</th>
                            <th>SUSCRIPCI&Oacute;N</th>
                            <th class="text-end">APLICADO</th>
                        </tr>
                    </thead>
                    <tbody>
                        $filas_html
                    </tbody>
                </table>
            </div>

            <div class="row g-3 align-items-end mb-4">
                <div class="col-md-7">
                    <div class="small text-muted"><strong>Observaciones:</strong> $notas</div>
                </div>
                <div class="col-md-5">
                    <div class="border rounded-3 p-3 bg-light">
                        <div class="d-flex justify-content-between small mb-1"><span>Total Recibido:</span><strong>\$$recibido MXN</strong></div>
                        <div class="d-flex justify-content-between small mb-1"><span>Aplicado a Cargos:</span><strong>\$$aplicado MXN</strong></div>
                        <div class="d-flex justify-content-between small pt-2 border-top fw-bold" style="color:#0A2A66;"><span>Saldo a Favor Restante:</span><span>\$$favor MXN</span></div>
                    </div>
                </div>
            </div>

            <div class="pt-3 border-top d-flex justify-content-between align-items-center flex-wrap gap-2 small text-muted">
                <span><i class="bi bi-shield-check text-success me-1"></i>Trazabilidad auditada en OSpulso CRM SaaS (/dat/crm/)</span>
                <span>Documento generado electr&oacute;nicamente</span>
            </div>
        </article>
    </div>

    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js"></script>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js"></script>
    <script src="../js/doc_wysiwyg_pdf.js?v=$^T"></script>
HTML

print <<'JS';
    <script>
    (function () {
        var sheet = document.getElementById('crmComprobanteSheet');
        var folio = sheet ? (sheet.dataset.folio || 'Comprobante') : 'Comprobante';

        document.getElementById('btnImprimirCompCrm')?.addEventListener('click', function () {
            window.print();
        });
        document.getElementById('btnCerrarCompCrm')?.addEventListener('click', function () {
            window.close();
        });
        document.getElementById('btnDescargarPdfCrm')?.addEventListener('click', function () {
            if (window.OSpulsoWysiwygPdf && typeof window.OSpulsoWysiwygPdf.downloadElementPdf === 'function') {
                window.OSpulsoWysiwygPdf.downloadElementPdf(sheet, {
                    filename: 'Comprobante_SaaS_' + folio + '.pdf',
                    mode: 'single-page-letter'
                });
            } else {
                window.print();
            }
        });
    })();
    </script>
</body>
</html>
JS
1;
