#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use open qw(:std :utf8);
use CGI;
use CGI::Carp qw(fatalsToBrowser);
use FindBin;
use lib $FindBin::Bin . '/..';

require "$FindBin::Bin/../auth/check_session.pl";
require "$FindBin::Bin/../utils/sub_header.pl";
require "$FindBin::Bin/../utils/sub_bottom_nav.pl";
require "$FindBin::Bin/../utils/sub_sidebar.pl";
use utils::db_manager qw(leer_tabla);
use POSIX qw(strftime);

my $q = CGI->new;
my $session_data = check_session();
my $fecha_hoy = strftime("%Y-%m-%d", localtime);

if (!$session_data->{session_ok} || $session_data->{role} !~ /Administrador|Caja|Recepcionista|Medico/i) {
    print $q->redirect(-uri => '../index.html');
    exit;
}

# Gobernanza RBAC para Rol Médico en Finanzas
if ($session_data->{role} eq 'Medico') {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
    my $id_usuario_sesion = $session_data->{id_registro} // $session_data->{id_medico} // '';
    my $tiene_permiso = utils::permisos_utils::tiene_permiso_modulo($session_data->{id_empresa} // 0, $session_data->{role}, 'finanzas', 'R', $id_usuario_sesion);
    unless ($tiene_permiso) {
        require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
        render_acceso_denegado(
            q             => $q,
            usuario       => $session_data->{usuario},
            role          => $session_data->{role},
            titulo        => "Finanzas - Acceso Restringido",
            mensaje       => "El módulo de Finanzas no está disponible en Modo Médico para salvaguardar la privacidad financiera durante la atención clínica. Si usted es el Director del consultorio, conmute a su perfil de Administrador Organización en la barra superior.",
            rol_requerido => "Administrador Organización"
        );
        exit;
    }
}

my $id_paciente = $q->param('id') || '';

# Verificar SaaS Capabilities (PACIENTES_ESTADO)
my $has_pacientes_estado = 0;
my $found_pacientes_estado = 0;
my $config_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios_config.dat');
my $id_empresa = $session_data->{id_empresa} // '';
if (-e $config_file && open(my $cf, '<:utf8', $config_file)) {
    while (my $line = <$cf>) {
        chomp($line);
        next if $line =~ /^#|^\s*$/;
        my ($biz_id, $key, $val) = split(/\|/, $line);
        if ($biz_id eq $id_empresa && $key eq 'PACIENTES_ESTADO') {
            $has_pacientes_estado = ($val eq '1') ? 1 : 0;
            $found_pacientes_estado = 1;
            last;
        }
    }
    close($cf);
}
# Fallback para organización matriz (0 o vacía) sin configuración explícita previa pero con CLUE
if (!$found_pacientes_estado && ($id_empresa eq '0' || $id_empresa eq '')) {
    my $negocios_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
    if (-e $negocios_file && open(my $fn, '<:raw', $negocios_file)) {
        while(my $ln = <$fn>) {
            chomp($ln);
            my @f = split(/\|/, $ln, -1);
            my $row_id = $f[0] // '';
            $row_id =~ s/\x00//g;
            $row_id =~ s/^\s+|\s+$//g;
            my $c_val = $f[18] // '';
            $c_val =~ s/\x00//g;
            $c_val =~ s/^\s+|\s+$//g;
            if ($row_id eq '0' && length($c_val)) {
                $has_pacientes_estado = 1;
                last;
            }
        }
        close($fn);
    }
}

my $es_recepcionista = ($session_data->{role} eq 'Recepcionista') ? 1 : 0;
my $titulo_tablero = $es_recepcionista ? 'Mi Tablero de Caja / Turno' : 'Tablero Financiero Ejecutivo';
my $subtitulo_tablero = $es_recepcionista ? 'Métricas personales de cobranza, recibos y turno activo' : 'Métricas consolidadas, rentabilidad y flujo operativo de la organización';
my $badge_ingresos = $es_recepcionista ? 'Cobrado Personal' : 'Cobrado en Caja';
my $badge_egresos = $es_recepcionista ? 'Egresos Personales' : 'Pagado / Egresos';
my $badge_utilidad = $es_recepcionista ? 'Flujo de Turno' : 'Flujo Operativo';

print $q->header(-type => 'text/html', -charset => 'UTF-8');
render_header(usuario => $session_data->{usuario}, titulo => "Finanzas - SDM", role => $session_data->{role}, id_medico => $session_data->{id_medico}, skip_header => 1);

print <<'PAGE_HTML';
<link rel="stylesheet" href="../css/expediente_completo.css?v=3">
<link rel="stylesheet" href="../css/sdm_mobile_standards.css?v=1.1">
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.6/css/dataTables.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/buttons/2.4.1/css/buttons.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/rowgroup/1.4.1/css/rowGroup.bootstrap5.min.css">

PAGE_HTML

utils::sub_sidebar::render_sidebar(
    usuario => $session_data->{usuario},
    role => $session_data->{role},
    id_medico => $session_data->{id_medico},
    pagina_actual => 'finanzas',
    id_empresa => $session_data->{id_empresa} // ''
);

print <<'PAGE_HTML';
<script>
    console.log("[SPA Debug] Declarando funciones de control de Finanzas");

    window.swTab = function(tabId, btnElement) {
        console.log("[SPA Debug] Cambiando a pestaña: " + tabId);
        document.querySelectorAll('.sdm-tab-pane').forEach(el => el.classList.add('d-none'));
        const target = document.getElementById(tabId);
        if(target) target.classList.remove('d-none');
        
        document.querySelectorAll('.sidebar-menu .sub-link').forEach(el => el.classList.remove('active'));
        if(btnElement) {
            btnElement.classList.add('active');
        } else {
            let pureTab = tabId.replace('tab_', '');
            let link = document.querySelector(`.sidebar-menu .sub-link[href*="tab=${pureTab}"]`);
            if (link) {
                link.classList.add('active');
                let parentCollapse = link.closest('.accordion-collapse');
                if (parentCollapse && !parentCollapse.classList.contains('show')) {
                    parentCollapse.classList.add('show');
                    let btn = document.querySelector(`[data-bs-target="#${parentCollapse.id}"]`);
                    if (btn) btn.classList.remove('collapsed');
                }
            }
        }
        
        const titleEl = document.getElementById('mainPageTitle');
        const subtitleEl = document.getElementById('mainPageSubtitle');
        if (titleEl && subtitleEl) {
            if (tabId === 'tab_gastos') {
                titleEl.innerHTML = '<i class="bi bi-cash-stack me-2 text-danger"></i>Control de Egresos y Gastos Operativos';
                subtitleEl.innerText = 'Administración, comprobación y clasificación de gastos operativos, proveedores y pagos de la organización.';
                subtitleEl.classList.remove('d-none');
            } else if (tabId === 'tab_ingresos') {
                titleEl.innerHTML = '<i class="bi bi-graph-up-arrow me-2" style="color: var(--md-teal-clinical, #19B7A5);"></i>Historial de Ingresos';
                subtitleEl.innerText = 'Filtro y registro de ingresos por rango de fecha.';
                subtitleEl.classList.remove('d-none');
            } else if (tabId === 'tab_corte_caja') {
                titleEl.innerHTML = '<i class="bi bi-safe me-2" style="color: var(--md-teal-clinical, #19B7A5);"></i>Corte de Caja Diario';
                subtitleEl.innerText = 'Arqueo de caja física, balance de cobros y resumen ejecutivo de turno.';
                subtitleEl.classList.remove('d-none');
            } else {
                titleEl.innerText = 'Módulo Financiero';
                subtitleEl.classList.add('d-none');
            }
        }
        
        if(window.innerWidth < 992 && btnElement && typeof window.toggleSidebar === 'function') {
            window.toggleSidebar();
        }
        
        if(tabId === 'tab_gastos' && typeof window.renderGastos === 'function') window.renderGastos();
        if(tabId === 'tab_ingresos' && typeof window.renderIngresos === 'function') window.renderIngresos();
        if(tabId === 'tab_reportes' && typeof window.renderReportes === 'function') window.renderReportes();
        if(tabId === 'tab_corte_caja' && typeof window.renderCorteCaja === 'function') window.renderCorteCaja();
    };
    
    window.onFinanzasSubLinkClick = function(e) {
        e.preventDefault();
        const url = new URL(this.href, window.location.origin);
        const tab = url.searchParams.get('tab');
        console.log("[SPA Debug] Interceptado click en sidebar link para tab: " + tab);
        window.history.pushState({ spa: true }, '', this.href);
        window.swTab('tab_' + tab, this);
    };

    window.initFinanzasTabs = function() {
        console.log("[SPA Debug] Inicializando pestañas de Finanzas...");
        const urlParams = new URLSearchParams(window.location.search);
        const activeTab = urlParams.get('tab') || 'resumen';
        window.swTab('tab_' + activeTab);
        
        // Intercept sidebar links to prevent reload if already in finanzas
        document.querySelectorAll('.sidebar-menu .sub-link[href*="finanzas.pl?tab="]').forEach(link => {
            link.removeEventListener('click', window.onFinanzasSubLinkClick);
            link.addEventListener('click', window.onFinanzasSubLinkClick);
        });
    };

    // Registrar en DOMContentLoaded para carga normal, y spa:contentLoaded para navegación SPA
    document.addEventListener("DOMContentLoaded", window.initFinanzasTabs);
    document.addEventListener("spa:contentLoaded", window.initFinanzasTabs);

    window.cancelarRecibo = function(id, tipo) {
        if(typeof Swal === 'undefined') return;
        Swal.fire({
            title: '¿Cancelar Recibo?',
            text: "Esta acción marcará el recibo como cancelado. Por favor, explique el motivo:",
            input: 'text',
            inputAttributes: {
                autocapitalize: 'off',
                required: 'true',
                placeholder: 'Motivo de cancelación'
            },
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#dc3545',
            cancelButtonColor: '#6c757d',
            confirmButtonText: 'Sí, Cancelar',
            cancelButtonText: 'No',
            preConfirm: (motivo) => {
                if (!motivo || motivo.trim() === '') {
                    Swal.showValidationMessage('Debe ingresar un motivo de cancelación');
                    return false;
                }
                return motivo;
            }
        }).then((result) => {
            if (result.isConfirmed) {
                let motivo = result.value;
                $.post('../api/cancelar_recibo_api.pl', { id_recibo: id, tipo: tipo, motivo: motivo }, function(res) {
                    if (res.ok) {
                        Swal.fire({
                            icon: 'success',
                            title: 'Recibo Cancelado',
                            text: res.msg || 'El recibo fue cancelado correctamente.',
                            timer: 2000,
                            showConfirmButton: false
                        });
                        if ($.fn.DataTable && $.fn.DataTable.isDataTable('#dtPublicosCxC')) {
                            $('#dtPublicosCxC').DataTable().ajax.reload(null, false);
                        }
                        if ($.fn.DataTable && $.fn.DataTable.isDataTable('#dtIngresosPrivados')) {
                            $('#dtIngresosPrivados').DataTable().ajax.reload(null, false);
                        }
                        if (typeof cargarIngresos === 'function') cargarIngresos();
                        if (typeof cargarCorteCaja === 'function') cargarCorteCaja();
                    } else {
                        Swal.fire('Error', res.msg, 'error');
                    }
                }, 'json');
            }
        });
    };
</script>
        <!-- Header Compacto -->
        <div class="diamond-header-compact d-flex justify-content-between align-items-center">
            <div class="d-flex align-items-center gap-2 gap-sm-3">
                <div class="profile-hero text-start">
                    <h4 id="mainPageTitle" class="text-truncate m-0 text-white fw-bold" style="max-width: 80vw; letter-spacing: -0.5px;">Módulo Financiero</h4>
                    <p id="mainPageSubtitle" class="text-white-50 small m-0 d-none" style="font-size: 0.8rem;"></p>
                </div>
            </div>
        </div>

        <div class="content-wrapper container-mobile-flush p-1 p-md-4">
            
            <!-- TAB: RESUMEN (Actual Dashboard) -->
            <div id="tab_resumen" class="sdm-tab-pane">

                <!-- Barra de Control Temporal y Filtros Dinámicos (Executive Toolbar) -->
                <div class="card card-mobile-flush border-0 shadow-sm mb-3" style="border-radius: 14px; background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
                    <div class="card-body p-2.5 p-md-4">
                        <div class="d-flex flex-column flex-lg-row justify-content-between align-items-lg-center gap-2 gap-lg-3">
                            <div>
                                <h5 class="fw-bold plus-jakarta mb-1 d-flex align-items-center gap-2" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.05rem;">
                                    <i class="bi bi-speedometer2" style="color: var(--md-teal-clinical, #19B7A5);"></i>
PAGE_HTML
    print "                                    $titulo_tablero\n";
    print <<'PAGE_HTML';
                                </h5>
PAGE_HTML
    print "                                <p class=\"text-muted small mb-0\" style=\"font-size: 0.72rem; line-height: 1.25;\">$subtitulo_tablero</p>\n";
    print <<'PAGE_HTML';
                            </div>
                            
                            <div class="financial-toolbar-controls d-flex flex-column flex-sm-row align-items-stretch align-items-lg-center gap-2">
                                <!-- Botones Rápidos de Periodo -->
                                <div class="btn-group btn-group-sm p-1 bg-light rounded-pill border" role="group" id="filterPillsGroup">
                                    <button type="button" class="btn btn-sm rounded-pill fw-semibold btn-filter-pill btn-light text-secondary" onclick="seleccionarPeriodoDashboard('hoy', this)">Hoy</button>
                                    <button type="button" class="btn btn-sm rounded-pill fw-semibold btn-filter-pill btn-light text-secondary" onclick="seleccionarPeriodoDashboard('semana', this)">Semana</button>
                                    <button type="button" class="btn btn-sm rounded-pill fw-semibold btn-filter-pill active" onclick="seleccionarPeriodoDashboard('mes', this)">Este Mes</button>
                                    <button type="button" class="btn btn-sm rounded-pill fw-semibold btn-filter-pill btn-light text-secondary" onclick="seleccionarPeriodoDashboard('ano', this)">Año</button>
                                    <button type="button" class="btn btn-sm rounded-pill fw-semibold btn-filter-pill btn-light text-secondary" onclick="seleccionarPeriodoDashboard('todo', this)">Todo</button>
                                </div>

                                <!-- Rango Personalizado -->
                                <div class="financial-date-range-bar d-flex align-items-center justify-content-between bg-white p-1 rounded-pill border shadow-xs" style="border-color: rgba(25, 183, 165, 0.4) !important;">
                                    <div class="d-flex align-items-center flex-grow-1 min-w-0">
                                        <input type="date" id="dashFechaInicio" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:100%;" title="Fecha Desde">
                                        <span class="text-muted small px-1 flex-shrink-0"><i class="bi bi-arrow-right"></i></span>
                                        <input type="date" id="dashFechaFin" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:100%;" title="Fecha Hasta">
                                    </div>
                                    <button class="btn btn-sm rounded-pill px-2.5 px-sm-3 text-white flex-shrink-0 d-inline-flex align-items-center justify-content-center" style="background: var(--md-blue-deep, #0A2A66); min-height: 32px;" onclick="aplicarRangoManualDashboard()" title="Actualizar Totales">
                                        <i class="bi bi-arrow-repeat" id="dashRefreshIcon"></i>
                                    </button>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- Capa 1: Flujo de Caja y Rentabilidad Real (Hero KPIs) -->
                <div class="row row-cols-1 row-cols-md-3 g-2 g-md-3 mb-2 mb-md-3">
                    <!-- 1. Ingresos Reales -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-4 border-0 shadow-sm rounded-4" role="button" onclick="swTab('tab_ingresos')" title="Clic para ver detalle en Ingresos" style="cursor: pointer; background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.45) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-uppercase tracking-wider" style="font-size: 0.72rem;">Ingresos Reales</span>
                                <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(16, 185, 129, 0.1);">
                                    <i class="bi bi-cash-stack text-success fs-5"></i>
                                </div>
                            </div>
                            <h2 class="fw-bold m-0 text-success plus-jakarta" id="kpiIngresosTotales" style="font-size: 1.65rem;">$0.00</h2>
                            <div class="d-flex justify-content-between align-items-center mt-2 mt-md-3 pt-2 border-top border-light">
PAGE_HTML
    print "                                <span class=\"badge bg-success bg-opacity-10 text-success rounded-pill px-2 py-1 small fw-semibold\" style=\"font-size: 0.65rem;\">$badge_ingresos</span>\n";
    print <<'PAGE_HTML';
                                <span class="small text-muted d-flex align-items-center gap-1" style="font-size: 0.72rem;">Ver Detalle <i class="bi bi-arrow-right"></i></span>
                            </div>
                        </div>
                    </div>

                    <!-- 2. Total Gastos -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-4 border-0 shadow-sm rounded-4" role="button" onclick="swTab('tab_gastos')" title="Clic para ver detalle en Egresos" style="cursor: pointer; background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.45) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-uppercase tracking-wider" style="font-size: 0.72rem;">Total Gastos</span>
                                <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(239, 68, 68, 0.1);">
                                    <i class="bi bi-graph-down-arrow text-danger fs-5"></i>
                                </div>
                            </div>
                            <h2 class="fw-bold m-0 text-danger plus-jakarta" id="kpiTotalEgresos" style="font-size: 1.65rem;">$0.00</h2>
                            <div class="d-flex justify-content-between align-items-center mt-2 mt-md-3 pt-2 border-top border-light">
