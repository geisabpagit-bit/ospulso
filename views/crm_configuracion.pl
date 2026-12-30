#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use CGI::Carp qw(fatalsToBrowser);
use FindBin;
use File::Spec;
use POSIX qw(strftime);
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
my $can_acc_u  = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_acceso', 'U', $id_usuario) ? 1 : 0;

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_config', 'R');
unless ($ok_rbac) {
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        mensaje       => $msg_rbac,
        rol_requerido => 'Administrador Global'
    );
    exit;
}

asegurar_repositorio_crm();

my $hoy = strftime('%Y-%m-%d', localtime);

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $hoy_esc = _esc($hoy);

my $btn_simular_hdr = $is_global
    ? qq{<button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnSimularCronHdr"><i class="bi bi-play-circle-fill"></i><span>Simular Cron (Dry-Run)</span></button>}
    : '';

my $btn_guardar_cfg = $is_global
    ? qq{<button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Configuraci&oacute;n</button>}
    : qq{<span class="small text-muted"><i class="bi bi-lock me-1"></i>Modo solo lectura (edici&oacute;n exclusiva Administrador Global)</span>};

my $btn_limpiar_dry = $is_global
    ? qq{<button type="button" class="btn btn-sm btn-outline-secondary rounded-pill px-3" id="btnLimpiarDryRuns"><i class="bi bi-eraser me-1"></i>Limpiar Simulaciones QA</button>}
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
    titulo      => 'Configuración y Motor Cron • CRM SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_config'
);

