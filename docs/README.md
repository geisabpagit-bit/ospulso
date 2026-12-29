# Mapa Maestro de Documentación del Sistema OSPulso / SDM 2.0

Bienvenido a la Documentación Oficial de **OSPulso / SDM 2.0**. Este repositorio documental está estructurado bajo la **Metodología de 4 Capas Temáticas** para ofrecer una fuente de verdad única, libre de duplicidades y de fácil navegación.

> **Versión Actual Estable**: `v3.4.0` (Fecha de Corte: 2026-10-24)  
> **Punto de Restauración**: Tag `v3.4.0-estable-20261024-agenda-reportes` | Rama de Respaldo: `main`

---

## 🗺️ Mapa de Navegación por Capas Temáticas

```mermaid
graph TD
    Root["docs/ (Directorio Raíz)"]
    Root --> C1["01_architecture/ (Arquitectura & Blueprint)"]
    Root --> C2["02_data_and_rules/ (Datos 3NF & Reglas)"]
    Root --> C3["03_modules_and_workflows/ (Módulos Operativos)"]
    Root --> C4["04_standards_and_ops/ (Estándares & Diagnóstico)"]
```

---

### 🏛️ Capa 1: Arquitectura, Blueprint y Filosofía (`docs/01_architecture/`)
- **[01_medentos_core_architecture.md](file:///c:/xampp/htdocs/ospulso/docs/01_architecture/01_medentos_core_architecture.md)**: Manifiesto infraestructural y reglas globales (`Const-001` a `Const-004`) de la plataforma SaaS multitenant (MedentOS Core Architecture).
- **[02_ospulso_master_blueprint.md](file:///c:/xampp/htdocs/ospulso/docs/01_architecture/02_ospulso_master_blueprint.md)**: Blueprint estratégico de producto, modelo de negocio para directores clínicos y sistema UI/UX.
- **[03_ospulso_master_specification.md](file:///c:/xampp/htdocs/ospulso/docs/01_architecture/03_ospulso_master_specification.md)**: Constitución técnica del ecosistema OSPulso / SDM, motor Multi-Tarifa, DataTables Server-Side y definición de hecho.
- **[04_trazabilidad_quirofano_y_consentimientos.md](file:///c:/xampp/htdocs/ospulso/docs/01_architecture/04_trazabilidad_quirofano_y_consentimientos.md)**: Blueprint maestro de trazabilidad quirúrgica end-to-end (NOM-004 / OMS Safe Surgery) y repositorio atómico de consentimientos informados tipificados.
- **[05_expediente_tecnico_indautor_derechos_autor.md](file:///c:/xampp/htdocs/ospulso/docs/01_architecture/05_expediente_tecnico_indautor_derechos_autor.md)**: Memoria técnica formal y extracto de código fuente para el registro de la obra OSpulso / SDM 2.0 ante el Instituto Nacional del Derecho de Autor (INDAUTOR - Arts. 101 y 102 LFDA). Compilado oficial: `docs/OSpulso_Memoria_Tecnica_INDAUTOR.pdf`.
- **[06_convenio_obra_por_encargo_lfda.md](file:///c:/xampp/htdocs/ospulso/docs/01_architecture/06_convenio_obra_por_encargo_lfda.md)**: Convenio formal de Obra por Encargo con reconocimiento de autoría, transmisión exclusiva de derechos patrimoniales y constancia de debida remuneración total (Arts. 83 y 103 LFDA). Compilado oficial: `docs/OSpulso_Obra_Por_Encargo_LFDA.pdf`.

### 💾 Capa 2: Datos, Diccionario 3NF y Reglas de Negocio (`docs/02_data_and_rules/`)
- **[diccionario_datos_sdm.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/diccionario_datos_sdm.md)**: Diccionario de datos unificado de todos los archivos planos `.dat` de la plataforma (Identidad, Pacientes, Citas, Catálogos 3NF por CLUE, Recibos, Tratamientos, `recetas.dat` y `consentimientos.dat`).
- **[reglas_negocio_sistema.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/reglas_negocio_sistema.md)**: Compendio formal de reglas de negocio SOAP polimórficas, catálogos, impresión controlada, gobernanza RBAC, aislamiento de recetas/consentimientos y unificación del expediente.
- **[arquitectura_financiera.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/arquitectura_financiera.md)**: Fuente Canónica de Verdad para ingresos, segregación de Efectivo Real en Caja vs Cuentas por Cobrar (CXC Estado) e integridad contable al centavo.
- **[inconsistencias.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/inconsistencias.md)**: Registro administrativo de registros removidos de `empleadosmun_QTSMP000116.dat` por estatus `Baja` o anomalías estructurales (duplicados, columnas desplazadas, sin titular, múltiples titulares, número inválido) para su depuración y re-alta controlada.
- **[empleados_inconsistentes_QTSMP000116.md](file:///c:/xampp/htdocs/ospulso/docs/02_data_and_rules/empleados_inconsistentes_QTSMP000116.md)**: Listado operativo limpio (número de empleado, nombre completo, relación y motivo) de los registros removidos de la tabla normalizada `QTSMP000116` para su re-alta en el nuevo esquema unificado.

### ⚙️ Capa 3: Guías Operativas de Módulos (`docs/03_modules_and_workflows/`)
- **[resumen_ejecutivo_semanal.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/resumen_ejecutivo_semanal.md)**: Tablero Ejecutivo Multi-temporal (Día, Semana, Mes, Año), diferenciación CLUE vs Organización Única, Arqueo de Caja, Integridad Forense, Generador de Prompt para IA y Visor de Vista Previa Modal con Reporte Oficial en 2 Páginas Carta Exactas sin polución de UI.
- **[matriz_dinamica_permisos_rbac.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/matriz_dinamica_permisos_rbac.md)**: Arquitectura Híbrida de Permisos RBAC y User Overrides, blindaje de APIs (`C`, `R`, `U`, `D`), resolución de 5 parámetros, matriz de diagnóstico de bugs y sincronización del menú lateral.
- **[directorio_y_crud_pacientes.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/directorio_y_crud_pacientes.md)**: Directorio Clínico (`views/pacientes.pl`), Formulario Oficial (`views/crud_paciente.pl`), gobernanza `PACIENTES_ESTADO`, importación de rama familiar en 1 clic, política de baja en 2 niveles NOM-004, migración masiva CLUE y proyección SSOT al vuelo hacia `empleadosmun_<CLUES>.dat`.
- **[caja_rapida_y_multitarifa.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/caja_rapida_y_multitarifa.md)**: Proceso operativo de Caja Rápida, arquitectura Multi-Tarifa dinámica en conceptos, soporte para tarifas personalizadas al vuelo ("Otra") y estándares UI/UX del carrito.
- **[gestion_catalogos_serverside.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/gestion_catalogos_serverside.md)**: Arquitectura del Catálogo Universal 3NF, DataTables Server-Side AJAX (`deferRender: true`), paginación por defecto (10 registros) y normalización por CLUE.
- **[atencion_medica_y_consultas.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/atencion_medica_y_consultas.md)**: Pipeline global de atención médica, Guardia de Consulta Única Activa por Médico, Aislamiento estricto de Receta y Consentimiento Informado, Tratamientos Abiertos, Cargos Directos y Hub PACS.
- **[impresion_recibos_controlada.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/impresion_recibos_controlada.md)**: Protocolo unificado de impresión controlada para Recibos Privados y Recibos Públicos con Toolbar `.no-print`.
- **[visor_medico_y_dicom.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/visor_medico_y_dicom.md)**: Visor Médico, adjunto de imágenes radiológicas y estándares DICOM PACS.
- **[modulos_complementarios.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/modulos_complementarios.md)**: Especificación de Suite de Agendas (Médica & Renta de Espacios), Timeline Live en tiempo real (#FF0000), barra de dos niveles Two-Tier, días adyacentes interactivos (.calendar-cell-other-month), modales #modalAjustes y #modalCita con slider táctil, Quirófano Kanban, Odontograma SPA y **CRM Ventas / Deck Comercial RBAC + Wizard Multi-Skill + Log de Movimientos** (`docs/decks_comerciales/`, `api/decks_comerciales_api.pl`, `js/deck_wizard_engine.js`).
- **[crm_saas_ventas.md](file:///c:/xampp/htdocs/ospulso/docs/03_modules_and_workflows/crm_saas_ventas.md)**: Arquitectura aditiva del nuevo **CRM SaaS Ventas** (Fase 0 completada): bóveda aislada `/dat/crm/` (Zero-Trust), núcleo `utils/crm_saas_core.pm`, wireframe navegable `views/crm_saas_hub.pl`, menú lateral consolidado, dock móvil comercial y blindaje estricto de `views/crm_ventas.pl`.

### 🛠️ Capa 4: Estándares UI/UX, Diagnóstico y Operación (`docs/04_standards_and_ops/`)
- **[guia_estilo_ui_ux.md](file:///c:/xampp/htdocs/ospulso/docs/04_standards_and_ops/guia_estilo_ui_ux.md)**: Tokens de diseño CSS, paleta HSL, botones táctiles 48px, Drawer móvil en Expediente Clínico, Hero anti-distorsión, supresión de doble scroll, alineación total del menú lateral izquierdo a 42x42px, Estándar Editorial de Impresión en 2 Páginas Carta con Visor Modal, arquitectura Two-Tier Toolbar, Timeline Live en vista diaria, celdas adyacentes mensuales y modales en 2 columnas con slider táctil.
- **[protocolos_diagnostico_errores.md](file:///c:/xampp/htdocs/ospulso/docs/04_standards_and_ops/protocolos_diagnostico_errores.md)**: Diagnóstico de errores HTTP 500 Apache CGI, prevención de crashes de renderizado y sigilos.
- **[cumplimiento_y_contribucion.md](file:///c:/xampp/htdocs/ospulso/docs/04_standards_and_ops/cumplimiento_y_contribucion.md)**: Cumplimiento NOM-004 / NOM-024 y normas de contribución de código (PR).
- **[guion_pruebas_agenda_quirofano.md](file:///c:/xampp/htdocs/ospulso/docs/04_standards_and_ops/guion_pruebas_agenda_quirofano.md)**: Guion maestro de pruebas funcionales para Agenda Central, Inscripción de Pacientes y Tablero Quirófano Kanban (Casos 1 al 7).

---

## 🏛️ Diagrama Global de Flujo de Datos

```mermaid
graph TD
    subgraph CoreBaseline ["🏛️ Capa 1: Arquitectura Baseline"]
        EN001["Tenant Engine (CLUES)"]
        EN003["Identity & RBAC Engine (utils/permisos_utils.pl)"]
        EN005["Feature Engine (negocios_config.dat)"]
        EN007["Clinical Engine (SOAP JSON)"]
    end

    subgraph RBACFlow ["🛡️ Capa 3: Kernel RBAC Híbrido & Overrides"]
        UserSession["Sesión Activa ($id_usuario_sesion)"] --> RBACCheck["tiene_permiso_modulo($id_empresa, $role, $mod, $accion, $id_usuario)"]
        RBACCheck -->|1. User Override| UserDAT["Excepciones por Usuario (permisos_usuarios_<ID_EMPRESA>.dat)"]
        RBACCheck -->|2. Fallback Rol| RoleDAT["Matriz por Rol (permisos_roles_<ID_EMPRESA>.dat / dat/roles.dat)"]
        RBACCheck --> NavSidebar["Menú Lateral Izquierdo Dinámico (utils/sub_sidebar.pl)"]
        RBACCheck --> APIsProtect["Protección de Endpoints CRUD (api/*.pl) & Vistas"]
    end

    subgraph OSPulsoProd ["⚙️ Capa 3: Operación de Módulos"]
        CR["Caja Rápida (views/generar_recibo.pl)"] --> MultiTarifa["Motor Multi-Tarifa (tipos_tarifas_<CLUES>.dat)"]
        MultiTarifa --> Cart["Carrito Resumen Adaptable (flex flex-grow)"]
        Cart --> ReciboPriv["Recibo Privado (api/imprimir_recibo_caja.pl)"]
        Cart --> ReciboPub["Recibo Público (api/imprimir_recibo_publico.pl)"]
        
        CU["Catálogo Universal (views/manage_catalogo_universal.pl)"] --> ServerSide["DataTables Server-Side AJAX (api/crud_catalogo_universal_api.pl)"]
        ServerSide --> DATFiles["Archivos 3NF (.dat por CLUES)"]
    end

    subgraph DataStorage ["💾 Capa 2: Persistencia DAT"]
        ReciboPriv --> CashFlow["Efectivo Real (folios_recibos_privados.dat)"]
        ReciboPub --> CXCFlow["CXC Estado / Municipio (folios_recibos_publicos.dat)"]
        APIsProtect --> UserDAT
    end

    EN001 -.-> CU
    EN003 -.-> RBACFlow
    EN005 -.-> MultiTarifa
    EN007 -.-> CR
```

