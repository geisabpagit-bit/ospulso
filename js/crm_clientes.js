/* ============================================================================
   OSpulso CRM SaaS — Fase 1: Directorio Clientes & Prospectos (js/crm_clientes.js)
   DataTables Server-Side AJAX (10 cols + selección múltiple) + Drawer + Modal
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmClientesApp');
    if (!root) return;

    var API_URL     = root.dataset.apiUrl || '../api/crm_clientes_api.pl';
    var CAN_UPDATE  = root.dataset.canUpdate === '1';
    var IS_GLOBAL   = root.dataset.isGlobal === '1';

    var dtClientes     = null;
    var estadoFiltro   = root.dataset.estadoInit || 'ALL';
    var selectedIds    = new Set();
    var pageRowsCache  = [];
    var ejecutivosList = [];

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

    function badgeHtml(badgeObj, fallback) {
        var b = badgeObj || { clase: 'crm-sem-gris', icono: 'bi-dash-circle-fill', texto: fallback || 'N/A' };
        return '<span class="crm-sem-badge ' + esc(b.clase) + '"><i class="bi ' + esc(b.icono) + '"></i>' + esc(b.texto) + '</span>';
    }

    function updateBulkBar() {
        var wrap = document.getElementById('wrapBulkActionsCli');
        var lbl  = document.getElementById('lblBulkCount');
        if (lbl) lbl.textContent = selectedIds.size;
        if (wrap) wrap.classList.toggle('d-none', selectedIds.size === 0 || !CAN_UPDATE);
    }

    function populateEjecutivosSelect(selectedId) {
        var sel = document.getElementById('cli_ejecutivo');
        if (!sel || !IS_GLOBAL) return;
        sel.innerHTML = ejecutivosList.map(function (e) {
            return '<option value="' + esc(e.id) + '">' + esc(e.nombre) + ' (' + esc(e.rol) + ')</option>';
        }).join('');
        if (selectedId) sel.value = selectedId;
    }

    function initDataTable() {
        dtClientes = $('#tablaCrmClientes').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[1, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"crm-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
            buttons: [
                { extend: 'copy',  exportOptions: { columns: [1, 2, 3, 4, 5] } },
                { extend: 'excel', title: 'OSpulso CRM - Clientes y Prospectos', exportOptions: { columns: [1, 2, 3, 4, 5] } },
                { extend: 'csv',   title: 'OSpulso_CRM_Clientes', exportOptions: { columns: [1, 2, 3, 4, 5] } },
                { extend: 'pdf',   title: 'OSpulso CRM - Clientes y Prospectos', orientation: 'landscape', exportOptions: { columns: [1, 2, 3, 4, 5] } },
                { extend: 'print', title: 'OSpulso CRM - Clientes y Prospectos', exportOptions: { columns: [1, 2, 3, 4, 5] } }
            ],
            initComplete: function () {
                var slot = document.getElementById('cliExportSlot');
                if (slot) this.api().buttons().container().appendTo(slot);
            },
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action      = 'list';
                    d.estado      = estadoFiltro;
                    d.fecha_desde = document.getElementById('cliFechaDesde')?.value || '';
                    d.fecha_hasta = document.getElementById('cliFechaHasta')?.value || '';
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntCliAll').textContent  = json.counters.all || 0;
                        document.getElementById('cntCliPros').textContent = json.counters.prospectos || 0;
                        document.getElementById('cntCliAct').textContent  = json.counters.activos || 0;
                        document.getElementById('cntCliIna').textContent  = json.counters.inactivos || 0;
                        document.getElementById('kpiCliTotal').textContent = json.counters.all || 0;
                        document.getElementById('kpiCliPros').textContent  = json.counters.prospectos || 0;
                        document.getElementById('kpiCliAct').textContent   = json.counters.activos || 0;
                    }
                    if (Array.isArray(json.ejecutivos)) {
                        ejecutivosList = json.ejecutivos;
                        populateEjecutivosSelect();
                    }
                    pageRowsCache = json.data || [];
                    return pageRowsCache;
                }
            },
            columns: [
                {
                    data: 'ID_CLIENTE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'SELECCIÓN'); },
                    render: function (id) {
                        var chk = selectedIds.has(id) ? 'checked' : '';
                        return '<input type="checkbox" class="form-check-input js-row-chk" value="' + esc(id) + '" ' + chk + ' aria-label="Seleccionar ' + esc(id) + '">';
                    }
                },
                {
                    data: 'NOMBRE_COMERCIAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'CLIENTE / ID'); },
                    render: function (nom, type, row) {
                        var rfc = row.RFC ? ('RFC: ' + row.RFC) : (row.TIPO_CLIENTE || 'Cliente');
                        var tnt = row.ID_ORG_SAAS ? (' &bull; Tenant #' + row.ID_ORG_SAAS) : '';
                        return '<div class="crm-identity-cell">'
                            + '<span class="crm-row-icon crm-row-icon-org"><i class="bi bi-building"></i></span>'
                            + '<div class="crm-cell-stack">'
                            + '  <a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '" class="crm-cell-main text-decoration-none">' + esc(nom) + '</a>'
                            + '  <span class="crm-cell-sub font-monospace">' + esc(row.ID_CLIENTE) + ' &bull; ' + esc(rfc) + esc(tnt) + '</span>'
                            + '</div></div>';
                    }
                },
                {
                    data: 'CONTACTO_PRINCIPAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'CONTACTO Y CANALES'); },
                    render: function (d, type, row) {
                        var tel = row.TELEFONO ? (' &bull; ' + esc(row.TELEFONO)) : '';
                        return '<div class="crm-cell-stack">'
                            + '<span class="crm-cell-main">' + esc(d) + '</span>'
                            + '<span class="crm-cell-sub">' + esc(row.CORREO) + tel + '</span>'
                            + '</div>';
                    }
                },
                {
                    data: 'SUSCRIPCIONES_TOTAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'SUSCRIPCIONES / VENC.'); },
                    render: function (d, type, row) {
                        var act = row.SUSCRIPCIONES_ACTIVAS || 0;
                        var venc = row.PROXIMO_VENCIMIENTO || 'Sin vencimiento';
                        return '<div class="crm-cell-stack">'
                            + '<div><span class="crm-sem-badge ' + (act > 0 ? 'crm-sem-verde' : 'crm-sem-gris') + '"><i class="bi bi-arrow-repeat"></i>' + esc(act) + ' / ' + esc(d || 0) + '</span></div>'
                            + '<span class="crm-cell-sub">Pr&oacute;x: ' + esc(venc) + '</span>'
                            + '</div>';
                    }
                },
                {
                    data: 'ESTADO_COMERCIAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'ESTADO'); },
                    render: function (d, type, row) { return badgeHtml(row.BADGE, d); }
                },
                {
                    data: 'SALDO_PENDIENTE',
                    createdCell: function (td) { td.setAttribute('data-label', 'SALDO PEND.'); },
                    render: function (d) {
                        var n = parseFloat(d || 0);
                        return '<span class="fw-bold ' + (n > 0 ? 'text-danger' : 'text-success') + '">' + money(n) + '</span>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end',
                    createdCell: function (td) { td.setAttribute('data-label', 'ACCIONES'); },
                    render: function (d, type, row) {
                        var cid = esc(row.ID_CLIENTE);
                        return '<div class="crm-actions-wrap">'
                            + '<button type="button" class="crm-act-btn crm-act-teal js-open-drawer" data-id="' + cid + '" title="Consulta r&aacute;pida (Drawer)"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<button type="button" class="crm-act-btn crm-act-edit js-cli-menu" data-id="' + cid + '" aria-expanded="false" title="Men&uacute; contextual"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function openClienteContextMenu(btn, cli) {
        if (!window.CrmContextMenu || !cli) return;
        var urlExp = 'crm_expediente.pl?id=' + encodeURIComponent(cli.ID_CLIENTE);
        var items = [
            { label: 'Ver expediente 360°', icon: 'bi-person-vcard text-primary', href: urlExp }
        ];
        if (CAN_UPDATE) {
            items.push({ label: 'Editar cliente', icon: 'bi-pencil-fill text-teal', onClick: function () { openClienteModal(cli); } });
        }
        items.push({ divider: true });
        items.push({ label: 'Ver suscripciones', icon: 'bi-arrow-repeat text-success', href: urlExp + '#tab-suscripciones' });
        items.push({ label: 'Nueva suscripción', icon: 'bi-plus-circle text-success', href: 'crm_suscripciones.pl?cliente=' + encodeURIComponent(cli.ID_CLIENTE) + '&nuevo=1' });
        items.push({ label: 'Estado de cuenta', icon: 'bi-wallet2 text-warning', href: urlExp + '#tab-cobranza' });
        items.push({ label: 'Registrar pago', icon: 'bi-cash-coin text-warning', href: 'crm_saas_hub.pl?mod=cobranza&cliente=' + encodeURIComponent(cli.ID_CLIENTE) });
        items.push({ divider: true });
        items.push({ label: 'Enviar correo', icon: 'bi-envelope-fill text-teal', href: 'crm_saas_hub.pl?mod=comunicaciones&cliente=' + encodeURIComponent(cli.ID_CLIENTE) });
        items.push({ label: 'Historial / Actividad', icon: 'bi-clock-history text-secondary', href: urlExp + '#tab-actividad' });
        items.push({ label: 'Crear ticket', icon: 'bi-life-preserver text-primary', href: 'crm_saas_hub.pl?mod=tickets&cliente=' + encodeURIComponent(cli.ID_CLIENTE) });
        window.CrmContextMenu.open(btn, items);
    }

    function openClienteModal(cli) {
        var form = document.getElementById('formCrmCliente');
        form.reset();
        document.getElementById('cli_id').value = cli ? cli.ID_CLIENTE : '';
        document.getElementById('modalClienteTitulo').textContent = cli ? ('Editar Cliente ' + cli.ID_CLIENTE) : 'Nuevo Cliente / Prospecto';
        if (cli) {
            document.getElementById('cli_nombre').value   = cli.NOMBRE_COMERCIAL || '';
            document.getElementById('cli_razon').value    = cli.RAZON_SOCIAL || '';
            document.getElementById('cli_tipo').value     = cli.TIPO_CLIENTE || 'Clínica';
            document.getElementById('cli_rfc').value      = cli.RFC || '';
            document.getElementById('cli_estado').value   = cli.ESTADO_COMERCIAL || 'Prospecto';
            document.getElementById('cli_contacto').value = cli.CONTACTO_PRINCIPAL || '';
            document.getElementById('cli_correo').value   = cli.CORREO || '';
            document.getElementById('cli_telefono').value = cli.TELEFONO || '';
            document.getElementById('cli_origen').value   = cli.ORIGEN || 'Prospección Directa';
            document.getElementById('cli_org_saas').value = cli.ID_ORG_SAAS || '';
            document.getElementById('cli_notas').value    = cli.NOTAS || '';
            populateEjecutivosSelect(cli.ID_EJECUTIVO);
        } else {
            populateEjecutivosSelect();
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmCliente')).show();
    }

    function openDrawer(idCliente) {
        var drawerEl = document.getElementById('crmClienteDrawer');
        var bodyEl   = document.getElementById('crmDrawerCliBody');
        var titleEl  = document.getElementById('crmDrawerCliTitle');
        var subEl    = document.getElementById('crmDrawerCliSub');

        if (titleEl) titleEl.textContent = 'Cargando ' + idCliente + '...';
        if (subEl)   subEl.textContent   = 'Consultando expediente 360°';
        if (bodyEl)  bodyEl.innerHTML    = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get&id_cliente=' + encodeURIComponent(idCliente), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message || 'Error al cargar cliente') + '</div>';
                    return;
                }
                var c = res.cliente;
                titleEl.textContent = c.NOMBRE_COMERCIAL;
                subEl.textContent   = c.ID_CLIENTE + ' • ' + (c.RAZON_SOCIAL || c.TIPO_CLIENTE);

                var subsHtml = (res.suscripciones && res.suscripciones.length)
                    ? res.suscripciones.map(function (s) {
                        return '<div class="border rounded-3 p-2 bg-light d-flex justify-content-between align-items-center gap-2">'
                            + '<div><div class="fw-bold small text-navy">' + esc(s.PLAN_NOMBRE) + '</div>'
                            + '<div class="small text-muted">' + esc(s.ID_SUSCRIPCION) + ' &bull; Vence: ' + esc(s.FECHA_FIN) + '</div></div>'
                            + badgeHtml(s.BADGE, s.ESTADO_EFECTIVO)
                            + '</div>';
                    }).join('')
                    : '<div class="small text-muted">Sin suscripciones registradas a&uacute;n.</div>';

                bodyEl.innerHTML = ''
                    + '<div class="bg-white border rounded-3 p-3">'
                    + '  <div class="d-flex justify-content-between align-items-center mb-2">'
                    + '    <span class="small fw-bold text-uppercase text-muted">Identidad Comercial</span>'
                    +      badgeHtml(c.BADGE, c.ESTADO_COMERCIAL)
                    + '  </div>'
                    + '  <div class="small mb-1"><strong>Contacto:</strong> ' + esc(c.CONTACTO_PRINCIPAL) + '</div>'
                    + '  <div class="small mb-1"><strong>Correo:</strong> ' + esc(c.CORREO) + '</div>'
                    + '  <div class="small mb-1"><strong>Tel&eacute;fono:</strong> ' + esc(c.TELEFONO || '—') + '</div>'
                    + '  <div class="small mb-1"><strong>RFC:</strong> ' + esc(c.RFC || 'No registrado') + '</div>'
                    + '  <div class="small mb-1"><strong>Ejecutivo:</strong> ' + esc(c.EJECUTIVO_NOMBRE) + '</div>'
                    + '  <div class="small mb-0"><strong>Tenant SaaS:</strong> ' + (c.ID_ORG_SAAS ? '<span class="font-monospace text-teal fw-bold">#' + esc(c.ID_ORG_SAAS) + '</span>' : 'Sin tenant vinculado') + '</div>'
                    + '</div>'
                    + '<div class="row g-2">'
                    + '  <div class="col-6"><div class="bg-white border rounded-3 p-2 text-center"><div class="small text-muted">Suscripciones</div><div class="fw-bold text-navy fs-5">' + esc(c.SUSCRIPCIONES_ACTIVAS) + ' / ' + esc(c.SUSCRIPCIONES_TOTAL) + '</div></div></div>'
                    + '  <div class="col-6"><div class="bg-white border rounded-3 p-2 text-center"><div class="small text-muted">Saldo Pendiente</div><div class="fw-bold fs-5 ' + (parseFloat(c.SALDO_PENDIENTE) > 0 ? 'text-danger' : 'text-success') + '">' + money(c.SALDO_PENDIENTE) + '</div></div></div>'
                    + '</div>'
                    + '<div class="bg-white border rounded-3 p-3 d-flex flex-column gap-2">'
                    + '  <div class="small fw-bold text-navy"><i class="bi bi-arrow-repeat text-teal me-1"></i>Suscripciones</div>'
                    +    subsHtml
                    + '</div>'
                    + '<div class="d-grid gap-2">'
                    + '  <a href="crm_expediente.pl?id=' + encodeURIComponent(c.ID_CLIENTE) + '" class="btn btn-sm btn-blue-deep rounded-pill fw-bold crm-mobile-touch-btn"><i class="bi bi-person-vcard me-1"></i>Abrir Expediente 360&deg; Completo</a>'
                    + (CAN_UPDATE ? '<button type="button" class="btn btn-sm btn-outline-primary rounded-pill fw-bold crm-mobile-touch-btn js-drawer-edit" data-id="' + esc(c.ID_CLIENTE) + '"><i class="bi bi-pencil-fill me-1"></i>Editar Ficha</button>' : '')
                    + '</div>';
            });
    }

    function bindEvents() {
        // Estado inicial en píldoras
        if (estadoFiltro !== 'ALL') {
            document.querySelectorAll('#clientesEstadoPills .btn-crm-filter-pill').forEach(function (b) {
                b.classList.toggle('active', b.getAttribute('data-estado') === estadoFiltro);
            });
        }

        document.getElementById('btnNuevoCliente')?.addEventListener('click', function () { openClienteModal(null); });
        document.getElementById('btnRecargarClientes')?.addEventListener('click', function () {
            if (dtClientes) dtClientes.ajax.reload(null, false);
        });

        document.getElementById('btnSyncNegocios')?.addEventListener('click', function () {
            Swal.fire({
                title: '¿Sincronizar organizaciones existentes?',
                text: 'Se leerá dat/negocios.dat en modo SOLO LECTURA para importar clientes faltantes hacia dat/crm/crm_clientes.dat sin modificar negocios.dat.',
                icon: 'info',
                showCancelButton: true,
                confirmButtonColor: '#19B7A5',
                confirmButtonText: 'Sí, sincronizar',
                cancelButtonText: 'Cancelar'
            }).then(function (r) {
                if (!r.isConfirmed) return;
                var fd = new FormData();
                fd.append('action', 'sync_from_negocios');
                fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function (res) { return res.json(); })
                    .then(function (d) {
                        if (d.status === 'success') {
                            Swal.fire('Sincronización completada', d.message, 'success');
                            if (dtClientes) dtClientes.ajax.reload();
                        } else {
                            Swal.fire('Error', d.message, 'error');
                        }
                    });
            });
        });

        document.querySelectorAll('#clientesEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#clientesEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtClientes) dtClientes.ajax.reload();
            });
        });

        document.getElementById('cliFechaDesde')?.addEventListener('change', function () { if (dtClientes) dtClientes.ajax.reload(); });
        document.getElementById('cliFechaHasta')?.addEventListener('change', function () { if (dtClientes) dtClientes.ajax.reload(); });

        var sTimer = null;
        document.getElementById('cliSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtClientes) dtClientes.search(q).draw(); }, 250);
        });

        document.querySelectorAll('.js-cli-export').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (dtClientes && !isNaN(idx)) dtClientes.button(idx).trigger();
            });
        });

        document.getElementById('chkAllClientes')?.addEventListener('change', function () {
            var checked = this.checked;
            document.querySelectorAll('#tablaCrmClientes .js-row-chk').forEach(function (cb) {
                cb.checked = checked;
                if (checked) selectedIds.add(cb.value);
                else selectedIds.delete(cb.value);
            });
            updateBulkBar();
        });

        document.getElementById('tablaCrmClientes')?.addEventListener('change', function (ev) {
            var cb = ev.target.closest('.js-row-chk');
            if (!cb) return;
            if (cb.checked) selectedIds.add(cb.value);
            else selectedIds.delete(cb.value);
            updateBulkBar();
        });

        document.getElementById('tablaCrmClientes')?.addEventListener('click', function (ev) {
            var drwBtn = ev.target.closest('.js-open-drawer');
            if (drwBtn) {
                openDrawer(drwBtn.getAttribute('data-id'));
                return;
            }
            var menuBtn = ev.target.closest('.js-cli-menu');
            if (menuBtn) {
                ev.stopPropagation();
                var row = pageRowsCache.find(function (x) { return x.ID_CLIENTE === menuBtn.getAttribute('data-id'); });
                if (row) openClienteContextMenu(menuBtn, row);
            }
        });

        document.getElementById('crmDrawerCliBody')?.addEventListener('click', function (ev) {
            var edBtn = ev.target.closest('.js-drawer-edit');
            if (!edBtn) return;
            var id = edBtn.getAttribute('data-id');
            var row = pageRowsCache.find(function (x) { return x.ID_CLIENTE === id; });
            bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmClienteDrawer')).hide();
            if (row) openClienteModal(row);
        });

        document.querySelectorAll('.js-bulk-status').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var targetStatus = btn.getAttribute('data-status');
                if (!selectedIds.size) return;
                Swal.fire({
                    title: 'Cambiar estado a ' + targetStatus,
                    input: 'text',
                    inputLabel: 'Motivo auditable (se guardará en crm_auditoria.dat)',
                    inputValue: 'Actualización masiva de cartera',
                    showCancelButton: true,
                    confirmButtonColor: '#0A2A66',
                    confirmButtonText: 'Aplicar a ' + selectedIds.size + ' cliente(s)',
                    cancelButtonText: 'Cancelar'
                }).then(function (r) {
                    if (!r.isConfirmed) return;
                    var fd = new FormData();
                    fd.append('action', 'bulk_status');
                    fd.append('ids', Array.from(selectedIds).join(','));
                    fd.append('estado_comercial', targetStatus);
                    fd.append('motivo', r.value || 'Actualización masiva');
                    fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                        .then(function (res) { return res.json(); })
                        .then(function (d) {
                            if (d.status === 'success') {
                                selectedIds.clear();
                                document.getElementById('chkAllClientes').checked = false;
                                updateBulkBar();
                                Swal.fire('Actualizado', d.message, 'success');
                                if (dtClientes) dtClientes.ajax.reload(null, false);
                            } else {
                                Swal.fire('Error', d.message, 'error');
                            }
                        });
                });
            });
        });

        document.getElementById('formCrmCliente')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmCliente')).hide();
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtClientes) dtClientes.ajax.reload(null, false);
                    } else {
                        Swal.fire('Error', d.message || 'No se pudo guardar el cliente.', 'error');
                    }
                });
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        initDataTable();
    });
})();
