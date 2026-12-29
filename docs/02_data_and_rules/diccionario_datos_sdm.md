# Diccionario de Datos Completo del Sistema OSPulso / SDM 2.0

## 1. Archivos de Identidad, Perfiles y Negocios (`dat/`)

### 1.1 `usuarios.dat`
Almacena las cuentas de usuario, credenciales y vinculación organizacional. Delimitador: `!`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `id` | Int (PK) | Identificador único del usuario (Auto-incremental) |
| 2 | `nombre` | String | Nombre completo del usuario |
| 3 | `correo` | String | Email de acceso (Llave primaria lógica, sanitizado con `lc()` y sin espacios) |
| 4 | `clave` | String | Hash SHA-256 de la contraseña |
| 5 | `activo` | Char(1) | `1` (Activo), `0` (Inactivo/Bloqueado) |
| 6 | `rol` | String | Rol de acceso: `Administrador`, `Medico`, `Recepcionista`, `Paciente`, `Asistente` |
| 7 | `id_negocio` | String | ID de vinculación con `negocios.dat` |
| 8 | `id_espe` | Int | ID de especialidad médica (ej. `100` = Odontología, `5` = Medicina Familiar) |
| 9 | `id_subespe` | String | ID de sub-especialidad |
| 10 | `cedula` | String | Cédula profesional oficial |
| 11 | `domicilio` | String | Dirección del consultorio o establecimiento |
| 12 | `firma_url` | String | Nombre o ruta del archivo de firma digitalizada |
| 13 | `rol_quirurgico` | String | Participación quirúrgica del médico (`No aplica`, `Realiza Cirugías`, `Ayudante de Cirugía`, `Cirujano y Ayudante`) |

### 1.2 `perfiles.dat`
Almacena información complementaria y extendida del perfil de usuario. Delimitador: `!`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `id` | Int (PK) | Identificador secuencial |
| 2 | `id_usuario` | Int (FK) | ID del usuario relacionado en `usuarios.dat` |
| 3 | `clave_formacion` | String | Clave de formación académica |
| 4 | `clave_nacionalidad` | String | Clave ISO del país de origen (ej. `MEX`) |
| 5 | `clave_religion` | String | Clave de credo o religión |
| 6 | `cedula_especialidad` | String | Número de cédula de especialidad médica |
| 7 | `avatar_url` | String | Nombre de archivo avatar en `uploads/avatars/` |
| 8 | `firma_url` | String | Nombre de archivo firma transparente en `uploads/firmas/` |
| 9 | `fecha_actualizacion` | Timestamp | Fecha y hora de última modificación (`YYYY-MM-DD HH:MM:SS`) |

### 1.3 `negocios.dat`
Catálogo de organizaciones matrices, clínicas y sucursales del tenant SaaS. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `ID` | String (PK) | Identificador único de la organización o sucursal |
| 2 | `NOMBRE_NEGOCIO` | String | Nombre comercial o razón comercial oficial |
| 3 | `ID_MATRIZ` | String (FK) | `0` o vacío si es la Organización Matriz; ID numérico de la matriz si es una Sucursal |
| 4 | `Activo` | Char(2) | Estado del registro: `1` (Activo), `0` (Suspendido), `-1` (En Papelera / Soft-Delete) |
| 5 | `inicio_suscripcion` | Date | Fecha inicio de suscripción (`YYYY-MM-DD`) |
| 6 | `fin_suscripcion` | Date | Fecha vencimiento de suscripción (`YYYY-MM-DD`) |
| 7 | `domicilio` | String | Dirección del establecimiento |
| 8 | `telefono` | String | Teléfono principal o de contacto |
| 9 | `contacto_email` | String | Correo electrónico oficial del negocio |
| 10 | `logo_url` | String | Ruta del logotipo institucional |
| 11 | `rfc` | String | Registro Federal de Contribuyentes (RFC) |
| 12 | `razon_social` | String | Razón social fiscal |
| 13 | `id_tienda` | String | Identificador opcional de comercio electrónico |
| 14 | `id_vendedor` | String | ID del ejecutivo de ventas asignado |
| 15 | `codigo_postal` | String | Código postal a 5 dígitos |
| 16 | `entidad` | String | Estado o Entidad federativa |
| 17 | `municipio` | String | Municipio o Alcaldía |
| 18 | `colonia` | String | Colonia o Asentamiento |
| 19 | `clues` | String | Clave Única de Establecimientos de Salud |
| 20 | `extension` | String | Extensión telefónica de la clínica |
| 21 | `latitud` | Decimal | Coordenada geográfica (Latitud) |
| 22 | `longitud` | Decimal | Coordenada geográfica (Longitud) |

### 1.4 `audit_logs.dat`
Bitácora inmutable de auditoría forense y operativa para acciones de alto impacto (Soft-Delete, Restauraciones, Hard-Delete de organizaciones y purga de pacientes). Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `timestamp` | Datetime | Fecha y hora exacta (`YYYY-MM-DD HH:MM:SS`) |
| 2 | `operador` | String | Usuario o correo que ejecutó la operación |
| 3 | `modulo` | String | Módulo de origen (ej. `GestionRegistros`, `Pacientes`) |
| 4 | `accion` | String | Tipo de acción (`SOFT_DELETE`, `RESTAURAR_ORG`, `HARD_DELETE_ORGANIZACION`, `Eliminar`) |
| 5 | `id_ref` | String | Identificador del registro u organización afectada |
| 6 | `detalle` | String | Resumen exhaustivo del evento y métricas de registros/archivos purgados |

