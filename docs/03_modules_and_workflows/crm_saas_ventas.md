# CRM SaaS Ventas (Arquitectura Aditiva y Fase 0)

## 1. Principio de Blindaje Estricto ("Zero-Touch Legacy")
La evolución del **CRM Ventas SaaS** se construye de forma **100% aditiva**, manteniendo completamente intactos los módulos productivos previos:
- `views/crm_ventas.pl` (Configurador SaaS de Organizaciones y Deck Comercial) — **Intocable**.
- `api/crud_organizaciones_api.pl` y `api/decks_comerciales_api.pl` — **Intocables**.
- `dat/negocios.dat` y `utils/db_manager.pm` — **Solo lectura** desde el nuevo CRM; cualquier intervención sobre `verificar_estado_negocio()` o escritura en `negocios.dat` permanece en pausa hasta autorización expresa en Fase 5.
- Finanzas clínicas (`dat/estado_cuenta.dat`, `dat/folios_recibos_privados.dat`, `dat/folios_recibos_publicos.dat`) — **Cero contacto**.

---

## 2. Repositorio Aislado `/dat/crm/` (Zero-Trust)
Todas las tablas planas del nuevo CRM viven exclusivamente bajo **`dat/crm/`** (aisladas de la raíz `dat/`):
- Blindaje perimetral web: `dat/crm/.htaccess` (`Options -Indexes`, `Require all denied`).
- Protección Git: `.gitignore` excluye `dat/crm/*` preservando únicamente `dat/crm/.htaccess` y `dat/crm/.gitkeep`.
- Núcleo de acceso atómico: `utils/crm_saas_core.pm` (`flock`, limpieza de pipes/saltos de línea, auto-bootstrap de cabeceras, generador atómico de folios en `dat/crm/contadores_crm.dat`, cálculo dinámico de estados `Por vencer` / `En gracia`, normalización MRR y auditoría inmutable en `dat/crm/crm_auditoria.dat`).

---

## 3. Gobernanza RBAC, Navegación y Estándares UI/UX (Fase 0)
- **RBAC Híbrido (`utils/permisos_utils.pl` + `utils/crm_saas_core.pm::validar_acceso_crm`)**:
  - Roles permitidos: `Ejecutivo Ventas` y `Administrador Global`.
  - Módulos soportados: `crm_dashboard`, `crm_clientes`, `crm_planes`, `crm_suscripciones`, `crm_cobranza`, `crm_comunicaciones`, `crm_tickets`, `crm_reportes`, `crm_config`, `crm_acceso`.
  - Resolución en cascada: Excepción individual por usuario (`permisos_usuarios_*`) > Matriz por rol (`permisos_roles_*`) > Fallback heredado de `crm_ventas` para `Ejecutivo Ventas`.
- **Menú Lateral Consolidado (`utils/sub_sidebar.pl`)**:
  - Para `Ejecutivo Ventas`, el ítem raíz superior `Dashboard` se reemplaza directamente por **`Dashboard CRM`** (`views/crm_saas_hub.pl?mod=dashboard` con contador de alertas), eliminando la redundancia primaria; dentro del acordeón `#c-ventas` se muestran los 7 submódulos operativos CRM SaaS debajo de `CRM Ventas` y `Deck Comercial`.
  - Para `Administrador Global`, se conserva su `Dashboard` raíz de plataforma (`inicial.pl`) y los 8 accesos CRM SaaS (incluyendo `Dashboard CRM`) viven dentro del acordeón `#c-ventas` junto a `Gestión de Registros`, `Deck Comercial` y `Ejecutivos`.
- **Dock Móvil Comercial (`utils/sub_bottom_nav.pl`)**:
  - Rama dedicada para `Ejecutivo Ventas` con 5 accesos táctiles (`Panel`, `Clientes`, `Tenants` FAB, `Planes`, `Cobros`).
- **Estándar `perl-cgi-rendering` y `ui-mobile-css`**:
  - Vista hub y wireframe funcional en `views/crm_saas_hub.pl` con JS aislado en `js/crm_saas_hub.js` (cero `<style>` embebido, cero interpolación de JS en HEREDOC, datos vía `data-*` y `<script type="application/json">`, `render_bottom_nav` antes de `</body></html>`, prohibición de `sub_footer.pl`). Su cabecera Tier-2 expone únicamente los 7 submódulos operativos (sin píldora `Dashboard`, cuya navegación vive en el primer ítem del menú lateral).
  - Clases aditivas en `css/ospulso_master_v2.css`: 6 badges semánticos con ícono + etiqueta textual (`.crm-sem-verde`, `.crm-sem-azul`, `.crm-sem-amarillo`, `.crm-sem-naranja`, `.crm-sem-rojo`, `.crm-sem-gris`), tarjetas KPI (`.crm-kpi-grid`), alertas accionables (`.crm-alert-grid`), drawer lateral responsivo (`.crm-drawer-panel`), pestañas scrollables (`.crm-tabs-scroll`) y timeline (`.crm-timeline`).

---

