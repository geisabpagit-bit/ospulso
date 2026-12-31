---
title: "Operación Integral del CRM SaaS (Ejecutivo de Ventas) — Manual del Participante"
subtitle: "Manual de Capacitación — GEISABPA Plataformas Digitales de México"
folio: "CAP-2026-001"
version: "2.1"
date: "31/12/2026"
perfil: "Ejecutivo Ventas"
orientation: portrait
page_size: letter
margins: "26mm 18mm 22mm 18mm"
first_page_header: false
font_family: "'Helvetica Neue', Helvetica, Arial, sans-serif"
colors:
  primary: "#0f2542"
  secondary: "#1e3a5f"
  accent: "#0284c7"
  border_accent: "#2b6cb0"
  surface_light: "#f8fafc"
  surface_muted: "#f1f5f9"
  text_main: "#1e293b"
  text_muted: "#475569"
text_align: justify
header_running: "GEISABPA PLATAFORMAS DIGITALES DE MÉXICO | FOLIO: CAP-2026-001"
footer_running: "Sierra Madre Oriental #163, Col. La Pradera, GAM, CDMX | israel.garay@gmail.com | pdigitalesm.com | Página {{page}} de {{pages}}"
---

# Operación Integral del CRM SaaS (Ejecutivo de Ventas) — Manual del Participante
**Marca:** OSpulso | **Modalidad:** Formación en línea (Híbrida / Práctica en entorno OSpulso) | **Duración estimada:** 3 horas  
**Versión:** v2.1 | **Fecha de actualización:** 31/12/2026 | **Alineación de referencia:** Estructura EC0366 (CONOCER)

---

## 1. Bienvenida y encuadre del curso

### 1.1 ¿Por qué este curso importa en tu trabajo?
Cada clínica o consultorio que contrata OSpulso depende de un alta técnica sin errores, una sincronización limpia hacia el CRM y un seguimiento puntual de suscripciones, cobranza y soporte. Un paso omitido —como alterar un tenant productivo protegido o mezclar prospectos no cerrados con organizaciones activas— frena tus cierres y compromete la operación del cliente. Este manual te entrena con tareas reales para operar tu cartera de principio a fin con precisión y cero retrabajos.

### 1.2 Objetivo general
Al finalizar el curso, el participante será capaz de ejecutar el ciclo completo de incorporación comercial, sincronización desacoplada y gestión posventa de clientes en el CRM SaaS de OSpulso —desde el alta en el Configurador SaaS hasta la cobranza, soporte bidireccional y reportes gerenciales— cumpliendo con el blindaje del Tenant Satélite (`#723800` / `#965257`), la conciliación exacta de pagos y las fronteras RBAC del perfil **Ejecutivo Ventas**.

### 1.3 Perfil de ingreso y requisitos técnicos
* **Conocimientos/experiencia previa:** Nociones básicas de prospección B2B/SaaS, seguimiento de cartera comercial y manejo estándar de navegador web y archivos PDF/Excel.
* **Equipo y conectividad:** Computadora de escritorio, laptop o tableta con navegador actualizado (Chrome, Edge o Safari), conexión estable a internet (mínimo 5 Mbps) y lector PDF.
* **Plataforma y accesos:** Cuenta activa de **Ejecutivo Ventas** en OSpulso (`login.html`), acceso al módulo **Ventas → Capacitación** (`crm_capacitacion.pl`) y credenciales de prueba autorizadas para ejecutar prácticas sin afectar organizaciones productivas.

### 1.4 Cronograma y ponderación general

| Unidad / Módulo | Tema central | Tiempo estimado | Evidencia principal | Ponderación |
| :--- | :--- | :---: | :--- | :---: |
| **Unidad 1** | Blindaje Satélite (`#723800`), Alta Técnica en `crm_ventas.pl` y Sincronización al CRM | 50 min | Organización de prueba sincronizada (`CLI-XXXX`) + captura de acceso `login.html` | 25% |
| **Unidad 2** | Gestión de Suscripciones 1:N, Cobranza SaaS Aislada y Comunicaciones | 60 min | Folio `SUB-XXXX`, pago conciliado (`PAG-XXXX`), comprobante PDF y log `COM-XXXX` | 30% |
| **Unidad 3** | Mesa de Atención a Clientes (Tickets ⇄ Portal), Adjuntos y Reportes Gerenciales | 40 min | Ciclo completo de ticket (`TKT-XXXX`) con adjunto + reporte Excel/PDF exportado | 20% |
| **Cierre** | Caso Integrador de Cartera y Plan de Transferencia (Días 1–30) | 30 min | Expediente 360° conciliado (`$0.00` de saldo) + tabla de compromiso días 1–30 | 25% |

