/**
 * OSpulso / SDM 2.0 - Motor Universal WYSIWYG de Generación PDF en Hoja Carta
 * Regla Documental WYSIWYG:
 *   - Coincidencia 1:1 entre lo que se ve en pantalla, lo que se envía y el PDF adjunto.
 *   - Modo 'single-page-letter': ajusta siempre el documento a 1 sola hoja Carta vertical
 *     (215.9 x 279.4 mm) con zoom proporcional perfecto y centrado (ej. Recibo de Consultorio).
 *   - Modo 'smart-letter': pagina automáticamente en hojas Carta (estándar ~45 líneas/hoja);
 *     si la última página secundaria contiene menos del 15% de una hoja Carta (< 0.15),
 *     aplica ajuste proporcional suave sobre las páginas precedentes para absorber ese
 *     remanente y liberar la página secundaria huérfana.
 *
 * Requiere: html2canvas (window.html2canvas) y jsPDF (window.jspdf.jsPDF o window.jsPDF).
 */
(function(global) {
    'use strict';

    const LETTER_W_MM = 215.9;
    const LETTER_H_MM = 279.4;
    const DEFAULT_MARGIN_MM = 10;
    const DEFAULT_ORPHAN_THRESHOLD = 0.15; // 15% de la altura útil de una hoja Carta

    function getJsPDFCtor() {
        if (global.jspdf && typeof global.jspdf.jsPDF === 'function') return global.jspdf.jsPDF;
        if (typeof global.jsPDF === 'function') return global.jsPDF;
        return null;
    }

    function sliceCanvasToDataUrl(sourceCanvas, srcY, srcHeight) {
        const slice = document.createElement('canvas');
        slice.width = sourceCanvas.width;
        slice.height = Math.max(1, Math.round(srcHeight));
        const ctx = slice.getContext('2d');
        ctx.fillStyle = '#ffffff';
        ctx.fillRect(0, 0, slice.width, slice.height);
        ctx.drawImage(
            sourceCanvas,
            0, Math.round(srcY), sourceCanvas.width, Math.round(srcHeight),
            0, 0, slice.width, slice.height
        );
        return slice.toDataURL('image/jpeg', 0.96);
    }

    async function captureElementCanvas(element, captureScale) {
        if (typeof global.html2canvas !== 'function') {
            throw new Error('html2canvas no está cargado en esta vista.');
        }

        // Guardar y neutralizar transform/zoom temporalmente para capturar a escala nativa 1:1
        const prevTransform = element.style.transform;
        const prevTransformOrigin = element.style.transformOrigin;
        const prevBoxShadow = element.style.boxShadow;
        try {
            if (prevTransform) element.style.transform = 'none';
            element.style.boxShadow = 'none';

            // Esperar a que las imágenes carguen si alguna aún está pendiente
            const imgs = Array.from(element.querySelectorAll('img'));
            await Promise.all(imgs.map(function(img) {
                if (img.complete) return Promise.resolve();
                return new Promise(function(resolve) {
                    img.addEventListener('load', resolve, { once: true });
                    img.addEventListener('error', resolve, { once: true });
                    setTimeout(resolve, 2500);
                });
            }));

            return await global.html2canvas(element, {
                scale: captureScale || 2,
                useCORS: true,
                allowTaint: false,
                backgroundColor: '#ffffff',
                logging: false,
                scrollX: 0,
                scrollY: -window.scrollY
            });
        } finally {
            element.style.transform = prevTransform;
            element.style.transformOrigin = prevTransformOrigin;
            element.style.boxShadow = prevBoxShadow;
        }
    }

    /**
     * Genera un PDF Carta WYSIWYG desde un elemento DOM visible.
     * @param {HTMLElement} element
     * @param {Object} options
     *   - filename {string}
     *   - mode {'single-page-letter'|'smart-letter'} (default: 'smart-letter')
     *   - marginMm {number} (default: 10)
     *   - maxWidthMm {number} (opcional, ej. 152 para recibos tipo comprobante en Carta)
     *   - orphanThreshold {number} (default: 0.15 -> 15% de una hoja Carta)
     *   - scale {number} (default: 2)
     */
    async function buildLetterPdf(element, options) {
        const opts = options || {};
        const filename = opts.filename || 'Documento_OSpulso.pdf';
        const mode = opts.mode || 'smart-letter';
        const marginMm = typeof opts.marginMm === 'number' ? opts.marginMm : DEFAULT_MARGIN_MM;
        const orphanThreshold = typeof opts.orphanThreshold === 'number' ? opts.orphanThreshold : DEFAULT_ORPHAN_THRESHOLD;
        const usableW = LETTER_W_MM - (marginMm * 2);
        const usableH = LETTER_H_MM - (marginMm * 2);

        const JsPDF = getJsPDFCtor();
        if (!JsPDF) {
            throw new Error('jsPDF no está cargado en esta vista.');
        }
        if (!element) {
            throw new Error('Contenedor visual del documento no encontrado.');
        }

        const canvas = await captureElementCanvas(element, opts.scale || 2);
        const imgW = Math.max(1, canvas.width);
        const imgH = Math.max(1, canvas.height);

        const pdf = new JsPDF({
            unit: 'mm',
            format: 'letter',
            orientation: 'portrait',
            compress: true
        });

        let finalPages = 1;
        let compacted = false;
        let scaleFactor = 1;

        if (mode === 'single-page-letter') {
            // Ajuste perfecto garantizado a 1 sola hoja Carta vertical
            const targetMaxW = opts.maxWidthMm ? Math.min(usableW, opts.maxWidthMm) : usableW;
            const fitScale = Math.min(targetMaxW / imgW, usableH / imgH);
            const drawW = imgW * fitScale;
            const drawH = imgH * fitScale;
            const offsetX = (LETTER_W_MM - drawW) / 2;
            const offsetY = (drawH < usableH * 0.90)
                ? (marginMm + Math.min(14, (usableH - drawH) / 3))
                : (marginMm + (usableH - drawH) / 2);

            const dataUrl = canvas.toDataURL('image/jpeg', 0.96);
            pdf.addImage(dataUrl, 'JPEG', offsetX, offsetY, drawW, drawH, undefined, 'FAST');
            finalPages = 1;
            scaleFactor = fitScale;
        } else {
            // Modo 'smart-letter': multi-página Carta con absorción automática si página secundaria < 15%
            const baseScale = usableW / imgW;
            const totalHeightMm = imgH * baseScale;
            const rawPages = totalHeightMm / usableH;

            if (rawPages <= 1.002) {
                // Cabe íntegro en 1 hoja Carta
                const fitScale = Math.min(usableW / imgW, usableH / imgH);
                const drawW = imgW * fitScale;
                const drawH = imgH * fitScale;
                const offsetX = (LETTER_W_MM - drawW) / 2;
                const dataUrl = canvas.toDataURL('image/jpeg', 0.96);
                pdf.addImage(dataUrl, 'JPEG', offsetX, marginMm, drawW, drawH, undefined, 'FAST');
                finalPages = 1;
                scaleFactor = 1;
            } else {
                const fullPages = Math.floor(rawPages);
                const overflowRatio = rawPages - fullPages;

                if (overflowRatio > 0 && overflowRatio < orphanThreshold && fullPages >= 1) {
                    // Regla del <15%: absorber el excedente en las páginas precedentes y liberar la página huérfana
                    finalPages = fullPages;
                    compacted = true;
                    const compactRatio = (finalPages * usableH) / totalHeightMm; // ej. 1 / 1.14 = 0.877
                    scaleFactor = compactRatio;

                    const drawW = usableW * compactRatio;
                    const offsetX = (LETTER_W_MM - drawW) / 2;
                    const pxPerPage = imgH / finalPages;

                    for (let p = 0; p < finalPages; p++) {
                        if (p > 0) pdf.addPage('letter', 'portrait');
                        const srcY = p * pxPerPage;
                        const srcH = Math.min(pxPerPage, imgH - srcY);
                        const sliceDrawH = (srcH / pxPerPage) * usableH;
                        const sliceUrl = sliceCanvasToDataUrl(canvas, srcY, srcH);
                        pdf.addImage(sliceUrl, 'JPEG', offsetX, marginMm, drawW, sliceDrawH, undefined, 'FAST');
                    }
                } else {
                    // Contenido extenso (>= 15% en página secundaria): crear todas las páginas Carta necesarias
                    finalPages = Math.ceil(rawPages);
                    compacted = false;
                    scaleFactor = 1;

                    const pxPerPage = usableH / baseScale;
                    for (let p = 0; p < finalPages; p++) {
                        if (p > 0) pdf.addPage('letter', 'portrait');
                        const srcY = p * pxPerPage;
                        const srcH = Math.min(pxPerPage, imgH - srcY);
                        const sliceDrawH = srcH * baseScale;
                        const sliceUrl = sliceCanvasToDataUrl(canvas, srcY, srcH);
                        pdf.addImage(sliceUrl, 'JPEG', marginMm, marginMm, usableW, sliceDrawH, undefined, 'FAST');
                    }
                }
            }
        }

        const blob = pdf.output('blob');
        const base64 = pdf.output('datauristring');
        return {
            blob: blob,
            base64: base64,
            filename: filename,
            pages: finalPages,
            compacted: compacted,
            scaleUsed: Number(scaleFactor.toFixed(3))
        };
    }

    /**
     * Genera un PDF Carta WYSIWYG a partir de una lista explícita de hojas pre-maquetadas
     * (ej. Nota Médica SOAP de 2 hojas Carta en views/consulta_detalles.pl o Decks Comerciales Carta Horizontal).
     * Cada hoja se ajusta limpiamente a 1 página Carta exacta sin fracturar el diseño.
     */
    async function buildMultiSheetLetterPdf(elements, options) {
        const opts = options || {};
        const filename = opts.filename || 'Documento_OSpulso.pdf';
        const orientation = (opts.orientation === 'landscape') ? 'landscape' : 'portrait';
        const pageW = (orientation === 'landscape') ? LETTER_H_MM : LETTER_W_MM;
        const pageH = (orientation === 'landscape') ? LETTER_W_MM : LETTER_H_MM;
        const marginMm = typeof opts.marginMm === 'number' ? opts.marginMm : 6;
        const usableW = pageW - (marginMm * 2);
        const usableH = pageH - (marginMm * 2);

        const JsPDF = getJsPDFCtor();
        if (!JsPDF) throw new Error('jsPDF no está cargado en esta vista.');
        const list = Array.from(elements || []).filter(Boolean);
        if (!list.length) throw new Error('No se encontraron hojas para exportar a PDF.');

        const pdf = new JsPDF({
            unit: 'mm',
            format: 'letter',
            orientation: orientation,
            compress: true
        });

        for (let idx = 0; idx < list.length; idx++) {
            if (idx > 0) pdf.addPage('letter', orientation);
            const canvas = await captureElementCanvas(list[idx], opts.scale || 2);
            const imgW = Math.max(1, canvas.width);
            const imgH = Math.max(1, canvas.height);
            const fitScale = Math.min(usableW / imgW, usableH / imgH);
            const drawW = imgW * fitScale;
            const drawH = imgH * fitScale;
            const offsetX = (pageW - drawW) / 2;
            const offsetY = (orientation === 'landscape' && marginMm === 0)
                ? (pageH - drawH) / 2
                : marginMm;
            const dataUrl = canvas.toDataURL('image/jpeg', 0.94);
            pdf.addImage(dataUrl, 'JPEG', offsetX, offsetY, drawW, drawH, undefined, 'FAST');
        }

        return {
            blob: pdf.output('blob'),
            base64: pdf.output('datauristring'),
            filename: filename,
            pages: list.length,
            compacted: false,
            scaleUsed: 1
        };
    }

    function downloadBlob(blob, filename) {
        if (!blob) return;
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = filename || 'Documento_OSpulso.pdf';
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        setTimeout(function() { URL.revokeObjectURL(url); }, 4000);
    }

    global.OSpulsoWysiwygPdf = {
        LETTER_W_MM: LETTER_W_MM,
        LETTER_H_MM: LETTER_H_MM,
        ORPHAN_THRESHOLD: DEFAULT_ORPHAN_THRESHOLD,
        buildLetterPdf: buildLetterPdf,
        buildMultiSheetLetterPdf: buildMultiSheetLetterPdf,
        downloadBlob: downloadBlob
    };
})(window);
