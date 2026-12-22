# Directorio Clínico y CRUD de Pacientes (`views/pacientes.pl` y `views/crud_paciente.pl`)

## 1. Visión General
El módulo de **Pacientes** administra el padrón de expedientes clínicos institucionales del sistema OSPulso. Se articula a través de dos interfaces principales:
1. **Directorio Clínico** (`views/pacientes.pl`): Tabla maestra con DataTables protegida por RBAC multi-tenant para búsqueda, visualización y gestión de expedientes.
2. **Formulario Clínico de Paciente** (`views/crud_paciente.pl`): Interfaz integral para la inscripción oficial (alta) y actualización (edición) de fichas clínicas, antecedentes heredofamiliares, patológicos, no patológicos y localización oficial SEPOMEX.

---

## 2. Estandarización UI/UX (Homologación Two-Tier Toolbar con Suite de Agendas)
El diseño visual del Directorio Clínico (`views/pacientes.pl`) se encuentra homologado con la **Barra de Herramientas en Dos Niveles (`Two-Tier Toolbar`)** de la Suite de Agendas (`views/agenda_main.pl` y `views/agenda_espacios.pl`), mediante clases compartidas en `css/ospulso_master_v2.css` y refinamientos responsivos en `css/tabla_pacientes.css`:
- **Nivel 1 — Cabecera Navy Contextual (`.agenda-toolbar-tier1`)**:
  - Fondo azul marino corporativo (`#0A2A66` → `#082152`) con borde inferior teal clínico de 2px (`#19B7A5`).
  - Lado izquierdo (`.tier1-context-title`): Ícono institucional (`.tier1-context-icon`), título `Directorio de Pacientes` y badge dinámico de conteo en vivo (`#lbl_header_pacientes_total`, clase `.tier1-enabled-badge`).
  - Lado derecho: Botón principal `.btn-tier1-reservar` (**`Agregar nuevo paciente`**). Con la arquitectura SSOT activa, toda gestión de empleados y beneficiarios municipales se centraliza directamente en `views/pacientes.pl` (sin botón duplicado a `crud_empleados.pl`).
- **Nivel 2 — Bandeja Operativa Blanca (`.agenda-toolbar-tier2`)**:
  - Lado izquierdo: Conmutador segmentado de origen/estatus (`.tier2-view-group` + `.btn-view-toggle.btn-pac-filter-pill` con contadores `.pill-count` en vivo) y menú compacto desplegable **`Exportar`** (`#dropdownPacientesExport`, clase `.tier2-executive-select-btn`) para Copiar, Excel, PDF e Imprimir conectado al motor DataTables Buttons.
  - Lado derecho: Selectores ejecutivos condicionales para organizaciones con `PACIENTES_ESTADO = 1` (Selector de Dependencia `.tier2-dep-select` y toggle **`Agrupar por Rama`** `.btn-rama-toggle-tier2`), más el buscador local en cápsula (`.tier2-search-pill`, `#pacientesBuscadorLocal`) sincronizado bidireccionalmente con `#globalSearch`.
  - Fila contextual de rama activa (`#chipFiltroRamaActivo`) integrada dentro del mismo Nivel 2.
- **Tarjetas Clínicas y Responsividad Móvil**: Contenedores `.card-mobile-flush` con bordes institucionales verde azulado (`1.5px solid var(--md-teal-clinical)`), `z-index: 1060` y `overflow: visible` para menús flotantes sin recortes, preservando visibilidad y usabilidad táctil de la barra Two-Tier tanto en escritorio como en dispositivos móviles (`css/sdm_mobile_standards.css`).

---

## 3. Flujo Inteligente de Alta e Importación de Empleados Municipales (Capacidad SaaS: `PACIENTES_ESTADO`)

### 3.1 Gobernanza de la Capacidad SaaS
El sistema verifica de forma estricta en el backend si la organización activa tiene habilitada la capacidad `PACIENTES_ESTADO`:
- Consulta `dat/negocios_config.dat` para `$id_empresa` y clave `PACIENTES_ESTADO == '1'`.
- En caso de la organización matriz (`0` o vacía) sin registro explícito previo, aplica el fallback canónico verificando si cuenta con clave `CLUES` asignada en `dat/negocios.dat`.
- Inyecta de forma segura las directivas `window.HAS_PACIENTES_ESTADO` y `window.ORG_CLUES`.