## 4. Especificación Operativa — Fase 1 (Productos/Planes, Clientes y Expediente 360°)
- **Catálogo Comercial (`views/crm_planes.pl`, `api/crm_planes_api.pl`, `js/crm_planes.js`)**:
  - CRUD de Productos SaaS (`dat/crm/crm_productos.dat`) y Planes (`dat/crm/crm_planes.dat`) con DataTables Server-Side AJAX, cálculo en vivo de MRR equivalente por periodicidad (`Mensual`, `Bimestral`, `Trimestral`, `Semestral`, `Anual`), días de gracia default, vigencias, presets de capacidades, exportación (Copy/Excel/PDF/Imprimir) y siembra opcional de catálogo base (`action=seed_default`).
- **Directorio de Clientes y Prospectos + Configurador SaaS Completo (`views/crm_clientes.pl`, `api/crm_clientes_api.pl`, `js/crm_clientes.js`)**:
  - DataTable Server-Side AJAX (`autoWidth: false`, columnas compactas `.crm-saas-table`) + selección múltiple y acciones masivas auditables (`bulk_status`).
  - Filtros por estado (`Todos`, `Prospectos`, `Activos`, `Inactivos`), rango de fechas de registro, búsqueda y exportación (Copy/Excel/CSV/PDF/Imprimir).
  - **Configurador SaaS Full-Page Homologado (`#contenedorFormularioSaaS`)**: elimina el modal previo y replica 1:1 los campos, IDs y reglas de `views/crm_ventas.pl` (Sección Comercial CRM + Secciones A–D: Identidad, SEPOMEX/CLUES AJAX, Domicilio, Perfil Médico de Consultorio Individual, Naturaleza, Reporte a Instituciones Públicas y 17 Capacidades SaaS), persistiendo el perfil técnico extendido en la tabla satélite **`dat/crm/crm_clientes_perfil.dat`** (1:1 por `ID_CLIENTE`) con lectura unificada mediante `obtener_cliente_unificado()` para preparar una futura unificación sin alterar las 15 columnas de `crm_clientes.dat`.
  - **Regla de Activación (`Prospecto` → `Activo`)**: `clave_admin` es opcional mientras el cliente es `Prospecto`; al crear o promover a `Activo` (sin tenant vinculado ni hash previo), backend y frontend exigen contraseña inicial (mínimo 6 caracteres, almacenada exclusivamente como hash SHA-256 en `CLAVE_ADMIN_HASH`, nunca en texto plano).
  - **Menú contextual portal, Drawer mandante plano y Borrado Soft + Hard integral**:
    - Los 3 Drawers laterales (`#crmClienteDrawer`, `#crmSubDrawer`, `#crmCargoDrawer`) aplican cabecera plana sin degradado (`#F8FBFF` con borde `#D9E2EC` y acento `#19B7A5`), tipografía mandante `Plus Jakarta Sans` / `Outfit` sin abuso de negritas, bloque único de botones estandarizados con contraste WCAG AA verificado (`.crm-drw-btn-primary`, `.crm-drw-btn-neutral`, `.crm-drw-btn-danger`) y el **Historial Auditable siempre al final**.
    - **Borrado Soft (`action=soft_delete` / `action=restore`)**: baja lógica reversible en la pestaña **Eliminados** con motivo auditable (sin borrar archivos ni tablas de organización).
    - **Borrado Hard (`action=delete_preview` / `action=hard_delete`, exclusivo `Administrador Global` con permiso `D` y confirmación de folio)**: analiza y purga íntegramente tanto las 12 tablas del cliente en `/dat/crm/` (preservando `crm_auditoria.dat`) como el árbol completo de la organización vinculada vía `utils::org_offboarding_utils::purgar_organizacion_integral()` (bóveda `dat/tenants/<id>/`, citas, consultas, recetas, odontogramas, archivos, estudiosRX, consentimientos, correos, usuarios y catálogos locales) con respaldo previo de Custodia NOM-004 activado por defecto.
    - **Blindaje Híbrido / Satélite de Producción (`es_tenant_protegido_satelite`)**: la matriz `0`, el Tenant productivo `#723800` (*Clínica Médica de Especialidades Juan Pablo II*, `CLUES QTSMP000116`) y su sucursal hija `#965257` cuentan con candado duro inmutable que prohíbe físicamente el Hard Delete y cualquier alteración desde procesos destructivos del CRM (`TENANT_PRODUCCION_PROTEGIDO`).
  - **Sincronización No Invasiva (`action=sync_from_negocios`)**: lee `dat/negocios.dat` y `dat/negocios_config.dat` en modo estrictamente solo-lectura e importa organizaciones y perfiles técnicos hacia `dat/crm/crm_clientes.dat` y `dat/crm/crm_clientes_perfil.dat`.
