---
name: capacitacion-manuales-ospulso
description: >-
  Especialidad instruccional, editorial y técnica para crear y actualizar bajo
  demanda manuales de capacitación por perfil en OSpulso / GEISABPA Plataformas
  Digitales de México bajo estructura alineada a EC0366 (CONOCER), regla 70/30,
  única fuente de verdad Markdown YAML y compilación 1:1 a HTML5 y PDF. Activar
  al redactar, actualizar o expandir manuales de capacitación por perfil
  (Ejecutivo Ventas, Administrador Global, Administrador Organización, Médico,
  Dentista, Recepcionista, Contabilidad o Paciente) o al mantener
  views/crm_capacitacion.pl.
---

# Manuales de Capacitación por Perfil — OSpulso / GEISABPA (EC0366 + 70/30)

Aplica esta especialidad cada vez que se solicite crear, actualizar bajo demanda o auditar un manual de capacitación por perfil en `docs/capacitacion/` o en el módulo `views/crm_capacitacion.pl`.

## 1. Premisa Rectora: Única Fuente de Verdad (Single Source of Truth)

1. **Archivo Maestro Único por Perfil:**
   - Todo manual vive en `docs/capacitacion/` con exactamente tres artefactos sincronizados bajo el mismo nombre base (`CAP-2026-XXX_<Perfil>`):
     - `CAP-2026-XXX_<Perfil>.md` — **Única fuente de verdad** editable (Frontmatter YAML GEISABPA + cuerpo instruccional EC0366).
     - `CAP-2026-XXX_<Perfil>.html` — Versión HTML5 autónoma compilada directamente desde el `.md` vía `utils/capacitacion_compiler.pm`.
     - `CAP-2026-XXX_<Perfil>.pdf` — Versión PDF Hoja Carta vertical 1:1 derivada del HTML5 (encabezado corriente omitido en portada `first_page_header: false`, pie `Página X de Y`).
   - **Prohibido** editar manualmente el `.html` o el `.pdf` sin actualizar primero el `.md`. Toda actualización bajo demanda parte del `.md` y recompila ambos derivados.
   - **Seguridad perimetral:** `docs/capacitacion/.htaccess` bloquea todo acceso HTTP directo; el consumo ocurre únicamente vía proxy autenticado `api/capacitacion_api.pl`.

2. **Verificación Previa contra el Producto Real (Cero Contradicciones):**
   - Antes de redactar o actualizar bajo demanda un manual, auditar el código real vigente (`utils/permisos_utils.pl`, `utils/sub_sidebar.pl`, `views/*.pl`, `api/*.pl`, `docs/03_modules_and_workflows/`).
   - Toda ruta, botón, folio, permiso RBAC y límite técnico mencionado en el manual debe existir exactamente así en OSpulso (ej. Tenant Satélite `#723800` / `#965257`, adjuntos 3 × 5 MB/envío, anti-fuga de notas internas). Jamás inventar pantallas, LMS inexistentes ni funciones futuras como si ya estuvieran activas.

## 2. Estándar Editorial e Instruccional Obligatorio (GEISABPA + EC0366)

Respetar íntegramente el Frontmatter YAML institucional y la arquitectura instruccional de [plantilla_geisabpa.md](./references/plantilla_geisabpa.md):

1. **Cabecera YAML GEISABPA (Intocable):**
   - `orientation: portrait`, `page_size: letter`, `margins: "26mm 18mm 22mm 18mm"`, `first_page_header: false`, `font_family: "'Helvetica Neue', Helvetica, Arial, sans-serif"`, `text_align: justify`, paleta institucional `#0f2542`–`#475569`, `header_running` con folio y `footer_running` con dirección GEISABPA + `Página {{page}} de {{pages}}`.
2. **Estructura EC0366 (CONOCER) — Manual del Participante:**
   - **Sección 1 — Bienvenida y encuadre del curso:** Importancia real en el puesto (2–4 líneas sin relleno), Objetivo general observable (`verbo + objeto + criterio`), Perfil de ingreso/requisitos técnicos, Cronograma con ponderación (suma 100%) y Reglas de convivencia/entregas/soporte.
   - **Sección 2 — Cómo navegar este manual y la plataforma:** Íconos de guía (`[Diagnóstico]` · `[Lectura/Video]` · `[Caso práctico]` · `[Evidencia]` · `[Tip en campo]`) y protocolo de reporte de incidencias.
   - **Sección 3 — Unidades aplicadas (N unidades):** Cada unidad incluye obligatoriamente: *Propósito y competencia esperada*, *Diagnóstico rápido (no ponderado)*, *Contenido esencial aplicado*, *Actividades de aprendizaje (tabla con entregable y tiempo)*, *Criterios de evaluación* y *Cierre de unidad con checklist `- [ ]`*.
   - **Sección 4 — Evaluación integradora y plan de transferencia (días 1–30):** Proyecto/caso final integrador + tabla de compromiso de aplicación en el puesto.
   - **Sección 5 — Anexos:** Glosario operativo, plantillas/formatos y referencias vigentes.

## 3. Tres Criterios de Calidad Anti-"Solo Temario" (Innegociables)

