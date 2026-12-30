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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_dashboard', 'R');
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

my $hoy     = strftime('%Y-%m-%d', localtime);
my $mes_act = substr($hoy, 0, 7);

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
my $mes_esc  = _esc($mes_act);

my $filtro_ejecutivo_html = $is_global
    ? qq{
                        <div class="d-flex align-items-center gap-2">
                            <label class="small fw-bold text-navy mb-0 d-none d-md-inline" for="dashFiltroEjecutivo">Ejecutivo:</label>
                            <select id="dashFiltroEjecutivo" class="form-select form-select-sm rounded-pill" aria-label="Filtrar por ejecutivo">
                                <option value="ALL">Toda la cartera</option>
                            </select>
                        </div>
    }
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
    titulo      => 'Dashboard Comercial • CRM SaaS',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_dashboard'
);

print <<HTML;
<div id="crmDashboardApp"
     class="content-wrapper container-mobile-flush crm-saas-root p-1 p-md-3"
     data-api-url="../api/crm_dashboard_api.pl"
     data-mes-init="$mes_esc"
     data-is-global="$is_global"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- ENCABEZADO EJECUTIVO 3-TIER -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-speedometer2"></i></span>
                    <span>Dashboard Comercial CRM SaaS</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex"><i class="bi bi-activity me-1"></i>En vivo</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <a href="crm_clientes.pl" class="btn-tier1-config crm-mobile-touch-btn">
                        <i class="bi bi-person-plus-fill"></i><span class="d-none d-sm-inline">Clientes</span>
                    </a>
                    <a href="crm_suscripciones.pl?nuevo=1" class="btn-tier1-config crm-mobile-touch-btn">
                        <i class="bi bi-arrow-repeat"></i><span class="d-none d-sm-inline">Nueva Suscripci&oacute;n</span>
                    </a>
                    <a href="crm_cobranza.pl" class="btn-tier1-reservar crm-mobile-touch-btn">
                        <i class="bi bi-cash-coin"></i><span>Registrar Pago</span>
                    </a>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex align-items-center justify-content-between gap-2 flex-wrap">
                    <div class="d-flex align-items-center gap-2 flex-wrap">
                        <div class="d-flex align-items-center gap-2">
                            <label class="small fw-bold text-navy mb-0" for="dashFiltroMes"><i class="bi bi-calendar3 text-teal me-1"></i>Periodo:</label>
                            <input type="month" id="dashFiltroMes" class="form-control form-control-sm rounded-pill" value="$mes_esc" aria-label="Mes de análisis">
                        </div>
                        $filtro_ejecutivo_html
                    </div>
                    <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                        <a href="crm_planes.pl" class="btn btn-sm btn-outline-secondary rounded-pill px-3 fw-semibold">
                            <i class="bi bi-layers-fill me-1"></i>Planes
                        </a>
                        <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold crm-mobile-touch-btn" id="btnRefrescarDash">
                            <i class="bi bi-arrow-clockwise me-1"></i>Actualizar KPIs
                        </button>
                    </div>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-bell-fill text-danger"></i>Alertas activas: <strong id="stripTotalAlertas">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-percent text-teal"></i>Tasa cobranza mes: <span class="kpi-accent" id="stripTasaCob">0%</span></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-receipt text-primary"></i>Ticket prom. MRR: <strong id="stripTicketMrr">\$0.00</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-piggy-bank-fill text-success"></i>Saldos a favor: <strong id="stripSaldosFavor">\$0.00</strong></span>
                    </div>
                    <span class="small text-muted d-none d-lg-inline"><i class="bi bi-shield-check text-teal me-1"></i>Conciliado al centavo contra <code>/dat/crm/</code></span>
                </div>
            </div>
        </div>
    </header>

    <!-- SECCIÓN 1: 8 TARJETAS KPI EJECUTIVAS -->
    <section class="mb-3" aria-label="Indicadores clave de desempeño">
        <div class="crm-kpi-grid" id="dashKpiGrid">
            <div class="crm-kpi-card crm-kpi-navy">
                <div class="crm-kpi-label"><span>Clientes Activos</span><i class="bi bi-building-check text-primary"></i></div>
                <div class="crm-kpi-value" id="kpiCliActivos">—</div>
                <div class="crm-kpi-sub" id="kpiCliSub">Cargando cartera...</div>
            </div>
            <div class="crm-kpi-card crm-kpi-success">
                <div class="crm-kpi-label"><span>Suscripciones Activas</span><i class="bi bi-arrow-repeat text-success"></i></div>
                <div class="crm-kpi-value" id="kpiSubsActivas">—</div>
                <div class="crm-kpi-sub" id="kpiSubsDesglose">Cargando ciclo de vida...</div>
            </div>
            <div class="crm-kpi-card">
                <div class="crm-kpi-label"><span>MRR Activo</span><i class="bi bi-graph-up-arrow text-teal"></i></div>
                <div class="crm-kpi-value" id="kpiMrr">—</div>
                <div class="crm-kpi-sub" id="kpiMrrSub">Ingreso mensual recurrente normalizado</div>
            </div>
            <div class="crm-kpi-card crm-kpi-navy">
                <div class="crm-kpi-label"><span>ARR Proyectado</span><i class="bi bi-award-fill text-primary"></i></div>
                <div class="crm-kpi-value" id="kpiArr">—</div>
                <div class="crm-kpi-sub">MRR &times; 12 meses</div>
            </div>
            <div class="crm-kpi-card crm-kpi-success">
                <div class="crm-kpi-label"><span>Cobrado en el Mes</span><i class="bi bi-cash-stack text-success"></i></div>
                <div class="crm-kpi-value" id="kpiCobradoMes">—</div>
                <div class="crm-kpi-sub" id="kpiCobradoSub">Ingresos reales en crm_pagos.dat</div>
            </div>
            <div class="crm-kpi-card crm-kpi-warn">
                <div class="crm-kpi-label"><span>Cobranza Pendiente</span><i class="bi bi-wallet2 text-warning"></i></div>
                <div class="crm-kpi-value" id="kpiCobrPend">—</div>
                <div class="crm-kpi-sub" id="kpiCobrPendSub">Cargos abiertos por cobrar</div>
            </div>
            <div class="crm-kpi-card crm-kpi-danger">
                <div class="crm-kpi-label"><span>Cartera Vencida</span><i class="bi bi-exclamation-octagon-fill text-danger"></i></div>
                <div class="crm-kpi-value text-danger" id="kpiCobrVenc">—</div>
                <div class="crm-kpi-sub" id="kpiCobrVencSub">Cargos fuera de fecha l&iacute;mite</div>
            </div>
            <div class="crm-kpi-card crm-kpi-warn">
                <div class="crm-kpi-label"><span>Riesgo / Suspensi&oacute;n</span><i class="bi bi-shield-exclamation text-warning"></i></div>
                <div class="crm-kpi-value" id="kpiSubsRiesgo">—</div>
                <div class="crm-kpi-sub" id="kpiSubsRiesgoSub">Por vencer, en gracia, vencidas y susp.</div>
            </div>
        </div>
    </section>

    <!-- SECCIÓN 2: BANDEJA DE 6 ALERTAS ACCIONABLES -->
    <section class="card card-mobile-flush shadow-sm crm-saas-card mb-3">
        <div class="card-body p-3">
            <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">
                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-lightning-charge-fill text-warning me-2"></i>Bandeja de Alertas Accionables</h6>
                <span class="small text-muted">Cada tarjeta abre el m&oacute;dulo operativo con el filtro exacto aplicado</span>
            </div>
            <div class="crm-alert-grid" id="dashAlertasGrid">
                <div class="small text-muted py-2">Calculando alertas en vivo...</div>
            </div>
        </div>
    </section>

    <!-- SECCIÓN 3: EVOLUCIÓN DE INGRESOS (6 MESES) + DISTRIBUCIÓN DE MRR POR PLAN -->
    <div class="row g-3 mb-3">
        <div class="col-lg-7">
            <section class="card card-mobile-flush shadow-sm crm-saas-card h-100">
                <div class="card-body p-3 d-flex flex-column">
                    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">
                        <h6 class="fw-bold text-navy mb-0"><i class="bi bi-bar-chart-line-fill text-teal me-2"></i>Evoluci&oacute;n de Cobranza (6 Meses)</h6>
                        <div class="d-flex align-items-center gap-3 small">
                            <span><i class="bi bi-square-fill text-teal me-1"></i>Cobrado real</span>
                            <span><i class="bi bi-square-fill text-secondary opacity-50 me-1"></i>Cargos emitidos</span>
                        </div>
                    </div>
                    <div class="crm-bar-chart-6m mt-auto" id="dashChart6m">
                        <div class="small text-muted">Cargando serie hist&oacute;rica...</div>
                    </div>
                </div>
            </section>
        </div>
        <div class="col-lg-5">
            <section class="card card-mobile-flush shadow-sm crm-saas-card h-100">
                <div class="card-body p-3 d-flex flex-column">
                    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">
                        <h6 class="fw-bold text-navy mb-0"><i class="bi bi-pie-chart-fill text-primary me-2"></i>Distribuci&oacute;n de MRR por Plan</h6>
                        <a href="crm_planes.pl" class="small fw-bold text-decoration-none">Ver planes &rarr;</a>
                    </div>
                    <div id="dashDistPlanes" class="small text-muted">Cargando distribuci&oacute;n...</div>
                </div>
            </section>
        </div>
    </div>

    <!-- SECCIÓN 4: MESAS OPERATIVAS RÁPIDAS (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <div class="row g-3 mb-4">
        <div class="col-lg-6">
            <section class="crm-rep-table-card h-100">
                <div class="crm-rep-table-head">
                    <div class="crm-rep-head-left">
                        <span class="crm-rep-head-icon"><i class="bi bi-calendar-event"></i></span>
                        <div class="min-w-0">
                            <h6 class="crm-rep-table-title text-truncate">Pr&oacute;ximos Vencimientos y Gracia</h6>
                            <div class="crm-rep-table-sub text-truncate">Suscripciones cercanas a corte o en periodo de tolerancia</div>
                        </div>
                    </div>
                    <div class="crm-rep-meta-badges">
                        <a href="crm_suscripciones.pl?estado=Por%20vencer" class="crm-rep-row-btn">Ver todas &rarr;</a>
                    </div>
                </div>
                <div class="p-2 p-md-3">
                    <div class="crm-rep-table-wrap">
                        <table class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                            <thead>
                                <tr>
                                    <th style="width:42%;">Cliente / Plan</th>
                                    <th style="width:24%;">Vencimiento</th>
                                    <th style="width:18%;" class="text-center">Estado</th>
                                    <th style="width:16%;" class="text-end">Acci&oacute;n</th>
                                </tr>
                            </thead>
                            <tbody id="dashProxVencBody">
                                <tr><td colspan="4" class="text-center py-3 crm-rep-secondary">Cargando...</td></tr>
                            </tbody>
                        </table>
                    </div>
                </div>
            </section>
        </div>

        <div class="col-lg-6">
            <section class="crm-rep-table-card h-100">
                <div class="crm-rep-table-head">
                    <div class="crm-rep-head-left">
                        <span class="crm-rep-head-icon"><i class="bi bi-exclamation-diamond"></i></span>
                        <div class="min-w-0">
                            <h6 class="crm-rep-table-title text-truncate">Clientes con Mayor Saldo Pendiente</h6>
                            <div class="crm-rep-table-sub text-truncate">Seguimiento prioritario de cuentas por cobrar SaaS</div>
                        </div>
                    </div>
                    <div class="crm-rep-meta-badges">
                        <a href="crm_cobranza.pl?vista=cargos&estado=Vencido" class="crm-rep-row-btn">Ir a Cobranza &rarr;</a>
                    </div>
                </div>
                <div class="p-2 p-md-3">
                    <div class="crm-rep-table-wrap">
                        <table class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                            <thead>
                                <tr>
                                    <th style="width:42%;">Cliente</th>
                                    <th style="width:21%;" class="text-end">Saldo Pend.</th>
                                    <th style="width:21%;" class="text-end">Vencido</th>
                                    <th style="width:16%;" class="text-end">Acci&oacute;n</th>
                                </tr>
                            </thead>
                            <tbody id="dashTopMorososBody">
                                <tr><td colspan="4" class="text-center py-3 crm-rep-secondary">Cargando...</td></tr>
                            </tbody>
                        </table>
                    </div>
                </div>
            </section>
        </div>

        <div class="col-12">
            <section class="card card-mobile-flush shadow-sm crm-saas-card">
                <div class="card-body p-3">
                    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">
                        <h6 class="fw-bold text-navy mb-0"><i class="bi bi-clock-history text-teal me-2"></i>Actividad Comercial Reciente (Auditor&iacute;a Inmutable)</h6>
                        <span class="small text-muted">Fuente: <code>dat/crm/crm_auditoria.dat</code></span>
                    </div>
                    <div id="dashActividadFeed" class="crm-timeline">
                        <div class="small text-muted">Cargando eventos...</div>
                    </div>
                </div>
            </section>
        </div>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print qq{<script src="../js/crm_dashboard.js?v=$^T"></script>\n};

render_bottom_nav('crm_dashboard');

print <<HTML;
</body>
</html>
HTML
1;