- **Expediente 360° (`views/crm_expediente.pl`, `js/crm_expediente.js`)**:
  - Encabezado con identidad comercial, botón directo **Configurador SaaS** (`crm_clientes.pl?editar=CLI-XXXX`), estado independiente de suscripciones, ejecutivo responsable, saldo pendiente, suscripciones activas y resumen solo-lectura del tenant vinculado.
  - 7 pestañas con soporte `#hash`: `General` (con campos homologados `nombre_org`, `razon_org`, `rfc_org`, `nombre_admin`, `correo_admin`, `tel_org` + bandera `solo_general=1` para preservar el perfil satélite + tarjeta resumen de **Perfil Técnico SaaS** + CRUD de múltiples contactos en `dat/crm/crm_contactos.dat`), `Suscripciones`, `Cobranza`, `Facturación`, `Comunicaciones`, `Atención` y `Actividad` en línea de tiempo auditable desde `dat/crm/crm_auditoria.dat`.

---

## 5. Especificación Operativa — Fase 2 (Gestor de Suscripciones 1:N y Ciclo de Vida)
- **Backend (`api/crm_suscripciones_api.pl`) y Vista (`views/crm_suscripciones.pl`, `js/crm_suscripciones.js`)**:
  - Unidad operativa principal **1:N** (`dat/crm/crm_suscripciones.dat`): un cliente puede contratar múltiples productos y planes con periodicidad, precio, descuento, vencimiento y política de renovación independientes.
  - **Estados persistidos vs. calculados**: `Pendiente`, `Activa`, `Vencida`, `Suspendida`, `Cancelada`, `Finalizada` + cálculo dinámico en tiempo real de **`Por vencer`** y **`En gracia`** vía `calcular_estado_suscripcion()`.
  - **Separación Estado Administrativo vs. Estado Técnico de Acceso + Desbloqueo y Borrado Auditable**: las operaciones sensibles (`suspend`, `reactivate`, `cancel`) exigen categoría + motivo auditable, validan la bandera `EXCEPCION_NO_BLOQUEAR`, registran trazabilidad en `dat/crm/crm_access_log.dat` y preservan `dat/negocios.dat` completamente intacto (blindado). Cuando el acceso técnico queda en `Bloqueado`, `Reactivación solicitada`, `Bloqueo solicitado` o `Error`, tanto `Administrador Global` como `Ejecutivo Ventas` (RBAC `U`) disponen del botón explícito **Desbloquear Acceso SaaS** (`action=unlock_access`) en el Drawer y Menú Contextual. Adicionalmente, `action=delete` (RBAC `D` para ambos roles sobre su cartera) permite eliminar suscripciones creadas por error junto con sus cargos sin abonos, bloqueando el borrado si existen pagos ya aplicados para preservar la conciliación.
  - **Renovación desacoplada del pago**: `action=renew` extiende periodo y ofrece la opción de emitir el cargo correspondiente en `dat/crm/crm_cargos.dat`, sin confundir renovación con pago.
  - **Cambios de plan, tolerancia de gracia y modales scrollables blindados**: modales dedicados (`change_plan`, `grant_grace`), modal **Nueva Suscripción SaaS** (`#modalCrmSuscripcion`) en `modal-xl` con **grid compacto a 3 columnas (`col-md-4`)** y estructura directa `<form class="modal-content">` compatible con Bootstrap 5 `modal-dialog-scrollable` para garantizar que los botones del `modal-footer` permanezcan siempre visibles sin desplazamiento forzado. Exportación DataTables Server-Side AJAX (`autoWidth: false`, columnas apiladas `.crm-saas-table` dentro de `.crm-saas-card` / `.crm-saas-table-wrap` anti-desbordamiento), **Menú Contextual Portal montado en `document.body`** (`js/crm_context_menu.js`, `.crm-portal-menu`, `z-index: 99999`, volteo automático arriba/abajo para cero recorte posible), deep-linking (`?cliente=CLI-XXXX`, `?estado=...`, `&ver=SUB-XXXX`, `&nuevo=1`) y **Drawer lateral de detalle** con botonera táctil de ciclo de vida e historial de auditoría.

---

## 6. Especificación Operativa — Fase 3 (Cobranza SaaS Aislada y Comprobantes WYSIWYG)
- **Separación Conceptual y Ledger Aislado en `/dat/crm/`**:
  - **Cargos (`dat/crm/crm_cargos.dat`)**, **Pagos (`dat/crm/crm_pagos.dat`)**, **Aplicaciones M:N (`dat/crm/crm_aplicaciones_pago.dat`)** y **Comprobantes/Facturas (`dat/crm/crm_comprobantes.dat`)** operan con aislamiento absoluto respecto a las finanzas clínicas (`estado_cuenta.dat`, `folios_recibos_privados.dat`, `folios_recibos_publicos.dat`).
