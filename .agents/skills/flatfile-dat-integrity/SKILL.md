---
name: flatfile-dat-integrity
description: >-
  Especialidad técnica de persistencia flat-file (.dat), normalización 3NF por
  tenant (CLUE), DataTables Server-Side AJAX e invariantes de integridad
  contable/transaccional en OSpulso. Activar al leer, escribir, migrar, depurar
  o agregar archivos .dat, catálogos server-side, cortes de caja, recibos o
  estados de cuenta.
---

# Persistencia Flat-File (`.dat`), 3NF e Integridad Transaccional

Aplica estas reglas en toda lectura, escritura, agregación o depuración sobre archivos `.dat`.

## Reglas Cortas Obligatorias

1. **Integridad Estructural y Protección Anti-Truncado:**
   - Opera siempre respetando las cabeceras canónicas documentadas en el diccionario de datos (ej. 12 columnas en `usuarios.dat`) y las guardias de `utils/db_manager.pm`.
   - Nunca sobrescribas tablas críticas (`usuarios.dat`, `negocios.dat`, `negocios_config.dat`, `perfiles.dat`, `estado_cuenta.dat`, `pacientes.dat`, `citas.dat`) con conjuntos vacíos ni sin respaldo con timestamp.
2. **Normalización 3NF Multi-Tenant y Server-Side AJAX:**
   - Segrega catálogos y tarifas por tenant `CLUE` (`*_CLUES.dat`).
   - En listados grandes, utiliza DataTables Server-Side AJAX con `deferRender: true` y paginación por defecto de 10 registros.
3. **Invariantes de Integridad Contable (Flujo Real vs CXC):**
   - Consulta siempre `docs/02_data_and_rules/arquitectura_financiera.md` antes de tocar cálculos en finanzas, corte de caja, recibos o estados de cuenta.
   - **Fuente Canónica de Efectivo Real (Anti-Doble Contabilidad):** `dat/folios_recibos_privados.dat` es la única fuente de ingresos cobrados en caja (cubre tanto Flujo Clínico Canónico como Caja Rápida / Mostrador). **Prohibido** sumar en paralelo `estado_cuenta.dat` + `folios_recibos_privados.dat`.
   - **Segregación de CXC Estado:** Los convenios/órdenes públicas con subsidio 100% en `dat/folios_recibos_publicos.dat` NO son efectivo físico en caja; computarlos únicamente como Cuentas por Cobrar (CXC Estado) hasta su liquidación.
   - **Drilldown Bidireccional al Centavo:** Todo total en KPIs ejecutivos debe cuadrar al centavo con el desglose de sus tablas DataTables en el periodo filtrado.

## Verificación Mínima

- Validar cabeceras, conteo de columnas y respaldo previo ante cualquier mutación de `.dat`.
- En cambios de agregación financiera, comprobar conciliación exacta KPI = suma de filas del desglose (efectivo real separado de CXC).

## Ejemplos y Referencias (Carga Bajo Demanda)

- Patrones de conciliación anti-doble contabilidad y contrato DataTables Server-Side: [dat_and_accounting_patterns.md](./examples/dat_and_accounting_patterns.md)
- Diccionario de datos, arquitectura financiera y registro de inconsistencias: [data_contracts_and_docs.md](./references/data_contracts_and_docs.md)
