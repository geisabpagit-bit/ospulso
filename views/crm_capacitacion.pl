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
my $id_empresa = $sd->{id_empresa} // 0;

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_capacitacion', 'R');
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
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_capacitacion', 'U', $id_usuario) ? 1 : 0;

print $q->header(
    -type          => 'text/html',
    -charset       => 'UTF-8',
    -cache_control => 'no-store, no-cache, must-revalidate, max-age=0',
    -pragma        => 'no-cache'
);

render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => 'Capacitación • Manuales Oficiales OSpulso',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    id_medico     => $id_usuario,
    pagina_actual => 'crm_capacitacion'
);

print <<HTML;
<div id="crmCapacitacionApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/capacitacion_api.pl"
     data-can-update="$can_update">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-mortarboard-fill"></i></span>
                    <span>Capacitaci&oacute;n</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-book-half me-1"></i>Fuente de Verdad GEISABPA (HTML5 + PDF)</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-config" id="btnRecargarCapLista">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Recargar Lista</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="capPerfilPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-perfil="ALL"><span>Todos los perfiles</span><span class="pill-count" id="cntCapAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-perfil="Ejecutivo Ventas"><span>Ejecutivo Ventas</span></button>
                        </div>
                    </div>

                    <div class="tier2-search-pill ms-auto">
                        <i class="bi bi-search text-teal"></i>
                        <input type="search" id="capSearchInput" placeholder="Buscar folio CAP-, manual o perfil..." aria-label="Buscar manual">
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- FRANJA ÚNICA DE 4 KPIs -->
    <section class="crm-rep-kpi-grid mb-3">
        <div class="crm-rep-kpi-card tone-primary">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Manuales Activos</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCapTotal">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-journal-bookmark"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Versi&oacute;n HTML5</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCapHtml">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-filetype-html"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-warning">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Versi&oacute;n PDF</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCapPdf">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-file-earmark-pdf"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-info">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">&Uacute;ltima Actualizaci&oacute;n</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCapFecha">&mdash;</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-clock-history"></i></span>
        </div>
    </section>

    <!-- TABLA DE MANUALES (PATRÓN DIAMOND FINANZAS-COMPACT v1.0 — 6 COLUMNAS) -->
    <section class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-mortarboard"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Biblioteca Oficial de Capacitaci&oacute;n por Perfil</h6>
                    <div class="crm-rep-table-sub text-truncate">Manuales sincronizados HTML5 + PDF &bull; Usa el &iacute;cono <i class="bi bi-arrow-repeat"></i> para actualizar desde la fuente de verdad</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">GEISABPA &bull; docs/capacitacion/</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table id="tablaCrmCapacitacion" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:14%;">Folio / Versi&oacute;n</th>
                            <th style="width:30%;">Manual / Programa</th>
                            <th style="width:15%;" class="text-center">Perfil Destino</th>
                            <th style="width:15%;" class="text-center">Formatos</th>
                            <th style="width:12%;" class="text-center">Actualizado</th>
                            <th style="width:14%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                    <tfoot>
                        <tr>
                            <th colspan="6" class="text-end" id="tfootCapResumen">Total en vista: 0 manuales</th>
                        </tr>
                    </tfoot>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL MANDANTE PLANO (RESUMEN DE PERFIL Y ACCIONES PERMITIDAS/RESTRINGIDAS) -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmCapDrawer" aria-labelledby="crmCapDrawerTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="crmCapDrawerTitle">Detalle del Manual</h6>
            <span class="crm-drawer-sub" id="crmCapDrawerSub">Alcance por perfil</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="crmCapDrawerBody"></div>
</div>

<!-- MODAL VISOR HTML5 EMBED -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCapViewer" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-book-half"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="capViewerTitle">Visor de Capacitaci&oacute;n</h5>
                        <small class="text-white-50" id="capViewerSub">HTML5 Oficial GEISABPA</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body p-0">
                <iframe id="capViewerIframe" title="Manual de Capacitación" class="w-100 border-0" style="height:72vh;"></iframe>
            </div>
            <div class="modal-footer">
                <a href="#" target="_blank" rel="noopener" id="capViewerBtnNewTab" class="btn btn-sm btn-outline-primary rounded-pill px-3 crm-mobile-touch-btn">
                    <i class="bi bi-box-arrow-up-right me-1"></i>Abrir pesta&ntilde;a
                </a>
                <a href="#" target="_blank" rel="noopener" id="capViewerBtnPdf" class="btn btn-sm btn-blue-deep rounded-pill px-3 crm-mobile-touch-btn">
                    <i class="bi bi-file-earmark-pdf me-1"></i>Abrir PDF
                </a>
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cerrar</button>
            </div>
        </div>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<script src="https://cdn.datatables.net/1.13.7/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.7/js/dataTables.bootstrap5.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js"></script>
<script src="../js/crm_capacitacion.js?v=$^T"></script>
HTML

render_bottom_nav('crm_capacitacion');

print <<HTML;
</body>
</html>
HTML
1;
