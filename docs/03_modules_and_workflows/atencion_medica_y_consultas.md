# Flujo Global de Atención Médica y Consultas SOAP Polimórficas

## 1. Pipeline Unificado de Atención Médica

```mermaid
graph LR
    Paso0["0. Registro Paciente<br/>(views/crud_paciente.pl)"] --> Paso1["1. Agenda / Cita<br/>(views/agenda_main.pl)"]
    Paso1 --> Paso2["2. Expediente & SOAP<br/>(views/render_consultas.pl)"]
    Paso2 --> Paso3["3. Auxiliares / Receta<br/>(views/render_visor_medico.pl)"]
    Paso3 --> Paso4["4. Caja & Recibo<br/>(views/generar_recibo.pl)"]
```

---

## 2. Descripción de las Etapas de Atención

1. **Recepción y Registro**: Alta de datos de identificación, cálculo automático de edad y apertura de expediente.
2. **Agendamiento**: Asignación de turno, horario, especialidad y médico tratante.
3. **Atención Médica SOAP**: Registro de signos vitales, exploración física y nota clínica.
4. **Auxiliares y Medicamentos**: Emisión de recetas y consulta PACS de laboratorio/imagenología.
5. **Cierre y Caja**: Emisión del recibo de cobro en ventanilla en **Caja Rápida**.

---

## 3. Las 3 Reglas de Oro de Arquitectura SOAP Polimórfica

1. **Contrato de Datos JSON SOAP Canónico**:
   Toda consulta clínica privada debe serializarse en `dat/consultas_clinicas.dat` bajo las 4 llaves principales:
   - **`subjective`**: Anamnesis, motivo de consulta y padecimiento actual.
   - **`objective`**: Signos vitales universales (`TA`, `FC`, `FR`, `Temp`, `Peso`, `Talla`, `IMC`, `SpO2`) y subformulario del especialista (`soap.objective.especialidad_data`).
   - **`assessment`**: Diagnóstico principal CIE-10, diagnósticos secundarios e impresión clínica.
   - **`plan`**: Plan terapéutico, indicaciones, prescripciones y órdenes auxiliares.
2. **Core Pipeline Único (80% compartido)**:
   Existe un solo wizard principal (`render_consultas_privado.pl`). Está **estrictamente prohibido duplicar vistas por especialidad** (no crear `consulta_pediatria.pl` ni `consulta_ginecologia.pl`).
3. **Subformularios Desacoplados (Plugin Slot 20% dinámico)**:
   Los componentes por especialidad residen en `views/partials/consultas/` o `views/partials/especialidades/`. Si una especialidad aún no cuenta con subformulario nativo, se renderiza el Módulo Fallback Universal con signos vitales.

---

## 4. Innovaciones Técnicas y Mecanismos de Control

### 4.1 Restricción Estricta de Consulta Única Activa por Médico, Citas Espontáneas y Estado "Consulta en proceso"
- **Bloqueo Inviolable de Sesión Concurrente**: Un médico tratante tiene estrictamente prohibido mantener 2 o más consultas abiertas en paralelo.
  - Al acceder a `render_consultas_privado.pl`, el sistema analiza `citas.dat`. Si el facultativo cuenta con una consulta en estado `Consulta en proceso` o `En consulta`, la navegación se intercepta con una alerta modal SweetAlert2 que exige concluir y cerrar la consulta activa antes de iniciar otra.
  - **Detección y Sincronización de Citas Espontáneas (Walk-in / Sin Cita Previa)**:
    - Si el médico accede de manera directa (por ejemplo, desde el expediente o directorio sin `id_cita`), el backend verifica primero si el paciente ya tenía una cita programada para hoy o si ya se encontraba en sesión activa con dicho paciente (evitando alertas duplicadas en recargas `F5`).
    - Si no existe cita previa, el backend genera automáticamente un registro formal completo de 16 columnas en `citas.dat` con estado **`Consulta en proceso`**, color clínico `#059669`, hora de inicio actual y proyección a +30 minutos.
    - Se actualiza la URL del cliente de forma transparente (`history.replaceState`) inyectando `id_cita`, lo que asegura trazabilidad total, persistencia de borradores y cuadre en la agenda.
  - **Reflejo Inmediato en la Agenda (`agenda_main.pl` / `js/agenda_spa_new.js`)**:
    - La cita se marca en el grid y timeline bajo el estado **`Consulta en proceso`** con badge verde clínico (`#059669` / `bg-teal text-white`).
    - Se habilita el botón de acción directa **`Ir a Consulta en Proceso ▶`** para acceder o retomar la sesión.
    - La cita queda protegida contra drag-and-drop, eliminación accidental y contra la regla de vencimiento (`auto_actualizar_citas_vencidas`), impidiendo que sea marcada erróneamente como `No realizada` si la atención excede el tiempo estimado.
- **Aislamiento Estricto de Borradores (Anti-Herencia de Datos)**:
  - Los borradores en `dat/consulta_draft.dat` se indexan y filtran de manera estricta por `id_paciente` e `id_cita`. Nunca se cargan datos de consultas o citas pasadas.
  - Al iniciar una nueva consulta, el formulario se inicializa con `autocomplete="off"` y se ejecuta una purga preventiva en el DOM que limpia todos los campos de texto, signos vitales, textareas y vacía los carritos de medicamentos y caja en memoria.
  - Al concluir la consulta en `api/cerrar_consulta_privado.pl`, la cita pasa inmutablemente a `Atendida`, se elimina cualquier borrador asociado y se resetea el estado del formulario liberando el cerrojo del médico.

### 4.2 Trazabilidad de Consulta en Proceso en Expediente y Directorio
- En `render_expediente_clinico.pl`, cuando una cita está `Consulta en proceso` o `En consulta`, el botón del timeline y hub clínico cambia a **`Continuar con la consulta ▶`** (`btn-info text-white`).
- En el modal resumen del directorio de pacientes (`pacientes.pl`), se despliega el badge **`Consulta en proceso`** con enlace directo a la sesión activa.

### 4.3 Grid Responsivo de 4 Columnas
- En `step_registro_privado.pl`, los formularios se estructuran bajo `col-12 col-md-3` (4 columnas simétricas en escritorio/tablet y 1 columna en móvil).

### 4.4 Trazabilidad de Tratamientos Abiertos y Cargos Directos
- **Seguimiento Activo**: Si el paciente posee un tratamiento abierto en `dat/tratamientos.dat`, el Paso 0 inyecta automáticamente el `id_tratamiento` bloqueando el tipo a *Seguimiento* y calculando el balance histórico en `estado_cuenta.dat`.
- **Cargos Directos (`modalCargoConsultas`)**: Permite agregar servicios/medicamentos adicionales durante la consulta en memoria. Al confirmar, serializa en `caja_items_json` para que `cerrar_consulta_privado.pl` genere o anexe los cargos a la orden de servicio.

### 4.5 Solución al Conflicto de Apilamiento (Backdrop Trap)
- Modales anidados (`modalCargoConsultas`, `modalCita`) ejecutan `document.body.appendChild(modalEl)` al abrirse para renderizarse fuera del contenedor del wizard y evitar quedar atrapados tras el telón oscuro de Bootstrap (`.modal-backdrop`).

### 4.6 Hub PACS e Integración de Estudios Complementarios
- En `step_estudios.pl`, se consulta `dat/estudios.dat` por paciente. Muestra miniaturas de previsualización (`.jpg`, `.png`), enlace directo al Visor DICOM (`render_visor_medico.pl`) y switch de asignación para concatenar la descripción del estudio en las notas del informe.

### 4.7 Sincronización Temporal al Momento Real y Trazabilidad de Citas
- **Principio de Veracidad y Cronología Real (NOM-004-SSA3)**: Al tomar una cita médica desde la agenda (sea una cita extemporánea del pasado, del presente o reagendada), el sistema asume que el acto médico ocurre en tiempo presente. En consecuencia, el wizard clínico (`render_consultas_privado.pl` y `render_consultas.pl`) sincroniza automáticamente `fecha_consulta` y `hora_consulta` al día y hora actuales (`$hoy_fecha`, `$hoy_hora`), proyectando la hora de término calculada.
- **Sincronización en `dat/citas.dat`**: La cita actualiza su fecha (`col 3`) y hora de inicio (`col 4`) al momento real de atención, fijando su estado en `En consulta`.
- **Bitácora de Trazabilidad en Notas**: Para no perder el registro de la programación original, el sistema concatena automáticamente una marca de auditoría en el campo de notas (`col 7`): `[Atencion: YYYY-MM-DD HH:MM (Prog. original: YYYY-MM-DD HH:MM)]`.
- **Cierre Integral y Cuadre de Caja**: Al finalizar la consulta en `api/cerrar_consulta_privado.pl` o `api/cerrar_consulta.pl`, la cita se sella de forma inmutable como `Atendida` en la fecha real, cuadrando al 100% con los recibos de caja, recetas médicas y consentimientos informados emitidos en esa misma jornada.

### 4.8 Integración de Odontogramas Clínicos y Rayos X (PACS) en Consulta y Detalle
- **Paso 3 Exploración Física (`step_exploracion.pl`)**: Integra la tabla interactiva `#tablaConsultaOdontogramas` (con 6 columnas: `Asignar`, `Preview`, `Fecha`, `Estado`, `Descripción / Alias` y `Acciones`), permitiendo seleccionar y anexar hallazgos odontológicos previos directamente en el campo de texto de hallazgos mediante un toggle switch reactivo (`toggleOdontoToExploracion`).
- **Jerarquización en Odontología y Retiro de Subformulario Legacy**: Para la especialidad Odontología (`$is_odontologia`), se retiró el antiguo subformulario de 6 botones y su script desactualizado (`odontograma_spa.js`). La tabla de Odontogramas Clínicos Disponibles asume el rol protagónico en la exploración objetiva, acompañada del botón de acción rápida **`+ Nuevo Odontograma`** (enlazado directamente al Visor Odontograma Pro `views/render_visor_odontograma.pl`) y el botón **`Evolución`** para generar nuevas versiones clínicas preservando el diagnóstico base.
- **Segregación Polimórfica en Especialidades No Odontológicas**: Para especialidades distintas a odontología, se mantiene el encabezado "Exploración Dirigida por Especialidad" con su slot modular desacoplado (`#especialidad-subformulario-container`), evitando desplegar tablas o advertencias odontológicas innecesarias.
- **Persistencia Multi-Selección (`api/cerrar_consulta_privado.pl` y `api/cerrar_consulta.pl`)**: Almacenamiento dinámico como `ARRAY` o escalar para `odonto_estudios_seleccionados` y `pacs_estudios_seleccionados` dentro del payload JSON en `dat/consultas_clinicas.dat`.
- **Despliegue Dinámico en `views/consulta_detalles.pl`**: Si se asignaron odontogramas o estudios de rayos X / PACS durante la consulta (detectados por ID en payload o por marcas canónicas en el texto clínico), se renderizan bloques visuales estructurados dentro de la tarjeta Bento de **Exploración Física (Paso 3)** con miniaturas, badges de estado/modalidad, desglose de piezas/presupuesto y enlaces directos a sus visores especializados (`render_visor_odontograma.pl` y `render_visor_medico.pl`).

