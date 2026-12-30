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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_clientes', 'R');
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

my $id_cliente = $q->param('id') // '';
$id_cliente =~ s/[^A-Za-z0-9\-_]//g;
unless ($id_cliente ne '') {
    print $q->redirect(-uri => 'crm_clientes.pl');
    exit;
}

asegurar_repositorio_crm();
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_clientes', 'U', $id_usuario) ? 1 : 0;
my $can_delete = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_clientes', 'D', $id_usuario) ? 1 : 0;

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $id_esc   = _esc($id_cliente);
my $user_esc = _esc($usuario);
my $role_esc = _esc($role);

my $bloque_ej_exp = $is_global
    ? qq{
                        <div class="col-md-4">
                            <label class="form-label-compact" for="exp_ejecutivo">Ejecutivo Responsable</label>
                            <select class="form-select form-control-compact" id="exp_ejecutivo" name="id_ejecutivo"></select>
                        </div>
    }
    : '';

my $btn_nuevo_ct = $can_update
    ? qq{<button type="button" class="btn btn-sm btn-blue-deep rounded-pill px-3 fw-bold crm-mobile-touch-btn" id="btnNuevoContactoExp"><i class="bi bi-person-plus-fill me-1"></i>Agregar Contacto</button>}
    : '';

my $btn_save_gen = $can_update
    ? qq{<button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Ficha General</button>}
    : '';

my $btn_edit_saas_hdr = $can_update
    ? qq{<a href="crm_clientes.pl?editar=$id_esc" class="btn-tier1-reservar crm-mobile-touch-btn"><i class="bi bi-sliders2"></i><span>Configurador SaaS</span></a>}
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
    titulo      => "Expediente 360° • $id_cliente",
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_clientes'
);

