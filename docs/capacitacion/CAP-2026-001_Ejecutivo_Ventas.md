---
title: "Operación Integral del CRM SaaS — Perfil Ejecutivo de Ventas"
subtitle: "Manual de Capacitación — GEISABPA Plataformas Digitales de México"
folio: "CAP-2026-001"
version: "1.0"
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

# Operación Integral del CRM SaaS — Perfil Ejecutivo de Ventas
**Programa Oficial de Habilitación Comercial, Onboarding Multi-Tenant y Seguimiento Posventa en OSpulso**

| Campo | Detalle |
| :--- | :--- |
| **Código / Folio** | `CAP-2026-001` |
| **Fecha de emisión** | `31 de diciembre de 2026` |
| **Modalidad / Duración** | `Presencial / En línea / Híbrida — 3 horas` |
| **Audiencia objetivo** | `Ejecutivos de Ventas y Fuerza Comercial OSpulso` |
| **Versión** | `1.0` |

> **Propósito del manual:** Establecer la fuente única de verdad operativa para el perfil **Ejecutivo de Ventas** en OSpulso SaaS, detallando el flujo oficial desde el alta técnica de una nueva organización y la sincronización desacoplada hacia el CRM hasta la administración completa de suscripciones, cobranza, comunicaciones, tickets posventa con adjuntos y reportes gerenciales dentro de sus fronteras RBAC.

---

## Índice

