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

use JSON::PP;
use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');
use utils::db_manager qw(leer_tabla);

my $sd = check_session();
my $q  = $sd->{q};

unless ($sd->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $usuario    = $sd->{usuario};
my $role       = $sd->{role};
my $id_usuario = $sd->{id_registro} // $sd->{id_medico};
my $id_empresa = $sd->{id_empresa} // 0;

# Seguridad RBAC Híbrida: Sólo Ejecutivo de Ventas (o Admin Global para supervisión) + permiso lectura crm_ventas
my $rol_permitido = ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') ? 1 : 0;
my $tiene_acceso  = $rol_permitido
    ? utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', 'R', $id_usuario)
    : 0;

if (!$tiene_acceso) {
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        mensaje       => 'Esta sección es exclusiva para la Fuerza de Ventas.',
        rol_requerido => 'Ejecutivo Ventas'
    );
    exit;
}

my $seccion       = (($q->param('seccion') // '') eq 'deck_comercial') ? 'deck_comercial' : 'organizaciones';
my $pagina_actual = ($seccion eq 'deck_comercial') ? 'deck_comercial' : 'crm_ventas';
my $titulo_vista  = ($seccion eq 'deck_comercial') ? 'Deck Comercial' : 'CRM Ventas Corporativo';

sub _esc_attr {
    my ($v) = @_;
    $v //= '';
    $v =~ s/&/&amp;/g;
    $v =~ s/"/&quot;/g;
    $v =~ s/</&lt;/g;
    $v =~ s/>/&gt;/g;
    return $v;
}

print $q->header(-type => 'text/html', -charset => 'UTF-8');
render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => $titulo_vista,
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(role => $role, usuario => $usuario, pagina_actual => $pagina_actual);

# ==============================================================================
# SECCIÓN A: DECK COMERCIAL (HERO 3-TIER + DATATABLE DIAMOND + WIZARD/GUIONES)
# ==============================================================================
if ($seccion eq 'deck_comercial') {
    my $can_create   = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', 'C', $id_usuario) ? 1 : 0;
    my $can_delete   = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', 'D', $id_usuario) ? 1 : 0;
    my $usuario_attr = _esc_attr($usuario);
    my $role_attr    = _esc_attr($role);

    my $btn_wizard = $can_create
        ? qq{<button type="button" id="btnAbrirWizardDeck" class="btn-tier1-reservar" title="Abrir Wizard Comercial Multi-Skill"><i class="bi bi-magic"></i><span>Wizard Comercial</span></button>}
        : '';

    my $btn_volver_org = ($role eq 'Ejecutivo Ventas')
        ? qq{<a href="crm_ventas.pl" class="btn-tier1-config" title="Volver a Organizaciones CRM Ventas"><i class="bi bi-shop"></i><span>CRM Ventas</span></a>}
        : '';

    print <<HTML;
<div id="deckComercialApp" class="content-wrapper container-mobile-flush p-1 p-md-3"
     data-api-url="../api/decks_comerciales_api.pl"
     data-can-create="$can_create"
     data-can-delete="$can_delete"
     data-usuario="$usuario_attr"
     data-role="$role_attr">

    <!-- CABECERA HERO EN 3 NIVELES (HOMOLOGADA CON DIRECTORIO DE PACIENTES) -->
    <header id="deckHeroHeader" class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <!-- NIVEL 1: CABECERA NAVY CONTEXTUAL + ACCIONES PRIORITARIAS -->
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-file-earmark-easel-fill"></i></span>
                    <span>Deck Comercial</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline" id="lbl_header_decks_total">Biblioteca Fuerza de Ventas</span>
                </div>

                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_wizard
                    <button type="button" id="btnVerLogDecks" class="btn-tier1-config" title="Consultar bitácora auditable de movimientos">
                        <i class="bi bi-journal-text"></i><span>Log de Movimientos</span>
                    </button>
                    $btn_volver_org
                    <button type="button" id="btnRecargarDecks" class="btn-tier1-config" title="Recargar inventario de documentos">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                </div>
            </div>
        </div>

        <!-- NIVEL 2: BANDEJA OPERATIVA BLANCA (PÍLDORAS + EXPORTAR + NIVEL + BUSCADOR) -->
        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <!-- IZQUIERDA: PÍLDORAS DE FORMATO CON CONTADORES + EXPORTAR -->
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="decksFormatoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-filter-fmt="ALL">
                                <span>Todos</span> <span class="pill-count" id="pillDeckCntAll">0</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-filter-fmt="PDF">
                                <span>PDF</span> <span class="pill-count" id="pillDeckCntPdf">0</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-filter-fmt="HTML">
                                <span>HTML</span> <span class="pill-count" id="pillDeckCntHtml">0</span>
                            </button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle"
                                    type="button"
                                    id="dropdownDecksExport"
                                    data-bs-toggle="dropdown"
                                    data-bs-display="static"
                                    aria-expanded="false"
                                    title="Exportar o imprimir inventario de decks comerciales">
                                <span class="d-flex align-items-center gap-1">
                                    <i class="bi bi-file-earmark-bar-graph text-teal"></i>
                                    <span>Exportar</span>
                                </span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4" aria-labelledby="dropdownDecksExport">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1 small fw-bold">Exportaci&oacute;n de Inventario</div>
                                <button type="button" onclick="triggerDecksExport(0)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-clipboard text-primary"></i> Copiar al portapapeles
                                </button>
                                <button type="button" onclick="triggerDecksExport(1)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-file-earmark-excel text-success"></i> Exportar a Excel
                                </button>
                                <button type="button" onclick="triggerDecksExport(2)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-file-earmark-pdf text-danger"></i> Exportar a PDF
                                </button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" onclick="triggerDecksExport(3)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-printer-fill text-teal"></i> Imprimir Listado
                                </button>
                            </div>
                        </div>
                        <div id="decksExportSlot" class="d-none"></div>
                    </div>

                    <!-- DERECHA: SELECTOR EJECUTIVO DE NIVEL + BUSCADOR EN PÍLDORA -->
                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-executive-select-btn tier2-select-wrap" title="Filtrar por nivel comercial">
                            <i class="bi bi-layers text-teal"></i>
                            <select id="deckTierFilter" class="form-select form-select-sm" aria-label="Filtrar por nivel">
                                <option value="ALL">Todos los niveles</option>
                                <option value="Básico">Nivel Básico</option>
                                <option value="Intermedio">Nivel Intermedio</option>
                                <option value="Avanzado">Nivel Avanzado</option>
                                <option value="General">General</option>
                            </select>
                        </div>

                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="deckSearchInput" placeholder="Buscar deck, nivel o archivo..." aria-label="Buscar deck comercial">
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <!-- NIVEL 3: FRANJA EJECUTIVA KPI Y ACCESO DIRECTO A AUDITORÍA -->
        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-folder2-open text-primary"></i>Total: <strong id="kpiTotalDecks">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-file-earmark-pdf-fill text-danger"></i>PDF: <span class="kpi-accent" id="kpiTotalPdf">0</span></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-filetype-html text-teal"></i>HTML: <span class="kpi-accent" id="kpiTotalHtml">0</span></span>
                        <span class="tier3-kpi-chip d-none d-lg-inline-flex"><i class="bi bi-shield-lock-fill text-teal"></i>Repositorio Zero-Trust RBAC</span>
                    </div>
                    <a href="../api/decks_comerciales_api.pl?action=log_view" target="_blank" rel="noopener" class="tier3-link-btn">
                        <i class="bi bi-box-arrow-up-right"></i><span>Liga directa al Log</span>
                    </a>
                </div>
            </div>
        </div>
    </header>

    <!-- TARJETA PRINCIPAL DE TABLA DIAMOND -->
    <div class="card card-mobile-flush shadow-sm mb-4 crm-table-card">
        <div class="card-body p-2 p-md-3">
            <div id="deckListaEstado" class="text-center py-5 text-muted">
                <div class="spinner-border text-primary mb-3" role="status"></div>
                <p class="mb-0 small fw-semibold">Cargando inventario de decks comerciales...</p>
            </div>

            <div class="table-responsive d-none" id="deckTablaWrap">
                <table id="tablaDecksComerciales" class="table table-diamond w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th class="py-2 border-top-0">DOCUMENTO</th>
                            <th class="py-2 border-top-0">FORMATO / NIVEL</th>
                            <th class="py-2 border-top-0">TAMA&Ntilde;O</th>
                            <th class="py-2 border-top-0">ACTUALIZACI&Oacute;N</th>
                            <th class="text-end py-2 border-top-0">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody class="border-0"></tbody>
                </table>
            </div>
        </div>
    </div>
</div>
HTML

    utils::sub_sidebar::render_sidebar_footer();

    print <<HTML;
<!-- Librerías DataTables + Exportación (Homologadas con Pacientes) -->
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

<!-- MODAL 1: WIZARD COMERCIAL MULTI-SKILL (MODAL DIAMOND) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalWizardDeck" tabindex="-1" aria-labelledby="modalWizardDeckLabel" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-magic"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="modalWizardDeckLabel">Wizard Comercial OSpulso</h5>
                        <small class="text-white-50">Compila simult&aacute;neamente PDF Carta Horizontal + HTML portable y guiones de Correo y WhatsApp</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <!-- Indicador de pasos -->
                <div class="d-flex flex-wrap gap-2 mb-3">
                    <span class="wizard-step-pill active" id="wizStepIndicator1">1. Skill / Nivel</span>
                    <span class="wizard-step-pill" id="wizStepIndicator2">2. Preguntas del Skill</span>
                    <span class="wizard-step-pill" id="wizStepIndicator3">3. Personalizar y Crear</span>
                    <span class="wizard-step-pill" id="wizStepIndicator4">4. Documento y Guiones</span>
                </div>

                <!-- PASO 1: SELECCIÓN DE SKILL -->
                <div id="wizStepPane1">
                    <p class="small text-muted mb-3 fw-semibold">Selecciona el skill comercial correspondiente al tamaño y perfil del prospecto:</p>
                    <div class="row g-3">
                        <div class="col-md-4">
                            <div class="wizard-skill-card active js-wiz-skill-card h-100" data-skill-id="basico">
                                <div class="d-flex justify-content-between align-items-center mb-2">
                                    <span class="badge bg-success-subtle text-success rounded-pill">Nivel 1 &bull; B&aacute;sico</span>
                                    <input class="form-check-input" type="radio" name="wizSkillRadio" value="basico" checked>
                                </div>
                                <h6 class="fw-bold text-dark mb-1">venta-ospulso-basico</h6>
                                <p class="small text-muted mb-0">Consultorio dental o m&eacute;dico individual (1 persona &bull; SMB peque&ntilde;as MX). Role Switcher, Dictado Voz, Odontograma 3D, DICOM, Portal y Migraci&oacute;n Excel.</p>
                            </div>
                        </div>
                        <div class="col-md-4">
                            <div class="wizard-skill-card js-wiz-skill-card h-100" data-skill-id="intermedio">
                                <div class="d-flex justify-content-between align-items-center mb-2">
                                    <span class="badge bg-primary-subtle text-primary rounded-pill">Nivel 2 &bull; Intermedio</span>
                                    <input class="form-check-input" type="radio" name="wizSkillRadio" value="intermedio">
                                </div>
                                <h6 class="fw-bold text-dark mb-1">venta-ospulso-intermedio</h6>
                                <p class="small text-muted mb-0">Cl&iacute;nicas de 2+ personas, policl&iacute;nicas y cl&iacute;nicas dentales multi-sill&oacute;n. RBAC C/R/U/D, Agenda desacoplada, Multi-Tarifa, Honorarios y Resumen 2 p&aacute;gs.</p>
                            </div>
                        </div>
                        <div class="col-md-4">
                            <div class="wizard-skill-card js-wiz-skill-card h-100" data-skill-id="avanzado">
                                <div class="d-flex justify-content-between align-items-center mb-2">
                                    <span class="badge bg-dark text-white rounded-pill">Nivel 3 &bull; Avanzado</span>
                                    <input class="form-check-input" type="radio" name="wizSkillRadio" value="avanzado">
                                </div>
                                <h6 class="fw-bold text-dark mb-1">venta-ospulso-avanzado</h6>
                                <p class="small text-muted mb-0">Hospitales, cadenas multi-sucursal (Diamond) e instituciones con CLUES. Zero-Trust, R&eacute;gimen Mixto (Caja Real vs. CXC), Quir&oacute;fano Kanban e INDAUTOR.</p>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- PASO 2: PREGUNTAS DEL SKILL -->
                <div id="wizStepPane2" class="d-none">
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-sliders"></i>
                            <span>Par&aacute;metros del Skill Activo: <strong id="wizSkillActivoLabel">venta-ospulso-basico</strong></span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizSubvertical">1. Sub-vertical del comprador</label>
                                <select id="wizSubvertical" class="form-select form-control-compact"></select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizConversacion">2. Tipo de conversaci&oacute;n</label>
                                <select id="wizConversacion" class="form-select form-control-compact"></select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizObjetivo">3. Objetivo comercial</label>
                                <select id="wizObjetivo" class="form-select form-control-compact"></select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizDolor">4. Dolor detonante y Rapport</label>
                                <select id="wizDolor" class="form-select form-control-compact"></select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizSpin">5. Enfoque SPIN prioritario</label>
                                <select id="wizSpin" class="form-select form-control-compact"></select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizSlides">6. Extensi&oacute;n del Deck (crea PDF + HTML)</label>
                                <select id="wizSlides" class="form-select form-control-compact">
                                    <option value="6">6 L&aacute;minas &mdash; Resumen Ejecutivo R&aacute;pido</option>
                                    <option value="8" selected>8 L&aacute;minas &mdash; Deck Comercial Est&aacute;ndar</option>
                                    <option value="10">10 L&aacute;minas &mdash; Deck Completo (+ Experiencia Paciente y Migraci&oacute;n)</option>
                                </select>
                            </div>
                            <div class="col-12">
                                <label class="form-label-compact" for="wizObjecion">7. Objeci&oacute;n principal prevista a desactivar</label>
                                <select id="wizObjecion" class="form-select form-control-compact mb-2"></select>
                                <div class="wizard-objecion-box">
                                    <strong class="text-primary d-block mb-1"><i class="bi bi-shield-check text-teal me-1"></i>Respuesta consultiva integrada al Deck y guiones:</strong>
                                    <span id="wizObjecionPreview"></span>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- PASO 3: PERSONALIZACIÓN Y CREACIÓN -->
                <div id="wizStepPane3" class="d-none">
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-person-badge-fill"></i>
                            <span>Personalizaci&oacute;n Opcional y Nombre del Paquete</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizProspecto">Nombre del Prospecto / Doctor(a)</label>
                                <input type="text" id="wizProspecto" class="form-control form-control-compact" placeholder="Ej: Dra. Laura M&eacute;ndez (vac&iacute;o usa {{nombre}})">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizClinica">Consultorio / Cl&iacute;nica / Hospital</label>
                                <input type="text" id="wizClinica" class="form-control form-control-compact" placeholder="Ej: Cl&iacute;nica Dental Sonrisa MX">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizFilenameBase">Nombre base del archivo (.pdf y .html)</label>
                                <input type="text" id="wizFilenameBase" class="form-control form-control-compact font-monospace" placeholder="OSpulso_Deck_Basico_Odontologia">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizEjecutivo">Ejecutivo Asignado</label>
                                <input type="text" id="wizEjecutivo" class="form-control form-control-compact" placeholder="Nombre del ejecutivo">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizTelefonoWa">WhatsApp de contacto (10 d&iacute;gitos MX)</label>
                                <input type="text" id="wizTelefonoWa" class="form-control form-control-compact" placeholder="Ej: 5512345678 (vac&iacute;o conserva [TELEFONO_WHATSAPP])">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="wizLinkDemo">Enlace de Agenda / Demo</label>
                                <input type="text" id="wizLinkDemo" class="form-control form-control-compact" placeholder="Ej: https://ospulso.com/demo (vac&iacute;o conserva [LINK_DEMO])">
                            </div>
                        </div>
                    </div>
                    <div class="alert alert-info border-0 rounded-3 mt-3 mb-0 small">
                        <i class="bi bi-info-circle-fill me-2"></i>Al presionar <strong>Crear Documento y Guiones</strong>, se generar&aacute;n autom&aacute;ticamente <strong>ambos formatos (PDF Carta Horizontal + HTML portable)</strong> y sus guiones de Correo Anti-SPAM y WhatsApp, quedando registrado en el Log.
                    </div>
                    <div id="wizBuildProgress" class="alert alert-light border rounded-3 mt-3 mb-0 small fw-semibold d-none"></div>
                </div>

                <!-- PASO 4: RESULTADOS Y GUIONES INMEDIATOS -->
                <div id="wizStepPane4" class="d-none">
                    <div class="alert alert-success border-0 rounded-4 d-flex flex-column flex-md-row justify-content-between align-items-md-center gap-3">
                        <div>
                            <h6 class="fw-bold mb-1"><i class="bi bi-check-circle-fill me-2"></i>&iexcl;Paquete Comercial Generado y Guardado!</h6>
                            <div class="small font-monospace" id="wizResNombreBase"></div>
                        </div>
                        <div class="d-flex flex-wrap gap-2">
                            <a id="wizResAbrirPdf" href="#" target="_blank" rel="noopener" class="btn btn-sm btn-blue-deep rounded-pill px-3 fw-bold"><i class="bi bi-file-earmark-pdf-fill me-1"></i>Abrir PDF</a>
                            <a id="wizResAbrirHtml" href="#" target="_blank" rel="noopener" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold"><i class="bi bi-filetype-html me-1"></i>Abrir HTML</a>
                            <button type="button" id="btnWizNuevo" class="btn btn-sm btn-light border rounded-pill px-3 fw-semibold">Crear Otro</button>
                        </div>
                    </div>

                    <ul class="nav nav-pills gap-2 mb-3" role="tablist">
                        <li class="nav-item" role="presentation">
                            <button class="nav-link active rounded-pill fw-bold" data-bs-toggle="pill" data-bs-target="#wizTabCorreo" type="button" role="tab"><i class="bi bi-envelope-fill me-1"></i>Guion Correo Anti-SPAM</button>
                        </li>
                        <li class="nav-item" role="presentation">
                            <button class="nav-link rounded-pill fw-bold" data-bs-toggle="pill" data-bs-target="#wizTabWa" type="button" role="tab"><i class="bi bi-whatsapp me-1"></i>Guion WhatsApp</button>
                        </li>
                        <li class="nav-item" role="presentation">
                            <button class="nav-link rounded-pill fw-bold" data-bs-toggle="pill" data-bs-target="#wizTabSpin" type="button" role="tab"><i class="bi bi-compass me-1"></i>Gu&iacute;a SPIN y Objeci&oacute;n</button>
                        </li>
                    </ul>

                    <div class="tab-content bg-white border rounded-4 p-3">
                        <div class="tab-pane fade show active" id="wizTabCorreo" role="tabpanel">
                            <label class="form-label-compact" for="wizResCorreoAsunto">Asunto (Anti-SPAM &lt;55 caracteres)</label>
                            <div class="input-group input-group-sm mb-3">
                                <input type="text" id="wizResCorreoAsunto" class="form-control form-control-compact fw-semibold">
                                <button type="button" id="btnCopyWizCorreoAsunto" class="btn btn-outline-secondary"><i class="bi bi-clipboard me-1"></i><span>Copiar asunto</span></button>
                            </div>
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label class="form-label-compact mb-0" for="wizResCorreoTexto">Cuerpo del Correo (compatible con Comunicaci&oacute;n Masiva)</label>
                                <button type="button" id="btnCopyWizCorreoTexto" class="btn btn-sm btn-outline-primary rounded-pill px-3"><i class="bi bi-clipboard me-1"></i><span>Copiar Correo</span></button>
                            </div>
                            <textarea id="wizResCorreoTexto" class="form-control wizard-script-textarea" rows="8"></textarea>
                        </div>

                        <div class="tab-pane fade" id="wizTabWa" role="tabpanel">
                            <div class="row g-2 align-items-end mb-2">
                                <div class="col-sm-6">
                                    <label class="form-label-compact mb-1" for="wizResWaTelefono">Tel&eacute;fono destino WhatsApp (Opcional)</label>
                                    <input type="text" id="wizResWaTelefono" class="form-control form-control-compact" placeholder="Ej: 5512345678">
                                </div>
                                <div class="col-sm-6 d-flex flex-wrap justify-content-sm-end gap-2">
                                    <button type="button" id="btnCopyWizWaTexto" class="btn btn-sm btn-outline-primary rounded-pill px-3"><i class="bi bi-clipboard me-1"></i><span>Copiar WhatsApp</span></button>
                                    <button type="button" id="btnEnviarWizWa" class="btn btn-sm btn-success rounded-pill px-3 fw-bold"><i class="bi bi-whatsapp me-1"></i><span>Enviar a WhatsApp</span></button>
                                </div>
                            </div>
                            <textarea id="wizResWaTexto" class="form-control wizard-script-textarea" rows="7"></textarea>
                        </div>

                        <div class="tab-pane fade" id="wizTabSpin" role="tabpanel">
                            <label class="form-label-compact" for="wizResSpinTexto">Preguntas SPIN y desactivaci&oacute;n de objeci&oacute;n del skill</label>
                            <textarea id="wizResSpinTexto" class="form-control wizard-script-textarea" rows="8" readonly></textarea>
                        </div>
                    </div>
                </div>
            </div>
            <div class="modal-footer d-flex justify-content-between" id="wizFooterNav">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold" data-bs-dismiss="modal">Cerrar</button>
                <div class="d-flex gap-2">
                    <button type="button" id="btnWizPrev" class="btn btn-sm btn-outline-secondary rounded-pill px-4 fw-bold d-none"><i class="bi bi-arrow-left me-1"></i>Anterior</button>
                    <button type="button" id="btnWizNext" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold">Siguiente<i class="bi bi-arrow-right ms-1"></i></button>
                    <button type="button" id="btnWizGenerar" class="btn btn-sm btn-success rounded-pill px-4 fw-bold d-none"><i class="bi bi-magic me-1"></i>Crear Documento y Guiones</button>
                </div>
            </div>
        </div>
    </div>
</div>

<!-- MODAL 2: GUIONES DE CORREO Y WHATSAPP (DESDE LA LISTA · MODAL DIAMOND) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalGuionesDeck" tabindex="-1" aria-labelledby="modalGuionesDeckLabel" aria-hidden="true">
    <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-chat-left-text-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="modalGuionesDeckLabel">Guiones Comerciales</h5>
                        <small class="text-white-50" id="modalGuionesTituloDoc">Deck Comercial</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body">
                <ul class="nav nav-pills gap-2 mb-3" role="tablist">
                    <li class="nav-item" role="presentation">
                        <button class="nav-link active rounded-pill fw-bold" id="tab-guion-correo-btn" data-bs-toggle="pill" data-bs-target="#modalPaneCorreo" type="button" role="tab">
                            <i class="bi bi-envelope-fill me-1"></i>Correo Electr&oacute;nico
                        </button>
                    </li>
                    <li class="nav-item" role="presentation">
                        <button class="nav-link rounded-pill fw-bold" id="tab-guion-wa-btn" data-bs-toggle="pill" data-bs-target="#modalPaneWa" type="button" role="tab">
                            <i class="bi bi-whatsapp me-1"></i>WhatsApp
                        </button>
                    </li>
                </ul>

                <div class="tab-content bg-white border rounded-4 p-3">
                    <div class="tab-pane fade show active" id="modalPaneCorreo" role="tabpanel">
                        <label class="form-label-compact" for="modalGuionCorreoAsunto">Asunto sugerido</label>
                        <div class="input-group input-group-sm mb-3">
                            <input type="text" id="modalGuionCorreoAsunto" class="form-control form-control-compact fw-semibold">
                            <button type="button" id="btnCopyModalCorreoAsunto" class="btn btn-outline-secondary" title="Copiar asunto"><i class="bi bi-clipboard me-1"></i><span>Copiar</span></button>
                        </div>
                        <div class="d-flex justify-content-between align-items-center mb-1">
                            <label class="form-label-compact mb-0" for="modalGuionCorreoTexto">Texto del Correo</label>
                            <button type="button" id="btnCopyModalCorreoTexto" class="btn btn-sm btn-outline-primary rounded-pill px-3" title="Copiar correo al portapapeles"><i class="bi bi-clipboard me-1"></i><span>Copiar al portapapeles</span></button>
                        </div>
                        <textarea id="modalGuionCorreoTexto" class="form-control wizard-script-textarea" rows="9"></textarea>
                    </div>

                    <div class="tab-pane fade" id="modalPaneWa" role="tabpanel">
                        <div class="row g-2 align-items-end mb-2">
                            <div class="col-sm-5">
                                <label class="form-label-compact mb-1" for="modalGuionWaTelefono">Tel&eacute;fono WhatsApp (Opcional)</label>
                                <input type="text" id="modalGuionWaTelefono" class="form-control form-control-compact" placeholder="Ej: 5512345678">
                            </div>
                            <div class="col-sm-7 d-flex flex-wrap justify-content-sm-end gap-2">
                                <button type="button" id="btnCopyModalWaTexto" class="btn btn-sm btn-outline-primary rounded-pill px-3" title="Copiar texto de WhatsApp"><i class="bi bi-clipboard me-1"></i><span>Copiar</span></button>
                                <button type="button" id="btnEnviarModalWa" class="btn btn-sm btn-success rounded-pill px-3 fw-bold"><i class="bi bi-whatsapp me-1"></i><span>Enviar a WhatsApp</span></button>
                            </div>
                        </div>
                        <label class="form-label-compact mb-1" for="modalGuionWaTexto">Mensaje de WhatsApp</label>
                        <textarea id="modalGuionWaTexto" class="form-control wizard-script-textarea" rows="8"></textarea>
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold" data-bs-dismiss="modal">Cerrar</button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL 3: LOG DE MOVIMIENTOS (MODAL DIAMOND) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalLogDecks" tabindex="-1" aria-labelledby="modalLogDecksLabel" aria-hidden="true">
    <div class="modal-dialog modal-xl modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-journal-text"></i></span>
                    <div>
                        <h5 class="modal-title mb-0" id="modalLogDecksLabel">Log de Movimientos &mdash; Deck Comercial</h5>
                        <small class="text-white-50">Historial auditable de creaciones y eliminaciones (RBAC Fuerza de Ventas)</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body p-0">
                <div class="table-responsive">
                    <table class="table table-diamond table-sm w-100 m-0 border-0">
                        <thead>
                            <tr>
                                <th>FECHA Y HORA</th>
                                <th>ACCI&Oacute;N</th>
                                <th>USUARIO</th>
                                <th>ROL</th>
                                <th>ARCHIVOS</th>
                                <th>DETALLE</th>
                            </tr>
                        </thead>
                        <tbody id="tbodyLogDecks">
                            <tr><td colspan="6" class="text-center py-4 text-muted">Cargando...</td></tr>
                        </tbody>
                    </table>
                </div>
            </div>
            <div class="modal-footer d-flex justify-content-between">
                <div class="d-flex flex-wrap gap-2">
                    <a href="../api/decks_comerciales_api.pl?action=log_view" target="_blank" rel="noopener" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-semibold"><i class="bi bi-box-arrow-up-right me-1"></i>Abrir Log Completo</a>
                    <a href="../api/decks_comerciales_api.pl?action=log_view&format=txt" target="_blank" rel="noopener" class="btn btn-sm btn-outline-secondary rounded-pill px-3 fw-semibold"><i class="bi bi-filetype-txt me-1"></i>Ver TXT</a>
                </div>
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold" data-bs-dismiss="modal">Cerrar</button>
            </div>
        </div>
    </div>
</div>

<script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js"></script>
<script src="../js/doc_wysiwyg_pdf.js?v=$^T"></script>
<script src="../js/deck_wizard_engine.js?v=$^T"></script>
</body>
</html>
HTML

    render_bottom_nav('deck_comercial');
    exit;
}

# ==============================================================================
# SECCIÓN B: CRM VENTAS — ORGANIZACIONES Y CONFIGURADOR SAAS (HERO 3-TIER)
# ==============================================================================
my $archivo_especialidades = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'especialidades.dat');
my $regs_espe = leer_tabla($archivo_especialidades, '\|');
my $html_opciones_especialidades = '';
if ($regs_espe) {
    shift @$regs_espe;
    foreach my $e (@$regs_espe) {
        next if @$e < 2;
        my $sel = ($e->[0] eq '100') ? 'selected' : '';
        $html_opciones_especialidades .= qq{<option value="$e->[0]" $sel>$e->[0] - $e->[1]</option>};
    }
}

my $archivo_sub_espe = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'sub_especialidades.dat');
my $regs_sub = leer_tabla($archivo_sub_espe, '\|');
my %subespe_by_espe = ();
if ($regs_sub) {
    shift @$regs_sub;
    foreach my $s (@$regs_sub) {
        next if @$s < 3;
        push @{$subespe_by_espe{$s->[0]}}, { id => $s->[1], nombre => $s->[2] };
    }
}
my $subespe_json = JSON::PP->new->utf8(0)->encode(\%subespe_by_espe);