PAGE_HTML
    print "                                <span class=\"badge bg-danger bg-opacity-10 text-danger rounded-pill px-2 py-1 small fw-semibold\" style=\"font-size: 0.65rem;\">$badge_egresos</span>\n";
    print <<'PAGE_HTML';
                                <span class="small text-muted d-flex align-items-center gap-1" style="font-size: 0.72rem;">Ver Detalle <i class="bi bi-arrow-right"></i></span>
                            </div>
                        </div>
                    </div>

                    <!-- 3. Utilidad Neta & Margen -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-4 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 2px solid var(--md-teal-clinical, #19B7A5) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-uppercase tracking-wider" style="color: var(--md-blue-deep, #0A2A66); font-size: 0.72rem;">Utilidad Neta</span>
                                <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(10, 42, 102, 0.08);">
                                    <i class="bi bi-wallet2 fs-5" style="color: var(--md-blue-deep, #0A2A66);"></i>
                                </div>
                            </div>
                            <h2 class="fw-bold m-0 plus-jakarta" id="kpiUtilidadNeta" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.65rem;">$0.00</h2>
                            <div class="d-flex justify-content-between align-items-center mt-2 mt-md-3 pt-2 border-top border-light">
                                <span class="small text-muted" id="kpiMargenSubtexto" style="font-size: 0.72rem;">Margen: <span class="fw-bold">0%</span></span>
PAGE_HTML
    print "                                <span class=\"badge rounded-pill px-2 py-1 small fw-semibold\" style=\"background: rgba(10, 42, 102, 0.08); color: var(--md-blue-deep, #0A2A66); font-size: 0.65rem;\">$badge_utilidad</span>\n";
    print <<'PAGE_HTML';
                            </div>
                        </div>
                    </div>
                </div>
PAGE_HTML

    if ($es_recepcionista) {
        print <<'PAGE_HTML';
                <!-- Capa 2: Cobranza y Recibos Personales (Recepcionista) -->
                <div class="row row-cols-1 row-cols-sm-2 g-2 g-md-3 mb-3 mb-md-4">
                    <!-- 1. Recibos Emitidos Personales -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" role="button" onclick="swTab('tab_corte_caja')" title="Clic para ver detalle en Corte de Caja" style="cursor: pointer; background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">Recibos Emitidos (Personales)</span>
                                <i class="bi bi-receipt-cutoff fs-5" style="color: var(--md-blue-deep, #0A2A66);"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-dark plus-jakarta" id="kpiTotalRecibos" style="font-size: 1.25rem;">0</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light d-flex justify-content-between align-items-center">
                                <span class="badge rounded-pill px-2 py-0" style="background: rgba(10, 42, 102, 0.08); color: var(--md-blue-deep, #0A2A66); font-size: 0.65rem;" id="kpiRecibosHoyBadge">Hoy: 0</span>
                                <span class="text-muted" style="font-size:0.7rem;" id="kpiTicketPromedio">(Prom: $0.00)</span>
                            </div>
                        </div>
                    </div>

                    <!-- 2. Eficiencia de Cobro -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">Eficiencia Cobro Turno</span>
                                <i class="bi bi-percent text-success fs-5"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-success plus-jakarta" id="kpiEficiencia" style="font-size: 1.25rem;">100%</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light">
                                <span style="font-size: 0.68rem;">Efectividad en Ventanilla</span>
                            </div>
                        </div>
                    </div>
                </div>
                <span id="kpiCuentasCobrar" class="d-none">$0.00</span>
                <span id="kpiCxcEstado" class="d-none">$0.00</span>
                <span id="kpiPresupuestosActivos" class="d-none">$0.00</span>
                <span id="kpiFacturacion" class="d-none">$0.00</span>
PAGE_HTML
    } else {
        print <<'PAGE_HTML';
                <!-- Capa 2: Cobranza, Recibos y Eficiencia Operativa (Administrador Organización) -->
                <div class="row row-cols-2 row-cols-md-4 g-2 g-md-3 mb-3 mb-md-4">
                    <!-- 4. Cuentas por Cobrar Privadas -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">CxC Privadas</span>
                                <i class="bi bi-wallet text-warning fs-5"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-warning plus-jakarta" id="kpiCuentasCobrar" style="font-size: 1.25rem;">$0.00</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light d-flex justify-content-between align-items-center">
                                <span style="font-size: 0.68rem;">Saldos</span>
                                <a href="../views/pacientes.pl" class="text-decoration-none text-muted" title="Ir a Padrón de Pacientes"><i class="bi bi-people-fill text-primary" style="font-size:0.85rem;"></i></a>
                            </div>
                        </div>
                    </div>
PAGE_HTML

        if ($has_pacientes_estado) {
            print <<'PAGE_HTML';
                    <!-- 5. CxC Estado (Convenios Públicos) -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">CxC Estado</span>
                                <i class="bi bi-bank2 text-info fs-5"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-info plus-jakarta" id="kpiCxcEstado" style="font-size: 1.25rem;">$0.00</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light d-flex justify-content-between align-items-center">
                                <span style="font-size: 0.68rem;">Convenios</span>
                                <i class="bi bi-building text-info" style="font-size:0.85rem;"></i>
                            </div>
                        </div>
                    </div>
                    <span id="kpiPresupuestosActivos" class="d-none">$0.00</span>
                    <span id="kpiFacturacion" class="d-none">$0.00</span>
PAGE_HTML
        } else {
            print <<'PAGE_HTML';
                    <!-- 5. Presupuestos / Cotizado -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">Cotizaciones</span>
                                <i class="bi bi-file-earmark-text text-secondary fs-5"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-dark plus-jakarta" id="kpiPresupuestosActivos" style="font-size: 1.25rem;">$0.00</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light">
                                <span style="font-size: 0.68rem;">Presupuestos</span>
                            </div>
                        </div>
                    </div>
                    <span id="kpiCxcEstado" class="d-none">$0.00</span>
                    <span id="kpiFacturacion" class="d-none">$0.00</span>
PAGE_HTML
        }

        print <<'PAGE_HTML';
                    <!-- 6. Recibos Emitidos -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" role="button" onclick="swTab('tab_corte_caja')" title="Clic para ver detalle en Corte de Caja" style="cursor: pointer; background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">Recibos Emitidos</span>
                                <i class="bi bi-receipt-cutoff fs-5" style="color: var(--md-blue-deep, #0A2A66);"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-dark plus-jakarta" id="kpiTotalRecibos" style="font-size: 1.25rem;">0</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light d-flex justify-content-between align-items-center">
                                <span class="badge rounded-pill px-2 py-0" style="background: rgba(10, 42, 102, 0.08); color: var(--md-blue-deep, #0A2A66); font-size: 0.65rem;" id="kpiRecibosHoyBadge">Hoy: 0</span>
                                <span class="text-muted" style="font-size:0.7rem;" id="kpiTicketPromedio">(Prom: $0.00)</span>
                            </div>
                        </div>
                    </div>

                    <!-- 7. Eficiencia de Cobro -->
                    <div class="col">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                                <span class="small fw-bold text-muted text-truncate" style="font-size: 0.72rem;">Eficiencia Cobro</span>
                                <i class="bi bi-percent text-success fs-5"></i>
                            </div>
                            <h4 class="fw-bold m-0 text-success plus-jakarta" id="kpiEficiencia" style="font-size: 1.25rem;">0%</h4>
                            <div class="small text-muted mt-1 mt-md-2 pt-1 border-top border-light">
                                <span style="font-size: 0.68rem;">Recuperación</span>
                            </div>
                        </div>
                    </div>
                </div>
PAGE_HTML
    }

    print <<'PAGE_HTML';
                <!-- Cinta Ejecutiva Condicional: Custodia de Controles (Visible solo si el tenant opera depósitos en garantía) -->
                <div id="cardCustodiaControlesResumen" class="card card-mobile-flush border-0 shadow-sm rounded-4 mb-3 d-none" style="background: #fffbeb; border: 1.5px solid #f59e0b !important;">
                    <div class="card-body p-2.5 p-md-3">
                        <div class="d-flex flex-column flex-md-row justify-content-between align-items-md-center gap-2">
                            <div class="d-flex align-items-center gap-2">
                                <div class="rounded-circle d-flex align-items-center justify-content-center flex-shrink-0" style="width: 36px; height: 36px; background: rgba(245, 158, 11, 0.16);">
                                    <i class="bi bi-shield-lock-fill text-warning fs-5"></i>
                                </div>
                                <div>
                                    <h6 class="fw-bold plus-jakarta m-0" style="color: #92400e; font-size: 0.9rem;">Cuenta Puente — Custodia de Controles (TV / A/C)</h6>
                                    <p class="text-muted small m-0" style="font-size: 0.72rem;">Ingresos temporales aislados: no inflan Ingresos Reales, Gastos Operativos ni Utilidad Neta.</p>
                                </div>
                            </div>
                            <div class="d-flex flex-wrap align-items-center gap-3">
                                <div class="text-center px-2">
                                    <div class="text-muted text-uppercase fw-bold" style="font-size: 0.65rem;">Depósitos (Periodo)</div>
                                    <div class="fw-bold text-success plus-jakarta" id="kpiCustodiaDepositos" style="font-size: 1rem;">$0.00</div>
                                </div>
                                <div class="text-center px-2 border-start">
                                    <div class="text-muted text-uppercase fw-bold" style="font-size: 0.65rem;">Reembolsos (Periodo)</div>
                                    <div class="fw-bold text-danger plus-jakarta" id="kpiCustodiaReembolsos" style="font-size: 1rem;">$0.00</div>
                                </div>
                                <div class="text-center px-2 border-start">
                                    <div class="text-muted text-uppercase fw-bold" style="font-size: 0.65rem;">Saldo Vivo en Custodia</div>
                                    <div class="d-flex align-items-center gap-1 justify-content-center">
                                        <span class="fw-bold plus-jakarta" id="kpiCustodiaSaldoVivo" style="color: #92400e; font-size: 1.05rem;">$0.00</span>
                                        <span class="badge rounded-pill bg-warning text-dark" id="kpiCustodiaPendientesBadge" style="font-size: 0.65rem;">0 pend.</span>
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- Capa 3: Analítica Visual Avanzada: Evolución & Distribución -->
                <div class="row g-2 g-md-4 mb-3 mb-md-4">
                    <div class="col-lg-7">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-4 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-2 mb-md-3">
                                <div>
                                    <h6 class="fw-bold plus-jakarta mb-1" style="color: var(--md-blue-deep, #0A2A66); font-size: 0.95rem;">Evolución Financiera Semestral</h6>
                                    <p class="text-muted small mb-0" style="font-size: 0.72rem;">Comparativa mensual de ingresos cobrados vs egresos operativos</p>
                                </div>
                            </div>
                            <div style="height: 250px; width: 100%;">
                                <canvas id="lineEvolucionIngresos"></canvas>
                            </div>
                        </div>
                    </div>
                    
                    <div class="col-lg-5">
                        <div class="card card-mobile-flush h-100 p-2.5 p-md-4 border-0 shadow-sm rounded-4 d-flex flex-column justify-content-center" style="background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
                            <div class="d-flex justify-content-between align-items-center mb-2 mb-md-3">
                                <div>
                                    <h6 class="fw-bold plus-jakarta mb-1" style="color: var(--md-blue-deep, #0A2A66); font-size: 0.95rem;">Balance del Periodo</h6>
                                    <p class="text-muted small mb-0" style="font-size: 0.72rem;">Distribución porcentual de flujo de efectivo</p>
                                </div>
                            </div>
                            
                            <div class="d-flex flex-column align-items-center g-0">
                                <div class="position-relative mb-4" style="height: 180px; width: 100%;">
                                    <canvas id="pieResumenFinanzas"></canvas>
                                    <div class="position-absolute top-50 start-50 translate-middle text-center w-100" style="pointer-events: none; margin-top: 2px;">
                                        <h5 class="fw-bold m-0 plus-jakarta" id="pieCenterValFinanzas" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.15rem;">$0</h5>
                                        <span class="text-muted fw-semibold" style="font-size: 0.7rem; text-transform: uppercase; letter-spacing: 0.5px;">Total Flujo</span>
                                    </div>
                                </div>
                                <div class="d-flex justify-content-center gap-4 w-100">
                                    <!-- Ingresos -->
                                    <div class="d-flex align-items-center gap-2">
                                        <span style="width: 10px; height: 10px; border-radius: 50%; background-color: #10b981; display: inline-block;"></span>
                                        <div class="d-flex align-items-baseline gap-1">
                                            <span class="text-muted small">Ingresos:</span>
                                            <span class="fw-bold plus-jakarta" style="font-size: 0.95rem; color: var(--md-blue-deep, #0A2A66);" id="legIngresosFinanzas">$0.00</span>
                                        </div>
                                    </div>
                                    
                                    <!-- Egresos -->
                                    <div class="d-flex align-items-center gap-2">
                                        <span style="width: 10px; height: 10px; border-radius: 50%; background-color: #ef4444; display: inline-block;"></span>
                                        <div class="d-flex align-items-baseline gap-1">
                                            <span class="text-muted small">Egresos:</span>
                                            <span class="fw-bold plus-jakarta" style="font-size: 0.95rem; color: var(--md-blue-deep, #0A2A66);" id="legEgresosFinanzas">$0.00</span>
                                        </div>
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>
            </div>

            <!-- TAB: INGRESOS -->
            <div id="tab_ingresos" class="sdm-tab-pane d-none">
                
                <!-- Dock Premium de Filtros de Ingresos (Una Sola Fila) -->
                <div class="card card-mobile-flush border-0 shadow-sm mb-3" style="border-radius: 14px; background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
                    <div class="card-body p-2 p-md-2.5">
                        <div class="d-flex flex-wrap align-items-center justify-content-between gap-2">
                            
                            <!-- Grupo de Filtros Integrados -->
                            <div class="d-flex flex-wrap align-items-center gap-2">
                                
                                <!-- Rango de Fechas (Executive Range Bar) -->
                                <div class="financial-date-range-bar d-flex align-items-center bg-white p-1 rounded-pill border shadow-xs" style="border-color: rgba(25, 183, 165, 0.4) !important;">
                                    <div class="d-flex align-items-center min-w-0">
                                        <span class="text-muted small ps-2 pe-1 fw-bold" style="font-size: 0.72rem;">Desde:</span>
                                        <input type="date" id="ing_fecha_inicio" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:115px;" title="Fecha Desde" onchange="cargarIngresos()">
                                        <span class="text-muted small px-1 flex-shrink-0"><i class="bi bi-arrow-right"></i></span>
                                        <span class="text-muted small px-1 fw-bold" style="font-size: 0.72rem;">Hasta:</span>
                                        <input type="date" id="ing_fecha_fin" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:115px;" title="Fecha Hasta" onchange="cargarIngresos()">
                                    </div>
                                </div>

                                <!-- Selector Multi-select de Método de Pago (Cápsula Ejecutiva) a la izquierda de Médico -->
                                <div class="dropdown" id="dropdownMetodosPagoIngresosWrapper">
                                    <button class="btn btn-sm bg-white rounded-pill border shadow-xs d-flex align-items-center gap-2 px-3 dropdown-toggle" type="button" id="btnDropdownMetodosPagoIngresos" data-bs-toggle="dropdown" data-bs-auto-close="outside" aria-expanded="false" style="border-color: rgba(25, 183, 165, 0.4) !important; min-height: 36px; color: var(--md-blue-deep, #0A2A66); font-size: 0.76rem; font-weight: 600;">
                                        <span class="text-muted fw-bold" style="font-size: 0.72rem;">Método de Pago:</span>
                                        <span id="labelMetodosSeleccionadosIngresos" class="badge rounded-pill" style="background: rgba(25, 183, 165, 0.15); color: #00796b; font-size: 0.72rem;">Todos</span>
                                    </button>
                                    <div class="dropdown-menu p-2 shadow-lg border-0 rounded-3" aria-labelledby="btnDropdownMetodosPagoIngresos" style="min-width: 260px; font-size: 0.8rem; z-index: 1050;">
                                        <div class="d-flex justify-content-between align-items-center pb-2 mb-2 border-bottom">
                                            <span class="fw-bold small text-muted">Filtrar por Método</span>
                                            <div class="d-flex gap-1">
                                                <button type="button" class="btn btn-link btn-sm p-0 text-decoration-none fw-semibold" style="font-size: 0.7rem; color: #19B7A5;" onclick="marcarTodosMetodosPagoIngresos(true)">Todos</button>
                                                <span class="text-muted small">|</span>
                                                <button type="button" class="btn btn-link btn-sm p-0 text-decoration-none fw-semibold text-danger" style="font-size: 0.7rem;" onclick="marcarTodosMetodosPagoIngresos(false)">Ninguno</button>
                                            </div>
                                        </div>
                                        <div id="listaMetodosPagoIngresosCheckboxes" style="max-height: 220px; overflow-y: auto;">
                                            <!-- Checkboxes generados dinámicamente -->
                                        </div>
                                    </div>
                                </div>

                                <!-- Selector de Médico (Cápsula Ejecutiva) -->
                                <div class="d-flex align-items-center bg-white p-1 ps-2.5 rounded-pill border shadow-xs" style="border-color: rgba(25, 183, 165, 0.4) !important; min-height: 36px;">
                                    <span class="text-muted small pe-1 fw-bold flex-shrink-0" style="font-size: 0.72rem;">Médico:</span>
                                    <select id="filtro_medico_ingresos" class="form-select form-select-sm border-0 bg-transparent fw-semibold" style="font-size:0.76rem; min-width: 150px; color: var(--md-blue-deep, #0A2A66);" onchange="aplicarFiltroMedicoIngresos()">
                                        <option value="">Todos</option>
                                    </select>
                                </div>

                            </div>

                            <!-- Botón de Filtrar -->
                            <div class="d-flex align-items-center gap-2">
                                <button class="btn btn-sm rounded-pill px-3 text-white fw-bold flex-shrink-0 d-inline-flex align-items-center justify-content-center shadow-xs" style="background: var(--md-blue-deep, #0A2A66); min-height: 36px; font-size: 0.78rem;" onclick="cargarIngresos()" title="Filtrar">
                                    <i class="bi bi-funnel me-1"></i>Filtrar
                                </button>
                            </div>

                        </div>
                    </div>
                </div>

                <div class="row g-4">
                    <!-- Tabla 1: Ingresos Privados / Efectivo -->
                    <div class="col-12">
                        <div class="card border-0 shadow-sm p-3 p-md-4 rounded-4" style="background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important; box-shadow: 0 4px 15px rgba(10, 42, 102, 0.05);">
                            <div class="d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 mb-3 pb-2 border-bottom border-light">
                                <div class="d-flex align-items-center gap-2">
                                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 38px; height: 38px; background: rgba(16, 185, 129, 0.1);">
                                        <i class="bi bi-wallet2 text-success fs-5"></i>
                                    </div>
                                    <div>
                                        <h5 class="fw-bold m-0 plus-jakarta" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.15rem;">Ingresos Privados</h5>
                                        <p class="text-muted small m-0" style="font-size: 0.82rem;">Detalle de ingresos recibidos por servicios privados en el periodo seleccionado.</p>
                                    </div>
                                </div>
                                <div class="d-flex align-items-center gap-2">
                                    <span class="badge bg-success bg-opacity-10 text-success rounded-pill px-3 py-1 fw-semibold small">Efectivo / Ventanilla</span>
                                </div>
                            </div>
                            <div class="table-responsive">
                                <table id="dtIngresosPrivados" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                    <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                        <tr>
                                            <th style="width: 7%;">Folio</th>
                                            <th style="width: 12%;">Fecha</th>
                                            <th style="width: 12%;">Origen</th>
                                            <th style="width: 23%;">Paciente</th>
                                            <th style="width: 20%;">Médico / Concepto</th>
                                            <th style="width: 10%;">Forma Pago</th>
                                            <th style="width: 8%;" class="text-end">Monto</th>
                                            <th style="width: 8%;" class="text-center">Acciones</th>
                                        </tr>
                                    </thead>
                                    <tbody style="font-size: 10px !important;"></tbody>
                                    <tfoot class="bg-light fw-bold" style="font-size: 11px !important;">
                                        <tr>
                                            <th colspan="6" class="text-end">Total Ingresos Privados:</th>
                                            <th class="text-end text-success" id="tfootTotalPrivados">$0.00</th>
                                            <th></th>
                                        </tr>
                                    </tfoot>
                                </table>
                            </div>
                        </div>
                    </div>

                    <!-- Tabla 1.5: Ingresos Temporales - Depósitos de Control (Aislados) -->
                    <div class="col-12 d-none" id="cardIngresosTemporalesControl">
                        <div class="card border-0 shadow-sm p-3 p-md-4 rounded-4" style="background: #FFFFFF; border: 1.5px solid #f59e0b !important; box-shadow: 0 4px 15px rgba(245, 158, 11, 0.08);">
                            <div class="d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 mb-3 pb-2 border-bottom border-light">
                                <div class="d-flex align-items-center gap-2">
                                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 38px; height: 38px; background: rgba(245, 158, 11, 0.14);">
                                        <i class="bi bi-shield-lock text-warning fs-5"></i>
                                    </div>
                                    <div>
                                        <h5 class="fw-bold m-0 plus-jakarta" style="color: #92400e; font-size: 1.1rem;">Ingresos Temporales — Depósitos de Control (Custodia)</h5>
                                        <p class="text-muted small m-0" style="font-size: 0.8rem;">Cómputo diario aislado: fondos en garantía que se compensan al registrar su Reembolso de Control.</p>
                                    </div>
                                </div>
                                <div class="d-flex align-items-center gap-2">
                                    <span class="badge bg-warning bg-opacity-25 text-dark rounded-pill px-3 py-1 fw-semibold small">Cuenta Puente / Custodia</span>
                                </div>
                            </div>
                            <div class="table-responsive">
                                <table id="dtDepositosControlIngresos" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                    <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                        <tr>
                                            <th style="width: 8%;">Folio</th>
                                            <th style="width: 12%;">Fecha</th>
                                            <th style="width: 22%;">Paciente</th>
                                            <th style="width: 20%;">Control / Habitación</th>
                                            <th style="width: 10%;">Forma Pago</th>
                                            <th style="width: 12%;">Estatus Custodia</th>
                                            <th style="width: 8%;" class="text-end">Monto</th>
                                            <th style="width: 8%;" class="text-center">Acciones</th>
                                        </tr>
                                    </thead>
                                    <tbody style="font-size: 10px !important;"></tbody>
                                    <tfoot class="bg-light fw-bold" style="font-size: 11px !important;">
                                        <tr>
                                            <th colspan="6" class="text-end">Total Depósitos de Control (Aislado):</th>
                                            <th class="text-end text-warning" id="tfootTotalDepositosControl">$0.00</th>
                                            <th></th>
                                        </tr>
                                    </tfoot>
                                </table>
                            </div>
                        </div>
                    </div>

PAGE_HTML

    if ($has_pacientes_estado) {
        print <<'PAGE_HTML';
                    <!-- Tabla 2: Ingresos Municipio -->
                    <div class="col-12">
                        <div class="card border-0 shadow-sm p-3 p-md-4 rounded-4" style="background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important; box-shadow: 0 4px 15px rgba(10, 42, 102, 0.05);">
                            <div class="d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 mb-3 pb-2 border-bottom border-light">
                                <div class="d-flex align-items-center gap-2">
                                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 38px; height: 38px; background: rgba(13, 202, 240, 0.1);">
                                        <i class="bi bi-building text-info fs-5"></i>
                                    </div>
                                    <div>
                                        <h5 class="fw-bold m-0 plus-jakarta" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.15rem;">Ingresos Municipio</h5>
                                        <p class="text-muted small m-0" style="font-size: 0.82rem;">Detalle de ingresos generados por derechohabientes del Municipio en el periodo seleccionado.</p>
                                    </div>
                                </div>
                                <div class="d-flex align-items-center gap-2">
                                    <span class="badge bg-info bg-opacity-10 text-info rounded-pill px-3 py-1 fw-semibold small">Convenio Institucional</span>
                                </div>
                            </div>
                            <div class="table-responsive">
                                <table id="dtIngresosMunicipio" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                    <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                        <tr>
                                            <th style="width: 8%;">Folio OS</th>
                                            <th style="width: 12%;">Fecha</th>
                                            <th style="width: 30%;">Paciente / Trabajador</th>
                                            <th style="width: 16%;">Dependencia</th>
                                            <th style="width: 19%;">Médico / Concepto</th>
                                            <th style="width: 7%;" class="text-end">Monto</th>
                                            <th style="width: 8%;" class="text-center">Acciones</th>
                                        </tr>
                                    </thead>
                                    <tbody style="font-size: 10px !important;"></tbody>
                                    <tfoot class="bg-light fw-bold" style="font-size: 11px !important;">
                                        <tr>
                                            <th colspan="5" class="text-end">Total Ingresos Municipio:</th>
                                            <th class="text-end text-info" id="tfootTotalMunicipio">$0.00</th>
                                            <th></th>
                                        </tr>
                                    </tfoot>
                                </table>
                            </div>
                        </div>
                    </div>
PAGE_HTML
    }

    print <<'PAGE_HTML';
                </div>
            </div>

            <!-- TAB: GASTOS -->
            <div id="tab_gastos" class="sdm-tab-pane d-none">
                
                <!-- Dock Premium de Filtros de Egresos (Una Sola Fila) -->
                <div class="card card-mobile-flush border-0 shadow-sm mb-3" style="border-radius: 14px; background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
                    <div class="card-body p-2 p-md-2.5">
                        <div class="d-flex flex-wrap align-items-center justify-content-between gap-2">
                            
                            <!-- Grupo de Filtros Integrados -->
                            <div class="d-flex flex-wrap align-items-center gap-2">
                                
                                <!-- Rango de Fechas (Executive Range Bar) -->
                                <div class="financial-date-range-bar d-flex align-items-center bg-white p-1 rounded-pill border shadow-xs" style="border-color: rgba(25, 183, 165, 0.4) !important;">
                                    <div class="d-flex align-items-center min-w-0">
                                        <span class="text-muted small ps-2 pe-1 fw-bold" style="font-size: 0.72rem;">Desde:</span>
                                        <input type="date" id="gastos_f_inicio" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:115px;" title="Fecha Desde">
                                        <span class="text-muted small px-1 flex-shrink-0"><i class="bi bi-arrow-right"></i></span>
                                        <span class="text-muted small px-1 fw-bold" style="font-size: 0.72rem;">Hasta:</span>
                                        <input type="date" id="gastos_f_fin" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:115px;" title="Fecha Hasta">
                                    </div>
                                </div>

                                <!-- Selector de Categoría (Cápsula Ejecutiva) -->
                                <div class="d-flex align-items-center bg-white p-1 ps-2.5 rounded-pill border shadow-xs" style="border-color: rgba(25, 183, 165, 0.4) !important; min-height: 36px;">
                                    <span class="text-muted small pe-1 fw-bold flex-shrink-0" style="font-size: 0.72rem;">Categoría:</span>
                                    <select id="filtro_cat_gasto" class="form-select form-select-sm border-0 bg-transparent fw-semibold" style="font-size:0.76rem; min-width: 140px; color: var(--md-blue-deep, #0A2A66);" onchange="alCambiarFiltroCategoriaGasto()">
                                        <option value="">Todas las Categorías</option>
                                    </select>
                                </div>

                                <!-- Selector de Subcategoría en Cascada (Cápsula Ejecutiva, Estado Inicial: Hidden) -->
                                <div id="wrap_filtro_subcat_gasto" class="d-flex align-items-center bg-white p-1 ps-2.5 rounded-pill border shadow-xs d-none" style="border-color: rgba(25, 183, 165, 0.4) !important; min-height: 36px; display: none;">
                                    <span class="text-muted small pe-1 fw-bold flex-shrink-0" style="font-size: 0.72rem;">Subcategoría:</span>
                                    <select id="filtro_subcat_gasto" class="form-select form-select-sm border-0 bg-transparent fw-semibold" style="font-size:0.76rem; min-width: 140px; color: var(--md-blue-deep, #0A2A66);" onchange="renderGastos()">
                                        <option value="">Todas las Subcategorías</option>
                                    </select>
                                    <span id="badge_sin_subcat_gasto" class="badge bg-light text-muted border rounded-pill px-2.5 py-1 d-none align-items-center ms-1" style="font-size: 0.72rem;">
                                        <i class="bi bi-dash-circle me-1 text-secondary"></i>Sin Subcategorias
                                    </span>
                                </div>

                            </div>

                            <!-- Botones de Acción (Filtrar a la izquierda de Registrar Gasto) -->
                            <div class="d-flex align-items-center gap-2">
                                <button class="btn btn-sm rounded-pill px-3 text-white fw-bold flex-shrink-0 d-inline-flex align-items-center justify-content-center shadow-xs" style="background: var(--md-blue-deep, #0A2A66); min-height: 36px; font-size: 0.78rem;" onclick="renderGastos()" title="Filtrar">
                                    <i class="bi bi-funnel me-1"></i>Filtrar
                                </button>
                                <button class="btn btn-sm rounded-pill px-3 text-white fw-bold flex-shrink-0 d-inline-flex align-items-center justify-content-center shadow-xs" style="background: var(--md-teal-clinical, #19B7A5); min-height: 36px; font-size: 0.78rem;" onclick="abrirModalGasto()">
                                    <i class="bi bi-plus-lg me-1"></i>Registrar Gasto
                                </button>
                            </div>

                        </div>
                    </div>
                </div>

                <div class="card border-0 shadow-sm p-3 p-md-4 rounded-4 mb-4" style="background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important; box-shadow: 0 4px 15px rgba(10, 42, 102, 0.05);">
                    <div class="d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 mb-3 pb-2 border-bottom border-light">
                        <div class="d-flex align-items-center gap-2">
                            <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 38px; height: 38px; background: rgba(239, 68, 68, 0.1);">
                                <i class="bi bi-cash-stack text-danger fs-5"></i>
                            </div>
                            <div>
                                <h5 class="fw-bold m-0 plus-jakarta" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.15rem;">Egresos y Gastos Operativos</h5>
                                <p class="text-muted small m-0" style="font-size: 0.82rem;">Detalle de compras, comprobantes fiscales y egresos clasificados en el periodo seleccionado.</p>
                            </div>
                        </div>
                        <div class="d-flex align-items-center gap-2">
                            <span class="badge bg-danger bg-opacity-10 text-danger rounded-pill px-3 py-1 fw-semibold small">Egresos / Salidas</span>
                        </div>
                    </div>
                    <div class="table-responsive">
                        <table class="table table-hover table-sm align-middle w-100" id="tablaGastos" style="font-size: 10px !important;">
                            <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                <tr>
                                    <th style="width: 10%;">Fecha</th>
                                    <th style="width: 18%;">Categoría / Sub</th>
                                    <th style="width: 18%;">Proveedor</th>
                                    <th style="width: 14%;">Origen</th>
                                    <th style="width: 20%;">Concepto</th>
                                    <th style="width: 10%;" class="text-end">Monto</th>
                                    <th style="width: 10%;" class="text-center">Acciones</th>
                                </tr>
                            </thead>
                            <tbody id="tbodyGastos" style="font-size: 10px !important;">
                                <tr><td colspan="7" class="text-center text-muted"><div class="spinner-border text-primary spinner-border-sm me-2"></div>Cargando...</td></tr>
                            </tbody>
                            <tfoot class="bg-light fw-bold" style="font-size: 11px !important;">
                                <tr>
                                    <td colspan="5" class="text-end">Total Gastos Operativos:</td>
                                    <td id="tfootGastosMonto" class="text-end text-danger">$0.00</td>
                                    <td></td>
                                </tr>
                                <tr id="trTfootReembolsosControl" class="d-none" style="background: #fffbeb;">
                                    <td colspan="5" class="text-end" style="color: #92400e;">Reembolsos de Control (Custodia - Aislados):</td>
                                    <td id="tfootReembolsosControlMonto" class="text-end" style="color: #b45309;">$0.00</td>
                                    <td></td>
                                </tr>
                            </tfoot>
                        </table>
                    </div>
                </div>
            </div>





            <!-- TAB: FACTURACION -->
            <div id="tab_facturacion" class="sdm-tab-pane d-none">
                <div class="bento-card">
                    <h4 class="fw-bold plus-jakarta mb-4 text-dark">Facturación Electrónica (PAC SAT)</h4>
                    <p class="text-muted">Pronto: Emisión de CFDI 4.0 conectado a PAC.</p>
                </div>
            </div>

            <!-- TAB: REPORTES -->
            <div id="tab_reportes" class="sdm-tab-pane d-none">
                <div class="bento-card">
                    <h4 class="fw-bold plus-jakarta mb-4 text-dark">Reportes Financieros (P&L)</h4>
                    <p class="text-muted">Pronto: Generador de estados de resultados y exportación a PDF/Excel.</p>
                </div>
            </div>

        </div> <!-- content-wrapper -->
    
PAGE_HTML
    my $es_admin_modal_flag = ($session_data->{role} =~ /Administrador/i) ? '1' : '0';
    print <<"PAGE_HTML";
<!-- Modal Nuevo Gasto (Floating Armor) - Movido fuera del contexto de apilamiento para evitar solapamiento con navbar -->
<div class="modal fade modal-diamond" id="modalGasto" tabindex="-1" aria-hidden="true" data-es-admin="$es_admin_modal_flag" style="z-index: 105150 !important;">
PAGE_HTML
    print <<'PAGE_HTML';
    <div class="modal-dialog modal-dialog-centered modal-lg">
        <div class="modal-content border-0 shadow-lg">
            <div class="modal-header border-bottom border-light">
                <h5 class="modal-title d-flex align-items-center m-0 fw-bold plus-jakarta" style="color: var(--md-blue-deep, #0A2A66);">
                    <div class="rounded-circle d-flex align-items-center justify-content-center me-2" style="width: 34px; height: 34px; background: rgba(25, 183, 165, 0.1);">
                        <i class="bi bi-cash-stack" style="color: var(--md-teal-clinical, #19B7A5) !important;"></i>
                    </div>
                    <span>Registrar Gasto</span>
                </h5>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body">
                <form id="formGasto">
                    <input type="hidden" id="id_gasto" name="id_gasto" value="">
                    <div class="row">
                        <div class="col-md-6">
                            <div class="mb-3">
                                <label for="fecha_gasto" class="form-label">Fecha del Gasto</label>
                                <input type="date" class="form-control" id="fecha_gasto" required>
                            </div>
                        </div>
                        <div class="col-md-6">
                            <div class="mb-3">
                                <label for="origen_gasto" class="form-label d-flex justify-content-between">
                                    <span>Origen del Dinero</span>
                                    <a href="javascript:void(0)" onclick="abrirModalOrigenesDinero()" class="text-muted"><i class="bi bi-gear-fill"></i></a>
                                </label>
                                <select class="form-select" id="origen_gasto" required onchange="onOrigenGastoChange()">
                                    <option value="">Cargando...</option>
                                </select>
                                <div id="alertaOrigenNoFisico" class="alert alert-info py-1.5 px-2 mt-1 mb-0 d-none" style="font-size: 0.72rem; line-height: 1.3;">
                                    <i class="bi bi-info-circle-fill me-1"></i><strong>Pago fuera de caja física:</strong> Capture el monto <strong>REAL</strong> a pagar (no capture $0.00). Este egreso <strong>NO</strong> descuenta del efectivo físico de su turno.
                                </div>
                            </div>
                        </div>
                    </div>
                    <div class="row">
                        <div class="col-md-4">
                            <div class="mb-3">
                                <label for="cat_gasto" class="form-label d-flex justify-content-between align-items-center">
                                    <span>Categoría Principal</span>
                                    <a href="javascript:void(0)" onclick="abrirModalCategorias()" class="text-muted" title="Gestionar Categorías"><i class="bi bi-gear-fill"></i></a>
                                </label>
                                <select class="form-select" id="cat_gasto" required onchange="filtrarSubcategorias()">
                                    <option value="">Seleccione...</option>
                                </select>
                            </div>
                        </div>
                        <div class="col-md-4" id="col_subcat_gasto" style="display:none;">
                            <div class="mb-3">
                                <label for="subcat_gasto" class="form-label">Subcategoría Nivel 2</label>
                                <select class="form-select" id="subcat_gasto" onchange="filtrarSubcategorias3()">
                                    <option value="">Seleccione...</option>
                                </select>
                            </div>
                        </div>
                        <div class="col-md-4" id="col_subcat3_gasto" style="display:none;">
                            <div class="mb-3">
                                <label for="subcat3_gasto" class="form-label">Detalle Gasto (Nivel 3)</label>
                                <select class="form-select" id="subcat3_gasto">
                                    <option value="">Seleccione...</option>
                                </select>
                            </div>
                        </div>
                    </div>
                    <!-- Campos Dinámicos: Honorarios y Consultas Médicas -->
                    <div id="contenedor_honorarios_medicos" style="display: none; background: #f8fafc; border: 1.5px solid rgba(25, 183, 165, 0.45); border-radius: 12px; padding: 14px 14px 10px 14px; margin-bottom: 16px;">
                        <div class="d-flex align-items-center justify-content-between mb-2">
                            <span class="small fw-bold text-uppercase" style="color: var(--md-blue-deep, #0A2A66); font-size: 0.78rem; letter-spacing: 0.3px;">
                                <i class="bi bi-person-badge-fill me-1" style="color: var(--md-teal-clinical, #19B7A5);"></i> Vinculación Médica y Recibos <span class="text-danger">*</span>
                            </span>
                            <span class="badge bg-light text-muted border" style="font-size: 0.7rem;">Honorarios / Consultas</span>
                        </div>
                        <div class="row">
                            <div class="col-md-6 mb-2">
                                <label for="especialidad_gasto" class="form-label small fw-bold text-muted mb-1 ps-1">Especialidad <span class="text-danger">*</span></label>
                                <select class="form-select form-select-sm fw-semibold" id="especialidad_gasto" onchange="onEspecialidadGastoChange()">
                                    <option value="">-- Selecciona Especialidad --</option>
                                </select>
                            </div>
                            <div class="col-md-6 mb-2">
                                <label for="medico_gasto" class="form-label small fw-bold text-muted mb-1 ps-1">Médico Tratante <span class="text-danger">*</span></label>
                                <select class="form-select form-select-sm fw-semibold" id="medico_gasto" onchange="onMedicoGastoChange()">
                                    <option value="">-- Selecciona Médico --</option>
                                </select>
                            </div>
                        </div>
                        <div class="row">
                            <div class="col-12 mb-2">
                                <div class="d-flex justify-content-between align-items-center mb-1">
                                    <label class="form-label small fw-bold text-muted mb-0 ps-1">Recibos de Ingresos Asociados <span class="text-danger">*</span></label>
                                    <span id="badge_recibos_count" class="badge bg-secondary rounded-pill" style="font-size: 0.68rem;">0 seleccionados</span>
                                </div>
                                <div class="dropdown w-100">
                                    <button class="btn btn-sm btn-outline-secondary w-100 text-start d-flex justify-content-between align-items-center bg-white shadow-none" type="button" id="btnDropdownRecibos" data-bs-toggle="dropdown" data-bs-auto-close="outside" aria-expanded="false" style="border: 1px solid #ced4da; padding: 6px 12px; font-size: 0.85rem;">
                                        <span id="txtBtnRecibos" class="text-truncate" style="max-width: 90%;">-- Selecciona recibos para liquidar --</span>
                                        <i class="bi bi-chevron-down text-muted"></i>
                                    </button>
                                    <div class="dropdown-menu p-2 shadow-lg w-100" id="menuRecibosCheckboxes" style="max-height: 240px; overflow-y: auto; font-size: 0.82rem;">
                                        <div class="text-muted text-center py-2 small" id="recibos_placeholder">Selecciona un médico tratante para cargar sus recibos.</div>
                                    </div>
                                </div>
                                <!-- Buscador manual por #Folio (casos hospitalarios / liquidaciones sin id_medico) -->
                                <div class="input-group input-group-sm mt-2">
                                    <span class="input-group-text bg-white text-muted" style="font-size: 0.74rem;"><i class="bi bi-search me-1"></i>¿No aparece el recibo?</span>
                                    <input type="text" class="form-control" id="iptBuscarFolioHon" placeholder="Escribe #Folio (ej. 30762)" style="font-size: 0.78rem;">
                                    <button class="btn btn-outline-primary fw-semibold" type="button" onclick="adjuntarReciboPorFolioHonorarios()" style="font-size: 0.75rem;">
                                        <i class="bi bi-plus-circle me-1"></i>Adjuntar Folio
                                    </button>
                                </div>
                            </div>
                        </div>
                        <!-- Panel de Costo / Honorario del Catálogo Universal (Tiempo Real) -->
                        <div id="panelHonorarioCatalogo" class="d-none rounded-3 p-2 mb-2" style="background: #ffffff; border: 1px solid #cbd5e1;">
                            <div class="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-1">
                                <span class="small fw-bold" style="color: #0A2A66; font-size: 0.75rem;"><i class="bi bi-sliders me-1 text-primary"></i>Costo / Honorario Unitario (Catálogo CONSULTAS)</span>
                                <span id="badgeCatalogoHonItem" class="badge bg-light text-dark border" style="font-size: 0.68rem;"></span>
                            </div>
                            <div class="d-flex flex-wrap align-items-center gap-2">
                                <div class="input-group input-group-sm" style="max-width: 210px;">
                                    <span class="input-group-text fw-bold">$</span>
                                    <input type="number" step="0.01" min="0" class="form-control fw-bold" id="iptHonorarioUnitarioModal" placeholder="0.00" oninput="onHonorarioUnitarioModalChange()">
                                </div>
                                <div class="form-check form-check-inline m-0">
                                    <input class="form-check-input" type="checkbox" id="chkActualizarCatalogoHonorario">
                                    <label class="form-check-label small text-muted" for="chkActualizarCatalogoHonorario" style="font-size: 0.72rem;">Guardar en Catálogo Universal</label>
                                </div>
                                <button type="button" class="btn btn-sm btn-outline-success rounded-pill px-2.5 py-0.5 fw-semibold d-none" id="btnGuardarCatalogoHonAhora" onclick="guardarHonorarioCatalogoTiempoReal()" style="font-size: 0.72rem;">
                                    <i class="bi bi-cloud-check me-1"></i>Actualizar Catálogo
                                </button>
                            </div>
                        </div>
                        <!-- Resumen Estilo Imagen 4 en Vivo (Honorarios) -->
                        <div id="resumenHonorariosModal" class="d-none rounded-3 p-2 mb-1" style="background: #ffffff; border: 1px solid #cbd5e1; font-size: 0.78rem;">
                            <div class="d-flex justify-content-between py-0.5">
                                <span class="text-muted">Total Recibos Cobrados:</span>
                                <strong class="text-success" id="lblHonTotalCobrado">$0.00</strong>
                            </div>
                            <div class="d-flex justify-content-between py-0.5">
                                <span class="text-muted">Comisión / Retención Clínica:</span>
                                <strong class="text-danger" id="lblHonRetencion">-$0.00</strong>
                            </div>
                            <div class="d-flex justify-content-between pt-1 mt-1 border-top" style="background: #ecfdf5; margin: 4px -8px -8px -8px; padding: 5px 8px; border-radius: 0 0 8px 8px;">
                                <span class="fw-bold" style="color: #065f46;">Neto Liquidado al Médico:</span>
                                <strong style="color: #065f46; font-size: 0.88rem;" id="lblHonNetoLiquidar">$0.00</strong>
                            </div>
                        </div>
                        <div id="wrapExcepcionHonorarios" class="form-check mt-2 d-none">
                            <input class="form-check-input" type="checkbox" id="chkExcepcionHonorarios">
                            <label class="form-check-label small text-muted" for="chkExcepcionHonorarios" style="font-size: 0.72rem;">Honorario especial sin folio en sistema (Solo Administrador)</label>
                        </div>
                    </div>

                    <!-- Campos Dinámicos: Reembolso de Control (Custodia / Depósitos en Garantía) -->
                    <div id="contenedor_reembolso_control" style="display: none; background: #fffbeb; border: 1.5px solid #f59e0b; border-radius: 12px; padding: 14px 14px 10px 14px; margin-bottom: 16px;">
                        <div class="d-flex align-items-center justify-content-between mb-2">
                            <span class="small fw-bold text-uppercase" style="color: #92400e; font-size: 0.78rem; letter-spacing: 0.3px;">
                                <i class="bi bi-shield-lock-fill me-1 text-warning"></i> Compensación de Depósito de Control <span class="text-danger">*</span>
                            </span>
                            <span class="badge bg-warning text-dark" id="badge_recibos_control_count" style="font-size: 0.68rem;">0 seleccionados</span>
                        </div>
                        <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 mb-2">
                            <div class="input-group input-group-sm flex-grow-1" style="min-width: 200px;">
                                <span class="input-group-text bg-white border-end-0"><i class="bi bi-search text-muted"></i></span>
                                <input type="text" class="form-control border-start-0" id="iptFiltroRecibosControl" placeholder="Filtrar por folio, paciente o habitación..." oninput="filtrarListaRecibosControl()" style="font-size: 0.78rem;">
                            </div>
                            <div class="form-check m-0">
                                <input class="form-check-input" type="checkbox" id="chkMostrarCompensadosControl" onchange="cargarRecibosDepositoControl()">
                                <label class="form-check-label small text-muted" for="chkMostrarCompensadosControl" style="font-size: 0.72rem;">Ver ya compensados</label>
                            </div>
                        </div>
                        <div class="dropdown w-100 mb-2">
                            <button class="btn btn-sm btn-outline-secondary w-100 text-start d-flex justify-content-between align-items-center bg-white shadow-none" type="button" id="btnDropdownRecibosControl" data-bs-toggle="dropdown" data-bs-auto-close="outside" aria-expanded="false" style="border: 1px solid #f59e0b; padding: 6px 12px; font-size: 0.85rem;">
                                <span id="txtBtnRecibosControl" class="text-truncate" style="max-width: 90%;">-- Selecciona recibo(s) de depósito pendiente --</span>
                                <i class="bi bi-chevron-down text-muted"></i>
                            </button>
                            <div class="dropdown-menu p-2 shadow-lg w-100" id="menuRecibosControlCheckboxes" style="max-height: 240px; overflow-y: auto; font-size: 0.82rem;">
                                <div class="text-muted text-center py-2 small">Cargando depósitos en custodia...</div>
                            </div>
                        </div>
                        <div id="alertaMetodoPagoControl" class="alert alert-warning py-1.5 px-2 mb-2 d-none" style="font-size: 0.72rem;">
                            <i class="bi bi-exclamation-triangle-fill me-1"></i><strong>Atención:</strong> El depósito original fue cobrado con <strong>Tarjeta / Transferencia</strong>. Confirme autorización antes de devolver en efectivo.
                        </div>
                        <!-- Resumen Estilo Imagen 4 en Vivo (Custodia) -->
                        <div id="resumenControlModal" class="d-none rounded-3 p-2 mb-1" style="background: #ffffff; border: 1px solid #fcd34d; font-size: 0.78rem;">
                            <div class="d-flex justify-content-between py-0.5">
                                <span class="text-muted">Total Depósito(s) en Custodia:</span>
                                <strong class="text-success" id="lblCtrlTotalDeposito">$0.00</strong>
                            </div>
                            <div class="d-flex justify-content-between py-0.5">
                                <span class="text-muted">Retención por Daño / Extravío:</span>
                                <strong class="text-danger" id="lblCtrlRetencion">-$0.00</strong>
                            </div>
                            <div class="d-flex justify-content-between pt-1 mt-1 border-top" style="background: #ecfdf5; margin: 4px -8px -8px -8px; padding: 5px 8px; border-radius: 0 0 8px 8px;">
                                <span class="fw-bold" style="color: #065f46;">Neto Devuelto al Paciente:</span>
                                <strong style="color: #065f46; font-size: 0.88rem;" id="lblCtrlNetoDevolver">$0.00</strong>
                            </div>
                        </div>
                        <div id="wrapExcepcionControl" class="form-check mt-2 d-none">
                            <input class="form-check-input" type="checkbox" id="chkExcepcionControl">
                            <label class="form-check-label small text-muted" for="chkExcepcionControl" style="font-size: 0.72rem;">Reembolso histórico sin folio en sistema (Solo Administrador)</label>
                        </div>
                    </div>

                    <input type="hidden" id="recibos_asociados_gasto" name="recibos_asociados" value="">
                    <div class="row">
                        <div class="col-md-6">
                            <div class="mb-3">
                                <label for="proveedor_gasto" class="form-label" id="lbl_proveedor_gasto">Proveedor</label>
                                <input type="text" class="form-control" id="proveedor_gasto" placeholder="Ingresa el proveedor" required>
                            </div>
                        </div>
                        <div class="col-md-6">
                            <div class="mb-3">
                                <label for="concepto_gasto" class="form-label">Concepto / Descripción</label>
                                <input type="text" class="form-control" id="concepto_gasto" placeholder="Describe el gasto" required>
                            </div>
                        </div>
                    </div>
                    <div class="row">
                        <div class="col-md-6">
                            <div class="mb-3">
                                <label for="monto_gasto" class="form-label">Monto Total ($)</label>
                                <input type="number" step="0.01" min="0" class="form-control" id="monto_gasto" placeholder="0.00" required oninput="onMontoGastoManualInput()">
                            </div>
                        </div>
                        <div class="col-md-6">
                            <div class="mb-3">
                                <label for="factura_gasto" class="form-label">Adjuntar Factura (Opcional)</label>
                                <input type="file" class="form-control" id="factura_gasto" accept=".pdf,.png,.jpg,.jpeg">
                            </div>
                        </div>
                    </div>
                    <button type="submit" class="btn w-100 rounded-pill fw-bold text-white shadow-sm mt-3 py-2 btn-mobile-standard" style="background: var(--md-blue-deep, #0A2A66);">Guardar Gasto</button>
                </form>
            </div>
        </div>
    </div>
</div>

PAGE_HTML

    my $rol_sesion_cc = $session_data->{role} // '';
    print <<"PAGE_HTML";
<!-- TAB: CORTE DE CAJA -->
<div id="tab_corte_caja" class="sdm-tab-pane d-none" data-role="$rol_sesion_cc">
PAGE_HTML

    print <<'PAGE_HTML';
    <!-- Dock Premium de Filtros de Corte de Caja (Una Sola Fila con Mismo Diseño de tab=ingresos) -->
    <div class="card card-mobile-flush border-0 shadow-sm mb-3" style="border-radius: 14px; background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
        <div class="card-body p-2 p-md-2.5">
            <div class="d-flex flex-wrap align-items-center justify-content-between gap-2">
                
                <!-- Grupo de Filtros Integrados -->
                <div class="d-flex flex-wrap align-items-center gap-2">
                    
                    <!-- Rango de Fechas (Executive Range Bar) -->
                    <!-- Rango de Fechas (Executive Range Bar) -->
                    <div class="financial-date-range-bar d-flex align-items-center bg-white p-1 rounded-pill border shadow-xs" style="border-color: rgba(25, 183, 165, 0.4) !important;">
                        <div class="d-flex align-items-center min-w-0">
                            <span class="text-muted small ps-2 pe-1 fw-bold" style="font-size: 0.72rem;">Desde:</span>
                            <input type="date" id="cc_fecha_inicio" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:115px;" title="Fecha Desde" onchange="cargarCorteCaja()">
                            <span class="text-muted small px-1 flex-shrink-0"><i class="bi bi-arrow-right"></i></span>
                            <span class="text-muted small px-1 fw-bold" style="font-size: 0.72rem;">Hasta:</span>
                            <input type="date" id="cc_fecha_fin" class="form-control form-control-sm border-0 bg-transparent px-1 px-sm-2 text-center financial-date-input" style="font-size:0.75rem; min-width:0; width:115px;" title="Fecha Hasta" onchange="cargarCorteCaja()">
                        </div>
                    </div>

                    <!-- Selector Multi-select de Método de Pago (Cápsula Ejecutiva) -->
                    <div class="dropdown" id="dropdownMetodosPagoWrapper">
                        <button class="btn btn-sm bg-white rounded-pill border shadow-xs d-flex align-items-center gap-2 px-3 dropdown-toggle" type="button" id="btnDropdownMetodosPago" data-bs-toggle="dropdown" data-bs-auto-close="outside" aria-expanded="false" style="border-color: rgba(25, 183, 165, 0.4) !important; min-height: 36px; color: var(--md-blue-deep, #0A2A66); font-size: 0.76rem; font-weight: 600;">
                            <span class="text-muted fw-bold" style="font-size: 0.72rem;">Método de Pago:</span>
                            <span id="labelMetodosSeleccionados" class="badge rounded-pill" style="background: rgba(25, 183, 165, 0.15); color: #00796b; font-size: 0.72rem;">Todos</span>
                        </button>
                        <div class="dropdown-menu p-2 shadow-lg border-0 rounded-3" aria-labelledby="btnDropdownMetodosPago" style="min-width: 260px; font-size: 0.8rem; z-index: 1050;">
                            <div class="d-flex justify-content-between align-items-center pb-2 mb-2 border-bottom">
                                <span class="fw-bold small text-muted">Filtrar por Método</span>
                                <div class="d-flex gap-1">
                                    <button type="button" class="btn btn-link btn-sm p-0 text-decoration-none fw-semibold" style="font-size: 0.7rem; color: #19B7A5;" onclick="marcarTodosMetodosPago(true)">Todos</button>
                                    <span class="text-muted small">|</span>
                                    <button type="button" class="btn btn-link btn-sm p-0 text-decoration-none fw-semibold text-danger" style="font-size: 0.7rem;" onclick="marcarTodosMetodosPago(false)">Ninguno</button>
                                </div>
                            </div>
                            <div id="listaMetodosPagoCheckboxes" style="max-height: 220px; overflow-y: auto;">
                                <!-- Checkboxes generados dinámicamente -->
                            </div>
                        </div>
                    </div>

                </div>

                <!-- Botones de Acción (Filtrar + Imprimir Resumen con Jerarquía Clara) -->
                <div class="d-flex align-items-center gap-2">
                    <button class="btn btn-sm rounded-pill px-3 text-white fw-bold flex-shrink-0 d-inline-flex align-items-center justify-content-center shadow-xs" style="background: var(--md-blue-deep, #0A2A66); min-height: 36px; font-size: 0.78rem;" onclick="cargarCorteCaja()" title="Actualizar / Filtrar">
                        <i class="bi bi-funnel me-1"></i>Filtrar
                    </button>
                    <button class="btn btn-sm rounded-pill px-3.5 text-white fw-bold flex-shrink-0 d-inline-flex align-items-center justify-content-center shadow-xs" style="background: var(--md-teal-clinical, #19B7A5); min-height: 36px; font-size: 0.78rem; border: none;" onclick="imprimirResumenEjecutivo()" title="Generar e Imprimir Resumen Ejecutivo">
                        <i class="bi bi-printer-fill me-1.5"></i>Imprimir Resumen
                    </button>
                </div>

            </div>
        </div>
    </div>

PAGE_HTML

    my $grid_kpi_cc = $has_pacientes_estado ? 'row-cols-1 row-cols-sm-2 row-cols-lg-3' : 'row-cols-1 row-cols-sm-2';

    print <<"PAGE_HTML";
    <!-- KPIs Ejecutivos (Mismo diseño y clases de la vista inicial) -->
    <div class="row $grid_kpi_cc g-2 g-md-3 mb-2 mb-md-3">
        <!-- 1. Ingresos en Caja -->
        <div class="col">
            <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
                <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                    <span class="small fw-bold text-muted text-uppercase tracking-wider" style="font-size: 0.72rem;">Ingresos en Caja</span>
                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(16, 185, 129, 0.1);">
                        <i class="bi bi-arrow-down-circle text-success fs-5"></i>
                    </div>
                </div>
                <h2 class="fw-bold m-0 text-success plus-jakarta" id="cc_ingresos" style="font-size: 1.5rem;">\$0.00</h2>
                <div class="d-flex justify-content-between align-items-center mt-2 mt-md-3 pt-2 border-top border-light">
                    <span class="badge bg-success bg-opacity-10 text-success rounded-pill px-2 py-1 small fw-semibold" style="font-size: 0.65rem;">Cobrado en Caja</span>
                    <span class="small text-muted" style="font-size: 0.72rem;" id="cc_sub_ingresos">Filtrado</span>
                </div>
            </div>
        </div>

        <!-- 2. Egresos Operativos -->
        <div class="col">
            <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                    <span class="small fw-bold text-muted text-uppercase tracking-wider" style="font-size: 0.72rem;">Egresos Operativos</span>
                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(239, 68, 68, 0.1);">
                        <i class="bi bi-graph-down-arrow text-danger fs-5"></i>
                    </div>
                </div>
                <h2 class="fw-bold m-0 text-danger plus-jakarta" id="cc_egresos" style="font-size: 1.5rem;">\$0.00</h2>
                <div class="d-flex justify-content-between align-items-center mt-2 mt-md-3 pt-2 border-top border-light">
                    <span class="badge bg-danger bg-opacity-10 text-danger rounded-pill px-2 py-1 small fw-semibold" style="font-size: 0.65rem;">Pagado / Salidas</span>
                    <span class="small text-muted" style="font-size: 0.72rem;">Periodo actual</span>
                </div>
            </div>
        </div>
PAGE_HTML

    if ($has_pacientes_estado) {
        print <<'PAGE_HTML';
        <!-- 3. Ingresos Municipio -->
        <div class="col">
            <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.35) !important;">
                <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                    <span class="small fw-bold text-muted text-uppercase tracking-wider" style="font-size: 0.72rem;">Ingresos Municipio</span>
                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(14, 165, 233, 0.1);">
                        <i class="bi bi-building text-info fs-5"></i>
                    </div>
                </div>
                <h2 class="fw-bold m-0 text-info plus-jakarta" id="cc_cxc" style="font-size: 1.5rem;">$0.00</h2>
                <div class="d-flex justify-content-between align-items-center mt-2 mt-md-3 pt-2 border-top border-light">
                    <span class="badge bg-info bg-opacity-10 text-info rounded-pill px-2 py-1 small fw-semibold" style="font-size: 0.65rem;">Convenio Estatal</span>
                    <span class="small text-muted" style="font-size: 0.72rem;">Órdenes Públicas</span>
                </div>
            </div>
        </div>
PAGE_HTML
    }

    print <<'PAGE_HTML';
        <!-- 4. Custodia Controles (Condicional si hay movimientos en el periodo) -->
        <div class="col d-none" id="colKpiCustodiaCC">
            <div class="card card-mobile-flush h-100 p-2.5 p-md-3 border-0 shadow-sm rounded-4" style="background: #fffbeb; border: 1.5px solid #f59e0b !important;">
                <div class="d-flex justify-content-between align-items-center mb-1 mb-md-2">
                    <span class="small fw-bold text-uppercase tracking-wider" style="color: #92400e; font-size: 0.72rem;">Custodia Controles</span>
                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 34px; height: 34px; background: rgba(245, 158, 11, 0.16);">
                        <i class="bi bi-shield-lock text-warning fs-5"></i>
                    </div>
                </div>
                <div class="d-flex align-items-baseline justify-content-between gap-2">
                    <div>
                        <span class="text-muted d-block" style="font-size: 0.65rem;">Depósitos (+)</span>
                        <h4 class="fw-bold m-0 text-success plus-jakarta" id="cc_dep_control" style="font-size: 1.15rem;">$0.00</h4>
                    </div>
                    <div class="text-end">
                        <span class="text-muted d-block" style="font-size: 0.65rem;">Reembolsos (-)</span>
                        <h4 class="fw-bold m-0 text-danger plus-jakarta" id="cc_reemb_control" style="font-size: 1.15rem;">$0.00</h4>
                    </div>
                </div>
                <div class="d-flex justify-content-between align-items-center mt-2 pt-2 border-top border-warning border-opacity-25">
                    <span class="badge bg-warning bg-opacity-25 text-dark rounded-pill px-2 py-1 small fw-semibold" style="font-size: 0.64rem;">Aislado / Garantía</span>
                    <span class="small fw-semibold" style="font-size: 0.7rem; color: #92400e;" id="cc_neto_control">Neto: $0.00</span>
                </div>
            </div>
        </div>
    </div>

    <div class="row">
        <!-- Tablas de Desglose -->
        <div class="col-12 mb-4">
            <div class="card card-medentia-aura h-100 p-3 card-mobile-flush container-mobile-flush border-0">
                <ul class="nav nav-tabs sdm-tabs mb-3" role="tablist">
                    <li class="nav-item" role="presentation">
                        <button class="nav-link active fw-bold" data-bs-toggle="tab" data-bs-target="#cc_tab_ingresos" type="button"><i class="bi bi-graph-up me-1 text-success"></i>Ingresos</button>
                    </li>