### 3.2 Modal de Decisión Inicial
Si la organización cuenta con `HAS_PACIENTES_ESTADO = 1`:
- Al pulsar **"Agregar nuevo paciente"** en `views/pacientes.pl`:
  - Se despliega un diálogo interactivo (SweetAlert2) consultando al operador:
    - **[ Captura Nueva ]**: Conduce a `views/crud_paciente.pl` en blanco para captura manual tradicional.
    - **[ Importar Municipio ]**: Abre de inmediato el modal de búsqueda asistida del padrón de empleados.
- Si `HAS_PACIENTES_ESTADO = 0`: Continúa directamente al formulario sin interrupciones.

### 3.3 Buscador Reactivo Asistido (Estándar Caja Rápida)
Tanto en `views/pacientes.pl` como en `views/crud_paciente.pl` (mediante botón superior *"Importar Empleado Municipio"*):
- **Campo de Entrada con Lupa**: Permite ingresar números de empleado o nombres/apellidos.
- **Sugerencias AJAX en Vivo**: A partir de **2 caracteres o dígitos**, dispara la búsqueda reactiva con *debounce* hacia `api/buscar_empleadosmun.pl`.
- **Resolución Automática de Dependencias**: El endpoint consulta el catálogo oficial de dependencias de la CLUES (`dependencia_<CLUES>.dat`) e incorpora el nombre formal de la dependencia en los resultados.
- **Lista de Resultados**: Despliega tarjetas interactivas indicando:
  - Nombre completo del paciente.
  - Relación / Parentesco (`Empleado` titular o `Beneficiario`).
  - No. de Empleado oficial.
  - Dependencia de adscripción.
  - Datos de contacto (teléfono y correo).
  - Botón de acción: *"Importar"*.

### 3.4 Volcado de Datos a "Información de Identidad"
Al seleccionar un empleado en el modal:
- **Nombre Completo** (`#nombreCompleto`): Nombre del empleado/beneficiario en MAYÚSCULAS normalizadas.
- **Teléfono de Contacto** (`#telefono`): Teléfono registrado en el padrón municipal.
- **Correo Electrónico** (`#correo`): Correo registrado o institucional.
- **Dependencia / Adscripción** (`#dependencia`): Nombre formal de la dependencia municipal.
- **No. Empleado Municipal** (`#num_empleado_estado`): Número de control en el estado/municipio.
- **Ocupación** (`#ocupacion`): "Servidor Público Municipal" o la relación de parentesco junto con la dependencia.
- **Badge Institucional**: Activa el indicador `#badgeOrigenEmpleado` señalando que proviene del padrón municipal para trazabilidad administrativa.
- **Intercomunicación entre Vistas**: Si la selección se ejecuta desde `pacientes.pl`, los datos viajan mediante `sessionStorage` seguro hacia `crud_paciente.pl`, volcándose automáticamente al renderizar y notificando al usuario mediante toast SweetAlert2.

---

## 4. Persistencia en Backend (`api/pacientes_crud_api.pl`)
- El endpoint recibe el payload JSON UTF-8 incluyendo `dependencia` y `num_empleado_estado`.
- Los datos de dependencia y número de empleado se almacenan de forma atómica dentro de la estructura de antecedentes del expediente (`dat/pacientes_antecedentes.dat`).
- Al consultar el perfil para edición (`api/pacientes_api.pl?accion=get_perfil`), ambos campos son recuperados y prellenados automáticamente en el formulario.

---

## 5. Importación Masiva de Rama Familiar en 1 Clic (`api/importar_rama_familiar_api.pl`)

### 5.1 Gobernanza y Seguridad (RBAC + SaaS Capability)
- Disponible exclusivamente para organizaciones con `PACIENTES_ESTADO = 1` y CLUES configurada.
- Bloqueo backend estricto para `Administrador Global` y `Paciente`; habilitado para `Administrador Organizacion`, `Recepcionista`, `Medico`, `Asistente` y `Soporte`.
- Excluye dinámicamente cualquier registro con estatus `BAJA` o número de empleado inválido (`0000`).

