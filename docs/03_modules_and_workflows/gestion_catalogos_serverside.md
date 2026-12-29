# Módulo de Gestión de Catálogo Universal 3NF y Arquitectura Server-Side

## 1. Visión General y Arquitectura
El Módulo de **Catálogo Universal** (`views/manage_catalogo_universal.pl`) implementa una arquitectura relacional normalizada (3NF) aislada por organización/tenant bajo la clave sanitaria CLUES (`dat/catalogos_CLUE/<CLUES>/`).
Permite la administración integral de Departamentos, Categorías, Servicios, Productos y Tipos de Tarifa / Condiciones.
Su acceso desde el panel administrativo de tarjetas (`views/render_catalogo_principal.pl`) opera mediante **enrutamiento polimórfico inteligente**:
- Si la organización en sesión cuenta con clave sanitaria CLUES (`$rutas->{is_universal} == 1`), la tarjeta `cat_catalogo_org` se titula **"Catálogo Universal"** y conduce a `manage_catalogo_universal.pl`.
- Si la organización es un consultorio privado estándar sin CLUES (ej. dental o nutrición), la tarjeta se titula **"Catálogo de Servicios"** y conduce al catálogo 2D `manage_servicios.pl`, preservando la compatibilidad de cotizaciones y presupuestos históricos.

---

## 2. Estructura de Archivos Físicos por Organización
Cada tenant opera con su propio conjunto de datos bajo `dat/catalogos_CLUE/<CLUES>/`:

| Archivo | Contenido | Estructura / Columnas |
| :--- | :--- | :--- |
| `departamentos_<CLUES>.dat` | Departamentos médicos y operativos | `ID_DEP\|NOMBRE_DEPARTAMENTO` |
| `categorias_<CLUES>.dat` | Categorías asignadas a un departamento | `ID_CAT\|ID_DEP\|NOMBRE_CATEGORIA` |
| `catalogo_items_<CLUES>.dat` | Servicios y procedimientos clínicos | `ID_ITEM\|CODIGO_SKU\|ID_CAT\|CONCEPTO\|APLICA_IVA\|INDICACIONES\|TIEMPO_ENTREGA` |
| `catalogo_precios_<CLUES>.dat` | Matriz de precios por servicio y tarifa | `ID_PRECIO\|ID_ITEM\|TIPO_TARIFA\|PRECIO_PUBLICO\|COSTO_PROVEEDOR\|ID_PROV` |
| `productos_<CLUES>.dat` | Insumos, medicamentos y farmacia | `ID\|NOMBRE\|PRECIO\|CANTIDAD\|PRESENTACION\|DESCRIPCION\|STOCK_MINIMO` |
| `tipos_tarifas_<CLUES>.dat` | Catálogo de tipos de tarifa / condiciones | `ID_TARIFA\|CLAVE\|NOMBRE_TARIFA\|DESCRIPCION\|ACTIVO` |

---

## 3. Arquitectura DataTables Server-Side AJAX y `deferRender: true`

Para optimizar el rendimiento y la memoria en el navegador frente a catálogos extensos (más de 800 servicios):

1. **Backend Server-Side (`api/crud_catalogo_universal_api.pl`)**:
   - Incorpora la acción `datatable_servicios` que recibe `draw`, `start`, `length`, `filtro_dep`, `filtro_cat` y `filtro_texto`.
   - Efectúa el filtrado, ordenamiento y paginación en el servidor Perl devolviendo exclusivamente los registros del segmento solicitado formateados en JSON.
2. **Frontend con Renderizado Diferido (`views/manage_catalogo_universal.pl`)**:
   - Configura DataTables con `serverSide: true`, `deferRender: true` y `processing: true`.
   - Se eliminó la inyección masiva de filas `<tr>` en el HTML inicial, reduciendo el tiempo de carga del DOM a **0 ms**.
3. **Paginación Estándar de 10 Registros por Página**:
   - Ajuste global a `pageLength: 10` en `views/manage_catalogo_universal.pl` y en `js/gestion_catalogos.js`.
4. **Lista Blanca de Permisos de Edición (`api/gestion_catalogos_api.pl`)**:
   - Inclusión explícita de todos los archivos del catálogo CLUE (`catalogo_items_...`, `catalogo_precios_...`, `categorias_...`, `departamentos_...`, `productos_...`, `proveedores_...`, `tipos_tarifas_...`).