- **Backend (`api/crm_cobranza_api.pl`) y Vista (`views/crm_cobranza.pl`, `js/crm_cobranza.js`)**:
  - 3 vistas DataTables Server-Side (`autoWidth: false`, columnas compactas `.crm-saas-table`): **Cuentas por Cobrar**, **Pagos Recibidos** y **Comprobantes y Facturas**.
  - Registro de pagos con 3 modos (`cargo` específico total o parcial, `fifo` multi-cargo automático y `anticipo` puro), generación automática de **Saldos a Favor** cuando el abono excede el saldo del cargo, y aplicación posterior de saldos a favor (`apply_credit`).
  - Conciliación en vivo al centavo en KPIs Tier-3 (`Por Cobrar`, `Vencida`, `Cobrado del Mes`, `Saldos a Favor`), eliminación auditable de cargos creados por error (`action=delete_cargo`, RBAC `D` para `Administrador Global` y `Ejecutivo Ventas`, únicamente cuando `PAGADO == 0` y sin aplicaciones de pago) + Menú Contextual Portal (`js/crm_context_menu.js`) + Drawer lateral de movimientos.
  - **Comprobante PDF WYSIWYG (`api/imprimir_comprobante_crm_api.pl`)**: lienzo 1:1 en 1 Hoja Carta (`js/doc_wysiwyg_pdf.js` modo `single-page-letter`) con barra `.no-print`, acompañado de registro fiscal documental en modo hardcode previo a PAC CFDI 4.0 (`save_comprobante`).

---

## 7. Especificación Operativa — Fase 4 (Dashboard Comercial y Alertas Accionables en Vivo)
- **Backend (`api/crm_dashboard_api.pl`)**:
  - `action=badges`: endpoint ligero de contadores para el menú lateral (`total_alertas`, `subs_badge`, `cobranza_badge`, `tickets_badge` y desglose por tipo de alerta).
  - `action=summary`: calcula en vivo y al centavo sobre `/dat/crm/` (respetando aislamiento por cartera de `Ejecutivo Ventas` y filtro multi-ejecutivo para `Administrador Global`):
    - **8 KPI Cards**: Clientes Activos (con ≥1 suscripción activa vs total), Suscripciones Activas, **MRR Activo** (normalizado por periodicidad), **ARR Proyectado** (`MRR × 12`), **Cobrado en el Mes** (desde `crm_pagos.dat`), Cobranza Pendiente, Cartera Vencida y Suscripciones en Riesgo/Suspensión.
    - **Bandeja de 6 Alertas Accionables**: *Vencimientos próximos*, *Pagos atrasados*, *Prospectos en seguimiento*, *Suspensiones por ejecutar*, *Solicitudes de reactivación* y *Errores de notificación / acceso*, cada una con enlace profundo al módulo ya filtrado.
    - **Analítica y Mesas Operativas**: evolución de cobranza vs cargos emitidos a 6 meses (`.crm-bar-chart-6m`), distribución de MRR por Plan, tabla de próximos vencimientos, top clientes con saldo pendiente y feed de auditoría reciente (`dat/crm/crm_auditoria.dat`).
- **Vista (`views/crm_dashboard.pl`, `js/crm_dashboard.js`) y Navegación**:
  - Enlazada directamente como destino de `Dashboard CRM` en `utils/sub_sidebar.pl` (raíz para `Ejecutivo Ventas`, acordeón `#c-ventas` para `Administrador Global`), en el dock móvil `utils/sub_bottom_nav.pl` y con redirección 302 desde `views/crm_saas_hub.pl?mod=dashboard`.

---

## 8. Especificación Operativa — Fase 5 (Sub-Fases 5A y 5B)
- **Sub-Fase 5A — Comunicaciones y 11 Plantillas Base (`api/crm_comunicaciones_api.pl`, `views/crm_comunicaciones.pl`, `js/crm_comunicaciones.js`)**:
  - Auto-siembra idempotente de las **11 plantillas base** en `dat/crm/crm_plantillas.dat` (`BIENVENIDA`, `ACTIVACION`, `CONFIRMACION_PAGO`, `PROXIMO_VENCIMIENTO`, `RECORDATORIO_PAGO`, `PAGO_VENCIDO`, `AVISO_SUSPENSION`, `SERVICIO_SUSPENDIDO`, `REACTIVACION`, `RENOVACION_EXITOSA`, `CANCELACION`), todas editables en vivo.
  - Motor de variables dinámicas (`{{CLIENTE}}`, `{{CONTACTO}}`, `{{PLAN}}`, `{{PRODUCTO}}`, `{{IMPORTE}}`, `{{SALDO_PENDIENTE}}`, `{{FECHA_VENCIMIENTO}}`, `{{DIAS_GRACIA}}`, `{{FOLIO_PAGO}}`, `{{EJECUTIVO}}`) con **Vista Previa WYSIWYG** en el compositor.
  - Despacho real SMTP/Sendmail (`MIME::Lite`, `From => notificaciones@ospulso.com`, asunto RFC-2047 UTF-8) aislado 100% en `dat/crm/crm_comunicaciones_log.dat` (jamás contamina `dat/historial_correos.dat` clínico), con `Fallback Local` (`mailto:` + WhatsApp Web) en XAMPP sin SMTP y botón de **Reintento**.
  - Aviso visual en compositor para Tenants Productivos en **Modo Satélite** (`#723800` / `#965257`), garantizando que solo reciban envíos manuales trazables.
