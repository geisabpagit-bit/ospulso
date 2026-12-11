# Playbook Comercial — Nivel Básico (Consultorios Individuales · SMB Pequeñas)

> **Base Documental Verificada:** `docs/01_architecture/02_ospulso_master_blueprint.md`, `docs/03_modules_and_workflows/atencion_medica_y_consultas.md`, `docs/03_modules_and_workflows/odontograma_digital_plus.md`, `docs/03_modules_and_workflows/visor_medico_y_dicom.md`, `docs/03_modules_and_workflows/comunicacion_y_correos_masivos.md`, `docs/04_standards_and_ops/guia_estilo_ui_ux.md`, `ospulso.com`, `polymorphic-soap-plugins` y `rbac-security-access`.

---

## 1. Propuesta de Valor Central (Nivel 1)

**"Tu consultorio completo en la palma de la mano: sin ruido hospitalario, con orden 5S, cumplimiento NOM-004 y entrega instantánea por Correo y WhatsApp."**

A diferencia de un software hospitalario sobrecargado o de carpetas de Excel/libretas dispersas, OSpulso adapta automáticamente su interfaz para un **Consultorio Individual**: oculta selectores innecesarios (como multi-médicos, sucursales ajenas o convenios públicos `CXC Estado`) y le entrega a un solo profesional herramientas de clínica premium.

---

## 2. Semáforo de Capacidades (Veracidad Comercial)

### 🟢 Disponibles Hoy en Producción (Argumentos Seguros 100%)
1. **Role Switcher en 1 Clic (`Modo Médico` ↔ `Modo Administrador`):** Cambia entre atender pacientes y administrar finanzas/catálogos en `<300 ms` sin cerrar sesión ni usar dos cuentas. Tu cédula profesional se imprime automáticamente en recetas y consultas. Operación directa sobre **Sucursal Raíz (Sucursal 0)** con 1 consultorio físico + modalidad Virtual.
2. **Expediente Clínico 5.0 (Wizard SOAP de 6 Pasos) + Dictado por Voz Universal:** Flujo guiado en 3 fases (*Antes, Durante, Cierre*) bajo `NOM-004-SSA3-2012` y `NOM-024-SSA3-2012`, firma y sellado `NOM-151`, dictado por voz en **todos los campos narrativos** para dejar de teclear por la noche, candado inteligente de consentimientos informados (cero fricción si es consulta ordinaria; firma obligatoria si hay procedimiento) y protección anti-consultas duplicadas.
3. **Odontograma Digital Plus 3D (FDI / ISO 3950):** Modelado anatómico en porcelana 3D de las 32 piezas + mapa vectorial interactivo de 5 caras, evolución clínica ("Antes y Después") sin borrar el diagnóstico inicial, y **presupuesto automático inyectado directo a caja**.
4. **Visor DICOM PACS Nativo:** Carga, previsualiza e inspecciona radiografías periapicales/panorámicas, ultrasonidos y estudios `.dcm`, JPG, PNG o WEBP directo en el expediente en entorno oscuro clínico con ajuste **WW/WL, Zoom, Pan, Rotación y mediciones en mm** (sin pagar visores externos).
5. **Portal del Paciente + Entrega Documental WYSIWYG en Tiempo Real (Correo y WhatsApp):**
   - **Portal del Paciente:** Imagen de consultorio de primer nivel donde el paciente consulta sus citas, **recetas**, **archivos complementarios** (Bóveda Zero-Trust de laboratorios/estudios), imagenología, odontogramas, historial financiero y consentimientos digitales.
   - **Envío en Tiempo Real (Correo + WhatsApp):** Al emitir una receta, consentimiento o recibo de consultorio, se envía al instante por **correo electrónico y WhatsApp** con fidelidad **WYSIWYG 1:1** (pantalla = mensaje = PDF Hoja Carta exacto sin páginas huérfanas, con el membrete de tu consultorio y **Validador Público QR `ospulso.com`**).
