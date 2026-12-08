# Patrón Nombrado: Two-Tier CRUD + Barra de Exportación DataTables

Patrón visual canónico homologado con `views/pacientes.pl`, `views/crud_empleados.pl` y las agendas (`docs/04_standards_and_ops/guia_estilo_ui_ux.md` § 6.5, § 6.6 y § 7).

Usa este patrón cuando una vista de gestión/catálogo requiera cabecera corporativa en dos niveles, píldoras de filtro con contadores, buscador integrado, tabla `.table-diamond` y barra de exportación responsiva.

---

## 1. Hojas CSS Requeridas (Sin bloques `<style>` en el `.pl`)

```html
<link rel="stylesheet" href="../css/ospulso_master_v2.css?v=$^T">
<link rel="stylesheet" href="../css/tabla_pacientes.css?v=$^T">
<link rel="stylesheet" href="../css/sdm_mobile_standards.css?v=1.1">
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.7/css/dataTables.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/buttons/2.4.2/css/buttons.bootstrap5.min.css">
```

---

## 2. Esqueleto HTML: Header Two-Tier + Tarjeta `.table-diamond`

```html
<!-- Intercambio Perl -> JS por DOM (nunca interpolar dentro de <script>) -->
<div id="moduloConfig" class="d-none" data-clues="$clues_esc" data-user-role="$role_esc"></div>

<div class="content-wrapper container-mobile-flush p-1 p-md-3">
  <!-- BARRA EN DOS NIVELES (TWO-TIER TOOLBAR) -->
  <header id="moduloHeroHeader" class="agenda-header agenda-header-two-tier pacientes-header-two-tier mb-3">
    <!-- NIVEL 1: CABECERA NAVY CONTEXTUAL + ACCIONES PRIORITARIAS -->
    <div class="agenda-toolbar-tier1">
      <div class="container-fluid px-1 px-md-2 d-flex align-items-center justify-content-between gap-2 flex-wrap">
        <div class="tier1-context-title">
          <span class="tier1-context-icon"><i class="bi bi-grid-1x2-fill"></i></span>
          <span>Título del Módulo</span>
          <span class="opacity-50 d-none d-sm-inline">&bull;</span>
          <span class="tier1-enabled-badge d-none d-sm-inline" id="lbl_header_total">Cargando...</span>
        </div>

        <div class="d-flex align-items-center gap-2 ms-auto flex-wrap">
          <!-- Renderizar condicionalmente según UI-RBAC -->
          <button type="button" class="btn-tier1-reservar" id="btn-nuevo-registro">
            <i class="bi bi-plus-circle-fill"></i>
            <span>Nuevo Registro</span>
          </button>
          <a href="vista_relacionada.pl" class="btn-tier1-config" id="btn-accion-secundaria">
            <i class="bi bi-arrow-left-circle"></i>
            <span>Acción Secundaria</span>
          </a>
        </div>
      </div>
    </div>

    <!-- NIVEL 2: BANDEJA OPERATIVA BLANCA (PÍLDORAS + SELECTORES + BUSCADOR) -->
    <div class="agenda-toolbar-tier2">
      <div class="container-fluid px-1 px-md-2">
        <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 w-100">
          <!-- Izquierda: Píldoras de filtro con contadores -->
          <div class="d-flex align-items-center flex-wrap gap-2">
            <div class="tier2-view-group" role="group" id="moduloFiltroPills">
              <button type="button" class="btn-view-toggle btn-pac-filter-pill active" data-filtro="todos">
                <span>Todos</span> <span class="pill-count" id="cntTodos">0</span>
              </button>
              <button type="button" class="btn-view-toggle btn-pac-filter-pill" data-filtro="activos">
                <span>Activos</span> <span class="pill-count" id="cntActivos">0</span>
              </button>
            </div>
          </div>

          <!-- Derecha: Selectores ejecutivos opcionales + Buscador en píldora -->
          <div class="d-flex align-items-center flex-wrap gap-2 ms-auto">
            <div class="tier2-executive-select-btn" title="Filtrar por categoría">
              <i class="bi bi-funnel text-teal"></i>
              <select id="selFiltroCategoria" class="form-select form-select-sm">
                <option value="">Todas las Categorías</option>
              </select>
            </div>

            <div class="tier2-search-pill">
              <i class="bi bi-search text-teal"></i>
              <input type="search" id="moduloBuscadorLocal" placeholder="Buscar registro..." aria-label="Buscar registro">
            </div>
          </div>
        </div>
      </div>
    </div>
  </header>

  <!-- TARJETA PRINCIPAL DE TABLA (TIPOGRAFÍA DIAMOND) -->
  <div class="card card-mobile-flush shadow-sm mb-4 pacientes-table-card">
    <div class="card-body p-2.5 p-md-3">
      <!-- Barra de Exportación DataTables (Icon-Only en móvil) + Badge CLUES -->
      <div class="directorio-export-bar">
        <div id="moduloExportSlot" class="d-flex justify-content-center justify-content-md-start"></div>
        <div class="d-flex align-items-center gap-2 ms-auto">
          <span class="badge rounded-pill px-3 py-1 fw-semibold text-bg-light border">
            <i class="bi bi-hospital me-1 text-teal"></i>CLUES: $clues_esc
          </span>
        </div>
      </div>

      <div class="table-responsive">
        <table id="dtModulo" class="table table-diamond w-100 m-0 border-0">
          <thead>
            <tr>
              <th class="py-2.5 border-top-0">CONCEPTO / NOMBRE</th>
              <th class="py-2.5 border-top-0">DETALLE</th>
              <th class="py-2.5 border-top-0">ESTATUS</th>
              <th class="text-end py-2.5 border-top-0">ACCIONES</th>
            </tr>
          </thead>
          <tbody class="border-0"></tbody>
        </table>
      </div>
    </div>
  </div>
</div>
```

