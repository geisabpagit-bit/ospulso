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
my $id_usuario = $sd->{id_registro} // $sd->{id_medico}; # ID del usuario activo (Ejecutivo de ventas)
my $id_empresa = $sd->{id_empresa} // 0;

# Seguridad RBAC Híbrida: Sólo Ejecutivo de Ventas (o Admin Global para supervisión) + permiso lectura crm_ventas
my $rol_permitido = ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') ? 1 : 0;
my $tiene_acceso  = $rol_permitido
    ? utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', 'R', $id_usuario)
    : 0;

if (!$tiene_acceso) {
    render_acceso_denegado(
        q => $q, usuario => $usuario, role => $role,
        mensaje => 'Esta sección es exclusiva para la Fuerza de Ventas.',
        rol_requerido => 'Ejecutivo Ventas'
    );
    exit;
}

my $seccion       = (($q->param('seccion') // '') eq 'deck_comercial') ? 'deck_comercial' : 'organizaciones';
my $pagina_actual = ($seccion eq 'deck_comercial') ? 'deck_comercial' : 'crm_ventas';
my $titulo_vista  = ($seccion eq 'deck_comercial') ? 'Deck Comercial' : 'CRM Ventas Corporativo';

print $q->header(-type => 'text/html', -charset => 'UTF-8');
render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => $titulo_vista,
    skip_header => 1
);

# Catálogos médicos para Consultorio Individual
my $archivo_especialidades = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'especialidades.dat');
my $regs_espe = leer_tabla($archivo_especialidades, '\|');
my $html_opciones_especialidades = '';
if ($regs_espe) {
    shift @$regs_espe; # Omitir cabecera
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

# Leer Organizaciones Actuales del Ejecutivo
my $archivo_negocios = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
my $regs_negocios = leer_tabla($archivo_negocios, '\|');
my @orgs_activas = ();
my @orgs_inactivas = ();

if ($regs_negocios) {
    foreach my $r (@$regs_negocios) {
        next if @$r < 14;
        # r[0]: ID, r[1]: NOMBRE, r[2]: ID_MATRIZ, r[10]: RFC, r[13]: ID_VENDEDOR
        # Organizaciones raíz (ID_MATRIZ=0)
        if ($r->[2] eq '0' && ($r->[13] eq $id_usuario || $role eq 'Administrador Global')) {
            my $org = { 
                id => $r->[0], 
                nombre => $r->[1], 
                rfc => $r->[10],
                fecha => $r->[4] || 'N/A',
                fecha_fin => $r->[5] || 'N/A',
                activo => $r->[3]
            };
            if ($r->[3] eq '1') {
                push @orgs_activas, $org;
            } else {
                push @orgs_inactivas, $org;
            }
        }
    }
}

utils::sub_sidebar::render_sidebar(role => $role, usuario => $usuario, pagina_actual => $pagina_actual);

if ($seccion eq 'deck_comercial') {
    my $btn_volver_org = ($role eq 'Ejecutivo Ventas')
        ? qq{<a href="crm_ventas.pl" class="btn btn-light rounded-pill px-3 fw-bold shadow-sm btn-mobile-standard d-inline-flex align-items-center"><i class="bi bi-shop me-2 text-primary"></i><span>CRM Ventas</span></a>}
        : '';

    print <<HTML;
        <!-- TOPBAR DECK COMERCIAL -->
        <header class="bg-medentia-gradient text-white p-4 shadow-sm crm-topbar-hero">
            <div class="d-flex flex-column flex-md-row justify-content-between align-items-md-center gap-3">
                <div>
                    <h2 class="fw-black mb-0"><i class="bi bi-file-earmark-easel-fill me-2"></i>Deck Comercial</h2>
                    <p class="text-white-50 small mb-0 mt-1">Biblioteca oficial de presentaciones PDF y HTML para la Fuerza de Ventas</p>
                </div>
                <div class="d-flex flex-wrap gap-2">
                    $btn_volver_org
                    <button type="button" id="btnRecargarDecks" class="btn btn-blue-deep rounded-pill px-4 fw-bold shadow-sm btn-mobile-standard d-inline-flex align-items-center">
                        <i class="bi bi-arrow-clockwise me-2"></i><span>Actualizar</span>
                    </button>
                </div>
            </div>
        </header>

        <!-- CONTAINER DECK COMERCIAL -->
        <div class="container-fluid px-3 px-md-4 pb-5 container-mobile-flush" id="deckComercialApp" data-api-url="../api/decks_comerciales_api.pl">
            <div class="card card-medentia-aura border-0 shadow-sm rounded-4 card-mobile-flush mb-4">
                <div class="card-body p-3 p-md-4">
                    <div class="d-flex flex-column flex-lg-row justify-content-between align-items-lg-center gap-3 mb-3">
                        <div class="d-flex flex-wrap gap-2" id="deckKpiResumen">
                            <span class="deck-kpi-chip"><i class="bi bi-folder2-open"></i>Total: <span class="deck-kpi-val" id="kpiTotalDecks">0</span></span>
                            <span class="deck-kpi-chip"><i class="bi bi-file-earmark-pdf-fill text-danger"></i>PDF: <span class="deck-kpi-val" id="kpiTotalPdf">0</span></span>
                            <span class="deck-kpi-chip"><i class="bi bi-filetype-html text-teal"></i>HTML: <span class="deck-kpi-val" id="kpiTotalHtml">0</span></span>
                        </div>
                        <div class="input-group" style="max-width: 340px;">
                            <span class="input-group-text bg-white border-end-0 text-muted"><i class="bi bi-search"></i></span>
                            <input type="search" id="deckSearchInput" class="form-control border-start-0" placeholder="Buscar deck por nombre o nivel...">
                        </div>
                    </div>

                    <div class="d-flex flex-wrap align-items-center gap-2 pt-2 border-top">
                        <span class="small fw-bold text-muted me-1">Formato:</span>
                        <button type="button" class="deck-filter-pill active" data-filter-fmt="ALL">Todos</button>
                        <button type="button" class="deck-filter-pill" data-filter-fmt="PDF">PDF</button>
                        <button type="button" class="deck-filter-pill" data-filter-fmt="HTML">HTML</button>

                        <span class="small fw-bold text-muted ms-md-3 me-1">Nivel:</span>
                        <select id="deckTierFilter" class="form-select form-select-sm w-auto rounded-pill fw-semibold">
                            <option value="ALL">Todos los niveles</option>
                            <option value="Básico">Básico</option>
                            <option value="Intermedio">Intermedio</option>
                            <option value="Avanzado">Avanzado</option>
                            <option value="General">General</option>
                        </select>
                    </div>
                </div>
            </div>

            <div id="deckListaEstado" class="text-center py-5 text-muted">
                <div class="spinner-border text-primary mb-3" role="status"></div>
                <p class="mb-0 fw-semibold">Cargando decks comerciales...</p>
            </div>

            <div class="row g-3 d-none" id="deckListaGrid"></div>
        </div>
HTML

    utils::sub_sidebar::render_sidebar_footer();

    print <<'JS';
<script>
(function() {
    var appEl = document.getElementById("deckComercialApp");
    if (!appEl) return;

    var apiUrl = appEl.dataset.apiUrl || "../api/decks_comerciales_api.pl";
    var gridEl = document.getElementById("deckListaGrid");
    var stateEl = document.getElementById("deckListaEstado");
    var searchEl = document.getElementById("deckSearchInput");
    var tierEl = document.getElementById("deckTierFilter");
    var btnReload = document.getElementById("btnRecargarDecks");

    var allDocs = [];
    var activeFmt = "ALL";

    function escapeHtml(str) {
        return String(str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
    }

    function renderDocs() {
        var term = (searchEl ? searchEl.value : "").trim().toLowerCase();
        var tier = tierEl ? tierEl.value : "ALL";

        var filtered = allDocs.filter(function(doc) {
            if (activeFmt !== "ALL" && doc.extension !== activeFmt) return false;
            if (tier !== "ALL" && doc.nivel !== tier) return false;
            if (term) {
                var hay = (doc.titulo + " " + doc.archivo + " " + doc.nivel + " " + doc.extension).toLowerCase();
                if (hay.indexOf(term) === -1) return false;
            }
            return true;
        });

        if (!filtered.length) {
            gridEl.classList.add("d-none");
            gridEl.innerHTML = "";
            stateEl.classList.remove("d-none");
            stateEl.innerHTML =
                '<div class="card card-medentia-aura border-0 shadow-sm rounded-4 p-5">' +
                    '<i class="bi bi-folder2-open display-4 text-muted opacity-50 d-block mb-3"></i>' +
                    '<h5 class="fw-bold text-dark mb-1">Sin documentos coincidentes</h5>' +
                    '<p class="text-muted small mb-0">No se encontraron archivos PDF o HTML con los filtros seleccionados.</p>' +
                '</div>';
            return;
        }

        var html = filtered.map(function(doc) {
            var isPdf = (doc.extension === "PDF");
            var iconWrapCls = isPdf ? "deck-icon-pdf" : "deck-icon-html";
            var iconCls = isPdf ? "bi-file-earmark-pdf-fill" : "bi-filetype-html";
            var badgeFmtCls = isPdf ? "deck-badge-pdf" : "deck-badge-html";
            var openLabel = isPdf ? "Abrir PDF" : "Abrir HTML";

            return (
                '<div class="col-12 col-xl-6">' +
                    '<div class="deck-doc-card p-3 p-md-4 h-100 d-flex flex-column justify-content-between gap-3">' +
                        '<div class="d-flex align-items-start gap-3">' +
                            '<div class="deck-icon-box ' + iconWrapCls + '"><i class="bi ' + iconCls + '"></i></div>' +
                            '<div class="flex-grow-1 min-w-0">' +
                                '<div class="d-flex flex-wrap align-items-center gap-2 mb-1">' +
                                    '<span class="deck-badge-fmt ' + badgeFmtCls + '">' + escapeHtml(doc.extension) + '</span>' +
                                    '<span class="deck-badge-tier">' + escapeHtml(doc.nivel) + '</span>' +
                                '</div>' +
                                '<h6 class="fw-bold text-dark mb-1">' + escapeHtml(doc.titulo) + '</h6>' +
                                '<div class="deck-doc-filename">' + escapeHtml(doc.archivo) + '</div>' +
                            '</div>' +
                        '</div>' +
                        '<div class="d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 pt-2 border-top">' +
                            '<div class="deck-doc-meta d-flex flex-wrap gap-3">' +
                                '<span><i class="bi bi-hdd me-1 text-primary"></i>' + escapeHtml(doc.tamano_legible) + '</span>' +
                                '<span><i class="bi bi-clock me-1 text-teal"></i>' + escapeHtml(doc.fecha_mod) + '</span>' +
                            '</div>' +
                            '<div class="deck-doc-actions d-flex flex-wrap gap-2">' +
                                '<a href="' + escapeHtml(doc.url_abrir) + '" target="_blank" rel="noopener" class="btn btn-sm btn-blue-deep rounded-pill px-3 fw-bold d-inline-flex align-items-center gap-1">' +
                                    '<i class="bi bi-box-arrow-up-right"></i><span>' + openLabel + '</span>' +
                                '</a>' +
                                '<a href="' + escapeHtml(doc.url_descargar) + '" class="btn btn-sm btn-outline-secondary rounded-pill px-3 fw-semibold d-inline-flex align-items-center gap-1">' +
                                    '<i class="bi bi-download"></i><span>Descargar</span>' +
                                '</a>' +
                            '</div>' +
                        '</div>' +
                    '</div>' +
                '</div>'
            );
        }).join("");

        stateEl.classList.add("d-none");
        gridEl.innerHTML = html;
        gridEl.classList.remove("d-none");
    }

    function loadDecks() {
        stateEl.classList.remove("d-none");
        gridEl.classList.add("d-none");
        stateEl.innerHTML =
            '<div class="spinner-border text-primary mb-3" role="status"></div>' +
            '<p class="mb-0 fw-semibold">Cargando decks comerciales...</p>';

        fetch(apiUrl + "?action=list", { credentials: "same-origin", cache: "no-store" })
            .then(function(res) {
                if (!res.ok) throw new Error("HTTP " + res.status);
                return res.json();
            })
            .then(function(data) {
                if (data.status !== "success") {
                    throw new Error(data.message || "Error al consultar decks comerciales.");
                }
                allDocs = Array.isArray(data.documentos) ? data.documentos : [];
                var elTot = document.getElementById("kpiTotalDecks");
                var elPdf = document.getElementById("kpiTotalPdf");
                var elHtml = document.getElementById("kpiTotalHtml");
                if (elTot) elTot.textContent = String(data.total || 0);
                if (elPdf) elPdf.textContent = String(data.total_pdf || 0);
                if (elHtml) elHtml.textContent = String(data.total_html || 0);
                renderDocs();
            })
            .catch(function(err) {
                stateEl.classList.remove("d-none");
                gridEl.classList.add("d-none");
                stateEl.innerHTML =
                    '<div class="alert alert-danger rounded-4 d-inline-block px-4 py-3 mb-0">' +
                        '<i class="bi bi-shield-exclamation me-2"></i>' + escapeHtml(err.message || "No fue posible cargar el listado.") +
                    '</div>';
            });
    }

    document.querySelectorAll("[data-filter-fmt]").forEach(function(btn) {
        btn.addEventListener("click", function() {
            document.querySelectorAll("[data-filter-fmt]").forEach(function(b) { b.classList.remove("active"); });
            btn.classList.add("active");
            activeFmt = btn.dataset.filterFmt || "ALL";
            renderDocs();
        });
    });

    if (searchEl) searchEl.addEventListener("input", renderDocs);
    if (tierEl) tierEl.addEventListener("change", renderDocs);
    if (btnReload) btnReload.addEventListener("click", loadDecks);

    loadDecks();
})();
</script>
JS

    print <<HTML;
</body>
</html>
HTML

    render_bottom_nav('deck_comercial');
    exit;
}

print <<HTML;
        <!-- TOPBAR -->
        <header class="bg-medentia-gradient text-white p-4 shadow-sm crm-topbar-hero">
            <div class="d-flex justify-content-between align-items-center">
                <div>
                    <h2 class="fw-black mb-0"><i class="bi bi-briefcase-fill me-2"></i>CRM Ventas Corporativo</h2>
                    <p class="text-white-50 small mb-0 mt-1">Gestión de Nuevas Organizaciones y Licencias</p>
                </div>
                <div>
                    <button type="button" class="btn btn-blue-deep rounded-pill px-4 fw-bold shadow-sm" onclick="mostrarFormularioSaaS()">
                        <i class="bi bi-plus-circle me-2"></i><span>Registrar Organización</span>
                    </button>
                </div>
            </div>
        </header>

        <!-- CONTAINER -->
        <div class="container-fluid px-4 pb-5">
            <div class="row g-4" id="contenedorTarjetasPrincipales">
                
                <div class="col-12">
                    <!-- Pestañas de Navegación -->
                    <ul class="nav nav-pills mb-4 gap-2" id="orgTabs" role="tablist">
                        <li class="nav-item" role="presentation">
                            <button class="nav-link btn btn-blue-deep active rounded-pill px-4 fw-bold shadow-sm text-white" id="activas-tab" data-bs-toggle="pill" data-bs-target="#tab-activas" type="button" role="tab" aria-controls="tab-activas" aria-selected="true">
                                <i class="bi bi-building-check me-2"></i>Organizaciones Activas
                            </button>
                        </li>
                        <li class="nav-item" role="presentation">
                            <button class="nav-link btn btn-light rounded-pill px-4 fw-bold shadow-sm position-relative text-dark" id="inactivas-tab" data-bs-toggle="pill" data-bs-target="#tab-inactivas" type="button" role="tab" aria-controls="tab-inactivas" aria-selected="false">
                                <i class="bi bi-building-x me-2"></i>Inactivas / Papelera
HTML
if (@orgs_inactivas) {
    my $count = scalar(@orgs_inactivas);
    print qq|                        <span class="position-absolute top-0 start-100 translate-middle badge rounded-pill bg-danger" style="z-index:10;">$count</span>\n|;
}
print <<HTML;
                            </button>
                        </li>
                    </ul>

                    <div class="tab-content" id="orgTabsContent">
                        <!-- PANEL: ACTIVAS -->
                        <div class="tab-pane fade show active" id="tab-activas" role="tabpanel" aria-labelledby="activas-tab">
                            <div class="card card-medentia-aura border-0 shadow-sm rounded-4">
                                <div class="card-body p-4">
                                    <div class="table-responsive">
                                        <table class="table table-hover align-middle mb-0" id="tablaOrganizaciones">
                                            <thead class="table-light">
                                                <tr>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Clínica / Organización</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Inicio Suscripción</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Fin Suscripción</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Activo</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase text-center">Acciones</th>
                                                </tr>
                                            </thead>
                                            <tbody>
HTML

if (@orgs_activas) {
    foreach my $org (@orgs_activas) {
        my $badge_activo = '<span class="badge bg-success rounded-pill px-3 py-2"><i class="bi bi-check-circle me-1"></i>Activo</span>';
        my $rfc_text = $$org{rfc} ? $$org{rfc} : 'Sin RFC';

        print <<HTML;
                                                <tr>
                                                    <td>
                                                        <div class="d-flex align-items-center">
                                                            <div class="bg-primary bg-opacity-10 text-primary rounded-circle d-flex justify-content-center align-items-center fw-bold me-3" style="width: 40px; height: 40px;">
                                                                <i class="bi bi-building"></i>
                                                            </div>
                                                            <div>
                                                                <span class="fw-bold text-dark d-block">$$org{nombre}</span>
                                                                <span class="text-muted small">RFC: $rfc_text</span>
                                                            </div>
                                                        </div>
                                                    </td>
                                                    <td class="text-muted small fw-bold">$$org{fecha}</td>
                                                    <td class="text-muted small fw-bold">$$org{fecha_fin}</td>
                                                    <td>$badge_activo</td>
                                                    <td class="text-center">
                                                        <button class="btn btn-sm btn-light text-primary rounded-pill me-1" onclick="editarOrganizacion('$$org{id}')" title="Editar"><i class="bi bi-pencil"></i></button>
                                                        <button class="btn btn-sm btn-light text-danger rounded-pill" onclick="borrarOrganizacion('$$org{id}')" title="Suspender"><i class="bi bi-trash"></i></button>
                                                    </td>
                                                </tr>
HTML
    }
} else {
    print <<HTML;
                                                <tr>
                                                    <td colspan="5" class="text-center py-5 text-muted">
                                                        <i class="bi bi-buildings display-4 d-block mb-3 text-black-50 opacity-50"></i>
                                                        <p class="mb-0 fw-bold fs-5">Sin organizaciones activas.</p>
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

                        <!-- PANEL: INACTIVAS -->
                        <div class="tab-pane fade" id="tab-inactivas" role="tabpanel" aria-labelledby="inactivas-tab">
                            <div class="card card-medentia-aura border-0 shadow-sm rounded-4">
                                <div class="card-body p-4">
                                    <div class="table-responsive">
                                        <table class="table table-hover align-middle mb-0" id="tablaOrganizacionesInactivas">
                                            <thead class="table-light">
                                                <tr>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Clínica / Organización</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Inicio Suscripción</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase">Fin Suscripción</th>
                                                    <th class="small text-muted fw-bold border-0 text-uppercase text-center">Acciones</th>
                                                </tr>
                                            </thead>
                                            <tbody>
HTML

if (@orgs_inactivas) {
    foreach my $org (@orgs_inactivas) {
        my $rfc_text = $$org{rfc} ? $$org{rfc} : 'Sin RFC';

        print <<HTML;
                                                <tr>
                                                    <td>
                                                        <div class="d-flex align-items-center opacity-75">
                                                            <div class="bg-secondary bg-opacity-10 text-secondary rounded-circle d-flex justify-content-center align-items-center fw-bold me-3" style="width: 40px; height: 40px;">
                                                                <i class="bi bi-building-x"></i>
                                                            </div>
                                                            <div>
                                                                <span class="fw-bold text-muted d-block">$$org{nombre}</span>
                                                                <span class="text-muted small">RFC: $rfc_text</span>
                                                            </div>
                                                        </div>
                                                    </td>
                                                    <td class="text-muted small fw-bold">$$org{fecha}</td>
                                                    <td class="text-muted small fw-bold">$$org{fecha_fin}</td>
                                                    <td class="text-center">
                                                        <button class="btn btn-sm btn-light text-success rounded-pill me-1" onclick="reactivarOrganizacion('$$org{id}')" title="Reactivar"><i class="bi bi-arrow-counterclockwise"></i></button>
                                                        <button class="btn btn-sm btn-light text-danger rounded-pill" onclick="eliminarDefinitivoOrganizacion('$$org{id}')" title="Eliminar Permanentemente"><i class="bi bi-trash-fill"></i></button>
                                                    </td>
                                                </tr>
HTML
    }
} else {
    print <<HTML;
                                                <tr>
                                                    <td colspan="4" class="text-center py-5 text-muted">
                                                        <i class="bi bi-trash3 display-4 d-block mb-3 text-black-50 opacity-50"></i>
                                                        <p class="mb-0 fw-bold fs-5">La papelera está vacía.</p>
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

                    </div>
                </div>
            </div> <!-- Fin row g-4 contenedorTarjetasPrincipales -->

            <!-- CONTENEDOR FORMULARIO (Oculto por defecto) -->
            <div class="row d-none" id="contenedorFormularioSaaS">
                <div class="col-12">
                    <form id="form-alta-organizacion" class="w-100">
                        <input type="hidden" name="action" id="action_org" value="create">
                        <input type="hidden" name="id_org" id="id_org_edit" value="">
                        <div class="card border-0 shadow-sm rounded-4 mb-4 modal-diamond">
                            <div class="card-header border-0 text-white py-3 px-4 rounded-top-4 d-flex justify-content-between align-items-center" id="formHeader" style="background-color: var(--md-blue-deep) !important;">
                                <h4 class="fw-black mb-0" id="tituloSaaS"><i class="bi bi-building-add me-2"></i>Configurador SaaS - Nueva Organización</h4>
                                <button type="button" class="btn btn-sm btn-light rounded-pill fw-bold shadow-sm px-3" onclick="ocultarFormularioSaaS()">
                                    <i class="bi bi-arrow-left me-1"></i>Volver
                                </button>
                            </div>
                            <div class="card-body p-4 bg-light form-sdm-container">
                                <div class="row g-3">
                        <!-- A. Ubicación y Padrón Oficial (CLUES & Domicilio) -->
                        <div class="col-12">
                            <h6 class="fw-bold text-primary mb-2 border-bottom pb-2"><i class="bi bi-geo-alt-fill me-2"></i>Ubicación y Padrón Oficial (CLUES & Domicilio)</h6>
                        </div>
                        <div class="col-md-3">
                            <label class="form-label small fw-bold">Código Postal</label>
                            <div class="input-group input-group-sm">
                                <input type="text" class="form-control shadow-sm" id="saas_cp_org" name="cp_org" maxlength="5" placeholder="01000">
                                <button class="btn btn-outline-primary" type="button" id="btn_search_saas_cp"><i class="bi bi-search"></i></button>
                            </div>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Entidad Federativa</label>
                            <input type="text" class="form-control form-control-sm bg-light shadow-sm" id="saas_entidad_org" name="entidad_org" readonly placeholder="Entidad">
                        </div>
                        <div class="col-md-5">
                            <label class="form-label small fw-bold">Municipio o Alcaldía</label>
                            <input type="text" class="form-control form-control-sm bg-light shadow-sm" id="saas_municipio_org" name="municipio_org" readonly placeholder="Municipio">
                        </div>
                        <div class="col-md-6">
                            <label class="form-label small fw-bold">Colonia / Localidad</label>
                            <select class="form-select form-select-sm shadow-sm" id="saas_colonia_org" name="colonia_org">
                                <option value="">Ingrese C.P. para cargar colonias...</option>
                            </select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label small fw-bold text-primary"><i class="bi bi-hospital me-1"></i>Establecimiento Oficial (CLUES)</label>
                            <select class="form-select form-select-sm shadow-sm border-primary" id="saas_clues_org" name="clues_org" style="background-color: #f0f7ff;">
                                <option value="">Ninguno (Opcional)</option>
                            </select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label small fw-bold">Razón Social Institucional</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" id="saas_razon_org" name="razon_org" placeholder="Razón Social SA de CV / Pública">
                        </div>
                        <div class="col-md-6">
                            <label class="form-label small fw-bold">Dirección Completa (Calle y No.)</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" id="saas_dir_org" name="dir_org" placeholder="Av. Insurgentes Sur 123">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Teléfono de Oficina / Clínica</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" id="saas_tel_org" name="tel_org" placeholder="55 1234 5678">
                        </div>
                        <div class="col-md-2">
                            <label class="form-label small fw-bold">Extensión</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" id="saas_ext_org" name="ext_org" placeholder="0">
                        </div>

                        <!-- B. Entidad y Administrador -->
                        <div class="col-12 mt-4">
                            <h6 class="fw-bold text-primary mb-2 border-bottom pb-2"><i class="bi bi-building me-2"></i>Entidad y Administrador</h6>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Nombre Comercial</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" name="nombre_org" required placeholder="Clínicas Salud Total">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Naturaleza Jurídica</label>
                            <select class="form-select form-select-sm shadow-sm" name="naturaleza_juridica" required>
                                <option value="Privado">Privado</option>
                                <option value="Público">Público</option>
                                <option value="Mixto">Mixto</option>
                            </select>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">RFC Institucional (Opcional)</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" id="saas_rfc_org" name="rfc_org" placeholder="ABC123456T89">
                        </div>
                        
                        <!-- Dueño -->
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Nombre Administrador</label>
                            <input type="text" class="form-control form-control-sm shadow-sm" name="nombre_admin" required placeholder="Ej: Dr. Roberto Gómez">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Correo Electrónico (Login)</label>
                            <input type="email" class="form-control form-control-sm shadow-sm" name="correo_admin" required placeholder="admin\@clinica.com" autocomplete="username">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label small fw-bold">Contraseña Inicial</label>
                            <input type="password" class="form-control form-control-sm shadow-sm" id="input_clave_admin" name="clave_admin" required placeholder="••••••••" autocomplete="new-password">
                            <small class="text-muted d-none" id="hint_clave_admin" style="font-size: 0.7rem;">Dejar en blanco para mantener la actual.</small>
                        </div>

                        <!-- Perfil Médico para Consultorio Individual -->
                        <div class="col-12 d-none" id="bloqueMedicoConsultorio">
                            <div class="p-3 rounded-4 border bg-white shadow-sm" style="border-left: 5px solid #00C4C4 !important;">
                                <div class="d-flex align-items-center mb-2">
                                    <i class="bi bi-person-badge fs-5 text-teal me-2"></i>
                                    <h6 class="fw-bold text-dark mb-0">Perfil Profesional Médico (Consultorio Individual)</h6>
                                    <span class="badge bg-info-subtle text-teal ms-auto px-2 py-1 rounded-pill" style="font-size: 0.7rem;">Multirrol Automático</span>
                                </div>
                                <div class="row g-2">
                                    <div class="col-md-5">
                                        <label class="form-label small fw-bold">Especialidad Médica Principal</label>
                                        <select class="form-select form-select-sm shadow-sm" name="id_espe_admin" id="select_espe_admin">
                                            $html_opciones_especialidades
                                        </select>
                                    </div>
                                    <div class="col-md-4">
                                        <label class="form-label small fw-bold">Subespecialidad (Opcional)</label>
                                        <select class="form-select form-select-sm shadow-sm" name="id_subespe_admin" id="select_subespe_admin">
                                            <option value="0">General / Ninguna</option>
                                        </select>
                                    </div>
                                    <div class="col-md-3">
                                        <label class="form-label small fw-bold">Cédula Profesional</label>
                                        <input type="text" class="form-control form-control-sm shadow-sm" name="cedula_admin" id="input_cedula_admin" placeholder="Ej: 12345678">
                                    </div>
                                </div>
                                <small class="text-muted d-block mt-2" style="font-size: 0.72rem;">
                                    <i class="bi bi-info-circle me-1 text-primary"></i>En consultorios individuales, el Director funge simultáneamente como Administrador y Médico Tratante. Tendrá conmutador de perfil en 1 clic y su cédula oficial se imprimirá en recetas y consultas.
                                </small>
                            </div>
                        </div>

                        <!-- C. Operación -->
                        <div class="col-12 mt-4">
                            <h6 class="fw-bold text-primary mb-2 border-bottom pb-2"><i class="bi bi-diagram-3 me-2"></i>Operación y Reportes</h6>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label small fw-bold">Tipo de Organización</label>
                            <select class="form-select form-select-sm shadow-sm" name="tipo_organizacion" required>
                                <option value="Consultorio Individual">Consultorio Individual</option>
                                <option value="Consultorio Compartido">Consultorio Compartido</option>
                                <option value="Clínica" selected>Clínica</option>
                                <option value="Hospital">Hospital</option>
                                <option value="Cadena">Cadena</option>
                                <option value="Universidad">Universidad</option>
                                <option value="Gobierno">Gobierno</option>
                                <option value="Laboratorio">Laboratorio</option>
                                <option value="Imagenología">Imagenología</option>
                                <option value="Otro">Otro</option>
                            </select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label small fw-bold">¿Reporta a Institución Pública?</label>
                            <select class="form-select form-select-sm shadow-sm" id="selectReportaInstitucion" name="reporta_institucion" required>
                                <option value="No" selected>No</option>
                                <option value="Sí">Sí</option>
                            </select>
                        </div>
                        <div class="col-12 d-none" id="cajaInstituciones">
                            <div class="bg-white p-3 border rounded shadow-sm">
                                <label class="form-label small fw-bold text-muted mb-2">Seleccione Institución(es)</label>
                                <div class="d-flex flex-wrap gap-3">
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="SIS" id="inst1"><label class="form-check-label small" for="inst1">SIS</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="IMSS" id="inst2"><label class="form-check-label small" for="inst2">IMSS</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="ISSSTE" id="inst3"><label class="form-check-label small" for="inst3">ISSSTE</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="IMSS Bienestar" id="inst4"><label class="form-check-label small" for="inst4">IMSS Bienestar</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="Secretaría Estatal" id="inst5"><label class="form-check-label small" for="inst5">Secretaría Estatal</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="PEMEX" id="inst6"><label class="form-check-label small" for="inst6">PEMEX</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="SEDENA" id="inst7"><label class="form-check-label small" for="inst7">SEDENA</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="SEMAR" id="inst8"><label class="form-check-label small" for="inst8">SEMAR</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="Universidad" id="inst9"><label class="form-check-label small" for="inst9">Universidad</label></div>
                                    <div class="form-check m-0"><input class="form-check-input" type="checkbox" name="institucion[]" value="Otro" id="inst10"><label class="form-check-label small" for="inst10">Otro</label></div>
                                </div>
                            </div>
                        </div>

                        <!-- D. Capacidades -->
                        <div class="col-12 mt-4">
                            <h6 class="fw-bold text-primary mb-2 border-bottom pb-2"><i class="bi bi-box-seam me-2"></i>Capacidades SaaS Requeridas</h6>
                            <div class="row g-2 bg-white p-3 border rounded shadow-sm m-0">
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="pacientes_estado" value="1" id="saas_pacientes_estado"><label class="form-check-label small fw-bold text-primary" for="saas_pacientes_estado">Pacientes del Estado</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="portal_paciente" value="1" id="saas_portal_paciente"><label class="form-check-label small fw-bold text-primary" for="saas_portal_paciente">Portal del Paciente</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="maneja_hospitalizacion" value="1" id="saas_maneja_hospitalizacion"><label class="form-check-label small fw-bold text-primary" for="saas_maneja_hospitalizacion">Hospitalización</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Expediente Clínico" id="cap1"><label class="form-check-label small fw-bold text-primary" for="cap1">Expediente Clínico</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Agenda" id="cap2"><label class="form-check-label small fw-bold text-primary" for="cap2">Agenda</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Imagenología" id="cap3"><label class="form-check-label small fw-bold text-primary" for="cap3">Imagenología</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Inventario" id="cap4"><label class="form-check-label small fw-bold text-primary" for="cap4">Inventario</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Facturación" id="cap5"><label class="form-check-label small fw-bold text-primary" for="cap5">Facturación</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Telemedicina" id="cap6"><label class="form-check-label small fw-bold text-primary" for="cap6">Telemedicina</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="CRM" id="cap7"><label class="form-check-label small fw-bold text-primary" for="cap7">CRM</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Interoperabilidad SIS" id="cap8"><label class="form-check-label small fw-bold text-primary" for="cap8">Interop. SIS</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Interoperabilidad FHIR" id="cap9"><label class="form-check-label small fw-bold text-primary" for="cap9">Interop. FHIR</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="HL7" id="cap10"><label class="form-check-label small fw-bold text-primary" for="cap10">HL7</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="DICOM" id="cap11"><label class="form-check-label small fw-bold text-primary" for="cap11">DICOM</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Exportación CSV" id="cap12"><label class="form-check-label small fw-bold text-primary" for="cap12">Exportación CSV</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="API REST" id="cap13"><label class="form-check-label small fw-bold text-primary" for="cap13">API REST</label></div></div>
                                <div class="col-sm-4 col-6"><div class="form-check m-0"><input class="form-check-input" type="checkbox" name="capacidades[]" value="Renta de Espacios" id="cap14"><label class="form-check-label small fw-bold text-primary" for="cap14"><i class="bi bi-door-open-fill text-teal me-1"></i>Renta de Espacios</label></div></div>
                            </div>
                        </div>
                    </div>
                                </div>
                            </div>
                            <div class="card-footer border-0 p-4 bg-light rounded-bottom-4 text-end">
                                <button type="button" class="btn btn-light fw-bold px-4 me-2" onclick="ocultarFormularioSaaS()">Cancelar</button>
                                <button type="submit" class="btn btn-blue-deep rounded-pill px-5 fw-bold shadow-sm" id="btn-submit-org">
                                    <i class="bi bi-cloud-check-fill me-2"></i><span id="txt-submit-org">Desplegar Tenant y Enviar Accesos</span>
                                </button>
                            </div>
                        </div>
                    </form>
                </div>
            </div>
        </div> <!-- Fin container-fluid -->
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
<!-- Scripts y Librerías de DataTables -->
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<script src="https://cdn.datatables.net/1.13.7/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.7/js/dataTables.bootstrap5.min.js"></script>

<script src="https://cdn.jsdelivr.net/npm/sweetalert2\@11"></script>
HTML

print qq{<script type="application/json" id="crm_subespe_data">$subespe_json</script>\n};

print <<'JS';
<script>
    var dtOrganizaciones;
    var dtOrganizacionesInactivas;
    $(document).ready(function() {
        if ($('#tablaOrganizaciones').length && $('#tablaOrganizaciones tbody tr td').length > 1) {
            dtOrganizaciones = $('#tablaOrganizaciones').DataTable({
                destroy: true,
                language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
                dom: '<"p-3 d-flex justify-content-end align-items-center"f>rt<"p-3 d-flex justify-content-between align-items-center"i p>',
                ordering: true,
                order: [[1, 'desc']], // Por fecha inicio descendente
                paging: true
            });
        }

        if ($('#tablaOrganizacionesInactivas').length && $('#tablaOrganizacionesInactivas tbody tr td').length > 1) {
            dtOrganizacionesInactivas = $('#tablaOrganizacionesInactivas').DataTable({
                destroy: true,
                language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
                dom: '<"p-3 d-flex justify-content-end align-items-center"f>rt<"p-3 d-flex justify-content-between align-items-center"i p>',
                ordering: true,
                order: [[1, 'desc']], // Por fecha inicio descendente
                paging: true
            });
        }

        // Toggling styles on Tab Pills click dynamically
        $('button[data-bs-toggle="pill"]').on('shown.bs.tab', function (e) {
            $(e.target).removeClass('btn-light text-dark').addClass('btn-blue-deep text-white');
            $(e.relatedTarget).removeClass('btn-blue-deep text-white').addClass('btn-light text-dark');
        });

        // Búsqueda de CP y CLUES para Nueva Organización SaaS
        window.resolveSaaSLocation = function(cp, targetColonia, targetClues, isEditing = false) {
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
                    if(r.success) {
                        $('#saas_entidad_org').val(r.entidad || '');
                        $('#saas_municipio_org').val(r.municipio || '');
                        
                        let options = '<option value="">Seleccione colonia...</option>';
                        if(r.localidades && r.localidades.length > 0) {
                            r.localidades.forEach(function(loc) {
                                let sel = (loc === targetColonia) ? 'selected' : '';
                                options += '<option value="' + loc + '" ' + sel + '>' + loc + '</option>';
                            });
                        }
                        $('#saas_colonia_org').html(options);

                        let cluesOptions = '<option value="">Ninguno (Opcional)</option>';
                        if(r.establecimientos && r.establecimientos.length > 0) {
                            r.establecimientos.forEach(function(est) {
                                let sel = (est.id === targetClues) ? 'selected' : '';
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
            let cp = $(this).val().replace(/\\D/g, '');
            $(this).val(cp);
            if (cp.length === 5) {
                window.resolveSaaSLocation(cp);
            }
        });

        $(document).on('click', '#btn_search_saas_cp', function() {
            let cp = $('#saas_cp_org').val().replace(/\\D/g, '');
            if (cp.length === 5) {
                window.resolveSaaSLocation(cp);
            }
        });

        $(document).on('change', '#saas_clues_org', function() {
            let clues_id = $(this).val();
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
                        // 1. Nombre Comercial
                        if (r.nombre) {
                            $('input[name="nombre_org"]').val(r.nombre);
                        }
                        
                        // 2. Razón Social Institucional
                        if (r.comercial || r.nombre) {
                            $('#saas_razon_org').val(r.comercial || r.nombre);
                        }
                        
                        // 3. RFC Institucional
                        if (typeof r.rfc_clues !== 'undefined') {
                            $('#saas_rfc_org').val(r.rfc_clues);
                        }
                        
                        // 4. Teléfono
                        if (typeof r.telefono !== 'undefined') {
                            $('#saas_tel_org').val(r.telefono);
                        }
                        
                        // 5. Extensión
                        if (r.extension && r.extension !== '0' && r.extension.trim() !== '') {
                            $('#saas_ext_org').val(r.extension);
                        } else {
                            $('#saas_ext_org').val('0');
                        }

                        // 6. Dirección Completa
                        let dirParts = [];
                        if (r.vialidad) dirParts.push(r.vialidad);
                        if (r.num_ext && r.num_ext !== '0') dirParts.push('No. ' + r.num_ext);
                        if (r.asentamiento) dirParts.push(r.asentamiento);
                        if (dirParts.length > 0) {
                            $('#saas_dir_org').val(dirParts.join(', '));
                        }
                    }
                }
            });
        });
    });

    window.mostrarFormularioSaaS = function() {
        // Reset form for create
        document.getElementById('form-alta-organizacion').reset();
        document.getElementById('action_org').value = 'create';
        document.getElementById('id_org_edit').value = '';
        document.getElementById('tituloSaaS').innerHTML = '<i class="bi bi-building-add me-2"></i>Configurador SaaS - Nueva Organización';
        document.getElementById('txt-submit-org').innerText = 'Desplegar Tenant y Enviar Accesos';
        
        document.getElementById('input_clave_admin').required = true;
        document.getElementById('hint_clave_admin').classList.add('d-none');
        document.getElementById('cajaInstituciones').classList.add('d-none');
        
        const selEspe = document.getElementById('select_espe_admin');
        if (selEspe) { selEspe.value = '100'; updateSubespeOptions('100', '0'); }
        const inpCed = document.getElementById('input_cedula_admin');
        if (inpCed) inpCed.value = '';
        const bMed = document.getElementById('bloqueMedicoConsultorio');
        if (bMed) bMed.classList.add('d-none');
        
        document.getElementById('contenedorTarjetasPrincipales').classList.add('d-none');
        document.getElementById('contenedorFormularioSaaS').classList.remove('d-none');
    };

    window.ocultarFormularioSaaS = function() {
        document.getElementById('contenedorFormularioSaaS').classList.add('d-none');
        document.getElementById('contenedorTarjetasPrincipales').classList.remove('d-none');
    };

    window.editarOrganizacion = function(id) {
        Swal.fire({ title: 'Cargando datos...', allowOutsideClick: false, didOpen: () => { Swal.showLoading(); } });
        
        const fd = new FormData();
        fd.append('action', 'read');
        fd.append('id_org', id);
        
        fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
        .then(r => r.json())
        .then(data => {
            Swal.close();
            if(data.status === 'success') {
                const d = data.data;
                document.getElementById('form-alta-organizacion').reset();
                document.getElementById('action_org').value = 'update';
                document.getElementById('id_org_edit').value = id;
                document.getElementById('tituloSaaS').innerHTML = '<i class="bi bi-building-gear me-2"></i>Editar Organización';
                document.getElementById('txt-submit-org').innerText = 'Guardar Cambios';
                
                document.getElementById('input_clave_admin').required = false;
                document.getElementById('hint_clave_admin').classList.remove('d-none');
                
                // Set fields
                document.querySelector('input[name="nombre_org"]').value = d.nombre_org || '';
                document.querySelector('input[name="rfc_org"]').value = d.rfc_org || '';
                document.querySelector('select[name="naturaleza_juridica"]').value = d.naturaleza_juridica || 'Privado';
                document.querySelector('select[name="tipo_organizacion"]').value = d.tipo_organizacion || 'Clínica';
                document.querySelector('select[name="reporta_institucion"]').value = d.reporta_institucion || 'No';
                
                document.querySelector('input[name="nombre_admin"]').value = d.nombre_admin || '';
                document.querySelector('input[name="correo_admin"]').value = d.correo_admin || '';
                
                // Ubicación y CLUES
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
                
                // Instituciones box
                if(d.reporta_institucion === 'Sí') {
                    document.getElementById('cajaInstituciones').classList.remove('d-none');
                } else {
                    document.getElementById('cajaInstituciones').classList.add('d-none');
                }
                
                // Checkboxes
                const instChecks = document.querySelectorAll('input[name="institucion[]"]');
                instChecks.forEach(chk => chk.checked = d.instituciones.includes(chk.value));
                
                const capChecks = document.querySelectorAll('input[name="capacidades[]"]');
                capChecks.forEach(chk => chk.checked = d.capacidades.includes(chk.value));
                
                document.getElementById('saas_pacientes_estado').checked = (d.pacientes_estado === '1');
                document.getElementById('saas_portal_paciente').checked = (d.portal_paciente === '1' || typeof d.portal_paciente === 'undefined');
                document.getElementById('saas_maneja_hospitalizacion').checked = (d.maneja_hospitalizacion === '1');

                if (d.id_espe_admin) {
                    const selEspe = document.getElementById('select_espe_admin');
                    if (selEspe) {
                        selEspe.value = d.id_espe_admin;
                        updateSubespeOptions(d.id_espe_admin, d.id_subespe_admin);
                    }
                }
                if (d.cedula_admin) {
                    const inpCed = document.getElementById('input_cedula_admin');
                    if (inpCed) inpCed.value = d.cedula_admin;
                }

                const eventTipo = new Event('change');
                document.querySelector('select[name="tipo_organizacion"]').dispatchEvent(eventTipo);
                
                document.getElementById('contenedorTarjetasPrincipales').classList.add('d-none');
                document.getElementById('contenedorFormularioSaaS').classList.remove('d-none');
            } else {
                Swal.fire('Error', data.message, 'error');
            }
        }).catch(err => { Swal.fire('Error', 'Falla de red', 'error'); });
    };

    window.borrarOrganizacion = function(id) {
        Swal.fire({
            title: '¿Suspender Organización?',
            text: "La organización pasará a estado inactivo (Soft Delete).",
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#d33',
            confirmButtonText: 'Sí, suspender',
            cancelButtonText: 'Cancelar'
        }).then((result) => {
            if (result.isConfirmed) {
                const fd = new FormData();
                fd.append('action', 'remove');
                fd.append('id_org', id);
                
                fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(r => r.json())
                .then(data => {
                    if(data.status === 'success') {
                        Swal.fire('Suspendida', 'La organización ha sido desactivada.', 'success')
                        .then(() => location.reload());
                    } else {
                        Swal.fire('Error', data.message, 'error');
                    }
                }).catch(err => { Swal.fire('Error', 'Falla de red', 'error'); });
            }
        });
    };

    window.reactivarOrganizacion = function(id) {
        Swal.fire({
            title: '¿Reactivar Organización?',
            text: "La organización volverá a estar activa.",
            icon: 'question',
            showCancelButton: true,
            confirmButtonColor: '#28a745',
            confirmButtonText: 'Sí, reactivar',
            cancelButtonText: 'Cancelar'
        }).then((result) => {
            if (result.isConfirmed) {
                const fd = new FormData();
                fd.append('action', 'reactivate');
                fd.append('id_org', id);
                
                fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(r => r.json())
                .then(data => {
                    if(data.status === 'success') {
                        Swal.fire('Reactivada', 'La organización ha sido reactivada.', 'success')
                        .then(() => location.reload());
                    } else {
                        Swal.fire('Error', data.message, 'error');
                    }
                }).catch(err => { Swal.fire('Error', 'Falla de red', 'error'); });
            }
        });
    };

    window.eliminarDefinitivoOrganizacion = function(id) {
        Swal.fire({
            title: '¿Eliminar Definitivamente?',
            text: "Esta acción no se puede deshacer y borrará la organización por completo.",
            icon: 'error',
            showCancelButton: true,
            confirmButtonColor: '#dc3545',
            confirmButtonText: 'Sí, eliminar',
            cancelButtonText: 'Cancelar'
        }).then((result) => {
            if (result.isConfirmed) {
                const fd = new FormData();
                fd.append('action', 'delete_permanent');
                fd.append('id_org', id);
                
                fetch('../api/crud_organizaciones_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(r => r.json())
                .then(data => {
                    if(data.status === 'success') {
                        Swal.fire('Eliminada', 'La organización ha sido eliminada permanentemente.', 'success')
                        .then(() => location.reload());
                    } else {
                        Swal.fire('Error', data.message, 'error');
                    }
                }).catch(err => { Swal.fire('Error', 'Falla de red', 'error'); });
            }
        });
    };

    // Toggle Instituciones
    document.getElementById('selectReportaInstitucion').addEventListener('change', function() {
        if(this.value === 'Sí') {
            document.getElementById('cajaInstituciones').classList.remove('d-none');
        } else {
            document.getElementById('cajaInstituciones').classList.add('d-none');
        }
    });

    // Toggle Hospitalizacion y Perfil Médico
    document.querySelector('select[name="tipo_organizacion"]').addEventListener('change', function() {
        const val = this.value;
        const chk = document.getElementById('saas_maneja_hospitalizacion');
        const chkRenta = document.getElementById('cap14');
        const bMed = document.getElementById('bloqueMedicoConsultorio');
        if (val === 'Consultorio Individual') {
            chk.checked = false;
            chk.disabled = true;
            if (chkRenta) { chkRenta.checked = false; chkRenta.disabled = true; }
            if (bMed) bMed.classList.remove('d-none');
        } else if (val === 'Consultorio Compartido') {
            chk.checked = false;
            chk.disabled = true;
            if (chkRenta) { chkRenta.disabled = false; }
            if (bMed) bMed.classList.add('d-none');
        } else {
            chk.disabled = false;
            if (chkRenta) { chkRenta.disabled = false; }
            if (bMed) bMed.classList.add('d-none');
        }
    });

    // Manejo dinámico de subespecialidades
    const subespeCatalog = JSON.parse(document.getElementById('crm_subespe_data')?.textContent || '{}');
    window.updateSubespeOptions = function(idEspe, selectedSub) {
        const selectSub = document.getElementById('select_subespe_admin');
        if (!selectSub) return;
        selectSub.innerHTML = '<option value="0">General / Ninguna</option>';
        const list = subespeCatalog[idEspe] || [];
        list.forEach(function(s) {
            const opt = document.createElement('option');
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
        const fd = new FormData(this);
        const btn = document.getElementById('btn-submit-org');
        btn.disabled = true;
        btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Registrando...';
        
        console.log("Enviando formulario SaaS con los siguientes datos:");
        for (let [key, value] of fd.entries()) {
            console.log(key, ":", value);
        }

        fetch('../api/crud_organizaciones_api.pl', {
            method: 'POST',
            body: fd,
            credentials: 'same-origin'
        })
        .then(res => res.json())
        .then(data => {
            console.log("Respuesta del servidor al guardar/editar SaaS:", data);
            if (data.status === 'success') {
                const action = document.getElementById('action_org').value;
                Swal.fire({
                    icon: 'success',
                    title: action === 'create' ? '¡Organización Creada!' : '¡Cambios Guardados!',
                    text: action === 'create' ? 'El dueño ya puede iniciar sesión en OSPulso y configurar sus sucursales.' : 'Los datos se actualizaron correctamente.',
                    confirmButtonColor: '#18D1E6'
                }).then(() => location.reload());
            } else {
                Swal.fire('Error', data.message || 'Error desconocido.', 'error');
                btn.disabled = false;
                btn.innerHTML = 'Registrar Organización y Enviar Accesos';
            }
        })
        .catch(err => {
            console.error(err);
            Swal.fire('Error', 'Falla en la red al registrar la organización.', 'error');
            btn.disabled = false;
            btn.innerHTML = 'Registrar Organización y Enviar Accesos';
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