### 5.2 Bloqueo Inteligente por Miembro (Anti Re-Importación — Opción B)
- Cada paciente importado registra su huella en `dat/pacientes_antecedentes.dat` (`num_empleado_estado`, `dependencia`, `relacion_municipio`, `emp_source_key`, `id_titular_paciente`, `origen_importacion`).
- El sistema cruza en tiempo real los pacientes **vigentes** de `dat/pacientes.dat` del tenant activo (ignorando registros huérfanos) contra el padrón fuente `empleadosmun_<CLUES>.dat`.
- **Bloqueo total de rama importada**: Cuando todos los integrantes de una rama ya existen en el directorio clínico, la rama desaparece del buscador y el backend rechaza cualquier intento de re-importación (`already_imported: 1`).
- **Detección de nuevos beneficiarios**: Si posteriormente se agrega un nuevo beneficiario a una rama previamente importada en `empleadosmun_<CLUES>.dat`, la rama vuelve a aparecer en el buscador marcando con badge `Ya importado` a los existentes e importando **únicamente** a los integrantes pendientes.
- **Deduplicación inteligente**: Si algún integrante de la rama ya existía previamente en el directorio clínico por nombre normalizado, se omite sin duplicarlo e importa al resto de la familia reportando el conteo exacto de creados y omitidos.
- **Limpieza en cascada al eliminar**: Al borrar un paciente en `views/pacientes.pl`, también se purgan sus filas asociadas en `pacientes_antecedentes.dat` y `pacientes_domicilio.dat`, evitando bloqueos fantasma y manteniendo exactos los indicadores de avance.

### 5.3 Reglas de Datos de la Importación en Lote
- **Médico Tratante**: Todos los expedientes importados por rama se registran con `ID_MEDICO = 0` (*Abierto*).
- **Herencia de Teléfono**: Si un beneficiario tiene teléfono vacío o en ceros (`0000000000`), hereda automáticamente el teléfono válido del titular de su rama; si tampoco existe, se guarda vacío para captura posterior.
- **Dependencia y Ocupación**: Se resuelve el nombre formal desde `dependencia_<CLUES>.dat` y se guarda en `dependencia` y `ocupacion`.
- **Tutor**: Para beneficiarios se precarga el nombre del titular en la columna `TUTOR` de `pacientes_antecedentes.dat`.

### 5.4 Tablero Numérico de Avance (2 Porcentajes Dinámicos al 100%)
Dado que el padrón fuente evoluciona constantemente, ambos porcentajes se recalculan en vivo en cada consulta e importación y se muestran sincronizados en la **mini-tarjeta KPI** de `views/pacientes.pl` y en la **cabecera del modal** de importación:
1. **Avance Empleados / Ramas (100%)**: `(Ramas 100% importadas / Total de ramas activas en fuente) × 100`.
2. **Avance Total Registros (100%)**: `(Registros individuales importados / Total de registros activos en fuente) × 100`.

### 5.5 Depuración Administrativa del Padrón Fuente
- Todas las anomalías detectadas en `empleadosmun_QTSMP000116.dat` (registros en `BAJA`, líneas truncadas/desplazadas, números `0000`, ramas sin titular o con múltiples titulares, nombres duplicados o con caracteres no alfabéticos) fueron movidas a [inconsistencias.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/inconsistencias.md) para revisión administrativa y re-alta controlada.

---

## 6. DataTable Inteligente del Directorio Clínico (`views/pacientes.pl` y `api/pacientes_dt_api.pl`)

El listado principal se adapta dinámicamente a la capacidad SaaS `PACIENTES_ESTADO` de la organización autenticada:

