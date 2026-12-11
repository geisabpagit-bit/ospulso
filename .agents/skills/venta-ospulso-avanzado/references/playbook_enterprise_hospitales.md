# Playbook Comercial Enterprise — Nivel Avanzado (Hospitales, Cadenas & CLUES)

> **Base Documental Verificada:** `docs/01_architecture/01_medentos_core_architecture.md`, `02_ospulso_master_blueprint.md`, `03_ospulso_master_specification.md`, `04_trazabilidad_quirofano_y_consentimientos.md`, `05_expediente_tecnico_indautor_derechos_autor.md`, `docs/02_data_and_rules/arquitectura_financiera.md`, `docs/03_modules_and_workflows/matriz_dinamica_permisos_rbac.md`, `resumen_ejecutivo_semanal.md`, `comunicacion_y_correos_masivos.md`, `docs/04_standards_and_ops/guia_estilo_ui_ux.md`, `ospulso.com`, `polymorphic-soap-plugins` y `rbac-security-access`.

---

## 1. Propuesta de Valor Central (Nivel 3 — OSpulso Diamond / Enterprise)

**"El Sistema Operativo Clínico Infraestructural para hospitales y redes multi-CLUES en México: gobierno Zero-Trust, trazabilidad forense entre caja privada y convenios públicos, y escalabilidad sin fricción."**

En hospitales, cadenas multi-sucursal e instituciones públicas o mixtas, el software deja de ser una herramienta de conveniencia y se convierte en **infraestructura crítica de riesgo legal, auditoría financiera y continuidad operativa**. **OSpulso Diamond** unifica múltiples sedes, roles segregados, quirófano, imagenología DICOM, finanzas de régimen mixto y cumplimiento **NOM-004 / NOM-024 / NOM-151** con propiedad intelectual formal registrada ante **INDAUTOR**.

---

## 2. Semáforo de Capacidades (Veracidad Técnica Enterprise)

### 🟢 Disponibles Hoy en Producción (Argumentos Auditables 100%)
1. **Arquitectura Multi-Tenant 3NF por CLUES y Multi-Sucursal (OSpulso Diamond):** Aislamiento estricto por tenant y clave oficial **CLUES** (`dat/catalogos_CLUE/<CLUES>/`), topología corporativa de matriz y sucursales, naturaleza Privada, Pública o Mixta, contadores atómicos independientes por sucursal (`ID_NEGOCIO|ID_SUCURSAL`) y catálogos universales Server-Side (`deferRender: true`).
2. **Seguridad Zero-Trust y Gobernanza RBAC Híbrida (API-RBAC + UI-RBAC):**
   - Resolución híbrida de 5 parámetros (`User Overrides` → `Matriz por Rol`) con facultades `C/R/U/D` por módulo y **Lockout Protection** institucional.
   - Aislamiento perimetral con `.htaccess`: prohibido el acceso directo a archivos `.dat` o estudios clínicos; toda radiografía o estudio diagnóstico se sirve exclusivamente mediante **proxy autenticado `NOM-004`**.
   - Bóveda documental Zero-Trust sin duplicidad (`api/boveda_paciente_api.pl`) y **Registro Formal de Obra ante INDAUTOR** (Arts. 101–102 LFDA), garantizando certeza jurídica al área legal/compras.
3. **Régimen Mixto e Integridad Forense Financiera (Efectivo Real vs. CXC Estado):**
   - Segregación inviolable entre **Efectivo Real en ventanilla** (`folios_recibos_privados.dat`) y **Cuentas por Cobrar de convenios gubernamentales/municipales** (`folios_recibos_publicos.dat`, gobernanza SaaS `PACIENTES_ESTADO`), eliminando por diseño la doble contabilidad.
   - **Caja Rápida Multi-Tarifa** (`ESTÁNDAR`, `MUNICIPIO`, `URGENCIAS`, `DOMINGOS_Y_FESTIVOS`, `PAQUETE_TODO_INCLUIDO`), **Liquidación de Honorarios Médicos** con retención/comisión auditable y doble firma.
   - **Resumen Ejecutivo Multi-Temporal (Día/Semana/Mes/Año):** Acredita clave **CLUES oficial** en membretes, reporte impreso exacto en **2 Páginas Carta** con 3 bloques de firma (*Caja/Finanzas, Dirección General, Auditoría OSpulso*), certificación forense de calidad de datos y **Prompt de Auditoría Hospitalaria Senior para IA**.