6. **Centro de Comunicación Masiva Anti-SPAM (`views/comunicacion_masiva.pl`):** *"El sistema se paga solo reactivando pacientes que ya te conocen."* Envía campañas 1-a-1 personalizadas (`{{nombre}}`, `{{clinica}}`, `{{medico}}`, `{{fecha}}`) exclusivamente a **tus pacientes atendidos** (respetando Secreto Profesional y NOM-024): limpiezas semestrales, chequeos anuales, cuidados post-tratamiento y avisos de días festivos/vacaciones, con **Termómetro Anti-SPAM**, plantillas listas en 1 clic, envío sin CC/BCC y auditoría de entrega.
7. **Migración Blindada desde Excel ("Fricción Cero"):** Protocolo en 3 pasos (*Auditoría Estructural → Migración Encriptada → Arranque Guiado*) para migrar el padrón de pacientes y servicios sin perder históricos ni frenar consultas.
8. **Agenda Inteligente Viva + Regla de los 3 Clics (Móvil 48px):** Anti-colisión en tiempo real, 7 estados de cita codificados por color, navegación *Agenda → Paciente → Expediente* en menos de 3 clics desde celular, tablet o computadora.
9. **Cobro Directo en Consultorio y Arqueo Limpio:** Cobro sin ventanilla hospitalaria, catálogo personalizable, Recibo de Consultorio en 1 sola Hoja Carta exacta, control de ingresos reales vs. gastos y **Seguridad Zero-Trust** (estudios protegidos tras proxy autenticado `NOM-004`, obra registrada ante **INDAUTOR**).

### 🟡 Configurable / Proyecto a Medida (No Prometer "En 1 Clic")
- Facturación electrónica CFDI 4.0 nativa.
- Chatbots / recordatorios masivos automatizados vía WhatsApp Business API *(aclarar: el envío en tiempo real de recetas/recibos/consentimientos por WhatsApp SÍ es 🟢 hoy)*.
- Telemedicina con videollamada embebida.
- Copiloto IA embebido dentro de la nota *(hoy existe el generador de Prompt de Auditoría IA en Resumen Ejecutivo)*.

---

## 3. Recorrido de Demo Guiada (15–20 min sobre Vistas Reales)

| Minuto | Paso en Pantalla | Objetivo Emocional / Comercial |
| :--- | :--- | :--- |
| `00:00 - 02:30` | **Agenda Viva (`views/agenda_main.pl`)** | Mostrar orden 5S, anti-colisión y la **Regla de los 3 Clics** desde móvil/desktop. |
| `02:30 - 04:00` | **Role Switcher 1-Clic** | Demostrar que en `<300 ms` alterna entre `Modo Médico` y `Modo Admin` sin cerrar sesión. |
| `04:00 - 08:30` | **Consulta SOAP 6 Pasos + Dictado por Voz (`render_consultas_privado.pl`)** | Dictar en vivo un motivo/hallazgo y mostrar el candado inteligente NOM-004 + firma NOM-151. |
| `08:30 - 11:30` | **Odontograma 3D FDI (`render_visor_odontograma.pl`) y/o Visor DICOM PACS (`render_visor_medico.pl`)** | Momento diferencial técnico: marcar una pieza 3D (o medir en una RX DICOM) y ver cómo el presupuesto pasa directo a caja. |
| `11:30 - 14:30` | **Momento ¡WOW!: Recibo/Receta → Correo + WhatsApp WYSIWYG → Portal del Paciente** | Emitir receta o recibo Carta 1:1 con QR `ospulso.com`, enviarlo por WhatsApp/Correo en tiempo real y mostrarlo disponible en el Portal del Paciente con archivos complementarios. |
| `14:30 - 17:00` | **Comunicación Masiva Anti-SPAM (`comunicacion_masiva.pl`)** | Mostrar cómo una campaña de chequeo anual o limpieza semestral a pacientes dormidos recupera la inversión mensual. |
| `17:00 - 20:00` | **Cierre Anti-Fricción: Migración desde Excel + Cotización a la Medida** | Eliminar miedo al cambio (*Fricción Cero*) y agendar arranque / envío de cotización `[PRECIO_PLAN]`. |

