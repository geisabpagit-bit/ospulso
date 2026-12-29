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

asegurar_repositorio_crm();

my $can_create = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_clientes', 'C', $id_usuario) ? 1 : 0;
my $can_update = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_clientes', 'U', $id_usuario) ? 1 : 0;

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
my $estado_init = _esc($q->param('estado') // 'ALL');

my $btn_nuevo_cli = $can_create
    ? qq{<button type="button" class="btn-tier1-reservar crm-mobile-touch-btn" id="btnNuevoCliente"><i class="bi bi-person-plus-fill"></i><span>Nuevo Cliente / Prospecto</span></button>}
    : '';
my $btn_sync_org = $can_update
    ? qq{<button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnSyncNegocios" title="Importar organizaciones desde negocios.dat en modo solo lectura"><i class="bi bi-cloud-download-fill"></i><span>Sincronizar Tenants</span></button>}
    : '';

my $bloque_ej_modal = $is_global
    ? qq{
                        <div class="col-md-6">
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
     class="content-wrapper container-mobile-flush p-1 p-md-3"
     data-api-url="../api/crm_clientes_api.pl"
     data-can-create="$can_create"
     data-can-update="$can_update"
     data-is-global="$is_global"
     data-estado-init="$estado_init"
     data-usuario="$user_esc"
     data-role="$role_esc">

    <!-- CABECERA HERO 3-TIER -->
    <header class="agenda-header agenda-header-two-tier crm-header-three-tier mb-3">
        <div class="agenda-toolbar-tier1">
            <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
                <div class="tier1-context-title">
                    <span class="tier1-context-icon"><i class="bi bi-building-check"></i></span>
                    <span>Clientes y Prospectos</span>
                    <span class="opacity-50 d-none d-sm-inline">&bull;</span>
                    <span class="tier1-enabled-badge d-none d-sm-inline" id="lblHeaderCliResumen">Cartera Comercial SaaS</span>
                </div>
                <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
                    $btn_nuevo_cli
                    $btn_sync_org
                    <button type="button" class="btn-tier1-config crm-mobile-touch-btn" id="btnRecargarClientes" title="Actualizar directorio">
                        <i class="bi bi-arrow-clockwise"></i><span class="d-none d-sm-inline">Actualizar</span>
                    </button>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier2">
            <div class="container-fluid px-1 px-md-2">
                <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
                    <div class="d-flex align-items-center flex-wrap gap-2">
                        <div class="tier2-view-group" role="group" id="clientesEstadoPills">
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill active" data-estado="ALL">Todos <span class="pill-count" id="cntCliAll">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Prospecto">Prospectos <span class="pill-count" id="cntCliPros">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Activo">Activos <span class="pill-count" id="cntCliAct">0</span></button>
                            <button type="button" class="btn-view-toggle btn-crm-filter-pill" data-estado="Inactivo">Inactivos <span class="pill-count" id="cntCliIna">0</span></button>
                        </div>

                        <div class="dropdown">
                            <button class="tier2-executive-select-btn dropdown-toggle" type="button" id="dropdownCliExport" data-bs-toggle="dropdown" data-bs-display="static" aria-expanded="false">
                                <span class="d-flex align-items-center gap-1"><i class="bi bi-file-earmark-bar-graph text-teal"></i><span>Exportar</span></span>
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4" aria-labelledby="dropdownCliExport">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1 small fw-bold">Exportar Cartera</div>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cli-export" data-idx="0"><i class="bi bi-clipboard text-primary"></i>Copiar</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cli-export" data-idx="1"><i class="bi bi-file-earmark-excel text-success"></i>Excel (.xlsx)</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cli-export" data-idx="2"><i class="bi bi-filetype-csv text-info"></i>CSV</button>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cli-export" data-idx="3"><i class="bi bi-file-earmark-pdf text-danger"></i>PDF</button>
                                <div class="dropdown-divider my-1"></div>
                                <button type="button" class="dropdown-item rounded-2 py-1 small d-flex align-items-center gap-2 js-cli-export" data-idx="4"><i class="bi bi-printer-fill text-teal"></i>Imprimir</button>
                            </div>
                        </div>
                        <div id="cliExportSlot" class="d-none"></div>

                        <!-- ACCIONES MASIVAS (VISIBLE AL SELECCIONAR FILAS) -->
                        <div class="dropdown d-none" id="wrapBulkActionsCli">
                            <button class="tier2-executive-select-btn dropdown-toggle border-primary text-primary fw-bold" type="button" data-bs-toggle="dropdown" aria-expanded="false">
                                <i class="bi bi-check2-square me-1"></i>Masivo (<span id="lblBulkCount">0</span>)
                            </button>
                            <div class="dropdown-menu shadow-lg border-0 rounded-4">
                                <div class="px-2 py-1 text-navy text-uppercase border-bottom mb-1 small fw-bold">Cambiar Estado</div>
                                <button type="button" class="dropdown-item small js-bulk-status" data-status="Prospecto"><i class="bi bi-info-circle-fill text-primary me-2"></i>Marcar como Prospecto</button>
                                <button type="button" class="dropdown-item small js-bulk-status" data-status="Activo"><i class="bi bi-check-circle-fill text-success me-2"></i>Marcar como Activo</button>
                                <button type="button" class="dropdown-item small js-bulk-status" data-status="Inactivo"><i class="bi bi-dash-circle-fill text-secondary me-2"></i>Marcar como Inactivo</button>
                            </div>
                        </div>
                    </div>

                    <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
                        <div class="d-flex align-items-center gap-1">
                            <input type="date" id="cliFechaDesde" class="form-control form-control-sm rounded-pill" title="Registro desde" aria-label="Registro desde">
                            <span class="small text-muted">-</span>
                            <input type="date" id="cliFechaHasta" class="form-control form-control-sm rounded-pill" title="Registro hasta" aria-label="Registro hasta">
                        </div>
                        <div class="tier2-search-pill">
                            <i class="bi bi-search text-teal"></i>
                            <input type="search" id="cliSearchInput" placeholder="Buscar cliente, RFC, correo o ID..." aria-label="Buscar cliente">
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <div class="agenda-toolbar-tier3">
            <div class="container-fluid px-1 px-md-2">
                <div class="tier3-kpi-strip">
                    <div class="tier3-kpi-group">
                        <span class="tier3-kpi-chip"><i class="bi bi-people-fill text-primary"></i>Cartera: <strong id="kpiCliTotal">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-person-lines-fill text-info"></i>Prospectos: <strong id="kpiCliPros">0</strong></span>
                        <span class="tier3-kpi-chip"><i class="bi bi-check-circle-fill text-teal"></i>Activos: <span class="kpi-accent" id="kpiCliAct">0</span></span>
                        <span class="tier3-kpi-chip d-none d-lg-inline-flex"><i class="bi bi-shield-lock-fill text-teal"></i>B&oacute;veda: <strong>dat/crm/crm_clientes.dat</strong></span>
                    </div>
                    <a href="crm_ventas.pl" class="tier3-link-btn" title="Abrir Configurador Tenant SaaS (Blindado)">
                        <i class="bi bi-shop"></i><span>Desplegar Tenant en CRM Ventas</span>
                    </a>
                </div>
            </div>
        </div>
    </header>

    <!-- TABLA PRINCIPAL SERVER-SIDE (10 COLUMNAS + CHECKBOX) -->
    <section class="card card-mobile-flush shadow-sm mb-4 crm-table-card">
        <div class="card-body p-2 p-md-3">
            <div class="table-responsive">
                <table id="tablaCrmClientes" class="table table-diamond w-100 m-0 border-0">
                    <thead>
                        <tr>
                            <th style="width:32px;"><input type="checkbox" class="form-check-input" id="chkAllClientes" aria-label="Seleccionar todos"></th>
                            <th>ID</th>
                            <th>CLIENTE</th>
                            <th>CONTACTO</th>
                            <th>CORREO</th>
                            <th>TEL&Eacute;FONO</th>
                            <th>SUSCRIPCIONES</th>
                            <th>ESTADO</th>
                            <th>SALDO PEND.</th>
                            <th>PR&Oacute;X. VENC.</th>
                            <th class="text-end">ACCIONES</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                </table>
            </div>
        </div>
    </section>
</div>

<!-- DRAWER LATERAL RÁPIDO DE CONSULTA -->
<div class="offcanvas offcanvas-end crm-drawer-panel" tabindex="-1" id="crmClienteDrawer" aria-labelledby="crmDrawerCliTitle">
    <div class="offcanvas-header crm-drawer-header">
        <div>
            <h6 class="offcanvas-title fw-bold mb-0" id="crmDrawerCliTitle">Ficha R&aacute;pida del Cliente</h6>
            <small class="text-white-50" id="crmDrawerCliSub">Cargando...</small>
        </div>
        <button type="button" class="btn-close" data-bs-dismiss="offcanvas" aria-label="Cerrar"></button>
    </div>
    <div class="offcanvas-body bg-light d-flex flex-column gap-3" id="crmDrawerCliBody">
        <div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>
    </div>
</div>

<!-- MODAL ALTA / EDICIÓN DE CLIENTE O PROSPECTO -->
<div class="modal fade modal-diamond crm-modal-diamond" id="modalCrmCliente" tabindex="-1" aria-hidden="true">
    <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
        <div class="modal-content">
            <form id="formCrmCliente">
                <input type="hidden" name="action" value="save">
                <input type="hidden" name="id_cliente" id="cli_id" value="">
                <div class="modal-header">
                    <div class="d-flex align-items-center gap-2">
                        <span class="crm-modal-icon"><i class="bi bi-building-add"></i></span>
                        <div>
                            <h5 class="modal-title mb-0" id="modalClienteTitulo">Nuevo Cliente / Prospecto</h5>
                            <small class="text-white-50">Estado comercial independiente de sus suscripciones</small>
                        </div>
                    </div>
                    <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body d-flex flex-column gap-3">
                    <div class="row g-2">
                        <div class="col-md-6">
                            <label class="form-label-compact" for="cli_nombre">Nombre Comercial *</label>
                            <input type="text" class="form-control form-control-compact" id="cli_nombre" name="nombre_comercial" required placeholder="Ej: Cl&iacute;nica Dental Norte">
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="cli_razon">Raz&oacute;n Social</label>
                            <input type="text" class="form-control form-control-compact" id="cli_razon" name="razon_social" placeholder="Opcional (ej. Servicios M&eacute;dicos SA de CV)">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="cli_tipo">Tipo de Cliente</label>
                            <select class="form-select form-control-compact" id="cli_tipo" name="tipo_cliente">
                                <option value="Consultorio Individual">Consultorio Individual</option>
                                <option value="Clínica" selected>Cl&iacute;nica</option>
                                <option value="Hospital">Hospital</option>
                                <option value="Cadena Multi-Sucursal">Cadena Multi-Sucursal</option>
                                <option value="Institución CLUES">Instituci&oacute;n CLUES</option>
                                <option value="Laboratorio / Imagenología">Laboratorio / Imagenolog&iacute;a</option>
                            </select>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="cli_rfc">RFC (Opcional)</label>
                            <input type="text" class="form-control form-control-compact text-uppercase" id="cli_rfc" name="rfc" maxlength="13" placeholder="ABC123456T89">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="cli_estado">Estado Comercial *</label>
                            <select class="form-select form-control-compact" id="cli_estado" name="estado_comercial" required>
                                <option value="Prospecto">Prospecto</option>
                                <option value="Activo">Activo</option>
                                <option value="Inactivo">Inactivo</option>
                            </select>
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="cli_contacto">Contacto Principal *</label>
                            <input type="text" class="form-control form-control-compact" id="cli_contacto" name="contacto_principal" required placeholder="Ej: Dra. Laura M&eacute;ndez">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="cli_correo">Correo Principal *</label>
                            <input type="email" class="form-control form-control-compact" id="cli_correo" name="correo" required placeholder="contacto\@clinica.com">
                        </div>
                        <div class="col-md-4">
                            <label class="form-label-compact" for="cli_telefono">Tel&eacute;fono / WhatsApp</label>
                            <input type="text" class="form-control form-control-compact" id="cli_telefono" name="telefono" placeholder="55 1234 5678">
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="cli_origen">Origen del Lead / Cliente</label>
                            <select class="form-select form-control-compact" id="cli_origen" name="origen">
                                <option value="Prospección Directa">Prospecci&oacute;n Directa</option>
                                <option value="WhatsApp / Landing">WhatsApp / Landing</option>
                                <option value="Referido">Referido</option>
                                <option value="Deck Comercial">Deck Comercial</option>
                                <option value="Tenant Existente">Tenant Existente</option>
                            </select>
                        </div>
                        <div class="col-md-6">
                            <label class="form-label-compact" for="cli_org_saas">ID Tenant SaaS Vinculado (Opcional)</label>
                            <input type="text" class="form-control form-control-compact font-monospace" id="cli_org_saas" name="id_org_saas" placeholder="Ej: 723800 (solo referencia)">
                        </div>
                        $bloque_ej_modal
                        <div class="col-12">
                            <label class="form-label-compact" for="cli_notas">Notas Comerciales</label>
                            <textarea class="form-control" id="cli_notas" name="notas" rows="2" placeholder="Observaciones relevantes del seguimiento comercial..."></textarea>
                        </div>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-sm btn-light border rounded-pill px-4 fw-semibold crm-mobile-touch-btn" data-bs-dismiss="modal">Cancelar</button>
                    <button type="submit" class="btn btn-sm btn-blue-deep rounded-pill px-4 fw-bold crm-mobile-touch-btn"><i class="bi bi-check2-circle me-1"></i>Guardar Cliente</button>
                </div>
            </form>
        </div>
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
<script src="../js/crm_clientes.js?v=$^T"></script>
HTML

render_bottom_nav('crm_clientes');

print <<HTML;
</body>
</html>
HTML
1;