4. **Quirófano Kanban y Repositorio Atómico de Consentimientos Tipificados:**
   - **Quirófano Kanban (`views/quirofano_kanban.pl`):** Monitor de piso en tiempo real (`Programada` → `Pre-Op` → `En Quirófano` → `Recuperación` → `Alta`) centralizado con la Agenda Central (prohibido el agendamiento paralelo no controlado).
   - **Repositorio Atómico de Consentimientos Informados (`NOM-004`):** Tipificación formal (`CONSULTA_PROCEDIMIENTO`, `CIRUGIA_MAYOR`, `ANESTESIA`, `HEMODERIVADOS`, `REVOCACION`) con firmas digitales y candado de verificación obligatoria en práctica médica.
5. **Core Clínico Polimórfico Unificado + DICOM PACS + Odontograma 3D:** Un único pipeline SOAP de 6 pasos extensible por especialidad (`soap.objective.especialidad_data`) que evita mantener sistemas separados por departamento; **Dictado por Voz Universal**, firma y sellado **NOM-151**, bloqueo estricto de consulta única activa por médico (cero contaminación cruzada entre expedientes), **Visor DICOM PACS** nativo (entorno oscuro, WW/WL, mediciones en mm) y **Odontograma Digital Plus 3D**.
6. **Portal del Paciente + Entrega Documental WYSIWYG en Tiempo Real (Correo y WhatsApp):** Acceso centralizado del paciente a citas, **recetas**, **archivos complementarios**, estudios DICOM y consentimientos; emisión instantánea por **Correo y WhatsApp** con fidelidad **WYSIWYG 1:1** (PDF Hoja Carta sin páginas huérfanas, membrete institucional y **Validador Público QR `ospulso.com`**).
7. **Centro de Comunicación Masiva Jerárquica Anti-SPAM (`views/comunicacion_masiva.pl`):** Broadcast institucional con **frontera estricta de Tenant y RBAC** (Dirección/Admin Global → personal, médicos, recepción o cartera de pacientes; Médico → estrictamente sus propios pacientes atendidos bajo NOM-024), cumplimiento **CAN-SPAM** con desuscripción institucional, envío 1-a-1 progresivo por lotes (protege reputación IP/SMTP) y **auditoría forense por destinatario** (`ENVIADO`/`PENDIENTE`/`FALLIDO`).
8. **Protocolo Enterprise de Migración Blindada "Fricción Cero" (OSpulso Diamond):** 1) Auditoría Estructural de catálogos e históricos → 2) Migración Blindada Encriptada y mapeo de roles RBAC → 3) Arranque Guiado con agendas precargadas, certificación de expedientes y capacitación en vivo por rol.

### 🟡 Arquitectura Configurable / Proyecto Enterprise a Medida (Ser 100% Explícitos ante RFP/TI)
- **Trazabilidad Quirúrgica Extendida (en Blueprint `04_trazabilidad_quirofano_y_consentimientos.md`):** Checklist Pre-Op OMS interactivo, Time-Out firmado por instrumentista/anestesiólogo, Nota Transoperatoria integrada, monitoreo UCPA Aldrete automatizado y empaquetado automático de insumos de quirófano a cuenta.
- **Conectores de Interoperabilidad Profunda (`EN-008 Interoperability Engine`):** Integraciones a medida **HL7 v2 / FHIR / SIS / API REST** con sistemas externos de laboratorio, LIS/RIS o plataformas gubernamentales (`IMSS`, `ISSSTE`, `PEMEX`, `SEDENA`, `SEMAR`, Secretarías Estatales).
- **Hospitalización Completa (censo de camas/enfermería hospitalaria)**, **Facturación CFDI 4.0 masiva**, **Telemedicina nativa**, **Copiloto IA embebido** y **flujos masivos vía WhatsApp Business API** *(aclarar siempre que el envío documental en tiempo real por WhatsApp y Correo SÍ es 🟢 hoy)*.

