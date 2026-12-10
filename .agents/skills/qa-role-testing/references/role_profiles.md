# Perfiles de Prueba QA Multi-Rol (`qa-role-testing`)

Carga el perfil o perfiles aplicables al alcance auditado. Cada perfil evalúa **capacidades permitidas**, **bloqueos obligatorios** y **reglas de integridad/normativa**.

---

## 1. `tester-medico` (Medicina General / Especialista)
**Roles reales en `dat/usuarios.dat`:** `Medico`, `Administrador Organizacion,Medico` (cualquier especialidad clínica).

### Checklist Obligatorio
1. **Unicidad de Consulta Activa:**
   - Solo puede existir **1 consulta activa** simultánea por médico y paciente.
   - Al pulsar **Consulta Express** existiendo una cita/consulta `En Proceso` o `En Espera` activa para ese paciente, el sistema advierte y bloquea abrir una segunda consulta, redirigiendo al **Hub de Consultas & Trazabilidad (`#tab10`)** para concluirla o cancelarla.
   - Guarda doble: bloqueo tanto en frontend (`intentarConsultaExpress`) como en backend (`render_consultas_privado.pl?origen=express`).
2. **Flujo Wizard SOAP (6 Pasos) & Consentimiento NOM-004:**
   - Confirmación obligatoria antes de practicar procedimiento/cirugía si existe consentimiento vinculado.
   - Al cerrar consulta (`api/cerrar_consulta_privado.pl`), si ya existe `id_consentimiento_vinculado`, **no** debe crear un consentimiento vacío duplicado; debe vincular el existente.
3. **Sincronización Wizard → Documentos Clínicos:**
   - **Nota Clínica (`consulta_detalles.pl`) y Modal PDF 2 hojas Carta:** muestra signos vitales reales (con unidades correctas `cm`/`m`), diagnósticos principal + secundarios (`diagnosticos_secundarios_json`), pronóstico, indicaciones higiénico-dietéticas, datos de alarma, exploración cefalocaudal, acuerdos Paso 4 y `hash_nom151` real. Cero valores inventados cuando un campo está vacío.
   - **Receta Digital (`imprimir_receta_api.pl`):** vista previa en vivo (`POST`) antes de cerrar y visor oficial al cerrar; cabecera con datos reales de la organización (`org_branding_utils.pl`), envío real por correo (`accion=send_email` + fallback `mailto:`) y botón de regreso que retorna exactamente a `return_url` incluyendo `#ancla`.
   - **Consentimiento Informado (`imprimir_consentimiento_api.pl`):** localiza registros tanto en `dat/consentimientos/paciente_<id>.json` como en `dat/consentimientos.dat`, sin markdown literal (`**...**`).
4. **Bóveda & Archivos (`#tab13`):**
   - Solo el rol `Medico` (incluyendo rol compuesto con `Medico`) puede subir (`<= 10 MB`, carga múltiple) y eliminar archivos.

---

## 2. `tester-dentista` (Odontología — Especialidad `ID_ESPE=100`)
**Roles reales en `dat/usuarios.dat`:** `Medico` o `Administrador Organizacion,Medico` con `ID_ESPE=100`.

### Checklist Obligatorio
1. **Polimorfismo Clínico (`soap.objective.especialidad_data`):**
   - El módulo de **Odontograma** y datos odontológicos viven encapsulados en `soap.objective.especialidad_data` sin contaminar el núcleo de Medicina General ni crear columnas huérfanas.
2. **Trazabilidad en Documentos Clínicos:**
   - `views/consulta_detalles.pl` renderiza los hallazgos/procedimientos de `especialidad_data` cuando existen en la consulta, y omite el bloque limpiamente cuando la consulta no tiene datos de especialidad.
   - Los diagnósticos odontológicos CIE-10 (ej. `K044`) y prescripciones dentales se reflejan íntegros en Nota SOAP y Receta Digital, pero **jamás** se filtran en el validador público QR.
3. **Consentimiento de Procedimiento Dental:**
   - Emisión, firma, vínculo al cierre de consulta e impresión vía `imprimir_consentimiento_api.pl` sin duplicación ni pérdida de texto legal.
4. **Regresión de Coexistencia:**
   - Abrir expediente con `#tab10`, `#tab11`, `#tab13` y Odontograma no produce errores JS en consola ni rompe el `return_url` con ancla.

---

## 3. `tester-contabilidad` (Caja, Recepción y Finanzas)
**Roles reales en `dat/usuarios.dat`:** `Recepcionista`, `Administrador Organizacion` (tenant con CLUE y tenant consultorio privado).

### Checklist Obligatorio
1. **Frontera Intangible de Organizaciones con CLUE (Regla Roja):**
   - Verificar mediante `git status` / `git diff` que **0 archivos** del proceso financiero CLUE hayan sido modificados (`api/imprimir_recibo_caja.pl`, `api/imprimir_recibo_publico.pl`, `api/imprimir_recibo_gasto.pl`, `api/ver_recibo.pl`, `api/imprimir_estado_cuenta.pl`, `js/estado_cuenta_spa.js`, vistas `views/caja_*.pl` de CLUE).