---

## 2. Archivos de Pacientes y Domicilios — Bóveda Multitenant (`dat/tenants/<ID_ORG>/`)

A partir del Horizonte 1 completo de migración multitenant (Oleadas 1–4 + Fase 3 de Offboarding Integral, gestionada mediante `utils/pacientes_repo.pm` y `utils/org_offboarding_utils.pl`), todos los módulos activos operan contra archivos de pacientes aislados por organización raíz (`ID_MATRIZ` resuelto vía `resolver_id_raiz_tenant`) dentro de `dat/tenants/<ID_ORG>/` (con *fallback* automático de lectura si una bóveda aún no ha sido particionada):

* `dat/tenants/<ID_ORG>/pacientes.dat`
* `dat/tenants/<ID_ORG>/pacientes_antecedentes.dat`
* `dat/tenants/<ID_ORG>/pacientes_domicilio.dat`
* `dat/contador_pacientes.dat` (secuencia monotónica numérica global de 6 bytes para evitar colisiones de `ID_PACIENTE` en tablas clínicas/financieras compartidas)
* `dat/indice_pacientes_portal.dat` (índice global ligero `ID_PACIENTE|ID_ORG|CORREO|ESTATUS` para resolución O(1) en Portal Paciente y validación QR pública)

### 2.1 `pacientes.dat` (15 columnas, delimitador `|`)
Ficha de identificación y expediente general de pacientes. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `ID_PACIENTE` | Entero (PK) | Identificador único monotónico e irreversible (`contador_pacientes.dat`) |
| 2 | `ID_MEDICO` | String | ID(s) del médico tratante (`0` = Abierto) |
| 3 | `NOMBRE` | String | Nombre completo del paciente |
| 6 | `CORREO` | String | Email (llave de vinculación con `usuarios.dat` e `indice_pacientes_portal.dat`) |
| 7 | `FECHA_NAC` | Date | Fecha de nacimiento (`YYYY-MM-DD`) para cálculo de Edad al vuelo |
| 14 | `TENANT` | String | Identificador compuesto `ID_ORG:ID_SUCURSAL` |
| 15 | `ESTATUS` | Enum | `ACTIVO` o `INACTIVO` (Archivado NOM-004) |

### 2.2 `pacientes_domicilio.dat`
Catálogo de domicilio estructurado de pacientes. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `ID_PACIENTE` | String (FK) | ID del paciente en `pacientes.dat` |
| 2 | `CP` | String | Código postal |
| 3 | `ENTIDAD` | String | Entidad federativa |
| 4 | `MUNICIPIO` | String | Municipio o Alcaldía |
| 5 | `COLONIA` | String | Colonia o localidad |
| 6 | `CALLE` | String | Nombre de la calle |
| 7 | `NUM_EXT` | String | Número exterior |
| 8 | `NUM_INT` | String | Número interior |
| 9 | `FECHA_ACTUALIZACION` | Timestamp | Timestamp de última edición |

---

## 3. Archivos de Agenda y Citas (`dat/`)

### 3.1 `citas.dat`
Registro principal de la agenda médica y estados de citas. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción |
| :--- | :--- | :--- | :--- |
| 1 | `id_cita` | String (PK) | Timestamp único de la cita |
| 2 | `id_medico` | String (FK) | ID del médico asignado en `usuarios.dat` |
| 3 | `id_paciente` | String (FK) | ID del paciente en `pacientes.dat` |
| 4 | `fecha` | Date | Fecha programada (`YYYY-MM-DD`) |
| 5 | `hora_ini` | String | Hora inicio (`HH:MM`) |
| 6 | `hora_fin` | String | Hora fin (`HH:MM`) |
| 7 | `motivo` | String | Motivo de consulta (Campo estrictamente obligatorio) |
| 8 | `notas` | String | Comentarios internos |
| 9 | `estado` | String | `Programada`, `Confirmada`, `En consulta`, `Atendida`, `Cancelada` |
| 10 | `event_id` | String | ID del evento sincronizado en Google Calendar |

### 3.2 `agenda_config.dat`, `agenda_config_sucursal_<ID>.dat` y `agenda_config_medico_<ID>.dat`
Configuración de jornadas, intervalos y descansos de la agenda desacoplados por ámbito:
- **`agenda_config_sucursal_<id_sucursal>.dat`**: Define el marco macro de apertura física de la sede (07:00 - 21:00 por defecto). Gobierna la rejilla horaria de consultorios y quirófanos.
- **`agenda_config_medico_<id_medico>.dat`**: Define la disponibilidad de consulta privada del profesional (08:00 - 18:00 por defecto), días laborales específicos, límites de cancelación del paciente y vacaciones/festivos individuales.
- **`agenda_config.dat`**: Fallback global para compatibilidad histórica.

Formato flat-file: `llave=valor`.

