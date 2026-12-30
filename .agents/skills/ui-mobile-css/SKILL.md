---
name: ui-mobile-css
description: >-
  Especialidad técnica de arquitectura CSS, diseño responsivo móvil táctil y
  estándares de impresión controlada en OSpulso. Activar al crear, sanitizar o
  ajustar interfaces en views/*.pl, hojas css/*.css, componentes móviles, drawers
  o formatos imprimibles (.no-print).
---

# Arquitectura CSS, Responsividad Móvil e Impresión

Aplica estas reglas en cualquier cambio visual, responsivo o de impresión.

## Reglas Cortas Obligatorias

1. **Separación Estricta de Estilos (Cero `<style>` en `.pl`):**
   - Prohibido incluir bloques `<style>` o estilos inline extensos dentro de `.pl` o `.html`.
   - Ubica estilos personalizados en la hoja CSS correspondiente (`css/ospulso_master_v2.css`, `css/sdm_mobile_standards.css` o la hoja dedicada del componente).
2. **Estándares Móviles (`css/sdm_mobile_standards.css`):**
   - Contenedores y tarjetas en `<768px`: usar `.container-mobile-flush` y `.card-mobile-flush` para comprimir paddings estorbosos.
   - Ancho total sin márgenes sobrantes: aplicar `.mobile-edge-to-edge`.
   - Botones táctiles (`touch target >= 48px`): usar `.btn-mobile-standard` combinada con `.btn-mobile-action` o `.btn-mobile-outline`; añadir `.btn-mobile-full` cuando deban ocupar 100% del ancho.
3. **Componentes Globales Únicos:**
   - El botón hamburguesa móvil vive únicamente en `utils/sub_header.pl`; prohibido duplicarlo en encabezados locales.
   - Evitar doble scroll y respetar el z-index del drawer lateral y sus cortinas.
4. **Impresión Controlada:**
   - Toda barra de herramientas o control de navegación en vistas imprimibles debe llevar `.no-print`.
5. **Coincidencia Documental WYSIWYG y Paginación Inteligente (`js/doc_wysiwyg_pdf.js`):**
   - Siempre que un visor documental permita descargar o enviar por correo/WhatsApp, debe existir coincidencia exacta 1:1 entre **lo que se ve en pantalla**, **el diseño visual enviado en el correo** y **el PDF adjunto** (capturado del mismo contenedor renderizado con identidad real vía `utils/org_branding_utils.pl`).
   - **Ajuste Perfecto por Página (Hoja Carta `215.9 × 279.4 mm`):**
     - Comprobantes compactos (`mode: 'single-page-letter'`, ej. `api/imprimir_recibo_caja_consultorio.pl`): siempre escalados y centrados a **1 sola hoja Carta exacta** (WhatsApp y adjunto de correo).
     - Documentos clínicos extensos (`mode: 'smart-letter'`, ej. Consentimiento, Receta, Notas): paginan en hojas Carta estándar (~45 líneas/hoja); si la última página secundaria contiene **menos del 15%** de una hoja Carta (`overflowRatio < 0.15`), aplicar compactación proporcional suave sobre las páginas precedentes para absorberla y liberar la hoja huérfana.
   - En barra Tier-2 de comprobantes con despacho, ubicar la píldora `"Enviado a [destinatario]"` / `"Enviar a [correo]"` en `.doc-t2-pills` y el botón `"Enviar por WhatsApp"` (`.doc-btn-t2-wa`) en `.doc-t2-controls`.

## Verificación Mínima

- Confirmar ausencia de etiquetas `<style>` nuevas en archivos `.pl` modificados.
- Verificar uso de clases de `css/sdm_mobile_standards.css` en viewport móvil (`<768px`) y respeto de tokens visuales Medentia Aura.

## Ejemplos y Referencias (Carga Bajo Demanda)

- Patrón nombrado **Two-Tier CRUD + Exportación DataTables** (homologado con Pacientes/Agendas/Empleados): [two_tier_crud_pattern.md](./examples/two_tier_crud_pattern.md)
- **Patrón Diamond Finanzas-Compact v1.0** (estándar oficial de tablas ejecutivas, reportes y cobranza: cabecera 2-Tier `.crm-rep-header`, franja única 4 KPIs `.crm-rep-kpi-grid`, tarjeta borde Teal `.crm-rep-table-card` homologada con `finanzas.pl` `tab=ingresos`, 6 columnas jerárquicas apiladas `.crm-rep-stack`, tipografía `0.74rem` sin negritas, `tfoot` de totales, `#...ExportSlot.d-none` y buscador `.tier2-search-pill`): ver Sección 12 de `docs/04_standards_and_ops/guia_estilo_ui_ux.md` y referencia viva en `views/crm_reportes.pl` y `views/crm_cobranza.pl`.
- Patrones de layout móvil, botones 48px y toolbar `.no-print`: [mobile_and_print_patterns.md](./examples/mobile_and_print_patterns.md)
- Tokens de diseño y punteros a la guía oficial UI/UX: [design_tokens_and_docs.md](./references/design_tokens_and_docs.md)