PAGE_HTML

    if ($has_pacientes_estado) {
        print <<'PAGE_HTML';
                    <li class="nav-item" role="presentation">
                        <button class="nav-link fw-bold" data-bs-toggle="tab" data-bs-target="#cc_tab_cxc" type="button"><i class="bi bi-building me-1 text-info"></i>Ingresos Municipio</button>
                    </li>
PAGE_HTML
    }

    print <<'PAGE_HTML';
                    <li class="nav-item" role="presentation">
                        <button class="nav-link fw-bold" data-bs-toggle="tab" data-bs-target="#cc_tab_egresos" type="button"><i class="bi bi-graph-down text-danger me-1"></i>Egresos</button>
                    </li>
                    <li class="nav-item d-none" role="presentation" id="liTabCustodiaCC">
                        <button class="nav-link fw-bold" data-bs-toggle="tab" data-bs-target="#cc_tab_custodia" type="button" style="color: #92400e;"><i class="bi bi-shield-lock me-1 text-warning"></i>Custodia Controles</button>
                    </li>
                </ul>
                <div class="tab-content">
                    <div class="tab-pane fade show active" id="cc_tab_ingresos" role="tabpanel">
                        <div class="table-responsive">
                            <table id="dtCorteIngresos" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                    <tr>
                                        <th style="width: 7%;">Folio</th>
                                        <th style="width: 10%;">Fecha</th>
                                        <th style="width: 18%;">Paciente</th>
                                        <th style="width: 17%;">Médico / Concepto</th>
                                        <th style="width: 10%;" class="text-end">Efectivo</th>
                                        <th style="width: 10%;" class="text-end">Tarjetas</th>
                                        <th style="width: 10%;" class="text-end">Otras Formas</th>
                                        <th style="width: 10%;" class="text-end">Monto</th>
                                        <th style="width: 8%;" class="text-center">Acciones</th>
                                    </tr>
                                </thead>
                                <tbody style="font-size: 10px !important;"></tbody>
                            </table>
                        </div>
                    </div>
