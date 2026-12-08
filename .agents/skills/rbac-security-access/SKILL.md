---
name: rbac-security-access
description: >-
  Especialidad técnica de seguridad, control de acceso RBAC híbrido (API-RBAC y
  UI-RBAC), gestión de sesiones y aislamiento perimetral (.htaccess) en OSpulso.
  Activar al crear o modificar endpoints api/*.pl, vistas protegidas views/*.pl,
  menú lateral, permisos por rol/usuario o acceso a medios clínicos.
---

# Seguridad, Gobernanza RBAC y Aislamiento Perimetral

Aplica estas reglas en toda operación que involucre autenticación, autorización o exposición de archivos.

## Reglas Cortas Obligatorias

1. **Segregación Estricta API-RBAC (Backend):**
   - Todo endpoint en `api/*.pl` debe validar sesión activa y verificar explícitamente rol y permiso CRUD (`C`, `R`, `U`, `D`) antes de leer o mutar datos.
   - Usa la resolución híbrida de 5 parámetros en `utils/permisos_utils.pl`:
     `tiene_permiso_modulo($id_empresa, $role, $mod, $accion, $id_usuario)` (prioriza *User Overrides* y hace fallback a *Matriz por Rol*).
2. **Segregación UI-RBAC (Frontend):**
   - Renderiza botones, pestañas y acciones condicionalmente según los permisos del usuario autenticado (ej. ocultar "Cobrar" a un Médico; ocultar "Wizard Clínico" a Recepción).
   - Mantén sincronizada la visibilidad del menú en `utils/sub_sidebar.pl`.
3. **Aislamiento Perimetral Zero-Trust:**
   - Prohibido exponer directamente archivos `.dat` o estudios clínicos (`dat/estudiosRX/`).
   - Los estudios diagnósticos (NOM-004) solo se sirven mediante el proxy autenticado `api/read_estudio_api.pl`.
   - Prohibido dejar scripts de prueba/reseteo accesibles vía CGI en producción.

## Verificación Mínima

- Confirmar validación de sesión + `tiene_permiso_modulo(...)` en cada acción CRUD del endpoint.
- Verificar respuesta `403` / JSON de acceso denegado ante rol no autorizado y ocultamiento equivalente en la vista.

## Ejemplos y Referencias (Carga Bajo Demanda)

- Patrones de guardia API-RBAC y renderizado condicional UI-RBAC: [rbac_guard_patterns.md](./examples/rbac_guard_patterns.md)
- Arquitectura del kernel RBAC, archivos de permisos y blindaje `.htaccess`: [rbac_and_perimeter.md](./references/rbac_and_perimeter.md)
