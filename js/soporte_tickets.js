/* ============================================================================
   OSpulso — Portal de Soporte y Tickets Tenant-Scoped (js/soporte_tickets.js)
   Patrón Diamond Finanzas-Compact v1.0 + Drawer Plano con Hilo Público
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('soporteTicketsApp');
    if (!root) return;

    var API_URL    = root.dataset.apiUrl || '../api/soporte_tickets_api.pl';
    var NUEVO_INIT = root.dataset.nuevoInit === '1';

    var dtSoporte    = null;
    var estadoFiltro = 'ALL';
    var currentTkt   = null;
    var newFiles     = [];
    var replyFiles   = [];
    var MAX_FILES    = 3;
    var MAX_BYTES    = 5 * 1024 * 1024;
    var ALLOWED_EXT  = { jpg: 1, jpeg: 1, png: 1, webp: 1, pdf: 1 };

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function fmtBytes(b) {
        var n = Number(b || 0);
        if (n >= 1024 * 1024) return (n / (1024 * 1024)).toFixed(2) + ' MB';
        if (n >= 1024) return Math.round(n / 1024) + ' KB';
        return n + ' B';
    }

    function extOf(name) {
        var m = String(name || '').toLowerCase().match(/\.([a-z0-9]+)$/);
        return m ? m[1] : '';
    }

    function addFilesToQueue(queue, fileList) {
        var errs = [];
        Array.prototype.forEach.call(fileList || [], function (f) {
            if (!f) return;
            if (queue.length >= MAX_FILES) {
                errs.push('Límite máximo de ' + MAX_FILES + ' archivos por envío.');
                return;
            }
            var ext = extOf(f.name);
            if (!ALLOWED_EXT[ext]) {
                errs.push(f.name + ': formato no permitido (solo JPG, PNG, WEBP o PDF).');
                return;
            }
            if (f.size <= 0) {
                errs.push(f.name + ': archivo vacío.');
                return;
            }
            if (f.size > MAX_BYTES) {
                errs.push(f.name + ': excede el máximo de 5 MB (' + fmtBytes(f.size) + ').');
                return;
            }
            queue.push(f);
        });
        if (errs.length) {
            Swal.fire('Validación de archivos', errs.join('\n'), 'warning');
        }
    }

    function renderFileQueue(queue, previewEl, countEl, removeCls) {
        if (countEl) countEl.textContent = queue.length + ' / ' + MAX_FILES;
        if (!previewEl) return;
        if (!queue.length) {
            previewEl.innerHTML = '';
            previewEl.classList.add('d-none');
            return;
        }
        previewEl.classList.remove('d-none');
        previewEl.innerHTML = queue.map(function (f, i) {
            var isPdf = extOf(f.name) === 'pdf';
            var ico = isPdf ? 'bi-file-earmark-pdf text-danger' : 'bi-file-earmark-image text-teal';
            return '<div class="crm-adj-chip">'
                + '<div class="crm-adj-chip-info">'
                + '  <i class="bi ' + ico + '"></i>'
                + '  <span class="crm-adj-chip-name" title="' + esc(f.name) + '">' + esc(f.name) + '</span>'
                + '  <span class="crm-adj-chip-size">' + esc(fmtBytes(f.size)) + '</span>'
                + '</div>'
                + '<div class="crm-adj-chip-actions">'
                + '  <button type="button" class="crm-adj-icon-btn is-danger ' + removeCls + '" data-idx="' + i + '" title="Quitar archivo"><i class="bi bi-x-lg"></i></button>'
                + '</div>'
                + '</div>';
        }).join('');
    }

    function renderAdjuntosGuardados(list) {
        if (!list || !list.length) return '';
        return '<div class="crm-adj-list">' + list.map(function (a) {
            var isPdf = String(a.MIME_TYPE || '').indexOf('pdf') !== -1;
            var ico   = isPdf ? 'bi-file-earmark-pdf text-danger' : 'bi-file-earmark-image text-teal';
            var urlV  = API_URL + '?action=view_attachment&id_adjunto=' + encodeURIComponent(a.ID_ADJUNTO);
            var urlD  = urlV + '&download=1';
            return '<div class="crm-adj-chip">'
                + '<div class="crm-adj-chip-info">'
                + '  <i class="bi ' + ico + '"></i>'
                + '  <span class="crm-adj-chip-name" title="' + esc(a.NOMBRE_ORIGINAL) + '">' + esc(a.NOMBRE_ORIGINAL) + '</span>'
                + '  <span class="crm-adj-chip-size">' + esc(fmtBytes(a.TAMANO_BYTES)) + '</span>'
                + '</div>'
                + '<div class="crm-adj-chip-actions">'
                + '  <a href="' + urlV + '" target="_blank" rel="noopener" class="crm-adj-icon-btn is-teal" title="Ver archivo"><i class="bi bi-eye"></i></a>'
                + '  <a href="' + urlD + '" class="crm-adj-icon-btn" title="Descargar"><i class="bi bi-download"></i></a>'
                + '</div>'
                + '</div>';
        }).join('') + '</div>';
    }

    function badgeHtml(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', icono: 'bi-dash-circle-fill', texto: fallback || 'N/A' };
        return '<span class="crm-sem-badge ' + esc(obj.clase) + '"><i class="bi ' + esc(obj.icono) + '"></i>' + esc(obj.texto) + '</span>';
    }

    function cargarMetadata() {
        return fetch(API_URL + '?action=metadata', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') return;
                var selCat = document.getElementById('sop_categoria');
                if (selCat) {
                    selCat.innerHTML = (res.categorias || []).map(function (c) {
                        return '<option value="' + esc(c) + '">' + esc(c) + '</option>';
                    }).join('');
                }
                var selSub = document.getElementById('sop_sub');
                if (selSub) {
                    selSub.innerHTML = '<option value="">General de la organizaci&oacute;n</option>'
                        + (res.suscripciones || []).map(function (s) {
                            return '<option value="' + esc(s.ID_SUSCRIPCION) + '">'
                                + esc(s.ID_SUSCRIPCION) + ' &bull; ' + esc(s.PLAN_NOMBRE)
                                + ' (' + esc(s.ESTADO_ADMIN) + ')</option>';
                        }).join('');
                }
            });
    }

    function openNuevoModal() {
        var form = document.getElementById('formNuevoSoporteTicket');
        if (form) form.reset();
        newFiles = [];
        renderFileQueue(newFiles, document.getElementById('sop_adj_preview'), document.getElementById('sop_adj_count'), 'js-rm-sop-new-file');
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalNuevoSoporteTicket')).show();
    }

    function openTicketDrawer(idTkt) {
        var drawerEl = document.getElementById('soporteTicketDrawer');
        var bodyEl   = document.getElementById('sopDrawerBody');
        document.getElementById('sopDrawerTitle').textContent = 'Cargando ' + idTkt + '...';
        document.getElementById('sopDrawerSub').textContent   = 'Consultando historial de atención';
        bodyEl.innerHTML = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get&id_ticket=' + encodeURIComponent(idTkt), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message || 'No se pudo cargar el ticket.') + '</div>';
                    return;
                }
                var t = res.ticket;
                currentTkt = t;
                replyFiles = [];
                document.getElementById('sopDrawerTitle').textContent = t.ID_TICKET + ' • ' + t.CATEGORIA;
                document.getElementById('sopDrawerSub').textContent   = 'Atendido por: ' + (t.RESPONSABLE || 'Equipo OSpulso');

                var adjList   = res.adjuntos || [];
                var adjBySeg  = {};
                adjList.forEach(function (a) {
                    var k = a.ID_SEGUIMIENTO || '__NONE__';
                    if (!adjBySeg[k]) adjBySeg[k] = [];
                    adjBySeg[k].push(a);
                });

                var cerrado = (t.ESTADO === 'Resuelto' || t.ESTADO === 'Cerrado');

                var replyBox = ''
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-chat-left-dots text-teal"></i><span>' + (cerrado ? 'Reabrir o agregar comentario' : 'Responder al Equipo de Soporte') + '</span></div>'
                    + '  <form id="formSoporteReply" class="d-flex flex-column gap-2" enctype="multipart/form-data">'
                    + '    <input type="hidden" name="action" value="reply">'
                    + '    <input type="hidden" name="id_ticket" value="' + esc(t.ID_TICKET) + '">'
                    + '    <input type="hidden" name="reabrir" value="' + (cerrado ? '1' : '0') + '">'
                    + (cerrado
                        ? '<div class="small text-muted">Este ticket se encuentra en estado <strong>' + esc(t.ESTADO) + '</strong>. Si el tema contin&uacute;a, env&iacute;a un mensaje para reabrirlo autom&aacute;ticamente.</div>'
                        : '')
                    + '    <textarea class="form-control form-control-sm" name="mensaje" id="sop_reply_msg" rows="3" required minlength="3" placeholder="Escribe tu respuesta o informaci&oacute;n adicional..."></textarea>'
                    + '    <div class="crm-adj-box">'
                    + '      <div class="crm-adj-meta mb-1">'
                    + '        <span><i class="bi bi-paperclip text-teal me-1"></i>Adjuntar (m&aacute;x. 3 &times; 5 MB &bull; JPG/PNG/WEBP/PDF)</span>'
                    + '        <span id="sop_reply_adj_count" class="crm-rep-badge crm-rep-badge-neu">0 / 3</span>'
                    + '      </div>'
                    + '      <input type="file" class="form-control form-control-sm" id="sop_reply_adjuntos" accept=".jpg,.jpeg,.png,.webp,.pdf,image/jpeg,image/png,image/webp,application/pdf" multiple>'
                    + '      <div id="sop_reply_adj_preview" class="crm-adj-list d-none"></div>'
                    + '    </div>'
                    + '    <div class="d-flex justify-content-end">'
                    + '      <button type="submit" class="crm-drw-btn crm-drw-btn-primary" id="btnEnviarSoporteReply">'
                    + '        <i class="bi ' + (cerrado ? 'bi-arrow-counterclockwise' : 'bi-send') + '"></i>'
                    + '        <span>' + (cerrado ? 'Reabrir y Responder' : 'Enviar Respuesta') + '</span>'
                    + '      </button>'
                    + '    </div>'
                    + '  </form>'
                    + '</div>';

                var segHtml = (res.seguimientos && res.seguimientos.length)
                    ? '<div class="crm-timeline">' + res.seguimientos.map(function (s) {
                        var isClient = String(s.TIPO || '').toLowerCase().indexOf('cliente') !== -1 || String(s.TIPO || '') === 'Apertura';
                        var toneCls  = isClient ? 'text-primary' : 'text-teal';
                        var segAdjs  = adjBySeg[s.ID_SEG] || [];
                        return '<div class="crm-timeline-item">'
                            + '<div class="d-flex justify-content-between align-items-baseline gap-2 small">'
                            + '  <span class="' + toneCls + '">' + esc(s.TIPO) + '</span>'
                            + '  <span class="text-muted font-monospace">' + esc(s.FECHA_HORA) + '</span>'
                            + '</div>'
                            + '<div class="small text-secondary mt-1">' + esc(s.MENSAJE) + '</div>'
                            + renderAdjuntosGuardados(segAdjs)
                            + '<div class="small text-muted mt-1">' + esc(s.USUARIO) + '</div>'
                            + '</div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">A&uacute;n sin respuestas registradas.</div>';

                var adjResumenCard = adjList.length
                    ? '<div class="crm-drawer-card">'
                        + '<div class="crm-drawer-section-title"><i class="bi bi-paperclip text-teal"></i><span>Archivos Adjuntos (' + adjList.length + ')</span></div>'
                        + renderAdjuntosGuardados(adjList)
                        + '</div>'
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
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Reportado por</span><span class="crm-drawer-kv-val">' + esc(t.REPORTADO_POR_NOMBRE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Atenci&oacute;n asignada</span><span class="crm-drawer-kv-val">' + esc(t.RESPONSABLE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Apertura</span><span class="crm-drawer-kv-val font-monospace">' + esc(t.FECHA_APERTURA) + '</span></div>'
                    + (t.FECHA_CIERRE ? '<div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Cierre</span><span class="crm-drawer-kv-val font-monospace">' + esc(t.FECHA_CIERRE) + '</span></div>' : '')
                    + '  </div>'
                    + '  <div class="mt-2 pt-2 border-top small text-secondary">' + esc(t.DESCRIPCION) + '</div>'
                    + '</div>'
                    + adjResumenCard
                    + replyBox
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-clock-history text-teal"></i><span>Hilo de Atenci&oacute;n</span></div>'
                    +    segHtml
                    + '</div>';
            });
    }

    function initDataTable() {
        dtSoporte = $('#tablaSoporteTickets').DataTable({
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
                    d.action    = 'list';
                    d.estado    = estadoFiltro;
                    d.prioridad = document.getElementById('sopFiltroPrio')?.value || 'ALL';
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        var c = json.counters;
                        document.getElementById('cntSopAll').textContent   = c.all || 0;
                        document.getElementById('cntSopAb').textContent    = c.abiertos || 0;
                        document.getElementById('cntSopProc').textContent  = c.en_curso || 0;
                        document.getElementById('cntSopRes').textContent   = c.resueltos || 0;
                        document.getElementById('cntSopCer').textContent   = c.cerrados || 0;
                        document.getElementById('kpiSopTotal').textContent = c.all || 0;
                        document.getElementById('kpiSopAb').textContent    = c.abiertos || 0;
                        document.getElementById('kpiSopProc').textContent  = c.en_curso || 0;
                        document.getElementById('kpiSopFin').textContent   = (c.resueltos || 0) + (c.cerrados || 0);
                    }
                    var rows = json.data || [];
                    var tfRes = document.getElementById('tfootSoporteResumen');
                    if (tfRes) tfRes.textContent = 'Total en vista: ' + rows.length + ' ticket(s)';
                    return rows;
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
                    data: 'ASUNTO',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Asunto / Categoría'); },
                    render: function (d, t, row) {
                        var clip = (Number(row.ADJUNTO_COUNT || 0) > 0)
                            ? ' <span class="crm-adj-clip-pill" title="Archivos adjuntos"><i class="bi bi-paperclip"></i>' + Number(row.ADJUNTO_COUNT) + '</span>'
                            : '';
                        return '<div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(d) + clip + '</span><span class="crm-rep-secondary">' + esc(row.CATEGORIA) + '</span></div>';
                    }
                },
                {
                    data: 'REPORTADO_POR_NOMBRE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Reportó / Plan'); },
                    render: function (d, t, row) {
                        return '<div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(d) + '</span><span class="crm-rep-secondary">' + esc(row.ID_SUSCRIPCION || 'General') + '</span></div>';
                    }
                },
                {
                    data: 'PRIORIDAD',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Prioridad'); },
                    render: function (d, t, row) {
                        var cls  = String((row.BADGE_PRIO && row.BADGE_PRIO.clase) || '');
                        var tone = cls.indexOf('rojo') !== -1 ? 'err' : (cls.indexOf('naranja') !== -1 || cls.indexOf('amarillo') !== -1 ? 'warn' : (cls.indexOf('azul') !== -1 ? 'info' : 'neu'));
                        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc((row.BADGE_PRIO && row.BADGE_PRIO.texto) || d) + '</span>';
                    }
                },
                {
                    data: 'ESTADO',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estado / Atención'); },
                    render: function (d, t, row) {
                        var cls  = String((row.BADGE && row.BADGE.clase) || '');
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
                            + '<button type="button" class="crm-rep-row-btn is-teal js-sop-drawer" data-id="' + tid + '" title="Ver hilo y responder"><i class="bi bi-chat-dots"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function bindEvents() {
        document.getElementById('btnNuevoSoporteTicket')?.addEventListener('click', openNuevoModal);
        document.getElementById('btnRecargarSoporte')?.addEventListener('click', function () {
            if (dtSoporte) dtSoporte.ajax.reload(null, false);
        });

        document.querySelectorAll('#sopEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#sopEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtSoporte) dtSoporte.ajax.reload();
            });
        });

        document.getElementById('sopFiltroPrio')?.addEventListener('change', function () {
            if (dtSoporte) dtSoporte.ajax.reload();
        });

        var sTimer = null;
        document.getElementById('sopSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtSoporte) dtSoporte.search(q).draw(); }, 250);
        });

        document.getElementById('sop_adjuntos')?.addEventListener('change', function () {
            addFilesToQueue(newFiles, this.files);
            this.value = '';
            renderFileQueue(newFiles, document.getElementById('sop_adj_preview'), document.getElementById('sop_adj_count'), 'js-rm-sop-new-file');
        });

        document.getElementById('sop_adj_preview')?.addEventListener('click', function (ev) {
            var rm = ev.target.closest('.js-rm-sop-new-file');
            if (!rm) return;
            var idx = parseInt(rm.getAttribute('data-idx'), 10);
            if (!isNaN(idx)) newFiles.splice(idx, 1);
            renderFileQueue(newFiles, document.getElementById('sop_adj_preview'), document.getElementById('sop_adj_count'), 'js-rm-sop-new-file');
        });

        document.getElementById('formNuevoSoporteTicket')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var btn = document.getElementById('btnGuardarSoporteTicket');
            if (btn) btn.disabled = true;
            var fd = new FormData(this);
            newFiles.forEach(function (f) { fd.append('adjuntos', f, f.name); });
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (btn) btn.disabled = false;
                    if (d.status === 'success') {
                        newFiles = [];
                        renderFileQueue(newFiles, document.getElementById('sop_adj_preview'), document.getElementById('sop_adj_count'), 'js-rm-sop-new-file');
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalNuevoSoporteTicket')).hide();
                        Swal.fire({
                            icon: 'success',
                            title: 'Ticket ' + (d.id_ticket || '') + ' enviado',
                            text: d.message || 'Notificado al equipo de soporte.',
                            timer: 2000,
                            showConfirmButton: false
                        });
                        if (dtSoporte) dtSoporte.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message || 'No fue posible registrar el ticket.', 'warning');
                    }
                })
                .catch(function () {
                    if (btn) btn.disabled = false;
                    Swal.fire('Error', 'Error de comunicación con el servidor.', 'error');
                });
        });

        document.getElementById('tablaSoporteTickets')?.addEventListener('click', function (ev) {
            var dBtn = ev.target.closest('.js-sop-drawer');
            if (dBtn) {
                openTicketDrawer(dBtn.getAttribute('data-id'));
            }
        });

        document.getElementById('sopDrawerBody')?.addEventListener('change', function (ev) {
            if (ev.target && ev.target.id === 'sop_reply_adjuntos') {
                addFilesToQueue(replyFiles, ev.target.files);
                ev.target.value = '';
                renderFileQueue(replyFiles, document.getElementById('sop_reply_adj_preview'), document.getElementById('sop_reply_adj_count'), 'js-rm-sop-reply-file');
            }
        });

        document.getElementById('sopDrawerBody')?.addEventListener('click', function (ev) {
            var rm = ev.target.closest('.js-rm-sop-reply-file');
            if (!rm) return;
            var idx = parseInt(rm.getAttribute('data-idx'), 10);
            if (!isNaN(idx)) replyFiles.splice(idx, 1);
            renderFileQueue(replyFiles, document.getElementById('sop_reply_adj_preview'), document.getElementById('sop_reply_adj_count'), 'js-rm-sop-reply-file');
        });

        document.getElementById('sopDrawerBody')?.addEventListener('submit', function (ev) {
            var frm = ev.target.closest('#formSoporteReply');
            if (!frm) return;
            ev.preventDefault();
            var btn = frm.querySelector('#btnEnviarSoporteReply');
            if (btn) btn.disabled = true;
            var fd = new FormData(frm);
            replyFiles.forEach(function (f) { fd.append('adjuntos', f, f.name); });
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (btn) btn.disabled = false;
                    if (d.status === 'success') {
                        replyFiles = [];
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtSoporte) dtSoporte.ajax.reload(null, false);
                        if (currentTkt && currentTkt.ID_TICKET) {
                            openTicketDrawer(currentTkt.ID_TICKET);
                        }
                    } else {
                        Swal.fire('Aviso', d.message || 'No se pudo enviar la respuesta.', 'warning');
                    }
                })
                .catch(function () {
                    if (btn) btn.disabled = false;
                    Swal.fire('Error', 'Error de comunicación con el servidor.', 'error');
                });
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        initDataTable();
        cargarMetadata().then(function () {
            if (NUEVO_INIT) openNuevoModal();
        });
    });
})();
