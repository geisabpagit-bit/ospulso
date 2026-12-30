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

    function parseMoney(v) {
        const n = parseFloat(String(v == null ? '0' : v).replace(/[^0-9.\-]/g, ''));
        return isNaN(n) ? 0 : n;
    }

    function fmtMoney(n) {
        const neg = n < 0 ? '-' : '';
        return neg + '$' + Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    function fmtIsoDate(d) {
        const y = d.getFullYear();
        const m = String(d.getMonth() + 1).padStart(2, '0');
        const day = String(d.getDate()).padStart(2, '0');
        return `${y}-${m}-${day}`;
    }

    function badge(val) {
        const txt = String(val == null ? '' : val).trim();
        if (!txt) return '';
        const low = txt.toLowerCase();
        let tone = 'neu';
        if (/^(activo|activa|habilitado|confirmada|al corriente|enviado|resuelto|cerrado|baja|reactivar)$/.test(low) || low.includes('exitoso')) {
            tone = 'ok';
        } else if (/^(prospecto|en proceso|esperando cliente|fallback local|omitida_satelite|media|en gracia|mensual|anual|trimestral|semestral)$/.test(low) || low.includes('local') || low.includes('sat')) {
            tone = 'info';
        } else if (/^(por vencer|pendiente|1-15|16-30|alta|solicitada|suspendida)/.test(low)) {
            tone = 'warn';
        } else if (/^(cancelada|bloqueado|error|cr|vencid|31-60|\+60|suspender)/.test(low)) {
            tone = 'err';
        }
        return `<span class="crm-rep-badge crm-rep-badge-${tone}">${esc(txt)}</span>`;
    }

    function stack(primary, secondary, align) {
        const cls = align === 'right' ? ' align-end' : (align === 'center' ? ' align-center' : '');
        const subHtml = secondary ? `<span class="crm-rep-secondary">${secondary}</span>` : '';
        return `<div class="crm-rep-stack${cls}"><span class="crm-rep-primary">${primary}</span>${subHtml}</div>`;
    }

    function plainJoin(a, b) {
        const sa = String(a == null ? '' : a).trim();
        const sb = String(b == null ? '' : b).trim();
        return sb ? `${sa} — ${sb}` : sa;
    }

    // =========================================================================
    // DEFINICIONES JERÁRQUICAS POR REPORTE (6 columnas limpias, 0 desbordamiento)
    // Homologado con vistas tabulares de finanzas.pl (tab=ingresos)
    // =========================================================================
    function getReportSchema(repKey, rows) {
        const sumCol = function (key) {
            return (rows || []).reduce(function (acc, r) { return acc + parseMoney(r[key]); }, 0);
        };
        const sumInt = function (key) {
            return (rows || []).reduce(function (acc, r) { return acc + (parseInt(r[key], 10) || 0); }, 0);
        };

        switch (repKey) {
            case 'r01_cartera':
                return {
                    columns: [
                        {
                            label: 'Cliente / Folio', width: '28%',
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.nombre), `${esc(r.id_cliente)} &bull; Reg: ${esc(r.fecha)}`)
                                    : plainJoin(r.nombre, r.id_cliente);
                            }
                        },
                        {
                            label: 'Perfil y Origen', width: '22%',
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.tipo), `Origen: ${esc(r.origen)}`)
                                    : plainJoin(r.tipo, r.origen);
                            }
                        },
                        {
                            label: 'Ejecutivo', width: '16%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.ejecutivo) : (r.ejecutivo || ''); }
                        },
                        {
                            label: 'Tenant SaaS', width: '14%', align: 'center', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? (String(r.tenant || '').includes('Sat') ? badge(r.tenant) : `<span class="crm-rep-secondary">${esc(r.tenant)}</span>`)
                                    : (r.tenant || '');
                            }
                        },
                        {
                            label: 'Estado', width: '10%', align: 'center', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? badge(r.estado) : (r.estado || ''); }
                        },
                        {
                            label: 'Subs. Activas', width: '10%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? `<span class="crm-rep-amount">${esc(r.subs_activas)}</span>` : String(r.subs_activas || 0);
                            }
                        }
                    ],
                    tfoot: [
                        { colspan: 5, align: 'right', text: `Total Cartera (${rows.length} clientes):` },
                        { colspan: 1, align: 'right', accent: true, text: `${sumInt('subs_activas')} activas` }
                    ]
                };

            case 'r02_mrr_plan':
                return {
                    columns: [
                        {
                            label: 'Plan / Producto', width: '32%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.plan), esc(r.producto)) : plainJoin(r.plan, r.producto);
                            }
                        },
                        {
                            label: 'Periodicidad', width: '12%', align: 'center', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? badge(r.periodicidad) : (r.periodicidad || ''); }
                        },
                        {
                            label: 'Subs.', width: '8%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount">${esc(r.subs)}</span>` : String(r.subs || 0); }
                        },
                        {
                            label: 'MRR Normalizado', width: '16%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount crm-rep-amount-teal">${esc(r.mrr)}</span>` : (r.mrr || ''); }
                        },
                        {
                            label: 'ARR Anualizado', width: '16%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount">${esc(r.arr)}</span>` : (r.arr || ''); }
                        },
                        {
                            label: 'Ticket / % Part.', width: '16%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.ticket_prom), `Part: ${esc(r.participacion)}`, 'right')
                                    : plainJoin(r.ticket_prom, r.participacion);
                            }
                        }
                    ],
                    tfoot: [
                        { colspan: 2, align: 'right', text: 'Totales Vigentes:' },
                        { colspan: 1, align: 'right', text: `${sumInt('subs')}` },
                        { colspan: 1, align: 'right', accent: true, text: fmtMoney(sumCol('mrr')) },
                        { colspan: 1, align: 'right', text: fmtMoney(sumCol('arr')) },
                        { colspan: 1, align: 'right', text: '100.0%' }
                    ]
                };

            case 'r03_ingresos':
                return {
                    columns: [
                        {
                            label: 'Folio / Fecha', width: '14%', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.id_pago), esc(r.fecha)) : plainJoin(r.id_pago, r.fecha);
                            }
                        },
                        {
                            label: 'Cliente', width: '30%',
                            render: function (_d, t, r) {
                                return t === 'display' ? `<span class="crm-rep-primary">${esc(r.cliente)}</span>` : (r.cliente || '');
                            }
                        },
                        {
                            label: 'Método / Referencia', width: '20%',
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.metodo), `Ref: ${esc(r.referencia)}`)
                                    : plainJoin(r.metodo, r.referencia);
                            }
                        },
                        {
                            label: 'Registró', width: '10%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.usuario) : (r.usuario || ''); }
                        },
                        {
                            label: 'Aplicado / Favor', width: '14%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.aplicado), `Favor: ${esc(r.saldo_fav)}`, 'right')
                                    : plainJoin(r.aplicado, r.saldo_fav);
                            }
                        },
                        {
                            label: 'Importe Cobrado', width: '12%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? `<span class="crm-rep-amount crm-rep-amount-teal">${esc(r.recibido)}</span>`
                                    : (r.recibido || '');
                            }
                        }
                    ],
                    tfoot: [
                        { colspan: 4, align: 'right', text: `Total Ingresos Cobrados (${rows.length} pagos):` },
                        { colspan: 1, align: 'right', text: fmtMoney(sumCol('aplicado')) },
                        { colspan: 1, align: 'right', accent: true, text: fmtMoney(sumCol('recibido')) }
                    ]
                };

            case 'r04_morosidad':
                return {
                    columns: [
                        {
                            label: 'Cargo / Límite', width: '15%', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.id_cargo), `Lím: ${esc(r.fecha_lim)}`) : plainJoin(r.id_cargo, r.fecha_lim);
                            }
                        },
                        {
                            label: 'Cliente / Suscripción', width: '24%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.cliente), esc(r.sub_id)) : plainJoin(r.cliente, r.sub_id);
                            }
                        },
                        {
                            label: 'Concepto', width: '21%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.concepto) : (r.concepto || ''); }
                        },
                        {
                            label: 'Antigüedad', width: '14%', align: 'center', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(badge(r.bucket), `${esc(r.dias)} día(s)`, 'center')
                                    : plainJoin(r.bucket, `${r.dias}d`);
                            }
                        },
                        {
                            label: 'Importe / Pagado', width: '14%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.importe), `Pag: ${esc(r.pagado)}`, 'right')
                                    : plainJoin(r.importe, r.pagado);
                            }
                        },
                        {
                            label: 'Saldo Pendiente', width: '12%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? `<span class="crm-rep-amount crm-rep-amount-danger">${esc(r.saldo)}</span>`
                                    : (r.saldo || '');
                            }
                        }
                    ],
                    tfoot: [
                        { colspan: 5, align: 'right', text: `Total Cartera por Cobrar (${rows.length} cargos):` },
                        { colspan: 1, align: 'right', accent: true, text: fmtMoney(sumCol('saldo')) }
                    ]
                };

            case 'r05_vencimientos':
                return {
                    columns: [
                        {
                            label: 'Suscripción / Vence', width: '16%', nowrap: true,
                            render: function (_d, t, r) {
                                const dTxt = Number(r.dias_rest) >= 0 ? `En ${r.dias_rest}d` : `Hace ${Math.abs(Number(r.dias_rest))}d`;
                                return t === 'display'
                                    ? stack(esc(r.id_sub), `${esc(r.fecha_fin)} (${esc(dTxt)})`)
                                    : plainJoin(r.id_sub, r.fecha_fin);
                            }
                        },
                        {
                            label: 'Cliente', width: '25%',
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-primary">${esc(r.cliente)}</span>` : (r.cliente || ''); }
                        },
                        {
                            label: 'Producto / Plan', width: '24%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.plan) : (r.plan || ''); }
                        },
                        {
                            label: 'Política / Periodo', width: '13%', align: 'center', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(esc(r.politica), esc(r.periodicidad), 'center')
                                    : plainJoin(r.politica, r.periodicidad);
                            }
                        },
                        {
                            label: 'Estado', width: '10%', align: 'center', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? badge(r.estado_calc) : (r.estado_calc || ''); }
                        },
                        {
                            label: 'Importe Neto', width: '12%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? `<span class="crm-rep-amount crm-rep-amount-teal">${esc(r.importe)}</span>`
                                    : (r.importe || '');
                            }
                        }
                    ],
                    tfoot: [
                        { colspan: 5, align: 'right', text: `Total Renovaciones Proyectadas (${rows.length}):` },
                        { colspan: 1, align: 'right', accent: true, text: fmtMoney(sumCol('importe')) }
                    ]
                };

            case 'r06_churn':
                return {
                    columns: [
                        {
                            label: 'Suscripción / Fecha', width: '14%', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.id_sub), esc(r.fecha_act)) : plainJoin(r.id_sub, r.fecha_act);
                            }
                        },
                        {
                            label: 'Cliente / Ejecutivo', width: '24%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.cliente), `Ej: ${esc(r.ejecutivo)}`) : plainJoin(r.cliente, r.ejecutivo);
                            }
                        },
                        {
                            label: 'Plan', width: '16%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.plan) : (r.plan || ''); }
                        },
                        {
                            label: 'Motivo Auditable', width: '22%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.motivo) : (r.motivo || ''); }
                        },
                        {
                            label: 'Admin / Acceso', width: '12%', align: 'center', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? stack(badge(r.estado_adm), esc(r.estado_acc), 'center')
                                    : plainJoin(r.estado_adm, r.estado_acc);
                            }
                        },
                        {
                            label: 'MRR Impactado', width: '12%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display'
                                    ? `<span class="crm-rep-amount crm-rep-amount-danger">${esc(r.mrr_impacto)}</span>`
                                    : (r.mrr_impacto || '');
                            }
                        }
                    ],
                    tfoot: [
                        { colspan: 5, align: 'right', text: `MRR Impactado Total (${rows.length} suscripciones):` },
                        { colspan: 1, align: 'right', accent: true, text: fmtMoney(sumCol('mrr_impacto')) }
                    ]
                };

            case 'r07_productividad':
                return {
                    columns: [
                        {
                            label: 'Ejecutivo Comercial', width: '24%',
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-primary">${esc(r.ejecutivo)}</span>` : (r.ejecutivo || ''); }
                        },
                        {
                            label: 'Cartera / Conversión', width: '22%',
                            render: function (_d, t, r) {
                                const det = `${r.activos} act / ${r.prospectos} pros &bull; Conv: ${r.conversion}`;
                                return t === 'display'
                                    ? stack(`${esc(r.clientes)} cliente(s)`, det)
                                    : `${r.clientes} (${r.conversion})`;
                            }
                        },
                        {
                            label: 'Subs. Activas', width: '10%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount">${esc(r.subs_act)}</span>` : String(r.subs_act || 0); }
                        },
                        {
                            label: 'MRR Vigente', width: '15%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount">${esc(r.mrr)}</span>` : (r.mrr || ''); }
                        },
                        {
                            label: 'Cobranza Real', width: '15%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount crm-rep-amount-teal">${esc(r.cobrado)}</span>` : (r.cobrado || ''); }
                        },
                        {
                            label: 'CXC Pendiente', width: '14%', align: 'right', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? `<span class="crm-rep-amount">${esc(r.cxc)}</span>` : (r.cxc || ''); }
                        }
                    ],
                    tfoot: [
                        { colspan: 2, align: 'right', text: `Totales (${rows.length} ejecutivos):` },
                        { colspan: 1, align: 'right', text: `${sumInt('subs_act')}` },
                        { colspan: 1, align: 'right', text: fmtMoney(sumCol('mrr')) },
                        { colspan: 1, align: 'right', accent: true, text: fmtMoney(sumCol('cobrado')) },
                        { colspan: 1, align: 'right', text: fmtMoney(sumCol('cxc')) }
                    ]
                };

            case 'r08_acceso':
                return {
                    columns: [
                        {
                            label: 'Folio / Solicitud', width: '15%', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.id_acceso), esc(r.fecha)) : plainJoin(r.id_acceso, r.fecha);
                            }
                        },
                        {
                            label: 'Cliente / Tenant', width: '24%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.cliente), `Tenant ${esc(r.tenant)}`) : plainJoin(r.cliente, r.tenant);
                            }
                        },
                        {
                            label: 'Operación / Sub.', width: '14%', align: 'center', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(badge(r.operacion), esc(r.sub_id), 'center') : plainJoin(r.operacion, r.sub_id);
                            }
                        },
                        {
                            label: 'Motivo / Resultado Técnico', width: '25%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.motivo), esc(r.resultado)) : plainJoin(r.motivo, r.resultado);
                            }
                        },
                        {
                            label: 'Operador', width: '10%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.usuario) : (r.usuario || ''); }
                        },
                        {
                            label: 'Estado', width: '12%', align: 'center', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? badge(r.estado) : (r.estado || ''); }
                        }
                    ],
                    tfoot: [
                        { colspan: 6, align: 'right', text: `Total Eventos de Acceso Auditados: ${rows.length}` }
                    ]
                };

            case 'r09_comunicaciones':
                return {
                    columns: [
                        {
                            label: 'Folio / Fecha', width: '15%', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.id_log), esc(r.fecha)) : plainJoin(r.id_log, r.fecha);
                            }
                        },
                        {
                            label: 'Cliente / Destinatario', width: '24%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.cliente), esc(r.destino)) : plainJoin(r.cliente, r.destino);
                            }
                        },
                        {
                            label: 'Plantilla / Canal', width: '16%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.plantilla), esc(r.canal)) : plainJoin(r.plantilla, r.canal);
                            }
                        },
                        {
                            label: 'Asunto / Detalle', width: '23%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.detalle) : (r.detalle || ''); }
                        },
                        {
                            label: 'Proceso', width: '10%',
                            render: function (_d, t, r) { return t === 'display' ? esc(r.usuario) : (r.usuario || ''); }
                        },
                        {
                            label: 'Estado', width: '12%', align: 'center', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? badge(r.estado) : (r.estado || ''); }
                        }
                    ],
                    tfoot: [
                        { colspan: 6, align: 'right', text: `Total Comunicaciones en Periodo: ${rows.length}` }
                    ]
                };

            case 'r10_tickets':
                return {
                    columns: [
                        {
                            label: 'Ticket / Apertura', width: '15%', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.id_ticket), esc(r.apertura)) : plainJoin(r.id_ticket, r.apertura);
                            }
                        },
                        {
                            label: 'Cliente / Categoría', width: '27%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.cliente), esc(r.categoria)) : plainJoin(r.cliente, r.categoria);
                            }
                        },
                        {
                            label: 'Prioridad / Resp.', width: '18%',
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(badge(r.prioridad), esc(r.responsable)) : plainJoin(r.prioridad, r.responsable);
                            }
                        },
                        {
                            label: 'Seguimientos', width: '10%', align: 'right', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? `<span class="crm-rep-amount">${esc(r.seguimientos)}</span>` : String(r.seguimientos || 0);
                            }
                        },
                        {
                            label: 'SLA / Cierre', width: '18%', align: 'center', nowrap: true,
                            render: function (_d, t, r) {
                                return t === 'display' ? stack(esc(r.sla), esc(r.cierre), 'center') : plainJoin(r.sla, r.cierre);
                            }
                        },
                        {
                            label: 'Estado', width: '12%', align: 'center', nowrap: true,
                            render: function (_d, t, r) { return t === 'display' ? badge(r.estado) : (r.estado || ''); }
                        }
                    ],
                    tfoot: [
                        { colspan: 3, align: 'right', text: `Total Tickets (${rows.length}):` },
                        { colspan: 1, align: 'right', text: `${sumInt('seguimientos')} seg.` },
                        { colspan: 2, align: 'right', accent: true, text: 'Bitácora SLA /dat/crm/' }
                    ]
                };

            default:
                return null;
        }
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

    function renderDataTable(repMeta, fallbackCols, rows) {
        const wrap = document.getElementById('repTableContainer');
        const exportSlot = document.getElementById('reportesExportSlot');
        if (!wrap) return;

        if (dtInstance) {
            try { dtInstance.destroy(true); } catch (e) { /* noop */ }
            dtInstance = null;
        }
        if (exportSlot) exportSlot.innerHTML = '';

        const schema = getReportSchema(repMeta.clave, rows || []);
        let thHtml = '';
        let tfootHtml = '';
        let dtCols = [];

        if (schema) {
            thHtml = schema.columns.map(function (c) {
                const cls = c.align === 'right' ? 'text-end' : (c.align === 'center' ? 'text-center' : '');
                const w = c.width ? ` style="width:${c.width};"` : '';
                return `<th class="${cls}"${w}>${esc(c.label)}</th>`;
            }).join('');

            dtCols = schema.columns.map(function (c) {
                const classes = [];
                if (c.align === 'right')  classes.push('text-end');
                if (c.align === 'center') classes.push('text-center');
                if (c.nowrap)             classes.push('crm-rep-nowrap');
                return {
                    data: null,
                    className: classes.join(' '),
                    defaultContent: '',
                    createdCell: function (td) { td.setAttribute('data-label', c.label); },
                    render: c.render
                };
            });

            if (schema.tfoot && schema.tfoot.length) {
                const cells = schema.tfoot.map(function (tf) {
                    const cls = [
                        tf.align === 'right' ? 'text-end' : (tf.align === 'center' ? 'text-center' : ''),
                        tf.accent ? 'crm-rep-tfoot-accent' : ''
                    ].filter(Boolean).join(' ');
                    const cs = tf.colspan > 1 ? ` colspan="${tf.colspan}"` : '';
                    return `<th${cs} class="${cls}">${esc(tf.text)}</th>`;
                }).join('');
                tfootHtml = `<tfoot><tr>${cells}</tr></tfoot>`;
            }
        } else {
            const cols = (fallbackCols && fallbackCols.length) ? fallbackCols : [{ key: 'info', label: 'Información', align: 'left' }];
            thHtml = cols.map(function (c) {
                const cls = c.align === 'right' ? 'text-end' : (c.align === 'center' ? 'text-center' : '');
                return `<th class="${cls}">${esc(c.label)}</th>`;
            }).join('');
            dtCols = cols.map(function (c) {
                return {
                    data: c.key,
                    className: c.align === 'right' ? 'text-end crm-rep-num' : (c.align === 'center' ? 'text-center' : ''),
                    defaultContent: '',
                    createdCell: function (td) { td.setAttribute('data-label', c.label); },
                    render: function (val) { return esc(val); }
                };
            });
        }

        wrap.innerHTML = `
            <table id="tablaCrmReporte" class="table table-hover table-sm align-middle crm-rep-table w-100 m-0 border-0">
                <thead><tr>${thHtml}</tr></thead>
                <tbody></tbody>
                ${tfootHtml}
            </table>`;

        const exportTitle = `OSpulso CRM SaaS — ${repMeta.numero}. ${repMeta.titulo} (${repMeta.rango || 'Histórico'})`;
        const exportOpts = { orthogonal: 'export' };

        dtInstance = window.jQuery('#tablaCrmReporte').DataTable({
            data: rows || [],
            columns: dtCols,
            autoWidth: false,
            pageLength: 25,
            order: [],
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: [
                { extend: 'copyHtml5',  title: exportTitle, exportOptions: exportOpts },
                { extend: 'excelHtml5', title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, exportOptions: exportOpts },
                { extend: 'csvHtml5',   title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, exportOptions: exportOpts },
                { extend: 'pdfHtml5',   title: exportTitle, filename: `OSpulso_${repMeta.clave}_${hoyIso}`, orientation: 'landscape', pageSize: 'LETTER', exportOptions: exportOpts },
                { extend: 'print',      title: exportTitle, exportOptions: exportOpts }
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
            const titEl  = document.getElementById('repTituloTabla');
            const subEl  = document.getElementById('repSubtituloTabla');
            const iconEl = document.getElementById('repHeadIcon');
            const rngEl  = document.getElementById('repRangoBadge');
            const genEl  = document.getElementById('repGeneradoEn');

            const numStr = String(rep.numero || '').padStart(2, '0');
            if (iconEl) iconEl.innerHTML = `<i class="bi ${esc(rep.icono || 'bi-graph-up-arrow')}"></i>`;
            if (titEl)  titEl.textContent = `${numStr}. ${rep.titulo || ''}`;
            if (subEl)  subEl.textContent = rep.subtitulo || '';
            if (rngEl)  rngEl.textContent = rep.rango || 'Histórico completo';
            if (genEl)  genEl.textContent = rep.generado_en ? `Generado: ${rep.generado_en}` : '';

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