- **Organizaciones privadas (`PACIENTES_ESTADO = 0`)**: Mantienen el esquema compacto anti-desbordamiento (`table-layout: fixed`) de **4 columnas** (`PACIENTE | CONTACTO | F. NAC / SEXO | ACCIONES`), omitiendo la columna de ID interno.
- **Organizaciones con convenio (`PACIENTES_ESTADO = 1`)**:
  1. **Header y Tarjeta Estándar Finanzas**: Encabezado `.diamond-header-compact`, tarjeta con borde teal institucional (`.pacientes-table-card`), barra de exportación (`Copiar / Excel / PDF / Imprimir`) y buscador local en píldora sincronizado con `#globalSearch`.
  2. **Barra de Filtros Ejecutivos**: Píldoras con contadores en vivo (`Todos`, `Privados`, `Municipio / Estado`, `Ficha incompleta`), selector de **Dependencia** (desde `dependencia_<CLUES>.dat`) y botón toggle **`Agrupar por Rama`**.
  3. **Esquema Anti-Desbordamiento de 5 Columnas Visibles**: `PACIENTE (31%) | ORIGEN / ADSCRIPCIÓN (22%) | CONTACTO (15%) | F. NAC / SEXO (14%) | ACCIONES (148px fijos)` + columna oculta de `RowGroup`. Usa tipografía compacta (`Plus Jakarta Sans` / `Inter`), truncado con tooltip, botones compactos de `28×28px` (`.pac-act-btn`) con ancho garantizado y `data-label` automático para tarjetas móviles.
  4. **Búsqueda Server-Side Ampliada**: `api/pacientes_dt_api.pl` cruza `pacientes_antecedentes.dat` y permite buscar por nombre (insensible a acentos), CURP, teléfono, correo, **número de empleado**, **dependencia** y **relación**, devolviendo `recordsTotal`, `recordsFiltered` y `counts` exactos.
  5. **Agrupación Visual por Rama Familiar (`RowGroup`)**: Al activar `Agrupar por Rama` o pulsar el botón `Ver rama` en una fila, el backend ordena por número de empleado (Titular primero) y renderiza una cabecera por familia con acceso rápido para aislar esa rama. Las exportaciones incluyen automáticamente la columna `Origen / Adscripción`.

---

## 7. Política de Baja en 2 Niveles, IDs Irreversibles y Archivado NOM-004 (`api/eliminar_paciente_api.pl`)

Aplica de manera uniforme a **todas las organizaciones** (privadas y con `PACIENTES_ESTADO = 1`), gobernada por RBAC y aislamiento multi-tenant estricto. Se bloquea cualquier borrado directo por URL (`?delete_id=`).

### 7.1 Inmutabilidad del Identificador (`ID_PACIENTE`)
- `dat/contador_pacientes.dat` es monotónico e irreversible. Cuando un expediente se elimina físicamente, **su ID queda quemado y jamás se reutiliza** ni en la misma organización ni en otra, garantizando integridad forense en `dat/audit_logs.dat` y ausencia de colisiones entre carpetas multi-tenant (`dat/estudiosRX/<id>/`, `dat/odontogramas/paciente_<id>.json`).

### 7.2 Auditoría Previa de Actividad (`accion=inspeccionar`)
Antes de permitir una baja, el servidor inspecciona **15 fuentes reales**:
- **Clínico**: `citas.dat`, `consultas_clinicas.dat`, `consulta_draft.dat`, `recetas.dat`, `consentimientos.dat`, `tratamientos.dat`, `odontogramas.dat`, `dat/odontogramas/paciente_<id>.json`, `quirofano.dat`, `estudios.dat` y `dat/estudiosRX/<id>/`.
- **Financiero**: `estado_cuenta.dat`, `cotizaciones.dat`, `folios_recibos_privados.dat` y `folios_recibos_publicos.dat`.

### 7.3 Resolución en 2 Niveles
1. **Nivel 1 — Eliminación Física Atómica en Cascada (`accion=eliminar_fisico`)**:
   - Permitida **exclusivamente** si el expediente tiene `0` registros clínicos y `0` movimientos financieros.
   - Purga atómicamente `pacientes.dat`, `pacientes_antecedentes.dat`, `pacientes_domicilio.dat`, su cuenta exclusiva de Portal Paciente en `usuarios.dat` (si existía) y carpetas residuales.
   - Garantiza que `contador_pacientes.dat >= id` (ID quemado) y registra `EliminarFisico` en `audit_logs.dat`.
   - Si pertenecía a una rama municipal, el miembro vuelve a estar disponible como pendiente y los % de avance se recalculan al instante.