| Llave | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `horario_inicio` | String | Hora inicio jornada (`HH:MM`) | `07:00` |
| `horario_fin` | String | Hora fin jornada (`HH:MM`) | `21:00` |
| `horario_comida_inicio` | String | Inicio receso comida | `14:00` |
| `horario_comida_fin` | String | Fin receso comida | `15:00` |
| `intervalo_minutos` | Int | Duración del slot de atención (min) | `30` |
| `dias_habiles` | String | Días laborables ISO (1=Lunes, 7=Dom) | `1,2,3,4,5,6,7` |
| `cancel_hours` | Int | Horas previas mínimas para cancelación de paciente (sólo médico) | `24` |
| `festivos` | String | Lista de fechas asueto (`YYYY-MM-DD`) | `2026-11-16,2026-12-25` |

---

## 4. Archivos de Catálogo Universal 3NF (`dat/catalogos_CLUE/<CLUES>/`)

### 4.1 `departamentos_<CLUES>.dat`
| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `ID_DEP` | Int (PK) | Identificador de departamento | `4` |
| `NOMBRE_DEPARTAMENTO` | String | Nombre del departamento | `IMAGENOLOGIA` |

### 4.2 `categorias_<CLUES>.dat`
| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `ID_CAT` | Int (PK) | Identificador de categoría | `16` |
| `ID_DEP` | Int (FK) | ID del departamento padre | `4` |
| `NOMBRE_CATEGORIA` | String | Nombre de la categoría | `RAYOS X` |

### 4.3 `catalogo_items_<CLUES>.dat`
| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `ID_ITEM` | Int (PK) | Identificador del servicio | `815` |
| `CODIGO_SKU` | String | SKU canónico estandarizado | `RX-0815` |
| `ID_CAT` | Int (FK) | ID de categoría asignada | `16` |
| `CONCEPTO` | String | Descripción del servicio/estudio | `RAYOS X TORAX PA` |
| `APLICA_IVA` | Char(1) | Flag retención de IVA (1/0) | `0` |
| `INDICACIONES` | String | Indicaciones previas al paciente | `Ayuno de 8 hrs` |
| `TIEMPO_ENTREGA` | String | Tiempo de entrega de resultados | `24 HORAS` |

### 4.4 `catalogo_precios_<CLUES>.dat`
| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `ID_PRECIO` | Int (PK) | ID del registro de precio | `3420` |
| `ID_ITEM` | Int (FK) | ID del servicio relacionado | `815` |
| `TIPO_TARIFA` | String | Clave de tarifa (`ESTANDAR`, `URGENCIAS`...) | `ESTANDAR` |
| `PRECIO_PUBLICO` | Decimal | Precio unitario al público | `450.00` |
| `COSTO_PROVEEDOR` | Decimal | Costo interno o proveedor | `150.00` |
| `ID_PROV` | String | Identificador de proveedor | `PROV-01` |

### 4.5 `tipos_tarifas_<CLUES>.dat`
| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `ID_TARIFA` | Int (PK) | ID del esquema de tarifa | `3` |
| `CLAVE` | String | Clave única en mayúsculas (`[A-Z0-9_]`) | `URGENCIAS` |
| `NOMBRE_TARIFA` | String | Nombre visible en selectores | `URGENCIAS` |
| `DESCRIPCION` | String | Descripción operativa | `Atención de Urgencias` |
| `ACTIVO` | Char(1) | Estado operativo (`1`/`0`) | `1` |

### 4.6 `productos.dat`, `productos_<ID_NEGOCIO>.dat` y `productos_<CLUES>.dat`
Catálogo e inventario físico de medicamentos, materiales e insumos (tanto para organizaciones 3NF con CLUES como para consultorios 2D). Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `id` | Int (PK) | Identificador único del producto | `1` |
| 2 | `nombre` | String | Nombre comercial o sustancia activa | `Paracetamol 500mg` |
| 3 | `precio` | Decimal | Precio unitario de venta al público | `50.00` |
| 4 | `cantidad` | Int | Existencias actuales en inventario (Stock disponible) | `200` |
| 5 | `presentacion` | String | Presentación física o empaque | `Caja con 20 tabletas de 500mg` |
| 6 | `descripcion` | String | Descripción o indicación general | `Eficaz para dolor y fiebre.` |
| 7 | `stock_minimo` | Int | Umbral mínimo de existencias para alerta de reabastecimiento | `5` |

---

## 5. Archivos de Control Financiero y Recibos (`dat/`)

### 5.1 `folios_recibos_privados.dat`
Fuente canónica e inviolable de ingresos cobrados en efectivo / ventanilla. Delimitador: `|`.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `FOLIO` | String (PK) | Folio privado único | `REC-001245` |
| `FECHA_HORA` | Timestamp | Timestamp exacto de emisión | `2026-09-10 13:30:00` |
| `ID_PACIENTE` | String | ID del paciente cobrado | `PAC-0941` |
| `PACIENTE_NOMBRE`| String | Nombre del paciente | `JUAN PEREZ SANCHEZ` |
| `ID_MEDICO` | String | ID del médico tratante | `MED-004` |
| `TOTAL_COBRADO` | Decimal | Monto neto cobrado en caja | `850.00` |
| `FORMA_PAGO` | String | `EFECTIVO`, `TARJETA`, `TRANSFERENCIA` | `EFECTIVO` |
| `DESGLOSE_JSON` | JSON | Estructura JSON de conceptos y tarifas | `[{...}]` |
| `USUARIO_CAJA` | String | Usuario de sesión que cobró | `recepcion1` |