---

## 4. Diseño de Funnel y Calibración de Entregables (Nivel 1)

- **Funnel SMB Pequeñas (Ciclo corto 1–7 días):**
  1. **TOFU (Atracción):** Video/mensaje corto atacando 1 dolor agudo (dictado por voz, Odontograma 3D o envío por WhatsApp con QR).
  2. **MOFU (Calificación):** Mini-diagnóstico SPIN de 5 minutos por WhatsApp o llamada rápida.
  3. **BOFU (Cierre):** Demo Guiada de 15–20 min + Plan de Migración desde Excel + Cotización `[PRECIO_PLAN]`.
- **Calibración de Extensión (Punto 7):**
  - **Guiones hablados:** `~140 palabras/min` con bloques `[MM:SS]`. Ej: Pitch 60s (`~140 pal`), Llamada 5 min (`~700 pal`), Demo 15 min (`~2,100 pal` estructurada en bloques).
  - **Documentos por páginas:** `~450–500 palabras/página Carta`, secciones con subtítulos claros y CTA final.
  - **Decks / Presentaciones:** Separar cada diapositiva con `---` indicando: *Número y Título | Mensaje Clave (máx. 3 bullets) | Visual de Pantalla OSpulso | Guion del Orador*.
  - **Correos Copy:** Usar `{{nombre}}`, `{{clinica}}`, `{{medico}}`, `{{fecha}}` y asunto `<55 caracteres` libre de spam words.

---

## 5. Slots Extensibles (Mantenimiento Futuro — NO Inventar Datos Mientras Estén Vacíos)

### [SLOT EXTENSIBLE] Matriz de Planes, Precios y Promociones Vigentes
- **Estado actual:** Cotización consultiva a la medida (`[PRECIO_PLAN]`, `[LINK_DEMO]`).
- *Instrucción de mantenimiento:* Cuando se definan tarifas públicas, descuentos anuales o convenios con colegios médicos/dentales, documentar aquí sin alterar la estructura de `SKILL.md`.

### [SLOT EXTENSIBLE] Evidencia Social, Casos de Éxito y Benchmarks Reales MX
- **Estado actual:** Pendiente de carga verificada. **Prohibido inventar testimonios o porcentajes ficticios.**
- *Instrucción de mantenimiento:* Anexar aquí testimonios aprobados con nombre/ciudad/especialidad y métricas comprobadas.

### [SLOT EXTENSIBLE] Battlecards Competitivas MX
- **Estado actual:** Pendiente de carga. Mantener comparaciones éticas basadas en hechos verificables (ej. Odontograma 3D + DICOM PACS + WYSIWYG WhatsApp/QR + Comunicación Masiva incluidos en una sola plataforma).

### [SLOT EXTENSIBLE] Tabla de Sub-verticales y Plugins SOAP
| Sub-vertical | Dolor Principal | Módulo Estrella OSpulso |
| :--- | :--- | :--- |
| **Odontología Individual** | Presupuestos perdidos, radiografías sueltas, pacientes que no vuelven a limpieza | Odontograma 3D FDI + presupuesto a caja + Visor DICOM + Comunicación Masiva semestral |
| **Medicina General / Familiar** | Notas lentas en computadora, miedo a revisión COFEPRIS, recetas perdidas | Wizard SOAP + Dictado por Voz + Recetas WYSIWYG por WhatsApp/QR + Portal del Paciente |
| **Especialista Privado** *(Gineco, Pediatría, Trauma, etc.)* | Estudios/ultrasonidos dispersos en WhatsApp personal, doble sombrero médico/admin | Visor DICOM PACS + Bóveda Zero-Trust + Role Switcher 1-clic + Consentimientos NOM-004 |
| *(Agregar nuevas especialidades conforme se publiquen plugins en `views/partials/especialidades/`)* | — | — |
