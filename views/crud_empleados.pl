#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use CGI::Carp qw(fatalsToBrowser);
use File::Spec;
use FindBin;
use open qw(:std :utf8);

# --- CONFIGURACIÓN DE RUTAS ABSOLUTAS ---
use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');

my $sd = check_session();
my $q  = $sd->{q};

# Validar sesión
unless ($sd->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $usuario    = $sd->{usuario}    || '';
my $role       = $sd->{role}       || '';
my $id_medico  = $sd->{id_medico}  || '';
my $id_empresa = $sd->{id_empresa} // '';

# Seguridad Estricta RBAC
if ($role !~ /Recepcionista|Administrador/i) {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_acceso_denegado.pl');
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        titulo        => "Padrón de Empleados - Acceso Restringido",
        mensaje       => "La administración del padrón de empleados municipales está restringida a personal administrativo y de recepción autorizado.",
        rol_requerido => "Recepcionista / Administrador Organización"
    );
    exit;
}

# Resolver CLUES (parámetro GET o fallback automático desde dat/negocios.dat)
my $clues = $q->param('clues') || '';
$clues =~ s/[^A-Za-z0-9_-]//g;

if (!$clues) {
    my $negocios_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
    if (-e $negocios_file && open(my $fn, '<:raw', $negocios_file)) {
        while (my $ln = <$fn>) {
            chomp($ln);
            my @f = split(/\|/, $ln, -1);
            my $row_id = $f[0] // '';
            $row_id =~ s/\x00//g; $row_id =~ s/^\s+|\s+$//g;
            if ($row_id eq $id_empresa || ($id_empresa eq '0' && ($row_id eq '0' || $row_id eq ''))) {
                my $c_val = $f[18] // '';
                $c_val =~ s/\x00//g; $c_val =~ s/^\s+|\s+$//g;
                $clues = $c_val if $c_val;
                last;
            }
        }
        close($fn);
    }
    $clues =~ s/[^A-Za-z0-9_-]//g;
}

require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
my $rutas = $clues
    ? catalogo_org_utils::obtener_rutas_por_clue($clues)
    : catalogo_org_utils::obtener_rutas_catalogo($id_empresa);

sub esc_attr {
    my ($s) = @_;
    return '' unless defined $s;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    return $s;
}

# Cargar opciones de Municipios y Dependencias
my $opts_mun = "";
if ($rutas->{municipios} && -e $rutas->{municipios} && open(my $fh, '<:encoding(UTF-8)', $rutas->{municipios})) {
    my $header = <$fh>;
    while (my $ln = <$fh>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @f = split(/!/, $ln, -1);
        if (defined $f[0] && defined $f[1] && $f[0] ne '' && $f[0] !~ /^\$/) {
            my $id_m  = esc_attr($f[0]);
            my $nom_m = esc_attr($f[1]);
            $opts_mun .= qq{<option value="$id_m">$nom_m</option>\n};
        }
    }
    close($fh);
}

my $opts_dep_modal  = qq{<option value="">Selecciona dependencia...</option>\n};
my $opts_dep_filtro = qq{<option value="">Todas las Dependencias</option>\n};
my @deps_list;
if ($rutas->{dependencia} && -e $rutas->{dependencia} && open(my $fh, '<:encoding(UTF-8)', $rutas->{dependencia})) {
    my $header = <$fh>;
    while (my $ln = <$fh>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @f = split(/!/, $ln, -1);
        if (defined $f[0] && defined $f[1] && $f[0] ne '' && $f[0] !~ /^\$/) {
            my $id_d  = $f[0]; $id_d  =~ s/^\s+|\s+$//g;
            my $nom_d = $f[1]; $nom_d =~ s/^\s+|\s+$//g;
            push @deps_list, { id => $id_d, nombre => $nom_d };
        }
    }
    close($fh);
}
foreach my $d (sort { lc($a->{nombre}) cmp lc($b->{nombre}) } @deps_list) {
    my $id_e  = esc_attr($d->{id});
    my $nom_e = esc_attr($d->{nombre});
    $opts_dep_modal  .= qq{<option value="$id_e">$nom_e</option>\n};
    $opts_dep_filtro .= qq{<option value="$nom_e">$nom_e</option>\n};
}

my $clues_esc = esc_attr($clues);
my $role_esc  = esc_attr($role);

# 1. Cabecera Corporativa
print $q->header(-type => 'text/html', -charset => 'UTF-8');
render_header(
    usuario     => $usuario,
    role        => $role,
    titulo      => "Padrón de Empleados Municipales",
    skip_header => 1
);

print <<HTML;
<link rel="stylesheet" href="../css/ospulso_master_v2.css?v=$^T">
<link rel="stylesheet" href="../css/tabla_pacientes.css?v=$^T">
<link rel="stylesheet" href="../css/sdm_mobile_standards.css?v=1.1">
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/buttons/2.4.2/css/buttons.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/rowgroup/1.4.1/css/rowGroup.bootstrap5.min.css">
HTML

utils::sub_sidebar::render_sidebar(
    usuario       => $usuario,
    role          => $role,
    id_medico     => $id_medico,
    id_empresa    => $id_empresa,
    pagina_actual => 'crud_empleados'
);

