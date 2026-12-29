/* ============================================================================
   OSpulso CRM SaaS — Fase 1: Expediente 360° del Cliente (js/crm_expediente.js)
   7 Pestañas + Contactos Múltiples + Timeline de Auditoría + Deep-Linking #hash
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmExpedienteApp');
    if (!root) return;

    var API_URL    = root.dataset.apiUrl || '../api/crm_clientes_api.pl';
    var ID_CLIENTE = root.dataset.idCliente || '';
    var CAN_UPDATE = root.dataset.canUpdate === '1';
    var CAN_DELETE = root.dataset.canDelete === '1';
    var IS_GLOBAL  = root.dataset.isGlobal === '1';

    var contactosCache = [];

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

    function activateHashTab() {
        var hash = window.location.hash;
        if (!hash) return;
        var btn = document.querySelector('#expTabsNav button[data-bs-target="' + hash + '"]');
        if (btn && window.bootstrap && window.bootstrap.Tab) {
            window.bootstrap.Tab.getOrCreateInstance(btn).show();
        }
    }

    function renderPerfilSaas(p, c) {
        var el = document.getElementById('expPerfilSaasCard');
        if (!el) return;
        p = p || {};
        var caps = Array.isArray(p.capacidades) && p.capacidades.length
            ? p.capacidades.map(function (cap) { return '<span class="badge bg-info-subtle text-navy rounded-pill">' + esc(cap) + '</span>'; }).join(' ')
            : '<span class="text-muted">Sin capacidades configuradas</span>';
        var insts = Array.isArray(p.instituciones) && p.instituciones.length
            ? p.instituciones.join(', ')
            : (p.reporta_institucion === 'Sí' ? 'Pendiente seleccionar' : 'No aplica');
        var ubiParts = [p.dir_org, p.colonia_org, p.municipio_org, p.entidad_org].filter(Boolean);
        var ubiStr = ubiParts.length ? ubiParts.join(', ') : 'Domicilio sin capturar';
        var claveBadge = p.tiene_clave_admin
            ? '<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-shield-lock-fill"></i>Hash SHA-256 configurado</span>'
            : (c.ID_ORG_SAAS
                ? '<span class="crm-sem-badge crm-sem-azul"><i class="bi bi-hdd-network"></i>Tenant #' + esc(c.ID_ORG_SAAS) + '</span>'
                : '<span class="crm-sem-badge crm-sem-amarillo"><i class="bi bi-key"></i>Pendiente para activar</span>');

        el.innerHTML = ''
            + '<div class="border rounded-3 p-2 bg-light d-flex flex-column gap-1">'
            + '  <div class="d-flex justify-content-between align-items-center flex-wrap gap-1 mb-1">'
            + '    <strong class="text-navy">' + esc(p.naturaleza_juridica || 'Privado') + ' &bull; ' + esc(p.tipo_organizacion || c.TIPO_CLIENTE || 'Clínica') + '</strong>'
            +      claveBadge
            + '  </div>'
            + '  <div><strong>CLUES:</strong> <span class="font-monospace">' + esc(p.clues_org || 'Sin asignar') + '</span> &bull; <strong>C.P.:</strong> ' + esc(p.cp_org || '—') + '</div>'
            + '  <div><strong>Ubicaci&oacute;n:</strong> ' + esc(ubiStr) + '</div>'
            + '  <div><strong>Instituciones:</strong> ' + esc(insts) + ' &bull; <strong>Portal Paciente:</strong> ' + (String(p.portal_paciente) === '1' ? 'S&iacute;' : 'No') + ' &bull; <strong>Hospitalizaci&oacute;n:</strong> ' + (String(p.maneja_hospitalizacion) === '1' ? 'S&iacute;' : 'No') + '</div>'
            + (p.tipo_organizacion === 'Consultorio Individual' ? '<div><strong>C&eacute;dula Admin:</strong> ' + esc(p.cedula_admin || 'Sin capturar') + '</div>' : '')
            + '  <div class="mt-1"><strong class="d-block mb-1">Capacidades SaaS:</strong><div class="d-flex flex-wrap gap-1">' + caps + '</div></div>'
            + '</div>';
    }

    function renderContactos(list) {
        contactosCache = Array.isArray(list) ? list : [];
        var wrap = document.getElementById('expContactosList');
        if (!wrap) return;
        if (!contactosCache.length) {
            wrap.innerHTML = '<div class="small text-muted py-2">Sin contactos adicionales registrados.</div>';
            return;
        }
        wrap.innerHTML = contactosCache.map(function (ct) {
            var badge = String(ct.ES_PRINCIPAL) === '1'
                ? '<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-star-fill"></i>Principal</span>'
                : '<span class="crm-sem-badge crm-sem-gris"><i class="bi bi-person"></i>Secundario</span>';
            var actions = '';
            if (CAN_UPDATE) {
                actions += '<button type="button" class="crm-act-btn crm-act-edit js-edit-ctc" data-id="' + esc(ct.ID_CONTACTO) + '" title="Editar"><i class="bi bi-pencil-fill"></i></button>';
            }
            if (CAN_DELETE) {
                actions += '<button type="button" class="crm-act-btn crm-act-del js-del-ctc" data-id="' + esc(ct.ID_CONTACTO) + '" title="Quitar"><i class="bi bi-trash3-fill"></i></button>';
            }
            return '<div class="border rounded-3 p-2 bg-light d-flex justify-content-between align-items-start gap-2">'
                + '<div>'
                + '  <div class="d-flex align-items-center gap-2 flex-wrap"><strong class="small text-navy">' + esc(ct.NOMBRE) + '</strong>' + badge + '</div>'
                + '  <div class="small text-muted">' + esc(ct.CARGO || 'Contacto') + '</div>'
                + '  <div class="small text-dark">' + esc(ct.CORREO || '—') + (ct.TELEFONO ? ' &bull; ' + esc(ct.TELEFONO) : '') + '</div>'
                + '</div>'
                + '<div class="crm-actions-wrap">' + actions + '</div>'
                + '</div>';
        }).join('');
    }

    function renderSuscripciones(list) {
        var tbody = document.getElementById('expSubsBody');
        document.getElementById('cntTabSubs').textContent = (list || []).length;
        if (!tbody) return;
        if (!list || !list.length) {
            tbody.innerHTML = '<tr><td colspan="6" class="text-center py-4 text-muted">Este cliente a&uacute;n no tiene suscripciones registradas en <code>dat/crm/crm_suscripciones.dat</code>.</td></tr>';
            return;
        }
        tbody.innerHTML = list.map(function (s) {
            var urlSub = 'crm_suscripciones.pl?cliente=' + encodeURIComponent(ID_CLIENTE) + '&ver=' + encodeURIComponent(s.ID_SUSCRIPCION);
            return '<tr>'
                + '<td data-label="SUSCRIPCIÓN / PLAN"><div class="crm-cell-stack"><span class="crm-cell-main">' + esc(s.PLAN_NOMBRE) + '</span><span class="crm-cell-sub font-monospace">' + esc(s.ID_SUSCRIPCION) + ' &bull; ' + esc(s.PRODUCTO_NOMBRE) + ' (' + esc(s.PERIODICIDAD) + ')</span></div></td>'
                + '<td data-label="VIGENCIA"><div class="crm-cell-stack"><span class="crm-cell-main font-monospace">' + esc(s.FECHA_FIN) + '</span><span class="crm-cell-sub">Inicio: ' + esc(s.FECHA_INICIO) + '</span></div></td>'
                + '<td data-label="IMPORTE"><strong>' + money(s.PRECIO_CONTRATADO) + '</strong></td>'
                + '<td data-label="ESTADO ADMIN">' + badgeHtml(s.BADGE, s.ESTADO_EFECTIVO) + '</td>'
                + '<td data-label="ACCESO SAAS">' + badgeHtml(s.BADGE_ACCESO, s.ESTADO_ACCESO || 'Habilitado') + '</td>'
                + '<td data-label="ACCIONES" class="text-end"><a href="' + urlSub + '" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-bold"><i class="bi bi-sliders me-1"></i>Gestionar</a></td>'
                + '</tr>';
        }).join('');
    }

    function renderCobranza(cargos, pagos) {
        var wrap = document.getElementById('expCobranzaWrap');
        if (!wrap) return;
        if ((!cargos || !cargos.length) && (!pagos || !pagos.length)) {
            wrap.innerHTML = '<div class="alert alert-light border rounded-3 mb-0">Sin cargos ni pagos registrados a&uacute;n en <code>dat/crm/crm_cargos.dat</code> y <code>dat/crm/crm_pagos.dat</code>.</div>';
            return;
        }
        var html = '<div class="crm-saas-table-wrap"><table class="table table-diamond crm-saas-table table-sm w-100 m-0 border-0">'
            + '<thead><tr><th>FOLIO</th><th>CONCEPTO</th><th>L&Iacute;MITE</th><th>IMPORTE</th><th>PAGADO</th><th>SALDO</th><th>ESTADO</th></tr></thead><tbody>';
        (cargos || []).forEach(function (c) {
            html += '<tr>'
                + '<td data-label="FOLIO"><strong>' + esc(c.ID_CARGO) + '</strong></td>'
                + '<td data-label="CONCEPTO">' + esc(c.CONCEPTO) + '</td>'
                + '<td data-label="LÍMITE">' + esc(c.FECHA_LIMITE) + '</td>'
                + '<td data-label="IMPORTE">' + money(c.IMPORTE) + '</td>'
                + '<td data-label="PAGADO">' + money(c.PAGADO) + '</td>'
                + '<td data-label="SALDO"><strong>' + money(c.SALDO) + '</strong></td>'
                + '<td data-label="ESTADO">' + esc(c.ESTADO) + '</td>'
                + '</tr>';
        });
        html += '</tbody></table></div>';
        wrap.innerHTML = html;
    }

    function renderSimpleList(wrapId, items, emptyMsg, mapper) {
        var el = document.getElementById(wrapId);
        if (!el) return;
        if (!items || !items.length) {
            el.innerHTML = '<div class="alert alert-light border rounded-3 mb-0">' + emptyMsg + '</div>';
            return;
        }
        el.innerHTML = items.map(mapper).join('');
    }

    function renderAuditoria(items) {
        var wrap = document.getElementById('expActividadWrap');
        if (!wrap) return;
        if (!items || !items.length) {
            wrap.innerHTML = '<div class="small text-muted">Sin eventos auditados a&uacute;n.</div>';
            return;
        }
        wrap.innerHTML = items.map(function (a) {
            return '<div class="crm-timeline-item">'
                + '<div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-1">'
                + '  <span class="fw-bold small text-navy"><i class="bi bi-activity text-teal me-1"></i>' + esc(a.ENTIDAD) + ' &bull; ' + esc(a.ACCION) + '</span>'
                + '  <span class="small text-muted font-monospace">' + esc(a.FECHA_HORA) + '</span>'
                + '</div>'
                + '<div class="small text-secondary">' + esc(a.MOTIVO || 'Movimiento registrado') + '</div>'
                + '<div class="small text-muted mt-1">Por: <strong>' + esc(a.USUARIO) + '</strong> (' + esc(a.ROL) + ') &bull; Ref: <code>' + esc(a.ID_AUDIT) + '</code></div>'
                + '</div>';
        }).join('');
    }

    function cargarExpediente() {
        var errEl = document.getElementById('expErrorAlert');
        if (errEl) errEl.classList.add('d-none');

        fetch(API_URL + '?action=get&id_cliente=' + encodeURIComponent(ID_CLIENTE), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    if (errEl) {
                        errEl.textContent = res.message || 'No se pudo cargar el expediente.';
                        errEl.classList.remove('d-none');
                    }
                    return;
                }
                var c = res.cliente;
                document.getElementById('hdrExpNombre').textContent    = c.NOMBRE_COMERCIAL || ID_CLIENTE;
                document.getElementById('hdrExpId').textContent        = c.ID_CLIENTE;
                document.getElementById('hdrExpBadgeEstado').innerHTML = badgeHtml(c.BADGE, c.ESTADO_COMERCIAL);
                document.getElementById('hdrExpEjecutivo').textContent = c.EJECUTIVO_NOMBRE || '—';
                document.getElementById('hdrExpFechaReg').textContent  = c.FECHA_REGISTRO || '—';
                document.getElementById('hdrExpSubsAct').textContent   = c.SUSCRIPCIONES_ACTIVAS || 0;
                document.getElementById('hdrExpSaldo').textContent     = money(c.SALDO_PENDIENTE);

                var tBadge = document.getElementById('hdrExpTenantBadge');
                if (tBadge) {
                    tBadge.innerHTML = c.ID_ORG_SAAS
                        ? '<i class="bi bi-hdd-network text-teal me-1"></i>Tenant SaaS: <strong class="font-monospace">#' + esc(c.ID_ORG_SAAS) + '</strong>'
                        : '<i class="bi bi-person-lines-fill text-muted me-1"></i>Lead / Sin Tenant vinculado';
                }

                // Poblar formulario general
                document.getElementById('exp_nombre').value   = c.NOMBRE_COMERCIAL || '';
                document.getElementById('exp_razon').value    = c.RAZON_SOCIAL || '';
                document.getElementById('exp_tipo').value     = c.TIPO_CLIENTE || 'Clínica';
                document.getElementById('exp_rfc').value      = c.RFC || '';
                document.getElementById('exp_estado').value   = c.ESTADO_COMERCIAL || 'Prospecto';
                document.getElementById('exp_contacto').value = c.CONTACTO_PRINCIPAL || '';
                document.getElementById('exp_correo').value   = c.CORREO || '';
                document.getElementById('exp_telefono').value = c.TELEFONO || '';
                document.getElementById('exp_origen').value   = c.ORIGEN || '';
                document.getElementById('exp_org_saas').value = c.ID_ORG_SAAS || '';
                document.getElementById('exp_notas').value    = c.NOTAS || '';

                if (IS_GLOBAL && Array.isArray(res.ejecutivos)) {
                    var selEj = document.getElementById('exp_ejecutivo');
                    if (selEj) {
                        selEj.innerHTML = res.ejecutivos.map(function (e) {
                            return '<option value="' + esc(e.id) + '">' + esc(e.nombre) + '</option>';
                        }).join('');
                        selEj.value = c.ID_EJECUTIVO || '';
                    }
                }

                if (!CAN_UPDATE) {
                    document.querySelectorAll('#formExpGeneral input, #formExpGeneral select, #formExpGeneral textarea').forEach(function (el) {
                        el.disabled = true;
                    });
                }

                // Bloque informativo del Tenant SaaS (solo lectura)
                var tBox = document.getElementById('expTenantReadonlyBox');
                if (tBox) {
                    if (res.tenant_saas) {
                        var t = res.tenant_saas;
                        tBox.classList.remove('d-none');
                        tBox.innerHTML = '<div class="border rounded-3 p-2 bg-white small">'
                            + '<div class="fw-bold text-navy mb-1"><i class="bi bi-shield-check text-teal me-1"></i>Tenant Vinculado (Solo Lectura negocios.dat)</div>'
                            + '<div><strong>Organizaci&oacute;n:</strong> ' + esc(t.nombre) + ' (#' + esc(t.id_org) + ')</div>'
                            + '<div><strong>Vigencia Legacy:</strong> ' + esc(t.fecha_inicio) + ' a ' + esc(t.fecha_fin) + '</div>'
                            + '</div>';
                    } else {
                        tBox.classList.add('d-none');
                    }
                }

                renderPerfilSaas(res.perfil, c);
                renderContactos(res.contactos);
                renderSuscripciones(res.suscripciones);
                renderCobranza(res.cargos, res.pagos);

                renderSimpleList('expFacturacionWrap', res.comprobantes, 'Sin comprobantes o facturas registradas a&uacute;n en <code>dat/crm/crm_comprobantes.dat</code>.', function (f) {
                    var btnPdf = f.ID_PAGO
                        ? ' <a href="../api/imprimir_comprobante_crm_api.pl?id_pago=' + encodeURIComponent(f.ID_PAGO) + '" target="_blank" rel="noopener" class="btn btn-sm btn-outline-primary rounded-pill px-2 ms-2"><i class="bi bi-file-earmark-pdf-fill me-1"></i>PDF</a>'
                        : '';
                    return '<div class="border rounded-3 p-2 mb-2 bg-light d-flex justify-content-between align-items-center flex-wrap gap-2">'
                        + '<span><strong>' + esc(f.FOLIO) + '</strong> (' + esc(f.TIPO_DOC) + ') &bull; UUID: ' + esc(f.UUID_FISCAL || 'Documental') + '</span>'
                        + '<span><strong>' + money(f.IMPORTE) + '</strong>' + btnPdf + '</span></div>';
                });

                renderSimpleList('expComunicacionesWrap', res.comunicaciones, 'Sin correos registrados a&uacute;n en <code>dat/crm/crm_comunicaciones_log.dat</code>.', function (m) {
                    return '<div class="border rounded-3 p-2 mb-2 bg-light">'
                        + '<div class="fw-bold text-navy">' + esc(m.ASUNTO) + '</div>'
                        + '<div class="text-muted">Para: ' + esc(m.DESTINATARIO) + ' &bull; ' + esc(m.FECHA_HORA) + ' &bull; Estado: ' + esc(m.ESTADO_ENVIO) + '</div></div>';
                });

                document.getElementById('cntTabTkts').textContent = (res.tickets || []).length;
                renderSimpleList('expTicketsWrap', res.tickets, 'Sin tickets de atenci&oacute;n registrados a&uacute;n en <code>dat/crm/crm_tickets.dat</code>.', function (tk) {
                    return '<div class="border rounded-3 p-2 mb-2 bg-light d-flex justify-content-between">'
                        + '<span><strong>' + esc(tk.ID_TICKET) + '</strong> &bull; ' + esc(tk.ASUNTO) + ' (' + esc(tk.CATEGORIA) + ')</span>'
                        + '<span class="crm-sem-badge crm-sem-azul">' + esc(tk.ESTADO) + '</span></div>';
                });

                renderAuditoria(res.auditoria);
                activateHashTab();
            });
    }

    function openContactoModal(ct) {
        var form = document.getElementById('formCrmContacto');
        form.reset();
        document.getElementById('ctc_id').value = ct ? ct.ID_CONTACTO : '';
        document.getElementById('modalCtcTitulo').textContent = ct ? 'Editar Contacto' : 'Nuevo Contacto';
        if (ct) {
            document.getElementById('ctc_nombre').value    = ct.NOMBRE || '';
            document.getElementById('ctc_cargo').value     = ct.CARGO || '';
            document.getElementById('ctc_correo').value    = ct.CORREO || '';
            document.getElementById('ctc_telefono').value  = ct.TELEFONO || '';
            document.getElementById('ctc_principal').checked = String(ct.ES_PRINCIPAL) === '1';
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmContacto')).show();
    }

    function bindEvents() {
        document.getElementById('btnRecargarExpediente')?.addEventListener('click', cargarExpediente);
        document.getElementById('btnNuevoContactoExp')?.addEventListener('click', function () { openContactoModal(null); });

        document.getElementById('formExpGeneral')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1300, showConfirmButton: false });
                        cargarExpediente();
                    } else if (d.code === 'CLAVE_REQUERIDA_ACTIVO') {
                        Swal.fire({
                            icon: 'warning',
                            title: 'Contraseña inicial requerida',
                            text: d.message,
                            showCancelButton: true,
                            confirmButtonColor: '#0A2A66',
                            confirmButtonText: 'Abrir Configurador SaaS',
                            cancelButtonText: 'Cancelar'
                        }).then(function (r) {
                            if (r.isConfirmed) {
                                window.location.href = 'crm_clientes.pl?editar=' + encodeURIComponent(ID_CLIENTE);
                            }
                        });
                    } else {
                        Swal.fire('Error', d.message, 'error');
                    }
                });
        });

        document.getElementById('formCrmContacto')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCrmContacto')).hide();
                        cargarExpediente();
                    } else {
                        Swal.fire('Error', d.message, 'error');
                    }
                });
        });

        document.getElementById('expContactosList')?.addEventListener('click', function (ev) {
            var ed = ev.target.closest('.js-edit-ctc');
            if (ed) {
                var ct = contactosCache.find(function (x) { return x.ID_CONTACTO === ed.getAttribute('data-id'); });
                if (ct) openContactoModal(ct);
                return;
            }
            var del = ev.target.closest('.js-del-ctc');
            if (del) {
                Swal.fire({
                    title: '¿Remover contacto?',
                    icon: 'warning',
                    showCancelButton: true,
                    confirmButtonColor: '#dc2626',
                    confirmButtonText: 'Sí, quitar',
                    cancelButtonText: 'Cancelar'
                }).then(function (r) {
                    if (!r.isConfirmed) return;
                    var fd = new FormData();
                    fd.append('action', 'delete_contacto');
                    fd.append('id_cliente', ID_CLIENTE);
                    fd.append('id_contacto', del.getAttribute('data-id'));
                    fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                        .then(function (res) { return res.json(); })
                        .then(function (d) {
                            if (d.status === 'success') cargarExpediente();
                            else Swal.fire('Error', d.message, 'error');
                        });
                });
            }
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        cargarExpediente();
    });
})();