- **Sub-Fase 5B — Configuración CRM y Motor Cron Idempotente Dry-Run (`api/crm_config_api.pl`, `api/cron_crm_saas_worker.pl`, `views/crm_configuracion.pl`, `js/crm_configuracion.js`)**:
  - Panel de reglas (`UMBRAL_POR_VENCER`, `DIAS_GRACIA_DEFAULT`, `REGLAS_AVISO_DIAS = -15,-7,-3,0,+3,+7,+10`, `CRON_DRY_RUN = 1` por defecto, `SYNC_ACCESO_NEGOCIOS = 0` bloqueado en Shadow Mode, `MAX_ENVIOS_CORRIDA`, `REPLY_TO_COMERCIAL`) y mapa en solo-lectura de protección de tenants (`#723800` y `#965257` blindados inmutables).
  - Worker Cron ejecutable vía Web (`Administrador Global`) o CLI (`perl api/cron_crm_saas_worker.pl --dry-run --fecha=YYYY-MM-DD`) con llave de idempotencia anti-duplicados `YYYY-MM-DD|ID_SUSCRIPCION|REGLA_<D>` en `dat/crm/crm_automation_runs.dat`, exclusión inmutable `OMITIDO_SATELITE` para `#723800`/`#965257`, respeto a `EXCEPCION_NO_BLOQUEAR` y selector de **Fecha Simulada** para pruebas Dry-Run sin alterar datos reales.

- **Sub-Fase 5C — Controlador de Acceso SaaS en Modo Shadow (`utils/crm_access_controller.pm`, `api/crm_acceso_api.pl`, pestaña Control de Acceso en `views/crm_configuracion.pl`)**:
  - Implementa la **máquina de estados de 7 pasos** (`evaluar_precondiciones_acceso`, `ejecutar_solicitud_acceso_saas`, `confirmar_solicitud_acceso`) con trazabilidad en `dat/crm/crm_access_log.dat` (`solicitada` → `en_proceso` → `confirmada` | `error` | `omitida_satelite`):
    1. Validación de sesión, RBAC (`crm_acceso`) y motivo obligatorio (`falta_pago`, `administrativo`, `voluntario`, `tecnico`).
    2. **Candado Inmutable Satélite (`#0`, `#723800`, `#965257`)**: detiene automáticamente cualquier mutación técnica (`omitida_satelite`).
    3. Verificación de saldo y pagos recientes (impide suspender por `falta_pago` si el saldo es `$0.00`, salvo anulación expresa).
    4. Verificación de `EXCEPCION_NO_BLOQUEAR = 1` y periodo de gracia vigente.
    5. Garantía estructural de **cero borrado de datos**.
    6. Ejecución en **Modo Shadow estricto (`SYNC_ACCESO_NEGOCIOS = 0`)**: actualiza exclusivamente `/dat/crm/` sin tocar `dat/negocios.dat` ni sesiones activas.
    7. Auditoría inmutable y enlace directo al compositor de comunicaciones con plantilla sugerida (`SERVICIO_SUSPENDIDO` / `REACTIVACION`).

- **Sub-Fase 5D — Conexión Quirúrgica Controlada con `utils/db_manager.pm` (Autorizada y Blindada)**:
  - Respaldo preventivo en `dat/backups/negocios_pre_fase5d_*.dat`.
  - Corrección quirúrgica exclusivamente en `utils/db_manager.pm::verificar_estado_negocio()`:
    1. Cabecera canónica de **22 columnas exactas** (erradicando el bug latente de truncamiento a 14 columnas sobre `clues`).
    2. **Bypass inmutable de producción (`0`, `#723800`, `#965257`)**: lectura pura sin auto-desactivación ni reescritura.
    3. **Fail-open defensivo**: respeta `EXCEPCION_NO_BLOQUEAR = 1` y días de gracia vigentes en `dat/crm/crm_suscripciones.dat` para tenants no protegidos; solo reescribe `dat/negocios.dat` si `Activo` realmente cambió de `1` a `0`.
  - Interruptor reversible **`SYNC_ACCESO_NEGOCIOS`** (`0 = Shadow Mode` por defecto / `1 = Sync controlado solo para tenants no-satélite`) administrado en `views/crm_configuracion.pl` exclusivamente por `Administrador Global` y ejecutado por `utils/crm_access_controller.pm::_sincronizar_activo_negocios_dat()` con doble candado anti-mutación sobre `#723800`/`#965257`.

## 9. Especificación Operativa — Fase 6 (Tickets, 10 Reportes Gerenciales SaaS y Auditoría QA Multi-Rol)
- **Sub-Fase 6A — Mesa de Atención a Clientes y Tickets (`api/crm_tickets_api.pl`, `views/crm_tickets.pl`, `js/crm_tickets.js`)**:
  - Gestión integral de tickets en `dat/crm/crm_tickets.dat` (folio `TKT-`, cliente, suscripción opcional, **8 categorías**: *Acceso*, *Cobro*, *Renovación*, *Cambio de plan*, *Cancelación*, *Facturación*, *Reactivación*, *Consulta general*, prioridad, responsable y 5 estados) con hilo de seguimientos en `dat/crm/crm_ticket_seguimientos.dat` (`SEG-`) y auditoría inmutable.
  - DataTable Server-Side `.crm-saas-table`, filtros por estado/prioridad/cliente, Portal Context Menu, **Drawer mandante plano** con hilo de seguimiento al final, modal de 3 columnas scrollable, borrado auditable (RBAC `D`) y enlace directo desde Expediente 360° y Clientes.