### 5.2 `folios_recibos_publicos.dat`
Registro de órdenes subsidiadas bajo convenio gubernamental (CXC Estado). Delimitador: `|`.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| `FOLIO` | String (PK) | Folio público consecutivo | `REC-PUB-000412` |
| `FECHA_HORA` | Timestamp | Timestamp de emisión | `2026-09-10 13:35:00` |
| `NUM_EMPLEADO` | String | Número de empleado municipal | `EMP-4481` |
| `PACIENTE_NOMBRE`| String | Nombre del beneficiario | `MARIA LOPEZ` |
| `TOTAL_SUBSIDIO`| Decimal | Valor abonado a CXC Estado | `1760.00` |
| `DESGLOSE_JSON` | JSON | Lista de conceptos autorizados | `[{...}]` |

---

## 6. Archivos de Control RBAC y Excepciones por Usuario (`dat/`)

### 6.1 `roles.dat`
Catálogo maestro de roles base del sistema y asignación predeterminada de módulos (Fallback). Delimitador: `|`.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| 1 | `ROL` | String (PK) | Nombre canónico del rol | `Recepcionista` |
| 2 | `DESCRIPCION` | String | Descripción u opciones de búsqueda | `Agenda, Registro y Pagos` |
| 3..N | `MODULOS` | List(String) | Módulos predeterminados asignados al rol | `agenda`, `pacientes`, `finanzas` |

### 6.2 `permisos_roles_[ID_EMPRESA].dat`
Matriz de permisos por rol personalizada por organización (CLUE o Privada). Delimitador: `|`.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| 1 | `ROL` | String | Nombre del rol evaluado | `Medico` |
| 2 | `MODULO` | String | Clave del módulo del sistema | `servicios` |
| 3 | `CAN_CREATE` | Char(1) | Facultad de creación `C` (`1`/`0`) | `1` |
| 4 | `CAN_READ` | Char(1) | Facultad de lectura `R` (`1`/`0`) | `1` |
| 5 | `CAN_UPDATE` | Char(1) | Facultad de modificación `U` (`1`/`0`) | `0` |
| 6 | `CAN_DELETE` | Char(1) | Facultad de eliminación `D` (`1`/`0`) | `0` |

### 6.3 `permisos_usuarios_[ID_EMPRESA].dat`
Matriz de excepciones individuales y facultades sobreescritas por colaborador (User Overrides). Delimitador: `|`.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| 1 | `ID_USUARIO` | String (FK) | ID del colaborador en `usuarios.dat` | `190726041` |
| 2 | `MODULO` | String | Clave del módulo con excepción | `servicios` |
| 3 | `CAN_CREATE` | Char(1) | Excepción de creación `C` (`1`/`0`) | `1` |
| 4 | `CAN_READ` | Char(1) | Excepción de lectura `R` (`1`/`0`) | `1` |
| 5 | `CAN_UPDATE` | Char(1) | Excepción de modificación `U` (`1`/`0`) | `1` |
| 6 | `CAN_DELETE` | Char(1) | Excepción de eliminación `D` (`1`/`0`) | `0` |

---

## 7. Archivos de Agenda y Estados de Citas (`dat/`)

### 7.1 `catalogo_estados_citas.dat`
Catálogo maestro canónico de estados de citas médicas. Delimitador: `|`. Fuente de verdad única para colores, badges, vencibilidad y comportamiento en backend y frontend.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| 1 | `ID_ESTADO` | Int (PK) | Identificador entero único | `1` |
| 2 | `CLAVE` | String | Clave interna en minúsculas | `programada` |
| 3 | `NOMBRE` | String | Etiqueta canónica desplegada | `Programada` |
| 4 | `COLOR_HEX` | String | Color principal de acento | `#0A2A66` |
| 5 | `BG_LIGHT` | String | Fondo pastel para tarjetas | `#eff6ff` |
| 6 | `COLOR_TEXTO` | String | Color de texto para contraste | `#0A2A66` |
| 7 | `BADGE_CLASS` | String | Clase CSS representativa | `badge-programada` |
| 8 | `ES_FINAL` | Char(1) | Estado de cierre (`1`/`0`) | `0` |
| 9 | `ES_VENCIBLE` | Char(1) | Candidato a auto-expiración (`1`/`0`) | `1` |
| 10 | `ORDEN` | Int | Orden de visualización en formularios | `1` |

### 7.2 `citas.dat`
Registro transaccional de citas médicas agendadas. Delimitador: `|`.

| Campo | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- |
| 1 | `ID_CITA` | String (PK) | Identificador único de la cita | `CITA_1711234567` |
| 2 | `ID_PACIENTE` | String (FK) | Folio del paciente | `PAC-00123` |
| 3 | `ID_MEDICO` | String (FK) | ID del médico asignado | `190726041` |
| 4 | `FECHA` | Date (YYYY-MM-DD) | Fecha programada | `2026-09-26` |
| 5 | `HORA_INICIO` | Time (HH:MM) | Hora de inicio | `09:00` |
| 6 | `HORA_FIN` | Time (HH:MM) | Hora de finalización | `09:30` |
| 7 | `ESTADO` | String | Estado canónico de la cita | `Programada` |
| 8 | `MOTIVO` | String | Motivo o servicio | `Consulta General` |
| 9 | `SUCURSAL` | String | ID o nombre de sede | `1` |
| 10 | `CONSULTORIO` | String | Consultorio o recurso | `Consultorio 1` |
| 11 | `ID_NEGOCIO` | String (FK) | Tenant / Organización | `1` |
| 12 | `ELABORADO_POR` | String (FK) | Usuario creador | `recepcionista1` |