---

## 4. Reestructuración y Normalización de Catálogos por CLUE (Caso QTSMP000116)

### 4.1 Jerarquía Departamento vs Categoría
- **`departamentos_QTSMP000116.dat`**: `ID_DEP 4` corregido a **`IMAGENOLOGIA`** (Departamento General).
- **`categorias_QTSMP000116.dat`**: `ID_CAT 16|4` corregido a **`RAYOS X`** (Categoría perteneciente a Imagenología).

### 4.2 Reasignación de Inconsistencias SKU vs Categoría (31 Registros)
- **`LAB-0789` a `LAB-0795`**: Reasignados de Cat 16 (Rayos X) a `ID_CAT 15` (**Análisis Clínicos / Laboratorio**).
- **`US-0796` a `US-0814`**: Reasignados de Cat 17 (Hematología) a `ID_CAT 28` (**Ecografía / Ultrasonido**).
- **`RX-0815` a `RX-0818`**: Reasignados de Cat 15 (Análisis Clínicos) a `ID_CAT 16` (**Rayos X**).
- **`CONS-0760`**: Reasignado de Cat 39 (huérfano) a `ID_CAT 61` (**Hematología**).

### 4.3 Secuencia Canónica de SKUs en Consultas Médicas
- Reordenamiento de códigos en `catalogo_items_QTSMP000116.dat`:
  - `ID_ITEM 830`: `CONC-01` ➔ **`CONS-0830`** (Consulta Cardiología Valoración P.O.).
  - `ID_ITEM 831`: `CONH-01` ➔ **`CONS-0831`** (Consulta Hematología).
  - `ID_ITEM 832`: `CONS-0830` ➔ **`CONS-0832`** (Consulta Medicina Interna / Geriatría).
- El 100% del catálogo de consultas médicas mantiene la secuencia estandarizada `CONS-0001` a `CONS-0832`.

---

## 5. Protocolo de Persistencia y Seguridad UTF-8
- Modificaciones a catálogos se realizan bajo codificación `:raw :encoding(UTF-8)`.
- Bloqueo concurrente mediante `flock($fh, LOCK_EX)`.
- Formato de fin de línea estricto: **Pure LF (`\n`, 0 CRLF)**.
- **Serialización Segura a JavaScript (Anti-Mojibake)**: Al inyectar variables de catálogo en el DOM (`window.CATALOGO_TIPOS_TARIFAS`, etc.) dentro de scripts Perl con `use open qw(:std :utf8)`, se utiliza `JSON::PP->new->ascii(1)->encode(...)`. Esto escapa caracteres no ASCII a formato canónico `\uXXXX`, erradicando la doble codificación UTF-8 que generaba caracteres rotos (ej. `ESTÃNDAR` en lugar de `ESTÁNDAR`) en los dropdowns de la interfaz.

---

## 6. Blindaje Antihuérfanos en Rutas CLUE (`catalogo_org_utils.pl`)
- **Problema Prevenido**: Cuando una organización privada, consultorio o sesión sin CLUE invocaba `obtener_rutas_por_clue($clues)` con `$clues` vacío o indefinido, la concatenación `File::Spec->catdir($dat, 'catalogos_CLUE', '')` resolvía a la raíz `catalogos_CLUE/`, provocando que el auto-sembrado creara el archivo erróneo `tipos_tarifas_.dat` fuera del subdirectorio correspondiente.
- **Regla de Guarda Estricta**: La función `obtener_rutas_por_clue` implementa un guard clause temprano: si `$clues` está vacío o no contiene caracteres no vacíos (`!defined $clues || $clues !~ /\S/`), devuelve un hashref seguro con rutas vacías y `is_universal => 0`, omitiendo cualquier creación en disco.
- **Creación Segura**: La condición de auto-sembrado exige que `$clues ne ''` y que el subdirectorio específico del CLUE (`-d $clue_dir`) exista físicamente antes de emitir cualquier archivo `.dat`.

---