### 4.9 Evolución Clínica, Inyección en Caja y Finalización de Odontogramas (Especialidad Odontología)
- **Clonación Atómica para Evolución Clínica ("Antes y Después")**: En el Paso 3 (`step_exploracion.pl`), si el médico tratante es de especialidad Odontología (`$is_odontologia`), la tabla de odontogramas expone el botón de acción **`Evolución`** (`crearEvolucionOdonto`). Al pulsarlo, `api/odontograma_api.pl?accion=clone` duplica de forma profunda el estado de piezas, superficies y periodontograma bajo el alias `Evolución - DD/MM/YYYY HH:MM` con estado `En Proceso`. Esto permite al odontólogo documentar los procedimientos y tratamientos efectuados en la sesión sin corromper el diagnóstico basal inicial.
- **Inyección Automática a Conceptos a Cobrar (Paso 6 `step_caja_privado.pl`)**: Cuando la consulta corresponde a Odontología, se despliega el banner `#caja-odonto-banner` que detecta el odontograma asignado en el Paso 3. A través de `api/odontograma_api.pl?accion=get_treatments`, desglosa los tratamientos presupuestados y los inyecta en el carrito de cargos (`carritoConsulta` y `caja_items_json`), recalculando en tiempo real los totales, abonos y destino del tratamiento.
- **Sello y Finalización Automática de Odontograma (`api/cerrar_consulta_privado.pl`)**: Al finalizar y cerrar la consulta, el backend evalúa el switch `odonto_finalizar_al_cerrar` o la especialidad odontológica, actualizando concurrentemente con `flock` el odontograma asignado a estado `Finalizado` con timestamp tanto en `dat/odontogramas/paciente_[id].json` como en `dat/odontogramas.dat`.

### 4.10 Módulo Universal de Dictado Clínico por Voz (Speech-to-Text) y Limpieza de Campos
- **Despliegue Integral en el Pipeline Clínico SOAP**:
  - **Paso 1 Ficha y Registro (`step_registro_privado.pl`)**: Toolbar en `textarea[name="motivo"]` (**Motivo Principal de Consulta**).
  - **Paso 2 Anamnesis (`step_anamnesis.pl`)**: Toolbars en `textarea[name="evolucion"]` (**Evolución y Síntomas**), `textarea[name="antecedentes_patologicos"]` (**Patológicos**) y `textarea[name="alergias"]` (**Alergias**).
  - **Paso 3 Exploración Física (`step_exploracion.pl`)**: Toolbar en `textarea[name="exploracion_hallazgos"]` (**Hallazgos Clínicos**).
  - **Paso 4 Auxiliares y Estudios (`step_estudios.pl`)**: Toolbar en `textarea[name="resultados_estudios"]` (**Resultados e Interpretación de Estudios**).
  - **Paso 5 Evaluación SOAP (`step_soap.pl`)**: Toolbars en `textarea[name="impresion_clinica"]` (**Impresión Clínica / Assessment**) y `textarea[name="plan_tratamiento"]` (**Plan de Tratamiento / Plan**).
  - **Paso 6 Comunicación y Acuerdos (`step_comunicacion.pl`)**: Toolbar en `textarea[name="com_observaciones"]` (**Observaciones Adicionales de la Interacción**).
- **Arquitectura Universal y Reutilizable para N Campos (`js/dictado_voz.js`)**: 
  - El motor `window.toggleDictadoVoz(targetSelector, btnElement)` está desacoplado para operar sobre cualquier selector CSS o elemento `textarea` / `input` presente o futuro del sistema.
  - Resolución contextual de indicadores de feedback visual (`.dictado-live-badge`) por proximidad jerárquica en el DOM sin requerir identificadores unívocos rígidos.
  - Reconocimiento continuo nativo con Web Speech API en español (`es-MX`) y transcripción fluida en tiempo real (`interimResults`).
- **Botón Universal de Limpieza Segura (`limpiarCampoTexto`)**:
  - Función global `window.limpiarCampoTexto(targetSelector)` que resetea el valor, enfoca el control y despacha automáticamente los eventos reactivos `input` y `change` para sincronización con `autosave.js` y validación de obligatoriedad.
  - Incorpora confirmación preventiva SweetAlert2 cuando el texto supera 25 caracteres para evitar borrados accidentales de notas clínicas extensas.

### 4.11 Saneamiento Integral y Codificación Canónica UTF-8 en el Step de Caja
- **Protección contra Doble Codificación (Mojibake)**:
  - En `views/partials/consultas/step_caja_privado.pl`, las estructuras de cotizaciones (`$json_cots`) y balance clínico-financiero (`$json_historial`) se serializan mediante `JSON::PP->new->ascii(1)->encode(...)`, garantizando que todos los caracteres diacríticos (acentos, eñes, diéresis) se escapen limpiamente como secuencias `\uXXXX` inmunes a desajustes de capas de entrada/salida de Perl o servidores web.
  - Implementación de la función JavaScript reactiva `fixUTF8(str)` para reparar al vuelo cualquier residuo de doble codificación UTF-8 (`decodeURIComponent(escape(str))`) al cargar ítems del catálogo (`#tablaCatalogoConsultas`), conceptos del carrito (`#listaCarritoConsultas`), cargos del tratamiento activo, cotizaciones y tratamientos odontológicos. Para evitar que el motor de interpolación de Perl en bloques `qq{}` consuma las barras invertidas `\` y provoque errores de `SyntaxError: Invalid regular expression: Range out of order in character class`, la detección se realiza limpiamente mediante `str.indexOf('Ã') !== -1 || str.indexOf('Â') !== -1`.
- **Blindaje en Endpoints Financieros (`api/estado_cuenta_api.pl`)**:
  - Inclusión de `binmode STDOUT, ':raw'` y cabecera canónica `Content-Type: application/json; charset=UTF-8` en todas las respuestas (incluyendo rechazos de autenticación 401 y `get_catalogo`).
  - Saneamiento estructural en `dat/negocios.dat` y eliminación de firmas BOM para una resolución transparente de la organización raíz y su catálogo universal asociado.
- **Escape de Sigilos de Perl**:
  - Corrección de secuencias de moneda en cadenas interpoladas (ej. `\$0.00` y `\$500.00`), previniendo advertencias de variables no inicializadas y fugas de contexto en el DOM.

### 4.12 Garantía Canónica de Expediente y Especialidad Inamovible en Step 1
- **Principio de Existencia de Expediente Clínico**:
  - Para que exista cualquier acto o registro de consulta clínica, los datos esenciales del paciente (**Paciente**, **CURP**, **Sexo**, **Edad**) y la **Especialidad (Inamovible)** del médico tratante DEBEN estar siempre poblados e inmutables en pantalla.
- **Resolución Multinivel con Fallback Canónico (`render_consultas_privado.pl`)**:
  - El backend analiza en cascada: (1) parámetro directo `id` o `id_paciente`, (2) asociación por cita activa `id_cita` en `dat/citas.dat`, (3) primer expediente activo con registro en `dat/pacientes.dat` o catálogos CLUE (`pacientes_privados_*.dat`), y (4) expediente canónico estructurado garantizado en `_estructurar_paciente()`.
  - Normalización de la Especialidad Médica Inamovible mapeada contra `dat/usuarios.dat` y `dat/especialidades.dat` (asignando `Medicina General` u `Odontología` si el ID es `0` o no configurado).
- **Inmunidad y Blindaje contra Limpieza de Formulario (JavaScript)**:
  - En `DOMContentLoaded`, la rutina de reseteo preventivo del formulario excluye taxativamente controles de solo lectura o protegidos: `input:not([type=hidden]):not([type=date]):not([readonly]):not([data-preserve="true"])`.
  - En `views/partials/consultas/step_registro_privado.pl`, los inputs se configuran con identificadores explícitos (`#f_paciente_nombre`, `#f_paciente_curp`, `#f_paciente_sexo`, `#f_paciente_edad`, `#f_paciente_espe`), atributos `readonly` y `data-preserve="true"`.
  - En la restauración de borradores (`autosave.js` / `draftData`), se ignora la sobreescritura de claves reservadas (`fecha_consulta`, `hora_consulta`, `paciente_*`, `especialidad`, `id_espe`), blindando la inmutabilidad de los datos basales.

### 4.13 Refactorización Premium y Modo Hoja WYSIWYG de Impresión Carta Vertical (`views/consulta_detalles.pl`)
- **Visualización Dual de Vanguardia (Pantalla)**:
  - **Modo Dashboard Bento**: Interfaz interactiva de alta fidelidad orientada a la revisión clínica en estación de trabajo, con tarjetas Bento Grid, micro-interacciones, badges de severidad y accesos directos al Visor PACS (`render_visor_medico.pl`) y Visor Odontograma (`render_visor_odontograma.pl`).
  - **Modo Hoja WYSIWYG (Carta Vertical)**: Réplica exacta fotorrealista de la hoja membretada de papel tamaño carta (`8.5in x 11in`), permitiendo al profesional de la salud visualizar en tiempo real cómo se imprimirá o exportará el documento antes de emitirlo.
- **Especificaciones Quirúrgicas de Impresión y Exportación a PDF**:
  - **Estándar `@page`**: `@page { size: letter portrait; margin: 8mm 8mm 8mm 8mm; }` (orientación vertical Carta, márgenes estrechos óptimos para aprovechar el 100% de la superficie útil).
  - **Membrete Institucional Oficial**: Despliegue de datos de la Organización desde `dat/negocios.dat` (Nombre comercial, Razón Social, RFC, Clave CLUES, Domicilio Fiscal completo, Teléfono, Correo Electrónico y Logo institucional).
  - **Ficha Dual de Identificación**: Resumen simétrico del Paciente (Nombre, CURP, Sexo, Edad, Tipo de Sangre, Teléfono, Alergias) y del Médico Tratante Responsable (Nombre con título, Especialidad, Cédula Profesional, Consultorio).
  - **Pipeline Completo del Wizard SOAP**: Desglose secuencial de los campos de referencia: (1) Anamnesis y Motivo de Consulta con escala visual de dolor, (2) Exploración Física con cuadrícula de Signos Vitales (T.A., F.C., F.R., Temp, SpO2, IMC y estado nutricional), (3) Diagnóstico CIE-10 codificado, Severidad, Pronóstico y Plan Terapéutico, (4) Prescripción Farmacológica estructurada en tabla (Fármaco, Presentación, Dosis, Frecuencia, Duración, Vía e Indicaciones), y (5) Bloque de Conformidad y Firmas Digitales con leyenda legal de validez NOM-004-SSA3-2012.
  - **Reglas Anti-Corte de Página**: Implementación de `page-break-inside: avoid; break-inside: avoid;` en cuadrículas de signos vitales, tablas farmacológicas y bloques de firmas, evitando fracturas visuales entre páginas en cualquier navegador o motor PDF.

