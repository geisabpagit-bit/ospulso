# Reglas Universales de OSpulso / SDM 2.0

## 1. Cierre Operativo Obligatorio (Git y Verificación)
- Al terminar modificaciones en el repositorio, ejecutar automáticamente `git add .`, `git commit` y `git push`.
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

## 4. Salvaguardas Base Innegociables
- Todo script `.pl` editado debe pasar `perl -c <script.pl>` sin errores antes del commit.
- Ningún endpoint `api/*.pl` puede operar sin validación de sesión y verificación RBAC.
- Ningún cálculo financiero puede sumar en paralelo `estado_cuenta.dat` y `folios_recibos_privados.dat`.
- **Regla Documental WYSIWYG (Coincidencia 1:1 en Envíos):** Al enviar cualquier documento (correo o WhatsApp), **debe coincidir exactamente lo que el usuario ve en pantalla, lo que se envía en el cuerpo del mensaje y el archivo PDF que se adjunta** (generado desde el mismo documento visual con membrete y datos reales, sin plantillas divergentes ni hardcodes).