## 7. Visibilidad Departamental de Productos en Caja Rápida (`views/generar_recibo.pl`)
- **Problema Solucionado**: Los productos físicos (`productos_<CLUES>.dat`) carecen de columnas relacionales `ID_DEP` e `ID_CAT`. Al cargarse en memoria sin departamento (`dep: ''`), cualquier filtrado departamental en el modal de conceptos los excluía de la vista.
- **Mapeo Virtual en Tiempo de Ejecución**: En `_cargarCatalogoRecibo()`, los productos se registran bajo el departamento virtual `FARMACIA` (*"Farmacia / Insumos"*) y categoría `FARMACIA_CAT` (*"Medicamentos y Materiales"*).
- **Compatibilidad e Inmutabilidad**: Esto permite que el personal de caja filtre exclusivamente los medicamentos y materiales sin alterar la estructura física ni el contenido plano de `productos_<CLUES>.dat`, conservando la total compatibilidad con cotizaciones y recibos históricos.

---

## 8. Control Transaccional de Inventario, 7ª Columna (`stock_minimo`) y Bloqueo de Venta (P4)
- **Esquema Extendido de 7 Columnas**: Todos los archivos de productos (`dat/productos.dat`, `dat/productos_<ID_ORG>.dat` y `dat/catalogos_CLUE/<CLUES>/productos_<CLUES>.dat`) operan bajo la estructura de 7 columnas:
  `id|nombre|precio|cantidad|presentacion|descripcion|stock_minimo`.
- **Aprovisionamiento Automático en Alta de Organizaciones (`utils/catalogo_org_utils.pl`)**: Al crear una nueva organización mediante `crear_catalogo_org_desde_global()`, tanto el clonado desde `dat/productos.dat` como la inicialización por defecto garantizan la presencia de la cabecera y la 7ª columna `stock_minimo` (valor por defecto `5`).
- **CRUD Multi-Tenant Unificado**:
  - **Organizaciones con CLUES**: `views/manage_catalogo_universal.pl` y `api/crud_catalogo_universal_api.pl` (`save_producto`) gestionan y visualizan la columna `stock_minimo` junto con indicadores dinámicos de existencias (Agotado, Stock Bajo, Stock Normal).
  - **Organizaciones 2D (Sin CLUES)**: `views/manage_productos.pl` (y `views/manage_servicios.pl`) integran en su barra superior de DataTables tanto los botones de exportación como el buscador instantáneo (`dom` con `Bf`), resolviendo la raíz de catálogo de la organización (`resolver_id_raiz_catalogo`) y gestionando la 7ª columna `stock_minimo` vía `api/crud_productos_org_api.pl` y `api/catalogo_org_api.pl`.
- **Bloqueo Estricto y Descuento Atómico en Cajas y Puntos de Cobro (CLUES y Modelo 2D)**:
  - **Caja Rápida CLUES (`views/generar_recibo.pl` -> `api/guardar_recibo_rapido.pl`)**: En el modal de conceptos, los productos con `stock <= 0` se muestran con etiqueta *"Agotado (0 disp.)"* y su botón de adición queda bloqueado (`disabled`), impidiendo agregar al carrito más unidades de las disponibles. Al confirmar el recibo, `api/guardar_recibo_rapido.pl` valida y descuenta el inventario con `flock(LOCK_EX)`.
  - **Ciclo de Caja 2D sin CLUES (`views/caja_consultorio.pl`, `views/partials/consultas/step_caja_privado.pl`, `js/estado_cuenta_spa.js`)**:
    1. **Caja Consultorio (`views/caja_consultorio.pl` -> `api/guardar_recibo_rapido.pl`)**: Consume `api/estado_cuenta_api.pl?accion=get_catalogo`, renderiza badges dinámicos de inventario (*Stock: X u.*, *Bajo Stock: X u.*, *Agotado (0)*), bloquea clics sobre insumos agotados, limita el incremento de cantidad en el carrito a `stock_max`, envía `id_prod` e `is_producto` a `api/guardar_recibo_rapido.pl`, despliega `alertas_stock` en el recibo emitido y recarga el catálogo en vivo tras cada venta.
    2. **Wizard Clínico SOAP Paso Caja (`views/partials/consultas/step_caja_privado.pl` -> `api/cerrar_consulta_privado.pl`)**: Valida stock en `#modalCargoConsultas` y descuenta atómicamente de `productos_<ID_ORG>.dat` al cerrar la consulta médica.
    3. **Estado de Cuenta / Carrito Universal (`views/estado_cuenta.pl`, `js/estado_cuenta_spa.js` -> `api/estado_cuenta_api.pl` `accion=add_cargo`)**: Renderiza limpiamente `views/partials/consultas/modal_carrito_universal.pl` (sin fugas de heredoc), valida existencias en el modal de Nueva Orden de Servicio y descuenta atómicamente el inventario antes de registrar el cargo en `estado_cuenta.dat`.

