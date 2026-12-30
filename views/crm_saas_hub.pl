#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use CGI::Carp qw(fatalsToBrowser);
use FindBin;
use File::Spec;
use JSON::PP qw(encode_json);
use open qw(:std :utf8);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    obtener_resumen_alertas_crm
    estado_repositorio_crm
    leer_organizaciones_saas_readonly
    obtener_config_crm
);

my $sd = check_session();
my $q  = $sd->{q};

unless ($sd->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';

my %MODULOS_META = (
    dashboard => {
        page_key => 'crm_dashboard',
        titulo   => 'Dashboard Comercial CRM SaaS',
        icono    => 'bi-speedometer2',
        fase     => 'Fase 0 (Wireframe) -> Fase 4 (KPIs en vivo)',
        desc     => 'Indicadores de cartera, suscripciones, cobranza, MRR y bandeja de alertas accionables.',
        tablas   => ['crm_clientes.dat', 'crm_suscripciones.dat', 'crm_cargos.dat', 'crm_pagos.dat'],
    },
    clientes => {
        page_key => 'crm_clientes',
        titulo   => 'Clientes, Prospectos y Expediente 360°',
        icono    => 'bi-building-check',
        fase     => 'Fase 0 (Wireframe) -> Fase 1 (Operación P0)',
        desc     => 'Directorio central con prospectos, clientes vinculados a tenants, drawer lateral y ficha 360°.',
        tablas   => ['crm_clientes.dat', 'crm_contactos.dat', 'crm_auditoria.dat'],
    },
    planes => {
        page_key => 'crm_planes',
        titulo   => 'Productos y Planes SaaS',
        icono    => 'bi-layers-fill',
        fase     => 'Fase 0 (Wireframe) -> Fase 1 (Operación P0)',
        desc     => 'Catálogo comercial de productos OSpulso, planes, periodicidades, precios y vigencias.',
        tablas   => ['crm_productos.dat', 'crm_planes.dat'],
    },
    suscripciones => {
        page_key => 'crm_suscripciones',
        titulo   => 'Gestor de Suscripciones SaaS',
        icono    => 'bi-arrow-repeat',
        fase     => 'Fase 0 (Wireframe) -> Fase 2 (Operación P0)',
        desc     => 'Unidad principal de operación 1:N con estados calculados (Por vencer, En gracia) y acceso técnico.',
        tablas   => ['crm_suscripciones.dat', 'crm_access_log.dat', 'crm_auditoria.dat'],
    },
    cobranza => {
        page_key => 'crm_cobranza',
        titulo   => 'Cobranza, Pagos y Comprobantes',
        icono    => 'bi-cash-coin',
        fase     => 'Fase 0 (Wireframe) -> Fase 3 (Operación P0)',
        desc     => 'Separación estricta de cargos, pagos, parcialidades, saldos a favor y comprobantes documentales.',
        tablas   => ['crm_cargos.dat', 'crm_pagos.dat', 'crm_aplicaciones_pago.dat', 'crm_comprobantes.dat'],
    },
    comunicaciones => {
        page_key => 'crm_comunicaciones',
        titulo   => 'Comunicaciones y Plantillas CRM',
        icono    => 'bi-envelope-check-fill',
        fase     => 'Fase 0 (Wireframe) -> Fase 5 (Operación P0)',
        desc     => '11 plantillas comerciales/cobranza, compositor sobre utils/mail_utils.pl e historial trazable.',
        tablas   => ['crm_plantillas.dat', 'crm_comunicaciones_log.dat', 'crm_automation_runs.dat'],
    },
    tickets => {
        page_key => 'crm_tickets',
        titulo   => 'Atención a Clientes y Tickets',
        icono    => 'bi-life-preserver',
        fase     => 'Fase 0 (Wireframe) -> Fase 6 (Operación P1)',
        desc     => 'Seguimiento posventa vinculado a cliente y suscripción (acceso, cobro, cambio de plan, soporte).',
        tablas   => ['crm_tickets.dat', 'crm_ticket_seguimientos.dat'],
    },
    reportes => {
        page_key => 'crm_reportes',
        titulo   => 'Reportes Gerenciales y Configuración',
        icono    => 'bi-graph-up-arrow',
        fase     => 'Fase 0 (Wireframe) -> Fase 5/6 (Config & BI)',
        desc     => 'MRR/ARR, morosidad, renovaciones, churn, productividad por ejecutivo y reglas de automatización.',
        tablas   => ['crm_config.dat', 'crm_auditoria.dat', 'crm_automation_runs.dat'],
    },
);

my $mod = lc($q->param('mod') // 'dashboard');
$mod = 'dashboard' unless exists $MODULOS_META{$mod};
if ($mod eq 'dashboard') {
    print $q->redirect(-uri => 'crm_dashboard.pl');
    exit;
}
if ($mod eq 'comunicaciones') {
    my $cli_q = $q->param('cliente') // '';
    $cli_q =~ s/[^A-Za-z0-9\-_]//g;
    my $uri = $cli_q ne '' ? "crm_comunicaciones.pl?cliente=$cli_q&nuevo=1" : 'crm_comunicaciones.pl';
    print $q->redirect(-uri => $uri);
    exit;
}
if ($mod eq 'config') {
    print $q->redirect(-uri => 'crm_configuracion.pl');
    exit;
}
if ($mod eq 'tickets') {
    my $cli_q = $q->param('cliente') // '';
    $cli_q =~ s/[^A-Za-z0-9\-_]//g;
    my $uri = $cli_q ne '' ? "crm_tickets.pl?cliente=$cli_q&nuevo=1" : 'crm_tickets.pl';
    print $q->redirect(-uri => $uri);
    exit;
}
if ($mod eq 'reportes') {
    print $q->redirect(-uri => 'crm_reportes.pl');
    exit;
}
my $meta = $MODULOS_META{$mod};

# Guardia RBAC Híbrida (5 parámetros)
my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, $meta->{page_key}, 'R');
if (!$ok_rbac) {
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        mensaje       => $msg_rbac,
        rol_requerido => 'Ejecutivo Ventas'
    );
    exit;
}

