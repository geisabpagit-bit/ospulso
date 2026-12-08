---
name: polymorphic-soap-plugins
description: >-
  Especialidad técnica de arquitectura extensible por plugin-slots, contrato JSON
  SOAP canónico y aislamiento de documentos clínicos (NOM-004/NOM-024) en
  OSpulso. Activar al trabajar con el pipeline de consulta médica, subformularios
  de especialidad en views/partials/, serialización SOAP JSON, recetas o
  consentimientos informados.
---

# Arquitectura de Plugins Polimórficos y Contrato JSON SOAP

Aplica estas reglas en cualquier cambio al flujo clínico o creación de módulos de especialidad.

## Reglas Cortas Obligatorias

1. **Contrato de Datos JSON SOAP Canónico:**
   - Toda consulta privada debe serializarse estrictamente bajo las 4 llaves raíz canónicas: `subjective`, `objective`, `assessment`, `plan`.
   - Todo campo dinámico propio de una especialidad debe alojarse exclusivamente dentro de `soap.objective.especialidad_data`.
2. **Core Pipeline Único e Inviolable:**
   - El pipeline global (Paso 0 Registro → Agenda → Expediente → Consulta → Firma y Cierre con Caja) es único y compartido.
   - **Prohibido** duplicar vistas completas por especialidad (ej. nunca crear `consulta_pediatria.pl` ni `consulta_ginecologia.pl`).
3. **Subformularios Desacoplados (Plugin Slot):**
   - Los subformularios de especialidad se alojan exclusivamente como parciales modulares en `views/partials/consultas/` o `views/partials/especialidades/`.
   - Si una especialidad no tiene parcial dedicado, debe renderizarse obligatoriamente el componente fallback (Signos Vitales + leyenda del módulo dinámico) sin romper el flujo.
4. **Aislamiento de Documentos Normativos (NOM-004):**
   - Mantener estrictamente aislados los repositorios y flujos de recetas (`recetas.dat`) y consentimientos informados (`consentimientos.dat`) respecto al JSON de la nota SOAP.

## Verificación Mínima

- Validar que el payload guardado conserve las 4 llaves raíz SOAP y encapsule datos de especialidad dentro de `soap.objective.especialidad_data`.
- Probar tanto una especialidad con subformulario propio como una sin parcial para confirmar el renderizado del fallback.

## Ejemplos y Referencias (Carga Bajo Demanda)

- Contrato JSON SOAP canónico y estructura de Plugin Slot + fallback: [soap_plugin_contract.md](./examples/soap_plugin_contract.md)
- Documentación clínica, trazabilidad quirúrgica y normativa NOM: [clinical_architecture_docs.md](./references/clinical_architecture_docs.md)
