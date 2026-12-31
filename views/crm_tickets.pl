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
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_tickets', 'R');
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

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_tickets', 'C', $id_usuario) ? 1 : 0;
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_tickets', 'U', $id_usuario) ? 1 : 0;
my $can_delete = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_tickets', 'D', $id_usuario) ? 1 : 0;

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $cli_init   = _esc($q->param('cliente') // '');
my $sub_init   = _esc($q->param('suscripcion') // '');
my $nuevo_init = ($q->param('nuevo') // '') eq '1' ? '1' : '0';

my $btn_nuevo_tkt = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar" id="btnNuevoTicket"><i class="bi bi-plus-circle"></i><span>Nuevo Ticket</span></button>}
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
    titulo      => 'Atención a Clientes • Tickets CRM SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_tickets'
);

print <<HTML;
<div id="crmTicketsApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_tickets_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-can-delete="$can_delete"
     data-is-global="$is_global"
     data-cliente-init="$cli_init"
     data-sub-init="$sub_init"
     data-nuevo-init="$nuevo_init">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-life-preserver"></i></span>
                    <span>Atenci&oacute;n a Clientes (Tickets)</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-chat-dots me-1"></i>Seguimiento 360&deg;</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-config" id="btnRecargarTickets">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    $btn_nuevo_tkt
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="tktEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span><span class="pill-count" id="cntTktAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Abierto"><span>Abiertos</span><span class="pill-count" id="cntTktAb">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="EN_CURSO"><span>En curso</span><span class="pill-count" id="cntTktProc">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Resuelto"><span>Resueltos</span><span class="pill-count" id="cntTktRes">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Cerrado"><span>Cerrados</span><span class="pill-count" id="cntTktCer">0</span></button>
                        </div>

                        <div class="tier2-executive-select-btn" title="Filtrar por prioridad">
                            <i class="bi bi-flag text-teal"></i>
                            <select id="tktFiltroPrio" class="form-select form-select-sm" aria-label="Filtrar por prioridad">
                                <option value="ALL">Todas las prioridades</option>
                                <option value="Crítica">Cr&iacute;tica</option>
                                <option value="Alta">Alta</option>
                                <option value="Media">Media</option>
                                <option value="Baja">Baja</option>
                            </select>
                        </div>
                    </div>

                    <div class="tier2-search-pill ms-auto">
                        <i class="bi bi-search text-teal"></i>
                        <input type="search" id="tktSearchInput" placeholder="Buscar TKT-, cliente, asunto o categor&iacute;a..." aria-label="Buscar ticket">
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- FRANJA ÚNICA DE 4 KPIs -->
    <section class="crm-rep-kpi-grid mb-3">
        <div class="crm-rep-kpi-card tone-primary">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Total Tickets</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiTktTotal">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-ticket-perforated"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-warning">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Abiertos</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiTktAb">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-exclamation-circle"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-info">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">En Curso</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiTktProc">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-arrow-repeat"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Resueltos / Cerrados</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiTktFin">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-check-circle"></i></span>
        </div>
    </section>

    <div id="tktClienteBanner" class="alert alert-info border-0 rounded-4 d-none d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3 py-2 px-3 small">
        <span><i class="bi bi-funnel-fill me-2"></i>Mostrando tickets filtrados para el cliente <span id="lblTktCliente" class="font-monospace"></span></span>
        <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3" id="btnLimpiarTktCliente">Ver todos</button>
    </div>

    <!-- TABLA DE TICKETS (PATRÓN DIAMOND FINANZAS-COMPACT v1.0 — 6 COLUMNAS) -->
    <section class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-life-preserver"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Mesa de Atenci&oacute;n a Clientes y Seguimiento Posventa</h6>
                    <div class="crm-rep-table-sub text-truncate">8 categor&iacute;as operativas &bull; Hilo de seguimiento auditable por cliente y suscripci&oacute;n</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">dat/crm/crm_tickets.dat</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table id="tablaCrmTickets" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:15%;">Ticket / Apertura</th>
                            <th style="width:22%;">Cliente / Suscripci&oacute;n</th>
                            <th style="width:26%;">Asunto / Categor&iacute;a</th>
                            <th style="width:11%;" class="text-center">Prioridad</th>
                            <th style="width:16%;" class="text-center">Estado / Resp.</th>
                            <th style="width:10%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                    <tfoot>
                        <tr>
                            <th colspan="6" class="text-end" id="tfootTktResumen">Total en vista: 0 tickets</th>
                        </tr>
                    </tfoot>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL MANDANTE PLANO (DETALLE + HILO DE SEGUIMIENTO AL FINAL) -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmTicketDrawer" aria-labelledby="crmDrawerTktTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="crmDrawerTktTitle">Detalle del Ticket</h6>
            <span class="crm-drawer-sub" id="crmDrawerTktSub">Cargando...</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="crmDrawerTktBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL 1: NUEVO / EDITAR TICKET (GRID 3 COLUMNAS + FOOTER VISIBLE) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCrmTicket" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <form id="formCrmTicket" class="modal-content" enctype="multipart/form-data">
            <input type="hidden" name="action" value="save">
            <input type="hidden" name="id_ticket" id="tkt_id" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-life-preserver"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="modalTktTitulo">Nuevo Ticket de Atenci&oacute;n</h5>
                        <small class="text-white-50">Vinculado al expediente 360&deg; y suscripci&oacute;n del cliente</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <div class="row g-2">
                    <div class="col-md-4">
                        <label class="form-label-compact" for="tkt_cliente">Cliente *</label>
                        <select class="form-select form-control-compact" id="tkt_cliente" name="id_cliente" required></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="tkt_sub">Suscripci&oacute;n (Opcional)</label>
                        <select class="form-select form-control-compact" id="tkt_sub" name="id_suscripcion"></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="tkt_categoria">Categor&iacute;a *</label>
                        <select class="form-select form-control-compact" id="tkt_categoria" name="categoria" required></select>
                    </div>

                    <div class="col-md-4">
                        <label class="form-label-compact" for="tkt_prioridad">Prioridad *</label>
                        <select class="form-select form-control-compact" id="tkt_prioridad" name="prioridad" required>
                            <option value="Baja">Baja</option>
                            <option value="Media" selected>Media</option>
                            <option value="Alta">Alta</option>
                            <option value="Crítica">Cr&iacute;tica</option>
                        </select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="tkt_estado">Estado *</label>
                        <select class="form-select form-control-compact" id="tkt_estado" name="estado" required>
                            <option value="Abierto">Abierto</option>
                            <option value="En proceso">En proceso</option>
                            <option value="Esperando cliente">Esperando cliente</option>
                            <option value="Resuelto">Resuelto</option>
                            <option value="Cerrado">Cerrado</option>
                        </select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="tkt_resp">Responsable *</label>
                        <input type="text" class="form-control form-control-compact" id="tkt_resp" name="responsable" required>
                    </div>

                    <div class="col-12">
                        <label class="form-label-compact" for="tkt_asunto">Asunto *</label>
                        <input type="text" class="form-control form-control-compact" id="tkt_asunto" name="asunto" required placeholder="Ej: Solicitud de reactivaci&oacute;n tras pago de mensualidad">
                    </div>
                    <div class="col-12">
                        <label class="form-label-compact" for="tkt_desc">Descripci&oacute;n detallada *</label>
                        <textarea class="form-control" id="tkt_desc" name="descripcion" rows="4" required placeholder="Detalle del requerimiento, evidencia o solicitud del cliente..."></textarea>
                    </div>
                    <div class="col-12" id="tkt_adj_wrap">
                        <label class="form-label-compact" for="tkt_adjuntos">Archivos adjuntos (Opcional &bull; Im&aacute;genes o PDF)</label>
                        <div class="crm-adj-box">
                            <div class="crm-adj-meta mb-2">
                                <span><i class="bi bi-paperclip text-teal me-1"></i>Hasta 3 archivos por env&iacute;o &bull; M&aacute;x. 5 MB c/u (JPG, PNG, WEBP, PDF)</span>
                                <span id="tkt_adj_count" class="crm-rep-badge crm-rep-badge-neu">0 / 3</span>
                            </div>
                            <input type="file" class="form-control form-control-sm" id="tkt_adjuntos" accept=".jpg,.jpeg,.png,.webp,.pdf,image/jpeg,image/png,image/webp,application/pdf" multiple>
                            <div id="tkt_adj_preview" class="crm-adj-list d-none"></div>
                        </div>
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Ticket</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL 2: AGREGAR SEGUIMIENTO / COMENTARIO -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalTicketFollowup" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered modal-dialog-scrollable">
        <form id="formTicketFollowup" class="modal-content" enctype="multipart/form-data">
            <input type="hidden" name="action" value="add_followup">
            <input type="hidden" name="id_ticket" id="fu_id_ticket" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-chat-left-text-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Agregar Seguimiento</h5>
                        <small class="text-white-50" id="fu_subtitle">Comentario o nota interna</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-2">
                <div class="row g-2">
                    <div class="col-6">
                        <label class="form-label-compact" for="fu_tipo">Tipo de Registro</label>
                        <select class="form-select form-control-compact" id="fu_tipo" name="tipo">
                            <option value="Respuesta">Respuesta al cliente (visible en Portal)</option>
                            <option value="Nota interna">Nota interna (solo CRM, oculta al cliente)</option>
                            <option value="Evidencia">Evidencia / Referencia (visible en Portal)</option>
                        </select>
                    </div>
                    <div class="col-6">
                        <label class="form-label-compact" for="fu_estado">Actualizar Estado (Opcional)</label>
                        <select class="form-select form-control-compact" id="fu_estado" name="nuevo_estado">
                            <option value="">Conservar estado actual</option>
                            <option value="Abierto">Abierto</option>
                            <option value="En proceso">En proceso</option>
                            <option value="Esperando cliente">Esperando cliente</option>
                            <option value="Resuelto">Resuelto</option>
                            <option value="Cerrado">Cerrado</option>
                        </select>
                    </div>
                </div>
                <div>
                    <label class="form-label-compact" for="fu_mensaje">Mensaje / Detalle *</label>
                    <textarea class="form-control" id="fu_mensaje" name="mensaje" rows="4" required minlength="3" placeholder="Describa la acci&oacute;n realizada o la respuesta al cliente..."></textarea>
                </div>
                <div>
                    <label class="form-label-compact" for="fu_adjuntos">Adjuntar archivos (Opcional &bull; Im&aacute;genes o PDF)</label>
                    <div class="crm-adj-box">
                        <div class="crm-adj-meta mb-1">
                            <span><i class="bi bi-paperclip text-teal me-1"></i>Hasta 3 archivos &times; 5 MB (JPG, PNG, WEBP, PDF)</span>
                            <span id="fu_adj_count" class="crm-rep-badge crm-rep-badge-neu">0 / 3</span>
                        </div>
                        <input type="file" class="form-control form-control-sm" id="fu_adjuntos" accept=".jpg,.jpeg,.png,.webp,.pdf,image/jpeg,image/png,image/webp,application/pdf" multiple>
                        <div id="fu_adj_preview" class="crm-adj-list d-none"></div>
                    </div>
                </div>
                <div id="fu_notificar_wrap" class="form-check form-switch mt-1">
                    <input class="form-check-input" type="checkbox" id="fu_notificar_cli" name="notificar_cliente" value="1" checked>
                    <label class="form-check-label small text-secondary" for="fu_notificar_cli">Notificar esta respuesta por correo al solicitante del ticket</label>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn"><i class="bi bi-send me-1"></i>Guardar Seguimiento</button>
            </div>
        </form>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<script src="https://cdn.datatables.net/1.13.7/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.7/js/dataTables.bootstrap5.min.js"></script>
<script src="../js/crm_context_menu.js?v=$^T"></script>
<script src="../js/crm_tickets.js?v=$^T"></script>
HTML

render_bottom_nav('crm_tickets');

print <<HTML;
</body>
</html>
HTML
1;