### 1.5 Reglas de convivencia, participación y soporte
* **Netiqueta y comunicación comercial:** Toda comunicación enviada a clientes desde **Comunicaciones** o **Atención Clientes** debe redactarse con lenguaje profesional, claro y verificando siempre destinatario y vigencia antes de emitir.
* **Originalidad, entregas y respaldo:** Las prácticas deben realizarse exclusivamente sobre organizaciones de prueba designadas; queda estrictamente prohibido probar altas, suspensiones o borrados sobre el Tenant Satélite `#723800` y su sucursal `#965257`. Las evidencias en PDF/imagen no deben superar 5 MB por archivo ni estar dañadas.
* **Mesa de ayuda / Tutoría:** Para incidencias técnicas o dudas operativas del curso, reportar a **Administrador Global** vía correo institucional (`israel.garay@gmail.com`) en horario laboral (lunes a viernes de 09:00 a 18:00 h CDMX, SLA de respuesta hábil: 24 horas).

---

## 2. Cómo navegar este manual y la plataforma

* **Íconos de guía:** `[Diagnóstico]` · `[Lectura/Video]` · `[Caso práctico]` · `[Evidencia]` · `[Tip en campo]`.
* **Ruta principal en OSpulso:** Al iniciar sesión como **Ejecutivo Ventas**, tu punto de arranque diario es **Dashboard CRM** (primer ítem del menú lateral izquierdo). Dentro del acordeón **Ventas** encontrarás las bibliotecas **Deck Comercial** y **Capacitación**, seguidas de la suite operativa **CRM SaaS** (Clientes y Prospectos, Productos y Planes, Suscripciones, Cobranza y Fact., Comunicaciones, Atención Clientes y Reportes Gerenciales).
* **Actualización bajo demanda:** Si el sistema incorpora mejoras, ingresa a **Ventas → Capacitación** (`crm_capacitacion.pl`) y haz clic en el ícono **Actualizar** para recompilar al instante las versiones HTML5 y PDF oficiales desde esta fuente única de verdad.
* **Verificación de recursos:** Si un visor HTML5, PDF o enlace no abre en OSpulso, repórtalo a `israel.garay@gmail.com` indicando: Unidad, Nombre del recurso/módulo, Navegador y Captura de pantalla.

---

## 3. Unidad 1: Blindaje Satélite, Alta Técnica y Sincronización al CRM

### 3.1 Propósito y competencia esperada
* **Resultado de aprendizaje:** Al concluir esta unidad, podrás dar de alta correctamente una nueva organización SaaS en `crm_ventas.pl`, validar su acceso en `login.html` e incorporarla de forma desacoplada a tu cartera en `crm_clientes.pl` sin duplicados ni afectación al tenant productivo blindado.
* **Conexión con tu experiencia:** ¿Qué diferencia operativa existe entre un prospecto que apenas pidió cotización y una clínica que ya cerró venta y necesita entrar hoy a `login.html`?

### 3.2 Diagnóstico rápido (no ponderado)
`[Diagnóstico]` Responde en 2 minutos antes de abrir el módulo:
1. Un consultorio te pide probar OSpulso mañana: ¿en cuál vista debes registrarlo primero (`crm_ventas.pl` o `crm_clientes.pl`) y qué botón debes presionar después para verlo en el CRM SaaS?
2. Autoevaluación de confianza inicial en el alta multi-tenant y blindaje `#723800`: **Baja / Media / Alta**.

### 3.3 Contenido esencial (enfoque aplicado)
> **Idea clave:** El alta técnica en `crm_ventas.pl` crea la organización operativa (`dat/negocios.dat` + acceso en `login.html`), mientras **Sincronizar Tenants** en `crm_clientes.pl` la copia en modo solo-lectura a la bóveda comercial `/dat/crm/` sin alterar producción.