my $archivo_negocios = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
my $regs_negocios = leer_tabla($archivo_negocios, '\|');
my @orgs_activas   = ();
my @orgs_inactivas = ();

if ($regs_negocios) {
    foreach my $r (@$regs_negocios) {
        next if @$r < 14;
        if ($r->[2] eq '0' && ($r->[13] eq $id_usuario || $role eq 'Administrador Global')) {
            my $org = {
                id        => $r->[0],
                nombre    => $r->[1],
                rfc       => $r->[10],
                fecha     => $r->[4] || 'N/A',
                fecha_fin => $r->[5] || 'N/A',
                activo    => $r->[3]
            };
            if ($r->[3] eq '1') {
                push @orgs_activas, $org;
            } else {
                push @orgs_inactivas, $org;
            }
        }
    }
}

my $cnt_activas   = scalar(@orgs_activas);
my $cnt_inactivas = scalar(@orgs_inactivas);
my $cnt_total_org = $cnt_activas + $cnt_inactivas;
my $role_esc      = _esc_attr($role);

print <<HTML;
<div class="content-wrapper container-mobile-flush p-1 p-md-3">
    <!-- CABECERA HERO EN 3 NIVELES (HOMOLOGADA CON DIRECTORIO DE PACIENTES) -->
    <header id="crmOrgHeroHeader" class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <!-- NIVEL 1: CABECERA NAVY CONTEXTUAL + ACCIONES PRIORITARIAS -->
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-briefcase-fill"></i></span>
                    <span>CRM Ventas Corporativo</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline" id="lbl_header_orgs_total">$cnt_activas Organizaciones Activas</span>
                </div>

                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" class="btn-tier1-reservar" id="btnNuevaOrganizacionHero" onclick="mostrarFormularioSaaS()" title="Registrar una nueva organización SaaS">
                        <i class="bi bi-plus-circle-fill"></i>
                        <span>Registrar Organizaci&oacute;n</span>
                    </button>
                    <a href="crm_ventas.pl?seccion=deck_comercial" class="btn-tier1-config" title="Abrir biblioteca y Wizard de Deck Comercial">
                        <i class="bi bi-file-earmark-easel-fill"></i>
                        <span>Deck Comercial</span>
                    </a>
                </div>
            </div>
        </div>

        <!-- NIVEL 2: BANDEJA OPERATIVA BLANCA (ESTATUS + EXPORTAR + BUSCADOR) -->
        <div class="agenda-toolbar-tier2" id="crmOrgTier2Controls">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <!-- IZQUIERDA: CONMUTADOR ACTIVAS / PAPELERA + EXPORTAR -->
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="orgStatusPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" id="activas-tab" data-org-tab="activas" onclick="cambiarVistaOrganizaciones('activas', this)">
                                <span>Activas</span> <span class="pill-count">$cnt_activas</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" id="inactivas-tab" data-org-tab="inactivas" onclick="cambiarVistaOrganizaciones('inactivas', this)">
                                <span>Inactivas / Papelera</span> <span class="pill-count">$cnt_inactivas</span>
                            </button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle"
                                    type="button"
                                    id="dropdownOrgExport"
                                    data-bs-toggle="dropdown"
                                    data-bs-display="static"
                                    aria-expanded="false"
                                    title="Exportar o imprimir cartera de organizaciones">
                                <span class="d-flex align-items-center gap-1">
                                    <i class="bi bi-file-earmark-bar-graph text-teal"></i>
                                    <span>Exportar</span>
                                </span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4" aria-labelledby="dropdownOrgExport">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1 small fw-bold">Exportaci&oacute;n de Cartera</div>
                                <button type="button" onclick="triggerOrgExport(0)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-clipboard text-primary"></i> Copiar al portapapeles
                                </button>
                                <button type="button" onclick="triggerOrgExport(1)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-file-earmark-excel text-success"></i> Exportar a Excel
                                </button>
                                <button type="button" onclick="triggerOrgExport(2)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-file-earmark-pdf text-danger"></i> Exportar a PDF
                                </button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" onclick="triggerOrgExport(3)" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2">
                                    <i class="bi bi-printer-fill text-teal"></i> Imprimir Listado
                                </button>
                            </div>
                        </div>
                        <div id="orgExportSlotActivas" class="d-none"></div>
                        <div id="orgExportSlotInactivas" class="d-none"></div>
                    </div>

                    <!-- DERECHA: BUSCADOR EN PÍLDORA -->
                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="crmOrgBuscadorLocal" placeholder="Buscar cl&iacute;nica, RFC o fecha..." aria-label="Buscar organizaci&oacute;n">
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <!-- NIVEL 3: FRANJA EJECUTIVA KPI DE CARTERA -->
        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-buildings text-primary"></i>Total Cartera: <strong>$cnt_total_org</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-check-circle-fill text-teal"></i>Activas: <span class="kpi-accent">$cnt_activas</span></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-archive-fill text-secondary"></i>Papelera: <strong>$cnt_inactivas</strong></span>
                        <span class="tier3-kpi-chip d-none d-lg-inline-flex"><i class="bi bi-person-badge-fill text-teal"></i>Perfil: <strong>$role_esc</strong></span>
                    </div>
                    <a href="crm_ventas.pl?seccion=deck_comercial" class="tier3-link-btn">
                        <i class="bi bi-magic"></i><span>Ir a Decks &amp; Wizard</span>
                    </a>
                </div>
            </div>
        </div>
    </header>

    <!-- CONTENEDOR PRINCIPAL DE TABLAS DIAMOND -->
    <div id="contenedorTarjetasPrincipales">
        <!-- PANEL: ORGANIZACIONES ACTIVAS -->
        <div id="tab-activas">
            <div class="card card-mobile-flush shadow-sm mb-4 crm-table-card">
                <div class="card-body p-2 p-md-3">
                    <div class="table-responsive">
                        <table class="table table-diamond w-100 m-0 border-0" id="tablaOrganizaciones">
                            <thead>
                                <tr>
                                    <th class="py-2 border-top-0">CL&Iacute;NICA / ORGANIZACI&Oacute;N</th>
                                    <th class="py-2 border-top-0">INICIO SUSCRIPCI&Oacute;N</th>
                                    <th class="py-2 border-top-0">FIN SUSCRIPCI&Oacute;N</th>
                                    <th class="py-2 border-top-0">ESTATUS</th>
                                    <th class="text-end py-2 border-top-0">ACCIONES</th>
                                </tr>
                            </thead>
                            <tbody class="border-0">