print <<HTML;
<div id="crmExpedienteApp"
     class="content-wrapper container-mobile-flush crm-saas-root p-1 p-md-3"
     data-api-url="../api/crm_clientes_api.pl"
     data-id-cliente="$id_esc"
     data-can-update="$can_update"
     data-can-delete="$can_delete"
     data-is-global="$is_global"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- ENCABEZADO EJECUTIVO 3-TIER DEL EXPEDIENTE 360° -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-person-vcard-fill"></i></span>
                    <span id="hdrExpNombre">Cargando expediente...</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge font-monospace" id="hdrExpId">$id_esc</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_edit_saas_hdr
                    <a href="crm_clientes.pl" class="btn-tier1-config crm-mobile-touch-btn">
                        <i class="bi bi-arrow-left"></i><span>Volver a Clientes</span>
                    </a>
                    <button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnRecargarExpediente">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                </div>
            </div>
        </div>

        <!-- TIER 2: 7 PESTAÑAS DEL EXPEDIENTE 360° -->
        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <ul class="nav nav-pills crm-tabs-scroll w-100" id="expTabsNav" role="tablist">
                    <li class="nav-item"><button class="nav-link active" data-bs-toggle="pill" data-bs-target="#tab-general" type="button" role="tab"><i class="bi bi-building"></i>General</button></li>
                    <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#tab-suscripciones" type="button" role="tab"><i class="bi bi-arrow-repeat"></i>Suscripciones <span class="badge bg-primary ms-1" id="cntTabSubs">0</span></button></li>
                    <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#tab-cobranza" type="button" role="tab"><i class="bi bi-cash-coin"></i>Cobranza</button></li>
                    <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#tab-facturacion" type="button" role="tab"><i class="bi bi-receipt"></i>Facturaci&oacute;n</button></li>
                    <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#tab-comunicaciones" type="button" role="tab"><i class="bi bi-envelope"></i>Comunicaciones</button></li>
                    <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#tab-atencion" type="button" role="tab"><i class="bi bi-life-preserver"></i>Atenci&oacute;n <span class="badge bg-info text-dark ms-1" id="cntTabTkts">0</span></button></li>
                    <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#tab-actividad" type="button" role="tab"><i class="bi bi-clock-history"></i>Actividad</button></li>
                </ul>
            </div>
        </div>

        <!-- TIER 3: RESUMEN DEL CLIENTE -->
        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span id="hdrExpBadgeEstado"></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-person-badge text-primary"></i>Ejecutivo: <strong id="hdrExpEjecutivo">—</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-calendar-check text-teal"></i>Registro: <strong id="hdrExpFechaReg">—</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-arrow-repeat text-success"></i>Suscripciones Activas: <span class="kpi-accent" id="hdrExpSubsAct">0</span></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-wallet2 text-danger"></i>Saldo Pendiente: <strong id="hdrExpSaldo">\$0.00</strong></span>
                    </div>
                    <span class="small text-muted fw-semibold d-none d-lg-inline" id="hdrExpTenantBadge"></span>
                </div>
            </div>
        </div>
    </header>

    <!-- ESTADO DE CARGA / ERROR -->
    <div id="expErrorAlert" class="alert alert-danger rounded-4 d-none"></div>

    <!-- CONTENIDO DE LAS 7 PESTAÑAS -->
    <div class="tab-content" id="expTabsContent">

        <!-- 1. GENERAL + CONTACTOS MÚLTIPLES -->
        <div class="tab-pane fade show active" id="tab-general" role="tabpanel">
            <div class="row g-3">
                <div class="col-lg-7">
                    <div class="card card-mobile-flush shadow-sm crm-table-card h-100">
                        <div class="card-body p-3">
                            <div class="d-flex justify-content-between align-items-center mb-3 flex-wrap gap-2">
                                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-building-gear text-teal me-2"></i>Ficha Comercial del Cliente</h6>
                                <span class="small text-muted">El estado comercial es independiente de cada suscripci&oacute;n</span>
                            </div>
                            <form id="formExpGeneral">
                                <input type="hidden" name="action" value="save">
                                <input type="hidden" name="id_cliente" value="$id_esc">
                                <input type="hidden" name="solo_general" value="1">
                                <div class="row g-2">
                                    <div class="col-md-6">
                                        <label class="form-label-compact" for="exp_nombre">Nombre Comercial / Organizaci&oacute;n *</label>
                                        <input type="text" class="form-control form-control-compact" id="exp_nombre" name="nombre_org" required>
                                    </div>
                                    <div class="col-md-6">
                                        <label class="form-label-compact" for="exp_razon">Raz&oacute;n Social</label>
                                        <input type="text" class="form-control form-control-compact" id="exp_razon" name="razon_org">
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_tipo">Tipo de Cliente</label>
                                        <select class="form-select form-control-compact" id="exp_tipo" name="tipo_cliente">
                                            <option value="Consultorio Individual">Consultorio Individual</option>
                                            <option value="Consultorio Compartido">Consultorio Compartido</option>
                                            <option value="Clínica">Cl&iacute;nica</option>
                                            <option value="Hospital">Hospital</option>
                                            <option value="Centro de Diagnóstico">Centro de Diagn&oacute;stico</option>
                                            <option value="Cadena Multi-Sucursal">Cadena Multi-Sucursal</option>
                                            <option value="Institución CLUES">Instituci&oacute;n CLUES</option>
                                            <option value="Clínica / Consultorio">Cl&iacute;nica / Consultorio</option>
                                            <option value="Laboratorio / Imagenología">Laboratorio / Imagenolog&iacute;a</option>
                                        </select>
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_rfc">RFC</label>
                                        <input type="text" class="form-control form-control-compact text-uppercase" id="exp_rfc" name="rfc_org" maxlength="13">
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_estado">Estado Comercial *</label>
                                        <select class="form-select form-control-compact" id="exp_estado" name="estado_comercial" required>
                                            <option value="Prospecto">Prospecto</option>
                                            <option value="Activo">Activo</option>
                                            <option value="Inactivo">Inactivo</option>
                                        </select>
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_contacto">Nombre del Administrador / Contacto *</label>
                                        <input type="text" class="form-control form-control-compact" id="exp_contacto" name="nombre_admin" required>
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_correo">Correo del Administrador *</label>
                                        <input type="email" class="form-control form-control-compact" id="exp_correo" name="correo_admin" required>
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_telefono">Tel&eacute;fono</label>
                                        <input type="text" class="form-control form-control-compact" id="exp_telefono" name="tel_org">
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_origen">Origen del Lead</label>
                                        <input type="text" class="form-control form-control-compact" id="exp_origen" name="origen">
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label-compact" for="exp_org_saas">ID Tenant SaaS</label>
                                        <input type="text" class="form-control form-control-compact font-monospace" id="exp_org_saas" name="id_org_saas">
                                    </div>
                                    $bloque_ej_exp
                                    <div class="col-12">
                                        <label class="form-label-compact" for="exp_notas">Notas Comerciales</label>
                                        <textarea class="form-control" id="exp_notas" name="notas" rows="3"></textarea>
                                    </div>
                                </div>
                                <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mt-3">
                                    <a href="crm_clientes.pl?editar=$id_esc" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-semibold crm-mobile-touch-btn"><i class="bi bi-sliders2 me-1"></i>Editar Perfil Completo (SEPOMEX, CLUES, Capacidades y Clave)</a>
                                    $btn_save_gen
                                </div>
                            </form>
                        </div>
                    </div>
                </div>

                <div class="col-lg-5 d-flex flex-column gap-3">
                    <div class="card card-mobile-flush shadow-sm crm-table-card">
                        <div class="card-body p-3 d-flex flex-column gap-2">
                            <div class="d-flex justify-content-between align-items-center flex-wrap gap-2">
                                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-sliders2-vertical text-teal me-2"></i>Perfil T&eacute;cnico SaaS</h6>
                                <a href="crm_clientes.pl?editar=$id_esc" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold">Editar</a>
                            </div>
                            <div id="expPerfilSaasCard" class="small text-muted">Cargando perfil t&eacute;cnico...</div>
                        </div>
                    </div>

                    <div class="card card-mobile-flush shadow-sm crm-table-card flex-grow-1">
                        <div class="card-body p-3 d-flex flex-column gap-2">
                            <div class="d-flex justify-content-between align-items-center flex-wrap gap-2">
                                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-people-fill text-teal me-2"></i>Contactos del Cliente</h6>
                                $btn_nuevo_ct
                            </div>
                            <div id="expContactosList" class="d-flex flex-column gap-2">
                                <div class="small text-muted">Cargando contactos...</div>
                            </div>
                            <div id="expTenantReadonlyBox" class="mt-auto pt-2 d-none"></div>
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <!-- 2. SUSCRIPCIONES -->
        <div class="tab-pane fade" id="tab-suscripciones" role="tabpanel">
            <div class="crm-rep-table-card">
                <div class="crm-rep-table-head">
                    <div class="crm-rep-head-left">
                        <span class="crm-rep-head-icon"><i class="bi bi-arrow-repeat"></i></span>
                        <div class="min-w-0">
                            <h6 class="crm-rep-table-title text-truncate">Suscripciones Contratadas (1:N)</h6>
                            <div class="crm-rep-table-sub text-truncate">Vigencias, importe mensualizado y control de acceso SaaS</div>
                        </div>
                    </div>
                    <div class="crm-rep-meta-badges">
                        <a href="crm_suscripciones.pl?cliente=$id_esc&nuevo=1" class="crm-rep-row-btn is-teal"><i class="bi bi-plus-circle"></i><span>Nueva / Gestionar</span></a>
                    </div>
                </div>
                <div class="p-2 p-md-3">
                    <div class="crm-rep-table-wrap">
                        <table class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                            <thead>
                                <tr>
                                    <th style="width:28%;">Suscripci&oacute;n / Plan</th>
                                    <th style="width:18%;">Vigencia</th>
                                    <th style="width:15%;" class="text-end">Importe</th>
                                    <th style="width:25%;" class="text-center">Estado / Acceso SaaS</th>
                                    <th style="width:14%;" class="text-end">Acciones</th>
                                </tr>
                            </thead>
                            <tbody id="expSubsBody">
                                <tr><td colspan="5" class="text-center py-4 crm-rep-secondary">Cargando...</td></tr>
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </div>

        <!-- 3. COBRANZA -->
        <div class="tab-pane fade" id="tab-cobranza" role="tabpanel">
            <div class="crm-rep-table-card">
                <div class="crm-rep-table-head">
                    <div class="crm-rep-head-left">
                        <span class="crm-rep-head-icon"><i class="bi bi-cash-coin"></i></span>
                        <div class="min-w-0">
                            <h6 class="crm-rep-table-title text-truncate">Estado de Cuenta SaaS (Cargos y Pagos)</h6>
                            <div class="crm-rep-table-sub text-truncate">Conciliaci&oacute;n aislada en dat/crm/</div>
                        </div>
                    </div>
                    <div class="crm-rep-meta-badges">
                        <a href="crm_cobranza.pl?cliente=$id_esc" class="crm-rep-row-btn is-teal"><i class="bi bi-wallet2"></i><span>Ir a Cobranza</span></a>
                    </div>
                </div>
                <div class="p-2 p-md-3">
                    <div id="expCobranzaWrap" class="crm-rep-secondary">Cargando movimientos...</div>
                </div>
            </div>
        </div>

        <!-- 4. FACTURACIÓN -->
        <div class="tab-pane fade" id="tab-facturacion" role="tabpanel">
            <div class="card card-mobile-flush shadow-sm crm-table-card">
                <div class="card-body p-3">
                    <h6 class="fw-bold text-navy mb-3"><i class="bi bi-receipt text-teal me-2"></i>Comprobantes y Documentaci&oacute;n Fiscal</h6>
                    <div id="expFacturacionWrap" class="small text-muted">Cargando comprobantes...</div>
                </div>
            </div>
        </div>

        <!-- 5. COMUNICACIONES -->
        <div class="tab-pane fade" id="tab-comunicaciones" role="tabpanel">
            <div class="card card-mobile-flush shadow-sm crm-table-card">
                <div class="card-body p-3">
                    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">
                        <h6 class="fw-bold text-navy mb-0"><i class="bi bi-envelope-check-fill text-teal me-2"></i>Historial de Comunicaciones</h6>
                        <a href="crm_comunicaciones.pl?cliente=$id_esc&nuevo=1" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold crm-mobile-touch-btn"><i class="bi bi-send me-1"></i>Enviar Correo</a>
                    </div>
                    <div id="expComunicacionesWrap" class="small text-muted">Cargando historial...</div>
                </div>
            </div>
        </div>

        <!-- 6. ATENCIÓN -->
        <div class="tab-pane fade" id="tab-atencion" role="tabpanel">
            <div class="card card-mobile-flush shadow-sm crm-table-card">
                <div class="card-body p-3">
                    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">
                        <h6 class="fw-bold text-navy mb-0"><i class="bi bi-life-preserver text-teal me-2"></i>Tickets de Atenci&oacute;n a Clientes</h6>
                        <a href="crm_tickets.pl?cliente=$id_esc&nuevo=1" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold crm-mobile-touch-btn"><i class="bi bi-plus-circle me-1"></i>Nuevo Ticket</a>
                    </div>
                    <div id="expTicketsWrap" class="small text-muted">Cargando tickets...</div>
                </div>
            </div>
        </div>

        <!-- 7. ACTIVIDAD / AUDITORÍA -->
        <div class="tab-pane fade" id="tab-actividad" role="tabpanel">
            <div class="card card-mobile-flush shadow-sm crm-table-card">
                <div class="card-body p-3">
                    <h6 class="fw-bold text-navy mb-3"><i class="bi bi-clock-history text-teal me-2"></i>L&iacute;nea de Tiempo Auditable</h6>
                    <div id="expActividadWrap" class="crm-timeline"></div>
                </div>
            </div>
        </div>
    </div>