PAGE_HTML

    if ($has_pacientes_estado) {
        print <<'PAGE_HTML';
                    <div class="tab-pane fade" id="cc_tab_cxc" role="tabpanel">
                        <div class="table-responsive">
                            <table id="dtCorteCxC" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                    <tr>
                                        <th style="width: 8%;">Folio OS</th>
                                        <th style="width: 12%;">Fecha</th>
                                        <th style="width: 27%;">Paciente / Trabajador</th>
                                        <th style="width: 15%;">Dependencia</th>
                                        <th style="width: 20%;">Médico / Concepto</th>
                                        <th style="width: 18%;" class="text-end">Monto</th>
                                    </tr>
                                </thead>
                                <tbody style="font-size: 10px !important;"></tbody>
                            </table>
                        </div>
                    </div>
PAGE_HTML
    }

    print <<'PAGE_HTML';
                    <div class="tab-pane fade" id="cc_tab_egresos" role="tabpanel">
                        <div class="table-responsive">
                            <table id="dtCorteEgresos" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                    <tr>
                                        <th style="width: 8%;">Folio</th>
                                        <th style="width: 11%;">Fecha</th>
                                        <th style="width: 14%;">Categoría</th>
                                        <th style="width: 15%;">Origen</th>
                                        <th style="width: 16%;">Proveedor</th>
                                        <th style="width: 24%;">Concepto</th>
                                        <th style="width: 12%;" class="text-end">Monto</th>
                                    </tr>
                                </thead>
                                <tbody style="font-size: 10px !important;"></tbody>
                            </table>
                        </div>
                    </div>
                    <div class="tab-pane fade" id="cc_tab_custodia" role="tabpanel">
                        <div class="row g-3">
                            <div class="col-12">
                                <h6 class="fw-bold mb-2" style="color: #92400e;"><i class="bi bi-arrow-down-circle text-success me-1"></i>Depósitos de Control Recibidos (Ingreso Temporal)</h6>
                                <div class="table-responsive">
                                    <table id="dtCorteDepositosControl" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                        <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                            <tr>
                                                <th style="width: 9%;">Folio</th>
                                                <th style="width: 13%;">Fecha</th>
                                                <th style="width: 24%;">Paciente</th>
                                                <th style="width: 22%;">Control / Habitación</th>
                                                <th style="width: 10%;">Forma Pago</th>
                                                <th style="width: 12%;">Estatus</th>
                                                <th style="width: 10%;" class="text-end">Monto</th>
                                            </tr>
                                        </thead>
                                        <tbody style="font-size: 10px !important;"></tbody>
                                    </table>
                                </div>
                            </div>
                            <div class="col-12">
                                <h6 class="fw-bold mb-2" style="color: #92400e;"><i class="bi bi-arrow-up-circle text-danger me-1"></i>Reembolsos de Control Entregados (Compensación)</h6>
                                <div class="table-responsive">
                                    <table id="dtCorteReembolsosControl" class="table table-hover table-sm align-middle w-100" style="font-size: 10px !important;">
                                        <thead class="table-light text-muted" style="font-size: 10.5px !important;">
                                            <tr>
                                                <th style="width: 9%;">Folio Egr.</th>
                                                <th style="width: 12%;">Fecha</th>
                                                <th style="width: 22%;">Paciente</th>
                                                <th style="width: 14%;">Origen</th>
                                                <th style="width: 13%;">Recibo(s)</th>
                                                <th style="width: 20%;">Concepto</th>
                                                <th style="width: 10%;" class="text-end">Monto</th>
                                            </tr>
                                        </thead>
                                        <tbody style="font-size: 10px !important;"></tbody>
                                    </table>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <div class="row">
        <!-- Gráfica -->
        <div class="col-12 mb-4">
            <div class="card card-medentia-aura p-3 card-mobile-flush container-mobile-flush border-0">
                <h6 class="fw-bold mb-3 text-muted">Distribución de Corte de Caja</h6>
                <div style="position: relative; height: 350px; width: 100%;">
                    <canvas id="chartCorteCaja"></canvas>
                </div>
            </div>
        </div>
    </div>
</div>