HTML

if (@orgs_activas) {
    foreach my $org (@orgs_activas) {
        my $nom_esc  = _esc_attr($org->{nombre});
        my $rfc_text = _esc_attr($org->{rfc} ? $org->{rfc} : 'Sin RFC');
        my $f_ini    = _esc_attr($org->{fecha});
        my $f_fin    = _esc_attr($org->{fecha_fin});
        my $oid      = _esc_attr($org->{id});

        print <<HTML;
                                <tr>
                                    <td data-label="CLÍNICA / ORGANIZACIÓN">
                                        <div class="crm-identity-cell">
                                            <span class="crm-row-icon crm-row-icon-org"><i class="bi bi-building"></i></span>
                                            <div class="crm-row-stack">
                                                <span class="crm-row-title">$nom_esc</span>
                                                <span class="crm-row-sub">RFC: $rfc_text &bull; ID #$oid</span>
                                            </div>
                                        </div>
                                    </td>
                                    <td data-label="INICIO SUSCRIPCIÓN"><span class="crm-meta-val">$f_ini</span></td>
                                    <td data-label="FIN SUSCRIPCIÓN"><span class="crm-meta-val">$f_fin</span></td>
                                    <td data-label="ESTATUS"><span class="crm-status-pill crm-status-active"><i class="bi bi-check-circle-fill"></i>Activo</span></td>
                                    <td data-label="ACCIONES" class="text-end">
                                        <div class="crm-actions-wrap">
                                            <button type="button" class="crm-act-btn crm-act-edit" onclick="editarOrganizacion('$oid')" title="Editar organizaci&oacute;n"><i class="bi bi-pencil-fill"></i></button>
                                            <button type="button" class="crm-act-btn crm-act-del" onclick="borrarOrganizacion('$oid')" title="Suspender organizaci&oacute;n"><i class="bi bi-trash3-fill"></i></button>
                                        </div>
                                    </td>
                                </tr>
HTML
    }
} else {
    print <<HTML;
                                <tr>
                                    <td colspan="5" class="text-center py-5 text-muted">
                                        <i class="bi bi-buildings display-5 d-block mb-2 opacity-50"></i>
                                        <p class="mb-0 fw-bold">Sin organizaciones activas registradas.</p>
                                    </td>
                                </tr>
HTML
}

