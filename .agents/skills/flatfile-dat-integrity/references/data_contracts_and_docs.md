# Referencias de Persistencia `.dat` e Integridad Contable

## Documentación Canónica del Proyecto
- Diccionario de datos 3NF (`.dat`): `docs/02_data_and_rules/diccionario_datos_sdm.md`
- Fuente de verdad de arquitectura financiera, caja y CXC: `docs/02_data_and_rules/arquitectura_financiera.md`
- Registro administrativo de depuración de anomalías `.dat`: `docs/02_data_and_rules/inconsistencias.md`
- Catálogo Universal 3NF y DataTables Server-Side: `docs/03_modules_and_workflows/gestion_catalogos_serverside.md`
- Caja Rápida y motor Multi-Tarifa: `docs/03_modules_and_workflows/caja_rapida_y_multitarifa.md`

## Archivos Clave del Sistema
- `utils/db_manager.pm`: Kernel de persistencia con guardia anti-truncado en `actualizar_archivo()`.
- `dat/folios_recibos_privados.dat`: Fuente canónica de efectivo real cobrado.
- `dat/folios_recibos_publicos.dat`: Fuente canónica de Cuentas por Cobrar (CXC Estado / Municipio).
- `views/finanzas.pl`, `api/finanzas_api.pl`, `api/generar_corte_caja.pl`, `views/estado_cuenta.pl`.
