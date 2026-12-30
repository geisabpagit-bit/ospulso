/* ============================================================================
   OSpulso CRM SaaS — Sub-Fase 5A: Comunicaciones & 11 Plantillas Base
   (js/crm_comunicaciones.js) — Server-Side + Compositor WYSIWYG + Drawer Plano
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmComunicacionesApp');
    if (!root) return;

    var API_URL     = root.dataset.apiUrl || '../api/crm_comunicaciones_api.pl';
    var CAN_CREATE  = root.dataset.canCreate === '1';
    var CAN_UPDATE  = root.dataset.canUpdate === '1';
    var CLI_INIT    = root.dataset.clienteInit || '';
    var SUB_INIT    = root.dataset.subInit || '';
    var PLT_INIT    = root.dataset.plantillaInit || '';
    var NUEVO_INIT  = root.dataset.nuevoInit === '1';

    var dtComms       = null;
    var vistaActiva   = 'historial';
    var estadoFiltro  = 'ALL';
    var clienteFiltro = CLI_INIT;
    var rowsCache     = [];
    var plantillasAll = [];
    var meta          = { clientes: [], suscripciones: [], plantillas: [] };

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
        var b = document.getElementById('commClienteBanner');
        var l = document.getElementById('lblCommCliente');
        if (!b) return;
        if (clienteFiltro) {
            l.textContent = clienteFiltro;
            b.classList.remove('d-none');
        } else {
            b.classList.add('d-none');
        }
    }

    function switchVista(v) {
        vistaActiva = v;
        document.querySelectorAll('#commVistaPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.classList.toggle('active', btn.getAttribute('data-vista') === v);
        });
        document.getElementById('panelCommHistorial').classList.toggle('d-none', v !== 'historial');
        document.getElementById('panelCommPlantillas').classList.toggle('d-none', v !== 'plantillas');
        document.getElementById('commEstadoPills').classList.toggle('d-none', v !== 'historial');
        document.getElementById('wrapCommSearch').classList.toggle('d-none', v !== 'historial');
        if (v === 'plantillas') {
            cargarPlantillas();
        } else if (dtComms) {
            dtComms.ajax.reload(null, false);
        }
    }

    function cargarMetadata() {
        return fetch(API_URL + '?action=metadata', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') return;
                meta = res;
                var selCli = document.getElementById('comp_cliente');
                if (selCli) {
                    selCli.innerHTML = (res.clientes || []).length
                        ? res.clientes.map(function (c) {
                            return '<option value="' + esc(c.ID_CLIENTE) + '">' + esc(c.NOMBRE_COMERCIAL) + ' (' + esc(c.ID_CLIENTE) + ')</option>';
                        }).join('')
                        : '<option value="">Sin clientes activos...</option>';
                }
                var selPlt = document.getElementById('comp_plantilla');
                if (selPlt) {
                    selPlt.innerHTML = '<option value="PERSONALIZADO">-- Mensaje personalizado --</option>'
                        + (res.plantillas || []).map(function (p) {
                            return '<option value="' + esc(p.CLAVE) + '">' + esc(p.NOMBRE) + ' (' + esc(p.CLAVE) + ')</option>';
                        }).join('');
                }
            });
    }

    function populateSubsForCliente(idCli, preSub) {
        var selSub = document.getElementById('comp_sub');
        if (!selSub) return;
        var list = (meta.suscripciones || []).filter(function (s) { return s.ID_CLIENTE === idCli; });
        selSub.innerHTML = '<option value="">Sin suscripci&oacute;n espec&iacute;fica</option>'
            + list.map(function (s) {
                return '<option value="' + esc(s.ID_SUSCRIPCION) + '">' + esc(s.ID_SUSCRIPCION) + ' &bull; ' + esc(s.PLAN_NOMBRE) + ' (Vence ' + esc(s.FECHA_FIN) + ')</option>';
            }).join('');
        if (preSub) {
            selSub.value = preSub;
        } else if (list.length) {
            selSub.value = list[0].ID_SUSCRIPCION;
        }

        var cliObj = (meta.clientes || []).find(function (c) { return c.ID_CLIENTE === idCli; });
        if (cliObj) {
            document.getElementById('comp_dest').value = cliObj.CORREO || '';
            document.getElementById('compSateliteAviso').classList.toggle('d-none', !cliObj.ES_SATELITE_PROTEGIDO);
        }
    }

    function aplicarPlantillaEnCompositor(clave) {
        var p = (meta.plantillas || []).find(function (x) { return x.CLAVE === clave; });
        if (p) {
            document.getElementById('comp_asunto').value = p.ASUNTO || '';
            document.getElementById('comp_cuerpo').value = p.CUERPO_HTML || '';
        }
        refrescarPreview();
    }

    function refrescarPreview() {
        var idCli = document.getElementById('comp_cliente')?.value || '';
        var idSub = document.getElementById('comp_sub')?.value || '';
        var clave = document.getElementById('comp_plantilla')?.value || '';
        var asu   = document.getElementById('comp_asunto')?.value || '';
        var cuer  = document.getElementById('comp_cuerpo')?.value || '';
        var box   = document.getElementById('compPreviewBox');
        if (!box || !idCli) return;

        var fd = new FormData();
        fd.append('action', 'preview');
        fd.append('id_cliente', idCli);
        fd.append('id_suscripcion', idSub);
        fd.append('clave_plantilla', clave);
        fd.append('asunto', asu);
        fd.append('cuerpo_html', cuer);

        fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') return;
                box.innerHTML = '<div class="border-bottom pb-2 mb-2"><span class="text-muted">Asunto:</span> <span class="text-navy fw-medium">' + esc(res.asunto) + '</span></div>'
                    + '<div>' + res.cuerpo_html + '</div>';
            });
    }

    function abrirCompositor(preCli, preSub, prePlt) {
        if (!CAN_CREATE) return;
        if (!(meta.clientes || []).length) {
            Swal.fire('Sin clientes', 'Registra primero un cliente en el CRM para enviar comunicaciones.', 'info');
            return;
        }
        var form = document.getElementById('formComposerCrm');
        form.reset();
        var cid = preCli || clienteFiltro || meta.clientes[0].ID_CLIENTE;
        document.getElementById('comp_cliente').value = cid;
        populateSubsForCliente(cid, preSub || '');

        var pltClave = prePlt || ((meta.plantillas && meta.plantillas[0]) ? meta.plantillas[0].CLAVE : 'PERSONALIZADO');
        document.getElementById('comp_plantilla').value = pltClave;
        aplicarPlantillaEnCompositor(pltClave);

        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalComposerCrm')).show();
    }

    function compactBadgeComm(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', texto: fallback || 'N/A' };
        var cls = String(obj.clase || '');
        var tone = 'neu';
        if (cls.indexOf('verde') !== -1) tone = 'ok';
        else if (cls.indexOf('azul') !== -1) tone = 'info';
        else if (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1) tone = 'warn';
        else if (cls.indexOf('rojo') !== -1) tone = 'err';
        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc(obj.texto) + '</span>';
    }

    function stackComm(primary, secondary) {
        var sub = secondary ? ('<span class="crm-rep-secondary">' + secondary + '</span>') : '';
        return '<div class="crm-rep-stack"><span class="crm-rep-primary">' + primary + '</span>' + sub + '</div>';
    }

    function initDataTable() {
        dtComms = $('#tablaCrmComms').DataTable({
            processing: true,
            serverSide: true,
            autoWidth: false,
            responsive: false,
            dom: 'rt<"d-flex flex-wrap justify-content-between align-items-center gap-2 mt-2 px-1"ip>',
            pageLength: 10,
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action     = 'list_log';
                    d.estado     = estadoFiltro;
                    d.id_cliente = clienteFiltro;
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntCommAll').textContent   = json.counters.all || 0;
                        document.getElementById('cntCommEnv').textContent   = json.counters.enviados || 0;
                        document.getElementById('cntCommFb').textContent    = json.counters.fallback || 0;
                        document.getElementById('cntCommErr').textContent   = json.counters.errores || 0;
                        document.getElementById('kpiCommTotal').textContent = json.counters.all || 0;
                        document.getElementById('kpiCommEnv').textContent   = json.counters.enviados || 0;
                        document.getElementById('kpiCommFb').textContent    = json.counters.fallback || 0;
                        document.getElementById('kpiCommErr').textContent   = json.counters.errores || 0;
                    }
                    rowsCache = json.data || [];
                    var tfRes = document.getElementById('tfootCommResumen');
                    if (tfRes) tfRes.textContent = 'Total en vista: ' + rowsCache.length + ' env\u00edo(s)';
                    return rowsCache;
                }
            },
            columns: [
                {
                    data: 'ID_LOG',
                    orderable: false,
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Folio / Fecha'); },
                    render: function (d, t, row) {
                        return stackComm(esc(d), esc(row.FECHA_HORA));
                    }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Cliente / Destinatario'); },
                    render: function (d, t, row) {
                        var lnk = '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '#tab-comunicaciones" class="crm-rep-primary text-decoration-none">' + esc(d) + '</a>';
                        return stackComm(lnk, esc(row.DESTINATARIO));
                    }
                },
                {
                    data: 'ASUNTO',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Asunto / Plantilla'); },
                    render: function (d, t, row) {
                        return stackComm(esc(d), esc(row.CLAVE_PLANTILLA) + (row.ID_SUSCRIPCION ? ' &bull; ' + esc(row.ID_SUSCRIPCION) : ''));
                    }
                },
                {
                    data: 'CANAL',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Canal'); },
                    render: function (d) {
                        var ic = d === 'WhatsApp' ? 'bi-whatsapp text-success' : 'bi-envelope text-primary';
                        return '<span><i class="bi ' + ic + ' me-1"></i>' + esc(d || 'Correo') + '</span>';
                    }
                },
                {
                    data: 'ESTADO_ENVIO',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estado'); },
                    render: function (d, t, row) { return compactBadgeComm(row.BADGE, d); }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, t, row) {
                        var lid = esc(row.ID_LOG);
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-open-comm-drawer" data-id="' + lid + '" title="Ver detalle"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<button type="button" class="crm-rep-row-btn js-comm-menu" data-id="' + lid + '" title="Acciones"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function cargarPlantillas() {
        var tbody = document.getElementById('tbodyPlantillasCrm');
        if (!tbody) return;
        fetch(API_URL + '?action=list_templates', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                plantillasAll = res.data || [];
                if (!plantillasAll.length) {
                    tbody.innerHTML = '<tr><td colspan="5" class="text-center py-4 crm-rep-secondary">Sin plantillas registradas.</td></tr>';
                    return;
                }
                tbody.innerHTML = plantillasAll.map(function (p) {
                    return '<tr>'
                        + '<td data-label="Clave / Nombre">' + stackComm(esc(p.NOMBRE), esc(p.ID_PLANTILLA) + ' &bull; ' + esc(p.CLAVE)) + '</td>'
                        + '<td data-label="Disparador">' + esc(p.DISPARADOR) + '</td>'
                        + '<td data-label="Asunto Base"><span class="crm-rep-secondary">' + esc(p.ASUNTO) + '</span></td>'
                        + '<td data-label="Estado" class="text-center crm-rep-nowrap">' + compactBadgeComm(p.BADGE, p.ACTIVA === '1' ? 'Activa' : 'Inactiva') + '</td>'
                        + '<td data-label="Acciones" class="text-end crm-rep-nowrap"><div class="crm-rep-row-actions">'
                        + (CAN_CREATE ? '<button type="button" class="crm-rep-row-btn is-teal js-use-plt" data-clave="' + esc(p.CLAVE) + '" title="Usar en compositor"><i class="bi bi-send"></i></button>' : '')
                        + (CAN_UPDATE ? '<button type="button" class="crm-rep-row-btn js-edit-plt" data-id="' + esc(p.ID_PLANTILLA) + '" title="Editar plantilla"><i class="bi bi-pencil"></i></button>' : '')
                        + '</div></td>'
                        + '</tr>';
                }).join('');
            });
    }

    function openCommContextMenu(btn, row) {
        if (!window.CrmContextMenu || !row) return;
        var items = [
            { label: 'Ver detalle en Drawer', icon: 'bi-layout-sidebar-inset-reverse text-teal', onClick: function () { openCommDrawer(row.ID_LOG); } },
            { label: 'Abrir Expediente 360°', icon: 'bi-person-vcard text-primary', href: 'crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '#tab-comunicaciones' }
        ];
        if (CAN_CREATE) {
            items.push({ divider: true });
            items.push({ label: 'Reintentar envío', icon: 'bi-arrow-repeat text-primary', onClick: function () { retryLog(row.ID_LOG); } });
            items.push({ label: 'Nuevo correo a este cliente', icon: 'bi-send text-teal', onClick: function () { abrirCompositor(row.ID_CLIENTE, row.ID_SUSCRIPCION, row.CLAVE_PLANTILLA); } });
        }
        window.CrmContextMenu.open(btn, items);
    }

    function retryLog(idLog) {
        var fd = new FormData();
        fd.append('action', 'retry');
        fd.append('id_log', idLog);
        fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (d) {
                mostrarResultadoEnvio(d);
                if (dtComms) dtComms.ajax.reload(null, false);
            });
    }

    function mostrarResultadoEnvio(d) {
        var extraBtns = '';
        if (d.mailto_url) {
            extraBtns += '<a href="' + esc(d.mailto_url) + '" class="btn btn-sm btn-primary rounded-pill px-3 me-2"><i class="bi bi-envelope-open me-1"></i>Abrir Cliente Correo</a>';
        }
        if (d.whatsapp_url) {
            extraBtns += '<a href="' + esc(d.whatsapp_url) + '" target="_blank" rel="noopener" class="btn btn-sm btn-success rounded-pill px-3"><i class="bi bi-whatsapp me-1"></i>Abrir WhatsApp</a>';
        }
        Swal.fire({
            icon: d.status === 'success' ? 'success' : 'error',
            title: d.estado_envio || (d.status === 'success' ? 'Registrado' : 'Error'),
            html: '<div class="small mb-2">' + esc(d.message || '') + '</div>' + (extraBtns ? '<div class="mt-2">' + extraBtns + '</div>' : ''),
            confirmButtonColor: '#0A2A66'
        });
    }

    function openCommDrawer(idLog) {
        var drawerEl = document.getElementById('crmCommDrawer');
        var bodyEl   = document.getElementById('crmDrawerCommBody');
        document.getElementById('crmDrawerCommTitle').textContent = 'Cargando ' + idLog + '...';
        document.getElementById('crmDrawerCommSub').textContent   = 'Consultando registro de envío';
        bodyEl.innerHTML = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get_log&id_log=' + encodeURIComponent(idLog), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message) + '</div>';
                    return;
                }
                var l = res.log;
                document.getElementById('crmDrawerCommTitle').textContent = l.ID_LOG + ' • ' + l.CLAVE_PLANTILLA;
                document.getElementById('crmDrawerCommSub').textContent   = l.CLIENTE_NOMBRE + ' (' + l.DESTINATARIO + ')';

                var btns = '<a href="crm_expediente.pl?id=' + encodeURIComponent(l.ID_CLIENTE) + '#tab-comunicaciones" class="crm-drw-btn crm-drw-btn-primary crm-drw-btn-full"><i class="bi bi-person-vcard"></i><span>Abrir Expediente 360&deg;</span></a>';
                if (CAN_CREATE) {
                    btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-retry" data-id="' + esc(l.ID_LOG) + '"><i class="bi bi-arrow-repeat"></i><span>Reintentar Env&iacute;o</span></button>';
                    btns += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drw-compose" data-cli="' + esc(l.ID_CLIENTE) + '" data-sub="' + esc(l.ID_SUSCRIPCION || '') + '" data-plt="' + esc(l.CLAVE_PLANTILLA || '') + '"><i class="bi bi-send"></i><span>Nuevo Correo</span></button>';
                }

                var audHtml = (res.auditoria && res.auditoria.length)
                    ? '<div class="crm-timeline">' + res.auditoria.map(function (a) {
                        return '<div class="crm-timeline-item">'
                            + '<div class="d-flex justify-content-between align-items-baseline gap-2 small"><span class="text-navy fw-medium">' + esc(a.ACCION) + '</span><span class="text-muted font-monospace">' + esc(a.FECHA_HORA) + '</span></div>'
                            + '<div class="small text-secondary mt-1">' + esc(a.MOTIVO) + '</div>'
                            + '<div class="small text-muted mt-1">' + esc(a.USUARIO) + '</div></div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">Sin movimientos adicionales.</div>';

                bodyEl.innerHTML = ''
                    + '<div class="crm-drawer-card">'
                    + '  <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">'
                    +      badgeHtml(l.BADGE, l.ESTADO_ENVIO)
                    + '    <span class="small text-muted font-monospace">' + esc(l.FECHA_HORA) + '</span>'
                    + '  </div>'
                    + '  <div class="crm-drawer-kv-list">'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Cliente</span><span class="crm-drawer-kv-val">' + esc(l.CLIENTE_NOMBRE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Destinatario</span><span class="crm-drawer-kv-val">' + esc(l.DESTINATARIO) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Asunto</span><span class="crm-drawer-kv-val">' + esc(l.ASUNTO) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Canal / Ref.</span><span class="crm-drawer-kv-val">' + esc(l.CANAL) + (l.PROVEEDOR_ID ? ' &bull; ' + esc(l.PROVEEDOR_ID) : '') + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Enviado por</span><span class="crm-drawer-kv-val">' + esc(l.USUARIO_PROCESO) + '</span></div>'
                    + (l.ERROR_DETALLE ? '<div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Detalle / Nota</span><span class="crm-drawer-kv-val text-danger">' + esc(l.ERROR_DETALLE) + '</span></div>' : '')
                    + '  </div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-sliders text-teal"></i><span>Acciones</span></div>'
                    + '  <div class="crm-drawer-actions-grid">' + btns + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-clock-history text-teal"></i><span>Historial Auditable</span></div>'
                    +    audHtml
                    + '</div>';
            });
    }

    function bindEvents() {
        syncClienteBanner();

        document.getElementById('btnAbrirCompositor')?.addEventListener('click', function () { abrirCompositor('', '', ''); });
        document.getElementById('btnRecargarComms')?.addEventListener('click', function () {
            if (vistaActiva === 'plantillas') cargarPlantillas();
            else if (dtComms) dtComms.ajax.reload(null, false);
        });
        document.getElementById('btnLimpiarCommCliente')?.addEventListener('click', function () {
            clienteFiltro = '';
            syncClienteBanner();
            if (dtComms) dtComms.ajax.reload();
        });

        document.querySelectorAll('#commVistaPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () { switchVista(btn.getAttribute('data-vista')); });
        });
        document.querySelectorAll('#commEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#commEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtComms) dtComms.ajax.reload();
            });
        });

        var sTimer = null;
        document.getElementById('commSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtComms) dtComms.search(q).draw(); }, 250);
        });

        document.getElementById('comp_cliente')?.addEventListener('change', function () {
            populateSubsForCliente(this.value, '');
            refrescarPreview();
        });
        document.getElementById('comp_sub')?.addEventListener('change', refrescarPreview);
        document.getElementById('comp_plantilla')?.addEventListener('change', function () {
            aplicarPlantillaEnCompositor(this.value);
        });
        document.getElementById('btnRefrescarPreview')?.addEventListener('click', refrescarPreview);

        document.getElementById('formComposerCrm')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var btn = document.getElementById('btnEnviarComm');
            var prev = btn.innerHTML;
            btn.disabled = true;
            btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Enviando...';
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    btn.disabled = false;
                    btn.innerHTML = prev;
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalComposerCrm')).hide();
                        if (dtComms) dtComms.ajax.reload(null, false);
                    }
                    mostrarResultadoEnvio(d);
                })
                .catch(function () {
                    btn.disabled = false;
                    btn.innerHTML = prev;
                    Swal.fire('Error', 'Falla de red al despachar la comunicación.', 'error');
                });
        });

        document.getElementById('formEditPlantilla')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalEditPlantilla')).hide();
                        Swal.fire({ icon: 'success', title: d.message, timer: 1300, showConfirmButton: false });
                        cargarPlantillas();
                        cargarMetadata();
                    } else {
                        Swal.fire('Error', d.message, 'error');
                    }
                });
        });

        document.getElementById('tbodyPlantillasCrm')?.addEventListener('click', function (ev) {
            var uBtn = ev.target.closest('.js-use-plt');
            if (uBtn) {
                abrirCompositor('', '', uBtn.getAttribute('data-clave'));
                return;
            }
            var eBtn = ev.target.closest('.js-edit-plt');
            if (eBtn) {
                var p = plantillasAll.find(function (x) { return x.ID_PLANTILLA === eBtn.getAttribute('data-id'); });
                if (!p) return;
                document.getElementById('plt_id').value             = p.ID_PLANTILLA;
                document.getElementById('plt_clave_lbl').textContent = p.CLAVE;
                document.getElementById('plt_nombre').value         = p.NOMBRE || '';
                document.getElementById('plt_disp').value           = p.DISPARADOR || '';
                document.getElementById('plt_activa').value         = p.ACTIVA === '0' ? '0' : '1';
                document.getElementById('plt_asunto').value         = p.ASUNTO || '';
                document.getElementById('plt_cuerpo').value         = p.CUERPO_HTML || '';
                bootstrap.Modal.getOrCreateInstance(document.getElementById('modalEditPlantilla')).show();
            }
        });

        document.getElementById('tablaCrmComms')?.addEventListener('click', function (ev) {
            var dBtn = ev.target.closest('.js-open-comm-drawer');
            if (dBtn) {
                openCommDrawer(dBtn.getAttribute('data-id'));
                return;
            }
            var mBtn = ev.target.closest('.js-comm-menu');
            if (mBtn) {
                ev.stopPropagation();
                var row = rowsCache.find(function (x) { return x.ID_LOG === mBtn.getAttribute('data-id'); });
                if (row) openCommContextMenu(mBtn, row);
            }
        });

        document.getElementById('crmDrawerCommBody')?.addEventListener('click', function (ev) {
            var rBtn = ev.target.closest('.js-drw-retry');
            if (rBtn) {
                bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmCommDrawer')).hide();
                retryLog(rBtn.getAttribute('data-id'));
                return;
            }
            var cBtn = ev.target.closest('.js-drw-compose');
            if (cBtn) {
                bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmCommDrawer')).hide();
                abrirCompositor(cBtn.getAttribute('data-cli'), cBtn.getAttribute('data-sub'), cBtn.getAttribute('data-plt'));
            }
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        initDataTable();
        cargarMetadata().then(function () {
            if (NUEVO_INIT || (CLI_INIT && PLT_INIT)) {
                abrirCompositor(CLI_INIT, SUB_INIT, PLT_INIT);
            }
        });
    });
})();