* **Flujo obligatorio de 5 pasos en campo:**
  1. **Respeto al Tenant Protegido (`#723800` y sucursal `#965257`):** Operan en **Modo Satélite / Híbrido**. Puedes gestionar su cobranza, suscripciones, comunicaciones y tickets en `/dat/crm/`, pero nunca se suspenden, bloquean ni eliminan en *Hard Delete*.
  2. **Decisión Prospecto vs Cliente listo para operar:** Si solo es contacto comercial sin acceso aún, regístralo como **Prospecto** en **Clientes y Prospectos** (`crm_clientes.pl`). Si ya requiere acceso en `login.html`, ve directo al paso 3.
  3. **Alta Técnica en `crm_ventas.pl`:** Abre **Ventas → CRM Ventas** (`views/crm_ventas.pl`), completa **«Configurador SaaS — Nueva Organización»** (datos generales, domicilio/CLUES, naturaleza jurídica, capacidades y perfil de **Administrador Organización**).
  4. **Validación de acceso en `login.html`:** Previa validación/entrega de correo y contraseña inicial, el administrador del cliente ya puede iniciar sesión en `login.html` y visualizará de inmediato **Soporte / Tickets** en su menú lateral.
  5. **Sincronización desacoplada (`Sincronizar Tenants`):** Ingresa a **Ventas → Clientes y Prospectos** (`views/crm_clientes.pl`) y haz clic en **«Sincronizar Tenants»** para copiar tus nuevas organizaciones a `crm_clientes.dat` con folio `CLI-XXXX`.
* `[Tip en campo]` Utiliza **Ventas → Deck Comercial** (`crm_ventas.pl?seccion=deck_comercial`) antes del cierre para entregar presentaciones HTML5/PDF y guiones de correo o WhatsApp sin improvisar precios ni alcances.
* **Recursos en plataforma asociados:** `views/crm_ventas.pl` (Configurador SaaS y Deck Comercial) y `views/crm_clientes.pl` (Sincronizar Tenants y Expediente 360°) — 20 min.

![Menú lateral de Ventas (CRM Ventas, Deck Comercial y Capacitación) y pantalla principal de CRM Ventas Corporativo para el alta de nuevas organizaciones](assets/CAP-2026-001/01_alta_configurador_saas.jpg)

![Directorio de Clientes y Prospectos CRM mostrando el botón Sincronizar Tenants, KPIs de cartera y tabla unificada](assets/CAP-2026-001/02_clientes_sincronizar_tenants.jpg)

### 3.4 Actividades de aprendizaje

| Actividad | Modalidad | Instrucciones breves | Entregable / Formato | Tiempo est. |
| :--- | :--- | :--- | :--- | :---: |
| **A1.1** Alta técnica y acceso | Individual | `[Caso práctico]` 1) Registra una clínica ficticia de prueba en `crm_ventas.pl`. 2) Confirma su ingreso en `login.html` con el correo creado. | Captura de login exitoso + ID de organización | 15 min |
| **A1.2** Sincronización y ficha 360° | Individual | `[Evidencia]` 1) En `crm_clientes.pl` haz clic en **Sincronizar Tenants**. 2) Verifica el folio `CLI-XXXX`, abre su **Expediente 360°** y confirma que el cliente aparece asignado a tu usuario. | Folio `CLI-XXXX` + captura de Expediente 360° | 15 min |

### 3.5 Criterios de evaluación de la unidad
* **Evidencia:** Folio `CLI-XXXX` visible en `crm_clientes.pl` con acceso validado en `login.html`.
* **Qué se revisará:** Datos fiscales/CLUE completos sin duplicidad de RFC ni nombre comercial, sincronización limpia sin mutar `#723800`/`#965257` y correcta asignación a la cartera del ejecutivo.
* **Umbral mínimo:** 100% de los pasos A1.1 y A1.2 verificables en entorno de pruebas.