print <<HTML;
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </div>

        <!-- PANEL: ORGANIZACIONES INACTIVAS / PAPELERA -->
        <div id="tab-inactivas" class="d-none">
            <div class="card card-mobile-flush shadow-sm mb-4 crm-table-card">
                <div class="card-body p-2 p-md-3">
                    <div class="table-responsive">
                        <table class="table table-diamond w-100 m-0 border-0" id="tablaOrganizacionesInactivas">
                            <thead>
                                <tr>
                                    <th class="py-2 border-top-0">CL&Iacute;NICA / ORGANIZACI&Oacute;N</th>
                                    <th class="py-2 border-top-0">INICIO SUSCRIPCI&Oacute;N</th>
                                    <th class="py-2 border-top-0">FIN SUSCRIPCI&Oacute;N</th>
                                    <th class="py-2 border-top-0">ESTATUS</th>
                                    <th class="text-end py-2 border-top-0">ACCIONES</th>
                                </tr>
                            </thead>
                            <tbody class="border-0">
HTML

if (@orgs_inactivas) {
    foreach my $org (@orgs_inactivas) {
        my $nom_esc  = _esc_attr($org->{nombre});
        my $rfc_text = _esc_attr($org->{rfc} ? $org->{rfc} : 'Sin RFC');
        my $f_ini    = _esc_attr($org->{fecha});
        my $f_fin    = _esc_attr($org->{fecha_fin});
        my $oid      = _esc_attr($org->{id});

        print <<HTML;
                                <tr>
                                    <td data-label="CLÍNICA / ORGANIZACIÓN">
                                        <div class="crm-identity-cell opacity-75">
                                            <span class="crm-row-icon crm-row-icon-inactive"><i class="bi bi-building-x"></i></span>
                                            <div class="crm-row-stack">
                                                <span class="crm-row-title text-muted">$nom_esc</span>
                                                <span class="crm-row-sub">RFC: $rfc_text &bull; ID #$oid</span>
                                            </div>
                                        </div>
                                    </td>
                                    <td data-label="INICIO SUSCRIPCIÓN"><span class="crm-meta-val text-muted">$f_ini</span></td>
                                    <td data-label="FIN SUSCRIPCIÓN"><span class="crm-meta-val text-muted">$f_fin</span></td>
                                    <td data-label="ESTATUS"><span class="crm-status-pill crm-status-inactive"><i class="bi bi-pause-circle-fill"></i>Suspendida</span></td>
                                    <td data-label="ACCIONES" class="text-end">
                                        <div class="crm-actions-wrap">
                                            <button type="button" class="crm-act-btn crm-act-success" onclick="reactivarOrganizacion('$oid')" title="Reactivar organizaci&oacute;n"><i class="bi bi-arrow-counterclockwise"></i></button>
                                            <button type="button" class="crm-act-btn crm-act-del" onclick="eliminarDefinitivoOrganizacion('$oid')" title="Eliminar permanentemente"><i class="bi bi-trash3-fill"></i></button>
                                        </div>
                                    </td>
                                </tr>
HTML
    }
} else {
    print <<HTML;
                                <tr>
                                    <td colspan="5" class="text-center py-5 text-muted">
                                        <i class="bi bi-trash3 display-5 d-block mb-2 opacity-50"></i>
                                        <p class="mb-0 fw-bold">La papelera est&aacute; vac&iacute;a.</p>
                                    </td>
                                </tr>
HTML
}

