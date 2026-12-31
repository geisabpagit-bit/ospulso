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
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');
use utils::crm_saas_core qw(asegurar_repositorio_crm resolver_cliente_por_tenant);

my $sd = check_session();
my $q  = $sd->{q};

unless ($sd->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $id_empresa = $sd->{id_empresa} // '';

# Redirección transparente si un perfil Back-Office entra directamente a esta URL
if ($role eq 'Administrador Global' || $role eq 'Ejecutivo Ventas') {
    print $q->header(-status => '302 Found', -location => 'crm_tickets.pl');
    exit;
}

if ($role eq 'Paciente' || $id_empresa eq '' || $id_empresa eq '0') {
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        mensaje       => 'El Portal de Soporte y Tickets es exclusivo para personal operativo y administrativo de organizaciones SaaS.',
        rol_requerido => 'Personal de Organización'
    );
    exit;
}

asegurar_repositorio_crm();
my $tenant_ctx = resolver_cliente_por_tenant($id_empresa);
unless ($tenant_ctx) {
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        mensaje       => 'No fue posible identificar la organización asociada a tu sesión.',
        rol_requerido => 'Personal de Organización'
    );
    exit;
}

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $es_admin_org = ($role =~ /Administrador Organizacion/i) ? 1 : 0;
my $org_label    = _esc($tenant_ctx->{nombre_org} || 'Mi Organización');
my $scope_label  = $es_admin_org ? 'Tickets de toda la organizaci&oacute;n' : 'Mis solicitudes de soporte';
my $nuevo_init   = ($q->param('nuevo') // '') eq '1' ? '1' : '0';

print $q->header(
    -type          => 'text/html',
    -charset       => 'UTF-8',
    -cache_control => 'no-store, no-cache, must-revalidate, max-age=0',
    -pragma        => 'no-cache'
);

render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => 'Soporte y Tickets • OSpulso',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    id_medico     => $id_usuario,
    pagina_actual => 'soporte_tickets'
);