---

## 9. Matriz Multi-Tarifa para Convenio Municipio por Día y Turno (`MUNICIPIO` y `MUNICIPIO_*`)
- **Identificación Dinámica por Prefijo (`^MUNICIPIO`)**:
  - Toda tarifa registrada en `tipos_tarifas_<CLUES>.dat` cuya clave sea `MUNICIPIO` o inicie con `MUNICIPIO_` (ej. `MUNICIPIO_LUN_VIE`, `MUNICIPIO_SAB_MAT`, `MUNICIPIO_SAB_VESP`, `MUNICIPIO_DOM_FEST`, `MUNICIPIO_URGENCIAS`) es reconocida automáticamente como tarifa aplicable al esquema **Convenio Municipio**.
  - `utils/catalogo_org_utils.pl` (`get_catalogo_universal`) ejecuta un auto-sembrado idempotente y no destructivo sobre `tipos_tarifas_<CLUES>.dat`, garantizando que tras un `hot_deploy.sh` en producción (el cual respalda y restaura íntegramente `/dat`), las 5 tarifas base `MUNICIPIO_*` se agreguen automáticamente sin sobrescribir ni alterar ningún `.dat` existente.
  - En el formulario de creación/edición de Tipos de Tarifa en `views/manage_catalogo_universal.pl`, el selector **Esquema / Ámbito** (`Privado / General` vs `Convenio Municipio`) aplica y valida automáticamente el prefijo `MUNICIPIO_` en la clave interna.
- **Múltiples Tarifas de Municipio en la Matriz del Servicio (`views/manage_catalogo_universal.pl`)**:
  - Tanto en **Consultas** (`ID_DEP = 1`) como en el resto de departamentos (**Imagenología / Rayos X**, **Laboratorio**, **Servicios**), un mismo concepto puede asociar múltiples tarifas de Municipio según el día u horario.
  - El botón rápido **`+ Municipio`** agrega secuencialmente las tarifas de Municipio activas aún no incluidas en la matriz del servicio.
- **Selección en Caja Rápida (`views/generar_recibo.pl`) e Impresión (`api/imprimir_recibo_publico.pl`)**:
  - Al atender a un empleado de Municipio (`pacienteTipoActual === 'estado'`), el selector `#containerTarifaConsulta` se habilita para elegir la tarifa de consulta de Municipio correspondiente al día/turno, y el catálogo modal (`#modalConceptosRecibo`) junto con el carrito despliegan el `<select>` interactivo de tarifas de Municipio para estudios adicionales (ej. Rayos X en Sábado Matutino o Vespertino).
  - En `api/imprimir_recibo_publico.pl`, los precios unitarios/subtotales de la tarifa seleccionada (tanto de Consultas como de otros departamentos) y el Total se imprimen exclusivamente cuando la dependencia es **DIF**, manteniéndose ocultos en el papel impreso para el resto de dependencias municipales.

---

## 10. Gobernanza del Campo `% Régimen IVA` (`aplica_iva` — Modelo A)
- **Definición en Catálogo Universal (`catalogo_items_<CLUES>.dat`, col 4 `APLICA_IVA`)**:
  - `0` (*Exento - Tasa 0% Médico*): Consultas médicas y actos clínicos exentos conforme al Art. 15 LIVA.
  - `1` (*Grava IVA 16%*): Estudios, procedimientos o servicios gravados.
  - La tabla DataTables de `views/manage_catalogo_universal.pl` (`api/crud_catalogo_universal_api.pl` `action=datatable_servicios`) exhibe un badge explícito (`Grava IVA (16%)` en ámbar vs `Exento (0%)` en gris) junto a cada concepto.