- **Blindaje Anti-Colisión de Offboarding (`utils/org_offboarding_utils.pl`)**:
  - Doble barrera inmutable que impide purgar matriz `0`, `#723800`, `#965257` y cuentas globales (`Administrador Global`, `Ejecutivo Ventas`).
  - Separación estricta entre `Paciente` (clave compuesta `ID|correo`) y `Staff` del tenant (clave compuesta `ID|org|suc|correo`), erradicando la colisión de `ID=1` entre cuentas portal de pacientes y la cuenta `Administrador Global`.
  - El respaldo de custodia NOM-004 (`dat/backups/offboarding_<id>_<stamp>/`) guarda ahora también copia preventiva de `usuarios.dat` y `negocios.dat`.
- **Sub-Fase 6B — 10 Reportes Gerenciales SaaS (`api/crm_reportes_api.pl`, `views/crm_reportes.pl`, `js/crm_reportes.js`)**:
  - Suite ejecutiva 100% aislada sobre `/dat/crm/` (cero mezcla con finanzas clínicas `estado_cuenta.dat` / `folios_recibos_privados.dat`) con filtro por rango de fechas, presets rápidos (`Histórico`, `Mes actual`, `Últimos 30d`, `Próximos 60d`), ejecutivo (`Administrador Global`) y producto.
  - Cubre los **10 reportes gerenciales**: (1) Cartera y Conversión, (2) MRR/ARR por Plan y Producto, (3) Ingresos Cobrados Reales (`crm_pagos.dat`), (4) Cuentas por Cobrar y Antigüedad Aging (`Al corriente`, `1-15`, `16-30`, `31-60`, `+60 días`), (5) Próximos Vencimientos y Renovaciones, (6) Churn, Cancelaciones y Suspensiones, (7) Productividad por Ejecutivo Comercial, (8) Trazabilidad de Control de Acceso SaaS, (9) Efectividad de Comunicaciones y Cron, y (10) SLA y Volumen de Tickets.
  - Tarjetas KPI dinámicas por reporte (franja única de 4 indicadores), catálogo uniforme 5×2 `.crm-rep-catalog-grid`, cabecera 2-Tier homologada con `views/pacientes.pl` y tablas unificadas en toda la suite CRM SaaS (`10/10` vistas: `crm_reportes`, `crm_cobranza`, `crm_clientes`, `crm_planes`, `crm_suscripciones`, `crm_comunicaciones`, `crm_tickets`, `crm_configuracion`, `crm_expediente` y `crm_dashboard`) bajo el estándar oficial **`Patrón Diamond Finanzas-Compact v1.0`** (Sección 12 de `docs/04_standards_and_ops/guia_estilo_ui_ux.md`): `css/ospulso_master_v2.css` `.crm-rep-*` + `.tier2-search-pill`, tipografía compacta `0.74rem` sin negritas, **máximo 6 columnas jerárquicas**, `tfoot` con totales conciliados, cero desbordamiento y exportación limpia vía `#...ExportSlot` (**Copiar / Excel `.xlsx` / CSV / PDF / Imprimir**).
- **Sub-Fase 6C — Auditoría QA Multi-Rol Final**:
  - Verificación integral de sintaxis Perl (`29/29` archivos `syntax OK`), sintaxis JS (`12/12` archivos sin error), guardas UI (`0` `<style>`, `0` `sub_footer`), matriz multi-rol de 8 perfiles (permitido únicamente a `Administrador Global` y `Ejecutivo Ventas`; bloqueado `403` para `Administrador Organizacion`, `Medico`, `Dentista`, `Contabilidad`, `Recepcionista` y `Paciente`), preservación intacta de `views/crm_ventas.pl`, finanzas CLUE y Tenant Satélite `#723800` / `#965257`.