---

## 3. Configuración DataTables (Exportación + Footer en 2 Filas)

Inyectar siempre en un bloque aislado `print <<'JS';` (sin interpolación de Perl):

```javascript
const dt = $('#dtModulo').DataTable({
  deferRender: true,
  pageLength: 10,
  language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
  dom: 'Brt<"pacientes-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
  buttons: {
    dom: {
      container: { className: 'dt-buttons export-toolbar' },
      button: { className: 'btn-export' }
    },
    buttons: [
      {
        extend: 'copy',
        text: '<i class="bi bi-clipboard"></i><span class="export-label d-none d-md-inline ms-1">Copiar</span>',
        titleAttr: 'Copiar al portapapeles',
        exportOptions: { columns: ':not(:last-child)', orthogonal: 'export' }
      },
      {
        extend: 'excel',
        text: '<i class="bi bi-file-earmark-excel"></i><span class="export-label d-none d-md-inline ms-1">Excel</span>',
        titleAttr: 'Exportar a Excel',
        exportOptions: { columns: ':not(:last-child)', orthogonal: 'export' }
      },
      {
        extend: 'pdf',
        text: '<i class="bi bi-file-earmark-pdf"></i><span class="export-label d-none d-md-inline ms-1">PDF</span>',
        titleAttr: 'Exportar a PDF',
        exportOptions: { columns: ':not(:last-child)', orthogonal: 'export' }
      },
      {
        extend: 'print',
        text: '<i class="bi bi-printer"></i><span class="export-label d-none d-md-inline ms-1">Imprimir</span>',
        titleAttr: 'Imprimir tabla',
        exportOptions: { columns: ':not(:last-child)', orthogonal: 'export' }
      }
    ]
  }
});

// Montar barra de exportación en el slot homologado y conectar buscador Tier 2
dt.buttons().container().appendTo('#moduloExportSlot');
$('#moduloBuscadorLocal').on('input', function () {
  dt.search(this.value).draw();
});
```

---

## 4. Parámetros Mínimos al Solicitar Este Patrón en un Prompt

Cuando pidas aplicar **Two-Tier CRUD** a una vista `views/X.pl`, solo necesitas indicar:
1. **Tier 1:** Título, métrica del badge, botón primario (y secundario si aplica).
2. **Tier 2:** Píldoras de filtro con contadores, selectores ejecutivos extra (si aplica) y placeholder del buscador.
3. **Tabla:** Columnas visibles, modo (`serverSide: true` si aplica) y acciones por fila con sus permisos RBAC (`C/R/U/D`).
4. **Modal (opcional):** Confirmar si usa `.modal-diamond` con campos `.form-label-compact` / `.form-control-compact`.