print <<HTML;
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </div>
    </div> <!-- Fin contenedorTarjetasPrincipales -->

    <!-- CONTENEDOR FORMULARIO CONFIGURADOR SAAS (ESTÁNDAR DIAMOND COMPACT) -->
    <div class="d-none" id="contenedorFormularioSaaS">
        <form id="form-alta-organizacion" class="w-100">
            <input type="hidden" name="action" id="action_org" value="create">
            <input type="hidden" name="id_org" id="id_org_edit" value="">

            <div class="card card-mobile-flush shadow-sm mb-4 crm-saas-form-card">
                <div class="crm-saas-form-header d-flex justify-content-between align-items-center flex-wrap gap-2" id="formHeader">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-building-add"></i></span>
                        <div>
                            <h5 class="fw-bold mb-0" id="tituloSaaS">Configurador SaaS &mdash; Nueva Organizaci&oacute;n</h5>
                            <small class="text-white-50">Despliegue Multi-Tenant con Padr&oacute;n CLUES, Perfil Administrativo y Capacidades</small>
                        </div>
                    </div>
                    <button type="button" class="btn btn-sm btn-light rounded-pill fw-bold px-3 shadow-sm" onclick="ocultarFormularioSaaS()">
                        <i class="bi bi-arrow-left me-1"></i>Volver al Listado
                    </button>
                </div>

                <div class="card-body p-3 p-md-4 bg-light d-flex flex-column gap-3">
                    <!-- SECCIÓN A: Ubicación y Padrón Oficial -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-geo-alt-fill"></i><span>A. Ubicaci&oacute;n y Padr&oacute;n Oficial (CLUES &amp; Domicilio)</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-3">
                                <label class="form-label-compact" for="saas_cp_org">C&oacute;digo Postal</label>
                                <div class="input-group input-group-sm">
                                    <input type="text" class="form-control form-control-compact" id="saas_cp_org" name="cp_org" maxlength="5" placeholder="01000">
                                    <button class="btn btn-outline-primary" type="button" id="btn_search_saas_cp" title="Buscar C.P."><i class="bi bi-search"></i></button>
                                </div>
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_entidad_org">Entidad Federativa</label>
                                <input type="text" class="form-control form-control-compact bg-light" id="saas_entidad_org" name="entidad_org" readonly placeholder="Entidad">
                            </div>
                            <div class="col-md-5">
                                <label class="form-label-compact" for="saas_municipio_org">Municipio o Alcald&iacute;a</label>
                                <input type="text" class="form-control form-control-compact bg-light" id="saas_municipio_org" name="municipio_org" readonly placeholder="Municipio">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="saas_colonia_org">Colonia / Localidad</label>
                                <select class="form-select form-control-compact" id="saas_colonia_org" name="colonia_org">
                                    <option value="">Ingrese C.P. para cargar colonias...</option>
                                </select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact text-primary" for="saas_clues_org"><i class="bi bi-hospital me-1"></i>Establecimiento Oficial (CLUES)</label>
                                <select class="form-select form-control-compact crm-clues-select" id="saas_clues_org" name="clues_org">
                                    <option value="">Ninguno (Opcional)</option>
                                </select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="saas_razon_org">Raz&oacute;n Social Institucional</label>
                                <input type="text" class="form-control form-control-compact" id="saas_razon_org" name="razon_org" placeholder="Raz&oacute;n Social SA de CV / P&uacute;blica">
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="saas_dir_org">Direcci&oacute;n Completa (Calle y No.)</label>
                                <input type="text" class="form-control form-control-compact" id="saas_dir_org" name="dir_org" placeholder="Av. Insurgentes Sur 123">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_tel_org">Tel&eacute;fono de Oficina / Cl&iacute;nica</label>
                                <input type="text" class="form-control form-control-compact" id="saas_tel_org" name="tel_org" placeholder="55 1234 5678">
                            </div>
                            <div class="col-md-2">
                                <label class="form-label-compact" for="saas_ext_org">Extensi&oacute;n</label>
                                <input type="text" class="form-control form-control-compact" id="saas_ext_org" name="ext_org" placeholder="0">
                            </div>
                        </div>
                    </div>

                    <!-- SECCIÓN B: Entidad y Administrador -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-building"></i><span>B. Entidad y Administrador</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-4">
                                <label class="form-label-compact">Nombre Comercial</label>
                                <input type="text" class="form-control form-control-compact" name="nombre_org" required placeholder="Cl&iacute;nicas Salud Total">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact">Naturaleza Jur&iacute;dica</label>
                                <select class="form-select form-control-compact" name="naturaleza_juridica" required>
                                    <option value="Privado">Privado</option>
                                    <option value="Público">P&uacute;blico</option>
                                    <option value="Mixto">Mixto</option>
                                </select>
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_rfc_org">RFC Institucional (Opcional)</label>
                                <input type="text" class="form-control form-control-compact" id="saas_rfc_org" name="rfc_org" placeholder="ABC123456T89">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact">Nombre Administrador</label>
                                <input type="text" class="form-control form-control-compact" name="nombre_admin" required placeholder="Ej: Dr. Roberto G&oacute;mez">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact">Correo Electr&oacute;nico (Login)</label>
                                <input type="email" class="form-control form-control-compact" name="correo_admin" required placeholder="admin\@clinica.com" autocomplete="username">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="input_clave_admin">Contrase&ntilde;a Inicial</label>
                                <input type="password" class="form-control form-control-compact" id="input_clave_admin" name="clave_admin" required placeholder="••••••••" autocomplete="new-password">
                                <small class="text-muted d-none" id="hint_clave_admin">Dejar en blanco para mantener la actual.</small>
                            </div>

                            <!-- Perfil Médico para Consultorio Individual -->
                            <div class="col-12 d-none" id="bloqueMedicoConsultorio">
                                <div class="crm-form-section crm-medico-box">
                                    <div class="d-flex align-items-center justify-content-between flex-wrap gap-2 mb-2">
                                        <span class="small fw-bold text-primary"><i class="bi bi-person-badge text-teal me-2"></i>Perfil Profesional M&eacute;dico (Consultorio Individual)</span>
                                        <span class="badge bg-info-subtle text-teal rounded-pill px-2 py-1">Multirrol Autom&aacute;tico</span>
                                    </div>
                                    <div class="row g-2">
                                        <div class="col-md-5">
                                            <label class="form-label-compact" for="select_espe_admin">Especialidad M&eacute;dica Principal</label>
                                            <select class="form-select form-control-compact" name="id_espe_admin" id="select_espe_admin">
                                                $html_opciones_especialidades
                                            </select>
                                        </div>
                                        <div class="col-md-4">
                                            <label class="form-label-compact" for="select_subespe_admin">Subespecialidad (Opcional)</label>
                                            <select class="form-select form-control-compact" name="id_subespe_admin" id="select_subespe_admin">
                                                <option value="0">General / Ninguna</option>
                                            </select>
                                        </div>
                                        <div class="col-md-3">
                                            <label class="form-label-compact" for="input_cedula_admin">C&eacute;dula Profesional</label>
                                            <input type="text" class="form-control form-control-compact" name="cedula_admin" id="input_cedula_admin" placeholder="Ej: 12345678">
                                        </div>
                                    </div>
                                    <small class="text-muted d-block mt-2">
                                        <i class="bi bi-info-circle me-1 text-primary"></i>En consultorios individuales, el Director funge simult&aacute;neamente como Administrador y M&eacute;dico Tratante con conmutador de perfil en 1 clic.
                                    </small>
                                </div>
                            </div>
                        </div>
                    </div>

                    <!-- SECCIÓN C: Operación y Reportes -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-diagram-3"></i><span>C. Operaci&oacute;n y Reportes</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-6">
                                <label class="form-label-compact">Tipo de Organizaci&oacute;n</label>
                                <select class="form-select form-control-compact" name="tipo_organizacion" required>
                                    <option value="Consultorio Individual">Consultorio Individual</option>
                                    <option value="Consultorio Compartido">Consultorio Compartido</option>
                                    <option value="Clínica" selected>Cl&iacute;nica</option>
                                    <option value="Hospital">Hospital</option>
                                    <option value="Cadena">Cadena</option>
                                    <option value="Universidad">Universidad</option>
                                    <option value="Gobierno">Gobierno</option>
                                    <option value="Laboratorio">Laboratorio</option>
                                    <option value="Imagenología">Imagenolog&iacute;a</option>
                                    <option value="Otro">Otro</option>
                                </select>
                            </div>
                            <div class="col-md-6">
                                <label class="form-label-compact" for="selectReportaInstitucion">&iquest;Reporta a Instituci&oacute;n P&uacute;blica?</label>
                                <select class="form-select form-control-compact" id="selectReportaInstitucion" name="reporta_institucion" required>
                                    <option value="No" selected>No</option>
                                    <option value="Sí">S&iacute;</option>
                                </select>
                            </div>
                            <div class="col-12 d-none" id="cajaInstituciones">
                                <div class="crm-cap-grid">
                                    <span class="form-label-compact mb-2">Seleccione Instituci&oacute;n(es)</span>
                                    <div class="d-flex flex-wrap gap-2">
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="SIS" id="inst1"><label class="form-check-label" for="inst1">SIS</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="IMSS" id="inst2"><label class="form-check-label" for="inst2">IMSS</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="ISSSTE" id="inst3"><label class="form-check-label" for="inst3">ISSSTE</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="IMSS Bienestar" id="inst4"><label class="form-check-label" for="inst4">IMSS Bienestar</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="Secretaría Estatal" id="inst5"><label class="form-check-label" for="inst5">Secretar&iacute;a Estatal</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="PEMEX" id="inst6"><label class="form-check-label" for="inst6">PEMEX</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="SEDENA" id="inst7"><label class="form-check-label" for="inst7">SEDENA</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="SEMAR" id="inst8"><label class="form-check-label" for="inst8">SEMAR</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="Universidad" id="inst9"><label class="form-check-label" for="inst9">Universidad</label></div>
                                        <div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="institucion[]" value="Otro" id="inst10"><label class="form-check-label" for="inst10">Otro</label></div>
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>

                    <!-- SECCIÓN D: Capacidades SaaS -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-box-seam"></i><span>D. Capacidades SaaS Requeridas</span>
                        </div>
                        <div class="crm-cap-grid">
                            <div class="row g-2">
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="pacientes_estado" value="1" id="saas_pacientes_estado"><label class="form-check-label" for="saas_pacientes_estado">Pacientes del Estado</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="portal_paciente" value="1" id="saas_portal_paciente"><label class="form-check-label" for="saas_portal_paciente">Portal del Paciente</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="maneja_hospitalizacion" value="1" id="saas_maneja_hospitalizacion"><label class="form-check-label" for="saas_maneja_hospitalizacion">Hospitalizaci&oacute;n</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Expediente Clínico" id="cap1"><label class="form-check-label" for="cap1">Expediente Cl&iacute;nico</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Agenda" id="cap2"><label class="form-check-label" for="cap2">Agenda</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Imagenología" id="cap3"><label class="form-check-label" for="cap3">Imagenolog&iacute;a</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Inventario" id="cap4"><label class="form-check-label" for="cap4">Inventario</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Facturación" id="cap5"><label class="form-check-label" for="cap5">Facturaci&oacute;n</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Telemedicina" id="cap6"><label class="form-check-label" for="cap6">Telemedicina</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="CRM" id="cap7"><label class="form-check-label" for="cap7">CRM</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Interoperabilidad SIS" id="cap8"><label class="form-check-label" for="cap8">Interop. SIS</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Interoperabilidad FHIR" id="cap9"><label class="form-check-label" for="cap9">Interop. FHIR</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="HL7" id="cap10"><label class="form-check-label" for="cap10">HL7</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="DICOM" id="cap11"><label class="form-check-label" for="cap11">DICOM</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Exportación CSV" id="cap12"><label class="form-check-label" for="cap12">Exportaci&oacute;n CSV</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="API REST" id="cap13"><label class="form-check-label" for="cap13">API REST</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="capacidades[]" value="Renta de Espacios" id="cap14"><label class="form-check-label" for="cap14"><i class="bi bi-door-open-fill text-teal me-1"></i>Renta de Espacios</label></div></div>
                            </div>
                        </div>
                    </div>
                </div>

                <div class="card-footer bg-white border-top px-4 py-3 d-flex justify-content-end gap-2">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold" onclick="ocultarFormularioSaaS()">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold shadow-sm" id="btn-submit-org">
                        <i class="bi bi-cloud-check-fill me-2"></i><span id="txt-submit-org">Desplegar Tenant y Enviar Accesos</span>
                    </button>
                </div>
            </div>
        </form>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