print <<HTML;
<div id="soporteTicketsApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/soporte_tickets_api.pl"
     data-es-admin-org="$es_admin_org"
     data-nuevo-init="$nuevo_init">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-life-preserver"></i></span>
                    <span>Soporte y Tickets</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-building me-1"></i>$org_label</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-config" id="btnRecargarSoporte">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    <button type="button" class="btn-tier1-reservar" id="btnNuevoSoporteTicket">
                        <i class="bi bi-plus-circle"></i><span>Levantar Ticket</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="sopEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span><span class="pill-count" id="cntSopAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Abierto"><span>Abiertos</span><span class="pill-count" id="cntSopAb">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="EN_CURSO"><span>En curso</span><span class="pill-count" id="cntSopProc">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Resuelto"><span>Resueltos</span><span class="pill-count" id="cntSopRes">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Cerrado"><span>Cerrados</span><span class="pill-count" id="cntSopCer">0</span></button>
                        </div>

                        <div class="tier2-executive-select-btn" title="Filtrar por prioridad">
                            <i class="bi bi-flag text-teal"></i>
                            <select id="sopFiltroPrio" class="form-select form-select-sm" aria-label="Filtrar por prioridad">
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
                        <input type="search" id="sopSearchInput" placeholder="Buscar folio TKT-, asunto o categor&iacute;a..." aria-label="Buscar ticket">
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
                <div class="crm-rep-kpi-val text-truncate" id="kpiSopTotal">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-ticket-perforated"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-warning">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Abiertos</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSopAb">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-exclamation-circle"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-info">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">En Curso / Esperando</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSopProc">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-arrow-repeat"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Resueltos / Cerrados</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSopFin">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-check-circle"></i></span>
        </div>
    </section>

    <!-- TABLA DE TICKETS (PATRÓN DIAMOND FINANZAS-COMPACT v1.0 — 6 COLUMNAS) -->
    <section class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-headset"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Centro de Soporte OSpulso</h6>
                    <div class="crm-rep-table-sub text-truncate">$scope_label &bull; Notificaci&oacute;n autom&aacute;tica a soporte central y ejecutivo</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">$org_label</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table id="tablaSoporteTickets" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:15%;">Ticket / Apertura</th>
                            <th style="width:31%;">Asunto / Categor&iacute;a</th>
                            <th style="width:18%;">Report&oacute; / Plan</th>
                            <th style="width:10%;" class="text-center">Prioridad</th>
                            <th style="width:16%;" class="text-center">Estado / Atenci&oacute;n</th>
                            <th style="width:10%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                    <tfoot>
                        <tr>
                            <th colspan="6" class="text-end" id="tfootSoporteResumen">Total en vista: 0 tickets</th>
                        </tr>
                    </tfoot>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL MANDANTE PLANO (DETALLE + HILO DE ATENCIÓN + RESPUESTA INLINE) -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="soporteTicketDrawer" aria-labelledby="sopDrawerTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="sopDrawerTitle">Detalle del Ticket</h6>
            <span class="crm-drawer-sub" id="sopDrawerSub">Cargando...</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="sopDrawerBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL: LEVANTAR NUEVO TICKET (GRID 3 COLUMNAS + FOOTER VISIBLE) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalNuevoSoporteTicket" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <form id="formNuevoSoporteTicket" class="modal-content" enctype="multipart/form-data">
            <input type="hidden" name="action" value="create">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-life-preserver"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Levantar Nuevo Ticket de Soporte</h5>
                        <small class="text-white-50">Se notificar&aacute; autom&aacute;ticamente a soporte central y a tu ejecutivo de cuenta</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <div class="row g-2">
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sop_categoria">Categor&iacute;a *</label>
                        <select class="form-select form-control-compact" id="sop_categoria" name="categoria" required></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sop_prioridad">Prioridad *</label>
                        <select class="form-select form-control-compact" id="sop_prioridad" name="prioridad" required>
                            <option value="Baja">Baja</option>
                            <option value="Media" selected>Media</option>
                            <option value="Alta">Alta</option>
                            <option value="Crítica">Cr&iacute;tica (Urgente)</option>
                        </select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sop_sub">Plan / Suscripci&oacute;n (Opcional)</label>
                        <select class="form-select form-control-compact" id="sop_sub" name="id_suscripcion">
                            <option value="">General de la organizaci&oacute;n</option>
                        </select>
                    </div>

                    <div class="col-12">
                        <label class="form-label-compact" for="sop_asunto">Asunto *</label>
                        <input type="text" class="form-control form-control-compact" id="sop_asunto" name="asunto" required minlength="4" placeholder="Ej: Error al generar recibo de consulta o solicitud de apoyo con acceso">
                    </div>
                    <div class="col-12">
                        <label class="form-label-compact" for="sop_desc">Descripci&oacute;n detallada *</label>
                        <textarea class="form-control" id="sop_desc" name="descripcion" rows="4" required minlength="8" placeholder="Describe qu&eacute; sucedi&oacute;, en qu&eacute; m&oacute;dulo o qu&eacute; apoyo necesitas..."></textarea>
                    </div>
                    <div class="col-12">
                        <label class="form-label-compact" for="sop_adjuntos">Archivos adjuntos (Opcional &bull; Im&aacute;genes o PDF)</label>
                        <div class="crm-adj-box">
                            <div class="crm-adj-meta mb-2">
                                <span><i class="bi bi-paperclip text-teal me-1"></i>Hasta 3 archivos por env&iacute;o &bull; M&aacute;x. 5 MB c/u (JPG, PNG, WEBP, PDF)</span>
                                <span id="sop_adj_count" class="crm-rep-badge crm-rep-badge-neu">0 / 3</span>
                            </div>
                            <input type="file" class="form-control form-control-sm" id="sop_adjuntos" accept=".jpg,.jpeg,.png,.webp,.pdf,image/jpeg,image/png,image/webp,application/pdf" multiple>
                            <div id="sop_adj_preview" class="crm-adj-list d-none"></div>
                        </div>
                    </div>
                    <div class="col-12">
                        <div class="alert alert-light border rounded-3 py-2 px-3 mb-0 small text-secondary d-flex align-items-center gap-2">
                            <i class="bi bi-bell-fill text-teal"></i>
                            <span>Al enviar, recibir&aacute;s un folio <code>TKT-</code> y se avisar&aacute; de inmediato al Administrador Global y al Ejecutivo asignado a <strong>$org_label</strong>.</span>
                        </div>
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 crm-mobile-touch-btn" id="btnGuardarSoporteTicket">
                    <i class="bi bi-send me-1"></i>Enviar Ticket
                </button>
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
<script src="../js/soporte_tickets.js?v=$^T"></script>
HTML

render_bottom_nav('soporte_tickets');

print <<HTML;
</body>
</html>
HTML
1;
