/* SDM Digital - Financial Motor SPA */
if (typeof window.escapeHtml !== 'function') {
    window.escapeHtml = function(str) {
        if (str === null || str === undefined) return '';
        return String(str)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#039;');
    };
}
var escapeHtml = window.escapeHtml;

var formatter = formatter || new Intl.NumberFormat('es-MX', { style: 'currency', currency: 'MXN' });
var idPacienteGlobal = idPacienteGlobal || null;
var idMedicoGlobal = idMedicoGlobal || null;
var catalogoMaster = catalogoMaster || [];
var carritoApp = carritoApp || [];
var windowActiveOS = windowActiveOS || null;
var currentSaldoTotal = currentSaldoTotal || 0;
var pieChartInstance = pieChartInstance || null;
var pieCotizacionesInstance = pieCotizacionesInstance || null;

async function initModuloFinanciero(id, modo, idMed) {
    idPacienteGlobal = id;
    idMedicoGlobal = idMed || 'SISTEMA';
    await cargarHistorialCuentas();
    // Cargar catálogo siempre que se inicialice el módulo, ya que ambos modos pueden usar modales
    await cargarCatalogo();

    
}

async function cargarHistorialCuentas() {
    try {
        const formData = new URLSearchParams();
        formData.append('accion', 'get_historial');
        formData.append('id_paciente', idPacienteGlobal);
        
        const response = await fetch('../api/estado_cuenta_api.pl', { method: 'POST', body: formData, credentials: 'same-origin' });
        if (!response.ok) throw new Error("Error en servidor");
        const res = await response.json();

        // Actualizar KPIs
        currentSaldoTotal = res.saldo || 0;
        if (document.getElementById('ecCargos')) document.getElementById('ecCargos').innerText = formatter.format(res.cargos || 0);
        if (document.getElementById('ecAbonos')) document.getElementById('ecAbonos').innerText = formatter.format(res.abonos || 0);
        
        // Actualizar Footer de Tabla e Impresión
        if (document.getElementById('tfCargos')) document.getElementById('tfCargos').innerText = formatter.format(res.cargos || 0);
        if (document.getElementById('tfAbonos')) document.getElementById('tfAbonos').innerText = formatter.format(res.abonos || 0);
        if (document.getElementById('printDate')) {
            const now = new Date();
            document.getElementById('printDate').innerText = now.toLocaleDateString('es-MX', { day: '2-digit', month: 'long', year: 'numeric' }) + ' ' + now.toLocaleTimeString('es-MX', { hour: '2-digit', minute: '2-digit' });
        }

        // Mostrar/Ocultar botón de liquidar
        const btnL = document.getElementById('btnLiquidarTodo');
        if(btnL) btnL.style.display = currentSaldoTotal > 0 ? 'block' : 'none';

        const sl = document.getElementById('ecSaldo');
        if (sl) {
            sl.innerText = formatter.format(res.saldo || 0);
            const card = document.getElementById('ecSaldoCard');
            if (card) {
                // Estilo dinámico basado en saldo
                if (res.saldo > 0) {
                    if (card.classList.contains('kpi-card')) {
                        card.style.borderColor = "#dc2626";
                        sl.style.color = "#dc2626";
                    }
                } else {
                    if (card.classList.contains('kpi-card')) {
                        card.style.borderColor = "#059669";
                        sl.style.color = "#059669";
                    }
                }
            }
        }
        
        actualizarPieChart(res.cargos || 0, res.abonos || 0);
        actualizarPieChartCotizaciones(res.cotizaciones || 0);

        // Actualizar KPIs de Finanzas Dashboard
        if (typeof window.cargarDashboardKPIs === 'function') {
            window.cargarDashboardKPIs();
        }

        const tbody = document.getElementById('tbodyResumenIngresos');
        if (tbody) {
            let html = '';
            const limit = Math.min((res.historial || []).length, 10);
            for(let i=0; i<limit; i++) {
                const h = res.historial[i];
                const isAbono = h.tipo.toLowerCase().includes('abono');
                const badgeStr = isAbono ? '<span class="badge bg-success bg-opacity-10 text-success border border-success rounded-pill px-3">Pagado</span>' : '<span class="badge bg-warning bg-opacity-10 text-warning border border-warning rounded-pill px-3">Pendiente</span>';
                const rowColorClass = isAbono ? 'tr-ingreso' : 'tr-egreso';
                
                let concepto = h.concepto || '';
                let osExtra = '';
                const matchOS = concepto.match(/\(OS:\s*([^)]+)\)/);
                if (matchOS) {
                    osExtra = matchOS[1];
                    concepto = concepto.replace(/\(OS:\s*[^)]+\)/, '').trim();
                    concepto = `${concepto}<br><small class="text-muted">(OS: ${osExtra})</small>`;
                }
                
                const folioDisplay = h.id_os.toString().includes('TX') ? h.id_os : `OS/2024/${h.id_os.toString().padStart(4,'0')}`;
                
                html += `<tr class="${rowColorClass}">
                    <td class="text-muted">${h.fecha.substring(0, 10)}</td>
                    <td class="fw-bold text-dark">${concepto}</td>
                    <td class="text-muted small">${folioDisplay}</td>
                    <td class="fw-bold" style="color: var(--md-blue-deep);">${h.alias || h.paciente_nombre}</td>
                    <td class="fw-bold text-dark">${formatter.format(h.total)}</td>
                    <td>${badgeStr}</td>
                    <td class="text-center">
                        <button class="btn btn-sm btn-outline-primary shadow-sm rounded-pill" onclick="window.open('../api/ver_recibo.pl?id_os=${h.id_os}', '_blank')" title="Ver Recibo HTML"><i class="bi bi-file-earmark-text"></i></button>
                    </td>
                </tr>`;
            }
            if(limit === 0) html = '';
            tbody.innerHTML = html;
            
            if ($.fn.DataTable) {
                if ($.fn.DataTable.isDataTable('#tablaResumenIngresos')) {
                    $('#tablaResumenIngresos').DataTable().destroy();
                }
                $('#tablaResumenIngresos').DataTable({
                    scrollY: '400px',
                    scrollX: true,
                    scrollCollapse: true,
                    rowGroup: {
                        dataSrc: 2 // Agrupa por la columna 2 (Folio)
                    },
                    columnDefs: [
                        { targets: 2, visible: false } // Ocultar columna de agrupación
                    ],
                    footerCallback: function(row, data, start, end, display) {
                        var api = this.api();
                        var intVal = function(i) {
                            return typeof i === 'string' ? i.replace(/[\$,]/g, '') * 1 : typeof i === 'number' ? i : 0;
                        };
                        var total = api.column(4, { page: 'current' }).data().reduce(function(a, b) {
                            // Extract the number from HTML like <td class="fw-bold...">$1,200.00</td>
                            // DataTables data() might contain raw HTML if rendered via mRender, but here data is HTML string.
                            // Actually, data is an array of strings per column.
                            var val = typeof b === 'string' ? b.replace(/<[^>]*>?/gm, '').replace(/[\$,]/g, '') : b;
                            return intVal(a) + intVal(val);
                        }, 0);
                        var el = document.getElementById('tfootResumenMonto');
                        if(el) el.innerHTML = formatter.format(total);
                    },
                    dom: '<"d-flex flex-wrap align-items-center justify-content-between mb-3"<"export-toolbar"B><"search-box"f>>rt<"d-flex justify-content-between align-items-center mt-3"ip>',
                    buttons: [
                        { extend: 'copy', text: '<i class="bi bi-clipboard me-1"></i> COPIAR', className: 'btn btn-sm btn-export' },
                        { extend: 'excel', text: '<i class="bi bi-file-earmark-spreadsheet me-1"></i> EXCEL', className: 'btn btn-sm btn-export' },
                        { extend: 'pdf', text: '<i class="bi bi-file-earmark-pdf me-1"></i> PDF', className: 'btn btn-sm btn-export' },
                        { extend: 'print', text: '<i class="bi bi-printer me-1"></i> IMPRIMIR', className: 'btn btn-sm btn-export' }
                    ],
                    language: { url: "//cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json" },
                    order: [[0, "desc"]],
                    pageLength: 10,
                    responsive: true,
                    destroy: true
                });
            }
        }

        // Mostrar botón de Cargos y Abonos si hay id_paciente seleccionado
        const btnCargos = document.getElementById('btnCargosAbonos');
        if (btnCargos) {
            if (idPacienteGlobal) {
                btnCargos.href = 'estado_cuenta.pl?id=' + idPacienteGlobal;
                btnCargos.style.display = 'inline-block';
            } else {
                btnCargos.style.display = 'none';
            }
        }

        // Disparar render de gráfica de línea
        if(typeof renderEvolucionIngresosGlobal === 'function') renderEvolucionIngresosGlobal();

        renderHistorial(res.historial || []);
    } catch (e) {
        console.error("Fallo financiero:", e);
    }
}

function actualizarPieChart(cargos, abonos) {
    const canvas = document.getElementById('pieResumenConsolidado');
    if (!canvas) return;
    
    // Update custom HTML legend
    const lc = document.getElementById('legCargos');
    const la = document.getElementById('legAbonos');
    const pv = document.getElementById('pieCenterVal');
    if(lc) lc.innerText = formatter.format(cargos);
    if(la) la.innerText = formatter.format(abonos);
    if(pv) pv.innerText = formatter.format(currentSaldoTotal);

    const ctx = canvas.getContext('2d');
    
    // Metallic Gold (Cargos)
    const gradGold = ctx.createLinearGradient(0, 0, 0, 160);
    gradGold.addColorStop(0, '#FFD700');
    gradGold.addColorStop(0.5, '#FFB300');
    gradGold.addColorStop(1, '#8B7500');

    // Metallic Green (Abonos)
    const gradGreen = ctx.createLinearGradient(0, 0, 0, 160);
    gradGreen.addColorStop(0, '#00FF7F');
    gradGreen.addColorStop(0.5, '#007A3D');
    gradGreen.addColorStop(1, '#003D1F');

    // Bevel Gradient for Border (3D Extrusion illusion)
    const borderGrad = ctx.createLinearGradient(0, 0, 0, 160);
    borderGrad.addColorStop(0, 'rgba(255, 255, 255, 0.85)'); // light top rim
    borderGrad.addColorStop(0.2, 'rgba(255, 255, 255, 0.3)');
    borderGrad.addColorStop(0.8, 'rgba(0, 0, 0, 0.15)');
    borderGrad.addColorStop(1, 'rgba(0, 0, 0, 0.7)'); // dark bottom rim

    const premium3DPlugin = {
        id: 'premium3DPlugin',
        beforeDraw: (chart) => {
            const chartCtx = chart.ctx;
            chartCtx.save();
            // Sombra base suave
            chartCtx.shadowColor = 'rgba(0, 0, 0, 0.4)';
            chartCtx.shadowBlur = 20;
            chartCtx.shadowOffsetX = 0;
            chartCtx.shadowOffsetY = 15;
        },
        afterDraw: (chart) => {
            chart.ctx.restore();
            if (!chart.getDatasetMeta(0).data[0]) return;
            const ctx = chart.ctx;
            const x = chart.chartArea.left + chart.chartArea.width / 2;
            const y = chart.chartArea.top + chart.chartArea.height / 2;
            const outerRadius = chart.getDatasetMeta(0).data[0].outerRadius;
            const innerRadius = chart.getDatasetMeta(0).data[0].innerRadius;
            
            ctx.save();
            
            // 1. Efecto Extrusión/Bisel Exterior (Outer Bevel)
            ctx.beginPath();
            ctx.arc(x, y, outerRadius - 1, 0, Math.PI * 2);
            ctx.lineWidth = 4;
            const outerBevelGrad = ctx.createLinearGradient(x, y - outerRadius, x, y + outerRadius);
            outerBevelGrad.addColorStop(0, 'rgba(255, 255, 255, 0.85)');
            outerBevelGrad.addColorStop(0.2, 'rgba(255, 255, 255, 0)');
            outerBevelGrad.addColorStop(0.8, 'rgba(0, 0, 0, 0)');
            outerBevelGrad.addColorStop(1, 'rgba(0, 0, 0, 0.5)'); 
            ctx.strokeStyle = outerBevelGrad;
            ctx.globalCompositeOperation = 'source-over';
            ctx.stroke();

            // 2. Efecto Extrusión/Bisel Interior (Inner Bevel)
            ctx.beginPath();
            ctx.arc(x, y, innerRadius + 1, 0, Math.PI * 2);
            ctx.lineWidth = 4;
            const innerBevelGrad = ctx.createLinearGradient(x, y - innerRadius, x, y + innerRadius);
            innerBevelGrad.addColorStop(0, 'rgba(0, 0, 0, 0.5)'); 
            innerBevelGrad.addColorStop(0.2, 'rgba(0, 0, 0, 0)');
            innerBevelGrad.addColorStop(0.8, 'rgba(255, 255, 255, 0)');
            innerBevelGrad.addColorStop(1, 'rgba(255, 255, 255, 0.85)'); 
            ctx.strokeStyle = innerBevelGrad;
            ctx.stroke();

            // 3. Brillo Especular Superior (Glossy Highlight)
            ctx.beginPath();
            ctx.arc(x, y, outerRadius, Math.PI, Math.PI * 2);
            ctx.arc(x, y, innerRadius, Math.PI * 2, Math.PI, true);
            ctx.closePath();
            
            const glossTop = ctx.createLinearGradient(x, y - outerRadius, x, y);
            glossTop.addColorStop(0, 'rgba(255, 255, 255, 0.7)'); // Destello fuerte arriba
            glossTop.addColorStop(0.2, 'rgba(255, 255, 255, 0.1)'); // Corte brusco (metálico)
            glossTop.addColorStop(0.3, 'rgba(255, 255, 255, 0)');
            ctx.fillStyle = glossTop;
            ctx.fill();

            // 4. Reflejo Secundario Inferior
            ctx.beginPath();
            ctx.arc(x, y, outerRadius, 0, Math.PI);
            ctx.arc(x, y, innerRadius, Math.PI, 0, true);
            ctx.closePath();
            
            const glossBottom = ctx.createLinearGradient(x, y, x, y + outerRadius);
            glossBottom.addColorStop(0, 'rgba(0, 0, 0, 0)');
            glossBottom.addColorStop(0.7, 'rgba(0, 0, 0, 0.1)');
            glossBottom.addColorStop(1, 'rgba(0, 0, 0, 0.4)');
            ctx.fillStyle = glossBottom;
            ctx.fill();

            ctx.restore();
        }
    };

    if (pieChartInstance) {
        pieChartInstance.data.datasets[0].data = [cargos, abonos];
        pieChartInstance.update();
    } else {
        pieChartInstance = new Chart(ctx, {
            type: 'doughnut',
            plugins: [premium3DPlugin],
            data: {
                labels: ['Cargos', 'Abonos'],
                datasets: [{
                    data: [cargos, abonos],
                    backgroundColor: [gradGold, gradGreen],
                    borderColor: [borderGrad, borderGrad],
                    borderWidth: 4,
                    hoverOffset: 6
                }]
            },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                cutout: '58%',
                layout: { padding: 12 },
                plugins: {
                    legend: { display: false },
                    tooltip: {
                        backgroundColor: 'rgba(10, 42, 102, 0.9)',
                        titleFont: { size: 14, family: "'Plus Jakarta Sans', sans-serif" },
                        bodyFont: { size: 13, weight: 'bold', family: "'Plus Jakarta Sans', sans-serif" },
                        padding: 12,
                        cornerRadius: 8,
                        boxPadding: 6,
                        callbacks: {
                            label: function(context) {
                                return ' ' + context.label + ': ' + formatter.format(context.raw);
                            }
                        }
                    }
                }
            }
        });
    }
}

function actualizarPieChartCotizaciones(cotizaciones) {
    const legCot = document.getElementById('legCotizaciones');
    const pieVal = document.getElementById('pieCenterValCotizaciones');
    if (legCot) legCot.innerText = formatter.format(cotizaciones);
    if (pieVal) pieVal.innerText = formatter.format(cotizaciones);

    const ctx = document.getElementById('pieCotizaciones');
    if (!ctx) return;

    if (pieCotizacionesInstance) {
        pieCotizacionesInstance.data.datasets[0].data = [cotizaciones, cotizaciones === 0 ? 1 : 0];
        pieCotizacionesInstance.update();
    } else {
        pieCotizacionesInstance = new Chart(ctx, {
            type: 'doughnut',
            data: {
                labels: ['Cotizaciones', 'Vacío'],
                datasets: [{
                    data: [cotizaciones, cotizaciones === 0 ? 1 : 0],
                    backgroundColor: [
                        '#F59E0B',
                        '#e2e8f0'
                    ],
                    borderWidth: 0,
                    hoverOffset: 4,
                    cutout: '80%'
                }]
            },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                plugins: {
                    legend: { display: false },
                    tooltip: {
                        callbacks: {
                            label: function(context) {
                                if (context.label === 'Vacío') return 'Sin cotizaciones activas';
                                let val = context.raw || 0;
                                return context.label + ': ' + formatter.format(val);
                            }
                        }
                    }
                }
            }
        });
    }
}

