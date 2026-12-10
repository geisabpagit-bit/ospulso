---
name: qa-role-testing
description: >-
  Especialidad técnica de Aseguramiento de Calidad (QA) multi-rol y guiones de
  prueba funcionales, normativos y de seguridad en OSpulso. Activar al auditar
  entregables, validar cambios por perfil de usuario (tester-medico,
  tester-dentista, tester-contabilidad, tester-administrador-global,
  tester-paciente), comprobar fronteras RBAC/CLUE o generar guiones de prueba.
---

# QA Multi-Rol y Validación Funcional en OSpulso

Aplica este skill para auditar cambios desde la perspectiva de cada actor real del sistema y producir evidencia reproducible antes de cerrar cualquier bloque o entrega.

## Reglas Cortas Obligatorias

1. **Enfoque por Perfil (No Pruebas Genéricas):**
   - Toda auditoría QA debe declarar explícitamente qué perfiles aplica (`tester-medico`, `tester-dentista`, `tester-contabilidad`, `tester-administrador-global`, `tester-paciente`) y evaluar casos positivos (lo que SÍ debe poder hacer) y negativos (lo que DEBE bloquearse por RBAC, privacidad o regla de negocio).
2. **Frontera Intangible de Finanzas CLUE:**
   - El perfil `tester-contabilidad` debe verificar siempre con `git diff` / `git status` que ningún cambio de módulos clínicos o de consultorio privado haya tocado archivos financieros de organizaciones con CLUE (`api/imprimir_recibo_caja.pl`, `api/imprimir_recibo_publico.pl`, `api/imprimir_recibo_gasto.pl`, `api/ver_recibo.pl`, `api/imprimir_estado_cuenta.pl`, `js/estado_cuenta_spa.js`, `views/caja_*.pl` CLUE) ni mezcle `estado_cuenta.dat` con `folios_recibos_privados.dat`.
3. **Cero Hardcodes y Cero Datos Inventados:**
   - Todo documento o visor clínico debe mostrar datos reales de la organización (`utils/org_branding_utils.pl`) y del paciente; campos vacíos muestran `"Sin registro"` / `"No aplica"` o se omiten, jamás datos demo o montos inventados.
4. **Privacidad por Diseño (NOM-004 / LFPDPPP):**
   - Toda vista pública o compartida (`views/validar_documento.pl`) debe ser auditada por `tester-paciente`: cero login, cero navegación interna (`0` `<a href>` al ERP), `X-Robots-Tag: noindex`, anti-enumeración y cero fuga de diagnósticos CIE-10 o PHI sensible.
5. **Clasificación de Hallazgos y Evidencia Obligatoria:**
   - Clasifica cada hallazgo como **P0 (Bloqueante)**, **P1 (Alto)**, **P2 (Medio)** o **P3 (Cosmético)**.
   - Ningún rol puede reportarse como `PASS` sin evidencia comprobable (ejecución `perl -c`, prueba CGI/CLI, verificación de sintaxis JS o inspección exacta de código/datos).
   - No dejar scripts temporales ni archivos `.md` de reporte dentro del repositorio; los resultados se reportan en respuesta o en el directorio de artefactos.

## Verificación Mínima

- Ejecutar `perl -c` sobre todos los `.pl` del alcance y validar bloques `print <<'JS';` + `.js` externos.
- Comprobar al menos 1 caso positivo y 1 caso negativo/límite por cada perfil de rol activado.
- Emitir matriz consolidada **Rol × Criterio × Evidencia × Estado (`PASS` / `WARN` / `FAIL`)** y, si el usuario lo solicita, un **Guion de Prueba Manual con títulos claros por prueba**.

## Perfiles y Plantillas (Carga Bajo Demanda)

- Matriz detallada de los 5 perfiles de prueba (`tester-medico`, `tester-dentista`, `tester-contabilidad`, `tester-administrador-global`, `tester-paciente`): [role_profiles.md](./references/role_profiles.md)
- Plantillas de Guion de Prueba Manual y Acta de Auditoría Multi-Rol: [qa_report_template.md](./examples/qa_report_template.md)