2. **Nivel 2 — Bloqueo Hard-Delete y Archivado NOM-004 (`accion=archivar` / `accion=reactivar`)**:
   - Si el expediente cuenta con **≥1 registro clínico o financiero**, el backend rechaza el borrado físico (`blocked_nom004: 1`) y presenta el desglose exacto de actividad.
   - Al archivar, marca la columna `14` (`ESTATUS = INACTIVO`) en `pacientes.dat`, registra metadatos de archivo en `pacientes_antecedentes.dat` y desactiva el acceso en `usuarios.dat` sin destruir historial ni cuadre contable.
   - Los pacientes archivados se excluyen automáticamente del directorio activo y de `api/autocomplete_pacientes.pl`, permaneciendo consultables y **reactivables en 1 clic** desde la pestaña `Archivados` en todas las organizaciones.

---

## 8. Retiro de Escritura en `views/crud_empleados.pl` (Visor de Solo Lectura SSOT)

Para eliminar cualquier riesgo de doble fuente de verdad o sobrescritura por la proyección SSOT:

1. **Bloqueo Backend en `api/crud_empleados_api.pl`**: Las acciones `crear`, `editar` y `eliminar` quedan deshabilitadas permanentemente devolviendo `{ ok: 0, readonly: 1 }`. Únicamente permanecen activas las consultas de lectura (`list`, `inspeccionar_rama`, `check_num`) y la tabla incluye `id_paciente` (extraído de `PAC-<id>`).
2. **Conversión a Visor de Solo Lectura (`views/crud_empleados.pl`)**: Se removieron el botón `Nuevo Registro`, el modal de alta/edición y las acciones de borrado. El visor conserva filtros, agrupación por rama y exportación (Copiar/Excel/PDF/Imprimir) para auditoría, y cada fila enlaza directamente a `render_expediente_clinico.pl?id=<id>` y `crud_paciente.pl?id=<id>`.
3. **Redirección de Dependencias al Flujo SSOT**:
   - **`views/pacientes.pl`**: Retirado el botón `Empleados Municipio` del Nivel 1; agregado soporte para `?emp=<num>` para abrir directamente filtrada una rama familiar.
   - **`views/generar_recibo.pl` (Caja Rápida)**: Los botones **`Gestionar Rama en Pacientes`** (`pacientes.pl?emp=<num>`) y **`Registrar Empleado / Beneficiario en Pacientes`** (`crud_paciente.pl?num_empleado=<num>`) redirigen al flujo oficial SSOT con precarga automática del número de empleado.

---

## 9. Arquitectura SSOT, Proyección al Vuelo y Migración Masiva de Padrón Municipal (`QTSMP000116`)

Para eliminar la doble captura y la desincronización entre `dat/pacientes.dat` y `dat/catalogos_CLUE/<CLUES>/empleadosmun_<CLUES>.dat` sin romper ningún proceso financiero ni de Caja Rápida (`api/finanzas_api.pl`, `api/generar_corte_caja.pl`, `api/get_recibos_caja_api.pl`, `api/imprimir_recibo_caja.pl`, `api/imprimir_recibo_publico.pl`, `api/buscar_familia_empleado.pl`, `api/buscar_empleadosmun.pl`):

### 9.1 Optimización de Rendimiento y Campos Municipales Completos
- **`views/pacientes.pl`**: Se eliminó la lectura muerta O(N) de `dat/pacientes.dat` durante el render HTML inicial, se habilitó `deferRender: true` en DataTables y el banner KPI muestra el estado verde **`Padrón Municipal sincronizado al 100%`** cuando ambos indicadores llegan a `100.00%`.
- **`api/pacientes_dt_api.pl`**: Filtra primero los expedientes por tenant y decodifica `dat/pacientes_antecedentes.dat` **exclusivamente** para los IDs pertenecientes a la organización activa con instancia reutilizada de `JSON::PP`.
- **`views/crud_paciente.pl` + `js/paciente_form.js` + `api/pacientes_api.pl` + `api/pacientes_crud_api.pl`**:
  - Cuando `PACIENTES_ESTADO = 1`, la sección *Información de Identidad* expone los campos condicionales `#num_empleado_estado`, `#relacion_municipio` (`Particular / N/A`, `Empleado (Titular)`, `Beneficiario`) y `#dependencia` como `<select>` alimentado desde `dependencia_<CLUES>.dat` con atributo `data-id-dep`. En organizaciones privadas (`PACIENTES_ESTADO = 0`) estos controles permanecen ocultos.
  - La validación de duplicados (`nombre`, `rfc`, `curp`) en `api/pacientes_crud_api.pl` está aislada estrictamente al tenant activo (ignorando expedientes `INACTIVO`).
  - Al actualizar un expediente (`accion=actualizar`), se preservan los metadatos internos previos (`id_titular_paciente`, `origen_importacion`, `fecha_alta_emp`, `estatus_expediente`, etc.) y se recalcula `emp_source_key` usando el separador seguro `::`.

