# Referencias de Arquitectura Clínica Polimórfica y Documentos NOM-004

## Documentación Canónica del Proyecto
- Pipeline de atención médica, Multi-Tier SOAP, Práctica Médica y dictado por voz: `docs/03_modules_and_workflows/atencion_medica_y_consultas.md`
- Reglas de negocio SOAP polimórficas y unificación de expediente: `docs/02_data_and_rules/reglas_negocio_sistema.md`
- Trazabilidad quirúrgica y consentimientos informados (NOM-004 / OMS): `docs/01_architecture/04_trazabilidad_quirofano_y_consentimientos.md`
- Diccionario de datos (incluyendo `archivos_pacientes.dat` y `consentimientos.dat`): `docs/02_data_and_rules/diccionario_datos_sdm.md`
- Cumplimiento normativo NOM-004-SSA3-2012 / NOM-024-SSA3-2012: `docs/04_standards_and_ops/cumplimiento_y_contribucion.md`

## Componentes Activos del Pipeline Privado (6 Pasos)
- Orquestador principal: `views/render_consultas_privado.pl`, `js/consulta_flow_privado.js`, `css/consulta_flow.css`, `js/dictado_voz.js`
- Pasos activos en `views/partials/consultas/`:
  1. `step_registro_privado.pl` (Antes · S)
  2. `step_exploracion.pl` (Durante · O + Slot `#especialidad-subformulario-container` / Odontogramas)
  3. `step_soap.pl` (Durante · A/P + Receta)
  4. `step_comunicacion.pl` (Cierre · Acuerdos + Consentimientos)
  5. `step_cierre_privado.pl` (Cierre · Firma NOM-151)
  6. `step_caja_privado.pl` (Cierre · Caja y Seguimiento)
- Bóveda, Archivos y Consentimientos:
  - `api/boveda_paciente_api.pl` (Índice virtual cero duplicidad + sellado NOM-151)
  - `api/archivos_paciente_api.pl` (Carga múltiple <= 10 MB y borrado exclusivo `Medico` + proxy NOM-004)
  - `api/consentimientos_api.pl` (CRUD de consentimientos con API-RBAC híbrido)
  - `views/render_expediente_clinico.pl` (`#tab11` Consentimientos y `#tab13` Archivos)

## Elementos Separados para Revisión Posterior
- Ver inventario completo de archivos/rutas legacy o en desuso en [legacy_audit_backlog.md](./legacy_audit_backlog.md).