print <<HTML;
<div id="empleadosConfig" class="d-none" data-clues="$clues_esc" data-user-role="$role_esc"></div>
<div class="content-wrapper container-mobile-flush p-1 p-md-3">
    <!-- BARRA DE HERRAMIENTAS EN DOS NIVELES (HOMOLOGADA CON PACIENTES Y AGENDAS) -->
    <header id="empleadosHeroHeader" class="agenda-header agenda-header-two-tier pacientes-header-two-tier mb-3">
        <!-- NIVEL 1 (CABECERA NAVY CONTEXTUAL + ACCIONES PRIORITARIAS) -->
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon">
                        <i class="bi bi-person-vcard-fill"></i>
                    </span>
                    <span>Padr&oacute;n de Empleados Municipales</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline" id="lbl_header_empleados_total">Cargando padr&oacute;n...</span>
                </div>

                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" onclick="abrirModalAlta()" class="btn-tier1-reservar" id="btn-nuevo-empleado" title="Registrar un nuevo empleado o beneficiario">
                        <i class="bi bi-person-plus-fill"></i>
                        <span>Nuevo Registro</span>
                    </button>
                    <a href="pacientes.pl" class="btn-tier1-config" id="btn-volver-pacientes" title="Regresar al Directorio de Pacientes">
                        <i class="bi bi-people-fill"></i>
                        <span>Directorio Pacientes</span>
                    </a>
                </div>
            </div>
        </div>

        <!-- NIVEL 2 (BANDEJA OPERATIVA BLANCA: FILTROS + DEPENDENCIA + RAMAS + BUSCADOR) -->
        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <!-- IZQUIERDA: CONMUTADOR DE RELACIÓN / ESTATUS -->
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="empleadosFiltroPills">
                            <button type="button" class="btn-view-toggle btn-pac-filter-pill active" data-filtro="todos" onclick="seleccionarFiltroEmp('todos', this)">
                                <span>Todos</span> <span class="pill-count" id="empCntTodos">0</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-filtro="empleados" onclick="seleccionarFiltroEmp('empleados', this)">
                                <span>Titulares</span> <span class="pill-count" id="empCntEmpleados">0</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-filtro="beneficiarios" onclick="seleccionarFiltroEmp('beneficiarios', this)">
                                <span>Beneficiarios</span> <span class="pill-count" id="empCntBeneficiarios">0</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-filtro="activos" onclick="seleccionarFiltroEmp('activos', this)">
                                <span>Activos</span> <span class="pill-count" id="empCntActivos">0</span>
                            </button>
                            <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-filtro="bajas" onclick="seleccionarFiltroEmp('bajas', this)">
                                <span>Bajas</span> <span class="pill-count" id="empCntBajas">0</span>
                            </button>
                        </div>
                    </div>

                    <!-- DERECHA: DEPENDENCIA, AGRUPAR POR RAMA Y BUSCADOR -->
                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="tier2-executive-select-btn tier2-dep-select" title="Filtrar por Dependencia Municipal">
                            <i class="bi bi-building text-teal"></i>
                            <select id="selFiltroDepEmp" class="form-select form-select-sm" onchange="aplicarFiltroDepEmp()">
                                $opts_dep_filtro
                            </select>
                        </div>

                        <button type="button" id="btnToggleAgruparRamaEmp" class="tier2-executive-select-btn btn-rama-toggle-tier2" onclick="toggleAgruparRamaEmp()" title="Agrupar tabla por Rama Familiar (Titular y Beneficiarios)">
                            <span class="d-flex align-items-center gap-1.5">
                                <i class="bi bi-diagram-3-fill text-teal"></i>
                                <span>Agrupar por Rama</span>
                            </span>
                        </button>

                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="empleadosBuscadorLocal" placeholder="No. emp, nombre, tel. o dep..." aria-label="Buscar empleado o beneficiario">
                        </div>
                    </div>
                </div>

                <!-- Chip contextual de Rama Familiar aislada -->
                <div id="chipFiltroRamaEmp" class="mt-2 pt-2 border-top border-light d-none align-items-center justify-content-between flex-wrap gap-2">
                    <span class="small fw-bold" style="color: var(--md-blue-deep, #0A2A66);">
                        <i class="bi bi-funnel-fill me-1" style="color: var(--md-teal-clinical, #19B7A5);"></i>
                        Filtrando Rama Familiar <span id="chipRamaEmpLabel" class="badge rounded-pill text-white ms-1" style="background: var(--md-blue-deep, #0A2A66);"></span>
                    </span>
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill px-3 py-0.5 fw-semibold" style="font-size:0.74rem;" onclick="limpiarFiltroRamaEmp()">
                        <i class="bi bi-x-lg me-1"></i>Ver todo el padr&oacute;n
                    </button>
                </div>
            </div>
        </div>
    </header>

    <!-- AVISO INFORMATIVO DE SINCRONIZACIÓN SSOT (MANTIENE CRUD OPERATIVO HASTA LUZ VERDE) -->
    <div class="alert border-0 shadow-xs mb-3 py-2 px-3 d-flex align-items-center justify-content-between flex-wrap gap-2" style="background: rgba(25, 183, 165, 0.08); border-left: 3px solid var(--md-teal-clinical, #19B7A5) !important; border-radius: 10px; font-size: 0.78rem; color: #0A2A66;">
        <div class="d-flex align-items-center gap-2">
            <i class="bi bi-arrow-repeat fs-6" style="color: var(--md-teal-clinical, #19B7A5);"></i>
            <span><strong>Sincronizaci&oacute;n activa con Expedientes:</strong> Los cambios realizados en el <b>Directorio de Pacientes</b> se proyectan autom&aacute;ticamente en este padr&oacute;n para Caja y Finanzas. Este m&oacute;dulo permanece operativo para consulta y mantenimiento transitorio.</span>
        </div>
        <a href="pacientes.pl" class="btn btn-sm rounded-pill fw-semibold px-3 py-0.5 text-white" style="background: var(--md-blue-deep, #0A2A66); font-size: 0.72rem;">
            <i class="bi bi-people-fill me-1"></i>Gestionar en Pacientes
        </a>
    </div>

    <!-- TARJETA PRINCIPAL DE TABLA (MISMA TIPOGRAFÍA Y CLASES QUE #tablaPacientes) -->
    <div class="card card-mobile-flush shadow-sm mb-4 pacientes-table-card">
        <div class="card-body p-2.5 p-md-3">
            <!-- Barra Documentada de Exportación (Copiar, Excel, PDF, Imprimir) + Badge CLUES -->
            <div class="directorio-export-bar">
                <div id="empleadosExportSlot" class="d-flex justify-content-center justify-content-md-start"></div>
                <div class="d-flex align-items-center gap-2 ms-auto">
                    <span class="badge rounded-pill px-3 py-1 fw-semibold" style="background: rgba(25, 183, 165, 0.12); color: #0f766e; font-size: 0.72rem;">
                        <i class="bi bi-hospital me-1"></i>CLUES: $clues_esc
                    </span>
                </div>
            </div>

            <div class="table-responsive">
                <table id="dtEmpleados" class="table table-diamond w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th class="py-2.5 border-top-0" style="width: 31%;">EMPLEADO / BENEFICIARIO</th>
                            <th class="py-2.5 border-top-0" style="width: 25%;">NO. EMP / ADSCRIPCI&Oacute;N</th>
                            <th class="py-2.5 border-top-0" style="width: 16%;">CONTACTO</th>
                            <th class="py-2.5 border-top-0" style="width: 12%;">ESTATUS / ALTA</th>
                            <th class="text-end py-2.5 border-top-0" style="width: 152px;">ACCIONES</th>
                            <th class="d-none">RAMA_GROUP</th>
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
<!-- MODAL CRUD EMPLEADO / BENEFICIARIO (ESTILO DIAMOND EDITION) -->
<div class="modal fade modal-diamond" id="modalEmpleado" tabindex="-1" aria-labelledby="modalTitle" aria-hidden="true" style="z-index: 105150 !important;">
    <div class="modal-dialog modal-lg modal-dialog-centered">
        <div class="modal-content border-0 shadow-lg">
            <form id="frmEmpleado" onsubmit="guardarEmpleado(event)">
                <div class="modal-header d-flex align-items-center justify-content-between" style="background-color: var(--md-blue-deep, #0A2A66) !important; border-bottom: 2px solid var(--md-teal-clinical, #19B7A5) !important; padding: 0.75rem 1.25rem !important;">
                    <div class="d-flex align-items-center gap-2.5">
                        <div class="modal-header-icon rounded-circle d-flex align-items-center justify-content-center" style="width: 32px; height: 32px; background: rgba(255, 255, 255, 0.16); border: 1px solid rgba(255, 255, 255, 0.25); color: #ffffff;">
                            <i class="bi bi-person-vcard-fill text-white" style="font-size: 1rem;"></i>
                        </div>
                        <h5 class="modal-title m-0 text-white" style="font-size: 0.95rem; font-weight: 600; letter-spacing: 0.3px;">
                            <span id="modalTitle" class="text-white">Nuevo Empleado / Beneficiario</span>
                        </h5>
                    </div>
                    <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>

                <div class="modal-body p-3 p-md-4">
                    <input type="hidden" id="iptAction" name="action" value="crear">
                    <input type="hidden" id="iptOriginalNum" name="original_num" value="">
                    <input type="hidden" id="iptOriginalName" name="original_name" value="">

                    <div class="row g-3">
                        <div class="col-md-4">
                            <label for="iptNumEmpleado" class="form-label-compact">N&uacute;m. Empleado <span class="text-danger">*</span></label>
                            <input type="number" min="1" class="form-control form-control-compact fw-bold" id="iptNumEmpleado" name="num_empleado" placeholder="Ej. 1042" required onblur="validarNumEmpleado()">
                            <div id="numFeedback" class="small mt-1 fw-semibold" style="font-size: 0.72rem;"></div>
                        </div>
                        <div class="col-md-8">
                            <label for="iptNombre" class="form-label-compact">Nombre Completo <span class="text-danger">*</span></label>
                            <input type="text" class="form-control form-control-compact" id="iptNombre" name="nombre" placeholder="Apellidos y nombre(s)..." required>
                        </div>

                        <div class="col-md-4">
                            <label for="iptRelacion" class="form-label-compact">Relaci&oacute;n <span class="text-danger">*</span></label>
                            <select class="form-select form-control-compact" id="iptRelacion" name="relacion" required>
                                <option value="Empleado">Empleado (Titular)</option>
                                <option value="Beneficiario">Beneficiario</option>
                            </select>
                        </div>
                        <div class="col-md-4">
                            <label for="iptMunicipio" class="form-label-compact">Municipio <span class="text-danger">*</span></label>
                            <select class="form-select form-control-compact" id="iptMunicipio" name="municipio" required>
                                $opts_mun
                            </select>
                        </div>
                        <div class="col-md-4">
                            <label for="iptDependencia" class="form-label-compact">Dependencia <span class="text-danger">*</span></label>
                            <select class="form-select form-control-compact" id="iptDependencia" name="dependencia" required>
                                $opts_dep_modal
                            </select>
                        </div>

                        <div class="col-md-4">
                            <label for="iptTelefono" class="form-label-compact">Tel&eacute;fono</label>
                            <input type="text" class="form-control form-control-compact" id="iptTelefono" name="telefono" placeholder="10 d&iacute;gitos...">
                        </div>
                        <div class="col-md-4">
                            <label for="iptEmail" class="form-label-compact">Correo Electr&oacute;nico</label>
                            <input type="email" class="form-control form-control-compact" id="iptEmail" name="email" placeholder="correo\@municipio.gob.mx">
                        </div>
                        <div class="col-md-4">
                            <label for="iptEstatus" class="form-label-compact">Estatus</label>
                            <select class="form-select form-control-compact" id="iptEstatus" name="estatus">
                                <option value="Activo">Activo</option>
                                <option value="Baja">Baja</option>
                            </select>
                        </div>
                    </div>
                </div>

                <div class="modal-footer border-top bg-light px-4 py-2.5 d-flex justify-content-between align-items-center">
                    <span class="small text-muted" style="font-size: 0.72rem;"><i class="bi bi-shield-check text-teal me-1"></i>Validaci&oacute;n autom&aacute;tica de titular &uacute;nico por rama</span>
                    <div class="d-flex align-items-center gap-2">
                        <button type="button" class="btn btn-light btn-compact border" data-bs-dismiss="modal">Cancelar</button>
                        <button type="submit" class="btn btn-teal-primary btn-compact" id="btnGuardar">
                            <i class="bi bi-check2-circle me-1"></i>Guardar Registro
                        </button>
                    </div>
                </div>
            </form>
        </div>
    </div>
</div>
HTML

print <<'JS';
<!-- Librerías DataTables 1.13.7 + RowGroup + Exportación (Mismo Stack que Pacientes) -->
<script src="https://cdn.datatables.net/1.13.7/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.7/js/dataTables.bootstrap5.min.js"></script>
<script src="https://cdn.datatables.net/rowgroup/1.4.1/js/dataTables.rowGroup.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/dataTables.buttons.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.bootstrap5.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jszip/3.10.1/jszip.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/pdfmake.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/vfs_fonts.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.html5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.print.min.js"></script>

<script>
(function() {
    var cfgEl = document.getElementById('empleadosConfig');
    var ds = cfgEl ? cfgEl.dataset : {};
    window.EMP_CLUES = ds.clues || '';
    window.EMP_USER_ROLE = ds.userRole || '';
})();

window.EMP_FILTROS = {
    estado: 'todos',
    dep: '',
    emp: '',
    agruparRama: false
};
window.dtEmpleadosInstance = null;
window.empDatosCache = [];
var validacionExitosa = true;

function escapeHtmlEmp(str) {
    if (str === null || str === undefined) return '';
    return String(str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#39;');
}

function normalizarTxtEmp(str) {
    if (!str) return '';
    return String(str)
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .trim();
}

function actualizarContadoresEmp(counts) {
    if (!counts) return;
    var setTxt = function(id, v) {
        var e = document.getElementById(id);
        if (e) e.textContent = Number(v || 0).toLocaleString('es-MX');
    };
    setTxt('empCntTodos', counts.todos);
    setTxt('empCntEmpleados', counts.empleados);
    setTxt('empCntBeneficiarios', counts.beneficiarios);
    setTxt('empCntActivos', counts.activos);
    setTxt('empCntBajas', counts.bajas);

    var headerBadge = document.getElementById('lbl_header_empleados_total');
    if (headerBadge) {
        var rFmt = Number(counts.ramas || 0).toLocaleString('es-MX');
        var tFmt = Number(counts.todos || 0).toLocaleString('es-MX');
        headerBadge.textContent = rFmt + ' Ramas · ' + tFmt + ' Registros';
    }
}

function seleccionarFiltroEmp(filtro, btnEl) {
    window.EMP_FILTROS.estado = filtro;
    window.EMP_FILTROS.emp = '';
    var chip = document.getElementById('chipFiltroRamaEmp');
    if (chip) { chip.classList.add('d-none'); chip.classList.remove('d-flex'); }

    document.querySelectorAll('#empleadosFiltroPills .btn-pac-filter-pill').forEach(function(b) {
        b.classList.remove('active');
    });
    if (btnEl) btnEl.classList.add('active');

    if (window.dtEmpleadosInstance) window.dtEmpleadosInstance.draw();
}

function aplicarFiltroDepEmp() {
    var sel = document.getElementById('selFiltroDepEmp');
    window.EMP_FILTROS.dep = sel ? sel.value : '';
    if (window.dtEmpleadosInstance) window.dtEmpleadosInstance.draw();
}

function toggleAgruparRamaEmp(forzarEstado) {
    var nuevo = (typeof forzarEstado === 'boolean') ? forzarEstado : !window.EMP_FILTROS.agruparRama;
    window.EMP_FILTROS.agruparRama = nuevo;
    var btn = document.getElementById('btnToggleAgruparRamaEmp');
    if (btn) btn.classList.toggle('active', nuevo);

    if (window.dtEmpleadosInstance && window.dtEmpleadosInstance.rowGroup) {
        window.dtEmpleadosInstance.rowGroup().enable(nuevo);
        window.dtEmpleadosInstance.draw();
    }
}

function filtrarPorRamaEmp(numEmp) {
    if (!numEmp) return;
    window.EMP_FILTROS.emp = String(numEmp);
    window.EMP_FILTROS.estado = 'todos';
    window.EMP_FILTROS.dep = '';
    var sel = document.getElementById('selFiltroDepEmp');
    if (sel) sel.value = '';

    document.querySelectorAll('#empleadosFiltroPills .btn-pac-filter-pill').forEach(function(b) {
        b.classList.remove('active');
    });
    var btnTodos = document.querySelector('#empleadosFiltroPills .btn-pac-filter-pill[data-filtro="todos"]');
    if (btnTodos) btnTodos.classList.add('active');

    var chip = document.getElementById('chipFiltroRamaEmp');
    var lbl  = document.getElementById('chipRamaEmpLabel');
    if (lbl) lbl.textContent = 'No. #' + numEmp;
    if (chip) { chip.classList.remove('d-none'); chip.classList.add('d-flex'); }

    toggleAgruparRamaEmp(true);
}

function limpiarFiltroRamaEmp() {
    window.EMP_FILTROS.emp = '';
    var chip = document.getElementById('chipFiltroRamaEmp');
    if (chip) { chip.classList.add('d-none'); chip.classList.remove('d-flex'); }
    toggleAgruparRamaEmp(false);
}

// Filtro compuesto (pills, dependencia, rama y buscador insensible a acentos)
$.fn.dataTable.ext.search.push(function(settings, data, dataIndex) {
    if (!settings || settings.nTable.id !== 'dtEmpleados') return true;
    var row = window.dtEmpleadosInstance ? window.dtEmpleadosInstance.row(dataIndex).data() : null;
    if (!row) return true;

    var f = window.EMP_FILTROS;
    if (f.emp && String(row.num_empleado) !== String(f.emp)) return false;

    if (f.estado === 'empleados' && !row.es_titular) return false;
    if (f.estado === 'beneficiarios' && row.es_titular) return false;
    if (f.estado === 'activos' && row.estatus !== 'Activo') return false;
    if (f.estado === 'bajas' && row.estatus !== 'Baja') return false;

    if (f.dep && normalizarTxtEmp(row.nombre_dependencia) !== normalizarTxtEmp(f.dep)) return false;

    var qInp = document.getElementById('empleadosBuscadorLocal');
    var qVal = qInp ? normalizarTxtEmp(qInp.value) : '';
    if (qVal) {
        var hay = normalizarTxtEmp(
            row.num_empleado + ' ' + row.nombre + ' ' + row.relacion + ' ' +
            row.nombre_dependencia + ' ' + row.telefono + ' ' + row.email + ' ' + row.titular_rama
        );
        if (hay.indexOf(qVal) === -1) return false;
    }
    return true;
});

$(document).ready(function() {
    var modalEl = document.getElementById('modalEmpleado');
    if (modalEl && modalEl.parentNode !== document.body) {
        document.body.appendChild(modalEl);
    }

    var colLabels = ['EMPLEADO / BENEFICIARIO', 'NO. EMP / ADSCRIPCIÓN', 'CONTACTO', 'ESTATUS / ALTA', 'ACCIONES'];
    var exportCols = [0, 1, 2, 3];

    var tabla = $('#dtEmpleados').DataTable({
        deferRender: true,
        processing: true,
        ordering: false,
        autoWidth: false,
        pageLength: 10,
        ajax: {
            url: '../api/crud_empleados_api.pl',
            type: 'GET',
            data: function() {
                return { action: 'list', clues: window.EMP_CLUES };
            },
            dataSrc: function(json) {
                if (json && json.counts) {
                    actualizarContadoresEmp(json.counts);
                }
                window.empDatosCache = (json && json.data) ? json.data : [];
                return window.empDatosCache;
            }
        },
        columns: [
            {
                data: null,
                render: function(row, type) {
                    if (type === 'export') return row.nombre || '';
                    var nomEsc = escapeHtmlEmp(row.nombre);
                    var sub = '';
                    if (row.es_titular) {
                        var cnt = Number(row.miembros_rama || 1);
                        sub = '<span class="pac-sub-line"><i class="bi bi-people me-1"></i>' + cnt + ' integrante(s) en rama</span>';
                    } else if (row.titular_rama) {
                        var titEsc = escapeHtmlEmp(row.titular_rama);
                        sub = '<span class="pac-sub-line" title="Titular: ' + titEsc + '"><i class="bi bi-diagram-2 me-1"></i>Titular: ' + titEsc + '</span>';
                    }
                    return '<div class="pac-identity"><span class="pac-name">' + nomEsc + '</span>' + sub + '</div>';
                }
            },
            {
                data: null,
                render: function(row, type) {
                    if (type === 'export') {
                        return '#' + (row.num_empleado || '') + ' | ' + (row.relacion || '') + ' | ' + (row.nombre_dependencia || '');
                    }
                    var numEsc = escapeHtmlEmp(row.num_empleado);
                    var depEsc = escapeHtmlEmp(row.nombre_dependencia || 'Sin dependencia');
                    var relBadge = row.es_titular
                        ? '<span class="badge rounded-pill badge-muni-titular">Empleado</span>'
                        : '<span class="badge rounded-pill badge-muni-benef">Beneficiario</span>';
                    return '<div class="pac-stack">'
                        + '<div class="d-flex align-items-center gap-1 flex-wrap">'
                        + '<span class="badge rounded-pill badge-muni-num">#' + numEsc + '</span>'
                        + relBadge
                        + '</div>'
                        + '<span class="pac-dep-line" title="' + depEsc + '"><i class="bi bi-building me-1"></i>' + depEsc + '</span>'
                        + '</div>';
                }
            },
            {
                data: null,
                render: function(row, type) {
                    if (type === 'export') {
                        var partsTxt = [];
                        if (row.telefono) partsTxt.push(row.telefono);
                        if (row.email) partsTxt.push(row.email);
                        return partsTxt.length ? partsTxt.join(' / ') : 'Sin contacto';
                    }
                    var htmlParts = [];
                    if (row.telefono) {
                        htmlParts.push('<span class="pac-meta-line"><i class="bi bi-telephone me-1 text-teal-muted"></i>' + escapeHtmlEmp(row.telefono) + '</span>');
                    }
                    if (row.email) {
                        var emEsc = escapeHtmlEmp(row.email);
                        htmlParts.push('<span class="pac-meta-line pac-email-trunc" title="' + emEsc + '"><i class="bi bi-envelope me-1 text-teal-muted"></i>' + emEsc + '</span>');
                    }
                    return htmlParts.length
                        ? '<div class="pac-stack">' + htmlParts.join('') + '</div>'
                        : '<span class="pac-meta-empty"><i class="bi bi-dash-circle me-1"></i>Sin contacto</span>';
                }
            },
            {
                data: null,
                render: function(row, type) {
                    if (type === 'export') {
                        return (row.estatus || '') + (row.fecha_alta ? ' (' + row.fecha_alta + ')' : '');
                    }
                    var badge = (row.estatus === 'Activo')
                        ? '<span class="badge rounded-pill badge-emp-activo"><i class="bi bi-check-circle-fill me-1"></i>Activo</span>'
                        : '<span class="badge rounded-pill badge-emp-baja"><i class="bi bi-x-circle-fill me-1"></i>Baja</span>';
                    var fechaHtml = row.fecha_alta
                        ? '<span class="pac-meta-line"><i class="bi bi-calendar3 me-1"></i>' + escapeHtmlEmp(row.fecha_alta) + '</span>'
                        : '';
                    return '<div class="pac-stack">' + badge + fechaHtml + '</div>';
                }
            },
            {
                data: null,
                className: 'text-end',
                render: function(row, type, full, meta) {
                    if (type === 'export') return '';
                    var idx = meta.row;
                    var numEsc = escapeHtmlEmp(row.num_empleado);
                    var btnAddBenef = row.es_titular
                        ? '<button type="button" class="pac-act-btn pac-act-add" onclick="abrirModalAltaBeneficiario(' + idx + ')" title="Agregar beneficiario a rama #' + numEsc + '"><i class="bi bi-person-plus"></i></button>'
                        : '';
                    return '<div class="pac-actions-wrap">'
                        + '<button type="button" class="pac-act-btn pac-act-rama" onclick="filtrarPorRamaEmp(\'' + numEsc + '\')" title="Ver rama familiar #' + numEsc + '"><i class="bi bi-diagram-3"></i></button>'
                        + btnAddBenef
                        + '<button type="button" class="pac-act-btn pac-act-edit" onclick="abrirModalEditarPorIdx(' + idx + ')" title="Editar registro"><i class="bi bi-pencil-square"></i></button>'
                        + '<button type="button" class="pac-act-btn pac-act-del" onclick="confirmarEliminarPorIdx(' + idx + ')" title="Eliminar registro"><i class="bi bi-trash"></i></button>'
                        + '</div>';
                }
            },
            {
                data: 'rama_group',
                visible: false,
                searchable: false
            }
        ],
        createdRow: function(row) {
            var cells = row.querySelectorAll('td');
            for (var i = 0; i < cells.length && i < colLabels.length; i++) {
                cells[i].setAttribute('data-label', colLabels[i]);
            }
        },
        rowGroup: {
            enable: false,
            dataSrc: 'rama_group',
            startRender: function(rows, group) {
                var parts = String(group || '').split('|');
                var numEmp = escapeHtmlEmp(parts[1] || '');
                var titNom = escapeHtmlEmp(parts[2] || 'Titular');
                var depNom = escapeHtmlEmp(parts[3] || '');
                var cntTot = escapeHtmlEmp(parts[4] || rows.count());
                var depBadge = depNom
                    ? ' <span class="text-muted fw-normal small ms-1">&middot; <i class="bi bi-building me-1"></i>' + depNom + '</span>'
                    : '';
                var html = '<div class="d-flex justify-content-between align-items-center flex-wrap gap-2">'
                    + '<div class="d-flex align-items-center flex-wrap gap-2">'
                    + '<span class="badge rounded-pill text-white fw-bold px-2.5" style="background: var(--md-blue-deep, #0A2A66); font-size:0.70rem;"><i class="bi bi-diagram-3-fill me-1"></i>Rama #' + numEmp + '</span>'
                    + '<span class="fw-bold small" style="color: var(--md-blue-deep, #0A2A66); font-size:0.78rem;">' + titNom + '</span>'
                    + depBadge
                    + '</div>'
                    + '<div class="d-flex align-items-center gap-2">'
                    + '<span class="badge rounded-pill fw-semibold" style="background: rgba(25, 183, 165, 0.16); color: #0f766e; font-size:0.68rem;">' + cntTot + ' integrante(s)</span>'
                    + '<button type="button" class="btn btn-sm btn-link p-0 text-decoration-none fw-bold" style="font-size:0.72rem; color: var(--md-blue-deep, #0A2A66);" onclick="filtrarPorRamaEmp(\'' + numEmp + '\')">Solo esta rama</button>'
                    + '</div></div>';
                return $('<tr/>').append('<td colspan="5">' + html + '</td>');
            }
        },
        language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
        dom: 'Brt<"pacientes-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
        buttons: {
            dom: {
                container: { className: 'dt-buttons export-toolbar' },
                button: { className: 'btn-export' }
            },
            buttons: [
                {
                    extend: 'copy',
                    text: '<i class="bi bi-clipboard"></i><span class="export-label d-none d-md-inline ms-1">Copiar</span>',
                    titleAttr: 'Copiar al portapapeles',
                    exportOptions: { columns: exportCols, orthogonal: 'export' }
                },
                {
                    extend: 'excel',
                    text: '<i class="bi bi-file-earmark-excel"></i><span class="export-label d-none d-md-inline ms-1">Excel</span>',
                    titleAttr: 'Exportar a Excel',
                    title: 'Hospital SDM',
                    messageTop: 'Módulo: Padrón de Empleados Municipales (CLUES: ' + window.EMP_CLUES + ')',
                    messageBottom: 'Aviso de confidencialidad: Este documento contiene información confidencial destinada únicamente al receptor autorizado.\r\nCódigo interno: SDM-PAD-EMP',
                    exportOptions: { columns: exportCols, orthogonal: 'export' },
                    customize: function(xlsx) {
                        var sheet = xlsx.xl.worksheets['sheet1.xml'];
                        $('row c[r^="A1"]', sheet).attr('s', '2');
                    }
                },
                {
                    extend: 'pdf',
                    text: '<i class="bi bi-file-earmark-pdf"></i><span class="export-label d-none d-md-inline ms-1">PDF</span>',
                    titleAttr: 'Exportar a PDF',
                    title: 'Hospital SDM',
                    messageTop: 'Módulo: Padrón de Empleados Municipales',
                    exportOptions: { columns: exportCols, orthogonal: 'export' },
                    customize: function(doc) {
                        doc.styles.tableHeader = { fillColor: '#0d1e3d', color: 'white', alignment: 'center', bold: true, fontSize: 9 };
                        doc.defaultStyle.fontSize = 8;

                        var tableIndex = -1;
                        for (var i = 0; i < doc.content.length; i++) {
                            if (doc.content[i].table) { tableIndex = i; break; }
                        }
                        if (tableIndex > -1) {
                            doc.content[tableIndex].table.widths = ['32%', '34%', '18%', '16%'];
                            doc.content[tableIndex].margin = [0, 10, 0, 10];
                            if (tableIndex > 0) doc.content.splice(0, tableIndex);
                        }

                        var now = new Date();
                        var jsDate = now.getDate().toString().padStart(2, '0') + '/' + (now.getMonth() + 1).toString().padStart(2, '0') + '/' + now.getFullYear();

                        doc['header'] = function() {
                            return {
                                columns: [
                                    { alignment: 'left', text: 'Hospital SDM\nMódulo: Padrón de Empleados Municipales (CLUES: ' + window.EMP_CLUES + ')\nFecha: ' + jsDate, margin: [20, 20], fontSize: 9, bold: true }
                                ]
                            };
                        };
                        doc.pageMargins = [20, 75, 20, 70];
                        doc['footer'] = function(page, pages) {
                            return {
                                columns: [
                                    { alignment: 'left', text: 'Aviso de confidencialidad: Este documento contiene información confidencial destinada únicamente al receptor autorizado.\nCódigo interno: SDM-PAD-EMP', fontSize: 7.5 },
                                    { alignment: 'right', text: 'Página ' + page.toString() + ' de ' + pages.toString(), fontSize: 8 }
                                ],
                                margin: [20, 10]
                            };
                        };
                    }
                },
                {
                    extend: 'print',
                    text: '<i class="bi bi-printer"></i><span class="export-label d-none d-md-inline ms-1">Imprimir</span>',
                    titleAttr: 'Imprimir listado',
                    title: '',
                    exportOptions: { columns: exportCols, orthogonal: 'export' },
                    customize: function(win) {
                        var now = new Date();
                        var jsDate = now.getDate().toString().padStart(2, '0') + '/' + (now.getMonth() + 1).toString().padStart(2, '0') + '/' + now.getFullYear();
                        $(win.document.body).css('font-family', 'Inter, sans-serif');
                        $(win.document.body).prepend(
                            '<div style="text-align:center; margin-bottom: 20px;">' +
                            '<h2>Hospital SDM</h2>' +
                            '<p><strong>Módulo:</strong> Padrón de Empleados Municipales (CLUES: ' + escapeHtmlEmp(window.EMP_CLUES) + ')<br>' +
                            '<strong>Fecha:</strong> ' + jsDate + '</p>' +
                            '</div><hr>'
                        );
                        $(win.document.body).append(
                            '<hr><div style="font-size: 0.8rem; text-align:center; margin-top: 20px;">' +
                            '<p><strong>Aviso de confidencialidad:</strong> Este documento contiene información confidencial destinada únicamente al receptor autorizado.</p>' +
                            '<p><strong>Código interno:</strong> SDM-PAD-EMP</p>' +
                            '</div>'
                        );
                    }
                }
            ]
        },
        initComplete: function() {
            var api = this.api();
            var slot = document.getElementById('empleadosExportSlot');
            if (slot) {
                api.buttons().container().appendTo(slot);
            }
        }
    });

    window.dtEmpleadosInstance = tabla;

    var searchTimer = null;
    $('#empleadosBuscadorLocal').on('input', function() {
        clearTimeout(searchTimer);
        searchTimer = setTimeout(function() {
            tabla.draw();
        }, 180);
    });
});

function abrirModalAlta() {
    $('#frmEmpleado')[0].reset();
    $('#iptAction').val('crear');
    $('#iptOriginalNum').val('');
    $('#iptOriginalName').val('');
    $('#modalTitle').text('Nuevo Empleado / Beneficiario');
    $('#iptNumEmpleado').prop('readonly', false);
    $('#iptRelacion').val('Empleado').prop('disabled', false);
    $('#iptEstatus').val('Activo');
    $('#numFeedback').html('');
    validacionExitosa = false;
    bootstrap.Modal.getOrCreateInstance(document.getElementById('modalEmpleado')).show();
}

function abrirModalAltaBeneficiario(rowIdx) {
    var row = window.dtEmpleadosInstance ? window.dtEmpleadosInstance.row(rowIdx).data() : null;
    if (!row) return;
    $('#frmEmpleado')[0].reset();
    $('#iptAction').val('crear');
    $('#iptOriginalNum').val('');
    $('#iptOriginalName').val('');
    $('#modalTitle').text('Agregar Beneficiario a Rama #' + row.num_empleado);
    $('#iptNumEmpleado').val(row.num_empleado).prop('readonly', true);
    $('#iptRelacion').val('Beneficiario').prop('disabled', true);
    $('#iptMunicipio').val(row.id_municipio || '1');
    $('#iptDependencia').val(row.id_dependencia || '');
    $('#iptTelefono').val(row.telefono || '');
    $('#iptEstatus').val('Activo');
    $('#numFeedback').html('<span class="text-teal"><i class="bi bi-diagram-3-fill me-1"></i>Titular: ' + escapeHtmlEmp(row.nombre) + '</span>');
    validacionExitosa = true;
    bootstrap.Modal.getOrCreateInstance(document.getElementById('modalEmpleado')).show();
}

function abrirModalEditarPorIdx(rowIdx) {
    var row = window.dtEmpleadosInstance ? window.dtEmpleadosInstance.row(rowIdx).data() : null;
    if (!row) return;
    $('#frmEmpleado')[0].reset();
    $('#iptAction').val('editar');
    $('#iptOriginalNum').val(row.num_empleado);
    $('#iptOriginalName').val(row.nombre);
    $('#modalTitle').text('Editar Registro — Rama #' + row.num_empleado);

    $('#iptNumEmpleado').val(row.num_empleado).prop('readonly', false);
    $('#iptNombre').val(row.nombre);
    $('#iptRelacion').val(row.relacion).prop('disabled', false);
    $('#iptMunicipio').val(row.id_municipio);
    $('#iptDependencia').val(row.id_dependencia);
    $('#iptTelefono').val(row.telefono);
    $('#iptEmail').val(row.email || '');
    $('#iptEstatus').val(row.estatus);
    $('#numFeedback').html('');
    validacionExitosa = true;
    bootstrap.Modal.getOrCreateInstance(document.getElementById('modalEmpleado')).show();
}

async function validarNumEmpleado() {
    if ($('#iptAction').val() === 'editar') return;
    var num = $('#iptNumEmpleado').val().trim();
    if (!num) { validacionExitosa = false; return; }
    if (/^0+$/.test(num)) {
        $('#numFeedback').html('<span class="text-danger"><i class="bi bi-exclamation-octagon me-1"></i>Número de empleado inválido (0000).</span>');
        validacionExitosa = false;
        return;
    }

    try {
        var req = await fetch('../api/crud_empleados_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams({ action: 'check_num', clues: window.EMP_CLUES, num_empleado: num })
        });
        var res = await req.json();
        if (res.exists) {
            var titInfo = res.titular_nombre ? ' (' + escapeHtmlEmp(res.titular_nombre) + ')' : '';
            $('#numFeedback').html('<span class="text-warning-emphasis"><i class="bi bi-info-circle-fill me-1"></i>Titular existente' + titInfo + '. Se registrará como Beneficiario.</span>');
            $('#iptRelacion').val('Beneficiario').prop('disabled', true);
            if (res.id_municipio && !$('#iptMunicipio').val()) $('#iptMunicipio').val(res.id_municipio);
            if (res.id_dependencia && !$('#iptDependencia').val()) $('#iptDependencia').val(res.id_dependencia);
            validacionExitosa = true;
        } else {
            $('#numFeedback').html('<span class="text-success"><i class="bi bi-check-circle-fill me-1"></i>Número disponible. Alta de Titular (Empleado).</span>');
            $('#iptRelacion').val('Empleado').prop('disabled', false);
            validacionExitosa = true;
        }
    } catch (e) {
        validacionExitosa = false;
    }
}

async function guardarEmpleado(e) {
    e.preventDefault();
    if (!validacionExitosa && $('#iptAction').val() === 'crear') {
        await validarNumEmpleado();
        if (!validacionExitosa) return;
    }

    $('#iptRelacion').prop('disabled', false);
    var form = new URLSearchParams(new FormData(e.target));
    form.append('clues', window.EMP_CLUES);

    $('#btnGuardar').prop('disabled', true).html('<span class="spinner-border spinner-border-sm me-1"></span>Guardando...');
    try {
        var req = await fetch('../api/crud_empleados_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: form
        });
        var res = await req.json();
        if (res.ok) {
            bootstrap.Modal.getOrCreateInstance(document.getElementById('modalEmpleado')).hide();
            if (window.dtEmpleadosInstance) window.dtEmpleadosInstance.ajax.reload(null, false);
            Swal.fire({
                toast: true,
                position: 'top-end',
                icon: 'success',
                title: res.msg || 'Registro guardado exitosamente',
                showConfirmButton: false,
                timer: 3000
            });
        } else {
            Swal.fire('No se pudo guardar', res.error || 'Error al guardar el registro.', 'warning');
        }
    } catch (err) {
        Swal.fire('Error de conexión', 'No fue posible comunicarse con el servidor.', 'error');
    } finally {
        $('#btnGuardar').prop('disabled', false).html('<i class="bi bi-check2-circle me-1"></i>Guardar Registro');
    }
}

