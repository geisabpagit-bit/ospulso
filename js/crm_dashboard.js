/* ============================================================================
   OSpulso CRM SaaS — Fase 4: Dashboard Comercial en Vivo (js/crm_dashboard.js)
   KPIs MRR/ARR + 6 Alertas Accionables + Evolución 6m + Mesas Operativas
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmDashboardApp');
    if (!root) return;

    var API_URL   = root.dataset.apiUrl || '../api/crm_dashboard_api.pl';
    var IS_GLOBAL = root.dataset.isGlobal === '1';
    var ejLoaded  = false;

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

    function moneyShort(v) {
        var n = parseFloat(v || 0);
        if (n >= 1000000) return '$' + (n / 1000000).toFixed(1) + 'M';
        if (n >= 1000) return '$' + (n / 1000).toFixed(1) + 'k';
        return '$' + n.toFixed(0);
    }

    function badgeHtml(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', icono: 'bi-dash-circle-fill', texto: fallback || 'N/A' };
        return '<span class="crm-sem-badge ' + esc(obj.clase) + '"><i class="bi ' + esc(obj.icono) + '"></i>' + esc(obj.texto) + '</span>';
    }

    function setTxt(id, txt) {
        var el = document.getElementById(id);
        if (el) el.textContent = txt;
    }

    function renderKpis(k) {
        setTxt('stripTotalAlertas', String(k.total_alertas || 0));
        setTxt('stripTasaCob', (k.tasa_cobranza_mes || 0) + '%');
        setTxt('stripTicketMrr', money(k.ticket_promedio_mrr));
        setTxt('stripSaldosFavor', money(k.saldos_favor_total));

        setTxt('kpiCliActivos', String(k.clientes_con_sub_activa || 0) + ' / ' + String(k.clientes_total || 0));
        setTxt('kpiCliSub', 'Con sub. activa (' + (k.clientes_activos_com || 0) + ' activos, ' + (k.clientes_prospectos || 0) + ' prospectos, +' + (k.clientes_nuevos_mes || 0) + ' este mes)');

        setTxt('kpiSubsActivas', String(k.subs_activas || 0));
        setTxt('kpiSubsDesglose', 'De ' + (k.subs_total || 0) + ' totales • ' + (k.subs_pendientes || 0) + ' pend. • ' + (k.subs_canceladas || 0) + ' canc.');

        setTxt('kpiMrr', money(k.mrr));
        setTxt('kpiMrrSub', 'Ticket promedio: ' + money(k.ticket_promedio_mrr) + ' / suscripción');

        setTxt('kpiArr', money(k.arr));

        setTxt('kpiCobradoMes', money(k.cobrado_mes));
        setTxt('kpiCobradoSub', (k.pagos_mes_cnt || 0) + ' pago(s) • Emitido mes: ' + money(k.emitido_mes));

        setTxt('kpiCobrPend', money(k.cobranza_pendiente));
        setTxt('kpiCobrPendSub', (k.cargos_pendientes_cnt || 0) + ' cargo(s) con saldo abierto');

        setTxt('kpiCobrVenc', money(k.cobranza_vencida));
        setTxt('kpiCobrVencSub', (k.cargos_vencidos_cnt || 0) + ' cargo(s) fuera de fecha límite');

        var riesgo = (k.subs_por_vencer || 0) + (k.subs_en_gracia || 0) + (k.subs_vencidas || 0) + (k.subs_suspendidas || 0);
        setTxt('kpiSubsRiesgo', String(riesgo));
        setTxt('kpiSubsRiesgoSub', (k.subs_por_vencer || 0) + ' por vencer • ' + (k.subs_en_gracia || 0) + ' gracia • ' + (k.subs_vencidas || 0) + ' venc. • ' + (k.subs_suspendidas || 0) + ' susp.');
    }

    function renderAlertas(list) {
        var grid = document.getElementById('dashAlertasGrid');
        if (!grid) return;
        if (!Array.isArray(list) || !list.length) {
            grid.innerHTML = '<div class="small text-muted">Sin alertas configuradas.</div>';
            return;
        }
        grid.innerHTML = list.map(function (a) {
            var badgeBg = a.conteo > 0
                ? (a.severidad === 'alert-rojo' ? 'bg-danger text-white' : (a.severidad === 'alert-amarillo' || a.severidad === 'alert-naranja' ? 'bg-warning text-dark' : 'bg-primary text-white'))
                : '';
            return '<a href="' + esc(a.url) + '" class="crm-alert-card ' + esc(a.severidad) + '">'
                + '<div class="d-flex flex-column gap-1 min-w-0">'
                + '  <div class="fw-bold small text-navy"><i class="bi ' + esc(a.icono) + ' me-1"></i>' + esc(a.titulo) + '</div>'
                + '  <div class="small text-muted">' + esc(a.descripcion) + '</div>'
                + '  <div class="small fw-semibold text-primary">' + esc(a.cta) + ' &rarr;</div>'
                + '</div>'
                + '<span class="crm-alert-count ' + badgeBg + '">' + esc(a.conteo) + '</span>'
                + '</a>';
        }).join('');
    }

    function renderChart6m(list) {
        var el = document.getElementById('dashChart6m');
        if (!el) return;
        if (!Array.isArray(list) || !list.length) {
            el.innerHTML = '<div class="small text-muted">Sin datos de cobranza aún.</div>';
            return;
        }
        var maxVal = 1;
        list.forEach(function (m) {
            if (m.cobrado > maxVal) maxVal = m.cobrado;
            if (m.emitido > maxVal) maxVal = m.emitido;
        });
        el.innerHTML = list.map(function (m) {
            var hCob = Math.max(4, Math.round((m.cobrado / maxVal) * 100));
            var hCar = Math.max(4, Math.round((m.emitido / maxVal) * 100));
            return '<div class="crm-bar-col" title="' + esc(m.etiqueta) + ': Cobrado ' + esc(money(m.cobrado)) + ' / Emitido ' + esc(money(m.emitido)) + '">'
                + '<span class="crm-bar-val">' + esc(moneyShort(m.cobrado)) + '</span>'
                + '<div class="crm-bar-track">'
                + '  <div class="crm-bar-fill-cob" style="height:' + hCob + '%"></div>'
                + '  <div class="crm-bar-fill-car" style="height:' + hCar + '%"></div>'
                + '</div>'
                + '<span class="crm-bar-lbl">' + esc(m.etiqueta) + '</span>'
                + '</div>';
        }).join('');
    }

    function renderDistPlanes(list) {
        var el = document.getElementById('dashDistPlanes');
        if (!el) return;
        if (!Array.isArray(list) || !list.length) {
            el.innerHTML = '<div class="alert alert-light border rounded-3 mb-0 small">A&uacute;n no hay suscripciones activas para distribuir MRR por plan.</div>';
            return;
        }
        el.innerHTML = list.map(function (p) {
            return '<div class="crm-plan-dist-row">'
                + '<div class="d-flex justify-content-between align-items-center gap-2">'
                + '  <div class="small"><strong class="text-navy">' + esc(p.plan) + '</strong> <span class="text-muted">(' + esc(p.suscripciones) + ' sub.)</span></div>'
                + '  <div class="small fw-bold text-navy">' + esc(money(p.mrr)) + ' <span class="text-muted">(' + esc(p.pct) + '%)</span></div>'
                + '</div>'
                + '<div class="crm-plan-progress"><div class="crm-plan-progress-bar" style="width:' + Math.min(100, Math.max(3, p.pct)) + '%"></div></div>'
                + '</div>';
        }).join('');
    }

    function renderProxVenc(list) {
        var tbody = document.getElementById('dashProxVencBody');
        if (!tbody) return;
        if (!Array.isArray(list) || !list.length) {
            tbody.innerHTML = '<tr><td colspan="4" class="text-center py-4 crm-rep-secondary"><i class="bi bi-check-circle text-teal me-1"></i>Sin vencimientos urgentes en este momento.</td></tr>';
            return;
        }
        tbody.innerHTML = list.map(function (s) {
            var dTxt = s.dias_restantes < 0
                ? ('Venci&oacute; hace ' + Math.abs(s.dias_restantes) + 'd')
                : (s.dias_restantes === 0 ? 'Vence hoy' : 'En ' + s.dias_restantes + 'd');
            var url = 'crm_suscripciones.pl?cliente=' + encodeURIComponent(s.id_cliente) + '&ver=' + encodeURIComponent(s.id_suscripcion);
            var cls = String((s.badge && s.badge.clase) || '');
            var tone = cls.indexOf('verde') !== -1 ? 'ok' : (cls.indexOf('azul') !== -1 ? 'info' : (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1 ? 'warn' : (cls.indexOf('rojo') !== -1 ? 'err' : 'neu')));
            return '<tr>'
                + '<td data-label="Cliente / Plan"><div class="crm-rep-stack"><a href="crm_expediente.pl?id=' + encodeURIComponent(s.id_cliente) + '" class="crm-rep-primary text-decoration-none">' + esc(s.cliente) + '</a><span class="crm-rep-secondary">' + esc(s.plan) + ' &bull; ' + esc(money(s.importe_neto)) + '</span></div></td>'
                + '<td data-label="Vencimiento" class="crm-rep-nowrap"><div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(s.fecha_fin) + '</span><span class="crm-rep-secondary">' + dTxt + '</span></div></td>'
                + '<td data-label="Estado" class="text-center crm-rep-nowrap"><span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc((s.badge && s.badge.texto) || s.estado) + '</span></td>'
                + '<td data-label="Acción" class="text-end crm-rep-nowrap"><div class="crm-rep-row-actions"><a href="' + url + '" class="crm-rep-row-btn is-teal">Gestionar</a></div></td>'
                + '</tr>';
        }).join('');
    }

    function renderTopMorosos(list) {
        var tbody = document.getElementById('dashTopMorososBody');
        if (!tbody) return;
        if (!Array.isArray(list) || !list.length) {
            tbody.innerHTML = '<tr><td colspan="4" class="text-center py-4 crm-rep-secondary"><i class="bi bi-check-circle text-teal me-1"></i>Cartera al corriente sin saldos pendientes.</td></tr>';
            return;
        }
        tbody.innerHTML = list.map(function (m) {
            return '<tr>'
                + '<td data-label="Cliente"><div class="crm-rep-stack"><a href="crm_expediente.pl?id=' + encodeURIComponent(m.id_cliente) + '#tab-cobranza" class="crm-rep-primary text-decoration-none">' + esc(m.cliente) + '</a><span class="crm-rep-secondary">' + esc(m.id_cliente) + (m.contacto ? ' &bull; ' + esc(m.contacto) : '') + '</span></div></td>'
                + '<td data-label="Saldo Pend." class="text-end crm-rep-nowrap"><span class="crm-rep-amount">' + esc(money(m.saldo_pendiente)) + '</span></td>'
                + '<td data-label="Vencido" class="text-end crm-rep-nowrap"><span class="crm-rep-amount' + (m.saldo_vencido > 0 ? ' crm-rep-amount-danger' : '') + '">' + esc(money(m.saldo_vencido)) + '</span></td>'
                + '<td data-label="Acción" class="text-end crm-rep-nowrap"><div class="crm-rep-row-actions"><a href="crm_cobranza.pl?cliente=' + encodeURIComponent(m.id_cliente) + '" class="crm-rep-row-btn">Cobrar</a></div></td>'
                + '</tr>';
        }).join('');
    }

    function renderActividad(list) {
        var el = document.getElementById('dashActividadFeed');
        if (!el) return;
        if (!Array.isArray(list) || !list.length) {
            el.innerHTML = '<div class="small text-muted">Sin movimientos registrados a&uacute;n en <code>crm_auditoria.dat</code>.</div>';
            return;
        }
        el.innerHTML = list.map(function (a) {
            return '<div class="crm-timeline-item">'
                + '<div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-1">'
                + '  <span class="fw-bold small text-navy"><i class="bi bi-activity text-teal me-1"></i>' + esc(a.entidad) + ' &bull; ' + esc(a.accion) + ' <code class="ms-1">' + esc(a.id_entidad) + '</code></span>'
                + '  <span class="small text-muted font-monospace">' + esc(a.fecha_hora) + '</span>'
                + '</div>'
                + '<div class="small text-secondary">' + esc(a.motivo || 'Operación registrada') + '</div>'
                + '<div class="small text-muted mt-1">Por: <strong>' + esc(a.usuario) + '</strong> (' + esc(a.rol) + ') &bull; Ref: <code>' + esc(a.id_audit) + '</code></div>'
                + '</div>';
        }).join('');
    }

    function cargarDashboard() {
        var mes = document.getElementById('dashFiltroMes')?.value || '';
        var ej  = document.getElementById('dashFiltroEjecutivo')?.value || 'ALL';
        var url = API_URL + '?action=summary&mes=' + encodeURIComponent(mes) + '&id_ejecutivo=' + encodeURIComponent(ej);

        fetch(url, { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    Swal.fire('Aviso', res.message || 'No se pudo cargar el Dashboard CRM.', 'warning');
                    return;
                }
                if (IS_GLOBAL && !ejLoaded && Array.isArray(res.ejecutivos)) {
                    var sel = document.getElementById('dashFiltroEjecutivo');
                    if (sel) {
                        sel.innerHTML = '<option value="ALL">Toda la cartera</option>' + res.ejecutivos.map(function (e) {
                            return '<option value="' + esc(e.id) + '">' + esc(e.nombre) + '</option>';
                        }).join('');
                        ejLoaded = true;
                    }
                }
                renderKpis(res.kpis || {});
                renderAlertas(res.alertas || []);
                renderChart6m(res.ingresos_6m || []);
                renderDistPlanes(res.distribucion_planes || []);
                renderProxVenc(res.proximos_vencimientos || []);
                renderTopMorosos(res.top_morosos || []);
                renderActividad(res.actividad_reciente || []);
            })
            .catch(function () {
                Swal.fire('Error', 'Error de red al consultar indicadores del Dashboard CRM.', 'error');
            });
    }

    document.addEventListener('DOMContentLoaded', function () {
        document.getElementById('dashFiltroMes')?.addEventListener('change', cargarDashboard);
        document.getElementById('dashFiltroEjecutivo')?.addEventListener('change', cargarDashboard);
        document.getElementById('btnRefrescarDash')?.addEventListener('click', cargarDashboard);
        cargarDashboard();
    });
})();
