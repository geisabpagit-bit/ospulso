(function () {
    'use strict';

    const app = document.getElementById('crmReportesApp');
    if (!app) return;

    const API_URL   = app.dataset.apiUrl || '../api/crm_reportes_api.pl';
    const IS_GLOBAL = app.dataset.isGlobal === '1';

    let currentReport = app.dataset.reporteInit || 'r01_cartera';
    let currentPreset = 'all';
    let catalogCache  = [];
    let hoyIso        = new Date().toISOString().slice(0, 10);
    let dtInstance    = null;

    const FOLIO_KEYS = new Set(['id_cliente', 'id_pago', 'id_cargo', 'id_sub', 'sub_id', 'id_acceso', 'id_log', 'id_ticket', 'tenant']);
    const DATE_KEYS  = new Set(['fecha', 'fecha_lim', 'fecha_fin', 'fecha_act', 'apertura', 'cierre']);
    const BADGE_KEYS = new Set(['estado', 'estado_calc', 'estado_adm', 'estado_acc', 'bucket', 'prioridad', 'operacion']);
    const CLIENT_KEYS = new Set(['nombre', 'cliente', 'plan', 'concepto', 'motivo', 'detalle']);

    function esc(s) {
        return String(s == null ? '' : s)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    function fmtIsoDate(d) {
        const y = d.getFullYear();
        const m = String(d.getMonth() + 1).padStart(2, '0');
        const day = String(d.getDate()).padStart(2, '0');
        return `${y}-${m}-${day}`;
    }

    function renderBadge(val) {
        const txt = String(val == null ? '' : val).trim();
        if (!txt) return '';
        const low = txt.toLowerCase();
        let tone = 'neu';
        if (/^(activo|activa|habilitado|confirmada|al corriente|enviado|resuelto|cerrado|baja|reactivar)$/.test(low) || low.includes('exitoso')) {
            tone = 'ok';
        } else if (/^(prospecto|en proceso|esperando cliente|fallback local|omitida_satelite|media|en gracia)$/.test(low) || low.includes('local') || low.includes('sat')) {
            tone = 'info';
        } else if (/^(por vencer|pendiente|1-15|16-30|alta|solicitada|suspendida)/.test(low)) {
            tone = 'warn';
        } else if (/^(cancelada|bloqueado|error|cr|vencid|31-60|\+60|suspender)/.test(low)) {
            tone = 'err';
        }
        return `<span class="crm-rep-badge crm-rep-badge-${tone}">${esc(txt)}</span>`;
    }

    function renderCatalogGrid() {
        const grid = document.getElementById('repCatalogGrid');
        if (!grid) return;
        grid.innerHTML = catalogCache.map(function (r) {
            const active = r.clave === currentReport ? ' active' : '';
            const numStr = String(r.numero).padStart(2, '0');
            return `
                <button type="button"
                        class="crm-rep-tile${active} js-rep-pick"
                        data-clave="${esc(r.clave)}"
                        aria-pressed="${active ? 'true' : 'false'}"
                        title="${esc(r.subtitulo)}">
                    <span class="crm-rep-tile-num">${numStr}</span>
                    <span class="crm-rep-tile-text">${esc(r.titulo)}</span>
                </button>`;
        }).join('');
    }

    function updatePresetPills(activePreset) {
        currentPreset = activePreset;
        document.querySelectorAll('#repPresetGroup .crm-rep-preset-btn').forEach(function (btn) {
            const isAct = btn.dataset.preset === activePreset;
            btn.classList.toggle('active', isAct);
            btn.setAttribute('aria-pressed', isAct ? 'true' : 'false');
        });
    }

    function renderKpis(kpis, fuente) {
        const cards = document.getElementById('repKpiCards');
        const metaF = document.getElementById('repMetaFuente');

        if (metaF && fuente) {
            metaF.innerHTML = `<i class="bi bi-shield-check text-teal"></i><span>Fuente: <code>${esc(fuente)}</code></span>`;
        }
        if (cards) {
            cards.innerHTML = (kpis || []).map(function (k) {
                const tone = k.tone || 'primary';
                return `
                    <div class="crm-rep-kpi-card tone-${esc(tone)}">
                        <div class="min-w-0">
                            <div class="crm-rep-kpi-label text-truncate">${esc(k.label)}</div>
                            <div class="crm-rep-kpi-val text-truncate">${esc(k.value)}</div>
                        </div>
                        <span class="crm-rep-kpi-icon"><i class="bi ${esc(k.icon || 'bi-bar-chart')}"></i></span>
                    </div>`;
            }).join('');
        }
    }

    function renderDataTable(repMeta, columns, rows) {
        const wrap = document.getElementById('repTableContainer');
        const exportSlot = document.getElementById('reportesExportSlot');
        if (!wrap) return;

        if (dtInstance) {
            try { dtInstance.destroy(true); } catch (e) { /* noop */ }
            dtInstance = null;
        }
        if (exportSlot) exportSlot.innerHTML = '';

        const cols = (columns && columns.length) ? columns : [{ key: 'info', label: 'Información', align: 'left' }];
        const thHtml = cols.map(function (c) {
            const cls = c.align === 'right' ? 'text-end' : (c.align === 'center' ? 'text-center' : '');
            return `<th class="${cls}">${esc(c.label)}</th>`;
        }).join('');

        wrap.innerHTML = `
            <table id="tablaCrmReporte" class="table table-diamond crm-rep-table w-100 m-0 border-0">
                <thead><tr>${thHtml}</tr></thead>
                <tbody></tbody>
            </table>`;

        const dtCols = cols.map(function (c) {
            const classes = [];
            if (c.align === 'right')  classes.push('text-end', 'crm-rep-num');
            if (c.align === 'center') classes.push('text-center');
            if (FOLIO_KEYS.has(c.key))  classes.push('crm-rep-folio');
            if (DATE_KEYS.has(c.key))   classes.push('crm-rep-nowrap');
            if (CLIENT_KEYS.has(c.key)) classes.push('crm-rep-client');
            if (c.key === 'metodo' || c.key === 'periodicidad' || c.key === 'politica' || c.key === 'canal' || c.key === 'sla') {
                classes.push('crm-rep-nowrap');
            }

            return {
                data: c.key,
                className: classes.join(' '),
                defaultContent: '',
                createdCell: function (td) {
                    td.setAttribute('data-label', c.label);
                },
                render: function (val, type) {
                    if (type !== 'display') return val == null ? '' : String(val);
                    if (BADGE_KEYS.has(c.key)) return renderBadge(val);
                    return esc(val);
                }
            };
        });

        const exportTitle = `OSpulso CRM SaaS — ${repMeta.numero}. ${repMeta.titulo} (${repMeta.rango || 'Histórico'})`;

        dtInstance = window.jQuery('#tablaCrmReporte').DataTable({
            data: rows || [],
            columns: dtCols,
            autoWidth: false,
            pageLength: 25,
            order: [],
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-3 px-1 small text-muted"ip>',
            buttons: [
                { extend: 'copyHtml5',  title: exportTitle },
                { extend: 'excelHtml5', title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}` },
                { extend: 'csvHtml5',   title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}` },
                { extend: 'pdfHtml5',   title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, orientation: 'landscape', pageSize: 'LETTER' },
                { extend: 'print',      title: exportTitle }
            ],
            initComplete: function () {
                if (exportSlot && this.api().buttons) {
                    this.api().buttons().container().appendTo(exportSlot);
                }
            },
            language: {
                emptyTable: 'No existen registros en el rango y filtros seleccionados.',
                info: 'Mostrando _START_ a _END_ de _TOTAL_ registros',
                infoEmpty: 'Sin registros para mostrar',
                infoFiltered: '(filtrado de _MAX_ registros)',
                zeroRecords: 'Sin coincidencias para el filtro aplicado',
                paginate: { first: 'Primero', last: 'Último', next: 'Siguiente', previous: 'Anterior' }
            }
        });

        const searchEl = document.getElementById('repSearchInput');
        if (searchEl && searchEl.value.trim()) {
            dtInstance.search(searchEl.value.trim()).draw();
        }
    }

    async function loadCatalog() {
        try {
            const resp = await fetch(`${API_URL}?action=catalog`, { credentials: 'same-origin' });
            const json = await resp.json();
            if (json.status !== 'success') return;

            hoyIso = json.hoy || hoyIso;
            catalogCache = json.reportes || [];

            if (IS_GLOBAL) {
                const ejSel = document.getElementById('repFiltroEjecutivo');
                if (ejSel && Array.isArray(json.ejecutivos)) {
                    ejSel.innerHTML = '<option value="">Todos los ejecutivos</option>' +
                        json.ejecutivos.map(function (e) {
                            return `<option value="${esc(e.id)}">${esc(e.nombre)} (${esc(e.rol)})</option>`;
                        }).join('');
                }
            }

            const prodSel = document.getElementById('repFiltroProducto');
            if (prodSel && Array.isArray(json.productos)) {
                prodSel.innerHTML = '<option value="">Todos los productos</option>' +
                    json.productos.map(function (p) {
                        return `<option value="${esc(p.id)}">${esc(p.nombre)}</option>`;
                    }).join('');
            }

            renderCatalogGrid();
        } catch (err) {
            console.error('Error cargando catálogo de reportes:', err);
        }
    }

    async function runReport() {
        const d1   = document.getElementById('repDesde');
        const d2   = document.getElementById('repHasta');
        const ej   = document.getElementById('repFiltroEjecutivo');
        const prod = document.getElementById('repFiltroProducto');

        renderCatalogGrid();

        const qs = new URLSearchParams({
            action: 'run',
            reporte: currentReport,
            desde: d1 ? d1.value : '',
            hasta: d2 ? d2.value : '',
            id_ejecutivo: ej ? ej.value : '',
            id_producto: prod ? prod.value : ''
        });

        try {
            const resp = await fetch(`${API_URL}?${qs.toString()}`, { credentials: 'same-origin' });
            const json = await resp.json();
            if (json.status !== 'success') {
                if (window.Swal) Swal.fire('Aviso', json.message || 'No se pudo generar el reporte.', 'warning');
                return;
            }

            const rep = json.reporte || {};
            const titEl = document.getElementById('repTituloTabla');
            const subEl = document.getElementById('repSubtituloTabla');
            const rngEl = document.getElementById('repRangoBadge');
            const genEl = document.getElementById('repGeneradoEn');

            const numStr = String(rep.numero || '').padStart(2, '0');
            if (titEl) titEl.innerHTML = `<i class="bi ${esc(rep.icono || 'bi-graph-up')} text-teal"></i><span>${numStr}. ${esc(rep.titulo || '')}</span>`;
            if (subEl) subEl.textContent = rep.subtitulo || '';
            if (rngEl) rngEl.textContent = rep.rango || 'Histórico completo';
            if (genEl) genEl.textContent = rep.generado_en ? `Generado: ${rep.generado_en}` : '';

            renderKpis(json.kpis || [], rep.fuente || 'dat/crm/');
            renderDataTable(rep, json.columns || [], json.rows || []);
        } catch (err) {
            console.error('Error ejecutando reporte:', err);
            if (window.Swal) Swal.fire('Error', 'No se pudo consultar el reporte gerencial.', 'error');
        }
    }

    function applyPreset(preset) {
        const d1 = document.getElementById('repDesde');
        const d2 = document.getElementById('repHasta');
        if (!d1 || !d2) return;

        const base = new Date(hoyIso + 'T12:00:00');
        if (preset === 'all') {
            d1.value = '';
            d2.value = '';
        } else if (preset === 'month') {
            const first = new Date(base.getFullYear(), base.getMonth(), 1);
            const last  = new Date(base.getFullYear(), base.getMonth() + 1, 0);
            d1.value = fmtIsoDate(first);
            d2.value = fmtIsoDate(last);
        } else if (preset === '30d') {
            const from = new Date(base.getTime() - 30 * 86400000);
            d1.value = fmtIsoDate(from);
            d2.value = fmtIsoDate(base);
        } else if (preset === 'next60d') {
            const to = new Date(base.getTime() + 60 * 86400000);
            d1.value = fmtIsoDate(base);
            d2.value = fmtIsoDate(to);
        }
        updatePresetPills(preset);
        runReport();
    }

    function resetAllFilters() {
        const ej   = document.getElementById('repFiltroEjecutivo');
        const prod = document.getElementById('repFiltroProducto');
        const srch = document.getElementById('repSearchInput');
        if (ej) ej.value = '';
        if (prod) prod.value = '';
        if (srch) srch.value = '';
        applyPreset('all');
    }

    function bindEvents() {
        const btnRun = document.getElementById('btnEjecutarReporte');
        if (btnRun) btnRun.addEventListener('click', runReport);

        const btnReset = document.getElementById('btnRepLimpiarFiltros');
        if (btnReset) btnReset.addEventListener('click', resetAllFilters);

        ['repDesde', 'repHasta'].forEach(function (id) {
            const el = document.getElementById(id);
            if (el) {
                el.addEventListener('change', function () {
                    updatePresetPills('');
                    runReport();
                });
            }
        });

        ['repFiltroEjecutivo', 'repFiltroProducto'].forEach(function (id) {
            const el = document.getElementById(id);
            if (el) el.addEventListener('change', runReport);
        });

        const searchEl = document.getElementById('repSearchInput');
        if (searchEl) {
            searchEl.addEventListener('input', function () {
                if (dtInstance) dtInstance.search(this.value).draw();
            });
        }

        document.addEventListener('click', function (ev) {
            const pick = ev.target.closest('.js-rep-pick');
            if (pick) {
                currentReport = pick.dataset.clave || 'r01_cartera';
                runReport();
                return;
            }
            const presetBtn = ev.target.closest('.crm-rep-preset-btn');
            if (presetBtn) {
                applyPreset(presetBtn.dataset.preset || 'all');
                return;
            }
            const expBtn = ev.target.closest('.js-rep-export');
            if (expBtn && dtInstance) {
                const idx = parseInt(expBtn.dataset.idx, 10);
                if (!isNaN(idx)) dtInstance.button(idx).trigger();
            }
        });
    }

    document.addEventListener('DOMContentLoaded', async function () {
        bindEvents();
        await loadCatalog();
        await runReport();
    });
})();