### 7.3 `rentas_espacios.dat`
Registro transaccional de reservas y arrendamiento de espacios físicos (consultorios y quirófanos) por hora, turno o jornada completa. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `id_renta` | String (PK) | Identificador único de la reserva (`REN-<timestamp>`) | `REN-1791200450` |
| 2 | `id_arrendatario` | String (FK) | ID de usuario/médico interno o clave de arrendatario externo | `190726041` |
| 3 | `nombre_arrendatario` | String | Nombre completo del médico o profesional que renta el espacio | `Dr. Carlos Méndez` |
| 4 | `telefono_arrendatario` | String | Teléfono de contacto directo del arrendatario | `5512345678` |
| 5 | `correo_arrendatario` | String | Correo electrónico para notificaciones de reserva | `cmendez@correo.com` |
| 6 | `fecha` | Date | Fecha reservada (`YYYY-MM-DD`) | `2026-11-20` |
| 7 | `hora_ini` | Time | Hora de inicio de la renta (`HH:MM`) | `09:00` |
| 8 | `hora_fin` | Time | Hora de fin de la renta (`HH:MM`) | `13:00` |
| 9 | `sucursal` | String (FK) | ID de la sucursal física en `negocios.dat` | `965257` |
| 10 | `espacio` | String | Nombre canónico del espacio (`Consultorio 1..N`, `Quirófano 1..M`) | `Quirófano 1` |
| 11 | `tipo_espacio` | String | Categoría del recurso (`Consultorio` o `Quirofano`) | `Quirofano` |
| 12 | `motivo` | String | Uso previsto, procedimiento o especialidad (Obligatorio) | `Cirugía Ambulatoria Oftalmología` |
| 13 | `notas` | String | Requerimientos de equipamiento o notas administrativas | `Requiere microscopio quirúrgico` |
| 14 | `estado` | String | `Reservada`, `Confirmada`, `En Uso`, `Finalizada`, `No realizada`, `Cancelada` | `Confirmada` |
| 15 | `monto_renta` | Decimal | Importe pactado por el bloque de arrendamiento | `3500.00` |
| 16 | `pagado` | Char(1) | Indicador de liquidación en caja (`1` = Pagado, `0` = Pendiente) | `1` |
| 17 | `folio_recibo` | String (FK) | Folio del recibo en `folios_recibos_privados.dat` si fue cobrado | `REC-001290` |
| 18 | `id_negocio` | String (FK) | ID de la organización matriz (Tenant) | `104520` |
| 19 | `elaborado_por` | String (FK) | Usuario que registró la reserva | `recepcion1` |

---

## 8. Archivos Financieros de Consultorio y Tratamientos (`dat/`)

### 8.1 `folios_recibos_privados.dat`
Registro transaccional canónico de recibos emitidos en consultorio privado. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `ID_RECIBO` | String (PK) | Identificador único del recibo | `RC-1791083469-421` |
| 2 | `FOLIO` | String | Folio consecutivo por sucursal | `1` |
| 3 | `ID_NEGOCIO` | String (FK) | Identificador de organización/tenant | `0` |
| 4 | `ID_SUCURSAL` | String (FK) | Identificador de sucursal | `0` |
| 5 | `ID_CONSULTA` | String (FK) | ID de consulta médica asociada | `CONS-1791083469-12` |
| 6 | `ID_PACIENTE` | String (FK) | ID del paciente atendido | `PAC-99988` |
| 7 | `FECHA` | Date (YYYY-MM-DD) | Fecha de emisión en caja | `2026-10-03` |
| 8 | `HORA` | Time (HH:MM) | Hora de emisión en caja | `21:09` |
| 9 | `TOTAL_CARGOS` | Decimal | Monto total exigible del tratamiento/servicio | `1800.00` |
| 10 | `TOTAL_ABONOS` | Decimal | Monto efectivamente pagado en la sesión | `1800.00` |
| 11 | `METODO_PAGO` | String | Efectivo, Tarjeta, Transferencia | `Efectivo` |
| 12 | `ELABORADO_POR` | String (FK) | Usuario o médico que cobró | `DOC-001` |
| 13 | `CONCEPTO` | String | Concepto según las 4 procedencias canónicas | `Odontograma Inicial` |
| 14 | `ITEMS_JSON` | JSON String | Desglose de ítems estructurados de la tabla | `[{"concepto":"...","precio":950,...}]` |
| 15 | `ESTATUS` | String | `Liquidado` (saldo $\le \$0.005$) o `Cobrado` (saldo pendiente) | `Liquidado` |
| 16 | `ID_MEDICO` | String (FK) | ID del médico tratante en `usuarios.dat` | `DOC-001` |
| 17 | `MOTIVO` | String | Observaciones adicionales o motivo clínico | `Tratamiento Odontológico` |

