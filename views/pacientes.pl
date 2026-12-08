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

# --- CONFIGURACIÓN DE RUTAS ABSOLUTAS (Protocolo 11.1) ---
use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');

use utils::audit_manager qw(log_audit);
use utils::db_manager qw(leer_tabla eliminar_registro);

my $sd = check_session();
my $q  = $sd->{q};

# Validar sesión
unless ($sd->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $usuario   = $sd->{usuario};
my $role      = $sd->{role};

# Seguridad Estricta RBAC / Privacidad Multi-Tenant
if ($role =~ /Administrador Global/i) {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_acceso_denegado.pl');
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    render_acceso_denegado(
        q             => $q,
        usuario       => $usuario,
        role          => $role,
        titulo        => "Pacientes - Acceso Restringido",
        mensaje       => "Por políticas de privacidad multi-tenant y confidencialidad médica (NOM-004), el Administrador Global no tiene acceso al padrón de pacientes de las organizaciones.",
        rol_requerido => "Médico / Recepcionista / Administrador Organización"
    );
    exit;
}

my $id_medico = $sd->{id_medico} || '';
my $archivo_pacientes = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');

# Bloqueo de borrado directo por GET (toda baja/archivo pasa por api/eliminar_paciente_api.pl con auditoría NOM-004)
if ($q->param('delete_id')) {
    print $q->redirect('pacientes.pl');
    exit;
}

# 1. Cabecera Corporativa
print $q->header(-type => 'text/html', -charset => 'UTF-8');
render_header(
    usuario     => $usuario, 
    role        => $role, 
    titulo      => "Directorio Clínico",
    skip_header => 1
);

my $regs = leer_tabla($archivo_pacientes, '\|');
my @list;
if ($regs) {
    foreach my $r (@$regs) {
        next if @$r < 6;
        # Extraer Tenant del Paciente (Indice 13)
        my $tenant_pac = $r->[13] // '';
        my ($org_pac, $suc_pac) = split(/:/, $tenant_pac);
        
        my $mi_org = $sd->{id_empresa} || 'X';
        my $mi_sucursal = $sd->{id_sucursal} // 0;
        my $es_mi_tenant = 0;
        
        # Administrador Global ve todo
        if ($role eq 'Administrador Global') {
            $es_mi_tenant = 1;
        } 
        # Administrador Organización / Soporte
        elsif ($role =~ /Administrador Organizacion|Soporte/i) {
            if ($org_pac && $org_pac eq $mi_org) {
                $es_mi_tenant = 1;
            } elsif (!$org_pac) {
                $es_mi_tenant = 1;
            }
        }
        # Médico / Asistente ve pacientes de su organización / sucursal
        elsif ($role =~ /Medico|Asistente|Recepcion/i) {
            if ($org_pac && $org_pac eq $mi_org) {
                if ($suc_pac eq $mi_sucursal || !$suc_pac || !$mi_sucursal) {
                    $es_mi_tenant = 1;
                }
            } elsif (!$org_pac) {
                $es_mi_tenant = 1;
            }
        }

        if ($es_mi_tenant) {
            push @list, { 
                id        => $r->[0], 
                nombre    => $r->[2], 
                curp      => $r->[4], 
                correo    => $r->[5],
                fecha_nac => $r->[6],
                sexo      => $r->[7],
                telefono  => $r->[12]
            };
        }
    }
}

# --- VERIFICAR SAAS CAPABILITIES (PACIENTES_ESTADO) Y CLUES ---
my $has_pacientes_estado = 0;
my $found_pacientes_estado = 0;
my $id_empresa = $sd->{id_empresa} // '';
my $org_clues = '';

my $negocios_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
if (-e $negocios_file && open(my $fn, '<:raw', $negocios_file)) {
    while(my $ln = <$fn>) {
        chomp($ln);
        my @f = split(/\|/, $ln, -1);
        my $row_id = $f[0] // '';
        $row_id =~ s/\x00//g; $row_id =~ s/^\s+|\s+$//g;
        if ($row_id eq $id_empresa || ($id_empresa eq '0' && ($row_id eq '0' || $row_id eq ''))) {
            my $c_val = $f[18] // '';
            $c_val =~ s/\x00//g; $c_val =~ s/^\s+|\s+$//g;
            $org_clues = $c_val if $c_val;
            last;
        }
    }
    close($fn);
}

my $config_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios_config.dat');
if (-e $config_file && open(my $cf, '<:utf8', $config_file)) {
    while (my $line = <$cf>) {
        $line =~ s/\r?\n$//;
        next if $line =~ /^#|^\s*$/;
        my ($biz_id, $key, $val) = split(/\|/, $line);
        next unless defined $biz_id && defined $key;
        $biz_id =~ s/^\s+|\s+$//g;
        $key    =~ s/^\s+|\s+$//g;
        $val    = defined($val) ? $val : '';
        $val    =~ s/^\s+|\s+$//g;
        if ($biz_id eq $id_empresa && $key eq 'PACIENTES_ESTADO') {
            $has_pacientes_estado = ($val eq '1') ? 1 : 0;
            $found_pacientes_estado = 1;
            last;
        }
    }
    close($cf);
}
if (!$found_pacientes_estado && ($id_empresa eq '0' || $id_empresa eq '') && length($org_clues)) {
    $has_pacientes_estado = 1;
}

print <<HTML;
<link rel="stylesheet" href="../css/ospulso_master_v2.css?v=$^T">
<link rel="stylesheet" href="../css/expediente_completo.css?v=3">
<link rel="stylesheet" href="../css/tabla_pacientes.css?v=$^T">
<link rel="stylesheet" href="../css/sdm_mobile_standards.css?v=1.1">
HTML

utils::sub_sidebar::render_sidebar(
    usuario => $usuario,
    role => $role,
    id_medico => $id_medico,
    pagina_actual => 'pacientes'
);

# Cargar catálogo de dependencias para el filtro (solo si PACIENTES_ESTADO = 1)
my $options_dep_html = qq{<option value="">Todas las Dependencias</option>\n};
if ($has_pacientes_estado && $org_clues ne '') {
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
    my $dep_file = catalogo_org_utils::obtener_rutas_por_clue($org_clues)->{dependencia};
    my %deps_unicas;
    if ($dep_file && -e $dep_file && open(my $dfh, '<:encoding(UTF-8)', $dep_file)) {
        while (my $dl = <$dfh>) {
            $dl =~ s/\r?\n$//;
            next if $dl =~ /^\s*$/;
            my @df = split /!/, $dl, -1;
            my $dn = $df[1] // '';
            $dn =~ s/^\s+|\s+$//g;
            $deps_unicas{$dn} = 1 if $dn ne '' && $dn !~ /^\$/;
        }
        close($dfh);
    }
    foreach my $dn (sort { lc($a) cmp lc($b) } keys %deps_unicas) {
        (my $dn_esc = $dn) =~ s/&/&amp;/g;
        $dn_esc =~ s/</&lt;/g; $dn_esc =~ s/>/&gt;/g; $dn_esc =~ s/"/&quot;/g;
        $options_dep_html .= qq{<option value="$dn_esc">$dn_esc</option>\n};
    }
}

my $kpi_avance_html = '';
my $thead_cols_html = '';

if ($has_pacientes_estado) {
    $kpi_avance_html = qq{
    <!-- MINI-TARJETA KPI AVANCE DE IMPORTACIÓN MUNICIPAL (ESTÁNDAR FINANZAS) -->
    <div id="kpiAvanceMunicipioCard" class="card card-mobile-flush border-0 shadow-sm mb-3" style="border-radius: 14px; background: #FFFFFF; border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;">
        <div class="card-body p-3 p-md-4">
            <div class="d-flex flex-column flex-lg-row justify-content-between align-items-lg-center gap-3">
                <div class="d-flex align-items-center gap-2.5">
                    <div class="rounded-circle d-flex align-items-center justify-content-center flex-shrink-0" style="width: 40px; height: 40px; background: rgba(25, 183, 165, 0.12);">
                        <i class="bi bi-diagram-3-fill fs-5" style="color: var(--md-teal-clinical, #19B7A5);"></i>
                    </div>
                    <div>
                        <h6 class="fw-bold plus-jakarta mb-0" style="color: var(--md-blue-deep, #0A2A66); font-size: 0.98rem;">Avance de Importaci&oacute;n &mdash; Padr&oacute;n Municipal</h6>
                        <p class="text-muted small mb-0" style="font-size: 0.74rem;" id="kpiAvanceSubtitulo">Recalculado din&aacute;micamente sobre el padr&oacute;n activo vigente</p>
                    </div>
                </div>
                <div class="row g-2 flex-grow-1 mx-lg-3" style="max-width: 620px;">
                    <div class="col-12 col-sm-6">
                        <div class="p-2 px-3 rounded-3 border bg-light h-100">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <span class="small fw-bold text-uppercase" style="font-size: 0.68rem; color: var(--md-blue-deep, #0A2A66);"><i class="bi bi-person-badge me-1"></i>Empleados (Ramas)</span>
                                <span class="badge rounded-pill fw-bold" id="kpiPctEmpleados" style="background: var(--md-blue-deep, #0A2A66); font-size: 0.72rem;">0.00%</span>
                            </div>
                            <div class="progress" style="height: 6px; border-radius: 99px; background: #e2e8f0;">
                                <div id="kpiBarEmpleados" class="progress-bar" role="progressbar" style="width: 0%; background: var(--md-blue-deep, #0A2A66); transition: width 0.4s ease;"></div>
                            </div>
                            <div class="d-flex justify-content-between mt-1 text-muted" style="font-size: 0.7rem;">
                                <span id="kpiCntEmpleados">0 / 0 ramas</span>
                                <span id="kpiPendEmpleados">0 pendientes</span>
                            </div>
                        </div>
                    </div>
                    <div class="col-12 col-sm-6">
                        <div class="p-2 px-3 rounded-3 border bg-light h-100">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <span class="small fw-bold text-uppercase" style="font-size: 0.68rem; color: #0f766e;"><i class="bi bi-people-fill me-1"></i>Total Registros</span>
                                <span class="badge rounded-pill fw-bold" id="kpiPctRegistros" style="background: var(--md-teal-clinical, #19B7A5); font-size: 0.72rem;">0.00%</span>
                            </div>
                            <div class="progress" style="height: 6px; border-radius: 99px; background: #e2e8f0;">
                                <div id="kpiBarRegistros" class="progress-bar" role="progressbar" style="width: 0%; background: var(--md-teal-clinical, #19B7A5); transition: width 0.4s ease;"></div>
                            </div>
                            <div class="d-flex justify-content-between mt-1 text-muted" style="font-size: 0.7rem;">
                                <span id="kpiCntRegistros">0 / 0 personas</span>
                                <span id="kpiPendRegistros">0 pendientes</span>
                            </div>
                        </div>
                    </div>
                </div>
                <div class="d-flex justify-content-end flex-shrink-0">
                    <button type="button" class="btn btn-sm text-white fw-bold rounded-pill px-3 py-2 shadow-sm d-flex align-items-center gap-1.5 btn-mobile-standard" style="background: var(--md-teal-clinical, #19B7A5);" onclick="abrirModalImportarEmpleadoPacientes()">
                        <i class="bi bi-diagram-3-fill"></i><span>Importar Rama</span>
                    </button>
                </div>
            </div>
        </div>
    </div>
    };

    $thead_cols_html = qq{
                        <th class="py-2.5 border-top-0" style="width: 31%;">PACIENTE</th>
                        <th class="py-2.5 border-top-0" style="width: 22%;">ORIGEN / ADSCRIPCI&Oacute;N</th>
                        <th class="py-2.5 border-top-0" style="width: 15%;">CONTACTO</th>
                        <th class="py-2.5 border-top-0" style="width: 14%;">F. NAC / SEXO</th>
                        <th class="text-end py-2.5 border-top-0" style="width: 148px;">ACCIONES</th>
                        <th class="d-none">RAMA_GROUP</th>
    };
} else {
    $thead_cols_html = qq{
                        <th class="py-2.5 border-top-0" style="width: 40%;">PACIENTE</th>
                        <th class="py-2.5 border-top-0" style="width: 24%;">CONTACTO</th>
                        <th class="py-2.5 border-top-0" style="width: 18%;">F. NAC / SEXO</th>
                        <th class="text-end py-2.5 border-top-0" style="width: 118px;">ACCIONES</th>
    };
}

my $search_placeholder = $has_pacientes_estado
    ? "Nombre, CURP, tel., No. empleado..."
    : "Buscar por nombre, CURP o teléfono...";
my $badge_tabla_label = $has_pacientes_estado ? "Privados + Padrón Municipal" : "Padrón Clínico";

# Botón condicional de acceso a edición de empleados del municipio (UI-RBAC: Recepcionista / Administrador + PACIENTES_ESTADO = 1)
my $clues_empleados_url = $org_clues || 'QTSMP000116';
$clues_empleados_url =~ s/[^A-Za-z0-9_-]//g;
my $btn_empleados_mun_html = '';
if ($has_pacientes_estado && $role =~ /Recepcionista|Administrador/i) {
    $btn_empleados_mun_html = qq{
                        <a href="crud_empleados.pl?clues=$clues_empleados_url" class="btn-tier1-config" id="btn-editar-empleados-mun" title="Administrar y editar padr&oacute;n de empleados del municipio">
                            <i class="bi bi-person-vcard-fill"></i>
                            <span>Empleados Municipio</span>
                        </a>
    };
}

# Controles operativos Nivel 2 (Homologados con Barra Two-Tier de Agendas)
my $tier2_origen_pills_html = '';
my $tier2_muni_controls_html = '';
my $tier2_chip_rama_html = '';

if ($has_pacientes_estado) {
    $tier2_origen_pills_html = qq{
                            <div class="tier2-view-group" role="group" id="pacientesOrigenPills">
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill active" data-origen="todos" onclick="seleccionarFiltroOrigen('todos', this)">
                                    <span>Todos</span> <span class="pill-count" id="pillCntTodos">0</span>
                                </button>
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-origen="privado" onclick="seleccionarFiltroOrigen('privado', this)">
                                    <span>Privados</span> <span class="pill-count" id="pillCntPrivados">0</span>
                                </button>
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-origen="municipio" onclick="seleccionarFiltroOrigen('municipio', this)">
                                    <span>Municipio</span> <span class="pill-count" id="pillCntMunicipio">0</span>
                                </button>
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-origen="incompleta" onclick="seleccionarFiltroOrigen('incompleta', this)">
                                    <span>Sin completar</span> <span class="pill-count" id="pillCntIncompletas">0</span>
                                </button>
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-origen="archivados" onclick="seleccionarFiltroOrigen('archivados', this)">
                                    <span>Archivados</span> <span class="pill-count" id="pillCntArchivados">0</span>
                                </button>
                            </div>
    };

    $tier2_muni_controls_html = qq{
                            <div class="tier2-executive-select-btn tier2-dep-select" title="Filtrar por Dependencia Municipal">
                                <i class="bi bi-building text-teal"></i>
                                <select id="selFiltroDependencia" class="form-select form-select-sm" onchange="aplicarFiltroDependencia()">
                                    $options_dep_html
                                </select>
                            </div>
                            <button type="button" id="btnToggleAgruparRama" class="tier2-executive-select-btn btn-rama-toggle-tier2" onclick="toggleAgruparPorRama()" title="Agrupar tabla por Rama Familiar (Titular y Beneficiarios)">
                                <span class="d-flex align-items-center gap-1.5">
                                    <i class="bi bi-diagram-3-fill text-teal"></i>
                                    <span>Agrupar por Rama</span>
                                </span>
                            </button>
    };

    $tier2_chip_rama_html = qq{
                    <div id="chipFiltroRamaActivo" class="mt-2 pt-2 border-top border-light d-none align-items-center justify-content-between flex-wrap gap-2">
                        <span class="small fw-bold" style="color: var(--md-blue-deep, #0A2A66);">
                            <i class="bi bi-funnel-fill me-1" style="color: var(--md-teal-clinical, #19B7A5);"></i>
                            Filtrando Rama Familiar <span id="chipRamaNumLabel" class="badge rounded-pill text-white ms-1" style="background: var(--md-blue-deep, #0A2A66);"></span>
                        </span>
                        <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill px-3 py-0.5 fw-semibold" style="font-size:0.74rem;" onclick="limpiarFiltroRama()">
                            <i class="bi bi-x-lg me-1"></i>Ver todo el directorio
                        </button>
                    </div>
    };
} else {
    $tier2_origen_pills_html = qq{
                            <div class="tier2-view-group" role="group" id="pacientesOrigenPills">
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill active" data-origen="todos" onclick="seleccionarFiltroOrigen('todos', this)">
                                    <span>Activos</span> <span class="pill-count" id="pillCntTodos">0</span>
                                </button>
                                <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-origen="archivados" onclick="seleccionarFiltroOrigen('archivados', this)">
                                    <span>Archivados</span> <span class="pill-count" id="pillCntArchivados">0</span>
                                </button>
                            </div>
    };
}

print <<HTML;
<div id="pacientesConfig" class="d-none" data-user-role="$role" data-has-pacientes-estado="$has_pacientes_estado" data-org-clues="$org_clues"></div>
<div class="content-wrapper container-mobile-flush p-1 p-md-3">
    <!-- BARRA DE HERRAMIENTAS EN DOS NIVELES (HOMOLOGADA CON SUITE DE AGENDAS) -->
    <header id="pacientesHeroHeader" class="agenda-header agenda-header-two-tier pacientes-header-two-tier mb-3">
        <!-- NIVEL 1 (CABECERA NAVY CONTEXTUAL + ACCIONES PRIORITARIAS) -->
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon">
                        <i class="bi bi-people-fill"></i>
                    </span>
                    <span>Directorio de Pacientes</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline" id="lbl_header_pacientes_total">$badge_tabla_label</span>
                </div>

                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    <button type="button" onclick="iniciarAltaPaciente()" class="btn-tier1-reservar" id="btn-nuevo-paciente" title="Agregar un nuevo paciente al directorio">
                        <i class="bi bi-person-plus-fill"></i>
                        <span>Agregar nuevo paciente</span>
                    </button>
                    $btn_empleados_mun_html
                </div>
            </div>
        </div>

        <!-- NIVEL 2 (BANDEJA OPERATIVA BLANCA: FILTROS + EXPORTACIÓN + DEPENDENCIA + RAMAS + BUSCADOR) -->
        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <!-- IZQUIERDA: CONMUTADOR DE ORIGEN / ESTATUS Y MENÚ COMPACTO EXPORTAR -->
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        $tier2_origen_pills_html

                        <!-- Menú Compacto Exportar (Mismo estándar Reportes & Export de Agendas) -->
                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle"
                                    type="button"
                                    id="dropdownPacientesExport"
                                    data-bs-toggle="dropdown"
                                    data-bs-display="static"
                                    aria-expanded="false"
                                    title="Exportar o imprimir listado de pacientes">
                                <span class="d-flex align-items-center gap-1.5">
                                    <i class="bi bi-file-earmark-bar-graph text-teal"></i>
                                    <span>Exportar</span>
                                </span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4" aria-labelledby="dropdownPacientesExport" style="min-width: 210px;">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1" style="font-size: 0.68rem; font-weight: 700; letter-spacing: 0.5px;">Exportaci&oacute;n de Directorio</div>
                                <button type="button" onclick="triggerPacientesExport(0)" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2">
                                    <i class="bi bi-clipboard text-primary"></i> Copiar al portapapeles
                                </button>
                                <button type="button" onclick="triggerPacientesExport(1)" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2">
                                    <i class="bi bi-file-earmark-excel text-success"></i> Exportar a Excel
                                </button>
                                <button type="button" onclick="triggerPacientesExport(2)" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2">
                                    <i class="bi bi-file-earmark-pdf text-danger"></i> Exportar a PDF
                                </button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" onclick="triggerPacientesExport(3)" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2">
                                    <i class="bi bi-printer-fill text-teal"></i> Imprimir Listado
                                </button>
                            </div>
                        </div>
                        <div id="pacientesExportSlot" class="d-none"></div>
                    </div>

                    <!-- DERECHA: SELECTORES EJECUTIVOS (DEPENDENCIA, AGRUPAR RAMA) Y BUSCADOR -->
                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        $tier2_muni_controls_html

                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="pacientesBuscadorLocal" placeholder="$search_placeholder" aria-label="Buscar paciente">
                        </div>
                    </div>
                </div>
                $tier2_chip_rama_html
            </div>
        </div>
    </header>

    $kpi_avance_html

    <!-- TARJETA PRINCIPAL DE TABLA -->
    <div class="card card-mobile-flush shadow-sm mb-4 pacientes-table-card">
        <div class="card-body p-2.5 p-md-3">
            <div class="table-responsive">
                <table id="tablaPacientes" class="table table-diamond w-100 m-0 border-0">
                    <thead>
                        <tr>
                            $thead_cols_html
                        </tr>
                    </thead>
                    <tbody class="border-0">
                    <!-- Los datos se inyectarán vía AJAX por DataTables -->
HTML

print <<'HTML';
                    </tbody>
                </table>
            </div>
        </div>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<'HTML';
<!-- Scripts y Librerías de Exportación (Regla 4.3) -->
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/buttons/2.4.2/css/buttons.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/rowgroup/1.4.1/css/rowGroup.bootstrap5.min.css">

<script src="https://cdn.datatables.net/1.13.7/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.7/js/dataTables.bootstrap5.min.js"></script>
<script src="https://cdn.datatables.net/rowgroup/1.4.1/js/dataTables.rowGroup.min.js"></script>

<!-- Librerías de exportación -->
<script src="https://cdn.datatables.net/buttons/2.4.2/js/dataTables.buttons.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.bootstrap5.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jszip/3.10.1/jszip.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/pdfmake.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/vfs_fonts.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.html5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.print.min.js"></script>

<!-- Modal de Resumen Blindado (Aislado de Stacking Context y con z-index 105150 superior a backdrop) -->
<div class="modal fade modal-diamond" id="expedienteModal" tabindex="-1" aria-labelledby="expedienteModalLabel" aria-hidden="true" style="z-index: 105150 !important;">
  <div class="modal-dialog modal-lg modal-dialog-centered">
    <div class="modal-content border-0 shadow-lg">
      <div class="modal-header">
        <h5 class="modal-title d-flex align-items-center" id="expedienteModalLabel">
            <i class="bi bi-person-lines-fill me-2" style="color: #00C4C4 !important;"></i> 
            <span id="modalHeaderTitle">Resumen de Expediente</span>
        </h5>
        <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close" onclick="if(window.cerrarModalExpediente) window.cerrarModalExpediente();"></button>
      </div>
      <div class="modal-body" id="expedienteContenido">
         <div class="text-center py-4 text-muted"><div class="spinner-border spinner-border-sm me-2 text-primary"></div>Cargando expediente...</div>
      </div>
    </div>
  </div>
</div>

<!-- Diagnóstico de Dispositivos y Polyfills para Tizen TV / WebView -->
<script>
    (function() {
        // 1. Detectar entorno de bajos recursos o TV
        var ua = navigator.userAgent || '';
        window.SDM_IS_LOW_MEM = /Tizen|SmartTV|Web0S|WebView|Xbox|Nintendo/i.test(ua);
        
        // 2. Captura global de errores (Capa 5 - Logs y Diagnóstico)
        window.onerror = function(message, source, lineno, colno, error) {
            console.error("[SDM Diagnostic] Crash detectado:", message, "en", source, "línea:", lineno);
            var contenido = document.getElementById('expedienteContenido');
            if (contenido && (contenido.innerHTML.indexOf('Cargando') > -1 || contenido.innerHTML.trim() === '')) {
                contenido.innerHTML = '<div class="alert alert-warning m-4 shadow-sm border-0">' +
                    '<h6 class="fw-bold mb-2"><i class="bi bi-exclamation-triangle-fill me-2"></i>Compatibilidad Limitada</h6>' +
                    '<p class="mb-0 small">El navegador de este dispositivo (Smart TV / WebView) experimentó un problema de memoria o falta de compatibilidad. Por favor intente recargar.</p>' +
                    '</div>';
            }
            return false;
        };
    })();
</script>

<!-- Scripts Específicos para Pacientes SPA -->
<script>
    (function() {
        var cfgEl = document.getElementById('pacientesConfig');
        var ds = cfgEl ? cfgEl.dataset : {};
        window.USER_ROLE = ds.userRole || '';
        window.HAS_PACIENTES_ESTADO = (ds.hasPacientesEstado === '1') ? 1 : 0;
        window.ORG_CLUES = ds.orgClues || '';
    })();
</script>
<script src="../js/pacientes_spa.js?v=20260707_0017"></script>
<script src="../js/cotizaciones_spa.js?v=20260711_0001"></script>

<script>
    window.PACIENTES_FILTROS = {
        origen: 'todos',
        dep: '',
        emp: '',
        agruparRama: false
    };
    window.tablaPacientesDT = null;

    function actualizarContadoresPills(counts) {
        if (!counts) return;
        const setTxt = (id, v) => { const e = document.getElementById(id); if (e) e.textContent = Number(v || 0).toLocaleString('es-MX'); };
        setTxt('pillCntTodos', counts.todos);
        setTxt('pillCntPrivados', counts.privados);
        setTxt('pillCntMunicipio', counts.municipio);
        setTxt('pillCntIncompletas', counts.incompletas);
        setTxt('pillCntArchivados', counts.archivados);
        const badgeHeader = document.getElementById('lbl_header_pacientes_total');
        if (badgeHeader) {
            const totalFmt = Number(counts.todos || 0).toLocaleString('es-MX');
            badgeHeader.textContent = totalFmt + ' Expedientes Activos';
        }
    }

    function triggerPacientesExport(btnIndex) {
        if (window.tablaPacientesDT && typeof window.tablaPacientesDT.button === 'function') {
            window.tablaPacientesDT.button(btnIndex).trigger();
        }
    }

    function seleccionarFiltroOrigen(origen, btnEl) {
        window.PACIENTES_FILTROS.origen = origen;
        window.PACIENTES_FILTROS.emp = '';
        const chip = document.getElementById('chipFiltroRamaActivo');
        if (chip) { chip.classList.add('d-none'); chip.classList.remove('d-flex'); }

        document.querySelectorAll('#pacientesOrigenPills .btn-pac-filter-pill').forEach(b => b.classList.remove('active'));
        if (btnEl) btnEl.classList.add('active');

        if (origen === 'privado') {
            const selDep = document.getElementById('selFiltroDependencia');
            if (selDep) selDep.value = '';
            window.PACIENTES_FILTROS.dep = '';
        }

        if (window.tablaPacientesDT) window.tablaPacientesDT.ajax.reload();
    }

    function aplicarFiltroDependencia() {
        const selDep = document.getElementById('selFiltroDependencia');
        window.PACIENTES_FILTROS.dep = selDep ? selDep.value : '';
        if (window.PACIENTES_FILTROS.dep && window.PACIENTES_FILTROS.origen === 'privado') {
            const btnMuni = document.querySelector('#pacientesOrigenPills .btn-pac-filter-pill[data-origen="municipio"]');
            seleccionarFiltroOrigen('municipio', btnMuni);
            return;
        }
        if (window.tablaPacientesDT) window.tablaPacientesDT.ajax.reload();
    }

    function toggleAgruparPorRama(forzarEstado) {
        if (!window.HAS_PACIENTES_ESTADO) return;
        const nuevo = (typeof forzarEstado === 'boolean') ? forzarEstado : !window.PACIENTES_FILTROS.agruparRama;
        window.PACIENTES_FILTROS.agruparRama = nuevo;
        const btn = document.getElementById('btnToggleAgruparRama');
        if (btn) btn.classList.toggle('active', nuevo);

        if (window.tablaPacientesDT && window.tablaPacientesDT.rowGroup) {
            window.tablaPacientesDT.rowGroup().enable(nuevo);
            window.tablaPacientesDT.ajax.reload();
        }
    }

    function filtrarPorRama(numEmp) {
        if (!numEmp || !window.HAS_PACIENTES_ESTADO) return;
        window.PACIENTES_FILTROS.emp = String(numEmp);
        window.PACIENTES_FILTROS.origen = 'municipio';
        window.PACIENTES_FILTROS.dep = '';
        const selDep = document.getElementById('selFiltroDependencia');
        if (selDep) selDep.value = '';

        document.querySelectorAll('#pacientesOrigenPills .btn-pac-filter-pill').forEach(b => b.classList.remove('active'));
        const btnMuni = document.querySelector('#pacientesOrigenPills .btn-pac-filter-pill[data-origen="municipio"]');
        if (btnMuni) btnMuni.classList.add('active');

        const chip = document.getElementById('chipFiltroRamaActivo');
        const lbl  = document.getElementById('chipRamaNumLabel');
        if (lbl) lbl.textContent = 'No. #' + numEmp;
        if (chip) { chip.classList.remove('d-none'); chip.classList.add('d-flex'); }

        toggleAgruparPorRama(true);
    }

    function limpiarFiltroRama() {
        window.PACIENTES_FILTROS.emp = '';
        const chip = document.getElementById('chipFiltroRamaActivo');
        if (chip) { chip.classList.add('d-none'); chip.classList.remove('d-flex'); }
        const btnTodos = document.querySelector('#pacientesOrigenPills .btn-pac-filter-pill[data-origen="todos"]');
        seleccionarFiltroOrigen('todos', btnTodos);
    }

    $(document).ready(function() {
        if ($('#tablaPacientes').length) {
            var hasEstado  = (window.HAS_PACIENTES_ESTADO === 1);
            var exportCols = hasEstado ? [0, 1, 2, 3] : [0, 1, 2];
            var pdfWidths  = hasEstado ? ['30%', '26%', '24%', '20%'] : ['42%', '34%', '24%'];
            var colLabels  = hasEstado
                ? ['PACIENTE', 'ORIGEN / ADSCRIPCIÓN', 'CONTACTO', 'F. NAC / SEXO', 'ACCIONES']
                : ['PACIENTE', 'CONTACTO', 'F. NAC / SEXO', 'ACCIONES'];

            var dtConfig = {
                serverSide: true,
                processing: true,
                ordering: false,
                autoWidth: false,
                ajax: {
                    url: '../api/pacientes_dt_api.pl',
                    type: 'POST',
                    data: function(d) {
                        d.filtro_origen = window.PACIENTES_FILTROS.origen || 'todos';
                        d.filtro_dep    = window.PACIENTES_FILTROS.dep || '';
                        d.filtro_emp    = window.PACIENTES_FILTROS.emp || '';
                        d.agrupar_rama  = window.PACIENTES_FILTROS.agruparRama ? '1' : '0';
                    },
                    dataSrc: function(json) {
                        if (json && json.counts) {
                            actualizarContadoresPills(json.counts);
                        }
                        return (json && json.data) ? json.data : [];
                    }
                },
                createdRow: function(row) {
                    var cells = row.querySelectorAll('td');
                    for (var idx = 0; idx < cells.length && idx < colLabels.length; idx++) {
                        cells[idx].setAttribute('data-label', colLabels[idx]);
                    }
                },
                language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
                // dom: B se mueve a #pacientesExportSlot; t=Tabla, i=Info, p=Paginas
                dom: 'Brt<"pacientes-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
                buttons: {
                    dom: {
                        container: {
                            className: 'dt-buttons export-toolbar'
                        },
                        button: {
                            className: 'btn-export'
                        }
                    },
                    buttons: [
                        { 
                            extend: 'copy', 
                            text: '<i class="bi bi-clipboard"></i><span class="export-label d-none d-md-inline ms-1">Copiar</span>',
                            titleAttr: 'Copiar al portapapeles',
                            exportOptions: { columns: exportCols }
                        },
                        { 
                            extend: 'excel', 
                            text: '<i class="bi bi-file-earmark-excel"></i><span class="export-label d-none d-md-inline ms-1">Excel</span>', 
                            titleAttr: 'Exportar a Excel',
                            title: 'Hospital SDM',
                            messageTop: 'Módulo: Directorio de Pacientes',
                            messageBottom: 'Aviso de confidencialidad: Este documento contiene información confidencial destinada únicamente al receptor autorizado.\r\nCódigo interno: SDM-DIR-PAC',
                            exportOptions: { columns: exportCols },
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
                            messageTop: 'Módulo: Directorio de Pacientes',
                            exportOptions: { columns: exportCols },
                            customize: function (doc) {
                                doc.styles.tableHeader = { fillColor: '#0d1e3d', color: 'white', alignment: 'center', bold: true, fontSize: 10 };
                                
                                var tableIndex = -1;
                                for (var i = 0; i < doc.content.length; i++) {
                                    if (doc.content[i].table) {
                                        tableIndex = i;
                                        break;
                                    }
                                }

                                if (tableIndex > -1) {
                                    doc.content[tableIndex].table.widths = pdfWidths;
                                    doc.content[tableIndex].margin = [0, 10, 0, 10];
                                    if (tableIndex > 0) {
                                        doc.content.splice(0, tableIndex);
                                    }
                                }

                                var now = new Date();
                                var jsDate = now.getDate().toString().padStart(2, '0') + '/' + (now.getMonth() + 1).toString().padStart(2, '0') + '/' + now.getFullYear();
                                
                                doc['header'] = (function() {
                                    return {
                                        columns: [
                                            { alignment: 'left', text: 'Hospital SDM\nMódulo: Directorio de Pacientes\nFecha: ' + jsDate, margin: [20, 20], fontSize: 10, bold: true }
                                        ]
                                    };
                                });
                                
                                doc.pageMargins = [20, 80, 20, 80];
                                
                                doc['footer'] = (function(page, pages) {
                                    return {
                                        columns: [
                                            { alignment: 'left', text: 'Aviso de confidencialidad: Este documento contiene información confidencial destinada únicamente al receptor autorizado.\nCódigo interno: SDM-DIR-PAC', fontSize: 8 },
                                            { alignment: 'right', text: 'Página ' + page.toString() + ' de ' + pages.toString(), fontSize: 8 }
                                        ],
                                        margin: [20, 10]
                                    }
                                });
                            }
                        },
                        { 
                            extend: 'print', 
                            text: '<i class="bi bi-printer"></i><span class="export-label d-none d-md-inline ms-1">Imprimir</span>',
                            titleAttr: 'Imprimir listado',
                            title: '',
                            exportOptions: { columns: exportCols },
                            customize: function (win) {
                                var now = new Date();
                                var jsDate = now.getDate().toString().padStart(2, '0') + '/' + (now.getMonth() + 1).toString().padStart(2, '0') + '/' + now.getFullYear();
                                
                                $(win.document.body).css('font-family', 'Inter, sans-serif');
                                $(win.document.body).prepend(
                                    '<div style="text-align:center; margin-bottom: 20px;">' +
                                    '<h2>Hospital SDM</h2>' +
                                    '<p><strong>Módulo:</strong> Directorio de Pacientes<br>' +
                                    '<strong>Fecha:</strong> ' + jsDate + '</p>' +
                                    '</div><hr>'
                                );
                                $(win.document.body).append(
                                    '<hr><div style="font-size: 0.8rem; text-align:center; margin-top: 20px;">' +
                                    '<p><strong>Aviso de confidencialidad:</strong> Este documento contiene información confidencial destinada únicamente al receptor autorizado.</p>' +
                                    '<p><strong>Código interno:</strong> SDM-DIR-PAC</p>' +
                                    '</div>'
                                );
                            }
                        }
                    ]
                },
                initComplete: function() {
                    var api = this.api();
                    var slot = document.getElementById('pacientesExportSlot');
                    if (slot) {
                        api.buttons().container().appendTo(slot);
                    }
                    if (typeof bootstrap !== 'undefined' && bootstrap.Tooltip) {
                        var tooltipTriggerList = [].slice.call(document.querySelectorAll('#tablaPacientes_wrapper [title]'));
                        tooltipTriggerList.map(function (tooltipTriggerEl) {
                            return new bootstrap.Tooltip(tooltipTriggerEl, { container: 'body' });
                        });
                    }
                },
                pageLength: 10
            };

            if (hasEstado) {
                dtConfig.columnDefs = [
                    { targets: 5, visible: false, searchable: false }
                ];
                dtConfig.rowGroup = {
                    enable: false,
                    dataSrc: 5,
                    startRender: function(rows, group) {
                        var parts = String(group || '').split('|');
                        var tipo  = parts[0] || 'PRIV';
                        if (tipo === 'EMP') {
                            var numEmp = escapeHtmlSafe(parts[1] || '');
                            var titNom = escapeHtmlSafe(parts[2] || 'Titular');
                            var depNom = escapeHtmlSafe(parts[3] || '');
                            var cntDir = escapeHtmlSafe(parts[4] || rows.count());
                            var depBadge = depNom ? ' <span class="text-muted fw-normal small ms-1">&middot; <i class="bi bi-building me-1"></i>' + depNom + '</span>' : '';
                            var html = '<div class="d-flex justify-content-between align-items-center flex-wrap gap-2">'
                                + '<div class="d-flex align-items-center flex-wrap gap-2">'
                                + '<span class="badge rounded-pill text-white fw-bold px-2.5" style="background: var(--md-blue-deep, #0A2A66); font-size:0.70rem;"><i class="bi bi-diagram-3-fill me-1"></i>Rama #' + numEmp + '</span>'
                                + '<span class="fw-bold small" style="color: var(--md-blue-deep, #0A2A66); font-size:0.78rem;">' + titNom + '</span>'
                                + depBadge
                                + '</div>'
                                + '<div class="d-flex align-items-center gap-2">'
                                + '<span class="badge rounded-pill fw-semibold" style="background: rgba(25, 183, 165, 0.16); color: #0f766e; font-size:0.68rem;">' + cntDir + ' integrante(s)</span>'
                                + `<button type="button" class="btn btn-sm btn-link p-0 text-decoration-none fw-bold" style="font-size:0.72rem; color: var(--md-blue-deep, #0A2A66);" onclick="filtrarPorRama('${numEmp}')">Solo esta rama</button>`
                                + '</div></div>';
                            return $('<tr/>').append('<td colspan="5">' + html + '</td>');
                        }
                        var cntPriv = escapeHtmlSafe(parts[4] || rows.count());
                        var htmlPriv = '<div class="d-flex justify-content-between align-items-center">'
                            + '<span class="fw-bold small"><i class="bi bi-person-check me-1"></i>Pacientes Privados</span>'
                            + '<span class="badge bg-secondary-subtle text-secondary rounded-pill">' + cntPriv + ' expediente(s)</span>'
                            + '</div>';
                        return $('<tr class="rama-group-privado"/>').append('<td colspan="5">' + htmlPriv + '</td>');
                    }
                };
            }

            var table = $('#tablaPacientes').DataTable(dtConfig);
            window.tablaPacientesDT = table;

            var searchTimer = null;
            function dispararBusquedaPacientes(val) {
                clearTimeout(searchTimer);
                searchTimer = setTimeout(function() {
                    table.search(val).draw();
                }, 250);
            }

            // Buscador inline en la tarjeta del DataTable (estándar Finanzas Imagen 2)
            $('#pacientesBuscadorLocal').on('input', function() {
                var val = this.value;
                if ($('#globalSearch').length && $('#globalSearch').val() !== val) {
                    $('#globalSearch').val(val);
                }
                dispararBusquedaPacientes(val);
            });

            // Sincronización con el Buscador Global del Header
            $('#globalSearch').on('keyup input', function() {
                var val = this.value;
                if ($('#pacientesBuscadorLocal').length && $('#pacientesBuscadorLocal').val() !== val) {
                    $('#pacientesBuscadorLocal').val(val);
                }
                dispararBusquedaPacientes(val);
            });
        }
    });

    function confirmBorrar(id) {
        if (!id) return;
        Swal.fire({
            title: 'Verificando expediente...',
            text: 'Auditando historial clínico y financiero (NOM-004)...',
            allowOutsideClick: false,
            didOpen: () => { Swal.showLoading(); }
        });

        $.ajax({
            url: '../api/eliminar_paciente_api.pl',
            type: 'POST',
            data: { accion: 'inspeccionar', id: id },
            dataType: 'json',
            success: function(res) {
                if (!res || !res.ok) {
                    Swal.fire('Error', (res && res.msg) || 'No se pudo inspeccionar el expediente.', 'error');
                    return;
                }

                const nomEsc = escapeHtmlSafe(res.nombre || 'Paciente');

                if (res.puede_eliminar_fisico) {
                    // NIVEL 1: Sin historial clínico ni financiero -> Eliminación física atómica en cascada
                    Swal.fire({
                        title: '¿Eliminar expediente permanentemente?',
                        html: `<div class="text-start small">
                            <p class="mb-2">El expediente de <b>${nomEsc}</b> no cuenta con consultas, recetas, citas, estudios ni recibos registrados.</p>
                            <div class="alert alert-light border py-2 px-3 mb-0" style="font-size:0.78rem;">
                                <i class="bi bi-shield-check text-success me-1"></i>
                                Se ejecutará <b>limpieza atómica en cascada</b> (ficha, antecedentes, domicilio y acceso portal). Su ID interno quedará bloqueado y nunca se reutilizará.
                            </div>
                        </div>`,
                        icon: 'warning',
                        showCancelButton: true,
                        confirmButtonColor: '#dc2626',
                        cancelButtonColor: '#64748b',
                        confirmButtonText: '<i class="bi bi-trash me-1"></i> Sí, eliminar permanentemente',
                        cancelButtonText: 'Cancelar',
                        customClass: { popup: 'rounded-4 shadow-lg' }
                    }).then((result) => {
                        if (result.isConfirmed) {
                            $.post('../api/eliminar_paciente_api.pl', { accion: 'eliminar_fisico', id: id }, function(delRes) {
                                if (delRes && delRes.ok) {
                                    if (window.tablaPacientesDT) window.tablaPacientesDT.ajax.reload(null, false);
                                    if (window.HAS_PACIENTES_ESTADO) cargarResumenAvanceMunicipio();
                                    Swal.fire({
                                        toast: true,
                                        position: 'top-end',
                                        icon: 'success',
                                        title: 'Expediente eliminado',
                                        text: delRes.msg,
                                        showConfirmButton: false,
                                        timer: 3500
                                    });
                                } else {
                                    Swal.fire('No se pudo eliminar', (delRes && delRes.msg) || 'Operación rechazada.', 'warning');
                                }
                            }, 'json');
                        }
                    });
                } else {
                    // NIVEL 2: Con actividad clínica o financiera -> Bloqueo Hard-Delete y Archivado NOM-004
                    let listaHtml = '<ul class="mb-0 ps-3">';
                    (res.detalle_actividad || []).forEach(function(item) {
                        listaHtml += `<li><b>${escapeHtmlSafe(item.modulo)}:</b> ${Number(item.cantidad || 0)}</li>`;
                    });
                    listaHtml += '</ul>';

                    Swal.fire({
                        title: 'Expediente Protegido (NOM-004)',
                        html: `<div class="text-start small">
                            <p class="mb-2"><b>${nomEsc}</b> tiene historial clínico o financiero activo y <b>no puede eliminarse físicamente</b>:</p>
                            <div class="alert alert-warning border-warning-subtle py-2 px-3 mb-2" style="font-size:0.78rem;">
                                ${listaHtml}
                            </div>
                            <p class="text-muted mb-1" style="font-size:0.78rem;">Puedes <b>Archivarlo</b> para ocultarlo del directorio activo preservando su historial clínico y cuadre contable:</p>
                            <input type="text" id="iptMotivoArchivoPac" class="form-control form-control-sm mt-1" placeholder="Motivo del archivo (opcional)">
                        </div>`,
                        icon: 'info',
                        showCancelButton: true,
                        confirmButtonColor: '#0A2A66',
                        cancelButtonColor: '#64748b',
                        confirmButtonText: '<i class="bi bi-archive-fill me-1"></i> Archivar Expediente',
                        cancelButtonText: 'Cancelar',
                        customClass: { popup: 'rounded-4 shadow-lg' },
                        preConfirm: () => {
                            const inp = document.getElementById('iptMotivoArchivoPac');
                            return inp ? inp.value.trim() : '';
                        }
                    }).then((result) => {
                        if (result.isConfirmed) {
                            $.post('../api/eliminar_paciente_api.pl', { accion: 'archivar', id: id, motivo: result.value || '' }, function(archRes) {
                                if (archRes && archRes.ok) {
                                    if (window.tablaPacientesDT) window.tablaPacientesDT.ajax.reload(null, false);
                                    Swal.fire({
                                        toast: true,
                                        position: 'top-end',
                                        icon: 'success',
                                        title: 'Expediente archivado',
                                        text: archRes.msg,
                                        showConfirmButton: false,
                                        timer: 3500
                                    });
                                } else {
                                    Swal.fire('Error', (archRes && archRes.msg) || 'No se pudo archivar.', 'error');
                                }
                            }, 'json');
                        }
                    });
                }
            },
            error: function() {
                Swal.fire('Error de conexión', 'No fue posible verificar la actividad del expediente.', 'error');
            }
        });
    }

    function reactivarExpediente(id) {
        if (!id) return;
        Swal.fire({
            title: '¿Reactivar expediente?',
            text: 'El paciente volverá a aparecer en el directorio activo y en el buscador de citas/recibos.',
            icon: 'question',
            showCancelButton: true,
            confirmButtonColor: '#19B7A5',
            cancelButtonColor: '#64748b',
            confirmButtonText: '<i class="bi bi-arrow-counterclockwise me-1"></i> Sí, reactivar',
            cancelButtonText: 'Cancelar',
            customClass: { popup: 'rounded-4 shadow-lg' }
        }).then((result) => {
            if (result.isConfirmed) {
                $.post('../api/eliminar_paciente_api.pl', { accion: 'reactivar', id: id }, function(res) {
                    if (res && res.ok) {
                        if (window.tablaPacientesDT) window.tablaPacientesDT.ajax.reload(null, false);
                        Swal.fire({
                            toast: true,
                            position: 'top-end',
                            icon: 'success',
                            title: 'Expediente reactivado',
                            text: res.msg,
                            showConfirmButton: false,
                            timer: 3000
                        });
                    } else {
                        Swal.fire('Error', (res && res.msg) || 'No se pudo reactivar el expediente.', 'error');
                    }
                }, 'json');
            }
        });
    }

    // --- FLUJO INTELIGENTE DE ALTA E IMPORTACIÓN DE RAMA FAMILIAR (CAPACIDAD SAAS) ---
    function actualizarIndicadoresAvance(av) {
        if (!av) return;
        const pctEmp = Number(av.pct_empleados || 0).toFixed(2);
        const pctReg = Number(av.pct_registros || 0).toFixed(2);
        const empImp = Number(av.empleados_importados || 0).toLocaleString('es-MX');
        const empTot = Number(av.empleados_totales || 0).toLocaleString('es-MX');
        const empPen = Number(av.empleados_pendientes || 0).toLocaleString('es-MX');
        const regImp = Number(av.registros_importados || 0).toLocaleString('es-MX');
        const regTot = Number(av.registros_totales || 0).toLocaleString('es-MX');
        const regPen = Number(av.registros_pendientes || 0).toLocaleString('es-MX');
        const parc   = Number(av.ramas_parciales || 0);

        // 1. Mini-tarjeta KPI en Directorio
        const setTxt = (id, txt) => { const e = document.getElementById(id); if (e) e.textContent = txt; };
        const setWid = (id, w)   => { const e = document.getElementById(id); if (e) e.style.width = Math.min(100, Math.max(0, Number(w || 0))) + '%'; };

        setTxt('kpiPctEmpleados', pctEmp + '%');
        setWid('kpiBarEmpleados', pctEmp);
        setTxt('kpiCntEmpleados', empImp + ' / ' + empTot + ' ramas');
        setTxt('kpiPendEmpleados', empPen + ' pendientes' + (parc > 0 ? ' (' + parc + ' c/nuevos)' : ''));

        setTxt('kpiPctRegistros', pctReg + '%');
        setWid('kpiBarRegistros', pctReg);
        setTxt('kpiCntRegistros', regImp + ' / ' + regTot + ' personas');
        setTxt('kpiPendRegistros', regPen + ' pendientes');

        // 2. Panel de avance dentro del Modal
        setTxt('modPctEmpleados', pctEmp + '%');
        setWid('modBarEmpleados', pctEmp);
        setTxt('modCntEmpleados', empImp + ' / ' + empTot + ' empleados (ramas completas)');
        setTxt('modPendEmpleados', empPen + ' por importar');

        setTxt('modPctRegistros', pctReg + '%');
        setWid('modBarRegistros', pctReg);
        setTxt('modCntRegistros', regImp + ' / ' + regTot + ' registros totales');
        setTxt('modPendRegistros', regPen + ' por importar');
    }

    function cargarResumenAvanceMunicipio() {
        if (!window.HAS_PACIENTES_ESTADO) return;
        $.ajax({
            url: '../api/importar_rama_familiar_api.pl',
            type: 'POST',
            data: { accion: 'resumen_avance', clues: window.ORG_CLUES || '' },
            dataType: 'json',
            success: function(res) {
                if (res && res.ok && res.avance) {
                    actualizarIndicadoresAvance(res.avance);
                }
            }
        });
    }

    $(document).ready(function() {
        if (window.HAS_PACIENTES_ESTADO) {
            cargarResumenAvanceMunicipio();
        }
    });

    function iniciarAltaPaciente() {
        if (!window.HAS_PACIENTES_ESTADO) {
            sessionStorage.removeItem('sdm_import_empleado');
            window.location.href = 'crud_paciente.pl';
            return;
        }

        Swal.fire({
            title: 'Registro de Paciente',
            text: '¿Deseas realizar una captura manual o importar una rama familiar (titular y beneficiarios) del padrón municipal?',
            icon: 'question',
            showCancelButton: true,
            showDenyButton: true,
            confirmButtonColor: '#0A2A66',
            denyButtonColor: '#19B7A5',
            cancelButtonColor: '#64748b',
            confirmButtonText: '<i class="bi bi-pencil-square me-1"></i> Captura Nueva',
            denyButtonText: '<i class="bi bi-diagram-3-fill me-1"></i> Importar Rama Familiar',
            cancelButtonText: 'Cancelar',
            customClass: {
                popup: 'rounded-4 shadow-lg'
            }
        }).then((result) => {
            if (result.isConfirmed) {
                sessionStorage.removeItem('sdm_import_empleado');
                window.location.href = 'crud_paciente.pl';
            } else if (result.isDenied) {
                abrirModalImportarEmpleadoPacientes();
            }
        });
    }

    let debounceTimerPacientes = null;
    function debounceBuscarEmpleadoPacientes(val) {
        clearTimeout(debounceTimerPacientes);
        if (!val || val.trim().length < 2) return;
        debounceTimerPacientes = setTimeout(() => {
            ejecutarBusquedaEmpleadoPacientes(false);
        }, 350);
    }

    function abrirModalImportarEmpleadoPacientes() {
        const el = document.getElementById('modalImportarEmpleadoPacientes');
        if (!el) return;
        cargarResumenAvanceMunicipio();
        if (window.bootstrap && bootstrap.Modal) {
            const modal = bootstrap.Modal.getOrCreateInstance(el);
            modal.show();
        } else {
            $(el).modal('show');
        }
        setTimeout(() => {
            const inp = document.getElementById('iptBuscarEmpleadoPacientes');
            if (inp) {
                inp.focus();
                inp.select();
            }
        }, 350);
    }

    function escapeHtmlSafe(str) {
        if (!str) return '';
        return String(str)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function renderTarjetasRamas(ramas, totalCoincidencias) {
        const cont = document.getElementById('resEmpleadoPacientesCont');
        if (!cont) return;

        if (!ramas || ramas.length === 0) {
            cont.innerHTML = `
                <div class="text-center py-4 text-muted">
                    <i class="bi bi-check2-circle fs-1 text-success opacity-75 d-block mb-2"></i>
                    <span class="fw-bold small text-dark">Sin ramas pendientes para este criterio</span>
                    <p class="text-muted small m-0" style="font-size:0.76rem;">La rama buscada ya fue importada por completo o no existe activa en el padrón vigente.</p>
                </div>`;
            return;
        }

        let headerInfo = '';
        if (totalCoincidencias > ramas.length) {
            headerInfo = `<div class="small text-muted px-2 pb-2" style="font-size:0.73rem;">Mostrando las primeras <b>${ramas.length}</b> de <b>${totalCoincidencias}</b> ramas pendientes coincidentes. Afina tu búsqueda para acotar resultados.</div>`;
        }

        let html = headerInfo + '<div class="d-flex flex-column gap-2.5">';
        ramas.forEach((rama) => {
            const numEmp = escapeHtmlSafe(rama.num_empleado);
            const depHtml = rama.dependencia
                ? `<span class="badge bg-light text-secondary border rounded-pill px-2 py-0.5 text-truncate" style="max-width:280px; font-size:0.68rem;"><i class="bi bi-building me-1"></i>${escapeHtmlSafe(rama.dependencia)}</span>`
                : '';
            const badgeAct = rama.es_actualizacion
                ? `<span class="badge bg-warning-subtle text-warning-emphasis border border-warning-subtle rounded-pill px-2 py-0.5" style="font-size:0.67rem;"><i class="bi bi-stars me-1"></i>+${rama.pendientes_count} nuevo(s) integrante(s)</span>`
                : `<span class="badge rounded-pill px-2 py-0.5" style="background: rgba(25, 183, 165, 0.14); color: #0f766e; font-size:0.67rem;">${rama.total_miembros} integrante(s)</span>`;

            let miembrosHtml = '';
            (rama.miembros || []).forEach((m) => {
                const isTit = !!m.es_titular;
                const yaImp = !!m.ya_importado;
                const relBadge = isTit
                    ? `<span class="badge rounded-pill px-2 py-0.5 text-white" style="background: var(--md-blue-deep, #0A2A66); font-size:0.62rem;">Titular</span>`
                    : `<span class="badge bg-info-subtle text-info-emphasis rounded-pill px-2 py-0.5" style="font-size:0.62rem;">${escapeHtmlSafe(m.relacion || 'Beneficiario')}</span>`;
                const estadoBadge = yaImp
                    ? `<span class="badge bg-secondary-subtle text-secondary rounded-pill px-2 py-0.5" style="font-size:0.62rem;"><i class="bi bi-check-lg me-1"></i>Ya importado</span>`
                    : `<span class="badge bg-success-subtle text-success rounded-pill px-2 py-0.5" style="font-size:0.62rem;">Por importar</span>`;
                const telTxt = m.telefono
                    ? `<span class="text-muted" style="font-size:0.7rem;"><i class="bi bi-telephone me-1"></i>${escapeHtmlSafe(m.telefono)}${m.telefono_heredado ? ' <em class="opacity-75">(titular)</em>' : ''}</span>`
                    : `<span class="text-muted opacity-75" style="font-size:0.7rem;"><i class="bi bi-telephone-x me-1"></i>Sin tel.</span>`;

                miembrosHtml += `
                    <div class="d-flex align-items-center justify-content-between gap-2 py-1 px-2 rounded-2 ${yaImp ? 'opacity-50 bg-light' : 'bg-white border-bottom border-light'}">
                        <div class="d-flex align-items-center gap-2 overflow-hidden flex-grow-1 min-w-0">
                            <i class="bi ${isTit ? 'bi-person-fill-check text-primary' : 'bi-person text-secondary'} flex-shrink-0"></i>
                            <span class="small fw-semibold text-truncate ${yaImp ? 'text-decoration-line-through text-muted' : 'text-dark'}" style="font-size:0.78rem;">${escapeHtmlSafe(m.nombre)}</span>
                            ${relBadge}
                        </div>
                        <div class="d-flex align-items-center gap-2 flex-shrink-0">
                            <span class="d-none d-sm-inline">${telTxt}</span>
                            ${estadoBadge}
                        </div>
                    </div>`;
            });

            const btnTexto = rama.es_actualizacion
                ? `Importar Pendientes (${rama.pendientes_count})`
                : `Importar Rama (${rama.pendientes_count})`;

            html += `
                <div class="card border shadow-xs rounded-3 overflow-hidden" id="ramaCard_${numEmp}" style="border-color: rgba(25, 183, 165, 0.45) !important;">
                    <div class="card-header bg-light py-2 px-3 d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 border-bottom">
                        <div class="overflow-hidden flex-grow-1 min-w-0">
                            <div class="d-flex align-items-center gap-1.5 flex-wrap">
                                <span class="badge rounded-pill text-white fw-bold px-2.5" style="background: var(--md-blue-deep, #0A2A66); font-size:0.7rem;">No. #${numEmp}</span>
                                <span class="fw-bold text-dark small text-truncate" style="font-size:0.84rem;">${escapeHtmlSafe(rama.titular_nombre)}</span>
                                ${badgeAct}
                            </div>
                            <div class="mt-1 d-flex align-items-center gap-2 flex-wrap">
                                ${depHtml}
                            </div>
                        </div>
                        <button type="button" class="btn btn-sm rounded-pill text-white px-3 py-1.5 fw-bold flex-shrink-0 shadow-xs" style="background: var(--md-teal-clinical, #19B7A5); font-size:0.76rem;" onclick="importarRamaFamiliar('${numEmp}', this)">
                            <i class="bi bi-cloud-arrow-down-fill me-1"></i>${btnTexto}
                        </button>
                    </div>
                    <div class="card-body p-2 bg-white d-flex flex-column gap-1">
                        ${miembrosHtml}
                    </div>
                </div>`;
        });
        html += '</div>';
        cont.innerHTML = html;
    }

    function ejecutarBusquedaEmpleadoPacientes(mostrarPendientes) {
        const inp = document.getElementById('iptBuscarEmpleadoPacientes');
        const cont = document.getElementById('resEmpleadoPacientesCont');
        if (!cont) return;
        const qStr = inp ? inp.value.trim() : '';

        if (!mostrarPendientes && qStr.length < 2) {
            cont.innerHTML = '<div class="alert alert-warning py-2 px-3 small m-2"><i class="bi bi-exclamation-circle me-1"></i>Ingresa al menos 2 caracteres o dígitos del número de empleado, o pulsa <b>Ver Pendientes</b>.</div>';
            return;
        }

        cont.innerHTML = `
            <div class="text-center py-5 text-muted">
                <div class="spinner-border text-primary spinner-border-sm me-2" role="status"></div>
                <span class="small fw-semibold">Buscando ramas familiares pendientes...</span>
            </div>`;

        $.ajax({
            url: '../api/importar_rama_familiar_api.pl',
            type: 'POST',
            data: {
                accion: 'buscar_ramas',
                q: mostrarPendientes ? '' : qStr,
                mostrar_pendientes: mostrarPendientes ? '1' : '0',
                clues: window.ORG_CLUES || ''
            },
            dataType: 'json',
            success: function(res) {
                if (!res || !res.ok) {
                    cont.innerHTML = `<div class="alert alert-danger py-2 px-3 small m-2">${escapeHtmlSafe((res && res.msg) || 'No se pudo consultar el padrón.')}</div>`;
                    return;
                }
                if (res.avance) actualizarIndicadoresAvance(res.avance);
                renderTarjetasRamas(res.ramas || [], res.total_coincidencias || 0);
            },
            error: function(xhr, status, err) {
                console.error("Error al buscar ramas:", err);
                cont.innerHTML = '<div class="alert alert-danger py-2 px-3 small m-2">Error de comunicación con el servidor al consultar el padrón.</div>';
            }
        });
    }

    function importarRamaFamiliar(numEmp, btnEl) {
        if (!numEmp) return;
        const origHtml = btnEl ? btnEl.innerHTML : '';
        if (btnEl) {
            btnEl.disabled = true;
            btnEl.innerHTML = '<span class="spinner-border spinner-border-sm me-1"></span>Importando...';
        }

        $.ajax({
            url: '../api/importar_rama_familiar_api.pl',
            type: 'POST',
            data: {
                accion: 'importar_rama',
                num_empleado: numEmp,
                clues: window.ORG_CLUES || ''
            },
            dataType: 'json',
            success: function(res) {
                if (res && res.avance) {
                    actualizarIndicadoresAvance(res.avance);
                }
                if (res && res.ok) {
                    // Retirar la tarjeta importada del listado (no puede volver a importarse)
                    const card = document.getElementById('ramaCard_' + numEmp);
                    if (card) {
                        card.style.transition = 'opacity 0.25s ease, transform 0.25s ease';
                        card.style.opacity = '0';
                        card.style.transform = 'translateX(12px)';
                        setTimeout(() => {
                            card.remove();
                            const cont = document.getElementById('resEmpleadoPacientesCont');
                            if (cont && cont.querySelectorAll('[id^="ramaCard_"]').length === 0) {
                                cont.innerHTML = `
                                    <div class="text-center py-4 text-muted">
                                        <i class="bi bi-check-circle-fill fs-1 text-success d-block mb-2"></i>
                                        <span class="fw-bold small text-dark">¡Rama #${escapeHtmlSafe(numEmp)} importada exitosamente!</span>
                                        <p class="text-muted small m-0" style="font-size:0.75rem;">Ingresa otro número de empleado o pulsa <b>Ver Pendientes</b> para continuar.</p>
                                    </div>`;
                            }
                        }, 260);
                    }

                    // Recargar la DataTable del directorio en segundo plano
                    if ($.fn.DataTable && $.fn.DataTable.isDataTable('#tablaPacientes')) {
                        $('#tablaPacientes').DataTable().ajax.reload(null, false);
                    }

                    Swal.fire({
                        toast: true,
                        position: 'top-end',
                        icon: 'success',
                        title: 'Rama Familiar Importada',
                        text: res.msg || 'Expedientes creados correctamente.',
                        showConfirmButton: false,
                        timer: 3500
                    });
                } else {
                    if (btnEl) {
                        btnEl.disabled = false;
                        btnEl.innerHTML = origHtml;
                    }
                    Swal.fire({
                        icon: (res && res.already_imported) ? 'info' : 'warning',
                        title: (res && res.already_imported) ? 'Rama ya importada' : 'No se pudo importar',
                        text: (res && res.msg) || 'Ocurrió un error al importar la rama.'
                    });
                    if (res && res.already_imported) {
                        const card = document.getElementById('ramaCard_' + numEmp);
                        if (card) card.remove();
                    }
                }
            },
            error: function(xhr, status, err) {
                console.error("Error importando rama:", err);
                if (btnEl) {
                    btnEl.disabled = false;
                    btnEl.innerHTML = origHtml;
                }
                Swal.fire('Error de conexión', 'No fue posible comunicar con el servidor para importar la rama.', 'error');
            }
        });
    }
</script>

<!-- MODAL PARA IMPORTACIÓN DE RAMA FAMILIAR EN 1 CLIC (ESTÁNDAR FINANZAS / CAJA RÁPIDA) -->
<div class="modal fade" id="modalImportarEmpleadoPacientes" tabindex="-1" aria-labelledby="modalImportarEmpleadoPacientesLabel" aria-hidden="true" style="z-index: 105160 !important;">
    <div class="modal-dialog modal-dialog-centered modal-lg modal-dialog-scrollable">
        <div class="modal-content border-0 shadow-lg" style="border-radius: 16px; overflow: hidden;">
            <div class="modal-header text-white px-4 py-3" style="background: var(--md-blue-deep, #0A2A66);">
                <div class="d-flex align-items-center gap-2">
                    <div class="rounded-circle d-flex align-items-center justify-content-center" style="width: 36px; height: 36px; background: rgba(25, 183, 165, 0.25); border: 1px solid rgba(25, 183, 165, 0.5);">
                        <i class="bi bi-diagram-3-fill text-white fs-6"></i>
                    </div>
                    <div>
                        <h6 class="modal-title fw-bold m-0" id="modalImportarEmpleadoPacientesLabel">Importar Rama Familiar (Municipio / Estado)</h6>
                        <span class="text-white-50 small" style="font-size: 0.74rem;">Importa al titular y todos sus beneficiarios en un solo clic &mdash; solo muestra ramas pendientes</span>
                    </div>
                </div>
                <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body p-3 p-md-4 bg-light">
                <!-- TABLERO DE AVANCE EN VIVO (2 PORCENTAJES AL 100%) -->
                <div class="row g-2 mb-3">
                    <div class="col-12 col-md-6">
                        <div class="p-2.5 px-3 bg-white rounded-3 shadow-xs h-100" style="border: 1.5px solid var(--md-blue-deep, #0A2A66);">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <span class="small fw-bold text-uppercase" style="font-size:0.7rem; color: var(--md-blue-deep, #0A2A66);"><i class="bi bi-person-badge-fill me-1"></i>Avance Empleados (100%)</span>
                                <span class="badge rounded-pill text-white fw-bold" id="modPctEmpleados" style="background: var(--md-blue-deep, #0A2A66); font-size:0.74rem;">0.00%</span>
                            </div>
                            <div class="progress" style="height: 7px; border-radius: 99px; background: #e2e8f0;">
                                <div id="modBarEmpleados" class="progress-bar" role="progressbar" style="width: 0%; background: var(--md-blue-deep, #0A2A66); transition: width 0.4s ease;"></div>
                            </div>
                            <div class="d-flex justify-content-between mt-1 text-muted" style="font-size:0.71rem;">
                                <span id="modCntEmpleados">0 / 0 empleados</span>
                                <span id="modPendEmpleados">0 por importar</span>
                            </div>
                        </div>
                    </div>
                    <div class="col-12 col-md-6">
                        <div class="p-2.5 px-3 bg-white rounded-3 shadow-xs h-100" style="border: 1.5px solid var(--md-teal-clinical, #19B7A5);">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <span class="small fw-bold text-uppercase" style="font-size:0.7rem; color: #0f766e;"><i class="bi bi-people-fill me-1"></i>Avance Total Registros (100%)</span>
                                <span class="badge rounded-pill text-white fw-bold" id="modPctRegistros" style="background: var(--md-teal-clinical, #19B7A5); font-size:0.74rem;">0.00%</span>
                            </div>
                            <div class="progress" style="height: 7px; border-radius: 99px; background: #e2e8f0;">
                                <div id="modBarRegistros" class="progress-bar" role="progressbar" style="width: 0%; background: var(--md-teal-clinical, #19B7A5); transition: width 0.4s ease;"></div>
                            </div>
                            <div class="d-flex justify-content-between mt-1 text-muted" style="font-size:0.71rem;">
                                <span id="modCntRegistros">0 / 0 registros totales</span>
                                <span id="modPendRegistros">0 por importar</span>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- BUSCADOR POR NÚMERO DE EMPLEADO O NOMBRE -->
                <div class="mb-3">
                    <div class="d-flex justify-content-between align-items-center mb-1">
                        <label class="small fw-bold text-muted ps-1 mb-0">Número de Empleado o Nombre</label>
                        <button type="button" class="btn btn-link btn-sm p-0 text-decoration-none fw-bold" style="color: var(--md-teal-clinical, #19B7A5); font-size:0.76rem;" onclick="ejecutarBusquedaEmpleadoPacientes(true)">
                            <i class="bi bi-list-ul me-1"></i>Ver Pendientes
                        </button>
                    </div>
                    <div class="input-group shadow-xs">
                        <span class="input-group-text bg-white border-end-0 ps-3" style="border-color: #cbd5e1; border-top-left-radius: 99px; border-bottom-left-radius: 99px;"><i class="bi bi-search text-muted"></i></span>
                        <input type="text" id="iptBuscarEmpleadoPacientes" class="form-control border-start-0 border-end-0 py-2 fw-bold" placeholder="Ej. 21 o apellido (mín. 2 caracteres)..." style="border-color: #cbd5e1;" oninput="debounceBuscarEmpleadoPacientes(this.value)" onkeypress="if(event.key==='Enter') ejecutarBusquedaEmpleadoPacientes(false)">
                        <button class="btn text-white px-3 px-md-4 fw-bold" type="button" style="background: var(--md-blue-deep, #0A2A66); border-top-right-radius: 99px; border-bottom-right-radius: 99px;" onclick="ejecutarBusquedaEmpleadoPacientes(false)">
                            Buscar
                        </button>
                    </div>
                    <div class="form-text small ps-2 text-muted" style="font-size: 0.73rem;">
                        <i class="bi bi-shield-check me-1 text-success"></i>Se excluyen automáticamente ramas ya importadas y bajas. Los nuevos beneficiarios de ramas previas aparecen como pendientes.
                    </div>
                </div>

                <div id="resEmpleadoPacientesCont" class="p-2.5 bg-white rounded-3 border" style="min-height: 220px; max-height: 380px; overflow-y: auto;">
                    <div class="text-center py-5 text-muted">
                        <i class="bi bi-diagram-3 fs-1 text-secondary opacity-50 d-block mb-2"></i>
                        <span class="fw-bold small">Busca por número de empleado o pulsa "Ver Pendientes"</span>
                        <p class="text-muted small m-0" style="font-size: 0.75rem;">Cada tarjeta agrupa al titular y sus beneficiarios listos para importar en un clic (Médico: Abierto).</p>
                    </div>
                </div>
            </div>
            <div class="modal-footer bg-white border-top px-4 py-2.5 d-flex justify-content-between align-items-center">
                <span class="small text-muted" style="font-size:0.72rem;"><i class="bi bi-info-circle me-1"></i>Los expedientes importados se asignan con Médico Tratante <b>Abierto</b>.</span>
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold" data-bs-dismiss="modal">Cerrar</button>
            </div>
        </div>
    </div>
</div>
HTML

render_bottom_nav('pacientes');

print "</body></html>\n";
1;
