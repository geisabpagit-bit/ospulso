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
    ? qq{<button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnNuevoTicket"><i class="bi bi-plus-circle-fill"></i><span>Nuevo Ticket</span></button>}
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
     class="content-wrapper container-mobile-flush crm-saas-root p-1 p-md-3"
     data-api-url="../api/crm_tickets_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-can-delete="$can_delete"
     data-is-global="$is_global"
     data-cliente-init="$cli_init"
     data-sub-init="$sub_init"
     data-nuevo-init="$nuevo_init">

    <!-- ENCABEZADO EJECUTIVO 3-TIER -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-life-preserver"></i></span>
                    <span>Atenci&oacute;n a Clientes (Tickets)</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-chat-dots me-1"></i>Seguimiento 360&deg;</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_nuevo_tkt
                    <button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnRecargarTickets">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="tktEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL">Todos <span class="pill-count" id="cntTktAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Abierto">Abiertos <span class="pill-count" id="cntTktAb">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="EN_CURSO">En curso <span class="pill-count" id="cntTktProc">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Resuelto">Resueltos <span class="pill-count" id="cntTktRes">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Cerrado">Cerrados <span class="pill-count" id="cntTktCer">0</span></button>
                        </div>

                        <select id="tktFiltroPrio" class="form-select form-select-sm rounded-pill" style="width:auto;" aria-label="Filtrar por prioridad">
                            <option value="ALL">Todas las prioridades</option>
                            <option value="Crítica">Cr&iacute;tica</option>
                            <option value="Alta">Alta</option>
                            <option value="Media">Media</option>
                            <option value="Baja">Baja</option>
                        </select>
                    </div>

                    <div class="tier2-search-pill ms-auto">
                        <i class="bi bi-search text-teal"></i>
                        <input type="search" id="tktSearchInput" placeholder="Buscar TKT-, cliente, asunto o categor&iacute;a..." aria-label="Buscar ticket">
                    </div>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-ticket-perforated-fill text-primary"></i>Total: <strong id="kpiTktTotal">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-exclamation-circle-fill text-warning"></i>Abiertos: <strong id="kpiTktAb">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-arrow-repeat text-info"></i>En curso: <strong id="kpiTktProc">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-check-circle-fill text-teal"></i>Resueltos / Cerrados: <span class="kpi-accent" id="kpiTktFin">0</span></span>
                    </div>
                    <span class="small text-muted d-none d-lg-inline"><i class="bi bi-shield-check text-teal me-1"></i>8 categor&iacute;as &bull; Hilo auditable en <code>dat/crm/crm_tickets.dat</code></span>
                </div>
            </div>
        </div>
    </header>

    <div id="tktClienteBanner" class="alert alert-info border-0 rounded-4 d-none d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3 py-2 px-3 small">
        <span><i class="bi bi-funnel-fill me-2"></i>Mostrando tickets filtrados para el cliente <strong id="lblTktCliente" class="font-monospace"></strong></span>
        <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold" id="btnLimpiarTktCliente">Ver todos</button>
    </div>

    <section class="card card-mobile-flush shadow-sm mb-4 crm-saas-card">
        <div class="card-body p-2 p-md-3">
            <div class="crm-saas-table-wrap">
                <table id="tablaCrmTickets" class="table table-diamond crm-saas-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th>TICKET / APERTURA</th>
                            <th>CLIENTE / SUSCRIPCI&Oacute;N</th>
                            <th>ASUNTO / CATEGOR&Iacute;A</th>
                            <th>PRIORIDAD</th>
                            <th>ESTADO / RESP.</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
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
        <form id="formCrmTicket" class="modal-content">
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
        <form id="formTicketFollowup" class="modal-content">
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
                            <option value="Respuesta">Respuesta al cliente</option>
                            <option value="Nota interna">Nota interna</option>
                            <option value="Evidencia">Evidencia / Referencia</option>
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
