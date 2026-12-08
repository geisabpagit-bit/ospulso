# Ejemplos: Guardia API-RBAC y Renderizado Condicional UI-RBAC

## 1. Guardia en Endpoint Backend (`api/*.pl`)

```perl
require "$base_dir/utils/permisos_utils.pl";

# 1. Validar sesión activa (usuario, empresa y rol)
unless ($id_usuario_sesion && $id_empresa && $rol) {
    print "Status: 401 Unauthorized\r\nContent-Type: application/json; charset=utf-8\r\n\r\n";
    print '{"ok":false,"error":"Sesión expirada o no autenticada"}';
    exit;
}

# 2. Verificar permiso híbrido de 5 parámetros (C, R, U, D)
unless (tiene_permiso_modulo($id_empresa, $rol, $modulo_id, $accion_crud, $id_usuario_sesion)) {
    print "Status: 403 Forbidden\r\nContent-Type: application/json; charset=utf-8\r\n\r\n";
    print '{"ok":false,"error":"Acceso denegado por política RBAC"}';
    exit;
}
```

## 2. Renderizado Condicional en Vista (`views/*.pl`)

```perl
my $puede_cobrar = tiene_permiso_modulo($id_empresa, $rol, 'caja', 'C', $id_usuario_sesion);
my $puede_editar = tiene_permiso_modulo($id_empresa, $rol, $modulo_id, 'U', $id_usuario_sesion);

# Exponer capacidades al frontend solo como banderas UI (el backend SIEMPRE revalida)
print <<"PAGE_HTML";
<div id="rbacFlags"
     data-puede-cobrar="$puede_cobrar"
     data-puede-editar="$puede_editar">
</div>
PAGE_HTML
```
