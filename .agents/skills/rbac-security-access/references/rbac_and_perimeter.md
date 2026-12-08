# Referencias de Seguridad RBAC y Blindaje Perimetral

## Documentación Canónica del Proyecto
- Matriz dinámica de permisos, User Overrides y diagnóstico de bugs RBAC: `docs/03_modules_and_workflows/matriz_dinamica_permisos_rbac.md`
- Blindaje perimetral `.htaccess` (Fases 1–4) y bloqueo de scripts radioactivos: `docs/04_standards_and_ops/protocolos_diagnostico_errores.md`
- Reglas generales de gobernanza RBAC: `docs/02_data_and_rules/reglas_negocio_sistema.md`

## Archivos Clave del Kernel
- `utils/permisos_utils.pl`: Función `tiene_permiso_modulo($id_empresa, $role, $mod, $accion, $id_usuario)`.
- `utils/sub_sidebar.pl`: Menú lateral dinámico sincronizado con RBAC.
- `utils/sub_acceso_denegado.pl`: Pantalla estándar de acceso denegado en vistas.
- `api/read_estudio_api.pl`: Proxy autenticado para estudios clínicos en `dat/estudiosRX/`.
- Persistencia de permisos: `dat/permisos_usuarios_<ID_EMPRESA>.dat` (override) → `dat/permisos_roles_<ID_EMPRESA>.dat` / `dat/roles.dat` (fallback).
