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
    var CAN_DELETE  = root.dataset.canDelete === '1';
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

    function compactBadgeSub(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', texto: fallback || 'N/A' };
        var cls = String(obj.clase || '');
        var tone = 'neu';
        if (cls.indexOf('verde') !== -1) tone = 'ok';
        else if (cls.indexOf('azul') !== -1) tone = 'info';
        else if (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1) tone = 'warn';
        else if (cls.indexOf('rojo') !== -1) tone = 'err';
        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc(obj.texto) + '</span>';
    }

    function stackSub(primary, secondary, align) {
        var cls = align === 'right' ? ' align-end' : (align === 'center' ? ' align-center' : '');
        var sub = secondary ? ('<span class="crm-rep-secondary">' + secondary + '</span>') : '';
        return '<div class="crm-rep-stack' + cls + '"><span class="crm-rep-primary">' + primary + '</span>' + sub + '</div>';
    }

    function initDataTable() {
        var expOpts = { columns: [0, 1, 2, 3, 4], orthogonal: 'export' };
        dtSubs = $('#tablaCrmSuscripciones').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[0, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: [
                { extend: 'copy',  exportOptions: expOpts },
                { extend: 'excel', title: 'OSpulso CRM - Suscripciones SaaS', exportOptions: expOpts },
                { extend: 'csv',   title: 'OSpulso_CRM_Suscripciones', exportOptions: expOpts },
                { extend: 'pdf',   title: 'OSpulso CRM - Suscripciones SaaS', orientation: 'landscape', exportOptions: expOpts },
                { extend: 'print', title: 'OSpulso CRM - Suscripciones SaaS', exportOptions: expOpts }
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
                    var sumMrr = 0;
                    pageRowsCache.forEach(function (r) { sumMrr += parseFloat(r.MRR_NORMALIZADO || 0); });
                    var tfRes = document.getElementById('tfootSubResumen');
                    var tfMrr = document.getElementById('tfootSubMrr');
                    if (tfRes) tfRes.textContent = 'Total en vista: ' + pageRowsCache.length + ' suscripci\u00f3n(es)';
                    if (tfMrr) tfMrr.textContent = 'MRR: ' + money(sumMrr);
                    return pageRowsCache;
                }
            },
            columns: [
                {
                    data: 'ID_SUSCRIPCION',
                    createdCell: function (td) { td.setAttribute('data-label', 'Suscripción / Cliente'); },
                    render: function (id, type, row) {
                        if (type !== 'display') return (row.CLIENTE_NOMBRE || '') + ' (' + (id || '') + ' - ' + (row.ID_CLIENTE || '') + ')';
                        var ex = String(row.EXCEPCION_NO_BLOQUEAR) === '1'
                            ? ' <span class="crm-rep-badge crm-rep-badge-info ms-1">No-Bloqueo</span>' : '';
                        var lnk = '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '" class="crm-rep-primary text-decoration-none">' + esc(row.CLIENTE_NOMBRE) + '</a>';
                        return stackSub(lnk, esc(id) + ' &bull; ' + esc(row.ID_CLIENTE) + ex);
                    }
                },
                {
                    data: 'PLAN_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'Producto / Plan'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return (d || '') + ' (' + (row.PRODUCTO_NOMBRE || '') + ' - ' + (row.PERIODICIDAD || '') + ')';
                        return stackSub(esc(d), esc(row.PRODUCTO_NOMBRE) + ' &bull; ' + esc(row.PERIODICIDAD) + ' (' + esc(row.POLITICA_RENOVACION) + ')');
                    }
                },
                {
                    data: 'FECHA_FIN',
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Vigencia'); },
                    render: function (d, type, row) {
                        var sub = (row.DIAS_RESTANTES !== null && row.DIAS_RESTANTES !== undefined)
                            ? (row.DIAS_RESTANTES >= 0 ? ('En ' + row.DIAS_RESTANTES + 'd') : ('Hace ' + Math.abs(row.DIAS_RESTANTES) + 'd'))
                            : '';
                        if (type !== 'display') return (d || '') + ' (Ini: ' + (row.FECHA_INICIO || '') + (sub ? ' - ' + sub : '') + ')';
                        return stackSub(esc(d), 'Ini: ' + esc(row.FECHA_INICIO) + (sub ? ' &bull; ' + esc(sub) : ''));
                    }
                },
                {
                    data: 'IMPORTE_NETO',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Importe / MRR'); },
                    render: function (d, type, row) {
                        var desc = parseFloat(row.DESCUENTO_PCT || 0) > 0 ? (' (-' + row.DESCUENTO_PCT + '%)') : '';
                        if (type !== 'display') return money(d) + ' / MRR ' + money(row.MRR_NORMALIZADO) + desc;
                        return stackSub('<span class="crm-rep-amount">' + money(d) + '</span>', 'MRR ' + money(row.MRR_NORMALIZADO) + esc(desc), 'right');
                    }
                },
                {
                    data: 'ESTADO_EFECTIVO',
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estado / Acceso SaaS'); },
                    render: function (d, type, row) {
                        var st1 = (row.BADGE && row.BADGE.texto) ? row.BADGE.texto : (d || '');
                        var st2 = (row.BADGE_ACCESO && row.BADGE_ACCESO.texto) ? row.BADGE_ACCESO.texto : (row.ESTADO_ACCESO || '');
                        if (type !== 'display') return st1 + ' / Acceso: ' + st2;
                        return stackSub(compactBadgeSub(row.BADGE, d), compactBadgeSub(row.BADGE_ACCESO, row.ESTADO_ACCESO), 'center');
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return '';
                        var sid = esc(row.ID_SUSCRIPCION);
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-sub-drawer" data-id="' + sid + '" title="Ver detalle y acciones en Drawer"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<button type="button" class="crm-rep-row-btn js-sub-menu" data-id="' + sid + '" aria-expanded="false" title="Men&uacute; de acciones"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function openSubContextMenu(btn, sub) {
        if (!window.CrmContextMenu || !sub) return;
        var est = sub.ESTADO_ADMIN || '';
        var items = [
            { label: 'Ver detalle e historial', icon: 'bi-eye text-primary', onClick: function () { openSubDrawer(sub.ID_SUSCRIPCION); } }
        ];
        if (CAN_UPDATE) {
            items.push({ label: 'Editar condiciones', icon: 'bi-pencil-fill text-teal', onClick: function () { openSubModal(sub); } });
            items.push({ label: 'Renovar periodo', icon: 'bi-calendar-plus-fill text-success', onClick: function () { openRenewModal(sub); } });
            items.push({ label: 'Cambiar plan', icon: 'bi-shuffle text-info', onClick: function () { openChangePlanModal(sub); } });
            items.push({ label: 'Gracia / Excepción', icon: 'bi-hourglass-split text-warning', onClick: function () { openGraceModal(sub); } });
        }
        items.push({ divider: true });
        items.push({ label: 'Adeudos / Registrar pago', icon: 'bi-cash-coin text-warning', href: 'crm_cobranza.pl?suscripcion=' + encodeURIComponent(sub.ID_SUSCRIPCION) });
        items.push({ label: 'Enviar recordatorio', icon: 'bi-envelope-fill text-teal', href: 'crm_comunicaciones.pl?cliente=' + encodeURIComponent(sub.ID_CLIENTE) + '&suscripcion=' + encodeURIComponent(sub.ID_SUSCRIPCION) + '&plantilla=PROXIMO_VENCIMIENTO&nuevo=1' });
        items.push({ label: 'Ver expediente cliente', icon: 'bi-person-vcard text-primary', href: 'crm_expediente.pl?id=' + encodeURIComponent(sub.ID_CLIENTE) });

        if (CAN_UPDATE || CAN_DELETE) {
            items.push({ divider: true });
            var accSt = (sub.ESTADO_ACCESO || '').toLowerCase();
            if (CAN_UPDATE && accSt !== 'habilitado') {
                items.push({
                    label: 'Desbloquear Acceso SaaS',
                    icon: 'bi-unlock-fill text-success',
                    cls: 'text-success',
                    onClick: function () { desbloquearAccesoSaas(sub); }
                });
            }
            if (CAN_UPDATE && accSt === 'pendiente_bloqueo') {
                items.push({
                    label: 'Confirmar bloqueo técnico',
                    icon: 'bi-shield-check text-primary',
                    cls: 'text-primary',
                    onClick: function () { confirmAccessTecnico(sub); }
                });
            }
            if (CAN_UPDATE && est === 'Pendiente') {
                items.push({ label: 'Activar servicio', icon: 'bi-play-circle-fill text-success', cls: 'text-success', onClick: function () { openOpSensibleModal(sub, 'activate'); } });
            }
            if (CAN_UPDATE && est !== 'Suspendida' && est !== 'Cancelada') {
                items.push({ label: 'Suspender', icon: 'bi-pause-octagon-fill text-danger', cls: 'text-danger', onClick: function () { openOpSensibleModal(sub, 'suspend'); } });
            }
            if (CAN_UPDATE && (est === 'Suspendida' || est === 'Vencida')) {
                items.push({ label: 'Reactivar', icon: 'bi-arrow-counterclockwise text-success', cls: 'text-success', onClick: function () { openOpSensibleModal(sub, 'reactivate'); } });
            }
            if (CAN_UPDATE && est !== 'Cancelada') {
                items.push({ label: 'Cancelar contratación', icon: 'bi-x-circle-fill text-secondary', cls: 'text-secondary', onClick: function () { openOpSensibleModal(sub, 'cancel'); } });
            }
            if (CAN_DELETE) {
                items.push({ label: 'Eliminar suscripción', icon: 'bi-trash3-fill text-danger', cls: 'text-danger', onClick: function () { eliminarSuscripcion(sub); } });
            }
        }
        window.CrmContextMenu.open(btn, items);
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
                var accSt  = (s.ESTADO_ACCESO || '').toLowerCase();
                var botonesHtml = '';
                botonesHtml += '<a href="crm_expediente.pl?id=' + encodeURIComponent(s.ID_CLIENTE) + '#tab-suscripciones" class="crm-drw-btn crm-drw-btn-primary crm-drw-btn-full"><i class="bi bi-person-vcard"></i><span>Ir al Expediente 360&deg;</span></a>';
                if (CAN_UPDATE) {
                    if (accSt !== 'habilitado') {
                        botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-primary crm-drw-btn-full js-drw-unlock-acc"><i class="bi bi-unlock"></i><span>Desbloquear Acceso SaaS</span></button>';
                    }
                    if (accSt === 'pendiente_bloqueo') {
                        botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral crm-drw-btn-full js-drw-confirm-acc"><i class="bi bi-shield-check"></i><span>Confirmar Bloqueo</span></button>';
                    }
                    botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-edit"><i class="bi bi-pencil"></i><span>Editar</span></button>';
                    botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-renew"><i class="bi bi-calendar-plus"></i><span>Renovar</span></button>';
                    botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-cplan"><i class="bi bi-shuffle"></i><span>Cambiar Plan</span></button>';
                    botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-grace"><i class="bi bi-hourglass-split"></i><span>Gracia / Excep.</span></button>';
                    if (estAdm === 'Pendiente') {
                        botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-primary js-drw-op" data-op="activate"><i class="bi bi-play-circle"></i><span>Activar</span></button>';
                    }
                    if (estAdm === 'Suspendida' || estAdm === 'Vencida') {
                        botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-primary js-drw-op" data-op="reactivate"><i class="bi bi-arrow-counterclockwise"></i><span>Reactivar</span></button>';
                    }
                    if (estAdm !== 'Suspendida' && estAdm !== 'Cancelada') {
                        botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-danger js-drw-op" data-op="suspend"><i class="bi bi-pause-octagon"></i><span>Suspender</span></button>';
                    }
                    if (estAdm !== 'Cancelada') {
                        botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-danger js-drw-op" data-op="cancel"><i class="bi bi-x-circle"></i><span>Cancelar</span></button>';
                    }
                }
                if (CAN_DELETE) {
                    botonesHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-danger crm-drw-btn-full js-drw-delete-sub"><i class="bi bi-trash3"></i><span>Eliminar Suscripci&oacute;n</span></button>';
                }

                var audHtml = (res.auditoria && res.auditoria.length)
                    ? '<div class="crm-timeline">' + res.auditoria.slice(0, 8).map(function (a) {
                        return '<div class="crm-timeline-item">'
                            + '<div class="d-flex justify-content-between align-items-baseline gap-2 small">'
                            + '  <span class="text-navy fw-medium">' + esc(a.ACCION) + '</span>'
                            + '  <span class="text-muted font-monospace">' + esc(a.FECHA_HORA) + '</span>'
                            + '</div>'
                            + '<div class="small text-secondary mt-1">' + esc(a.MOTIVO) + '</div>'
                            + '<div class="small text-muted mt-1">' + esc(a.USUARIO) + '</div></div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">Sin movimientos registrados.</div>';

                bodyEl.innerHTML = ''
                    + '<div class="crm-drawer-card">'
                    + '  <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">'
                    +      badgeHtml(s.BADGE, s.ESTADO_EFECTIVO)
                    +      badgeHtml(s.BADGE_ACCESO, s.ESTADO_ACCESO)
                    + '  </div>'
                    + '  <div class="crm-drawer-kv-list">'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Producto</span><span class="crm-drawer-kv-val">' + esc(s.PRODUCTO_NOMBRE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Periodo</span><span class="crm-drawer-kv-val">' + esc(s.FECHA_INICIO) + ' al ' + esc(s.FECHA_FIN) + ' (' + esc(s.PERIODICIDAD) + ')</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Importe neto / MRR</span><span class="crm-drawer-kv-val">' + money(s.IMPORTE_NETO) + ' &bull; MRR ' + money(s.MRR_NORMALIZADO) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Gracia / No-Bloqueo</span><span class="crm-drawer-kv-val">' + esc(s.DIAS_GRACIA) + ' d&iacute;as &bull; ' + (String(s.EXCEPCION_NO_BLOQUEAR) === '1' ? 'Excepci&oacute;n activa' : 'Sin excepci&oacute;n') + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Saldo adeudo</span><span class="crm-drawer-kv-val ' + (parseFloat(s.SALDO_ADEUDO) > 0 ? 'text-danger' : 'text-success') + '">' + money(s.SALDO_ADEUDO) + '</span></div>'
                    + '  </div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-sliders text-teal"></i><span>Acciones de Suscripci&oacute;n</span></div>'
                    + '  <div class="crm-drawer-actions-grid">' + botonesHtml + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-clock-history text-teal"></i><span>Historial Auditable</span></div>'
                    +    audHtml
                    + '</div>';
            });
    }

    function desbloquearAccesoSaas(sub) {
        Swal.fire({
            title: 'Desbloquear Acceso SaaS',
            text: 'Se habilitará el estado técnico de acceso de ' + sub.ID_SUSCRIPCION + ' (' + sub.CLIENTE_NOMBRE + ') en dat/crm/ sin alterar negocios.dat.',
            input: 'text',
            inputLabel: 'Motivo auditable *',
            inputValue: 'Desbloqueo / habilitación explícita de acceso SaaS',
            showCancelButton: true,
            confirmButtonColor: '#0A2A66',
            confirmButtonText: 'Desbloquear Acceso',
            cancelButtonText: 'Cancelar'
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'unlock_access');
            fd.append('id_suscripcion', sub.ID_SUSCRIPCION);
            fd.append('motivo', r.value || 'Desbloqueo explícito de acceso SaaS');
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtSubs) dtSubs.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });
    }

    function eliminarSuscripcion(sub) {
        Swal.fire({
            title: '¿Eliminar suscripción ' + sub.ID_SUSCRIPCION + '?',
            html: '<div class="small text-start">Se eliminará <strong>' + esc(sub.ID_SUSCRIPCION) + '</strong> (' + esc(sub.PLAN_NOMBRE) + ' — ' + esc(sub.CLIENTE_NOMBRE) + ') junto con sus cargos sin pagos aplicados.<br><span class="text-muted">Si tiene pagos cobrados, el sistema impedirá borrarla para proteger la conciliación.</span></div>',
            input: 'text',
            inputLabel: 'Motivo obligatorio de eliminación (Auditable) *',
            inputPlaceholder: 'Ej: Suscripción duplicada o creada por error',
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#B91C1C',
            confirmButtonText: 'Sí, eliminar suscripción',
            cancelButtonText: 'Cancelar',
            inputValidator: function (val) {
                if (!val || val.trim().length < 4) return 'Captura un motivo de al menos 4 caracteres.';
            }
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'delete');
            fd.append('id_suscripcion', sub.ID_SUSCRIPCION);
            fd.append('eliminar_cargos', '1');
            fd.append('motivo', r.value.trim());
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1600, showConfirmButton: false });
                        if (dtSubs) dtSubs.ajax.reload(null, false);
                    } else {
                        Swal.fire('Operación detenida', d.message, 'warning');
                    }
                });
        });
    }

    function confirmAccessTecnico(sub) {
        var esReact = (sub.ESTADO_ACCESO === 'pendiente_reactivacion');
        Swal.fire({
            title: esReact ? '¿Confirmar acceso habilitado?' : '¿Confirmar bloqueo técnico?',
            text: esReact
                ? 'Se confirmará el restablecimiento del acceso técnico de ' + sub.ID_SUSCRIPCION + ' en dat/crm/ (sin modificar negocios.dat).'
                : 'Se confirmará el bloqueo técnico de ' + sub.ID_SUSCRIPCION + ' en dat/crm/ (sin modificar negocios.dat).',
            icon: 'question',
            showCancelButton: true,
            confirmButtonColor: '#19B7A5',
            confirmButtonText: 'Sí, confirmar',
            cancelButtonText: 'Cancelar'
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'confirm_access');
            fd.append('id_suscripcion', sub.ID_SUSCRIPCION);
            fd.append('motivo', esReact ? 'Confirmación de reactivación de acceso' : 'Confirmación de bloqueo técnico');
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtSubs) dtSubs.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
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

            var menuBtn = ev.target.closest('.js-sub-menu');
            if (menuBtn) {
                ev.stopPropagation();
                var subObj = pageRowsCache.find(function (x) { return x.ID_SUSCRIPCION === menuBtn.getAttribute('data-id'); });
                if (subObj) openSubContextMenu(menuBtn, subObj);
            }
        });

        document.getElementById('crmDrawerSubBody')?.addEventListener('click', function (ev) {
            if (!currentDrawerSub) return;
            var s = currentDrawerSub;
            var drawerInst = bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmSubDrawer'));
            if (ev.target.closest('.js-drw-unlock-acc'))  { drawerInst.hide(); desbloquearAccesoSaas(s); return; }
            if (ev.target.closest('.js-drw-confirm-acc')) { drawerInst.hide(); confirmAccessTecnico(s); return; }
            if (ev.target.closest('.js-drw-delete-sub'))  { drawerInst.hide(); eliminarSuscripcion(s); return; }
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
