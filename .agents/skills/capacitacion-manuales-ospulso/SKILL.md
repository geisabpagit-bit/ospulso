---
name: capacitacion-manuales-ospulso
description: >-
  Especialidad editorial y técnica para crear, versionar y actualizar manuales
  de capacitación por perfil de usuario en OSpulso / GEISABPA Plataformas
  Digitales de México (formato estándar Markdown YAML + compilación 1:1 a HTML5
  y PDF). Activar al redactar, actualizar o expandir cualquier manual de
  capacitación por rol (Ejecutivo Ventas, Administrador Global, Administrador
  Organización, Médico, Dentista, Recepcionista, Contabilidad o Paciente) o al
  mantener el módulo Capacitación del CRM SaaS.
---

# Manuales de Capacitación por Perfil — OSpulso / GEISABPA

Aplica esta especialidad siempre que se cree, actualice o agregue un nuevo manual de capacitación en `docs/capacitacion/` o se sincronice con el módulo `views/crm_capacitacion.pl`.

## 1. Reglas Editoriales y Técnicas Innegociables

1. **Fuente Única de Verdad (Single Source of Truth):**
   - Cada manual vive en `docs/capacitacion/` con tres artefactos sincronizados bajo el mismo nombre base (`CAP-2026-XXX_<Perfil>`):
     - `CAP-2026-XXX_<Perfil>.md` — Fuente de verdad editable con Frontmatter YAML GEISABPA.
     - `CAP-2026-XXX_<Perfil>.html` — Versión HTML5 autónoma compilada desde el `.md` vía `utils/capacitacion_compiler.pm`.
     - `CAP-2026-XXX_<Perfil>.pdf` — Versión PDF Hoja Carta vertical 1:1 con encabezado corriente en páginas 2..N (`first_page_header: false`) y pie de página `Página X de Y`.
   - Prohibido crear manuales `.md` sueltos fuera de `docs/capacitacion/` y prohibido exponer `docs/capacitacion/` sin `.htaccess` de bloqueo HTTP (todo acceso es por proxy autenticado `api/capacitacion_api.pl`).

2. **Formato Canónico Obligatorio (GEISABPA):**
   - Respetar al pie de la letra el Frontmatter YAML y la estructura Markdown definida en [plantilla_geisabpa.md](./references/plantilla_geisabpa.md):
     - `orientation: portrait`, `page_size: letter`, `margins: "26mm 18mm 22mm 18mm"`, `first_page_header: false`
     - `font_family: "'Helvetica Neue', Helvetica, Arial, sans-serif"`, `text_align: justify`
     - Paleta institucional fija: `#0f2542`, `#1e3a5f`, `#0284c7`, `#2b6cb0`, `#f8fafc`, `#f1f5f9`, `#1e293b`, `#475569`
     - `header_running`: `GEISABPA PLATAFORMAS DIGITALES DE MÉXICO | FOLIO: [CAP-2026-XXX]`
     - `footer_running`: `Sierra Madre Oriental #163, Col. La Pradera, GAM, CDMX | israel.garay@gmail.com | pdigitalesm.com | Página {{page}} de {{pages}}`

3. **Exactitud Funcional por Perfil (Semáforo Real + Matriz RBAC):**
   - Todo manual debe incluir una **Matriz de Alcance y Acciones del Perfil** verificada contra `utils/permisos_utils.pl`, `utils/sub_sidebar.pl` y los endpoints `api/*.pl` vigentes:
     - **Qué SÍ puede realizar** (módulo por módulo, botón/acción concreta y resultado esperado).
     - **Qué NO puede realizar** (candados RBAC, límites de cartera/CLUE, candados de producción como `#723800` / `#965257`).
   - Jamás documentar funciones inexistentes como si estuvieran en producción; sincronizar versión (`1.0` -> `1.1`, `date` actualizada) en el mismo ciclo de release en que cambie un módulo.

## 2. Catálogo Progresivo de Perfiles

Consultar el registro maestro y folios asignados (`CAP-2026-001` a `CAP-2026-008`) en [matriz_perfiles.md](./references/matriz_perfiles.md).

- **Activo v1.0:** `CAP-2026-001` — **Ejecutivo de Ventas** (`docs/capacitacion/CAP-2026-001_Ejecutivo_Ventas.md`).
- **Siguientes perfiles (en expansión progresiva):** `Administrador Global`, `Administrador Organizacion`, `Medico`, `Dentista`, `Recepcionista`, `Contabilidad` y `Paciente`.

## 3. Procedimiento de Creación o Actualización de un Manual

1. Editar o crear `docs/capacitacion/CAP-2026-XXX_<Perfil>.md` siguiendo [plantilla_geisabpa.md](./references/plantilla_geisabpa.md), incrementando `version` y actualizando `date` (`DD/MM/AAAA`).
2. Recompilar la versión HTML5 con `utils/capacitacion_compiler.pm` (ya sea desde el ícono **Actualizar** en `views/crm_capacitacion.pl` o por CLI: `perl -I. -Mutils::capacitacion_compiler=compilar_manual_html -e "compilar_manual_html('CAP-2026-XXX_<Perfil>')"`).
3. Regenerar el PDF 1:1 correspondiente (desde el botón **Actualizar** de la vista `views/crm_capacitacion.pl`, que compila HTML5 + regenera y guarda el PDF en el servidor en un solo clic, o mediante el compilador headless local en desarrollo).
4. Verificar que la fila en `views/crm_capacitacion.pl` refleje la nueva versión, fecha y ambos formatos (`HTML5` + `PDF`) accesibles por proxy.

## 4. Verificación Mínima
- Frontmatter YAML completo con los 14 campos GEISABPA y folio único `CAP-2026-XXX`.
- `perl -I. -c utils/capacitacion_compiler.pm` y `api/capacitacion_api.pl` en `syntax OK`.
- Coincidencia 1:1 entre `.md`, `.html` y `.pdf` (encabezado ausente en portada, visible en páginas 2..N, pie con paginación `Página X de Y`).

## Referencias
- Plantilla canónica YAML + Markdown GEISABPA: [plantilla_geisabpa.md](./references/plantilla_geisabpa.md)
- Registro maestro de folios y matriz de perfiles: [matriz_perfiles.md](./references/matriz_perfiles.md)