- **Aplicación Selectiva en Caja Rápida (`views/generar_recibo.pl` -> `api/guardar_recibo_rapido.pl` -> `api/imprimir_recibo_caja.pl`)**:
  - Cada ítem cargado en `masterCatalogoRecibo` y en `cartItems` conserva su bandera `aplica_iva` (`0` o `1`) y muestra la etiqueta `+IVA 16%` o `Exento 0%`.
  - Cuando se agrega al carrito de un paciente privado al menos un concepto con `aplica_iva == 1`, el switch `#chkIva` (*Tax IVA 16% sobre conceptos gravados*) se activa automáticamente (permitiendo al cajero conmutarlo manualmente si lo requiere).
  - Con `#chkIva` activo, el 16% de IVA se calcula **exclusivamente sobre la base gravable** (`aplica_iva == 1`), respetando en `$0.00` de impuesto los conceptos exentos (`aplica_iva == 0`) aunque coexistan en el mismo recibo.
  - `api/guardar_recibo_rapido.pl` recibe `caja_con_iva`, calcula `iva_monto` por concepto gravado, cuadra `TOTAL_CARGOS` y `TOTAL_ABONOS` en `folios_recibos_privados.dat`, registra `MONTO_BASE`, `IVA` y `TOTAL` en `dat/estado_cuenta.dat`, y `api/imprimir_recibo_caja.pl` desglosa `Subtotal`, `IVA (16%)` y `Total`.
- **Sincronización en Estado de Cuenta (`js/estado_cuenta_spa.js` -> `api/estado_cuenta_api.pl`)**:
  - Tanto la vista previa del carrito (`refrescarGUICarrito()`) como `accion=add_cargo` en `api/estado_cuenta_api.pl` aplican el 16% únicamente sobre los ítems con `aplica_iva == 1` cuando `#checkFactura` está activo, garantizando cuadre exacto entre pantalla y base de datos.

---

## 11. Backlog Estratégico — Medidas de Prevención (Pendiente)

- **[PENDIENTE | Corto / Mediano Plazo] Consolidar el Catálogo Universal como Fuente Única de Verdad (SSOT) por CLUE y Evaluar Impacto Multi-Organización** *(Registrado: 2026-12-29)*:
  - **Propósito:** Eliminar a corto y mediano plazo la fragmentación operativa entre `catalogo_items_<CLUES>.dat` (Depto. `CONSULTAS`) y los directorios auxiliares (`medicos_<CLUES>.dat`, `especialidades_<CLUES>.dat`), estableciendo formalmente al **Catálogo Universal** como SSOT para especialidades, médicos tratantes, servicios, tarifas y `COSTO_PROVEEDOR` en el CLUE **`QTSMP000116`** (superando la fusión en tiempo real implementada actualmente como mitigación en `api/finanzas_api.pl`).
  - **Evaluación obligatoria de impacto hacia otras organizaciones (Multi-Tenant):**
    1. **Organizaciones con CLUES (`is_universal == 1`) vs. Organizaciones 2D sin CLUES (`is_universal == 0`):** Definir frontera clara de arquitectura para no romper consultorios individuales o clínicas sin CLUES que dependen de `manage_servicios.pl`, `manage_productos.pl` y tablas 2D.
    2. **Mapa de dependencias transversales:** Auditar impacto en Caja Rápida (`views/generar_recibo.pl`), Finanzas (`views/finanzas.pl`, `api/finanzas_api.pl`, `api/imprimir_recibo_gasto.pl`), Agenda Médica (`views/agenda_medica.pl`), Atención Clínica (`views/render_consultas_privado.pl`), Gestión de Usuarios (`id_medico` en `usuarios.dat`) y Reportes Ejecutivos.
    3. **Retrocompatibilidad histórica:** Garantizar resolución 100% intacta de `ID_MEDICO` / `ID_ITEM` históricos en `folios_recibos_privados.dat`, `folios_recibos_publicos.dat`, `gastos.dat` y `citas.dat` antes de cualquier migración o deprecación.
  - **Estatus:** En lista de tareas pendientes; **no ejecutar cambios de código** hasta contar con análisis de impacto aprobado.