2. **Integridad de Doble Conteo:**
   - Confirmar que ningún cambio suma en paralelo `estado_cuenta.dat` (CXC) con `folios_recibos_privados.dat` (flujo real de caja).
3. **Recibo de Caja de Consultorio Privado (`api/imprimir_recibo_caja_consultorio.pl`):**
   - Branding real (logo, razón social, domicilio, RFC) vía `org_branding_utils.pl`, cero hardcodes demo, cero monto inventado (`$500.00` eliminado en `verReciboPrevio()`).
   - Cabecera Two-Tier con botón de regreso funcional y QR `tipo=RECIBO_CONS` verificable en `ospulso.com` sin exponer historial clínico.
4. **Aislamiento RBAC Clínico vs Financiero:**
   - Confirmar que `Recepcionista` / perfil no médico **no** puede subir/eliminar archivos en `archivos_paciente_api.pl` ni emitir recetas/cerrar consultas médicas.

---

## 4. `tester-administrador-global` (Arquitectura, Multi-Tenant, Seguridad y Estándares)
**Roles reales en `dat/usuarios.dat`:** `Administrador Global` (`0:0`) y `Administrador Organizacion`.

### Checklist Obligatorio
1. **Multi-Tenant y Roles Compuestos:**
   - `utils/org_branding_utils.pl` resuelve correctamente `id_empresa:id_sucursal` (ej. `909784:0`), herencia de matriz en sucursales, y ruta raíz independiente del directorio de invocación (`views/`, `api/`, CLI).
   - Roles compuestos (`Administrador Organizacion,Medico`) conservan privilegios válidos sin falsos bloqueos.
2. **Cero Hardcodes y Estándar Two-Tier (`ui-mobile-css`):**
   - `0` strings demo (`OsPulso Clinical Suite`, `Hospital SDM Diamond`, `Av Reforma 100`, `QTSMP000116`, `CONS-DEMO-001`, `SEDE ROMA NORTE`, etc.).
   - `0` bloques `<style>` inline en scripts `.pl` modernizados; uso de `css/documentos_clinicos_print.css` / `css/receta_medica_digital.css`.
   - Cero `onload="window.print()"` automático: siempre vista previa controlada antes de imprimir.
3. **Higiene Perl CGI & JS (`perl-cgi-rendering`):**
   - `perl -c` `syntax OK` en 100% de los scripts `.pl`.
   - Bloques JS aislados en `print <<'JS';` (sin colisiones `\'`), `vm.Script` sin errores y `0` `catch` vacíos silenciosos.
4. **Seguridad Perimetral y Gobernanza `docs/`:**
   - Todo endpoint autenticado valida sesión/RBAC; `views/validar_documento.pl` opera en modo estricto solo-lectura con `X-Robots-Tag: noindex, nofollow, noarchive`, `Referrer-Policy: no-referrer` y `Cache-Control: no-store`.
   - Documentación sincronizada en `docs/` (cero `.md` sueltos en raíz, `api/`, `views/` o `dat/`).

---

## 5. `tester-paciente` (Paciente / Farmacia / Tercero Verificador QR)
**Actor real:** Paciente en portal, destinatario de correo/WhatsApp o tercero escaneando QR en `https://ospulso.com/views/validar_documento.pl`.

### Checklist Obligatorio
1. **Aislamiento Total del Validador QR (`views/validar_documento.pl`):**
   - Abre sin requerir login ni cookie de sesión.
   - Contiene **0 enlaces internos** (`<a href=`) hacia el ERP, login o módulos del sistema.
   - Incluye botón visible y funcional **Cerrar Vista**.
2. **Anti-Enumeración Criptográfica:**
   - Folio inexistente, tipo alterado o token `v` adulterado responden genéricamente `DOCUMENTO NO VERIFICABLE` sin revelar si el folio existe o a qué paciente pertenece.
3. **Política de Privacidad por Tipo de Documento (LFPDPPP / NOM-004):**
   - **`RECETA`:** muestra vigencia (alerta automática a los 30 días Art. 226 LGS), organización emisora, médico/cédula, iniciales/nombre enmascarado del paciente y tabla de medicamentos prescritos; **JAMÁS** muestra diagnóstico CIE-10 ni antecedentes clínicos.
   - **`NOTA_SOAP`, `CONSENTIMIENTO`, `NOTA_QX`, `ALTA_QX`, `RECIBO_CONS`:** muestra únicamente constancia de autenticidad (tipo, folio, fecha, organización, médico y hash SHA-256 verificado); **JAMÁS** filtra motivo de consulta, exploración física, diagnósticos, firmas manuscritas ni detalles quirúrgicos.
4. **Canales de Entrega al Paciente:**
   - Enlace copiado, WhatsApp y correo de receta usan el nombre real de la organización (nunca `"OsPulso Clinical Suite"`) y apuntan a `https://ospulso.com/views/validar_documento.pl?...`.