### 4.14 Arquitectura de Emisión y Previsualización de Recibos según Tipo de Organización (Consultorio Individual vs Clínica Institucional)
- **Influencia Determinante del Tipo de Organización**:
  - El sistema segrega la experiencia de cobranza médica dependiendo del modelo operativo de la entidad (`Consultorio Individual`, `Consultorio Compartido`, `Clínica` u `Hospital`), determinado a partir de `dat/negocios_config.dat` (`TIPO_ORGANIZACION`), o por heurística en `dat/negocios.dat` ante ausencia de código `CLUES` institucional o presencia de nomenclatura de consultorio particular.
- **Transición Automática con Recibo Previo Ad-Hoc en Step 6 → Step 7**:
  - Al validar el pago y dar clic en **"Continuar a Cierre"** en `views/partials/consultas/step_caja_privado.pl`, el sistema ejecuta `verificarYProcederReciboPrevio()`.
  - Si la organización es de tipo consultorio, se despliega automáticamente la ventana de **Recibo Previo** (Borrador), permitiendo al médico revisar los importes, cargos, abonos y conceptos antes de estampar la firma clínica definitiva. En Step 7 (`views/partials/consultas/step_cierre_privado.pl`), el botón manual *"Ver recibo previo"* permanece disponible para revisiones subsecuentes.
- **Diseño Ad-Hoc del Recibo Previo (`verReciboPrevio()`)**:
  - Replica pixel-perfect la estructura, tipografías (`Outfit`, `Plus Jakarta Sans`) y dimensiones compactas (440px) de `api/imprimir_recibo_caja_consultorio.pl`:
    1. Membrete local con nombre comercial, domicilio completo, RFC y teléfono.
    2. Identidad del médico tratante con su Especialidad y Cédula Profesional formal.
    3. Badge de borrador con folio previo generado (`#PREV-...`).
    4. Metadatos de la consulta: fecha, hora, nombre del paciente, CURP y método de pago.
    5. Tabla de conceptos cobrados y servicios registrados en caja o derivados de cotizaciones.
    6. Desglose financiero: total cargos, importe a cobrar/abonado y saldo pendiente.
    7. Recuadro para firma de conformidad del paciente y aviso legal interno.
- **Enrutamiento Inteligente del Recibo Final (`finalizarConsulta()`)**:
  - `api/cerrar_consulta_privado.pl` registra canónicamente las **17 columnas** completas en `dat/folios_recibos_privados.dat` (incluyendo `CONCEPTO`, `ITEMS_JSON`, `ESTATUS = Cobrado` e `ID_MEDICO`).
  - El backend resuelve el script adecuado y responde con `{ es_consultorio: 1, recibo_script: 'imprimir_recibo_caja_consultorio.pl' }`.
  - En el frontend, `finalizarConsulta()` discrimina el tipo de organización y abre de forma directa `api/imprimir_recibo_caja_consultorio.pl` en lugar de la plantilla institucional `api/imprimir_recibo_caja.pl`.