### 9.2 Motor de Proyección al Vuelo (`utils/sync_empleadosmun_utils.pl`)
- Expone `utils::sync_empleadosmun_utils::sincronizar_empleadosmun_desde_pacientes(%args)`.
- Lee `dat/pacientes.dat` (activos e inactivos) + `dat/pacientes_antecedentes.dat` de la organización y regenera atómicamente (`flock` + `.tmp` → `rename`) el archivo `dat/catalogos_CLUE/<CLUES>/empleadosmun_<CLUES>.dat` en su esquema canónico de **15 columnas delimitadas por `!`**.
- **Mapeo de Estatus**: `ACTIVO` → `Activo`; `INACTIVO` (archivado NOM-004) → `Baja`. Columna 12 guarda trazabilidad `PAC-<ID_PACIENTE>`.
- **Protección Progresiva**: Si un padrón de otra organización aún no contiene el marcador SSOT (`PAC-*`) y no se pasa `force_full => 1`, la proyección se omite para no sobrescribir ramas pendientes de importación.
- **Salvaguarda Financiera Histórica**: Escanea `dat/folios_recibos_publicos.dat` y preserva en estatus `Baja` (`HIST_FIN`) cualquier `EMP-<num>` que tenga recibos históricos emitidos y ya no exista en `pacientes.dat`, garantizando 100% de resolución de nombres/dependencias en reportes y cortes de caja sin alterar los KPIs de avance.
- **Hooks Conectados**: Invocado automáticamente (protegido con `eval`) desde `api/pacientes_crud_api.pl` (`crear` / `actualizar`), `api/eliminar_paciente_api.pl` (`eliminar_fisico` / `archivar` / `reactivar`) y `api/importar_rama_familiar_api.pl` (al alcanzar 100% de importación).

### 9.3 Migración Masiva Idempotente (`utils/migrar_empleados_a_pacientes.pl`)
- Herramienta CLI (`--clue QTSMP000116 --org 723800 --dry-run | --apply`) que ejecuta:
  1. Respaldo con marca de tiempo en `dat/backups/migracion_<CLUE>_<YYYYMMDD_HHMMSS>/`.
  2. Depuración estricta de anomalías y `Baja`, removiéndolas de la tabla normalizada y generando:
     - Listado operativo limpio (número y nombre) para re-alta en el nuevo esquema: [empleados_inconsistentes_QTSMP000116.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/empleados_inconsistentes_QTSMP000116.md).
     - Auditoría técnica completa con respaldo raw: [inconsistencias.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/inconsistencias.md).
  3. Migración atómica de todas las ramas limpias (`ID_MEDICO = 0`, `ESTATUS = ACTIVO`, herencia de teléfono del titular, deduplicación por nombre en el tenant y sincronización de `dat/contador_pacientes.dat`).
  4. Generación inmediata de la proyección SSOT `empleadosmun_<CLUES>.dat` (`force_full => 1`), llevando ambos KPIs de avance a **100.00%**.
- **Despliegue de `.dat` a Producción (Hostgator)**: Por regla de seguridad Git/`hot_deploy.sh` los archivos `.dat` jamás se versionan; los 4 archivos resultantes (`dat/pacientes.dat`, `dat/pacientes_antecedentes.dat`, `dat/contador_pacientes.dat` y `dat/catalogos_CLUE/QTSMP000116/empleadosmun_QTSMP000116.dat`) se transfieren manualmente vía cPanel/FTP.

