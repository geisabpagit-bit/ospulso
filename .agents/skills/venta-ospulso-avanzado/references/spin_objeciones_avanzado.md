# Banco SPIN Multi-Stakeholder y Matriz de Objeciones — Nivel Avanzado (Enterprise)

## 1. Preguntas y Respuestas de Descubrimiento SPIN por Stakeholder (Hospitales / Cadenas / CLUES)

### S — Situación (Arquitectura operativa, regulatoria y financiera actual)
- **Dirección General / Operaciones:** *"¿Cuántas sedes, consultorios, quirófanos y perfiles de usuario operan actualmente, y cuántos sistemas distintos utilizan hoy entre agenda, expediente clínico, imagenología, caja y reportes directivos?"*
- **Finanzas / Contraloría:** *"¿Operan bajo régimen 100% privado o bajo régimen mixto con convenios públicos/municipales o aseguradoras, y cómo concilian hoy el efectivo en ventanilla frente a las cuentas por cobrar institucionales?"*
- **TI / Seguridad:** *"¿Cómo gestionan hoy la segregación de permisos por rol y usuario, el resguardo de estudios diagnósticos (DICOM/RX) y la trazabilidad de auditoría sobre expedientes?"*
- **Dirección Médica / Calidad:** *"¿Cómo administran actualmente la programación quirúrgica, el resguardo de consentimientos informados (`CIRUGIA_MAYOR`, `ANESTESIA`, `HEMODERIVADOS`) y la supervisión de cumplimiento NOM-004 / NOM-024?"*

### P — Problema (Brechas de gobierno, riesgo y fragmentación)
- **Dirección General:** *"¿Dónde pierden hoy más visibilidad entre sucursales o áreas: en consolidar indicadores semanales confiables, en controlar fugas operativas o en estandarizar el servicio al paciente?"*
- **Finanzas / Contraloría:** *"¿Con qué frecuencia enfrentan riesgos de doble conteo entre estados de cuenta, recibos privados y órdenes de convenio público, o retrasos en la liquidación auditable de honorarios médicos?"*
- **TI / Seguridad:** *"¿Qué vulnerabilidades les preocupan hoy respecto a archivos clínicos accesibles sin proxy autenticado, permisos demasiado amplios por rol o silos de datos entre departamentos?"*
- **Dirección Médica / Jurídico:** *"¿Han detectado consentimientos informados desconectados del expediente principal, notas clínicas incompletas antes de una auditoría o dificultad para demostrar trazabilidad cronológica real?"*

### I — Implicación (Costo estratégico, legal y financiero para el Comité)
- **Dirección General / Finanzas:** *"Si cada sucursal o área financiera consolida datos en sistemas distintos y existe riesgo de mezclar caja real con cuentas por cobrar institucionales, ¿qué impacto tiene tomar decisiones de liquidez o expansión con cifras desfasadas o no auditables?"*
- **Jurídico / Calidad:** *"Ante una controversia médico-legal en un procedimiento quirúrgico o una inspección sanitaria bajo NOM-004 / NOM-024, ¿cuál es el costo reputacional y jurídico de no contar con consentimientos tipificados firmados, notas selladas bajo NOM-151 y un control estricto de quién consultó cada estudio?"*
- **TI / Operaciones:** *"Mantener múltiples plataformas desconectadas (expediente por un lado, visor DICOM por otro, caja y comunicación aparte) no solo multiplica licencias y soporte: eleva la fricción del cuerpo médico y bloquea el crecimiento hacia nuevas sedes."*

### N — Necesidad-Beneficio (Visión de valor de OSpulso Diamond)
- **Dirección General:** *"¿Qué valor tendría operar todas sus unidades sobre una arquitectura 3NF aislada por CLUES/sucursal, recibiendo un Resumen Ejecutivo oficial en 2 páginas Carta con firmas de control interno y Prompt de Auditoría Hospitalaria IA?"*
- **Finanzas:** *"Si el sistema separara por diseño el Efectivo Real en caja de las Cuentas por Cobrar de convenios (`CXC Estado`), automatizara tarifas y liquidación de honorarios con doble firma y cuadrara al centavo con cada folio, ¿qué certidumbre ganaría Contraloría?"*
- **TI / Jurídico / Dirección Médica:** *"¿Cómo reduciría el riesgo institucional contar con RBAC Híbrido (API + UI + User Overrides), estudios clínicos tras proxy autenticado Zero-Trust, Quirófano Kanban centralizado, consentimientos tipificados NOM-004, entrega documental WYSIWYG con QR verificable y Comunicación Masiva Jerárquica con auditoría forense?"*

---

## 2. Matriz de Objeciones Enterprise y Respuestas de Nivel Directivo