1. **Regla del 70/30:** Al menos **70%** del manual debe consistir en instrucciones accionables, diagnósticos, casos prácticos, tablas de decisión, checklists y evidencias en OSpulso; máximo **30%** de exposición conceptual. Si un bloque teórico rebasa el 30%, recortar y mover la lectura de referencia a Anexos.
2. **Trazabilidad EC0366 Real:** Cada actividad del manual debe tener su espejo exacto en OSpulso (mismo nombre de módulo, botón, folio/formato de entrega y criterio de verificación), sin contradicciones entre HTML5, PDF y la plataforma operativa.
3. **Separación Estricta de Roles Documentales:** Prohibido mezclar claves de respuesta, rúbricas privadas de calificación, tiempos de moderación del tutor ni bitácoras de corrección técnica dentro del **Manual del Participante** (`CAP-2026-XXX`). Si el proyecto requiere guía de evaluación para supervisores/instructores, crear un archivo separado (`GUI-2026-XXX_<Perfil>.md`) de acceso exclusivo a `Administrador Global`.

## 3.5 Estándar Visual de Capturas de Pantalla y Sanitización Cero Basura

1. **Ubicación y Sintaxis Canónica:**
   - Todas las capturas de un manual se almacenan en `docs/capacitacion/assets/<FOLIO>/` (protegidas por `docs/capacitacion/.htaccess`) usando nombres semánticos numerados (`01_panel_ventas.jpg`, `02_configurador_saas.jpg`, etc.).
   - Se incrustan en el `.md` en su propia línea con sintaxis Markdown estándar:
     `![Descripción operativa de la pantalla](assets/CAP-2026-XXX/01_nombre.jpg)`
   - Al compilar (`utils/capacitacion_compiler.pm`), cada imagen se **incrusta automáticamente en Data URI Base64** dentro del HTML5 (garantizando portabilidad 100% por proxy, offline y en regeneración PDF sin errores de `.htaccess` ni *tainted canvas*) con numeración automática (`Figura 1.`, `Figura 2.`...) y `break-inside: avoid`.
2. **Criterios de Peso y Calidad Editorial:**
   - Usar capturas **selectivas** (4 a 8 capturas de alto valor operativo por manual; evitar capturas redundantes).
   - Resolución normalizada: ancho máximo **`1280 px`**, peso objetivo **`<= 250 KB`** por archivo (JPEG/WEBP/PNG optimizado) para mantener el HTML5 y PDF ágiles (`< 3 MB`).
3. **Privacidad y Cumplimiento NOM-004 (Cero Datos Reales):**
   - **Prohibido** capturar datos reales de pacientes, correos/teléfonos privados reales, RFCs reales o información del Tenant Satélite productivo (`#723800` / `#965257`). Toda captura debe generarse sobre **datos ficticios de demostración/QA** o anonimizada antes de guardarse en `docs/capacitacion/assets/<FOLIO>/`.
4. **Sanitización Automática de Imágenes Huérfanas (Cero Basura):**
   - Cuando una captura salga de contexto, se renombre o se elimine su referencia en el `.md`, `utils::capacitacion_compiler::compilar_manual_html()` ejecuta automáticamente `sanitizar_assets_manual()` y **elimina físicamente de `docs/capacitacion/assets/<FOLIO>/`** todo archivo de imagen no referenciado en el Markdown vigente, registrando el conteo en `crm_auditoria.dat`.

## 4. Protocolo de Actualización Bajo Demanda

Cuando el usuario solicite actualizar un manual existente o crear el de un nuevo perfil (ver catálogo en [matriz_perfiles.md](./references/matriz_perfiles.md)):

1. **Auditar cambios reales** en `views/`, `api/`, `utils/permisos_utils.pl`, `utils/sub_sidebar.pl` y `docs/`.
2. **Editar la única fuente de verdad** `docs/capacitacion/CAP-2026-XXX_<Perfil>.md`:
   - Incrementar `version` (`v2.0` -> `v2.1` o mayor) y actualizar `date` (`DD/MM/AAAA`).
   - Verificar cumplimiento de la regla 70/30, suma de ponderaciones = 100%, trazabilidad real y cero fugas de rol instructor.
3. **Compilar 1:1 HTML5 y PDF:**
   - Recompilar HTML5: `perl -I. -Mutils::capacitacion_compiler=compilar_manual_html -e "compilar_manual_html('CAP-2026-XXX_<Perfil>')"`
   - Recompilar PDF 1:1 (Chrome Headless `--no-pdf-header-footer` en desarrollo o botón **Actualizar** `bi-arrow-repeat` en `views/crm_capacitacion.pl` que dispara `action=rebuild` + `action=save_pdf` en producción).
4. **Verificar matriz de perfil en `api/capacitacion_api.pl`:** Confirmar que el resumen de acciones permitidas/restringidas en `%MATRIZ_PERFIL` coincida 1:1 con el manual.
5. **Validar:** `perl -I. -c` en `utils/capacitacion_compiler.pm` y `api/capacitacion_api.pl`, verificar tamaño/firma `%PDF-` y sincronizar en Git (sin archivos `.dat`).

## Referencias
- Plantilla canónica GEISABPA + EC0366: [plantilla_geisabpa.md](./references/plantilla_geisabpa.md)
- Registro maestro de folios y matriz de perfiles: [matriz_perfiles.md](./references/matriz_perfiles.md)
