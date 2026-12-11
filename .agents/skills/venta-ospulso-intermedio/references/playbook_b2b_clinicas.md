# Playbook Comercial B2B — Nivel Intermedio (Clínicas 2+ Personas · SMB Medianas)

> **Base Documental Verificada:** `docs/01_architecture/02_ospulso_master_blueprint.md`, `docs/02_data_and_rules/arquitectura_financiera.md`, `docs/03_modules_and_workflows/matriz_dinamica_permisos_rbac.md`, `docs/03_modules_and_workflows/resumen_ejecutivo_semanal.md`, `docs/03_modules_and_workflows/modulos_complementarios.md`, `docs/03_modules_and_workflows/atencion_medica_y_consultas.md`, `docs/03_modules_and_workflows/comunicacion_y_correos_masivos.md`, `docs/04_standards_and_ops/guia_estilo_ui_ux.md`, `ospulso.com`, `polymorphic-soap-plugins` y `rbac-security-access`.

---

## 1. Propuesta de Valor Central (Nivel 2)

**"Gobierno total de tu clínica en un solo sistema operativo: cero fugas de caja, roles blindados con RBAC y equipo médico-administrativo sincronizado al centavo."**

Cuando un consultorio crece a 2 o más profesionales (médicos, odontólogos, recepción y administración), el problema deja de ser solo "llevar expedientes": aparecen **fugas de efectivo, conflictos de agenda, descontrol de permisos, caos al calcular honorarios médicos y decisiones directivas a ciegas**. OSpulso resuelve la operación clínica y financiera con **Metodología 5S**, trazabilidad total e integridad contable bidireccional.

---

## 2. Semáforo de Capacidades (Veracidad Comercial)

### 🟢 Disponibles Hoy en Producción (Argumentos Seguros 100%)
1. **Matriz Dinámica de Permisos RBAC (`C/R/U/D` + User Overrides + Lockout Protection):** Doble blindaje **API-RBAC + UI-RBAC** con resolución híbrida de 5 parámetros. El Administrador controla qué puede Crear, Leer, Actualizar o Borrar cada rol e incluso excepciones por usuario: recepción agenda y cobra sin ver notas clínicas; médicos atienden y firman sin alterar cortes de caja ni cancelar recibos. Menú lateral sincronizado automáticamente y **protección anti-bloqueo** para administradores.
2. **Agenda Multi-Médico Desacoplada y Renta de Espacios:** Horario institucional de sucursal independiente del horario particular de cada médico (incluyendo soporte de **horario continuo sin pausa de comida**), multi-consultorio, módulo de **Renta de Espacios**, filtro persistente por médicos/consultorios, algoritmo anti-colisión en tiempo real y 7 estados canónicos de cita.
3. **Caja Rápida con Motor Multi-Tarifa y Liquidación de Honorarios Médicos:**
   - Tarifas dinámicas por servicio (`ESTÁNDAR`, `URGENCIAS`, `DOMINGOS Y FESTIVOS`, `PAQUETE_TODO_INCLUIDO` y tarifa personalizada al vuelo *"Otra"*).
   - **Liquidación Dinámica de Honorarios Médicos:** Al registrar egresos por honorarios, el sistema filtra por especialidad y médico, despliega los recibos reales amparados (folio, paciente, concepto e importe), calcula automáticamente la **retención/comisión de la clínica** y emite **Comprobante de Egreso con doble firma** (*Entrega/Control Caja* y *Recibe Conforme*).
   - Integridad contable al centavo: secuencia atómica compartida de folios por sucursal y prohibición de doble contabilidad.
4. **Resumen Ejecutivo Semanal/Mensual/Anual + Reporte Oficial 2 Páginas Carta + Prompt de Auditoría IA:** Centro de control para socios y dirección con arqueo por medios de pago, demanda por departamentos clínicos, certificación forense de calidad de datos, **Vista Previa y Reporte Oficial exacto en 2 Hojas Carta** (listo para juntas directivas) y botón **"Copiar Prompt para IA"** con análisis ejecutivo contextualizado al régimen 100% privado.
5. **Centro de Comunicación Masiva Anti-SPAM (`views/comunicacion_masiva.pl`):**
   - **Para Dirección / Administración:** Campañas preventivas de salud, reactivación de pacientes particulares y memorándums internos segmentados por audiencia (todo el personal, solo médicos, recepción o cartera completa de pacientes de la clínica).
   - **Gobernanza RBAC Integrada:** Cada médico queda estrictamente acotado a sus propios pacientes atendidos (Secreto Profesional NOM-024).
   - Incluye **Simulador de Inbox**, **Termómetro Anti-SPAM**, **Biblioteca de Plantillas Clínicas**, despacho progresivo por lotes (cero bloqueos SMTP), hasta 2 adjuntos (`<=5 MB`) y **auditoría granular por destinatario** (`ENVIADO`/`PENDIENTE`/`FALLIDO`).
