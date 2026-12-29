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
     class="content-wrapper container-mobile-flush p-1 p-md-3"
     data-api-url="../api/crm_planes_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- CABECERA HERO 3-TIER -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-layers-fill"></i></span>
                    <span>Productos y Planes SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline" id="lblHeaderPlanesTotal">Cat&aacute;logo Comercial</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_nuevo_plan
                    $btn_nuevo_prod
                    <button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnRecargarPlanes" title="Actualizar cat&aacute;logo">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="planesEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL">Todos <span class="pill-count" id="cntPlAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="1">Activos <span class="pill-count" id="cntPlAct">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="0">Inactivos <span class="pill-count" id="cntPlIna">0</span></button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle" type="button" id="dropdownPlanesExport" data-bs-toggle="dropdown" data-bs-display="static" aria-expanded="false">
                                <span class="d-flex align-items-center gap-1"><i class="bi bi-file-earmark-bar-graph text-teal"></i><span>Exportar</span></span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4" aria-labelledby="dropdownPlanesExport">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1 small fw-bold">Cat&aacute;logo de Planes</div>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-pl-export" data-idx="0"><i class="bi bi-clipboard text-primary"></i>Copiar</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-pl-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-pl-export" data-idx="2"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF</button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-pl-export" data-idx="3"><i class="bi bi-printer-fill text-teal"></i>Imprimir</button>
                            </div>
                        </div>
                        <div id="planesExportSlot" class="d-none"></div>
                    </div>

                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-executive-select-btn tier2-select-wrap" title="Filtrar por producto">
                            <i class="bi bi-box-seam text-teal"></i>
                            <select id="filtroProductoPlan" class="form-select form-select-sm" aria-label="Filtrar por producto">
                                <option value="ALL">Todos los productos</option>
                            </select>
                        </div>
                        <div class="tier2-executive-select-btn tier2-select-wrap" title="Filtrar por periodicidad">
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

        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-box-seam-fill text-primary"></i>Productos: <strong id="kpiTotalProductos">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-layers text-teal"></i>Planes Activos: <span class="kpi-accent" id="kpiPlanesActivos">0</span></span>
                        <span class="tier3-kpi-chip d-none d-lg-inline-flex"><i class="bi bi-hdd-stack text-teal"></i>Fuente: <strong>dat/crm/crm_planes.dat</strong></span>
                    </div>
                    $btn_seed_base
                </div>
            </div>
        </div>
    </header>

    <!-- TARJETAS DE PRODUCTOS SAAS -->
    <section class="card card-mobile-flush shadow-sm mb-3 crm-table-card">
        <div class="card-body p-2 p-md-3">
            <div class="d-flex justify-content-between align-items-center mb-2 flex-wrap gap-2">
                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-box-seam-fill text-teal me-2"></i>Productos SaaS Registrados</h6>
                <span class="small text-muted">Cada producto puede agrupar m&uacute;ltiples planes y periodicidades</span>
            </div>
            <div class="row g-2" id="gridProductosCrm">
                <div class="col-12 text-center py-3 text-muted small">Cargando productos...</div>
            </div>
        </div>
    </section>

    <!-- TABLA SERVER-SIDE DE PLANES Y PRECIOS -->
    <section class="card card-mobile-flush shadow-sm mb-4 crm-table-card">
        <div class="card-body p-2 p-md-3">
            <div class="table-responsive">
                <table id="tablaCrmPlanes" class="table table-diamond w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th>C&Oacute;DIGO / ID</th>
                            <th>PRODUCTO</th>
                            <th>PLAN Y CAPACIDADES</th>
                            <th>PERIODICIDAD</th>
                            <th>PRECIO BASE</th>
                            <th>MRR EQ.</th>
                            <th>ESTADO</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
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
