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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_planes', 'R');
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

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_planes', 'C', $id_usuario) ? 1 : 0;
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_planes', 'U', $id_usuario) ? 1 : 0;

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $user_esc = _esc($usuario);
my $role_esc = _esc($role);

my $btn_nuevo_prod = $can_create
    ? qq{<button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnNuevoProducto"><i class="bi bi-box-seam-fill"></i><span>Nuevo Producto</span></button>}
    : '';
my $btn_nuevo_plan = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnNuevoPlan"><i class="bi bi-plus-circle-fill"></i><span>Nuevo Plan</span></button>}
    : '';
my $btn_seed_base = $can_create
    ? qq{<button type="button" class="tier3-link-btn border-0 bg-transparent d-none" id="btnSeedCatalogoBase"><i class="bi bi-magic"></i><span>Cargar cat&aacute;logo base OSpulso</span></button>}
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
    titulo      => 'Productos y Planes SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_planes'
);

print <<HTML;
<div id="crmPlanesApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_planes_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-layers-fill"></i></span>
                    <span>Productos y Planes SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex" id="lblHeaderPlanesTotal">Cat&aacute;logo Comercial</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_nuevo_prod
                    <button type="button" class="btn-tier1-config" id="btnRecargarPlanes" title="Actualizar cat&aacute;logo">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    $btn_nuevo_plan
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="planesEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span><span class="pill-count" id="cntPlAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="1"><span>Activos</span><span class="pill-count" id="cntPlAct">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="0"><span>Inactivos</span><span class="pill-count" id="cntPlIna">0</span></button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle" type="button" id="dropdownPlanesExport" data-bs-toggle="dropdown" data-bs-display="static" aria-expanded="false">
                                <span class="d-flex align-items-center gap-1.5"><i class="bi bi-file-earmark-bar-graph text-teal"></i><span>Exportar</span></span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4 p-1" aria-labelledby="dropdownPlanesExport" style="min-width: 210px;">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1" style="font-size: 0.68rem; letter-spacing: 0.05em;">Cat&aacute;logo de Planes</div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-pl-export" data-idx="0"><i class="bi bi-clipboard text-primary"></i>Copiar</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-pl-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-pl-export" data-idx="2"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF</button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-pl-export" data-idx="3"><i class="bi bi-printer-fill text-teal"></i>Imprimir</button>
                            </div>
                        </div>
                        <div id="planesExportSlot" class="d-none"></div>
                    </div>

                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-executive-select-btn" title="Filtrar por producto">
                            <i class="bi bi-box-seam text-teal"></i>
                            <select id="filtroProductoPlan" class="form-select form-select-sm" aria-label="Filtrar por producto">
                                <option value="ALL">Todos los productos</option>
                            </select>
                        </div>
                        <div class="tier2-executive-select-btn" title="Filtrar por periodicidad">
                            <i class="bi bi-calendar3 text-teal"></i>
                            <select id="filtroPeriodicidadPlan" class="form-select form-select-sm" aria-label="Filtrar por periodicidad">
                                <option value="ALL">Todas las periodicidades</option>
                                <option value="Mensual">Mensual</option>
                                <option value="Bimestral">Bimestral</option>
                                <option value="Trimestral">Trimestral</option>
                                <option value="Semestral">Semestral</option>
                                <option value="Anual">Anual</option>
                            </select>
                        </div>
                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="planesSearchInput" placeholder="Buscar plan, c&oacute;digo o capacidad..." aria-label="Buscar plan">
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- FRANJA ÚNICA DE 4 KPIs -->
    <section class="crm-rep-kpi-grid mb-3">
        <div class="crm-rep-kpi-card tone-primary">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Productos SaaS</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiTotalProductos">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-box-seam"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Planes Activos</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiPlanesActivos">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-layers"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-info">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Planes Inactivos</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiPlanesInactivos">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-pause-circle"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-warning">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Fuente Aislada</div>
                <div class="crm-rep-kpi-val text-truncate">crm_planes.dat</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-hdd-stack"></i></span>
        </div>
    </section>

    <!-- TARJETAS DE PRODUCTOS SAAS -->
    <section class="crm-rep-table-card mb-3">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-box-seam"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Productos SaaS Registrados</h6>
                    <div class="crm-rep-table-sub text-truncate">Cada producto agrupa m&uacute;ltiples planes, periodicidades y d&iacute;as de gracia</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                $btn_seed_base
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="row g-2" id="gridProductosCrm">
                <div class="col-12 text-center py-3 crm-rep-secondary">Cargando productos...</div>
            </div>
        </div>
    </section>

    <!-- TABLA SERVER-SIDE DE PLANES (PATRÓN DIAMOND FINANZAS-COMPACT v1.0 — 6 COLUMNAS) -->
    <section class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-layers"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Cat&aacute;logo de Planes y Precios SaaS</h6>
                    <div class="crm-rep-table-sub text-truncate">Normalizaci&oacute;n autom&aacute;tica de MRR equivalente y vigencias por producto</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">dat/crm/crm_planes.dat</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table id="tablaCrmPlanes" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:29%;">Plan / C&oacute;digo</th>
                            <th style="width:19%;">Producto</th>
                            <th style="width:15%;" class="text-center">Periodicidad / Gracia</th>
                            <th style="width:16%;" class="text-end">Precio / MRR</th>
                            <th style="width:11%;" class="text-center">Estado</th>
                            <th style="width:10%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                    <tfoot>
                        <tr>
                            <th colspan="3" class="text-end" id="tfootPlanesResumen">Total en vista: 0 planes</th>
                            <th class="text-end crm-rep-tfoot-accent" id="tfootPlanesMrr">MRR Prom: \$0.00</th>
                            <th colspan="2"></th>
                        </tr>
                    </tfoot>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- MODAL PRODUCTO SAAS -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCrmProducto" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content">
            <form id="formCrmProducto">
                <input type="hidden" name="action" value="save_producto">
                <input type="hidden" name="id_producto" id="prd_id" value="">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-box-seam-fill"></i></span>
                        <div>
                            <h5 class="modal-title mb-0" id="modalProductoTitulo">Nuevo Producto SaaS</h5>
                            <small class="text-white-50">Cat&aacute;logo comercial aislado en dat/crm/</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-3">
                    <div class="row g-2">
                        <div class="col-sm-5">
                            <label class="form-label-compact" for="prd_codigo">C&oacute;digo *</label>
                            <input type="text" class="form-control form-control-compact text-uppercase" id="prd_codigo" name="codigo" required placeholder="OSPULSO-CORE">
                        </div>
                        <div class="col-sm-7">
                            <label class="form-label-compact" for="prd_tipo">Tipo de Producto</label>
                            <select class="form-select form-control-compact" id="prd_tipo" name="tipo_producto">
                                <option value="SaaS Core">SaaS Core</option>
                                <option value="Add-On">M&oacute;dulo Add-On</option>
                                <option value="Implementación">Implementaci&oacute;n / Servicio</option>
                                <option value="Otro">Otro</option>
                            </select>
                        </div>
                        <div class="col-12">
                            <label class="form-label-compact" for="prd_nombre">Nombre del Producto *</label>
                            <input type="text" class="form-control form-control-compact" id="prd_nombre" name="nombre" required placeholder="Ej: OSpulso Expediente &amp; Cl&iacute;nica">
                        </div>
                        <div class="col-12">
                            <label class="form-label-compact" for="prd_desc">Descripci&oacute;n Comercial</label>
                            <textarea class="form-control" id="prd_desc" name="descripcion" rows="3" placeholder="Alcance funcional incluido en este producto..."></textarea>
                        </div>
                        <div class="col-12">
                            <label class="form-label-compact" for="prd_activo">Disponibilidad</label>
                            <select class="form-select form-control-compact" id="prd_activo" name="activo">
                                <option value="1">Activo (disponible para contratar)</option>
                                <option value="0">Inactivo</option>
                            </select>
                        </div>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn" id="btnGuardarProducto"><i class="bi bi-check2-circle me-1"></i>Guardar Producto</button>
                </div>
            </form>
        </div>
    </div>
