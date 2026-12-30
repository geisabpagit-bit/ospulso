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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_suscripciones', 'R');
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

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_suscripciones', 'C', $id_usuario) ? 1 : 0;
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_suscripciones', 'U', $id_usuario) ? 1 : 0;
my $can_delete = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_suscripciones', 'D', $id_usuario) ? 1 : 0;

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $user_esc     = _esc($usuario);
my $role_esc     = _esc($role);
my $cliente_init = _esc($q->param('cliente') // '');
my $estado_init  = _esc($q->param('estado')  // 'ALL');
my $ver_init     = _esc($q->param('ver')     // '');
my $abrir_nuevo  = (($q->param('nuevo') // '') eq '1') ? 1 : 0;

my $btn_nueva_sub = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnNuevaSuscripcion"><i class="bi bi-plus-circle-fill"></i><span>Nueva Suscripci&oacute;n</span></button>}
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
    titulo      => 'Suscripciones SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_suscripciones'
);

print <<HTML;
<div id="crmSuscripcionesApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_suscripciones_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-can-delete="$can_delete"
     data-cliente-init="$cliente_init"
     data-estado-init="$estado_init"
     data-ver-init="$ver_init"
     data-abrir-nuevo="$abrir_nuevo"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-arrow-repeat"></i></span>
                    <span>Suscripciones SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex">Unidad Principal 1:N</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <a href="crm_planes.pl" class="btn-tier1-config text-decoration-none" title="Ir al cat&aacute;logo de productos y planes">
                        <i class="bi bi-layers"></i><span class="d-none d-sm-inline">Planes</span>
                    </a>
                    <button type="button" class="btn-tier1-config" id="btnRecargarSubs" title="Actualizar listado">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    $btn_nueva_sub
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="subsEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todas</span><span class="pill-count" id="cntSubAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Activas_Grupo"><span>Activas</span><span class="pill-count" id="cntSubAct">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Por vencer"><span>Por vencer</span><span class="pill-count" id="cntSubPorV">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="En gracia"><span>En gracia</span><span class="pill-count" id="cntSubGrac">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Vencida"><span>Vencidas</span><span class="pill-count" id="cntSubVenc">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Suspendida"><span>Suspendidas</span><span class="pill-count" id="cntSubSusp">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Canceladas_Grupo"><span>Cancel.</span><span class="pill-count" id="cntSubCanc">0</span></button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle" type="button" id="dropdownSubExport" data-bs-toggle="dropdown" data-bs-display="static" aria-expanded="false">
                                <span class="d-flex align-items-center gap-1.5"><i class="bi bi-file-earmark-bar-graph text-teal"></i><span>Exportar</span></span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4 p-1" aria-labelledby="dropdownSubExport" style="min-width: 210px;">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1" style="font-size: 0.68rem; letter-spacing: 0.05em;">Exportar Suscripciones</div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-sub-export" data-idx="0"><i class="bi bi-clipboard text-primary"></i>Copiar</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-sub-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-sub-export" data-idx="2"><i class="bi bi-filetype-csv text-info"></i>CSV</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-sub-export" data-idx="3"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF</button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-sub-export" data-idx="4"><i class="bi bi-printer-fill text-teal"></i>Imprimir</button>
                            </div>
                        </div>
                        <div id="subExportSlot" class="d-none"></div>
                    </div>

                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-executive-select-btn" title="Filtrar por producto SaaS">
                            <i class="bi bi-box-seam text-teal"></i>
                            <select id="filtroProductoSub" class="form-select form-select-sm" aria-label="Filtrar por producto">
                                <option value="ALL">Todos los productos</option>
                            </select>
                        </div>
                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="subSearchInput" placeholder="Buscar SUB-, cliente, plan o fecha..." aria-label="Buscar suscripci&oacute;n">
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- FRANJA ÚNICA DE 4 INDICADORES KPI -->
    <section class="crm-rep-kpi-grid mb-3">
        <div class="crm-rep-kpi-card tone-primary">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Activas / Total (<span id="kpiSubTotal">0</span>)</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSubActivas">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-check-circle"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-warning">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Por Vencer</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSubPorVencer">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-clock-history"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-danger">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Vencidas / Suspendidas</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSubRiesgo">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-exclamation-octagon"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">MRR Activo Vigente</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSubMrr">\$0.00</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-graph-up-arrow"></i></span>
        </div>
    </section>

    <!-- BANNER DE FILTRO POR CLIENTE -->
    <div id="subClienteFilterBanner" class="alert alert-info border-0 rounded-4 d-none d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3 py-2 px-3 small">
        <span><i class="bi bi-funnel-fill me-2"></i>Mostrando suscripciones filtradas para el cliente <span id="lblFiltroClienteSub" class="font-monospace"></span></span>
        <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3" id="btnLimpiarFiltroCliente">Ver todas las suscripciones</button>
    </div>

    <!-- TABLA SERVER-SIDE DE SUSCRIPCIONES (PATRÓN DIAMOND FINANZAS-COMPACT v1.0 — 6 COLUMNAS) -->
    <section class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-arrow-repeat"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Gestor de Suscripciones SaaS (Ciclo de Vida 1:N)</h6>
                    <div class="crm-rep-table-sub text-truncate">Estados Por vencer y En gracia calculados en vivo &bull; Control de acceso técnico desacoplado</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">dat/crm/crm_suscripciones.dat</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table id="tablaCrmSuscripciones" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:23%;">Suscripci&oacute;n / Cliente</th>
                            <th style="width:22%;">Producto / Plan</th>
                            <th style="width:15%;">Vigencia</th>
                            <th style="width:14%;" class="text-end">Importe / MRR</th>
                            <th style="width:16%;" class="text-center">Estado / Acceso SaaS</th>
                            <th style="width:10%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                    <tfoot>
                        <tr>
                            <th colspan="3" class="text-end" id="tfootSubResumen">Total en vista: 0 suscripciones</th>
                            <th class="text-end crm-rep-tfoot-accent" id="tfootSubMrr">MRR: \$0.00</th>
                            <th colspan="2"></th>
                        </tr>
                    </tfoot>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL DE DETALLE DE SUSCRIPCIÓN -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmSubDrawer" aria-labelledby="crmDrawerSubTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="crmDrawerSubTitle">Detalle de Suscripci&oacute;n</h6>
            <span class="crm-drawer-sub" id="crmDrawerSubInfo">Cargando...</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="crmDrawerSubBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL 1: NUEVA / EDITAR CONDICIONES DE SUSCRIPCIÓN (GRID 3 COLUMNAS + FOOTER SIEMPRE VISIBLE) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCrmSuscripcion" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <form id="formCrmSuscripcion" class="modal-content">
            <input type="hidden" name="action" value="save">
            <input type="hidden" name="id_suscripcion" id="sub_id" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-arrow-repeat"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="modalSubTitulo">Nueva Suscripci&oacute;n SaaS</h5>
                        <small class="text-white-50">Un cliente puede contratar m&uacute;ltiples productos y planes independientes</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <div class="row g-2">
                    <!-- Fila 1 (3 columnas) -->
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_cliente">Cliente *</label>
                        <select class="form-select form-control-compact" id="sub_cliente" name="id_cliente" required></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_producto">Producto SaaS *</label>
                        <select class="form-select form-control-compact" id="sub_producto" name="id_producto" required></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_plan">Plan Comercial *</label>
                        <select class="form-select form-control-compact" id="sub_plan" name="id_plan" required></select>
                    </div>

                    <!-- Fila 2 (3 columnas) -->
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_periodicidad">Periodicidad *</label>
                        <select class="form-select form-control-compact" id="sub_periodicidad" name="periodicidad" required>
                            <option value="Mensual">Mensual</option>
                            <option value="Bimestral">Bimestral</option>
                            <option value="Trimestral">Trimestral</option>
                            <option value="Semestral">Semestral</option>
                            <option value="Anual">Anual</option>
                        </select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_precio">Precio Contratado *</label>
                        <input type="number" step="0.01" min="0" class="form-control form-control-compact" id="sub_precio" name="precio_contratado" required>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_descuento">Descuento (%)</label>
                        <input type="number" step="0.01" min="0" max="100" class="form-control form-control-compact" id="sub_descuento" name="descuento_pct" value="0">
                    </div>

                    <!-- Fila 3 (3 columnas) -->
                    <div class="col-md-4">
                        <label class="form-label-compact">Importe Neto / MRR Equivalente</label>
                        <input type="text" class="form-control form-control-compact bg-light fw-bold text-navy" id="sub_neto_preview" readonly value="\$0.00 (MRR \$0.00)">
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_inicio">Fecha Inicio *</label>
                        <input type="date" class="form-control form-control-compact" id="sub_inicio" name="fecha_inicio" required>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_fin">Fecha Vencimiento *</label>
                        <input type="date" class="form-control form-control-compact" id="sub_fin" name="fecha_fin" required>
                    </div>

                    <!-- Fila 4 (3 columnas) -->
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_gracia">D&iacute;as de Gracia</label>
                        <input type="number" min="0" max="60" class="form-control form-control-compact" id="sub_gracia" name="dias_gracia" value="5">
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_politica">Pol&iacute;tica de Renovaci&oacute;n</label>
                        <select class="form-select form-control-compact" id="sub_politica" name="politica_renovacion">
                            <option value="Manual">Manual asistida</option>
                            <option value="Automática">Autom&aacute;tica (sujeta a pago)</option>
                            <option value="Sin renovación">Sin renovaci&oacute;n</option>
                        </select>
                    </div>
                    <div class="col-md-4" id="wrapSubEstadoInit">
                        <label class="form-label-compact" for="sub_estado_init">Estado Inicial</label>
                        <select class="form-select form-control-compact" id="sub_estado_init" name="estado_admin">
                            <option value="Activa">Activa</option>
                            <option value="Pendiente">Pendiente (a&uacute;n sin activar)</option>
                        </select>
                    </div>

                    <!-- Fila 5 (3 columnas: Excepción + Cargo Inicial + Notas) -->
                    <div class="col-md-4">
                        <label class="form-label-compact d-block">Regla Anti-Bloqueo</label>
                        <div class="form-check bg-light border rounded-3 py-1 px-2 ps-4 mb-0">
                            <input class="form-check-input" type="checkbox" id="sub_excepcion" name="excepcion_no_bloquear" value="1">
                            <label class="form-check-label small fw-semibold" for="sub_excepcion">Excepci&oacute;n: No bloquear auto.</label>
                        </div>
                    </div>
                    <div class="col-md-4" id="wrapSubGenCargo">
                        <label class="form-label-compact d-block">Cobranza Inicial</label>
                        <div class="form-check bg-light border rounded-3 py-1 px-2 ps-4 mb-0">
                            <input class="form-check-input" type="checkbox" id="sub_generar_cargo" name="generar_cargo" value="1" checked>
                            <label class="form-check-label small fw-bold text-navy" for="sub_generar_cargo">Generar cargo inicial en Cobranza</label>
                        </div>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sub_motivo">Notas / Motivo de Contrataci&oacute;n</label>
                        <input type="text" class="form-control form-control-compact" id="sub_motivo" name="motivo_estado" placeholder="Ej: Contrataci&oacute;n anual con 10% desc.">
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Suscripci&oacute;n</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL 2: RENOVAR SUSCRIPCIÓN (DESACOPLADA DEL PAGO) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalRenovarSub" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered modal-dialog-scrollable">
        <form id="formRenovarSub" class="modal-content">
            <input type="hidden" name="action" value="renew">
            <input type="hidden" name="id_suscripcion" id="ren_id_sub" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-calendar-plus-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Renovar Suscripci&oacute;n</h5>
                        <small class="text-white-50" id="ren_subtitle">Operaci&oacute;n independiente del pago</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-2">
                <div class="row g-2">
                    <div class="col-6">
                        <label class="form-label-compact" for="ren_inicio">Nuevo Inicio *</label>
                        <input type="date" class="form-control form-control-compact" id="ren_inicio" name="nueva_fecha_inicio" required>
                    </div>
                    <div class="col-6">
                        <label class="form-label-compact" for="ren_fin">Nuevo Vencimiento *</label>
                        <input type="date" class="form-control form-control-compact" id="ren_fin" name="nueva_fecha_fin" required>
                    </div>
                    <div class="col-6">
                        <label class="form-label-compact" for="ren_precio">Precio del Periodo</label>
                        <input type="number" step="0.01" min="0" class="form-control form-control-compact" id="ren_precio" name="precio_contratado" required>
                    </div>
                    <div class="col-6">
                        <label class="form-label-compact" for="ren_desc">Descuento (%)</label>
                        <input type="number" step="0.01" min="0" max="100" class="form-control form-control-compact" id="ren_desc" name="descuento_pct" value="0">
                    </div>
                    <div class="col-12">
                        <div class="form-check bg-light border rounded-3 p-2 ps-4">
                            <input class="form-check-input" type="checkbox" id="ren_gen_cargo" name="generar_cargo" value="1" checked>
                            <label class="form-check-label small fw-bold text-navy" for="ren_gen_cargo">Emitir cargo de renovaci&oacute;n en Cobranza</label>
                        </div>
                    </div>
                    <div class="col-12">
                        <label class="form-label-compact" for="ren_motivo">Motivo auditable *</label>
                        <input type="text" class="form-control form-control-compact" id="ren_motivo" name="motivo" required value="Renovación de periodo contratado">
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-success rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Confirmar Renovaci&oacute;n</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL 3: CAMBIAR PLAN -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCambiarPlanSub" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered modal-dialog-scrollable">
        <form id="formCambiarPlanSub" class="modal-content">
            <input type="hidden" name="action" value="change_plan">
            <input type="hidden" name="id_suscripcion" id="cp_id_sub" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-shuffle"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Cambiar Plan de Suscripci&oacute;n</h5>
                        <small class="text-white-50" id="cp_subtitle">Upgrade / Downgrade auditable</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-2">
                <div>
                    <label class="form-label-compact" for="cp_producto">Producto SaaS *</label>
                    <select class="form-select form-control-compact" id="cp_producto" name="id_producto" required></select>
                </div>
                <div>
                    <label class="form-label-compact" for="cp_plan">Nuevo Plan *</label>
                    <select class="form-select form-control-compact" id="cp_plan" name="id_plan" required></select>
                </div>
                <div class="row g-2">
                    <div class="col-4">
                        <label class="form-label-compact" for="cp_per">Periodicidad</label>
                        <select class="form-select form-control-compact" id="cp_per" name="periodicidad">
                            <option value="Mensual">Mensual</option>
                            <option value="Bimestral">Bimestral</option>
                            <option value="Trimestral">Trimestral</option>
                            <option value="Semestral">Semestral</option>
                            <option value="Anual">Anual</option>
                        </select>
                    </div>
                    <div class="col-4">
                        <label class="form-label-compact" for="cp_precio">Precio</label>
                        <input type="number" step="0.01" min="0" class="form-control form-control-compact" id="cp_precio" name="precio_contratado" required>
                    </div>
                    <div class="col-4">
                        <label class="form-label-compact" for="cp_desc">Desc. (%)</label>
                        <input type="number" step="0.01" min="0" max="100" class="form-control form-control-compact" id="cp_desc" name="descuento_pct" value="0">
                    </div>
                </div>
                <div>
                    <label class="form-label-compact" for="cp_motivo">Motivo del cambio *</label>
                    <input type="text" class="form-control form-control-compact" id="cp_motivo" name="motivo" required placeholder="Ej: Upgrade a Plan Intermedio por apertura de consultorio">
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Aplicar Cambio</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL 4: AUTORIZAR GRACIA / EXCEPCIÓN -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalGraciaSub" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered modal-dialog-scrollable">
        <form id="formGraciaSub" class="modal-content">
            <input type="hidden" name="action" value="grant_grace">
            <input type="hidden" name="id_suscripcion" id="gr_id_sub" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-hourglass-split"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Tolerancia de Gracia y Excepci&oacute;n</h5>
                        <small class="text-white-50" id="gr_subtitle">Regla anti-bloqueo autom&aacute;tico</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-2">
                <div>
                    <label class="form-label-compact" for="gr_dias">D&iacute;as de gracia autorizados tras vencimiento</label>
                    <input type="number" min="0" max="90" class="form-control form-control-compact" id="gr_dias" name="dias_gracia" required value="5">
                </div>
                <div class="form-check bg-light border rounded-3 p-2 ps-4">
                    <input class="form-check-input" type="checkbox" id="gr_excepcion" name="excepcion_no_bloquear" value="1">
                    <label class="form-check-label small fw-bold text-navy" for="gr_excepcion">Activar Excepci&oacute;n de No-Bloqueo (impide suspensi&oacute;n sin confirmaci&oacute;n expresa)</label>
                </div>
                <div>
                    <label class="form-label-compact" for="gr_motivo">Motivo autorizado *</label>
                    <input type="text" class="form-control form-control-compact" id="gr_motivo" name="motivo" required placeholder="Ej: Promesa de pago confirmada para el d&iacute;a 10">
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-shield-check me-1"></i>Guardar Tolerancia</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL 5: OPERACIÓN SENSIBLE DE CICLO DE VIDA -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalAccionSensibleSub" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered modal-dialog-scrollable">
        <form id="formAccionSensibleSub" class="modal-content">
            <input type="hidden" name="action" value="change_lifecycle">
            <input type="hidden" name="id_suscripcion" id="op_id_sub" value="">
            <input type="hidden" name="operacion" id="op_tipo" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-shield-exclamation"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="op_titulo">Operaci&oacute;n Sensible</h5>
                        <small class="text-white-50" id="op_subtitle">Requiere motivo obligatorio y genera auditor&iacute;a</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-2">
                <div class="alert alert-warning border-0 rounded-3 small mb-1" id="op_warning_box"></div>
                <div>
                    <label class="form-label-compact" for="op_cat">Categor&iacute;a de Motivo *</label>
                    <select class="form-select form-control-compact" id="op_cat" name="categoria_motivo" required>
                        <option value="falta_pago">Falta de pago</option>
                        <option value="administrativo">Administrativo</option>
                        <option value="voluntario">Voluntario (solicitud del cliente)</option>
                        <option value="tecnico">T&eacute;cnico</option>
                    </select>
                </div>
                <div>
                    <label class="form-label-compact" for="op_motivo">Motivo detallado (Auditable) *</label>
                    <textarea class="form-control" id="op_motivo" name="motivo" rows="3" required placeholder="Describa el motivo y la evidencia comercial..."></textarea>
                </div>
                <div class="form-check bg-danger-subtle border border-danger-subtle rounded-3 p-2 ps-4 d-none" id="wrapForzarExcep">
                    <input class="form-check-input" type="checkbox" id="op_forzar_excep" name="forzar_excepcion" value="1">
                    <label class="form-check-label small fw-bold text-danger" for="op_forzar_excep">Confirmo suspender aun existiendo una Excepci&oacute;n de No-Bloqueo activa</label>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-danger rounded-pill px-4 fw-bold crm-mobile-touch-btn" id="btnConfirmarOpSensible">Confirmar Operaci&oacute;n</button>
            </div>
        </form>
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
<script src="../js/crm_context_menu.js?v=$^T"></script>
<script src="../js/crm_suscripciones.js?v=$^T"></script>
HTML

render_bottom_nav('crm_suscripciones');

print <<HTML;
</body>
</html>
HTML
1;