function renderHistorial(historial) {
    // Intentar renderizar en modo Tabla
    const tb = document.getElementById('tbEdoCuenta');
    if (tb) {
        if ($.fn.DataTable && $.fn.DataTable.isDataTable('#dtEdoCuenta')) {
            $('#dtEdoCuenta').DataTable().destroy();
        }
        tb.innerHTML = '';
        historial.forEach(m => {
            const isC = m.tipo === 'Cargo';
            const display_os = m.alias ? m.alias : m.id_os;
            tb.insertAdjacentHTML('beforeend', `
                <tr>
                    <td class="ps-4 small text-primary fw-bold" title="OS: ${m.id_os}">${display_os}</td>
                    <td class="small text-muted fw-bold">${m.fecha}</td>
                    <td><div class="d-flex align-items-center gap-3">
                        <div class="btn btn-sm ${isC?'btn-light text-danger':'btn-light text-success'} rounded-3" style="width:35px; height:35px; display:flex; align-items:center; justify-content:center;">
                            <i class="bi ${isC?'bi-receipt':'bi-cash-coin'}"></i>
                        </div>
                        <span class="fw-bold text-dark small">${m.concepto}</span>
                    </div></td>
                    <td class="text-end fw-black ${isC?'text-danger':''}">${isC ? formatter.format(m.total) : '-'}</td>
                    <td class="text-end fw-black ${!isC?'text-success':''}">${!isC ? formatter.format(m.total) : '-'}</td>
                    <td class="text-center">
                        <div class="d-flex gap-1 justify-content-center">
                            <button onclick="imprimirOS('${m.id_os}')" title="Imprimir Recibo" class="btn btn-sm btn-outline-dark border-0"><i class="bi bi-printer"></i></button>
                            ${isC ? `<button onclick="abrirModalAbonoContextual(${m.total}, '${m.concepto.replace(/'/g, "\\'")}', '${m.id_os}', '${m.alias || ''}')" title="Abonar a este ítem" class="btn btn-sm btn-outline-success border-0"><i class="bi bi-cash-coin"></i></button>` : ''}
                            ${isC ? `<button onclick="abrirModalCargoConOS('${m.id_os}', '${m.alias || ''}')" title="Agregar ítem a esta OS" class="btn btn-sm btn-outline-primary border-0"><i class="bi bi-folder-plus"></i></button>` : ''}
                            <button onclick="prepararEdicion('${m.id_mov}', '${m.concepto.replace(/'/g, "\\'")}', '${m.total}')" class="btn btn-sm btn-outline-secondary border-0"><i class="bi bi-pencil"></i></button>
                            <button onclick="eliminarMovimiento('${m.id_mov}')" class="btn btn-sm btn-outline-danger border-0"><i class="bi bi-trash"></i></button>
                        </div>
                    </td>
                </tr>`);
        });
        
        if (historial.length && $.fn.DataTable) {
            $('#dtEdoCuenta').DataTable({
                scrollY: '400px',
                scrollX: true,
                scrollCollapse: true,
                destroy: true,
                language: { url: "//cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json" },
                order: [[1, "desc"]],
                paging: true,
                info: true,
                searching: true,
                responsive: true
            });
        }
    }

    // Intentar renderizar en modo Bento (Agrupado por OS/Alias)
    const container = document.getElementById('bentoTransactionsContainer');
    if (container) {
        container.innerHTML = historial.length ? '' : '<div class="p-5 text-center text-muted fw-bold small">No se encontraron movimientos registrados.</div>';
        
        const grouped = {};
        historial.forEach(m => {
            const display_os = m.alias ? m.alias : m.id_os;
            if (!grouped[display_os]) grouped[display_os] = [];
            grouped[display_os].push(m);
        });

        Object.keys(grouped).forEach(os_key => {
            const txs = grouped[os_key];
            const real_os = txs[0].id_os;
            const alias = txs[0].alias || '';
            
            let htmlTxs = txs.map(m => {
                const isC = m.tipo === 'Cargo';
                return `
                <div class="d-flex justify-content-between align-items-center p-2 rounded-3 border border-slate-100" style="background: var(--md-white-clinical);">
                    <div class="d-flex align-items-center gap-3">
                        <div class="rounded-circle d-flex align-items-center justify-content-center shadow-sm ${isC?'bg-danger-subtle text-danger':'bg-success-subtle text-success'}" style="width:32px; height:32px;">
                            <i class="bi ${isC?'bi-receipt':'bi-cash-coin'}" style="font-size:1rem;"></i>
                        </div>
                        <div>
                            <p class="mb-0 fw-bold text-dark lh-1" style="font-size: 0.85rem;">${m.concepto}</p>
                            <small class="text-muted" style="font-size: 0.65rem;">${m.fecha}</small>
                        </div>
                    </div>
                    <div class="text-end d-flex align-items-center gap-2">
                        <span class="fw-black ${isC?'text-dark':'text-success'}">${isC?'':'-'}${formatter.format(m.total)}</span>
                        <div class="dropdown">
                            <button class="btn btn-sm btn-link text-muted p-0 ms-1" data-bs-toggle="dropdown"><i class="bi bi-three-dots-vertical"></i></button>
                            <ul class="dropdown-menu dropdown-menu-end shadow-sm border-0" style="border-radius: 12px; font-size: 0.85rem;">
                                ${isC ? `<li><a class="dropdown-item" href="#" onclick="abrirModalAbonoContextual(${m.total}, '${m.concepto.replace(/'/g, "\\'")}', '${m.id_os}', '${m.alias || ''}')"><i class="bi bi-cash-coin me-2 text-success"></i>Abonar</a></li>` : ''}
                                <li><a class="dropdown-item" href="#" onclick="prepararEdicion('${m.id_mov}', '${m.concepto.replace(/'/g, "\\'")}', '${m.total}')"><i class="bi bi-pencil me-2 text-muted"></i>Editar</a></li>
                                <li><hr class="dropdown-divider"></li>
                                <li><a class="dropdown-item text-danger" href="#" onclick="eliminarMovimiento('${m.id_mov}')"><i class="bi bi-trash me-2"></i>Eliminar</a></li>
                            </ul>
                        </div>
                    </div>
                </div>`;
            }).join('');

            container.insertAdjacentHTML('beforeend', `
                <div class="bento-card p-3 border shadow-sm mb-3 animate__animated animate__fadeInUp" style="border-radius:1.5rem;">
                    <div class="d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 mb-3">
                        <span class="badge bg-primary-subtle text-primary border-0 rounded-pill px-3 py-2 fw-bold text-start text-wrap lh-sm" style="font-size:0.8rem; letter-spacing: -0.2px;">
                            <i class="bi bi-folder2-open me-2"></i>${os_key}
                        </span>
                        <div class="d-flex gap-2">
                            <button onclick="imprimirOS('${real_os}')" class="btn btn-sm btn-light border shadow-sm rounded-pill px-3 py-1 fw-bold" style="font-size: 0.75rem;"><i class="bi bi-printer text-dark me-1"></i>Imprimir</button>
                            <button onclick="abrirModalCargoConOS('${real_os}', '${alias}')" class="btn btn-sm btn-primary shadow-sm rounded-pill px-3 py-1 fw-bold" style="font-size: 0.75rem;"><i class="bi bi-cart-plus me-1"></i>Agregar</button>
                        </div>
                    </div>
                    <div class="d-flex flex-column gap-2">
                        ${htmlTxs}
                    </div>
                </div>`);
        });
    }
}

async function cargarCatalogo() {
    try {
        const res = await fetch('../api/estado_cuenta_api.pl', { method: 'POST', body: new URLSearchParams({accion: 'get_catalogo'}), credentials: 'same-origin' });
        const data = await res.json();
        
        if (data.is_universal) {
            const catMap = {};
            const depMap = {};
            (data.catalogo.departamentos || []).forEach(d => depMap[d.id_dep] = d.nombre);
            (data.catalogo.categorias || []).forEach(c => {
                catMap[c.id_cat] = { nombre: c.nombre, depto: depMap[c.id_dep] || '', id_dep: c.id_dep };
            });

            catalogoMaster = [];
            (data.catalogo.items || []).forEach(item => {
                const cat = catMap[item.id_cat] || { nombre: '', depto: '' };
                (item.precios || []).forEach(p => {
                    catalogoMaster.push({
                        id: `U-${p.id_precio}`,
                        id_item: item.id_item,
                        id_precio: p.id_precio,
                        nombre: `${item.concepto} - ${p.tipo_tarifa}`,
                        precio: p.precio_publico,
                        aplica_iva: item.aplica_iva,
                        codigo_sku: item.codigo_sku,
                        categoria: cat.nombre,
                        departamento: cat.depto,
                        id_cat: item.id_cat
                    });
                });
            });
            
            // Inject Productos
            (data.catalogo.productos || []).forEach(prod => {
                catalogoMaster.push({
                    id: `P-${prod.id_prod}`,
                    id_item: prod.id_prod,
                    id_prod: String(prod.id_prod),
                    is_producto: true,
                    cantidad: parseInt(prod.cantidad !== undefined ? prod.cantidad : 0, 10),
                    stock_minimo: parseInt(prod.stock_minimo !== undefined ? prod.stock_minimo : 5, 10),
                    nombre: `${prod.nombre} (${prod.presentacion})`,
                    precio: prod.precio,
                    aplica_iva: 0,
                    codigo_sku: prod.id_prod,
                    categoria: 'Insumos',
                    departamento: 'Farmacia',
                    id_cat: 'PROD_CAT'
                });
            });
            // Populate select filters
            if (data.catalogo.departamentos && data.catalogo.departamentos.length > 0) {
                const selDep = document.getElementById('filtroDepartamento');
                const selCat = document.getElementById('filtroCategoria');
                if (selDep) {
                    selDep.innerHTML = '<option value="">Todos los Departamentos</option>';
                    data.catalogo.departamentos.forEach(d => {
                        selDep.insertAdjacentHTML('beforeend', `<option value="${d.id_dep}">${d.nombre}</option>`);
                    });
                    selDep.onchange = function() {
                        const dep = this.value;
                        if (selCat) {
                            selCat.innerHTML = '<option value="">Todas las Categorías</option>';
                            (data.catalogo.categorias || []).forEach(c => {
                                if (dep === '' || c.id_dep == dep) {
                                    selCat.insertAdjacentHTML('beforeend', `<option value="${c.id_cat}">${c.nombre}</option>`);
                                }
                            });
                            if (dep === '' || dep === 'FARMACIA_DEP') {
                                if (data.catalogo.productos && data.catalogo.productos.length > 0) {
                                    selCat.insertAdjacentHTML('beforeend', `<option value="PROD_CAT">Productos e Insumos Médicos</option>`);
                                }
                            }
                        }
                        filtrarCatalogo();
                    };
                    // Trigger onchange to populate categories initially
                    selDep.onchange();
                }
            }
        } else {
            const servs = (data.servicios || []).map(s => ({ ...s, is_producto: false }));
            const prods = (data.productos || []).map(p => ({
                ...p,
                id: p.id || `P-${p.id_prod}`,
                id_prod: String(p.id_prod || String(p.id || '').replace(/^P-/, '')),
                is_producto: true,
                cantidad: parseInt(p.cantidad !== undefined ? p.cantidad : 0, 10),
                stock_minimo: parseInt(p.stock_minimo !== undefined ? p.stock_minimo : 5, 10)
            }));
            catalogoMaster = [...servs, ...prods];
        }
        
        renderCatalogoGUI();
    } catch(e) {}
}

function renderCatalogoGUI(f = '', depFilter = '', catFilter = '') {
    const tbody = document.getElementById('tablaCatalogo'); if(!tbody) return;
    tbody.innerHTML = '';
    const filtered = catalogoMaster.filter(i => {
        const matchName = (i.nombre||'').toLowerCase().includes(f.toLowerCase());
        let matchCat = true;
        if (catFilter) {
            matchCat = (i.id_cat == catFilter);
        } else if (depFilter) {
            // Check if item's category belongs to this department
            matchCat = (i.id_dep == depFilter) || (depFilter === 'FARMACIA_DEP' && i.id_cat === 'PROD_CAT'); 
        }
        return matchName && matchCat;
    });
    
    let totalCount = 0;
    filtered.slice(0, 50).forEach(it => {
        totalCount++;
        let badgeDepto = it.departamento ? `<br><span class="badge bg-light text-secondary border mt-1" style="font-size:0.65rem;">${it.departamento} > ${it.categoria}</span>` : '';
        let badgeStock = '';
        let isAgotado = false;
        if (it.is_producto) {
            const stockAct = parseInt(it.cantidad !== undefined ? it.cantidad : 0, 10);
            const stockMin = parseInt(it.stock_minimo !== undefined ? it.stock_minimo : 5, 10);
            if (stockAct <= 0) {
                isAgotado = true;
                badgeStock = `<span class="badge bg-danger bg-opacity-10 text-danger border border-danger ms-2" style="font-size:0.65rem;">Agotado (0)</span>`;
            } else if (stockAct <= stockMin) {
                badgeStock = `<span class="badge bg-warning bg-opacity-10 text-warning border border-warning ms-2" style="font-size:0.65rem;">Bajo Stock: ${stockAct} u.</span>`;
            } else {
                badgeStock = `<span class="badge bg-info bg-opacity-10 text-info border border-info ms-2" style="font-size:0.65rem;">Stock: ${stockAct} u.</span>`;
            }
        }
        const rowStyle = isAgotado ? 'cursor:not-allowed; opacity:0.6;' : 'cursor:pointer;';
        const rowClick = isAgotado
            ? `Swal.fire('Producto Agotado', 'El producto no cuenta con existencias disponibles (Stock: 0).', 'error')`
            : `agregarAlCarrito('${it.id}')`;
        tbody.insertAdjacentHTML('beforeend', `
            <tr style="${rowStyle}" onclick="${rowClick}" class="hover-shadow">
                <td class="fw-bold text-dark small" title="${it.nombre}">${it.nombre}${badgeStock}${badgeDepto}</td>
                <td class="text-primary fw-bold text-end small align-middle">${formatter.format(it.precio)}</td>
                <td class="text-center align-middle" style="width: 40px;">
                    <div class="btn btn-sm ${isAgotado ? 'btn-secondary' : 'btn-primary'} rounded-circle shadow-sm d-flex align-items-center justify-content-center" style="width:24px; height:24px; padding:0; border:none;"><i class="bi ${isAgotado ? 'bi-slash-circle' : 'bi-plus'}" style="font-size:1rem;"></i></div>
                </td>
            </tr>`);
    });
    
    if (document.getElementById('totalConceptosBadge')) {
        document.getElementById('totalConceptosBadge').innerText = filtered.length;
    }
}

function filtrarCatalogo() { 
    const f = document.getElementById('buscadorCatalogo') ? document.getElementById('buscadorCatalogo').value : '';
    const dep = document.getElementById('filtroDepartamento') ? document.getElementById('filtroDepartamento').value : '';
    const cat = document.getElementById('filtroCategoria') ? document.getElementById('filtroCategoria').value : '';
    renderCatalogoGUI(f, dep, cat); 
}

function agregarCargoManual() {
    const n = document.getElementById('manual_nombre'), p = document.getElementById('manual_precio');
    if(!n.value || !p.value) return Swal.fire("Aviso", "Indique descripción y precio", "warning");
    const id = 'MAN-'+Date.now();
    carritoApp.push({ id, nombre: n.value, precio: parseFloat(p.value), aplica_iva: 1, cantidad: 1 });
    n.value = ''; p.value = ''; refrescarGUICarrito();
}

function agregarAlCarrito(id) {
    const it = catalogoMaster.find(x => x.id === id); if(!it) return;
    const isProd = !!it.is_producto;
    const stockMax = isProd ? parseInt(it.cantidad !== undefined ? it.cantidad : 0, 10) : null;
    if (isProd && stockMax !== null && stockMax <= 0) {
        return Swal.fire("Producto Agotado", `El producto "${it.nombre}" se encuentra agotado (Stock: 0).`, "error");
    }
    let ex = carritoApp.find(x => x.id === id);
    if(ex) {
        if (isProd && stockMax !== null && (ex.cantidad + 1) > stockMax) {
            return Swal.fire("Stock Insuficiente", `Solo hay ${stockMax} unidad(es) disponible(s) de "${it.nombre}".`, "warning");
        }
        ex.cantidad++;
    } else {
        carritoApp.push({
            ...it,
            id_prod: it.id_prod || '',
            is_producto: isProd ? 1 : 0,
            stock_max: stockMax,
            precio: parseFloat(it.precio),
            aplica_iva: (it.aplica_iva !== undefined) ? (parseInt(it.aplica_iva, 10) ? 1 : 0) : 1,
            cantidad: 1
        });
        if (parseInt(it.aplica_iva, 10) === 1 && document.getElementById('checkFactura')) {
            document.getElementById('checkFactura').checked = true;
        }
    }
    refrescarGUICarrito();
}

function refrescarGUICarrito() {
    const uli = document.getElementById('listaCarrito'); if(!uli) return;
    uli.innerHTML = carritoApp.length === 0 ? '<div class="text-center p-10 text-slate-300 font-bold small">El carrito está vacío.</div>' : '';
    let total = 0;
    let baseGravable = 0;
    carritoApp.forEach((c, i) => {
        const st = c.precio * c.cantidad;
        total += st;
        const grava = (c.aplica_iva === undefined || parseInt(c.aplica_iva, 10) === 1);
        if (grava) baseGravable += st;
        const badgeIva = grava
            ? `<span class="badge ms-1" style="background:#fef3c7; color:#b45309; border:1px solid #fde68a; font-size:0.6rem;">+IVA 16%</span>`
            : `<span class="badge bg-light text-secondary border ms-1" style="font-size:0.6rem;">Exento 0%</span>`;
        uli.insertAdjacentHTML('beforeend', `
            <div class="bg-slate-50 p-3 rounded-2xl border border-slate-100 d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2">
                <div class="lh-sm flex-grow-1">
                    <span class="fw-black text-slate-800 d-block mb-1 text-xs uppercase">${c.nombre}</span>
                    <small class="text-slate-400 fw-bold">${formatter.format(c.precio)} c/u ${badgeIva}</small>
                </div>
                <div class="d-flex align-items-center justify-content-between justify-content-sm-end gap-3 flex-wrap">
                    <div class="d-flex align-items-center gap-2 bg-white rounded-pill px-2 py-1 border shadow-sm">
                        <button class="btn btn-sm btn-light rounded-circle p-1 d-flex align-items-center justify-content-center" style="width: 24px; height: 24px;" onclick="updateCartItemQty(${i}, -1)"><i class="bi bi-dash"></i></button>
                        <span class="fw-bold px-2 text-sm">${c.cantidad}</span>
                        <button class="btn btn-sm btn-light rounded-circle p-1 d-flex align-items-center justify-content-center" style="width: 24px; height: 24px;" onclick="updateCartItemQty(${i}, 1)"><i class="bi bi-plus"></i></button>
                    </div>
                    <div class="d-flex align-items-center gap-2">
                        <span class="fw-black text-primary d-inline-block text-end" style="min-width: 70px;">${formatter.format(st)}</span>
                        <button class="btn btn-sm btn-white text-danger border shadow-sm rounded-xl p-2" onclick="removeCartItem(${i})"><i class="bi bi-trash"></i></button>
                    </div>
                </div>
            </div>`);
    });
    
    const iva = document.getElementById('checkFactura') && document.getElementById('checkFactura').checked ? (baseGravable * 0.16) : 0;
    const tv = document.getElementById('carritoTotal');
    if (tv) tv.innerText = formatter.format(total + iva);
}

function removeCartItem(idx) { carritoApp.splice(idx, 1); refrescarGUICarrito(); }

function updateCartItemQty(idx, delta) {
    const item = carritoApp[idx];
    if (!item) return;
    if (delta > 0 && item.is_producto && item.stock_max !== null && item.stock_max !== undefined) {
        if ((item.cantidad + delta) > item.stock_max) {
            Swal.fire("Stock Insuficiente", `Solo hay ${item.stock_max} unidad(es) disponible(s) de "${item.nombre}".`, "warning");
            return;
        }
    }
    if (item.cantidad + delta <= 0) {
        Swal.fire({
            title: '¿Eliminar ítem?',
            text: "¿Deseas quitar este concepto del cargo?",
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#dc2626',
            cancelButtonColor: '#64748b',
            confirmButtonText: 'Sí, quitar'
        }).then((result) => {
            if (result.isConfirmed) {
                removeCartItem(idx);
            }
        });
    } else {
        item.cantidad += delta;
        refrescarGUICarrito();
    }
}

async function procesarCarrito() {
    if(carritoApp.length === 0) return;
    
    // Si la página invocadora define una función onCarritoCompletado, se le devuelven los items y NO se procesa por AJAX
    if (typeof window.onCarritoCompletado === 'function') {
        const itemsToReturn = JSON.parse(JSON.stringify(carritoApp)); // Clone
        window.onCarritoCompletado(itemsToReturn);
        const m = bootstrap.Modal.getInstance(document.getElementById('modalCargo'));
        if (m) m.hide();
        // Limpiar
        carritoApp = [];
        renderCarrito();
        return;
    }

    const btn = document.getElementById('btnProcesarCargo');
    const oldText = btn.innerHTML;
    btn.disabled = true; btn.innerHTML = '<span class="spinner-border spinner-border-sm"></span> PROCESANDO...';
    
    try {
        const fd = new URLSearchParams();
        fd.append('accion', 'add_cargo');
        fd.append('id_paciente', idPacienteGlobal);
        fd.append('id_medico', idMedicoGlobal);
        fd.append('id_os_manual', windowActiveOS || '');
        const cf = document.getElementById('checkFactura');
        fd.append('aplica_iva', (cf && cf.checked) ? '1' : '0');
        const aliasIn = document.getElementById('alias_os_cargo');
        fd.append('alias', aliasIn ? aliasIn.value : '');
        const apIn = document.querySelector('input[name="aplica_para"]:checked');
        fd.append('aplica_para', apIn ? apIn.value : '');
        fd.append('payload', JSON.stringify(carritoApp));
        const res = await fetch('../api/estado_cuenta_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' });
        const json = await res.json();
        if(json.success) {
            const m = bootstrap.Modal.getInstance(document.getElementById('modalCargo'));
            if (m) m.hide();
            carritoApp = [];
            refrescarGUICarrito();
            await cargarHistorialCuentas();
            await cargarCatalogo();
            let alertaStockHtml = '';
            if (Array.isArray(json.alertas_stock) && json.alertas_stock.length > 0) {
                alertaStockHtml = `<div class="alert alert-warning text-start small mt-3 mb-0"><strong><i class="bi bi-exclamation-triangle-fill me-1"></i>Alerta de Stock:</strong><ul class="mb-0 ps-3">${json.alertas_stock.map(a => `<li>${a}</li>`).join('')}</ul></div>`;
            }
            Swal.fire({
                icon: "success",
                title: "Éxito",
                html: `Cargo registrado correctamente.${alertaStockHtml}`
            });
        } else if (json.error) {
            Swal.fire("Atención", json.error, "error");
        }
    } catch(e) { console.error(e); }
    btn.disabled = false; btn.innerHTML = oldText;
}

async function abrirModalAbono() {
    const modalEl = document.getElementById('modalAbono');
    if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
    document.getElementById('modalAbonoTitle').innerText = 'Registrar Abono Global';
    document.getElementById('montoAbono').value = '';
    document.getElementById('notasAbono').value = '';
    const aliasIn = document.getElementById('alias_os_abono');
    if (aliasIn) {
        aliasIn.value = 'ABONO GLOBAL';
        aliasIn.setAttribute('disabled', 'disabled');
        aliasIn.setAttribute('readonly', 'readonly');
    }
    const m = bootstrap.Modal.getOrCreateInstance(modalEl);
    m.show();
}

function abrirModalAbonoContextual(monto, concepto, id_os, alias) {
    const modalEl = document.getElementById('modalAbono');
    if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
    document.getElementById('modalAbonoTitle').innerHTML = `<i class="bi bi-cash-coin me-2"></i>Liquidar: <span class="text-success">${concepto}</span>`;
    document.getElementById('montoAbono').value = monto;
    document.getElementById('notasAbono').value = `Pago de: ${concepto} (OS: ${id_os})`;
    const aliasIn = document.getElementById('alias_os_abono');
    if (aliasIn) {
        aliasIn.value = alias || id_os;
        aliasIn.setAttribute('disabled', 'disabled');
        aliasIn.setAttribute('readonly', 'readonly');
    }
    const m = bootstrap.Modal.getOrCreateInstance(modalEl);
    m.show();
}

function liquidarSaldoTotal() {
    if(currentSaldoTotal <= 0) return;
    const modalEl = document.getElementById('modalAbono');
    if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
    document.getElementById('modalAbonoTitle').innerHTML = `<i class="bi bi-wallet2 me-2"></i>Liquidaci&oacute;n de Cuenta Total`;
    document.getElementById('montoAbono').value = currentSaldoTotal;
    document.getElementById('notasAbono').value = `Liquidaci&oacute;n total de saldo pendiente.`;
    const m = bootstrap.Modal.getOrCreateInstance(modalEl);
    m.show();
}

function procesarAbono() {
    const val = document.getElementById('montoAbono').value;
    const met = document.getElementById('metodoAbono').value;
    const not = document.getElementById('notasAbono').value;
    
    if(!val || parseFloat(val) <= 0) return Swal.fire("Atención", "Ingrese un monto válido", "warning");

    const fd = new FormData();
    fd.append('accion', 'add_abono');
    fd.append('id_paciente', idPacienteGlobal);
    fd.append('id_medico', idMedicoGlobal);
    fd.append('monto', val);
    fd.append('metodo', met);
    fd.append('notas', not);
    
    const aliasIn = document.getElementById('alias_os_abono');
    fd.append('alias', aliasIn ? aliasIn.value : '');

    fetch('../api/estado_cuenta_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' })
        .then(r => r.json())
        .then(data => {
            if(data.success) {
                Swal.fire("Éxito", "Abono registrado correctamente", "success");
                bootstrap.Modal.getInstance(document.getElementById('modalAbono')).hide();
                cargarHistorialCuentas(); // Refresco inmediato
            }
        });
}

function imprimirEstadoCuenta() {
    const rows = document.querySelectorAll('#tbEdoCuenta tr');
    if(rows.length === 0 || (rows.length === 1 && rows[0].innerText.includes('Sin movimientos'))) {
        window.print(); return;
    }
    
    const osMap = new Map();
    rows.forEach(r => {
        const td = r.querySelector('td.ps-4');
        if(td) {
            const id_os = td.getAttribute('title').replace('OS: ', '').trim();
            const display = td.innerText.trim();
            if(id_os) osMap.set(id_os, display);
        }
    });
    
    if(osMap.size === 0) {
        window.print(); return;
    }
    
    let optionsHtml = `<option value="ALL">🖨️ Historial Completo del Paciente</option>`;
    osMap.forEach((display, id_os) => {
        optionsHtml += `<option value="${id_os}">${display} (${id_os})</option>`;
    });
    
    Swal.fire({
        title: 'Reporte de Estado de Cuenta',
        html: `
            <p class="text-muted small mb-3">Selecciona si deseas imprimir todo el estado de cuenta, o aislar un agrupamiento específico (OS / Alias).</p>
            <select id="sw_print_os" class="form-select form-select-lg rounded-3 shadow-sm border-0 bg-light fw-bold text-dark">
                ${optionsHtml}
            </select>
        `,
        showCancelButton: true,
        confirmButtonText: '<i class="bi bi-printer me-2"></i>Imprimir Reporte',
        confirmButtonColor: '#174975',
        cancelButtonText: 'Cancelar'
    }).then((result) => {
        if(result.isConfirmed) {
            const selection = document.getElementById('sw_print_os').value;
            if(selection === 'ALL') {
                window.print();
            } else {
                imprimirOS(selection);
            }
        }
    });
}

function imprimirOS(id_os) {
    const rows = document.querySelectorAll('#tbEdoCuenta tr');
    let hasMatch = false;
    rows.forEach(r => {
        const td = r.querySelector('td.ps-4');
        if(td) {
            const rowOs = td.getAttribute('title').replace('OS: ', '').trim();
            if(rowOs !== id_os) {
                r.classList.add('d-none-print');
            } else {
                r.classList.remove('d-none-print');
                hasMatch = true;
            }
        }
    });
    
    if(hasMatch) {
        window.print();
    } else {
        Swal.fire("Aviso", "No se encontraron movimientos para imprimir en esta OS.", "info");
    }
    
    rows.forEach(r => r.classList.remove('d-none-print'));
}

function eliminarMovimiento(id) {
    Swal.fire({ title: '¿Eliminar registro?', text: "Esta acción no se puede deshacer.", icon: 'warning', showCancelButton: true, confirmButtonColor: '#dc2626', cancelButtonColor: '#64748b', confirmButtonText: 'Sí, borrar' }).then((result) => {
        if (result.isConfirmed) {
            fetch('../api/estado_cuenta_api.pl', { method: 'POST', body: new URLSearchParams({accion: 'delete_movimiento', id_mov: id}), credentials: 'same-origin' })
            .then(r => r.json()).then(res => { if(res.success) { cargarHistorialCuentas(); Swal.fire("Eliminado", "El registro ha sido borrado", "success"); } });
        }
    });
}

function prepararEdicion(id, concepto, total) {
    Swal.fire({
        title: 'Modificar Registro',
        html: `
            <div class="text-start mb-3"><label class="small fw-bold text-muted uppercase">Concepto</label><input id="sw_concepto" class="form-control rounded-3" value="${concepto}"></div>
            <div class="text-start mb-3"><label class="small fw-bold text-muted uppercase">Monto Final</label><input id="sw_monto" class="form-control rounded-3" type="number" step="0.01" value="${total}"></div>
        `,
        showCancelButton: true, confirmButtonText: 'Actualizar', confirmButtonColor: '#174975',
        preConfirm: () => {
            return { c: document.getElementById('sw_concepto').value, m: document.getElementById('sw_monto').value };
        }
    }).then((r) => {
        if (r.isConfirmed) {
            const fd = new URLSearchParams({ accion: 'update_movimiento', id_mov: id, concepto: r.value.c, monto: r.value.m });
            fetch('../api/estado_cuenta_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' }).then(r => r.json()).then(res => { 
                if(res.success) { cargarHistorialCuentas(); Swal.fire("Actualizado", "Registro modificado con éxito", "success"); } 
            });
        }
    });
}

/** 
 * INTERFAZ DE ACTIVACIÓN DE MODALES
 * Estas funciones son llamadas desde views/estado_cuenta.pl
 */

function abrirModalCargo() {
    windowActiveOS = null;
    const titleEl = document.getElementById('modalCargoTitle');
    if (titleEl) titleEl.innerHTML = '<i class="bi bi-cart-plus me-3"></i>Nueva Orden de Servicio';
    carritoApp = [];
    refrescarGUICarrito();
    const aliasIn = document.getElementById('alias_os_cargo');
    if (aliasIn) {
        aliasIn.value = '';
        aliasIn.removeAttribute('disabled');
        aliasIn.removeAttribute('readonly');
    }
    _initRadioCotizacion();
    const el = document.getElementById('modalCargo');
    if (!el) return console.error("Modal Cargo no encontrado");
    if (el.parentElement !== document.body) {
        document.body.appendChild(el);
    }
    const m = bootstrap.Modal.getOrCreateInstance(el);
    m.show();
}

function abrirModalCargoConOS(id_os, alias) {
    windowActiveOS = id_os;
    const titleEl = document.getElementById('modalCargoTitle');
    if (titleEl) titleEl.innerHTML = `<i class="bi bi-plus-circle-dotted me-3"></i>Agregar a OS: <span class="text-primary">${id_os}</span>`;
    carritoApp = [];
    refrescarGUICarrito();
    const aliasIn = document.getElementById('alias_os_cargo');
    if (aliasIn) {
        aliasIn.value = alias || id_os;
        aliasIn.setAttribute('disabled', 'disabled');
        aliasIn.setAttribute('readonly', 'readonly');
    }
    _initRadioCotizacion();
    const el = document.getElementById('modalCargo');
    if (!el) return console.error("Modal Cargo no encontrado");
    if (el.parentElement !== document.body) {
        document.body.appendChild(el);
    }
    const m = bootstrap.Modal.getOrCreateInstance(el);
    m.show();
}

/**
 * Inicializa el comportamiento del radio "Cotizacion" en el modal de cargo.
 * - Al seleccionar Cotizacion: muestra selector y carga lista desde cotizaciones_api.
 * - Al seleccionar Consulta: oculta el selector y limpia el carrito.
 * Idempotente: usa data-cot-init para no registrar listeners duplicados.
 */
function _initRadioCotizacion() {
    // Resetear radio a Consulta al abrir
    const radConsulta = document.getElementById('aplica_consulta');
    const radCot      = document.getElementById('aplica_cotizacion');
    const panel       = document.getElementById('panelSelCotizacion');
    const sel         = document.getElementById('selectCotizacionCargo');
    if (radConsulta) radConsulta.checked = true;
    if (panel) panel.classList.add('d-none');
    if (sel) sel.value = '';

    // Evitar registrar el listener mas de una vez
    if (radCot && !radCot.dataset.cotInit) {
        radCot.dataset.cotInit = '1';
        radCot.addEventListener('change', function() {
            if (!this.checked) return;
            if (panel) panel.classList.remove('d-none');

            // Delegar carga al modulo cotizaciones_spa.js
            // cotPacienteId es la variable global de cotizaciones_spa.js
            var pid = (typeof cotPacienteId !== 'undefined') ? cotPacienteId : null;
            if (!pid) {
                // Intentar obtenerlo de la URL o del modulo financiero
                pid = (typeof idPacienteGlobal !== 'undefined') ? idPacienteGlobal : null;
            }

            if (pid && typeof window._cargarSelectCotizaciones === 'function') {
                // Sobreescribir cotPacienteId temporalmente si se abre desde estado_cuenta
                if (typeof cotPacienteId !== 'undefined') { cotPacienteId = pid; }
                window._cargarSelectCotizaciones();
            } else if (sel) {
                sel.innerHTML = '<option value="">-- Sin cotizaciones disponibles --</option>';
            }
        });
    }

    if (radConsulta && !radConsulta.dataset.cotInit) {
        radConsulta.dataset.cotInit = '1';
        radConsulta.addEventListener('change', function() {
            if (!this.checked) return;
            if (panel) panel.classList.add('d-none');
            if (sel) sel.value = '';
        });
    }
}

var lineChartInstance = lineChartInstance || null;
function renderEvolucionIngresosGlobal(seriesData) {
    const canvas = document.getElementById("lineEvolucionIngresos");
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    
    if (lineChartInstance) lineChartInstance.destroy();

    const gradGreen = ctx.createLinearGradient(0, 0, 0, 250);
    gradGreen.addColorStop(0, "rgba(16, 185, 129, 0.35)");
    gradGreen.addColorStop(1, "rgba(16, 185, 129, 0.0)");

    const gradRed = ctx.createLinearGradient(0, 0, 0, 250);
    gradRed.addColorStop(0, "rgba(239, 68, 68, 0.25)");
    gradRed.addColorStop(1, "rgba(239, 68, 68, 0.0)");

    const labels = (seriesData && seriesData.labels && seriesData.labels.length) ? seriesData.labels : ["Ene", "Feb", "Mar", "Abr", "May", "Jun"];
    const dataIngresos = (seriesData && seriesData.ingresos) ? seriesData.ingresos : [0, 0, 0, 0, 0, 0];
    const dataGastos = (seriesData && seriesData.gastos) ? seriesData.gastos : [0, 0, 0, 0, 0, 0];

    lineChartInstance = new Chart(ctx, {
        type: "line",
        data: {
            labels: labels,
            datasets: [
                {
                    label: "Ingresos (Cobrado)",
                    data: dataIngresos,
                    borderColor: "#10b981",
                    backgroundColor: gradGreen,
                    borderWidth: 3,
                    pointBackgroundColor: "#fff",
                    pointBorderColor: "#10b981",
                    pointBorderWidth: 2,
                    pointRadius: 4,
                    pointHoverRadius: 6,
                    fill: true,
                    tension: 0.35
                },
                {
                    label: "Gastos (Pagado)",
                    data: dataGastos,
                    borderColor: "#ef4444",
                    backgroundColor: gradRed,
                    borderWidth: 2,
                    borderDash: [4, 4],
                    pointBackgroundColor: "#fff",
                    pointBorderColor: "#ef4444",
                    pointBorderWidth: 2,
                    pointRadius: 3,
                    pointHoverRadius: 5,
                    fill: true,
                    tension: 0.35
                }
            ]
        },
        options: {
            responsive: true,
            maintainAspectRatio: false,
            plugins: {
                legend: {
                    display: true,
                    position: "top",
                    align: "start",
                    labels: {
                        usePointStyle: true,
                        boxWidth: 8,
                        font: { family: "sans-serif", weight: "bold", size: 11 }
                    }
                },
                tooltip: {
                    callbacks: {
                        label: function(context) {
                            let label = context.dataset.label || '';
                            if (label) label += ': ';
                            if (context.parsed.y !== null) {
                                label += formatter.format(context.parsed.y);
                            }
                            return label;
                        }
                    }
                }
            },
            scales: {
                x: { grid: { display: false } },
                y: { 
                    grid: { color: "rgba(0,0,0,0.04)" },
                    ticks: {
                        callback: function(value) {
                            return '$' + (value >= 1000 ? (value/1000) + 'k' : value);
                        }
                    }
                }
            }
        }
    });
}

window.renderCxC = async function() {
    try {
        const tbody = document.getElementById('tbodyCxC');
        if (tbody) tbody.innerHTML = '<tr><td colspan="6" class="text-center text-muted"><div class="spinner-border text-primary spinner-border-sm me-2"></div>Cargando datos...</td></tr>';
        
        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: new URLSearchParams({ action: 'get_cxc' })
        });
        const data = await res.json();
        
        if (data.success && tbody) {
            let html = '';
            data.data.forEach(p => {
                const badge = p.saldo_pendiente > 0 ? '<span class="badge bg-danger bg-opacity-10 text-danger border border-danger rounded-pill px-3">Deuda Activa</span>' : '';
                html += `<tr>
                    <td class="fw-bold" style="color: var(--md-blue-deep);"><i class="bi bi-person-circle me-2 text-muted"></i>${p.nombre}</td>
                    <td class="text-muted small">${p.ultimo_movimiento.substring(0, 10) || 'N/A'}</td>
                    <td class="text-muted">${formatter.format(p.cargos_acumulados)}</td>
                    <td class="text-success">${formatter.format(p.abonos_acumulados)}</td>
                    <td class="fw-bold text-danger">${formatter.format(p.saldo_pendiente)}</td>
                    <td>
                        ${badge}
                        <a href="estado_cuenta.pl?id=${p.id_paciente}" class="btn btn-sm btn-light ms-2 shadow-sm rounded-pill fw-bold text-primary" title="Ir al estado de cuenta">Cobrar <i class="bi bi-arrow-right-short"></i></a>
                    </td>
                </tr>`;
            });
            
            if (data.data.length === 0) {
                html = '';
            }
            
            tbody.innerHTML = html;
            
            // Inicializar DataTable
            if ($.fn.DataTable) {
                if ($.fn.DataTable.isDataTable('#tablaCxC')) {
                    $('#tablaCxC').DataTable().destroy();
                }
                $('#tablaCxC').DataTable({
                    scrollY: '400px',
                    scrollX: true,
                    scrollCollapse: true,
                    footerCallback: function(row, data, start, end, display) {
                        var api = this.api();
                        var intVal = function(i) { return typeof i === 'string' ? i.replace(/<[^>]*>?/gm, '').replace(/[\$,]/g, '') * 1 : typeof i === 'number' ? i : 0; };
                        var cargos = api.column(2, { page: 'current' }).data().reduce(function(a, b) { return intVal(a) + intVal(b); }, 0);
                        var abonos = api.column(3, { page: 'current' }).data().reduce(function(a, b) { return intVal(a) + intVal(b); }, 0);
                        var saldo = api.column(4, { page: 'current' }).data().reduce(function(a, b) { return intVal(a) + intVal(b); }, 0);
                        var eC = document.getElementById('tfootCxCCargos'); if(eC) eC.innerHTML = formatter.format(cargos);
                        var eA = document.getElementById('tfootCxCAbonos'); if(eA) eA.innerHTML = formatter.format(abonos);
                        var eS = document.getElementById('tfootCxCSaldo'); if(eS) eS.innerHTML = formatter.format(saldo);
                    },
                    dom: '<"d-flex flex-wrap align-items-center justify-content-between mb-3"<"export-toolbar"B><"search-box"f>>rt<"d-flex justify-content-between align-items-center mt-3"ip>',
                    buttons: [
                        { extend: 'copy', text: '<i class="bi bi-clipboard me-1"></i> COPIAR', className: 'btn btn-sm btn-export' },
                        { extend: 'excel', text: '<i class="bi bi-file-earmark-spreadsheet me-1"></i> EXCEL', className: 'btn btn-sm btn-export' },
                        { extend: 'pdf', text: '<i class="bi bi-file-earmark-pdf me-1"></i> PDF', className: 'btn btn-sm btn-export' },
                        { extend: 'print', text: '<i class="bi bi-printer me-1"></i> IMPRIMIR', className: 'btn btn-sm btn-export' }
                    ],
                    language: { url: "//cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json" },
                    order: [[4, "desc"]], // Ordenar por saldo pendiente mayor a menor
                    pageLength: 10,
                    responsive: true,
                    destroy: true
                });
            }
        }
    } catch (error) {
        console.error("Error cargando CxC", error);
        const tbody = document.getElementById('tbodyCxC');
        if (tbody) tbody.innerHTML = '<tr><td colspan="6" class="text-center text-danger py-4">Error al cargar cuentas por cobrar.</td></tr>';
    }
}

window.renderCxcEstado = async function() {
    try {
        if ($.fn.DataTable) {
            if ($.fn.DataTable.isDataTable('#dtPublicosCxC')) {
                $('#dtPublicosCxC').DataTable().destroy();
            }
            
            const dtConfig = {
                language: { url: '//cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
                dom: '<"d-flex flex-wrap align-items-center justify-content-between mb-3"<"export-toolbar"B><"search-box"f>>rt<"d-flex justify-content-between align-items-center mt-3"ip>',
                buttons: [
                    { extend: 'copy', text: '<i class="bi bi-clipboard me-1"></i> COPIAR', className: 'btn btn-sm btn-export' },
                    { extend: 'excel', text: '<i class="bi bi-file-earmark-spreadsheet me-1"></i> EXCEL', className: 'btn btn-sm btn-export' },
                    { extend: 'pdf', text: '<i class="bi bi-file-earmark-pdf me-1"></i> PDF', className: 'btn btn-sm btn-export' },
                    { extend: 'print', text: '<i class="bi bi-printer me-1"></i> IMPRIMIR', className: 'btn btn-sm btn-export' }
                ],
                pageLength: 10,
                lengthChange: false,
                ajax: '../api/get_recibos_caja_api.pl?tipo=publicos',
                footerCallback: function(row, data, start, end, display) {
                    var api = this.api();
                    var intVal = function(i) {
                        return typeof i === 'string' ? i.replace(/[\\$,]/g, '') * 1 : typeof i === 'number' ? i : 0;
                    };
                    var total = api.column(6, { page: 'current' }).data().reduce(function(a, b) {
                        return intVal(a) + intVal(b);
                    }, 0);
                    $(api.column(6).footer()).html('$' + total.toLocaleString('en-US', {minimumFractionDigits: 2, maximumFractionDigits: 2}));
                },
                drawCallback: function(settings) {
                    let totalVal = 0;
                    if(settings.json && settings.json.data) {
                        settings.json.data.forEach(function(row) {
                            let valStr = row[6] || '0';
                            valStr = valStr.replace(/[\\$,]/g, '');
                            totalVal += parseFloat(valStr) || 0;
                        });
                    }
                }
            };
            $('#dtPublicosCxC').DataTable(dtConfig);
        }
    } catch (error) {
        console.error("Error cargando CxC Estado", error);
    }
}


// --- Módulo Gastos ---
var catGastos = catGastos || [], subcatGastos = subcatGastos || [], subcat3Gastos = subcat3Gastos || [];
var categoriasGastosCargadas = categoriasGastosCargadas || false;

async function cargarCategoriasGastos(force = false) {
    if (categoriasGastosCargadas && !force) return;
    try {
        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: new URLSearchParams({ action: 'get_categorias_gastos' })
        });
        
        let data;
        try {
            data = await res.clone().json();
        } catch(e) {
            const rawText = await res.text();
            console.error("GET CATEGORIAS FAILED TO PARSE JSON. RAW RESPONSE:", rawText);
            throw e;
        }
        
        if (data.success) {
            catGastos = data.categorias;
            subcatGastos = data.subcategorias;
            subcat3Gastos = data.subcategorias3;
            window.catGastos = catGastos;
            window.subcatGastos = subcatGastos;
            window.subcat3Gastos = subcat3Gastos;
            categoriasGastosCargadas = true;
            
            const catSelect = document.getElementById('cat_gasto');
            if (catSelect) {
                catSelect.innerHTML = '<option value="">Sin Categoría</option>';
                catGastos.forEach(c => {
                    catSelect.innerHTML += `<option value="${c.id}">${c.nombre}</option>`;
                });
            }

            const filtroCatSelect = document.getElementById('filtro_cat_gasto');
            if (filtroCatSelect) {
                const currentVal = filtroCatSelect.value;
                filtroCatSelect.innerHTML = '<option value="">Todas las Categorías</option>';
                catGastos.forEach(c => {
                    filtroCatSelect.innerHTML += `<option value="${c.id}">${c.nombre}</option>`;
                });
                if (currentVal) filtroCatSelect.value = currentVal;
            }
        } else {
            if (data.message === 'Sesión expirada') {
                window.location.reload();
            }
        }
    } catch (e) { console.error("Error cargando categorías de gastos", e); }
}

window.alCambiarFiltroCategoriaGasto = function() {
    const catSelect = document.getElementById('filtro_cat_gasto');
    const wrapSubcat = document.getElementById('wrap_filtro_subcat_gasto');
    const subcatSelect = document.getElementById('filtro_subcat_gasto');
    const badgeSinSub = document.getElementById('badge_sin_subcat_gasto');
    if (!catSelect || !subcatSelect) return;

    const idCat = catSelect.value;
    subcatSelect.innerHTML = '<option value="">Todas las Subcategorías</option>';

    if (!idCat) {
        // Estado inicial o sin categoría seleccionada: el selector subcategoría debe ser hidden
        if (wrapSubcat) {
            wrapSubcat.classList.add('d-none');
            wrapSubcat.style.display = 'none';
        }
        subcatSelect.value = '';
        renderGastos();
        return;
    }

    // Se ha seleccionado una categoría: hacer visible el contenedor wrap
    if (wrapSubcat) {
        wrapSubcat.classList.remove('d-none');
        wrapSubcat.style.display = '';
    }

    const arrSub = window.subcatGastos || subcatGastos || [];
    const filtradas = arrSub.filter(s => String(s.id_cat) === String(idCat));
    if (filtradas.length > 0) {
        // Existe relación: mostrar selector y ocultar leyenda
        subcatSelect.classList.remove('d-none');
        subcatSelect.style.display = '';
        if (badgeSinSub) {
            badgeSinSub.classList.add('d-none');
            badgeSinSub.style.display = 'none';
        }
        filtradas.forEach(s => {
            const opt = document.createElement('option');
            opt.value = s.id;
            opt.textContent = s.nombre;
            subcatSelect.appendChild(opt);
        });
    } else {
        // NO existe relación: selector no debe ser visible y en su lugar mostrar leyenda "Sin Subcategorias"
        subcatSelect.classList.add('d-none');
        subcatSelect.style.display = 'none';
        subcatSelect.value = '';
        if (badgeSinSub) {
            badgeSinSub.classList.remove('d-none');
            badgeSinSub.style.display = 'inline-flex';
        }
    }
    renderGastos();
};

window.filtrarSubcategorias = function(skipModalidadCheck) {
    const idCat = document.getElementById('cat_gasto').value;
    const subcatSelect = document.getElementById('subcat_gasto');
    const subcat3Select = document.getElementById('subcat3_gasto');
    const colSub = document.getElementById('col_subcat_gasto');
    const colSub3 = document.getElementById('col_subcat3_gasto');
    
    subcatSelect.innerHTML = '<option value="">Seleccione...</option>';
    subcat3Select.innerHTML = '<option value="">Seleccione...</option>';
    
    if (!idCat) {
        colSub.style.display = 'none';
        colSub3.style.display = 'none';
        return;
    }
    
    const filtradas = subcatGastos.filter(s => String(s.id_cat) === String(idCat));
    if (filtradas.length > 0) {
        colSub.style.display = 'block';
        filtradas.forEach(s => {
            subcatSelect.innerHTML += `<option value="${s.id}">${s.nombre}</option>`;
        });
        subcatSelect.innerHTML += `<option value="0">Ninguna</option>`;
    } else {
        colSub.style.display = 'none';
        subcatSelect.value = '';
    }
    colSub3.style.display = 'none';
    if (!skipModalidadCheck) verificarCategoriaHonorarios();
}

let catalogoMedicosCache = [];
let catalogoEspecialidadesCache = [];
let recibosDisponiblesCache = [];
let recibosControlDisponiblesCache = [];
let modalidadGastoActiva = 'estandar'; // 'estandar' | 'honorarios' | 'reembolso_control'
let honorarioCatalogoActivoMeta = null;

function esNombreCategoriaHonorarios(catText) {
    return /honorarios/i.test(catText || '') ||
           /consultas?\s*especialidad/i.test(catText || '') ||
           /consultas?\s*generales?/i.test(catText || '');
}

function esNombreCategoriaReembolsoControl(catText) {
    return /re{1,2}mbolso.*control/i.test(catText || '') ||
           /devoluci[oó]n.*control/i.test(catText || '');
}

function esAdminModalGasto() {
    const mg = document.getElementById('modalGasto');
    return mg && mg.dataset.esAdmin === '1';
}

window.onOrigenGastoChange = function() {
    const sel = document.getElementById('origen_gasto');
    const alerta = document.getElementById('alertaOrigenNoFisico');
    if (!sel || !alerta) return;
    const txt = (sel.selectedIndex >= 0 ? (sel.options[sel.selectedIndex].text || '') : '').toLowerCase();
    const esNoFisico = /administraci[oó]n|administracion|transferencia|tarjeta|banco|cheque/.test(txt);
    alerta.classList.toggle('d-none', !esNoFisico);
};

window.verificarCategoriaHonorarios = async function(preselectedEspe, preselectedMed, preselectedRecibos, excludeIdGasto) {
    const catSelect = document.getElementById('cat_gasto');
    const contHon = document.getElementById('contenedor_honorarios_medicos');
    const contCtrl = document.getElementById('contenedor_reembolso_control');
    const lblProv = document.getElementById('lbl_proveedor_gasto');
    if (!contHon && !contCtrl) return;
    
    let catText = '';
    let catVal = catSelect ? catSelect.value : '';
    if (catSelect && catSelect.selectedIndex >= 0) {
        catText = catSelect.options[catSelect.selectedIndex].text || '';
    }
    if (!catText && catVal && typeof catGastos !== 'undefined') {
        const cObj = catGastos.find(c => String(c.id) === String(catVal));
        if (cObj) catText = cObj.nombre || '';
    }
    
    const esReembolsoCtrl = esNombreCategoriaReembolsoControl(catText);
    const esHonorarios = !esReembolsoCtrl && esNombreCategoriaHonorarios(catText);
    const esAdmin = esAdminModalGasto();

    if (esReembolsoCtrl) {
        modalidadGastoActiva = 'reembolso_control';
        if (contHon) contHon.style.display = 'none';
        limpiarCamposHonorarios();
        if (contCtrl) contCtrl.style.display = 'block';
        if (lblProv) lblProv.textContent = 'Paciente / Beneficiario';
        const wrapExc = document.getElementById('wrapExcepcionControl');
        if (wrapExc) wrapExc.classList.toggle('d-none', !esAdmin);
        await cargarRecibosDepositoControl(preselectedRecibos, excludeIdGasto);
    } else if (esHonorarios) {
        modalidadGastoActiva = 'honorarios';
        if (contCtrl) contCtrl.style.display = 'none';
        limpiarCamposReembolsoControl();
        if (contHon) contHon.style.display = 'block';
        if (lblProv) lblProv.textContent = 'Médico / Beneficiario';
        const wrapExc = document.getElementById('wrapExcepcionHonorarios');
        if (wrapExc) wrapExc.classList.toggle('d-none', !esAdmin);
        await cargarMedicosYEspecialidades(preselectedEspe, preselectedMed, preselectedRecibos, excludeIdGasto);
    } else {
        modalidadGastoActiva = 'estandar';
        if (contHon) contHon.style.display = 'none';
        if (contCtrl) contCtrl.style.display = 'none';
        if (lblProv) lblProv.textContent = 'Proveedor';
        limpiarCamposHonorarios();
        limpiarCamposReembolsoControl();
    }
};

function restaurarCampoProveedorGasto(visible) {
    const iptProv = document.getElementById('proveedor_gasto');
    const badgeVar = document.getElementById('badgeProveedorVarios');
    if (iptProv) {
        iptProv.classList.toggle('d-none', !visible);
        if (visible) {
            iptProv.setAttribute('required', 'required');
        } else {
            iptProv.removeAttribute('required');
        }
    }
    if (badgeVar) badgeVar.classList.toggle('d-none', !!visible);
}

window.limpiarFormularioGasto = function() {
    const form = document.getElementById('formGasto');
    if (form) form.reset();
    const idG = document.getElementById('id_gasto');
    if (idG) idG.value = '';
    const titleEl = document.getElementById('modalGastoTitleText');
    if (titleEl) titleEl.textContent = 'Registrar Gasto';

    const tzoffset = (new Date()).getTimezoneOffset() * 60000;
    const fEl = document.getElementById('fecha_gasto');
    if (fEl) fEl.value = (new Date(Date.now() - tzoffset)).toISOString().split('T')[0];

    const colSub = document.getElementById('col_subcat_gasto');
    const colSub3 = document.getElementById('col_subcat3_gasto');
    if (colSub) colSub.style.display = 'none';
    if (colSub3) colSub3.style.display = 'none';

    const contHon = document.getElementById('contenedor_honorarios_medicos');
    const contCtrl = document.getElementById('contenedor_reembolso_control');
    if (contHon) contHon.style.display = 'none';
    if (contCtrl) contCtrl.style.display = 'none';

    modalidadGastoActiva = 'estandar';
    const lblProv = document.getElementById('lbl_proveedor_gasto');
    if (lblProv) lblProv.textContent = 'Proveedor';
    restaurarCampoProveedorGasto(true);
    limpiarCamposHonorarios();
    limpiarCamposReembolsoControl();

    const hidRec = document.getElementById('recibos_asociados_gasto');
    if (hidRec) hidRec.value = '';
    const iptMonto = document.getElementById('monto_gasto');
    if (iptMonto) {
        iptMonto.classList.remove('gasto-monto-parcial');
        iptMonto.dataset.autoFilled = 'false';
    }
    const badgePar = document.getElementById('badgeMontoParcial');
    if (badgePar) badgePar.classList.add('d-none');

    onOrigenGastoChange();
};

function limpiarCamposHonorarios() {
    const esp = document.getElementById('especialidad_gasto');
    if (esp) esp.innerHTML = '<option value="">-- Selecciona Especialidad --</option>';
    const med = document.getElementById('medico_gasto');
    if (med) med.innerHTML = '<option value="">-- Selecciona Médico --</option>';
    const rec = document.getElementById('recibos_asociados_gasto');
    if (rec && modalidadGastoActiva !== 'reembolso_control') rec.value = '';
    const badge = document.getElementById('badge_recibos_count');
    if (badge) badge.textContent = '0 seleccionados';
    const txt = document.getElementById('txtBtnRecibos');
    if (txt) txt.textContent = '-- Selecciona recibos para liquidar --';
    const menu = document.getElementById('menuRecibosCheckboxes');
    if (menu) menu.innerHTML = '<div class="text-muted text-center py-2 small" id="recibos_placeholder">Selecciona un médico tratante para cargar sus recibos.</div>';
    const wrapSel = document.getElementById('wrapSelectorRecibosHonorarios');
    if (wrapSel) wrapSel.classList.add('d-none');
    const avisoEmpty = document.getElementById('avisoSinRecibosMedico');
    if (avisoEmpty) avisoEmpty.classList.add('d-none');
    const iptBus = document.getElementById('iptBuscarFolioHon');
    if (iptBus) iptBus.value = '';
    const panelCat = document.getElementById('panelHonorarioCatalogo');
    if (panelCat) panelCat.classList.add('d-none');
    const resHon = document.getElementById('resumenHonorariosModal');
    if (resHon) resHon.classList.add('d-none');
    const chkExc = document.getElementById('chkExcepcionHonorarios');
    if (chkExc) chkExc.checked = false;
    const chkAct = document.getElementById('chkActualizarCatalogoHonorario');
    if (chkAct) chkAct.checked = false;
    honorarioCatalogoActivoMeta = null;
}

function limpiarCamposReembolsoControl() {
    const rec = document.getElementById('recibos_asociados_gasto');
    if (rec && modalidadGastoActiva !== 'honorarios') rec.value = '';
    const badge = document.getElementById('badge_recibos_control_count');
    if (badge) badge.textContent = '0 seleccionados';
    const txt = document.getElementById('txtBtnRecibosControl');
    if (txt) txt.textContent = '-- Selecciona recibo(s) de depósito pendiente --';
    const menu = document.getElementById('menuRecibosControlCheckboxes');
    if (menu) menu.innerHTML = '<div class="text-muted text-center py-2 small">Cargando depósitos en custodia...</div>';
    const resCtrl = document.getElementById('resumenControlModal');
    if (resCtrl) resCtrl.classList.add('d-none');
    const alertMp = document.getElementById('alertaMetodoPagoControl');
    if (alertMp) alertMp.classList.add('d-none');
    const iptF = document.getElementById('iptFiltroRecibosControl');
    if (iptF) iptF.value = '';
    const chkExc = document.getElementById('chkExcepcionControl');
    if (chkExc) chkExc.checked = false;
    restaurarCampoProveedorGasto(true);
}

async function cargarMedicosYEspecialidades(preselectedEspe, preselectedMed, preselectedRecibos, excludeIdGasto) {
    if (catalogoMedicosCache.length === 0 || catalogoEspecialidadesCache.length === 0) {
        try {
            const res = await fetch('../api/finanzas_api.pl', {
                method: 'POST',
                headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                body: new URLSearchParams({ action: 'get_medicos_especialidades' })
            }).then(r => r.json());
            
            if (res.success) {
                catalogoEspecialidadesCache = res.especialidades || [];
                catalogoMedicosCache = res.medicos || [];
            }
        } catch (e) {
            console.error("Error al cargar médicos y especialidades:", e);
        }
    }
    poblarEspecialidadesGasto(preselectedEspe, preselectedMed, preselectedRecibos, excludeIdGasto);
}

function poblarEspecialidadesGasto(preselectedEspe, preselectedMed, preselectedRecibos, excludeIdGasto) {
    const selEspe = document.getElementById('especialidad_gasto');
    if (!selEspe) return;
    
    let html = '<option value="">-- Selecciona Especialidad --</option>';
    catalogoEspecialidadesCache.forEach(e => {
        let isSel = (preselectedEspe && (String(e.id) === String(preselectedEspe) || e.nombre.toUpperCase() === String(preselectedEspe).toUpperCase())) ? 'selected' : '';
        html += `<option value="${e.id}" ${isSel}>${e.nombre}</option>`;
    });
    selEspe.innerHTML = html;
    
    onEspecialidadGastoChange(preselectedMed, preselectedRecibos, excludeIdGasto);
}

window.onEspecialidadGastoChange = function(preselectedMed, preselectedRecibos, excludeIdGasto) {
    const selEspe = document.getElementById('especialidad_gasto');
    const selMed = document.getElementById('medico_gasto');
    if (!selMed) return;
    
    const idEspe = selEspe ? selEspe.value : '';
    let medicosFiltrados = catalogoMedicosCache;
    if (idEspe) {
        medicosFiltrados = catalogoMedicosCache.filter(m => !m.id_especialidad || String(m.id_especialidad) === String(idEspe));
    }
    
    let html = '<option value="">-- Selecciona Médico --</option>';
    const seenNombres = new Set();
    medicosFiltrados.forEach(m => {
        const norm = (m.nombre || '').trim().toUpperCase();
        if (!norm || seenNombres.has(norm)) return;
        seenNombres.add(norm);
        let isSel = (preselectedMed && (String(m.id) === String(preselectedMed) || norm === String(preselectedMed).toUpperCase())) ? 'selected' : '';
        html += `<option value="${m.id}" ${isSel}>${m.nombre}</option>`;
    });
    selMed.innerHTML = html;
    
    if (preselectedMed) {
        onMedicoGastoChange(preselectedRecibos, excludeIdGasto);
    }
};

window.onMedicoGastoChange = async function(preselectedRecibos, excludeIdGasto) {
    const selMed = document.getElementById('medico_gasto');
    if (!selMed) return;
    
    const idMed = selMed.value;
    const opt = (selMed.selectedIndex >= 0) ? selMed.options[selMed.selectedIndex] : null;
    const nomMed = (opt && opt.value) ? opt.text.trim() : '';
    const exclId = excludeIdGasto || document.getElementById('id_gasto')?.value || '';
    
    if (nomMed) {
        const iptProv = document.getElementById('proveedor_gasto');
        if (iptProv) iptProv.value = nomMed;
        
        const iptConc = document.getElementById('concepto_gasto');
        if (iptConc && (!iptConc.value || iptConc.value.startsWith('Honorarios Médicos'))) {
            iptConc.value = `Honorarios Médicos - ${nomMed}`;
        }
        
        await cargarRecibosDeMedico(idMed, nomMed, preselectedRecibos, exclId);
    } else {
        const wrapSel = document.getElementById('wrapSelectorRecibosHonorarios');
        if (wrapSel) wrapSel.classList.add('d-none');
        const avisoEmpty = document.getElementById('avisoSinRecibosMedico');
        if (avisoEmpty) avisoEmpty.classList.add('d-none');
        const menu = document.getElementById('menuRecibosCheckboxes');
        if (menu) menu.innerHTML = '<div class="text-muted text-center py-2 small">Selecciona un médico tratante para cargar sus recibos.</div>';
        const badge = document.getElementById('badge_recibos_count');
        if (badge) badge.textContent = '0 seleccionados';
        const txt = document.getElementById('txtBtnRecibos');
        if (txt) txt.textContent = '-- Selecciona recibos para liquidar --';
        const hid = document.getElementById('recibos_asociados_gasto');
        if (hid) hid.value = '';
        actualizarResumenImagen4Modal();
    }
};

function renderItemCheckboxHonorarios(r, isChecked) {
    const montoFmt = new Intl.NumberFormat('es-MX', { style: 'currency', currency: 'MXN' }).format(r.monto || 0);
    const honVal = parseFloat(r.honorario_catalogo) || 0;
    const honFmt = new Intl.NumberFormat('es-MX', { style: 'currency', currency: 'MXN' }).format(honVal);
    const isLiq = (r.estatus_liquidacion === 'LIQUIDADO') && !isChecked;
    const isZeroHist = (r.estatus_liquidacion === 'REGISTRADO_CERO');
    let badgeStatus = '';
    if (isLiq) {
        badgeStatus = `<span class="gasto-pill-soft gasto-pill-muted ms-1">LIQUIDADO ${r.egreso_vinculado || ''}</span>`;
    } else if (isZeroHist) {
        badgeStatus = `<span class="gasto-pill-soft gasto-pill-amber ms-1">Previo $0 (${r.egreso_vinculado || ''})</span>`;
    }
    const badgeHon = honVal > 0
        ? `<span class="gasto-pill-soft gasto-pill-green ms-1">Hon. Cat: ${honFmt}</span>`
        : `<span class="gasto-pill-soft gasto-pill-amber ms-1">Sin Hon. Catálogo</span>`;

    return `
    <div class="gasto-recibo-item ${isLiq ? 'is-disabled' : ''}">
        <input class="form-check-input gasto-recibo-check chk-recibo" type="checkbox"
            value="${r.folio}" id="chk_rec_${r.id_recibo}"
            data-monto="${r.monto || 0}"
            data-folio="${r.folio}"
            data-honorario="${honVal}"
            data-id-item="${r.id_item || ''}"
            data-tipo-tarifa="${r.tipo_tarifa || 'ESTANDAR'}"
            data-concepto-cat="${(r.concepto_catalogo || r.concepto || '').replace(/"/g, '&quot;')}"
            data-es-consultas="${r.es_depto_consultas ? '1' : '0'}"
            data-precio-pub="${r.precio_publico_catalogo || r.monto || 0}"
            ${isChecked ? 'checked' : ''}
            ${isLiq ? 'disabled' : ''}
            onchange="onToggleReciboGasto()">
        <label class="gasto-recibo-body" for="chk_rec_${r.id_recibo}">
            <div class="d-flex justify-content-between align-items-center flex-wrap gap-1">
                <span><span class="gasto-recibo-folio">Folio #${r.folio}</span>${badgeStatus}</span>
                <span><span class="gasto-recibo-monto">${montoFmt}</span>${badgeHon}</span>
            </div>
            <div class="gasto-recibo-meta">
                <span class="me-2"><i class="bi bi-calendar3 me-1 text-muted"></i>${r.fecha || ''}</span>
                <span><i class="bi bi-person me-1 text-muted"></i>${r.paciente || ''}</span>
            </div>
            <div class="text-truncate gasto-recibo-concepto" title="${(r.concepto || '').replace(/"/g, '&quot;')}">
                <i class="bi bi-card-text me-1"></i>${r.concepto || ''}
            </div>
        </label>
    </div>`;
}

window.seleccionarTodosRecibosHonorarios = function(marcar) {
    document.querySelectorAll('#menuRecibosCheckboxes .chk-recibo:not(:disabled)').forEach(cb => {
        cb.checked = !!marcar;
    });
    onToggleReciboGasto();
};

async function cargarRecibosDeMedico(idMed, nomMed, preselectedRecibos, excludeIdGasto) {
    const menu = document.getElementById('menuRecibosCheckboxes');
    const wrapSel = document.getElementById('wrapSelectorRecibosHonorarios');
    const avisoEmpty = document.getElementById('avisoSinRecibosMedico');
    if (!menu) return;
    
    if (avisoEmpty) avisoEmpty.classList.add('d-none');
    menu.innerHTML = '<div class="text-center py-2 text-muted small"><div class="spinner-border spinner-border-sm me-1 text-warning"></div> Cargando recibos...</div>';
    
    try {
        const bodyParams = {
            action: 'get_recibos_medico',
            id_medico: idMed,
            nombre_medico: nomMed
        };
        if (excludeIdGasto) bodyParams.exclude_id_gasto = excludeIdGasto;

        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams(bodyParams)
        }).then(r => r.json());
        
        recibosDisponiblesCache = (res.success && res.data) ? res.data : [];
        
        let preSet = new Set();
        if (preselectedRecibos) {
            preselectedRecibos.split(',').forEach(f => { if (f.trim()) preSet.add(f.trim()); });
        }

        if (recibosDisponiblesCache.length === 0) {
            if (wrapSel) wrapSel.classList.add('d-none');
            if (avisoEmpty) avisoEmpty.classList.remove('d-none');
            menu.innerHTML = '';
            onToggleReciboGasto(true);
            return;
        }
        
        if (wrapSel) wrapSel.classList.remove('d-none');
        if (avisoEmpty) avisoEmpty.classList.add('d-none');

        let html = `
        <div class="gasto-recibo-toolbar">
            <span>${recibosDisponiblesCache.length} recibo(s) disponible(s)</span>
            <span>
                <button type="button" class="text-success" onclick="seleccionarTodosRecibosHonorarios(true)">Todos</button>
                <span class="text-muted">|</span>
                <button type="button" class="text-danger" onclick="seleccionarTodosRecibosHonorarios(false)">Ninguno</button>
            </span>
        </div>`;
        recibosDisponiblesCache.forEach(r => {
            html += renderItemCheckboxHonorarios(r, preSet.has(String(r.folio)));
        });
        menu.innerHTML = html;
        onToggleReciboGasto(true);
    } catch (e) {
        console.error("Error al cargar recibos del médico:", e);
        if (wrapSel) wrapSel.classList.add('d-none');
        menu.innerHTML = '<div class="text-danger text-center py-2 small">Error al conectar con los recibos.</div>';
    }
}

window.adjuntarReciboPorFolioHonorarios = async function() {
    const ipt = document.getElementById('iptBuscarFolioHon');
    const folio = ipt ? ipt.value.trim().replace(/^#/, '') : '';
    if (!folio) {
        Swal.fire('Atención', 'Ingrese un número de folio para buscar y adjuntar.', 'warning');
        return;
    }
    const existingCb = document.querySelector(`#menuRecibosCheckboxes .chk-recibo[data-folio="${folio}"]`);
    if (existingCb) {
        if (existingCb.disabled) {
            Swal.fire('Bloqueado', `El recibo #${folio} ya fue liquidado en un egreso anterior.`, 'warning');
            return;
        }
        existingCb.checked = true;
        const wrapSel = document.getElementById('wrapSelectorRecibosHonorarios');
        if (wrapSel) wrapSel.classList.remove('d-none');
        const avisoEmpty = document.getElementById('avisoSinRecibosMedico');
        if (avisoEmpty) avisoEmpty.classList.add('d-none');
        onToggleReciboGasto();
        if (ipt) ipt.value = '';
        return;
    }
    try {
        const bodyParams = { action: 'buscar_recibo_por_folio', folio: folio };
        const exclId = document.getElementById('id_gasto')?.value || '';
        if (exclId) bodyParams.exclude_id_gasto = exclId;

        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams(bodyParams)
        }).then(r => r.json());

        if (!res.success || !res.data) {
            Swal.fire('No encontrado', res.message || `No se encontró el recibo #${folio}.`, 'warning');
            return;
        }
        const r = res.data;
        if (r.estatus_liquidacion === 'LIQUIDADO') {
            Swal.fire('Recibo ya liquidado', `El folio #${r.folio} ya está amparado en ${r.egreso_vinculado}.`, 'warning');
            return;
        }
        recibosDisponiblesCache.unshift(r);
        const wrapSel = document.getElementById('wrapSelectorRecibosHonorarios');
        if (wrapSel) wrapSel.classList.remove('d-none');
        const avisoEmpty = document.getElementById('avisoSinRecibosMedico');
        if (avisoEmpty) avisoEmpty.classList.add('d-none');
        const menu = document.getElementById('menuRecibosCheckboxes');
        if (menu) {
            if (!menu.querySelector('.gasto-recibo-item')) {
                menu.innerHTML = `
                <div class="gasto-recibo-toolbar">
                    <span>Recibo(s) adjuntado(s)</span>
                    <span>
                        <button type="button" class="text-success" onclick="seleccionarTodosRecibosHonorarios(true)">Todos</button>
                        <span class="text-muted">|</span>
                        <button type="button" class="text-danger" onclick="seleccionarTodosRecibosHonorarios(false)">Ninguno</button>
                    </span>
                </div>`;
            }
            const tb = menu.querySelector('.gasto-recibo-toolbar');
            if (tb) {
                tb.insertAdjacentHTML('afterend', renderItemCheckboxHonorarios(r, true));
            } else {
                menu.insertAdjacentHTML('afterbegin', renderItemCheckboxHonorarios(r, true));
            }
        }
        if (ipt) ipt.value = '';
        onToggleReciboGasto();
        Swal.fire({ icon: 'success', title: `Folio #${r.folio} adjuntado`, text: `${r.paciente} ($${(parseFloat(r.monto)||0).toFixed(2)})`, timer: 1400, showConfirmButton: false });
    } catch (e) {
        console.error(e);
        Swal.fire('Error', 'Fallo de red al buscar el recibo.', 'error');
    }
};

