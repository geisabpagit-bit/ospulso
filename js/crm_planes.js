/* ============================================================================
   OSpulso CRM SaaS — Fase 1: Productos y Planes (js/crm_planes.js)
   DataTables Server-Side AJAX + CRUD Modales + Cálculo MRR en vivo
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmPlanesApp');
    if (!root) return;

    var API_URL    = root.dataset.apiUrl || '../api/crm_planes_api.pl';
    var CAN_CREATE = root.dataset.canCreate === '1';
    var CAN_UPDATE = root.dataset.canUpdate === '1';

    var dtPlanes       = null;
    var estadoFiltro   = 'ALL';
    var productosCache = [];
    var planesPageData = [];

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function money(v, moneda) {
        var n = parseFloat(v || 0);
        return '$' + n.toLocaleString('es-MX', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + (moneda ? ' ' + moneda : '');
    }

    function calcMrrPreview() {
        var precio = parseFloat(document.getElementById('pln_precio').value || 0);
        var per    = (document.getElementById('pln_periodicidad').value || 'Mensual').toLowerCase();
        var div    = 1;
        if (per.indexOf('anual') !== -1) div = 12;
        else if (per.indexOf('semestral') !== -1) div = 6;
        else if (per.indexOf('trimestral') !== -1) div = 3;
        else if (per.indexOf('bimestral') !== -1) div = 2;
        var mrr = precio / div;
        var el  = document.getElementById('pln_mrr_preview');
        if (el) el.value = money(mrr) + ' / mes';
    }

    function renderProductosGrid(prods) {
        productosCache = Array.isArray(prods) ? prods : [];
        var grid = document.getElementById('gridProductosCrm');
        var selFiltro = document.getElementById('filtroProductoPlan');
        var selModal  = document.getElementById('pln_producto');
        var prevFiltro = selFiltro ? selFiltro.value : 'ALL';

        if (selFiltro) {
            selFiltro.innerHTML = '<option value="ALL">Todos los productos</option>'
                + productosCache.map(function (p) {
                    return '<option value="' + esc(p.ID_PRODUCTO) + '">' + esc(p.NOMBRE) + '</option>';
                }).join('');
            selFiltro.value = prevFiltro || 'ALL';
        }

        if (selModal) {
            selModal.innerHTML = productosCache.length
                ? productosCache.map(function (p) {
                    return '<option value="' + esc(p.ID_PRODUCTO) + '">' + esc(p.NOMBRE) + ' (' + esc(p.CODIGO) + ')</option>';
                }).join('')
                : '<option value="">Cree primero un producto...</option>';
        }

        var btnSeed = document.getElementById('btnSeedCatalogoBase');
        if (btnSeed) {
            btnSeed.classList.toggle('d-none', productosCache.length > 0);
        }

        if (!grid) return;
        if (!productosCache.length) {
            grid.innerHTML = '<div class="col-12"><div class="alert alert-light border rounded-3 mb-0 small d-flex flex-wrap justify-content-between align-items-center gap-2">'
                + '<span><i class="bi bi-info-circle text-teal me-2"></i>A&uacute;n no hay productos SaaS registrados en <code>dat/crm/crm_productos.dat</code>.</span>'
                + (CAN_CREATE ? '<button type="button" class="btn btn-sm btn-blue-deep rounded-pill px-3 fw-bold js-seed-inline"><i class="bi bi-magic me-1"></i>Cargar cat&aacute;logo base OSpulso</button>' : '')
                + '</div></div>';
            return;
        }

        grid.innerHTML = productosCache.map(function (p) {
            var isAct = String(p.ACTIVO) === '1';
            var badge = isAct
                ? '<span class="crm-rep-badge crm-rep-badge-ok">Activo</span>'
                : '<span class="crm-rep-badge crm-rep-badge-neu">Inactivo</span>';
            var editBtn = CAN_UPDATE
                ? '<button type="button" class="crm-rep-row-btn js-edit-prod" data-id="' + esc(p.ID_PRODUCTO) + '" title="Editar producto"><i class="bi bi-pencil"></i></button>'
                + '<button type="button" class="crm-rep-row-btn is-teal js-toggle-prod" data-id="' + esc(p.ID_PRODUCTO) + '" title="' + (isAct ? 'Desactivar' : 'Activar') + '"><i class="bi ' + (isAct ? 'bi-pause-circle' : 'bi-play-circle') + '"></i></button>'
                : '';

            return '<div class="col-md-6 col-xl-4">'
                + '<div class="border rounded-3 p-2.5 bg-white h-100 d-flex flex-column justify-content-between gap-2">'
                + '  <div>'
                + '    <div class="d-flex justify-content-between align-items-start gap-2 mb-1">'
                + '      <div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(p.NOMBRE) + '</span><span class="crm-rep-secondary">' + esc(p.CODIGO) + ' &bull; ' + esc(p.TIPO_PRODUCTO) + '</span></div>'
                +        badge
                + '    </div>'
                + '    <p class="crm-rep-secondary mb-0">' + esc(p.DESCRIPCION || 'Sin descripci&oacute;n') + '</p>'
                + '  </div>'
                + '  <div class="d-flex justify-content-between align-items-center pt-2 border-top">'
                + '    <span class="crm-rep-secondary text-teal"><i class="bi bi-layers me-1"></i>' + esc(p.PLANES_ACTIVOS || 0) + ' plan(es) activo(s)</span>'
                + '    <div class="crm-rep-row-actions">' + editBtn + '</div>'
                + '  </div>'
                + '</div></div>';
        }).join('');
    }

    function cargarProductos() {
        return fetch(API_URL + '?action=list_productos', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status === 'success') {
                    renderProductosGrid(res.data || []);
                }
            });
    }

    function stackPl(primary, secondary, align) {
        var cls = align === 'right' ? ' align-end' : (align === 'center' ? ' align-center' : '');
        var sub = secondary ? ('<span class="crm-rep-secondary">' + secondary + '</span>') : '';
        return '<div class="crm-rep-stack' + cls + '"><span class="crm-rep-primary">' + primary + '</span>' + sub + '</div>';
    }

    function initDataTable() {
        var expOpts = { columns: [0, 1, 2, 3, 4], orthogonal: 'export' };
        dtPlanes = $('#tablaCrmPlanes').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[0, 'asc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: [
                { extend: 'copy',  exportOptions: expOpts },
                { extend: 'excel', title: 'OSpulso CRM - Planes SaaS', exportOptions: expOpts },
                { extend: 'pdf',   title: 'OSpulso CRM - Planes SaaS', exportOptions: expOpts },
                { extend: 'print', title: 'OSpulso CRM - Planes SaaS', exportOptions: expOpts }
            ],
            initComplete: function () {
                var slot = document.getElementById('planesExportSlot');
                if (slot) this.api().buttons().container().appendTo(slot);
            },
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action       = 'list_planes';
                    d.estado       = estadoFiltro;
                    d.id_producto  = document.getElementById('filtroProductoPlan')?.value || 'ALL';
                    d.periodicidad = document.getElementById('filtroPeriodicidadPlan')?.value || 'ALL';
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntPlAll').textContent          = json.counters.all || 0;
                        document.getElementById('cntPlAct').textContent          = json.counters.activos || 0;
                        document.getElementById('cntPlIna').textContent          = json.counters.inactivos || 0;
                        document.getElementById('kpiTotalProductos').textContent = json.counters.productos || 0;
                        document.getElementById('kpiPlanesActivos').textContent  = json.counters.activos || 0;
                        var elIna = document.getElementById('kpiPlanesInactivos');
                        if (elIna) elIna.textContent = json.counters.inactivos || 0;
                    }
                    planesPageData = json.data || [];
                    var sumMrr = 0;
                    planesPageData.forEach(function (r) { sumMrr += parseFloat(r.MRR_EQUIVALENTE || 0); });
                    var avgMrr = planesPageData.length ? (sumMrr / planesPageData.length) : 0;
                    var tfRes = document.getElementById('tfootPlanesResumen');
                    var tfMrr = document.getElementById('tfootPlanesMrr');
                    if (tfRes) tfRes.textContent = 'Total en vista: ' + planesPageData.length + ' plan(es)';
                    if (tfMrr) tfMrr.textContent = 'MRR Prom: ' + money(avgMrr);
                    return planesPageData;
                }
            },
            columns: [
                {
                    data: 'NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'Plan / Código'); },
                    render: function (d, type, row) {
                        var caps = row.CAPACIDADES_PRESET ? (' • ' + row.CAPACIDADES_PRESET) : '';
                        if (type !== 'display') return (row.NOMBRE || '') + ' (' + (row.CODIGO || '') + ')';
                        return stackPl(esc(row.NOMBRE), esc(row.CODIGO) + ' (' + esc(row.ID_PLAN) + ')' + esc(caps));
                    }
                },
                {
                    data: 'PRODUCTO_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'Producto'); },
                    render: function (d, type) { return type === 'display' ? esc(d) : (d || ''); }
                },
                {
                    data: 'PERIODICIDAD',
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Periodicidad / Gracia'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return (d || '') + ' (Gracia: ' + (row.DIAS_GRACIA_DEFAULT || 0) + 'd)';
                        return stackPl('<span class="crm-rep-badge crm-rep-badge-info">' + esc(d) + '</span>', 'Gracia: ' + esc(row.DIAS_GRACIA_DEFAULT || 0) + ' d&iacute;as', 'center');
                    }
                },
                {
                    data: 'PRECIO_BASE',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Precio / MRR'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return money(d, row.MONEDA) + ' (MRR ' + money(row.MRR_EQUIVALENTE) + ')';
                        return stackPl('<span class="crm-rep-amount">' + money(d, row.MONEDA) + '</span>', 'MRR ' + money(row.MRR_EQUIVALENTE) + '/mes', 'right');
                    }
                },
                {
                    data: 'ACTIVO',
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estado'); },
                    render: function (d, type) {
                        var isAct = String(d) === '1';
                        if (type !== 'display') return isAct ? 'Activo' : 'Inactivo';
                        return isAct
                            ? '<span class="crm-rep-badge crm-rep-badge-ok">Activo</span>'
                            : '<span class="crm-rep-badge crm-rep-badge-neu">Inactivo</span>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return '';
                        if (!CAN_UPDATE) return '<span class="crm-rep-secondary">Solo lectura</span>';
                        var isAct = String(row.ACTIVO) === '1';
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn js-edit-plan" data-id="' + esc(row.ID_PLAN) + '" title="Editar plan"><i class="bi bi-pencil"></i></button>'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-toggle-plan" data-id="' + esc(row.ID_PLAN) + '" title="' + (isAct ? 'Desactivar' : 'Activar') + '"><i class="bi ' + (isAct ? 'bi-pause-circle' : 'bi-play-circle') + '"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function openProductoModal(prod) {
        var form = document.getElementById('formCrmProducto');
        form.reset();
        document.getElementById('prd_id').value = prod ? prod.ID_PRODUCTO : '';
        document.getElementById('modalProductoTitulo').textContent = prod ? 'Editar Producto SaaS' : 'Nuevo Producto SaaS';
        if (prod) {
            document.getElementById('prd_codigo').value = prod.CODIGO || '';
            document.getElementById('prd_tipo').value   = prod.TIPO_PRODUCTO || 'SaaS Core';
            document.getElementById('prd_nombre').value = prod.NOMBRE || '';
            document.getElementById('prd_desc').value   = prod.DESCRIPCION || '';
            document.getElementById('prd_activo').value = String(prod.ACTIVO) === '0' ? '0' : '1';
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmProducto')).show();
    }

    function openPlanModal(plan) {
        if (!productosCache.length) {
            Swal.fire('Primero crea un producto', 'Registra un Producto SaaS antes de agregar un plan.', 'info');
            return;
        }
        var form = document.getElementById('formCrmPlan');
        form.reset();
        document.getElementById('pln_id').value = plan ? plan.ID_PLAN : '';
        document.getElementById('modalPlanTitulo').textContent = plan ? 'Editar Plan SaaS' : 'Nuevo Plan SaaS';
        if (plan) {
            document.getElementById('pln_producto').value     = plan.ID_PRODUCTO || '';
            document.getElementById('pln_codigo').value       = plan.CODIGO || '';
            document.getElementById('pln_nombre').value       = plan.NOMBRE || '';
            document.getElementById('pln_periodicidad').value = plan.PERIODICIDAD || 'Mensual';
            document.getElementById('pln_precio').value       = plan.PRECIO_BASE || '0.00';
            document.getElementById('pln_moneda').value       = plan.MONEDA || 'MXN';
            document.getElementById('pln_gracia').value       = plan.DIAS_GRACIA_DEFAULT || '5';
            document.getElementById('pln_vig_desde').value    = plan.VIGENCIA_DESDE || '';
            document.getElementById('pln_vig_hasta').value    = plan.VIGENCIA_HASTA || '';
            document.getElementById('pln_activo').value       = String(plan.ACTIVO) === '0' ? '0' : '1';
            document.getElementById('pln_capacidades').value  = plan.CAPACIDADES_PRESET || '';
        }
        calcMrrPreview();
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmPlan')).show();
    }

    function seedCatalogoBase() {
        Swal.fire({
            title: '¿Cargar catálogo base OSpulso?',
            text: 'Se agregarán 2 productos y 5 planes referenciales en dat/crm/ (editables después).',
            icon: 'question',
            showCancelButton: true,
            confirmButtonColor: '#19B7A5',
            confirmButtonText: 'Sí, cargar',
            cancelButtonText: 'Cancelar'
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'seed_default');
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (data) {
                    if (data.status === 'success') {
                        Swal.fire('Listo', data.message, 'success');
                        cargarProductos().then(function () { if (dtPlanes) dtPlanes.ajax.reload(); });
                    } else {
                        Swal.fire('Aviso', data.message || 'No se pudo cargar', 'warning');
                    }
                });
        });
    }

    function bindEvents() {
        document.getElementById('btnNuevoProducto')?.addEventListener('click', function () { openProductoModal(null); });
        document.getElementById('btnNuevoPlan')?.addEventListener('click', function () { openPlanModal(null); });
        document.getElementById('btnSeedCatalogoBase')?.addEventListener('click', seedCatalogoBase);
        document.getElementById('btnRecargarPlanes')?.addEventListener('click', function () {
            cargarProductos().then(function () { if (dtPlanes) dtPlanes.ajax.reload(null, false); });
        });

        document.getElementById('pln_precio')?.addEventListener('input', calcMrrPreview);
        document.getElementById('pln_periodicidad')?.addEventListener('change', calcMrrPreview);

        document.querySelectorAll('#planesEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#planesEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtPlanes) dtPlanes.ajax.reload();
            });
        });

        document.getElementById('filtroProductoPlan')?.addEventListener('change', function () { if (dtPlanes) dtPlanes.ajax.reload(); });
        document.getElementById('filtroPeriodicidadPlan')?.addEventListener('change', function () { if (dtPlanes) dtPlanes.ajax.reload(); });

        var searchTimer = null;
        document.getElementById('planesSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(searchTimer);
            searchTimer = setTimeout(function () { if (dtPlanes) dtPlanes.search(q).draw(); }, 250);
        });

        document.querySelectorAll('.js-pl-export').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (dtPlanes && !isNaN(idx)) dtPlanes.button(idx).trigger();
            });
        });

        document.getElementById('gridProductosCrm')?.addEventListener('click', function (ev) {
            var seedBtn = ev.target.closest('.js-seed-inline');
            if (seedBtn) { seedCatalogoBase(); return; }

            var editBtn = ev.target.closest('.js-edit-prod');
            if (editBtn) {
                var id = editBtn.getAttribute('data-id');
                var p = productosCache.find(function (x) { return x.ID_PRODUCTO === id; });
                if (p) openProductoModal(p);
                return;
            }

            var togBtn = ev.target.closest('.js-toggle-prod');
            if (togBtn) {
                var fd = new FormData();
                fd.append('action', 'toggle_producto');
                fd.append('id_producto', togBtn.getAttribute('data-id'));
                fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function (r) { return r.json(); })
                    .then(function (d) {
                        if (d.status === 'success') cargarProductos().then(function () { if (dtPlanes) dtPlanes.ajax.reload(null, false); });
                        else Swal.fire('Error', d.message, 'error');
                    });
            }
        });

        document.getElementById('tablaCrmPlanes')?.addEventListener('click', function (ev) {
            var editBtn = ev.target.closest('.js-edit-plan');
            if (editBtn) {
                var id = editBtn.getAttribute('data-id');
                var pl = planesPageData.find(function (x) { return x.ID_PLAN === id; });
                if (pl) openPlanModal(pl);
                return;
            }
            var togBtn = ev.target.closest('.js-toggle-plan');
            if (togBtn) {
                var fd = new FormData();
                fd.append('action', 'toggle_plan');
                fd.append('id_plan', togBtn.getAttribute('data-id'));
                fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function (r) { return r.json(); })
                    .then(function (d) {
                        if (d.status === 'success') cargarProductos().then(function () { if (dtPlanes) dtPlanes.ajax.reload(null, false); });
                        else Swal.fire('Error', d.message, 'error');
                    });
            }
        });

        document.getElementById('formCrmProducto')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmProducto')).hide();
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        cargarProductos().then(function () { if (dtPlanes) dtPlanes.ajax.reload(null, false); });
                    } else {
                        Swal.fire('Error', d.message || 'Error al guardar producto', 'error');
                    }
                });
        });

        document.getElementById('formCrmPlan')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmPlan')).hide();
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        cargarProductos().then(function () { if (dtPlanes) dtPlanes.ajax.reload(null, false); });
                    } else {
                        Swal.fire('Error', d.message || 'Error al guardar plan', 'error');
                    }
                });
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        cargarProductos().then(initDataTable);
    });
})();
