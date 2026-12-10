# Plantillas QA Multi-Rol (`qa-role-testing`)

## A. Plantilla de Guion de Prueba Manual (Con Título por Prueba)

Usa este formato cuando el usuario solicite un guion paso a paso para pruebas en navegador:

```markdown
### Prueba N — <Título claro y accionable>
- **Perfil / Rol:** `<tester-...>` (ej. Médico / Recepcionista / Público sin sesión)
- **URL o Punto de Entrada:** `<ruta exacta>`
- **Precondición:** `<datos o estado requerido>`
- **Pasos:**
  1. ...
  2. ...
- **Resultado Esperado:**
  - [ ] Comprobación visible 1
  - [ ] Comprobación de seguridad/negocio 2
```

---

## B. Plantilla de Acta de Auditoría QA Multi-Rol

Usa este formato al ejecutar el skill sobre un bloque o conjunto de bloques:

| Perfil QA | Alcance Auditado | Evidencia Comprobada | Hallazgos (`P0`–`P3`) | Estado |
| :--- | :--- | :--- | :--- | :---: |
| `tester-medico` | ... | ... | Ninguno / Detalle | `PASS` / `FAIL` |
| `tester-dentista` | ... | ... | Ninguno / Detalle | `PASS` / `FAIL` |
| `tester-contabilidad` | ... | ... | Ninguno / Detalle | `PASS` / `FAIL` |
| `tester-administrador-global` | ... | ... | Ninguno / Detalle | `PASS` / `FAIL` |
| `tester-paciente` | ... | ... | Ninguno / Detalle | `PASS` / `FAIL` |
