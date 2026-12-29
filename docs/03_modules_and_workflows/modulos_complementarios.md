# Módulos Complementarios y Especializados (SDM / OSPulso 2.0)

## 1. Visión General
Este documento agrupa la especificación de los módulos complementarios y especializados integrados en la plataforma OSPulso / SDM.

---

## 2. Especificación por Módulo

### 2.1 Agenda y Citas Médicas (`views/agenda_main.pl`, `api/citas_crud.pl`, `js/agenda_spa_new.js`)
- Administración de calendario por médico tratante, especialidad y consultorio.
- Vistas disponibles: Principal (`agenda_main.pl`), Lista (`agenda_vista_lista.pl`), Semanal (`agenda_vista_semanal.pl`) y Mensual (`agenda_vista_mensual.pl`).
- **Aislamiento Multi-Tenant y Reglas para Consultorio Individual vs Clínica Multi-Rol**:
  1. **Sucursales y Sedes**: El endpoint `api/citas_crud.pl?accion=get_form_metadata` filtra estrictamente por el `id_empresa` del usuario autenticado. Para un **"Consultorio Individual"**, devuelve únicamente su sede propia sin permitir sucursales foráneas ni matrices ajenas.
  2. **Recursos Físicos (`get_recursos`)**: Si la organización es un **"Consultorio Individual"**, el sistema fuerza de forma inviolable la disponibilidad de **1 solo consultorio físico** ("Consultorio 1" y opción "Virtual") y **0 quirófanos**. En clínicas con hospitalización o múltiples sedes, consulta dinámicamente los recursos configurados en `dat/negocios_config.dat`.
  3. **Eventos y Filtro de Médicos**: La consulta de eventos (`get_events`) y el catálogo de profesionales en el modal de citas aíslan rigurosamente a los médicos pertenecientes al `id_empresa` de la sesión, impidiendo fugas entre organizaciones.
  4. **Vertiente Organizacional en Modal de Citas (`#modalCita`)**:
     - **Branch A (Consultorio Individual / Monousuario)**: El director es simultáneamente Administrador y único Médico. En `#modalCita`, el selector *"PROFESIONAL ASIGNADO"* se oculta permanentemente (`d-none`), asignando al médico titular por defecto y expandiendo el campo *"Motivo de la Cita"* a ancho completo (`col-12`) para optimizar la captura clínica.
     - **Branch B (Clínica / Hospital con CLUE y Multi-Rol)**: El selector *"PROFESIONAL ASIGNADO"* es obligatorio, alimentado exclusivamente por la plantilla de médicos activos dados de alta en `views/administracion_usuarios.pl`.
- **Disponibilidad Horaria Desacoplada: Sucursal Física vs Médico Particular**:
  1. **Marco Macro de Sede Física (`dat/agenda_config_sucursal_<id_sucursal>.dat`)**: La cuadrícula general de la clínica (donde operan los múltiples consultorios y quirófanos) se rige por el horario de apertura institucional (ej. 07:00 a 21:00). Esto garantiza que la vista por espacios físicos siempre abarque la jornada completa de la sede física sin truncarse por la jornada reducida de un médico en particular.
  2. **Disponibilidad Particular del Médico (`dat/agenda_config_medico_<id_medico>.dat`)**: Cada profesional de la salud dispone de su propio horario de atención (ej. 09:00 a 14:00 o 16:00 a 20:00), receso de comida, días hábiles, límite de cancelación de citas y vacaciones/festivos individuales. Al visualizar la agenda filtrada por médico o al agendar una consulta médica, el sistema aplica reactivamente estas restricciones particulares.
  3. **Configuración Multi-Ámbito en Ajustes de Agenda (`#modalAjustes` en `views/agenda_main.pl`)**:
     - El modal `#modalAjustes` incorpora un switch de ámbito interactivo:
       - `● Horario de Sucursal`: Permite a administradores y recepcionistas configurar la apertura, cierre, comida, días de operación e inhábiles de cada sucursal/sede física (`#adj_sucursal_select`).
       - `○ Horario por Médico`: Permite configurar la disponibilidad de consulta privada del profesional seleccionado (`#adj_medico_select`).
     - Al alternar el ámbito, el modal conmuta automáticamente etiquetas, selectores y campos de captura (`cambiarAmbitoAjustes(tipo)`), cargando vía API (`api/citas_crud.pl?accion=get_config&tipo_ambito=...`) y persistiendo (`api/citas_crud.pl?accion=save_config&tipo_ambito=...`) de manera aislada e independiente.
     - **Horario Continuo / 24 Horas sin Comida**: Incorpora el switch interactivo `#adj_sin_comida` ("Omitir horario de comida / Horario continuo"). Al activarse, los campos de inicio y fin de comida se omiten y el sistema no genera falsos bloqueos de receso, permitiendo a clínicas y hospitales con atención continua operar sin pausas institucionales, dejando las comidas al relevo interno del personal.
  4. **Jornada Continua Completa (12:00 am a 11:59 pm / 24h) y Desahogo de Scroll**:
     - El motor de renderizado (`renderTimeline`, `renderSlots` y `renderSmartSlots`) normaliza el rango horario a minutos continuos (`0` a `1440 min`), garantizando que la última hora del día (23:00 a 23:59) se genere y se renderice en su totalidad.
     - Se integra un padding inferior reforzado (`padding-bottom: 4.5rem !important`) en `.dia-matrix-responsive` y un espaciador físico (`.dia-matrix-bottom-spacer` de 60px), eliminando cualquier recorte visual de la última franja horaria ocasionado por la barra horizontal o el borde de la ventana.
     - **Navegación Fluida por Límites de Scroll (Infinite Day Overscroll)**: Al llegar al tope superior (`00:00`) o al fondo inferior (`23:59`), el sistema detecta el impulso del scroll y despliega banners flotantes elegantes con retroalimentación visual (`#dia-edge-banner-top` y `#dia-edge-banner-bottom`), permitiendo deslizar continuamente o hacer clic directo para transicionar al día anterior o siguiente con reposicionamiento de scroll inteligente.
     - **Gobernanza Unificada de Viewport (Diamond Unified Viewport)**: El contenedor principal de la agenda (`body.agenda-page-layout`) bloquea todo scroll vertical parásito a nivel ventana (`height: 100vh; overflow: hidden !important`). Cada vista encapsula su propio scroll interno sin invadir jamás el menú superior corporativo ni el header de la aplicación:
       - *Vista Semanal Smart (`#view-semana-smart`)*: El carrusel de días (`#weekly-smart-scroll`) permanece anclado y visible en la parte superior, mientras que los bloques de slots (`#weekly-smart-slots`) se desplazan fluidamente en su propio contenedor con scroll vertical y padding de desahogo.
       - *Vista Mensual Grid (`#view-calendario`)*: El contenedor `#calendar-grid-sdm` mantiene las cabeceras de días (`LUN`, `MAR`, `MIÉ`, etc.) con comportamiento `sticky`, permitiendo al usuario scrollear las semanas sin alterar la barra superior de navegación.
       - *Reportes DataTables (`#view-semana` y `#view-mes`)*: La tabla `.agenda-table-responsive` se desplaza internamente dentro de su tarjeta contenedora.
  5. **Normalización ISO de Días Hábiles (Domingo = 7)**:
     - El checkbox de domingo en `#modalAjustes` utiliza el estándar canónico ISO `value="7"` (compatible con `Time::Piece->_wday` y el frontend `isWorkDay`).
     - `api/citas_crud.pl` y `js/agenda_spa_new.js` implementan tolerancia bidireccional continua (soporte de `0` y `7`), normalizando de manera transparente a `7` al persistir tanto para sucursales como para médicos.
  6. **Filtro Inteligente de Visualización y Visibilidad Global para Administración/Recepción**:
     - Para roles administrativos (`Administrador Organizacion`, `Recepcionista`, `Asistente`), la agenda carga de manera predeterminada todas las visitas activas de la institución (`id_medico=all`). Esto impide que el ID de sesión del administrador (que no es un médico con citas propias) bloquee u oculte las visitas de la clínica.
     - En organizaciones multi-rol o multi-médico, la barra superior de herramientas integra el selector dinámico `#filtro_medico_toolbar`, permitiendo al personal de recepción o dirección alternar instantáneamente entre *"Todos los Médicos"* o un profesional específico, recargando reactivamente sus citas y su configuración horaria individual.