### 8.2 `tratamientos.dat`
Control de tratamientos abiertos, planes presupuestados y seguimiento de saldos. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `ID_TRATAMIENTO` | String (PK) | Identificador del tratamiento | `TX-1791083469-87` |
| 2 | `ID_PACIENTE` | String (FK) | ID del paciente en `pacientes.dat` | `PAC-99988` |
| 3 | `ID_COT` | String (FK) | ID de cotización convertida (si aplica) | `COT-101` |
| 4 | `ESTADO` | String | `Abierto` (en curso/con saldo) o `Cerrado` (liquidado/alta) | `Abierto` |
| 5 | `FECHA_INICIO` | Date (YYYY-MM-DD) | Fecha de inicio del tratamiento | `2026-10-03` |
| 6 | `FECHA_FIN` | Date (YYYY-MM-DD) | Fecha de cierre/liquidación total | `2026-10-25` |
| 7 | `ID_MEDICO` | String (FK) | ID del médico tratante | `DOC-001` |
| 8 | `TOTAL` | Decimal | Presupuesto total del tratamiento | `3400.00` |
| 9 | `ID_CITA` | String (FK) | Próxima cita de seguimiento programada | `CITA_17911000` |

---

## 9. Archivos de Prescripciones y Documentos Legales Clínicos (`dat/`)

### 9.1 `recetas.dat`
Registro canónico de recetas médicas emitidas de forma efectiva. Solo persiste registros cuando la consulta médica requirió receta y prescribió fármacos. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `ID_RECETA` | String (PK) | Identificador único de receta | `REC-1791083469-55` |
| 2 | `ID_CONSULTA` | String (FK) | Identificador de consulta clínica vinculada | `CONS-1791083469-12` |
| 3 | `ID_PACIENTE` | String (FK) | ID del paciente en `pacientes.dat` | `PAC-0941` |
| 4 | `ID_MEDICO` | String (FK) | ID del médico prescriptor en `usuarios.dat` | `DOC-001` |
| 5 | `FECHA` | Date (YYYY-MM-DD) | Fecha de prescripción y emisión | `2026-10-04` |
| 6 | `FOLIO` | String | Folio consecutivo impreso de receta | `REC-0042` |
| 7 | `DIAGNOSTICO` | String | Diagnóstico CIE-10 o motivo clínico | `Faringitis aguda` |
| 8 | `PAYLOAD_JSON` | JSON String | Array de medicamentos prescritos (nombre, dosis, vía, frecuencia, duración) | `[{"medicamento":"Amoxicilina 500mg",...}]` |

### 9.2 `consentimientos.dat`
Control médico-legal de consentimientos informados emitidos y firmados digitalmente. Solo persiste cuando el médico solicitó consentimiento y se capturaron las firmas. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `ID_CONSENTIMIENTO` | String (PK) | Identificador único del consentimiento | `CONS-INF-1791083469-89` |
| 2 | `ID_CONSULTA` | String (FK) | Identificador de consulta clínica vinculada | `CONS-1791083469-12` |
| 3 | `ID_PACIENTE` | String (FK) | ID del paciente otorgante en `pacientes.dat` | `PAC-0941` |
| 4 | `ID_MEDICO` | String (FK) | ID del médico responsable en `usuarios.dat` | `DOC-001` |
| 5 | `FECHA` | Date (YYYY-MM-DD) | Fecha de formalización y firma | `2026-10-04` |
| 6 | `PROCEDIMIENTO` | String | Nombre del procedimiento médico/quirúrgico | `Extracción de tercer molar retenido` |
| 7 | `PAYLOAD_JSON` | JSON String | Detalle normativo: objetivo, beneficios, riesgos, alternativas, firmas base64 y rutas `.png` | `{"procedimiento":"...","firma_paciente":"...","firma_medico":"..."}` |
---

## 10. Partición Multi-Tenant de Catálogos e Integridad Referencial

### 10.1 Nomenclatura de Catálogos Particionados por Negocio
Para clínicas y consultorios independientes, ciertos catálogos se particionan a nivel físico mediante el identificador de la organización (`ID_NEGOCIO` de `negocios.dat`):
- `productos_{ID_NEGOCIO}.dat`: Inventario y medicamentos específicos del tenant.
- `servicios_{ID_NEGOCIO}.dat`: Catálogo de servicios y procedimientos tarifados por tenant.
- `catalogo_odontograma_{ID_NEGOCIO}.dat`: Catálogo personalizado de afecciones y procedimientos dentales.
- `contadores_recibos_privados_{ID_NEGOCIO}.dat`: Secuencia de folios fiscales/recibos privados de la clínica.

### 10.2 Reglas de Integridad Referencial y Sanitización Forense
1. **Existencia en `negocios.dat`**: Todo archivo particionado `{catalogo}_{ID_NEGOCIO}.dat` debe corresponder de manera estricta a un registro activo y vigente en `negocios.dat`. Cualquier archivo particionado con un ID inexistente es clasificado como **huérfano** y es depurado.
2. **Configuraciones en `negocios_config.dat`**: Las claves y banderas de configuración (`CAPACIDAD`, `TIPO_ORGANIZACION`, etc.) deben apuntar a un negocio registrado.
3. **Pureza en `estado_cuenta.dat`**: El archivo de movimientos clínicos y abonos debe contener exclusivamente transacciones serializadas con formato pipe (`id_tx|id_mov|...`). Las referencias de memoria u outputs residuales de depuración son estrictamente purgados.
4. **Gobernanza de Documentación**: La carpeta `dat/` almacena exclusivamente archivos de datos (`.dat`, `.counter`). No se permite la persistencia de archivos Markdown (`.md`) dentro de `dat/`; toda especificación técnica reside en las 4 capas de `docs/`.