| Objeción del Comité (Stakeholder) | Preocupación Real | Respuesta de Director Enterprise (Validación → Transparencia → Evidencia OSpulso) |
| :--- | :--- | :--- |
| **"¿Cómo garantizan seguridad de datos clínicos y cumplimiento legal en México?"** *(TI / Jurídico)* | Riesgo de brecha de datos PHI, auditoría COFEPRIS/NOM y certeza jurídica del proveedor. | *"OSpulso opera bajo **denegación implícita / Zero-Trust**: doble guardia **API-RBAC + UI-RBAC** con resolución híbrida de 5 parámetros (excepciones por usuario + matriz por rol), aislamiento perimetral `.htaccess` donde ningún `.dat` ni estudio clínico es accesible públicamente (todo estudio pasa por proxy autenticado NOM-004), cumplimiento **NOM-004 / NOM-024 / NOM-151** y obra registrada formalmente ante **INDAUTOR**."* |
| **"Necesitamos interoperabilidad HL7/FHIR/SIS y trazabilidad quirúrgica OMS/Aldrete completa."** *(TI / Dirección Médica)* | Evitar promesas falsas en RFP y evaluar viabilidad real de arquitectura. | *"Total transparencia: **hoy en producción** cuentan con Quirófano Kanban centralizado con Agenda, Repositorio Atómico de Consentimientos Tipificados (`CIRUGIA_MAYOR`, `ANESTESIA`, `HEMODERIVADOS`), Visor DICOM PACS nativo, SOAP polimórfico NOM-004 y segregación 3NF por CLUES. Los conectores **HL7/FHIR/SIS/API REST** y la capa extendida de **Checklist OMS / UCPA Aldrete** están arquitecturados sobre nuestros motores desacoplados y se cotizan y entregan como **fase de proyecto Enterprise a la medida** con hitos verificables."* |
| **"Migrar un hospital o varias sedes en operación es demasiado riesgoso."** *(Dirección General / Operaciones)* | Temor a parálisis operativa (downtime) y pérdida de históricos. | *"Por eso **OSpulso Diamond** nunca realiza un 'apagón brusco'. Ejecutamos **Migración Blindada Fricción Cero** en 3 fases controladas: 1) Auditoría Estructural de catálogos, CLUES e históricos; 2) Migración Blindada Encriptada y validación paralela de roles RBAC; 3) Arranque Guiado por sucursal/área con agendas precargadas, certificación de expedientes y capacitación en vivo por rol."* |
| **"Ya invertimos en un HIS hospitalario tradicional; cambiar cuesta demasiado."** *(Finanzas / Consejo)* | Costo hundido y percepción de alto costo de cambio. | *"El mayor costo rara vez es la licencia anterior, sino la fricción diaria que obliga a pagar visores externos, cuadrar honorarios y convenios en Excel y perder productividad médica. Podemos estructurar un **piloto acotado en 1 sede o unidad ambulatoria** con cotización a la medida (`[PRECIO_PLAN_DIAMOND]`) para que validen adopción médica (Dictado por Voz + SOAP único), integridad financiera (Caja vs. CXC) y Resumen Ejecutivo antes de escalar a toda la red."* |
| **"¿Cómo evitan que campañas o comunicaciones internas violen confidencialidad o saturen el correo?"** *(Jurídico / TI)* | Riesgo de fuga de padrón y bloqueo de dominio corporativo. | *"Nuestro **Centro de Comunicación Masiva Jerárquica** aplica fronteras estrictas de Tenant y RBAC: Administración difunde memorándums o campañas preventivas institucionales a su organización, mientras cada médico está bloqueado por sistema para contactar únicamente a sus propios pacientes atendidos (NOM-024). Además despacha 1-a-1 por lotes progresivos sin CC/BCC, con Termómetro Anti-SPAM, pie CAN-SPAM y auditoría forense por destinatario."* |
| **"Envíenos una propuesta económica formal antes de reunirnos con el comité."** *(Compras)* | Proceso formal sin contexto suficiente para dimensionar correctamente. | *"Con mucho gusto preparamos una propuesta formal impecable. Para no entregarles un rango impreciso que haga perder tiempo al Comité, solo necesitamos una llamada ejecutiva de 20 minutos para confirmar 4 variables: número de sedes/CLUES, usuarios por rol, régimen (privado o mixto con convenios) y módulos prioritarios (🟢 arranque inmediato vs. 🟡 integraciones a medida). ¿La agendamos el [Día]?"* |

---

## 3. [SLOT EXTENSIBLE] Bitácora de Objeciones Emergentes de Campo (Enterprise)

*Instrucción de mantenimiento (revisión mensual): documentar objeciones de comités hospitalarios, áreas de TI o licitaciones reales y su respuesta ganadora.*

| Fecha | Sub-vertical / Stakeholder | Objeción Detectada | Respuesta Validada |
| :--- | :--- | :--- | :--- |
| *(Pendiente de captura de campo)* | — | — | — |
