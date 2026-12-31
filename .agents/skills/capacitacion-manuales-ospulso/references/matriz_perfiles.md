# Registro Maestro de Manuales de Capacitación por Perfil — OSpulso

| Folio | Archivo Base (`docs/capacitacion/`) | Perfil OSpulso | Alcance Principal | Estado |
| :--- | :--- | :--- | :--- | :---: |
| `CAP-2026-001` | `CAP-2026-001_Ejecutivo_Ventas` | **Ejecutivo Ventas** | Manual del Participante alineado a EC0366 (CONOCER) + Regla 70/30 con 5 capturas reales sanitizadas: alta técnica en `crm_ventas.pl`, blindaje satélite `#723800`/`#965257`, `Sincronizar Tenants`, operación de cartera propia en los 7 módulos CRM SaaS, Deck Comercial, Tickets/Adjuntos y límites RBAC | **Activo (v2.1 EC0366)** |
| `CAP-2026-002` | `CAP-2026-002_Administrador_Global` | **Administrador Global** | Gobierno global multi-tenant, gestión de ejecutivos, Config. & Cron, Control de Acceso SaaS (`SYNC_ACCESO_NEGOCIOS`), Hard Delete seguro y auditoría integral | Planificado |
| `CAP-2026-003` | `CAP-2026-003_Administrador_Organizacion` | **Administrador Organizacion** | Gestión de sucursales/usuarios, catálogos CLUE, finanzas clínicas (caja real vs CXC), reportes semanales y tickets de toda la organización | Planificado |
| `CAP-2026-004` | `CAP-2026-004_Medico` | **Medico** | Agenda, flujo SOAP de 6 pasos, recetas, consentimientos NOM-004, bóveda de archivos del expediente, dictado por voz y soporte | Planificado |
| `CAP-2026-005` | `CAP-2026-005_Dentista` | **Dentista** | Odontograma Digital Plus, planes de tratamiento, cotizaciones, consulta odontológica SOAP y soporte | Planificado |
| `CAP-2026-006` | `CAP-2026-006_Recepcionista` | **Recepcionista** | Alta de pacientes, citas/agenda, caja rápida, recibos imprimibles y tickets propios en Portal de Soporte | Planificado |
| `CAP-2026-007` | `CAP-2026-007_Contabilidad` | **Contabilidad** | Conciliación de ingresos reales (`folios_recibos_privados.dat`), CXC Estado, gastos, rentas de espacios y reportes | Planificado |
| `CAP-2026-008` | `CAP-2026-008_Paciente` | **Paciente** | Portal del Paciente: consulta de citas, recetas, estudios autorizados y actualización de perfil | Planificado |

## Matriz de Acciones del Perfil Inicial (`Ejecutivo Ventas` — `CAP-2026-001`)

| Módulo / Vista | Acciones Permitidas (SÍ) | Restricciones RBAC / Blindaje (NO) |
| :--- | :--- | :--- |
| **CRM Ventas (`crm_ventas.pl`)** | Registrar nuevas organizaciones (`Configurador SaaS`), consultar su cartera y gestionar **Deck Comercial** (`HTML` + `PDF` + guiones). | No accede a organizaciones de otros ejecutivos ni altera el Tenant Satélite `#723800` / `#965257`. |
| **Dashboard CRM (`crm_dashboard.pl`)** | Consultar KPIs, MRR/ARR y 6 alertas accionables filtradas a su cartera propia. | No visualiza métricas globales consolidadas de otros ejecutivos. |
| **Clientes y Prospectos (`crm_clientes.pl`)** | Ejecutar **Sincronizar Tenants** (solo-lectura), dar de alta prospectos, editar perfil SaaS, abrir Expediente 360°, aplicar **Soft Delete** (archivar) y restaurar. | **Prohibido Hard Delete** (exclusivo `Administrador Global`) y prohibido tocar `#723800` / `#965257`. |
| **Productos y Planes (`crm_planes.pl`)** | Consultar y administrar catálogo de productos y planes SaaS vigentes según permisos RBAC. | No modifica tarifas clínicas por CLUE de organizaciones. |
| **Suscripciones (`crm_suscripciones.pl`)** | Crear suscripciones 1:N, editar, renovar, cambiar plan, configurar gracia/no-bloqueo, suspender, cancelar, desbloquear acceso SaaS y eliminar por error (auditable). | No muta directamente `dat/negocios.dat` ni aplica bloqueos sobre `#723800` / `#965257`. |
| **Cobranza y Fact. (`crm_cobranza.pl`)** | Generar cargos, eliminar cargos creados por error, registrar pagos/parcialidades, aplicar saldos a favor, imprimir comprobante PDF WYSIWYG y registrar facturas documentales (UUID/PDF/XML). | Cero cruce con finanzas clínicas (`estado_cuenta.dat` / `folios_recibos_privados.dat`). |
| **Comunicaciones (`crm_comunicaciones.pl`)** | Redactar/enviar correos con las 11 plantillas base, vista previa WYSIWYG y consultar historial de su cartera. | No accede a `dat/historial_correos.dat` clínico. |
| **Atención Clientes (`crm_tickets.pl`)** | Crear/editar tickets de su cartera, agregar **Respuesta** (notifica al solicitante) o **Nota interna** (oculta al cliente), subir/ver/descargar adjuntos (hasta 3 × 5 MB por envío), cambiar estados y eliminar tickets por error (borrado en cascada de adjuntos). | No accede a tickets de clientes fuera de su cartera. |
| **Reportes Gerenciales (`crm_reportes.pl`)** | Generar y exportar (Copiar/Excel/CSV/PDF/Imprimir) los 10 reportes gerenciales filtrados a su cartera. | No puede cambiar el filtro de ejecutivo hacia otros vendedores. |
| **Capacitación (`crm_capacitacion.pl`)** | Consultar, abrir en HTML5, ver/descargar en PDF y ejecutar el botón **Actualizar** para recompilar manuales desde su fuente de verdad. | No puede eliminar manuales maestros del repositorio. |
| **Config. & Cron (`crm_configuracion.pl`)** | Solo consulta cuando RBAC lo habilite (sin mutación de parámetros críticos globales). | **Prohibido** cambiar `SYNC_ACCESO_NEGOCIOS`, ejecutar Cron real o alterar lista satélite (exclusivo `Administrador Global`). |
