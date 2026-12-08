# Ejemplos: Componentes Móviles Táctiles e Impresión Controlada

## 1. Contenedor y Tarjeta Móvil sin Paddings Estorbosos

```html
<div class="container-fluid container-mobile-flush">
  <div class="card card-mobile-flush shadow-sm">
    <div class="card-body">
      <div class="d-grid gap-2 d-md-flex justify-content-md-end">
        <button type="button" class="btn-mobile-standard btn-mobile-outline btn-mobile-full">
          Cancelar
        </button>
        <button type="button" class="btn-mobile-standard btn-mobile-action btn-mobile-full">
          Guardar Cambios
        </button>
      </div>
    </div>
  </div>
</div>
```

## 2. Expansión Completa en Pantalla Pequeña

```html
<section class="mobile-edge-to-edge">
  <!-- Tabla DataTables o módulo principal ocupando 100% del ancho útil en móvil -->
</section>
```

## 3. Toolbar de Impresión Controlada (`.no-print`)

```html
<div class="print-toolbar no-print d-flex gap-2 justify-content-end mb-3">
  <button type="button" class="btn-mobile-standard btn-mobile-outline" onclick="window.close()">
    Cerrar
  </button>
  <button type="button" class="btn-mobile-standard btn-mobile-action" onclick="window.print()">
    Imprimir
  </button>
</div>
```