### 10.3 Catálogos Particionados por CLUE (`dat/catalogos_CLUE/{CLUE}/`)
Para organizaciones institucionales o gubernamentales registradas con clave CLUE (ej. `QTSMP000116`):
- `medicos_{CLUE}.dat`: Catálogo de médicos institucionales con su identificador, especialidad y nombre completo.
- `especialidades_{CLUE}.dat`: Especialidades médicas habilitadas para la unidad de salud.
- `subespecialidades_{CLUE}.dat`: Relación canónica de subespecialidades vinculadas a las especialidades del CLUE. Delimitador: `|`.

| Campo | Nombre | Tipo | Descripción | Ejemplo |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `ID_ESPE` | String (FK) | ID de la especialidad padre en `especialidades_{CLUE}.dat` | `12` |
| 2 | `ID_SUBESPECIALIDAD` | String (PK) | Identificador único de la subespecialidad | `12.1` |
| 3 | `ESP_NOMBRE_SUBESPECIALIDAD` | String | Nombre oficial descriptivo de la subespecialidad | `Medicina Materno-Fetal` |




---

## Repositorio de Archivos Adjuntos del Paciente (`dat/archivos_pacientes.dat` · NOM-004 Zero-Trust)

* **Metadatos:** `dat/archivos_pacientes.dat` (delimitador `|`, 13 columnas):
  `id_archivo|id_paciente|id_empresa|categoria|nombre_original|nombre_fisico|mime_type|tamano_bytes|descripcion|subido_por|id_medico|fecha_subida|activo`
* **Almacenamiento físico protegido:** `dat/archivos_pacientes/<id_paciente>/<ARC-...>.<ext>` blindado con `dat/archivos_pacientes/.htaccess` (`Require all denied`, `Options -Indexes`).
* **Proxy autenticado y gobernanza RBAC (`api/archivos_paciente_api.pl`):**
  * Formatos permitidos: `pdf`, `jpg`, `jpeg`, `png`, `webp`, `doc`, `docx` (máximo **10 MB por archivo**, soporte de **carga múltiple**).
  * **Subir (`upload`) y Eliminar (`delete`):** exclusivos para el rol **`Medico`** con permisos `C`/`D` en módulo `pacientes`.
  * **Indexación cero duplicidad:** `api/boveda_paciente_api.pl` indexa los registros activos bajo `OTROS`/`LAB`/`PACS`/`LEGAL`, visibles tanto en `#tab13` (*Archivos*) del Expediente como en el Drawer de Bóveda del Wizard SOAP.

---

## 11. Horizonte 2 — Fase 2A: Bóvedas Clínicas y de Agenda Multitenant (`dat/tenants/<ID_ORG>/`)

A partir de **Horizonte 2 — Fase 2A** (tag previo de restauración: `v3.6.0-estable-20261223-horizonte1-validado`), las **12 tablas transaccionales clínicas y de agenda** se aíslan físicamente por organización raíz (`ID_MATRIZ` resuelto vía `resolver_id_raiz_tenant`) dentro de `dat/tenants/<ID_ORG>/`, centralizadas por el módulo **`utils/tenant_vault.pm`** y particionadas de forma idempotente mediante **`utils/migrar_clinico_a_multitenant.pl`**:

| # | Tabla aislada en `dat/tenants/<ID_ORG>/` | Propósito operativo |
| :--- | :--- | :--- |
| 1 | `citas.dat` | Agenda médica, estados de consulta y anticolisión |
| 2 | `rentas_espacios.dat` | Reservas y renta de consultorios / quirófanos |
| 3 | `consultas_clinicas.dat` | Notas clínicas SOAP cerradas (`payload_json`) |
| 4 | `consulta_draft.dat` | Borradores de autoguardado por paciente/cita |
| 5 | `recetas.dat` | Recetas COFEPRIS emitidas |
| 6 | `consentimientos.dat` | Cartas de consentimiento informado NOM-004 |
| 7 | `tratamientos.dat` | Tratamientos activos / cerrados |
| 8 | `odontogramas.dat` | Registro histórico tabular de odontogramas |
| 9 | `estudios.dat` | Metadatos PACS / DICOM e imagenología |
| 10 | `archivos_pacientes.dat` | Índice de archivos adjuntos del expediente |
| 11 | `quirofano.dat` | Cirugías programadas / urgencias y vínculo de sala |
| 12 | `historial_correos.dat` | Bitácora de envíos clínicos y recibos por correo |