window.onToggleReciboGasto = function(isInitialLoad) {
    const checkboxes = document.querySelectorAll('#menuRecibosCheckboxes .chk-recibo:checked');
    let totalCobrado = 0;
    let totalHonorarioCat = 0;
    let todosConCatalogo = true;
    let folios = [];
    let firstConsultItem = null;
    
    checkboxes.forEach(cb => {
        let m = parseFloat(cb.getAttribute('data-monto')) || 0;
        let h = parseFloat(cb.getAttribute('data-honorario')) || 0;
        let f = cb.getAttribute('data-folio');
        totalCobrado += m;
        totalHonorarioCat += h;
        if (h <= 0) todosConCatalogo = false;
        if (f) folios.push(f);
        if (!firstConsultItem && cb.getAttribute('data-es-consultas') === '1' && cb.getAttribute('data-id-item')) {
            firstConsultItem = {
                id_item: cb.getAttribute('data-id-item'),
                tipo_tarifa: cb.getAttribute('data-tipo-tarifa') || 'ESTANDAR',
                concepto: cb.getAttribute('data-concepto-cat') || '',
                honorario: h,
                precio_pub: parseFloat(cb.getAttribute('data-precio-pub')) || m
            };
        }
    });
    
    const count = folios.length;
    const badge = document.getElementById('badge_recibos_count');
    if (badge) badge.textContent = `${count} seleccionado${count === 1 ? '' : 's'}`;
    
    const txt = document.getElementById('txtBtnRecibos');
    if (txt) {
        if (count > 0) {
            let totalFmt = new Intl.NumberFormat('es-MX', { style: 'currency', currency: 'MXN' }).format(totalCobrado);
            txt.textContent = `${count} Recibo(s): #${folios.slice(0, 3).join(', #')}${count > 3 ? '...' : ''} (Cobrado: ${totalFmt})`;
        } else {
            txt.textContent = '-- Selecciona recibos para liquidar --';
        }
    }
    
    const hid = document.getElementById('recibos_asociados_gasto');
    if (hid) hid.value = folios.join(',');

    // Panel inline de Costo / Honorario en Catálogo Universal (Depto. CONSULTAS)
    const panelCat = document.getElementById('panelHonorarioCatalogo');
    const badgeItem = document.getElementById('badgeCatalogoHonItem');
    const iptUnit = document.getElementById('iptHonorarioUnitarioModal');
    const btnGuardarCat = document.getElementById('btnGuardarCatalogoHonAhora');
    honorarioCatalogoActivoMeta = firstConsultItem;

    if (panelCat) {
        if (count > 0 && firstConsultItem) {
            panelCat.classList.remove('d-none');
            if (badgeItem) badgeItem.textContent = `${firstConsultItem.concepto} [${firstConsultItem.tipo_tarifa}]`;
            if (iptUnit && (!isInitialLoad || !iptUnit.value)) {
                iptUnit.value = firstConsultItem.honorario > 0 ? firstConsultItem.honorario.toFixed(2) : '';
            }
            if (btnGuardarCat) btnGuardarCat.classList.remove('d-none');
        } else {
            panelCat.classList.add('d-none');
        }
    }
    
    const iptMonto = document.getElementById('monto_gasto');
    if (count > 0) {
        if (!isInitialLoad && iptMonto) {
            if (todosConCatalogo && totalHonorarioCat > 0) {
                iptMonto.value = totalHonorarioCat.toFixed(2);
                iptMonto.dataset.autoFilled = 'true';
            } else if (totalHonorarioCat > 0) {
                iptMonto.value = totalHonorarioCat.toFixed(2);
                iptMonto.dataset.autoFilled = 'true';
            } else if (!iptMonto.value || iptMonto.dataset.autoFilled === 'true') {
                iptMonto.value = totalCobrado.toFixed(2);
                iptMonto.dataset.autoFilled = 'true';
            }
        }
        
        const iptConc = document.getElementById('concepto_gasto');
        const selMed = document.getElementById('medico_gasto');
        const nomMed = (selMed && selMed.selectedIndex >= 0 && selMed.value) ? selMed.options[selMed.selectedIndex].text.trim() : '';
        if (!isInitialLoad && iptConc && nomMed) {
            iptConc.value = `Honorarios Médicos - ${nomMed} (Recibos: #${folios.join(', #')})`;
        }
    }

    actualizarResumenImagen4Modal();
};

