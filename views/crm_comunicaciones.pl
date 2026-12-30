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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_comunicaciones', 'R');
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

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_comunicaciones', 'C', $id_usuario) ? 1 : 0;
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_comunicaciones', 'U', $id_usuario) ? 1 : 0;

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
my $plt_init   = _esc($q->param('plantilla') // '');
my $nuevo_init = ($q->param('nuevo') // '') eq '1' ? '1' : '0';

my $btn_nuevo_envio = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar" id="btnAbrirCompositor"><i class="bi bi-send"></i><span>Redactar / Enviar</span></button>}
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
    titulo      => 'Comunicaciones y Plantillas • CRM SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_comunicaciones'
);

print <<HTML;
<div id="crmComunicacionesApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_comunicaciones_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-is-global="$is_global"
     data-cliente-init="$cli_init"
     data-sub-init="$sub_init"
     data-plantilla-init="$plt_init"
     data-nuevo-init="$nuevo_init">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-envelope-check-fill"></i></span>
                    <span>Comunicaciones CRM SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-file-earmark-richtext me-1"></i>11 Plantillas Base</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-config" id="btnRecargarComms">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    $btn_nuevo_envio
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="commVistaPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-vista="historial"><i class="bi bi-clock-history"></i><span>Historial</span><span class="pill-count" id="cntCommAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-vista="plantillas"><i class="bi bi-file-earmark-code"></i><span>Plantillas (11)</span></button>
                        </div>

                        <div class="tier2-view-group" role="group" id="commEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Enviado"><span>Enviados</span><span class="pill-count" id="cntCommEnv">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Fallback Local"><span>Local</span><span class="pill-count" id="cntCommFb">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Error"><span>Errores</span><span class="pill-count" id="cntCommErr">0</span></button>
                        </div>
                    </div>

                    <div class="tier2-search-pill ms-auto" id="wrapCommSearch">
                        <i class="bi bi-search text-teal"></i>
                        <input type="search" id="commSearchInput" placeholder="Buscar cliente, correo, asunto o folio..." aria-label="Buscar comunicaci&oacute;n">
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- FRANJA ÚNICA DE 4 KPIs -->
    <section class="crm-rep-kpi-grid mb-3">
        <div class="crm-rep-kpi-card tone-primary">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Total Env&iacute;os</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCommTotal">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-envelope-paper"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Enviados SMTP</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCommEnv">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-check-circle"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-info">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Modo Local / Fallback</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCommFb">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-laptop"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-danger">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Con Error</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiCommErr">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-exclamation-octagon"></i></span>
        </div>
    </section>

    <!-- BANNER DE FILTRO POR CLIENTE -->
    <div id="commClienteBanner" class="alert alert-info border-0 rounded-4 d-none d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3 py-2 px-3 small">
        <span><i class="bi bi-funnel-fill me-2"></i>Mostrando comunicaciones filtradas para el cliente <span id="lblCommCliente" class="font-monospace"></span></span>
        <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3" id="btnLimpiarCommCliente">Ver todas</button>
    </div>

    <!-- PANEL 1: HISTORIAL DE ENVÍOS (PATRÓN DIAMOND FINANZAS-COMPACT v1.0 — 6 COLUMNAS) -->
    <section id="panelCommHistorial" class="crm-rep-table-card mb-4">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-clock-history"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Bit&aacute;cora de Comunicaciones Comerciales y Cobranza</h6>
                    <div class="crm-rep-table-sub text-truncate">Despacho SMTP / Fallback Local aislado de comunicaciones cl&iacute;nicas</div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">dat/crm/crm_comunicaciones_log.dat</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table id="tablaCrmComms" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:15%;">Folio / Fecha</th>
                            <th style="width:23%;">Cliente / Destinatario</th>
                            <th style="width:28%;">Asunto / Plantilla</th>
                            <th style="width:10%;" class="text-center">Canal</th>
                            <th style="width:14%;" class="text-center">Estado</th>
                            <th style="width:10%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                    <tfoot>
                        <tr>
                            <th colspan="6" class="text-end" id="tfootCommResumen">Total en vista: 0 env&iacute;os</th>
                        </tr>
                    </tfoot>
                </table>
            </div>
        </div>
    </section>

    <!-- PANEL 2: CATÁLOGO DE 11 PLANTILLAS EDITABLES -->
    <section id="panelCommPlantillas" class="crm-rep-table-card mb-4 d-none">
        <div class="crm-rep-table-head">
            <div class="crm-rep-head-left">
                <span class="crm-rep-head-icon"><i class="bi bi-file-earmark-richtext"></i></span>
                <div class="min-w-0">
                    <h6 class="crm-rep-table-title text-truncate">Cat&aacute;logo de Plantillas del Ciclo SaaS</h6>
                    <div class="crm-rep-table-sub text-truncate">Variables: <code>{{CLIENTE}}</code>, <code>{{CONTACTO}}</code>, <code>{{PLAN}}</code>, <code>{{IMPORTE}}</code>, <code>{{SALDO_PENDIENTE}}</code>, <code>{{FECHA_VENCIMIENTO}}</code>, <code>{{DIAS_GRACIA}}</code></div>
                </div>
            </div>
            <div class="crm-rep-meta-badges">
                <span class="crm-rep-rango-pill">dat/crm/crm_plantillas.dat</span>
            </div>
        </div>
        <div class="p-2 p-md-3">
            <div class="crm-rep-table-wrap">
                <table class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:24%;">Clave / Nombre</th>
                            <th style="width:18%;">Disparador</th>
                            <th style="width:36%;">Asunto Base</th>
                            <th style="width:12%;" class="text-center">Estado</th>
                            <th style="width:10%;" class="text-end">Acciones</th>
                        </tr>
                    </thead>
                    <tbody id="tbodyPlantillasCrm">
                        <tr><td colspan="5" class="text-center py-4 crm-rep-secondary">Cargando plantillas...</td></tr>
                    </tbody>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL MANDANTE PLANO (DETALLE DE COMUNICACIÓN) -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmCommDrawer" aria-labelledby="crmDrawerCommTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="crmDrawerCommTitle">Detalle de Comunicaci&oacute;n</h6>
            <span class="crm-drawer-sub" id="crmDrawerCommSub">Cargando...</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="crmDrawerCommBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL 1: COMPOSITOR DE COMUNICACIÓN CON VISTA PREVIA EN VIVO -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalComposerCrm" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <form id="formComposerCrm" class="modal-content">
            <input type="hidden" name="action" value="send">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-send-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Redactar Comunicaci&oacute;n CRM</h5>
                        <small class="text-white-50">Env&iacute;o trazable con plantillas din&aacute;micas y vista previa WYSIWYG</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <div id="compSateliteAviso" class="alert alert-info border-0 rounded-3 small mb-2 py-2 d-none">
                    <i class="bi bi-shield-lock-fill me-1"></i><strong>Tenant Productivo en Modo Sat&eacute;lite:</strong> este env&iacute;o es estrictamente manual y trazable; el Cron autom&aacute;tico nunca molestar&aacute; a este cliente.
                </div>
                <div class="row g-2">
                    <div class="col-md-4">
                        <label class="form-label-compact" for="comp_cliente">Cliente *</label>
                        <select class="form-select form-control-compact" id="comp_cliente" name="id_cliente" required></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="comp_sub">Suscripci&oacute;n (Contexto)</label>
                        <select class="form-select form-control-compact" id="comp_sub" name="id_suscripcion"></select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="comp_plantilla">Plantilla Base</label>
                        <select class="form-select form-control-compact" id="comp_plantilla" name="clave_plantilla"></select>
                    </div>

                    <div class="col-md-5">
                        <label class="form-label-compact" for="comp_dest">Correo Destinatario *</label>
                        <input type="email" class="form-control form-control-compact" id="comp_dest" name="destinatario" required placeholder="cliente\@dominio.com">
                    </div>
                    <div class="col-md-3">
                        <label class="form-label-compact" for="comp_canal">Canal de Entrega *</label>
                        <select class="form-select form-control-compact" id="comp_canal" name="canal">
                            <option value="Correo">Correo Electr&oacute;nico (SMTP)</option>
                            <option value="WhatsApp">WhatsApp Web (Registro + Enlace)</option>
                        </select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="comp_asunto">Asunto *</label>
                        <input type="text" class="form-control form-control-compact" id="comp_asunto" name="asunto" required>
                    </div>

                    <div class="col-lg-6">
                        <label class="form-label-compact" for="comp_cuerpo">Cuerpo HTML (Editable) *</label>
                        <textarea class="form-control font-monospace small" id="comp_cuerpo" name="cuerpo_html" rows="8" required></textarea>
                    </div>
                    <div class="col-lg-6">
                        <label class="form-label-compact d-flex justify-content-between align-items-center">
                            <span>Vista Previa Real (Variables Sustituidas)</span>
                            <button type="button" class="btn btn-link btn-sm p-0 text-decoration-none" id="btnRefrescarPreview"><i class="bi bi-eye me-1"></i>Actualizar vista previa</button>
                        </label>
                        <div id="compPreviewBox" class="border rounded-3 p-3 bg-light small" style="min-height:192px;max-height:240px;overflow-y:auto;">
                            <span class="text-muted">Seleccione un cliente y una plantilla para previsualizar el mensaje...</span>
                        </div>
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn" id="btnEnviarComm"><i class="bi bi-send-fill me-1"></i>Enviar y Registrar</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL 2: EDITAR PLANTILLA -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalEditPlantilla" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
        <form id="formEditPlantilla" class="modal-content">
            <input type="hidden" name="action" value="save_template">
            <input type="hidden" name="id_plantilla" id="plt_id" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-file-earmark-code"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Editar Plantilla CRM</h5>
                        <small class="text-white-50" id="plt_clave_lbl">CLAVE</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <div class="row g-2">
                    <div class="col-md-5">
                        <label class="form-label-compact" for="plt_nombre">Nombre de la Plantilla *</label>
                        <input type="text" class="form-control form-control-compact" id="plt_nombre" name="nombre" required>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="plt_disp">Disparador / Evento</label>
                        <input type="text" class="form-control form-control-compact" id="plt_disp" name="disparador">
                    </div>
                    <div class="col-md-3">
                        <label class="form-label-compact" for="plt_activa">Estado</label>
                        <select class="form-select form-control-compact" id="plt_activa" name="activa">
                            <option value="1">Activa</option>
                            <option value="0">Inactiva</option>
                        </select>
                    </div>
                    <div class="col-12">
                        <label class="form-label-compact" for="plt_asunto">Asunto *</label>
                        <input type="text" class="form-control form-control-compact" id="plt_asunto" name="asunto" required>
                    </div>
                    <div class="col-12">
                        <label class="form-label-compact" for="plt_cuerpo">Cuerpo HTML *</label>
                        <textarea class="form-control font-monospace small" id="plt_cuerpo" name="cuerpo_html" rows="7" required></textarea>
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Plantilla</button>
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
<script src="../js/crm_comunicaciones.js?v=$^T"></script>
HTML

render_bottom_nav('crm_comunicaciones');

print <<HTML;
</body>
</html>
HTML
1;