### 3.6 Cierre de unidad (check de avance)
- [ ] Revisé el flujo oficial de 5 pasos y la regla del Tenant Satélite `#723800` / `#965257`.
- [ ] Ejecuté el alta en `crm_ventas.pl`, probé `login.html` y sincronicé el tenant en `crm_clientes.pl`.
- [ ] Identifiqué cuándo registrar un prospecto en `crm_clientes.pl` frente a un alta técnica en `crm_ventas.pl`.

---

## 4. Unidad 2: Suscripciones 1:N, Cobranza SaaS Aislada y Comunicaciones

### 4.1 Propósito y competencia esperada
* **Resultado de aprendizaje:** Al concluir esta unidad, podrás contratar suscripciones independientes para un cliente, conciliar cargos y pagos con emisión de comprobante PDF WYSIWYG y enviar comunicaciones auditables desde las 11 plantillas base sin cruzar datos con finanzas clínicas.
* **Conexión con tu experiencia:** ¿Cómo evitas que un cliente que ya pagó su renovación mensual quede marcado con adeudo o reciba por error un aviso de suspensión?

### 4.2 Diagnóstico rápido (no ponderado)
`[Diagnóstico]` Responde en 2 minutos:
1. Si un cliente contrata un **Plan Clínico Mensual** y aparte un módulo adicional anual, ¿debes sobrescribir la primera suscripción o crear una segunda suscripción independiente?
2. Autoevaluación de confianza en cobranza SaaS, parcialidades y comprobantes PDF: **Baja / Media / Alta**.

### 4.3 Contenido esencial (enfoque aplicado)
> **Idea clave:** La cobranza del CRM SaaS (`/dat/crm/crm_cargos.dat` y `crm_pagos.dat`) está 100% aislada de la caja clínica de los clientes; todo movimiento de suscripción, pago o eliminación por error deja rastro en `crm_auditoria.dat`.

* **Operación paso a paso de los módulos comerciales:**

| Módulo en Menú | Acciones Permitidas al Ejecutivo Ventas | Candados y Buenas Prácticas |
| :--- | :--- | :--- |
| **Productos y Planes** (`crm_planes.pl`) | Consultar productos (`PRD-`), planes (`PLN-`), periodicidades, precios base y días de gracia. | Verifica vigencia y precio base antes de cotizar o contratar. |
| **Suscripciones** (`crm_suscripciones.pl`) | Crear **Nueva Suscripción SaaS** (1:N), editar, renovar, cambiar plan, ajustar gracia/excepción de no-bloqueo, desbloquear acceso SaaS y eliminar suscripciones creadas por error. | Toda baja por error exige motivo auditable. Prohibido bloquear `#723800`/`#965257`. |
| **Cobranza y Fact.** (`crm_cobranza.pl`) | Emitir cargos (`CRG-`), eliminar cargos erróneos, registrar pagos totales o parciales (`PAG-`), aplicar saldos a favor, imprimir **Comprobante PDF WYSIWYG** y registrar facturas documentales (UUID/PDF/XML). | Comprueba siempre que el saldo del cargo baje a `$0.00` tras aplicar el pago. |
| **Comunicaciones** (`crm_comunicaciones.pl`) | Redactar/enviar correos usando las **11 plantillas base**, previsualizar en WYSIWYG y revisar la bitácora aislada (`COM-`). | En entorno local sin SMTP el estado `Fallback Local` es normal y seguro. |

* `[Tip en campo]` Usa el botón **Ir al Expediente 360°** desde cualquier Drawer de Suscripciones o Cobranza para validar en una sola pantalla las pestañas *Suscripciones*, *Cobranza*, *Comunicaciones* y *Atención* antes de llamar al cliente.
* **Recursos en plataforma asociados:** `views/crm_planes.pl`, `views/crm_suscripciones.pl`, `views/crm_cobranza.pl` y `views/crm_comunicaciones.pl` — 25 min.

![Gestor de Suscripciones SaaS 1:N con cálculo automático de MRR, estados dinámicos y control de acceso desacoplado](assets/CAP-2026-001/03_suscripciones_ciclo_vida.jpg)

![Módulo de Cobranza y Facturación SaaS aislado en /dat/crm/ con conciliación de cargos, pagos y comprobantes PDF](assets/CAP-2026-001/04_cobranza_conciliacion.jpg)

### 4.4 Actividades de aprendizaje