window.onHonorarioUnitarioModalChange = function() {
    if (modalidadGastoActiva !== 'honorarios') return;
    const iptUnit = document.getElementById('iptHonorarioUnitarioModal');
    const unitVal = parseFloat(iptUnit?.value);
    if (isNaN(unitVal) || unitVal < 0) return;

    const checkboxes = document.querySelectorAll('#menuRecibosCheckboxes .chk-recibo:checked');
    if (checkboxes.length === 0) return;

    let nuevoNeto = 0;
    checkboxes.forEach(cb => {
        if (honorarioCatalogoActivoMeta && cb.getAttribute('data-id-item') === honorarioCatalogoActivoMeta.id_item) {
            cb.setAttribute('data-honorario', unitVal.toFixed(2));
            nuevoNeto += unitVal;
        } else {
            let h = parseFloat(cb.getAttribute('data-honorario')) || unitVal;
            nuevoNeto += h;
        }
    });

    const iptMonto = document.getElementById('monto_gasto');
    if (iptMonto) {
        iptMonto.value = nuevoNeto.toFixed(2);
        iptMonto.dataset.autoFilled = 'true';
    }
    actualizarResumenImagen4Modal();
};

window.guardarHonorarioCatalogoTiempoReal = async function(silencioso) {
    if (!honorarioCatalogoActivoMeta || !honorarioCatalogoActivoMeta.id_item) return true;
    const iptUnit = document.getElementById('iptHonorarioUnitarioModal');
    const val = parseFloat(iptUnit?.value);
    if (isNaN(val) || val < 0) {
        if (!silencioso) Swal.fire('Valor inválido', 'Ingrese un monto válido de Costo/Honorario.', 'warning');
        return false;
    }
    try {
        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams({
                action: 'update_costo_honorario_consulta',
                id_item: honorarioCatalogoActivoMeta.id_item,
                tipo_tarifa: honorarioCatalogoActivoMeta.tipo_tarifa || 'ESTANDAR',
                costo_honorario: val.toFixed(2)
            })
        }).then(r => r.json());

        if (res.success) {
            honorarioCatalogoActivoMeta.honorario = val;
            if (!silencioso) {
                Swal.fire({ icon: 'success', title: 'Catálogo Actualizado', text: res.message, timer: 1600, showConfirmButton: false });
            }
            return true;
        } else {
            Swal.fire('No se pudo actualizar Catálogo', res.message || 'Error al guardar Costo/Honorario.', 'warning');
            return false;
        }
    } catch (e) {
        console.error(e);
        if (!silencioso) Swal.fire('Error', 'Fallo de red al actualizar Catálogo Universal.', 'error');
        return false;
    }
};