---

## 10. Arquitectura de Bóveda Multitenant de Pacientes (`utils/pacientes_repo.pm` — Horizonte 1 Completo: Oleadas 1–4 + Fase 3)

Para eliminar el cuello de botella "vecino ruidoso" (2.53 MB de `pacientes_antecedentes.dat` reescritos por clínicas pequeñas) y garantizar la purga limpia de organizaciones sin basura residual:

- **Bóveda Física por Organización Raíz (`dat/tenants/<ID_ORG>/`)**: Almacena de forma aislada `pacientes.dat`, `pacientes_antecedentes.dat` y `pacientes_domicilio.dat`. Las sucursales (`ID_MATRIZ > 0`) comparten la bóveda de su organización matriz.
- **Repositorio Único (`utils/pacientes_repo.pm`)**: Centraliza lecturas (`leer_pacientes_tenant`, `leer_todos_pacientes`, `leer_pacientes_para_sesion`, `buscar_paciente_por_id`), escrituras atómicas (`.tmp` → `rename` con `LOCK_EX`), secuencia global sin colisiones (`dat/contador_pacientes.dat`), mantenimiento del índice ligero `dat/indice_pacientes_portal.dat` (`ID_PACIENTE|ID_ORG|CORREO|ESTATUS`) y modo puro multitenant (`MIRROR_LEGACY_PACIENTES => 0`, conservando fallback de lectura solo si una bóveda aún no ha sido creada).
- **Migración Idempotente (`utils/migrar_pacientes_a_multitenant.pl`)**: Particiona el monolito hacia `dat/tenants/<ID_ORG>/`, omite antecedentes/domicilios huérfanos, valida la invariante exacta de registros y construye `dat/indice_pacientes_portal.dat`.
- **Cobertura Total de 4 Oleadas (57 scripts activos migrados, 0 lecturas directas legadas)**:
  - *Oleada 1*: Core Pacientes, CRUD, DataTables, Eliminación NOM-004, Autocomplete, Importación de Ramas y Proyección SSOT Municipal.
  - *Oleada 2*: Expediente Clínico, Consultas (Público/Privado), Impresiones, Agenda/Citas, Quirófano, Recetas, Consentimientos y Visores DICOM/Odontograma.
  - *Oleada 3 (Finanzas Blindado)*: `api/finanzas_api.pl`, `api/estado_cuenta_api.pl`, `api/generar_corte_caja.pl`, `api/get_recibos_caja_api.pl`, recibos imprimibles, `views/caja_consultorio.pl`, `views/estado_cuenta.pl` y Dashboards — verificados **100% idénticos al centavo** contra la línea base dorada de producción.
  - *Oleada 4*: Portal Paciente (`get_mi_expediente`, `get_mis_citas`, `get_mis_consultas`, `get_mi_estado_cuenta`, `perfil`, `update_perfil`, `agendar_cita_paciente`, `inbox_paciente`), Validador QR (`views/validar_documento.pl`), Comunicación Masiva, Reset de Organización y Purga Forense.
- **Fase 3 — Offboarding Integral Cero Basura (`utils/org_offboarding_utils.pl` + `api/crud_organizaciones_api.pl`)**:
  - Al ejecutar `action=delete_permanent`, genera respaldo de custodia NOM-004 (`dat/backups/offboarding_<ID_ORG>_<timestamp>/` + `manifest.json`), elimina `dat/tenants/<ID_ORG>/` en O(1), purga `indice_pacientes_portal.dat`, catálogos per-org (`productos_*`, `servicios_*`, `catalogo_odontograma_*`, `contadores_recibos_*`, `agenda_config_*`), catálogo CLUE exclusivo (solo si ninguna otra organización lo comparte), filas en tablas clínicas/financieras compartidas y archivos físicos (`estudiosRX/`, `odontogramas/`, `archivos_pacientes/`), dejando **0 registros residuales** e intactos a los demás tenants.
- **Punto de Restauración Estable**: Tag Git `v3.5.0-estable-20261222-pre-oleadas2a4` sincronizado en `origin`.