print <<HTML;
<div id="crmConfigApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_config_api.pl"
     data-worker-url="../api/cron_crm_saas_worker.pl"
     data-acceso-url="../api/crm_acceso_api.pl"
     data-can-acceso-u="$can_acc_u"
     data-is-global="$is_global"
     data-hoy="$hoy_esc">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-sliders2"></i></span>
                    <span>Configuraci&oacute;n CRM &amp; Motor Cron</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex" id="hdrModoBadge"><i class="bi bi-shield-check me-1"></i>Dry-Run Seguro</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-config" id="btnRecargarConfig">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    $btn_simular_hdr
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="tier2-view-group" role="group" id="cfgVistaPills">
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-vista="parametros"><i class="bi bi-gear"></i><span>Par&aacute;metros y Blindaje</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-vista="cron"><i class="bi bi-robot"></i><span>Simulador Cron</span><span class="pill-count" id="cntRunsAll">0</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-vista="acceso"><i class="bi bi-shield-lock"></i><span>Control de Acceso</span><span class="pill-count" id="cntAccAll">0</span></button>
                    </div>

                    <div class="tier2-view-group d-none" role="group" id="runsEstadoPills">
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="SIMULADO"><span>Simulados</span><span class="pill-count" id="cntRunsSim">0</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="OMITIDO_SATELITE"><span>Sat&eacute;lite</span><span class="pill-count" id="cntRunsSat">0</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="EJECUTADO"><span>Ejecutados</span><span class="pill-count" id="cntRunsEje">0</span></button>
                    </div>

                    <div class="tier2-view-group d-none" role="group" id="accEstadoPills">
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="solicitada"><span>Solicitadas</span><span class="pill-count" id="cntAccSol">0</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="confirmada"><span>Confirmadas</span><span class="pill-count" id="cntAccConf">0</span></button>
                        <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="omitida_satelite"><span>Sat&eacute;lite</span><span class="pill-count" id="cntAccSat">0</span></button>
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- FRANJA ÚNICA DE 4 KPIs -->
    <section class="crm-rep-kpi-grid mb-3">
        <div class="crm-rep-kpi-card tone-primary">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Blindados Inmutables</div>
                <div class="crm-rep-kpi-val text-truncate">#723800, #965257</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-shield-lock"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-teal">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Simulaciones Cron</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiRunsSim">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-play-circle"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-warning">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Omitidos Sat&eacute;lite</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiRunsSat">0</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-shield-exclamation"></i></span>
        </div>
        <div class="crm-rep-kpi-card tone-info">
            <div class="min-w-0">
                <div class="crm-rep-kpi-label text-truncate">Sync negocios.dat</div>
                <div class="crm-rep-kpi-val text-truncate" id="kpiSyncNegEstado">OFF (Shadow)</div>
            </div>
            <span class="crm-rep-kpi-icon"><i class="bi bi-hdd-network"></i></span>
        </div>
    </section>

    <!-- PANEL 1: PARÁMETROS Y BLINDAJE SATÉLITE -->
    <div id="panelCfgParametros">
        <div class="row g-3 mb-4">
            <div class="col-lg-8">
                <section class="card card-mobile-flush shadow-sm crm-saas-card h-100">
                    <div class="card-body p-3">
                        <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">
                            <h6 class="fw-bold text-navy mb-0"><i class="bi bi-sliders text-teal me-2"></i>Reglas del Ciclo SaaS y Automatizaci&oacute;n</h6>
                            <span class="small text-muted">Persistencia: <code>dat/crm/crm_config.dat</code></span>
                        </div>
                        <form id="formCrmConfig">
                            <input type="hidden" name="action" value="save_config">
                            <div class="row g-3">
                                <div class="col-md-4">
                                    <label class="form-label-compact" for="cfg_umbral_pv">Umbral "Por vencer" (d&iacute;as) *</label>
                                    <input type="number" min="1" max="90" class="form-control form-control-compact" id="cfg_umbral_pv" name="UMBRAL_POR_VENCER" required>
                                </div>
                                <div class="col-md-4">
                                    <label class="form-label-compact" for="cfg_gracia">D&iacute;as de Gracia Default *</label>
                                    <input type="number" min="0" max="60" class="form-control form-control-compact" id="cfg_gracia" name="DIAS_GRACIA_DEFAULT" required>
                                </div>
                                <div class="col-md-4">
                                    <label class="form-label-compact" for="cfg_max_env">Tope Env&iacute;os / Corrida *</label>
                                    <input type="number" min="1" max="500" class="form-control form-control-compact" id="cfg_max_env" name="MAX_ENVIOS_CORRIDA" required>
                                </div>

                                <div class="col-md-6">
                                    <label class="form-label-compact" for="cfg_reglas">Reglas de Aviso (d&iacute;as relativos a vencimiento) *</label>
                                    <input type="text" class="form-control form-control-compact font-monospace" id="cfg_reglas" name="REGLAS_AVISO_DIAS" required placeholder="-15,-7,-3,0,+3,+7,+10">
                                    <small class="text-muted">Negativos = antes de vencer; <code>0</code> = d&iacute;a l&iacute;mite; positivos = d&iacute;as de atraso.</small>
                                </div>
                                <div class="col-md-6">
                                    <label class="form-label-compact" for="cfg_reply_to">Correo Reply-To Comercial (Opcional)</label>
                                    <input type="email" class="form-control form-control-compact" id="cfg_reply_to" name="REPLY_TO_COMERCIAL" placeholder="ventas\@ospulso.com">
                                </div>

                                <div class="col-md-4">
                                    <label class="form-label-compact" for="cfg_dry_run">Modo del Motor Cron *</label>
                                    <select class="form-select form-control-compact" id="cfg_dry_run" name="CRON_DRY_RUN">
                                        <option value="1">1 — Dry-Run (Simulaci&oacute;n segura)</option>
                                        <option value="0">0 — Activo (Solo no-sat&eacute;lite)</option>
                                    </select>
                                </div>
                                <div class="col-md-4">
                                    <label class="form-label-compact" for="cfg_sync_neg">Sync Acceso &rarr; negocios.dat (Gate 5D)</label>
                                    <select class="form-select form-control-compact" id="cfg_sync_neg" name="SYNC_ACCESO_NEGOCIOS">
                                        <option value="0">0 — OFF (Shadow Mode Seguro)</option>
                                        <option value="1">1 — ON (Solo tenants no-sat&eacute;lite)</option>
                                    </select>
                                    <small class="text-muted">Reversible a <code>0</code> en 1 clic; <code>#723800/#965257</code> siempre excluidos.</small>
                                </div>
                                <div class="col-md-4">
                                    <label class="form-label-compact" for="cfg_satelites">Tenants Modo Sat&eacute;lite</label>
                                    <input type="text" class="form-control form-control-compact font-monospace" id="cfg_satelites" name="TENANTS_MODO_SATELITE" placeholder="723800,965257">
                                    <small class="text-muted"><code>723800</code> y <code>965257</code> siempre quedan blindados.</small>
                                </div>
                            </div>
                            <div class="d-flex justify-content-end align-items-center mt-3 pt-2 border-top">
                                $btn_guardar_cfg
                            </div>
                        </form>
                    </div>
                </section>
            </div>

            <div class="col-lg-4">
                <section class="card card-mobile-flush shadow-sm crm-saas-card h-100">
                    <div class="card-body p-3 d-flex flex-column gap-2">
                        <h6 class="fw-bold text-navy mb-0"><i class="bi bi-shield-lock-fill text-teal me-2"></i>Mapa de Protecci&oacute;n de Tenants</h6>
                        <p class="small text-muted mb-1">Lectura directa de <code>dat/negocios.dat</code> (solo lectura). Los tenants marcados como <strong>Sat&eacute;lite Blindado</strong> nunca son tocados por Cron ni Hard Delete.</p>
                        <div id="cfgListaTenants" class="d-flex flex-column gap-2 small">
                            <div class="text-muted">Cargando organizaciones...</div>
                        </div>
                    </div>
                </section>
            </div>
        </div>
    </div>

    <!-- PANEL 2: SIMULADOR Y BITÁCORA CRON -->
    <div id="panelCfgCron" class="d-none">
        <section class="card card-mobile-flush shadow-sm crm-saas-card mb-3">
            <div class="card-body p-3">
                <div class="row g-2 align-items-end">
                    <div class="col-md-4">
                        <label class="form-label-compact" for="sim_fecha">Fecha Simulada para Prueba Dry-Run</label>
                        <input type="date" class="form-control form-control-compact" id="sim_fecha" value="$hoy_esc">
                        <small class="text-muted">Ej: prueba <code>2027-01-22</code> (-7 d&iacute;as) sin alterar reloj ni suscripciones reales.</small>
                    </div>
                    <div class="col-md-8 d-flex flex-wrap gap-2 justify-content-md-end align-items-center">
                        $btn_limpiar_dry
                        <button type="button" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn" id="btnEjecutarSimulacion">
                            <i class="bi bi-play-circle-fill me-1"></i>Ejecutar Simulaci&oacute;n Dry-Run
                        </button>
                    </div>
                </div>
                <div id="simResultadoBanner" class="mt-3 d-none"></div>
            </div>
        </section>

        <section class="crm-rep-table-card mb-4">
            <div class="crm-rep-table-head">
                <div class="crm-rep-head-left">
                    <span class="crm-rep-head-icon"><i class="bi bi-robot"></i></span>
                    <div class="min-w-0">
                        <h6 class="crm-rep-table-title text-truncate">Bit&aacute;cora Idempotente de Ejecuciones Cron</h6>
                        <div class="crm-rep-table-sub text-truncate">Llave anti-duplicados por fecha, suscripci&oacute;n y regla con exclusi&oacute;n inmutable #723800/#965257</div>
                    </div>
                </div>
                <div class="crm-rep-meta-badges">
                    <span class="crm-rep-rango-pill">dat/crm/crm_automation_runs.dat</span>
                </div>
            </div>
            <div class="p-2 p-md-3">
                <div class="crm-rep-table-wrap">
                    <table id="tablaCrmRuns" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                        <thead>
                            <tr>
                                <th style="width:14%;">Folio / Fecha</th>
                                <th style="width:20%;">Suscripci&oacute;n / Cliente</th>
                                <th style="width:16%;">Regla / Plantilla</th>
                                <th style="width:18%;">Llave Idempotencia</th>
                                <th style="width:14%;" class="text-center">Modo / Estado</th>
                                <th style="width:18%;">Detalle</th>
                            </tr>
                        </thead>
                        <tbody></tbody>
                    </table>
                </div>
            </div>
        </section>
    </div>

    <!-- PANEL 3: CONTROL DE ACCESO SAAS (FLUJO 7 PASOS) -->
    <div id="panelCfgAcceso" class="d-none">
        <section class="crm-rep-table-card mb-4">
            <div class="crm-rep-table-head">
                <div class="crm-rep-head-left">
                    <span class="crm-rep-head-icon"><i class="bi bi-shield-lock"></i></span>
                    <div class="min-w-0">
                        <h6 class="crm-rep-table-title text-truncate">Controlador de Acceso SaaS &mdash; Flujo Auditable de 7 Pasos</h6>
                        <div class="crm-rep-table-sub" id="accBannerModo">
                            Modo Shadow Activo (<code>SYNC_ACCESO_NEGOCIOS = 0</code>): todas las operaciones se validan y registran en <code>dat/crm/crm_access_log.dat</code> sin alterar <code>dat/negocios.dat</code>.
                        </div>
                    </div>
                </div>
                <div class="crm-rep-meta-badges">
                    <button type="button" class="crm-rep-row-btn is-teal" id="btnAbrirControlAcceso">
                        <i class="bi bi-sliders2-vertical"></i><span>Evaluar / Solicitar Cambio</span>
                    </button>
                </div>
            </div>
            <div class="p-2 p-md-3">
                <div class="crm-rep-table-wrap">
                    <table id="tablaCrmAccesoLog" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                        <thead>
                            <tr>
                                <th style="width:14%;">Folio / Fecha</th>
                                <th style="width:20%;">Suscripci&oacute;n / Cliente</th>
                                <th style="width:18%;">Operaci&oacute;n / Motivo</th>
                                <th style="width:12%;" class="text-center">Estado</th>
                                <th style="width:24%;">Resultado T&eacute;cnico</th>
                                <th style="width:12%;" class="text-end">Acci&oacute;n</th>
                            </tr>
                        </thead>
                        <tbody></tbody>
                    </table>
                </div>
            </div>
        </section>
    </div>