// ==========================================
// REEMBOLSO DE CONTROL (CUSTODIA / GARANTÍA)
// ==========================================
window.cargarRecibosDepositoControl = async function(preselectedRecibos, excludeIdGasto) {
    const menu = document.getElementById('menuRecibosControlCheckboxes');
    if (!menu) return;
    menu.innerHTML = '<div class="text-center py-2 text-muted small"><div class="spinner-border spinner-border-sm me-1 text-warning"></div> Cargando depósitos en custodia...</div>';

    const mostrarComp = document.getElementById('chkMostrarCompensadosControl')?.checked ? '0' : '1';
    const exclId = excludeIdGasto || document.getElementById('id_gasto')?.value || '';

    try {
        const params = { action: 'get_recibos_deposito_control', solo_pendientes: mostrarComp };
        if (exclId) params.exclude_id_gasto = exclId;

        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: new URLSearchParams(params)
        }).then(r => r.json());

        recibosControlDisponiblesCache = (res.success && res.data) ? res.data : [];
        let preSet = new Set();
        if (preselectedRecibos) {
            preselectedRecibos.split(',').forEach(f => { if (f.trim()) preSet.add(f.trim()); });
        }
        renderListaRecibosControl(preSet);
    } catch (e) {
        console.error("Error al cargar recibos de depósito de control:", e);
        menu.innerHTML = '<div class="text-danger text-center py-2 small">Error al consultar depósitos de control.</div>';
    }
};

window.seleccionarTodosRecibosControl = function(marcar) {
    const selector = marcar
        ? '#menuRecibosControlCheckboxes .gasto-recibo-item:not(.d-none) .chk-recibo-control:not(:disabled)'
        : '#menuRecibosControlCheckboxes .chk-recibo-control:not(:disabled)';
    document.querySelectorAll(selector).forEach(cb => {
        cb.checked = !!marcar;
    });
    onToggleReciboControl();
};