</div>

<!-- MODAL PLAN Y PRECIO SAAS -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCrmPlan" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <form id="formCrmPlan">
                <input type="hidden" name="action" value="save_plan">
                <input type="hidden" name="id_plan" id="pln_id" value="">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-layers-fill"></i></span>
                        <div>
                            <h5 class="modal-title mb-0" id="modalPlanTitulo">Nuevo Plan SaaS</h5>
                            <small class="text-white-50">Precio de lista, periodicidad, gracia y capacidades incluidas</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-3">
                    <div class="row g-2">
                        <div class="col-md-6">
                            <label class="form-label-compact" for="pln_producto">Producto SaaS *</label>
                            <select class="form-select form-control-compact" id="pln_producto" name="id_producto" required></select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="pln_codigo">C&oacute;digo de Plan *</label>
                            <input type="text" class="form-control form-control-compact text-uppercase" id="pln_codigo" name="codigo" required placeholder="OSP-INT-M">
                        </div>
                        <div class="col-md-8">
                            <label class="form-label-compact" for="pln_nombre">Nombre Comercial del Plan *</label>
                            <input type="text" class="form-control form-control-compact" id="pln_nombre" name="nombre" required placeholder="Ej: Intermedio Cl&iacute;nica (Mensual)">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pln_periodicidad">Periodicidad *</label>
                            <select class="form-select form-control-compact" id="pln_periodicidad" name="periodicidad" required>
                                <option value="Mensual">Mensual</option>
                                <option value="Bimestral">Bimestral</option>
                                <option value="Trimestral">Trimestral</option>
                                <option value="Semestral">Semestral</option>
                                <option value="Anual">Anual</option>
                            </select>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pln_precio">Precio Base *</label>
                            <input type="number" step="0.01" min="0" class="form-control form-control-compact" id="pln_precio" name="precio_base" required placeholder="899.00">
                        </div>
                        <div class="col-md-2">
                            <label class="form-label-compact" for="pln_moneda">Moneda</label>
                            <select class="form-select form-control-compact" id="pln_moneda" name="moneda">
                                <option value="MXN">MXN</option>
                                <option value="USD">USD</option>
                            </select>
                        </div>
                        <div class="col-md-3">
                            <label class="form-label-compact" for="pln_gracia">D&iacute;as Gracia Default</label>
                            <input type="number" min="0" max="60" class="form-control form-control-compact" id="pln_gracia" name="dias_gracia_default" value="5">
                        </div>
                        <div class="col-md-3">
                            <label class="form-label-compact">MRR Equivalente</label>
                            <input type="text" class="form-control form-control-compact bg-light fw-bold text-navy" id="pln_mrr_preview" readonly value="\$0.00 / mes">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pln_vig_desde">Vigencia Desde</label>
                            <input type="date" class="form-control form-control-compact" id="pln_vig_desde" name="vigencia_desde">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pln_vig_hasta">Vigencia Hasta (Opcional)</label>
                            <input type="date" class="form-control form-control-compact" id="pln_vig_hasta" name="vigencia_hasta">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pln_activo">Estado</label>
                            <select class="form-select form-control-compact" id="pln_activo" name="activo">
                                <option value="1">Activo</option>
                                <option value="0">Inactivo</option>
                            </select>
                        </div>
                        <div class="col-12">
                            <label class="form-label-compact" for="pln_capacidades">Capacidades / M&oacute;dulos Incluidos (Referencia Comercial)</label>
                            <input type="text" class="form-control form-control-compact" id="pln_capacidades" name="capacidades_preset" placeholder="Ej: Expediente Cl&iacute;nico, Agenda, Facturaci&oacute;n, RBAC, Portal del Paciente">
                        </div>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn" id="btnGuardarPlan"><i class="bi bi-check2-circle me-1"></i>Guardar Plan</button>
                </div>
            </form>
        </div>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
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
<script src="../js/crm_planes.js?v=$^T"></script>
HTML

render_bottom_nav('crm_planes');

print <<HTML;
</body>
</html>
HTML
1;