### 11.1 Reglas de Operación y Frontera Financiera (Fase 2A vs. Fase 2B)
- **Fallback Transparente (Zero-Downtime):** `resolver_tabla_tenant` y `resolver_tabla_por_paciente` operan contra `dat/tenants/<ID_RAIZ>/<table>`, con fallback automático de lectura hacia `dat/<table>` si una bóveda aún no existe en disco.
- **Normalización y Enrutamiento de Campañas en Migración (`utils/migrar_clinico_a_multitenant.pl`):** Cruza los envíos masivos `CMP_*` de `historial_correos.dat` contra `dat/campanas_comunicacion.dat` (`ID_NEGOCIO`), preserva cabeceras canónicas (ej. 14 columnas en `quirofano.dat`) y normaliza filas con estado duplicado en `citas.dat`.
- **Aprovisionamiento Automático:** `api/crud_organizaciones_api.pl` y `api/alta_organizacion_api.pl` invocan `asegurar_tablas_clinicas_tenant($id_org)` al dar de alta una organización, dejando listas las 15 tablas (3 de pacientes + 12 clínicas/agenda).
- **Portal Paciente y Validador QR Público:** Los endpoints del paciente (`get_mis_citas.pl`, `get_mis_consultas.pl`, `get_mi_expediente.pl`, `inbox_paciente.pl`) utilizan `leer_tabla_para_sesion`, mientras que el validador QR sin sesión (`views/validar_documento.pl`) consulta `listar_rutas_tabla_todas_bovedas` para mantener 100% compatibilidad retroactiva con todos los QR emitidos.
- **Offboarding O(1):** `utils/org_offboarding_utils.pl` (`purgar_boveda_tenant`) respalda en custodia NOM-004 y elimina la carpeta completa `dat/tenants/<ID_ORG>/`, erradicando en una sola operación las 15 tablas del tenant.
- **Frontera Intocable de Finanzas (Reservada para Fase 2B):** Las 6 tablas financieras maestras (`folios_recibos_privados.dat`, `folios_recibos_publicos.dat`, `estado_cuenta.dat`, `gastos.dat`, `cotizaciones.dat`, `cotizaciones_items.dat`) permanecen intactas en `dat/` durante la Fase 2A hasta validar estabilidad clínica en producción y ejecutar la Fase 2B con auditoría forense dedicada.

---

## 12. Repositorio Aislado CRM SaaS (`dat/crm/`) — Fase 0

Para aislar por completo el ciclo comercial SaaS (prospectos, planes, suscripciones 1:N, cobranza SaaS, comunicaciones y tickets) tanto de la raíz `dat/` como de las tablas clínicas y financieras de organizaciones, todas las tablas del nuevo CRM viven bajo **`dat/crm/`** gestionadas por **`utils/crm_saas_core.pm`** y protegidas por **`dat/crm/.htaccess`** (`Require all denied`, `Options -Indexes`).

| Archivo en `dat/crm/` | Separador | Columnas Canónicas | Propósito |
| :--- | :---: | :---: | :--- |
| `crm_clientes.dat` | `\|` | 15 | Identidad comercial (prospectos y clientes), ejecutivo responsable y vínculo opcional `ID_ORG_SAAS` |
| `crm_clientes_perfil.dat` | `\|` | 20 | Tabla satélite 1:1 (`ID_CLIENTE`) con perfil técnico del Configurador SaaS (SEPOMEX, CLUES, domicilio, naturaleza, tipo organización, reporte a instituciones, 17 capacidades, perfil médico y `CLAVE_ADMIN_HASH` SHA-256). Diseñada vía `obtener_cliente_unificado()` para futura unificación sin ruptura |
| `crm_contactos.dat` | `\|` | 10 | Personas de contacto asociadas a cada cliente |
| `crm_productos.dat` | `\|` | 7 | Catálogo de productos SaaS (OSpulso Core, Add-ons) |
| `crm_planes.dat` | `\|` | 13 | Planes, periodicidades, precio base, gracia default y vigencias |
| `crm_suscripciones.dat` | `\|` | 19 | Unidad operativa 1:N con estado administrativo y estado técnico de acceso independientes |
| `crm_cargos.dat` | `\|` | 14 | Obligaciones de cobro SaaS (mensualidades, anualidades, ajustes) |
| `crm_pagos.dat` | `\|` | 12 | Dinero efectivamente recibido, importe aplicado y saldo a favor |
| `crm_aplicaciones_pago.dat` | `\|` | 6 | Asignación M:N de pagos y parcialidades contra cargos |
| `crm_comprobantes.dat` | `\|` | 14 | Comprobantes de pago WYSIWYG y registro fiscal documental (UUID/PDF/XML/Notas de crédito) |
| `crm_plantillas.dat` | `\|` | 8 | Plantillas de correo y disparadores del ciclo SaaS |
| `crm_comunicaciones_log.dat` | `\|` | 12 | Bitácora de envíos realizados vía `utils/mail_utils.pl` |
| `crm_tickets.dat` | `\|` | 12 | Tickets de atención a clientes vinculados a cliente y suscripción |
| `crm_ticket_seguimientos.dat` | `\|` | 6 | Hilo de respuestas y notas internas de tickets |
| `crm_auditoria.dat` | `\|` | 9 | Trazabilidad inmutable de operaciones sensibles (usuario, rol, entidad, motivo, JSON) |
| `crm_config.dat` | `\|` | 5 | Parámetros de avisos (`-15/-7/-3/0/+3/+7/+10` días), días de gracia y modo `CRON_DRY_RUN` |
| `crm_access_log.dat` | `\|` | 11 | Solicitudes y confirmaciones técnicas de suspensión/reactivación |
| `crm_automation_runs.dat` | `\|` | 9 | Registro de idempotencia anti-duplicados para ejecuciones del worker Cron |
| `contadores_crm.dat` | `\|` | 2 | Contadores secuenciales con `flock` para folios (`CLI-`, `SUB-`, `CRG-`, `PAG-`, `TKT-`, `AUD-`) |