</div>

<!-- MODAL CONTACTO ADICIONAL -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCrmContacto" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content">
            <form id="formCrmContacto">
                <input type="hidden" name="action" value="save_contacto">
                <input type="hidden" name="id_cliente" value="$id_esc">
                <input type="hidden" name="id_contacto" id="ctc_id" value="">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-person-plus-fill"></i></span>
                        <div>
                            <h5 class="modal-title mb-0" id="modalCtcTitulo">Nuevo Contacto</h5>
                            <small class="text-white-50">Persona autorizada del cliente $id_esc</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-2">
                    <div>
                        <label class="form-label-compact" for="ctc_nombre">Nombre Completo *</label>
                        <input type="text" class="form-control form-control-compact" id="ctc_nombre" name="nombre" required>
                    </div>
                    <div>
                        <label class="form-label-compact" for="ctc_cargo">Cargo / Rol</label>
                        <input type="text" class="form-control form-control-compact" id="ctc_cargo" name="cargo" placeholder="Ej: Direcci&oacute;n M&eacute;dica / Contabilidad / TI">
                    </div>
                    <div class="row g-2">
                        <div class="col-sm-6">
                            <label class="form-label-compact" for="ctc_correo">Correo</label>
                            <input type="email" class="form-control form-control-compact" id="ctc_correo" name="correo">
                        </div>
                        <div class="col-sm-6">
                            <label class="form-label-compact" for="ctc_telefono">Tel&eacute;fono / WhatsApp</label>
                            <input type="text" class="form-control form-control-compact" id="ctc_telefono" name="telefono">
                        </div>
                    </div>
                    <div class="form-check mt-2">
                        <input class="form-check-input" type="checkbox" id="ctc_principal" name="es_principal" value="1">
                        <label class="form-check-label small fw-semibold" for="ctc_principal">Marcar como contacto principal</label>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Contacto</button>
                </div>
            </form>
        </div>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print qq{<script src="../js/crm_expediente.js?v=$^T"></script>\n};

render_bottom_nav('crm_clientes');

print <<HTML;
</body>
</html>
HTML
1;