- **Sub-Fase 6D — Portal de Soporte y Tickets Tenant-Scoped (`views/soporte_tickets.pl`, `api/soporte_tickets_api.pl`, `js/soporte_tickets.js`)**:
  - Punto de entrada dedicado en el menú lateral (`utils/sub_sidebar.pl`, con contador de tickets activos) y en el menú de perfil (`utils/sub_header.pl`) exclusivamente para personal operativo y administrativo de organizaciones SaaS (`Administrador Organizacion`, `Medico`, `Dentista`, `Recepcionista`, `Contabilidad`, etc.). Oculto y bloqueado (`403`) para `Paciente`, y separado de la consola Back-Office de `Administrador Global` / `Ejecutivo Ventas` (`views/crm_tickets.pl`).
  - **Visibilidad Intra-Organización y Resolución Sucursal→Matriz (Read-Only)**: `utils::crm_saas_core::resolver_cliente_por_tenant()` lee `dat/negocios.dat` en modo estrictamente solo-lectura para mapear sucursales hacia su matriz (ej. `#965257 -> #723800 -> CLI-0002`). `Administrador Organizacion` visualiza todos los tickets de su organización; el personal operativo visualiza y responde únicamente los tickets propios (`REPORTADO_POR_ID`).
  - **Esquema Retrocompatible (16 columnas) y Anti-Fuga**: `dat/crm/crm_tickets.dat` incorpora `ORIGEN|REPORTADO_POR_ID|REPORTADO_POR_NOMBRE|REPORTADO_POR_CORREO`. `api/soporte_tickets_api.pl` filtra estrictamente server-side todas las filas con `TIPO = 'Nota interna'` de `crm_ticket_seguimientos.dat` para que nunca se expongan al cliente.
  - **Motor Dual de Notificaciones (`utils::crm_saas_core::notificar_ticket_crm`)**: Cada nuevo ticket o respuesta del cliente dispara alerta In-App (badges de sidebar y Dashboard CRM) y correo HTML vía `MIME::Lite` (`From: notificaciones@ospulso.com`, fallback seguro en XAMPP) hacia todos los `Administrador Global` activos y hacia el `Ejecutivo Ventas` asignado (o activos si no hay asignación), registrado únicamente en `dat/crm/crm_comunicaciones_log.dat` (`TICKET_NUEVO_PORTAL`, `TICKET_RESPUESTA_PORTAL`, `TICKET_RESPUESTA_SOPORTE`) sin escribir en `dat/historial_correos.dat`.
  - **Feedback Bidireccional**: Desde `views/crm_tickets.pl`, las respuestas públicas (`Respuesta`) notifican por correo al solicitante (controlable vía interruptor, desactivado automáticamente en `Nota interna`), y los tickets del portal muestran etiqueta de origen y solicitante.
  - **Adjuntos de Tickets (Imágenes y PDF, máx. 3 por envío × 5 MB c/u)**:
    - Doble validación estricta (extensión + *magic bytes* binarios para `JPG`, `JPEG`, `PNG`, `WEBP` y `PDF`) en `utils::crm_saas_core::validar_adjuntos_ticket_crm()` antes de persistir el ticket o seguimiento (`binmode STDIN/STDOUT ':raw'`, `$CGI::POST_MAX = 18 MB`).
    - Almacenamiento físico dentro de la estructura de cada organización: `dat/tenants/<ID_ORG_MATRIZ>/tickets_adjuntos/<ID_TICKET>/` (con `.htaccess` de denegación HTTP directa y respaldo `dat/crm/adjuntos/tickets/<ID_CLIENTE>/<ID_TICKET>/` solo para prospectos sin tenant), indexado en `dat/crm/crm_ticket_adjuntos.dat` (13 columnas).
    - Visualización y descarga exclusivamente vía proxy autenticado (`action=view_attachment`) en `api/soporte_tickets_api.pl` (bloquea `403` adjuntos marcados como `ES_INTERNO=1`) y `api/crm_tickets_api.pl`.
    - **Borrado en cascada**: `eliminar_adjuntos_ticket_crm()` purga archivos físicos, subcarpeta `<ID_TICKET>/` y filas índice automáticamente al eliminar un ticket (`api/crm_tickets_api.pl?action=delete`) o al ejecutar Hard Delete de cliente (`api/crm_clientes_api.pl`).
  - Vista construida nativamente bajo el estándar **`Patrón Diamond Finanzas-Compact v1.0`** (`.crm-rep-*`, cabecera 2-Tier redondeada, 4 KPIs, tabla compacta 6 columnas, Drawer plano con respuesta/reapertura inline y modal 3 columnas).

- **Sub-Fase 6E — Biblioteca de Capacitación por Perfil (`views/crm_capacitacion.pl`, `api/capacitacion_api.pl`, `js/crm_capacitacion.js`, `utils/capacitacion_compiler.pm`)**:
  - Enlace **Capacitación** en el menú lateral izquierdo ubicado inmediatamente después de **Deck Comercial** dentro del acordeón **Ventas** (`utils/sub_sidebar.pl`, permiso RBAC `crm_capacitacion` para `Ejecutivo Ventas` y `Administrador Global`, bloqueado `403` al resto de roles).
  - **Única Fuente de Verdad** en `docs/capacitacion/` (protegida con `.htaccess` y servida únicamente por proxy autenticado) fusionando la cabecera institucional **GEISABPA** (YAML Frontmatter, `letter portrait`, `26mm 18mm 22mm 18mm`, `first_page_header: false`, pie `Página X de Y`) con la estructura instruccional **EC0366 (CONOCER)** y **Regla 70/30** (diagnósticos rápidos, actividades con entregables verificables, checklists `- [ ]` por unidad, caso integrador, plan de transferencia días 1–30 y estricta separación *Manual del Participante* vs *Guía del Instructor*).
  - Manual inicial publicado: **`CAP-2026-001` (v2.1) — Operación Integral del CRM SaaS (Ejecutivo de Ventas) — Manual del Participante** (`docs/capacitacion/CAP-2026-001_Ejecutivo_Ventas.{md,html,pdf}`) compilado 1:1 a HTML5 y PDF con render nativo de checklists, etiquetas EC0366 y **5 capturas reales sanitizadas** en `docs/capacitacion/assets/CAP-2026-001/` incrustadas en Data URI Base64.
  - **Sanitización Automática de Imágenes Huérfanas (Cero Basura):** Cada compilación (`compilar_manual_html` / `action=rebuild`) ejecuta `sanitizar_assets_manual()` eliminando físicamente de `docs/capacitacion/assets/<FOLIO>/` cualquier imagen que haya quedado sin referencia en el `.md`, auditando los archivos purgados en `crm_auditoria.dat`.
  - **Actualización bajo demanda**: ícono de acción **Actualizar** (`bi-arrow-repeat`) en cada fila que recompila en vivo el HTML5 desde `.md` en el servidor (`action=rebuild`) y regenera/persiste el PDF 1:1 (`action=save_pdf`) con trazabilidad en `crm_auditoria.dat`.
  - Gobernado por la skill local `.agents/skills/capacitacion-manuales-ospulso/` (estándar EC0366 + 70/30 + plantilla GEISABPA + catálogo progresivo `CAP-2026-001` a `CAP-2026-008`).

