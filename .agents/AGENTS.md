# Reglas Universales de OSpulso / SDM 2.0

## 1. Cierre Operativo Obligatorio (Git y Verificación)
- Al terminar modificaciones en el repositorio, agregar **explícitamente** los archivos de código, estilos, scripts, skills y `docs/` modificados (prohibido usar `git add .` a ciegas si existen archivos `.dat` o adjuntos locales en el working tree), ejecutar `git commit` y `git push`.
- **Restricción Estricta de Sincronización `.dat`:** Prohibido hacer `git add`, `git commit` o sincronizar hacia GitHub/producción archivos `.dat` operativos o de prueba local (`dat/*.dat`, `dat/contadores_*.dat`, `dat/adjuntos_crm/`, `dat/archivos_pacientes.dat`, etc.), salvo que el usuario lo instruya explícitamente para un catálogo maestro específico.
- Al concluir modificaciones y sincronización Git, incluir siempre al final de la respuesta un **Plan de Verificación** detallado con los resultados comprobados.

## 2. Gobernanza y Sincronización de Documentación (Single Source of Truth)
- **Restricción de rutas**: Prohibido crear o dejar archivos `.md` sueltos en `dat/`, `api/`, `views/`, raíz del proyecto o carpetas temporales.
  - Toda documentación del sistema debe vivir exclusivamente en `docs/README.md` o en las 4 capas de `docs/`:
    - `docs/01_architecture/`: Blueprint general, pipeline core y evolución.
    - `docs/02_data_and_rules/`: Diccionario de datos (`.dat`), reglas de negocio y finanzas.
    - `docs/03_modules_and_workflows/`: Especificación operativa por módulo.
    - `docs/04_standards_and_ops/`: Guías UI/UX, estándares de código y protocolos de error.
  - **Excepción de configuración del agente**: `.agents/` (`AGENTS.md` y `.agents/skills/*/`) aloja exclusivamente reglas y skills técnicos de Antigravity, no documentación de producto.
- **Sincronización obligatoria**: Toda creación o modificación en `api/`, `views/`, `css/` o `dat/` exige actualizar en el mismo cambio el archivo `.md` correspondiente en `docs/`.

## 3. Reglas Técnicas por Especialidad (Skills Locales)
Antes de editar código o datos, activar el skill técnico correspondiente en `.agents/skills/` según la disciplina de la tarea (reemplaza el uso de "chats perfilados"):

| Especialidad Técnica | Skill Local | Cuándo activarlo |
| :--- | :--- | :--- |
| Ingeniería Perl CGI & Runtime | `perl-cgi-rendering` | Cualquier `.pl`/`.pm`, HEREDOC, sigilos, JS embebido, `sub_bottom_nav.pl`, errores HTTP 500 |
| Frontend CSS, Móvil e Impresión | `ui-mobile-css` | Vistas responsivas, `sdm_mobile_standards.css`, cero `<style>` en `.pl`, impresión `.no-print` |
| Seguridad y Control de Acceso | `rbac-security-access` | Endpoints `api/*.pl`, vistas protegidas, `permisos_utils.pl`, `.htaccess`, medios clínicos |
| Datos Flat-File `.dat` e Integridad | `flatfile-dat-integrity` | Lectura/escritura `.dat`, 3NF por CLUE, DataTables Server-Side, finanzas/caja real vs CXC |
| Arquitectura Clínica Polimórfica | `polymorphic-soap-plugins` | Pipeline SOAP único, `soap.objective.especialidad_data`, parciales en `views/partials/`, NOM-004 |
| QA Multi-Rol y Validación Funcional | `qa-role-testing` | Auditoría por perfil (`tester-medico`, `tester-dentista`, `tester-contabilidad`, `tester-administrador-global`, `tester-paciente`), frontera CLUE y guiones de prueba |
| Ventas SaaS Nivel Básico (SMB Pequeñas) | `venta-ospulso-basico` | Prospección, copy, WhatsApp, correos Anti-SPAM, guiones SPIN, demos y funnels para consultorios dentales o médicos individuales (1 persona) en México |
| Ventas SaaS Nivel Intermedio (SMB Medianas) | `venta-ospulso-intermedio` | Ventas consultivas B2B, copy, guiones SPIN, demos multi-rol, propuestas y decks para clínicas de 2+ personas (policlínicas, dentales, diagnóstico) en México |
| Ventas SaaS Nivel Avanzado (Enterprise) | `venta-ospulso-avanzado` | Ventas Enterprise B2B SaaS (OSpulso Diamond), copy C-Level, SPIN multi-stakeholder, propuestas, RFP y demos para hospitales, cadenas y entidades con CLUES |
| Capacitación y Manuales por Perfil | `capacitacion-manuales-ospulso` | Creación, actualización y compilación HTML5/PDF 1:1 de manuales de capacitación por rol (formato GEISABPA) en `docs/capacitacion/` y módulo `views/crm_capacitacion.pl` |

## 4. Salvaguardas Base Innegociables
- Todo script `.pl` editado debe pasar `perl -c <script.pl>` sin errores antes del commit.
- Ningún endpoint `api/*.pl` puede operar sin validación de sesión y verificación RBAC.
- Ningún cálculo financiero puede sumar en paralelo `estado_cuenta.dat` y `folios_recibos_privados.dat`.
- **Regla Documental WYSIWYG y Ajuste Perfecto de Paginación (Coincidencia 1:1 + Umbral `<15%`):** Al enviar o descargar cualquier documento (correo, WhatsApp o PDF), **debe coincidir exactamente lo que el usuario ve en pantalla, lo que se envía en el cuerpo del mensaje y el archivo PDF que se adjunta** (con membrete y datos reales vía `utils/org_branding_utils.pl`). El PDF generado (`js/doc_wysiwyg_pdf.js`) debe aplicar ajuste perfecto en Hoja Carta: los comprobantes de 1 hoja (`single-page-letter`, ej. Recibo de Consultorio) siempre ajustan zoom proporcional a **1 sola hoja Carta**; los documentos extensos (`smart-letter`) crean las páginas Carta necesarias según líneas estándar, pero si una página secundaria final contiene **menos del 15%** de una hoja Carta, debe compactarse suavemente en la página precedente para liberar la página huérfana.
- **Sincronización Comercial-Técnica y Revisión Mensual Preventiva (`venta-ospulso-*`):** Las 3 skills de venta (`venta-ospulso-basico`, `venta-ospulso-intermedio`, `venta-ospulso-avanzado`) deben mantenerse sincronizadas con el producto real (Semáforo 🟢 Disponible hoy vs. 🟡 Configurable/A medida) y con la normatividad mexicana vigente (`docs/Normas/`). Toda promoción de una funcionalidad de roadmap (🟡) a producción (🟢) o cambio en empaquetamiento/precios exige actualizar el playbook comercial en el mismo ciclo de release, además de una **revisión obligatoria mensual (cada 30 días)** registrada en el bloque de vigencia de cada `SKILL.md`.