---

## 3. Mapa de Interlocutores del Comité de Compras (Alineación por Rol)

| Stakeholder | Su Prioridad #1 | Argumento Clave OSpulso |
| :--- | :--- | :--- |
| **Dirección General / Consejo** | Control corporativo multi-sucursal, rentabilidad, riesgo reputacional | Resumen Ejecutivo 2 págs Carta multi-temporal, Prompt IA, orden 5S, escalabilidad **OSpulso Diamond**, certeza legal **INDAUTOR** |
| **Dirección Médica / Quirófano** | Adopción del cuerpo médico, cumplimiento NOM-004, seguridad del paciente | SOAP único extensible + Dictado por Voz, bloqueo anti-sesiones concurrentes, Quirófano Kanban + Consentimientos tipificados, DICOM PACS |
| **Finanzas / Contraloría** | Cero fugas, segregación privado vs. convenios, auditoría al centavo | Segregación inviolable Efectivo Real vs. CXC Estado (`PACIENTES_ESTADO`), Multi-Tarifa, liquidación de Honorarios con doble firma |
| **TI / Ciberseguridad** | Aislamiento multi-tenant, control de accesos, migración sin downtime | Zero-Trust (API-RBAC + UI-RBAC + `.htaccess` + proxy NOM-004), 3NF por CLUES, Migración Blindada en 3 fases |
| **Jurídico / Calidad** | Defensa médico-legal, protección de datos sensibles, trazabilidad | NOM-004 / NOM-024 / NOM-151, repositorio atómico de consentimientos (`CIRUGIA_MAYOR`, `ANESTESIA`, `HEMODERIVADOS`), auditoría de entregas y QR verificable |

---

## 4. Recorrido de Demo Ejecutiva (40–45 min ante Comité)

| Minuto | Bloque en Vivo | Audiencia Objetivo |
| :--- | :--- | :--- |
| `00:00 - 05:00` | **Encuadre Ejecutivo + Topología Multi-CLUES / Sucursales (`crm_ventas.pl` / arquitectura)** | Dirección General & TI |
| `05:00 - 12:00` | **Gobernanza Zero-Trust: Matriz RBAC Híbrida (`gestion_permisos_roles.pl`) + Menú Dinámico + Bóveda Proxy NOM-004** | TI, Jurídico & Dirección |
| `12:00 - 20:00` | **Flujo Clínico y Quirúrgico: Agenda Multi-Recurso → Quirófano Kanban → Consentimientos Tipificados → SOAP + Dictado Voz + DICOM PACS** | Dirección Médica & Calidad |
| `20:00 - 27:00` | **Integridad Financiera Régimen Mixto: Caja Multi-Tarifa, Efectivo Real vs. CXC Estado, Honorarios y Resumen Ejecutivo 2 Páginas Carta + Prompt IA** | Contraloría & Dirección General |
| `27:00 - 34:00` | **Experiencia Paciente y Comunicación Institucional: Envío WYSIWYG (Correo/WhatsApp + QR), Portal del Paciente y Centro de Comunicación Masiva Anti-SPAM con auditoría** | Dirección General & Operaciones |
| `34:00 - 45:00` | **Migración Blindada "Fricción Cero", Frontera de Alcance (🟢 hoy vs. 🟡 a medida) y Plan de Piloto / Propuesta `[PRECIO_PLAN_DIAMOND]`** | Comité Completo |

---

## 5. Diseño de Funnel y Calibración de Entregables (Nivel 3)

