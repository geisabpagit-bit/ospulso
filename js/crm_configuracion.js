/* ============================================================================
   OSpulso CRM SaaS — Sub-Fase 5B: Configuración y Monitor Cron Dry-Run
   (js/crm_configuracion.js) — Parámetros, Blindaje Satélite y Simulador
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmConfigApp');
    if (!root) return;

    var API_URL     = root.dataset.apiUrl || '../api/crm_config_api.pl';
    var WORKER_URL  = root.dataset.workerUrl || '../api/cron_crm_saas_worker.pl';
    var ACCESO_URL  = root.dataset.accesoUrl || '../api/crm_acceso_api.pl';
    var CAN_ACC_U   = root.dataset.canAccesoU === '1';
    var IS_GLOBAL   = root.dataset.isGlobal === '1';

    var dtRuns       = null;
    var dtAcceso     = null;
    var estadoFiltro = 'ALL';
    var accEstado    = 'ALL';
    var accSubsMeta  = [];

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

    function switchVista(v) {
        document.querySelectorAll('#cfgVistaPills .btn-crm-filter-pill').forEach(function (b) {
            b.classList.toggle('active', b.getAttribute('data-vista') === v);
        });
        document.getElementById('panelCfgParametros').classList.toggle('d-none', v !== 'parametros');
        document.getElementById('panelCfgCron').classList.toggle('d-none', v !== 'cron');
        document.getElementById('panelCfgAcceso').classList.toggle('d-none', v !== 'acceso');
        document.getElementById('runsEstadoPills').classList.toggle('d-none', v !== 'cron');
        document.getElementById('accEstadoPills').classList.toggle('d-none', v !== 'acceso');
        if (v === 'cron') {
            if (!dtRuns) initRunsTable();
            else dtRuns.ajax.reload(null, false);
        } else if (v === 'acceso') {
            if (!dtAcceso) initAccesoTable();
            else dtAcceso.ajax.reload(null, false);
        }
    }

    function cargarConfig() {
        fetch(API_URL + '?action=get_config', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') return;
                var c = res.config || {};
                document.getElementById('cfg_umbral_pv').value = c.UMBRAL_POR_VENCER || '15';
                document.getElementById('cfg_gracia').value    = c.DIAS_GRACIA_DEFAULT || '5';
                document.getElementById('cfg_max_env').value   = c.MAX_ENVIOS_CORRIDA || '25';
                document.getElementById('cfg_reglas').value    = c.REGLAS_AVISO_DIAS || '-15,-7,-3,0,+3,+7,+10';
                document.getElementById('cfg_reply_to').value  = c.REPLY_TO_COMERCIAL || '';
                document.getElementById('cfg_dry_run').value   = c.CRON_DRY_RUN === '0' ? '0' : '1';
                var elSync = document.getElementById('cfg_sync_neg');
                if (elSync) elSync.value = c.SYNC_ACCESO_NEGOCIOS === '1' ? '1' : '0';
                document.getElementById('cfg_satelites').value = c.TENANTS_MODO_SATELITE || '723800,965257';

                var syncOn = (c.SYNC_ACCESO_NEGOCIOS === '1');
                var kSync = document.getElementById('kpiSyncNegEstado');
                if (kSync) kSync.textContent = syncOn ? 'ON (Solo No-Satélite)' : 'OFF (Shadow)';
                var bAcc = document.getElementById('accBannerModo');
                if (bAcc) {
                    bAcc.innerHTML = syncOn
                        ? '<strong>Sync Gate 5D Activo (<code>SYNC_ACCESO_NEGOCIOS = 1</code>):</strong> sincroniza <code>Activo (1/0)</code> en <code>dat/negocios.dat</code> (22 cols) <strong>exclusivamente para tenants no protegidos</strong>. Los tenants blindados (<code>#723800</code>, <code>#965257</code>) permanecen siempre excluidos e intocables.'
                        : '<strong>Modo Shadow Activo (<code>SYNC_ACCESO_NEGOCIOS = 0</code>):</strong> todas las operaciones se validan y registran en <code>dat/crm/crm_access_log.dat</code> sin alterar <code>dat/negocios.dat</code>. Los tenants blindados (<code>#723800</code>, <code>#965257</code>) se omiten autom&aacute;ticamente siempre.';
                }

                var hdrB = document.getElementById('hdrModoBadge');
                if (hdrB) {
                    hdrB.innerHTML = c.CRON_DRY_RUN === '0'
                        ? '<i class="bi bi-broadcast me-1"></i>Cron Activo (No-Sat&eacute;lite)'
                        : '<i class="bi bi-shield-check me-1"></i>Dry-Run Seguro';
                }

                if (!IS_GLOBAL) {
                    document.querySelectorAll('#formCrmConfig input, #formCrmConfig select').forEach(function (el) {
                        el.disabled = true;
                    });
                    var btnSim = document.getElementById('btnEjecutarSimulacion');
                    if (btnSim) btnSim.disabled = true;
                }

                var st = res.run_stats || {};
                document.getElementById('cntRunsAll').textContent = st.total || 0;
                document.getElementById('kpiRunsSim').textContent = st.simulados || 0;
                document.getElementById('kpiRunsSat').textContent = st.omitidos_satelite || 0;

                var listEl = document.getElementById('cfgListaTenants');
                if (listEl) {
                    var orgs = res.organizaciones || [];
                    if (!orgs.length) {
                        listEl.innerHTML = '<div class="text-muted">Sin organizaciones en negocios.dat.</div>';
                    } else {
                        listEl.innerHTML = orgs.map(function (o) {
                            var badge = o.es_protegido
                                ? '<span class="crm-sem-badge crm-sem-azul"><i class="bi bi-shield-lock-fill"></i>' + (o.es_inmutable ? 'Inmutable' : 'Sat&eacute;lite') + '</span>'
                                : '<span class="crm-sem-badge crm-sem-gris"><i class="bi bi-hdd-network"></i>CRM Nativo</span>';
                            var sub = '#' + esc(o.id_org) + (o.clues ? (' &bull; ' + esc(o.clues)) : '') + (o.id_matriz && o.id_matriz !== '0' ? (' &bull; Suc. de #' + esc(o.id_matriz)) : '');
                            return '<div class="border rounded-3 p-2 bg-light d-flex justify-content-between align-items-center gap-2">'
                                + '<div class="min-w-0"><div class="text-navy fw-medium text-truncate">' + esc(o.nombre) + '</div><div class="text-muted font-monospace" style="font-size:0.72rem;">' + sub + '</div></div>'
                                + badge + '</div>';
                        }).join('');
                    }
                }
            });
    }

    function compactBadgeCfg(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', texto: fallback || 'N/A' };
        var cls = String(obj.clase || '');
        var tone = 'neu';
        if (cls.indexOf('verde') !== -1) tone = 'ok';
        else if (cls.indexOf('azul') !== -1) tone = 'info';
        else if (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1) tone = 'warn';
        else if (cls.indexOf('rojo') !== -1) tone = 'err';
        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc(obj.texto) + '</span>';
    }

    function stackCfg(primary, secondary, align) {
        var cls = align === 'center' ? ' align-center' : '';
        var sub = secondary ? ('<span class="crm-rep-secondary">' + secondary + '</span>') : '';
        return '<div class="crm-rep-stack' + cls + '"><span class="crm-rep-primary">' + primary + '</span>' + sub + '</div>';
    }

    function initRunsTable() {
        dtRuns = $('#tablaCrmRuns').DataTable({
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
                    d.action = 'list_runs';
                    d.estado = estadoFiltro;
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntRunsAll').textContent = json.counters.all || 0;
                        document.getElementById('cntRunsSim').textContent = json.counters.simulados || 0;
                        document.getElementById('cntRunsSat').textContent = json.counters.satelite || 0;
                        document.getElementById('cntRunsEje').textContent = json.counters.ejecutados || 0;
                        document.getElementById('kpiRunsSim').textContent = json.counters.simulados || 0;
                        document.getElementById('kpiRunsSat').textContent = json.counters.satelite || 0;
                    }
                    return json.data || [];
                }
            },
            columns: [
                {
                    data: 'ID_RUN',
                    orderable: false,
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Folio / Fecha'); },
                    render: function (d, t, row) { return stackCfg(esc(d), esc(row.FECHA_HORA)); }
                },
                {
                    data: 'ID_SUSCRIPCION',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Suscripción / Cliente'); },
                    render: function (d, t, row) { return stackCfg(esc(row.CLIENTE_NOMBRE), esc(d)); }
                },
                {
                    data: 'EVENTO',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Regla / Plantilla'); },
                    render: function (d) { return '<span class="crm-rep-primary">' + esc(d) + '</span>'; }
                },
                {
                    data: 'CLAVE_IDEMPOTENTE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Llave Idempotencia'); },
                    render: function (d) { return '<span class="crm-rep-secondary font-monospace">' + esc(d) + '</span>'; }
                },
                {
                    data: 'ESTADO',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Modo / Estado'); },
                    render: function (d, t, row) { return stackCfg(compactBadgeCfg(row.BADGE, d), esc(row.MODO), 'center'); }
                },
                {
                    data: 'DETALLE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Detalle'); },
                    render: function (d) { return '<span class="crm-rep-secondary">' + esc(d) + '</span>'; }
                }
            ]
        });
    }

    function ejecutarSimulacion() {
        if (!IS_GLOBAL) return;
        switchVista('cron');
        var fecha = document.getElementById('sim_fecha')?.value || '';
        var btn   = document.getElementById('btnEjecutarSimulacion');
        var prev  = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Simulando...';
        }

        var fd = new FormData();
        fd.append('dry_run', '1');
        if (fecha) fd.append('fecha_simulada', fecha);

        fetch(WORKER_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (d) {
                if (btn) { btn.disabled = false; btn.innerHTML = prev; }
                var ban = document.getElementById('simResultadoBanner');
                if (d.status === 'success') {
                    var res = d.resumen || {};
                    if (ban) {
                        ban.classList.remove('d-none');
                        ban.innerHTML = '<div class="alert alert-light border rounded-3 mb-0 small">'
                            + '<div class="text-navy fw-medium mb-1"><i class="bi bi-check-circle-fill text-teal me-1"></i>' + esc(d.message) + '</div>'
                            + '<div class="text-muted">Evaluadas: <strong>' + esc(res.evaluadas) + '</strong> &bull; Coincidencias: <strong>' + esc(res.coincidencias) + '</strong> &bull; Simulados: <strong>' + esc(res.simulados) + '</strong> &bull; Omitidos Sat&eacute;lite (#723800): <strong>' + esc(res.omitidos_satelite) + '</strong> &bull; Duplicados evitados: <strong>' + esc(res.duplicados_evitados) + '</strong></div>'
                            + '</div>';
                    }
                    if (dtRuns) dtRuns.ajax.reload(null, false);
                    cargarConfig();
                } else {
                    Swal.fire('Aviso', d.message || 'No se pudo ejecutar la simulación.', 'warning');
                }
            })
            .catch(function () {
                if (btn) { btn.disabled = false; btn.innerHTML = prev; }
                Swal.fire('Error', 'Falla de red al ejecutar el worker Cron.', 'error');
            });
    }

    function initAccesoTable() {
        dtAcceso = $('#tablaCrmAccesoLog').DataTable({
            processing: true,
            serverSide: true,
            autoWidth: false,
            responsive: false,
            dom: 'rt<"d-flex flex-wrap justify-content-between align-items-center gap-2 mt-2 px-1"ip>',
            pageLength: 10,
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            ajax: {
                url: ACCESO_URL,
                type: 'GET',
                data: function (d) {
                    d.action = 'list_log';
                    d.estado = accEstado;
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntAccAll').textContent  = json.counters.all || 0;
                        document.getElementById('cntAccSol').textContent  = json.counters.solicitadas || 0;
                        document.getElementById('cntAccConf').textContent = json.counters.confirmadas || 0;
                        document.getElementById('cntAccSat').textContent  = json.counters.satelite || 0;
                    }
                    return json.data || [];
                }
            },
            columns: [
                {
                    data: 'ID_ACCESO',
                    orderable: false,
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Folio / Fecha'); },
                    render: function (d, t, row) { return stackCfg(esc(d), esc(row.FECHA_SOLICITUD)); }
                },
                {
                    data: 'CLIENTE_NOMBRE',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Suscripción / Cliente'); },
                    render: function (d, t, row) { return stackCfg(esc(d), esc(row.ID_SUSCRIPCION) + (row.ID_ORG_SAAS ? ' &bull; #' + esc(row.ID_ORG_SAAS) : '')); }
                },
                {
                    data: 'OPERACION',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Operación / Motivo'); },
                    render: function (d, t, row) { return stackCfg(esc(d), esc(row.MOTIVO)); }
                },
                {
                    data: 'ESTADO_EJECUCION',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Estado'); },
                    render: function (d, t, row) { return compactBadgeCfg(row.BADGE, d); }
                },
                {
                    data: 'RESULTADO_TECNICO',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Resultado Técnico'); },
                    render: function (d) { return '<span class="crm-rep-secondary">' + esc(d) + '</span>'; }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acción'); },
                    render: function (d, t, row) {
                        if (CAN_ACC_U && String(row.ESTADO_EJECUCION || '').toLowerCase() === 'solicitada') {
                            return '<div class="crm-rep-row-actions"><button type="button" class="crm-rep-row-btn is-teal js-confirm-acc-log" data-id="' + esc(row.ID_ACCESO) + '">Confirmar</button></div>';
                        }
                        return '<div class="crm-rep-row-actions"><a href="crm_suscripciones.pl?ver=' + encodeURIComponent(row.ID_SUSCRIPCION) + '" class="crm-rep-row-btn">Ver sub.</a></div>';
                    }
                }
            ]
        });
    }

    function cargarPreflightAcceso() {
        var idSub = document.getElementById('acc_sub')?.value || '';
        var op    = document.getElementById('acc_op')?.value || 'SUSPEND';
        var box   = document.getElementById('accPreflightSteps');
        var wrapF = document.getElementById('accWrapForzar');
        if (!idSub || !box) return;

        box.innerHTML = '<div class="text-muted"><span class="spinner-border spinner-border-sm me-2"></span>Evaluando los 7 pasos...</div>';
        fetch(ACCESO_URL + '?action=preflight&id_suscripcion=' + encodeURIComponent(idSub) + '&operacion=' + encodeURIComponent(op), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success' || !res.preflight) {
                    box.innerHTML = '<div class="text-danger">' + esc(res.message || 'No se pudo evaluar.') + '</div>';
                    return;
                }
                var pre = res.preflight;
                var icMap = {
                    ok: 'bi-check-circle-fill text-success',
                    alerta: 'bi-exclamation-triangle-fill text-warning',
                    bloqueado: 'bi-shield-lock-fill text-danger',
                    info: 'bi-info-circle-fill text-primary'
                };
                box.innerHTML = (pre.pasos || []).map(function (p) {
                    return '<div class="d-flex align-items-start gap-2 py-1 border-bottom">'
                        + '<i class="bi ' + (icMap[p.estado] || 'bi-dot') + ' mt-1"></i>'
                        + '<div><span class="text-navy fw-medium">Paso ' + esc(p.paso) + ' &mdash; ' + esc(p.nombre) + ':</span> <span class="text-secondary">' + esc(p.nota) + '</span></div>'
                        + '</div>';
                }).join('');
                if (wrapF) {
                    wrapF.classList.toggle('d-none', !pre.requiere_forzar);
                    document.getElementById('acc_forzar').checked = false;
                }
                var tMod = document.getElementById('accModalTitle');
                var tBtn = document.getElementById('txtBtnEjecutarAcceso');
                if (tMod) {
                    tMod.textContent = pre.modo_shadow
                        ? 'Control de Acceso SaaS (7 Pasos • Shadow Mode)'
                        : 'Control de Acceso SaaS (7 Pasos • Sync Gate 5D Activo)';
                }
                if (tBtn) {
                    tBtn.textContent = pre.modo_shadow
                        ? 'Ejecutar Flujo 7 Pasos (Shadow)'
                        : 'Ejecutar y Sincronizar (Gate 5D)';
                }
            });
    }

    function abrirModalControlAcceso() {
        if (!CAN_ACC_U) {
            Swal.fire('Sin permiso', 'Tu perfil no tiene permiso para gestionar solicitudes de acceso SaaS.', 'info');
            return;
        }
        fetch(ACCESO_URL + '?action=metadata', { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                accSubsMeta = res.suscripciones || [];
                var sel = document.getElementById('acc_sub');
                if (!accSubsMeta.length) {
                    Swal.fire('Sin suscripciones', 'No hay suscripciones disponibles en tu cartera.', 'info');
                    return;
                }
                document.getElementById('formControlAccesoSaas').reset();
                sel.innerHTML = accSubsMeta.map(function (s) {
                    var sat = s.ES_SATELITE ? ' [SATÉLITE BLINDADO #' + s.ID_ORG_SAAS + ']' : (s.ID_ORG_SAAS ? ' [Tenant #' + s.ID_ORG_SAAS + ']' : '');
                    return '<option value="' + esc(s.ID_SUSCRIPCION) + '">' + esc(s.ID_SUSCRIPCION) + ' &bull; ' + esc(s.CLIENTE_NOMBRE) + ' (' + esc(s.ESTADO_ADMIN) + ' / ' + esc(s.ESTADO_ACCESO) + ')' + esc(sat) + '</option>';
                }).join('');
                cargarPreflightAcceso();
                bootstrap.Modal.getOrCreateInstance(document.getElementById('modalControlAccesoSaas')).show();
            });
    }

    function bindEvents() {
        document.getElementById('btnRecargarConfig')?.addEventListener('click', function () {
            cargarConfig();
            if (dtRuns) dtRuns.ajax.reload(null, false);
            if (dtAcceso) dtAcceso.ajax.reload(null, false);
        });
        document.getElementById('btnAbrirControlAcceso')?.addEventListener('click', abrirModalControlAcceso);
        document.getElementById('acc_sub')?.addEventListener('change', cargarPreflightAcceso);
        document.getElementById('acc_op')?.addEventListener('change', cargarPreflightAcceso);

        document.querySelectorAll('#accEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#accEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                accEstado = btn.getAttribute('data-estado') || 'ALL';
                if (dtAcceso) dtAcceso.ajax.reload();
            });
        });

        document.getElementById('tablaCrmAccesoLog')?.addEventListener('click', function (ev) {
            var btn = ev.target.closest('.js-confirm-acc-log');
            if (!btn) return;
            var idAcc = btn.getAttribute('data-id');
            var fd = new FormData();
            fd.append('action', 'confirm');
            fd.append('id_acceso', idAcc);
            fetch(ACCESO_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1500, showConfirmButton: false });
                        if (dtAcceso) dtAcceso.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message, 'warning');
                    }
                });
        });

        document.getElementById('formControlAccesoSaas')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(ACCESO_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalControlAccesoSaas')).hide();
                        if (dtAcceso) dtAcceso.ajax.reload(null, false);
                        Swal.fire({
                            icon: 'success',
                            title: 'Flujo 7 Pasos Completado (Shadow)',
                            text: d.message,
                            showCancelButton: !!d.url_notificar,
                            confirmButtonColor: '#0A2A66',
                            confirmButtonText: d.url_notificar ? 'Notificar al Cliente' : 'Aceptar',
                            cancelButtonText: 'Cerrar'
                        }).then(function (r) {
                            if (r.isConfirmed && d.url_notificar) {
                                window.location.href = d.url_notificar;
                            }
                        });
                    } else {
                        if (dtAcceso) dtAcceso.ajax.reload(null, false);
                        Swal.fire(d.code === 'SATELITE_PROTEGIDO' ? 'Candado Satélite Activo' : 'Validación de Paso', d.message, d.code === 'SATELITE_PROTEGIDO' ? 'info' : 'warning');
                    }
                });
        });
        document.getElementById('btnSimularCronHdr')?.addEventListener('click', ejecutarSimulacion);
        document.getElementById('btnEjecutarSimulacion')?.addEventListener('click', ejecutarSimulacion);

        document.querySelectorAll('#cfgVistaPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () { switchVista(btn.getAttribute('data-vista')); });
        });

        document.querySelectorAll('#runsEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#runsEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtRuns) dtRuns.ajax.reload();
            });
        });

        document.getElementById('btnLimpiarDryRuns')?.addEventListener('click', function () {
            Swal.fire({
                title: '¿Limpiar simulaciones Dry-Run?',
                text: 'Solo se eliminarán registros con modo DRY_RUN para re-probar idempotencia en QA. Las corridas LIVE y auditoría quedan intactas.',
                icon: 'question',
                showCancelButton: true,
                confirmButtonColor: '#0A2A66',
                confirmButtonText: 'Sí, limpiar Dry-Run',
                cancelButtonText: 'Cancelar'
            }).then(function (r) {
                if (!r.isConfirmed) return;
                var fd = new FormData();
                fd.append('action', 'clear_dry_runs');
                fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function (res) { return res.json(); })
                    .then(function (d) {
                        if (d.status === 'success') {
                            Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                            if (dtRuns) dtRuns.ajax.reload();
                            cargarConfig();
                        } else {
                            Swal.fire('Aviso', d.message, 'warning');
                        }
                    });
            });
        });

        document.getElementById('formCrmConfig')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            if (!IS_GLOBAL) return;
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: 'Guardado', text: d.message, timer: 1600, showConfirmButton: false });
                        cargarConfig();
                    } else {
                        Swal.fire('Aviso', d.message || 'No se pudo guardar la configuración.', 'warning');
                    }
                });
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        cargarConfig();
    });
})();
