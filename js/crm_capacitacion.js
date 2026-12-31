/* ============================================================================
   OSpulso CRM SaaS — Capacitación (js/crm_capacitacion.js)
   Biblioteca HTML5 + PDF por Perfil con Actualización 1:1 Bajo Demanda
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmCapacitacionApp');
    if (!root) return;

    var API_URL    = root.dataset.apiUrl || '../api/capacitacion_api.pl';
    var CAN_UPDATE = root.dataset.canUpdate === '1';

    var dtCap        = null;
    var perfilFiltro = 'ALL';
    var rowsCache    = [];

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function openHtmlViewer(row) {
        if (!row) return;
        document.getElementById('capViewerTitle').textContent = row.folio + ' • ' + row.title;
        document.getElementById('capViewerSub').textContent   = 'Perfil: ' + row.perfil + ' • v' + row.version + ' (' + row.date + ')';
        document.getElementById('capViewerIframe').src        = row.url_ver_html + '&t=' + Date.now();
        document.getElementById('capViewerBtnNewTab').href    = row.url_ver_html;
        var btnPdf = document.getElementById('capViewerBtnPdf');
        if (btnPdf) {
            btnPdf.href = row.url_ver_pdf;
            btnPdf.classList.toggle('d-none', !row.tiene_pdf);
        }
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalCapViewer')).show();
    }

    function openProfileDrawer(row) {
        if (!row) return;
        document.getElementById('crmCapDrawerTitle').textContent = row.folio + ' • ' + row.perfil;
        document.getElementById('crmCapDrawerSub').textContent   = 'Versión ' + row.version + ' • Actualizado ' + row.fecha_actualiz;

        var mat  = row.matriz_perfil || {};
        var perm = (mat.permitido || []).map(function (x) {
            return '<li class="small text-secondary mb-1"><i class="bi bi-check-circle-fill text-success me-1"></i>' + esc(x) + '</li>';
        }).join('');
        var rest = (mat.restringido || []).map(function (x) {
            return '<li class="small text-secondary mb-1"><i class="bi bi-shield-lock-fill text-danger me-1"></i>' + esc(x) + '</li>';
        }).join('');

        var updBtn = CAN_UPDATE
            ? '<button type="button" class="crm-drw-btn crm-drw-btn-neutral crm-drw-btn-full js-cap-drw-rebuild" data-base="' + esc(row.base_name) + '"><i class="bi bi-arrow-repeat"></i><span>Actualizar Manual (HTML5 + PDF)</span></button>'
            : '';

        document.getElementById('crmCapDrawerBody').innerHTML = ''
            + '<div class="crm-drawer-card">'
            + '  <div class="crm-drawer-kv-list">'
            + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Manual</span><span class="crm-drawer-kv-val">' + esc(row.title) + '</span></div>'
            + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Folio / Versi&oacute;n</span><span class="crm-drawer-kv-val font-monospace">' + esc(row.folio) + ' &bull; v' + esc(row.version) + '</span></div>'
            + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Perfil</span><span class="crm-drawer-kv-val">' + esc(row.perfil) + '</span></div>'
            + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">HTML5 / PDF</span><span class="crm-drawer-kv-val">' + esc(row.html_size_legible) + ' / ' + esc(row.pdf_size_legible) + '</span></div>'
            + '  </div>'
            + '  <div class="mt-2 pt-2 border-top small text-secondary">' + esc(mat.resumen || '') + '</div>'
            + '</div>'
            + '<div class="crm-drawer-card">'
            + '  <div class="crm-drawer-section-title"><i class="bi bi-sliders text-teal"></i><span>Acciones del Manual</span></div>'
            + '  <div class="crm-drawer-actions-grid">'
            + '    <a href="' + esc(row.url_ver_html) + '" target="_blank" rel="noopener" class="crm-drw-btn crm-drw-btn-primary"><i class="bi bi-filetype-html"></i><span>Abrir HTML5</span></a>'
            + '    <a href="' + esc(row.url_ver_pdf) + '" target="_blank" rel="noopener" class="crm-drw-btn crm-drw-btn-neutral"><i class="bi bi-file-earmark-pdf"></i><span>Ver PDF</span></a>'
            + '    <a href="' + esc(row.url_descargar_pdf) + '" class="crm-drw-btn crm-drw-btn-neutral crm-drw-btn-full"><i class="bi bi-download"></i><span>Descargar PDF</span></a>'
            +      updBtn
            + '  </div>'
            + '</div>'
            + (perm ? '<div class="crm-drawer-card"><div class="crm-drawer-section-title"><i class="bi bi-check2-square text-success"></i><span>Acciones Permitidas del Perfil</span></div><ul class="list-unstyled m-0">' + perm + '</ul></div>' : '')
            + (rest ? '<div class="crm-drawer-card"><div class="crm-drawer-section-title"><i class="bi bi-shield-exclamation text-danger"></i><span>L&iacute;mites RBAC y Blindajes</span></div><ul class="list-unstyled m-0">' + rest + '</ul></div>' : '');

        bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmCapDrawer')).show();
    }

    function buildGeisabpaPdfFromHtml(htmlString, meta) {
        return new Promise(function (resolve, reject) {
            var JsPDF = (window.jspdf && window.jspdf.jsPDF) || window.jsPDF;
            if (!JsPDF || typeof window.html2canvas !== 'function') {
                reject(new Error('Librerías html2canvas / jsPDF no disponibles.'));
                return;
            }

            var iframe = document.createElement('iframe');
            iframe.style.position = 'fixed';
            iframe.style.left     = '-12000px';
            iframe.style.top      = '0';
            iframe.style.width    = '794px';
            iframe.style.height   = '1123px';
            iframe.style.border   = '0';
            document.body.appendChild(iframe);

            var cleanup = function () {
                if (iframe && iframe.parentNode) iframe.parentNode.removeChild(iframe);
            };

            iframe.onload = function () {
                setTimeout(function () {
                    try {
                        var doc   = iframe.contentDocument || iframe.contentWindow.document;
                        var topb  = doc.querySelector('.cap-topbar');
                        var fscr  = doc.querySelector('.cap-doc-footer-screen');
                        if (topb) topb.style.display = 'none';
                        if (fscr) fscr.style.display = 'none';

                        var sheet = doc.getElementById('capDocSheet') || doc.body;
                        sheet.style.margin       = '0';
                        sheet.style.padding      = '0';
                        sheet.style.border       = 'none';
                        sheet.style.boxShadow    = 'none';
                        sheet.style.borderRadius = '0';
                        sheet.style.maxWidth     = 'none';
                        sheet.style.width        = '680px';
                        doc.body.style.background = '#ffffff';

                        window.html2canvas(sheet, {
                            scale: 2,
                            useCORS: true,
                            backgroundColor: '#ffffff',
                            logging: false
                        }).then(function (canvas) {
                            var pdf = new JsPDF({ unit: 'mm', format: 'letter', orientation: 'portrait', compress: true });
                            var pageW = 215.9, pageH = 279.4;
                            var mTop = 26, mSide = 18, mBottom = 22;
                            var usableW = pageW - (mSide * 2);
                            var usableH = pageH - mTop - mBottom;

                            var pxPerMm  = canvas.width / usableW;
                            var slicePxH = Math.floor(usableH * pxPerMm);
                            var totalPages = Math.max(1, Math.ceil(canvas.height / slicePxH));

                            // Absorber página huérfana < 15% según regla WYSIWYG
                            if (totalPages > 1) {
                                var remPx = canvas.height - ((totalPages - 1) * slicePxH);
                                if ((remPx / slicePxH) < 0.15) {
                                    totalPages -= 1;
                                    slicePxH = Math.ceil(canvas.height / totalPages);
                                }
                            }

                            var hdrText = (meta && meta.header_running) || 'GEISABPA PLATAFORMAS DIGITALES DE MÉXICO';
                            var ftrTpl  = (meta && meta.footer_running) || 'Sierra Madre Oriental #163, Col. La Pradera, GAM, CDMX | israel.garay@gmail.com | pdigitalesm.com | Página {{page}} de {{pages}}';
                            var firstHdr = meta && (meta.first_page_header === true || meta.first_page_header === 'true' || meta.first_page_header === 1);

                            for (var p = 0; p < totalPages; p++) {
                                if (p > 0) pdf.addPage();
                                var srcY = p * slicePxH;
                                var srcH = Math.min(slicePxH, canvas.height - srcY);
                                if (srcH > 0) {
                                    var slice = document.createElement('canvas');
                                    slice.width  = canvas.width;
                                    slice.height = srcH;
                                    var ctx = slice.getContext('2d');
                                    ctx.fillStyle = '#ffffff';
                                    ctx.fillRect(0, 0, slice.width, slice.height);
                                    ctx.drawImage(canvas, 0, srcY, canvas.width, srcH, 0, 0, slice.width, slice.height);
                                    var drawH = (srcH / canvas.width) * usableW;
                                    if (drawH > usableH) drawH = usableH;
                                    pdf.addImage(slice.toDataURL('image/jpeg', 0.94), 'JPEG', mSide, mTop, usableW, drawH, undefined, 'FAST');
                                }

                                // Encabezado corriente (omitido en página 1 cuando first_page_header: false)
                                if (p > 0 || firstHdr) {
                                    pdf.setFont('helvetica', 'bold');
                                    pdf.setFontSize(8);
                                    pdf.setTextColor(30, 58, 95);
                                    pdf.text(hdrText, mSide, 15);
                                    pdf.setDrawColor(43, 108, 176);
                                    pdf.setLineWidth(0.35);
                                    pdf.line(mSide, 17.5, pageW - mSide, 17.5);
                                }

                                // Pie de página corriente con paginación
                                var ftrTxt = ftrTpl
                                    .replace(/\{\{page\}\}/g, String(p + 1))
                                    .replace(/\{\{pages\}\}/g, String(totalPages));
                                pdf.setDrawColor(203, 213, 225);
                                pdf.setLineWidth(0.25);
                                pdf.line(mSide, pageH - 15.5, pageW - mSide, pageH - 15.5);
                                pdf.setFont('helvetica', 'normal');
                                pdf.setFontSize(7.4);
                                pdf.setTextColor(71, 85, 105);
                                pdf.text(ftrTxt, pageW / 2, pageH - 11, { align: 'center' });
                            }

                            var b64 = pdf.output('datauristring');
                            cleanup();
                            resolve(b64);
                        }).catch(function (err) {
                            cleanup();
                            reject(err);
                        });
                    } catch (e) {
                        cleanup();
                        reject(e);
                    }
                }, 250);
            };

            iframe.srcdoc = htmlString;
        });
    }

    function actualizarManual(baseName, triggerBtn) {
        if (!CAN_UPDATE || !baseName) return;
        var origHtml = triggerBtn ? triggerBtn.innerHTML : '';
        if (triggerBtn) {
            triggerBtn.disabled = true;
            triggerBtn.innerHTML = '<span class="spinner-border spinner-border-sm"></span>';
        }

        Swal.fire({
            title: 'Actualizando manual...',
            text: 'Recompilando HTML5 desde la fuente de verdad y regenerando PDF 1:1.',
            allowOutsideClick: false,
            didOpen: function () { Swal.showLoading(); }
        });

        var fd1 = new FormData();
        fd1.append('action', 'rebuild');
        fd1.append('base_name', baseName);

        fetch(API_URL, { method: 'POST', body: fd1, credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    throw new Error(res.message || 'No se pudo recompilar el manual HTML5.');
                }
                return buildGeisabpaPdfFromHtml(res.html, res.meta).then(function (pdfDataUri) {
                    var fd2 = new FormData();
                    fd2.append('action', 'save_pdf');
                    fd2.append('base_name', baseName);
                    fd2.append('pdf_base64', pdfDataUri);
                    return fetch(API_URL, { method: 'POST', body: fd2, credentials: 'same-origin' }).then(function (r2) { return r2.json(); });
                });
            })
            .then(function (res2) {
                if (triggerBtn) {
                    triggerBtn.disabled = false;
                    triggerBtn.innerHTML = origHtml;
                }
                if (res2.status === 'success') {
                    Swal.fire({
                        icon: 'success',
                        title: 'Manual actualizado',
                        text: res2.message || 'HTML5 y PDF sincronizados correctamente.',
                        timer: 1800,
                        showConfirmButton: false
                    });
                    if (dtCap) dtCap.ajax.reload(null, false);
                } else {
                    Swal.fire('Aviso', res2.message || 'HTML5 actualizado, pero no se pudo guardar el PDF.', 'warning');
                    if (dtCap) dtCap.ajax.reload(null, false);
                }
            })
            .catch(function (err) {
                if (triggerBtn) {
                    triggerBtn.disabled = false;
                    triggerBtn.innerHTML = origHtml;
                }
                Swal.fire('Error al actualizar', err.message || 'Error inesperado durante la actualización.', 'error');
            });
    }

    function initDataTable() {
        dtCap = $('#tablaCrmCapacitacion').DataTable({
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
                    d.action = 'list';
                    d.perfil = perfilFiltro;
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        var c = json.counters;
                        document.getElementById('cntCapAll').textContent   = c.total || 0;
                        document.getElementById('kpiCapTotal').textContent = c.total || 0;
                        document.getElementById('kpiCapHtml').textContent  = c.con_html || 0;
                        document.getElementById('kpiCapPdf').textContent   = c.con_pdf || 0;
                        document.getElementById('kpiCapFecha').textContent = c.ultima_fecha || '—';
                    }
                    rowsCache = json.data || [];
                    var tf = document.getElementById('tfootCapResumen');
                    if (tf) tf.textContent = 'Total en vista: ' + rowsCache.length + ' manual(es) de capacitación';
                    return rowsCache;
                }
            },
            columns: [
                {
                    data: 'folio',
                    orderable: false,
                    className: 'crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Folio / Versión'); },
                    render: function (d, t, row) {
                        return '<div class="crm-rep-stack"><span class="crm-rep-primary">' + esc(d) + '</span><span class="crm-rep-secondary">v' + esc(row.version) + ' &bull; ' + esc(row.date) + '</span></div>';
                    }
                },
                {
                    data: 'title',
                    orderable: false,
                    createdCell: function (td) { td.setAttribute('data-label', 'Manual / Programa'); },
                    render: function (d, t, row) {
                        return '<div class="crm-rep-stack"><a href="javascript:void(0)" class="crm-rep-primary text-decoration-none js-cap-open-html" data-base="' + esc(row.base_name) + '">' + esc(d) + '</a><span class="crm-rep-secondary">' + esc(row.subtitle) + '</span></div>';
                    }
                },
                {
                    data: 'perfil',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Perfil Destino'); },
                    render: function (d) {
                        return '<span class="crm-rep-badge crm-rep-badge-info">' + esc(d) + '</span>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Formatos'); },
                    render: function (d, t, row) {
                        var h = row.tiene_html ? '<span class="crm-rep-badge crm-rep-badge-ok me-1">HTML5</span>' : '<span class="crm-rep-badge crm-rep-badge-neu me-1">Sin HTML</span>';
                        var p = row.tiene_pdf  ? '<span class="crm-rep-badge crm-rep-badge-warn">PDF</span>' : '<span class="crm-rep-badge crm-rep-badge-neu">Pend. PDF</span>';
                        return '<div class="crm-rep-stack align-center"><div>' + h + p + '</div><span class="crm-rep-secondary">' + esc(row.html_size_legible) + ' &bull; ' + esc(row.pdf_size_legible) + '</span></div>';
                    }
                },
                {
                    data: 'fecha_actualiz',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Actualizado'); },
                    render: function (d) {
                        return '<span class="crm-rep-secondary font-monospace">' + esc(d) + '</span>';
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, t, row) {
                        var base = esc(row.base_name);
                        var btnUpd = CAN_UPDATE
                            ? '<button type="button" class="crm-rep-row-btn js-cap-rebuild" data-base="' + base + '" title="Actualizar manual (HTML5 + PDF)"><i class="bi bi-arrow-repeat"></i></button>'
                            : '';
                        var btnPdf = row.tiene_pdf
                            ? '<a href="' + esc(row.url_ver_pdf) + '" target="_blank" rel="noopener" class="crm-rep-row-btn text-danger" title="Ver PDF"><i class="bi bi-file-earmark-pdf"></i></a>'
                            : '';
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-cap-open-html" data-base="' + base + '" title="Ver Manual HTML5"><i class="bi bi-filetype-html"></i></button>'
                            + btnPdf
                            + '<button type="button" class="crm-rep-row-btn js-cap-drawer" data-base="' + base + '" title="Alcance del perfil y descargas"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + btnUpd
                            + '</div>';
                    }
                }
            ]
        });
    }

    function findRow(base) {
        return rowsCache.find(function (x) { return x.base_name === base; });
    }

    function bindEvents() {
        document.getElementById('btnRecargarCapLista')?.addEventListener('click', function () {
            if (dtCap) dtCap.ajax.reload(null, false);
        });

        document.querySelectorAll('#capPerfilPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#capPerfilPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                perfilFiltro = btn.getAttribute('data-perfil') || 'ALL';
                if (dtCap) dtCap.ajax.reload();
            });
        });

        var sTimer = null;
        document.getElementById('capSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtCap) dtCap.search(q).draw(); }, 250);
        });

        document.getElementById('tablaCrmCapacitacion')?.addEventListener('click', function (ev) {
            var btnHtml = ev.target.closest('.js-cap-open-html');
            if (btnHtml) {
                var r1 = findRow(btnHtml.getAttribute('data-base'));
                if (r1) openHtmlViewer(r1);
                return;
            }
            var btnDrw = ev.target.closest('.js-cap-drawer');
            if (btnDrw) {
                var r2 = findRow(btnDrw.getAttribute('data-base'));
                if (r2) openProfileDrawer(r2);
                return;
            }
            var btnReb = ev.target.closest('.js-cap-rebuild');
            if (btnReb) {
                actualizarManual(btnReb.getAttribute('data-base'), btnReb);
            }
        });

        document.getElementById('crmCapDrawerBody')?.addEventListener('click', function (ev) {
            var btnReb = ev.target.closest('.js-cap-drw-rebuild');
            if (btnReb) {
                var drw = bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmCapDrawer'));
                drw.hide();
                actualizarManual(btnReb.getAttribute('data-base'), null);
            }
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        initDataTable();
    });
})();
