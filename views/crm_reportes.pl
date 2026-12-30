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
    ? qq{<select id="repFiltroEjecutivo" class="form-select form-select-sm rounded-pill" style="width:auto;" aria-label="Filtrar por ejecutivo"><option value="">Todos los ejecutivos</option></select>}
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
     class="content-wrapper container-mobile-flush crm-saas-root p-1 p-md-3"
     data-api-url="../api/crm_reportes_api.pl"
     data-is-global="$is_global"
     data-reporte-init="$rep_init">

    <!-- ENCABEZADO EJECUTIVO 3-TIER -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-graph-up-arrow"></i></span>
                    <span>Reportes Gerenciales SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-database-lock me-1"></i>10 Reportes &bull; /dat/crm/</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <div class="dropdown">
                        <button type="button" class="btn-tier1-config crm-mobile-touch-btn dropdown-toggle" data-bs-toggle="dropdown" aria-expanded="false">
                            <i class="bi bi-download"></i><span>Exportar</span>
                        </button>
                        <ul class="dropdown-menu dropdown-menu-end shadow-sm border-0 rounded-3 p-1">
                            <li><button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-rep-export" data-idx="0"><i class="bi bi-clipboard text-secondary"></i>Copiar al portapapeles</button></li>
                            <li><button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-rep-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel (.xlsx)</button></li>
                            <li><button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-rep-export" data-idx="2"><i class="bi bi-filetype-csv text-primary"></i>CSV (.csv)</button></li>
                            <li><button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-rep-export" data-idx="3"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF Gerencial</button></li>
                            <li><hr class="dropdown-divider my-1"></li>
                            <li><button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-rep-export" data-idx="4"><i class="bi bi-printer text-navy"></i>Imprimir reporte</button></li>
                        </ul>
                    </div>
                    <button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnEjecutarReporte">
                        <i class="bi bi-play-circle-fill"></i><span>Generar Reporte</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <select id="repSelector" class="form-select form-select-sm rounded-pill" style="min-width:250px;max-width:340px;" aria-label="Seleccionar reporte gerencial">
                            <option value="r01_cartera">1. Cartera de Clientes y Conversi&oacute;n</option>
                            <option value="r02_mrr_plan">2. MRR / ARR por Plan y Producto</option>
                            <option value="r03_ingresos">3. Ingresos Cobrados Reales</option>
                            <option value="r04_morosidad">4. Cuentas por Cobrar y Morosidad (Aging)</option>
                            <option value="r05_vencimientos">5. Pr&oacute;ximos Vencimientos y Renovaciones</option>
                            <option value="r06_churn">6. Churn, Cancelaciones y Suspensiones</option>
                            <option value="r07_productividad">7. Productividad por Ejecutivo Comercial</option>
                            <option value="r08_acceso">8. Trazabilidad de Control de Acceso SaaS</option>
                            <option value="r09_comunicaciones">9. Efectividad de Comunicaciones y Cron</option>
                            <option value="r10_tickets">10. SLA y Volumen de Atenci&oacute;n a Clientes</option>
                        </select>

                        <div class="d-flex align-items-center gap-1 flex-wrap">
                            <input type="date" id="repDesde" class="form-control form-control-sm rounded-pill" style="width:142px;" aria-label="Fecha desde" title="Fecha desde">
                            <span class="small text-muted">a</span>
                            <input type="date" id="repHasta" class="form-control form-control-sm rounded-pill" style="width:142px;" aria-label="Fecha hasta" title="Fecha hasta">
                            <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill px-2" id="btnRepLimpiarFechas" title="Ver hist&oacute;rico completo">Todo</button>
                        </div>

                        $filtro_ej_html
                        <select id="repFiltroProducto" class="form-select form-select-sm rounded-pill" style="width:auto;" aria-label="Filtrar por producto">
                            <option value="">Todos los productos</option>
                        </select>
                    </div>

                    <div class="tier2-search-pill ms-auto">
                        <i class="bi bi-search text-teal"></i>
                        <input type="search" id="repSearchInput" placeholder="Filtrar resultados en tabla..." aria-label="Filtrar resultados">
                    </div>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group" id="repKpiStrip">
                        <span class="tier3-kpi-chip"><i class="bi bi-hourglass-split text-primary"></i>Cargando indicadores...</span>
                    </div>
                    <span class="small text-muted d-none d-lg-inline" id="repMetaFuente">
                        <i class="bi bi-shield-check text-teal me-1"></i>Conciliado desde <code>dat/crm/</code>
                    </span>
                </div>
            </div>
        </div>
    </header>

    <!-- SELECTOR RÁPIDO DE LOS 10 REPORTES -->
    <section class="card card-mobile-flush shadow-sm mb-3 crm-saas-card no-print">
        <div class="card-body py-2 px-3">
            <div class="d-flex align-items-center justify-content-between flex-wrap gap-2 mb-2">
                <span class="small text-muted"><i class="bi bi-grid-3x3-gap-fill text-teal me-1"></i>Cat&aacute;logo de los 10 Reportes Gerenciales (acceso directo):</span>
                <div class="d-flex align-items-center gap-1 flex-wrap">
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill py-0 px-2 js-rep-preset" data-preset="all">Hist&oacute;rico</button>
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill py-0 px-2 js-rep-preset" data-preset="month">Mes actual</button>
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill py-0 px-2 js-rep-preset" data-preset="30d">&Uacute;ltimos 30d</button>
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill py-0 px-2 js-rep-preset" data-preset="next60d">Pr&oacute;ximos 60d</button>
                </div>
            </div>
            <div class="d-flex flex-wrap gap-1" id="repQuickPills"></div>
        </div>
    </section>

    <!-- TARJETAS KPI DINÁMICAS DEL REPORTE ACTIVO -->
    <section class="row g-2 g-md-3 mb-3" id="repKpiCards"></section>

    <!-- TABLA GERENCIAL EXPORTABLE -->
    <section class="card card-mobile-flush shadow-sm mb-4 crm-saas-card">
        <div class="card-header bg-transparent border-bottom py-2 px-3 d-flex justify-content-between align-items-center flex-wrap gap-2">
            <div>
                <h6 class="mb-0 text-navy" id="repTituloTabla">Cargando reporte...</h6>
                <div class="small text-muted" id="repSubtituloTabla">&nbsp;</div>
            </div>
            <div class="text-end small text-muted">
                <span id="repRangoBadge" class="badge bg-light text-dark border rounded-pill me-1">Hist&oacute;rico</span>
                <span id="repGeneradoEn"></span>
            </div>
        </div>
        <div class="card-body p-2 p-md-3">
            <div class="crm-saas-table-wrap" id="repTableContainer">
                <table id="tablaCrmReporte" class="table table-diamond crm-saas-table w-100 m-0 border-0">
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
<script src="../js/crm_reportes.js?v=6B.1"></script>
HTML

render_bottom_nav(
    role          => $role,
    pagina_actual => 'crm_reportes'
);

print "</body></html>\n";
