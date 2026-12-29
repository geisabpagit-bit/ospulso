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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_cobranza', 'R');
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

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_cobranza', 'C', $id_usuario) ? 1 : 0;
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_cobranza', 'U', $id_usuario) ? 1 : 0;
my $can_delete = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_cobranza', 'D', $id_usuario) ? 1 : 0;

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
my $cliente_init = _esc($q->param('cliente')     // '');
my $sub_init     = _esc($q->param('suscripcion') // '');
my $estado_init  = _esc($q->param('estado')      // 'ALL');
my $vista_init   = _esc($q->param('vista')       // 'cargos');

my $btn_reg_pago = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnAbrirRegistrarPago"><i class="bi bi-cash-coin"></i><span>Registrar Pago</span></button>}
    : '';
my $btn_nvo_crg = $can_create
    ? qq{<button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnAbrirNuevoCargo"><i class="bi bi-plus-circle"></i><span>Nuevo Cargo</span></button>}
    : '';
my $btn_reg_fac = $can_create
    ? qq{<button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnAbrirRegistroFiscal"><i class="bi bi-receipt"></i><span class="d-none d-md-inline">Factura / NC</span></button>}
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
    titulo      => 'Cobranza y Facturación SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_cobranza'
);

print <<HTML;
<div id="crmCobranzaApp"
     class="content-wrapper container-mobile-flush crm-saas-root p-1 p-md-3"
     data-api-url="../api/crm_cobranza_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-can-delete="$can_delete"
     data-cliente-init="$cliente_init"
     data-sub-init="$sub_init"
     data-estado-init="$estado_init"
     data-vista-init="$vista_init"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- CABECERA HERO 3-TIER -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-cash-coin"></i></span>
                    <span>Cobranza y Facturaci&oacute;n SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline">Ledger Aislado /dat/crm/</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_reg_pago
                    $btn_nvo_crg
                    $btn_reg_fac
                    <button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnRecargarCobranza" title="Actualizar cobranza">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <!-- CONMUTADOR DE SUBVISTAS -->
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="cobVistaPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-vista="cargos"><i class="bi bi-journal-check me-1"></i>Cuentas por Cobrar</button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-vista="pagos"><i class="bi bi-wallet2 me-1"></i>Pagos Recibidos</button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-vista="comprobantes"><i class="bi bi-receipt me-1"></i>Comprobantes y Facturas</button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle" type="button" id="dropdownCobExport" data-bs-toggle="dropdown" data-bs-display="static" aria-expanded="false">
                                <span class="d-flex align-items-center gap-1"><i class="bi bi-file-earmark-bar-graph text-teal"></i><span>Exportar</span></span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4" aria-labelledby="dropdownCobExport">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1 small fw-bold">Exportar Vista Activa</div>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cob-export" data-idx="0"><i class="bi bi-clipboard text-primary"></i>Copiar</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cob-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cob-export" data-idx="2"><i class="bi bi-filetype-csv text-info"></i>CSV</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cob-export" data-idx="3"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF</button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cob-export" data-idx="4"><i class="bi bi-printer-fill text-teal"></i>Imprimir</button>
                            </div>
                        </div>
                        <div id="cobExportSlotCargos" class="d-none"></div>
                        <div id="cobExportSlotPagos" class="d-none"></div>
                        <div id="cobExportSlotComps" class="d-none"></div>
                    </div>

                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="cobSearchInput" placeholder="Buscar folio, cliente, referencia o UUID..." aria-label="Buscar cobranza">
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-hourglass-split text-warning"></i>Por Cobrar: <strong id="kpiCobPendiente">\$0.00</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-exclamation-octagon-fill text-danger"></i>Vencida: <strong id="kpiCobVencida">\$0.00</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-cash-stack text-teal"></i>Cobrado del Mes: <span class="kpi-accent" id="kpiCobMes">\$0.00</span></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-piggy-bank-fill text-primary"></i>Saldos a Favor: <strong id="kpiCobFavor">\$0.00</strong></span>
                    </div>
                    <span class="small text-muted d-none d-lg-inline"><i class="bi bi-shield-lock-fill text-teal me-1"></i>Cargo &ne; Pago &ne; Aplicaci&oacute;n &ne; Factura</span>
                </div>
            </div>
        </div>
    </header>

    <!-- BANNER FILTRO ACTIVO (SI VIENE POR CLIENTE O SUSCRIPCIÓN) -->
    <div id="cobContextBanner" class="alert alert-info border-0 rounded-4 d-none d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3 py-2 px-3 small">
        <span><i class="bi bi-funnel-fill me-2"></i>Filtro contextual activo: <strong id="lblCobContextFilter" class="font-monospace"></strong></span>
        <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold" id="btnLimpiarFiltroCob">Ver toda la cartera</button>
    </div>

    <!-- PANEL 1: CUENTAS POR COBRAR (CARGOS) -->
    <section id="panelCobCargos" class="card card-mobile-flush shadow-sm mb-4 crm-saas-card">
        <div class="card-body p-2 p-md-3">
            <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 mb-3">
                <div class="tier2-view-group" role="group" id="cargosEstadoPills">
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL">Todos <span class="pill-count" id="cntCrgAll">0</span></button>
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Pendiente">Pendientes <span class="pill-count" id="cntCrgPend">0</span></button>
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Parcial">Parciales <span class="pill-count" id="cntCrgParc">0</span></button>
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Vencido">Vencidos <span class="pill-count" id="cntCrgVenc">0</span></button>
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Pagado">Pagados <span class="pill-count" id="cntCrgPag">0</span></button>
                </div>
                <span class="small text-muted">Conciliaci&oacute;n al centavo: Importe &minus; Pagado = Saldo</span>
            </div>
            <div class="crm-saas-table-wrap">
                <table id="tablaCrmCargos" class="table table-diamond crm-saas-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th>FOLIO / CONCEPTO</th>
                            <th>CLIENTE / SUSCRIPCI&Oacute;N</th>
                            <th>EMISI&Oacute;N / L&Iacute;MITE</th>
                            <th>IMPORTE / PAGADO</th>
                            <th>SALDO</th>
                            <th>ESTADO</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                </table>
            </div>
        </div>
    </section>

    <!-- PANEL 2: PAGOS RECIBIDOS Y SALDOS A FAVOR -->
    <section id="panelCobPagos" class="card card-mobile-flush shadow-sm mb-4 crm-saas-card d-none">
        <div class="card-body p-2 p-md-3">
            <div class="crm-saas-table-wrap">
                <table id="tablaCrmPagos" class="table table-diamond crm-saas-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th>PAGO / FECHA</th>
                            <th>CLIENTE</th>
                            <th>M&Eacute;TODO / REFERENCIA</th>
                            <th>RECIBIDO / APLICADO</th>
                            <th>SALDO A FAVOR</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                </table>
            </div>
        </div>
    </section>

    <!-- PANEL 3: COMPROBANTES, FACTURAS Y NOTAS DE CRÉDITO (DOCUMENTAL HARDCODE) -->
    <section id="panelCobComprobantes" class="card card-mobile-flush shadow-sm mb-4 crm-saas-card d-none">
        <div class="card-body p-2 p-md-3">
            <div class="alert alert-light border rounded-3 py-2 px-3 small mb-3">
                <i class="bi bi-info-circle-fill text-teal me-2"></i><strong>Modo Documental (Previo a PAC CFDI 4.0):</strong> Los comprobantes internos se generan en PDF Carta WYSIWYG 1:1 y las facturas/notas de cr&eacute;dito externas se registran con su folio y UUID para conciliaci&oacute;n.
            </div>
            <div class="crm-saas-table-wrap">
                <table id="tablaCrmComprobantes" class="table table-diamond crm-saas-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th>FOLIO / TIPO</th>
                            <th>CLIENTE</th>
                            <th>UUID / REFERENCIA</th>
                            <th>IMPORTE</th>
                            <th>ESTATUS</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL DE DETALLE DE CARGO -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmCargoDrawer" aria-labelledby="crmDrawerCrgTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="crmDrawerCrgTitle">Detalle del Cargo</h6>
            <span class="crm-drawer-sub" id="crmDrawerCrgSub">Cargando...</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="crmDrawerCrgBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL 1: REGISTRAR PAGO (PARCIALIDAD / LIQUIDACIÓN / FIFO / ANTICIPO) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalRegistrarPago" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <form id="formRegistrarPago">
                <input type="hidden" name="action" value="register_payment">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-cash-coin"></i></span>
                        <div>
                            <h5 class="modal-title mb-0">Registrar Pago Recibido</h5>
                            <small class="text-white-50">Soporta liquidaci&oacute;n, parcialidades, FIFO multi-cargo y saldos a favor</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-3">
                    <div class="row g-2">
                        <div class="col-md-6">
                            <label class="form-label-compact" for="pg_cliente">Cliente *</label>
                            <select class="form-select form-control-compact" id="pg_cliente" name="id_cliente" required></select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="pg_modo">Modo de Aplicaci&oacute;n *</label>
                            <select class="form-select form-control-compact" id="pg_modo" name="modo_aplicacion" required>
                                <option value="cargo">Aplicar a cargo espec&iacute;fico (total o parcial)</option>
                                <option value="fifo">Aplicaci&oacute;n autom&aacute;tica FIFO (cargos m&aacute;s antiguos)</option>
                                <option value="anticipo">Anticipo puro (100% Saldo a Favor)</option>
                            </select>
                        </div>
                        <div class="col-12" id="wrapPgCargo">
                            <label class="form-label-compact" for="pg_cargo">Cargo Destino</label>
                            <select class="form-select form-control-compact" id="pg_cargo" name="id_cargo"></select>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pg_importe">Importe Recibido (MXN) *</label>
                            <input type="number" step="0.01" min="0.01" class="form-control form-control-compact fw-bold" id="pg_importe" name="importe_total" required>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pg_fecha">Fecha de Pago *</label>
                            <input type="date" class="form-control form-control-compact" id="pg_fecha" name="fecha_pago" required>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="pg_metodo">M&eacute;todo de Pago *</label>
                            <select class="form-select form-control-compact" id="pg_metodo" name="metodo_pago" required></select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="pg_ref">Referencia / Clave Rastreo SPEI</label>
                            <input type="text" class="form-control form-control-compact font-monospace" id="pg_ref" name="referencia" placeholder="Ej: SPEI-20261229-001">
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="pg_notas">Notas de Conciliaci&oacute;n</label>
                            <input type="text" class="form-control form-control-compact" id="pg_notas" name="notas" placeholder="Observaciones del abono o transferencia">
                        </div>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-success rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Registrar Pago y Emitir Comprobante</button>
                </div>
            </form>
        </div>
    </div>
</div>

<!-- MODAL 2: EMITIR CARGO MANUAL / AJUSTE -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalNuevoCargo" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content">
            <form id="formNuevoCargo">
                <input type="hidden" name="action" value="save_cargo">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-journal-plus"></i></span>
                        <div>
                            <h5 class="modal-title mb-0">Emitir Cargo o Ajuste</h5>
                            <small class="text-white-50">Crea una nueva obligaci&oacute;n en cuentas por cobrar SaaS</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-2">
                    <div>
                        <label class="form-label-compact" for="crg_cliente">Cliente *</label>
                        <select class="form-select form-control-compact" id="crg_cliente" name="id_cliente" required></select>
                    </div>
                    <div>
                        <label class="form-label-compact" for="crg_sub">Suscripci&oacute;n Relacionada (Opcional)</label>
                        <select class="form-select form-control-compact" id="crg_sub" name="id_suscripcion"></select>
                    </div>
                    <div class="row g-2">
                        <div class="col-6">
                            <label class="form-label-compact" for="crg_tipo">Tipo de Cargo</label>
                            <select class="form-select form-control-compact" id="crg_tipo" name="tipo_cargo">
                                <option value="Mensualidad">Mensualidad</option>
                                <option value="Anualidad">Anualidad</option>
                                <option value="Implementación">Implementaci&oacute;n</option>
                                <option value="Ajuste autorizado">Ajuste autorizado</option>
                            </select>
                        </div>
                        <div class="col-6">
                            <label class="form-label-compact" for="crg_limite">Fecha L&iacute;mite *</label>
                            <input type="date" class="form-control form-control-compact" id="crg_limite" name="fecha_limite" required>
                        </div>
                    </div>
                    <div>
                        <label class="form-label-compact" for="crg_concepto">Concepto *</label>
                        <input type="text" class="form-control form-control-compact" id="crg_concepto" name="concepto" required placeholder="Ej: Mensualidad Enero 2027 - Plan B&aacute;sico">
                    </div>
                    <div>
                        <label class="form-label-compact" for="crg_importe">Importe (MXN) *</label>
                        <input type="number" step="0.01" min="0.01" class="form-control form-control-compact fw-bold" id="crg_importe" name="importe" required>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Emitir Cargo</button>
                </div>
            </form>
        </div>
    </div>
</div>

<!-- MODAL 3: APLICAR SALDO A FAVOR EXISTENTE -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalAplicarSaldo" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content">
            <form id="formAplicarSaldo">
                <input type="hidden" name="action" value="apply_credit">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-piggy-bank-fill"></i></span>
                        <div>
                            <h5 class="modal-title mb-0">Aplicar Saldo a Favor</h5>
                            <small class="text-white-50">Asigna un anticipo disponible a un cargo pendiente del mismo cliente</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-2">
                    <div>
                        <label class="form-label-compact" for="ap_pago">Pago con Saldo a Favor *</label>
                        <select class="form-select form-control-compact" id="ap_pago" name="id_pago" required></select>
                    </div>
                    <div>
                        <label class="form-label-compact" for="ap_cargo">Cargo Pendiente del Cliente *</label>
                        <select class="form-select form-control-compact" id="ap_cargo" name="id_cargo" required></select>
                    </div>
                    <div>
                        <label class="form-label-compact" for="ap_importe">Importe a Aplicar (MXN) *</label>
                        <input type="number" step="0.01" min="0.01" class="form-control form-control-compact fw-bold" id="ap_importe" name="importe" required>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Aplicar Saldo</button>
                </div>
            </form>
        </div>
    </div>
</div>

<!-- MODAL 4: REGISTRO DOCUMENTAL DE FACTURA / NOTA DE CRÉDITO (HARDCODE SIN PAC) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalRegistroFiscal" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content">
            <form id="formRegistroFiscal">
                <input type="hidden" name="action" value="save_comprobante">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-receipt"></i></span>
                        <div>
                            <h5 class="modal-title mb-0">Registro Fiscal Documental</h5>
                            <small class="text-white-50">Facturas externas y Notas de Cr&eacute;dito (sin proveedor PAC a&uacute;n)</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-2">
                    <div>
                        <label class="form-label-compact" for="fac_cliente">Cliente *</label>
                        <select class="form-select form-control-compact" id="fac_cliente" name="id_cliente" required></select>
                    </div>
                    <div class="row g-2">
                        <div class="col-6">
                            <label class="form-label-compact" for="fac_tipo">Tipo de Documento</label>
                            <select class="form-select form-control-compact" id="fac_tipo" name="tipo_doc">
                                <option value="Factura CFDI (Externa)">Factura CFDI (Externa)</option>
                                <option value="Nota de Crédito">Nota de Cr&eacute;dito</option>
                                <option value="Complemento de Pago">Complemento de Pago</option>
                            </select>
                        </div>
                        <div class="col-6">
                            <label class="form-label-compact" for="fac_folio">Folio Interno / Serie *</label>
                            <input type="text" class="form-control form-control-compact font-monospace" id="fac_folio" name="folio" required placeholder="FAC-2026-001">
                        </div>
                    </div>
                    <div class="row g-2">
                        <div class="col-7">
                            <label class="form-label-compact" for="fac_uuid">UUID Fiscal (Opcional / Hardcode)</label>
                            <input type="text" class="form-control form-control-compact font-monospace" id="fac_uuid" name="uuid_fiscal" placeholder="UUID-SAT o PENDIENTE-PAC">
                        </div>
                        <div class="col-5">
                            <label class="form-label-compact" for="fac_importe">Importe (MXN) *</label>
                            <input type="number" step="0.01" min="0" class="form-control form-control-compact fw-bold" id="fac_importe" name="importe" required>
                        </div>
                    </div>
                    <div>
                        <label class="form-label-compact" for="fac_notas">Notas</label>
                        <input type="text" class="form-control form-control-compact" id="fac_notas" name="notas" placeholder="Referencia fiscal o motivo de nota de cr&eacute;dito">
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Registro</button>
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
<script src="../js/crm_context_menu.js?v=$^T"></script>
<script src="../js/crm_cobranza.js?v=$^T"></script>
HTML

render_bottom_nav('crm_cobranza');

print <<HTML;
</body>
</html>
HTML
1;