</div>

<!-- MODAL CONTROL DE ACCESO SAAS (FLUJO 7 PASOS EN MODO SHADOW) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalControlAccesoSaas" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <form id="formControlAccesoSaas" class="modal-content">
            <input type="hidden" name="action" value="execute">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-shield-lock-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="accModalTitle">Control de Acceso SaaS (7 Pasos)</h5>
                        <small class="text-white-50">Pre-evaluaci&oacute;n de candado sat&eacute;lite, pagos, gracia/excepci&oacute;n y cero borrado de datos</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <div class="row g-2 mb-3">
                    <div class="col-md-5">
                        <label class="form-label-compact" for="acc_sub">Suscripci&oacute;n *</label>
                        <select class="form-select form-control-compact" id="acc_sub" name="id_suscripcion" required></select>
                    </div>
                    <div class="col-md-3">
                        <label class="form-label-compact" for="acc_op">Operaci&oacute;n *</label>
                        <select class="form-select form-control-compact" id="acc_op" name="operacion" required>
                            <option value="SUSPEND">Suspender Acceso (Shadow)</option>
                            <option value="REACTIVATE">Reactivar Acceso (Shadow)</option>
                        </select>
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="acc_cat">Categor&iacute;a de Motivo *</label>
                        <select class="form-select form-control-compact" id="acc_cat" name="categoria_motivo" required>
                            <option value="falta_pago">Falta de pago</option>
                            <option value="administrativo">Administrativo</option>
                            <option value="voluntario">Voluntario (solicitud del cliente)</option>
                            <option value="tecnico">T&eacute;cnico</option>
                        </select>
                    </div>
                    <div class="col-md-8">
                        <label class="form-label-compact" for="acc_motivo">Motivo auditable *</label>
                        <input type="text" class="form-control form-control-compact" id="acc_motivo" name="motivo" required minlength="4" placeholder="Ej: Prueba de flujo 7 pasos en Modo Shadow sin afectar acceso real">
                    </div>
                    <div class="col-md-4">
                        <label class="form-label-compact" for="acc_conf_modo">Confirmaci&oacute;n en Shadow</label>
                        <select class="form-select form-control-compact" id="acc_conf_modo" name="confirmar_inmediato">
                            <option value="1">Confirmar de inmediato (confirmada)</option>
                            <option value="0">Dejar pendiente (solicitada)</option>
                        </select>
                    </div>
                </div>

                <div class="form-check bg-warning-subtle border border-warning rounded-3 p-2 ps-4 mb-2 d-none" id="accWrapForzar">
                    <input class="form-check-input" type="checkbox" id="acc_forzar" name="forzar_override" value="1">
                    <label class="form-check-label small" for="acc_forzar"><strong>Confirmaci&oacute;n expresa:</strong> forzar la suspensi&oacute;n aun con saldo \$0.00, gracia o Excepci&oacute;n No-Bloqueo activa</label>
                </div>

                <!-- RESULTADO PREFLIGHT DE LOS 7 PASOS -->
                <div class="border rounded-3 p-3 bg-light mb-2">
                    <div class="small fw-semibold text-navy mb-2"><i class="bi bi-list-check text-teal me-1"></i>Pre-evaluaci&oacute;n de los 7 Pasos</div>
                    <div id="accPreflightSteps" class="d-flex flex-column gap-1 small text-muted">
                        Seleccione una suscripci&oacute;n para evaluar precondiciones...
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-semibold crm-mobile-touch-btn" id="btnEjecutarAcceso"><i class="bi bi-shield-check me-1"></i><span id="txtBtnEjecutarAcceso">Ejecutar Flujo 7 Pasos</span></button>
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
<script src="../js/crm_configuracion.js?v=$^T"></script>
HTML

render_bottom_nav('crm_config');

print <<HTML;
</body>
</html>
HTML
1;
