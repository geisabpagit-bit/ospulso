# Ejemplos: Invariantes Contables en `.dat` y DataTables Server-Side

## 1. Agregación Financiera Sin Doble Contabilidad

### ❌ Incorrecto (duplica recaudación y mezcla CXC con efectivo físico)
```perl
my $ingresos_totales = $suma_estado_cuenta
                     + $suma_folios_recibos_privados
                     + $suma_folios_recibos_publicos;
```

### ✅ Correcto (fuente canónica única por naturaleza contable)
```perl
# Efectivo real cobrado en caja (incluye Flujo Clínico + Caja Rápida)
my $efectivo_real_caja = sumar_periodo('dat/folios_recibos_privados.dat', $desde, $hasta);

# Cuentas por Cobrar a Entidad Pública / Municipio (subsidio 100%, NO es efectivo en caja)
my $cxc_estado = sumar_periodo('dat/folios_recibos_publicos.dat', $desde, $hasta);

# Los KPIs deben derivar del mismo conjunto filtrado que alimenta la tabla DataTables
```

## 2. Configuración Base de DataTables Server-Side (Catálogos 3NF)

```javascript
$('#tablaCatalogo').DataTable({
  processing: true,
  serverSide: true,
  deferRender: true,
  pageLength: 10,
  ajax: {
    url: '../api/crud_catalogo_universal_api.pl',
    type: 'POST',
    data: (d) => ({ ...d, action: 'list', clue: cfg.clue })
  }
});
```
