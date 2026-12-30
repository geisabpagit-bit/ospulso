/* ============================================================================
   OSpulso CRM SaaS — Fase 3: Cobranza, Pagos y Comprobantes (js/crm_cobranza.js)
   3 DataTables Server-Side (autoWidth:false) + Portal Contextual + Drawer + 4 Modales
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmCobranzaApp');
    if (!root) return;

    var API_URL    = root.dataset.apiUrl || '../api/crm_cobranza_api.pl';
    var CAN_CREATE = root.dataset.canCreate === '1';
    var CAN_UPDATE = root.dataset.canUpdate === '1';
    var CAN_DELETE = root.dataset.canDelete === '1';

    var vistaActiva   = root.dataset.vistaInit || 'cargos';
    var estadoFiltro  = root.dataset.estadoInit || 'ALL';
    var clienteFiltro = root.dataset.clienteInit || '';
    var subFiltro     = root.dataset.subInit || '';

    var dtCargos = null, dtPagos = null, dtComps = null;
    var cargosCache = [], pagosCache = [];
    var currentDrawerCargo = null;
    var meta = { hoy: '', clientes: [], suscripciones: [], cargos_pendientes: [], pagos_con_favor: [], metodos_pago: [] };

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
        var cls = String(obj.clase || '');
        var tone = 'neu';
        if (cls.indexOf('verde') !== -1)         tone = 'ok';
        else if (cls.indexOf('azul') !== -1)     tone = 'info';
        else if (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1) tone = 'warn';
        else if (cls.indexOf('rojo') !== -1)     tone = 'err';
        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc(obj.texto) + '</span>';
    }

    function stackCell(primary, secondary, align) {
        var cls = align === 'right' ? ' align-end' : (align === 'center' ? ' align-center' : '');
        var sub = secondary ? ('<span class="crm-rep-secondary">' + secondary + '</span>') : '';
        return '<div class="crm-rep-stack' + cls + '"><span class="crm-rep-primary">' + primary + '</span>' + sub + '</div>';
    }

    function syncContextBanner() {
        var b = document.getElementById('cobContextBanner');
        var l = document.getElementById('lblCobContextFilter');
        if (!b) return;
        var parts = [];
        if (clienteFiltro) parts.push('Cliente ' + clienteFiltro);
        if (subFiltro)     parts.push('Suscripción ' + subFiltro);
        if (parts.length) {
            l.textContent = parts.join(' • ');
            b.classList.remove('d-none');
        } else {
            b.classList.add('d-none');
        }
    }

    function cargarMetadata() {
        return fetch(API_URL + '?action=metadata', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') return;
                meta = res;

                var cliOpts = (res.clientes || []).length
                    ? res.clientes.map(function (c) { return '<option value="' + esc(c.ID_CLIENTE) + '">' + esc(c.NOMBRE_COMERCIAL) + ' (' + esc(c.ID_CLIENTE) + ')</option>'; }).join('')
                    : '<option value="">Sin clientes registrados...</option>';

                ['pg_cliente', 'crg_cliente', 'fac_cliente'].forEach(function (id) {
                    var el = document.getElementById(id);
                    if (el) el.innerHTML = cliOpts;
                });

                var metEl = document.getElementById('pg_metodo');
                if (metEl) {
                    metEl.innerHTML = (res.metodos_pago || []).map(function (m) {
                        return '<option value="' + esc(m) + '">' + esc(m) + '</option>';
                    }).join('');
                }
            });
    }

    function populateCargosForCliente(selectId, idCliente, selectedCargoId) {
        var el = document.getElementById(selectId);
        if (!el) return;
        var list = (meta.cargos_pendientes || []).filter(function (c) { return !idCliente || c.ID_CLIENTE === idCliente; });
        if (!list.length) {
            el.innerHTML = '<option value="">Sin cargos pendientes para este cliente (se registrará como Anticipo)</option>';
            return;
        }
        el.innerHTML = list.map(function (c) {
            return '<option value="' + esc(c.ID_CARGO) + '" data-saldo="' + esc(c.SALDO) + '">' + esc(c.ID_CARGO) + ' — ' + esc(c.CONCEPTO) + ' (Saldo: ' + money(c.SALDO) + ')</option>';
        }).join('');
        if (selectedCargoId) el.value = selectedCargoId;
    }

    function populateSubsForCliente(idCliente) {
        var el = document.getElementById('crg_sub');
        if (!el) return;
        var list = (meta.suscripciones || []).filter(function (s) { return !idCliente || s.ID_CLIENTE === idCliente; });
        el.innerHTML = '<option value="">Ninguna (Cargo general)</option>'
            + list.map(function (s) { return '<option value="' + esc(s.ID_SUSCRIPCION) + '">' + esc(s.ID_SUSCRIPCION) + ' (' + esc(s.PERIODICIDAD) + ' · Vence ' + esc(s.FECHA_FIN) + ')</option>'; }).join('');
    }

    function buildExportButtons(slotId, titulo, cols) {
        var opts = { columns: cols, orthogonal: 'export' };
        return {
            buttons: [
                { extend: 'copy',  exportOptions: opts },
                { extend: 'excel', title: titulo, exportOptions: opts },
                { extend: 'csv',   title: titulo.replace(/\s+/g, '_'), exportOptions: opts },
                { extend: 'pdf',   title: titulo, orientation: 'landscape', exportOptions: opts },
                { extend: 'print', title: titulo, exportOptions: opts }
            ],
            initComplete: function () {
                var slot = document.getElementById(slotId);
                if (slot) this.api().buttons().container().appendTo(slot);
            }
        };
    }

    function initCargosTable() {
        var exp = buildExportButtons('cobExportSlotCargos', 'OSpulso CRM - Cuentas por Cobrar', [0, 1, 2, 3, 4]);
        dtCargos = $('#tablaCrmCargos').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[0, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: exp.buttons,
            initComplete: exp.initComplete,
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action         = 'list_cargos';
                    d.estado         = estadoFiltro;
                    d.id_cliente     = clienteFiltro;
                    d.id_suscripcion = subFiltro;
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntCrgAll').textContent  = json.counters.all || 0;
                        document.getElementById('cntCrgPend').textContent = json.counters.pendiente || 0;
                        document.getElementById('cntCrgParc').textContent = json.counters.parcial || 0;
                        document.getElementById('cntCrgVenc').textContent = json.counters.vencido || 0;
                        document.getElementById('cntCrgPag').textContent  = json.counters.pagado || 0;
                    }
                    if (json.kpis) {
                        document.getElementById('kpiCobPendiente').textContent = money(json.kpis.pendiente);
                        document.getElementById('kpiCobVencida').textContent   = money(json.kpis.vencida);
                        document.getElementById('kpiCobMes').textContent       = money(json.kpis.cobrado_mes);
                        document.getElementById('kpiCobFavor').textContent     = money(json.kpis.saldo_favor);
                    }
                    cargosCache = json.data || [];
                    var sumImp = 0, sumSld = 0;
                    cargosCache.forEach(function (r) {
                        sumImp += parseFloat(r.IMPORTE || 0);
                        sumSld += parseFloat(r.SALDO || 0);
                    });
                    var tfImp = document.getElementById('tfootCrgImporte');
                    var tfSld = document.getElementById('tfootCrgSaldo');
                    if (tfImp) tfImp.textContent = money(sumImp);
                    if (tfSld) tfSld.textContent = money(sumSld);
                    return cargosCache;
                }
            },
            columns: [
                {
                    data: 'ID_CARGO',
                    createdCell: function (td) { td.setAttribute('data-label', 'Cargo / Concepto'); },
                    render: function (id, type, row) {
                        if (type !== 'display') return (row.CONCEPTO || '') + ' (' + (id || '') + ' - ' + (row.TIPO_CARGO || '') + ')';
                        return stackCell(esc(row.CONCEPTO), esc(id) + ' &bull; ' + esc(row.TIPO_CARGO));
                    }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'Cliente / Suscripción'); },
                    render: function (nom, type, row) {
                        if (type !== 'display') return (nom || '') + ' (' + (row.ID_CLIENTE || '') + (row.ID_SUSCRIPCION ? ' / ' + row.ID_SUSCRIPCION : '') + ')';
                        var sub = row.ID_SUSCRIPCION ? (' &bull; ' + esc(row.ID_SUSCRIPCION)) : '';
                        var lnk = '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '#tab-cobranza" class="crm-rep-primary text-decoration-none">' + esc(nom) + '</a>';
                        return stackCell(lnk, esc(row.ID_CLIENTE) + sub);
                    }
                },
                {
                    data: 'FECHA_LIMITE',
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Vence / Emisión'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return (d || '') + ' (Emi: ' + (row.FECHA_EMISION || '') + ')';
                        return stackCell(esc(d), 'Emi: ' + esc(row.FECHA_EMISION));
                    }
                },
                {
                    data: 'IMPORTE',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Importe / Pagado'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return money(d) + ' / Pag: ' + money(row.PAGADO);
                        return stackCell('<span class="crm-rep-amount">' + money(d) + '</span>', 'Pagado: ' + money(row.PAGADO), 'right');
                    }
                },
                {
                    data: 'SALDO',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Saldo / Estado'); },
                    render: function (d, type, row) {
                        var n = parseFloat(d || 0);
                        var stTxt = (row.BADGE && row.BADGE.texto) ? row.BADGE.texto : (row.ESTADO_EFECTIVO || '');
                        if (type !== 'display') return money(n) + ' (' + stTxt + ')';
                        var amtCls = n > 0 ? 'crm-rep-amount crm-rep-amount-danger' : 'crm-rep-amount crm-rep-amount-teal';
                        return stackCell('<span class="' + amtCls + '">' + money(n) + '</span>', badgeHtml(row.BADGE, row.ESTADO_EFECTIVO), 'right');
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return '';
                        var cid = esc(row.ID_CARGO);
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-crg-drawer" data-id="' + cid + '" title="Ver movimientos y pagos en Drawer"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<button type="button" class="crm-rep-row-btn js-crg-menu" data-id="' + cid + '" aria-expanded="false" title="Acciones del cargo"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function initPagosTable() {
        var exp = buildExportButtons('cobExportSlotPagos', 'OSpulso CRM - Pagos Recibidos', [0, 1, 2, 3, 4]);
        dtPagos = $('#tablaCrmPagos').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[0, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: exp.buttons,
            initComplete: exp.initComplete,
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action     = 'list_pagos';
                    d.id_cliente = clienteFiltro;
                },
                dataSrc: function (json) {
                    pagosCache = json.data || [];
                    var sumRec = 0, sumFav = 0;
                    pagosCache.forEach(function (r) {
                        sumRec += parseFloat(r.IMPORTE_TOTAL || 0);
                        sumFav += parseFloat(r.SALDO_FAVOR || 0);
                    });
                    var tfRec = document.getElementById('tfootPagRecibido');
                    var tfFav = document.getElementById('tfootPagFavor');
                    if (tfRec) tfRec.textContent = money(sumRec);
                    if (tfFav) tfFav.textContent = money(sumFav);
                    return pagosCache;
                }
            },
            columns: [
                {
                    data: 'ID_PAGO',
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Pago / Fecha'); },
                    render: function (id, type, row) {
                        if (type !== 'display') return (id || '') + ' - ' + (row.FECHA_PAGO || '');
                        return stackCell(esc(id), esc(row.FECHA_PAGO));
                    }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'Cliente'); },
                    render: function (nom, type, row) {
                        if (type !== 'display') return (nom || '') + ' (' + (row.ID_CLIENTE || '') + ')';
                        var lnk = '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '#tab-cobranza" class="crm-rep-primary text-decoration-none">' + esc(nom) + '</a>';
                        return stackCell(lnk, esc(row.ID_CLIENTE));
                    }
                },
                {
                    data: 'METODO_PAGO',
                    createdCell: function (td) { td.setAttribute('data-label', 'Método / Referencia'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return (d || '') + ' - Ref: ' + (row.REFERENCIA || 'Sin referencia');
                        return stackCell(esc(d), 'Ref: ' + esc(row.REFERENCIA || 'Sin referencia'));
                    }
                },
                {
                    data: 'IMPORTE_TOTAL',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Recibido / Aplicado'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return money(d) + ' (Apl: ' + money(row.IMPORTE_APLICADO) + ')';
                        return stackCell('<span class="crm-rep-amount crm-rep-amount-teal">' + money(d) + '</span>', 'Aplicado: ' + money(row.IMPORTE_APLICADO), 'right');
                    }
                },
                {
                    data: 'SALDO_FAVOR',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Saldo a Favor'); },
                    render: function (d, type) {
                        var n = parseFloat(d || 0);
                        if (type !== 'display') return money(n);
                        return n > 0
                            ? '<span class="crm-rep-badge crm-rep-badge-info">' + money(n) + '</span>'
                            : '<span class="crm-rep-secondary">$0.00</span>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return '';
                        var fav = parseFloat(row.SALDO_FAVOR || 0);
                        var btnFav = (CAN_UPDATE && fav > 0)
                            ? '<button type="button" class="crm-rep-row-btn js-pg-apply-favor" data-id="' + esc(row.ID_PAGO) + '" title="Aplicar saldo a favor a un cargo"><i class="bi bi-piggy-bank"></i></button>'
                            : '';
                        return '<div class="crm-rep-row-actions">'
                            + '<a href="../api/imprimir_comprobante_crm_api.pl?id_pago=' + encodeURIComponent(row.ID_PAGO) + '" target="_blank" rel="noopener" class="crm-rep-row-btn is-teal" title="Ver / Descargar Comprobante PDF"><i class="bi bi-file-earmark-pdf"></i></a>'
                            + btnFav
                            + '</div>';
                    }
                }
            ]
        });
    }

    function initCompsTable() {
        var exp = buildExportButtons('cobExportSlotComps', 'OSpulso CRM - Comprobantes y Facturas', [0, 1, 2, 3, 4]);
        dtComps = $('#tablaCrmComprobantes').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[0, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: exp.buttons,
            initComplete: exp.initComplete,
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action     = 'list_comprobantes';
                    d.id_cliente = clienteFiltro;
                },
                dataSrc: function (json) {
                    var arr = json.data || [];
                    var sumImp = 0;
                    arr.forEach(function (r) { sumImp += parseFloat(r.IMPORTE || 0); });
                    var tfImp = document.getElementById('tfootCmpImporte');
                    if (tfImp) tfImp.textContent = money(sumImp);
                    return arr;
                }
            },
            columns: [
                {
                    data: 'FOLIO',
                    createdCell: function (td) { td.setAttribute('data-label', 'Folio / Tipo'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return (d || '') + ' (' + (row.TIPO_DOC || '') + ' - ' + (row.FECHA_EMISION || '') + ')';
                        return stackCell(esc(d), esc(row.TIPO_DOC) + ' &bull; ' + esc(row.FECHA_EMISION));
                    }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    createdCell: function (td) { td.setAttribute('data-label', 'Cliente'); },
                    render: function (nom, type, row) {
                        if (type !== 'display') return (nom || '') + ' (' + (row.ID_CLIENTE || '') + ')';
                        var lnk = '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '#tab-facturacion" class="crm-rep-primary text-decoration-none">' + esc(nom) + '</a>';
                        return stackCell(lnk, esc(row.ID_CLIENTE));
                    }
                },
                {
                    data: 'UUID_FISCAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'UUID / Referencia'); },
                    render: function (d, type, row) {
                        var ref = row.ID_PAGO ? ('Pago ' + row.ID_PAGO) : (row.ID_CARGO ? ('Cargo ' + row.ID_CARGO) : '');
                        if (type !== 'display') return (d || 'Documental') + (ref ? ' - ' + ref : '');
                        return stackCell(esc(d || 'Documental'), esc(ref || row.NOTAS || ''));
                    }
                },
                {
                    data: 'IMPORTE',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Importe'); },
                    render: function (d, type) {
                        if (type !== 'display') return money(d);
                        return '<span class="crm-rep-amount">' + money(d) + '</span>';
                    }
                },
                {
                    data: 'ESTATUS_FISCAL',
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estatus'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return (row.BADGE && row.BADGE.texto) ? row.BADGE.texto : (d || '');
                        return badgeHtml(row.BADGE, d);
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return '';
                        if (row.ID_PAGO) {
                            return '<div class="crm-rep-row-actions"><a href="../api/imprimir_comprobante_crm_api.pl?id_pago=' + encodeURIComponent(row.ID_PAGO) + '" target="_blank" rel="noopener" class="crm-rep-row-btn is-teal"><i class="bi bi-file-earmark-pdf"></i><span>PDF</span></a></div>';
                        }
                        return '<span class="crm-rep-secondary">Documental</span>';
                    }
                }
            ]
        });
    }

    function switchVista(v) {
        vistaActiva = v || 'cargos';
        document.querySelectorAll('#cobVistaPills .btn-crm-filter-pill').forEach(function (b) {
            b.classList.toggle('active', b.getAttribute('data-vista') === vistaActiva);
        });
        document.getElementById('panelCobCargos').classList.toggle('d-none', vistaActiva !== 'cargos');
        document.getElementById('panelCobPagos').classList.toggle('d-none', vistaActiva !== 'pagos');
        document.getElementById('panelCobComprobantes').classList.toggle('d-none', vistaActiva !== 'comprobantes');

        if (vistaActiva === 'pagos') {
            if (!dtPagos) initPagosTable();
            else dtPagos.ajax.reload(null, false);
        } else if (vistaActiva === 'comprobantes') {
            if (!dtComps) initCompsTable();
            else dtComps.ajax.reload(null, false);
        } else if (dtCargos) {
            dtCargos.ajax.reload(null, false);
        }
    }

    function reloadAll() {
        cargarMetadata();
        if (dtCargos) dtCargos.ajax.reload(null, false);
        if (dtPagos)  dtPagos.ajax.reload(null, false);
        if (dtComps)  dtComps.ajax.reload(null, false);
    }

    function openPagoModal(cargoObj) {
        if (!meta.clientes.length) {
            Swal.fire('Sin clientes', 'Registra primero un cliente en Clientes y Prospectos.', 'info');
            return;
        }
        document.getElementById('formRegistrarPago').reset();
        document.getElementById('pg_fecha').value = meta.hoy;

        var idCli = cargoObj ? cargoObj.ID_CLIENTE : (clienteFiltro || meta.clientes[0].ID_CLIENTE);
        document.getElementById('pg_cliente').value = idCli;
        document.getElementById('pg_modo').value = cargoObj ? 'cargo' : 'fifo';
        document.getElementById('wrapPgCargo').classList.toggle('d-none', !cargoObj);

        populateCargosForCliente('pg_cargo', idCli, cargoObj ? cargoObj.ID_CARGO : '');
        if (cargoObj) {
            document.getElementById('pg_importe').value = parseFloat(cargoObj.SALDO || 0).toFixed(2);
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalRegistrarPago')).show();
    }

    function openNuevoCargoModal() {
        if (!meta.clientes.length) {
            Swal.fire('Sin clientes', 'Registra primero un cliente en Clientes y Prospectos.', 'info');
            return;
        }
        document.getElementById('formNuevoCargo').reset();
        var idCli = clienteFiltro || meta.clientes[0].ID_CLIENTE;
        document.getElementById('crg_cliente').value = idCli;
        document.getElementById('crg_limite').value  = meta.hoy;
        populateSubsForCliente(idCli);
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalNuevoCargo')).show();
    }

    function openAplicarSaldoModal(prePagoId, preClienteId, preCargoId) {
        var pagosFav = (meta.pagos_con_favor || []).filter(function (p) {
            return !preClienteId || p.ID_CLIENTE === preClienteId;
        });
        if (!pagosFav.length) {
            Swal.fire('Sin saldo a favor', 'Este cliente no tiene saldos a favor disponibles.', 'info');
            return;
        }
        document.getElementById('formAplicarSaldo').reset();
        var selPg = document.getElementById('ap_pago');
        selPg.innerHTML = pagosFav.map(function (p) {
            return '<option value="' + esc(p.ID_PAGO) + '" data-cli="' + esc(p.ID_CLIENTE) + '" data-favor="' + esc(p.SALDO_FAVOR) + '">' + esc(p.ID_PAGO) + ' — Disponible: ' + money(p.SALDO_FAVOR) + '</option>';
        }).join('');
        if (prePagoId) selPg.value = prePagoId;

        var opt = selPg.options[selPg.selectedIndex];
        var cid = opt ? opt.getAttribute('data-cli') : preClienteId;
        populateCargosForCliente('ap_cargo', cid, preCargoId || '');

        var fav = parseFloat(opt ? opt.getAttribute('data-favor') : 0);
        var selCg = document.getElementById('ap_cargo');
        var optCg = selCg.options[selCg.selectedIndex];
        var sld = parseFloat(optCg ? (optCg.getAttribute('data-saldo') || 0) : 0);
        document.getElementById('ap_importe').value = Math.min(fav, sld || fav).toFixed(2);

        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalAplicarSaldo')).show();
    }

    function openFiscalModal(cargoObj) {
        if (!meta.clientes.length) {
            Swal.fire('Sin clientes', 'Registra primero un cliente.', 'info');
            return;
        }
        document.getElementById('formRegistroFiscal').reset();
        document.getElementById('fac_cliente').value = cargoObj ? cargoObj.ID_CLIENTE : (clienteFiltro || meta.clientes[0].ID_CLIENTE);
        if (cargoObj) {
            document.getElementById('fac_importe').value = parseFloat(cargoObj.IMPORTE || 0).toFixed(2);
            document.getElementById('fac_notas').value   = 'Relacionada a cargo ' + cargoObj.ID_CARGO;
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalRegistroFiscal')).show();
    }

    function openCargoContextMenu(btn, cg) {
        if (!window.CrmContextMenu || !cg) return;
        var saldo = parseFloat(cg.SALDO || 0);
        var items = [
            { label: 'Ver detalle y aplicaciones', icon: 'bi-eye text-primary', onClick: function () { openCargoDrawer(cg.ID_CARGO); } }
        ];
        if (CAN_CREATE && saldo > 0.009) {
            items.push({ label: 'Registrar pago / parcialidad', icon: 'bi-cash-coin text-success', cls: 'text-success', onClick: function () { openPagoModal(cg); } });
        }
        if (CAN_UPDATE && saldo > 0.009) {
            items.push({ label: 'Aplicar saldo a favor', icon: 'bi-piggy-bank-fill text-primary', onClick: function () { openAplicarSaldoModal('', cg.ID_CLIENTE, cg.ID_CARGO); } });
        }
        items.push({ divider: true });
        if (CAN_CREATE) {
            items.push({ label: 'Registrar factura / NC', icon: 'bi-receipt text-teal', onClick: function () { openFiscalModal(cg); } });
        }
        items.push({ label: 'Enviar recordatorio', icon: 'bi-envelope-fill text-teal', href: 'crm_comunicaciones.pl?cliente=' + encodeURIComponent(cg.ID_CLIENTE) + '&plantilla=RECORDATORIO_PAGO&nuevo=1' });
        items.push({ label: 'Ver expediente cliente', icon: 'bi-person-vcard text-primary', href: 'crm_expediente.pl?id=' + encodeURIComponent(cg.ID_CLIENTE) + '#tab-cobranza' });
        if (CAN_DELETE && parseFloat(cg.PAGADO || 0) <= 0.005) {
            items.push({ divider: true });
            items.push({ label: 'Eliminar cargo (error)', icon: 'bi-trash3-fill text-danger', cls: 'text-danger', onClick: function () { eliminarCargo(cg); } });
        }
        window.CrmContextMenu.open(btn, items);
    }

    function eliminarCargo(cg) {
        Swal.fire({
            title: '¿Eliminar cargo ' + cg.ID_CARGO + '?',
            html: '<div class="small text-start">Se eliminará el cargo <strong>' + esc(cg.ID_CARGO) + '</strong> (' + esc(cg.CONCEPTO) + ') por <strong>' + money(cg.IMPORTE) + '</strong>.<br><span class="text-muted">Solo se permite borrar cargos sin abonos aplicados.</span></div>',
            input: 'text',
            inputLabel: 'Motivo obligatorio de eliminación (Auditable) *',
            inputPlaceholder: 'Ej: Cargo generado por error / duplicado',
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#B91C1C',
            confirmButtonText: 'Sí, eliminar cargo',
            cancelButtonText: 'Cancelar',
            inputValidator: function (val) {
                if (!val || val.trim().length < 4) return 'Captura un motivo de al menos 4 caracteres.';
            }
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'delete_cargo');
            fd.append('id_cargo', cg.ID_CARGO);
            fd.append('motivo', r.value.trim());
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1500, showConfirmButton: false });
                        reloadAll();
                    } else {
                        Swal.fire('Operación detenida', d.message, 'warning');
                    }
                });
        });
    }

    function openCargoDrawer(idCargo) {
        var drawerEl = document.getElementById('crmCargoDrawer');
        var bodyEl   = document.getElementById('crmDrawerCrgBody');
        document.getElementById('crmDrawerCrgTitle').textContent = 'Cargando ' + idCargo + '...';
        document.getElementById('crmDrawerCrgSub').textContent   = 'Consultando pagos y aplicaciones';
        bodyEl.innerHTML = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get_cargo&id_cargo=' + encodeURIComponent(idCargo), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message) + '</div>';
                    return;
                }
                var c = res.cargo;
                currentDrawerCargo = c;
                document.getElementById('crmDrawerCrgTitle').textContent = c.ID_CARGO + ' • ' + c.CLIENTE_NOMBRE;
                document.getElementById('crmDrawerCrgSub').textContent   = c.CONCEPTO;

                var saldo = parseFloat(c.SALDO || 0);
                var botonesCrg = '';
                if (saldo > 0.009 && CAN_CREATE) {
                    botonesCrg += '<button type="button" class="crm-drw-btn crm-drw-btn-primary js-drw-pay"><i class="bi bi-cash-coin"></i><span>Registrar Pago</span></button>';
                }
                if (saldo > 0.009 && CAN_UPDATE && (res.saldos_favor || []).length) {
                    botonesCrg += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-favor"><i class="bi bi-piggy-bank"></i><span>Aplicar Saldo Favor</span></button>';
                }
                botonesCrg += '<a href="crm_expediente.pl?id=' + encodeURIComponent(c.ID_CLIENTE) + '#tab-cobranza" class="crm-drw-btn ' + (saldo > 0.009 ? 'crm-drw-btn-neutral' : 'crm-drw-btn-primary') + ' crm-drw-btn-full"><i class="bi bi-person-vcard"></i><span>Ver Expediente 360&deg;</span></a>';
                if (CAN_DELETE && parseFloat(c.PAGADO || 0) <= 0.005) {
                    botonesCrg += '<button type="button" class="crm-drw-btn crm-drw-btn-danger crm-drw-btn-full js-drw-del-cargo"><i class="bi bi-trash3"></i><span>Eliminar Cargo (Error)</span></button>';
                }

                var appsHtml = (res.aplicaciones && res.aplicaciones.length)
                    ? '<div class="crm-timeline">' + res.aplicaciones.map(function (a) {
                        return '<div class="crm-timeline-item d-flex justify-content-between align-items-center gap-2">'
                            + '<div><div class="small text-navy font-monospace">' + esc(a.ID_PAGO) + ' &bull; ' + money(a.IMPORTE_APLICADO) + '</div>'
                            + '<div class="small text-muted">' + esc(a.FECHA_PAGO) + ' &bull; ' + esc(a.METODO_PAGO) + '</div></div>'
                            + '<a href="../api/imprimir_comprobante_crm_api.pl?id_pago=' + encodeURIComponent(a.ID_PAGO) + '" target="_blank" rel="noopener" class="crm-drw-btn crm-drw-btn-neutral" style="width:auto;min-height:32px;padding:0.25rem 0.6rem;"><i class="bi bi-file-earmark-pdf"></i><span>PDF</span></a>'
                            + '</div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">A&uacute;n sin pagos aplicados a este cargo.</div>';

                bodyEl.innerHTML = ''
                    + '<div class="crm-drawer-card">'
                    + '  <div class="d-flex justify-content-between align-items-center mb-3">'
                    + '    <span class="small text-uppercase text-muted">' + esc(c.TIPO_CARGO) + '</span>'
                    +      badgeHtml(c.BADGE, c.ESTADO_EFECTIVO)
                    + '  </div>'
                    + '  <div class="crm-drawer-kv-list">'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Emisi&oacute;n</span><span class="crm-drawer-kv-val">' + esc(c.FECHA_EMISION) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Fecha l&iacute;mite</span><span class="crm-drawer-kv-val">' + esc(c.FECHA_LIMITE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Importe original</span><span class="crm-drawer-kv-val">' + money(c.IMPORTE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Total aplicado</span><span class="crm-drawer-kv-val text-success">' + money(c.PAGADO) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Saldo pendiente</span><span class="crm-drawer-kv-val ' + (saldo > 0 ? 'text-danger' : 'text-success') + '">' + money(saldo) + '</span></div>'
                    + '  </div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-sliders text-teal"></i><span>Acciones de Cobranza</span></div>'
                    + '  <div class="crm-drawer-actions-grid">' + botonesCrg + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-clock-history text-teal"></i><span>Historial de Pagos y Parcialidades</span></div>'
                    +    appsHtml
                    + '</div>';
            });
    }

    function bindEvents() {
        syncContextBanner();
        if (estadoFiltro !== 'ALL') {
            document.querySelectorAll('#cargosEstadoPills .btn-crm-filter-pill').forEach(function (b) {
                b.classList.toggle('active', b.getAttribute('data-estado') === estadoFiltro);
            });
        }

        document.getElementById('btnAbrirRegistrarPago')?.addEventListener('click', function () { openPagoModal(null); });
        document.getElementById('btnAbrirNuevoCargo')?.addEventListener('click', openNuevoCargoModal);
        document.getElementById('btnAbrirRegistroFiscal')?.addEventListener('click', function () { openFiscalModal(null); });
        document.getElementById('btnRecargarCobranza')?.addEventListener('click', reloadAll);

        document.getElementById('btnLimpiarFiltroCob')?.addEventListener('click', function () {
            clienteFiltro = '';
            subFiltro = '';
            syncContextBanner();
            reloadAll();
        });

        document.querySelectorAll('#cobVistaPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () { switchVista(btn.getAttribute('data-vista')); });
        });

        document.querySelectorAll('#cargosEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#cargosEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtCargos) dtCargos.ajax.reload();
            });
        });

        var sTimer = null;
        document.getElementById('cobSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () {
                if (vistaActiva === 'cargos' && dtCargos) dtCargos.search(q).draw();
                else if (vistaActiva === 'pagos' && dtPagos) dtPagos.search(q).draw();
                else if (vistaActiva === 'comprobantes' && dtComps) dtComps.search(q).draw();
            }, 250);
        });

        document.querySelectorAll('.js-cob-export').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var idx = parseInt(btn.getAttribute('data-idx'), 10);
                var dt = (vistaActiva === 'pagos') ? dtPagos : (vistaActiva === 'comprobantes' ? dtComps : dtCargos);
                if (dt && !isNaN(idx)) dt.button(idx).trigger();
            });
        });

        document.getElementById('pg_cliente')?.addEventListener('change', function () {
            populateCargosForCliente('pg_cargo', this.value, '');
        });
        document.getElementById('pg_modo')?.addEventListener('change', function () {
            document.getElementById('wrapPgCargo').classList.toggle('d-none', this.value !== 'cargo');
        });
        document.getElementById('pg_cargo')?.addEventListener('change', function () {
            var opt = this.options[this.selectedIndex];
            var sld = opt ? opt.getAttribute('data-saldo') : '';
            if (sld) document.getElementById('pg_importe').value = parseFloat(sld).toFixed(2);
        });
        document.getElementById('crg_cliente')?.addEventListener('change', function () {
            populateSubsForCliente(this.value);
        });
        document.getElementById('ap_pago')?.addEventListener('change', function () {
            var opt = this.options[this.selectedIndex];
            var cid = opt ? opt.getAttribute('data-cli') : '';
            populateCargosForCliente('ap_cargo', cid, '');
        });

        document.getElementById('tablaCrmCargos')?.addEventListener('click', function (ev) {
            var drw = ev.target.closest('.js-crg-drawer');
            if (drw) { openCargoDrawer(drw.getAttribute('data-id')); return; }
            var mnu = ev.target.closest('.js-crg-menu');
            if (mnu) {
                ev.stopPropagation();
                var cg = cargosCache.find(function (x) { return x.ID_CARGO === mnu.getAttribute('data-id'); });
                if (cg) openCargoContextMenu(mnu, cg);
            }
        });

        document.getElementById('tablaCrmPagos')?.addEventListener('click', function (ev) {
            var btn = ev.target.closest('.js-pg-apply-favor');
            if (!btn) return;
            var pg = pagosCache.find(function (x) { return x.ID_PAGO === btn.getAttribute('data-id'); });
            if (pg) openAplicarSaldoModal(pg.ID_PAGO, pg.ID_CLIENTE, '');
        });

        document.getElementById('crmDrawerCrgBody')?.addEventListener('click', function (ev) {
            if (!currentDrawerCargo) return;
            var drwInst = bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmCargoDrawer'));
            if (ev.target.closest('.js-drw-pay'))       { drwInst.hide(); openPagoModal(currentDrawerCargo); return; }
            if (ev.target.closest('.js-drw-favor'))     { drwInst.hide(); openAplicarSaldoModal('', currentDrawerCargo.ID_CLIENTE, currentDrawerCargo.ID_CARGO); return; }
            if (ev.target.closest('.js-drw-del-cargo')) { drwInst.hide(); eliminarCargo(currentDrawerCargo); }
        });

        document.getElementById('formRegistrarPago')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalRegistrarPago')).hide();
                        Swal.fire({
                            icon: 'success',
                            title: 'Pago registrado',
                            text: d.message,
                            showCancelButton: true,
                            confirmButtonColor: '#19B7A5',
                            confirmButtonText: 'Abrir Comprobante PDF',
                            cancelButtonText: 'Cerrar'
                        }).then(function (res) {
                            if (res.isConfirmed && d.comprobante_url) {
                                window.open(d.comprobante_url, '_blank', 'noopener');
                            }
                        });
                        reloadAll();
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });

        ['formNuevoCargo', 'formAplicarSaldo', 'formRegistroFiscal'].forEach(function (fid) {
            var modalId = fid === 'formNuevoCargo' ? 'modalNuevoCargo' : (fid === 'formAplicarSaldo' ? 'modalAplicarSaldo' : 'modalRegistroFiscal');
            document.getElementById(fid)?.addEventListener('submit', function (ev) {
                ev.preventDefault();
                var fd = new FormData(this);
                fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function (r) { return r.json(); })
                    .then(function (d) {
                        if (d.status === 'success') {
                            bootstrap.Modal.getOrCreateInstance(document.getElementById(modalId)).hide();
                            Swal.fire({ icon: 'success', title: d.message, timer: 1600, showConfirmButton: false });
                            reloadAll();
                        } else {
                            Swal.fire('Aviso', d.message, 'warning');
                        }
                    });
            });
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        cargarMetadata().then(function () {
            initCargosTable();
            if (vistaActiva !== 'cargos') switchVista(vistaActiva);
        });
    });
})();