| Actividad | Modalidad | Instrucciones breves | Entregable / Formato | Tiempo est. |
| :--- | :--- | :--- | :--- | :---: |
| **A2.1** Suscripción y cargo | Individual | `[Caso práctico]` Sobre el cliente `CLI-XXXX` de la Unidad 1, crea una suscripción mensual en `crm_suscripciones.pl` y verifica/emite su cargo inicial en `crm_cobranza.pl`. | Folios `SUB-XXXX` y `CRG-XXXX` | 15 min |
| **A2.2** Pago, PDF y bienvenida | Individual | `[Evidencia]` Registra el pago total en `crm_cobranza.pl`, genera su **Comprobante PDF WYSIWYG** y envía la plantilla de **Bienvenida** desde `crm_comunicaciones.pl`. | Comprobante PDF + folio `PAG-XXXX` y `COM-XXXX` | 20 min |

### 4.5 Criterios de evaluación de la unidad
* **Evidencia:** Comprobante PDF descargado + folios `SUB-`, `CRG-`, `PAG-` y `COM-` conciliados en el Expediente 360°.
* **Qué se revisará:** Cálculo correcto de MRR según periodicidad, saldo final `$0.00` en el cargo pagado, ausencia de cargos duplicados y registro auditable en comunicaciones.
* **Umbral mínimo:** Conciliación exacta al centavo y comprobante PDF legible sin cortes.

### 4.6 Cierre de unidad (check de avance)
- [ ] Revisé el catálogo en `crm_planes.pl` y contraté una suscripción en `crm_suscripciones.pl`.
- [ ] Concilié un cargo con pago y descargué su Comprobante PDF en `crm_cobranza.pl`.
- [ ] Envié una comunicación desde las plantillas base y verifiqué su folio en `crm_comunicaciones.pl`.

---

## 5. Unidad 3: Atención a Clientes (Tickets con Adjuntos), Reportes y Fronteras RBAC

### 5.1 Propósito y competencia esperada
* **Resultado de aprendizaje:** Al concluir esta unidad, podrás atender de forma bidireccional los tickets levantados por tus clientes (incluyendo imágenes y PDFs adjuntos sin fugar notas internas), generar los 10 reportes gerenciales de tu cartera y operar estrictamente dentro de los límites RBAC de tu rol.
* **Conexión con tu experiencia:** Si necesitas dejar una observación interna sobre un problema de cobranza en un ticket abierto por una clínica, ¿cómo aseguras que el cliente no la lea en su portal?

### 5.2 Diagnóstico rápido (no ponderado)
`[Diagnóstico]` Responde en 2 minutos:
1. ¿Cuál es el máximo de archivos e importe de peso permitido por envío en un ticket de soporte, y qué sucede con esos archivos si se elimina el ticket?
2. Autoevaluación de confianza diferenciando acciones de **Ejecutivo Ventas** vs **Administrador Global**: **Baja / Media / Alta**.

### 5.3 Contenido esencial (enfoque aplicado)
> **Idea clave:** Todo ticket creado por una organización desde **Soporte / Tickets** notifica automáticamente al **Administrador Global** y al **Ejecutivo de Ventas asignado**. Las **Notas internas** (y sus adjuntos) son invisibles al cliente; las **Respuestas** públicas notifican al solicitante por correo.

* **Reglas operativas de Tickets y Adjuntos (`crm_tickets.pl` ⇄ `soporte_tickets.pl`):**
  * **Adjuntos admitidos:** Imágenes (`JPG`, `JPEG`, `PNG`, `WEBP`) y `PDF`, **hasta 3 archivos por envío** (apertura y cada respuesta) y **máximo 5 MB por archivo**. Se resguardan en el árbol físico de la organización (`dat/tenants/<ID_ORG_MATRIZ>/tickets_adjuntos/<ID_TICKET>/`).
  * **Borrado en cascada:** Eliminar un ticket creado por error (con motivo auditable) borra automáticamente su hilo y todos sus archivos adjuntos físicos de la organización.