# Bootstrap seguro e idempotente de /dat/crm/
asegurar_repositorio_crm();
my $repo_info = estado_repositorio_crm();
my $alertas   = obtener_resumen_alertas_crm($id_usuario, $role);
my $cfg_crm   = obtener_config_crm();
my $orgs_ro   = leer_organizaciones_saas_readonly($id_usuario, $role);

my $cnt_orgs_total   = scalar(@$orgs_ro);
my $cnt_orgs_activas = scalar(grep { ($_->{activo} // '0') eq '1' } @$orgs_ro);
my $cnt_orgs_inact   = $cnt_orgs_total - $cnt_orgs_activas;

sub _esc {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

my $titulo_esc = _esc($meta->{titulo});
my $desc_esc   = _esc($meta->{desc});
my $fase_esc   = _esc($meta->{fase});
my $icono_esc  = _esc($meta->{icono});
my $role_esc   = _esc($role);
my $user_esc   = _esc($usuario);

my $orgs_preview_json = JSON::PP->new->utf8(0)->encode([
    map {
        {
            id_org       => $_->{id_org},
            nombre       => $_->{nombre},
            razon_social => $_->{razon_social} || $_->{nombre},
            rfc          => $_->{rfc} || 'Sin RFC',
            correo       => $_->{correo} || 'Sin correo',
            telefono     => $_->{telefono} || 'Sin teléfono',
            activo       => $_->{activo},
            fecha_inicio => $_->{fecha_inicio} || 'N/A',
            fecha_fin    => $_->{fecha_fin} || 'N/A',
            clues        => $_->{clues} || 'Privado',
        }
    } @$orgs_ro
]);

print $q->header(
    -type          => 'text/html',
    -charset       => 'UTF-8',
    -cache_control => 'no-store, no-cache, must-revalidate, max-age=0',
    -pragma        => 'no-cache'
);

render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => $meta->{titulo},
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => $meta->{page_key}
);

my $mod_attr = _esc($mod);
my $dry_run_lbl = (($cfg_crm->{CRON_DRY_RUN} // '1') eq '1') ? 'Simulaci&oacute;n (Dry-Run)' : 'Activo';
my $fact_modo   = _esc($cfg_crm->{FACTURACION_MODO} // 'DOCUMENTAL_HARDCODE');
my $hta_badge   = $repo_info->{htaccess_ok}
    ? qq{<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-shield-lock-fill"></i>Zero-Trust .htaccess OK</span>}
    : qq{<span class="crm-sem-badge crm-sem-rojo"><i class="bi bi-shield-exclamation"></i>Revisar .htaccess</span>};

print <<HTML;
<div id="crmSaasHubApp"
     class="content-wrapper container-mobile-flush crm-saas-root p-1 p-md-3"
     data-active-mod="$mod_attr"
     data-role="$role_esc"
     data-usuario="$user_esc">

    <!-- CABECERA HERO 3-TIER HOMOLOGADA -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <!-- TIER 1: NAVY CONTEXTUAL -->
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi $icono_esc"></i></span>
                    <span>$titulo_esc</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline">Fase 0 &bull; Cimientos y Wireframe</span>
                </div>

                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <a href="crm_ventas.pl" class="btn-tier1-config crm-mobile-touch-btn" title="Ir al CRM Ventas actual (Blindado)">
                        <i class="bi bi-shield-check"></i><span>CRM Actual (Blindado)</span>
                    </a>
                    <a href="crm_ventas.pl?seccion=deck_comercial" class="btn-tier1-reservar crm-mobile-touch-btn" title="Abrir Deck Comercial">
                        <i class="bi bi-file-earmark-easel-fill"></i><span>Deck Comercial</span>
                    </a>
                </div>
            </div>
        </div>

        <!-- TIER 2: CONMUTADOR RÁPIDO DE VISTAS DEL WIREFRAME -->
        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="crm-tabs-scroll w-100">
HTML

my @NAV_ORDER = (
    ['clientes',       'bi-building-check',       'Clientes',           'crm_clientes.pl'],
    ['planes',         'bi-layers-fill',          'Planes',             'crm_planes.pl'],
    ['suscripciones',  'bi-arrow-repeat',         'Suscripciones',      'crm_suscripciones.pl'],
    ['cobranza',       'bi-cash-coin',            'Cobranza',           'crm_cobranza.pl'],
    ['comunicaciones', 'bi-envelope-check-fill',  'Comunicaciones',     'crm_saas_hub.pl?mod=comunicaciones'],
    ['tickets',        'bi-life-preserver',       'Atenci&oacute;n',    'crm_saas_hub.pl?mod=tickets'],
    ['reportes',       'bi-graph-up-arrow',       'Reportes y Config.', 'crm_saas_hub.pl?mod=reportes'],
);

foreach my $nav (@NAV_ORDER) {
    my ($k, $ic, $lbl, $href) = @$nav;
    my $act = ($k eq $mod) ? 'active' : '';
    print qq{                        <a href="$href" class="nav-link $act text-decoration-none"><i class="bi $ic"></i><span>$lbl</span></a>\n};
}

print <<HTML;
                    </div>
                </div>
            </div>
        </div>

        <!-- TIER 3: FRANJA DE SALUD Y BLINDAJE -->
        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-folder-check text-teal"></i>B&oacute;veda: <strong>$repo_info->{directorio}</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-table text-primary"></i>Tablas listas: <span class="kpi-accent">$repo_info->{total_tablas}</span></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-buildings text-teal"></i>Tenants (Solo lectura): <strong>$cnt_orgs_total</strong></span>
                        <span class="tier3-kpi-chip d-none d-lg-inline-flex"><i class="bi bi-shield-lock-fill text-teal"></i>Legacy Blindado</span>
                    </div>
                    $hta_badge
                </div>
            </div>
        </div>
    </header>

    <!-- BANNER DE CONTEXTO DE FASE -->
    <div class="crm-phase-banner mb-3 d-flex flex-column flex-md-row align-items-md-center justify-content-between gap-2">
        <div>
            <div class="d-flex align-items-center gap-2 flex-wrap mb-1">
                <span class="crm-sem-badge crm-sem-azul"><i class="bi bi-diagram-3-fill"></i>$fase_esc</span>
                <span class="crm-sem-badge crm-sem-verde"><i class="bi bi-lock-fill"></i>negocios.dat en modo Solo Lectura</span>
            </div>
            <p class="mb-0 small text-secondary fw-semibold">$desc_esc</p>
        </div>
        <div class="d-flex gap-2 flex-wrap">
            <button type="button" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold crm-mobile-touch-btn" id="btnToggleRepoTable">
                <i class="bi bi-database-check me-1"></i>Ver Tablas /dat/crm/
            </button>
        </div>
    </div>
HTML

# ==============================================================================
# VISTA WIREFRAME 1: DASHBOARD COMERCIAL
# ==============================================================================
if ($mod eq 'dashboard') {
    my $al_vencer  = int($alertas->{por_vencer} // 0);
    my $al_atraso  = int($alertas->{pagos_atrasados} // 0);
    my $al_susp    = int($alertas->{accesos_pendiente} // 0);
    my $al_tickets = int($alertas->{tickets_abiertos} // 0);
    my $al_notif   = int($alertas->{errores_notif} // 0);

    print <<HTML;
    <!-- INDICADORES EJECUTIVOS (WIREFRAME OPERATIVO FASE 0) -->
    <section class="mb-3">
        <div class="crm-kpi-grid">
            <div class="crm-kpi-card crm-kpi-navy">
                <div class="crm-kpi-label"><span>Organizaciones SaaS</span><i class="bi bi-buildings text-primary"></i></div>
                <div class="crm-kpi-value">$cnt_orgs_total</div>
                <div class="crm-kpi-sub">Activas: <strong>$cnt_orgs_activas</strong> &bull; Inactivas: <strong>$cnt_orgs_inact</strong></div>
            </div>
            <div class="crm-kpi-card crm-kpi-success">
                <div class="crm-kpi-label"><span>Suscripciones Activas</span><i class="bi bi-arrow-repeat text-success"></i></div>
                <div class="crm-kpi-value">0</div>
                <div class="crm-kpi-sub">Listo para Fase 2 (/dat/crm/crm_suscripciones.dat)</div>
            </div>
            <div class="crm-kpi-card crm-kpi-warn">
                <div class="crm-kpi-label"><span>Cobranza Pendiente</span><i class="bi bi-hourglass-split text-warning"></i></div>
                <div class="crm-kpi-value">\$0.00</div>
                <div class="crm-kpi-sub">Vencida: \$0.00 (Fase 3)</div>
            </div>
            <div class="crm-kpi-card">
                <div class="crm-kpi-label"><span>Cobrado del Mes</span><i class="bi bi-cash-stack text-teal"></i></div>
                <div class="crm-kpi-value">\$0.00</div>
                <div class="crm-kpi-sub">Fuente aislada: crm_pagos.dat</div>
            </div>
            <div class="crm-kpi-card crm-kpi-navy">
                <div class="crm-kpi-label"><span>MRR Normalizado</span><i class="bi bi-graph-up text-teal"></i></div>
                <div class="crm-kpi-value">\$0.00</div>
                <div class="crm-kpi-sub">ARR proyectado: \$0.00</div>
            </div>
        </div>
    </section>

    <!-- BANDEJA DE 6 ALERTAS ACCIONABLES -->
    <section class="card card-mobile-flush shadow-sm mb-3 crm-table-card">
        <div class="card-body p-3">
            <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">
                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-bell-fill text-teal me-2"></i>Alertas Accionables del Ciclo SaaS</h6>
                <span class="crm-sem-badge crm-sem-gris"><i class="bi bi-hand-index-thumb"></i>Cada tarjeta abre su vista filtrada</span>
            </div>
            <div class="crm-alert-grid">
                <a href="crm_suscripciones.pl?estado=Por%20vencer" class="crm-alert-card alert-amarillo">
                    <div>
                        <div class="fw-bold small">Vencimientos pr&oacute;ximos</div>
                        <div class="text-muted small">Umbral: $cfg_crm->{UMBRAL_POR_VENCER} d&iacute;as</div>
                    </div>
                    <span class="crm-alert-count">$al_vencer</span>
                </a>
                <a href="crm_cobranza.pl?estado=Vencido" class="crm-alert-card alert-rojo">
                    <div>
                        <div class="fw-bold small">Pagos atrasados</div>
                        <div class="text-muted small">Cargos con fecha l&iacute;mite vencida</div>
                    </div>
                    <span class="crm-alert-count">$al_atraso</span>
                </a>
                <a href="crm_clientes.pl?estado=Prospecto" class="crm-alert-card alert-azul">
                    <div>
                        <div class="fw-bold small">Clientes en seguimiento</div>
                        <div class="text-muted small">Prospectos y cuentas asignadas</div>
                    </div>
                    <span class="crm-alert-count">0</span>
                </a>
                <a href="crm_suscripciones.pl?estado=Suspendida" class="crm-alert-card alert-naranja">
                    <div>
                        <div class="fw-bold small">Suspensiones / Reactivaciones</div>
                        <div class="text-muted small">Operaciones pendientes de confirmar</div>
                    </div>
                    <span class="crm-alert-count">$al_susp</span>
                </a>
                <a href="crm_saas_hub.pl?mod=tickets" class="crm-alert-card alert-azul">
                    <div>
                        <div class="fw-bold small">Tickets abiertos</div>
                        <div class="text-muted small">Mesa de atenci&oacute;n a clientes</div>
                    </div>
                    <span class="crm-alert-count">$al_tickets</span>
                </a>
                <a href="crm_saas_hub.pl?mod=comunicaciones" class="crm-alert-card alert-rojo">
                    <div>
                        <div class="fw-bold small">Errores de notificaci&oacute;n</div>
                        <div class="text-muted small">Reintentos pendientes en correo</div>
                    </div>
                    <span class="crm-alert-count">$al_notif</span>
                </a>
            </div>
        </div>
    </section>

    <!-- LEYENDA OFICIAL DE ESTADOS SEMÁNTICOS -->
    <section class="card card-mobile-flush shadow-sm mb-3 crm-table-card">
        <div class="card-body p-3">
            <h6 class="fw-bold text-navy mb-2"><i class="bi bi-palette2 text-teal me-2"></i>Sistema Sem&aacute;ntico de Estados (Color + &Iacute;cono + Texto)</h6>
            <div class="d-flex flex-wrap gap-2">
                <span class="crm-sem-badge crm-sem-verde"><i class="bi bi-check-circle-fill"></i>Activo / Pagado</span>
                <span class="crm-sem-badge crm-sem-azul"><i class="bi bi-info-circle-fill"></i>Prospecto / En proceso</span>
                <span class="crm-sem-badge crm-sem-amarillo"><i class="bi bi-clock-history"></i>Por vencer</span>
                <span class="crm-sem-badge crm-sem-naranja"><i class="bi bi-exclamation-triangle-fill"></i>Pendiente / En gracia</span>
                <span class="crm-sem-badge crm-sem-rojo"><i class="bi bi-x-octagon-fill"></i>Vencido / Suspendido</span>
                <span class="crm-sem-badge crm-sem-gris"><i class="bi bi-dash-circle-fill"></i>Cancelado / Finalizado</span>
            </div>
        </div>
    </section>
HTML
}

# ==============================================================================
# VISTA WIREFRAME 2: CLIENTES + DRAWER LATERAL + PREVIEW EXPEDIENTE 360°
# ==============================================================================
elsif ($mod eq 'clientes') {
    print <<HTML;
    <section class="card card-mobile-flush shadow-sm mb-3 crm-saas-card">
        <div class="card-body p-2 p-md-3">
            <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 mb-3">
                <div class="tier2-view-group" role="group" id="wfClientStatusPills">
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-wf-filter="ALL">Todos <span class="pill-count">$cnt_orgs_total</span></button>
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-wf-filter="1">Activos <span class="pill-count">$cnt_orgs_activas</span></button>
                    <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-wf-filter="0">Inactivos <span class="pill-count">$cnt_orgs_inact</span></button>
                </div>
                <div class="tier2-search-pill">
                    <i class="bi bi-search text-teal"></i>
                    <input type="search" id="wfClientSearch" placeholder="Filtrar organizaci&oacute;n, RFC o correo..." aria-label="Filtrar clientes">
                </div>
            </div>

            <div class="crm-saas-table-wrap">
                <table class="table table-diamond crm-saas-table w-100 m-0 border-0" id="wfTablaClientes">
                    <thead>
                        <tr>
                            <th>ID</th>
                            <th>CLIENTE / ORGANIZACI&Oacute;N</th>
                            <th>CORREO / TEL&Eacute;FONO</th>
                            <th>ESTADO</th>
                            <th>VENCIMIENTO ACTUAL</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody id="wfClientesBody">
                        <tr><td colspan="6" class="text-center py-4 text-muted">Cargando vista previa de cartera en modo solo lectura...</td></tr>
                    </tbody>
                </table>
            </div>
        </div>
    </section>

    <!-- PREVIEW EXPEDIENTE 360° (7 PESTAÑAS) -->
    <section class="card card-mobile-flush shadow-sm mb-3 crm-table-card">
        <div class="card-body p-3">
            <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">
                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-person-vcard-fill text-teal me-2"></i>Estructura del Expediente 360&deg; del Cliente (Fase 1)</h6>
                <span class="crm-sem-badge crm-sem-azul"><i class="bi bi-layout-text-window-reverse"></i>7 Pesta&ntilde;as Independientes</span>
            </div>
            <ul class="nav nav-pills crm-tabs-scroll mb-3" role="tablist">
                <li class="nav-item"><button class="nav-link active" data-bs-toggle="pill" data-bs-target="#wfTabGen" type="button"><i class="bi bi-building"></i>General</button></li>
                <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#wfTabSub" type="button"><i class="bi bi-arrow-repeat"></i>Suscripciones</button></li>
                <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#wfTabCob" type="button"><i class="bi bi-cash-coin"></i>Cobranza</button></li>
                <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#wfTabFac" type="button"><i class="bi bi-receipt"></i>Facturaci&oacute;n</button></li>
                <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#wfTabCom" type="button"><i class="bi bi-envelope"></i>Comunicaciones</button></li>
                <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#wfTabTkt" type="button"><i class="bi bi-life-preserver"></i>Atenci&oacute;n</button></li>
                <li class="nav-item"><button class="nav-link" data-bs-toggle="pill" data-bs-target="#wfTabAct" type="button"><i class="bi bi-clock-history"></i>Actividad</button></li>
            </ul>
            <div class="tab-content bg-light border rounded-3 p-3 small text-secondary">
                <div class="tab-pane fade show active" id="wfTabGen">Identidad comercial, raz&oacute;n social, RFC, ejecutivo asignado, contactos m&uacute;ltiples y v&iacute;nculo opcional a Tenant SaaS (<code>id_org_saas</code>).</div>
                <div class="tab-pane fade" id="wfTabSub">Listado 1:N de suscripciones contratadas con planes, periodicidades, vencimientos, estado administrativo y estado t&eacute;cnico de acceso independientes.</div>
                <div class="tab-pane fade" id="wfTabCob">Estado de cuenta SaaS: cargos emitidos, pagos aplicados, parcialidades y saldo a favor en <code>/dat/crm/</code>.</div>
                <div class="tab-pane fade" id="wfTabFac">Comprobantes de pago PDF WYSIWYG (Hoja Carta) y registro documental de facturas/notas de cr&eacute;dito (hardcode temporal sin PAC).</div>
                <div class="tab-pane fade" id="wfTabCom">Compositor directo con plantillas comerciales y bit&aacute;cora de correos enviados v&iacute;a <code>utils/mail_utils.pl</code>.</div>
                <div class="tab-pane fade" id="wfTabTkt">Tickets posventa e incidencias asociadas al cliente y a cada suscripci&oacute;n.</div>
                <div class="tab-pane fade" id="wfTabAct">L&iacute;nea de tiempo inmutable de auditor&iacute;a (<code>dat/crm/crm_auditoria.dat</code>).</div>
            </div>
        </div>
    </section>
HTML
}

# ==============================================================================
# VISTA WIREFRAME 3..8: RESTO DE MÓDULOS EN ROADMAP
# ==============================================================================
else {
    my $tablas_badges = join(' ', map { qq{<span class="crm-sem-badge crm-sem-azul"><i class="bi bi-file-earmark-text"></i>dat/crm/$_</span>} } @{$meta->{tablas}});
    print <<HTML;
    <section class="card card-mobile-flush shadow-sm mb-3 crm-table-card">
        <div class="card-body p-3 p-md-4">
            <div class="row g-3 align-items-center">
                <div class="col-lg-8">
                    <h5 class="fw-bold text-navy mb-2"><i class="bi $icono_esc text-teal me-2"></i>$titulo_esc</h5>
                    <p class="text-secondary small mb-3">$desc_esc</p>
                    <div class="mb-2 small fw-bold text-navy">Tablas ya inicializadas y blindadas en <code>/dat/crm/</code>:</div>
                    <div class="d-flex flex-wrap gap-2 mb-3">$tablas_badges</div>
                    <div class="small text-muted">
                        <i class="bi bi-sliders me-1 text-teal"></i>Modo Automatizaci&oacute;n: <strong>$dry_run_lbl</strong> &bull;
                        Modo Facturaci&oacute;n: <strong>$fact_modo</strong>
                    </div>
                </div>
                <div class="col-lg-4">
                    <div class="crm-timeline">
                        <div class="crm-timeline-item">
                            <div class="fw-bold small text-navy">Fase 0 (Completada)</div>
                            <div class="small text-muted">B&oacute;veda <code>/dat/crm/</code>, RBAC, men&uacute; lateral y estilos responsivos listos.</div>
                        </div>
                        <div class="crm-timeline-item">
                            <div class="fw-bold small text-navy">Siguiente Hito</div>
                            <div class="small text-muted">$fase_esc</div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </section>
HTML
}

# ==============================================================================
# INSPECTOR COLAPSABLE DEL REPOSITORIO /dat/crm/ (VERIFICACIÓN FASE 0)
# ==============================================================================
print <<HTML;
    <section class="card card-mobile-flush shadow-sm mb-4 crm-saas-card d-none" id="crmRepoInspectorCard">
        <div class="card-body p-2 p-md-3">
            <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">
                <h6 class="fw-bold text-navy mb-0"><i class="bi bi-hdd-stack-fill text-teal me-2"></i>Auditor&iacute;a de B&oacute;veda Aislada (<code>dat/crm/</code>)</h6>
                $hta_badge
            </div>
            <div class="crm-saas-table-wrap">
                <table class="table table-diamond crm-saas-table table-sm w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th>ARCHIVO</th>
                            <th>RUTA AISLADA</th>
                            <th>COLUMNAS</th>
                            <th>REGISTROS</th>
                            <th>ESTADO</th>
                        </tr>
                    </thead>
                    <tbody>
HTML

foreach my $tb (@{$repo_info->{tablas}}) {
    my $st_html = $tb->{existe}
        ? qq{<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-check-circle-fill"></i>Inicializada</span>}
        : qq{<span class="crm-sem-badge crm-sem-rojo"><i class="bi bi-x-circle-fill"></i>Faltante</span>};
    print <<HTML;
                        <tr>
                            <td data-label="ARCHIVO"><strong>$tb->{tabla}</strong></td>
                            <td data-label="RUTA AISLADA"><code>$tb->{ruta_rel}</code></td>
                            <td data-label="COLUMNAS">$tb->{columnas}</td>
                            <td data-label="REGISTROS">$tb->{registros}</td>
                            <td data-label="ESTADO">$st_html</td>
                        </tr>
HTML
}

print <<HTML;
                    </tbody>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL RÁPIDO DE CONSULTA (OFFCANVAS RESPONSIVO) -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmQuickDrawer" aria-labelledby="crmQuickDrawerTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title fw-bold mb-0" id="crmQuickDrawerTitle">Consulta R&aacute;pida de Cliente</h6>
            <small class="text-white-50" id="crmQuickDrawerSub">Vista previa en modo solo lectura</small>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body bg-light d-flex flex-column gap-3" id="crmQuickDrawerBody">
        <p class="small text-muted mb-0">Selecciona un registro de la tabla para inspeccionar su ficha r&aacute;pida.</p>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print qq{<script type="application/json" id="crm_hub_orgs_data">$orgs_preview_json</script>\n};
print qq{<script src="../js/crm_saas_hub.js?v=$^T"></script>\n};

render_bottom_nav($meta->{page_key});

print <<HTML;
</body>
</html>
HTML
1;
