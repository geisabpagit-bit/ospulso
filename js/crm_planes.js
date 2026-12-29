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
                ? '<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-check-circle-fill"></i>Activo</span>'
                : '<span class="crm-sem-badge crm-sem-gris"><i class="bi bi-dash-circle-fill"></i>Inactivo</span>';
            var editBtn = CAN_UPDATE
                ? '<button type="button" class="crm-act-btn crm-act-edit js-edit-prod" data-id="' + esc(p.ID_PRODUCTO) + '" title="Editar producto"><i class="bi bi-pencil-fill"></i></button>'
                + '<button type="button" class="crm-act-btn ' + (isAct ? 'crm-act-del' : 'crm-act-success') + ' js-toggle-prod" data-id="' + esc(p.ID_PRODUCTO) + '" title="' + (isAct ? 'Desactivar' : 'Activar') + '"><i class="bi ' + (isAct ? 'bi-pause-circle-fill' : 'bi-play-circle-fill') + '"></i></button>'
                : '';

            return '<div class="col-md-6 col-xl-4">'
                + '<div class="border rounded-3 p-3 bg-white h-100 d-flex flex-column justify-content-between gap-2">'
                + '  <div>'
                + '    <div class="d-flex justify-content-between align-items-start gap-2 mb-1">'
                + '      <div><div class="fw-bold text-navy small">' + esc(p.NOMBRE) + '</div><div class="small text-muted font-monospace">' + esc(p.CODIGO) + ' &bull; ' + esc(p.TIPO_PRODUCTO) + '</div></div>'
                +        badge
                + '    </div>'
                + '    <p class="small text-secondary mb-0">' + esc(p.DESCRIPCION || 'Sin descripci&oacute;n') + '</p>'
                + '  </div>'
                + '  <div class="d-flex justify-content-between align-items-center pt-2 border-top">'
                + '    <span class="small fw-semibold text-teal"><i class="bi bi-layers me-1"></i>' + esc(p.PLANES_ACTIVOS || 0) + ' plan(es) activo(s)</span>'
                + '    <div class="crm-actions-wrap">' + editBtn + '</div>'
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

    function initDataTable() {
        dtPlanes = $('#tablaCrmPlanes').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            pageLength: 10,
            order: [[0, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"crm-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
            buttons: [
                { extend: 'copy',  exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] } },
                { extend: 'excel', title: 'OSpulso CRM - Planes SaaS', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] } },
                { extend: 'pdf',   title: 'OSpulso CRM - Planes SaaS', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] } },
                { extend: 'print', title: 'OSpulso CRM - Planes SaaS', exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] } }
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
                    }
                    planesPageData = json.data || [];
                    return planesPageData;
                }
            },
            columns: [
                {
                    data: 'CODIGO',
                    createdCell: function (td) { td.setAttribute('data-label', 'CÓDIGO / ID'); },
                    render: function (d, type, row) {
                        return '<div class="fw-bold text-navy font-monospace">' + esc(row.CODIGO) + '</div>'
                            + '<div class="small text-muted">' + esc(row.ID_PLAN) + '</div>';
                    }
                },
                {
                    data: 'PRODUCTO_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'PRODUCTO'); },
                    render: function (d) { return '<span class="fw-semibold text-dark small">' + esc(d) + '</span>'; }
                },
                {
                    data: 'NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'PLAN Y CAPACIDADES'); },
                    render: function (d, type, row) {
                        return '<div class="crm-row-title">' + esc(row.NOMBRE) + '</div>'
                            + '<div class="crm-row-sub">' + esc(row.CAPACIDADES_PRESET || 'Sin preset de capacidades') + '</div>';
                    }
                },
                {
                    data: 'PERIODICIDAD',
                    createdCell: function (td) { td.setAttribute('data-label', 'PERIODICIDAD'); },
                    render: function (d, type, row) {
                        return '<span class="crm-sem-badge crm-sem-azul"><i class="bi bi-calendar3"></i>' + esc(d) + '</span>'
                            + '<div class="small text-muted mt-1">Gracia: ' + esc(row.DIAS_GRACIA_DEFAULT || 0) + ' d&iacute;as</div>';
                    }
                },
                {
                    data: 'PRECIO_BASE',
                    createdCell: function (td) { td.setAttribute('data-label', 'PRECIO BASE'); },
                    render: function (d, type, row) {
                        return '<span class="fw-bold text-navy">' + money(d, row.MONEDA) + '</span>';
                    }
                },
                {
                    data: 'MRR_EQUIVALENTE',
                    createdCell: function (td) { td.setAttribute('data-label', 'MRR EQ.'); },
                    render: function (d, type, row) {
                        return '<span class="fw-semibold text-teal">' + money(d) + '/mes</span>';
                    }
                },
                {
                    data: 'ACTIVO',
                    createdCell: function (td) { td.setAttribute('data-label', 'ESTADO'); },
                    render: function (d) {
                        return String(d) === '1'
                            ? '<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-check-circle-fill"></i>Activo</span>'
                            : '<span class="crm-sem-badge crm-sem-gris"><i class="bi bi-dash-circle-fill"></i>Inactivo</span>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end',
                    createdCell: function (td) { td.setAttribute('data-label', 'ACCIONES'); },
                    render: function (d, type, row) {
                        if (!CAN_UPDATE) return '<span class="text-muted small">Solo lectura</span>';
                        var isAct = String(row.ACTIVO) === '1';
                        return '<div class="crm-actions-wrap">'
                            + '<button type="button" class="crm-act-btn crm-act-edit js-edit-plan" data-id="' + esc(row.ID_PLAN) + '" title="Editar plan"><i class="bi bi-pencil-fill"></i></button>'
                            + '<button type="button" class="crm-act-btn ' + (isAct ? 'crm-act-del' : 'crm-act-success') + ' js-toggle-plan" data-id="' + esc(row.ID_PLAN) + '" title="' + (isAct ? 'Desactivar' : 'Activar') + '"><i class="bi ' + (isAct ? 'bi-pause-circle-fill' : 'bi-play-circle-fill') + '"></i></button>'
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