async function ejecutarEliminacionEmpleado(row, modo) {
    try {
        var req = await fetch('../api/crud_empleados_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams({
                action: 'eliminar',
                clues: window.EMP_CLUES,
                num_empleado: row.num_empleado,
                nombre: row.nombre,
                relacion: row.relacion,
                modo: modo
            })
        });
        var res = await req.json();
        if (res.ok) {
            if (window.dtEmpleadosInstance) window.dtEmpleadosInstance.ajax.reload(null, false);
            Swal.fire({
                toast: true,
                position: 'top-end',
                icon: 'success',
                title: modo === 'rama' ? 'Rama eliminada' : 'Registro eliminado',
                text: res.msg || '',
                showConfirmButton: false,
                timer: 3500
            });
        } else {
            Swal.fire('Error', res.error || 'No se pudo eliminar el registro.', 'error');
        }
    } catch (err) {
        Swal.fire('Error de conexión', 'No fue posible eliminar el registro.', 'error');
    }
}

async function confirmarEliminarPorIdx(rowIdx) {
    var row = window.dtEmpleadosInstance ? window.dtEmpleadosInstance.row(rowIdx).data() : null;
    if (!row) return;

    var nomEsc = escapeHtmlEmp(row.nombre);
    var numEsc = escapeHtmlEmp(row.num_empleado);

    // Si es Titular ("Empleado"), inspeccionar la rama para ofrecer borrar toda la rama o solo el titular
    if (row.es_titular) {
        var beneficiarios = [];
        try {
            var req = await fetch('../api/crud_empleados_api.pl', {
                method: 'POST',
                headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                body: new URLSearchParams({
                    action: 'inspeccionar_rama',
                    clues: window.EMP_CLUES,
                    num_empleado: row.num_empleado
                })
            });
            var info = await req.json();
            if (info && info.ok && Array.isArray(info.beneficiarios)) {
                beneficiarios = info.beneficiarios;
            }
        } catch (e) {
            beneficiarios = [];
        }

        if (beneficiarios.length > 0) {
            var listaBen = '<ul class="mb-0 ps-3 small">';
            beneficiarios.forEach(function(b) {
                listaBen += '<li><b>' + escapeHtmlEmp(b.nombre) + '</b> <span class="text-muted">(' + escapeHtmlEmp(b.relacion) + ')</span></li>';
            });
            listaBen += '</ul>';
            var totalRama = beneficiarios.length + 1;

            var result = await Swal.fire({
                title: '¿Eliminar titular o toda la rama #' + numEsc + '?',
                html: '<div class="text-start small">'
                    + '<p class="mb-2"><b>' + nomEsc + '</b> es el <b>Empleado Titular</b> de la rama <b>#' + numEsc + '</b> y tiene <b>' + beneficiarios.length + ' beneficiario(s)</b> asociados:</p>'
                    + '<div class="alert alert-warning border-warning-subtle py-2 px-3 mb-2" style="max-height: 150px; overflow-y: auto; font-size: 0.78rem;">'
                    + listaBen
                    + '</div>'
                    + '<p class="text-muted mb-0" style="font-size: 0.76rem;">Elige si deseas <b>eliminar toda la rama familiar</b> (' + totalRama + ' registros) o <b>solo al titular</b>.</p>'
                    + '</div>',
                icon: 'warning',
                showCancelButton: true,
                showDenyButton: true,
                confirmButtonColor: '#dc2626',
                denyButtonColor: '#0A2A66',
                cancelButtonColor: '#64748b',
                confirmButtonText: '<i class="bi bi-trash3-fill me-1"></i> Borrar toda la rama (' + totalRama + ')',
                denyButtonText: '<i class="bi bi-person-dash me-1"></i> Solo eliminar titular',
                cancelButtonText: 'Cancelar',
                customClass: { popup: 'rounded-4 shadow-lg' }
            });

            if (result.isConfirmed) {
                await ejecutarEliminacionEmpleado(row, 'rama');
            } else if (result.isDenied) {
                await ejecutarEliminacionEmpleado(row, 'registro');
            }
            return;
        }

        // Empleado titular sin beneficiarios
        var resSolo = await Swal.fire({
            title: '¿Eliminar empleado titular?',
            html: '<div class="text-start small">Se eliminará el registro de <b>' + nomEsc + '</b> (Rama <b>#' + numEsc + '</b>, sin beneficiarios asociados) del padrón municipal.</div>',
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#dc2626',
            cancelButtonColor: '#64748b',
            confirmButtonText: '<i class="bi bi-trash3 me-1"></i> Sí, eliminar',
            cancelButtonText: 'Cancelar',
            customClass: { popup: 'rounded-4 shadow-lg' }
        });
        if (resSolo.isConfirmed) {
            await ejecutarEliminacionEmpleado(row, 'registro');
        }
        return;
    }

    // Caso Beneficiario: confirmación individual
    var resBen = await Swal.fire({
        title: '¿Eliminar beneficiario?',
        html: '<div class="text-start small">Se eliminará únicamente a <b>' + nomEsc + '</b> (<b>Beneficiario</b> de la rama <b>#' + numEsc + '</b>). El titular y demás integrantes permanecerán sin cambios.</div>',
        icon: 'warning',
        showCancelButton: true,
        confirmButtonColor: '#dc2626',
        cancelButtonColor: '#64748b',
        confirmButtonText: '<i class="bi bi-trash3 me-1"></i> Sí, eliminar beneficiario',
        cancelButtonText: 'Cancelar',
        customClass: { popup: 'rounded-4 shadow-lg' }
    });
    if (resBen.isConfirmed) {
        await ejecutarEliminacionEmpleado(row, 'registro');
    }
}
</script>
JS

render_bottom_nav(role => $role, pagina_actual => 'crud_empleados');
print "</body></html>\n";
1;