<!-- Scripts y Librerías de DataTables + Exportación (Homologadas con Pacientes) -->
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
HTML

print qq{<script type="application/json" id="crm_subespe_data">$subespe_json</script>\n};

print <<'JS';
<script>
    var dtOrganizaciones = null;
    var dtOrganizacionesInactivas = null;
    var crmActiveTab = 'activas';

    function buildOrgDtConfig(slotId, tituloExport) {
        return {
            destroy: true,
            deferRender: true,
            pageLength: 10,
            ordering: true,
            order: [[1, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"crm-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
            buttons: [
                { extend: 'copy',  exportOptions: { columns: [0, 1, 2, 3] } },
                { extend: 'excel', title: tituloExport, exportOptions: { columns: [0, 1, 2, 3] } },
                { extend: 'pdf',   title: tituloExport, exportOptions: { columns: [0, 1, 2, 3] } },
                { extend: 'print', title: tituloExport, exportOptions: { columns: [0, 1, 2, 3] } }
            ],
            initComplete: function() {
                var slot = document.getElementById(slotId);
                if (slot) {
                    this.api().buttons().container().appendTo(slot);
                }
            }
        };
    }

    window.cambiarVistaOrganizaciones = function(tab, btnEl) {
        crmActiveTab = (tab === 'inactivas') ? 'inactivas' : 'activas';
        document.querySelectorAll('#orgStatusPills .btn-crm-filter-pill').forEach(function(b) {
            b.classList.remove('active');
        });
        if (btnEl) btnEl.classList.add('active');

        var pAct = document.getElementById('tab-activas');
        var pIna = document.getElementById('tab-inactivas');
        if (pAct) pAct.classList.toggle('d-none', crmActiveTab !== 'activas');
        if (pIna) pIna.classList.toggle('d-none', crmActiveTab !== 'inactivas');

        var qVal = document.getElementById('crmOrgBuscadorLocal')?.value || '';
        if (crmActiveTab === 'activas' && dtOrganizaciones) {
            dtOrganizaciones.search(qVal).draw();
        } else if (crmActiveTab === 'inactivas' && dtOrganizacionesInactivas) {
            dtOrganizacionesInactivas.search(qVal).draw();
        }
    };

    window.triggerOrgExport = function(btnIndex) {
        var dt = (crmActiveTab === 'inactivas') ? dtOrganizacionesInactivas : dtOrganizaciones;
        if (dt && typeof dt.button === 'function') {
            dt.button(btnIndex).trigger();
        }
    };

    $(document).ready(function() {
        if ($('#tablaOrganizaciones').length && $('#tablaOrganizaciones tbody tr td').length > 1) {
            dtOrganizaciones = $('#tablaOrganizaciones').DataTable(
                buildOrgDtConfig('orgExportSlotActivas', 'OSpulso CRM Ventas - Organizaciones Activas')
            );
        }

        if ($('#tablaOrganizacionesInactivas').length && $('#tablaOrganizacionesInactivas tbody tr td').length > 1) {
            dtOrganizacionesInactivas = $('#tablaOrganizacionesInactivas').DataTable(
                buildOrgDtConfig('orgExportSlotInactivas', 'OSpulso CRM Ventas - Organizaciones Inactivas')
            );
        }

        $('#crmOrgBuscadorLocal').on('input keyup', function() {
            var val = this.value || '';
            if (dtOrganizaciones) dtOrganizaciones.search(val).draw();
            if (dtOrganizacionesInactivas) dtOrganizacionesInactivas.search(val).draw();
        });

        // Búsqueda de CP y CLUES para Nueva Organización SaaS
        window.resolveSaaSLocation = function(cp, targetColonia, targetClues, isEditing) {
            if (!cp || cp.length !== 5) return;
            $('#saas_entidad_org').val('Buscando...');
            $('#saas_municipio_org').val('Buscando...');
            $('#saas_colonia_org').html('<option value="">Cargando colonias...</option>');
            $('#saas_clues_org').html('<option value="">Cargando establecimientos...</option>');

            if (!isEditing) {
                $('input[name="nombre_org"]').val('');
                $('#saas_razon_org').val('');
                $('#saas_rfc_org').val('');
                $('#saas_tel_org').val('');
                $('#saas_ext_org').val('');
                $('#saas_dir_org').val('');
            }

            $.ajax({
                type: 'GET',
                url: '../api/get_location.pl',
                data: { cp: cp },
                dataType: 'json',
                cache: false,
                success: function(r) {
                    if (r.success) {
                        $('#saas_entidad_org').val(r.entidad || '');
                        $('#saas_municipio_org').val(r.municipio || '');

                        var options = '<option value="">Seleccione colonia...</option>';
                        if (r.localidades && r.localidades.length > 0) {
                            r.localidades.forEach(function(loc) {
                                var sel = (loc === targetColonia) ? 'selected' : '';
                                options += '<option value="' + loc + '" ' + sel + '>' + loc + '</option>';
                            });
                        }
                        $('#saas_colonia_org').html(options);

                        var cluesOptions = '<option value="">Ninguno (Opcional)</option>';
                        if (r.establecimientos && r.establecimientos.length > 0) {
                            r.establecimientos.forEach(function(est) {
                                var sel = (est.id === targetClues) ? 'selected' : '';
                                cluesOptions += '<option value="' + est.id + '" ' + sel + '>' + est.nombre + ' (' + est.id + ')</option>';
                            });
                        }
                        $('#saas_clues_org').html(cluesOptions);
                    } else {
                        $('#saas_entidad_org').val('');
                        $('#saas_municipio_org').val('');
                        $('#saas_colonia_org').html('<option value="">' + (r.message || 'C.P. no encontrado') + '</option>');
                        $('#saas_clues_org').html('<option value="">Ninguno (Opcional)</option>');
                    }
                },
                error: function() {
                    $('#saas_entidad_org').val('');
                    $('#saas_municipio_org').val('');
                    $('#saas_colonia_org').html('<option value="">Error de conexión</option>');
                    $('#saas_clues_org').html('<option value="">Ninguno (Opcional)</option>');
                }
            });
        };

        $(document).on('input', '#saas_cp_org', function() {
            var cp = $(this).val().replace(/\D/g, '');
            $(this).val(cp);
            if (cp.length === 5) window.resolveSaaSLocation(cp, '', '', false);
        });

        $(document).on('click', '#btn_search_saas_cp', function() {
            var cp = $('#saas_cp_org').val().replace(/\D/g, '');
            if (cp.length === 5) window.resolveSaaSLocation(cp, '', '', false);
        });

        $(document).on('change', '#saas_clues_org', function() {
            var clues_id = $(this).val();
            if (!clues_id) {
                $('input[name="nombre_org"]').val('');
                $('#saas_razon_org').val('');
                $('#saas_rfc_org').val('');
                $('#saas_tel_org').val('');
                $('#saas_ext_org').val('');
                $('#saas_dir_org').val('');
                return;
            }
            $.ajax({
                type: 'GET',
                url: '../api/get_clues_details.pl',
                data: { clues: clues_id },
                dataType: 'json',
                cache: false,
                success: function(r) {
                    if (r.success) {
                        if (r.nombre) $('input[name="nombre_org"]').val(r.nombre);
                        if (r.comercial || r.nombre) $('#saas_razon_org').val(r.comercial || r.nombre);
                        if (typeof r.rfc_clues !== 'undefined') $('#saas_rfc_org').val(r.rfc_clues);
                        if (typeof r.telefono !== 'undefined') $('#saas_tel_org').val(r.telefono);
                        if (r.extension && r.extension !== '0' && r.extension.trim() !== '') {
                            $('#saas_ext_org').val(r.extension);
                        } else {
                            $('#saas_ext_org').val('0');
                        }
                        var dirParts = [];
                        if (r.vialidad) dirParts.push(r.vialidad);
                        if (r.num_ext && r.num_ext !== '0') dirParts.push('No. ' + r.num_ext);
                        if (r.asentamiento) dirParts.push(r.asentamiento);
                        if (dirParts.length > 0) $('#saas_dir_org').val(dirParts.join(', '));
                    }
                }
            });
        });
    });

    window.mostrarFormularioSaaS = function() {
        document.getElementById('form-alta-organizacion').reset();
        document.getElementById('action_org').value = 'create';
        document.getElementById('id_org_edit').value = '';
        document.getElementById('tituloSaaS').textContent = 'Configurador SaaS — Nueva Organización';
        document.getElementById('txt-submit-org').textContent = 'Desplegar Tenant y Enviar Accesos';

        document.getElementById('input_clave_admin').required = true;
        document.getElementById('hint_clave_admin').classList.add('d-none');
        document.getElementById('cajaInstituciones').classList.add('d-none');

        var selEspe = document.getElementById('select_espe_admin');
        if (selEspe) { selEspe.value = '100'; updateSubespeOptions('100', '0'); }
        var inpCed = document.getElementById('input_cedula_admin');
        if (inpCed) inpCed.value = '';
        var bMed = document.getElementById('bloqueMedicoConsultorio');
        if (bMed) bMed.classList.add('d-none');

        document.getElementById('contenedorTarjetasPrincipales').classList.add('d-none');
        document.getElementById('crmOrgTier2Controls')?.classList.add('d-none');
        document.getElementById('contenedorFormularioSaaS').classList.remove('d-none');
    };

    window.ocultarFormularioSaaS = function() {
        document.getElementById('contenedorFormularioSaaS').classList.add('d-none');
        document.getElementById('contenedorTarjetasPrincipales').classList.remove('d-none');
        document.getElementById('crmOrgTier2Controls')?.classList.remove('d-none');
    };

    window.editarOrganizacion = function(id) {
        Swal.fire({ title: 'Cargando datos...', allowOutsideClick: false, didOpen: function() { Swal.showLoading(); } });

        var fd = new FormData();
        fd.append('action', 'read');
        fd.append('id_org', id);

        fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
        .then(function(r) { return r.json(); })
        .then(function(data) {
            Swal.close();
            if (data.status === 'success') {
                var d = data.data;
                document.getElementById('form-alta-organizacion').reset();
                document.getElementById('action_org').value = 'update';
                document.getElementById('id_org_edit').value = id;
                document.getElementById('tituloSaaS').textContent = 'Editar Organización';
                document.getElementById('txt-submit-org').textContent = 'Guardar Cambios';

                document.getElementById('input_clave_admin').required = false;
                document.getElementById('hint_clave_admin').classList.remove('d-none');

                document.querySelector('input[name="nombre_org"]').value = d.nombre_org || '';
                document.querySelector('input[name="rfc_org"]').value = d.rfc_org || '';
                document.querySelector('select[name="naturaleza_juridica"]').value = d.naturaleza_juridica || 'Privado';
                document.querySelector('select[name="tipo_organizacion"]').value = d.tipo_organizacion || 'Clínica';
                document.querySelector('select[name="reporta_institucion"]').value = d.reporta_institucion || 'No';

                document.querySelector('input[name="nombre_admin"]').value = d.nombre_admin || '';
                document.querySelector('input[name="correo_admin"]').value = d.correo_admin || '';

                document.getElementById('saas_cp_org').value = d.cp_org || '';
                document.getElementById('saas_entidad_org').value = d.entidad_org || '';
                document.getElementById('saas_municipio_org').value = d.municipio_org || '';
                document.getElementById('saas_razon_org').value = d.razon_org || '';
                document.getElementById('saas_dir_org').value = d.dir_org || '';
                document.getElementById('saas_tel_org').value = d.tel_org || '';
                document.getElementById('saas_ext_org').value = d.ext_org || '0';

                if (d.cp_org && d.cp_org.length === 5) {
                    resolveSaaSLocation(d.cp_org, d.colonia_org, d.clues_org, true);
                }

                if (d.reporta_institucion === 'Sí') {
                    document.getElementById('cajaInstituciones').classList.remove('d-none');
                } else {
                    document.getElementById('cajaInstituciones').classList.add('d-none');
                }

                document.querySelectorAll('input[name="institucion[]"]').forEach(function(chk) {
                    chk.checked = (d.instituciones || []).includes(chk.value);
                });
                document.querySelectorAll('input[name="capacidades[]"]').forEach(function(chk) {
                    chk.checked = (d.capacidades || []).includes(chk.value);
                });

                document.getElementById('saas_pacientes_estado').checked = (d.pacientes_estado === '1');
                document.getElementById('saas_portal_paciente').checked = (d.portal_paciente === '1' || typeof d.portal_paciente === 'undefined');
                document.getElementById('saas_maneja_hospitalizacion').checked = (d.maneja_hospitalizacion === '1');

                if (d.id_espe_admin) {
                    var selEspe = document.getElementById('select_espe_admin');
                    if (selEspe) {
                        selEspe.value = d.id_espe_admin;
                        updateSubespeOptions(d.id_espe_admin, d.id_subespe_admin);
                    }
                }
                if (d.cedula_admin) {
                    var inpCed = document.getElementById('input_cedula_admin');
                    if (inpCed) inpCed.value = d.cedula_admin;
                }

                document.querySelector('select[name="tipo_organizacion"]').dispatchEvent(new Event('change'));

                document.getElementById('contenedorTarjetasPrincipales').classList.add('d-none');
                document.getElementById('crmOrgTier2Controls')?.classList.add('d-none');
                document.getElementById('contenedorFormularioSaaS').classList.remove('d-none');
            } else {
                Swal.fire('Error', data.message, 'error');
            }
        }).catch(function() { Swal.fire('Error', 'Falla de red', 'error'); });
    };

    window.borrarOrganizacion = function(id) {
        Swal.fire({
            title: '¿Suspender Organización?',
            text: 'La organización pasará a estado inactivo (Soft Delete).',
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#dc2626',
            confirmButtonText: 'Sí, suspender',
            cancelButtonText: 'Cancelar'
        }).then(function(result) {
            if (!result.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'remove');
            fd.append('id_org', id);

            fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function(r) { return r.json(); })
            .then(function(data) {
                if (data.status === 'success') {
                    Swal.fire('Suspendida', 'La organización ha sido desactivada.', 'success').then(function() { location.reload(); });
                } else {
                    Swal.fire('Error', data.message, 'error');
                }
            }).catch(function() { Swal.fire('Error', 'Falla de red', 'error'); });
        });
    };

    window.reactivarOrganizacion = function(id) {
        Swal.fire({
            title: '¿Reactivar Organización?',
            text: 'La organización volverá a estar activa.',
            icon: 'question',
            showCancelButton: true,
            confirmButtonColor: '#19B7A5',
            confirmButtonText: 'Sí, reactivar',
            cancelButtonText: 'Cancelar'
        }).then(function(result) {
            if (!result.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'reactivate');
            fd.append('id_org', id);

            fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function(r) { return r.json(); })
            .then(function(data) {
                if (data.status === 'success') {
                    Swal.fire('Reactivada', 'La organización ha sido reactivada.', 'success').then(function() { location.reload(); });
                } else {
                    Swal.fire('Error', data.message, 'error');
                }
            }).catch(function() { Swal.fire('Error', 'Falla de red', 'error'); });
        });
    };

    window.eliminarDefinitivoOrganizacion = function(id) {
        Swal.fire({
            title: '¿Eliminar Definitivamente?',
            text: 'Esta acción no se puede deshacer y borrará la organización por completo.',
            icon: 'error',
            showCancelButton: true,
            confirmButtonColor: '#dc2626',
            confirmButtonText: 'Sí, eliminar',
            cancelButtonText: 'Cancelar'
        }).then(function(result) {
            if (!result.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'delete_permanent');
            fd.append('id_org', id);

            fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function(r) { return r.json(); })
            .then(function(data) {
                if (data.status === 'success') {
                    Swal.fire('Eliminada', 'La organización ha sido eliminada permanentemente.', 'success').then(function() { location.reload(); });
                } else {
                    Swal.fire('Error', data.message, 'error');
                }
            }).catch(function() { Swal.fire('Error', 'Falla de red', 'error'); });
        });
    };

    document.getElementById('selectReportaInstitucion').addEventListener('change', function() {
        document.getElementById('cajaInstituciones').classList.toggle('d-none', this.value !== 'Sí');
    });

    document.querySelector('select[name="tipo_organizacion"]').addEventListener('change', function() {
        var val = this.value;
        var chk = document.getElementById('saas_maneja_hospitalizacion');
        var chkRenta = document.getElementById('cap14');
        var bMed = document.getElementById('bloqueMedicoConsultorio');
        if (val === 'Consultorio Individual') {
            chk.checked = false;
            chk.disabled = true;
            if (chkRenta) { chkRenta.checked = false; chkRenta.disabled = true; }
            if (bMed) bMed.classList.remove('d-none');
        } else if (val === 'Consultorio Compartido') {
            chk.checked = false;
            chk.disabled = true;
            if (chkRenta) chkRenta.disabled = false;
            if (bMed) bMed.classList.add('d-none');
        } else {
            chk.disabled = false;
            if (chkRenta) chkRenta.disabled = false;
            if (bMed) bMed.classList.add('d-none');
        }
    });

    var subespeCatalog = JSON.parse(document.getElementById('crm_subespe_data')?.textContent || '{}');
    window.updateSubespeOptions = function(idEspe, selectedSub) {
        var selectSub = document.getElementById('select_subespe_admin');
        if (!selectSub) return;
        selectSub.innerHTML = '<option value="0">General / Ninguna</option>';
        var list = subespeCatalog[idEspe] || [];
        list.forEach(function(s) {
            var opt = document.createElement('option');
            opt.value = s.id;
            opt.textContent = s.id + ' - ' + s.nombre;
            if (selectedSub && String(selectedSub) === String(s.id)) opt.selected = true;
            selectSub.appendChild(opt);
        });
    };

    document.getElementById('select_espe_admin')?.addEventListener('change', function() {
        updateSubespeOptions(this.value, '0');
    });

    document.getElementById('form-alta-organizacion').addEventListener('submit', function(e) {
        e.preventDefault();
        var fd = new FormData(this);
        var btn = document.getElementById('btn-submit-org');
        btn.disabled = true;
        btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Registrando...';

        fetch('../api/crud_organizaciones_api.pl', {
            method: 'POST',
            body: fd,
            credentials: 'same-origin'
        })
        .then(function(res) { return res.json(); })
        .then(function(data) {
            if (data.status === 'success') {
                var action = document.getElementById('action_org').value;
                Swal.fire({
                    icon: 'success',
                    title: action === 'create' ? '¡Organización Creada!' : '¡Cambios Guardados!',
                    text: action === 'create' ? 'El dueño ya puede iniciar sesión en OSpulso y configurar sus sucursales.' : 'Los datos se actualizaron correctamente.',
                    confirmButtonColor: '#19B7A5'
                }).then(function() { location.reload(); });
            } else {
                Swal.fire('Error', data.message || 'Error desconocido.', 'error');
                btn.disabled = false;
                btn.innerHTML = '<i class="bi bi-cloud-check-fill me-2"></i><span id="txt-submit-org">Guardar Cambios</span>';
            }
        })
        .catch(function() {
            Swal.fire('Error', 'Falla en la red al registrar la organización.', 'error');
            btn.disabled = false;
            btn.innerHTML = '<i class="bi bi-cloud-check-fill me-2"></i><span id="txt-submit-org">Reintentar</span>';
        });
    });
</script>
JS

print <<HTML;
</body>
</html>
HTML

render_bottom_nav('crm_ventas');
1;
