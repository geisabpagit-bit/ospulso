/* ============================================================================
   OSpulso CRM SaaS — Sub-Fase 6A: Atención a Clientes y Tickets
   (js/crm_tickets.js) — Server-Side + Drawer Plano + Hilo de Seguimiento
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmTicketsApp');
    if (!root) return;

    var API_URL    = root.dataset.apiUrl || '../api/crm_tickets_api.pl';
    var CAN_CREATE = root.dataset.canCreate === '1';
    var CAN_UPDATE = root.dataset.canUpdate === '1';
    var CAN_DELETE = root.dataset.canDelete === '1';
    var CLI_INIT   = root.dataset.clienteInit || '';
    var SUB_INIT   = root.dataset.subInit || '';
    var NUEVO_INIT = root.dataset.nuevoInit === '1';

    var dtTickets     = null;
    var estadoFiltro  = 'ALL';
    var clienteFiltro = CLI_INIT;
    var rowsCache     = [];
    var currentTkt    = null;
    var meta          = { categorias: [], clientes: [], suscripciones: [], usuario_actual: '' };

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function badgeHtml(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', icono: 'bi-dash-circle-fill', texto: fallback || 'N/A' };
        return '<span class="crm-sem-badge ' + esc(obj.clase) + '"><i class="bi ' + esc(obj.icono) + '"></i>' + esc(obj.texto) + '</span>';
    }

    function syncClienteBanner() {
        var b = document.getElementById('tktClienteBanner');
        var l = document.getElementById('lblTktCliente');
        if (!b) return;
        if (clienteFiltro) {
            l.textContent = clienteFiltro;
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
                var selCli = document.getElementById('tkt_cliente');
                if (selCli) {
                    selCli.innerHTML = (res.clientes || []).length
                        ? res.clientes.map(function (c) {
                            return '<option value="' + esc(c.ID_CLIENTE) + '">' + esc(c.NOMBRE_COMERCIAL) + ' (' + esc(c.ID_CLIENTE) + ')</option>';
                        }).join('')
                        : '<option value="">Sin clientes disponibles...</option>';
                }
                var selCat = document.getElementById('tkt_categoria');
                if (selCat) {
                    selCat.innerHTML = (res.categorias || []).map(function (c) {
                        return '<option value="' + esc(c) + '">' + esc(c) + '</option>';
                    }).join('');
                }
            });
    }

    function populateSubs(idCli, preSub) {
        var sel = document.getElementById('tkt_sub');
        if (!sel) return;
        var list = (meta.suscripciones || []).filter(function (s) { return s.ID_CLIENTE === idCli; });
        sel.innerHTML = '<option value="">Sin suscripci&oacute;n espec&iacute;fica</option>'
            + list.map(function (s) {
                return '<option value="' + esc(s.ID_SUSCRIPCION) + '">' + esc(s.ID_SUSCRIPCION) + ' &bull; ' + esc(s.PLAN_NOMBRE) + ' (' + esc(s.ESTADO_ADMIN) + ')</option>';
            }).join('');
        if (preSub) sel.value = preSub;
    }

    function openTicketModal(tkt) {
        if (!tkt && !CAN_CREATE) return;
        if (tkt && !CAN_UPDATE) return;
        if (!(meta.clientes || []).length) {
            Swal.fire('Sin clientes', 'Registra primero un cliente en el CRM.', 'info');
            return;
        }
        var form = document.getElementById('formCrmTicket');
        form.reset();
        document.getElementById('tkt_id').value = tkt ? tkt.ID_TICKET : '';
        document.getElementById('modalTktTitulo').textContent = tkt ? ('Editar Ticket ' + tkt.ID_TICKET) : 'Nuevo Ticket de Atención';

        var cid = tkt ? tkt.ID_CLIENTE : (clienteFiltro || meta.clientes[0].ID_CLIENTE);
        document.getElementById('tkt_cliente').value = cid;
        populateSubs(cid, tkt ? (tkt.ID_SUSCRIPCION || '') : SUB_INIT);

        if (tkt) {
            document.getElementById('tkt_categoria').value = tkt.CATEGORIA || 'Consulta general';
            document.getElementById('tkt_prioridad').value = tkt.PRIORIDAD || 'Media';
            document.getElementById('tkt_estado').value    = tkt.ESTADO || 'Abierto';
            document.getElementById('tkt_resp').value      = tkt.RESPONSABLE || meta.usuario_actual || '';
            document.getElementById('tkt_asunto').value    = tkt.ASUNTO || '';
            document.getElementById('tkt_desc').value      = tkt.DESCRIPCION || '';
        } else {
            document.getElementById('tkt_resp').value = meta.usuario_actual || '';
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmTicket')).show();
    }

    function syncFollowupNotifyToggle() {
        var sel  = document.getElementById('fu_tipo');
        var wrap = document.getElementById('fu_notificar_wrap');
        var chk  = document.getElementById('fu_notificar_cli');
        if (!sel || !wrap || !chk) return;
        var esResp = sel.value === 'Respuesta';
        wrap.classList.toggle('d-none', !esResp);
        chk.checked = esResp;
    }

    function openFollowupModal(tkt) {
        if (!CAN_UPDATE || !tkt) return;
        var form = document.getElementById('formTicketFollowup');
        form.reset();
        document.getElementById('fu_id_ticket').value = tkt.ID_TICKET;
        document.getElementById('fu_subtitle').textContent = tkt.ID_TICKET + ' • ' + tkt.ASUNTO;
        syncFollowupNotifyToggle();
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalTicketFollowup')).show();
    }

    function cambiarEstadoRapido(tkt, nuevoEstado) {
        Swal.fire({
            title: 'Cambiar ' + tkt.ID_TICKET + ' a ' + nuevoEstado,
            input: 'text',
            inputLabel: 'Nota / Motivo (se registra en el hilo del ticket)',
            inputValue: 'Ticket marcado como ' + nuevoEstado,
            showCancelButton: true,
            confirmButtonColor: '#0A2A66',
            confirmButtonText: 'Confirmar',
            cancelButtonText: 'Cancelar'
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'change_status');
            fd.append('id_ticket', tkt.ID_TICKET);
            fd.append('estado', nuevoEstado);
            fd.append('motivo', r.value || 'Cambio de estado');
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1300, showConfirmButton: false });
                        if (dtTickets) dtTickets.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });
    }

    function eliminarTicket(tkt) {
        Swal.fire({
            title: '¿Eliminar ticket ' + tkt.ID_TICKET + '?',
            input: 'text',
            inputLabel: 'Motivo obligatorio de eliminación (Auditable) *',
            inputPlaceholder: 'Ej: Ticket duplicado o creado por error',
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#B91C1C',
            confirmButtonText: 'Sí, eliminar',
            cancelButtonText: 'Cancelar',
            inputValidator: function (v) {
                if (!v || v.trim().length < 4) return 'Captura un motivo de al menos 4 caracteres.';
            }
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'delete');
            fd.append('id_ticket', tkt.ID_TICKET);
            fd.append('motivo', r.value.trim());
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtTickets) dtTickets.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });
    }

    function openTicketContextMenu(btn, tkt) {
        if (!window.CrmContextMenu || !tkt) return;
        var items = [
            { label: 'Ver detalle e hilo', icon: 'bi-layout-sidebar-inset-reverse text-teal', onClick: function () { openTicketDrawer(tkt.ID_TICKET); } },
            { label: 'Abrir Expediente 360°', icon: 'bi-person-vcard text-primary', href: 'crm_expediente.pl?id=' + encodeURIComponent(tkt.ID_CLIENTE) + '#tab-atencion' }
        ];
        if (CAN_UPDATE) {
            items.push({ divider: true });
            items.push({ label: 'Agregar seguimiento', icon: 'bi-chat-left-text text-primary', onClick: function () { openFollowupModal(tkt); } });
            items.push({ label: 'Editar ticket', icon: 'bi-pencil text-teal', onClick: function () { openTicketModal(tkt); } });
            if (tkt.ESTADO !== 'Resuelto' && tkt.ESTADO !== 'Cerrado') {
                items.push({ label: 'Marcar como Resuelto', icon: 'bi-check-circle text-success', cls: 'text-success', onClick: function () { cambiarEstadoRapido(tkt, 'Resuelto'); } });
                items.push({ label: 'Cerrar ticket', icon: 'bi-lock text-secondary', onClick: function () { cambiarEstadoRapido(tkt, 'Cerrado'); } });
            } else {
                items.push({ label: 'Reabrir ticket', icon: 'bi-arrow-counterclockwise text-primary', onClick: function () { cambiarEstadoRapido(tkt, 'Abierto'); } });
            }
        }
        if (CAN_DELETE) {
            items.push({ divider: true });
            items.push({ label: 'Eliminar ticket', icon: 'bi-trash3-fill text-danger', cls: 'text-danger', onClick: function () { eliminarTicket(tkt); } });
        }
        window.CrmContextMenu.open(btn, items);
    }

    function openTicketDrawer(idTkt) {
        var drawerEl = document.getElementById('crmTicketDrawer');
        var bodyEl   = document.getElementById('crmDrawerTktBody');
        document.getElementById('crmDrawerTktTitle').textContent = 'Cargando ' + idTkt + '...';
        document.getElementById('crmDrawerTktSub').textContent   = 'Consultando seguimiento y trazabilidad';
        bodyEl.innerHTML = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get&id_ticket=' + encodeURIComponent(idTkt), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message) + '</div>';
                    return;
                }
                var t = res.ticket;
                currentTkt = t;
                document.getElementById('crmDrawerTktTitle').textContent = t.ID_TICKET + ' • ' + t.CATEGORIA;
                document.getElementById('crmDrawerTktSub').textContent   = t.CLIENTE_NOMBRE + (t.ID_SUSCRIPCION ? ' (' + t.ID_SUSCRIPCION + ')' : '');

                var btns = '<a href="crm_expediente.pl?id=' + encodeURIComponent(t.ID_CLIENTE) + '#tab-atencion" class="crm-drw-btn crm-drw-btn-primary crm-drw-btn-full"><i class="bi bi-person-vcard"></i><span>Abrir Expediente 360&deg;</span></a>';
                if (CAN_UPDATE) {
                    btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-followup"><i class="bi bi-chat-left-text"></i><span>Seguimiento</span></button>';
                    btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-edit"><i class="bi bi-pencil"></i><span>Editar</span></button>';
                    if (t.ESTADO !== 'Resuelto' && t.ESTADO !== 'Cerrado') {
                        btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-status" data-est="Resuelto"><i class="bi bi-check-circle"></i><span>Resolver</span></button>';
                        btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-status" data-est="Cerrado"><i class="bi bi-lock"></i><span>Cerrar</span></button>';
                    } else {
                        btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral crm-drw-btn-full js-drw-status" data-est="Abierto"><i class="bi bi-arrow-counterclockwise"></i><span>Reabrir Ticket</span></button>';
                    }
                }
                if (CAN_DELETE) {
                    btns += '<button type="button" class="crm-drw-btn crm-drw-btn-danger crm-drw-btn-full js-drw-del"><i class="bi bi-trash3"></i><span>Eliminar Ticket</span></button>';
                }

                var segHtml = (res.seguimientos && res.seguimientos.length)
                    ? '<div class="crm-timeline">' + res.seguimientos.map(function (s) {
                        var esInt = String(s.TIPO || '').toLowerCase() === 'nota interna';
                        var tagInt = esInt ? ' <span class="crm-rep-badge crm-rep-badge-warn">Interna</span>' : '';
                        return '<div class="crm-timeline-item">'
                            + '<div class="d-flex justify-content-between align-items-baseline gap-2 small">'
                            + '  <span class="text-navy fw-medium">' + esc(s.TIPO) + tagInt + '</span>'
                            + '  <span class="text-muted font-monospace">' + esc(s.FECHA_HORA) + '</span>'
                            + '</div>'
                            + '<div class="small text-secondary mt-1">' + esc(s.MENSAJE) + '</div>'
                            + '<div class="small text-muted mt-1">' + esc(s.USUARIO) + '</div></div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">Sin seguimientos registrados.</div>';

                var esPortal = String(t.ORIGEN || '') === 'PORTAL_CLIENTE';
                var repInfo  = t.REPORTADO_POR_NOMBRE
                    ? (esc(t.REPORTADO_POR_NOMBRE) + (t.REPORTADO_POR_CORREO ? ' (' + esc(t.REPORTADO_POR_CORREO) + ')' : ''))
                    : '';

                bodyEl.innerHTML = ''
                    + '<div class="crm-drawer-card">'
                    + '  <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">'
                    +      badgeHtml(t.BADGE, t.ESTADO)
                    +      badgeHtml(t.BADGE_PRIO, t.PRIORIDAD)
                    + '  </div>'
                    + '  <div class="crm-drawer-kv-list">'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Asunto</span><span class="crm-drawer-kv-val">' + esc(t.ASUNTO) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Categor&iacute;a</span><span class="crm-drawer-kv-val">' + esc(t.CATEGORIA) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Origen</span><span class="crm-drawer-kv-val">' + (esPortal ? 'Portal de Organizaci&oacute;n' : 'CRM Interno') + '</span></div>'
                    + (repInfo ? '<div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Reportado por</span><span class="crm-drawer-kv-val">' + repInfo + '</span></div>' : '')
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Responsable</span><span class="crm-drawer-kv-val">' + esc(t.RESPONSABLE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Apertura</span><span class="crm-drawer-kv-val font-monospace">' + esc(t.FECHA_APERTURA) + '</span></div>'
                    + (t.FECHA_CIERRE ? '<div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Cierre</span><span class="crm-drawer-kv-val font-monospace">' + esc(t.FECHA_CIERRE) + '</span></div>' : '')
                    + '  </div>'
                    + '  <div class="mt-2 pt-2 border-top small text-secondary">' + esc(t.DESCRIPCION) + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-sliders text-teal"></i><span>Acciones del Ticket</span></div>'
                    + '  <div class="crm-drawer-actions-grid">' + btns + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-clock-history text-teal"></i><span>Hilo de Seguimiento e Historial</span></div>'
                    +    segHtml
                    + '</div>';
            });
    }

    function initDataTable() {
        dtTickets = $('#tablaCrmTickets').DataTable({
            processing: true,
            serverSide: true,
            autoWidth: false,
            responsive: false,
            dom: 'rt<"d-flex flex-wrap justify-content-between align-items-center gap-2 mt-3"ip>',
            pageLength: 10,
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action     = 'list';
                    d.estado     = estadoFiltro;
                    d.prioridad  = document.getElementById('tktFiltroPrio')?.value || 'ALL';
                    d.id_cliente = clienteFiltro;
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        var c = json.counters;
                        document.getElementById('cntTktAll').textContent   = c.all || 0;
                        document.getElementById('cntTktAb').textContent    = c.abiertos || 0;
                        document.getElementById('cntTktProc').textContent  = c.en_curso || 0;
                        document.getElementById('cntTktRes').textContent   = c.resueltos || 0;
                        document.getElementById('cntTktCer').textContent   = c.cerrados || 0;
                        document.getElementById('kpiTktTotal').textContent = c.all || 0;
                        document.getElementById('kpiTktAb').textContent    = c.abiertos || 0;
                        document.getElementById('kpiTktProc').textContent  = c.en_curso || 0;
                        document.getElementById('kpiTktFin').textContent   = (c.resueltos || 0) + (c.cerrados || 0);
                    }
                    rowsCache = json.data || [];
                    var tfRes = document.getElementById('tfootTktResumen');
                    if (tfRes) tfRes.textContent = 'Total en vista: ' + rowsCache.length + ' ticket(s)';
                    return rowsCache;
                }
            },
            columns: [
                {
                    data: 'ID_TICKET',
                    orderable: false,
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Ticket / Apertura'); },
                    render: function (d, t, row) {
                        return '<div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(d) + '</span><span class="crm-rep-secondary">' + esc(row.FECHA_APERTURA) + '</span></div>';
                    }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Cliente / Suscripción'); },
                    render: function (d, t, row) {
                        return '<div class="crm-rep-stack"><a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '#tab-atencion" class="crm-rep-primary text-decoration-none">' + esc(d) + '</a><span class="crm-rep-secondary">' + esc(row.ID_SUSCRIPCION || row.ID_CLIENTE) + '</span></div>';
                    }
                },
                {
                    data: 'ASUNTO',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Asunto / Categoría'); },
                    render: function (d, t, row) {
                        var sub = esc(row.CATEGORIA);
                        if (String(row.ORIGEN || '') === 'PORTAL_CLIENTE') {
                            sub += ' &bull; Portal' + (row.REPORTADO_POR_NOMBRE ? ' (' + esc(row.REPORTADO_POR_NOMBRE) + ')' : '');
                        }
                        return '<div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(d) + '</span><span class="crm-rep-secondary">' + sub + '</span></div>';
                    }
                },
                {
                    data: 'PRIORIDAD',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Prioridad'); },
                    render: function (d, t, row) {
                        var cls = String((row.BADGE_PRIO && row.BADGE_PRIO.clase) || '');
                        var tone = cls.indexOf('rojo') !== -1 ? 'err' : (cls.indexOf('naranja') !== -1 || cls.indexOf('amarillo') !== -1 ? 'warn' : (cls.indexOf('azul') !== -1 ? 'info' : 'neu'));
                        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc((row.BADGE_PRIO && row.BADGE_PRIO.texto) || d) + '</span>';
                    }
                },
                {
                    data: 'ESTADO',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estado / Resp.'); },
                    render: function (d, t, row) {
                        var cls = String((row.BADGE && row.BADGE.clase) || '');
                        var tone = cls.indexOf('verde') !== -1 ? 'ok' : (cls.indexOf('azul') !== -1 ? 'info' : (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1 ? 'warn' : (cls.indexOf('rojo') !== -1 ? 'err' : 'neu')));
                        return '<div class="crm-rep-stack align-center"><span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc((row.BADGE && row.BADGE.texto) || d) + '</span><span class="crm-rep-secondary">' + esc(row.RESPONSABLE) + '</span></div>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, t, row) {
                        var tid = esc(row.ID_TICKET);
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-tkt-drawer" data-id="' + tid + '" title="Ver detalle e hilo"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<button type="button" class="crm-rep-row-btn js-tkt-menu" data-id="' + tid + '" title="Acciones"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function bindEvents() {
        syncClienteBanner();
        document.getElementById('btnNuevoTicket')?.addEventListener('click', function () { openTicketModal(null); });
        document.getElementById('btnRecargarTickets')?.addEventListener('click', function () { if (dtTickets) dtTickets.ajax.reload(null, false); });
        document.getElementById('btnLimpiarTktCliente')?.addEventListener('click', function () {
            clienteFiltro = '';
            syncClienteBanner();
            if (dtTickets) dtTickets.ajax.reload();
        });

        document.querySelectorAll('#tktEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#tktEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtTickets) dtTickets.ajax.reload();
            });
        });

        document.getElementById('tktFiltroPrio')?.addEventListener('change', function () { if (dtTickets) dtTickets.ajax.reload(); });

        var sTimer = null;
        document.getElementById('tktSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtTickets) dtTickets.search(q).draw(); }, 250);
        });

        document.getElementById('tkt_cliente')?.addEventListener('change', function () { populateSubs(this.value, ''); });
        document.getElementById('fu_tipo')?.addEventListener('change', syncFollowupNotifyToggle);

        document.getElementById('formCrmTicket')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmTicket')).hide();
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtTickets) dtTickets.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });

        document.getElementById('formTicketFollowup')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            var chk = document.getElementById('fu_notificar_cli');
            fd.set('notificar_cliente', (chk && chk.checked) ? '1' : '0');
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalTicketFollowup')).hide();
                        Swal.fire({ icon: 'success', title: d.message, timer: 1300, showConfirmButton: false });
                        if (dtTickets) dtTickets.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });

        document.getElementById('tablaCrmTickets')?.addEventListener('click', function (ev) {
            var dBtn = ev.target.closest('.js-tkt-drawer');
            if (dBtn) { openTicketDrawer(dBtn.getAttribute('data-id')); return; }
            var mBtn = ev.target.closest('.js-tkt-menu');
            if (mBtn) {
                ev.stopPropagation();
                var row = rowsCache.find(function (x) { return x.ID_TICKET === mBtn.getAttribute('data-id'); });
                if (row) openTicketContextMenu(mBtn, row);
            }
        });

        document.getElementById('crmDrawerTktBody')?.addEventListener('click', function (ev) {
            if (!currentTkt) return;
            var drw = bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmTicketDrawer'));
            if (ev.target.closest('.js-drw-followup')) { drw.hide(); openFollowupModal(currentTkt); return; }
            if (ev.target.closest('.js-drw-edit'))     { drw.hide(); openTicketModal(currentTkt); return; }
            var stBtn = ev.target.closest('.js-drw-status');
            if (stBtn) { drw.hide(); cambiarEstadoRapido(currentTkt, stBtn.getAttribute('data-est')); return; }
            if (ev.target.closest('.js-drw-del'))      { drw.hide(); eliminarTicket(currentTkt); }
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        initDataTable();
        cargarMetadata().then(function () {
            if (NUEVO_INIT) openTicketModal(null);
        });
    });
})();