function renderListaRecibosControl(preSet) {
    const menu = document.getElementById('menuRecibosControlCheckboxes');
    if (!menu) return;

    if (!recibosControlDisponiblesCache || recibosControlDisponiblesCache.length === 0) {
        menu.innerHTML = '<div class="text-muted text-center py-2 small">Sin recibos de Depósito de Control pendientes.</div>';
        return;
    }

    let html = `
    <div class="gasto-recibo-toolbar">
        <span id="lblCountRecibosControlVisibles">${recibosControlDisponiblesCache.length} depósito(s) mostrado(s)</span>
        <span>
            <button type="button" class="text-success" onclick="seleccionarTodosRecibosControl(true)">Todos</button>
            <span class="text-muted">|</span>
            <button type="button" class="text-danger" onclick="seleccionarTodosRecibosControl(false)">Ninguno</button>
        </span>
    </div>
    <div id="msgSinResultadosFiltroCtrl" class="text-muted text-center py-2 small d-none">Sin recibos de Depósito de Control que coincidan con la búsqueda.</div>`;

    recibosControlDisponiblesCache.forEach(r => {
        const isChecked = preSet && preSet.has(String(r.folio));
        const isComp = (r.estatus_custodia === 'COMPENSADO') && !isChecked;
        const depFmt = formatter.format(r.monto_deposito || 0);
        const salFmt = formatter.format(r.saldo_pendiente || 0);
        let badgeEst = '<span class="gasto-pill-soft gasto-pill-amber ms-1">PENDIENTE</span>';
        if (r.estatus_custodia === 'COMPENSADO') {
            const egr = (r.gastos_vinculados && r.gastos_vinculados.length) ? r.gastos_vinculados.map(x => x.folio_egr).join(', ') : '';
            badgeEst = `<span class="gasto-pill-soft gasto-pill-muted ms-1">COMPENSADO ${egr}</span>`;
        } else if (r.estatus_custodia === 'PARCIAL') {
            badgeEst = `<span class="gasto-pill-soft gasto-pill-info ms-1">PARCIAL (Saldo: ${salFmt})</span>`;
        }
        const searchHay = `${r.folio || ''} ${r.paciente || ''} ${r.habitacion || ''} ${r.concepto || ''} ${r.fecha || ''}`.toLowerCase().replace(/"/g, '&quot;');

        html += `
        <div class="gasto-recibo-item ${isComp ? 'is-disabled' : ''}" data-search="${searchHay}">
            <input class="form-check-input gasto-recibo-check chk-recibo-control" type="checkbox"
                value="${r.folio}" id="chk_ctrl_${r.id_recibo}"
                data-folio="${r.folio}"
                data-deposito="${r.monto_deposito || 0}"
                data-saldo="${r.saldo_pendiente || 0}"
                data-paciente="${(r.paciente || '').replace(/"/g, '&quot;')}"
                data-habitacion="${(r.habitacion || '').replace(/"/g, '&quot;')}"
                data-forma-pago="${(r.forma_pago || 'Efectivo').replace(/"/g, '&quot;')}"
                data-concepto="${(r.concepto || '').replace(/"/g, '&quot;')}"
                ${isChecked ? 'checked' : ''}
                ${isComp ? 'disabled' : ''}
                onchange="onToggleReciboControl()">
            <label class="gasto-recibo-body" for="chk_ctrl_${r.id_recibo}">
                <div class="d-flex justify-content-between align-items-center flex-wrap gap-1">
                    <span><span class="gasto-recibo-folio">Folio #${r.folio}</span>${badgeEst}</span>
                    <span class="gasto-recibo-monto">${depFmt}</span>
                </div>
                <div class="gasto-recibo-meta">
                    <span class="me-2"><i class="bi bi-calendar3 me-1 text-muted"></i>${r.fecha || ''}</span>
                    <span><i class="bi bi-person me-1 text-muted"></i>${r.paciente || ''}</span>
                    <span class="gasto-pill-soft gasto-pill-muted ms-1">${r.forma_pago || 'Efectivo'}</span>
                </div>
                <div class="text-truncate gasto-recibo-concepto">
                    ${r.habitacion ? `<span style="color:#334155; font-weight:500;" class="me-1">${r.habitacion}</span>` : ''}${r.concepto || ''}
                </div>
            </label>
        </div>`;
    });
    menu.innerHTML = html;
    filtrarListaRecibosControl();
    if (preSet && preSet.size > 0) onToggleReciboControl(true);
}

window.filtrarListaRecibosControl = function() {
    const q = (document.getElementById('iptFiltroRecibosControl')?.value || '').trim().toLowerCase();
    const items = document.querySelectorAll('#menuRecibosControlCheckboxes .gasto-recibo-item');
    let visibles = 0;
    items.forEach(item => {
        const hay = item.getAttribute('data-search') || '';
        const match = (!q || hay.includes(q));
        item.classList.toggle('d-none', !match);
        if (match) visibles++;
    });
    const lblCount = document.getElementById('lblCountRecibosControlVisibles');
    if (lblCount) lblCount.textContent = `${visibles} depósito(s) mostrado(s)`;
    const msgEmpty = document.getElementById('msgSinResultadosFiltroCtrl');
    if (msgEmpty) msgEmpty.classList.toggle('d-none', visibles > 0);
};

window.onToggleReciboControl = function(isInitialLoad) {
    const checkboxes = document.querySelectorAll('#menuRecibosControlCheckboxes .chk-recibo-control:checked');
    let totalSaldo = 0;
    let totalDeposito = 0;
    let folios = [];
    let pacientesUnicos = [];
    let pacientesSet = new Set();
    let primeraHab = '';
    let hayNoEfectivo = false;

    checkboxes.forEach(cb => {
        let s = parseFloat(cb.getAttribute('data-saldo')) || 0;
        let d = parseFloat(cb.getAttribute('data-deposito')) || 0;
        let f = cb.getAttribute('data-folio');
        let pac = (cb.getAttribute('data-paciente') || '').trim();
        let hab = cb.getAttribute('data-habitacion') || '';
        let fp  = (cb.getAttribute('data-forma-pago') || 'Efectivo').toLowerCase();

        totalSaldo += (s > 0 ? s : d);
        totalDeposito += d;
        if (f) folios.push(f);
        if (pac && !pacientesSet.has(pac.toUpperCase())) {
            pacientesSet.add(pac.toUpperCase());
            pacientesUnicos.push(pac);
        }
        if (!primeraHab && hab) primeraHab = hab;
        if (!fp.includes('efectivo')) hayNoEfectivo = true;
    });

    const count = folios.length;
    const badge = document.getElementById('badge_recibos_control_count');
    if (badge) badge.textContent = `${count} seleccionado${count === 1 ? '' : 's'}`;

    const txt = document.getElementById('txtBtnRecibosControl');
    if (txt) {
        txt.textContent = count > 0
            ? `${count} Depósito(s): #${folios.slice(0, 3).join(', #')}${count > 3 ? '...' : ''} (${formatter.format(totalSaldo)})`
            : '-- Selecciona recibo(s) de depósito pendiente --';
    }

    const hid = document.getElementById('recibos_asociados_gasto');
    if (hid) hid.value = folios.join(',');

    const alertMp = document.getElementById('alertaMetodoPagoControl');
    if (alertMp) alertMp.classList.toggle('d-none', !hayNoEfectivo);

    // Visibilidad de campo Paciente / Beneficiario vs etiqueta "Varios" cuando hay más de 1 seleccionado
    const iptProv = document.getElementById('proveedor_gasto');
    const txtVarDet = document.getElementById('txtProveedorVariosDetalle');
    const beneficiariosTexto = pacientesUnicos.join(' / ');

    if (count > 1) {
        restaurarCampoProveedorGasto(false);
        if (txtVarDet) txtVarDet.textContent = `${count} recibos — se imprimen todos en el comprobante`;
        if (iptProv && beneficiariosTexto) {
            iptProv.value = beneficiariosTexto;
            iptProv.dataset.autoFilled = 'true';
        }
    } else {
        restaurarCampoProveedorGasto(true);
        if (count === 1 && !isInitialLoad && iptProv && beneficiariosTexto) {
            iptProv.value = beneficiariosTexto;
            iptProv.dataset.autoFilled = 'true';
        } else if (count === 0 && !isInitialLoad) {
            if (iptProv && (iptProv.dataset.autoFilled === 'true' || iptProv.value.includes(' / '))) {
                iptProv.value = '';
                iptProv.dataset.autoFilled = 'false';
            }
            const iptMontoZero = document.getElementById('monto_gasto');
            if (iptMontoZero && iptMontoZero.dataset.autoFilled === 'true') {
                iptMontoZero.value = '';
                iptMontoZero.dataset.autoFilled = 'false';
            }
            const iptConcZero = document.getElementById('concepto_gasto');
            if (iptConcZero && iptConcZero.value.startsWith('REEMBOLSO DEPOSITO CONTROL')) {
                iptConcZero.value = '';
            }
        }
    }

    if (count > 0 && !isInitialLoad) {
        const iptMonto = document.getElementById('monto_gasto');
        if (iptMonto) {
            iptMonto.value = totalSaldo.toFixed(2);
            iptMonto.dataset.autoFilled = 'true';
        }

        const iptConc = document.getElementById('concepto_gasto');
        if (iptConc) {
            const habPart = (count === 1 && primeraHab) ? ` ${primeraHab}` : '';
            const pacPart = count > 1 ? 'VARIOS' : (pacientesUnicos[0] || '');
            iptConc.value = `REEMBOLSO DEPOSITO CONTROL${habPart}${pacPart ? ' - ' + pacPart : ''} (Recibos: #${folios.join(', #')})`;
        }
    }

    actualizarResumenImagen4Modal();
};

window.onMontoGastoManualInput = function() {
    const iptMonto = document.getElementById('monto_gasto');
    if (iptMonto) iptMonto.dataset.autoFilled = 'false';
    actualizarResumenImagen4Modal();
};

function actualizarResumenImagen4Modal() {
    const iptMonto = document.getElementById('monto_gasto');
    const montoActual = parseFloat(iptMonto?.value) || 0;
    const badgeParcial = document.getElementById('badgeMontoParcial');
    const resHon = document.getElementById('resumenHonorariosModal');
    const resCtrl = document.getElementById('resumenControlModal');
    let esParcialORetencion = false;

    if (modalidadGastoActiva === 'honorarios') {
        const cbs = document.querySelectorAll('#menuRecibosCheckboxes .chk-recibo:checked');
        if (resHon) {
            if (cbs.length > 0) {
                let totCob = 0;
                cbs.forEach(cb => totCob += (parseFloat(cb.getAttribute('data-monto')) || 0));
                let ret = Math.max(0, totCob - montoActual);
                if (ret > 0.009 && montoActual > 0) esParcialORetencion = true;
                resHon.classList.remove('d-none');
                document.getElementById('lblHonTotalCobrado').textContent = formatter.format(totCob);
                document.getElementById('lblHonRetencion').textContent = '-' + formatter.format(ret);
                document.getElementById('lblHonNetoLiquidar').textContent = formatter.format(montoActual);
            } else {
                resHon.classList.add('d-none');
            }
        }
    } else if (modalidadGastoActiva === 'reembolso_control') {
        const cbs = document.querySelectorAll('#menuRecibosControlCheckboxes .chk-recibo-control:checked');
        if (resCtrl) {
            if (cbs.length > 0) {
                let totDep = 0;
                cbs.forEach(cb => {
                    let s = parseFloat(cb.getAttribute('data-saldo')) || 0;
                    let d = parseFloat(cb.getAttribute('data-deposito')) || 0;
                    totDep += (s > 0 ? s : d);
                });
                let ret = Math.max(0, totDep - montoActual);
                if (ret > 0.009 && montoActual > 0) esParcialORetencion = true;
                resCtrl.classList.remove('d-none');
                document.getElementById('lblCtrlTotalDeposito').textContent = formatter.format(totDep);
                document.getElementById('lblCtrlRetencion').textContent = '-' + formatter.format(ret);
                document.getElementById('lblCtrlNetoDevolver').textContent = formatter.format(montoActual);
            } else {
                resCtrl.classList.add('d-none');
            }
        }
    }

    if (badgeParcial) badgeParcial.classList.toggle('d-none', !esParcialORetencion);
    if (iptMonto) iptMonto.classList.toggle('gasto-monto-parcial', esParcialORetencion);
}

window.filtrarSubcategorias3 = function() {
    const idSub = document.getElementById('subcat_gasto').value;
    const subcat3Select = document.getElementById('subcat3_gasto');
    const colSub3 = document.getElementById('col_subcat3_gasto');
    
    subcat3Select.innerHTML = '<option value="">Seleccione...</option>';
    if (!idSub || idSub === "0") {
        colSub3.style.display = 'none';
        return;
    }
    
    const filtradas = subcat3Gastos.filter(s => String(s.id_subcat) === String(idSub));
    if (filtradas.length > 0) {
        colSub3.style.display = 'block';
        filtradas.forEach(s => {
            subcat3Select.innerHTML += `<option value="${s.id}">${s.nombre}</option>`;
        });
        subcat3Select.innerHTML += `<option value="0">Ninguna</option>`;
    } else {
        colSub3.style.display = 'none';
    }
}

window.renderGastos = async function() {
    try {
        if (!categoriasGastosCargadas && typeof cargarCategoriasGastos === 'function') {
            await cargarCategoriasGastos();
        }

        const fi_input = document.getElementById('gastos_f_inicio');
        const ff_input = document.getElementById('gastos_f_fin');
        const cat_input = document.getElementById('filtro_cat_gasto');
        const wrap_subcat = document.getElementById('wrap_filtro_subcat_gasto');
        const subcat_input = document.getElementById('filtro_subcat_gasto');
        
        // Default to today if empty
        if (fi_input && !fi_input.value) {
            const tzoffset = (new Date()).getTimezoneOffset() * 60000;
            const today = (new Date(Date.now() - tzoffset)).toISOString().split('T')[0];
            fi_input.value = today;
            ff_input.value = today;
        }
        
        const f_inicio = fi_input ? fi_input.value : '';
        const f_fin = ff_input ? ff_input.value : '';
        const id_cat = cat_input ? cat_input.value : '';
        const subcatVisible = wrap_subcat && wrap_subcat.style.display !== 'none' && !wrap_subcat.classList.contains('d-none') && subcat_input && subcat_input.style.display !== 'none' && !subcat_input.classList.contains('d-none');
        const id_subcat = subcatVisible ? subcat_input.value : '';

        const tbody = document.getElementById('tbodyGastos');
        if ($.fn.DataTable && $.fn.DataTable.isDataTable('#tablaGastos')) {
            $('#tablaGastos').DataTable().destroy();
        }
        if (tbody) tbody.innerHTML = '<tr><td colspan="7" class="text-center text-muted"><div class="spinner-border text-primary spinner-border-sm me-2"></div>Cargando...</td></tr>';
        
        const params = { action: 'get_gastos', f_inicio: f_inicio, f_fin: f_fin };
        if (id_cat) params.id_cat = id_cat;
        if (id_subcat) params.id_subcat = id_subcat;

        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: new URLSearchParams(params)
        });
        
        let data;
        try {
            data = await res.clone().json();
        } catch(e) {
            const rawText = await res.text();
            console.error("GET GASTOS FAILED TO PARSE JSON. RAW RESPONSE:", rawText);
            throw e;
        }
        
        if (data.success && tbody) {
            window.currentGastos = data.data;
            let html = '';
            data.data.forEach(g => {
                const facturaBtn = g.factura_path ? 
                    `<a href="../${g.factura_path}" target="_blank" class="btn btn-sm btn-outline-primary rounded-pill me-1" title="Ver Factura"><i class="bi bi-file-earmark-pdf"></i></a>` : 
                    '';
                
                let subCatsText = '';
                if (g.subcat_nombre !== 'N/A' && g.subcat_nombre) {
                    subCatsText = g.subcat_nombre;
                    if (g.subcat3_nombre !== 'N/A' && g.subcat3_nombre) {
                        subCatsText += ' > ' + g.subcat3_nombre;
                    }
                }
                const subCatsHtml = subCatsText ? `<small class="text-muted">${subCatsText}</small>` : '';
                const catHtml = g.cat_nombre !== 'N/A' && g.cat_nombre ? g.cat_nombre : 'Sin Categoría';
                const badgeTipo = g.es_reembolso_control
                    ? '<span class="badge bg-warning bg-opacity-25 text-dark border border-warning ms-1" style="font-size: 8px;">Custodia</span>'
                    : (g.es_honorarios ? '<span class="badge bg-info bg-opacity-10 text-info border border-info ms-1" style="font-size: 8px;">Honorarios</span>' : '');
                const badgeOrigCls = g.es_caja_fisica ? 'bg-light text-dark border' : 'bg-info bg-opacity-10 text-info border border-info';
                const notaOrig = g.es_caja_fisica ? '' : '<div class="text-muted" style="font-size: 8px;">No descuenta cajón</div>';

                html += `<tr data-es-reembolso="${g.es_reembolso_control ? '1' : '0'}">
                    <td class="text-muted small">${g.fecha || ''}</td>
                    <td>
                        <span class="fw-bold" style="color: var(--md-blue-deep);">${catHtml}</span>${badgeTipo}<br>
                        ${subCatsHtml}
                    </td>
                    <td class="fw-bold text-dark">${g.proveedor || '-'}</td>
                    <td><span class="badge ${badgeOrigCls} px-2 py-1" style="font-size: 9px;"><i class="bi bi-cash-coin me-1"></i>${g.origen_nombre || 'No Especificado'}</span>${notaOrig}</td>
                    <td class="text-muted">${facturaBtn}${g.concepto}</td>
                    <td class="fw-bold ${g.es_reembolso_control ? 'text-warning' : 'text-danger'} text-end">${formatter.format(g.monto)}</td>
                    <td class="text-center">
                        <button class="btn btn-sm btn-outline-info rounded-pill me-1" onclick="abrirReciboGasto('${g.id_gasto}')" title="Ver / Imprimir Recibo de Egreso"><i class="bi bi-receipt"></i></button>
                        <button class="btn btn-sm btn-outline-primary rounded-pill me-1" onclick="editarGastoUi('${g.id_gasto}')" title="Editar"><i class="bi bi-pencil"></i></button>
                        <button class="btn btn-sm btn-outline-danger rounded-pill" onclick="eliminarGasto('${g.id_gasto}')" title="Borrar"><i class="bi bi-trash"></i></button>
                    </td>
                </tr>`;
            });
            
            if (data.data.length === 0) {
                html = '';
            }
            
            tbody.innerHTML = html;
            
            if ($.fn.DataTable) {
                if ($.fn.DataTable.isDataTable('#tablaGastos')) $('#tablaGastos').DataTable().destroy();
                $('#tablaGastos').DataTable({
                    footerCallback: function(row, dataRows, start, end, display) {
                        var api = this.api();
                        var intVal = function(i) { return typeof i === 'string' ? i.replace(/<[^>]*>?/gm, '').replace(/[\$,]/g, '') * 1 : typeof i === 'number' ? i : 0; };
                        var totOperativo = 0;
                        var totCustodia = 0;
                        api.rows({ page: 'current' }).every(function() {
                            var node = this.node();
                            var val = intVal(api.cell(this.index(), 5).data());
                            if (node && node.getAttribute('data-es-reembolso') === '1') {
                                totCustodia += val;
                            } else {
                                totOperativo += val;
                            }
                        });
                        var el = document.getElementById('tfootGastosMonto');
                        if (el) el.innerHTML = formatter.format(totOperativo);
                        var trC = document.getElementById('trTfootReembolsosControl');
                        var elC = document.getElementById('tfootReembolsosControlMonto');
                        if (trC && elC) {
                            trC.classList.toggle('d-none', totCustodia <= 0);
                            elC.innerHTML = formatter.format(totCustodia);
                        }
                    },
                    dom: '<"d-flex flex-wrap align-items-center justify-content-between mb-3"<"export-toolbar"B><"search-box"f>>rt<"d-flex justify-content-between align-items-center mt-3"ip>',
                    buttons: [
                        { extend: 'copyHtml5', text: '<i class="bi bi-files me-1"></i> <span class="d-none d-md-inline">COPIAR</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: ':not(:last-child)' } },
                        { extend: 'excelHtml5', text: '<i class="bi bi-file-earmark-spreadsheet me-1"></i> <span class="d-none d-md-inline">EXCEL</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: ':not(:last-child)' } },
                        { extend: 'pdfHtml5', text: '<i class="bi bi-file-earmark-pdf me-1"></i> <span class="d-none d-md-inline">PDF</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: ':not(:last-child)' } },
                        { extend: 'print', text: '<i class="bi bi-printer me-1"></i> <span class="d-none d-md-inline">IMPRIMIR</span>', className: 'btn btn-sm btn-export', exportOptions: { columns: ':not(:last-child)' } }
                    ],
                    language: { url: "//cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json" },
                    order: [[0, "desc"]],
                    pageLength: 10,
                    responsive: true,
                    destroy: true,
                    createdRow: function(row, data, dataIndex) {
                        $(row).find('td').each(function(i) {
                            let header = $('#tablaGastos').find('thead th').eq(i).text();
                            $(this).attr('data-label', header);
                        });
                    }
                });
            }
        } else if (tbody) {
            tbody.innerHTML = `<tr><td colspan="7" class="text-center text-danger">${data.message || 'Error al cargar'}</td></tr>`;
            if (data.message === 'Sesión expirada') {
                window.location.reload();
            }
        }
    } catch (e) {
        console.error(e);
        const tbody = document.getElementById('tbodyGastos');
        if (tbody) tbody.innerHTML = '<tr><td colspan="7" class="text-center text-danger">Error de red</td></tr>';
    }
}

window.abrirModalGasto = async function() {
    await cargarCategoriasGastos(true);
    await cargarOrigenesDinero(true);
    limpiarFormularioGasto();

    const el = document.getElementById('modalGasto');
    if (el) {
        $(el).appendTo('body');
        const mg = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
        mg.show();
    }
}

window.abrirReciboGasto = function(idGasto) {
    if (!idGasto) return;
    const url = `../api/imprimir_recibo_gasto.pl?id_gasto=${encodeURIComponent(idGasto)}`;
    window.open(url, '_blank');
};

window.editarGastoUi = async function(id) {
    if (!window.currentGastos) return;
    const g = window.currentGastos.find(x => String(x.id_gasto) === String(id));
    if (!g) return;
    
    await cargarCategoriasGastos(true);
    await cargarOrigenesDinero(true);
    const form = document.getElementById('formGasto');
    if (form) form.reset();
    
    const titleEl = document.getElementById('modalGastoTitleText');
    if (titleEl) titleEl.textContent = 'Editar Gasto';
    restaurarCampoProveedorGasto(true);
    document.getElementById('id_gasto').value = g.id_gasto;
    document.getElementById('fecha_gasto').value = g.fecha;
    document.getElementById('concepto_gasto').value = g.concepto;
    document.getElementById('monto_gasto').value = g.monto;
    document.getElementById('proveedor_gasto').value = g.proveedor || '';
    
    if (g.id_origen) document.getElementById('origen_gasto').value = g.id_origen;
    onOrigenGastoChange();
    if (g.id_cat) {
        document.getElementById('cat_gasto').value = g.id_cat;
        filtrarSubcategorias(true);
        if (g.id_subcat) {
            document.getElementById('subcat_gasto').value = g.id_subcat;
            filtrarSubcategorias3();
            if (g.id_subcat3) {
                document.getElementById('subcat3_gasto').value = g.id_subcat3;
            }
        }
        await verificarCategoriaHonorarios(g.id_especialidad, g.id_medico, g.recibos_asociados, g.id_gasto);
    }
    
    const el = document.getElementById('modalGasto');
    if (el) {
        $(el).appendTo('body');
        const mg = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
        mg.show();
    }
}

function attachFinanzasListeners() {
    const iptFolioHon = document.getElementById('iptBuscarFolioHon');
    if (iptFolioHon && !iptFolioHon.dataset.enterAttached) {
        iptFolioHon.dataset.enterAttached = 'true';
        iptFolioHon.addEventListener('keydown', (ev) => {
            if (ev.key === 'Enter') {
                ev.preventDefault();
                adjuntarReciboPorFolioHonorarios();
            }
        });
    }

    const btnDropCtrl = document.getElementById('btnDropdownRecibosControl');
    if (btnDropCtrl && !btnDropCtrl.dataset.focusAttached) {
        btnDropCtrl.dataset.focusAttached = 'true';
        btnDropCtrl.addEventListener('shown.bs.dropdown', () => {
            const iptFiltro = document.getElementById('iptFiltroRecibosControl');
            if (iptFiltro) iptFiltro.focus();
        });
    }

    const formGasto = document.getElementById('formGasto');
    if (formGasto && !formGasto.dataset.listenerAttached) {
        formGasto.dataset.listenerAttached = 'true';
        formGasto.addEventListener('submit', async (e) => {
            e.preventDefault();
            const montoNum = parseFloat(document.getElementById('monto_gasto')?.value) || 0;
            const recAsc = (document.getElementById('recibos_asociados_gasto')?.value || '').trim();
            const excHon = document.getElementById('chkExcepcionHonorarios')?.checked ? '1' : '0';
            const excCtrl = document.getElementById('chkExcepcionControl')?.checked ? '1' : '0';

            // Validaciones estrictas antes de enviar (prevención de errores Imágenes 1, 2 y 3)
            if (modalidadGastoActiva === 'honorarios' || modalidadGastoActiva === 'reembolso_control') {
                if (montoNum <= 0) {
                    Swal.fire('Monto inválido', 'El monto del egreso debe ser mayor a $0.00. Si el pago se cubre por Administración o Transferencia, capture el monto real (no afecta su efectivo físico).', 'warning');
                    return;
                }
                const tieneExcepcion = (modalidadGastoActiva === 'honorarios' ? excHon === '1' : excCtrl === '1') && esAdminModalGasto();
                if (modalidadGastoActiva === 'honorarios') {
                    const idMedSel = document.getElementById('medico_gasto')?.value || '';
                    if (!idMedSel) {
                        Swal.fire('Falta Médico Tratante', 'Seleccione la Especialidad y el Médico Tratante antes de guardar los honorarios.', 'warning');
                        return;
                    }
                    if (!recAsc && !tieneExcepcion) {
                        Swal.fire('Recibos obligatorios', 'Seleccione al menos un recibo de ingreso del médico (o adjunte uno por #Folio) para amparar los honorarios.', 'warning');
                        return;
                    }
                } else if (modalidadGastoActiva === 'reembolso_control') {
                    if (!recAsc && !tieneExcepcion) {
                        Swal.fire('Depósito obligatorio', 'Seleccione al menos un recibo de Depósito de Control pendiente para compensar este reembolso.', 'warning');
                        return;
                    }
                }
            }

            const btn = formGasto.querySelector('button[type="submit"]');
            btn.disabled = true;
            btn.innerHTML = '<div class="spinner-border spinner-border-sm me-2"></div>Guardando...';

            // Si el usuario marcó "Guardar en Catálogo Universal" en Honorarios, actualizar primero en tiempo real
            if (modalidadGastoActiva === 'honorarios' && document.getElementById('chkActualizarCatalogoHonorario')?.checked && honorarioCatalogoActivoMeta) {
                const okCat = await guardarHonorarioCatalogoTiempoReal(true);
                if (!okCat) {
                    btn.disabled = false;
                    btn.innerHTML = 'Guardar Gasto';
                    return;
                }
            }
            
            const payload = new FormData();
            payload.append('action', 'save_gasto');
            const idGasto = document.getElementById('id_gasto')?.value;
            if (idGasto) payload.append('id_gasto', idGasto);
            payload.append('fecha', document.getElementById('fecha_gasto').value);
            payload.append('id_cat', document.getElementById('cat_gasto').value);
            payload.append('id_subcat', document.getElementById('subcat_gasto').value);
            payload.append('id_subcat3', document.getElementById('subcat3_gasto').value);
            payload.append('proveedor', document.getElementById('proveedor_gasto').value);
            payload.append('id_origen', document.getElementById('origen_gasto').value);
            payload.append('concepto', document.getElementById('concepto_gasto').value);
            payload.append('monto', document.getElementById('monto_gasto').value);
            
            payload.append('id_especialidad', document.getElementById('especialidad_gasto')?.value || '');
            payload.append('id_medico', document.getElementById('medico_gasto')?.value || '');
            payload.append('recibos_asociados', recAsc);
            if ((modalidadGastoActiva === 'honorarios' && excHon === '1') || (modalidadGastoActiva === 'reembolso_control' && excCtrl === '1')) {
                payload.append('excepcion_sin_folio', '1');
            }
            
            const fileInput = document.getElementById('factura_gasto');
            if (fileInput && fileInput.files.length > 0) {
                payload.append('factura_file', fileInput.files[0]);
            }
            
            try {
                const res = await fetch('../api/finanzas_api.pl', {
                    method: 'POST',
                    body: payload
                });
                const data = await res.json();
                if (data.success) {
                    bootstrap.Modal.getInstance(document.getElementById('modalGasto')).hide();
                    renderGastos();
                    const dashIni = document.getElementById('dashFechaInicio')?.value || '';
                    const dashFin = document.getElementById('dashFechaFin')?.value || '';
                    if (typeof window.cargarDashboardKPIs === 'function') window.cargarDashboardKPIs(dashIni, dashFin);
                    const tabCcEl = document.getElementById('tab_corte_caja');
                    if (typeof window.cargarCorteCaja === 'function' && tabCcEl && !tabCcEl.classList.contains('d-none')) window.cargarCorteCaja();
                    Swal.fire({icon: 'success', title: 'Éxito', text: data.message, timer: 1500, showConfirmButton: false});
                } else {
                    Swal.fire({icon: 'error', title: 'Validación / Error', text: data.message});
                }
            } catch (error) {
                Swal.fire({icon: 'error', title: 'Error', text: 'Ocurrió un error al guardar el gasto.'});
            } finally {
                btn.disabled = false;
                btn.innerHTML = 'Guardar Gasto';
            }
        });
    }
}
document.addEventListener("DOMContentLoaded", attachFinanzasListeners);
document.addEventListener("spa:contentLoaded", attachFinanzasListeners);

window.eliminarGasto = function(id) {
    Swal.fire({
        title: '¿Eliminar gasto?',
        text: "Esta acción no se puede deshacer",
        icon: 'warning',
        showCancelButton: true,
        confirmButtonColor: '#d33',
        cancelButtonColor: '#3085d6',
        confirmButtonText: 'Sí, eliminar',
        cancelButtonText: 'Cancelar'
    }).then(async (result) => {
        if (result.isConfirmed) {
            try {
                const res = await fetch('../api/finanzas_api.pl', {
                    method: 'POST',
                    headers: {'Content-Type': 'application/x-www-form-urlencoded'},
                    body: new URLSearchParams({ action: 'delete_gasto', id_gasto: id })
                });
                const data = await res.json();
                if (data.success) {
                    renderGastos();
                    const dashIniDel = document.getElementById('dashFechaInicio')?.value || '';
                    const dashFinDel = document.getElementById('dashFechaFin')?.value || '';
                    if (typeof window.cargarDashboardKPIs === 'function') window.cargarDashboardKPIs(dashIniDel, dashFinDel);
                    const tabCcDel = document.getElementById('tab_corte_caja');
                    if (typeof window.cargarCorteCaja === 'function' && tabCcDel && !tabCcDel.classList.contains('d-none')) window.cargarCorteCaja();
                    Swal.fire({icon: 'success', title: 'Eliminado', text: data.message, timer: 1500, showConfirmButton: false});
                } else {
                    Swal.fire({icon: 'error', title: 'Error', text: data.message});
                }
            } catch (e) {
                Swal.fire({icon: 'error', title: 'Error', text: 'Error al intentar eliminar el gasto.'});
            }
        }
    });
}

// ==========================================
// SPA: GESTION DINAMICA DE CATEGORIAS
// ==========================================
window.abrirModalCategorias = async function() {
    const el = document.getElementById('modalCategorias');
    if (!el) return;
    $(el).appendTo('body');
    
    document.getElementById('mg_nombre').value = '';
    document.getElementById('mg_nivel').value = '1';
    await cargarCategoriasGastos(true);
    cambiarNivelGestion();
    
    const modalGastoEl = document.getElementById('modalGasto');
    
    const reabrirGastoHandler = function() {
        el.removeEventListener('hidden.bs.modal', reabrirGastoHandler);
        if (modalGastoEl) {
            const mg = bootstrap.Modal.getInstance(modalGastoEl) || new bootstrap.Modal(modalGastoEl);
            mg.show();
        }
    };
    
    if (modalGastoEl && modalGastoEl.classList.contains('show')) {
        const mg = bootstrap.Modal.getInstance(modalGastoEl);
        if (mg) {
            const onHidden = function() {
                modalGastoEl.removeEventListener('hidden.bs.modal', onHidden);
                const mc = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
                mc.show();
                el.addEventListener('hidden.bs.modal', reabrirGastoHandler);
            };
            modalGastoEl.addEventListener('hidden.bs.modal', onHidden);
            mg.hide();
        } else {
            const mc = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
            mc.show();
            el.addEventListener('hidden.bs.modal', reabrirGastoHandler);
        }
    } else {
        const mc = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
        mc.show();
    }
}

window.cambiarNivelGestion = function() {
    const n = document.getElementById('mg_nivel').value;
    const parentCol = document.getElementById('mg_parent_col');
    const parentSelect = document.getElementById('mg_parent');
    const parentLabel = document.getElementById('mg_parent_label');
    
    parentSelect.innerHTML = '<option value="">Seleccione...</option>';
    
    if (n === '1') {
        parentCol.style.display = 'none';
        renderListaCategorias();
    } else if (n === '2') {
        parentCol.style.display = 'block';
        parentLabel.innerText = "Categoría Principal (Padre)";
        catGastos.forEach(c => {
            parentSelect.innerHTML += `<option value="${c.id}">${c.nombre}</option>`;
        });
        renderListaCategorias();
    } else if (n === '3') {
        parentCol.style.display = 'block';
        parentLabel.innerText = "Subcategoría Nivel 2 (Padre)";
        subcatGastos.forEach(s => {
            // Find parent cat name
            const parent = catGastos.find(c => c.id == s.id_cat);
            const parentName = parent ? parent.nombre : '';
            parentSelect.innerHTML += `<option value="${s.id}">${parentName} > ${s.nombre}</option>`;
        });
        renderListaCategorias();
    }
}

window.renderListaCategorias = function() {
    const n = document.getElementById('mg_nivel').value;
    const pId = document.getElementById('mg_parent').value;
    const tbody = document.getElementById('tbodyCategorias');
    
    tbody.innerHTML = '';
    
    let arr = [];
    if (n === '1') {
        arr = catGastos;
    } else if (n === '2') {
        if (!pId) { tbody.innerHTML = '<tr><td colspan="2" class="text-center text-muted">Seleccione un padre</td></tr>'; return; }
        arr = subcatGastos.filter(x => x.id_cat == pId);
    } else if (n === '3') {
        if (!pId) { tbody.innerHTML = '<tr><td colspan="2" class="text-center text-muted">Seleccione un padre</td></tr>'; return; }
        arr = subcat3Gastos.filter(x => x.id_subcat == pId);
    }
    
    if (arr.length === 0) {
        tbody.innerHTML = '<tr><td colspan="2" class="text-center text-muted">No hay registros</td></tr>';
        return;
    }
    
    arr.forEach(item => {
        tbody.innerHTML += `
            <tr>
                <td class="fw-medium">${item.nombre}</td>
                <td class="text-end">
                    <button class="btn btn-sm btn-outline-primary border-0 me-1" onclick="editarCategoria('${item.id}', '${n}', '${item.nombre.replace(/'/g, "\\'")}')"><i class="bi bi-pencil"></i></button>
                    <button class="btn btn-sm btn-outline-danger border-0" onclick="borrarCategoria('${item.id}', '${n}')"><i class="bi bi-trash"></i></button>
                </td>
            </tr>
        `;
    });
}

window.agregarCategoria = async function() {
    const n = document.getElementById('mg_nivel').value;
    const pId = document.getElementById('mg_parent').value;
    const nombre = document.getElementById('mg_nombre').value.trim();
    
    if (!nombre) {
        Swal.fire('Atención', 'Ingrese un nombre', 'warning');
        return;
    }
    if (n !== '1' && !pId) {
        Swal.fire('Atención', 'Debe seleccionar un padre', 'warning');
        return;
    }
    
    const btn = document.getElementById('btn_add_cat');
    const oldHtml = btn.innerHTML;
    btn.disabled = true;
    btn.innerHTML = '<span class="spinner-border spinner-border-sm"></span>';
    
    try {
        const params = new URLSearchParams({
            action: 'add_categoria',
            nivel: n,
            parent_id: pId,
            nombre: nombre
        });
        
        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            body: params
        });
        const d = await res.json();
        if (d.success) {
            document.getElementById('mg_nombre').value = '';
            await cargarCategoriasGastos(true);
            if (n === '1') {
                const s = document.getElementById('cat_gasto');
                if (s) { s.value = ''; s.dispatchEvent(new Event('change')); }
            } else if (n === '2') {
                const s = document.getElementById('subcat_gasto');
                if (s) { s.value = ''; s.dispatchEvent(new Event('change')); }
            }
            cambiarNivelGestion();
            document.getElementById('mg_parent').value = pId;
            renderListaCategorias();
        } else {
            Swal.fire('Error', d.message, 'error');
        }
    } catch(e) {
        Swal.fire('Error', 'Error de red', 'error');
    }
    btn.disabled = false;
    btn.innerHTML = oldHtml;
}

