#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use CGI::Carp qw(fatalsToBrowser);
use FindBin;
use File::Spec;
use open qw(:std :utf8);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');
use utils::crm_saas_core qw(asegurar_repositorio_crm validar_acceso_crm);

my $sd = check_session();
my $q  = $sd->{q};

unless ($sd->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_reportes', 'R');
unless ($ok_rbac) {
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        mensaje       => $msg_rbac,
        rol_requerido => 'Ejecutivo Ventas'
    );
    exit;
}

asegurar_repositorio_crm();

my $rep_init = lc($q->param('reporte') // 'r01_cartera');
$rep_init =~ s/[^a-z0-9_]//g;
$rep_init = 'r01_cartera' unless $rep_init ne '';

my $filtro_ej_html = $is_global
    ? qq{
                        <div class="tier2-executive-select-btn" title="Filtrar por ejecutivo comercial">
                            <i class="bi bi-person-badge text-teal"></i>
                            <select id="repFiltroEjecutivo" class="form-select form-select-sm" aria-label="Filtrar por ejecutivo">
                                <option value="">Todos los ejecutivos</option>
                            </select>
                        </div>}
    : '';

print $q->header(
    -type          => 'text/html',
    -charset       => 'UTF-8',
    -cache_control => 'no-store, no-cache, must-revalidate, max-age=0',
    -pragma        => 'no-cache'
);

render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => 'Reportes Gerenciales • CRM SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_reportes'
);