<script>
    window.renderIngresos = function() {
        console.log("[Ingresos] Inicializando vista de ingresos");
        const tzoffset = (new Date()).getTimezoneOffset() * 60000;
        let hoy = (new Date(Date.now() - tzoffset)).toISOString().split('T')[0];
        const elInicio = document.getElementById('ing_fecha_inicio');
        const elFin = document.getElementById('ing_fecha_fin');
        if (elInicio) elInicio.value = hoy;
        if (elFin) elFin.value = hoy;
        
        cargarIngresos();
    };

    window.cancelarRecibo = function(id_recibo, tipo) {
        if (!id_recibo) return;
        
        if (typeof Swal === 'undefined') {
            alert("SweetAlert2 no está disponible.");
            return;
        }

        Swal.fire({
            title: 'Cancelar Recibo',
            html: '<p class="text-muted small">Está a punto de cancelar el recibo <strong>' + id_recibo + '</strong> (' + tipo + ').</p>',
            input: 'textarea',
            inputPlaceholder: 'Ingrese el motivo detallado de la cancelación aquí...',
            inputAttributes: {
                'aria-label': 'Motivo de la cancelación',
                'rows': 3
            },
            showCancelButton: true,
            confirmButtonColor: '#ef4444',
            cancelButtonColor: '#6c757d',
            confirmButtonText: '<i class="bi bi-trash-fill me-1"></i> Confirmar Cancelación',
            cancelButtonText: 'Cancelar',
            customClass: {
                confirmButton: 'btn btn-danger btn-mobile-standard rounded-pill px-4',
                cancelButton: 'btn btn-secondary btn-mobile-standard rounded-pill px-4'
            },
            inputValidator: (value) => {
                if (!value || !value.trim()) {
                    return '¡Debe ingresar un motivo obligatorio para cancelar el recibo!';
                }
            }
        }).then((result) => {
            if (result.isConfirmed) {
                const motivo = result.value.trim();
                $.ajax({
                    url: '../api/cancelar_recibo_api.pl',
                    type: 'POST',
                    dataType: 'json',
                    data: { id_recibo: id_recibo, tipo: tipo, motivo: motivo },
                    success: function(res) {
                        if (res.ok) {
                            Swal.fire({
                                icon: 'success',
                                title: 'Recibo Cancelado',
                                text: res.msg || 'El recibo fue cancelado correctamente.',
                                timer: 2000,
                                showConfirmButton: false
                            });
                            cargarIngresos();
                            if (typeof cargarCorteCaja === 'function') cargarCorteCaja();
                        } else {
                            Swal.fire('Error', res.msg || 'No se pudo cancelar el recibo.', 'error');
                        }
                    },
                    error: function() {
                        Swal.fire('Error', 'Error al comunicarse con el servidor para cancelar el recibo.', 'error');
                    }
                });
            }
        });
    };

    let cargandoIngresos = false;
    window.cacheIngresosPrivados = [];
    window.cacheIngresosMunicipio = [];

    const colsIngresosPrivados = [
        { 
            data: 'folio',
            render: function(d) {
                return `<span class="badge bg-light text-dark border font-monospace px-2 py-1" style="font-size: 9.5px;">${d || ''}</span>`;
            }
        },
        { 
            data: 'fecha',
            render: function(d) {
                if (!d) return '';
                let parts = d.split(' ');
                let f = parts[0] || '';
                let h = parts[1] || '';
                return `<div class="text-nowrap fw-semibold" style="font-size: 10px;">${f}</div><div class="text-muted text-nowrap" style="font-size: 9.5px;">${h}</div>`;
            }
        },
        { 
            data: 'origen',
            render: function(d) {
                if (d === 'Consulta Médica') {
                    return `<span class="badge rounded-pill px-2 py-1" style="background:#f3e8ff; color:#7e22ce; border: 1px solid #e9d5ff; font-size: 9px;"><i class="bi bi-journal-medical me-1"></i>Consulta</span>`;
                } else {
                    return `<span class="badge rounded-pill px-2 py-1" style="background:#e0f2fe; color:#0369a1; border: 1px solid #bae6fd; font-size: 9px;"><i class="bi bi-shop me-1"></i>Caja Rápida</span>`;
                }
            }
        },
        { 
            data: 'paciente',
            render: function(data, type, row) {
                let isCancel = (row.estatus === 'Cancelado');
                let pacHtml = `<div class="fw-bold ${isCancel ? 'text-decoration-line-through text-muted' : 'text-dark'}" style="font-size: 10.5px;">${data || ''}</div>`;
                if (isCancel) {
                    pacHtml += `<div class="d-flex align-items-center gap-1 mt-1">
                        <span class="badge bg-danger text-uppercase px-2 py-0" style="font-size: 8.5px;"><i class="bi bi-x-circle me-1"></i>CANCELADO</span>
                        <span class="text-danger fw-semibold" style="font-size: 9.5px;">Motivo: ${row.motivo || 'Sin motivo registrado'}</span>
                    </div>`;
                }
                return pacHtml;
            }
        },
        { 
            data: 'medico',
            render: function(d, type, row) {
                let med = (d || '').trim();
                let conc = (row.concepto || '').trim();
                let hasMed = (med && med !== 'N/D' && med !== 'NO ESPECIFICADO');
                if (hasMed) {
                    return `<div class="fw-semibold text-dark text-truncate" style="max-width: 150px; font-size: 10px;" title="${escapeHtml(med)}">${escapeHtml(med)}</div>` + 
                           (conc ? `<div class="text-muted text-truncate" style="max-width: 150px; font-size: 8.5px;" title="${escapeHtml(conc)}">${escapeHtml(conc)}</div>` : '');
                } else {
                    let displayConc = conc || 'Ingreso General';
                    return `<span class="badge bg-light text-dark border px-2 py-1 text-wrap text-start text-truncate d-block" style="max-width: 150px; font-size: 9.5px;" title="${escapeHtml(displayConc)}"><i class="bi bi-tag me-1 text-secondary"></i>${escapeHtml(displayConc)}</span>`;
                }
            }
        },
        { 
            data: 'forma_pago',
            render: function(data, type, row) {
                if (row.estatus === 'Cancelado') {
                    return `<span class="badge bg-danger text-uppercase px-2 py-0" style="font-size: 8.5px;"><i class="bi bi-x-circle me-1"></i>CANCELADO</span>`;
                }
                return `<span class="badge bg-light text-dark border px-2 py-1" style="font-size: 9.5px;">${data || 'Efectivo'}</span>`;
            }
        },
        { 
            data: 'monto', 
            className: 'text-end',
            render: function(data, type, row) {
                let val = parseFloat(data) || 0;
                let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                if (row.estatus === 'Cancelado') {
                    return `<span class="text-decoration-line-through text-danger fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
                }
                return `<span class="text-success fw-bold text-nowrap" style="font-size: 11.5px;">${fmt}</span>`;
            }
        },
        {
            data: null,
            className: 'text-center',
            orderable: false,
            render: function(data, type, row) {
                let f = row.folio_raw || row.folio || '';
                let isCancel = (row.estatus === 'Cancelado');
                let btnDelete = isCancel ?
                    `<button class="btn btn-sm btn-link text-secondary p-1 disabled" title="Ya está cancelado"><i class="bi bi-x-circle text-muted"></i></button>` :
                    `<button class="btn btn-sm btn-link text-danger p-1 shadow-none" onclick="cancelarRecibo('${f}', 'privados')" title="Cancelar Recibo"><i class="bi bi-trash-fill"></i></button>`;
                return `<div class="d-flex justify-content-center align-items-center gap-2">
                    <button class="btn btn-sm btn-link p-1 shadow-none" onclick="window.open('../api/ver_recibo.pl?tipo=privados&id_os=${f}', '_blank')" title="Ver / Imprimir Recibo Privado"><i class="fas fa-receipt" style="color: #0A2A66; font-size: 1.15rem;"></i></button>
                    ${btnDelete}
                </div>`;
            }
        }
    ];

    function getColsMunicipio(includeAcciones) {
        const cols = [
            { 
                data: 'folio',
                render: function(d) {
                    return `<span class="badge bg-light text-dark border font-monospace px-2 py-1" style="font-size: 9.5px;">${d || ''}</span>`;
                }
            },
            { 
                data: 'fecha',
                render: function(d) {
                    if (!d) return '';
                    let parts = d.split(' ');
                    let f = parts[0] || '';
                    let h = parts[1] || '';
                    return `<div class="text-nowrap fw-semibold" style="font-size: 10px;">${f}</div><div class="text-muted text-nowrap" style="font-size: 9.5px;">${h}</div>`;
                }
            },
            { 
                data: 'paciente',
                render: function(data, type, row) {
                    let isCancel = (row.estatus === 'Cancelado');
                    let rawPac = (data || '').replace(/^Paciente:\s*/i, '').trim();
                    if (!rawPac || /^Metodo:/i.test(rawPac) || /^Paciente Desconocido$/i.test(rawPac)) {
                        rawPac = row.trabajador_nombre || (row.num_empleado ? ('Empleado ' + row.num_empleado) : 'Empleado Estatal');
                    }
                    let empNum = row.num_empleado || '';
                    let empNom = row.trabajador_nombre || '';
                    let txtTrabajador = empNom ? (empNum ? `${empNum} - ${empNom}` : empNom) : (empNum ? empNum : '');

                    let html = `<div class="fw-bold ${isCancel ? 'text-decoration-line-through text-muted' : 'text-dark'}" style="font-size: 10.5px;"><i class="bi bi-person-fill me-1 text-primary"></i>${escapeHtml(rawPac)}</div>`;
                    
                    if (txtTrabajador) {
                        html += `<div class="text-muted ${isCancel ? 'text-decoration-line-through' : ''}" style="font-size: 9.5px;"><i class="bi bi-person-badge me-1 text-secondary"></i>Trabajador: ${escapeHtml(txtTrabajador)}</div>`;
                    } else if (empNum) {
                        html += `<div class="text-muted ${isCancel ? 'text-decoration-line-through' : ''}" style="font-size: 9.5px;"><i class="bi bi-person-badge me-1 text-secondary"></i>Trabajador: ${escapeHtml(empNum)}</div>`;
                    }

                    if (isCancel) {
                        html += `<div class="d-flex align-items-center gap-1 mt-1">
                            <span class="badge bg-danger text-uppercase px-2 py-0" style="font-size: 8.5px;"><i class="bi bi-x-circle me-1"></i>CANCELADO</span>
                            <span class="text-danger fw-semibold" style="font-size: 9.5px;">Motivo: ${escapeHtml(row.motivo || 'Sin motivo registrado')}</span>
                        </div>`;
                    }
                    return html;
                }
            },
            { 
                data: 'dependencia',
                render: function(data, type, row) {
                    let dep = data || 'Municipio';
                    let isCancel = (row.estatus === 'Cancelado');
                    return `<div class="d-inline-block text-truncate border rounded px-2 py-0 bg-light text-dark ${isCancel ? 'text-decoration-line-through opacity-75' : ''}" style="max-width: 150px; font-size: 9.5px;" title="${escapeHtml(dep)}"><i class="bi bi-building me-1 text-info"></i>${escapeHtml(dep)}</div>`;
                }
            },
            { 
                data: 'medico',
                render: function(d, type, row) {
                    let med = (d || '').trim();
                    let conc = (row.concepto || '').trim();
                    let isNd = (!med || med === 'N/D' || med === 'Sin Asignar' || med === 'NO ESPECIFICADO');
                    if (isNd) {
                        if (conc) {
                            return `<div class="d-flex align-items-center gap-1" title="${escapeHtml(conc)}">
                                <span class="badge bg-light text-info border px-2 py-1 text-truncate" style="max-width: 160px; font-size: 10px; font-weight: 600;">
                                    <i class="bi bi-tag-fill me-1 text-info"></i>${escapeHtml(conc)}
                                </span>
                            </div>`;
                        } else {
                            return `<span class="badge bg-light text-muted border px-2 py-0" style="font-size: 9.5px;">Atención Municipio</span>`;
                        }
                    } else {
                        let html = `<div class="fw-bold text-dark text-truncate" style="max-width: 160px; font-size: 10.5px;" title="${escapeHtml(med)}">
                            <i class="bi bi-person-badge text-teal-clinical me-1"></i>${escapeHtml(med)}
                        </div>`;
                        if (conc) {
                            html += `<div class="text-muted text-truncate" style="max-width: 160px; font-size: 9.5px;" title="${escapeHtml(conc)}">${escapeHtml(conc)}</div>`;
                        }
                        return html;
                    }
                }
            },
            { 
                data: 'monto', 
                className: 'text-end',
                render: function(data, type, row) {
                    let val = parseFloat(data) || 0;
                    let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                    if (row.estatus === 'Cancelado') {
                        return `<span class="text-decoration-line-through text-danger fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
                    }
                    return `<span class="text-info fw-bold text-nowrap" style="font-size: 11.5px;">${fmt}</span>`;
                }
            }
        ];

        if (includeAcciones) {
            cols.push({
                data: null,
                className: 'text-center',
                orderable: false,
                render: function(data, type, row) {
                    let f = row.folio_raw || row.folio || '';
                    let isCancel = (row.estatus === 'Cancelado');
                    let btnDelete = isCancel ?
                        `<button class="btn btn-sm btn-link text-secondary p-1 disabled" title="Ya está cancelado"><i class="bi bi-x-circle text-muted"></i></button>` :
                        `<button class="btn btn-sm btn-link text-danger p-1 shadow-none" onclick="cancelarRecibo('${f}', 'publicos')" title="Cancelar Recibo"><i class="bi bi-trash-fill"></i></button>`;
                    return `<div class="d-flex justify-content-center align-items-center gap-2">
                        <button class="btn btn-sm btn-link p-1 shadow-none" onclick="window.open('../api/ver_recibo.pl?tipo=publicos&id_os=${f}', '_blank')" title="Ver / Imprimir Recibo Municipio"><i class="fas fa-receipt" style="color: #0A2A66; font-size: 1.15rem;"></i></button>
                        ${btnDelete}
                    </div>`;
                }
            });
        }

        return cols;
    }

    const colsIngresosMunicipio = getColsMunicipio(true);

    window.poblarSelectorMedicosIngresos = function() {
        const sel = document.getElementById('filtro_medico_ingresos');
        if (!sel) return;

        const valPrevio = sel.value || '';
        const medicosSet = new Set();
        
        (window.cacheIngresosPrivados || []).forEach(r => {
            let m = (r.medico || '').trim();
            if (m && m !== 'N/D' && m !== 'NO ESPECIFICADO') medicosSet.add(m);
        });
        (window.cacheIngresosMunicipio || []).forEach(r => {
            let m = (r.medico || '').trim();
            if (m && m !== 'N/D' && m !== 'NO ESPECIFICADO') medicosSet.add(m);
        });

        const medicosOrdenados = Array.from(medicosSet).sort();
        
        let html = '<option value="">Todos</option>';
        medicosOrdenados.forEach(m => {
            html += `<option value="${escapeHtml(m)}">${escapeHtml(m)}</option>`;
        });
        sel.innerHTML = html;
        
        if (valPrevio && medicosSet.has(valPrevio)) {
            sel.value = valPrevio;
        } else {
            sel.value = '';
        }
    };

    window.poblarSelectorMetodosPagoIngresos = function(ingresos) {
        let container = document.getElementById('listaMetodosPagoIngresosCheckboxes');
        if (!container) return;

        let metodosUnicos = new Set([
            'Efectivo',
            'Tarjeta',
            'Transferencia',
            'Convenio / Aseguradora',
            'Cortesía'
        ]);

        (ingresos || []).forEach(i => {
            let mp = (i.forma_pago || '').trim();
            if (mp) metodosUnicos.add(mp);
        });

        let checksPrevios = $('.chk-metodo-pago-ing:checked');
        let seleccionadosPrevios = null;
        if (checksPrevios.length > 0) {
            seleccionadosPrevios = new Set();
            checksPrevios.each(function() { seleccionadosPrevios.add($(this).val()); });
        }

        let arrMetodos = Array.from(metodosUnicos).filter(m => m !== '').sort();
        let html = '';
        arrMetodos.forEach((m, idx) => {
            let isChecked = seleccionadosPrevios ? seleccionadosPrevios.has(m) : true;
            html += `
            <div class="form-check px-1 py-1 mb-1 rounded d-flex align-items-center" style="cursor: pointer;">
                <input class="form-check-input ms-1 me-2 chk-metodo-pago-ing" type="checkbox" value="${escapeHtml(m)}" id="chk_mp_ing_${idx}" ${isChecked ? 'checked' : ''} onchange="aplicarFiltroMedicoIngresos()" style="cursor: pointer;">
                <label class="form-check-label user-select-none text-dark fw-semibold mb-0" for="chk_mp_ing_${idx}" style="cursor: pointer; font-size: 11.5px;">
                    ${escapeHtml(m)}
                </label>
            </div>`;
        });

        container.innerHTML = html;
    };

    window.marcarTodosMetodosPagoIngresos = function(marcar) {
        $('.chk-metodo-pago-ing').prop('checked', !!marcar);
        aplicarFiltroMedicoIngresos();
    };

    window.aplicarFiltroMedicoIngresos = function() {
        const sel = document.getElementById('filtro_medico_ingresos');
        const medFiltro = sel ? sel.value.trim().toUpperCase() : '';

        let checks = $('.chk-metodo-pago-ing:checked');
        let totalChecks = $('.chk-metodo-pago-ing').length;
        let metodosSeleccionados = [];
        checks.each(function() { metodosSeleccionados.push($(this).val()); });

        let lbl = document.getElementById('labelMetodosSeleccionadosIngresos');
        if (lbl) {
            if (metodosSeleccionados.length === 0 && totalChecks > 0) {
                lbl.textContent = 'Ninguno';
            } else if (metodosSeleccionados.length === totalChecks || totalChecks === 0) {
                lbl.textContent = 'Todos';
            } else if (metodosSeleccionados.length === 1) {
                lbl.textContent = metodosSeleccionados[0];
            } else {
                lbl.textContent = metodosSeleccionados.length + ' de ' + totalChecks;
            }
        }

        let priv = window.cacheIngresosPrivados || [];
        // REGLA: Los ingresos del Municipio SOLO se filtran por rango de fechas (con ellos no aplica método de pago)
        let muni = (window.cacheIngresosMunicipio || []).slice();

        // 1. Filtrar por Médico si aplica
        if (medFiltro && medFiltro !== '' && medFiltro !== 'TODOS') {
            priv = priv.filter(r => (r.medico || '').trim().toUpperCase() === medFiltro);
        }

        // 2. Filtrar por Métodos de Pago seleccionados (Aplica exclusivamente a Ingresos Privados)
        if (totalChecks > 0) {
            if (metodosSeleccionados.length === 0) {
                priv = [];
            } else if (metodosSeleccionados.length < totalChecks) {
                priv = priv.filter(i => {
                    let mp = (i.forma_pago || 'Efectivo').trim();
                    let mpLower = mp.toLowerCase();
                    return metodosSeleccionados.some(sel => {
                        let sLower = sel.toLowerCase();
                        if (mpLower === sLower) return true;
                        if (sLower === 'tarjeta' && mpLower.includes('tarjeta')) return true;
                        if (sLower === 'transferencia' && (mpLower.includes('transferencia') || mpLower.includes('spei'))) return true;
                        if (sLower === 'efectivo' && mpLower.includes('efectivo')) return true;
                        if (sLower.includes('convenio') && (mpLower.includes('convenio') || mpLower.includes('aseguradora'))) return true;
                        return false;
                    });
                });
            }
        }

        renderTablaCorte('#dtIngresosPrivados', priv, colsIngresosPrivados);
        if (document.getElementById('dtIngresosMunicipio')) {
            renderTablaCorte('#dtIngresosMunicipio', muni, colsIngresosMunicipio);
        }

        let totPriv = priv.reduce((acc, curr) => acc + (curr.estatus === 'Cancelado' ? 0 : (parseFloat(curr.monto) || 0)), 0);
        let totMuni = muni.reduce((acc, curr) => acc + (curr.estatus === 'Cancelado' ? 0 : (parseFloat(curr.monto) || 0)), 0);

        let elTotPriv = document.getElementById('tfootTotalPrivados');
        let elTotMuni = document.getElementById('tfootTotalMunicipio');
        if (elTotPriv) elTotPriv.textContent = '$' + totPriv.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
        if (elTotMuni) elTotMuni.textContent = '$' + totMuni.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
    };

    window.cargarIngresos = function() {
        if (cargandoIngresos) return;
        cargandoIngresos = true;

        const elInicio = document.getElementById('ing_fecha_inicio');
        const elFin = document.getElementById('ing_fecha_fin');
        const tzoffset2 = (new Date()).getTimezoneOffset() * 60000;
        let hoy = (new Date(Date.now() - tzoffset2)).toISOString().split('T')[0];

        if (elInicio && !elInicio.value) elInicio.value = hoy;
        if (elFin && !elFin.value) elFin.value = hoy;

        let f_inicio = (elInicio && elInicio.value && elInicio.value.trim() !== '') ? elInicio.value.trim() : hoy;
        let f_fin = (elFin && elFin.value && elFin.value.trim() !== '') ? elFin.value.trim() : hoy;

        $.ajax({
            url: '../api/generar_corte_caja.pl',
            type: 'POST',
            dataType: 'json',
            data: { f_inicio: f_inicio, f_fin: f_fin },
            complete: function() {
                cargandoIngresos = false;
            },
            success: function(res) {
                if (res.error) {
                    console.warn('[cargarIngresos] Respuesta con advertencia:', res.msg);
                    return;
                }

                window.cacheIngresosPrivados = (res && Array.isArray(res.ingresos)) ? res.ingresos : [];
                window.cacheIngresosMunicipio = (res && Array.isArray(res.cxc)) ? res.cxc : [];
                window.cacheDepositosControlIngresos = (res && Array.isArray(res.depositos_control)) ? res.depositos_control : [];

                window.poblarSelectorMedicosIngresos();
                window.poblarSelectorMetodosPagoIngresos(res.ingresos);
                window.aplicarFiltroMedicoIngresos();

                // Renderizar tabla aislada de Ingresos Temporales - Depósitos de Control
                const cardCtrlIng = document.getElementById('cardIngresosTemporalesControl');
                if (cardCtrlIng) {
                    if (window.cacheDepositosControlIngresos.length > 0) {
                        cardCtrlIng.classList.remove('d-none');
                        renderTablaCorte('#dtDepositosControlIngresos', window.cacheDepositosControlIngresos, [
                            { data: 'folio', render: d => `<span class="badge bg-warning bg-opacity-25 text-dark border border-warning font-monospace px-2 py-1" style="font-size: 9.5px;">#${d || ''}</span>` },
                            { data: 'fecha', render: d => {
                                if (!d) return '';
                                let p = d.split(' ');
                                return `<div class="text-nowrap fw-semibold" style="font-size: 10px;">${p[0] || ''}</div><div class="text-muted text-nowrap" style="font-size: 9.5px;">${p[1] || ''}</div>`;
                            }},
                            { data: 'paciente', render: (d, t, row) => `<div class="fw-bold ${row.estatus === 'Cancelado' ? 'text-decoration-line-through text-muted' : 'text-dark'}" style="font-size: 10.5px;">${escapeHtml(d || '')}</div>` },
                            { data: 'concepto', render: (d, t, row) => {
                                let hab = row.habitacion ? `<span class="badge bg-light text-dark border me-1" style="font-size: 8.5px;">${escapeHtml(row.habitacion)}</span>` : '';
                                return `${hab}<span class="text-muted" style="font-size: 9.5px;">${escapeHtml(d || '')}</span>`;
                            }},
                            { data: 'forma_pago', render: d => `<span class="badge bg-light text-dark border px-2 py-1" style="font-size: 9.5px;">${escapeHtml(d || 'Efectivo')}</span>` },
                            { data: 'estatus_custodia', render: (d, t, row) => {
                                if (d === 'COMPENSADO') {
                                    let egr = (row.gastos_vinculados && row.gastos_vinculados.length) ? row.gastos_vinculados.map(x => x.folio_egr).join(', ') : '';
                                    return `<span class="badge bg-success bg-opacity-10 text-success border border-success px-2 py-1" style="font-size: 8.5px;">COMPENSADO</span>${egr ? `<div class="text-muted" style="font-size: 8px;">${escapeHtml(egr)}</div>` : ''}`;
                                } else if (d === 'PARCIAL') {
                                    return `<span class="badge bg-info bg-opacity-10 text-info border border-info px-2 py-1" style="font-size: 8.5px;">PARCIAL</span><div class="text-muted" style="font-size: 8px;">Pend: $${(parseFloat(row.saldo_pendiente)||0).toFixed(2)}</div>`;
                                } else if (d === 'CANCELADO') {
                                    return `<span class="badge bg-danger px-2 py-1" style="font-size: 8.5px;">CANCELADO</span>`;
                                }
                                return `<span class="badge bg-warning text-dark px-2 py-1" style="font-size: 8.5px;">EN CUSTODIA</span>`;
                            }},
                            { data: 'monto', className: 'text-end', render: (d, t, row) => {
                                let v = parseFloat(d) || 0;
                                let fmt = '$' + v.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
                                return row.estatus === 'Cancelado' ? `<span class="text-decoration-line-through text-danger fw-bold">${fmt}</span>` : `<span class="fw-bold" style="color: #b45309; font-size: 11px;">${fmt}</span>`;
                            }},
                            { data: null, className: 'text-center', orderable: false, render: (d, t, row) => {
                                let f = row.folio_raw || row.folio || '';
                                return `<button class="btn btn-sm btn-link p-1 shadow-none" onclick="window.open('../api/ver_recibo.pl?tipo=privados&id_os=${f}', '_blank')" title="Ver / Imprimir Recibo"><i class="fas fa-receipt" style="color: #0A2A66; font-size: 1.1rem;"></i></button>`;
                            }}
                        ]);
                        let totDepCtrl = window.cacheDepositosControlIngresos.reduce((acc, r) => acc + (r.estatus === 'Cancelado' ? 0 : (parseFloat(r.monto) || 0)), 0);
                        const elTotDep = document.getElementById('tfootTotalDepositosControl');
                        if (elTotDep) elTotDep.textContent = '$' + totDepCtrl.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
                    } else {
                        cardCtrlIng.classList.add('d-none');
                    }
                }
            },
            error: function() {
                if (typeof Swal !== 'undefined') Swal.fire('Error', 'Fallo al comunicarse con la API de Corte de Caja', 'error');
            }
        });
    };

    window.renderIngresos = function() {
        console.log("[Ingresos] Inicializando vista");
        const tzoffset = (new Date()).getTimezoneOffset() * 60000;
        let hoy = (new Date(Date.now() - tzoffset)).toISOString().split('T')[0];
        if (document.getElementById('ing_fecha_inicio') && !document.getElementById('ing_fecha_inicio').value) {
            document.getElementById('ing_fecha_inicio').value = hoy;
        }
        if (document.getElementById('ing_fecha_fin') && !document.getElementById('ing_fecha_fin').value) {
            document.getElementById('ing_fecha_fin').value = hoy;
        }
        cargarIngresos();
    };

    window.renderCorteCaja = function() {
        console.log("[Corte Caja] Inicializando vista");
        const tzoffset3 = (new Date()).getTimezoneOffset() * 60000;
        let hoy = (new Date(Date.now() - tzoffset3)).toISOString().split('T')[0];
        if(!document.getElementById('cc_fecha_inicio').value) document.getElementById('cc_fecha_inicio').value = hoy;
        if(!document.getElementById('cc_fecha_fin').value) document.getElementById('cc_fecha_fin').value = hoy;
        
        poblarSelectorMetodosPago([]);
        cargarCorteCaja();
    };

    function escapeHtml(str) {
        if (!str) return '';
        return String(str).replace(/[&<>"']/g, function(m) {
            return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m];
        });
    }

    let ccTotalIngresos = 0;
    let ccTotalCxC = 0;
    let ccTotalEgresos = 0;
    let ccTotalEgresosFisicos = 0;
    let ccTotalEgresosAdmin = 0;
    let ccTotalDepositosControl = 0;
    let ccTotalDepositosEfvo = 0;
    let ccTotalReembolsosControl = 0;
    let ccTotalReembolsosFisicos = 0;
    let chartCorte = null;
    let ultimoResCorte = null;

    const colsCorteIngresos = [
        { 
            data: 'folio',
            render: function(d) {
                return `<span class="badge bg-light text-dark border font-monospace px-2 py-1" style="font-size: 9.5px;">${d || ''}</span>`;
            }
        },
        { 
            data: 'fecha',
            render: function(d) {
                if (!d) return '';
                let parts = d.split(' ');
                let f = parts[0] || '';
                let h = parts[1] || '';
                return `<div class="text-nowrap fw-semibold" style="font-size: 10px;">${f}</div><div class="text-muted text-nowrap" style="font-size: 9.5px;">${h}</div>`;
            }
        },
        { 
            data: 'paciente',
            render: function(data, type, row) {
                let isCancel = (row.estatus === 'Cancelado');
                let pacHtml = `<div class="fw-bold ${isCancel ? 'text-decoration-line-through text-muted' : 'text-dark'}" style="font-size: 10.5px;">${data || ''}</div>`;
                if (isCancel) {
                    pacHtml += `<div class="d-flex align-items-center gap-1 mt-1"><span class="badge bg-danger text-uppercase px-2 py-0" style="font-size: 8.5px;"><i class="bi bi-x-circle me-1"></i>CANCELADO</span></div>`;
                }
                return pacHtml;
            }
        },
        { 
            data: 'medico',
            render: function(data, type, row) {
                let med = (data || '').trim();
                let con = (row.concepto || '').trim();
                let isNd = (!med || med === 'N/D' || med === 'Sin Asignar');
                
                if (isNd) {
                    if (con) {
                        return `<div class="d-flex align-items-center gap-1" title="${escapeHtml(con)}">
                            <span class="badge bg-light text-primary border px-2 py-1 text-truncate" style="max-width: 170px; font-size: 10px; font-weight: 600;">
                                <i class="bi bi-tag-fill me-1 text-secondary"></i>${escapeHtml(con)}
                            </span>
                        </div>`;
                    } else {
                        return `<span class="badge bg-light text-muted border px-2 py-0" style="font-size: 9.5px;">Concepto General</span>`;
                    }
                } else {
                    let html = `<div class="fw-bold text-dark text-truncate" style="max-width: 170px; font-size: 10.5px;" title="${escapeHtml(med)}">
                        <i class="bi bi-person-badge text-teal-clinical me-1"></i>${escapeHtml(med)}
                    </div>`;
                    if (con) {
                        html += `<div class="text-muted text-truncate" style="max-width: 170px; font-size: 9.5px;" title="${escapeHtml(con)}">${escapeHtml(con)}</div>`;
                    }
                    return html;
                }
            }
        },
        { 
            data: 'monto', 
            className: 'text-end',
            render: function(data, type, row) {
                let fp = (row.forma_pago || '').toLowerCase().trim();
                let isEfvo = fp.includes('efectivo');
                if (!isEfvo) return `<span class="text-muted opacity-50">—</span>`;
                let val = parseFloat(data) || 0;
                let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                if (row.estatus === 'Cancelado') {
                    return `<span class="text-decoration-line-through text-danger fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
                }
                return `<span class="text-success fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
            }
        },
        { 
            data: 'monto', 
            className: 'text-end',
            render: function(data, type, row) {
                let fp = (row.forma_pago || '').toLowerCase().trim();
                let isTarj = fp.includes('tarjeta');
                if (!isTarj) return `<span class="text-muted opacity-50">—</span>`;
                let val = parseFloat(data) || 0;
                let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                if (row.estatus === 'Cancelado') {
                    return `<span class="text-decoration-line-through text-danger fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
                }
                return `<span class="text-primary fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
            }
        },
        { 
            data: 'monto', 
            className: 'text-end',
            render: function(data, type, row) {
                let fp = (row.forma_pago || '').toLowerCase().trim();
                let isEfvo = fp.includes('efectivo');
                let isTarj = fp.includes('tarjeta');
                if (isEfvo || isTarj) return `<span class="text-muted opacity-50">—</span>`;
                let val = parseFloat(data) || 0;
                let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                let label = row.forma_pago || 'Otro';
                if (row.estatus === 'Cancelado') {
                    return `<span class="text-decoration-line-through text-danger fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span><div class="text-muted" style="font-size: 8.5px;">${escapeHtml(label)}</div>`;
                }
                return `<span class="text-info fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span><div class="text-muted" style="font-size: 8.5px;">${escapeHtml(label)}</div>`;
            }
        },
        { 
            data: 'monto', 
            className: 'text-end',
            render: function(data, type, row) {
                let val = parseFloat(data) || 0;
                let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                if (row.estatus === 'Cancelado') {
                    return `<span class="text-decoration-line-through text-danger fw-bold text-nowrap" style="font-size: 11px;">${fmt}</span>`;
                }
                return `<span class="text-dark fw-bold text-nowrap" style="font-size: 11.5px;">${fmt}</span>`;
            }
        },
        {
            data: null,
            className: 'text-center',
            orderable: false,
            render: function(data, type, row) {
                let f = row.folio_raw || row.folio || '';
                let isCancel = (row.estatus === 'Cancelado');
                let btnDelete = isCancel ?
                    `<button class="btn btn-sm btn-link text-secondary p-1 disabled" title="Ya está cancelado"><i class="bi bi-x-circle text-muted"></i></button>` :
                    `<button class="btn btn-sm btn-link text-danger p-1 shadow-none" onclick="cancelarRecibo('${f}', 'privados')" title="Cancelar Recibo"><i class="bi bi-trash-fill"></i></button>`;
                return `<div class="d-flex justify-content-center align-items-center gap-2">
                    <button class="btn btn-sm btn-link p-1 shadow-none" onclick="window.open('../api/ver_recibo.pl?tipo=privados&id_os=${f}', '_blank')" title="Ver / Imprimir Recibo"><i class="fas fa-receipt" style="color: #0A2A66; font-size: 1.15rem;"></i></button>
                    ${btnDelete}
                </div>`;
            }
        }
    ];

    const colsCorteCxC = getColsMunicipio(false);

    window.poblarSelectorMetodosPago = function(ingresos) {
        let container = document.getElementById('listaMetodosPagoCheckboxes') || document.getElementById('dropdownMetodosPagoList');
        if (!container) {
            console.warn('[poblarSelectorMetodosPago] No se encontró el contenedor de checkboxes');
            return;
        }

        // Métodos canónicos estándar de OSPulso
        let metodosUnicos = new Set([
            'Efectivo',
            'Tarjeta',
            'Transferencia',
            'Convenio / Aseguradora',
            'Cortesía'
        ]);

        // Agregar cualquier método adicional presente en los datos recibidos
        (ingresos || []).forEach(i => {
            let mp = (i.forma_pago || '').trim();
            if (mp) metodosUnicos.add(mp);
        });

        // PRESERVAR selección previa del usuario si ya existía
        let checksPrevios = $('.chk-metodo-pago:checked');
        let seleccionadosPrevios = null;
        if (checksPrevios.length > 0) {
            seleccionadosPrevios = new Set();
            checksPrevios.each(function() { seleccionadosPrevios.add($(this).val()); });
        }

        let arrMetodos = Array.from(metodosUnicos).filter(m => m !== '').sort();
        let html = '';
        arrMetodos.forEach((m, idx) => {
            let isChecked = seleccionadosPrevios ? seleccionadosPrevios.has(m) : true;
            html += `
            <div class="form-check px-1 py-1 mb-1 rounded d-flex align-items-center" style="cursor: pointer;">
                <input class="form-check-input ms-1 me-2 chk-metodo-pago" type="checkbox" value="${escapeHtml(m)}" id="chk_mp_${idx}" ${isChecked ? 'checked' : ''} onchange="aplicarFiltroMetodosPago()" style="cursor: pointer;">
                <label class="form-check-label user-select-none text-dark fw-semibold mb-0" for="chk_mp_${idx}" style="cursor: pointer; font-size: 11.5px;">
                    ${escapeHtml(m)}
                </label>
            </div>`;
        });

        container.innerHTML = html;
        aplicarFiltroMetodosPago();
    };

    window.marcarTodosMetodosPago = function(marcar) {
        $('.chk-metodo-pago').prop('checked', !!marcar);
        aplicarFiltroMetodosPago();
    };

    window.aplicarFiltroMetodosPago = function() {
        if (!ultimoResCorte) return;

        let checks = $('.chk-metodo-pago:checked');
        let totalChecks = $('.chk-metodo-pago').length;
        let seleccionados = [];
        checks.each(function() { seleccionados.push($(this).val()); });

        let lbl = document.getElementById('labelMetodosSeleccionados') || document.getElementById('lblMetodosSeleccionados');
        if (lbl) {
            if (seleccionados.length === 0) {
                lbl.textContent = 'Ninguno';
            } else if (seleccionados.length === totalChecks) {
                lbl.textContent = 'Todos';
            } else if (seleccionados.length === 1) {
                lbl.textContent = seleccionados[0];
            } else {
                lbl.textContent = seleccionados.length + ' de ' + totalChecks;
            }
        }

        let ingresosFiltrados = [];
        if (seleccionados.length === 0) {
            ingresosFiltrados = [];
        } else if (seleccionados.length === totalChecks) {
            ingresosFiltrados = (ultimoResCorte.ingresos || []).slice();
        } else {
            ingresosFiltrados = (ultimoResCorte.ingresos || []).filter(i => {
                let mp = (i.forma_pago || 'Efectivo').trim();
                let mpLower = mp.toLowerCase();
                return seleccionados.some(sel => {
                    let sLower = sel.toLowerCase();
                    if (mpLower === sLower) return true;
                    if (sLower === 'tarjeta' && mpLower.includes('tarjeta')) return true;
                    if (sLower === 'transferencia' && (mpLower.includes('transferencia') || mpLower.includes('spei'))) return true;
                    if (sLower === 'efectivo' && mpLower.includes('efectivo')) return true;
                    return false;
                });
            });
        }
        window.ingresosCorteFiltradosActivos = ingresosFiltrados;

        let totalIngresosFiltrados = 0;
        ingresosFiltrados.forEach(i => {
            if (i.estatus !== 'Cancelado') {
                totalIngresosFiltrados += parseFloat(i.monto) || 0;
            }
        });

        ccTotalIngresos = totalIngresosFiltrados;
        let elCcIng = document.getElementById('cc_ingresos');
        if (elCcIng) elCcIng.textContent = '$' + ccTotalIngresos.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

        renderTablaCorte('#dtCorteIngresos', ingresosFiltrados, colsCorteIngresos);
        calcularFaltante();
    };

    window.cargarCorteCaja = function() {
        const elCcInicio = document.getElementById('cc_fecha_inicio');
        const elCcFin = document.getElementById('cc_fecha_fin');
        const tzoffset = (new Date()).getTimezoneOffset() * 60000;
        let hoyCc = (new Date(Date.now() - tzoffset)).toISOString().split('T')[0];

        if (elCcInicio && !elCcInicio.value) elCcInicio.value = hoyCc;
        if (elCcFin && !elCcFin.value) elCcFin.value = hoyCc;

        let f_inicio = (elCcInicio && elCcInicio.value && elCcInicio.value.trim() !== '') ? elCcInicio.value.trim() : hoyCc;
        let f_fin = (elCcFin && elCcFin.value && elCcFin.value.trim() !== '') ? elCcFin.value.trim() : hoyCc;

        $.ajax({
            url: '../api/generar_corte_caja.pl',
            type: 'POST',
            dataType: 'json',
            data: { f_inicio: f_inicio, f_fin: f_fin },
            success: function(res) {
                if(res.error) {
                    console.warn('[cargarCorteCaja] Respuesta con advertencia:', res.msg);
                    return;
                }
                
                ultimoResCorte = res;

                ccTotalIngresos = parseFloat(res.total_ingresos) || 0;
                ccTotalCxC = parseFloat(res.total_cxc) || 0;
                ccTotalEgresos = parseFloat(res.total_egresos) || 0;
                ccTotalEgresosFisicos = parseFloat(res.total_egresos_caja_fisica) || 0;
                ccTotalEgresosAdmin = parseFloat(res.total_egresos_administracion) || 0;
                ccTotalDepositosControl = parseFloat(res.total_depositos_control) || 0;
                ccTotalDepositosEfvo = parseFloat(res.total_depositos_efectivo) || 0;
                ccTotalReembolsosControl = parseFloat(res.total_reembolsos_control) || 0;
                ccTotalReembolsosFisicos = parseFloat(res.total_reembolsos_caja_fisica) || 0;
                
                const fmtM = n => '$' + (parseFloat(n) || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
                let elCcCxc = document.getElementById('cc_cxc');
                if (elCcCxc) elCcCxc.textContent = fmtM(ccTotalCxC);
                let elCcEgr = document.getElementById('cc_egresos');
                if (elCcEgr) elCcEgr.textContent = fmtM(ccTotalEgresos);

                // KPI y Pestaña condicional de Custodia Controles
                const depList = Array.isArray(res.depositos_control) ? res.depositos_control : [];
                const reembList = Array.isArray(res.reembolsos_control) ? res.reembolsos_control : [];
                const hayCustodiaCC = (depList.length > 0 || reembList.length > 0);
                const colCust = document.getElementById('colKpiCustodiaCC');
                const liCust  = document.getElementById('liTabCustodiaCC');
                if (colCust) colCust.classList.toggle('d-none', !hayCustodiaCC);
                if (liCust)  liCust.classList.toggle('d-none', !hayCustodiaCC);
                if (hayCustodiaCC) {
                    const elDepC = document.getElementById('cc_dep_control');
                    const elReeC = document.getElementById('cc_reemb_control');
                    const elNetC = document.getElementById('cc_neto_control');
                    if (elDepC) elDepC.textContent = fmtM(ccTotalDepositosControl);
                    if (elReeC) elReeC.textContent = fmtM(ccTotalReembolsosControl);
                    if (elNetC) elNetC.textContent = 'Neto: ' + fmtM(ccTotalDepositosControl - ccTotalReembolsosControl);
                }
                
                // Poblar filtro interactivo de Métodos de Pago
                poblarSelectorMetodosPago(res.ingresos);
                
                // Renderizar tabla de Ingresos Privados con los datos iniciales
                renderTablaCorte('#dtCorteIngresos', res.ingresos, colsCorteIngresos);
                
                // Actualizar KPI de Ingresos
                let elCcIng = document.getElementById('cc_ingresos');
                if (elCcIng) elCcIng.textContent = fmtM(ccTotalIngresos);
                
                // Renderizar tabla de Egresos Operativos (incluyendo badge de Origen Caja Física vs Administración)
                renderTablaCorte('#dtCorteEgresos', res.egresos, [
                    { 
                        data: 'folio',
                        render: function(d) {
                            return `<span class="badge bg-light text-dark border font-monospace px-2 py-1" style="font-size: 9.5px;">${d || ''}</span>`;
                        }
                    },
                    { 
                        data: 'fecha',
                        render: function(d) {
                            if (!d) return '';
                            let parts = d.split(' ');
                            let f = parts[0] || '';
                            let h = parts[1] || '';
                            return `<div class="text-nowrap fw-semibold" style="font-size: 10px;">${f}</div><div class="text-muted text-nowrap" style="font-size: 9.5px;">${h}</div>`;
                        }
                    },
                    { 
                        data: 'categoria',
                        render: function(d) {
                            return `<span class="badge bg-light text-dark border px-2 py-1" style="font-size: 9.5px;">${escapeHtml(d || 'General')}</span>`;
                        }
                    },
                    {
                        data: 'origen_nombre',
                        render: function(d, type, row) {
                            let isFis = (row.es_caja_fisica === 1 || row.es_caja_fisica === true);
                            let cls = isFis ? 'bg-light text-dark border' : 'bg-info bg-opacity-10 text-info border border-info';
                            let sub = isFis ? '' : '<div class="text-muted" style="font-size: 8px;">No descuenta cajón</div>';
                            return `<span class="badge ${cls} px-2 py-1" style="font-size: 9px;">${escapeHtml(d || 'Caja')}</span>${sub}`;
                        }
                    },
                    { 
                        data: 'responsable',
                        render: function(d) {
                            return `<span class="text-dark fw-semibold" style="font-size: 10px;">${escapeHtml(d || 'N/D')}</span>`;
                        }
                    },
                    { 
                        data: 'concepto',
                        render: function(d) {
                            return `<span class="text-muted text-truncate d-block" style="max-width: 200px; font-size: 10px;" title="${escapeHtml(d || '')}">${escapeHtml(d || '')}</span>`;
                        }
                    },
                    { 
                        data: 'monto', 
                        className: 'text-end',
                        render: function(data, type, row) {
                            let val = parseFloat(data) || 0;
                            let fmt = '$' + val.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2});
                            return `<span class="text-danger fw-bold text-nowrap" style="font-size: 11.5px;">${fmt}</span>`;
                        }
                    }
                ]);

                if (hayCustodiaCC) {
                    renderTablaCorte('#dtCorteDepositosControl', depList, [
                        { data: 'folio', render: d => `<span class="badge bg-warning bg-opacity-25 text-dark border border-warning font-monospace px-2 py-1" style="font-size: 9.5px;">#${d || ''}</span>` },
                        { data: 'fecha', render: d => `<span class="text-nowrap fw-semibold" style="font-size: 10px;">${escapeHtml(d || '')}</span>` },
                        { data: 'paciente', render: d => `<span class="fw-bold text-dark" style="font-size: 10px;">${escapeHtml(d || '')}</span>` },
                        { data: 'concepto', render: (d, t, r) => `${r.habitacion ? `<span class="badge bg-light text-dark border me-1">${escapeHtml(r.habitacion)}</span>` : ''}<span class="text-muted" style="font-size: 9.5px;">${escapeHtml(d || '')}</span>` },
                        { data: 'forma_pago', render: d => `<span class="badge bg-light text-dark border px-2 py-1" style="font-size: 9px;">${escapeHtml(d || 'Efectivo')}</span>` },
                        { data: 'estatus_custodia', render: d => {
                            if (d === 'COMPENSADO') return '<span class="badge bg-success bg-opacity-10 text-success border border-success" style="font-size: 8.5px;">COMPENSADO</span>';
                            if (d === 'PARCIAL') return '<span class="badge bg-info bg-opacity-10 text-info border border-info" style="font-size: 8.5px;">PARCIAL</span>';
                            if (d === 'CANCELADO') return '<span class="badge bg-danger" style="font-size: 8.5px;">CANCELADO</span>';
                            return '<span class="badge bg-warning text-dark" style="font-size: 8.5px;">EN CUSTODIA</span>';
                        }},
                        { data: 'monto', className: 'text-end', render: d => `<span class="fw-bold text-success text-nowrap">${fmtM(d)}</span>` }
                    ]);
                    renderTablaCorte('#dtCorteReembolsosControl', reembList, [
                        { data: 'folio_egr', render: d => `<span class="badge bg-light text-dark border font-monospace px-2 py-1" style="font-size: 9.5px;">${escapeHtml(d || '')}</span>` },
                        { data: 'fecha', render: d => `<span class="text-nowrap fw-semibold" style="font-size: 10px;">${escapeHtml(d || '')}</span>` },
                        { data: 'responsable', render: d => `<span class="fw-bold text-dark" style="font-size: 10px;">${escapeHtml(d || '')}</span>` },
                        { data: 'origen_nombre', render: d => `<span class="badge bg-light text-dark border px-2 py-1" style="font-size: 9px;">${escapeHtml(d || 'Caja')}</span>` },
                        { data: 'recibos_asociados', render: d => d ? `<span class="badge bg-warning bg-opacity-25 text-dark border border-warning font-monospace" style="font-size: 9px;">#${escapeHtml(d)}</span>` : '<span class="text-muted">—</span>' },
                        { data: 'concepto', render: d => `<span class="text-muted text-truncate d-block" style="max-width: 190px; font-size: 9.5px;" title="${escapeHtml(d || '')}">${escapeHtml(d || '')}</span>` },
                        { data: 'monto', className: 'text-end', render: d => `<span class="fw-bold text-danger text-nowrap">${fmtM(d)}</span>` }
                    ]);
                }

                if(res.cxc) {
                    renderTablaCorte('#dtCorteCxC', res.cxc, colsCorteCxC);
                }

                calcularFaltante();
            },
            error: function() {
                if (typeof Swal !== 'undefined') {
                    Swal.fire('Error', 'Fallo de comunicación con la API de Corte de Caja', 'error');
                }
            }
        });
    };

    window.renderTablaCorte = function(selector, data, columns) {
        if (!$(selector).length) return;

        if (!$.fn.DataTable) {
            console.error("[DataTables] Librería DataTables no disponible al renderizar " + selector);
            return;
        }

        // Si la tabla ya fue inicializada como DataTable, actualizar datos sin destruir el DOM
        if ($.fn.DataTable.isDataTable(selector)) {
            try {
                let dt = $(selector).DataTable();
                dt.clear();
                if (data && data.length > 0) {
                    dt.rows.add(data);
                }
                dt.draw();
                return;
            } catch (err) {
                console.warn("[DataTables] Error al refrescar filas, reinicializando...", err);
                try { $(selector).DataTable().destroy(); } catch(e) {}
            }
        }

        // Si no está inicializada, validar concordancia de columnas con el thead
        let thCount = $(selector).find('thead th').length;
        if (columns && thCount > 0 && columns.length !== thCount) {
            console.error(`[DataTables Error] Desfase de columnas en ${selector}: thead=${thCount}, config=${columns.length}`);
            return;
        }

        let hasAcciones = $(selector).find('thead th:last-child').text().toLowerCase().includes('acci');
        let exportCols = hasAcciones ? ':not(:last-child)' : ':visible';

        let userRole = $('#tab_corte_caja').data('role') || (ultimoResCorte ? ultimoResCorte.role : '') || '';
        let esAdmin = /Administrador/i.test(userRole);

        let dtOptions = {
            data: data || [],
            columns: columns,
            language: { url: '//cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
            dom: '<"d-flex flex-wrap align-items-center justify-content-between mb-3"<"export-toolbar"B><"search-box"f>>rt<"d-flex justify-content-between align-items-center mt-3"ip>',
            buttons: [
                { extend: 'copyHtml5', text: '<i class="bi bi-files me-1"></i> <span class="d-none d-md-inline">COPIAR</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: exportCols } },
                { extend: 'excelHtml5', text: '<i class="bi bi-file-earmark-spreadsheet me-1"></i> <span class="d-none d-md-inline">EXCEL</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: exportCols } },
                { extend: 'pdfHtml5', text: '<i class="bi bi-file-earmark-pdf me-1"></i> <span class="d-none d-md-inline">PDF</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: exportCols } },
                { extend: 'print', text: '<i class="bi bi-printer me-1"></i> <span class="d-none d-md-inline">IMPRIMIR</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: exportCols } }
            ],
            responsive: false,
            createdRow: function(row, data, dataIndex) {
                $(row).find('td').each(function(i) {
                    let header = $(selector).find('thead th').eq(i).text();
                    $(this).attr('data-label', header);
                });
            }
        };

        // Agrupación por Recepcionista para Administrador Organización en #dtCorteIngresos
        if (selector === '#dtCorteIngresos' && esAdmin) {
            dtOptions.order = [[1, 'asc']];
            dtOptions.rowGroup = {
                dataSrc: function(row) {
                    return row.recepcionista || 'Recepción General';
                },
                startRender: function(rows, group) {
                    let minTime = '';
                    let maxTime = '';
                    let subTotEfvo = 0;
                    let subTotTarj = 0;
                    let subTotOtras = 0;
                    let subTotGral = 0;

                    rows.data().each(function(item) {
                        let hora = item.hora || '';
                        if (!hora && item.fecha) {
                            let parts = item.fecha.split(' ');
                            if (parts[1]) hora = parts[1];
                        }
                        if (hora) {
                            if (!minTime || hora < minTime) minTime = hora;
                            if (!maxTime || hora > maxTime) maxTime = hora;
                        }
                        if (item.estatus !== 'Cancelado') {
                            let m = parseFloat(item.monto) || 0;
                            let fp = (item.forma_pago || '').toLowerCase();
                            if (fp.includes('efectivo')) {
                                subTotEfvo += m;
                            } else if (fp.includes('tarjeta')) {
                                subTotTarj += m;
                            } else {
                                subTotOtras += m;
                            }
                            subTotGral += m;
                        }
                    });

                    let shiftBadge = '';
                    if (minTime && maxTime && minTime !== maxTime) {
                        shiftBadge = `<span class="badge rounded-pill bg-white text-dark border px-2.5 py-1 ms-2 shadow-xs" style="font-size: 0.72rem;"><i class="bi bi-clock-history me-1 text-primary"></i>Jornada: <strong>${minTime}</strong> a <strong>${maxTime}</strong></span>`;
                    } else if (minTime) {
                        shiftBadge = `<span class="badge rounded-pill bg-white text-dark border px-2.5 py-1 ms-2 shadow-xs" style="font-size: 0.72rem;"><i class="bi bi-clock-history me-1 text-primary"></i>Hora: <strong>${minTime}</strong></span>`;
                    }

                    let fmtSub = n => '$' + n.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

                    let htmlHeader = `
                        <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 py-1">
                            <div class="d-flex align-items-center flex-wrap gap-1">
                                <span class="badge rounded-pill px-2.5 py-1 text-white fw-bold shadow-xs" style="background: var(--md-blue-deep, #0A2A66); font-size: 0.75rem;">
                                    <i class="bi bi-person-badge me-1"></i>${escapeHtml(group)}
                                </span>
                                ${shiftBadge}
                                <span class="badge rounded-pill bg-secondary bg-opacity-10 text-secondary border px-2 py-0.5" style="font-size: 0.7rem;">
                                    ${rows.count()} ${rows.count() === 1 ? 'recibo' : 'recibos'}
                                </span>
                            </div>
                            <div class="d-flex align-items-center gap-2 small text-nowrap" style="font-size: 0.75rem;">
                                <span class="text-muted">Efvo: <strong class="text-success">${fmtSub(subTotEfvo)}</strong></span>
                                <span class="text-muted">|</span>
                                <span class="text-muted">Tarj: <strong class="text-primary">${fmtSub(subTotTarj)}</strong></span>
                                <span class="text-muted">|</span>
                                <span class="text-muted">Otras: <strong class="text-info">${fmtSub(subTotOtras)}</strong></span>
                                <span class="text-muted">|</span>
                                <span class="text-dark fw-bold">Subtotal: <strong style="color: var(--md-blue-deep, #0A2A66);">${fmtSub(subTotGral)}</strong></span>
                            </div>
                        </div>`;

                    return $('<tr class="group-header-row"/>').append($(`<td colspan="${columns.length}" class="bg-light p-2 ps-3 border-start border-4 border-info"></td>`).html(htmlHeader));
                }
            };
        }

        try {
            $(selector).DataTable(dtOptions);
        } catch (err) {
            console.error("[DataTables Init Error] en " + selector, err);
        }
    };

    window.calcularFaltante = function() {
        let elFisico = document.getElementById('cc_fisico');
        let fisico = elFisico ? (parseFloat(elFisico.value) || 0) : 0;
        // Arqueo Físico: solo egresos pagados desde Caja Física (NO resta Administracion/Banco) + custodia en efectivo
        let saldoEsperado = (ccTotalIngresos + ccTotalDepositosEfvo) - (ccTotalEgresosFisicos + ccTotalReembolsosFisicos);
        let diferencia = fisico - saldoEsperado;

        let elDif = document.getElementById('cc_diferencia');
        let iconDif = document.getElementById('cc_dif_icon');
        let labelDif = document.getElementById('cc_dif_label');
        let boxDif = document.getElementById('kpi_diferencia_box');

        if (elDif) elDif.textContent = '$' + Math.abs(diferencia).toFixed(2);
        
        if (diferencia > 0) {
            if (elDif) elDif.className = 'kpi-valor text-success';
            if (iconDif) {
                iconDif.style.color = '#10b981';
                iconDif.innerHTML = '<i class="bi bi-arrow-up-right-circle-fill"></i>';
            }
            if (labelDif) {
                labelDif.textContent = 'Sobrante';
                labelDif.className = 'kpi-subtexto text-success fw-bold';
            }
            if (boxDif) {
                boxDif.style.borderColor = '#10b981';
                boxDif.style.backgroundColor = 'rgba(16, 185, 129, 0.05)';
            }
        } else if (diferencia < 0) {
            if (elDif) elDif.className = 'kpi-valor text-danger';
            if (iconDif) {
                iconDif.style.color = '#ef4444';
                iconDif.innerHTML = '<i class="bi bi-arrow-down-right-circle-fill"></i>';
            }
            if (labelDif) {
                labelDif.textContent = 'Faltante';
                labelDif.className = 'kpi-subtexto text-danger fw-bold';
            }
            if (boxDif) {
                boxDif.style.borderColor = '#ef4444';
                boxDif.style.backgroundColor = 'rgba(239, 68, 68, 0.05)';
            }
        } else {
            if (elDif) elDif.className = 'kpi-valor text-muted';
            if (iconDif) {
                iconDif.style.color = 'var(--md-teal-clinical, #00C4C4)';
                iconDif.innerHTML = '<i class="bi bi-check-circle-fill"></i>';
            }
            if (labelDif) {
                labelDif.textContent = 'Cuadrado';
                labelDif.className = 'kpi-subtexto text-muted fw-bold';
            }
            if (boxDif) {
                boxDif.style.borderColor = '#cbd5e1';
                boxDif.style.backgroundColor = '#f8fafc';
            }
        }

        actualizarGraficaCorte(ccTotalIngresos, ccTotalCxC, ccTotalEgresos, fisico);
    };

    window.imprimirResumenEjecutivo = function() {
        if(!ultimoResCorte) {
            Swal.fire('Atención', 'Primero debes generar el corte de caja para poder imprimir el resumen.', 'warning');
            return;
        }

        const fmtMoneda = function(val) {
            let num = parseFloat(val) || 0;
            return '$' + num.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
        };

        let fInicio = document.getElementById('cc_fecha_inicio').value;
        let fFin = document.getElementById('cc_fecha_fin').value;
        let periodoTexto = "Periodo: " + fInicio + " al Periodo: " + fFin;

        let checks = $('.chk-metodo-pago:checked');
        let totalChecks = $('.chk-metodo-pago').length;
        let metodosSeleccionados = [];
        checks.each(function() { metodosSeleccionados.push($(this).val()); });

        // 1. Determinar Ingresos Activos con los filtros aplicados
        let ingresosParaReporte = [];
        if (window.ingresosCorteFiltradosActivos) {
            ingresosParaReporte = window.ingresosCorteFiltradosActivos;
        } else if ($.fn.DataTable && $.fn.DataTable.isDataTable('#dtCorteIngresos')) {
            ingresosParaReporte = $('#dtCorteIngresos').DataTable().rows({ search: 'applied' }).data().toArray();
        } else {
            if (metodosSeleccionados.length === 0 && totalChecks > 0) {
                ingresosParaReporte = [];
            } else if (metodosSeleccionados.length === totalChecks || totalChecks === 0) {
                ingresosParaReporte = (ultimoResCorte.ingresos || []).slice();
            } else {
                ingresosParaReporte = (ultimoResCorte.ingresos || []).filter(i => {
                    let mp = (i.forma_pago || 'Efectivo').trim();
                    let mpLower = mp.toLowerCase();
                    return metodosSeleccionados.some(sel => {
                        let sLower = sel.toLowerCase();
                        if (mpLower === sLower) return true;
                        if (sLower === 'tarjeta' && mpLower.includes('tarjeta')) return true;
                        if (sLower === 'transferencia' && (mpLower.includes('transferencia') || mpLower.includes('spei'))) return true;
                        if (sLower === 'efectivo' && mpLower.includes('efectivo')) return true;
                        return false;
                    });
                });
            }
        }

        // 2. Determinar Egresos Activos con los filtros aplicados
        let egresosParaReporte = [];
        if ($.fn.DataTable && $.fn.DataTable.isDataTable('#dtCorteEgresos')) {
            egresosParaReporte = $('#dtCorteEgresos').DataTable().rows({ search: 'applied' }).data().toArray();
        } else {
            egresosParaReporte = ultimoResCorte.egresos || [];
        }

        // 3. Cálculos de Totales con Separador de Miles
        let totalIngresosImpresion = 0;
        let totalCanceladosImpresion = 0;
        (ingresosParaReporte || []).forEach(i => {
            let m = parseFloat(i.monto) || 0;
            if (i.estatus === 'Cancelado') {
                totalCanceladosImpresion += m;
            } else {
                totalIngresosImpresion += m;
            }
        });

        let totalEgresosImpresion = 0;
        let totalEgresosCajaFisicaImp = 0;
        let totalEgresosAdminImp = 0;
        (egresosParaReporte || []).forEach(e => {
            let m = parseFloat(e.monto) || 0;
            totalEgresosImpresion += m;
            if (e.es_caja_fisica === 1 || e.es_caja_fisica === true) {
                totalEgresosCajaFisicaImp += m;
            } else {
                totalEgresosAdminImp += m;
            }
        });

        // 2.4 Custodia de Controles (Depósitos Temporales y Reembolsos)
        let depCtrlParaReporte = (ultimoResCorte && Array.isArray(ultimoResCorte.depositos_control)) ? ultimoResCorte.depositos_control : [];
        let reembCtrlParaReporte = (ultimoResCorte && Array.isArray(ultimoResCorte.reembolsos_control)) ? ultimoResCorte.reembolsos_control : [];
        let totalDepCtrlImp = 0;
        let totalDepCtrlEfvoImp = 0;
        (depCtrlParaReporte || []).forEach(d => {
            if (d.estatus !== 'Cancelado') {
                let m = parseFloat(d.monto) || 0;
                totalDepCtrlImp += m;
                if ((d.forma_pago || '').toLowerCase().includes('efectivo')) totalDepCtrlEfvoImp += m;
            }
        });
        let totalReembCtrlImp = 0;
        let totalReembCtrlFisicoImp = 0;
        (reembCtrlParaReporte || []).forEach(r => {
            let m = parseFloat(r.monto) || 0;
            totalReembCtrlImp += m;
            if (r.es_caja_fisica === 1 || r.es_caja_fisica === true) totalReembCtrlFisicoImp += m;
        });
        let hayCustodiaImp = (depCtrlParaReporte.length > 0 || reembCtrlParaReporte.length > 0);

        // 2.5 Determinar Ingresos Municipio (CXC) para Reporte
        let cxcParaReporte = (ultimoResCorte && Array.isArray(ultimoResCorte.cxc)) ? ultimoResCorte.cxc : [];
        let totalCxcImpresion = 0;
        (cxcParaReporte || []).forEach(c => {
            if (c.estatus !== 'Cancelado') {
                totalCxcImpresion += parseFloat(c.monto) || 0;
            }
        });

        let ingresoNeto = totalIngresosImpresion - totalEgresosImpresion;

        let logoUrl = (ultimoResCorte && ultimoResCorte.logo_url) ? ultimoResCorte.logo_url : '';
        let negocioNombre = (ultimoResCorte && ultimoResCorte.negocio_nombre) ? ultimoResCorte.negocio_nombre : 'SDM OSPulso';
        let logoHtml = logoUrl ? `<img src="${logoUrl}" alt="Logo" style="max-height: 75px; max-width: 220px; object-fit: contain;">` : `<h3 style="margin: 0; color: #004d40; font-size: 18px;">${negocioNombre}</h3>`;

        let responsableNombre = (ultimoResCorte && ultimoResCorte.responsable_login) ? ultimoResCorte.responsable_login : '';
        let direccionSucursal = (ultimoResCorte && ultimoResCorte.direccion_sucursal) ? ultimoResCorte.direccion_sucursal : 'Dirección no registrada';
        
        let fechaHoraLarga = (ultimoResCorte && ultimoResCorte.fecha_hora_larga) ? ultimoResCorte.fecha_hora_larga : (function() {
            const dias = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];
            const meses = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
            const now = new Date();
            let dNom = dias[now.getDay()];
            let mNom = meses[now.getMonth()];
            let dia = now.getDate();
            let anio = now.getFullYear();
            let hh = now.getHours();
            let mm = String(now.getMinutes()).padStart(2, '0');
            let ss = String(now.getSeconds()).padStart(2, '0');
            let ampm = hh >= 12 ? 'PM' : 'AM';
            let h12 = hh % 12 || 12;
            return `${dNom} ${dia} de ${mNom} de ${anio}, ${String(h12).padStart(2, '0')}:${mm}:${ss} ${ampm}`;
        })();

        // Agrupar ingresos por Recepcionista
        let gruposRecep = {};
        let listaRecepcionistas = [];
        let totEfvoGral = 0;
        let totTarjGral = 0;
        let totOtrasGral = 0;
        let totMontoGral = 0;

        (ingresosParaReporte || []).forEach(i => {
            let rNom = i.recepcionista || 'Recepción General';
            if (!gruposRecep[rNom]) {
                gruposRecep[rNom] = [];
                listaRecepcionistas.push(rNom);
            }
            gruposRecep[rNom].push(i);
        });

        let htmlBloquesIngresos = '';
        if (listaRecepcionistas.length === 0) {
            htmlBloquesIngresos = `
            <table>
                <thead>
                    <tr>
                        <th style="width: 8%;">Folio</th>
                        <th style="width: 12%;">Fecha</th>
                        <th style="width: 22%;">Paciente</th>
                        <th style="width: 20%;">Médico / Concepto</th>
                        <th style="width: 10%;" class="text-right">Efectivo</th>
                        <th style="width: 10%;" class="text-right">Tarjetas</th>
                        <th style="width: 10%;" class="text-right">Otras Formas</th>
                        <th style="width: 10%;" class="text-right">Total</th>
                    </tr>
                </thead>
                <tbody>
                    <tr><td colspan="8" style="text-align:center; padding: 12px; color: #888;">Sin ingresos para los filtros seleccionados</td></tr>
                </tbody>
            </table>`;
        } else {
            listaRecepcionistas.forEach(rNom => {
                let itemsR = gruposRecep[rNom];
                let minHora = '';
                let maxHora = '';
                let subEfvo = 0;
                let subTarj = 0;
                let subOtras = 0;
                let subTotal = 0;

                let filasHtml = itemsR.map(i => {
                    let hora = i.hora || '';
                    if (!hora && i.fecha) {
                        let parts = i.fecha.split(' ');
                        if (parts[1]) hora = parts[1];
                    }
                    if (hora) {
                        if (!minHora || hora < minHora) minHora = hora;
                        if (!maxHora || hora > maxHora) maxHora = hora;
                    }

                    let med = (i.medico || '').trim();
                    let con = (i.concepto || '').trim();
                    let medCon = (!med || med === 'N/D' || med === 'Sin Asignar') ? (con || 'Concepto General') : (med + (con ? (' - ' + con) : ''));

                    let isCancel = (i.estatus === 'Cancelado');
                    let m = parseFloat(i.monto) || 0;
                    let fp = (i.forma_pago || '').toLowerCase();
                    let isEfvo = fp.includes('efectivo');
                    let isTarj = fp.includes('tarjeta');

                    let valEfvo = isEfvo ? m : 0;
                    let valTarj = isTarj ? m : 0;
                    let valOtras = (!isEfvo && !isTarj) ? m : 0;

                    if (!isCancel) {
                        subEfvo += valEfvo;
                        subTarj += valTarj;
                        subOtras += valOtras;
                        subTotal += m;

                        totEfvoGral += valEfvo;
                        totTarjGral += valTarj;
                        totOtrasGral += valOtras;
                        totMontoGral += m;
                    }

                    let renderCelda = function(val, activa, extraLabel) {
                        if (!activa) return '<span style="color: #cbd5e1;">—</span>';
                        let s = fmtMoneda(val);
                        if (isCancel) return `<span style="text-decoration: line-through; color: #ef4444;">${s}</span>`;
                        let extra = extraLabel ? `<br><small style="color: #64748b; font-size: 9px;">${escapeHtml(extraLabel)}</small>` : '';
                        return `<strong>${s}</strong>${extra}`;
                    };

                    let totalCelda = isCancel ? `<span style="text-decoration: line-through; color: #ef4444;">${fmtMoneda(m)} (Cancelado)</span>` : `<strong>${fmtMoneda(m)}</strong>`;

                    return `<tr>
                        <td>${i.folio || ''}</td>
                        <td>${i.fecha || ''}</td>
                        <td>${escapeHtml(i.paciente || '')}</td>
                        <td>${escapeHtml(medCon)}</td>
                        <td class="text-right">${renderCelda(valEfvo, isEfvo)}</td>
                        <td class="text-right">${renderCelda(valTarj, isTarj)}</td>
                        <td class="text-right">${renderCelda(valOtras, !isEfvo && !isTarj, i.forma_pago)}</td>
                        <td class="text-right">${totalCelda}</td>
                    </tr>`;
                }).join('');

                let jornadaTexto = '';
                if (minHora && maxHora && minHora !== maxHora) {
                    jornadaTexto = `Jornada: ${minHora} a ${maxHora}`;
                } else if (minHora) {
                    jornadaTexto = `Hora: ${minHora}`;
                } else {
                    jornadaTexto = 'Jornada no registrada';
                }

                htmlBloquesIngresos += `
                <div style="margin-top: 16px; margin-bottom: 6px; padding: 6px 12px; background: #f8fafc; border-left: 4px solid #00C4C4; border-radius: 4px; display: flex; justify-content: space-between; align-items: center;">
                    <div>
                        <strong style="color: #0A2A66; font-size: 12.5px;">👤 Recepcionista: ${escapeHtml(rNom)}</strong>
                        <span style="display: inline-block; margin-left: 10px; background: #e0f2fe; color: #0369a1; border: 1px solid #bae6fd; padding: 2px 8px; border-radius: 12px; font-size: 10px; font-weight: 600;">
                            ⏰ ${jornadaTexto}
                        </span>
                    </div>
                    <span style="font-size: 10.5px; color: #64748b; font-weight: 600;">${itemsR.length} ${itemsR.length === 1 ? 'recibo' : 'recibos'}</span>
                </div>
                <table>
                    <thead>
                        <tr>
                            <th style="width: 8%;">Folio</th>
                            <th style="width: 12%;">Fecha</th>
                            <th style="width: 22%;">Paciente</th>
                            <th style="width: 20%;">Médico / Concepto</th>
                            <th style="width: 10%;" class="text-right">Efectivo</th>
                            <th style="width: 10%;" class="text-right">Tarjetas</th>
                            <th style="width: 10%;" class="text-right">Otras Formas</th>
                            <th style="width: 10%;" class="text-right">Total</th>
                        </tr>
                    </thead>
                    <tbody>
                        ${filasHtml}
                    </tbody>
                    <tfoot>
                        <tr style="background-color: #f1f5f9; font-weight: bold; border-top: 2px solid #00C4C4;">
                            <td colspan="4" style="text-align: right; padding: 6px 10px; font-size: 10.5px; color: #0A2A66;">SUBTOTAL ${escapeHtml(rNom.toUpperCase())}:</td>
                            <td class="text-right" style="padding: 6px 8px; color: #10b981;">${fmtMoneda(subEfvo)}</td>
                            <td class="text-right" style="padding: 6px 8px; color: #0284c7;">${fmtMoneda(subTarj)}</td>
                            <td class="text-right" style="padding: 6px 8px; color: #0d9488;">${fmtMoneda(subOtras)}</td>
                            <td class="text-right" style="padding: 6px 8px; color: #0A2A66; font-size: 11px;">${fmtMoneda(subTotal)}</td>
                        </tr>
                    </tfoot>
                </table>`;
            });

            htmlBloquesIngresos += `
            <div style="background: #ffffff; border: 1.5px solid #0A2A66; border-radius: 6px; padding: 10px 14px; margin-top: 15px; margin-bottom: 20px;">
                <div style="display: flex; justify-content: space-between; align-items: center; border-bottom: 1px solid #e2e8f0; padding-bottom: 6px; margin-bottom: 6px;">
                    <strong style="color: #0A2A66; font-size: 12px; text-transform: uppercase;">Consolidado General de Ingresos en Caja (${ingresosParaReporte.length} recibos)</strong>
                    <strong style="color: #10b981; font-size: 13px;">Gran Total: ${fmtMoneda(totMontoGral)}</strong>
                </div>
                <div style="display: flex; justify-content: space-around; text-align: center; font-size: 11px;">
                    <div><span style="color: #64748b;">Total Efectivo:</span> <strong style="color: #10b981; font-size: 12px;">${fmtMoneda(totEfvoGral)}</strong></div>
                    <div><span style="color: #64748b;">Total Tarjetas:</span> <strong style="color: #0284c7; font-size: 12px;">${fmtMoneda(totTarjGral)}</strong></div>
                    <div><span style="color: #64748b;">Total Otras Formas:</span> <strong style="color: #0d9488; font-size: 12px;">${fmtMoneda(totOtrasGral)}</strong></div>
                    <div><span style="color: #0A2A66; font-weight: bold;">Total en Caja:</span> <strong style="color: #0A2A66; font-size: 12px;">${fmtMoneda(totMontoGral)}</strong></div>
                </div>
            </div>`;
        }

        let htmlCxC = (cxcParaReporte && cxcParaReporte.length) ? cxcParaReporte.map(c => {
            let med = (c.medico || '').trim();
            let con = (c.concepto || '').trim();
            let medCon = '';
            if (!med || med === 'N/D' || med === 'Sin Asignar' || med === 'NO ESPECIFICADO') {
                medCon = con || 'Atención Municipio';
            } else {
                medCon = med + (con ? (' - ' + con) : '');
            }
            let isCancel = (c.estatus === 'Cancelado');
            let montoFmt = fmtMoneda(c.monto);
            let montoHtml = isCancel ? `<span style="text-decoration: line-through; color: #ef4444;">${montoFmt} (Cancelado)</span>` : montoFmt;

            let rawPac = (c.paciente || '').replace(/^Paciente:\s*/i, '').trim();
            if (!rawPac || /^Metodo:/i.test(rawPac) || /^Paciente Desconocido$/i.test(rawPac)) {
                rawPac = c.trabajador_nombre || (c.num_empleado ? ('Empleado ' + c.num_empleado) : 'Empleado Estatal');
            }
            let empNum = c.num_empleado || '';
            let empNom = c.trabajador_nombre || '';
            let txtTrabajador = empNom ? (empNum ? `${empNum} - ${empNom}` : empNom) : (empNum ? empNum : '');
            let pacHtml = `<strong>${escapeHtml(rawPac)}</strong>` + (txtTrabajador ? `<br><small style="color: #64748b;">Trabajador: ${escapeHtml(txtTrabajador)}</small>` : '');

            return `<tr>
                <td>${c.folio || ''}</td>
                <td>${c.fecha || ''}</td>
                <td>${pacHtml}</td>
                <td>${escapeHtml(c.dependencia || 'Municipio')}</td>
                <td>${escapeHtml(medCon)}</td>
                <td class="text-right">${montoHtml}</td>
            </tr>`;
        }).join('') : '';
        
        let htmlEgresos = (egresosParaReporte && egresosParaReporte.length) ? egresosParaReporte.map(i => {
            let tagAdmin = (i.es_caja_fisica === 1 || i.es_caja_fisica === true) ? '' : ' <small style="color:#0284c7;">(No cajón)</small>';
            return '<tr><td>' + (i.folio || '') + '</td><td>' + (i.fecha || '') + '</td><td>' + escapeHtml(i.categoria || 'General') + '</td><td>' + escapeHtml(i.origen_nombre || 'No Especificado') + tagAdmin + '</td><td>' + escapeHtml(i.concepto || '') + '</td><td class="text-right">' + fmtMoneda(i.monto) + '</td></tr>';
        }).join('') : '<tr><td colspan="6" style="text-align:center; padding: 12px; color: #888;">Sin egresos en este periodo</td></tr>';

        let htmlCustodiaBloque = '';
        if (hayCustodiaImp) {
            let filasDep = depCtrlParaReporte.length ? depCtrlParaReporte.map(d => {
                let isC = (d.estatus === 'Cancelado');
                let mHtml = isC ? `<span style="text-decoration:line-through;color:#ef4444;">${fmtMoneda(d.monto)}</span>` : fmtMoneda(d.monto);
                return `<tr><td>#${escapeHtml(d.folio || '')}</td><td>${escapeHtml(d.fecha || '')}</td><td>${escapeHtml(d.paciente || '')}</td><td>${escapeHtml(d.concepto || '')}</td><td>${escapeHtml(d.forma_pago || 'Efectivo')}</td><td>${escapeHtml(d.estatus_custodia || 'PENDIENTE')}</td><td class="text-right">${mHtml}</td></tr>`;
            }).join('') : '<tr><td colspan="7" style="text-align:center;color:#888;">Sin depósitos de control en el periodo</td></tr>';

            let filasReemb = reembCtrlParaReporte.length ? reembCtrlParaReporte.map(r => {
                return `<tr><td>${escapeHtml(r.folio_egr || r.folio || '')}</td><td>${escapeHtml(r.fecha || '')}</td><td>${escapeHtml(r.responsable || '')}</td><td>${escapeHtml(r.origen_nombre || 'Caja')}</td><td>${r.recibos_asociados ? ('#' + escapeHtml(r.recibos_asociados)) : '—'}</td><td>${escapeHtml(r.concepto || '')}</td><td class="text-right">${fmtMoneda(r.monto)}</td></tr>`;
            }).join('') : '<tr><td colspan="7" style="text-align:center;color:#888;">Sin reembolsos de control en el periodo</td></tr>';

            htmlCustodiaBloque = `
            <div class="section-title" style="color: #92400e; border-bottom-color: #fcd34d;">Cuenta Puente: Custodia de Controles (Aislado de Operación)</div>
            <table>
                <thead><tr><th>Folio</th><th>Fecha</th><th>Paciente</th><th>Control / Habitación</th><th>Forma Pago</th><th>Estatus</th><th class="text-right">Depósito (+)</th></tr></thead>
                <tbody>${filasDep}</tbody>
                <tfoot><tr style="background:#fffbeb;"><td colspan="6" class="text-right">TOTAL DEPÓSITOS CONTROL (${depCtrlParaReporte.length}):</td><td class="text-right" style="color:#059669;">${fmtMoneda(totalDepCtrlImp)}</td></tr></tfoot>
            </table>
            <table>
                <thead><tr><th>Folio Egr.</th><th>Fecha</th><th>Paciente</th><th>Origen</th><th>Recibo(s)</th><th>Concepto</th><th class="text-right">Reembolso (-)</th></tr></thead>
                <tbody>${filasReemb}</tbody>
                <tfoot><tr style="background:#fffbeb;"><td colspan="6" class="text-right">TOTAL REEMBOLSOS CONTROL (${reembCtrlParaReporte.length}):</td><td class="text-right" style="color:#ef4444;">${fmtMoneda(totalReembCtrlImp)}</td></tr></tfoot>
            </table>`;
        }

        let efectivoNetoCajon = (totEfvoGral + totalDepCtrlEfvoImp) - (totalEgresosCajaFisicaImp + totalReembCtrlFisicoImp);

        let html = `
        <html>
        <head>
            <title>Resumen Ejecutivo - Corte de Caja</title>
            <style>
                body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; padding: 20px; color: #333; }
                .header { display: flex; align-items: center; justify-content: space-between; border-bottom: 2px solid #00C4C4; padding-bottom: 12px; margin-bottom: 20px; }
                .header h2 { margin: 0; color: #004d40; font-size: 20px; }
                .header p { margin: 4px 0 0; color: #666; font-size: 13px; }
                
                .kpi-container { display: flex; justify-content: space-around; margin-bottom: 20px; gap: 15px; }
                .kpi-box { border: 1px solid #ddd; border-radius: 8px; padding: 15px; flex: 1; text-align: center; background: #f9f9f9; }
                .kpi-box h4 { margin: 0 0 10px; font-size: 13px; color: #666; }
                .kpi-box .val { font-size: 20px; font-weight: bold; color: #333; margin: 0; }
                
                table { width: 100%; border-collapse: collapse; margin-bottom: 20px; font-size: 11px; }
                th, td { border: 1px solid #eee; padding: 6px; text-align: left; }
                th { background-color: #f1f1f1; font-weight: bold; color: #555; }
                tfoot td { font-weight: bold; background-color: #f8fafc; border-top: 2px solid #00C4C4; }
                .text-right { text-align: right; }
                .section-title { font-size: 15px; margin: 20px 0 10px; color: #004d40; border-bottom: 1px solid #eee; padding-bottom: 5px; }
                
                .footer-box { margin-top: 25px; border: 2px dashed #00C4C4; padding: 16px; text-align: center; background: #fcfcfc; border-radius: 8px; max-width: 450px; margin-left: auto; margin-right: auto; }
                .footer-box h3 { margin: 0 0 12px; color: #004d40; font-size: 15px; text-transform: uppercase; letter-spacing: 0.5px; }
                .footer-box p { margin: 4px 0; font-size: 13px; }

                .signature-section { margin-top: 45px; text-align: center; page-break-inside: avoid; }
                .signature-box { display: inline-block; min-width: 260px; border-top: 1px solid #333; padding-top: 6px; }
                .signature-name { font-weight: bold; font-size: 14px; color: #111; }
                .signature-label { font-size: 11px; color: #555; text-transform: uppercase; letter-spacing: 1px; margin-top: 2px; }

                .report-footer { margin-top: 35px; border-top: 1px solid #ccc; padding-top: 10px; font-size: 10.5px; color: #555; display: flex; justify-content: space-between; align-items: flex-end; flex-wrap: wrap; gap: 10px; page-break-inside: avoid; }
                
                @media print {
                    .no-print { display: none !important; }
                    body { padding: 0; }
                }
            </style>
        </head>
        <body>
            <div class="no-print" style="margin-bottom: 20px; background: #0A2A66; color: #ffffff; padding: 12px 20px; border-radius: 12px; display: flex; justify-content: space-between; align-items: center; box-shadow: 0 4px 12px rgba(0,0,0,0.15);">
                <div style="display: flex; align-items: center; gap: 10px;">
                    <span style="font-size: 18px;">📊</span>
                    <strong style="font-size: 15px;">Vista Previa de Resumen Ejecutivo de Caja</strong>
                </div>
                <div>
                    <button onclick="window.print()" style="background: #18D1E6; color: #0A2A66; border: none; padding: 8px 20px; border-radius: 20px; font-weight: bold; cursor: pointer; margin-right: 10px; box-shadow: 0 2px 5px rgba(0,0,0,0.2);">🖨️ Imprimir Reporte</button>
                    <button onclick="window.close()" style="background: #6c757d; color: #ffffff; border: none; padding: 8px 18px; border-radius: 20px; font-weight: bold; cursor: pointer;">Cerrar Vista</button>
                </div>
            </div>

            <div class="header">
                <div style="text-align: left; max-width: 45%;">
                    ${logoHtml}
                </div>
                <div style="text-align: right;">
                    <h2>Resumen Ejecutivo de Caja</h2>
                    <p style="margin: 4px 0 0; color: #475569; font-size: 13px;"><strong>${periodoTexto}</strong></p>
                </div>
            </div>

            <div class="kpi-container">
                <div class="kpi-box">
                    <h4>Ingresos en Caja</h4>
                    <p class="val" style="color: #10b981;">${fmtMoneda(totalIngresosImpresion)}</p>
                </div>
                ${cxcParaReporte.length ? `
                <div class="kpi-box" style="background: rgba(14, 165, 233, 0.05); border-color: #0284c7;">
                    <h4 style="color: #0284c7;">Ingresos Municipio (CXC)</h4>
                    <p class="val" style="color: #0284c7;">${fmtMoneda(totalCxcImpresion)}</p>
                </div>
                ` : ''}
                <div class="kpi-box">
                    <h4>Egresos Operativos</h4>
                    <p class="val" style="color: #ef4444;">${fmtMoneda(totalEgresosImpresion)}</p>
                </div>
                <div class="kpi-box" style="background: #e0f7fa; border-color: #00C4C4;">
                    <h4>Ingreso Neto en Caja</h4>
                    <p class="val" style="color: #00838F;">${fmtMoneda(ingresoNeto)}</p>
                </div>
            </div>

            <div class="section-title">Detalle de Ingresos en Caja (${ingresosParaReporte.length} registros)</div>
            ${htmlBloquesIngresos}

            ${cxcParaReporte.length ? `
            <div class="section-title">Detalle de Ingresos Municipio / Convenio (${cxcParaReporte.length} registros)</div>
            <table>
                <thead>
                    <tr><th>Folio OS</th><th>Fecha</th><th>Paciente / Trabajador</th><th>Dependencia</th><th>Médico / Concepto</th><th class="text-right">Monto</th></tr>
                </thead>
                <tbody>
                    ${htmlCxC}
                </tbody>
                <tfoot>
                    <tr style="background-color: #f1f5f9; font-weight: bold; border-top: 2px solid #0284c7;">
                        <td colspan="5" style="text-align: right; padding: 7px 10px; font-size: 11px; color: #0A2A66; text-transform: uppercase;">TOTAL INGRESOS MUNICIPIO (${cxcParaReporte.length} registros):</td>
                        <td class="text-right" style="padding: 7px 10px; font-size: 11.5px; color: #0284c7; font-weight: bold;">${fmtMoneda(totalCxcImpresion)}</td>
                    </tr>
                </tfoot>
            </table>
            ` : ''}

            <div class="section-title">Detalle de Egresos Operativos (${egresosParaReporte.length} registros)</div>
            <table>
                <thead>
                    <tr><th>Folio</th><th>Fecha</th><th>Categoría</th><th>Origen</th><th>Concepto</th><th class="text-right">Monto</th></tr>
                </thead>
                <tbody>
                    ${htmlEgresos}
                </tbody>
                <tfoot>
                    <tr style="background-color: #f1f5f9; font-weight: bold; border-top: 2px solid #ef4444;">
                        <td colspan="5" style="text-align: right; padding: 7px 10px; font-size: 11px; color: #0A2A66; text-transform: uppercase;">TOTAL EGRESOS OPERATIVOS (${egresosParaReporte.length} registros):</td>
                        <td class="text-right" style="padding: 7px 10px; font-size: 11.5px; color: #ef4444; font-weight: bold;">${fmtMoneda(totalEgresosImpresion)}</td>
                    </tr>
                </tfoot>
            </table>

            ${htmlCustodiaBloque}

            <div class="footer-box">
                <h3>Declaración Física de Caja (Arqueo)</h3>
                <p>Efectivo Operativo en Caja = <strong>${fmtMoneda(totEfvoGral)}</strong></p>
                ${totalDepCtrlEfvoImp > 0 ? `<p style="color:#059669;">(+) Depósitos de Control (Efectivo) = <strong>${fmtMoneda(totalDepCtrlEfvoImp)}</strong></p>` : ''}
                <p style="color:#b91c1c;">(-) Egresos Operativos desde Caja Física = <strong>${fmtMoneda(totalEgresosCajaFisicaImp)}</strong></p>
                ${totalReembCtrlFisicoImp > 0 ? `<p style="color:#b45309;">(-) Reembolsos de Control (Caja Física) = <strong>${fmtMoneda(totalReembCtrlFisicoImp)}</strong></p>` : ''}
                <p style="margin-top: 8px; font-size: 14px; border-top: 1px dashed #00C4C4; padding-top: 6px;">Efectivo Físico Neto en Cajón = <strong style="color: #004d40;">${fmtMoneda(efectivoNetoCajon)}</strong></p>
                <p style="margin-top: 8px; border-top: 1px dashed #cbd5e1; padding-top: 6px; font-size: 11.5px; color: #475569;">Tarjetas / Terminal = <strong>${fmtMoneda(totTarjGral)}</strong>${totOtrasGral > 0 ? ` &nbsp;|&nbsp; Otras Formas = <strong>${fmtMoneda(totOtrasGral)}</strong>` : ''}</p>
                ${totalEgresosAdminImp > 0 ? `<p style="font-size: 11px; color: #0369a1;">* Egresos cubiertos por Administración / Banco (no afectan cajón): <strong>${fmtMoneda(totalEgresosAdminImp)}</strong></p>` : ''}
                <p style="font-size: 11px; color: #475569;">Flujo Operativo Neto (Ingresos Op. - Egresos Op.): <strong>${fmtMoneda(ingresoNeto)}</strong></p>
                ${cxcParaReporte.length ? `<p style="margin-top: 4px; font-size: 11px; color: #64748b;">* Cuentas por Cobrar Municipio (CXC): <strong>${fmtMoneda(totalCxcImpresion)}</strong> (Trámite institucional)</p>` : ''}
            </div>
            
            <div class="signature-section">
                <div class="signature-box">
                    <div class="signature-name">${responsableNombre}</div>
                    <div class="signature-label">Firma</div>
                </div>
            </div>

            <div class="report-footer">
                <div style="max-width: 60%; text-align: left;">
                    <strong>Dirección:</strong> ${direccionSucursal}
                </div>
                <div style="text-align: right;">
                    <strong>Generado el:</strong> ${fechaHoraLarga}
                </div>
            </div>
        </body>
        </html>
        `;

        let printWin = window.open('', '_blank');
        printWin.document.write(html);
        printWin.document.close();
        printWin.focus();
    };

    window.actualizarGraficaCorte = function(ingresos, cxc, egresos, fisico) {
        let ctx = document.getElementById('chartCorteCaja');
        if(!ctx) return;
        
        if(chartCorte) {
            chartCorte.data.datasets[0].data = [ingresos, cxc, egresos, fisico];
            chartCorte.update();
        } else {
            chartCorte = new Chart(ctx, {
                type: 'bar',
                data: {
                    labels: ['Ingresos (Efvo)', 'Ingresos Municipio', 'Egresos', 'Físico'],
                    datasets: [{
                        label: 'Monto ($)',
                        data: [ingresos, cxc, egresos, fisico],
                        backgroundColor: ['rgba(16, 185, 129, 0.7)', 'rgba(13, 202, 240, 0.7)', 'rgba(239, 68, 68, 0.7)', 'rgba(234, 179, 8, 0.7)'],
                        borderColor: ['#10b981', '#0dcaf0', '#ef4444', '#eab308'],
                        borderWidth: 1
                    }]
                },
                options: {
                    responsive: true,
                    maintainAspectRatio: false,
                    scales: { y: { beginAtZero: true } }
                }
            });
        }
    };
</script>

<!-- Modal Gestión de Categorías -->
<div class="modal fade modal-diamond" id="modalCategorias" tabindex="-1" aria-hidden="true" style="z-index: 105050 !important;">
    <div class="modal-dialog modal-dialog-centered modal-lg">
        <div class="modal-content border-0 shadow-lg">
            <div class="modal-header">
                <h5 class="modal-title d-flex align-items-center m-0">
                    <i class="bi bi-gear-fill me-2" style="color: #00C4C4 !important;"></i>
                    <span>Gestión de Categorías</span>
                </h5>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body">
                <div class="row mb-3">
                    <div class="col-md-5">
                        <label class="form-label">Nivel</label>
                        <select id="mg_nivel" class="form-select" onchange="cambiarNivelGestion()">
                            <option value="1">1. Categoría Principal</option>
                            <option value="2">2. Subcategoría</option>
                            <option value="3">3. Detalle (Nivel 3)</option>
                        </select>
                    </div>
                    <div class="col-md-7" id="mg_parent_col" style="display:none;">
                        <label class="form-label" id="mg_parent_label">Padre</label>
                        <select id="mg_parent" class="form-select" onchange="renderListaCategorias()">
                            <option value="">Seleccione...</option>
                        </select>
                    </div>
                </div>
                
                <div class="input-group mb-4 shadow-sm" style="border-radius: 10px; overflow: hidden; border: 1px solid var(--md-gray-soft);">
                    <input type="text" id="mg_nombre" class="form-control border-0" placeholder="Nombre de la nueva categoría...">
                    <button class="btn fw-bold px-4 text-white" type="button" style="background: var(--md-blue-medical);" onclick="agregarCategoria()" id="btn_add_cat">
                        <i class="bi bi-plus-lg me-1"></i>Añadir
                    </button>
                </div>
                
                <div class="table-responsive" style="max-height: 350px; overflow-y: auto;">
                    <table class="table table-hover align-middle mb-0">
                        <thead class="text-muted small sticky-top bg-white">
                            <tr>
                                <th>Nombre</th>
                                <th class="text-end">Acciones</th>
                            </tr>
                        </thead>
                        <tbody id="tbodyCategorias">
                            <!-- JS populate -->
                        </tbody>
                    </table>
                </div>
            </div>
        </div>
    </div>
</div>

<!-- Modal Origenes de Dinero -->
<div class="modal fade modal-diamond" id="modalOrigenesDinero" tabindex="-1" aria-hidden="true" style="z-index: 105050 !important;">
    <div class="modal-dialog modal-dialog-centered modal-md">
        <div class="modal-content border-0 shadow-lg">
            <div class="modal-header">
                <h5 class="modal-title d-flex align-items-center m-0">
                    <i class="bi bi-cash-coin me-2" style="color: #00C4C4 !important;"></i>
                    <span>Gestión de Origen del Dinero</span>
                </h5>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body">
                <div class="mb-3">
                    <label class="form-label">Nombre del Origen</label>
                    <div class="input-group shadow-sm" style="border-radius: 10px; overflow: hidden; border: 1px solid var(--md-gray-soft);">
                        <input type="text" id="od_nombre" class="form-control border-0" placeholder="Ej. Tarjeta Corporativa, Caja Fuerte...">
                        <button class="btn fw-bold px-3 text-white" type="button" style="background: var(--md-blue-medical);" onclick="agregarOrigenDinero()">
                            <i class="bi bi-plus-lg"></i>
                        </button>
                    </div>
                </div>
                
                <div class="table-responsive" style="max-height: 250px; overflow-y: auto;">
                    <table class="table table-hover align-middle mb-0">
                        <thead class="text-muted small sticky-top bg-white">
                            <tr>
                                <th>Origen</th>
                                <th class="text-end">Acciones</th>
                            </tr>
                        </thead>
                        <tbody id="tbodyOrigenesDinero">
                            <!-- JS populate -->
                        </tbody>
                    </table>
                </div>
            </div>
        </div>
    </div>
</div>

<script src="https://cdn.datatables.net/1.13.6/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.6/js/dataTables.bootstrap5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.1/js/dataTables.buttons.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.1/js/buttons.bootstrap5.min.js"></script>
<script src="https://cdn.datatables.net/rowgroup/1.4.1/js/dataTables.rowGroup.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jszip/3.10.1/jszip.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.2.7/pdfmake.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.2.7/vfs_fonts.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.1/js/buttons.html5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.1/js/buttons.print.min.js"></script>
<script src="https://cdn.jsdelivr.net/npm/chart.js"></script>
PAGE_HTML

my $t_spa = time();
print qq{<script src="../js/estado_cuenta_spa.js?v=$t_spa" charset="UTF-8"></script>\n};

print <<'PAGE_HTML';
<script>
    window.bootFinanzas = function() {
        console.log("[SPA Debug] Ejecutando bootFinanzas...");
        
        // Inicializar fechas por defecto del dashboard (Este Mes)
        const now = new Date();
        const pad = n => n.toString().padStart(2, '0');
        const firstDay = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-01`;
        const lastDay = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(new Date(now.getFullYear(), now.getMonth() + 1, 0).getDate())}`;
        const inStart = document.getElementById('dashFechaInicio');
        const inEnd = document.getElementById('dashFechaFin');
        if (inStart && !inStart.value) inStart.value = firstDay;
        if (inEnd && !inEnd.value) inEnd.value = lastDay;

        if(typeof window.initModuloFinanciero === 'function') {
            console.log("[SPA Debug] Llamando a initModuloFinanciero");
            window.initModuloFinanciero('', 'bento', ''); 
        } else {
            console.warn("[SPA Debug] initModuloFinanciero no está definido en el contexto window");
        }

        if (typeof window.cargarDashboardKPIs === 'function') {
            window.cargarDashboardKPIs(inStart ? inStart.value : '', inEnd ? inEnd.value : '');
        }
    };
    document.addEventListener("DOMContentLoaded", window.bootFinanzas);
    document.addEventListener("spa:contentLoaded", window.bootFinanzas);
</script>
PAGE_HTML
utils::sub_sidebar::render_sidebar_footer();
render_bottom_nav('finanzas');
print "</body></html>\n";