### 4.15 Expediente Clínico Unificado: Hub de Consultas y Reporte Vertical Carta (`views/render_expediente_clinico.pl`, `views/imprime_expediente_completo.pl`)
- **Sección Hero del Paciente**:
  - Se eliminó el botón "Directorio de Pacientes" para evitar redundancias de navegación, manteniendo una barra superior limpia y enfocada.
  - El botón **"Reporte"** canaliza a la vista de impresión [views/imprime_expediente_completo.pl](file:///c:/xampp/htdocs/ospulso/views/imprime_expediente_completo.pl).
- **Reporte Clínico de Consultas Personalizado (Hoja Carta Vertical)**:
  - Diseñado en formato estándar Carta Vertical (`@page { size: letter portrait; margin: 12mm 14mm; }`) con tipografías `Outfit` y `Plus Jakarta Sans`.
  - Despliega membrete completo de la sucursal/organización emisora (`negocios.dat`: Nombre, Razón Social, RFC, Domicilio, Teléfono, Correo, Tipo de Organización y CLUES).
  - Incluye metadatos del reporte (folio único `REP-CONS-...`, fecha y hora de emisión, usuario emisor) y ficha del paciente (CURP, edad, sexo, tipo sanguíneo, domicilio).
  - Bloque de KPIs del expediente (consultas totales, primera atención, última consulta, diagnóstico activo reciente).
  - Listado detallado de todas las atenciones médicas ordenadas de la más reciente a la más antigua, con motivo, signos vitales somatométricos, diagnóstico CIE-10, plan terapéutico y prescripciones de fármacos.
  - Bloques de validación con firma y sello médico, firma de conformidad del paciente y pie normativo NOM-004-SSA3-2012.
- **Hub de Consultas en el Expediente**:
  - **Orden Cronológico Inverso**: Las atenciones se despliegan obligatoriamente de la cita más reciente a la más antigua, contrastando tanto fecha (`YYYY-MM-DD`) como horario (`HH:MM`).
### 4.16 Arquitectura de Caja y Cobranza para Consultas de Continuación / Seguimiento (`step_caja_privado.pl`, `cerrar_consulta_privado.pl`)
- **Detección Automática de Antecedentes Clínicos**:
  - El sistema inspecciona `dat/consultas_clinicas.dat`, `dat/citas.dat` y el motivo de atención precargado (`continuación de tratamiento`, `seguimiento`, `control`, `revisión` o `revaloración`) para discriminar consultas de primera vez frente a consultas subsecuentes.
- **Tratamiento del Saldo Pendiente Anterior**:
  - Calcula el balance histórico global del paciente desde `dat/estado_cuenta.dat` (`saldo_global_paciente = total_cargos - total_abonos`).
  - **Caso Con Saldo Pendiente Anterior**: En la caja, se precarga el ítem `Saldo Pendiente (Consulta Previa)` por el saldo deudor anterior y la atención actual se conceptúa como `Consulta de Seguimiento / Continuación de Tratamiento` con importe `$0.00`. El total a liquidar refleja exactamente el adeudo arrastrado de la consulta previa sin duplicar la tarifa médica base.
  - **Caso Sin Saldo Pendiente (Al Corriente)**: La consulta actual se inicializa como `Consulta de Seguimiento / Continuación de Tratamiento` por `$0.00`. Si el médico no añade procedimientos o materiales adicionales, el paciente concluye con importe a cobrar de `$0.00` y el sistema emite el comprobante de caja en cero (`$0.00`) con su respectivo folio consecutivo.
- **Indexación y Enlace Blindado de Recibos en el Expediente**:
  - En `views/render_expediente_clinico.pl`, la función `cargar_historial_consultas` mapea de forma bidireccional los folios emitidos en `dat/folios_recibos_privados.dat` (`id_consulta`, `id_cita`, `folio`, `id_recibo`).
  - Se eliminó la indexación por fecha de paciente (`PAC_id_fecha`), garantizando que cada consulta del expediente enlace unívocamente a su propio folio consecutivo sin colisionar con consultas previas del mismo día (erradicación de falsos positivos hacia el Folio 1).
  - El botón "Recibo" del historial de consultas envía el folio real del recibo (`id_consulta=<folio>&folio=<folio>`) canalizando a `api/imprimir_recibo_caja_consultorio.pl` para tenants de consultorio individual/compartido.
  - En `api/imprimir_recibo_caja_consultorio.pl`, el ticket desglosa obligatoriamente el `Total Servicios / Tratamiento`, el `IMPORTE COBRADO` y el **`Saldo Remanente`** ($0.00 en caso de liquidación total), además de aplicar búsqueda por coincidencia exacta de folio sin expresiones regulares numéricas permisivas.
  - Como capa de resiliencia, `api/imprimir_recibo_caja_consultorio.pl` inspecciona `consultas_clinicas.dat` si recibe identificadores tipo `CONS-...` para correlacionar la cita y recibo, y en caso de consultas sin registro flat-file de recibo, reconstruye la vista en memoria desde el `payload_json` de la consulta.

### 4.17 Normalización de Identidad Médica en Citas e Historial Clínico (`views/render_expediente_clinico.pl`)
- **Resolución Canónica del Nombre del Profesional**:
  - En el Tab 0 (*Historial Cronológico / Récord de Citas*) y Tab 10 (*Hub de Consultas / Citas Pendientes e Histórico*), las tarjetas de citas desplegaban el identificador crudo numérico (`$c->{id_medico}`, ej. `658290667`) en lugar del nombre legible del médico.
  - Se refactorizó la visualización inyectando la resolución unificada mediante `obtener_nombre_medico($id)`.
- **Estrategia de Búsqueda Multicapa y Fallbacks**:
  1. **Caché en Memoria**: Evita relecturas redundantes de disco por cada tarjeta de la línea de tiempo.
  2. **Detección de Texto Directo**: Si el parámetro recibido ya es un nombre completo, se sanea y devuelve directamente.
  3. **Sesión Activa**: Si el identificador coincide con `id_medico` o `uid` de la sesión del facultativo autenticado, se asocia de forma inmediata a su nombre de usuario.
  4. **Tabla Maestra `dat/usuarios.dat`**: Búsqueda por ID directo (`190726041`), código formateado (`DOC-001`) o alias de usuario.
  5. **Catálogos Médicos CLUE**: Inspección en subdirectorios `dat/catalogos_CLUE/*/medicos_*.dat` para instituciones o clínicas con plantilla médica externa.
  6. **Blindaje Anti-ID Crudo**: Si un registro numérico no posee coincidencia en catálogos, el sistema previene la exposición de números opacos al paciente mostrando `'Médico Tratante'`.
- **Sanitización Estricta "Solo el Nombre" (`limpiar_titulo_medico`)**:
  - Se eliminan prefijos y títulos redundantes (`Dr(a).`, `Dr.`, `Dra.`, `Doctor(a)`, `Lic.`, `Mtro.`, `MEDICO`) dado que la interfaz gráfica ya antepone la etiqueta `Médico:`. La vista renderiza limpiamente el nombre de pila y apellidos (ej. `Médico: Mario Gonzalez` o `Médico: Pamela Villegas`).

### 4.18 Jerarquía Canónica de Procedencias para Concepto en Cabecera de Recibos y Desglose Clínico
- **Gobernanza del Campo `NOTA / CONCEPTO` en `api/cerrar_consulta_privado.pl` e `imprimir_recibo_caja_consultorio.pl`**:
  1. **Procedencia 1 (Cotización)**: Si la consulta tiene cotización asociada, el concepto de cabecera es el nombre de la cotización (`dat/cotizaciones.dat`), y sus procedimientos pasan como ítems a la tabla.
  2. **Procedencia 2 (Odontograma)**: Si no tiene cotización pero se seleccionó un odontograma en el Paso 3 / Paso 6, el concepto de cabecera es el nombre/alias del odontograma en "Odontogramas Clínicos Disponibles", y sus tratamientos presupuestados pasan a la tabla de conceptos.
  3. **Procedencia 3 (Carrito Directo)**: Si no tiene cotización ni odontograma y se agregaron servicios/productos del carrito, el concepto de cabecera es `"Consulta Odontológica"` (especialidad dental) o `"Consulta Médica"` (general/especialidades), y los ítems del carrito pasan a la tabla.
  4. **Procedencia 4 (Tratamiento por Saldo Pendiente o Continuación)**: Si la consulta tiene saldo pendiente ($saldo > $0.00), se convierte automáticamente en un **Tratamiento Activo** en `dat/tratamientos.dat`. Si es una consulta de seguimiento pura abonando a una deuda previa (sin nuevos procedimientos con costo), el concepto es `"Abono a Cuenta de Tratamiento"` o `"Liquidación de Tratamiento"`.
- **Regla Antimultiplicación de Ítems (Aritmética Coherente)**:
  - Cuando una consulta ya cuenta con procedimientos clínicos propios con costo, la tabla de conceptos contiene **exclusivamente dichos procedimientos clínicos** (ej. Pieza #42 de $950 y Pieza #47 de $850).
  - Está estrictamente prohibido inyectar una fila adicional de "Abono a Cuenta de Tratamiento" dentro de la tabla si ya hay cargos con costo en la sesión, evitando que la suma visual de la tabla duplique el importe cobrado.
  - La fila de concepto de abono/liquidación se inserta en la tabla **únicamente** en consultas de seguimiento puro sin nuevos cargos clínicos ($0.00).

### 4.19 Unificación de Citas y Consultas en el Expediente Clínico (`render_expediente_clinico.pl`, `sub_sidebar.pl`)
- **Segregación Conceptual entre Cita y Consulta**:
  - **La Cita**: Es el trámite administrativo/logístico de reservar un bloque de tiempo (fecha, hora, consultorio, médico asignado) cuya gestión reside de forma natural en el módulo **Agenda** (`agenda_main.pl`).
  - **La Consulta**: Es el acto clínico integral entre médico y paciente (diagnóstico, signos vitales, exploración, notas SOAP, prescripciones, recibos de caja) documentado en el **Expediente Clínico**.
- **Erradicación de la Pestaña Redundante `Citas` (`tab0`)**:
  - Se retiró el botón `Citas` (`tab0`) del menú lateral secundario en `utils/sub_sidebar.pl`, eliminando la duplicidad con la pestaña `Consultas` (`tab10`).
  - En `views/render_expediente_clinico.pl`, se suprimió la sección legacy `<section id="tab0">`, y la función de ruteo `checkHashTab()` remapea automáticamente cualquier enlace histórico con `#tab0` directamente hacia `#tab10`.
- **Hub de Consultas (`tab10`) como Punto Único de Gestión Clínica**:
### 4.20 Erradicación del Ítem SOAP Legacy en Expediente y Preservación del Menú Lateral en Consultas Activas (`render_consultas_privado.pl`, `render_expediente_clinico.pl`, `sub_sidebar.pl`)
- **Erradicación de la Pestaña Maqueta `SOAP` (`tab4`) en el Expediente**:
  - **Fundamento Clínico y Legal (NOM-004-SSA3-2012)**: La metodología SOAP no es un bloc de notas aislado que pueda redactarse en el vacío; toda evolución clínica debe emanar de un acto médico formal con signos vitales, exploración física, médico tratante, cédula profesional y cierre formal.
  - **Supresión de Código Muerto**: La sección `#tab4` en `render_expediente_clinico.pl` contenía datos fijos simulados (*"Sesión de Hoy - Paciente refiere ligero dolor..."*) y botones sin persistencia. Se removió por completo la sección `#tab4` y su botón en `utils/sub_sidebar.pl`.
  - **Ruteo Resiliente**: La función `checkHashTab()` remapea automáticamente cualquier intento de acceso a `#tab4` directamente hacia `#tab10` (*Hub de Consultas*).
  - **Trazabilidad Canónica**: Las notas SOAP históricas se consultan de forma fidedigna e integral en el *Hub de Consultas* (`tab10`) mediante el botón **"Detalles"** que abre el Bento Grid SOAP en `views/consulta_detalles.pl`.
- **Preservación Integral del Menú Lateral Izquierdo en Consultas Activas (`id_paciente`)**:
  - **Problema Previo**: Al iniciar una cita o consulta en `views/render_consultas_privado.pl`, el menú lateral izquierdo perdía todos los bloques del paciente (*Expediente Clínico, Diagnóstico, Administración, Interoperabilidad*) debido a que `pagina_actual` era `'consultas'` y `sub_sidebar.pl` solo los renderizaba cuando `pagina_actual eq 'expediente'`.
  - **Solución y Continuidad de Contexto**:
    1. Se parametrizó `id_paciente` en la invocación de `utils::sub_sidebar::render_sidebar` desde `render_consultas_privado.pl` y `render_expediente_clinico.pl`, con fallback automático vía CGI.
    2. En `utils/sub_sidebar.pl`, la visibilidad del menú del paciente ahora se activa tanto en `'expediente'` como cuando existe un `id_paciente` activo en `'consultas'`.
    3. Los elementos del menú operan de forma polimórfica: en `render_expediente_clinico.pl` conmutan pestañas al instante mediante `swTab('tabX', this)`, mientras que en `render_consultas_privado.pl` se renderizan como enlaces directos accesibles (`render_expediente_clinico.pl?id=$id_paciente#tabX`), permitiendo al médico consultar el Resumen, Ficha, Odontograma base, Imagenología, Finanzas o Historial sin perder su navegación ni truncar el menú.

### 4.21 Unificación de Viewport, Erradicación de Doble Scroll y Priorización de Signos Vitales en Expediente
- **Diagnóstico y Eliminación de la Capa de Doble Scroll Vertical**:
  - **Origen del Conflicto**: La capa `.sdm-main-content` en `sub_sidebar.css` y `expediente_completo.css` forzaba `height: 100vh; overflow-y: auto;` dentro de un contenedor `<main>` y un elemento `<body>` que ya poseían su propio flujo de desplazamiento. Esta redundancia provocaba la aparición de dos barras de scroll simultáneas en el lateral derecho y bloqueaba el reseteo fluido con `window.scrollTo`.
  - **Solución Arquitectónica**: En `css/expediente_completo.css`, se desacopló la altura fija forzando `.sdm-layout-wrapper` y `.sdm-main-content` a `overflow-y: visible !important; height: auto !important;`, unificando todo el desplazamiento vertical en un único scroll nativo y fluido del navegador.
  - **Sidebar Flotante Sticky**: Para preservar la usabilidad del menú lateral del paciente sin depender del scroll interno duplicado, el contenedor `.diamond-sidebar` se fijó mediante `position: sticky; top: 85px; max-height: calc(100vh - 105px); align-self: flex-start;`, manteniéndose accesible permanentemente mientras se explora el expediente.
- **Visibilidad Inmediata del Hero Azul y Supresión del Botón Reporte**:
  - Al normalizar el scroll del layout y añadir el reseteo de posición (`window.scrollTo(0, 0)` y `.sdm-main-content.scrollTop = 0`) en `DOMContentLoaded` y `swTab()`, la sección azul del título (`#mainPatientHeader`) se muestra de forma inmediata al abrir el expediente sin requerir scroll manual descendente.
  - Se eliminó el botón redundante *"Reporte"* de la cabecera corporativa del hero, concentrando dicha sección exclusivamente en los datos demográficos vitales del paciente (Nombre, CURP, Edad y Sexo).
- **Poblamiento Fidedigno y Priorización de Signos Vitales y KPIs Debajo del Hero**:
  - **Resolución Multi-Origen de Signos Vitales**: El backend inspecciona cronológicamente las consultas del paciente para ubicar la última toma real con datos válidos (`ta`, `fc`, `fr`, `temp`, `peso`, `talla`, `spo2`), con soporte transversal para llaves canónicas mayúsculas/minúsculas y la estructura SOAP (`soap.objective`), mostrando la insignia de auditoría con la fecha y hora de la última atención.
  - **Reordenamiento Visual en Tab Resumen (`tab2`)**: Los Signos Vitales de Última Consulta se reubicaron en la parte superior (Nivel 1), inmediatamente debajo del Hero corporativo, seguidos por los KPIs de Trazabilidad y Adherencia (Nivel 2), y finalmente las Alertas Médicas y Evaluación Nutricional / IMC (Nivel 3).

### 4.22 Refactorización Móvil Premium del Expediente Clínico y Menú Hamburguesa
- **Erradicación de Distorsiones Heredadas de Clases de Bootstrap en el Hero (`#mainPatientHeader`)**:
  - **Diagnóstico del Fallo**: El uso previo de la clase `.bg-medentia-gradient` en conjunción con `.rounded-circle` provocaba que las reglas agresivas para móviles (`header.bg-medentia-gradient .d-flex > div { width: 100% !important; }`) estiraran horizontalmente el contenedor circular del avatar a todo lo ancho de la pantalla, generando una elipse deforme oscura con el ícono flotando en el medio y ocultando (`display: none`) el párrafo con CURP, Edad y Sexo.
  - **Solución Arquitectónica Premium**:
    1. Se desacopló la cabecera corporativa asignando la clase `.expediente-hero-header` y estilos de máxima especificidad en `css/expediente_completo.css`.
    2. El contenedor del avatar se fijó estrictamente a dimensiones rígidas controladas (`44px` en móvil, `54px` en desktop, `border-radius: 50% !important; flex-shrink: 0; min-width: 44px; max-width: 44px;`), eliminando cualquier estiramiento o distorsión.
    3. Los metadatos demográficos (CURP, Edad y Sexo) se reformatearon en micro-chips satinados (`.patient-hero-chip`) con `display: inline-flex !important;`, bordes sutiles, fondo acrílico con `backdrop-filter` y legibilidad garantizada en cualquier resolución.
- **Posicionamiento del Menú Hamburguesa como Drawer Full-Height (`top: 0`, `left: 0`)**:
  - **Diagnóstico del Fallo**: En `css/sub_sidebar.css`, la regla móvil previa posicionaba `.diamond-sidebar` mediante `top: 86px !important; left: -320px !important; transform: translateX(330px) !important;` con esquinas redondeadas en todos sus vértices. Esto causaba que el menú flotara desfasado en `left: 10px` y cortara de forma antiestética la barra de búsqueda y fecha del navbar global.
  - **Solución y Homologación Nativa**:
    1. Se ancló la gaveta lateral al origen exacto del viewport: `top: 0 !important; left: 0 !important; bottom: 0 !important; height: 100vh !important; height: 100dvh !important;`.
    2. En estado oculto se retrae limpiamente mediante `transform: translateX(-100%) !important;` y al abrirse conmuta suavemente a `transform: translateX(0) !important; left: 0 !important;`.
    3. Posee un ancho ergonómico táctil de `295px` (`max-width: 86vw`), borde derecho redondeado (`border-radius: 0 1.5rem 1.5rem 0`), acrílico satinado con desenfoque de 25px, borde turquesa clínico y sombra profunda de elevación.
    4. La cortina de oscurecimiento `.sidebar-overlay` se posiciona a pantalla completa con `z-index: 10490` y desenfoque, mientras el drawer se eleva con `z-index: 10500`, garantizando cierre automático táctil al pulsar el exterior o seleccionar cualquier sección del expediente.
- **Optimización de Cuadrícula de Signos Vitales en Móvil**:
  - En el Tab 2 (Resumen), los 6 indicadores de signos vitales se reorganizaron mediante `col-4 col-md-2` con espaciado `g-2 g-md-3`, estructurando una elegante cuadrícula de 3 columnas por 2 filas en pantallas móviles con tipografías compactas, asegurando que cifras compuestas (como la presión arterial `120/80`) no sufran saltos de línea ni desbordamientos horizontales.

### 4.23 Perfeccionamiento de Alertas en Step Caja, Cabeceras Canónicas de Recibo y Seteo a $0 de KPI Cotizaciones
- **Control Estricto de Banners y Alertas en Step 6 Caja (`views/partials/consultas/step_caja_privado.pl`)**:
  - **Banner de Odontograma (`#caja-odonto-banner`)**: Inicializado con `display: none`. Se renderiza únicamente si en el Paso 3 se seleccionó explícitamente un odontograma (`.odonto-chk:checked`). Si no se escogió odontograma, el banner permanece totalmente invisible evitando mensajes contradictorios ("Sin odontograma asignado en el Paso 3").
  - **Alerta de Continuación / Seguimiento (`#caja-continuacion-alert`)**: Se suprime automáticamente cuando la consulta vincula una cotización (`tieneCotizacion` / `isNuevaConversion`) o cuando se trata de una atención con procedimientos o consulta inicial ordinaria. Solo se despliega ante motivos explícitos de seguimiento de tratamientos activos arrastrando saldos previos.
- **Normalización de Cabeceras y Mapeo en Comprobantes de Recibo**:
  - **Cabeceras Canónicas Unificadas**: En todos los comprobantes emitidos (`api/imprimir_recibo_caja_consultorio.pl` y borrador previo en `views/render_consultas_privado.pl`), los encabezados de la tabla de desglose son estrictamente:
    `"Cant."`, `"Concepto"`, `"Precio"`, `"Importe"`.
  - **Corrección de Mapeo de Columnas (`api/cerrar_consulta_privado.pl`)**: En `cotizaciones_items.dat`, las columnas siguen el formato `ID_COT|CONCEPTO|PRECIO|CANTIDAD|SUBTOTAL`. Se corrigió la inversión de índices donde `$c[2]` (Precio) y `$c[3]` (Cantidad) estaban intercambiados al serializar `items_recibo`, garantizando que la cantidad refleje `1` y el precio `$800.00` (o el precio unitario correspondiente).
- **Seteo a $0 del KPI "Cotizaciones" al Cerrar la Consulta (`views/pacientes.pl`, `api/pacientes_api.pl`)**:
  - Al cerrar la consulta privada vinculando una cotización del paciente, `api/cerrar_consulta_privado.pl` actualiza inmediatamente `dat/cotizaciones.dat` cambiando el estado de la cotización a `'Convertida'`.
  - En los endpoints de cálculo de balances (`api/pacientes_api.pl`, `api/estado_cuenta_api.pl`, `api/finanzas_api.pl` y `js/cotizaciones_spa.js`), se discriminan y excluyen las cotizaciones con estado `'Convertida'` o `'Cerrada'`, logrando que el balance presupuestal pendiente se liquide a `$0.00` y el KPI "Cotizaciones" en el modal de `views/pacientes.pl` se actualice fidedignamente en `$0`.

### 4.24 Aislamiento Estricto de Receta Médica y Prevención de Fuga de Datos entre Consultas
- **Diagnóstico y Origen de Falsos Positivos de Recetas**:
  - En `views/partials/consultas/step_soap.pl`, el formulario inyectaba de forma predeterminada `<input type="hidden" name="receta_json" id="receta_json_input" value="[]">`.
  - En `api/cerrar_consulta_privado.pl`, la condición previa evaluaba `if ($requiere_receta eq '1' || $receta_json)`. Dado que la cadena `"[]"` no está vacía, Perl la evaluaba como verdadera, provocando que **todas** las consultas (incluso sin marcar *"¿Expedir Receta Médica?"*) crearan un registro en `dat/recetas.dat`.
  - Como agravante, en `api/imprimir_receta_api.pl`, si una consulta no tenía fármacos o registro en `recetas.dat`, el script recurría a un fallback con datos de demostración fijos (`Paracetamol 500mg`, `Tempra`, paciente ID `2`, médico `1088603479`), haciendo parecer que la consulta cargaba prescripciones de otros pacientes o consultas ajenas.
- **Solución Arquitectónica Frontend (`views/render_consultas_privado.pl`, `step_soap.pl`)**:
  1. **Inicialización y Desconexión Inmediata (`toggleSeccionReceta`)**:
     - Al desmarcar el switch de receta (`checked = false`) o al iniciar una consulta nueva, se purga de forma inmediata el array en memoria (`recetaItems = []`), se sincroniza el input (`receta_json_input.value = "[]"`), se vacía el folio y se limpia la tabla del DOM.
  2. **Sanitización Previa al Cierre (`finalizarConsulta`)**:
     - Antes de enviar el `FormData` a `api/cerrar_consulta_privado.pl`, si `#check_requiere_receta` no está activo, se fuerzan explícitamente `data.set('requiere_receta', '0')`, `data.set('receta_json', '[]')`, y se eliminan los parámetros `receta_folio` y `receta_indicaciones_extra`.
- **Solución Arquitectónica Backend (`api/cerrar_consulta_privado.pl`, `api/imprimir_receta_api.pl`)**:
  1. **Validación Pre-Guardado en `consultas_clinicas.dat`**:
     - La validación de receta médica se ejecuta **antes** de serializar el `payload_json` de la consulta clínica.
     - Si `$requiere_receta ne '1'` o el array de medicamentos decodificado está vacío, se limpia `%payload` fijando `$payload{requiere_receta} = '0'`, `$payload{medicamentos} = []`, `$payload{receta_json} = '[]'`, y se eliminan llaves residuales (`medicamentos_json`, `receta_folio`, `receta_indicaciones_extra`).
     - Se purga cualquier registro previo que pudiera existir en `dat/recetas.dat` para dicho `id_consulta`.
  2. **Persistencia Condicional en `dat/recetas.dat`**:
     - Únicamente se crea o actualiza fila en `dat/recetas.dat` si `$requiere_receta eq '1'` Y el array de fármacos decodificado contiene al menos un medicamento válido con nombre genérico o comercial.
  3. **Erradicación de Fallbacks Falsos en `api/imprimir_receta_api.pl`**:
     - Se eliminó completamente la inyección de fármacos ficticios (`Paracetamol/Tempra`) y los identificadores por defecto de paciente o médico.
     - Si la consulta solicitada no cuenta con una receta registrada en `recetas.dat` (o en el payload de `consultas_clinicas.dat`), o si su lista de medicamentos está vacía, se despliega una vista limpia y formal con la leyenda *"Sin Receta Médica: Esta consulta médica no cuenta con una receta expedida o no se prescribieron medicamentos para la misma"*, finalizando la ejecución de forma segura.
- **Gobernanza Visual en Líneas de Tiempo (`views/render_expediente_clinico.pl`, `views/mis_consultas.pl`, `views/consulta_detalles.pl`)**:
  - En los listados cronológicos del Hub de Consultas y Mis Consultas, el botón de acción **"Receta"** e indicador de fármacos recetados se renderizan **exclusivamente** si la consulta cuenta con `$tiene_receta` activo y un conteo de medicamentos mayor a cero (`meds_count > 0`).
  - En `views/consulta_detalles.pl`, se restringió el fallback para evitar que consultas solicitadas con un ID inexistente carguen arbitrariamente la consulta más reciente de otro paciente.

### 4.25 Aislamiento Estricto de Consentimiento Informado y Gobernanza de Botones en Expediente Clínico
- **Diagnóstico y Origen de Falsos Positivos de Consentimiento Informado**:
  - En `views/partials/consultas/step_comunicacion.pl`, el bloque de consentimiento mantenía campos ocultos (`#firma_paciente_data`, `#firma_medico_data`, `#consentimiento_json_input`) que podían conservar firmas previas o plantillas de texto si el usuario alternaba el switch o reutilizaba el formulario.
  - En `api/cerrar_consulta_privado.pl`, existía una bifurcación no estricta `if ($requiere_consentimiento eq '1' || $q->param('consentimiento_json'))` que provocaba la persistencia de filas no deseadas en `dat/consentimientos.dat` y la extracción física de firmas base64 en `/firmas_consentimientos/` aun cuando el facultativo no solicitó consentimiento para la consulta en curso.
  - En `api/imprimir_consentimiento_api.pl`, si una consulta no tenía consentimiento emitido, recurría a fallbacks con identificadores fijos (paciente 2, médico 1088603479, fecha de hoy), haciendo creer al usuario que la consulta heredó un consentimiento ajeno.
  - En `views/render_expediente_clinico.pl` y `views/mis_consultas.pl`, el botón "Consentimiento" se desplegaba de manera incondicional para todas las consultas médicas, sin verificar si la consulta efectivamente había requerido y firmado un documento médico-legal.
- **Solución Frontend (`views/render_consultas_privado.pl`, `step_comunicacion.pl`)**:
  1. **Limpieza y Reinicio Inmediato (`toggleSeccionConsentimiento`)**:
     - Al desmarcar el switch de consentimiento (`checked = false`) o al abrir una consulta nueva, se limpian físicamente los lienzos de firma (`canvasPaciente.clear()`, `canvasMedico.clear()`), se vacían los inputs ocultos de firma (`#firma_paciente_data = ''`, `#firma_medico_data = ''`), se resetea `#consentimiento_json_input.value = "{}"`, y se purgan todos los inputs de procedimiento, beneficios, riesgos y alternativas.
  2. **Sanitización Previa al Cierre (`finalizarConsulta`)**:
     - En `finalizarConsulta`, si `#check_requiere_consentimiento` no está marcado, se fuerza `data.set('requiere_consentimiento', '0')`, `data.set('consentimiento_json', '{}')`, y se eliminan del `FormData` los parámetros de firmas y datos del procedimiento antes del envío al backend.
- **Solución Backend (`api/cerrar_consulta_privado.pl`, `api/imprimir_consentimiento_api.pl`)**:
  1. **Validación Pre-Guardado y Purga de Datos Residuales**:
     - La validación del consentimiento se efectúa **antes** de guardar en `dat/consultas_clinicas.dat`.
     - Si `$requiere_consentimiento ne '1'`, se purgan de `%payload` los campos de consentimiento y firmas, se omiten las extracciones físicas de archivos `.png` en disco, y se purga cualquier registro previo en `dat/consentimientos.dat` para dicho `$id_consulta`.
     - Solo se crea registro en `dat/consentimientos.dat` y se extraen firmas si `$requiere_consentimiento eq '1'`.
  2. **Erradicación de Fallbacks Falsos en `api/imprimir_consentimiento_api.pl`**:
     - Se eliminaron los datos por defecto ficticios. Si la consulta no tiene registro en `dat/consentimientos.dat`, se despliega un mensaje formal y limpio: *"Sin Consentimiento Informado: Esta consulta médica no requirió ni cuenta con un consentimiento informado emitido"*, finalizando la ejecución de forma segura.
- **Gobernanza de Botones de Acción en Expediente y Portal del Paciente (`render_expediente_clinico.pl`, `mis_consultas.pl`, `get_mis_consultas.pl`)**:
  - **Botón "Receta"**: Se muestra única y exclusivamente si la consulta cuenta con receta emitida verificada en `dat/recetas.dat` o en el payload con medicamentos prescritos (`$tiene_receta && $meds_count > 0`). Si no hay receta, el botón no se renderiza.
  - **Botón "Consentimiento"**: Se muestra única y exclusivamente si la consulta cuenta con consentimiento informado registrado y firmado (`$tiene_consentimiento == 1`). Si no requirió consentimiento, el botón desaparece de la interfaz tanto en el expediente clínico del médico (`render_expediente_clinico.pl`) como en la línea de tiempo del paciente (`mis_consultas.pl`).

### 4.25 Renombrado de Ítems Diagnósticos, Gobernanza RBAC / SaaS y Tooltips Flotantes en Menú Lateral (`sub_sidebar.pl`, `sub_sidebar.css`, `sub_sidebar.js`)
- **Renombrado de Ítems del Menú Diagnóstico**:
  - *"2.1 Odonto"* se renombra a **"Odontograma"** (Pestaña `tab6`).
  - *"2.2 Rayos X"* se renombra a **"Imagenología"** (Pestaña `tab7`).
- **Gobernanza RBAC y Especialidad de Organización para "Odontograma"**:
  - El ítem `Odontograma` se renderiza única y exclusivamente si se cumplen ambas condiciones:
    1. **Rol RBAC Médico**: El usuario en sesión posee el rol de médico (`$role eq 'Medico'`).
    2. **Especialidad Médica Principal Odontología**: La organización tiene configurada como especialidad médica principal *"Odontología"* (código `100`), verificado a nivel SaaS en `dat/negocios_config.dat` (`ID_ORG|ESPECIALIDAD_PRINCIPAL|100`) o en el perfil de usuario administrador/médico en `dat/usuarios.dat`.
- **Gobernanza de Capacidades SaaS Requeridas para "Imagenología"**:
  - El ítem `Imagenología` se renderiza única y exclusivamente si la organización tiene marcada la capacidad SaaS requerida *"Imagenología"* (`dat/negocios_config.dat` con `ID_ORG|CAPACIDAD|Imagenología`). Si la organización no contrata o no requiere dicha capacidad, la opción permanece oculta.
  - El grupo colapsable *"2. Diagnóstico"* solo se despliega en el sidebar si al menos uno de los dos ítems (`Odontograma` o `Imagenología`) está habilitado, previniendo secciones colapsables vacías.
- **Sistema de Tooltips Flotantes en Modo Compacto (Anti-Loop)**:
  - En modo colapsado (`.diamond-sidebar.compact`), los botones y sub-enlaces despliegan tooltips flotantes (`.sidebar-floating-tooltip`) en el hover del mouse con fondo azul profundo (`#0A2A66`), borde sutil turquesa y tipografía clara.
  - Para erradicar bucles infinitos de redibujado (flickering/loops a 60 FPS) provocados por cambios de posición en hover, los tooltips están desacoplados a nivel de `document.body` mediante `position: fixed; pointer-events: none;`.
  - **Mecanismo Anti-Loop en Acordeones**: Al hacer clic en la cabecera de cualquier acordeón estando en modo colapsado, el menú se expande automáticamente a su ancho regular (280px) mediante `window.toggleDesktopSidebar()`, garantizando acceso instantáneo y visualmente estable a los submenús.

### 4.26 Refactorización Mobile-First de Wizards (Hero Header Compacto), Dock de Navegación RBAC y Hub de Consultas
- **Hero Header No Invasivo en Wizards Clínicos (`views/render_consultas_privado.pl`, `views/crud_paciente.pl`)**:
  - **Renombrado Canónico**: El título de la consulta se normaliza a **"Consulta Médica"** (eliminando el sufijo redundante `(Privada)`).
  - **Componente `.wizard-hero-header`**: Desacoplado de la clase global `.bg-medentia-gradient` para eliminar la distorsión horizontal (`width: 100%`) que deformaba el contenedor circular del avatar convirtiéndolo en una elipse gigante en celulares.
  - **Diseño App-Bar Compacto (~55px de alto)**: En pantallas `< 768px`, el header adopta un layout horizontal compacto con un contenedor de ícono de 36x36px inamovible, título legible en `1.05rem` y metadatos en micro-píldoras satinadas, liberando más del 85% de la pantalla para el stepper y los formularios de atención.
- **Dock Inferior Móvil: Gobernanza RBAC y Resaltado de Consulta en Expediente (`utils/sub_bottom_nav.pl`, `views/render_expediente_clinico.pl`)**:
  - **Corrección de Ícono Activo / FAB**: Al ingresar al expediente del paciente (`render_expediente_clinico.pl`), el botón flotante central elevado (`.dock-fab`) resalta de forma destacada el ícono de consulta médica (`bi-heart-pulse-fill`), eliminando el erróneo "Nuevo Paciente" (`person-plus`).
  - **Segregación Estricta RBAC (`$role eq 'Medico'`)**: La opción y botón destacado de consulta médica se renderizan de forma **exclusiva** para usuarios con rol de médico. Para roles administrativos o de recepción, la opción de consulta médica se omite por completo del dock.
- **Refactorización Responsiva del Hub de Consultas (`tab10`)**:
  - **Encabezado Adaptable**: Botones de *"Gestionar Agenda"* y *"Consulta Express (Sin Cita)"* estructurados en flexbox fluido con touch target ergonómico.
  - **Tarjetas de Citas Programadas**: Se descompuso la insignia de estado y fecha/hora en dos píldoras independientes con ajuste automático de línea, erradicando recortes o desbordamientos horizontales de texto en dispositivos móviles.
  - **Resiliencia Flat-File en `dat/citas.dat`**: Se corrigió el uso indebido de pipes (`|`) al concatenar notas de bitácora de trazabilidad (`[Atencion: ...]`), sustituyéndolo por guiones (` - `) e implementando lógica de auto-recuperación de columnas en `cargar_citas_paciente`.
- **Estabilidad de Consola y Ocultamiento Total de Sidebar en Celular (`js/sub_sidebar.js`, `css/sub_sidebar.css`, `css/expediente_completo.css`)**:
  - **Resolución de Error de Consola**: Se erradicó el error `Identifier 'floatingTooltip' has already been declared` asignando la referencia al objeto global `window.sidebarFloatingTooltip`.
  - **Ocultamiento Limpio de Sidebar Móvil**: Se forzó `transform: translateX(-105%) !important; visibility: hidden !important; pointer-events: none !important; box-shadow: none !important;` en estado cerrado, eliminando cualquier asomo o filtración visual del borde y su sombra en el margen izquierdo del teléfono.

### 4.27 Visor Multi-Página NOM-004 / NOM-024 y Sincronización en Consulta Detalles (`views/consulta_detalles.pl`, `css/nota_clinica_soap_multipage.css`)
- **Arquitectura de Impresión e Inspección Clínico-Normativa (2 Páginas Carta 8.5" x 11")**:
  - **Hoja 1 (Página 1/2)**: Membrete institucional con logotipo de la organización, CLUES, RFC, domicilio completo y datos de contacto. Título oficial NOM-004-SSA3-2012, Folio, fecha y tipo de consulta. Ficha del paciente (expediente, CURP, edad, sexo, grupo/Rh, alerta crítica de alergias), médico tratante y consultorio. Cuadrícula de 7 signos vitales de somatometría/triage con IMC calculado. Bloques estructurados Subjetivo (S) con EVA y antecedentes, y Objetivo (O) con exploración física y estudios solicitados.
  - **Separador Visual**: Salto de página oficial para visualización en pantalla (`.page-break-indicator-web`).
  - **Hoja 2 (Página 2/2)**: Membrete y encabezado de receta institucional. Ficha resumida de paciente y médico. Bloque Análisis (A) con diagnósticos CIE-10 (principal y secundarios), severidad y pronóstico. Plan y Tratamiento (P) con indicaciones higiénico-dietéticas. Prescripción farmacológica en tabla oficial COFEPRIS (denominación genérica, comercial, forma, concentración, posología, duración y vía). Bloque de certificación digital con cadena original, firma digital SHA-256 y QR de validación NOM-024. Firmas al calce (paciente y médico con cédula profesional).
- **Sincronización Dual (Dashboard Bento vs. Hoja Carta WYSIWYG)**:
  - `views/consulta_detalles.pl` implementa un switch maestro en el topbar que alterna fluidamente entre el **Dashboard Bento Interactivo** (tarjetas Bento con diseño *Clinical Pulse*, badges reactivos de cumplimiento normativo y datos dinámicos) y la **Hoja Carta WYSIWYG** (2 páginas Carta con toolbar de vista continua vs. paginada, selector de páginas, zoom 75%/100%/125%, compartir por WhatsApp y botón de impresión directa con salto estricto `@media print`).
  - Preservación íntegra de la identidad de la organización (`$org->{logo_url}`, razón social, CLUES, RFC) y los datos clínicos reales almacenados en `dat/consultas_clinicas.dat`.

### 4.29 Refactorizaciones UI/UX, Motor de Triage, Homogeneidad de Botones y Resolución de Liquidación Falso Positivo
- **Escala Visual Analógica del Dolor (EVA 1–10) en Slider Interactivo**:
  - En `views/partials/consultas/step_registro_privado.pl`, se sustituyeron los 10 botones numéricos discretos por un control deslizante continuo `<input type="range" class="form-range eva-range-slider" min="0" max="10" step="1">` contenido en un contenedor `.eva-slider-wrapper` con leyendas mnemotécnicas (0 Sin Dolor, 3 Leve, 5 Moderado, 8 Severo, 10 Máximo).
  - En `js/consulta_flow_privado.js`, el motor reactivo `SOAPReactiveEngine.setEva(val)` calcula el gradiente dinámico de fondo del slider (verde `#10b981`, ámbar `#f59e0b`, rojo `#ef4444`) y sincroniza en tiempo real el badge de intensidad y los inputs ocultos `f_intensidad_eva` y `f_eva_dolor`.
  - En `css/consulta_flow.css`, se incorporaron estilos para el riel y el thumb con bordes redondeados y micro-interacciones táctiles amigables.
- **Resolución Definitiva de Falso Positivo en Liquidación de Caja**:
  - **Detección de Causa Raíz**: El modal de consentimiento en `views/partials/consultas/step_comunicacion.pl` (Paso 4) contenía una etiqueta `<form id="formNuevoConsentimientoWizard">` anidada dentro del formulario maestro `<form id="wizard-form">`. Al cerrarse con `</form>`, los navegadores modernos cerraban prematuramente el formulario principal, expulsando los Pasos 5 (Firma) y 6 (Caja) fuera del DOM de serialización (`new FormData(formEl)`). Por tanto, `caja_monto_abono`, `caja_estado_tratamiento` y `caja_metodo_pago` viajaban como vacíos o cero a `api/cerrar_consulta_privado.pl`, provocando que la consulta liquidada se registrara con abono $0 y tratamiento en estado `Abierto` con adeudo de $500, bloqueando las consultas subsecuentes con un falso positivo de "Consulta de Continuación".
  - **Corrección**: Se convirtió el modal de consentimiento a un contenedor `<div>` con serialización controlada en JS, impidiendo el cierre temprano del formulario maestro.
  - **Blindaje en Frontend**: En `views/render_consultas_privado.pl` (`finalizarConsulta()`), se aseguró explícitamente la lectura directa desde el DOM de todas las variables de caja (`f_caja_monto_abono`, `f_caja_estado_tratamiento`, `f_caja_tipo_pago`, `f_caja_metodo_pago`, `f_caja_items_json`).
  - **Blindaje en Backend**: En `api/cerrar_consulta_privado.pl`, se implementó lectura combinada desde `$q->param()` y `%payload`, y se garantizó que cuando el tratamiento sea `Cerrado` o el tipo de pago sea `Liquidar`, el tratamiento en `dat/tratamientos.dat` se actualice inmediatamente a `Cerrado` con fecha de finalización, registrando el abono correspondiente en `dat/estado_cuenta.dat`.
  - En `views/partials/consultas/step_caja_privado.pl`, se calibró la condición de continuidad para que si el paciente no tiene tratamiento abierto y su saldo global es menor o igual a $0.005, se desactive automáticamente la bandera de consulta de continuación.
- **Motor de Triage Fisiológico Simétrico (Matriz 4x2 con Alturas y Anchos Uniformes)**:
  - En `views/partials/consultas/step_exploracion.pl`, se rediseñó la distribución del Motor de Triage hacia una matriz perfectamente simétrica de 4 columnas en 2 filas (`col-6 col-md-3`):
    - Fila 1: (1) T.A. (mmHg), (2) F.C. (lpm), (3) F.R. (rpm), (4) Temp (°C).
    - Fila 2: (5) SpO₂ (%), (6) Glucosa Capilar con selector Ayuno/Posprandial, (7) Somatometría unificada (Peso kg + Talla cm en dos inputs lado a lado), (8) IMC OMS con badge semaforizado.
  - En `css/consulta_flow.css`, se definió `.vital-sign-card` con `display: flex; flex-direction: column; justify-content: space-between; height: 100%; min-height: 84px;`, con cabeceras uniformes (`.vital-card-header`) y campos de entrada estandarizados a 38px de alto con radio de borde de 8px.
- **Homogeneidad Geométrica de Botones de Acción**:
  - En `css/consulta_flow.css`, se unificaron las proporciones de los botones de acción (`.wizard-btn-next`, `.wizard-btn-prev`, `.wizard-btn-finish`, botones del footer y modales) estableciendo:
    - **Forma**: Borde redondeado universal píldora (`border-radius: 50px !important`).
    - **Alto**: Altura fija y uniforme de 42px (`height: 42px !important; min-height: 42px !important; max-height: 42px !important; line-height: 1.2 !important;`).
    - **Ancho**: Ancho mínimo estandarizado de 175px para botones de navegación (`min-width: 175px !important; padding: 0 1.35rem !important;`), eliminando oscilaciones visuales al cambiar de sección.
  - Se respetaron intactas las clases aceleradoras `.chip-accelerator` y `.chip-macro-card btn-accelerator-action`.
- **Contraste de Visor y Logotipo Institucional en `views/consulta_detalles.pl`**:
  - En `css/nota_clinica_soap_multipage.css`, se asignó la clase `.pdf-multipage-toolbar` con fondo Navy Quirúrgico profundo (`#0D2238 !important`), borde inferior teal y texto blanco/esmeralda con contraste WCAG AAA, erradicando el problema de texto blanco sobre fondo claro.
  - En `views/consulta_detalles.pl`, se flexibilizó la búsqueda de la organización en `dat/negocios.dat` para enlazar correctamente el identificador de empresa del usuario autenticado (o fallback de clínica), y se estandarizaron las dimensiones del logotipo en `.sheet-logo-zone` (`width: 44px; height: 44px; object-fit: contain`) con manejador `onerror` de respaldo a `favicon.svg`.
- **Arquitectura de Especialidades: Condicionante de Odontograma y Plugin Slot**:
  - **Condicionante Verificada**: En `utils/sub_sidebar.pl` y `views/render_expediente_clinico.pl`, el Odontograma se despliega exclusivamente si el rol del usuario contiene `Medico` Y la organización pertenece a la especialidad de Odontología (`$org_espe_principal eq '100'` o `/odonto/i`).
  - **Ubicación Canónica en el Wizard SOAP**: Conforme a las Reglas de Oro de Arquitectura SOAP Polimórfica (`.agents/AGENTS.md`), el Odontograma pertenece de forma natural al **Paso 2: Objetivo (O) - Plugin Slot: Exploración Dirigida**. En dicho slot, en lugar de la inspección cefalocaudal general, se monta el componente especializado de odontograma, almacenando sus hallazgos en `soap.objective.especialidad_data` y derivando sus presupuestos hacia el Paso 3 (Plan) y Paso 6 (Caja) sin duplicar vistas ni alterar el pipeline único.

- **Cumplimiento Regulatorio y Diseño Clinical Pulse (`api/imprimir_receta_api.pl`)**:
  - **Toolbar Superior Fija**: Navegación de retorno al expediente, controles interactivos de Zoom (`[ - ] 100% [ + ]`), canales de envío directo por WhatsApp y Correo Electrónico, botón de Descargar PDF (Navy `#0D2238`), e Impresión Directa (Teal `#00C0B5` con `window.print()`).
  - **Sub-Header Normativo**: Certificación esmeralda NOM-004 • NOM-072, estatus de vigencia legal (30 días naturales según Art. 226 LGS), identificador de Folio Oficial, y botones de flujo rápido (`Imprimir Hoja Clínica`, `PDF Cifrado`, `WhatsApp Paciente`).
  - **Hoja Carta Letter Portrait (8.5" x 11") Unificada**:
    - **Encabezado Institucional**: Logotipo institucional, sede/sucursal, domicilio legal, central telefónica, urgencias, Acreditación SSA Federal, Licencia Sanitaria, CLUES SSA y fecha/hora de emisión CST.
    - **Médico Prescriptor**: Contenedor navy de alto contraste con especialidad médica, alma mater y 3 columnas para Cédula Profesional, Cédula de Especialidad y Certificación de Consejo (CMIM/CONACEM).
    - **Demografía, Somatometría y Diagnóstico CIE-10**: Ficha del paciente (expediente, CURP, edad, sexo, fecha nacimiento), signos vitales (T/A, peso, talla, IMC) y diagnósticos CIE-10 (principal y secundario).
    - **Alerta Farmacológica Crítica**: Banner de contraindicación absoluta para pacientes con alergias reportadas (betalactámicos, etc.) con sello "Verificado en Expediente".
    - **Prescripción Farmacológica (Rx)**: Fármacos correlativos numerados con denominación genérica, forma farmacéutica, concentración/dosis, presentación, vía de administración, fracción legal de dispensación (Art. 226 LGS), posología destacada y duración del tratamiento.
    - **Régimen Higiénico-Dietético y Paraclínicos**: Medidas obligatorias, citas de control y alerta roja de urgencias ante signos de alarma.
    - **Firma Electrónica Avanzada y QR Oficial**: Sello digital SHA-256 inmutable NOM-024, rúbrica digitalizada del médico y código QR de validación oficial.
    - **Talón Desprendible de Farmacia**: Línea de corte con tijeras (`✂ LÍNEA DE DESPRENDIMIENTO PARA ARCHIVO DE FARMACIA`), copia para botica, casillas de surtido total/parcial, lote, fecha y sello de la farmacia, conforme a NOM-072.
  - **Reglas `@media print`**: Formato exacto `@page { size: letter portrait; margin: 6mm 8mm; }` calibrado al milímetro para garantizar que todo el documento quepa exactamente en **1 sola página física Carta**.
- **Integración en Wizard de Consulta y Expediente Clínico**:
  - En `views/partials/consultas/step_soap.pl`, se añadió el botón de acción directa `[ Vista Previa Receta ]` con enlace a `SOAPReactiveEngine.abrirModalRecetaPreview()`.
  - En `views/partials/consultas/step_cierre_privado.pl`, se incorporó el acceso a `Receta Imprimible COFEPRIS` previo y posterior al sellado de la consulta.
- **Gobernanza y Cumplimiento de Lineamientos AGENTS.md**:
  - **Saneamiento UTF-8 Integral (Anti-Mojibake)**: Implementación de rutinas canónicas recursivas `fix_utf8()`, `fix_hash_utf8()` y `fix_array_utf8()` en `views/consulta_detalles.pl` e `api/imprimir_receta_api.pl`, reparando secuencias de doble codificación residuales en cadenas históricas (ej. `CÃ¡psula` -> `Cápsula`, `dÃ­as` -> `días`) y estandarizando los descriptores de `binmode(STDOUT, ":encoding(UTF-8)")`.
  - **Separación Estricta de CSS**: Desacoplamiento de las reglas de estilo de receta hacia el archivo modular `css/receta_medica_digital.css`.
  - **Proporción y Dimensiones del Logotipo Institucional**: Adecuación en `css/nota_clinica_soap_multipage.css` y `views/consulta_detalles.pl` de las clases `.sheet-logo-zone` y `.sheet-logo-img` con dimensiones calibradas (`max-height: 38px`, `max-width: 85px`, `object-fit: contain` en pantalla; `max-height: 36px`, `max-width: 80px` en `@media print`), garantizando una presencia discreta, nítida y perfectamente integrada en la cabecera del documento.
  - **Aislamiento de Javascript y Prevención de Colisiones de Sigilos**: Erradicación de interpolaciones directas de variables de Perl en bloques `<script>` mediante contenedores DOM (`data-*`) y bloques aislados con comillas simples (`print <<'JS';`).
  - **Prohibición de `sub_footer.pl`**: Eliminación de dependencias obsoletas al pie heredado de página en todos los nuevos scripts de visualización.








---

## 5. Refactor Multi-Tier del Wizard SOAP, Práctica Médica, Resiliencia de Red y Bóveda Two-Tier (Bloque 1)

1. **Cabecera Multi-Tier Normativa (`views/render_consultas_privado.pl`, `css/consulta_flow.css`)**:
   - **Tier 1 (`.soap-mt-tier1`)**: Identidad clínica del paciente, cédula profesional, reloj, cronómetro en vivo, badge `NOM-004 · NOM-024` e indicador reactivo de conectividad (`#soap-net-status-pill`).
   - **Tier 2 (`.soap-mt-tier2`)**: Selector de paciente / Importar Municipio + accesos rápidos homologados (`Atajos`, `Borrador`, `Bóveda`, `Contexto Clínico`).
   - **Tier 3 (`.soap-mt-tier3`)**: Agrupación de los 6 pasos SOAP en **3 macro-fases clínicas** (`1. Antes`, `2. Durante · Práctica Médica`, `3. Cierre`) sin añadir pantallas extra.
2. **Señal de Práctica Médica con Confirmación Obligatoria ante Consentimientos (`PracticaMedicaController`)**:
   - En consultas ordinarias, `Iniciar / Concluir Práctica Médica` es opcional de 1 clic para cero fricción (registra `practica_inicio_ts`, `practica_fin_ts`, `practica_duracion_seg`).
   - Cuando el paciente cuenta con un consentimiento informado vigente de procedimiento o cirugía (`CONSULTA_PROCEDIMIENTO`, `CIRUGIA_MAYOR`, `ANESTESIA`, `HEMODERIVADOS`), se despliega un banner NOM-004 y **se exige confirmación explícita obligatoria** antes de iniciar la práctica médica o cerrar la consulta (`finalizarConsulta`), persistiendo `practica_consentimiento_verificado` y `practica_consentimiento_folio`.
3. **Cobertura Total de Dictado por Voz, Limpieza y Homologación de Modales (`js/dictado_voz.js`)**:
   - Se homologaron visual y funcionalmente ambos modales de emisión de consentimientos (`views/partials/consultas/step_comunicacion.pl` en Consulta y `#modalNuevoConsentimientoExp` en `#tab11` de `views/render_expediente_clinico.pl`): sin `.form-floating` redundante ni placeholders repetitivos, etiquetas semibold limpias, controles de dictado por voz y limpieza en los **5 campos narrativos** (`procedimiento_descripcion`, `procedimiento_objetivo`, `procedimiento_beneficios`, `procedimiento_riesgos` y `procedimiento_alternativas`), preservando en `#tab11` los selectores propios de **Destino de Uso** y **Tipo de Documento**.
   - Ambos modales comparten la captura corregida de **Firma Digital del Paciente y del Médico** con listeners independientes (`addEventListener` + guarda `dataset.sigBound`), escalado responsivo de coordenadas y sincronización forzada de ambos canvas al guardar.
4. **Resiliencia de Red y Consola sin Fuga PHI (`SoapNet`)**:
   - Helper unificado `SoapNet.fetchJson()` con timeout, detección `online`/`offline`, manejo explícito de HTTP `401/403/500`, validación JSON y logs estructurados `[OSpulso::SOAP]` libres de datos clínicos sensibles (PHI).
5. **Drawer Bóveda Clínica Two-Tier (`#boveda-drawer-panel`, `js/consulta_flow_privado.js`)**:
   - Refactorizado a Tier 1 (cabecera navy + acceso directo a `#tab13` Archivos) y Tier 2 (buscador en píldora, selector `2 Niveles / Timeline` y píldoras de filtro con contadores en tiempo real incluyendo categoría `OTROS`).

---

## 6. Regla Estricta de Unicidad de Consulta Activa y Candado "Consulta Express"

- **Invariante Operativa:** No pueden coexistir 2 consultas activas (`En consulta` / `Consulta en proceso`) simultáneas para el mismo médico y paciente (ni para el mismo médico con otro paciente).
- **Candado Preventivo en Expediente (`views/render_expediente_clinico.pl`):**
  - El botón **"Consulta Express"** en `#tab10` (*Hub de Consultas & Trazabilidad*) ejecuta `intentarConsultaExpress(event)` antes de navegar a `render_consultas_privado.pl?id=<id>&origen=express`.
  - Si existe una consulta activa para ese paciente y médico en `#contenedorCitasPendientes`, bloquea la navegación y advierte que debe **concluir la consulta activa** o **cancelarla primero mediante el botón de bote de basura (`confirmarCancelarConsultaActiva`)** ubicado en la tarjeta de citas pendientes del Hub (`#tab10`), permitiendo resaltar y desplazar la vista directamente hacia dicho botón.
  - Al cancelar la consulta activa con el bote de basura, el DOM se actualiza en vivo y **"Consulta Express"** queda habilitado de inmediato sin recargar la página.
- **Guardia Backend en Wizard (`views/render_consultas_privado.pl`):**
  - Al recibir `origen=express` sin `id_cita`, si el médico ya tiene una consulta en proceso con el mismo paciente, el backend **no absorbe silenciosamente la sesión**; despliega la pantalla de bloqueo con acceso para retomar la consulta activa o ir al Hub de Consultas (`render_expediente_clinico.pl?id=<id>#tab10`) para cancelarla con el bote de basura.
  - Las recargas legítimas (`F5`) sin `origen=express` preservan la reconexión transparente a la sesión activa.


---

## 7. Sincronización Documental Wizard → Expediente y Validador Público QR (`ospulso.com`)

- **Single Source of Truth (`utils/org_branding_utils.pl` + `css/documentos_clinicos_print.css`):**
  - Todos los documentos clínicos (`views/consulta_detalles.pl`, `api/imprimir_receta_api.pl`, `api/imprimir_consentimiento_api.pl`, `api/imprimir_recibo_caja_consultorio.pl`, `views/imprimir_nota_quirurgica.pl`, `views/imprimir_alta_quirurgica.pl`, `views/imprime_ficha_identificacion.pl`, `views/imprime_expediente_completo.pl`) resuelven su membrete, médico y credenciales desde los catálogos reales sin hardcodes ni datos demo inventados.
  - Se corrigió la duplicación de consentimientos en `api/cerrar_consulta_privado.pl` cuando existe `id_consentimiento_vinculado`, el aislamiento `@media print` del modal PDF Nota+QR (`css/nota_clinica_soap_multipage.css`) y la eliminación de fallbacks clínicos ficticios en `js/consulta_flow_privado.js`.
  - **Frontera Financiera CLUE:** Ningún archivo del proceso financiero de organizaciones con CLUE fue modificado (`api/imprimir_recibo_caja.pl` intacto).
  - **Motor PDF Carta WYSIWYG (`js/doc_wysiwyg_pdf.js`) y Envío Unificado (`utils/mail_utils.pl`):**
    - En el **Historial de Consultas** (`views/render_expediente_clinico.pl`, `#tab10`), el botón `"Detalles"` pasó a **`"Nota Médica"`**, los 4 accesos derivados del wizard (`Nota Médica`, `Receta`, `Consentimiento`, `Recibo`) abren en la **misma ventana** con `return_url` hacia `#tab10`, se añadió el botón **`Enviar Consulta`** (modal `#modalEnviarPaqueteConsulta` → `api/enviar_consulta_paquete_api.pl`) que adjunta todos los PDFs WYSIWYG disponibles de la consulta en un solo correo con resumen y relación de anexos, y la píldora de fármacos recetados muestra únicamente conteos reales (`> 0`) tras corregir la decodificación UTF-8 JSON en `cargar_historial_consultas`.
    - En **Resumen Clínico Ejecutivo (`#tab2`)**, se homologaron los **9 KPIs de Signos Vitales y Somatometría** con `views/consulta_detalles.pl` (`T. Arterial`, `F. Cardíaca`, `F. Resp`, `Temperatura`, `SpO2`, `Glucosa`, `Peso`, `Estatura`, `IMC`), se corrigió el contraste del badge `Última Consulta` (`.exp-resumen-date-pill`), se eliminaron redundancias entre cabecera y cuerpo, y se balanceó la vista en 2 columnas 6/6 con iconografía dedicada y tipografía sin negritas absolutas (`css/expediente_completo.css`).
    - Las 4 vistas destino (`api/imprimir_recibo_caja_consultorio.pl`, `api/imprimir_receta_api.pl`, `views/consulta_detalles.pl`, `api/imprimir_consentimiento_api.pl`) comparten la misma barra Tier-2 (`Enviar a [destinatario]` / `Enviado a [destinatario]` + `Enviar por WhatsApp`) y el mismo motor de correo `utils/mail_utils.pl` (`MIME::Lite` con remitente autorizado `notificaciones@ospulso.com`, `Reply-To` hacia la clínica y `Subject` RFC-2047, replicando `comunicacion_masiva.pl` / `despachar_lote_correos_api.pl` y previniendo el rechazo `/usr/lib/sendmail exit 256`).
    - `api/imprimir_recibo_caja_consultorio.pl` usa `single-page-letter` (1 hoja Carta exacta); `api/imprimir_consentimiento_api.pl` y `api/imprimir_receta_api.pl` usan `smart-letter` (regla `<15%`); `views/consulta_detalles.pl` usa `buildMultiSheetLetterPdf` (2 hojas Carta exactas).
- **Validador Público Aislado QR (`views/validar_documento.pl`):**
  - Endpoint público en `https://ospulso.com/views/validar_documento.pl?tipo=<TIPO>&folio=<FOLIO>&v=<TOKEN16>` sin login (de momento), con cabeceras `noindex/nofollow` y `Referrer-Policy: no-referrer`, botón único **Cerrar Vista** y **cero navegación hacia el ERP**.
  - Aplica política **Privacy-by-Design (LFPDPPP / NOM-004)**:
    - `RECETA`: vigencia de 30 días, organización, médico + cédula, paciente enmascarado y listado de fármacos prescritos (**sin** diagnóstico CIE-10 ni alergias).
    - `NOTA_SOAP`, `CONSENTIMIENTO`, `NOTA_QX`, `ALTA_QX`, `RECIBO_CONS`: constancia criptográfica de autenticidad con paciente enmascarado (**cero** exposición de PHI clínico ni firmas autógrafas).

---

## 8. Aislamiento Físico Multitenant Clínico y de Agenda (Horizonte 2 — Fase 2A)

- **Repositorio Unificado (`utils/tenant_vault.pm`):** Todos los endpoints y vistas del flujo de **Agenda/Espacios** (Sub-oleada 2A-1), **Wizard SOAP, Recetas, Consentimientos, Expediente y Validador QR** (Sub-oleada 2A-2), así como **Odontogramas, PACS/Estudios, Bóveda Clínica, Quirófano, Correos y Purga NOM-004** (Sub-oleada 2A-3) leen y escriben sus 12 tablas clínicas exclusivamente dentro de `dat/tenants/<ID_ORG>/` mediante `resolver_tabla_tenant`, `resolver_tabla_por_paciente`, `leer_tabla_para_sesion` y `listar_rutas_tabla_todas_bovedas`.
- **Auditoría de Eliminación NOM-004 (`api/eliminar_paciente_api.pl`):** `contar_en_tabla` discrimina automáticamente tablas clínicas (resueltas en `dat/tenants/<ID_ORG>/`) frente a tablas financieras compartidas (`dat/`), preservando intacto el candado NOM-004 que impide borrados físicos cuando existe actividad clínica o financiera.
- **Integridad Financiera Preserva 100%:** Ninguna lógica de cobranza ni tabla financiera (`folios_recibos_*`, `estado_cuenta`, `gastos`, `cotizaciones*`) fue particionada ni alterada en Fase 2A; dicha transición queda reservada para **Fase 2B** tras validar Fase 2A en producción.