print <<HTML;
<div id="crmReportesApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_reportes_api.pl"
     data-is-global="$is_global"
     data-reporte-init="$rep_init">

    <!-- BARRA DE HERRAMIENTAS EN DOS NIVELES (HOMOLOGADA CON PACIENTES.PL / SUITE DIAMOND) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <!-- NIVEL 1: CABECERA NAVY CONTEXTUAL + ACCIONES ESTANDARIZADAS -->
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-graph-up-arrow"></i></span>
                    <span>Reportes Gerenciales SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-database-lock me-1"></i>10 Reportes &bull; /dat/crm/</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-config" id="btnRepLimpiarFiltros" title="Restablecer fechas y filtros">
                        <i class="bi bi-arrow-counterclockwise"></i><span>Restablecer</span>
                    </button>
                    <button type="button" class="btn-tier1-reservar" id="btnEjecutarReporte" title="Actualizar datos del reporte seleccionado">
                        <i class="bi bi-arrow-clockwise"></i><span>Actualizar Reporte</span>
                    </button>
                </div>
            </div>
        </div>

        <!-- NIVEL 2: BANDEJA OPERATIVA BLANCA (PRESETS + EXPORTAR + FECHAS + FILTROS + BUSCADOR) -->
        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <!-- IZQUIERDA: CONMUTADOR DE PERIODO + MENÚ COMPACTO EXPORTAR -->
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="repPresetGroup" aria-label="Periodo r&aacute;pido">
                            <button type="button" class="btn-view-toggle crm-rep-preset-btn active" data-preset="all">Hist&oacute;rico</button>
                            <button type="button" class="btn-view-toggle crm-rep-preset-btn" data-preset="month">Mes actual</button>
                            <button type="button" class="btn-view-toggle crm-rep-preset-btn" data-preset="30d">30 d&iacute;as</button>
                            <button type="button" class="btn-view-toggle crm-rep-preset-btn" data-preset="next60d">Pr&oacute;x. 60d</button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle"
                                    type="button"
                                    id="dropdownReportesExport"
                                    data-bs-toggle="dropdown"
                                    data-bs-display="static"
                                    aria-expanded="false"
                                    title="Exportar o imprimir reporte actual">
                                <span class="d-flex align-items-center gap-1.5">
                                    <i class="bi bi-file-earmark-bar-graph text-teal"></i>
                                    <span>Exportar</span>
                                </span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4 p-1" aria-labelledby="dropdownReportesExport" style="min-width: 215px;">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1" style="font-size: 0.68rem; letter-spacing: 0.05em;">Exportaci&oacute;n Gerencial</div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-rep-export" data-idx="0">
                                    <i class="bi bi-clipboard text-primary"></i> Copiar al portapapeles
                                </button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-rep-export" data-idx="1">
                                    <i class="bi bi-file-earmark-excel text-success"></i> Exportar a Excel (.xlsx)
                                </button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-rep-export" data-idx="2">
                                    <i class="bi bi-filetype-csv text-info"></i> Exportar a CSV (.csv)
                                </button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-rep-export" data-idx="3">
                                    <i class="bi bi-file-earmark-pdf text-danger"></i> Exportar a PDF
                                </button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-rep-export" data-idx="4">
                                    <i class="bi bi-printer-fill text-teal"></i> Imprimir Reporte
                                </button>
                            </div>
                        </div>
                        <div id="reportesExportSlot" class="d-none"></div>
                    </div>

                    <!-- DERECHA: RANGO DE FECHAS + FILTROS EJECUTIVOS + BUSCADOR LOCAL -->
                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="crm-rep-date-pill" title="Rango de fechas del reporte">
                            <i class="bi bi-calendar3 text-teal"></i>
                            <input type="date" id="repDesde" aria-label="Fecha desde">
                            <span class="crm-rep-date-sep">&mdash;</span>
                            <input type="date" id="repHasta" aria-label="Fecha hasta">
                        </div>

                        $filtro_ej_html

                        <div class="tier2-executive-select-btn" title="Filtrar por producto SaaS">
                            <i class="bi bi-box-seam text-teal"></i>
                            <select id="repFiltroProducto" class="form-select form-select-sm" aria-label="Filtrar por producto">
                                <option value="">Todos los productos</option>
                            </select>
                        </div>

                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="repSearchInput" placeholder="Buscar en resultados..." aria-label="Buscar en reporte">
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- CATÁLOGO UNIFORME DE LOS 10 REPORTES GERENCIALES (GRID 5x2) -->
    <section class="crm-rep-catalog-card shadow-sm mb-3 no-print">
        <div class="crm-rep-catalog-head">
            <span class="crm-rep-catalog-label">
                <i class="bi bi-grid-1x2-fill text-teal"></i>
                <span>Cat&aacute;logo de Reportes Gerenciales (selecci&oacute;n directa)</span>
            </span>
            <span class="crm-rep-source-chip" id="repMetaFuente">
                <i class="bi bi-shield-check text-teal"></i>
                <span>Fuente: <code>dat/crm/</code></span>
            </span>
        </div>
        <div class="crm-rep-catalog-grid" id="repCatalogGrid"></div>
    </section>

    <!-- FRANJA ÚNICA DE 4 INDICADORES KPI DINÁMICOS -->
    <section class="crm-rep-kpi-grid mb-3" id="repKpiCards"></section>

    <!-- TARJETA PRINCIPAL DE TABLA GERENCIAL (HOMOLOGADA CON FINANZAS.PL TAB=INGRESOS) -->
    <section class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon" id="repHeadIcon"><i class="bi bi-graph-up-arrow"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate" id="repTituloTabla">Cargando reporte...</h6>
                    <div class="crm-rep-table-sub text-truncate" id="repSubtituloTabla">&nbsp;</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill" id="repRangoBadge">Hist&oacute;rico completo</span>
                <span id="repGeneradoEn"></span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap" id="repTableContainer">
                <table id="tablaCrmReporte" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead><tr><th>Cargando...</th></tr></thead>
                    <tbody></tbody>
                </table>
            </div>
        </div>
    </section>
</div>

<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/buttons/2.4.2/css/buttons.bootstrap5.min.css">
<script src="https://cdn.datatables.net/1.13.7/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.7/js/dataTables.bootstrap5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/dataTables.buttons.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.bootstrap5.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jszip/3.10.1/jszip.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/pdfmake.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/vfs_fonts.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.html5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.print.min.js"></script>
<script src="../js/crm_reportes.js?v=6B.3"></script>
HTML

render_bottom_nav(
    role          => $role,
    pagina_actual => 'crm_reportes'
);

print "</body></html>\n";