6. **Portal del Paciente + Entrega Documental WYSIWYG en Tiempo Real (Correo y WhatsApp):** El paciente accede a sus citas, **recetas**, **archivos complementarios** (Bóveda Zero-Trust), estudios de imagen, odontogramas, historial financiero y consentimientos. Cada receta, consentimiento o recibo se envía al instante por **Correo y WhatsApp** con fidelidad **WYSIWYG 1:1** (PDF Hoja Carta exacto sin hojas huérfanas, membrete de la clínica y **Validador Público QR `ospulso.com`**).
7. **Núcleo Clínico Polimórfico (SOAP 6 Pasos + Dictado por Voz + Odontograma 3D + Visor DICOM PACS):** Un solo pipeline adaptable por especialidad (`soap.objective.especialidad_data`) sin multiplicar sistemas, Dictado por Voz Universal, candado legal **NOM-004** de consentimientos, firma **NOM-151**, bloqueo anti-consultas simultáneas por médico, **Odontograma Digital Plus 3D (FDI/ISO 3950)** con presupuesto a caja, **Visor DICOM PACS** nativo (WW/WL, mediciones en mm) y **Bóveda Zero-Trust** con proxy autenticado (`NOM-004`).
8. **Catálogo Universal 3NF Server-Side y Migración Blindada "Fricción Cero":** Catálogos de servicios/insumos rápidos y normalizados por organización, más transición en 3 pasos (*Auditoría Estructural → Migración Encriptada → Arranque Guiado y capacitación en vivo al personal*) desde Excel o software previo.

### 🟡 Configurable / Proyecto a Medida (No Prometer "En 1 Clic")
- Facturación CFDI 4.0 nativa integrada al cobro.
- Flujos/bots masivos automatizados vía WhatsApp Business API *(aclarar: el envío en tiempo real de recetas/recibos/consentimientos por WhatsApp SÍ es 🟢 hoy)*.
- Telemedicina nativa y Copiloto IA embebido en tiempo real *(hoy cuenta con Prompt de Auditoría IA en Resumen Ejecutivo)*.
- Conectores externos HL7 / FHIR / API REST para laboratorios externos.

---

## 3. Recorrido de Demo Guiada B2B (25–30 min sobre Vistas Reales)

| Minuto | Paso en Pantalla | Objetivo Consultivo / ROI |
| :--- | :--- | :--- |
| `00:00 - 04:00` | **Matriz Dinámica RBAC (`views/gestion_permisos_roles.pl`) + Menú Dinámico** | Mostrar control real: cómo se definen permisos `C/R/U/D` por rol y usuario en segundos sin miedo a fugas internas ni bloqueos accidentales. |
| `04:00 - 08:30` | **Agenda Multi-Médico y Espacios (`views/agenda_main.pl`)** | Enseñar horario de sucursal vs. horario de cada médico, filtro multi-médico/consultorios, anti-colisión y Renta de Espacios. |
| `08:30 - 13:30` | **Consulta SOAP 6 Pasos + Dictado Voz + DICOM PACS / Odontograma 3D** | Mostrar adopción médica real ("Fricción Cero"): el especialista dicta, revisa radiografías DICOM o marca Odontograma 3D y cumple NOM-004/151 sin perder tiempo. |
| `13:30 - 17:30` | **Entrega WYSIWYG en Tiempo Real (Correo + WhatsApp + QR) y Portal del Paciente** | Demostrar experiencia premium de marca clínica: receta, consentimiento y recibo con membrete institucional en 1 clic. |
| `17:30 - 22:00` | **Caja Rápida Multi-Tarifa + Liquidación de Honorarios (`generar_recibo.pl` / `finanzas.pl`)** | Atacar el dolor financiero número 1: multi-tarifa sin errores y cálculo exacto de honorarios/comisiones con recibo auditable. |
| `22:00 - 26:00` | **Resumen Ejecutivo 2 Páginas Carta + Prompt IA + Comunicación Masiva Anti-SPAM** | Mostrar la vista del Socio Director: corte semanal al centavo en 2 hojas Carta + motor de campañas para reactivar pacientes y comunicar al equipo. |
| `26:00 - 30:00` | **Plan de Migración Blindada + Siguiente Paso Comercial** | Desactivar el miedo al cambio operativo y acordar diagnóstico de usuarios/módulos para cotización `[PRECIO_PLAN]`. |

