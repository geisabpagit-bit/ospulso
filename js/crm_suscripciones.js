/* ============================================================================
   OSpulso CRM SaaS — Fase 2: Gestor de Suscripciones 1:N (js/crm_suscripciones.js)
   DataTables Server-Side AJAX + 5 Modales + Drawer Detalle + Ciclo de Vida
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmSuscripcionesApp');
    if (!root) return;

    var API_URL     = root.dataset.apiUrl || '../api/crm_suscripciones_api.pl';
    var CAN_CREATE  = root.dataset.canCreate === '1';
    var CAN_UPDATE  = root.dataset.canUpdate === '1';
    var ABRIR_NUEVO = root.dataset.abrirNuevo === '1';
    var VER_INIT    = root.dataset.verInit || '';

    var dtSubs           = null;
    var estadoFiltro     = root.dataset.estadoInit || 'ALL';
    var clienteFiltro    = root.dataset.clienteInit || '';
    var pageRowsCache    = [];
    var currentDrawerSub = null;
    var metaCache      = { hoy: '', dias_gracia: 5, clientes: [], productos: [], planes: [] };

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function money(v) {
        var n = parseFloat(v || 0);
        return '$' + n.toLocaleString('es-MX', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    function badgeHtml(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', icono: 'bi-dash-circle-fill', texto: fallback || 'N/A' };
        return '<span class="crm-sem-badge ' + esc(obj.clase) + '"><i class="bi ' + esc(obj.icono) + '"></i>' + esc(obj.texto) + '</span>';
    }

    function mesesPeriodicidad(per) {
        var p = String(per || 'mensual').toLowerCase();
        if (p.indexOf('anual') !== -1) return 12;
        if (p.indexOf('semestral') !== -1) return 6;
        if (p.indexOf('trimestral') !== -1) return 3;
        if (p.indexOf('bimestral') !== -1) return 2;
        return 1;
    }

    function sumarMesesIso(iso, meses) {
        if (!iso || !/^\d{4}-\d{2}-\d{2}$/.test(iso)) return iso || '';
        var p = iso.split('-').map(Number);
        var dt = new Date(p[0], p[1] - 1, p[2]);
        var day = dt.getDate();
        dt.setDate(1);
        dt.setMonth(dt.getMonth() + meses);
        var maxDay = new Date(dt.getFullYear(), dt.getMonth() + 1, 0).getDate();
        dt.setDate(Math.min(day, maxDay));
        var m = String(dt.getMonth() + 1).padStart(2, '0');
        var d = String(dt.getDate()).padStart(2, '0');
        return dt.getFullYear() + '-' + m + '-' + d;
    }

    function updateNetoPreview() {
        var p   = parseFloat(document.getElementById('sub_precio')?.value || 0);
        var d   = parseFloat(document.getElementById('sub_descuento')?.value || 0);
        var per = document.getElementById('sub_periodicidad')?.value || 'Mensual';
        if (d < 0) d = 0;
        if (d > 100) d = 100;
        var neto = p * (1 - d / 100);
        var mrr  = neto / mesesPeriodicidad(per);
        var el   = document.getElementById('sub_neto_preview');
        if (el) el.value = money(neto) + ' (MRR ' + money(mrr) + '/mes)';
    }

    function recalcularFechaFin() {
        var ini = document.getElementById('sub_inicio')?.value || '';
        var per = document.getElementById('sub_periodicidad')?.value || 'Mensual';
        if (ini) {
            document.getElementById('sub_fin').value = sumarMesesIso(ini, mesesPeriodicidad(per));
        }
    }

    function populatePlanesForSelect(prodSelectId, planSelectId, selectedPlanId) {
        var prodId = document.getElementById(prodSelectId)?.value || '';
        var planEl = document.getElementById(planSelectId);
        if (!planEl) return;
        var list = metaCache.planes.filter(function (pl) {
            return !prodId || pl.ID_PRODUCTO === prodId;
        });
        if (!list.length) {
            planEl.innerHTML = '<option value="">Sin planes activos para este producto...</option>';
            return;
        }
        planEl.innerHTML = list.map(function (pl) {
            return '<option value="' + esc(pl.ID_PLAN) + '">' + esc(pl.NOMBRE) + ' — ' + money(pl.PRECIO_BASE) + ' (' + esc(pl.PERIODICIDAD) + ')</option>';
        }).join('');
        if (selectedPlanId) planEl.value = selectedPlanId;
    }

    function applyPlanDefaults(planId, precioElId, perElId, graciaElId) {
        var pl = metaCache.planes.find(function (x) { return x.ID_PLAN === planId; });
        if (!pl) return;
        if (precioElId) document.getElementById(precioElId).value = pl.PRECIO_BASE || '0.00';
        if (perElId)    document.getElementById(perElId).value    = pl.PERIODICIDAD || 'Mensual';
        if (graciaElId) document.getElementById(graciaElId).value = pl.DIAS_GRACIA_DEFAULT || metaCache.dias_gracia;
    }

    function cargarMetadata() {
        return fetch(API_URL + '?action=metadata', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') return;
                metaCache = res;

                var selFiltroProd = document.getElementById('filtroProductoSub');
                if (selFiltroProd) {
                    selFiltroProd.innerHTML = '<option value="ALL">Todos los productos</option>'
                        + (res.productos || []).map(function (p) {
                            return '<option value="' + esc(p.ID_PRODUCTO) + '">' + esc(p.NOMBRE) + '</option>';
                        }).join('');
                }

                var selCli = document.getElementById('sub_cliente');
                if (selCli) {
                    selCli.innerHTML = (res.clientes || []).length
                        ? res.clientes.map(function (c) {
                            return '<option value="' + esc(c.ID_CLIENTE) + '">' + esc(c.NOMBRE_COMERCIAL) + ' (' + esc(c.ID_CLIENTE) + ')</option>';
                        }).join('')
                        : '<option value="">Primero registre un cliente en Clientes y Prospectos...</option>';
                }

                ['sub_producto', 'cp_producto'].forEach(function (id) {
                    var el = document.getElementById(id);
                    if (!el) return;
                    el.innerHTML = (res.productos || []).length
                        ? res.productos.map(function (p) {
                            return '<option value="' + esc(p.ID_PRODUCTO) + '">' + esc(p.NOMBRE) + '</option>';
                        }).join('')
                        : '<option value="">Cree productos en Productos y Planes...</option>';
                });
            });
    }

    function syncClienteBanner() {
        var b = document.getElementById('subClienteFilterBanner');
        var l = document.getElementById('lblFiltroClienteSub');
        if (!b) return;
        if (clienteFiltro) {
            if (l) l.textContent = clienteFiltro;
            b.classList.remove('d-none');
        } else {
            b.classList.add('d-none');
        }
    }

    function initDataTable() {
        dtSubs = $('#tablaCrmSuscripciones').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            pageLength: 10,
            order: [[0, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"crm-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
            buttons: [
                { extend: 'copy',  exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6, 7, 8] } },
                { extend: 'excel', title: 'OSpulso CRM - Suscripciones SaaS', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6, 7, 8] } },
                { extend: 'csv',   title: 'OSpulso_CRM_Suscripciones', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6, 7, 8] } },
                { extend: 'pdf',   title: 'OSpulso CRM - Suscripciones SaaS', orientation: 'landscape', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6, 7, 8] } },
                { extend: 'print', title: 'OSpulso CRM - Suscripciones SaaS', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6, 7, 8] } }
            ],
            initComplete: function () {
                var slot = document.getElementById('subExportSlot');
                if (slot) this.api().buttons().container().appendTo(slot);
            },
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action      = 'list';
                    d.estado      = estadoFiltro;
                    d.id_cliente  = clienteFiltro;
                    d.id_producto = document.getElementById('filtroProductoSub')?.value || 'ALL';
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        var c = json.counters;
                        document.getElementById('cntSubAll').textContent      = c.all || 0;
                        document.getElementById('cntSubAct').textContent      = c.activas || 0;
                        document.getElementById('cntSubPorV').textContent     = c.por_vencer || 0;
                        document.getElementById('cntSubGrac').textContent     = c.en_gracia || 0;
                        document.getElementById('cntSubVenc').textContent     = c.vencidas || 0;
                        document.getElementById('cntSubSusp').textContent     = c.suspendidas || 0;
                        document.getElementById('cntSubCanc').textContent     = c.canceladas || 0;
                        document.getElementById('kpiSubTotal').textContent    = c.all || 0;
                        document.getElementById('kpiSubActivas').textContent  = c.activas || 0;
                        document.getElementById('kpiSubPorVencer').textContent = c.por_vencer || 0;
                        document.getElementById('kpiSubRiesgo').textContent   = (c.vencidas || 0) + (c.suspendidas || 0);
                    }
                    document.getElementById('kpiSubMrr').textContent = money(json.mrr_activo || 0);
                    pageRowsCache = json.data || [];
                    return pageRowsCache;
                }
            },
            columns: [
                {
                    data: 'ID_SUSCRIPCION',
                    createdCell: function (td) { td.setAttribute('data-label', 'ID'); },
                    render: function (id, type, row) {
                        var ex = String(row.EXCEPCION_NO_BLOQUEAR) === '1'
                            ? '<div class="small text-primary"><i class="bi bi-shield-fill-check me-1"></i>No-Bloqueo</div>' : '';
                        return '<strong class="font-monospace text-navy">' + esc(id) + '</strong>' + ex;
                    }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'CLIENTE'); },
                    render: function (nom, type, row) {
                        return '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '" class="fw-bold text-navy text-decoration-none d-block">' + esc(nom) + '</a>'
                            + '<span class="small text-muted font-monospace">' + esc(row.ID_CLIENTE) + '</span>';
                    }
                },
                {
                    data: 'PRODUCTO_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'PRODUCTO'); },
                    render: function (d) { return '<span class="small fw-semibold text-dark">' + esc(d) + '</span>'; }
                },
                {
                    data: 'PLAN_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'PLAN / PERIODICIDAD'); },
                    render: function (d, type, row) {
                        return '<div class="crm-row-title">' + esc(d) + '</div>'
                            + '<div class="crm-row-sub">' + esc(row.PERIODICIDAD) + ' &bull; ' + esc(row.POLITICA_RENOVACION) + '</div>';
                    }
                },
                {
                    data: 'FECHA_INICIO',
                    createdCell: function (td) { td.setAttribute('data-label', 'INICIO'); },
                    render: function (d) { return '<span class="crm-meta-val">' + esc(d) + '</span>'; }
                },
                {
                    data: 'FECHA_FIN',
                    createdCell: function (td) { td.setAttribute('data-label', 'VENCIMIENTO'); },
                    render: function (d, type, row) {
                        var sub = (row.DIAS_RESTANTES !== null && row.DIAS_RESTANTES !== undefined)
                            ? (row.DIAS_RESTANTES >= 0 ? ('En ' + row.DIAS_RESTANTES + ' d&iacute;a(s)') : ('Hace ' + Math.abs(row.DIAS_RESTANTES) + ' d&iacute;a(s)'))
                            : '';
                        return '<div class="crm-meta-val">' + esc(d) + '</div><div class="small text-muted">' + sub + '</div>';
                    }
                },
                {
                    data: 'IMPORTE_NETO',
                    createdCell: function (td) { td.setAttribute('data-label', 'IMPORTE'); },
                    render: function (d, type, row) {
                        var desc = parseFloat(row.DESCUENTO_PCT || 0) > 0 ? (' (-' + esc(row.DESCUENTO_PCT) + '%)') : '';
                        return '<div class="fw-bold text-navy">' + money(d) + '</div>'
                            + '<div class="small text-teal">MRR ' + money(row.MRR_NORMALIZADO) + desc + '</div>';
                    }
                },
                {
                    data: 'ESTADO_EFECTIVO',
                    createdCell: function (td) { td.setAttribute('data-label', 'ESTADO ADMIN'); },
                    render: function (d, type, row) { return badgeHtml(row.BADGE, d); }
                },
                {
                    data: 'ESTADO_ACCESO',
                    createdCell: function (td) { td.setAttribute('data-label', 'ACCESO SAAS'); },
                    render: function (d, type, row) { return badgeHtml(row.BADGE_ACCESO, d); }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end',
                    createdCell: function (td) { td.setAttribute('data-label', 'ACCIONES'); },
                    render: function (d, type, row) {
                        var sid = esc(row.ID_SUSCRIPCION);
                        var est = row.ESTADO_ADMIN || '';
                        return '<div class="crm-actions-wrap">'
                            + '<button type="button" class="crm-act-btn crm-act-teal js-sub-drawer" data-id="' + sid + '" title="Ver detalle y trazabilidad"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<div class="dropdown d-inline-block">'
                            + '  <button type="button" class="crm-act-btn crm-act-edit js-ctx-dropdown" data-bs-toggle="dropdown" aria-expanded="false" title="Acciones de suscripci&oacute;n"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '  <ul class="dropdown-menu dropdown-menu-end shadow-lg border-0 rounded-4 small crm-context-menu">'
                            + '    <li><button type="button" class="dropdown-item py-1 js-sub-drawer" data-id="' + sid + '"><i class="bi bi-eye text-primary me-2"></i>Ver detalle e historial</button></li>'
                            + (CAN_UPDATE ? '<li><button type="button" class="dropdown-item py-1 js-sub-edit" data-id="' + sid + '"><i class="bi bi-pencil-fill text-teal me-2"></i>Editar condiciones</button></li>' : '')
                            + (CAN_UPDATE ? '<li><button type="button" class="dropdown-item py-1 js-sub-renew" data-id="' + sid + '"><i class="bi bi-calendar-plus-fill text-success me-2"></i>Renovar periodo</button></li>' : '')
                            + (CAN_UPDATE ? '<li><button type="button" class="dropdown-item py-1 js-sub-cplan" data-id="' + sid + '"><i class="bi bi-shuffle text-info me-2"></i>Cambiar plan</button></li>' : '')
                            + (CAN_UPDATE ? '<li><button type="button" class="dropdown-item py-1 js-sub-grace" data-id="' + sid + '"><i class="bi bi-hourglass-split text-warning me-2"></i>Gracia / Excepci&oacute;n</button></li>' : '')
                            + '    <li><hr class="dropdown-divider my-1"></li>'
                            + '    <li><a class="dropdown-item py-1" href="crm_saas_hub.pl?mod=cobranza&suscripcion=' + encodeURIComponent(row.ID_SUSCRIPCION) + '"><i class="bi bi-cash-coin text-warning me-2"></i>Adeudos / Registrar pago</a></li>'
                            + '    <li><a class="dropdown-item py-1" href="crm_saas_hub.pl?mod=comunicaciones&suscripcion=' + encodeURIComponent(row.ID_SUSCRIPCION) + '"><i class="bi bi-envelope-fill text-teal me-2"></i>Enviar recordatorio</a></li>'
                            + '    <li><a class="dropdown-item py-1" href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '"><i class="bi bi-person-vcard text-primary me-2"></i>Ver expediente cliente</a></li>'
                            + (CAN_UPDATE ? '<li><hr class="dropdown-divider my-1"></li>' : '')
                            + (CAN_UPDATE && est === 'Pendiente' ? '<li><button type="button" class="dropdown-item py-1 text-success fw-semibold js-sub-op" data-op="activate" data-id="' + sid + '"><i class="bi bi-play-circle-fill me-2"></i>Activar servicio</button></li>' : '')
                            + (CAN_UPDATE && est !== 'Suspendida' && est !== 'Cancelada' ? '<li><button type="button" class="dropdown-item py-1 text-danger js-sub-op" data-op="suspend" data-id="' + sid + '"><i class="bi bi-pause-octagon-fill me-2"></i>Suspender</button></li>' : '')
                            + (CAN_UPDATE && (est === 'Suspendida' || est === 'Vencida') ? '<li><button type="button" class="dropdown-item py-1 text-success fw-semibold js-sub-op" data-op="reactivate" data-id="' + sid + '"><i class="bi bi-arrow-counterclockwise me-2"></i>Reactivar</button></li>' : '')
                            + (CAN_UPDATE && est !== 'Cancelada' ? '<li><button type="button" class="dropdown-item py-1 text-secondary js-sub-op" data-op="cancel" data-id="' + sid + '"><i class="bi bi-x-circle-fill me-2"></i>Cancelar contrataci&oacute;n</button></li>' : '')
                            + '  </ul>'
                            + '</div></div>';
                    }
                }
            ],
            drawCallback: function () {
                if (window.bootstrap && window.bootstrap.Dropdown) {
                    document.querySelectorAll('#tablaCrmSuscripciones .js-ctx-dropdown').forEach(function (btn) {
                        window.bootstrap.Dropdown.getOrCreateInstance(btn, {
                            popperConfig: { strategy: 'fixed' }
                        });
                    });
                }
            }
        });
    }

    function openSubModal(sub) {
        if (!metaCache.clientes.length || !metaCache.planes.length) {
            Swal.fire('Catálogos requeridos', 'Asegúrate de tener al menos 1 cliente en Clientes y 1 plan activo en Productos y Planes.', 'info');
            return;
        }
        var form = document.getElementById('formCrmSuscripcion');
        form.reset();
        document.getElementById('sub_id').value = sub ? sub.ID_SUSCRIPCION : '';
        document.getElementById('modalSubTitulo').textContent = sub ? ('Editar Condiciones ' + sub.ID_SUSCRIPCION) : 'Nueva Suscripción SaaS';
        document.getElementById('sub_cliente').disabled = !!sub;
        document.getElementById('wrapSubEstadoInit').classList.toggle('d-none', !!sub);
        document.getElementById('wrapSubGenCargo').classList.toggle('d-none', !!sub);

        if (sub) {
            document.getElementById('sub_cliente').value      = sub.ID_CLIENTE || '';
            document.getElementById('sub_producto').value     = sub.ID_PRODUCTO || '';
            populatePlanesForSelect('sub_producto', 'sub_plan', sub.ID_PLAN);
            document.getElementById('sub_periodicidad').value = sub.PERIODICIDAD || 'Mensual';
            document.getElementById('sub_precio').value       = sub.PRECIO_CONTRATADO || '0.00';
            document.getElementById('sub_descuento').value    = sub.DESCUENTO_PCT || '0';
            document.getElementById('sub_inicio').value       = sub.FECHA_INICIO || metaCache.hoy;
            document.getElementById('sub_fin').value          = sub.FECHA_FIN || metaCache.hoy;
            document.getElementById('sub_gracia').value       = sub.DIAS_GRACIA || metaCache.dias_gracia;
            document.getElementById('sub_politica').value     = sub.POLITICA_RENOVACION || 'Manual';
            document.getElementById('sub_excepcion').checked  = String(sub.EXCEPCION_NO_BLOQUEAR) === '1';
            document.getElementById('sub_motivo').value       = '';
        } else {
            if (clienteFiltro) document.getElementById('sub_cliente').value = clienteFiltro;
            populatePlanesForSelect('sub_producto', 'sub_plan', '');
            var firstPlanId = document.getElementById('sub_plan').value;
            applyPlanDefaults(firstPlanId, 'sub_precio', 'sub_periodicidad', 'sub_gracia');
            document.getElementById('sub_inicio').value = metaCache.hoy;
            recalcularFechaFin();
            document.getElementById('sub_generar_cargo').checked = true;
        }
        updateNetoPreview();
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmSuscripcion')).show();
    }

    function openRenewModal(sub) {
        document.getElementById('formRenovarSub').reset();
        document.getElementById('ren_id_sub').value = sub.ID_SUSCRIPCION;
        document.getElementById('ren_subtitle').textContent = sub.ID_SUSCRIPCION + ' • ' + sub.CLIENTE_NOMBRE;
        var baseIni = (sub.FECHA_FIN && sub.FECHA_FIN >= metaCache.hoy) ? sub.FECHA_FIN : metaCache.hoy;
        document.getElementById('ren_inicio').value = baseIni;
        document.getElementById('ren_fin').value    = sumarMesesIso(baseIni, mesesPeriodicidad(sub.PERIODICIDAD));
        document.getElementById('ren_precio').value = sub.PRECIO_CONTRATADO || '0.00';
        document.getElementById('ren_desc').value   = sub.DESCUENTO_PCT || '0';
        document.getElementById('ren_gen_cargo').checked = true;
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalRenovarSub')).show();
    }

    function openChangePlanModal(sub) {
        document.getElementById('formCambiarPlanSub').reset();
        document.getElementById('cp_id_sub').value = sub.ID_SUSCRIPCION;
        document.getElementById('cp_subtitle').textContent = sub.ID_SUSCRIPCION + ' • Actual: ' + sub.PLAN_NOMBRE;
        document.getElementById('cp_producto').value = sub.ID_PRODUCTO || '';
        populatePlanesForSelect('cp_producto', 'cp_plan', sub.ID_PLAN);
        document.getElementById('cp_per').value    = sub.PERIODICIDAD || 'Mensual';
        document.getElementById('cp_precio').value = sub.PRECIO_CONTRATADO || '0.00';
        document.getElementById('cp_desc').value   = sub.DESCUENTO_PCT || '0';
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCambiarPlanSub')).show();
    }

    function openGraceModal(sub) {
        document.getElementById('formGraciaSub').reset();
        document.getElementById('gr_id_sub').value       = sub.ID_SUSCRIPCION;
        document.getElementById('gr_subtitle').textContent = sub.ID_SUSCRIPCION + ' • ' + sub.CLIENTE_NOMBRE;
        document.getElementById('gr_dias').value         = sub.DIAS_GRACIA || metaCache.dias_gracia;
        document.getElementById('gr_excepcion').checked  = String(sub.EXCEPCION_NO_BLOQUEAR) === '1';
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalGraciaSub')).show();
    }

    function openOpSensibleModal(sub, op) {
        var metaOp = {
            activate:   { title: 'Activar Suscripción',   btn: 'Activar Servicio',   cls: 'btn-success', msg: 'Se cambiará el estado administrativo a Activa y acceso a habilitado.' },
            suspend:    { title: 'Suspender Suscripción', btn: 'Confirmar Suspensión', cls: 'btn-danger',  msg: 'Se marcará como Suspendida y se registrará la solicitud de bloqueo en dat/crm/crm_access_log.dat (sin alterar datos del cliente ni negocios.dat).' },
            reactivate: { title: 'Reactivar Suscripción', btn: 'Confirmar Reactivación', cls: 'btn-success', msg: 'Se restablecerá a Activa y se registrará la solicitud de reactivación técnica auditable.' },
            cancel:     { title: 'Cancelar Contratación', btn: 'Confirmar Cancelación', cls: 'btn-danger',  msg: 'La contratación quedará terminada (Cancelada). El historial y los datos se conservan intactos.' }
        }[op];
        if (!metaOp) return;

        document.getElementById('formAccionSensibleSub').reset();
        document.getElementById('op_id_sub').value = sub.ID_SUSCRIPCION;
        document.getElementById('op_tipo').value   = op;
        document.getElementById('op_titulo').textContent    = metaOp.title + ' • ' + sub.ID_SUSCRIPCION;
        document.getElementById('op_subtitle').textContent  = sub.CLIENTE_NOMBRE + ' — ' + sub.PLAN_NOMBRE;
        document.getElementById('op_warning_box').textContent = metaOp.msg;

        var btn = document.getElementById('btnConfirmarOpSensible');
        btn.className = 'btn btn-sm rounded-pill px-4 fw-bold crm-mobile-touch-btn ' + metaOp.cls;
        btn.textContent = metaOp.btn;

        var hasExcep = (op === 'suspend' && String(sub.EXCEPCION_NO_BLOQUEAR) === '1');
        document.getElementById('wrapForzarExcep').classList.toggle('d-none', !hasExcep);
        document.getElementById('op_forzar_excep').required = hasExcep;

        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalAccionSensibleSub')).show();
    }

    function openSubDrawer(idSub) {
        var drawerEl = document.getElementById('crmSubDrawer');
        var bodyEl   = document.getElementById('crmDrawerSubBody');
        document.getElementById('crmDrawerSubTitle').textContent = 'Cargando ' + idSub + '...';
        document.getElementById('crmDrawerSubInfo').textContent  = 'Consultando condiciones y trazabilidad';
        bodyEl.innerHTML = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get&id_suscripcion=' + encodeURIComponent(idSub), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message) + '</div>';
                    return;
                }
                var s = res.suscripcion;
                currentDrawerSub = s;
                document.getElementById('crmDrawerSubTitle').textContent = s.ID_SUSCRIPCION + ' • ' + s.PLAN_NOMBRE;
                document.getElementById('crmDrawerSubInfo').textContent  = s.CLIENTE_NOMBRE + ' (' + s.ID_CLIENTE + ')';

                var estAdm = s.ESTADO_ADMIN || '';
                var drawerActionsHtml = '';
                if (CAN_UPDATE) {
                    drawerActionsHtml = ''
                        + '<div class="bg-white border rounded-3 p-3">'
                        + '  <div class="small fw-bold text-navy mb-2"><i class="bi bi-sliders text-teal me-1"></i>Acciones de Ciclo de Vida</div>'
                        + '  <div class="crm-drawer-actions-grid">'
                        + '    <button type="button" class="btn btn-sm btn-outline-primary rounded-pill fw-bold crm-mobile-touch-btn js-drw-edit"><i class="bi bi-pencil-fill me-1"></i>Editar</button>'
                        + '    <button type="button" class="btn btn-sm btn-success rounded-pill fw-bold crm-mobile-touch-btn js-drw-renew"><i class="bi bi-calendar-plus-fill me-1"></i>Renovar</button>'
                        + '    <button type="button" class="btn btn-sm btn-outline-info rounded-pill fw-bold crm-mobile-touch-btn js-drw-cplan"><i class="bi bi-shuffle me-1"></i>Cambiar Plan</button>'
                        + '    <button type="button" class="btn btn-sm btn-outline-warning text-dark rounded-pill fw-bold crm-mobile-touch-btn js-drw-grace"><i class="bi bi-hourglass-split me-1"></i>Gracia / Excep.</button>'
                        + (estAdm === 'Pendiente' ? '<button type="button" class="btn btn-sm btn-success rounded-pill fw-bold crm-mobile-touch-btn js-drw-op" data-op="activate"><i class="bi bi-play-circle-fill me-1"></i>Activar</button>' : '')
                        + (estAdm !== 'Suspendida' && estAdm !== 'Cancelada' ? '<button type="button" class="btn btn-sm btn-outline-danger rounded-pill fw-bold crm-mobile-touch-btn js-drw-op" data-op="suspend"><i class="bi bi-pause-octagon-fill me-1"></i>Suspender</button>' : '')
                        + ((estAdm === 'Suspendida' || estAdm === 'Vencida') ? '<button type="button" class="btn btn-sm btn-success rounded-pill fw-bold crm-mobile-touch-btn js-drw-op" data-op="reactivate"><i class="bi bi-arrow-counterclockwise me-1"></i>Reactivar</button>' : '')
                        + (estAdm !== 'Cancelada' ? '<button type="button" class="btn btn-sm btn-outline-secondary rounded-pill fw-bold crm-mobile-touch-btn js-drw-op" data-op="cancel"><i class="bi bi-x-circle-fill me-1"></i>Cancelar</button>' : '')
                        + '  </div>'
                        + '</div>';
                }

                var audHtml = (res.auditoria && res.auditoria.length)
                    ? '<div class="crm-timeline">' + res.auditoria.slice(0, 8).map(function (a) {
                        return '<div class="crm-timeline-item">'
                            + '<div class="d-flex justify-content-between small"><strong class="text-navy">' + esc(a.ACCION) + '</strong><span class="text-muted font-monospace">' + esc(a.FECHA_HORA) + '</span></div>'
                            + '<div class="small text-secondary">' + esc(a.MOTIVO) + '</div>'
                            + '<div class="small text-muted">' + esc(a.USUARIO) + '</div></div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">Sin movimientos registrados.</div>';

                bodyEl.innerHTML = ''
                    + '<div class="bg-white border rounded-3 p-3">'
                    + '  <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-2">'
                    +      badgeHtml(s.BADGE, s.ESTADO_EFECTIVO)
                    +      badgeHtml(s.BADGE_ACCESO, 'Acceso: ' + s.ESTADO_ACCESO)
                    + '  </div>'
                    + '  <div class="small mb-1"><strong>Producto:</strong> ' + esc(s.PRODUCTO_NOMBRE) + '</div>'
                    + '  <div class="small mb-1"><strong>Periodo:</strong> ' + esc(s.FECHA_INICIO) + ' al ' + esc(s.FECHA_FIN) + ' (' + esc(s.PERIODICIDAD) + ')</div>'
                    + '  <div class="small mb-1"><strong>Importe Neto:</strong> ' + money(s.IMPORTE_NETO) + ' &bull; <strong>MRR:</strong> ' + money(s.MRR_NORMALIZADO) + '</div>'
                    + '  <div class="small mb-1"><strong>Gracia:</strong> ' + esc(s.DIAS_GRACIA) + ' d&iacute;as &bull; <strong>Excepci&oacute;n No-Bloqueo:</strong> ' + (String(s.EXCEPCION_NO_BLOQUEAR) === '1' ? 'S&iacute;' : 'No') + '</div>'
                    + '  <div class="small mb-0"><strong>Saldo Adeudo:</strong> <strong class="' + (parseFloat(s.SALDO_ADEUDO) > 0 ? 'text-danger' : 'text-success') + '">' + money(s.SALDO_ADEUDO) + '</strong></div>'
                    + '</div>'
                    + drawerActionsHtml
                    + '<div class="bg-white border rounded-3 p-3">'
                    + '  <div class="small fw-bold text-navy mb-2"><i class="bi bi-clock-history text-teal me-1"></i>Historial Auditable</div>'
                    +    audHtml
                    + '</div>'
                    + '<div class="d-grid gap-2">'
                    + '  <a href="crm_expediente.pl?id=' + encodeURIComponent(s.ID_CLIENTE) + '#tab-suscripciones" class="btn btn-sm btn-blue-deep rounded-pill fw-bold crm-mobile-touch-btn"><i class="bi bi-person-vcard me-1"></i>Ir al Expediente 360&deg;</a>'
                    + '</div>';
            });
    }

    function submitFormModal(formEl, modalId) {
        var fd = new FormData(formEl);
        fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (d) {
                if (d.status === 'success') {
                    bootstrap.Modal.getOrCreateInstance(document.getElementById(modalId)).hide();
                    Swal.fire({ icon: 'success', title: d.message, timer: 1600, showConfirmButton: false });
                    if (dtSubs) dtSubs.ajax.reload(null, false);
                } else {
                    Swal.fire('Aviso', d.message || 'No se pudo completar la operación.', 'warning');
                }
            });
    }

    function bindEvents() {
        syncClienteBanner();
        if (estadoFiltro !== 'ALL') {
            document.querySelectorAll('#subsEstadoPills .btn-crm-filter-pill').forEach(function (b) {
                b.classList.toggle('active', b.getAttribute('data-estado') === estadoFiltro);
            });
        }

        document.getElementById('btnNuevaSuscripcion')?.addEventListener('click', function () { openSubModal(null); });
        document.getElementById('btnRecargarSubs')?.addEventListener('click', function () { if (dtSubs) dtSubs.ajax.reload(null, false); });

        document.getElementById('btnLimpiarFiltroCliente')?.addEventListener('click', function () {
            clienteFiltro = '';
            syncClienteBanner();
            if (dtSubs) dtSubs.ajax.reload();
        });

        document.querySelectorAll('#subsEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#subsEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtSubs) dtSubs.ajax.reload();
            });
        });

        document.getElementById('filtroProductoSub')?.addEventListener('change', function () { if (dtSubs) dtSubs.ajax.reload(); });

        var sTimer = null;
        document.getElementById('subSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtSubs) dtSubs.search(q).draw(); }, 250);
        });

        document.querySelectorAll('.js-sub-export').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (dtSubs && !isNaN(idx)) dtSubs.button(idx).trigger();
            });
        });

        document.getElementById('sub_producto')?.addEventListener('change', function () {
            populatePlanesForSelect('sub_producto', 'sub_plan', '');
            applyPlanDefaults(document.getElementById('sub_plan').value, 'sub_precio', 'sub_periodicidad', 'sub_gracia');
            recalcularFechaFin();
            updateNetoPreview();
        });

        document.getElementById('sub_plan')?.addEventListener('change', function () {
            applyPlanDefaults(this.value, 'sub_precio', 'sub_periodicidad', 'sub_gracia');
            recalcularFechaFin();
            updateNetoPreview();
        });

        document.getElementById('sub_periodicidad')?.addEventListener('change', function () { recalcularFechaFin(); updateNetoPreview(); });
        document.getElementById('sub_inicio')?.addEventListener('change', recalcularFechaFin);
        document.getElementById('sub_precio')?.addEventListener('input', updateNetoPreview);
        document.getElementById('sub_descuento')?.addEventListener('input', updateNetoPreview);

        document.getElementById('cp_producto')?.addEventListener('change', function () {
            populatePlanesForSelect('cp_producto', 'cp_plan', '');
            applyPlanDefaults(document.getElementById('cp_plan').value, 'cp_precio', 'cp_per', null);
        });
        document.getElementById('cp_plan')?.addEventListener('change', function () {
            applyPlanDefaults(this.value, 'cp_precio', 'cp_per', null);
        });

        document.getElementById('tablaCrmSuscripciones')?.addEventListener('click', function (ev) {
            var drw = ev.target.closest('.js-sub-drawer');
            if (drw) { openSubDrawer(drw.getAttribute('data-id')); return; }

            var ed = ev.target.closest('.js-sub-edit');
            if (ed) {
                var s = pageRowsCache.find(function (x) { return x.ID_SUSCRIPCION === ed.getAttribute('data-id'); });
                if (s) openSubModal(s);
                return;
            }
            var ren = ev.target.closest('.js-sub-renew');
            if (ren) {
                var s2 = pageRowsCache.find(function (x) { return x.ID_SUSCRIPCION === ren.getAttribute('data-id'); });
                if (s2) openRenewModal(s2);
                return;
            }
            var cp = ev.target.closest('.js-sub-cplan');
            if (cp) {
                var s3 = pageRowsCache.find(function (x) { return x.ID_SUSCRIPCION === cp.getAttribute('data-id'); });
                if (s3) openChangePlanModal(s3);
                return;
            }
            var gr = ev.target.closest('.js-sub-grace');
            if (gr) {
                var s4 = pageRowsCache.find(function (x) { return x.ID_SUSCRIPCION === gr.getAttribute('data-id'); });
                if (s4) openGraceModal(s4);
                return;
            }
            var opBtn = ev.target.closest('.js-sub-op');
            if (opBtn) {
                var s5 = pageRowsCache.find(function (x) { return x.ID_SUSCRIPCION === opBtn.getAttribute('data-id'); });
                if (s5) openOpSensibleModal(s5, opBtn.getAttribute('data-op'));
            }
        });

        document.getElementById('crmDrawerSubBody')?.addEventListener('click', function (ev) {
            if (!currentDrawerSub) return;
            var s = currentDrawerSub;
            var drawerInst = bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmSubDrawer'));
            if (ev.target.closest('.js-drw-edit'))  { drawerInst.hide(); openSubModal(s); return; }
            if (ev.target.closest('.js-drw-renew')) { drawerInst.hide(); openRenewModal(s); return; }
            if (ev.target.closest('.js-drw-cplan')) { drawerInst.hide(); openChangePlanModal(s); return; }
            if (ev.target.closest('.js-drw-grace')) { drawerInst.hide(); openGraceModal(s); return; }
            var opEl = ev.target.closest('.js-drw-op');
            if (opEl) { drawerInst.hide(); openOpSensibleModal(s, opEl.getAttribute('data-op')); }
        });

        document.getElementById('formCrmSuscripcion')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            document.getElementById('sub_cliente').disabled = false;
            submitFormModal(this, 'modalCrmSuscripcion');
        });
        document.getElementById('formRenovarSub')?.addEventListener('submit', function (ev) { ev.preventDefault(); submitFormModal(this, 'modalRenovarSub'); });
        document.getElementById('formCambiarPlanSub')?.addEventListener('submit', function (ev) { ev.preventDefault(); submitFormModal(this, 'modalCambiarPlanSub'); });
        document.getElementById('formGraciaSub')?.addEventListener('submit', function (ev) { ev.preventDefault(); submitFormModal(this, 'modalGraciaSub'); });
        document.getElementById('formAccionSensibleSub')?.addEventListener('submit', function (ev) { ev.preventDefault(); submitFormModal(this, 'modalAccionSensibleSub'); });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        cargarMetadata().then(function () {
            initDataTable();
            if (ABRIR_NUEVO && CAN_CREATE) {
                openSubModal(null);
            } else if (VER_INIT) {
                openSubDrawer(VER_INIT);
            }
        });
    });
})();