---

## 10. Roadmap de Fases
| Fase | Alcance | Estado |
| :--- | :--- | :--- |
| **Fase 0** | Bóveda aislada `/dat/crm/`, `utils/crm_saas_core.pm`, RBAC, menú lateral `#c-ventas`, dock móvil, CSS responsivo y wireframe navegable (`views/crm_saas_hub.pl`) | **Completada** |
| **Fase 1 (P0)** | Catálogo de Productos y Planes (`views/crm_planes.pl`), Clientes/Prospectos Server-Side (`views/crm_clientes.pl`) y Expediente 360° (`views/crm_expediente.pl`) | **Completada** |
| **Fase 2 (P0)** | Gestor de Suscripciones 1:N (`views/crm_suscripciones.pl`) con ciclo de vida, renovaciones, cambios de plan, gracia/excepciones y estados calculados | **Completada** |
| **Fase 3 (P0)** | Cobranza SaaS aislada (`views/crm_cobranza.pl`), parcialidades, saldos a favor, comprobante PDF WYSIWYG (`api/imprimir_comprobante_crm_api.pl`) y registro fiscal documental (hardcode sin PAC) | **Completada** |
| **Fase 4 (P0)** | Dashboard Comercial en vivo (`views/crm_dashboard.pl`, `api/crm_dashboard_api.pl`, `js/crm_dashboard.js`) con KPIs, MRR/ARR y 6 alertas accionables | **Completada** |
| **Fase 5A (P0)** | Comunicaciones CRM (`views/crm_comunicaciones.pl`, `api/crm_comunicaciones_api.pl`, `js/crm_comunicaciones.js`), 11 plantillas editables, vista previa WYSIWYG y bitácora aislada | **Completada** |
| **Fase 5B (P0)** | Configuración CRM (`views/crm_configuracion.pl`, `api/crm_config_api.pl`) + Motor Cron Dry-Run idempotente (`api/cron_crm_saas_worker.pl`) con blindaje satélite `#723800`/`#965257` | **Completada** |
| **Fase 5C (P0)** | Controlador de Acceso SaaS de 7 pasos en Modo Shadow (`utils/crm_access_controller.pm`, `api/crm_acceso_api.pl`, pestaña en `views/crm_configuracion.pl`) con preflight, bypass satélite `#723800`/`#965257` y `SYNC_ACCESO_NEGOCIOS=0` | **Completada** |
| **Fase 5D (P0)** | Fix quirúrgico de cabecera 14→22 columnas en `utils/db_manager.pm::verificar_estado_negocio()` con bypass inmutable `#723800`/`#965257`, fail-open gracia/excepción e interruptor reversible `SYNC_ACCESO_NEGOCIOS` | **Completada** |
| **Fase 6A (P1)** | Mesa de Atención a Clientes y Tickets (`views/crm_tickets.pl`, `api/crm_tickets_api.pl`, `js/crm_tickets.js`) con 8 categorías, hilo de seguimiento y Drawer plano | **Completada** |
| **Fase 6B (P1/P2)** | Suite de 10 Reportes Gerenciales SaaS (`views/crm_reportes.pl`, `api/crm_reportes_api.pl`, `js/crm_reportes.js`) con filtros, KPIs dinámicos y exportación Excel/CSV/PDF/Imprimir | **Completada** |
| **Fase 6C (QA)** | Auditoría QA Multi-Rol (8 perfiles), integridad Satélite `#723800`/`#965257`, Zero-Touch Legacy y cierre documental integral | **Completada** |
| **Fase 6D (Portal)** | Portal de Soporte Tenant-Scoped (`views/soporte_tickets.pl`, `api/soporte_tickets_api.pl`, `js/soporte_tickets.js`), acceso en menú lateral/perfil, anti-fuga de notas internas y motor dual de notificaciones | **Completada** |