- **Catálogo Canónico de Estados de Citas (`dat/catalogo_estados_citas.dat`)**:
  El sistema implementa 7 estados canónicos de citas médicas totalmente sincronizados entre backend (`api/citas_crud.pl`), vistas modales (`views/agenda_main.pl`) y motor visual SPA (`js/agenda_spa_new.js`):
  1. `Programada` (#0A2A66 / badge azul marino)
  2. `Confirmada` (#10b981 / badge esmeralda)
  3. `En Sala de Espera` (#f59e0b / badge ámbar)
  4. `Consulta en proceso` / `En consulta` (#059669 / badge verde oscuro clínico, `#dcfce7`)
  5. `Atendida` (#19B7A5 / badge teal corporativo)
  6. `No realizada` (#ef4444 / badge rojo de alerta)
  7. `Cancelada` (#dc2626 / badge carmesí)
- **Leyenda Canónica de Colores en Barra de Herramientas (`views/agenda_main.pl`)**:
  En la barra superior de acciones, junto a los ajustes de jornada, se integra el dropdown interactivo `dropdownLeyendaColores` con ícono de paleta (`bi-palette`), permitiendo a recepcionistas y médicos consultar en cualquier momento el significado clínico y operativo de los 7 colores de estados de citas.
- **Reglas Canónicas de Empalmes y Duraciones Especiales ("Día Completo" y "Resto del Día")**:
  1. **Día Completo (`duracionCita === 'all'`)**: Queda estrictamente prohibido agendar o guardar una cita de día completo si existe **cualquier cita** en esa fecha para el médico o consultorio (salvo que esté cancelada o no realizada). En el selector de slots, se presenta un banner clínico expansivo a ancho completo (`.slot-alert-banner`) informando que las citas existentes deben ser reprogramadas o eliminadas. Al intentar guardar, tanto el frontend (`saveCita`) como el backend (`api/citas_crud.pl`) aplican un cerrojo inviolable que rechaza la operación.
  2. **Resto del Día (`duracionCita === 'rest'`)**: Un bloque que abarca desde la hora seleccionada hasta el fin de la jornada (`laborEnd`) solo es elegible si ningún evento activo intersecta dicho intervalo. Si un bloque intermedio o final tiene colisión con una cita posterior, el botón correspondiente se muestra bloqueado (`.btn-slot-conflict`) y, al hacer clic, despliega una alerta SweetAlert2 interactiva detallando con precisión el horario, paciente y motivo de la cita que impide abarcar el resto del día. Si ningún horario del día es viable, se antepone un banner a ancho completo notificando la situación.
  3. **Integridad de Citas Atendidas**: En `api/citas_crud.pl`, las citas en estado `Atendida` forman parte activa de la detección de colisiones y no pueden ser sobreescritas por citas de jornada completa o empalmadas.
- **Sincronía y Blindaje de Citas Vencidas ("No realizada") en Toda la Agenda**:
  1. **Doble Capa de Saneamiento (Backend & Frontend)**: Si una cita programada o confirmada no fue atendida ni cancelada y su fecha/hora de finalización ya expiró (`fecha < hoy` o `fecha == hoy && hora_fin < hora_actual`), el backend (`api/citas_crud.pl`) actualiza automáticamente su estado a `No realizada` al consultar la agenda y persiste el cambio en `dat/citas.dat` preservando `id_negocio` y `elaborado_por`. De forma complementaria y preventiva, el motor frontend (`js/agenda_spa_new.js`) evalúa la fecha y hora al renderizar tanto el *Historial de Días Pasados*, la *Vista Diaria de Hoy*, la *Vista Móvil*, la *Vista Mensual Grid* (Desktop y Móvil) y los *Reportes Semanal/Mensual*, garantizando que cualquier cita expirada no atendida ni cancelada se refleje visualmente como `No realizada` con su distintivo badge rojo visible (`#ef4444`). Las citas en `Consulta en proceso` o `En consulta` están estrictamente exentas de esta regla tanto en backend como frontend para proteger la atención clínica activa aunque rebase el horario previsto.
  2. El modal de gestión de citas permite además la selección y edición manual del estado `No realizada`.
  3. Las citas con estado `No realizada` se excluyen de la detección de colisiones de horario para no bloquear nuevas reservas y se les inhabilita el drag-and-drop.
- **Reglas de Creación de Citas y Ciclo de Vida**:
  1. **Restricción de Estados en Nuevas Citas**: Está estrictamente prohibido crear una cita nueva manual con estado `Cancelada`, `No realizada` o `Atendida`. El selector en modal (`views/agenda_main.pl` / `js/agenda_spa_new.js`) solo expone `Programada`, `Confirmada` o `En Sala de Espera`, y el backend (`api/citas_crud.pl`) rechaza con error 400 cualquier intento directo.
  2. **Seteo Automático a "Consulta en proceso" y Conclusión a "Atendida"**: Al iniciar una consulta clínica (con o sin cita previa), el backend fija el estado en `Consulta en proceso` en `dat/citas.dat` y bloquea al médico contra sesiones paralelas concurrentes. Al finalizar el wizard clínico de consultas tanto privadas (`api/cerrar_consulta_privado.pl`) como públicas (`api/cerrar_consulta.pl`), el estado transiciona inmutablemente a `Atendida` (#19B7A5), liberando el cerrojo del médico, eliminando borradores en `consulta_draft.dat` y enlazando los recibos de caja.
  3. **Gobernanza de Cobro en Recepción**: Si la organización es de tipo `Consultorio Individual` o `Consultorio Compartido`, el botón de `Cobrar en Recepción` se oculta permanentemente del modal de gestión de citas, dado que estos entornos carecen de ventanilla receptiva hospitalaria y el cobro se realiza directamente en consultorio.
- **Vista Mensual Grid Desktop & Móvil (`switchView('calendario')`)**:
  1. **Cabeceras de Días**: Fondo azul marino corporativo (`#0A2A66`) con texto blanco (`#ffffff`) en negrita (`font-weight: 700`) tanto para nombres completos/cortos en desktop (`.cal-grid-header-day`) como píldoras en móvil (`.cal-grid-header-day-mobile`).
  2. **Interacción Overmouse**: Al pasar el cursor sobre cualquier casilla de día (`.calendar-cell:hover`), se aplica un fondo suave contrastado (`#f0fdfa`) y un borde corporativo teal mandante (`outline: 2px solid var(--md-teal-clinical, #19B7A5); outline-offset: -2px`) sin desfasar el grid CSS.
  3. **Protección en Desktop**: Las citas expiradas en la cuadrícula mensual desktop se renderizan con el estilo de `No realizada` (fondo y acento `#ef4444`, texto blanco) e inhabilitan el drag-and-drop para evitar alteraciones ilegítimas del historial.
  4. **Sanitización Visual y Limpieza de Grid**: Las celdas de días no laborables del médico conservan un fondo sutil desaturado (`#f8fafc`) y borde superior discreto sin estampar etiquetas de texto *"NO LABORABLE"*, evitando la contaminación visual del calendario mensual. Únicamente se etiqueta con badge rojo visible los días festivos (`FESTIVO`).
  5. **Sincronización de Cabecera al Cambiar Vistas**: La función `switchView(v)` actualiza reactivamente el título de navegación temporal (`renderHeaders()`) asegurando que al entrar a la vista mensual se muestre el mes correspondiente (ej. `OCTUBRE 2026`) y no el rango semanal previo.
- **Garantía Inviolable de Unicidad de Paciente (Anti-Colisión Multi-Tenant)**:
  1. **Monotonía Global de IDs (`api/pacientes_crud_api.pl`)**: Al registrar un nuevo paciente, el backend evalúa el `max(ID_PACIENTE)` existente en `dat/pacientes.dat`. Si el valor obtenido por `contador_pacientes.dat` es menor o igual al máximo real, se fuerza dinámicamente `$id_paciente = max_id + 1` y se sincroniza el contador. Esto erradica colisiones de ID entre organizaciones aún ante desfasajes del archivo contador.
  2. **Filtro Multi-Tenant en Búsqueda y Resolutores de Citas**: `api/citas_crud.pl` (`obtener_nombre_paciente` y `obtener_correo_paciente`) y `api/autocomplete_pacientes.pl` aíslan estrictamente las consultas al `id_negocio` / `mi_org` de la sesión, impidiendo que una cita o expediente muestre nombres de pacientes registrados bajo el mismo ID en otra organización.
- **Navegación y Vista Diaria de Días Pasados**:
  1. **Empty State**: Si se navega a un día pasado sin citas registradas, la vista diaria renderiza una tarjeta acrílica centrada (`.agenda-empty-day-card`) indicando *"Sin actividad registrada para este día"* y botón de regreso a hoy.
  2. **Historial Ejecutivo y Citas No Realizadas**: Si hubo citas en el día pasado, se despliega una lista cronológica ejecutiva estilizada con acceso directo al expediente, badge de estado rojo contrastado, botón directo de **"Tomar Cita"** (`window.tomarCitaDirecto`) para citas no atendidas, botón de **"Re-agendar / Modificar"** y botón para ver el detalle.
- **Acción Canónica "Tomar Cita" y Vista Semanal Interactiva**:
  1. **Disponibilidad Universal de "Tomar Cita"**: Para cualquier cita que no se encuentre formalmente `Atendida` o `Cancelada`, el médico puede iniciar la consulta médica inmediatamente (`render_consultas.pl?id=${id_paciente}&id_cita=${id_cita}`) tanto desde los botones rápidos en las vistas Diaria, Semanal y Mensual, como desde el botón mandante `#btn-tomar-cita` en el modal de gestión de citas (`#modalCita`), tanto en modo lectura/detalle como en modo edición/re-agendar.
  2. **Vista Semanal Inteligente (Smart View), Citas de Todo el Día y Multi-Slot**: En `renderWeeklySmartView` y `renderSmartSlots`, la tira de 7 días expone píldoras con el conteo de citas registradas por día. Para evitar la fragmentación visual del cronograma:
     - **Citas de Día Completo / Jornada Completa**: Si una cita abarca la jornada (`aHi <= laborStart && aHf >= laborEnd` o duración >= jornada - 30m o >= 6 hrs o motivo explícito), el motor NO genera 20 micro-tarjetas redundantes de 30 minutos. En su lugar, renderiza en la parte superior una **Tarjeta Hero Ejecutiva** (`.all-day-hero-card`) a ancho completo con badge *JORNADA COMPLETA*, badge de estado dinámico, horario, duración, avatar, nombre, expediente, motivo y un juego unificado de botones de acción (`Tomar Cita Ahora`, `Expediente`, `Re-agendar`, `Ver Detalle`). Las secciones MAÑANA y TARDE muestran un banner cohesivo (`.smart-shift-covered`) indicando que el turno está cubierto.
     - **Citas Multi-Slot (Rango horario prolongado)**: Para citas que cubren múltiples bloques de tiempo sin ser de jornada completa (ej. 10:00 a 12:00), la ranura inicial (`isAptStart`) muestra el rango completo (`10:00 - 12:00`), título y botones de acción, mientras que las ranuras intermedias o subsecuentes se renderizan como ranuras de continuación limpias (`.slot-continuation`) con el indicador `↳ Continúa` sin duplicar botones interactivos.
     - **Citas Extemporáneas o Fuera de Horario**: Si existen citas que no encajan en las ranuras estándar y no corresponden a jornada completa, se renderizan en una sección visible dedicada (`CITAS FUERA DE HORARIO / EXTEMPORÁNEAS`) para garantizar que ninguna cita quede oculta.
  3. **Gestión de Colisiones Extemporáneas**: Si se toma una cita del pasado o fuera de horario que empalme con otra cita ya agendada para el momento actual, el sistema emite una alerta SweetAlert2 de confirmación previa antes de transferir el flujo a la consulta SOAP.
- **Filtrado Universal Reactivo y Coherencia Multi-Especialidad (`getFilteredAppointments`)**:
  1. **Motor de Filtrado Centralizado**: Tanto la Vista Diaria (`renderTimeline`), la Vista Semanal Smart (`renderWeeklySmartView` y `renderSmartSlots`), la Vista Mensual Grid Desktop (`renderGrid`), la Vista Mensual Móvil (`renderMobileCalendar` / `renderMobileDayList`) y los Reportes Operativos (`renderTable('semana')` y `renderTable('mes')`) consultan obligatoriamente la función canónica `getFilteredAppointments()`.
  2. **Multi-Check de Médicos y Espacios Físicos (Consultorios / Quirófanos)**: El toolbar mantiene visible y activo en todas las vistas (`Día`, `Semana` y `Mes`) tanto el selector de Médicos (`window.medicosChecked`) como el de Espacios Físicos (`window.recursosChecked`). Al alternar consultorios o quirófanos, todas las vistas responden reactivamente (`renderView()`) filtrando las citas asignadas a dichos espacios en el carrusel semanal, cuadrícula mensual y reportes.
  3. **Preservación de Estado Inter-Vistas y Memoria Persistente (`localStorage`)**: Al conmutar entre Día, Semana y Mes mediante `switchView(v)`, las selecciones de médicos y espacios físicos se conservan intactas en memoria activa. Adicionalmente, el sistema persiste dichas selecciones en `localStorage` (`ospulso_agenda_filtro_medicos_<sucursal>` y `ospulso_agenda_filtro_recursos_<sucursal>`), garantizando que al refrescar la página, cambiar de sesión o regresar a la agenda, los filtros elegidos por el usuario se restauren de forma inmediata y automática.
  4. **Coherencia y Sincronización Temporal Inter-Vistas (Semana Lunes a Domingo & ISO Local)**:
     - *Alineación Canónica de Semana Smart*: El carrusel interactivo (`#weekly-smart-scroll`) renderiza estrictamente los 7 días (Lunes a Domingo) correspondientes a la semana activa, erradicando desfasajes arbitrarios (`+-3 días`) y garantizando una coincidencia del 100% con la cabecera institucional (`SEMANA: DD MES - DD MES`). Cada tarjeta presenta su indicador de día actual, badge de citas en tiempo real (`1 cita`, etc.) y selección reactiva de slots.
     - *Saneamiento Anticolisión de Timezone en `getISO`*: La normalización de fechas opera de manera determinista extrayendo año, mes y día locales (`getFullYear()`, `getMonth()`, `getDate()`) sin depender de mutaciones por `getTimezoneOffset()`, eliminando pérdidas o corrimientos de citas entre días pasados y presentes al conmutar vistas.
     - *Filtrado Centralizado en Matriz Diaria*: `renderTimeline()` delega el filtrado de eventos a `getFilteredAppointments()`, asegurando que la matriz de consultorios y quirófanos refleje instantáneamente las citas y espacios filtrados en el toolbar.
- **Reportes Operativos e Impresión Personalizada Desacoplada (`api/imprimir_reporte_agenda_api.pl`)**:
  1. **Arquitectura Independiente**: Al hacer clic en el botón *"Imprimir"* de la barra de exportación de los reportes (Diario, Semanal y Mensual), el sistema no envía a la salida directa del navegador (`window.print()`). En su lugar, despacha el flujo a un endpoint formal independiente (`api/imprimir_reporte_agenda_api.pl`) que renderiza un documento clínico imprimible de alta fidelidad, con márgenes de impresión Letter Portrait, paginación controlada y botones `.no-print` (`[Imprimir Reporte]` y `[Cerrar]`).
  2. **Volcado Fiel y Normalización de Espacios Físicos (Anti-Discrepancias Perl vs JS)**: El endpoint de backend (`api/imprimir_reporte_agenda_api.pl`) y la SPA (`agenda_spa_new.js`) comparten el mismo contrato canónico de normalización de espacios (`normalizar_espacio_perl` y `normalizarTextoEspacio`), eliminando acentos (`ó` -> `o`), guiones bajos y prefijos de sucursal (`suc_<id>_quirofano_1` -> `qx 1`) para garantizar el volcado exacto de citas asignadas a consultorios y quirófanos aun con caracteres especiales. Adicionalmente, cuenta con hidratación de contingencia en cliente desde `sessionStorage` (`ospulso_reporte_agenda_payload`).
  3. **Logo Institucional Oficial y Base64 Anti-Bloqueo (.htaccess)**: El encabezado institucional del documento incrusta el logotipo oficial en `data:image/...;base64` leído desde el sistema de archivos (`dat/logos/logo_<CLUES>.jpg` o `img/logos/`) o el imagotipo oficial OSPulso (`../favicon/favicon.svg`), previniendo errores 403 Forbidden derivados de directivas de Apache en directorios de datos.
  4. **Gobernanza Legal y Firmas Institucionales**: El pie de página incorpora el Aviso de Confidencialidad y Secreto Médico bajo la NOM-004-SSA3-2012 y la línea de validación formal: *"Nombre y Firma de Autorización"*, Coordinación Médica / Recepción.
- **Homologación Universal de Popup Intermedio de Inspección Rápida (`#appointmentQuickModal`)**:
  1. **Experiencia de Clic Unificada**: Tanto en la Vista Diaria, la Vista Semanal Smart (`renderSmartSlots`), la Vista Mensual Grid Desktop (`renderGrid`) como la Vista Móvil de Mes (`renderMobileDayList`), al hacer clic en cualquier cita se activa prioritariamente el modal de inspección rápida (`window.openAppointmentQuickDetail(id)`), actuando como paso intermedio de confirmación y desahogo visual antes de la edición completa.
  2. **Poblado Exhaustivo y Fiel de Datos**:
     - *Cabecera*: Estado canónico de la cita con color corporativo dinámico (`#quickModalHeader`) y punto de luz activo (`#quickModalDot`).
     - *Paciente y Expediente*: Nombre completo en negrita y badge con número de expediente (`Exp. #<id>`).
     - *Teléfono*: Enlace directo `tel:<numero>` con ícono de llamada.
     - *Médico Asignado*: Resolución dinámica del nombre desde catálogo o DOM para profesionales asignados.
     - *Motivo de Consulta*: Texto descriptivo truncado con tooltip completo.
     - *Espacio Asignado*: Consultorio o quirófano asignado con badge gris.
     - *Badge de Pago de Alto Contraste*: Badge verde esmeralda `Pagado` o amarillo ámbar `Pendiente de Pago`.
     - *Tarjeta de Fecha en Amarillo Avena*: Bloque visual de fecha destacada (`#quickModalMes`, `#quickModalDiaNum`, `#quickModalDiaSemana`, `#quickModalHora`).
     - *Botones de Acción*: Iniciar Cita / En Consulta (con redirección al wizard SOAP), Expediente Clínico (enlace en nueva pestaña), Editar / Re-agendar (abre `#modalCita` con todos los campos editables), Cobrar en Recepción y Eliminar Cita.
- **Módulo de Resumen e Impresión de Citas Filtradas (`#modalImpresionAgenda`)**:
  1. **Acceso Universal en Toolbar**: La barra de herramientas expone el botón de impresión (`#btn_imprimir_agenda`) con ícono `bi-printer-fill`, accesible en las vistas Día, Semana y Mes.
  2. **Vista Intermedia de Previsualización**: Al presionar el botón, se despliega `#modalImpresionAgenda` (`window.abrirModalImpresionAgenda()`), que calcula dinámicamente el rango de fechas según la vista activa (Día específico, Semana de lunes a domingo, o Mes calendario completo), aplica los filtros de médicos y espacios seleccionados, y genera una tabla limpia con fecha, horario, paciente, médico, espacio, motivo y estado canónico.
  3. **Aislamiento Estricto de Impresión (`@media print`)**: El contenedor `#printReportContainer` está integrado en el motor de estilos mandante (`css/ospulso_master_v2.css`) con aislamiento absoluto `visibility: visible !important`, ocultando automáticamente barras laterales, barras de navegación, botones y modales circundantes al enviar a impresión física o exportación a PDF (`window.ejecutarImpresionAgendaDirecta()` / `window.print()`).
- **Mini Calendario Lateral con Borde Teal**:
  1. Presenta botones de navegación de mes (`<` Mes Año `>`), píldoras interactivas con indicador de día actual (`is-today`), días con citas (`has-apts`), grid CSS de 7 columnas indestructible (`.side-cal-grid`) y borde mandante teal `rgba(25, 183, 165, 0.4)`.

### 2.2 Quirófano Kanban (`views/quirofano_kanban.pl`)
- **Monitor de Piso en Tiempo Real (Floor Execution Only)**: Tablero visual de ejecución de procedimientos quirúrgicos para el día en curso.
- **Centralización Única en Agenda Central**:
  1. **Cancelación de Agendamiento Paralelo**: Queda prohibido programar citas o cirugías directamente desde `quirofano_kanban.pl`. Toda reserva quirúrgica (asignación de cirujano, anestesiólogo, quirófano y horario) se realiza exclusivamente desde la Agenda Central (`views/agenda_main.pl`), seleccionando el recurso "Quirófano".
  2. **Sincronización Transversal**: La Agenda Central detecta automáticamente si el médico asignado tiene consulta o cirugía programada en ese horario, evitando colisiones tanto de espacio (quirófano ocupado) como de agenda profesional (médico en consulta externa simultánea).
  3. **Monitor del Día**: `quirofano_kanban.pl` se enfoca estrictamente en la operación del día hoy (`#lblFechaHoy`) y cuenta con acceso directo a la Agenda Central mediante el botón *"Programar en Agenda Central"*.
- Estados del Tablero: *Programada*, *Pre-Operatorio*, *En Quirófano*, *Recuperación* y *Alta*.
- **Gobernanza de Capacidades SaaS (`MANEJA_HOSPITALIZACION`) & RBAC**:
  1. **Capacidad SaaS de Organización**: Para que el ítem *"Tablero Quirófano"* sea visible en el menú lateral (`utils/sub_sidebar.pl`) y accesible en `views/quirofano_kanban.pl`, la organización debe contar con la casilla de verificación **"Hospitalización"** activa en sus capacidades SaaS (`dat/negocios_config.dat` con `ID_ORG|MANEJA_HOSPITALIZACION|1`). Si no está activa (`0` o ausente para organizaciones privadas), la opción se oculta automáticamente del menú lateral y el acceso directo a la vista es bloqueado mediante `render_acceso_denegado`.
  2. **Control RBAC y Excepciones Activas**: Adicionalmente a la capacidad activa de la organización, el usuario debe poseer permiso de lectura (`R`) evaluado dinámicamente por la función `utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'quirofano', 'R', $id_usuario_sesion)` (matriz `permisos_roles_*.dat` o excepciones `permisos_usuarios_*.dat`).

### 2.3 Odontograma SPA (`js/odontograma_spa.js`)
- Lienzo gráfico interactivo sobre HTML5 Canvas para odontología.
- Marcación de hallazgos (caries, endodoncias, extracciones, implantes) con nomenclatura internacional FDI.

### 2.4 Reset Operativo de Organización (`views/admin_organizacion_reset.pl`, `api/reset_datos_organizacion_api.pl`)
- Módulo de mantenimiento preventivo y puesta a punto para iniciar operaciones limpias por organización (`id_empresa`).
- **Aislamiento Multi-Tenant Estricto**: Mapea exhaustivamente los identificadores de usuarios y médicos registrados de la organización solicitante (`%uids_org`). La purga en `estado_cuenta.dat`, `citas.dat`, `consultas_clinicas.dat`, `recetas.dat`, `consentimientos.dat` y `gastos.dat` evalúa estrictamente la pertenencia contra este mapa y el identificador `ID_NEGOCIO` (columna `[11]` en gastos), protegiendo al 100% los registros de otros consultorios o tenants independientemente de si el reset se ejecuta desde la organización principal (`0`) o tenants secundarios.
- **Datos Eliminados**: Recibos de caja rápida de la organización (`folios_recibos_privados.dat` y `folios_recibos_publicos.dat`), movimientos de estado de cuenta de sus médicos, citas de agenda médica de sus médicos, consultas clínicas SOAP, recetas, consentimientos, notas de borrador, odontogramas clínicos y tratamientos dentales (en `odontogramas.dat` y archivos atómicos `dat/odontogramas/paciente_<id>.json`), gastos operativos del tenant, cotizaciones/tratamientos y pacientes de mostrador de CLUE (`pacientes_privados_<CLUES>.dat`).
- **Datos Conservados**: Cuentas de usuario y médicos (médicos, recepcionistas, administradores), catálogo universal o privado de servicios/productos, tarifas, categorías y orígenes de dinero configurados, dependencias y expediente clínico base de pacientes.
- **Gobernanza de Folios y Diferenciación Ontológica**:
  1. **Organizaciones con CLUE y `PACIENTES_ESTADO = 1`**: La UI despliega configuración dual para definir el folio inicial de *Recibos Privados* y *Recibos Públicos (Convenios)*, actualizando ambos contadores en `contadores_recibos_privados_<CLUES>.dat` y `contadores_recibos_publicos_<CLUES>.dat`.
  2. **Consultorio Individual y Consultorio Compartido (sin `PACIENTES_ESTADO`)**: La UI despliega un formulario simplificado exclusivo para el *Folio Inicial de Recibos Privados* (por defecto `#1`, pero editable si el médico requiere continuar una foliatura previa o de migración), actualizando `contadores_recibos_privados_<id_empresa>.dat` sin mostrar ni alterar contadores públicos inexistentes.

### 2.5 Caja Consultorio / Punto de Venta (`views/caja_consultorio.pl`)
- Módulo de cobro ágil y directo diseñado específicamente para **"Consultorio Individual"** y **"Consultorio Compartido"** que no operan bajo convenios públicos (`PACIENTES_ESTADO = 0`).
- **Bifurcación en Menú Lateral**: Reemplaza el ítem *"Generar Recibo"* (`views/generar_recibo.pl`) por *"Caja"* (`views/caja_consultorio.pl`) en la sección de Finanzas de `utils/sub_sidebar.pl`.
- **Arquitectura del Carrito Reactivo**:
  1. Reutiliza la ontología clínica del paso de caja del wizard (`step_caja_privado.pl`): buscador de catálogo unificado, entrada manual rápida, tabla de catálogo y lista interactiva de conceptos con cantidades y subtotales.
  2. Selector dual de paciente: permite cobro rápido a "Público General" (mostrador / walk-in) o vinculación con pacientes de expediente clínico.
  3. Formas de pago: Efectivo, Tarjeta y Transferencia; modalidad de Liquidación completa o Abono parcial.
  4. Persistencia e integridad: emite folios privados consecutivos e inscribe cargos y abonos en `dat/folios_recibos_privados.dat` y `dat/estado_cuenta.dat` a través de `api/guardar_recibo_rapido.pl`, con enlace para impresión inmediata mediante `api/imprimir_recibo_caja_consultorio.pl`.

### 2.6 Respaldo y Recuperación Integral (`views/admin_backups.pl`, `api/backup_db_api.pl`, `api/restore_db_api.pl`)
- Módulo administrativo exclusivo para **Administrador Global** encargado del ciclo de vida y seguridad de datos de la plataforma SaaS.
- **Funcionalidades Clave**:
  1. **Generación Manual Inmediata**: Creación de empaquetados `.zip` atómicos de toda la base de datos plana (`dat/`) y archivos adjuntos (`uploads/`), excluyendo subdirectorios de backups anteriores y migraciones para evitar duplicidad de tamaño.
  2. **Programación Automática (Cron)**: Configuración configurable de días y horarios de ejecución automática con retención y purga rotativa de 3 días (`api/save_cron_backup_config_api.pl` y `api/get_cron_backup_config_api.pl`).
  3. **Restauración y Eliminación Controlada**: Despliegue de confirmaciones destructivas SweetAlert2 antes de aplicar restauraciones o purgas manuales de respaldos históricos en `dat/backups/`.
  4. **Gobernanza RBAC y UI Estándar**: Integración con el layout unificado de OSPulso (`utils/sub_sidebar.pl`, `utils/sub_bottom_nav.pl`) y protección estricta con fallback amigable mediante `utils/sub_acceso_denegado.pl`.

### 2.7 Agenda Clínica Inteligente (`views/agenda_main.pl`, `js/agenda_spa_new.js`)
- Motor de agenda multi-vista de alta fidelidad clínica (Día Matricial de Espacios, Semana Smart, Mes Grid y Reportes Operativos).
- **Gobernanza de Viewport Inviolable (`css/ospulso_master_v2.css`)**:
  1. `body.agenda-page-layout`: opera como contenedor Flexbox vertical estricto (`height: 100vh; max-height: 100vh; overflow: hidden !important;`).
  2. Menú institucional superior (`.sdm-navbar`): fijado como primer elemento `flex-shrink: 0; position: relative !important; z-index: 1060;` impidiendo cualquier solapamiento o invasión por scroll de ventana.
  3. Contenedor de contenido (`main.container-fluid`, `.sdm-layout-wrapper`, `.main-container-agenda`): confinado a `height: calc(100vh - 65px)` con scroll vertical interno exclusivo por vista (`#weekly-smart-slots-container`, `#calendar-grid-sdm`, `.dia-matrix-responsive`).
- **Normalización Canónica Universal de Espacios Físicos (`normalizarTextoEspacio`)**:
  1. Homologación tolerante a diacríticos y acentos (NFD replace): elimina tildes (`Quirófano` <=> `quirofano`).
  2. Equivalencia de sinónimos: `qx` <=> `quirofano`, `cons` <=> `consultorio`. Se procesa primero la conversión de guiones bajos y símbolos a espacios para permitir coincidencia exacta en identificadores con guión bajo (ej: `quirofano_1` $\leftrightarrow$ `Quirófano 1` $\leftrightarrow$ `qx 1`).
  3. Coherencia multi-recurso en `getFilteredAppointments` y `getAppointmentColumnId`: asegura que citas registradas con nombres acentuados en `dat/citas.dat` (ej. `Quirófano 1`) se vinculen con precisión matemática a los filtros de recursos multi-sucursal (`suc_965257_quirofano_1`) y se mantengan visibles en Día, Semana Smart y Mes Grid al alternar vistas.
- **Arquitectura de Reportes Operativos DataTables (Diario, Semanal y Mensual)**:
  1. **Tríada de Reportes Operativos**: En la barra de herramientas, dentro de `nav-pill-group`, se consolida la tríada de iconos de reportes DataTables: **Reporte Diario** (`#btn-r-dia-reporte` / `switchView('dia_reporte')`), **Reporte Semanal** (`#btn-r-semana` / `switchView('semana')`) y **Reporte Mensual** (`#btn-r-mes` / `switchView('mes')`).
  2. **Estructura Columnar Completa**: Las tres tablas DataTables (`#diaReporteTable`, `#agendaTable`, `#mesTable`) despliegan las columnas canónicas completas: `Fecha`, `Hora`, `Paciente`, `Motivo`, `Médico`, `Espacio`, `Status` y `Acciones`, sincronizadas con sus respectivos selectores móviles en `css/agenda_diamond.css`.
  3. **Aplicación Estricta de Filtros Activos**: Cada vista de reporte filtra dinámicamente las citas respetando tanto el rango de fechas (`dia_reporte`, `semana`, `mes`) como los filtros interactivos seleccionados de **Médicos** (`medicosChecked`) y **Espacios Físicos** (`recursosChecked`), actualizándose reactivamente al alternar filtros o navegar fechas.
  4. **Reporte Personalizado Independiente (`api/imprimir_reporte_agenda_api.pl`, estilo Consentimientos)**:
     - El botón de exportación "Imprimir" de cada DataTable se desacopló de la salida directa del navegador y de la pantalla activa (`agenda_main.pl`).
     - Al hacer clic, abre en una nueva pestaña el endpoint dedicado `api/imprimir_reporte_agenda_api.pl`, siguiendo la misma arquitectura de `api/imprimir_consentimiento_api.pl`.
     - **Barra de Control Superior (`.no-print`)**: Incluye botones visibles para `Imprimir Reporte` (disparando `window.print()` cuando el usuario lo determine) y `Cerrar Ventana`, garantizando que no haya salidas directas forzadas a la impresora.
     - **Lienzo Clínico Oficial (`.doc-card`)**:
       - **Encabezados Institucionales**: Membrete clínico con nombre de la institución, título del reporte, periodo exacto, folio de auditoría y píldoras con los filtros activos de médicos y espacios.
       - **Resumen Cuantitativo**: Tarjetas KPI ejecutivas con desglose de Total de Citas, Confirmadas/Programadas, En Sala de Espera/Atención y Atendidas (Finalizadas).
       - **Cuerpo Clínico**: Tabla estilizada con las columnas Fecha, Horario (con rango inicio-fin), Paciente (con folio de expediente), Motivo, Médico Asignado, Espacio Físico y Badge de Estado Canónico.
       - **Pie de Página**: Declaración legal de secreto médico, folio de trazabilidad y recuadro formal para firma y sello de autorización.
     - **Garantía Anti-Hojas Blancas (`@media print`)**: El documento se aísla de forma nativa en su propia ventana con `@page { size: letter portrait; margin: 10mm 12mm; }`, evitando que selectores del SPA o modales de Bootstrap produzcan hojas en blanco al imprimir.
- **Cuarentena de Compatibilidad**: Rutinas obsoletas o stubs legacy (como `abrirModalImpresionAgenda`, `ejecutarImpresionAgendaDirecta`) se agrupan al final de `js/agenda_spa_new.js` y `css/ospulso_master_v2.css` para proteger retrocompatibilidad global.

### 2.8 Mapa de Módulos del Sistema
- **Dashboard / Inicial**: `views/inicial.pl`, `views/render_dashboard_principal.pl`.
- **Cards Dinámicos Vista Inicial (CRUD Admin Global)**: `views/gestion_cards_inicio.pl`, `api/cards_inicio_api.pl`, `dat/cards_inicio_admin.dat`.
- **Agenda Clínica**: `views/agenda_main.pl`.
- **Caja Rápida (Pública/Hospitalaria)**: `views/generar_recibo.pl`.
- **Caja Consultorio (Privada/Punto de Venta)**: `views/caja_consultorio.pl`.
- **Catálogo Universal**: `views/manage_catalogo_universal.pl`.
- **Expediente Clínico & Consultas**: `views/render_expediente_clinico.pl`, `views/render_consultas.pl`, `views/render_consultas_privado.pl`.
- **Visor Médico / PACS**: `views/render_visor_medico.pl`.
- **Finanzas**: `views/finanzas.pl`, `views/estado_cuenta.pl`.
- **Reset Operativo**: `views/admin_organizacion_reset.pl`.
- **Backup & Restore**: `views/admin_backups.pl`.
- **Hot Deploy CI/CD**: `api/hot_deploy_api.pl`, `hot_deploy.sh`.

### 2.9 Gestión Dinámica de Minicards en Vista Inicial (Administrador Global)
- **Propósito**: Erradicación de accesos directos hardcodeados en el panel de inicio del Administrador Global, permitiendo configurar de forma ágil y visual los minicards de navegación hacia herramientas de infraestructura y administración.
- **Componentes**:
  - **Almacenamiento Canónico**: `dat/cards_inicio_admin.dat` con formato `ID|TITULO|DESCRIPCION|ICONO_BS|COLOR_BS|DESTINO|ORDEN|ACTIVO`.
  - **API Backend**: `api/cards_inicio_api.pl` con RBAC estricto (`Administrador Global`) para listar, obtener, guardar (crear/actualizar), eliminar y conmutar estado activo.
  - **Vista CRUD**: `views/gestion_cards_inicio.pl` integrada al submenú de Administración del sidebar (`utils/sub_sidebar.pl`), con previsualización en vivo, selector de plantillas predefinidas y SweetAlert2.
  - **Renderizado Dinámico**: `views/render_dashboard_principal.pl` genera dinámicamente los minicards activos respetando la paleta corporativa: bordes en teal (`#19B7A5`), títulos destacados en azul marino (`#0A2A66`) con texto blanco, iconos vectoriales y enlace de acción directo (incluyendo integración nativa con Hot Deploy).

### 2.10 Arquitectura de Respaldos Automáticos, Zero-Change Guard y Retención Estricta
- **Propósito**: Garantizar la continuidad operativa y la resiliencia de la base de datos flat-file de OSPulso mediante respaldos automáticos programados, optimización de almacenamiento en el VPS y política de retención determinista.
- **Componentes y Rutas del Sistema**:
  - **Vista Web de Administración**: `views/admin_backups.pl` (exclusiva para rol `Administrador Global`). Se eliminó cualquier purga destructiva durante la carga web (respetando la idempotencia de peticiones GET); la vista solo audita, lista y expone acciones manuales/programadas.
  - **Worker de Cron Backend**: `api/cron_backup_worker.pl` (soporta ejecución CLI vía Crontab de cPanel/Linux y modo web forzado `?force=1` o `--force`).
  - **APIs de Configuración**:
    - `api/get_cron_backup_config_api.pl`: Retorna estado, días y desglose de horarios configurados.
    - `api/save_cron_backup_config_api.pl`: Sanitiza y persiste hasta 3 horarios cronológicos y días seleccionados.
  - **Almacén y Archivos de Control**:
    - `dat/backup_cron_config.dat`: Configuración canónica con formato `ENABLED|1`, `TIME|04:00,12:00,20:00`, `DAYS|1,2,3,4,5,6,0`.
    - `dat/last_backup_fingerprint.dat`: Huella digital SHA-256 de los datos auditados.
    - `dat/last_cron_backup_run.dat`: Timestamp unix de la última ejecución para evitar re-ejecuciones redundantes dentro de una misma ventana horaria (cooldown de 30 minutos).
    - `dat/cron_backup.log`: Bitácora rotativa de auditoría y diagnósticos del worker.
    - `dat/backups/`: Directorio de almacenamiento protegido (ignorado en git) para archivos comprimidos ZIP.
- **Protección Zero-Change Guard (Ahorro Inteligente de Disco y CPU)**:
  - Antes de empaquetar ~53 MB, el worker ejecuta una auditoría de ultra bajo consumo (~200-300 ms) recorriendo recursivamente todos los archivos de `dat/` y `uploads/`.
  - Se obtienen las tuplas `rel_path:size:mtime` y se calcula su huella SHA-256, excluyendo archivos efímeros (`.log`, `.lock`, `.status`, `.tmp`, `*.fingerprint`, `backup_cron_config.dat`, `last_cron_backup_run.dat` y subcarpetas `backups/`, `migraciones/`).
  - Si la huella coincide exactamente con `last_backup_fingerprint.dat` y no es una ejecución forzada (`$force == 0`), el worker omite la creación del ZIP y registra en el log: `"Zero-Change Guard: Sin modificaciones detectadas en datos desde el último respaldo. Respaldo omitido para optimizar almacenamiento."`. Esto previene el desperdicio de 150 MB diarios en días sin actividad clínica.
- **Soporte Multi-Horario (Hasta 3 Respaldos Diarios)**:
  - El modal de administración permite configurar hasta 3 turnos al día (ej. Mañana `04:00`, Tarde `12:00`, Noche `20:00`).
  - El cron del VPS (ejecutado cada hora `0 * * * *`) evalúa coincidencia contra cualquiera de los horarios configurados con una tolerancia de ±15 minutos.
- **Política de Retención Estricta (Los 3 Respaldos Más Recientes)**:
  - El worker analiza los archivos en `dat/backups/` que coincidan con `auto_backup_ospulso_YYYYMMDD_HHMMSS.zip`.
  - Ordena la colección de forma descendente por timestamp en nombre (los más nuevos en posiciones 0, 1 y 2).
  - Conserva siempre y sagradamente los primeros 3 respaldos automáticos.
  - Elimina automáticamente del 4º en adelante (`$i >= 3`), garantizando que jamás se borren todos los respaldos por antigüedad y manteniendo el almacén acotado.
  - **Inmunidad de Respaldos Manuales**: Los respaldos creados manualmente por el usuario (`ospulso_backup_*.zip`) quedan 100% excluidos de la purga automática y solo pueden eliminarse a petición expresa del Administrador Global.

---

### 2.11 Agenda de Renta de Espacios (`views/agenda_espacios.pl`, `api/espacios_crud.pl`, `js/agenda_espacios_spa.js`)
- **Propósito**: Subsistema especializado para la administración, programación y control de arrendamiento de espacios físicos clínicos (**Consultorios** y **Quirófanos** por hora, bloque, turno o jornada completa) a profesionales internos o externos, operando en sincronía y aislamiento anticolisión con la Agenda Clínica de Pacientes (`views/agenda_main.pl`).
- **Gobernanza de Capacidades SaaS (`Renta de Espacios`)**:
  1. **Activación Comercial (`views/crm_ventas.pl` & `api/crud_organizaciones_api.pl`)**: Se integra en la sección *"D. Capacidades SaaS Requeridas"* la casilla de verificación `name="capacidades[]" value="Renta de Espacios" id="cap14"`. Al guardarse, persiste en `dat/negocios_config.dat` como `<ID_ORG>|CAPACIDAD|Renta de Espacios`.
  2. **Restricción de Visibilidad**: El módulo `agenda_espacios` es estrictamente exclusivo para organizaciones que cuenten con la capacidad `Renta de Espacios` activa. Si la capacidad no está habilitada, la vista bloquea cualquier acceso directo mediante `render_acceso_denegado`.
- **Bifurcación Dinámica en Menú Lateral (`utils/sub_sidebar.pl`) & Gobernanza RBAC**:
  1. **Sin Capacidad `Renta de Espacios` (Comportamiento Estándar)**: El menú lateral conserva intacto el enlace plano original *"Agenda Dinámica"* (`views/agenda_main.pl`).
  2. **Con Capacidad `Renta de Espacios` Activa**: El ítem plano se transforma dinámicamente en un **Acordeón Desplegable** titulado **"Agendas"** (`#h-agendas` / `#c-agendas`, con icono `calendar_month`), el cual despliega dos sub-ítems subordinados:
     - **Pacientes** $\rightarrow$ `views/agenda_main.pl` (Agenda clínica de citas de pacientes).
     - **Espacios** $\rightarrow$ `views/agenda_espacios.pl` (Agenda de renta de consultorios y quirófanos).
  3. **Respeto Estricto de RBAC**: Ambos sub-ítems evalúan individualmente `utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, $mod, 'R', $id_usuario_sesion)` (donde `$mod` es `'agenda'` para Pacientes y `'agenda_espacios'` para Espacios), respetando la matriz de roles (`permisos_roles_*.dat`), excepciones por usuario (`permisos_usuarios_*.dat`) y el bloqueo absoluto para `Administrador Global` (NOM-004).
- **Homologación UI/UX y Motor Visual (Base `agenda_main.pl`)**:
  1. **Reutilización de Estándares**: Hereda al 100% la gobernanza de viewport (`body.agenda-page-layout`, `css/agenda_diamond.css`, `css/ospulso_master_v2.css` y `css/sdm_mobile_standards.css`), evitando cualquier scroll parásito de ventana.
  2. **Vistas Interactivas y Reportes**:
     - *Vista Diaria Matricial (`#view-dia`)*: Columnas dinámicas por cada Consultorio y Quirófano configurado en la sucursal activa.
     - *Vista Semanal Smart (`#view-semana-smart`)*: Carrusel de 7 días (Lunes a Domingo) con tarjetas Hero para rentas de jornada completa y bloques multi-slot.
     - *Vista Mensual Grid (`#view-calendario`)*: Cuadrícula mensual desktop y vista compacta móvil.
     - *Tríada de Reportes DataTables (`#diaReporteTable`, `#agendaTable`, `#mesTable`)*: Reporte Diario, Semanal y Mensual con paginación estándar de 10 registros, exportación e impresión controlada independiente vía `api/imprimir_reporte_espacios_api.pl` con barra `.no-print`.
  3. **Barra de Herramientas en Dos Niveles (`Opción 2: Nivel Contextual + Barra Operativa` en `.agenda-header-two-tier`)**:
     - **Nivel 1 (Cabecera Navy `.agenda-toolbar-tier1`)**: Mantiene fijo el contexto operativo de la sucursal (`Renta de Espacios Clínicos • X Habilitados`, descontando en tiempo real los espacios bloqueados) y aloja en primer plano de impacto visual el botón prioritario **`+ Reservar Espacio`** junto con el acceso a **`Configuración`**.
     - **Nivel 2 (Bandeja Operativa Blanca `.agenda-toolbar-tier2`)**: Estilizada con el estándar del **Tablero Financiero Ejecutivo** (botones cápsula/pill `.tier2-executive-select-btn`, bordes suaves con acento teal `rgba(25, 183, 165, 0.45)`, sombras de elevación `shadow-xs` / `shadow-2xs` y tipografía corporativa navy `#0A2A66`). Aloja la navegación temporal (`HOY`, cápsula `< FECHA >`, grupo de conmutación de vistas de calendario y el menú `Reportes & Export`) y los selectores directos (`Médicos (N)`, `Espacios (N)`, `Estados`).
      - **Arquitectura Anti-Atrapamiento de Menús Dropdown**:
        - Se eliminó cualquier transform CSS de animación (`animate__animated animate__fadeInDown`) del encabezado para evitar que se creen contextos de apilamiento cerrados que recorten elementos posicionados.
        - Se confirió gobernanza global con `position: relative !important; z-index: 1060 !important; overflow: visible !important;` tanto en `.agenda-header-two-tier` como en `.agenda-toolbar-tier1` y `.agenda-toolbar-tier2`.
        - Todos los disparadores de menú dropdown de la barra operativa utilizan posicionamiento estático de Bootstrap (`data-bs-display="static"`), asegurando que Popper no calcule límites erróneos contra contenedores con `overflow: hidden`, garantizando que los menús floten al 100% por encima del viewport (`#app-viewport`) con `z-index: 999999 !important;`, bordes teal sutiles (`border: 1.5px solid rgba(25, 183, 165, 0.35); border-radius: 14px;`) y sombra extendida sin quedar nunca atrapados o truncados.
- **Inventario Dinámico de Espacios desde Gestión de Sucursales (`views/manage_clinicas.pl`)**:
  1. Consume la configuración real de cada sede registrada en `dat/negocios.dat` y `dat/negocios_config.dat` (`CONSULTORIOS` y `QUIROFANOS`).
  2. Genera dinámicamente las unidades físicas seleccionables y filtrables (`Consultorio 1` hasta `Consultorio N`, y `Quirófano 1` hasta `Quirófano M` cuando la sucursal dispone de quirófanos). En renta de espacios físicos se omite el recurso `"Virtual"`.
- **Motor Anticolisión Bidireccional (Cross-Check Pacientes $\leftrightarrow$ Espacios)**:
  1. **Fórmula Canónica de Intersección Horaria**: Dos bloques $[Start_A, End_A)$ y $[Start_B, End_B)$ en la misma `fecha`, `sucursal` y `espacio` (normalizados mediante `normalizarTextoEspacio` / `normalizar_espacio_perl`) colisionan si y solo si:
     $$\text{Min}(Start_A) < \text{Min}(End_B) \quad \land \quad \text{Min}(End_A) > \text{Min}(Start_B)$$
  2. **Doble Fuente de Validación**:
     - Al crear o actualizar una reserva en `api/espacios_crud.pl`, el motor verifica que el espacio físico no esté ocupado en `dat/rentas_espacios.dat` (excluyendo estados `Cancelada` y `No realizada`) **Y** verifica simultáneamente en `dat/citas.dat` que no exista una consulta o cirugía de pacientes programada en ese mismo consultorio/quirófano y horario.
     - De forma recíproca, `api/citas_crud.pl` valida contra `dat/rentas_espacios.dat` para impedir que se agende una consulta médica en un consultorio o quirófano que ha sido reservado/bloqueado para renta externa a otro titular, o bien permite vincular las citas si corresponden al mismo médico arrendatario durante su bloque activo.
     - En las vistas de calendario, los bloques ocupados por la otra agenda se proyectan visualmente como franjas bloqueadas (`Ocupado por Consulta/Cirugía` o `Reservado en Renta de Espacio`) para ofrecer transparencia total al operador.
- **Ciclo de Vida CRUD de Reserva de Espacios y Estados Canónicos**:
  1. **Operaciones CRUD (`api/espacios_crud.pl`)**: Soporta `create`, `update`, `delete`, `get_events`, `get_recursos`, `get_form_metadata` y `cobrar_renta`.
  2. **Paleta Canónica de Estados de Reserva**:
     - `Reservada`: **Rojo oscuro** (`#991B1B`).
     - `Confirmada / Pagada`: **Amarillo** (`#EAB308`, texto contrastado `#1E293B` / `#854D0E`).
     - `En Uso`: **Verde** (`#059669`).
     - `Finalizada`: **Verde muy oscuro** (`#064E3B`).
     - `Ocupado (Pacientes)`: **Azul Health** (`#0284C7`).
     - `No realizada` / `Cancelada`: **Tachada** (`text-decoration: line-through`, tono slate `#64748B` — aplica auto-saneamiento al expirar sin uso).
  3. **Integración Financiera**: El cobro de una renta de espacio genera su recibo correspondiente en `dat/folios_recibos_privados.dat` y movimiento en `dat/estado_cuenta.dat`, preservando la integridad contable al centavo.
  4. **Entrada Híbrida con Autocomplete de Arrendatarios (`#f_paciente` / `#dropdown_autocomplete_medicos`)**: En el modal `#modalCita` de `views/agenda_espacios.pl`, el campo *"Nombre del Médico / Arrendatario"* opera de forma híbrida: permite escribir libremente el nombre de cualquier arrendatario externo o filtrar/seleccionar en tiempo real de la lista de médicos dados de alta como colaboradores activos en la organización (`window.medicosActivosList`), mostrando su rol quirúrgico y sincronizando automáticamente el selector `#f_medico_select`.
  5. **Slider Interactivo de Duración del Bloque de Renta y UX para "Hasta el Cierre (Resto)" (`#slider_duracion_renta`)**:
     - Se incorpora un control deslizante táctil (`input[type="range"]`) graduado en bloques de 30 minutos (desde 30 min hasta 8 hrs y tope derecho *"Hasta el Cierre"*), sincronizado bidireccionalmente con las píldoras rápidas (`1h`, `2h`, `4h (Turno)`, `HASTA CIERRE`, `DÍA COMPLETO`) y el indicador dinámico `#lbl_slider_duracion_badge`.
     - Al elegir la modalidad **Hasta Cierre (`rest`)** o deslizar el slider al extremo derecho, los botones de horario muestran de forma explícita la hora de inicio, la hora exacta de cierre de la sucursal y las horas efectivas que comprende el bloque (ej. `14:00 ➔ 23:59 (10h hasta cierre)`), recalculando en tiempo real el bloqueo horario en amarillo avena.
  6. **Cerrojo Anticolisión Temporal y Omisión de Bloques Pasados en Modal**:
     - Tanto el frontend (`js/agenda_espacios_spa.js`) como el backend (`validar_no_pasado` en `api/espacios_crud.pl`) bloquean cualquier intento de crear o mover una reserva hacia una fecha u hora anterior al momento actual.
     - **Alineación de Zona Horaria Local (`America/Mexico_City`)**: El backend implementa `obtener_ahora_local` mediante `DateTime` con fallback a UTC-6, eliminando falsos positivos causados por discrepancias con el reloj UTC del servidor web.
     - **Criterio de Evaluación de Bloques en Curso**: La regla de anticolisión temporal valida estrictamente que el horario solicitado no sea menor al actual (`$hf <= $hora_now`); los bloques futuros y en desarrollo son plenamente operativos.
     - En el modal **RESERVA DE ESPACIO / NUEVO ARRENDAMIENTO** (`renderSlots`), los recuadros de horario anteriores a la hora actual (`isP && !isCurrentSlot`) **no se renderizan** en la cuadrícula `#slots-container`, mostrando únicamente los horarios futuros disponibles a partir de la hora actual.
  7. **Modal "Configuración de Agenda & Disponibilidad de Sede" (`#modalAjustes` / `.modal-apertura-premium`)**:
     - **Arquitectura Visual (Bootstrap 5.3 + Diamond Suite)**: Distribución en **2 columnas en desktop (col-lg-6) y 1 columna en resoluciones móviles (< 992px)**, con escala nativa calibrada a **75% de zoom (zoom: 0.75)** para garantizar visualización íntegra sin cortes ni scroll forzado en pantallas de laptops y tablets.
     - **Cabecera Contextual**: Ícono insignia `.icon-header-badge`, título de sede, badge `.badge-pill-teal` de *Parámetros de Sede* y subtítulo orientativo.
     - **Sede Activa en Exclusiva**: Tarjeta `.field-card` con indicador hospitalario, nombre dinámico de la sede física activa en la sesión y badge verde `Activa` (con campo oculto para sincronización automática).
     - **Días Hábiles en Píldoras Interactivas (`.btn-day-pill`)**: 7 selectores táctiles verticales (Lun a Dom) con micro-dot luminoso y badge de conteo en tiempo real (*"X Días Activos"*).
     - **Sincronización Dual de Intervalos**: Grupo segmentado de botones (`15 min`, `30 min`, `60 min`) acoplado bidireccionalmente al control deslizante `range` y badge informativo.
     - **Tarjetas Semánticas de Espacios Físicos (`.space-item-card`)**: Estado visual diferenciado para Consultorios libres (`Libre`), Quirófanos (`Quirúrgico`) y unidades bloqueadas (`is-blocked` con badge rojo de candado `Bloqueado`), con botones rápidos de `Marcar todos` y `Desmarcar`.
     - **Días Inhábiles y Mantenimiento Dinámicos**: Selector de fecha con categoría (*Mantenimiento*, *Feriado Oficial*, *Fumigación*) y renderizado en nube de tags (`.date-tag-amber` / `.date-tag-rose`) removibles.
  8. **Sincronización de Espacios Bloqueados con la Barra de Herramientas (`views/agenda_espacios.pl` & `js/agenda_espacios_spa.js`)**:
     - **Reflejo Visual Inmediato en Toolbar**: En el dropdown de Espacios Físicos (`#lista_checkboxes_recursos`), cada consultorio o quirófano bloqueado en configuración muestra su icono de candado rojo, texto contrastado y badge semántico `<span class="badge text-danger-emphasis bg-danger-subtle border border-danger-subtle">Bloqueado</span>` sobre fondo resaltado, distinguiéndose claramente de las unidades `Habilitado` o `Quirúrgico`.
     - **Acción Rápida 'Solo habilitados'**: Se incorpora en la cabecera del selector el botón `Solo habilitados` (`window.seleccionarSoloHabilitados()`) para marcar con un solo clic exclusivamente los espacios físicos operativos, facilitando una visualización limpia sin consultorios fuera de servicio.
     - **Sincronización de Contadores**: El botón de la barra operativa (`#filtro_recurso_btn_label`) y el badge del Nivel 1 (`#lbl_header_espacios_habilitados`) reflejan la proporción exacta en tiempo real (ej. `Espacios (8 Hab • 2 Bloq)` y `8 Habilitados • 2 Bloqueados`).
     - **Reactividad al Guardar sin Refresh**: Al guardar los cambios en `#modalAjustes` (`guardarAjustes()`), el sistema actualiza de forma reactiva `agendaConfig.espacios_bloqueados_list`, re-popula `#lista_checkboxes_recursos` y refresca la cuadrícula diaria sin requerir recargar el navegador.
  10. **Línea de Tiempo en Vivo (Timeline Live) y Elementos UX en Vista Diaria (`views/agenda_espacios.pl`, `views/agenda_main.pl`, `js/agenda_espacios_spa.js`, `js/agenda_spa_new.js`, `css/ospulso_master_v2.css`)**:
     - **Línea Roja en Vivo (#FF0000) con Halo Luminoso**: Se proyecta sobre la cuadrícula diaria una línea de 2px de grosor en rojo vivo `#FF0000` con halo resplandeciente (`box-shadow: 0 0 8px rgba(255,0,0,0.85), 0 0 18px rgba(255,0,0,0.45)`), posicionada en `z-index: 22` con `pointer-events: none` para no interferir en la interacción y clics de las tarjetas y celdas subyacentes.
     - **Cálculo de Posición Matemática Vertical**:
       $$\text{posición} = \text{tbody.offsetTop} + \left(\frac{\text{minutos\_transcurridos}}{\text{minutos\_totales\_jornada}}\right) \times \text{tbody.offsetHeight}$$
       donde $\text{minutos\_transcurridos} = (\text{hora} \times 60 + \text{minuto} + \text{segundo}/60) - \text{inicio\_jornada}$. Se actualiza automáticamente cada 15 segundos y al redimensionar la ventana, con transición suave (`transition: top 0.4s ease`).
     - **Visibilidad Inteligente por Fecha**: La línea y el marcador del mini-mapa se activan exclusivamente cuando la fecha visualizada corresponde al día de hoy (`selectedDate === today`). Al navegar a días pasados o futuros, la línea se oculta automáticamente.
     - **Etiqueta Flotante de Hora y Próximo Evento**:
       - En la columna horaria izquierda (`time-col`), un pill rojo resplandeciente (`.timeline-live-time-pill`) muestra la hora exacta (ej. `14:12`) junto a un punto blanco con animación de pulso (`@keyframes pulse-live-dot`).
       - Flotando sobre la línea, el badge contextual (`.timeline-live-next-badge`) detecta en tiempo real si hay una cita en curso (`En curso: [Título] (restan X min)`), o la próxima cita programada (`Próximo: [Título] a las HH:MM (en X min)`), o bien notifica `Sin más eventos pendientes hoy`.
     - **Mini-Mapa del Día con Scrubber Interactivo (`.timeline-day-minimap`)**:
       - Situado en la parte superior de la tarjeta matricial, muestra el rango de apertura y cierre (`08:00 - 20:00`), un reloj digital sincronizado, y una barra de progreso que sombrea el tiempo transcurrido (`.minimap-past-fill`).
       - Proyecta los bloques de eventos del día (`.minimap-event-block`) y un marcador circular rojo pulsante (`.minimap-marker`) en la posición actual.
       - Permite navegación por clic: al hacer clic en cualquier punto de la barra del mini-mapa, la matriz realiza un scroll suave inmediato hacia esa hora del día.
     - **Botón "Ir a Ahora" (Snap-To-Now)**: Disponible tanto en la barra de herramientas principal (`#btn-snap-now-toolbar`) como en la cabecera del mini-mapa (`.btn-timeline-now`). Al accionarse, si el usuario está en otra fecha vuelve automáticamente al día de hoy (`goToday()`) y centra la pantalla suavemente sobre la línea roja de tiempo actual con un destello de confirmación.
     - **Progreso en Tiempo Real de Citas en Curso (`.apt-progress-bar`)**: Las citas que se están llevando a cabo en el instante actual exhiben una barra de progreso inferior animada con degradado verde esmeralda que indica el porcentaje transcurrido del bloque reservado y un micro-badge `En curso (X%)`.
     - **Pulso de Atención para Citas Inminentes (`.apt-imminent-pulse`)**: Cualquier cita o reserva cuyo inicio esté programado dentro de los próximos 15 minutos recibe una animación de respiración luminosa ámbar/oro para alertar al equipo médico y de recepción antes de la llegada del paciente o arrendatario.
     - **Gradiente Dinámico Pasado vs Futuro**: Las franjas horarias previas al momento actual adoptan la clase `.slot-past-dynamic` con tonalidad atenuada, mientras que el slot activo resalta sutilmente con `.slot-current-dynamic`, generando un contraste claro e intuitivo entre lo ya acontecido y la jornada por delante.
     - **Diseño Responsivo y Modo Oscuro**: Totalmente adaptado para pantallas móviles y de escritorio, optimizado para alto contraste y esquemas oscuros.

   11. **Paridad Total y Homogeneización de Celdas de Días Adyacentes en Vista Mensual y Barra Operativa (`views/agenda_espacios.pl`, `views/agenda_main.pl`, `js/agenda_espacios_spa.js`, `js/agenda_spa_new.js`, `css/ospulso_master_v2.css`)**:
      - **Eliminación Total de Bloques Grises Vacíos**: Se sustituyen los contenedores opacos y deshabilitados por celdas reales y plenamente operativas para los días del mes anterior (hasta completar el offset inicial fd) y los días del mes posterior (hasta cerrar la cuadrícula semanal de 7 columnas).
      - **Identidad Visual Distintiva (.calendar-cell-other-month)**: Las celdas de días pertenecientes a meses adyacentes aplican un fondo sutilmente tramado (`background-image: radial-gradient(#cbd5e1 0.75px, transparent 0.75px)` con `background-size: 8px 8px`), número de día en tono pizarra atenuado (`.other-month-day-num`), badge con el nombre abreviado del mes (`.other-month-badge`, ej. `oct`, `dic`) y borde hover teal interactivo (`outline: 2px dashed #0d9488`).
      - **Paridad Operativa y Funcional al 100%**:
        - *Renderizado de Citas*: Se visualizan todas las citas o reservas programadas en esos días con sus respectivos colores de estado, etiquetas horarias e iconos de acción.
        - *Reserva / Agendamiento Directo*: Al hacer clic sobre cualquier día adyacente (`handleSlotClick(event, iso)`), se abre el modal de agendamiento precargando automáticamente la fecha exacta seleccionada.
        - *Drag and Drop*: Soporte nativo para soltar citas (`dropS(event, iso)`) entre días del mes en curso y días de meses colindantes.
        - *Navegación al Día*: Clic en el badge de citas o días para saltar directamente a la vista diaria (`goDay(iso)`).
      - **Sincronización en Mini-Calendario Lateral y Vista Móvil**:
        - En el mini-calendario lateral (`renderSideCalendar`), los días adyacentes muestran sus números en tono tenue y permiten navegación directa con clic.
        - En la vista móvil compacta (`renderMobileMiniGrid`), se incorporan las celdas `.mini-grid-day.other-month` con soporte táctil, indicador de festivos y conteo de citas.
      - **Homogeneización de la Barra de Herramientas y Modales entre Agendas**:
        - Se estandariza el menú desplegable compacto `Reportes & Export` (`#dropdownReportesExport`) en `views/agenda_main.pl` idéntico a `views/agenda_espacios.pl`, consolidando los reportes Diario, Semanal, Mensual e Impresión Oficial en un solo componente elegante que ahorra más de 150px horizontales.
        - Se calibra el modal de ajustes de horarios y jornada (`#modalAjustes .modal-dialog`) con `style="zoom: 0.75;"` en ambas agendas, asegurando una visualización impecable sin desbordamientos en cualquier resolución de pantalla.
        - **Arquitectura de Barra de Herramientas en 2 Filas (Two-Tier Toolbar)**: Se refactoriza `views/agenda_main.pl` adoptando la estructura de dos niveles (`.agenda-header-two-tier`):
          - *Nivel 1 (Cabecera Navy Contextual)*: Muestra el título del módulo (`Agenda Médica & Pacientes`), el contador dinámico de citas (`#lbl_header_citas_activas`), el botón de acción principal (`+ Nueva Cita` con `.btn-tier1-reservar`) y acceso rápido a ajustes (`.btn-tier1-config`).
          - *Nivel 2 (Bandeja Operativa Blanca)*: Organiza la navegación temporal (`HOY`, botón `Ahora` con timeline live, selector de fechas), conmutadores de vistas (`Día`, `Semana`, `Mes`), el menú compacto `Reportes & Export`, y los selectores directos ejecutivos (`.tier2-executive-select-btn` para Médicos, Espacios, Estados y alternador de minicalendario lateral).
        - **Modal de Configuración y Ajustes Operativos Premium (`#modalAjustes` en `views/agenda_main.pl` y `js/agenda_spa_new.js`)**:
          - Se refactoriza la estructura y estilos adoptando la clase `.modal-apertura-premium`, cabecera con `.modal-top-bar`, `.icon-header-badge` y píldora descriptiva `.badge-pill-teal`.
          - *Arquitectura en 2 Columnas*: Columna izquierda para Jornada (Apertura/Cierre con `.field-card`), Días Hábiles en píldoras interactivas táctiles (`.btn-day-pill` con micro-dot luminoso y badge de conteo `#badgeDiasActivos`), y Continuidad con interruptor para omitir horario de comida (`#recesoFields`). Columna derecha con selector dual de intervalo (botones segmentados de 15, 30, 45, 60 min + slider interactivo), límite de cancelación para pacientes y gestión dinámica de fechas inhábiles con nube de tags ámbar (`.date-tag-amber`) y selector de motivos (Feriado, Vacaciones, Mantenimiento).
          - *Pie de Modal Blindado*: Muestra el disclaimer de la Norma Oficial Mexicana NOM-004 junto a los botones de acción estándar (`Cancelar` y botón primario `.btn-osp-navy`).
    12. **Homogeneización del Modal de Gestión de Citas con Slider de Duración Estimada (`#modalCita` en `views/agenda_main.pl` y `js/agenda_spa_new.js`)**:
       - **Paridad de Diseño y Estilos con Reserva de Espacios (`views/agenda_espacios.pl`)**: Se refactoriza el modal `#modalCita` adoptando el diseño de dos columnas, proporciones áureas (7 cols izquierda / 5 cols derecha) y paleta clínica Teal/Navy (`.modal-diamond`, `.modal-xl`).
       - **Panel Izquierdo (Ficha Clínica de la Cita)**:
         - *Fila 1*: Búsqueda predictiva de Paciente con lupa teal interactiva (`#f_paciente`, `#f_id_paciente`) y selector de Fecha de Cita (`#f_fecha`).
         - *Fila 2*: Motivo/Especialidad (`#f_motivo`) y Profesional Asignado (`#f_medico_select`, `$html_medicos`).
         - *Fila 3*: Sucursal/Sede Física (`#f_sucursal`) y Consultorio Asignado (`#f_consultorio`).
         - *Fila 4*: Estado de la Cita (`#f_estado` sincronizado con `catalogo_estados_citas.dat`) y Prioridad (`#f_prioridad`).
         - *Fila 5*: Color identificador del bloque (`#f_color`) en tarjeta blanca con borde suave y picker estilizado.
         - *Badge de Pago*: Leyenda institucional de Consulta Pagada en Recepción (`#leyenda-cita-pagada`).
       - **Panel Derecho (Duración Estimada Táctil & Anticolisión)**:
         - *Cabecera con Badge Activo*: Etiqueta con icono de slider teal y badge navy superior (`#lbl_slider_duracion_badge`) que refleja dinámicamente la duración en tiempo real (ej. `30 min`, `1 hr (60 min)`, `Día Completo`).
         - *Slider Táctil de Duración (`#slider_duracion_renta` / `#slider_duracion_cita`)*: Control deslizante con escala de 15m a 240m (4h), marcas visuales inferiores (`15m`, `30m`, `1h`, `2h`, `Resto / Cierre`) y enlace bidireccional reactivo (`window.onDuracionSliderChange`).
         - *Píldoras de Acceso Rápido (`#btn-group-duracion`)*: Botones segmentados premium (15m, 30m, 45m, 1h, 1h 30m, 2h, HASTA CIERRE, DÍA COMPLETO) que activan el estilo activo con borde ámbar suave `.dur-avena-active`.
         - *Bloqueo de Horario Estimado (`#bloqueo-horario-avena`)*: Tarjeta suave en amarillo avena que muestra el intervalo exacto bloqueado (`#bloqueo-horario-rango`, ej. `09:30 - 10:00 hrs (30 min)`) y el detalle informativo.
         - *Cuadrícula de Horarios Anticolisión (`#slots-container`)*: Lista de slots sincronizada con la jornada clínica y validación estricta de solapamientos con citas médicas y reservas de espacios físicos.
       - **Footer Estandarizado**: Botón Eliminar (`#btn-del-cita`) a la izquierda, y en la derecha: Cancelar, Cobrar en Recepción (`#btn-cobrar-recepcion`), Tomar Cita (`#btn-tomar-cita` con icono de verificación esmeralda) y Guardar Cita (`saveCita()` con `.btn-teal-primary`).

### 2.10 CRM Ventas, Biblioteca "Deck Comercial" y Wizard Multi-Skill (`views/crm_ventas.pl`, `api/decks_comerciales_api.pl`, `js/deck_wizard_engine.js`, `docs/decks_comerciales/`)
- **Propósito**: Centralizar la creación al vuelo, consulta, previsualización, descarga, guiones de prospección y eliminación auditada de presentaciones comerciales (`.pdf` + `.html`) basadas en los 3 playbooks (`venta-ospulso-basico`, `venta-ospulso-intermedio`, `venta-ospulso-avanzado`) dentro del entorno operativo de la Fuerza de Ventas.
- **Navegación RBAC (`utils/sub_sidebar.pl`)**: Dentro del acordeón **Ventas**, tanto `Ejecutivo Ventas` como `Administrador Global` visualizan la opción **Deck Comercial** (`views/crm_ventas.pl?seccion=deck_comercial`), manteniendo marcado el estado activo (`pagina_actual => 'deck_comercial'`).
- **Aislamiento Perimetral Zero-Trust (`docs/decks_comerciales/.htaccess`)**:
  - La carpeta `docs/decks_comerciales/` almacena exclusivamente materiales comerciales (`.pdf`, `.html` y sidecars `.guiones.json`) separados de los documentos legales/técnicos de `docs/` (como `INDAUTOR` y `LFDA`).
  - Su directiva `.htaccess` (`Require all denied`) impide acceso HTTP directo anónimo por URL.
- **Proxy Autenticado RBAC CRUD y Log de Movimientos (`api/decks_comerciales_api.pl`)**:
  - Valida sesión activa (`check_session()`), rol autorizado (`Ejecutivo Ventas` o `Administrador Global`) y permiso híbrido granular `tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', $accion_crud, $id_usuario)` (`R` lectura, `C` creación, `D` eliminación).
  - `action=list`: lista archivos regulares `.pdf` y `.html` en `docs/decks_comerciales/` con inferencia automática de nivel (`Básico`, `Intermedio`, `Avanzado`, `General`), detección de par `PDF+HTML`, presencia de guiones, tamaño y fecha de modificación.
  - `action=create` (`POST`, permiso `C`): recibe y valida el paquete completo generado por el Wizard (**ambos: `.html` portable sin `<script>` + `.pdf` validado con firma binaria `%PDF-`** + `.guiones.json`), persiste atómicamente con `flock` y registra `CREAR` en el log de auditoría.
  - `action=delete` (`POST`, permiso `D`): elimina de forma atómica el **paquete completo asociado** (`<base>.pdf`, `<base>.html` y `<base>.guiones.json`) con blindaje anti *Path Traversal* y registra `ELIMINAR` en el log de auditoría.
  - `action=scripts` (`GET`, permiso `R`): recupera los guiones guardados de Correo Anti-SPAM y WhatsApp para un deck específico (con fallback contextual automático para decks heredados).
  - `action=log` / `action=log_view` (`GET`, permiso `R`): expone la bitácora de movimientos (`dat/decks_comerciales_movimientos.log`) tanto en modal dentro de `crm_ventas.pl` como mediante liga directa HTML/TXT.
  - `action=view&file=...` y `action=download&file=...`: aplican whitelist `^[A-Za-z0-9._-]+\.(?:pdf|html)$` + `basename` y entregan el documento con `X-Content-Type-Options: nosniff`.
- **Wizard Multi-Skill y Guiones en Lista (`js/deck_wizard_engine.js`, `js/doc_wysiwyg_pdf.js`)**:
  - El botón **Wizard** despliega un asistente paso a paso con las opciones seleccionables de los 3 skills (`venta-ospulso-basico`, `venta-ospulso-intermedio`, `venta-ospulso-avanzado`) y compila ambos archivos (`HTML` con `../img/...` + `PDF` Carta Horizontal vía `OSpulsoWysiwygPdf.buildMultiSheetLetterPdf(..., { orientation: 'landscape' })`) sin requerir binarios externos en servidor.
  - Al finalizar el Wizard y desde el botón **Guiones** de cada tarjeta en la lista (`#modalGuionesDeck`), se muestran en `<textarea>` las 2 opciones (**Correo Electrónico Anti-SPAM** y **WhatsApp**) con botón **Copiar al portapapeles** y enlace directo **Enviar a WhatsApp** (`https://wa.me/...`).
- **Interfaz Homologada con `views/pacientes.pl` y Herencia Única (`views/crm_ventas.pl`, `css/ospulso_master_v2.css`)**:
  - Tanto la vista **CRM Ventas (Organizaciones)** como **Deck Comercial** adoptan la arquitectura **Hero 3-Tier** (`.crm-header-three-tier`: Nivel 1 cabecera Navy con acciones `.btn-tier1-reservar`/`.btn-tier1-config`, Nivel 2 bandeja blanca con píldoras segmentadas con contadores `.pill-count`, menú **Exportar** DataTables y buscador `.tier2-search-pill`, Nivel 3 franja ejecutiva KPI `.agenda-toolbar-tier3` con accesos rápidos).
  - Las tablas (`#tablaOrganizaciones`, `#tablaOrganizacionesInactivas` y `#tablaDecksComerciales`) operan bajo `.crm-table-card` + `.table-diamond` con `data-label` para transformación móvil, botones compactos `.crm-act-btn` y exportación DataTables (Copiar, Excel, PDF, Imprimir).
  - El **Configurador SaaS** (`#contenedorFormularioSaaS`) emplea secciones agrupadas `.crm-form-section` con controles `.form-label-compact` / `.form-control-compact`, y los 3 modales (`#modalWizardDeck`, `#modalGuionesDeck`, `#modalLogDecks`) siguen `.modal-diamond.crm-modal-diamond` aislados en `document.body`.
  - Todos los estilos residen en la hoja mandante (`css/ospulso_master_v2.css` + `css/sdm_mobile_standards.css`), con cero etiquetas `<style>` inline en `.pl` y cumplimiento estricto de `perl-cgi-rendering`.