window.borrarCategoria = async function(id, nivel) {
    const { isConfirmed } = await Swal.fire({
        title: '¿Borrar categoría?',
        text: 'Se verificará que no existan gastos asociados.',
        icon: 'warning',
        showCancelButton: true,
        confirmButtonText: 'Sí, borrar',
        cancelButtonText: 'Cancelar'
    });
    
    if (!isConfirmed) return;
    
    try {
        const params = new URLSearchParams({ action: 'delete_categoria', id: id, nivel: nivel });
        const res = await fetch('../api/finanzas_api.pl', { method: 'POST', body: params });
        const d = await res.json();
        
        if (d.success) {
            const pId = document.getElementById('mg_parent').value;
            await cargarCategoriasGastos(true);
            if (nivel === '1') {
                const s = document.getElementById('cat_gasto');
                if (s) { s.value = ''; s.dispatchEvent(new Event('change')); }
            } else if (nivel === '2') {
                const s = document.getElementById('subcat_gasto');
                if (s) { s.value = ''; s.dispatchEvent(new Event('change')); }
            }
            cambiarNivelGestion();
            document.getElementById('mg_parent').value = pId;
            renderListaCategorias();
            Swal.fire('Borrado', 'Categoría eliminada', 'success');
        } else {
            Swal.fire('Error', d.message, 'error');
        }
    } catch(e) {
        Swal.fire('Error', 'Error de red', 'error');
    }
}

window.editarCategoria = async function(id, nivel, oldName) {
    const { value: newName } = await Swal.fire({
        title: 'Editar Categoría',
        input: 'text',
        inputLabel: 'Nuevo nombre',
        inputValue: oldName,
        showCancelButton: true,
        target: document.getElementById('modalCategorias'),
        inputValidator: (value) => {
            if (!value) return 'El nombre es obligatorio';
        }
    });

    if (newName && newName !== oldName) {
        try {
            const res = await fetch('../api/finanzas_api.pl', {
                method: 'POST',
                headers: {'Content-Type': 'application/x-www-form-urlencoded'},
                body: new URLSearchParams({ action: 'edit_categoria', id: id, nivel: nivel, nombre: newName })
            });
            const data = await res.json();
            if (data.success) {
                const pId = document.getElementById('mg_parent') ? document.getElementById('mg_parent').value : '';
                await cargarCategoriasGastos(true);
                cambiarNivelGestion();
                if (pId && document.getElementById('mg_parent')) {
                    document.getElementById('mg_parent').value = pId;
                }
                renderListaCategorias();
                Swal.fire({
                    title: 'Guardado',
                    text: 'Categoría editada',
                    icon: 'success',
                    target: document.getElementById('modalCategorias')
                });
            } else {
                Swal.fire({
                    title: 'Error',
                    text: data.message || 'Error al editar',
                    icon: 'error',
                    target: document.getElementById('modalCategorias')
                });
            }
        } catch(e) {
            console.error(e);
            Swal.fire({
                title: 'Error',
                text: 'Fallo de conexión',
                icon: 'error',
                target: document.getElementById('modalCategorias')
            });
        }
    }
}


// ==========================================
// SPA: GESTION DE ORIGENES DE DINERO
// ==========================================
let origenesDinero = [];

window.cargarOrigenesDinero = async function(isSelect = false) {
    try {
        const res = await fetch('../api/finanzas_api.pl', {
            method: 'POST',
            body: new URLSearchParams({ action: 'get_origenes_dinero' })
        });
        const d = await res.json();
        if (d.success) {
            origenesDinero = d.origenes || [];
            
            const sel = document.getElementById('origen_gasto');
            if (sel) {
                const cur = sel.value;
                sel.innerHTML = '<option value="">Seleccione...</option>';
                origenesDinero.forEach(o => {
                    sel.innerHTML += `<option value="${o.id}">${o.nombre}</option>`;
                });
                if (cur) sel.value = cur;
            }
            if (!isSelect) {
                renderListaOrigenesDinero();
            }
        }
    } catch(e) {
        console.error("Error al cargar origenes", e);
    }
}

