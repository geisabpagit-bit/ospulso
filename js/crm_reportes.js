(function () {
    'use strict';

    const app = document.getElementById('crmReportesApp');
    if (!app) return;

    const API_URL   = app.dataset.apiUrl || '../api/crm_reportes_api.pl';
    const IS_GLOBAL = app.dataset.isGlobal === '1';

    let currentReport = app.dataset.reporteInit || 'r01_cartera';
    let catalogCache  = [];
    let hoyIso        = new Date().toISOString().slice(0, 10);
    let dtInstance    = null;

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

    function renderQuickPills() {
        const wrap = document.getElementById('repQuickPills');
        if (!wrap) return;
        wrap.innerHTML = catalogCache.map(function (r) {
            const active = r.clave === currentReport;
            const cls = active
                ? 'btn btn-sm btn-primary rounded-pill px-2 py-1 d-inline-flex align-items-center gap-1'
                : 'btn btn-sm btn-outline-secondary rounded-pill px-2 py-1 d-inline-flex align-items-center gap-1';
            return `<button type="button" class="${cls} js-rep-pick" data-clave="${esc(r.clave)}" title="${esc(r.subtitulo)}">` +
                   `<i class="bi ${esc(r.icono)}"></i><span>${r.numero}. ${esc(r.titulo)}</span></button>`;
        }).join('');
    }

    function toneClass(tone) {
        if (tone === 'teal')    return 'text-teal';
        if (tone === 'danger')  return 'text-danger';
        if (tone === 'warning') return 'text-warning';
        if (tone === 'info')    return 'text-info';
        return 'text-primary';
    }

    function renderKpis(kpis, fuente) {
        const strip = document.getElementById('repKpiStrip');
        const cards = document.getElementById('repKpiCards');
        const metaF = document.getElementById('repMetaFuente');

        if (strip) {
            strip.innerHTML = (kpis || []).map(function (k) {
                return `<span class="tier3-kpi-chip"><i class="bi ${esc(k.icon || 'bi-bar-chart')} ${toneClass(k.tone)}"></i>${esc(k.label)}: <strong>${esc(k.value)}</strong></span>`;
            }).join('');
        }
        if (metaF && fuente) {
            metaF.innerHTML = `<i class="bi bi-shield-check text-teal me-1"></i>Fuente: <code>${esc(fuente)}</code>`;
        }
        if (cards) {
            cards.innerHTML = (kpis || []).map(function (k) {
                return `
                    <div class="col-6 col-lg-3">
                        <div class="card shadow-sm border-0 rounded-4 h-100 crm-saas-card">
                            <div class="card-body py-3 px-3 d-flex align-items-center justify-content-between gap-2">
                                <div class="min-w-0">
                                    <div class="small text-muted text-truncate">${esc(k.label)}</div>
                                    <div class="fs-5 text-navy mt-1 text-truncate">${esc(k.value)}</div>
                                </div>
                                <span class="fs-4 ${toneClass(k.tone)} opacity-75"><i class="bi ${esc(k.icon || 'bi-bar-chart')}"></i></span>
                            </div>
                        </div>
                    </div>`;
            }).join('');
        }
    }

    function renderDataTable(repMeta, columns, rows) {
        const wrap = document.getElementById('repTableContainer');
        if (!wrap) return;

        if (dtInstance) {
            try { dtInstance.destroy(true); } catch (e) { /* noop */ }
            dtInstance = null;
        }

        const cols = (columns && columns.length) ? columns : [{ key: 'info', label: 'Información', align: 'left' }];
        const thHtml = cols.map(function (c) {
            const cls = c.align === 'right' ? 'text-end' : (c.align === 'center' ? 'text-center' : '');
            return `<th class="${cls}">${esc(c.label)}</th>`;
        }).join('');

        wrap.innerHTML = `
            <table id="tablaCrmReporte" class="table table-diamond crm-saas-table w-100 m-0 border-0">
                <thead><tr>${thHtml}</tr></thead>
                <tbody></tbody>
            </table>`;

        const dtCols = cols.map(function (c) {
            return {
                data: c.key,
                className: c.align === 'right' ? 'text-end' : (c.align === 'center' ? 'text-center' : ''),
                defaultContent: '',
                render: function (val) { return esc(val); }
            };
        });

        const exportTitle = `OSpulso CRM SaaS — ${repMeta.numero}. ${repMeta.titulo} (${repMeta.rango || 'Histórico'})`;

        dtInstance = window.jQuery('#tablaCrmReporte').DataTable({
            data: rows || [],
            columns: dtCols,
            autoWidth: false,
            pageLength: 25,
            order: [],
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-3 px-1"ip>',
            buttons: [
                { extend: 'copyHtml5',  title: exportTitle, className: 'd-none' },
                { extend: 'excelHtml5', title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, className: 'd-none' },
                { extend: 'csvHtml5',   title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, className: 'd-none' },
                { extend: 'pdfHtml5',   title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, orientation: 'landscape', pageSize: 'LETTER', className: 'd-none' },
                { extend: 'print',      title: exportTitle, className: 'd-none' }
            ],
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

            const sel = document.getElementById('repSelector');
            if (sel && catalogCache.length) {
                sel.innerHTML = catalogCache.map(function (r) {
                    return `<option value="${esc(r.clave)}">${r.numero}. ${esc(r.titulo)}</option>`;
                }).join('');
                sel.value = currentReport;
            }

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

            renderQuickPills();
        } catch (err) {
            console.error('Error cargando catálogo de reportes:', err);
        }
    }

    async function runReport() {
        const sel  = document.getElementById('repSelector');
        const d1   = document.getElementById('repDesde');
        const d2   = document.getElementById('repHasta');
        const ej   = document.getElementById('repFiltroEjecutivo');
        const prod = document.getElementById('repFiltroProducto');

        if (sel) currentReport = sel.value || currentReport;
        renderQuickPills();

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

            if (titEl) titEl.innerHTML = `<i class="bi ${esc(rep.icono || 'bi-graph-up')} text-teal me-2"></i>${rep.numero || ''}. ${esc(rep.titulo || '')}`;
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
        runReport();
    }

    function bindEvents() {
        const sel = document.getElementById('repSelector');
        if (sel) sel.addEventListener('change', function () { currentReport = sel.value; runReport(); });

        const btnRun = document.getElementById('btnEjecutarReporte');
        if (btnRun) btnRun.addEventListener('click', runReport);

        const btnClr = document.getElementById('btnRepLimpiarFechas');
        if (btnClr) btnClr.addEventListener('click', function () { applyPreset('all'); });

        ['repDesde', 'repHasta', 'repFiltroEjecutivo', 'repFiltroProducto'].forEach(function (id) {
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
                const selEl = document.getElementById('repSelector');
                if (selEl) selEl.value = currentReport;
                runReport();
                return;
            }
            const presetBtn = ev.target.closest('.js-rep-preset');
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