1. [1. Introducción y objetivos del curso](#1-introducción-y-objetivos-del-curso)
2. [2. Módulo 1: Alta de Organizaciones, Blindaje Satélite y Sincronización al CRM](#2-módulo-1-alta-de-organizaciones-blindaje-satélite-y-sincronización-al-crm)
3. [3. Módulo 2: Operación de los 7 Módulos CRM SaaS y Matriz de Acciones del Perfil](#3-módulo-2-operación-de-los-7-módulos-crm-saas-y-matriz-de-acciones-del-perfil)
4. [4. Evaluación, práctica y cierre](#4-evaluación-práctica-y-cierre)

---

## 1. Introducción y objetivos del curso

El CRM SaaS de OSpulso opera sobre una arquitectura desacoplada (`/dat/crm/`) diseñada para proteger la continuidad clínica de las organizaciones en producción mientras dota a la Fuerza de Ventas de trazabilidad comercial 360°, control de cartera, cobranza independiente, comunicación auditable y mesa de soporte bidireccional. Este manual constituye la guía oficial de consulta rápida y entrenamiento para todo **Ejecutivo de Ventas** autorizado en la plataforma.

* **Objetivo general:** Capacitar al Ejecutivo de Ventas para ejecutar de principio a fin el ciclo comercial y posventa de cada cliente en OSpulso —desde su aprovisionamiento multi-tenant hasta la cobranza, soporte y análisis gerencial— respetando los blindajes de producción y las fronteras de permisos RBAC.
* **Competencias a desarrollar:**
  * Ejecutar correctamente el flujo de 5 pasos: respeto al Tenant Satélite protegido (`#723800` / `#965257`), alta en el Configurador SaaS (`crm_ventas.pl`), habilitación de acceso en `login.html`, sincronización desacoplada (`Sincronizar Tenants`) y operación de cartera en el CRM.
  * Administrar de manera autónoma suscripciones 1:N, cobranza SaaS aislada, plantillas de comunicación, tickets bidireccionales con adjuntos (imágenes/PDF) y los 10 reportes gerenciales de su cartera.
  * Distinguir con precisión qué acciones están permitidas para el rol **Ejecutivo Ventas** y qué operaciones críticas permanecen reservadas exclusivamente al **Administrador Global**.

---

## 2. Módulo 1: Alta de Organizaciones, Blindaje Satélite y Sincronización al CRM

Antes de operar cualquier suscripción, cargo o ticket, el Ejecutivo de Ventas debe dominar la frontera entre el núcleo clínico-operativo de las organizaciones (`dat/negocios.dat`) y la bóveda comercial del CRM (`/dat/crm/`). Este desacoplamiento garantiza que el trabajo comercial jamás interrumpa la operación clínica diaria de un consultorio o clínica activa.

### 2.1 Regla de Oro: Tenant Protegido de Producción (`#723800` y sucursal `#965257`)

En producción existe un cliente estratégico cuya operación clínica se mantiene en **Modo Satélite / Híbrido** para garantizar cero interrupciones. Todo ejecutivo debe conocer y respetar este blindaje inmutable.

| Entidad Protegida | Identificador | Regla Operativa en el CRM |
| :--- | :--- | :--- |
| **Organización Matriz Productiva** | `#723800` | «Intocable por Cron, Control de Acceso y Hard Delete. Se gestiona de forma satélite en el CRM.» |
| **Sucursal Hija Vinculada** | `#965257` | «Resuelve automáticamente hacia su matriz `#723800` en soporte y reportes. Protegida al mismo nivel.» |
| **Matriz Global de Plataforma** | `#0` | «Uso exclusivo interno de plataforma. Prohibida cualquier baja o alteración.» |

> **Observación práctica:** El Ejecutivo de Ventas SÍ puede registrar suscripciones, cobranza, comunicaciones y atender tickets de soporte del cliente satélite en `/dat/crm/`, pero el sistema bloqueará automáticamente cualquier intento de bloqueo de acceso o eliminación destructiva sobre `#723800` y `#965257`.

### 2.2 Flujo Oficial de 5 Pasos para Incorporar un Cliente Nuevo

1. **Verificar si es Prospecto o Venta Cerrada:** Si el médico o clínica aún está en etapa de prospección y todavía no ingresará a OSpulso, regístralo como **Prospecto** en **Ventas → Clientes y Prospectos** (`crm_clientes.pl`) para no crear organizaciones vacías en producción. Si ya cerró venta o requiere acceso operativo, pasa directamente al paso 2.
2. **Registrar la organización en el Configurador SaaS (`crm_ventas.pl`):** Ingresa a **Ventas → CRM Ventas** (`views/crm_ventas.pl`), abre el formulario **«Configurador SaaS — Nueva Organización»** y captura datos generales, padrón CLUES/domicilio, naturaleza jurídica, capacidades habilitadas y cuenta de **Administrador Organización** (correo y contraseña inicial).
3. **Validación de acceso del cliente en `login.html`:** Al concluir el registro en `crm_ventas.pl`, la organización queda aprovisionada en `dat/negocios.dat` y su usuario administrador en `dat/usuarios.dat`. Previa entrega o validación de correo y credenciales, el cliente ya puede iniciar sesión desde `login.html` y contará de inmediato con la opción **Soporte / Tickets** en su menú lateral.
4. **Ejecutar «Sincronizar Tenants» en el CRM (`crm_clientes.pl`):** Ingresa a **Ventas → Clientes y Prospectos** (`views/crm_clientes.pl`) y haz clic en el botón **«Sincronizar Tenants»**. El motor lee `dat/negocios.dat` en modo solo-lectura (`IMPORT_READONLY`) y copia de forma desacoplada a tus organizaciones nuevas hacia `dat/crm/crm_clientes.dat` y `crm_clientes_perfil.dat`, sin duplicar clientes previos ni escribir en `dat/negocios.dat`.
5. **Iniciar la operación comercial en los 7 módulos del CRM:** En cuanto el cliente aparece visible en la tabla de **Clientes y Prospectos** con su folio `CLI-XXXX`, ya está habilitado su **Expediente 360°** y puede gestionarse íntegramente en los módulos de Planes, Suscripciones, Cobranza, Comunicaciones, Atención a Clientes y Reportes.

* **Buena práctica de prospección:** Complementa tu acercamiento comercial generando presentaciones personalizadas desde **Ventas → Deck Comercial** (`crm_ventas.pl?seccion=deck_comercial`), que genera paquetes HTML5, PDF y guiones de correo/WhatsApp listos para enviar.

---

## 3. Módulo 2: Operación de los 7 Módulos CRM SaaS y Matriz de Acciones del Perfil

Una vez sincronizado el cliente en **Clientes y Prospectos**, el Ejecutivo de Ventas dispone de un ecosistema completo en su menú lateral (**Dashboard CRM** en la raíz + acordeón **Ventas → CRM SaaS**), siempre acotado automáticamente a su propia cartera comercial.

### 3.1 Secuencia Operativa de los 7 Módulos + Tablero Diario

| # | Módulo en Menú | Acción Operativa Principal del Ejecutivo | Evidencia / Resultado Esperado |
| :--- | :--- | :--- | :--- |
| **0** | **Dashboard CRM** | Revisar al inicio del día KPIs de cartera, MRR/ARR y 6 alertas accionables (por vencer, vencidas, cobranza atrasada, tickets abiertos). | «Priorización inmediata de renovaciones y tickets críticos» |
| **1** | **Productos y Planes** | Consultar o mantener el catálogo de productos SaaS, periodicidades (Mensual/Trimestral/Anual), precios base y días de gracia predeterminados. | «Folio `PRD-XXXX` / `PLN-XXXX` listo para contratar» |
| **2** | **Suscripciones** | Contratar 1 o múltiples planes independientes para un cliente (`Nueva Suscripción SaaS`), renovar, cambiar plan, ajustar gracia/excepción de no-bloqueo, desbloquear acceso SaaS o eliminar una suscripción capturada por error. | «Folio `SUB-XXXX` con cálculo automático de MRR y estado efectivo» |
| **3** | **Cobranza y Fact.** | Emitir cargos manuales o por suscripción, eliminar cargos creados por error, registrar pagos totales o parciales, aplicar saldos a favor, imprimir **Comprobante PDF WYSIWYG** y registrar facturas documentales (UUID/PDF/XML). | «Folio `CRG-XXXX` / `PAG-XXXX` conciliado al centavo en `/dat/crm/`» |
| **4** | **Comunicaciones** | Redactar y enviar correos desde las 11 plantillas base (bienvenida, avisos de vencimiento, atraso, confirmación de pago, reactivación) con vista previa WYSIWYG y bitácora aislada. | «Registro `COM-XXXX` en `crm_comunicaciones_log.dat`» |
| **5** | **Atención Clientes** | Atender tickets internos o levantados por el cliente desde su portal (**Soporte / Tickets**), responder con notificación automática por correo, registrar **Notas internas** (invisibles al cliente) y adjuntar/descargar evidencias (imágenes o PDF, hasta 3 archivos × 5 MB por envío). | «Folio `TKT-XXXX` con trazabilidad completa y borrado en cascada de adjuntos» |
| **6** | **Reportes Gerenciales** | Generar y exportar (Copiar, Excel `.xlsx`, CSV, PDF o Imprimir) los 10 reportes gerenciales filtrados a su cartera comercial. | «Control exacto de MRR, ARR, Aging, Churn y SLA de tickets» |
| **7** | **Capacitación** | Consultar este manual en HTML5 o PDF y ejecutar el botón **Actualizar** para recompilarlo desde su fuente de verdad cada vez que existan mejoras en la plataforma. | «Manual `CAP-2026-001` siempre vigente y descargable» |

> **Observación práctica sobre Tickets y Adjuntos:** Cuando un usuario de una organización levanta un ticket desde su opción lateral **Soporte / Tickets**, el sistema notifica automáticamente por correo y alerta visual tanto al **Administrador Global** como al **Ejecutivo de Ventas asignado**. Las **Notas internas** (y cualquier imagen o PDF adjunto dentro de ellas) jamás se exponen al cliente. Al eliminar un ticket creado por error, el sistema purga automáticamente sus archivos físicos del árbol de la organización (`dat/tenants/<ID_ORG>/tickets_adjuntos/<ID_TICKET>/`).

### 3.2 Matriz Oficial de Acciones del Perfil `Ejecutivo Ventas` (Fronteras RBAC)

| Capacidad / Operación | Ejecutivo Ventas | Administrador Global | Observación de Seguridad |
| :--- | :---: | :---: | :--- |
| Alta de organización en `crm_ventas.pl` y `Sincronizar Tenants` | **SÍ (Cartera propia)** | **SÍ (Global)** | Aislamiento estricto por `ID_EJECUTIVO` |
| Ver **Expediente 360°**, editar cliente y aplicar **Soft Delete** (archivar/restaurar) | **SÍ (Cartera propia)** | **SÍ (Global)** | Soft Delete nunca borra archivos clínicos |
| Ejecutar **Hard Delete** definitivo de una organización | **NO** | **SÍ (excepto `#723800`/`#965257`)** | Bloqueado `403` en API para Ejecutivos |
| Crear/Renovar/Cambiar Plan/Desbloquear/Eliminar Suscripción (por error) | **SÍ (Cartera propia)** | **SÍ (Global)** | Toda eliminación exige motivo auditable |
| Emitir/Eliminar Cargo (por error), registrar Pagos y Comprobante PDF | **SÍ (Cartera propia)** | **SÍ (Global)** | Cero mezcla con finanzas clínicas CLUE |
| Atender Tickets, subir adjuntos (3 × 5 MB/envío) y eliminar tickets por error | **SÍ (Cartera propia)** | **SÍ (Global)** | Purga física automática de adjuntos |
| Cambiar `SYNC_ACCESO_NEGOCIOS`, ejecutar Cron real o gestionar Ejecutivos | **NO** | **SÍ** | Gobernanza exclusiva de plataforma |

---

## 4. Evaluación, práctica y cierre

Para validar el dominio operativo del CRM SaaS antes de gestionar clientes productivos, cada Ejecutivo de Ventas deberá completar el siguiente ejercicio guiado en ambiente de pruebas y cumplir los criterios de acreditación.

1. **Ejercicio guiado — Alta y Sincronización:** Registra una clínica de prueba en `views/crm_ventas.pl` («Configurador SaaS — Nueva Organización»), valida su ingreso en `login.html` y presiona **«Sincronizar Tenants»** en `views/crm_clientes.pl` comprobando la asignación de folio `CLI-XXXX`.
2. **Ejercicio guiado — Ciclo Comercial Completo:** Asigna una suscripción en `views/crm_suscripciones.pl`, genera su cargo y registra un pago con emisión de comprobante PDF en `views/crm_cobranza.pl`, envía un correo de bienvenida desde `views/crm_comunicaciones.pl` y exporta el reporte **3. Ingresos Cobrados Reales** en `views/crm_reportes.pl`.
3. **Ejercicio guiado — Soporte Bidireccional y Anti-Fuga:** Con el usuario de prueba de la clínica, levanta un ticket desde **Soporte / Tickets** adjuntando una imagen o PDF; atiénde el caso desde `views/crm_tickets.pl` agregando una **Nota interna** y una **Respuesta pública**, y verifica que el cliente solo vea la respuesta pública.

* **Criterios de acreditación:** Ejecución exitosa al 100% de los 3 ejercicios guiados, comprobación de conciliación en cobranza (saldo `$0.00` tras pago) y reconocimiento verbal/escrito de las restricciones sobre el Tenant Satélite `#723800` / `#965257`.
* **Recursos complementarios:** Biblioteca **Deck Comercial** (`crm_ventas.pl?seccion=deck_comercial`), sección **Capacitación** en el menú lateral (`crm_capacitacion.pl`) y documentación técnica del producto en `docs/03_modules_and_workflows/crm_saas_ventas.md`.

> **Observación operativa:** Este manual es un documento vivo. Cada vez que se incorporen nuevas funcionalidades al CRM SaaS o se habiliten nuevos perfiles de capacitación, utiliza el ícono de acción **Actualizar** dentro de **Ventas → Capacitación** para recompilar al instante las versiones HTML5 y PDF oficiales.

<br><br><br>

---
Operación Integral del CRM SaaS — Perfil Ejecutivo de Ventas  
GEISABPA Plataformas Digitales de México
