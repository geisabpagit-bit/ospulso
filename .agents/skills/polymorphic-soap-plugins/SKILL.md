---
name: polymorphic-soap-plugins
description: >-
  Especialidad técnica de arquitectura clínica SOAP polimórfica, flujo Multi-Tier
  de 6 pasos, práctica médica con validación NOM-004 de consentimientos, dictado
  por voz universal y Bóveda/Archivos clínicos en OSpulso. Activar al trabajar
  con views/render_consultas_privado.pl, views/partials/consultas/, serialización
  SOAP JSON, recetas, consentimientos o archivos del expediente.
---

# Arquitectura Clínica Polimórfica SOAP y Cumplimiento NOM-004/024

Aplica estas reglas en cualquier cambio al flujo de consulta médica, subformularios de especialidad o documentos clínicos.

## Reglas Cortas Operativas (Vigentes)

1. **Contrato JSON SOAP Canónico:**
   - Toda consulta privada se serializa bajo las 4 llaves raíz canónicas: `subjective`, `objective`, `assessment`, `plan`.
   - Todo dato dinámico de especialidad se encapsula en `soap.objective.especialidad_data`.
2. **Core Pipeline Único de 6 Pasos (`views/render_consultas_privado.pl`):**
   - Prohibido duplicar vistas por especialidad (nunca crear `consulta_pediatria.pl` ni `consulta_ginecologia.pl`).
   - Los 6 pasos activos en `views/partials/consultas/` se organizan en 3 macro-fases Multi-Tier:
     - **Antes:** `step_registro_privado.pl` (Paso 1)
     - **Durante (Práctica Médica):** `step_exploracion.pl` (Paso 2, incluye slot `#especialidad-subformulario-container` / Odontogramas), `step_soap.pl` (Paso 3)
     - **Cierre:** `step_comunicacion.pl` (Paso 4), `step_cierre_privado.pl` (Paso 5 NOM-151), `step_caja_privado.pl` (Paso 6)
3. **Señal de Práctica Médica y Candado de Consentimiento (NOM-004):**
   - `PracticaMedicaController` permite iniciar/concluir la práctica médica en 1 clic sin fricción en consultas ordinarias.
   - Si el paciente posee un consentimiento informado vigente de procedimiento/cirugía, se **exige confirmación obligatoria** antes de iniciar la práctica y antes de cerrar la consulta (`finalizarConsulta`).
4. **Dictado por Voz Universal y Resiliencia sin Fuga PHI:**
   - Todo `<textarea>` clínico del wizard debe integrar `toggleDictadoVoz` + `limpiarCampoTexto` (`js/dictado_voz.js`).
   - Las llamadas `fetch()` del wizard deben pasar por `SoapNet.fetchJson` con logs `[OSpulso::SOAP]` libres de datos clínicos sensibles (PHI).
5. **Aislamiento de Documentos Normativos y Bóveda/Archivos:**
   - Recetas (`recetas.dat`), consentimientos (`consentimientos.dat` + `dat/consentimientos/`) y archivos adjuntos (`dat/archivos_pacientes.dat` + `dat/archivos_pacientes/` Zero-Trust) se mantienen aislados de la nota SOAP e indexados sin duplicidad en `api/boveda_paciente_api.pl`.
   - En `api/archivos_paciente_api.pl`, subir (`<= 10 MB` carga múltiple) y eliminar son exclusivos del rol **`Medico`**.
6. **Unicidad Estricta de Consulta Activa (Anti-Sesiones Simultáneas):**
   - Prohibido que existan 2 consultas activas (`En consulta` / `Consulta en proceso`) al mismo tiempo para el mismo médico y paciente (o para el mismo médico con otro paciente).
   - Al oprimir el botón **"Consulta Express"** en el expediente (`views/render_expediente_clinico.pl`) o acceder a `views/render_consultas_privado.pl?id=<id>&origen=express`, si ya existe una consulta activa en proceso, se debe **bloquear la creación de una nueva consulta y advertir al usuario** que debe concluirla o cancelarla primero usando el botón de bote de basura (`confirmarCancelarConsultaActiva`) del **Hub de Consultas & Trazabilidad** (`#tab10`).

## Verificación Mínima

- Confirmar `perl -c` en `render_consultas_privado.pl` y cada partial modificado.
- Verificar que nuevos campos `<textarea>` incluyan `toggleDictadoVoz` y que no se rompan las 4 llaves SOAP ni el aislamiento de recetas/consentimientos/archivos.

## Ejemplos, Referencias e Inventario Legacy (Carga Bajo Demanda)

- Contrato JSON SOAP real, macro-fases y trazabilidad de práctica médica: [soap_plugin_contract.md](./examples/soap_plugin_contract.md)
- Documentación clínica, archivos activos y endpoints NOM-004: [clinical_architecture_docs.md](./references/clinical_architecture_docs.md)
- Inventario separado de parciales y rutas en desuso/legacy (para revisión posterior): [legacy_audit_backlog.md](./references/legacy_audit_backlog.md)