---

## 4. Diseño de Funnel y Calibración de Entregables (Nivel 2)

- **Funnel B2B Clínicas (Ciclo típico 2–4 semanas):**
  1. **TOFU:** Prospección dirigida a Socios/Directores atacando fugas de caja, honorarios manuales y desorden multi-médico.
  2. **MOFU:** Llamada de Descubrimiento SPIN (15 min) + cuantificación de dolores (médicos, volumen de citas, recepción, pérdida por no-shows/fugas).
  3. **Demo Guiada Multi-Rol (25–30 min):** Idealmente con Socio/Admin + representante médico o recepción.
  4. **BOFU:** Propuesta Comercial a la medida (`[PRECIO_PLAN]`) + Cronograma de Migración Blindada + Cierre y Arranque Guiado.
- **Calibración de Extensión (Punto 7):**
  - **Guiones:** `~140 palabras/min` con marcas `[MM:SS]`.
  - **Propuestas / Executive Summaries:** `~450–500 palabras/página Carta`, estructuradas en *Diagnóstico → Arquitectura Solución → Plan de Migración → Inversión (`[PRECIO_PLAN]`) y Próximos Pasos*.
  - **Decks:** Separar slides con `---` (*Título | Mensaje Clave | Vista Real de OSpulso | Guion del Consultor*).
  - **Correos Copy:** Variables `{{nombre}}`, `{{clinica}}`, `{{medico}}`, `{{fecha}}` y asunto `<55 caracteres` compatible con Termómetro Anti-SPAM.

---

## 5. Slots Extensibles (Mantenimiento Futuro — NO Inventar Datos Mientras Estén Vacíos)

### [SLOT EXTENSIBLE] Matriz de Planes, Precios y Promociones Vigentes
- **Estado actual:** Cotización consultiva a la medida según médicos/usuarios y módulos (`[PRECIO_PLAN]`, `[ROI_ESTIMADO]`).

### [SLOT EXTENSIBLE] Evidencia Social, Casos de Éxito y Benchmarks Reales MX
- **Estado actual:** Pendiente de carga verificada. **Prohibido inventar testimonios o porcentajes ficticios.**

### [SLOT EXTENSIBLE] Battlecards Competitivas MX
- **Estado actual:** Pendiente de carga. Mantener foco en diferenciadores verificables (RBAC híbrido + Multi-Tarifa + Liquidación de Honorarios + Resumen Ejecutivo 2 págs + DICOM/Odontograma 3D + Comunicación Masiva Anti-SPAM).

### [SLOT EXTENSIBLE] Tabla de Sub-verticales y Plugins SOAP
| Sub-vertical | Dolor Principal | Módulos Estrella OSpulso |
| :--- | :--- | :--- |
| **Policlínica / Centro de Especialidades** | Múltiples médicos, liquidación manual de honorarios, recepción sin límites claros | Matriz RBAC + Agenda Desacoplada + Caja Multi-Tarifa + Honorarios + Resumen Ejecutivo 2 págs |
| **Clínica Dental Multi-Sillón** | Presupuestos perdidos entre odontólogos, seguimiento de tratamientos abiertos, RX dispersas | Odontograma 3D FDI + Evolución + Visor DICOM + Inyección a Caja + Comunicación Masiva |
| **Centro de Diagnóstico / Imagenología** | Alta rotación de estudios, entrega lenta de resultados, múltiples tarifas | Visor DICOM PACS + Bóveda Zero-Trust + Portal Paciente + Envío WhatsApp/Correo WYSIWYG + Multi-Tarifa |
| **Clínica con Renta de Consultorios** | Control de disponibilidad de espacios físicos por hora y pagos por médico | Módulo Renta de Espacios + Agenda Multi-Recurso + Control de Ingresos/Egresos |
| *(Agregar nuevas especialidades conforme se publiquen plugins en `views/partials/especialidades/`)* | — | — |