window.renderListaOrigenesDinero = function() {
    const tbody = document.getElementById('tbodyOrigenesDinero');
    if (!tbody) return;
    tbody.innerHTML = '';
    
    if (origenesDinero.length === 0) {
        tbody.innerHTML = '<tr><td colspan="2" class="text-center text-muted">No hay orígenes registrados</td></tr>';
        return;
    }
    
    origenesDinero.forEach(item => {
        tbody.innerHTML += `
            <tr>
                <td class="fw-medium">${item.nombre} <small class="text-muted d-block">${item.desc}</small></td>
                <td class="text-end">
                    <button class="btn btn-sm btn-outline-primary border-0 me-1" onclick="editarOrigenDinero('${item.id}', '${item.nombre.replace(/'/g, "\\'")}', '${item.desc.replace(/'/g, "\\'")}')"><i class="bi bi-pencil"></i></button>
                    <button class="btn btn-sm btn-outline-danger border-0" onclick="borrarOrigenDinero('${item.id}')"><i class="bi bi-trash"></i></button>
                </td>
            </tr>
        `;
    });
}

window.abrirModalOrigenesDinero = function() {
    const el = document.getElementById('modalOrigenesDinero');
    if (!el) return;
    $(el).appendTo('body');
    
    document.getElementById('od_nombre').value = '';
    cargarOrigenesDinero();
    
    const modalGastoEl = document.getElementById('modalGasto');
    
    const reabrirGastoHandler = function() {
        el.removeEventListener('hidden.bs.modal', reabrirGastoHandler);
        if (modalGastoEl) {
            const mg = bootstrap.Modal.getInstance(modalGastoEl) || new bootstrap.Modal(modalGastoEl);
            mg.show();
        }
    };
    
    if (modalGastoEl && modalGastoEl.classList.contains('show')) {
        const mg = bootstrap.Modal.getInstance(modalGastoEl);
        if (mg) {
            const onHidden = function() {
                modalGastoEl.removeEventListener('hidden.bs.modal', onHidden);
                const mo = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
                mo.show();
                el.addEventListener('hidden.bs.modal', reabrirGastoHandler);
            };
            modalGastoEl.addEventListener('hidden.bs.modal', onHidden);
            mg.hide();
        }
    } else {
        const mo = bootstrap.Modal.getInstance(el) || new bootstrap.Modal(el);
        mo.show();
    }
}

window.agregarOrigenDinero = async function() {
    const nombre = document.getElementById('od_nombre').value.trim();
    if (!nombre) {
        Swal.fire('Atención', 'Ingrese un nombre', 'warning');
        return;
    }
    
    try {
        const params = new URLSearchParams({ action: 'add_origen_dinero', nombre: nombre });
        const res = await fetch('../api/finanzas_api.pl', { method: 'POST', body: params });
        const d = await res.json();
        
        if (d.success) {
            document.getElementById('od_nombre').value = '';
            await cargarOrigenesDinero();
        } else {
            Swal.fire('Error', d.message, 'error');
        }
    } catch(e) {
        Swal.fire('Error', 'Error de red', 'error');
    }
}

window.borrarOrigenDinero = async function(id) {
    const { isConfirmed } = await Swal.fire({
        title: '¿Borrar Origen de Dinero?',
        text: 'Se verificará que no existan gastos asociados.',
        icon: 'warning',
        showCancelButton: true,
        confirmButtonText: 'Sí, borrar',
        cancelButtonText: 'Cancelar'
    });
    
    if (!isConfirmed) return;
    
    try {
        const params = new URLSearchParams({ action: 'delete_origen_dinero', id: id });
        const res = await fetch('../api/finanzas_api.pl', { method: 'POST', body: params });
        const d = await res.json();
        
        if (d.success) {
            await cargarOrigenesDinero();
            Swal.fire('Borrado', 'Origen eliminado', 'success');
        } else {
            Swal.fire({
                title: 'No se puede eliminar',
                text: d.message,
                icon: 'error',
                confirmButtonColor: '#3085d6',
                confirmButtonText: 'Entendido'
            });
        }
    } catch(e) {
        Swal.fire('Error', 'Error de red', 'error');
    }
}

window.editarOrigenDinero = async function(id, oldName, oldDesc) {
    const { value: newName } = await Swal.fire({
        title: 'Editar Origen de Dinero',
        input: 'text',
        inputLabel: 'Nombre del origen',
        inputValue: oldName,
        showCancelButton: true,
        target: document.getElementById('modalOrigenesDinero') || document.body,
        inputValidator: (value) => {
            if (!value) return 'El nombre es obligatorio';
        }
    });

    if (newName) {
        try {
            const res = await fetch('../api/finanzas_api.pl', {
                method: 'POST',
                headers: {'Content-Type': 'application/x-www-form-urlencoded'},
                body: new URLSearchParams({ action: 'edit_origen_dinero', id: id, nombre: newName, desc: oldDesc })
            });
            const data = await res.json();
            if (data.success) {
                await cargarOrigenesDinero(false);
                renderListaOrigenesDinero();
                Swal.fire('Guardado', 'Origen editado', 'success');
            } else {
                Swal.fire('Error', data.message || 'Error al editar', 'error');
            }
        } catch(e) {
            console.error(e);
            Swal.fire('Error', 'Fallo de conexión', 'error');
        }
    }
}


window.cargarDashboardKPIs = function(f_inicio, f_fin) {
    if (document.getElementById('kpiIngresosTotales')) {
        const refreshIcon = document.getElementById('dashRefreshIcon');
        if (refreshIcon) refreshIcon.classList.add('bi-spin');

        const params = new URLSearchParams({ action: 'get_dashboard' });
        if (f_inicio) params.append('f_inicio', f_inicio);
        if (f_fin) params.append('f_fin', f_fin);

        fetch('../api/finanzas_api.pl', { method: 'POST', body: params, credentials: 'same-origin' })
            .then(r => r.json())
            .then(dash => {
                if (refreshIcon) refreshIcon.classList.remove('bi-spin');
                if (dash.success) {
                    const eIT = document.getElementById('kpiIngresosTotales');
                    const eCC = document.getElementById('kpiCuentasCobrar');
                    const eCCE = document.getElementById('kpiCxcEstado');
                    const eF = document.getElementById('kpiFacturacion');
                    const eEC = document.getElementById('kpiEficiencia');
                    const eEgresos = document.getElementById('kpiTotalEgresos');
                    const eCotizaciones = document.getElementById('kpiPresupuestosActivos');
                    const eUtilidad = document.getElementById('kpiUtilidadNeta');
                    const eMargenSub = document.getElementById('kpiMargenSubtexto');
                    const eRecibosTot = document.getElementById('kpiTotalRecibos');
                    const eRecibosHoy = document.getElementById('kpiRecibosHoyBadge');
                    const eTicketProm = document.getElementById('kpiTicketPromedio');
                    
                    if (eIT) eIT.innerText = formatter.format(dash.ingresos || 0);
                    if (eEgresos) eEgresos.innerText = formatter.format(dash.gastos || 0);
                    if (eCotizaciones) eCotizaciones.innerText = formatter.format(dash.cotizaciones || 0);
                    if (eCC) eCC.innerText = formatter.format(dash.cxc || 0);
                    if (eCCE) eCCE.innerText = formatter.format(dash.cxc_estado || 0);
                    if (eF) eF.innerText = formatter.format(dash.facturacion !== undefined ? dash.facturacion : 0);

                    // Utilidad Neta
                    const utilidad = (dash.utilidad !== undefined) ? dash.utilidad : ((dash.ingresos || 0) - (dash.gastos || 0));
                    if (eUtilidad) {
                        eUtilidad.innerText = formatter.format(utilidad);
                        eUtilidad.className = utilidad >= 0 ? 'kpi-valor text-success fw-bold' : 'kpi-valor text-danger fw-bold';
                    }
                    if (eMargenSub) {
                        const margen = (dash.ingresos && dash.ingresos > 0) ? ((utilidad / dash.ingresos) * 100).toFixed(1) : 0;
                        eMargenSub.innerHTML = `Margen: <span class="fw-bold ${margen >= 0 ? 'text-success' : 'text-danger'}">${margen}%</span>`;
                    }

                    // Recibos Emitidos
                    if (eRecibosTot) eRecibosTot.innerText = (dash.recibos_periodo || 0).toLocaleString();
                    if (eRecibosHoy) eRecibosHoy.innerText = `Hoy: ${dash.recibos_hoy || 0}`;
                    if (eTicketProm) eTicketProm.innerText = `(Prom: ${formatter.format(dash.ticket_promedio || 0)})`;

                    // Eficiencia de Cobro
                    if (eEC) {
                        let cargos_totales = (dash.ingresos || 0) + (dash.cxc || 0);
                        let eff = cargos_totales > 0 ? (dash.ingresos / cargos_totales * 100) : 0;
                        eEC.innerText = eff.toFixed(1) + '%';
                    }

                    // Cinta ejecutiva condicional de Custodia de Controles (Cuenta Puente)
                    const cardCust = document.getElementById('cardCustodiaControlesResumen');
                    if (cardCust && dash.custodia_controles) {
                        const c = dash.custodia_controles;
                        if (c.tiene_actividad) {
                            cardCust.classList.remove('d-none');
                            const elDep = document.getElementById('kpiCustodiaDepositos');
                            const elRee = document.getElementById('kpiCustodiaReembolsos');
                            const elSal = document.getElementById('kpiCustodiaSaldoVivo');
                            const elPnd = document.getElementById('kpiCustodiaPendientesBadge');
                            if (elDep) elDep.innerText = formatter.format(c.depositos_periodo || 0);
                            if (elRee) elRee.innerText = formatter.format(c.reembolsos_periodo || 0);
                            if (elSal) elSal.innerText = formatter.format(c.saldo_custodia_abierto || 0);
                            if (elPnd) elPnd.innerText = `${c.pendientes_count || 0} pend.`;
                        } else {
                            cardCust.classList.add('d-none');
                        }
                    }

                    // Gráficos con Datos Reales
                    if (typeof actualizarPieChartDashboard === 'function') {
                        actualizarPieChartDashboard(dash.ingresos || 0, dash.gastos || 0);
                    }
                    if (typeof renderEvolucionIngresosGlobal === 'function') {
                        renderEvolucionIngresosGlobal(dash.chart_series);
                    }
                }
            })
            .catch(err => {
                if (refreshIcon) refreshIcon.classList.remove('bi-spin');
                console.error("Error cargando dashboard:", err);
            });
    }
};

window.seleccionarPeriodoDashboard = function(tipo, btnEl) {
    if (btnEl) {
        document.querySelectorAll('#filterPillsGroup .btn-filter-pill').forEach(b => {
            b.classList.remove('active', 'btn-primary');
            b.classList.add('btn-light', 'text-secondary');
            b.style.removeProperty('background-color');
            b.style.removeProperty('color');
            b.style.removeProperty('border-color');
        });
        btnEl.classList.remove('btn-light', 'text-secondary');
        btnEl.classList.add('active');
    }

    const now = new Date();
    let fInicio = '';
    let fFin = '';

    const pad = n => n.toString().padStart(2, '0');
    const toYMD = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

    if (tipo === 'hoy') {
        fInicio = toYMD(now);
        fFin = toYMD(now);
    } else if (tipo === 'semana') {
        const d = new Date(now);
        const day = d.getDay();
        const diff = d.getDate() - day + (day === 0 ? -6 : 1);
        const monday = new Date(d.setDate(diff));
        const sunday = new Date(monday);
        sunday.setDate(monday.getDate() + 6);
        fInicio = toYMD(monday);
        fFin = toYMD(sunday);
    } else if (tipo === 'mes') {
        const firstDay = new Date(now.getFullYear(), now.getMonth(), 1);
        const lastDay = new Date(now.getFullYear(), now.getMonth() + 1, 0);
        fInicio = toYMD(firstDay);
        fFin = toYMD(lastDay);
    } else if (tipo === 'ano') {
        const firstDay = new Date(now.getFullYear(), 0, 1);
        const lastDay = new Date(now.getFullYear(), 11, 31);
        fInicio = toYMD(firstDay);
        fFin = toYMD(lastDay);
    } else if (tipo === 'todo') {
        fInicio = '';
        fFin = '';
    }

    const inStart = document.getElementById('dashFechaInicio');
    const inEnd = document.getElementById('dashFechaFin');
    if (inStart) inStart.value = fInicio;
    if (inEnd) inEnd.value = fFin;

    window.cargarDashboardKPIs(fInicio, fFin);
};

window.aplicarRangoManualDashboard = function() {
    const fInicio = document.getElementById('dashFechaInicio')?.value || '';
    const fFin = document.getElementById('dashFechaFin')?.value || '';
    
    document.querySelectorAll('#filterPillsGroup .btn-filter-pill').forEach(b => {
        b.classList.remove('active', 'btn-primary');
        b.classList.add('btn-light', 'text-secondary');
        b.style.removeProperty('background-color');
        b.style.removeProperty('color');
        b.style.removeProperty('border-color');
    });

    window.cargarDashboardKPIs(fInicio, fFin);
};

var pieFinanzasInstance = pieFinanzasInstance || null;
function actualizarPieChartDashboard(ingresos, egresos) {
    const canvas = document.getElementById('pieResumenFinanzas');
    if (!canvas) return;
    
    if (pieFinanzasInstance) {
        pieFinanzasInstance.destroy();
    }
    
    const centerVal = document.getElementById('pieCenterValFinanzas');
    if(centerVal) centerVal.innerText = formatter.format(ingresos + egresos);
    
    const legIngresos = document.getElementById('legIngresosFinanzas');
    const legEgresos = document.getElementById('legEgresosFinanzas');
    if(legIngresos) legIngresos.innerText = formatter.format(ingresos);
    if(legEgresos) legEgresos.innerText = formatter.format(egresos);
    
    const ctx = canvas.getContext('2d');
    
    // Metallic Green (Ingresos)
    const gradVerde = ctx.createLinearGradient(0, 0, 0, 160);
    gradVerde.addColorStop(0, '#00FF7F');
    gradVerde.addColorStop(0.5, '#007A3D');
    gradVerde.addColorStop(1, '#003D1F');
    
    // Metallic Red (Egresos)
    const gradRojo = ctx.createLinearGradient(0, 0, 0, 160);
    gradRojo.addColorStop(0, '#FF4D4D');
    gradRojo.addColorStop(0.5, '#A63A3A');
    gradRojo.addColorStop(1, '#5C0000');

    // Bevel Gradient for Border
    const borderGrad = ctx.createLinearGradient(0, 0, 0, 160);
    borderGrad.addColorStop(0, 'rgba(255, 255, 255, 0.85)');
    borderGrad.addColorStop(0.2, 'rgba(255, 255, 255, 0.3)');
    borderGrad.addColorStop(0.8, 'rgba(0, 0, 0, 0.15)');
    borderGrad.addColorStop(1, 'rgba(0, 0, 0, 0.7)');

    const dashboard3DPlugin = {
        id: 'dashboard3DPlugin',
        beforeDraw: (chart) => {
            const chartCtx = chart.ctx;
            chartCtx.save();
            // Sombra base suave
            chartCtx.shadowColor = 'rgba(0, 0, 0, 0.4)';
            chartCtx.shadowBlur = 20;
            chartCtx.shadowOffsetX = 0;
            chartCtx.shadowOffsetY = 15;
        },
        afterDraw: (chart) => {
            chart.ctx.restore();
            if (!chart.getDatasetMeta(0).data[0]) return;
            const ctx = chart.ctx;
            const x = chart.chartArea.left + chart.chartArea.width / 2;
            const y = chart.chartArea.top + chart.chartArea.height / 2;
            const outerRadius = chart.getDatasetMeta(0).data[0].outerRadius;
            const innerRadius = chart.getDatasetMeta(0).data[0].innerRadius;
            const thickness = outerRadius - innerRadius;

            ctx.save();
            
            // 1. Efecto Extrusión/Bisel Exterior (Outer Bevel)
            ctx.beginPath();
            ctx.arc(x, y, outerRadius - 1, 0, Math.PI * 2);
            ctx.lineWidth = 4;
            const outerBevelGrad = ctx.createLinearGradient(x, y - outerRadius, x, y + outerRadius);
            outerBevelGrad.addColorStop(0, 'rgba(255, 255, 255, 0.85)'); // Resplandor metálico puro
            outerBevelGrad.addColorStop(0.2, 'rgba(255, 255, 255, 0)');
            outerBevelGrad.addColorStop(0.8, 'rgba(0, 0, 0, 0)');
            outerBevelGrad.addColorStop(1, 'rgba(0, 0, 0, 0.5)'); 
            ctx.strokeStyle = outerBevelGrad;
            ctx.globalCompositeOperation = 'source-over';
            ctx.stroke();

            // 2. Efecto Extrusión/Bisel Interior (Inner Bevel)
            ctx.beginPath();
            ctx.arc(x, y, innerRadius + 1, 0, Math.PI * 2);
            ctx.lineWidth = 4;
            const innerBevelGrad = ctx.createLinearGradient(x, y - innerRadius, x, y + innerRadius);
            innerBevelGrad.addColorStop(0, 'rgba(0, 0, 0, 0.5)'); 
            innerBevelGrad.addColorStop(0.2, 'rgba(0, 0, 0, 0)');
            innerBevelGrad.addColorStop(0.8, 'rgba(255, 255, 255, 0)');
            innerBevelGrad.addColorStop(1, 'rgba(255, 255, 255, 0.85)'); 
            ctx.strokeStyle = innerBevelGrad;
            ctx.stroke();

            // 3. Brillo Especular Superior (Glossy Highlight)
            ctx.beginPath();
            ctx.arc(x, y, outerRadius, Math.PI, Math.PI * 2);
            ctx.arc(x, y, innerRadius, Math.PI * 2, Math.PI, true);
            ctx.closePath();
            
            const glossTop = ctx.createLinearGradient(x, y - outerRadius, x, y);
            glossTop.addColorStop(0, 'rgba(255, 255, 255, 0.7)'); // Destello fuerte arriba
            glossTop.addColorStop(0.2, 'rgba(255, 255, 255, 0.1)'); // Corte brusco (metálico)
            glossTop.addColorStop(0.3, 'rgba(255, 255, 255, 0)');
            ctx.fillStyle = glossTop;
            ctx.fill();

            // 4. Reflejo Secundario Inferior
            ctx.beginPath();
            ctx.arc(x, y, outerRadius, 0, Math.PI);
            ctx.arc(x, y, innerRadius, Math.PI, 0, true);
            ctx.closePath();
            
            const glossBottom = ctx.createLinearGradient(x, y, x, y + outerRadius);
            glossBottom.addColorStop(0, 'rgba(0, 0, 0, 0)');
            glossBottom.addColorStop(0.7, 'rgba(0, 0, 0, 0.1)');
            glossBottom.addColorStop(1, 'rgba(0, 0, 0, 0.4)');
            ctx.fillStyle = glossBottom;
            ctx.fill();

            ctx.restore();
        }
    };

    pieFinanzasInstance = new Chart(ctx, {
        type: 'doughnut',
        plugins: [dashboard3DPlugin],
        data: {
            labels: ['Ingresos', 'Egresos'],
            datasets: [{
                data: [ingresos, egresos],
                backgroundColor: [gradVerde, gradRojo],
                borderColor: [borderGrad, borderGrad],
                borderWidth: 4,
                hoverOffset: 6
            }]
        },
        options: {
            responsive: true,
            maintainAspectRatio: false,
            cutout: '58%',
            layout: { padding: 12 },
            plugins: {
                legend: { display: false },
                tooltip: {
                    callbacks: {
                        label: function(context) {
                            return context.label + ': ' + formatter.format(context.raw);
                        }
                    }
                }
            }
        }
    });
}