* **Los 10 Reportes Gerenciales de tu cartera (`crm_reportes.pl`):**
  * Filtra por rango de fechas, presets (*Histórico*, *Mes actual*, *Últimos 30d*, *Próximos 60d*) y producto, y exporta en **Copiar, Excel `.xlsx`, CSV, PDF o Imprimir**: *(1) Cartera y Conversión, (2) MRR/ARR por Plan, (3) Ingresos Cobrados Reales, (4) Cuentas por Cobrar / Aging, (5) Próximos Vencimientos, (6) Churn y Suspensiones, (7) Productividad Comercial, (8) Trazabilidad de Acceso SaaS, (9) Efectividad de Comunicaciones y (10) SLA de Tickets*.
* **Fronteras RBAC del perfil `Ejecutivo Ventas` (qué SÍ y qué NO puedes hacer):**

| Operación | Ejecutivo Ventas | Administrador Global |
| :--- | :---: | :---: |
| Alta en `crm_ventas.pl`, `Sincronizar Tenants`, Expediente 360° y **Soft Delete** (cartera propia) | **SÍ** | **SÍ** |
| Suscripciones, Cobranza, Comunicaciones, Tickets/Adjuntos y 10 Reportes (cartera propia) | **SÍ** | **SÍ** |
| Ejecutar **Hard Delete** definitivo de una organización | **NO (Bloqueado `403`)** | **SÍ (excepto `#723800`/`#965257`)** |
| Modificar `SYNC_ACCESO_NEGOCIOS`, ejecutar Cron real o gestionar cuentas de Ejecutivos | **NO** | **SÍ** |

* `[Tip en campo]` Al usar **Atención Clientes**, desmarca el interruptor *«Notificar esta respuesta por correo»* solo si ya confirmaste por teléfono con el cliente; al seleccionar **Nota interna**, el interruptor se oculta y desactiva automáticamente.
* **Recursos en plataforma asociados:** `views/crm_tickets.pl`, `views/soporte_tickets.pl` (sesión de prueba cliente), `views/crm_reportes.pl` y `views/crm_dashboard.pl` — 20 min.

![Mesa de Atención a Clientes (Tickets) mostrando origen Portal, indicador de archivos adjuntos y seguimiento auditable](assets/CAP-2026-001/05_tickets_adjuntos_soporte.jpg)

### 5.4 Actividades de aprendizaje

| Actividad | Modalidad | Instrucciones breves | Entregable / Formato | Tiempo est. |
| :--- | :--- | :--- | :--- | :---: |
| **A3.1** Ciclo de ticket y anti-fuga | Individual | `[Caso práctico]` Con la cuenta de prueba de la clínica, levanta un ticket en **Soporte / Tickets** adjuntando 1 imagen o PDF. Desde `crm_tickets.pl`, agrega 1 **Nota interna** y 1 **Respuesta** pública; comprueba en la sesión cliente que solo se ve la Respuesta. | Folio `TKT-XXXX` + verificación visual en portal cliente | 15 min |
| **A3.2** Reporte gerencial | Individual | `[Evidencia]` En `crm_reportes.pl`, ejecuta el reporte **3. Ingresos Cobrados Reales** del periodo actual y expórtalo a **PDF** o **Excel**. | Archivo exportado de `crm_reportes.pl` | 10 min |

### 5.5 Criterios de evaluación de la unidad
* **Evidencia:** Folio `TKT-XXXX` con respuesta pública/adjunto verificado + reporte gerencial exportado.
* **Qué se revisará:** Uso correcto de Nota interna vs Respuesta, respeto a límites de adjuntos (3 × 5 MB), conciliación del reporte de ingresos con el pago `PAG-XXXX` de la Unidad 2 y aplicación correcta de los límites RBAC.
* **Umbral mínimo:** 0 fugas de notas internas hacia el cliente y reporte exportado con cifras coincidentes.

### 5.6 Cierre de unidad (check de avance)
- [ ] Atendí un ticket con archivo adjunto validando que las Notas internas permanecen ocultas al cliente.
- [ ] Generé y exporté un reporte gerencial de mi cartera en `crm_reportes.pl`.
- [ ] Identifiqué con claridad las operaciones exclusivas del Administrador Global (Hard Delete, Cron real y `SYNC_ACCESO_NEGOCIOS`).

---

## 6. Evaluación integradora y plan de transferencia al puesto