- **Funnel Enterprise B2B SaaS (Ciclo 1–4 meses · ABM):**
  1. **TOFU (ABM):** Acercamiento ejecutivo personalizado por cuenta (Hospital/Cadena/CLUES) anclado a 1 riesgo estratégico (auditoría NOM-004, régimen mixto o fragmentación multi-sucursal).
  2. **MOFU 1 (Discovery Ejecutivo):** Sesión SPIN con sponsor interno para mapear comité, número de sedes/CLUES, roles y sistemas heredados.
  3. **MOFU 2 (Demo a Comité + Validación Técnica/TI):** Demo de 45 min + revisión transparente de alcances 🟢 vs. 🟡.
  4. **BOFU (Propuesta / PoC / Licitación):** Business Case + Cronograma de Migración Blindada + Cotización `[PRECIO_PLAN_DIAMOND]` + Cierre y Arranque por fases.
- **Calibración de Extensión (Punto 7):**
  - **Guiones ejecutivos:** `~135 palabras/min` (ritmo pausado y autoritativo) con marcas `[MM:SS]`.
  - **Propuestas / Dossiers / RFP:** `~450–500 palabras/página Carta` (*Resumen Ejecutivo → Diagnóstico de Riesgos → Arquitectura OSpulso Diamond → Seguridad y Cumplimiento MX → Plan de Migración Blindada → Esquema de Inversión `[PRECIO_PLAN_DIAMOND]`*).
  - **Decks de Comité:** Separar slides con `---` (*Título Ejecutivo | Impacto / Gobernanza | Evidencia en OSpulso | Notas del Director Comercial*).

---

## 6. Slots Extensibles (Mantenimiento Futuro — NO Inventar Datos Mientras Estén Vacíos)

### [SLOT EXTENSIBLE] Matriz de Planes Diamond, Licenciamiento y Servicios de Implementación
- **Estado actual:** Cotización corporativa a la medida (`[PRECIO_PLAN_DIAMOND]`, `[ALCANCE_IMPLEMENTACION]`).

### [SLOT EXTENSIBLE] Evidencia Social, Casos de Éxito Hospitalarios y Benchmarks MX
- **Estado actual:** Pendiente de carga aprobada. **Prohibido inventar nombres de hospitales clientes, métricas o SLAs no firmados.**

### [SLOT EXTENSIBLE] Battlecards Competitivas Enterprise MX (HIS / ERP Hospitalarios)
- **Estado actual:** Pendiente de carga. Enfocarse en hechos verificables: velocidad de despliegue sin meses de parálisis, Zero-Trust RBAC híbrido, segregación forense Efectivo vs. CXC Estado, DICOM + SOAP polimórfico unificado y registro INDAUTOR.

### [SLOT EXTENSIBLE] Tabla de Sub-verticales Enterprise y Módulos
| Sub-vertical | Dolor Estratégico | Capacidades Estrella OSpulso |
| :--- | :--- | :--- |
| **Hospital Privado** | Control de quirófano, honorarios médicos complejos, defensa médico-legal NOM-004 | Quirófano Kanban + Consentimientos Tipificados + RBAC Híbrido + Multi-Tarifa/Honorarios + DICOM PACS |
| **Cadena / Red Multi-Sucursal (Diamond)** | Operación inconsistente entre sedes, falta de consolidado directivo, riesgo de migración | Arquitectura Multi-Sucursal/3NF + Resumen Ejecutivo 2 págs + Comunicación Masiva Jerárquica + Migración Blindada |
| **Institución Pública o Mixta con CLUES** | Doble contabilidad entre privado y subsidio/convenios, auditorías gubernamentales | Régimen Mixto (`PACIENTES_ESTADO`: Caja Real vs. CXC Estado) + Catálogos 3NF por CLUES + Reporte con clave CLUES oficial |
| *(Agregar nuevas especialidades/integraciones conforme pasen de 🟡 a 🟢 en `docs/README.md`)* | — | — |
