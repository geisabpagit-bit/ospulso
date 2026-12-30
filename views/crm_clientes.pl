#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use CGI::Carp qw(fatalsToBrowser);
use JSON::PP qw(encode_json);
use FindBin;
use File::Spec;
use open qw(:std :utf8);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');
use utils::db_manager qw(leer_tabla);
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

asegurar_repositorio_crm();

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_clientes', 'C', $id_usuario) ? 1 : 0;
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

# Catálogos oficiales de Especialidades y Subespecialidades (solo lectura — homologados con crm_ventas.pl)
my $archivo_especialidades = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'especialidades.dat');
my $regs_espe = leer_tabla($archivo_especialidades, '\|');
my $html_opciones_especialidades = '';
if ($regs_espe) {
    foreach my $e (@$regs_espe) {
        next if @$e < 2;
        next if lc($e->[0] // '') eq 'id';
        my $sel = ($e->[0] eq '100') ? 'selected' : '';
        my $eid = _esc($e->[0]);
        my $enm = _esc($e->[1]);
        $html_opciones_especialidades .= qq{<option value="$eid" $sel>$eid - $enm</option>};
    }
}

my $archivo_sub_espe = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'sub_especialidades.dat');
my $regs_sub = leer_tabla($archivo_sub_espe, '\|');
my %subespe_by_espe = ();
if ($regs_sub) {
    foreach my $s (@$regs_sub) {
        next if @$s < 3;
        next if lc($s->[0] // '') eq 'id_espe';
        push @{$subespe_by_espe{$s->[0]}}, { id => $s->[1], nombre => $s->[2] };
    }
}
my $subespe_json = JSON::PP->new->utf8(0)->encode(\%subespe_by_espe);

my $user_esc    = _esc($usuario);
my $role_esc    = _esc($role);
my $estado_init = _esc($q->param('estado') // 'ALL');
my $editar_init = _esc($q->param('editar') // '');

my $btn_nuevo_cli = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar" id="btnNuevoCliente"><i class="bi bi-plus-circle"></i><span>Registrar Cliente</span></button>}
    : '';
my $btn_sync_org = $can_update
    ? qq{<button type="button" class="btn-tier1-config" id="btnSyncNegocios" title="Importar organizaciones desde negocios.dat en modo solo lectura"><i class="bi bi-cloud-download"></i><span>Sincronizar Tenants</span></button>}
    : '';

my $bloque_ej_form = $is_global
    ? qq{
                            <div class="col-md-4">
                                <label class="form-label-compact" for="cli_ejecutivo">Ejecutivo Responsable</label>
                                <select class="form-select form-control-compact" id="cli_ejecutivo" name="id_ejecutivo"></select>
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
    titulo      => 'Clientes y Prospectos CRM',
    skip_header => 1
);

utils::sub_sidebar::render_sidebar(
    role          => $role,
    usuario       => $usuario,
    pagina_actual => 'crm_clientes'
);

print <<HTML;
<div id="crmClientesApp"
     class="content-wrapper container-mobile-flush crm-saas-root crm-rep-root p-1 p-md-3"
     data-api-url="../api/crm_clientes_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-can-delete="$can_delete"
     data-is-global="$is_global"
     data-estado-init="$estado_init"
     data-editar-init="$editar_init"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- CABECERA 2-TIER (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <header class="agenda-header agenda-header-two-tier crm-rep-header mb-3 no-print">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-building-check"></i></span>
                    <span>Clientes y Prospectos</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-md-inline-flex" id="lblHeaderCliResumen">Cartera Comercial SaaS</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_sync_org
                    <button type="button" class="btn-tier1-config" id="btnRecargarClientes" title="Actualizar directorio">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                    $btn_nuevo_cli
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2" id="crmCliTier2Controls">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="clientesEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL"><span>Todos</span><span class="pill-count" id="cntCliAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Prospecto"><span>Prospectos</span><span class="pill-count" id="cntCliPros">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Activo"><span>Activos</span><span class="pill-count" id="cntCliAct">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Inactivo"><span>Inactivos</span><span class="pill-count" id="cntCliIna">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Eliminado"><i class="bi bi-archive"></i><span>Eliminados</span><span class="pill-count" id="cntCliElim">0</span></button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle" type="button" id="dropdownCliExport" data-bs-toggle="dropdown" data-bs-display="static" aria-expanded="false">
                                <span class="d-flex align-items-center gap-1.5"><i class="bi bi-file-earmark-bar-graph text-teal"></i><span>Exportar</span></span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4 p-1" aria-labelledby="dropdownCliExport" style="min-width: 210px;">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1" style="font-size: 0.68rem; letter-spacing: 0.05em;">Exportar Cartera</div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-cli-export" data-idx="0"><i class="bi bi-clipboard text-primary"></i>Copiar</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-cli-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel (.xlsx)</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-cli-export" data-idx="2"><i class="bi bi-filetype-csv text-info"></i>CSV</button>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-cli-export" data-idx="3"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF</button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1.5 small d-flex align-items-center gap-2 js-cli-export" data-idx="4"><i class="bi bi-printer-fill text-teal"></i>Imprimir</button>
                            </div>
                        </div>
                        <div id="cliExportSlot" class="d-none"></div>

                        <!-- ACCIONES MASIVAS -->
                        <div class="dropdown d-none" id="wrapBulkActionsCli">
                            <button class="tier2-executive-select-btn dropdown-toggle border-primary text-primary" type="button" data-bs-toggle="dropdown" aria-expanded="false">
                                <i class="bi bi-check2-square"></i><span>Masivo (<span id="lblBulkCount">0</span>)</span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4 p-1">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1" style="font-size: 0.68rem; letter-spacing: 0.05em;">Cambiar Estado</div>
                                <button type="button" class="dropdown-item small js-bulk-status" data-status="Prospecto"><i class="bi bi-info-circle text-primary me-2"></i>Marcar como Prospecto</button>
                                <button type="button" class="dropdown-item small js-bulk-status" data-status="Activo"><i class="bi bi-check-circle text-success me-2"></i>Marcar como Activo</button>
                                <button type="button" class="dropdown-item small js-bulk-status" data-status="Inactivo"><i class="bi bi-dash-circle text-secondary me-2"></i>Marcar como Inactivo</button>
                            </div>
                        </div>
                    </div>

                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="crm-rep-date-pill" title="Filtrar por fecha de registro">
                            <i class="bi bi-calendar3 text-teal"></i>
                            <input type="date" id="cliFechaDesde" aria-label="Registro desde">
                            <span class="crm-rep-date-sep">&mdash;</span>
                            <input type="date" id="cliFechaHasta" aria-label="Registro hasta">
                        </div>
                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="cliSearchInput" placeholder="Buscar cliente, RFC, correo o ID..." aria-label="Buscar cliente">
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </header>

    <!-- CONTENEDOR TABLA PRINCIPAL (PATRÓN DIAMOND FINANZAS-COMPACT v1.0) -->
    <div id="contenedorTablaClientes">
        <section class="crm-rep-kpi-grid mb-3">
            <div class="crm-rep-kpi-card tone-primary">
                <div class="min-w-0">
                    <div class="crm-rep-kpi-label text-truncate">Total Cartera</div>
                    <div class="crm-rep-kpi-val text-truncate" id="kpiCliTotal">0</div>
                </div>
                <span class="crm-rep-kpi-icon"><i class="bi bi-buildings"></i></span>
            </div>
            <div class="crm-rep-kpi-card tone-info">
                <div class="min-w-0">
                    <div class="crm-rep-kpi-label text-truncate">Prospectos</div>
                    <div class="crm-rep-kpi-val text-truncate" id="kpiCliPros">0</div>
                </div>
                <span class="crm-rep-kpi-icon"><i class="bi bi-person-plus"></i></span>
            </div>
            <div class="crm-rep-kpi-card tone-teal">
                <div class="min-w-0">
                    <div class="crm-rep-kpi-label text-truncate">Clientes Activos</div>
                    <div class="crm-rep-kpi-val text-truncate" id="kpiCliAct">0</div>
                </div>
                <span class="crm-rep-kpi-icon"><i class="bi bi-check-circle"></i></span>
            </div>
            <div class="crm-rep-kpi-card tone-warning">
                <div class="min-w-0">
                    <div class="crm-rep-kpi-label text-truncate">B&oacute;veda Aislada</div>
                    <div class="crm-rep-kpi-val text-truncate">dat/crm/</div>
                </div>
                <span class="crm-rep-kpi-icon"><i class="bi bi-shield-lock"></i></span>
            </div>
        </section>

        <section class="crm-rep-table-card mb-4">
            <div class="crm-rep-table-head">
                <div class="crm-rep-head-left">
                    <span class="crm-rep-head-icon"><i class="bi bi-building-check"></i></span>
                    <div class="min-w-0">
                        <h6 class="crm-rep-table-title text-truncate">Directorio Comercial de Clientes y Prospectos</h6>
                        <div class="crm-rep-table-sub text-truncate">Expediente 360&deg;, estado de suscripciones, saldo pendiente y acciones r&aacute;pidas</div>
                    </div>
                </div>
                <div class="crm-rep-meta-badges">
                    <a href="crm_ventas.pl" class="crm-rep-row-btn" title="Abrir Configurador Tenant SaaS (Blindado)">
                        <i class="bi bi-shop text-teal"></i><span>CRM Ventas Legacy</span>
                    </a>
                </div>
            </div>
            <div class="p-2 p-md-3">
                <div class="crm-rep-table-wrap">
                    <table id="tablaCrmClientes" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                        <thead>
                            <tr>
                                <th style="width:4%;" class="text-center"><input type="checkbox" class="form-check-input" id="chkAllClientes" aria-label="Seleccionar todos"></th>
                                <th style="width:29%;">Cliente / Organizaci&oacute;n</th>
                                <th style="width:23%;">Contacto y Canales</th>
                                <th style="width:16%;" class="text-center">Suscripciones / Venc.</th>
                                <th style="width:18%;" class="text-end">Saldo / Estado</th>
                                <th style="width:10%;" class="text-end">Acciones</th>
                            </tr>
                        </thead>
                        <tbody></tbody>
                        <tfoot>
                            <tr>
                                <th colspan="4" class="text-end" id="tfootCliResumen">Total en vista: 0 clientes</th>
                                <th class="text-end crm-rep-tfoot-accent" id="tfootCliSaldo">\$0.00</th>
                                <th></th>
                            </tr>
                        </tfoot>
                    </table>
                </div>
            </div>
        </section>
    </div>

    <!-- CONTENEDOR FORMULARIO CONFIGURADOR SAAS FULL-PAGE (HOMOLOGADO 1:1 CON crm_ventas.pl) -->
    <div class="d-none" id="contenedorFormularioSaaS">
        <form id="form-alta-organizacion" class="w-100">
            <input type="hidden" name="action" value="save">
            <input type="hidden" name="id_cliente" id="cli_id" value="">

            <div class="card card-mobile-flush shadow-sm mb-4 crm-saas-form-card">
                <div class="crm-saas-form-header d-flex justify-content-between align-items-center flex-wrap gap-2" id="formHeader">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-building-add"></i></span>
                        <div>
                            <h5 class="fw-bold mb-0" id="tituloSaaS">Configurador SaaS &mdash; Nuevo Cliente / Organizaci&oacute;n</h5>
                            <small class="text-white-50">Despliegue Multi-Tenant con Padr&oacute;n CLUES, Perfil Administrativo, Capacidades y Seguimiento CRM</small>
                        </div>
                    </div>
                    <button type="button" class="btn btn-sm btn-light rounded-pill fw-bold px-3 shadow-sm crm-mobile-touch-btn" id="btnVolverListadoCli">
                        <i class="bi bi-arrow-left me-1"></i>Volver al Listado
                    </button>
                </div>

                <div class="card-body p-3 p-md-4 bg-light d-flex flex-column gap-3">
                    <!-- SECCIÓN 0: Clasificación Comercial CRM (IDs y nombres conservados) -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-briefcase-fill"></i><span>Clasificaci&oacute;n Comercial CRM</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-4">
                                <label class="form-label-compact" for="cli_estado">Estado Comercial *</label>
                                <select class="form-select form-control-compact" id="cli_estado" name="estado_comercial" required>
                                    <option value="Prospecto">Prospecto</option>
                                    <option value="Activo">Activo</option>
                                    <option value="Inactivo">Inactivo</option>
                                </select>
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="cli_tipo">Tipo de Cliente</label>
                                <select class="form-select form-control-compact" id="cli_tipo" name="tipo_cliente">
                                    <option value="Consultorio Individual">Consultorio Individual</option>
                                    <option value="Consultorio Compartido">Consultorio Compartido</option>
                                    <option value="Clínica" selected>Cl&iacute;nica</option>
                                    <option value="Hospital">Hospital</option>
                                    <option value="Cadena">Cadena</option>
                                    <option value="Institución CLUES">Instituci&oacute;n CLUES</option>
                                    <option value="Universidad">Universidad</option>
                                    <option value="Gobierno">Gobierno</option>
                                    <option value="Laboratorio">Laboratorio</option>
                                    <option value="Imagenología">Imagenolog&iacute;a</option>
                                    <option value="Otro">Otro</option>
                                </select>
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="cli_origen">Origen del Lead / Cliente</label>
                                <select class="form-select form-control-compact" id="cli_origen" name="origen">
                                    <option value="Prospección Directa">Prospecci&oacute;n Directa</option>
                                    <option value="WhatsApp / Landing">WhatsApp / Landing</option>
                                    <option value="Referido">Referido</option>
                                    <option value="Deck Comercial">Deck Comercial</option>
                                    <option value="Tenant Existente">Tenant Existente</option>
                                </select>
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="cli_org_saas">ID Tenant SaaS Vinculado (Opcional)</label>
                                <input type="text" class="form-control form-control-compact font-monospace" id="cli_org_saas" name="id_org_saas" placeholder="Ej: 723800 (solo referencia)">
                            </div>
                            $bloque_ej_form
                            <div class="col-md-8">
                                <label class="form-label-compact" for="cli_notas">Notas Comerciales</label>
                                <input type="text" class="form-control form-control-compact" id="cli_notas" name="notas" placeholder="Observaciones del seguimiento comercial o acuerdos...">
                            </div>
                        </div>
                    </div>

                    <!-- SECCIÓN A: Ubicación y Padrón Oficial (CLUES & Domicilio) — 1:1 crm_ventas.pl -->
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

                    <!-- SECCIÓN B: Entidad y Administrador — 1:1 crm_ventas.pl -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-building"></i><span>B. Entidad y Administrador</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_nombre_org">Nombre Comercial *</label>
                                <input type="text" class="form-control form-control-compact" id="saas_nombre_org" name="nombre_org" required placeholder="Cl&iacute;nicas Salud Total">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_naturaleza_juridica">Naturaleza Jur&iacute;dica *</label>
                                <select class="form-select form-control-compact" id="saas_naturaleza_juridica" name="naturaleza_juridica" required>
                                    <option value="Privado">Privado</option>
                                    <option value="Público">P&uacute;blico</option>
                                    <option value="Mixto">Mixto</option>
                                </select>
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_rfc_org">RFC Institucional (Opcional)</label>
                                <input type="text" class="form-control form-control-compact text-uppercase" id="saas_rfc_org" name="rfc_org" maxlength="13" placeholder="ABC123456T89">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_nombre_admin">Nombre Administrador / Contacto *</label>
                                <input type="text" class="form-control form-control-compact" id="saas_nombre_admin" name="nombre_admin" required placeholder="Ej: Dr. Roberto G&oacute;mez">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="saas_correo_admin">Correo Electr&oacute;nico (Login) *</label>
                                <input type="email" class="form-control form-control-compact" id="saas_correo_admin" name="correo_admin" required placeholder="admin\@clinica.com" autocomplete="username">
                            </div>
                            <div class="col-md-4">
                                <label class="form-label-compact" for="input_clave_admin" id="lbl_clave_admin">Contrase&ntilde;a Inicial</label>
                                <input type="password" class="form-control form-control-compact" id="input_clave_admin" name="clave_admin" placeholder="••••••••" autocomplete="new-password">
                                <small class="text-muted d-block mt-1" id="hint_clave_admin">Opcional en etapa Prospecto; obligatoria al cambiar a Activo.</small>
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

                    <!-- SECCIÓN C: Operación y Reportes — 1:1 crm_ventas.pl -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-diagram-3"></i><span>C. Operaci&oacute;n y Reportes</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-6">
                                <label class="form-label-compact" for="saas_tipo_organizacion">Tipo de Organizaci&oacute;n *</label>
                                <select class="form-select form-control-compact" id="saas_tipo_organizacion" name="tipo_organizacion" required>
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

                    <!-- SECCIÓN D: Capacidades SaaS Requeridas — 1:1 crm_ventas.pl -->
                    <div class="crm-form-section">
                        <div class="crm-form-section-title">
                            <i class="bi bi-box-seam"></i><span>D. Capacidades SaaS Requeridas</span>
                        </div>
                        <div class="crm-cap-grid">
                            <div class="row g-2">
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="pacientes_estado" value="1" id="saas_pacientes_estado"><label class="form-check-label" for="saas_pacientes_estado">Pacientes del Estado</label></div></div>
                                <div class="col-sm-4 col-6"><div class="crm-cap-item"><input class="form-check-input m-0" type="checkbox" name="portal_paciente" value="1" id="saas_portal_paciente" checked><label class="form-check-label" for="saas_portal_paciente">Portal del Paciente</label></div></div>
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

                <div class="card-footer bg-white border-top px-3 px-md-4 py-3 d-flex justify-content-end gap-2 flex-wrap">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" id="btnCancelarFormSaaS">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold shadow-sm crm-mobile-touch-btn" id="btn-submit-org">
                        <i class="bi bi-cloud-check-fill me-2"></i><span id="txt-submit-org">Guardar Cliente y Perfil SaaS</span>
                    </button>
                </div>
            </div>
        </form>
    </div>
</div>

<!-- DRAWER LATERAL RÁPIDO DE CONSULTA (ESTILO MANDANTE PLANO) -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmClienteDrawer" aria-labelledby="crmDrawerCliTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title mb-0" id="crmDrawerCliTitle">Ficha R&aacute;pida del Cliente</h6>
            <span class="crm-drawer-sub" id="crmDrawerCliSub">Cargando...</span>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body crm-drawer-body" id="crmDrawerCliBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL SOFT DELETE (BAJA LÓGICA REVERSIBLE) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalSoftDeleteCli" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-dialog-centered modal-dialog-scrollable">
        <form id="formSoftDeleteCli" class="modal-content">
            <input type="hidden" name="action" value="soft_delete">
            <input type="hidden" name="id_cliente" id="sd_id_cliente" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-archive-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Archivar Cliente (Borrado Soft)</h5>
                        <small class="text-white-50" id="sd_subtitle">Baja l&oacute;gica reversible en CRM</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-3">
                <div class="alert alert-light border rounded-3 small mb-0">
                    El cliente pasar&aacute; a la pesta&ntilde;a <strong>Eliminados</strong> y podr&aacute; restaurarse en cualquier momento. <strong>No se borran archivos, citas, consultas ni tablas de la organizaci&oacute;n.</strong>
                </div>
                <div id="sd_satelite_aviso" class="alert alert-info border-0 rounded-3 small mb-0 d-none">
                    <i class="bi bi-shield-lock-fill me-1"></i>Este cliente pertenece a un <strong>Tenant Productivo en Modo Sat&eacute;lite Blindado</strong>. Solo se archivar&aacute; su ficha en el CRM; su operaci&oacute;n en <code>dat/negocios.dat</code> permanece intacta.
                </div>
                <div>
                    <label class="form-label-compact" for="sd_motivo">Motivo de archivo (Auditable) *</label>
                    <textarea class="form-control" id="sd_motivo" name="motivo" rows="3" required minlength="4" placeholder="Ej: Cliente solicit&oacute; pausa comercial o registro duplicado en pruebas..."></textarea>
                </div>
                <div class="form-check bg-light border rounded-3 p-2 ps-4" id="sd_wrap_canc_subs">
                    <input class="form-check-input" type="checkbox" id="sd_canc_subs" name="cancelar_suscripciones" value="1">
                    <label class="form-check-label small" for="sd_canc_subs">Marcar tambi&eacute;n sus suscripciones CRM activas como Canceladas</label>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-warning text-dark rounded-pill px-4 fw-semibold crm-mobile-touch-btn"><i class="bi bi-archive me-1"></i>Confirmar Archivo (Soft)</button>
            </div>
        </form>
    </div>
</div>

<!-- MODAL HARD DELETE INTEGRAL (EXCLUSIVO ADMINISTRADOR GLOBAL) -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalHardDeleteCli" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
        <form id="formHardDeleteCli" class="modal-content">
            <input type="hidden" name="action" value="hard_delete">
            <input type="hidden" name="id_cliente" id="hd_id_cliente" value="">
            <div class="modal-header">
                <div class="d-flex align-items-center gap-2">
                    <span class="crm-modal-icon"><i class="bi bi-trash3-fill"></i></span>
                    <div>
                        <h5 class="modal-title mb-0">Eliminaci&oacute;n Definitiva (Hard Delete)</h5>
                        <small class="text-white-50" id="hd_subtitle">Purga integral CRM + &Aacute;rbol de Organizaci&oacute;n</small>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body d-flex flex-column gap-3">
                <div id="hd_impact_box" class="small text-muted">
                    <div class="text-center py-3"><div class="spinner-border spinner-border-sm text-danger me-2"></div>Analizando &aacute;rbol de directorios y registros vinculados...</div>
                </div>
                <div id="hd_controls_wrap" class="d-flex flex-column gap-2 d-none">
                    <div class="form-check bg-light border rounded-3 p-2 ps-4" id="hd_wrap_purgar_tenant">
                        <input class="form-check-input" type="checkbox" id="hd_purgar_tenant" name="purgar_tenant" value="1" checked>
                        <label class="form-check-label small" for="hd_purgar_tenant">
                            Purgar tambi&eacute;n el <strong>Tenant SaaS vinculado</strong> completo (b&oacute;veda <code>dat/tenants/&lt;id&gt;/</code>, citas, consultas, recetas, odontogramas, archivos, estudiosRX, consentimientos, correos, usuarios y cat&aacute;logos locales)
                        </label>
                    </div>
                    <div class="form-check bg-light border rounded-3 p-2 ps-4" id="hd_wrap_respaldo">
                        <input class="form-check-input" type="checkbox" id="hd_crear_respaldo" name="crear_respaldo" value="1" checked>
                        <label class="form-check-label small" for="hd_crear_respaldo">
                            Generar respaldo previo de <strong>Custodia NOM-004</strong> en <code>dat/backups/offboarding_...</code> (Recomendado)
                        </label>
                    </div>
                    <div class="row g-2">
                        <div class="col-md-5">
                            <label class="form-label-compact" for="hd_confirm_folio">Escriba el folio exacto (<span id="hd_folio_expected" class="font-monospace"></span>) *</label>
                            <input type="text" class="form-control form-control-compact text-uppercase font-monospace" id="hd_confirm_folio" name="confirm_folio" required autocomplete="off" placeholder="CLI-0000">
                        </div>
                        <div class="col-md-7">
                            <label class="form-label-compact" for="hd_motivo">Motivo forense (Auditable) *</label>
                            <input type="text" class="form-control form-control-compact" id="hd_motivo" name="motivo" required minlength="5" placeholder="Ej: Limpieza de organizaci&oacute;n de prueba QA">
                        </div>
                    </div>
                </div>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                <button type="submit" class="btn btn-sm btn-danger rounded-pill px-4 fw-semibold crm-mobile-touch-btn" id="btnConfirmHardDelete" disabled><i class="bi bi-trash3-fill me-1"></i>Ejecutar Borrado Hard</button>
            </div>
        </form>
    </div>
</div>
HTML

utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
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
print qq{<script src="../js/crm_context_menu.js?v=$^T"></script>\n};
print qq{<script src="../js/crm_clientes.js?v=$^T"></script>\n};

render_bottom_nav('crm_clientes');

print <<HTML;
</body>
</html>
HTML
1;