### 6.1 Proyecto o caso final
`[Evidencia]` **Reto Integrador — Ciclo Completo de Cartera (30 min):** Partiendo de la clínica de prueba creada en la Unidad 1, demuestra en una revisión de 5 minutos sobre tu **Dashboard CRM** y el **Expediente 360°** del cliente:
1. Cliente sincronizado (`CLI-XXXX`) con perfil SaaS completo.
2. Suscripción activa (`SUB-XXXX`) con MRR visible en **Dashboard CRM** y **Reportes Gerenciales**.
3. Cargo conciliado en `$0.00` (`CRG-XXXX` + `PAG-XXXX`) con Comprobante PDF emitido.
4. Correo de bienvenida en bitácora (`COM-XXXX`) y ticket atendido (`TKT-XXXX`) con cierre limpio.

* **Criterio de acreditación global:** Calificación mínima aprobatoria de **85%** sumando las evidencias de las Unidades 1, 2, 3 y el Caso Integrador, más compromiso expreso de no intervención sobre el Tenant Satélite `#723800` / `#965257`.

### 6.2 Compromiso de aplicación (días 1–30)

| Acción concreta en mi puesto | Recurso/plantilla de OSpulso | Fecha meta | Indicador de éxito |
| :--- | :--- | :---: | :--- |
| Revisar alertas diarias al iniciar jornada | **Dashboard CRM** (`crm_dashboard.pl`) | Día 1 en adelante | 0 renovaciones vencidas sin seguimiento previo |
| Enviar Deck personalizado a cada prospecto calificado | **Deck Comercial** (`crm_ventas.pl?seccion=deck_comercial`) | Día 5 | 100% de demos con deck HTML5/PDF + guiones |
| Sincronizar el mismo día toda organización cerrada | **Sincronizar Tenants** (`crm_clientes.pl`) | Día 7 | 0 organizaciones en `crm_ventas.pl` sin folio `CLI-` |
| Conciliar pagos y entregar comprobante PDF el mismo día | **Cobranza y Fact.** (`crm_cobranza.pl`) | Día 15 | 100% de pagos cobrados con saldo conciliado y PDF |
| Responder tickets del portal de clientes dentro del SLA | **Atención Clientes** (`crm_tickets.pl`) | Día 30 | 100% de tickets atendidos en <24 h hábiles sin fugas internas |

---

## 7. Anexos

* **Glosario operativo esencial:**
  * **Tenant Satélite (`#723800` / `#965257`):** Organización productiva blindada en Modo Híbrido; administrable comercialmente en `/dat/crm/` pero inmune a bloqueos automáticos y Hard Delete.
  * **MRR / ARR:** *Monthly Recurring Revenue* (Ingreso Mensual Recurrente normalizado de suscripciones activas) y *Annual Recurring Revenue* (`MRR × 12`).
  * **Soft Delete vs Hard Delete:** *Soft Delete* archiva el cliente en el CRM de forma reversible sin tocar archivos clínicos (permitido al Ejecutivo); *Hard Delete* purga definitivamente la organización con respaldo NOM-004 (exclusivo del Administrador Global y prohibido para `#723800`/`#965257`).
  * **Aging (Antigüedad de cartera):** Clasificación de cuentas por cobrar vencidas (`Al corriente`, `1–15`, `16–30`, `31–60` y `+60 días`).
* **Plantillas y formatos integrados en OSpulso:** 11 plantillas base de correo (`crm_comunicaciones.pl`), Comprobante de Pago PDF WYSIWYG (`crm_cobranza.pl`), Decks Comerciales HTML5/PDF (`crm_ventas.pl?seccion=deck_comercial`) y este manual vivo (`crm_capacitacion.pl`).
* **Referencias vigentes:** Especificación funcional y arquitectura del CRM SaaS (`docs/03_modules_and_workflows/crm_saas_ventas.md`), estándares de seguridad RBAC y marco normativo mexicano aplicable a expedientes clínicos electrónicos (`NOM-004-SSA3-2012` y `NOM-024-SSA3-2012`).

<br><br><br>

---
Operación Integral del CRM SaaS (Ejecutivo de Ventas) — Manual del Participante  
GEISABPA Plataformas Digitales de México
