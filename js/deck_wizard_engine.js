/**
 * OSpulso / SDM 2.0 - Motor del Módulo Deck Comercial y Wizard Multi-Skill
 * Espejo operativo de los skills:
 *   - venta-ospulso-basico (Consultorio Individual 1 persona · SMB Pequeñas MX)
 *   - venta-ospulso-intermedio (Clínicas 2+ personas · SMB Medianas MX)
 *   - venta-ospulso-avanzado (Hospitales, Cadenas y CLUES · Enterprise Diamond MX)
 *
 * Funciones principales:
 *   1. Listado, filtrado, apertura, descarga, guiones (modal) y borrado emparejado (PDF+HTML+guiones).
 *   2. Visor modal de Log de Movimientos (CREAR/ELIMINAR) con liga directa al log completo.
 *   3. Wizard interactivo por skill que genera SIEMPRE ambos archivos (HTML portable + PDF Carta Horizontal WYSIWYG)
 *      y los guiones comerciales copiables de Correo Anti-SPAM y WhatsApp.
 */
(function(global) {
    'use strict';

    var SKILL_CATALOG = {
        basico: {
            id: 'basico',
            skillName: 'venta-ospulso-basico',
            nivelLabel: 'Básico',
            tituloCorto: 'Nivel Básico · Consultorio Individual',
            segmento: 'Consultorio Dental o Médico Unipersonal (1 profesional · SMB Pequeñas MX)',
            actor: 'Agente de Ventas Minorista / Detalle',
            badgeCls: 'bg-success-subtle text-success',
            propuestaValor: 'Tu consultorio completo en la palma de la mano: sin ruido hospitalario, con orden 5S, cumplimiento NOM-004 y entrega instantánea por Correo y WhatsApp.',
            precioPlaceholder: '[PRECIO_PLAN]',
            demoMinutos: '15–20 min',
            ctaLabel: 'Agendar Demo Guiada (15 min)',
            subverticales: [
                { id: 'odonto_individual', label: 'Odontólogo(a) Independiente', moduloEstrella: 'Odontograma Digital Plus 3D FDI + Visor DICOM + Presupuesto a Caja', dolorBase: 'presupuestos perdidos, radiografías sueltas y pacientes que no vuelven a limpieza' },
                { id: 'medico_general', label: 'Médico General / Familiar Privado', moduloEstrella: 'Wizard SOAP 6 Pasos + Dictado por Voz + Recetas WYSIWYG por WhatsApp/QR', dolorBase: 'horas redactando notas de noche y recetas dispersas' },
                { id: 'especialista_privado', label: 'Especialista Privado (Pediatría, Gineco, Derma, Trauma)', moduloEstrella: 'Visor DICOM PACS + Bóveda Zero-Trust + Role Switcher 1-Clic', dolorBase: 'estudios/ultrasonidos en WhatsApp personal y doble sombrero médico/administrador' },
                { id: 'mixto_individual', label: 'Consultorio Individual Mixto (Médico / Dental)', moduloEstrella: 'Expediente SOAP 6 Pasos + Dictado Voz + DICOM PACS + Portal del Paciente', dolorBase: 'captura lenta de notas, desorden en agenda/recibos y temor a revisión COFEPRIS' }
            ],
            conversaciones: [
                { id: 'brochure_inicial', label: 'Primer contacto informativo / Brochure de presentación' },
                { id: 'prospeccion_fria', label: 'Primer contacto en frío (WhatsApp / Correo)' },
                { id: 'llamada_discovery', label: 'Llamada rápida de descubrimiento SPIN' },
                { id: 'demo_guiada', label: 'Demo Guiada 1-a-1 (15–20 min)' },
                { id: 'seguimiento_post_demo', label: 'Seguimiento post-demo / Reactivación de prospecto' }
            ],
            objetivos: [
                { id: 'agendar_demo', label: 'Educar, generar interés y agendar Demo Guiada' },
                { id: 'prospectar_leads', label: 'Prospectar y calificar leads de consultorio' },
                { id: 'proponer_cierre', label: 'Presentar propuesta consultiva y cerrar alta' },
                { id: 'reactivar_prospecto', label: 'Reactivar prospecto frío o indeciso' }
            ],
            dolores: [
                { id: 'notas_noche_cofepris', label: 'Perder horas redactando notas de noche y temor a COFEPRIS (NOM-004)', detalle: 'Notas incompletas, recetas en papel y falta de consentimientos firmados bajo NOM-004/NOM-151.' },
                { id: 'caos_whatsapp_excel', label: 'Caos operativo entre Excel, papel y estudios en WhatsApp personal', detalle: 'Radiografías, estudios y agenda repartidos sin respaldo centralizado ni Portal del Paciente.' },
                { id: 'pacientes_no_vuelven', label: 'Pacientes que no regresan a revisiones/limpiezas por falta de seguimiento', detalle: 'Sin canal Anti-SPAM para reactivar a los propios pacientes atendidos con campañas preventivas.' },
                { id: 'doble_sombrero', label: 'Hacer todo solo: atender, agendar, cobrar y llevar cuentas', detalle: 'Desgaste diario al cambiar entre rol clínico y administrativo sin un flujo simple en 3 clics.' }
            ],
            enfoquesSpin: [
                { id: 'spin_completo', label: 'SPIN Completo (Situación → Problema → Implicación → Necesidad)' },
                { id: 'situacion', label: 'Situación (S) — Radiografía actual del consultorio' },
                { id: 'problema', label: 'Problema (P) — Fricciones diarias y cuellos de botella' },
                { id: 'implicacion', label: 'Implicación (I) — Costo en horas, ingresos y riesgo NOM-004' },
                { id: 'necesidad', label: 'Necesidad-Beneficio (N) — Valor tangible y retorno' }
            ],
            objeciones: [
                {
                    id: 'excel_papel',
                    label: 'Ya llevo todo en Excel / libretas y me funciona',
                    respuesta: 'Excel resuelve lo básico al inicio, pero no protege ante NOM-004 ni agiliza radiografías ni seguimiento. Con Migración Blindada Fricción Cero pasamos tu padrón de Excel a OSpulso en 3 pasos (Auditoría → Migración Encriptada → Arranque Guiado) sin perder históricos ni frenar consultas.'
                },
                {
                    id: 'software_hospital_caro',
                    label: 'Soy un consultorio pequeño, suena a software de hospital caro',
                    respuesta: 'OSpulso escala al modo Consultorio Individual ocultando todo el ruido hospitalario y con cotización a la medida ([PRECIO_PLAN]). Incluye herramientas que suelen cobrarse aparte (Visor DICOM PACS, Odontograma 3D, Portal del Paciente y Comunicación Masiva Anti-SPAM).'
                },
                {
                    id: 'curva_aprendizaje',
                    label: 'No tengo tiempo de aprender un sistema complicado',
                    respuesta: 'OSpulso sigue la Regla de los 3 Clics, incluye Dictado por Voz Universal en todos los campos narrativos y Role Switcher en 1 clic (<300 ms) entre Modo Médico y Modo Administrador desde celular, tablet o computadora.'
                },
                {
                    id: 'whatsapp_portal',
                    label: 'Mis pacientes ya me piden todo por WhatsApp, no usarán un portal',
                    respuesta: 'No cambiamos su hábito: en cuanto emites la receta, consentimiento o recibo Carta 1:1 con QR ospulso.com, se envía en tiempo real por WhatsApp y Correo. Además el Portal del Paciente actúa como su bóveda personal para que nunca más te pidan reenviar estudios un domingo.'
                }
            ],
            spinBank: {
                S: [
                    '¿Hoy cómo lleva su agenda, expedientes y radiografías: en papel, Excel/WhatsApp o con algún software previo?',
                    'Al emitir una receta o recibo, ¿cómo se lo entrega al paciente y dónde resguarda el respaldo?'
                ],
                P: [
                    '¿Cuántas horas a la semana termina quedándose después de consulta para ponerse al corriente con notas clínicas o cuentas?',
                    'Ante una visita de verificación COFEPRIS (NOM-004), ¿qué tan rápido mostraría expedientes completos con consentimientos firmados y sellados?'
                ],
                I: [
                    'Dedicar 45 minutos diarios extra a teclear notas y cuadrar recibos equivale a más de 15 horas al mes de desgaste o consultas no cobradas.',
                    'Sin seguimiento ordenado a pacientes ya atendidos, cada mes se pierden consultas preventivas y limpiezas que ya estaban ganadas.'
                ],
                N: [
                    'Dictar notas SOAP por voz en segundos, cambiar entre Modo Médico y Admin en 1 clic y entregar receta/recibo Carta 1:1 por Correo y WhatsApp con QR.',
                    'Reactivar pacientes dormidos con Comunicación Masiva Anti-SPAM exclusiva para sus propios pacientes atendidos (NOM-024).'
                ]
            },
            pilaresVerde: [
                'Role Switcher en 1 Clic (<300 ms): Modo Médico ↔ Modo Administrador en una sola cuenta con cédula automática en recetas.',
                'Expediente SOAP de 6 Pasos + Dictado por Voz Universal + Cumplimiento NOM-004 / NOM-024 / NOM-151 e INDAUTOR.',
                'Odontograma Digital Plus 3D (FDI/ISO 3950) con evolución y presupuesto inyectado directo a caja.',
                'Visor DICOM PACS nativo (WW/WL, Zoom, Pan, mediciones en mm) + Bóveda Zero-Trust protegida por proxy NOM-004.',
                'Entrega documental WYSIWYG 1:1 en tiempo real por Correo y WhatsApp (PDF Carta + QR ospulso.com) + Portal del Paciente.',
                'Centro de Comunicación Masiva Anti-SPAM (solo tus pacientes atendidos) + Migración Blindada desde Excel en 3 pasos.'
            ],
            pilaresAmarillo: [
                'Facturación electrónica CFDI 4.0 nativa.',
                'Bots/recordatorios automatizados masivos vía WhatsApp Business API (el envío documental 1-a-1 por WhatsApp SÍ es productivo hoy).',
                'Telemedicina con videollamada embebida y Copiloto IA dentro de la nota.'
            ],
            flujoPasos: [
                { num: '01', titulo: 'Agenda 3 Clics', desc: 'Citas anti-colisión en 7 estados desde celular o PC.' },
                { num: '02', titulo: 'Consulta SOAP + Voz', desc: 'Dicta notas, abre DICOM o Odontograma 3D con candado NOM-004.' },
                { num: '03', titulo: 'Cobro Directo', desc: 'Sin ventanilla hospitalaria; recibo Carta 1:1 al instante.' },
                { num: '04', titulo: 'WhatsApp + Portal', desc: 'Envío real de receta/recibo con QR y bóveda para el paciente.' },
                { num: '05', titulo: 'Reactiva Cartera', desc: 'Campañas Anti-SPAM 1-a-1 a tus propios pacientes atendidos.' }
            ]
        },

        intermedio: {
            id: 'intermedio',
            skillName: 'venta-ospulso-intermedio',
            nivelLabel: 'Intermedio',
            tituloCorto: 'Nivel Intermedio · Clínicas (2+ Personas)',
            segmento: 'Clínicas Multi-Rol, Policlínicas, Clínicas Dentales Multi-Sillón y Centros de Diagnóstico (SMB Medianas MX)',
            actor: 'Consultor de Ventas B2B Experto',
            badgeCls: 'bg-primary-subtle text-primary',
            propuestaValor: 'Gobierno total de tu clínica en un solo sistema operativo: cero fugas de caja, roles blindados con RBAC y equipo médico-administrativo sincronizado al centavo.',
            precioPlaceholder: '[PRECIO_PLAN]',
            demoMinutos: '25–30 min',
            ctaLabel: 'Agendar Demo Multi-Rol (25 min)',
            subverticales: [
                { id: 'clinica_dental_multisillon', label: 'Clínica Dental Multi-Sillón', moduloEstrella: 'Odontograma 3D FDI + Visor DICOM + Liquidación de Honorarios + RBAC', dolorBase: 'presupuestos perdidos entre odontólogos, fugas de caja y honorarios en Excel' },
                { id: 'policlinica_especialidades', label: 'Policlínica / Centro de Especialidades', moduloEstrella: 'Matriz RBAC C/R/U/D + Agenda Multi-Médico + Caja Multi-Tarifa + Resumen Ejecutivo 2 págs', dolorBase: 'descontrol entre recepción y médicos, cuadres manuales y falta de visibilidad directiva' },
                { id: 'centro_diagnostico', label: 'Centro de Diagnóstico / Imagenología', moduloEstrella: 'Visor DICOM PACS + Bóveda Zero-Trust + Portal Paciente + Multi-Tarifa', dolorBase: 'entrega lenta de estudios y tarifas complejas sin trazabilidad' },
                { id: 'clinica_renta_espacios', label: 'Clínica con Renta de Espacios / Consultorios', moduloEstrella: 'Módulo Renta de Espacios + Agenda Multi-Recurso + Control de Ingresos/Egresos', dolorBase: 'empalmes de consultorios físicos y control manual de rentas por hora' }
            ],
            conversaciones: [
                { id: 'prospeccion_b2b', label: 'Prospección B2B a Dueño / Socio Director / Gerente' },
                { id: 'discovery_b2b', label: 'Llamada de descubrimiento SPIN con Dirección' },
                { id: 'demo_multirol', label: 'Demo Guiada Multi-Rol (25–30 min)' },
                { id: 'presentacion_socios', label: 'Presentación Ejecutiva a Socios / Contabilidad' },
                { id: 'seguimiento_propuesta', label: 'Seguimiento de propuesta comercial B2B' }
            ],
            objetivos: [
                { id: 'agendar_demo_b2b', label: 'Agendar Demo Multi-Rol con Socio / Director' },
                { id: 'proponer_clinica', label: 'Presentar propuesta B2B y arquitectura de control' },
                { id: 'cerrar_acuerdo', label: 'Alinear a socios/contador y cerrar implementación' },
                { id: 'expandir_modulos', label: 'Expansión de módulos y usuarios en clínica activa' }
            ],
            dolores: [
                { id: 'fugas_caja_honorarios', label: 'Fugas de efectivo en caja y caos al liquidar honorarios médicos en Excel', detalle: 'Diferencias en cortes diarios, cobros sin trazabilidad y fricción mensual con especialistas.' },
                { id: 'sin_rbac_control', label: 'Falta de control de permisos entre recepción, médicos y administración', detalle: 'Riesgo de acceso indebido a notas clínicas, cancelación de folios o fuga de base de pacientes.' },
                { id: 'caos_agenda_multimedico', label: 'Empalmes en agenda multi-médico y consultorios desaprovechados', detalle: 'Horarios mezclados sin desacoplar horario de sucursal vs. disponibilidad particular por médico.' },
                { id: 'decisiones_a_ciegas', label: 'Juntas de socios sin reporte ejecutivo consolidado al centavo', detalle: 'Horas perdidas consolidando hojas dispersas para conocer demanda, ingresos reales y utilidad.' }
            ],
            enfoquesSpin: [
                { id: 'spin_completo', label: 'SPIN Completo B2B (S → P → I → N)' },
                { id: 'situacion', label: 'Situación (S) — Roles, tarifas y cortes actuales' },
                { id: 'problema', label: 'Problema (P) — Fugas de caja, empalmes y permisos' },
                { id: 'implicacion', label: 'Implicación (I) — Impacto en margen neto y riesgo NOM-024' },
                { id: 'necesidad', label: 'Necesidad-Beneficio (N) — Control RBAC y Resumen Ejecutivo 2 págs' }
            ],
            objeciones: [
                {
                    id: 'resistencia_medicos',
                    label: 'Mis médicos se resisten a usar software nuevo; dicen que los hace lentos',
                    respuesta: 'Eliminamos la captura pesada: Dictado por Voz en toda la nota SOAP, Regla de los 3 Clics, Visor DICOM y Odontograma 3D en una sola pantalla. En la demo un médico líder valida en 5 minutos que le ahorra tiempo real.'
                },
                {
                    id: 'paralisis_migracion',
                    label: 'Cambiar de sistema nos va a paralizar la operación',
                    respuesta: 'Aplicamos Migración Blindada Fricción Cero en 3 fases: 1) Auditoría Estructural de catálogos/históricos, 2) Migración Encriptada con mapeo de roles RBAC, 3) Arranque Guiado con agendas precargadas y capacitación en vivo por rol.'
                },
                {
                    id: 'fuga_base_datos',
                    label: 'Me preocupa que recepción vea expedientes o un médico se lleve la base',
                    respuesta: 'RBAC Híbrido (API + UI + User Overrides) bloquea por diseño qué puede Crear, Leer, Editar o Borrar cada persona. En Comunicación Masiva, cada médico solo puede contactar a sus propios pacientes atendidos (NOM-024).'
                },
                {
                    id: 'revision_socios',
                    label: 'Tengo que revisarlo con mis socios / contador',
                    respuesta: 'Entregamos un Resumen Ejecutivo listo para junta con el mapeo de roles RBAC, flujo de Caja Multi-Tarifa/Honorarios y muestra del Reporte Ejecutivo Semanal en 2 páginas Carta con Prompt de Auditoría IA.'
                }
            ],
            spinBank: {
                S: [
                    '¿Cuántos médicos/especialistas y personal de recepción o caja operan hoy, y manejan múltiples tarifas (estándar, urgencias, paquetes)?',
                    '¿Cómo realizan el corte de caja diario y el cálculo de liquidación de honorarios o comisiones a cada médico?'
                ],
                P: [
                    '¿En qué momento del mes aparecen diferencias en caja, recibos cancelados sin trazabilidad o fricciones por honorarios?',
                    '¿Cuántas horas les toma consolidar ingresos reales, egresos y demanda por especialidad para una junta de socios?'
                ],
                I: [
                    'Operar con agenda, expediente y caja desconectados provoca doble captura, fugas silenciosas y exposición legal bajo NOM-004/024.',
                    'Si recepción puede ver notas clínicas o cancelar folios sin rastro, el riesgo operativo y comercial escala cada mes.'
                ],
                N: [
                    'Matriz RBAC C/R/U/D + User Overrides, Caja Multi-Tarifa, Liquidación de Honorarios con doble firma y Resumen Ejecutivo exacto en 2 Hojas Carta con Prompt IA.',
                    'Portal del Paciente, envío WYSIWYG por Correo/WhatsApp con QR y Centro de Comunicación Masiva Anti-SPAM para reactivar cartera.'
                ]
            },
            pilaresVerde: [
                'Matriz Dinámica RBAC (C/R/U/D + User Overrides + Lockout Protection) con doble guardia API-RBAC y UI-RBAC.',
                'Agenda Multi-Médico desacoplada (horario sucursal vs. horario por médico, horario continuo y Renta de Espacios).',
                'Caja Rápida Multi-Tarifa + Liquidación Dinámica de Honorarios Médicos con cálculo de retención y recibo con doble firma.',
                'Resumen Ejecutivo (Día/Semana/Mes/Año) en 2 Páginas Carta exactas + certificación forense + Prompt de Auditoría IA.',
                'Core Clínico Polimórfico (SOAP 6 pasos + Dictado Voz + Odontograma 3D FDI + Visor DICOM PACS + Bóveda Zero-Trust).',
                'Entrega WYSIWYG (Correo + WhatsApp QR), Portal del Paciente y Centro de Comunicación Masiva Anti-SPAM con auditoría.'
            ],
            pilaresAmarillo: [
                'Facturación electrónica CFDI 4.0 nativa integrada al cobro.',
                'Bots masivos automatizados vía WhatsApp Business API (el envío documental en tiempo real por WhatsApp SÍ es productivo hoy).',
                'Telemedicina embebida, Copiloto IA en tiempo real y conectores externos HL7/FHIR/API REST.'
            ],
            flujoPasos: [
                { num: '01', titulo: 'Gobierno RBAC', desc: 'Cada rol (Admin, Médico, Recepción) ve solo lo autorizado.' },
                { num: '02', titulo: 'Agenda Multi-Recurso', desc: 'Consultorios, médicos y Renta de Espacios sin colisiones.' },
                { num: '03', titulo: 'Clínica Polimórfica', desc: 'SOAP + Voz + DICOM + Odontograma 3D con candado NOM-004.' },
                { num: '04', titulo: 'Caja y Honorarios', desc: 'Multi-tarifa al centavo y liquidación con doble firma.' },
                { num: '05', titulo: 'Dirección 2 Págs + IA', desc: 'Resumen Ejecutivo 2 hojas Carta, Prompt IA y campañas Anti-SPAM.' }
            ]
        },

        avanzado: {
            id: 'avanzado',
            skillName: 'venta-ospulso-avanzado',
            nivelLabel: 'Avanzado',
            tituloCorto: 'Nivel Avanzado · Enterprise Diamond / CLUES',
            segmento: 'Hospitales, Cadenas Multi-Sucursal, Redes de Salud e Instituciones Públicas/Mixtas con CLUES (Enterprise MX)',
            actor: 'Director de Ventas Enterprise B2B SaaS',
            badgeCls: 'bg-dark text-white',
            propuestaValor: 'El Sistema Operativo Clínico Infraestructural para hospitales y redes multi-CLUES en México: gobierno Zero-Trust, trazabilidad forense entre caja privada y convenios públicos, y escalabilidad sin fricción.',
            precioPlaceholder: '[PRECIO_PLAN_DIAMOND]',
            demoMinutos: '40–45 min',
            ctaLabel: 'Agendar Sesión de Arquitectura (45 min)',
            subverticales: [
                { id: 'hospital_privado', label: 'Hospital Privado con Quirófano', moduloEstrella: 'Quirófano Kanban + Consentimientos Tipificados NOM-004 + RBAC Híbrido + DICOM PACS', dolorBase: 'control de quirófano, defensa médico-legal y honorarios complejos' },
                { id: 'cadena_diamond', label: 'Cadena / Red Multi-Sucursal (OSpulso Diamond)', moduloEstrella: 'Topología Multi-Sucursal 3NF + Resumen Ejecutivo 2 Págs + Comunicación Jerárquica', dolorBase: 'operación inconsistente entre sedes y falta de consolidado directivo auditable' },
                { id: 'institucion_clues', label: 'Institución Pública o Mixta con CLUES / Convenios', moduloEstrella: 'Régimen Mixto (Efectivo Real vs. CXC Estado) + Catálogos 3NF por CLUES + Zero-Trust', dolorBase: 'doble contabilidad entre caja privada y convenios gubernamentales/municipales' }
            ],
            conversaciones: [
                { id: 'acercamiento_clevel', label: 'Acercamiento Ejecutivo C-Level / ABM' },
                { id: 'discovery_comite', label: 'Descubrimiento Multi-Stakeholder (Dirección, TI, Finanzas, Médica)' },
                { id: 'demo_arquitectura', label: 'Demo Ejecutiva de Arquitectura ante Comité (45 min)' },
                { id: 'propuesta_rfp', label: 'Propuesta Formal / Respuesta a RFP / Piloto' }
            ],
            objetivos: [
                { id: 'sesion_arquitectura', label: 'Agendar Sesión de Arquitectura con Comité Directivo' },
                { id: 'alinear_comite', label: 'Alinear a Dirección, Finanzas, TI y Dirección Médica' },
                { id: 'estructurar_piloto', label: 'Estructurar Piloto acotado o Propuesta Diamond' },
                { id: 'expansion_red', label: 'Expansión corporativa multi-CLUES / nuevas sedes' }
            ],
            dolores: [
                { id: 'doble_contabilidad_mixta', label: 'Riesgo de doble contabilidad entre Efectivo Real y Convenios (CXC Estado)', detalle: 'Falta de segregación auditable entre ventanilla privada y órdenes institucionales/municipales.' },
                { id: 'riesgo_legal_quirofano', label: 'Exposición médico-legal en quirófano, consentimientos y auditorías NOM-004', detalle: 'Consentimientos desconectados y trazabilidad clínica fragmentada ante verificaciones.' },
                { id: 'silos_ti_zerotrust', label: 'Silos de sistemas, estudios expuestos sin proxy y permisos débiles', detalle: 'Riesgo PHI en archivos clínicos y altos costos de mantener múltiples plataformas desconectadas.' },
                { id: 'migracion_sin_downtime', label: 'Temor a migrar sedes en operación sin paralizar el hospital', detalle: 'Necesidad de despliegue controlado por fases sin pérdida de históricos ni downtime.' }
            ],
            enfoquesSpin: [
                { id: 'spin_completo', label: 'SPIN Multi-Stakeholder Completo (Dirección / Finanzas / TI / Médica)' },
                { id: 'situacion', label: 'Situación (S) — Sedes, CLUES, régimen mixto y sistemas actuales' },
                { id: 'problema', label: 'Problema (P) — Brechas de gobierno, auditoría y fragmentación' },
                { id: 'implicacion', label: 'Implicación (I) — Riesgo jurídico, financiero y reputacional' },
                { id: 'necesidad', label: 'Necesidad-Beneficio (N) — Arquitectura Diamond Zero-Trust' }
            ],
            objeciones: [
                {
                    id: 'seguridad_zerotrust',
                    label: '¿Cómo garantizan seguridad de datos clínicos y cumplimiento legal en México?',
                    respuesta: 'Arquitectura Zero-Trust con doble guardia API-RBAC + UI-RBAC (5 parámetros), aislamiento perimetral .htaccess (ningún .dat ni estudio accesible directo), proxy autenticado NOM-004, cumplimiento NOM-004/024/151 y obra registrada ante INDAUTOR (LFDA).'
                },
                {
                    id: 'hl7_fhir_oms',
                    label: 'Necesitamos interoperabilidad HL7/FHIR/SIS y trazabilidad OMS/Aldrete completa',
                    respuesta: 'Transparencia técnica total: hoy en producción operan Quirófano Kanban centralizado, Consentimientos Tipificados NOM-004, DICOM PACS y segregación 3NF por CLUES. Conectores profundos HL7/FHIR/SIS y Checklist OMS/Aldrete extendido se entregan como proyecto Enterprise a la medida con hitos verificables.'
                },
                {
                    id: 'riesgo_migracion_hospital',
                    label: 'Migrar un hospital o varias sedes en operación es demasiado riesgoso',
                    respuesta: 'OSpulso Diamond nunca hace apagones bruscos: ejecutamos Migración Blindada Fricción Cero en 3 fases (Auditoría Estructural CLUES → Migración Encriptada + validación paralela RBAC → Arranque Guiado por sede/área) o piloto acotado en 1 unidad.'
                },
                {
                    id: 'sunk_cost_his',
                    label: 'Ya invertimos en un HIS tradicional; cambiar cuesta demasiado',
                    respuesta: 'El costo oculto real es pagar visores externos, cuadrar convenios/honorarios en Excel y perder productividad médica. Un piloto en 1 sede/unidad ambulatoria ([PRECIO_PLAN_DIAMOND]) permite validar adopción e integridad forense antes de escalar a toda la red.'
                }
            ],
            spinBank: {
                S: [
                    '¿Cuántas sedes, quirófanos y perfiles operan hoy, y cuántos sistemas distintos mantienen entre expediente, imagenología, caja y reportes?',
                    '¿Operan bajo régimen privado o mixto con convenios (CLUES/municipio/aseguradoras) y cómo concilian efectivo real frente a CXC?'
                ],
                P: [
                    '¿Dónde enfrentan mayor riesgo de doble conteo financiero o retrasos al consolidar indicadores auditables por sucursal?',
                    '¿Qué brechas existen hoy en control de permisos por usuario, consentimientos tipificados (CIRUGIA_MAYOR/ANESTESIA) y resguardo de estudios?'
                ],
                I: [
                    'Ante una controversia médico-legal o auditoría NOM-004/024, carecer de trazabilidad sellada y proxy autenticado eleva el riesgo institucional.',
                    'Mezclar caja real con cuentas por cobrar de convenios distorsiona la liquidez real ante el Consejo y Contraloría.'
                ],
                N: [
                    'Arquitectura 3NF aislada por CLUES/sucursal, segregación inviolable Efectivo Real vs. CXC Estado y Resumen Ejecutivo en 2 Págs Carta con 3 firmas + Prompt IA.',
                    'Quirófano Kanban centralizado, Repositorio Atómico de Consentimientos NOM-004, RBAC Híbrido Zero-Trust y Comunicación Masiva Jerárquica auditable.'
                ]
            },
            pilaresVerde: [
                'Arquitectura Multi-Tenant 3NF por CLUES y Multi-Sucursal (OSpulso Diamond) con catálogos Server-Side y contadores atómicos.',
                'Seguridad Zero-Trust (API-RBAC + UI-RBAC 5 parámetros, .htaccess, proxy autenticado NOM-004) y Registro Formal INDAUTOR.',
                'Integridad Forense Régimen Mixto: segregación inviolable Efectivo Real vs. CXC Estado (PACIENTES_ESTADO) + Multi-Tarifa + Honorarios.',
                'Quirófano Kanban centralizado con Agenda + Repositorio Atómico de Consentimientos Tipificados (CIRUGIA_MAYOR, ANESTESIA, HEMODERIVADOS).',
                'Resumen Ejecutivo Multi-Temporal (CLUES oficial, 2 Páginas Carta, 3 bloques de firma) + Prompt de Auditoría Hospitalaria IA.',
                'Core Clínico Polimórfico (SOAP + Voz + DICOM PACS + Odontograma 3D), Entrega WYSIWYG (Correo/WhatsApp QR) y Comunicación Jerárquica Anti-SPAM.'
            ],
            pilaresAmarillo: [
                'Capa extendida de Trazabilidad Quirúrgica OMS / Time-Out / UCPA Aldrete (en Blueprint arquitectónico).',
                'Conectores de interoperabilidad profunda HL7 v2 / FHIR / SIS / API REST a medida con LIS/RIS o plataformas públicas.',
                'Censo hospitalario de camas completo, CFDI 4.0 masivo, Telemedicina nativa y bots WhatsApp Business API.'
            ],
            flujoPasos: [
                { num: '01', titulo: 'Topología CLUES', desc: 'Aislamiento 3NF multi-sucursal y matriz RBAC Zero-Trust.' },
                { num: '02', titulo: 'Quirófano & Agenda', desc: 'Programación centralizada, Kanban en piso y consentimientos NOM-004.' },
                { num: '03', titulo: 'Core Clínico Único', desc: 'SOAP polimórfico + Voz + DICOM PACS sin sistemas separados.' },
                { num: '04', titulo: 'Régimen Mixto', desc: 'Efectivo Real separado por diseño de CXC Estado y Honorarios.' },
                { num: '05', titulo: 'Gobierno Directivo', desc: 'Resumen 2 págs con clave CLUES, 3 firmas, Prompt IA y auditoría.' }
            ]
        }
    };

    function escapeHtml(str) {
        return String(str || '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    function slugify(str) {
        return String(str || '')
            .normalize('NFD').replace(/[\u0300-\u036f]/g, '')
            .replace(/[^A-Za-z0-9]+/g, '_')
            .replace(/^_+|_+$/g, '')
            .replace(/_+/g, '_')
            .slice(0, 50);
    }

    function findById(arr, id) {
        if (!Array.isArray(arr)) return null;
        for (var i = 0; i < arr.length; i++) {
            if (arr[i].id === id) return arr[i];
        }
        return arr[0] || null;
    }

    function copyTextToClipboard(text, btnEl) {
        var val = String(text || '');
        if (!val) return;
        function feedback() {
            if (!btnEl) return;
            var prev = btnEl.innerHTML;
            btnEl.innerHTML = '<i class="bi bi-clipboard-check-fill me-1"></i><span>Copiado</span>';
            btnEl.classList.add('btn-success', 'text-white');
            setTimeout(function() {
                btnEl.innerHTML = prev;
                btnEl.classList.remove('btn-success', 'text-white');
            }, 1600);
        }
        if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(val).then(feedback).catch(function() {
                fallbackCopy(val);
                feedback();
            });
        } else {
            fallbackCopy(val);
            feedback();
        }
    }

    function fallbackCopy(val) {
        var ta = document.createElement('textarea');
        ta.value = val;
        ta.style.position = 'fixed';
        ta.style.left = '-9999px';
        document.body.appendChild(ta);
        ta.select();
        try { document.execCommand('copy'); } catch (e) {}
        document.body.removeChild(ta);
    }

    function buildWhatsAppUrl(phoneRaw, message) {
        var digits = String(phoneRaw || '').replace(/\D+/g, '');
        if (digits.length === 10) digits = '52' + digits;
        var encoded = encodeURIComponent(String(message || ''));
        return digits
            ? ('https://wa.me/' + digits + '?text=' + encoded)
            : ('https://wa.me/?text=' + encoded);
    }

    /**
     * Genera los guiones comerciales (Correo Anti-SPAM, WhatsApp y Notas SPIN)
     */
    function buildCommercialScripts(cfg) {
        var skill = SKILL_CATALOG[cfg.skillId] || SKILL_CATALOG.basico;
        var subv = findById(skill.subverticales, cfg.subverticalId);
        var conv = findById(skill.conversaciones, cfg.conversacionId);
        var obj = findById(skill.objetivos, cfg.objetivoId);
        var dolor = findById(skill.dolores, cfg.dolorId);
        var spin = findById(skill.enfoquesSpin, cfg.spinId);
        var objecion = findById(skill.objeciones, cfg.objecionId);

        var prospecto = (cfg.prospecto || '').trim() || '{{nombre}}';
        var clinica = (cfg.clinica || '').trim() || '{{clinica}}';
        var ejecutivo = (cfg.ejecutivo || '').trim() || '[NOMBRE_EJECUTIVO]';
        var telWa = (cfg.telefonoWa || '').trim() || '[TELEFONO_WHATSAPP]';
        var linkDemo = (cfg.linkDemo || '').trim() || '[LINK_DEMO]';

        var asunto = '';
        if (skill.id === 'basico') {
            asunto = 'OSpulso para ' + (cfg.clinica ? cfg.clinica.slice(0, 26) : 'tu consultorio') + ' · menos notas y NOM-004';
        } else if (skill.id === 'intermedio') {
            asunto = 'Control RBAC y caja al centavo en ' + (cfg.clinica ? cfg.clinica.slice(0, 20) : 'su clínica');
        } else {
            asunto = 'Arquitectura OSpulso Diamond · ' + (cfg.clinica ? cfg.clinica.slice(0, 22) : 'Gobierno Clínico');
        }
        if (asunto.length > 54) asunto = asunto.slice(0, 51) + '...';

        var saludoCorreo = (skill.id === 'basico')
            ? ('Hola ' + prospecto + ',')
            : ('Estimado(a) ' + prospecto + ',');

        var correoCuerpo = [
            saludoCorreo,
            '',
            'Te comparto la presentación ejecutiva de OSpulso preparada para ' + clinica + ' (' + subv.label + '), enfocada en resolver: ' + dolor.label.toLowerCase() + '.',
            '',
            'En este documento podrás ver en minutos:',
            '• Qué es OSpulso y cómo opera paso a paso en ' + subv.label + '.',
            '• Capacidades productivas hoy: ' + subv.moduloEstrella + ', cumplimiento NOM-004/024/151 (INDAUTOR), entrega WYSIWYG por Correo/WhatsApp con QR y Portal del Paciente.',
            '• Plan de Migración Blindada "Fricción Cero" sin detener tus consultas y esquema consultivo ' + skill.precioPlaceholder + '.',
            '',
            '¿Te parece si agendamos una sesión práctica de ' + skill.demoMinutos + ' el {{fecha}} para mostrarte el flujo en vivo sobre tu operación real?',
            '',
            'Enlace de agenda: ' + linkDemo,
            'WhatsApp directo: ' + telWa,
            '',
            'Quedo atento(a),',
            ejecutivo,
            'Fuerza Comercial · OSpulso México (ospulso.com)'
        ].join('\n');

        var waInicial = '';
        if (skill.id === 'basico') {
            waInicial =
                'Hola ' + prospecto + ' 👋 Soy ' + ejecutivo + ' de OSpulso.\n\n' +
                'Te comparto el Deck comercial pensado para ' + subv.label + ' (' + clinica + '). ' +
                'Ahí ves cómo resolver ' + dolor.label.toLowerCase() + ' con ' + subv.moduloEstrella + ', envío en tiempo real por Correo/WhatsApp con QR y Portal del Paciente.\n\n' +
                '¿Te gustaría que lo revisemos en una Demo Guiada de ' + skill.demoMinutos + ' esta semana? 👉 ' + linkDemo;
        } else if (skill.id === 'intermedio') {
            waInicial =
                'Hola ' + prospecto + ', te saluda ' + ejecutivo + ' de OSpulso.\n\n' +
                'Te comparto la presentación ejecutiva para ' + clinica + ' (' + subv.label + '). ' +
                'Incluye cómo blindar permisos con RBAC Híbrido, evitar fugas en Caja Multi-Tarifa/Honorarios y recibir cada semana el Resumen Ejecutivo en 2 hojas Carta + Prompt IA.\n\n' +
                '¿Qué horario te funciona mejor para una Demo Multi-Rol de ' + skill.demoMinutos + '? 👉 ' + linkDemo;
        } else {
            waInicial =
                'Buen día ' + prospecto + ', le saluda ' + ejecutivo + ', Dirección Comercial Enterprise de OSpulso.\n\n' +
                'Comparto el dossier ejecutivo de OSpulso Diamond para ' + clinica + ' (' + subv.label + '), detallando arquitectura Zero-Trust (API+UI RBAC), segregación 3NF por CLUES, Efectivo Real vs. CXC Estado, Quirófano Kanban y Migración Blindada sin downtime.\n\n' +
                'Quedo a sus órdenes para coordinar una Sesión de Arquitectura de ' + skill.demoMinutos + ': ' + linkDemo;
        }

        var waSeguimiento =
            'Hola ' + prospecto + ', retomo brevemente el Deck de OSpulso que te compartí para ' + clinica + '.\n' +
            'Una pregunta rápida para no quitarte tiempo: ' + skill.spinBank.P[0] + '\n' +
            'Si gustas lo revisamos en vivo (' + skill.demoMinutos + '): ' + linkDemo;

        var spinResumen = [
            'Enfoque seleccionado: ' + spin.label,
            'Conversación: ' + conv.label + ' | Objetivo: ' + obj.label,
            '',
            '[S - Situación] ' + skill.spinBank.S[0],
            '[P - Problema] ' + skill.spinBank.P[0],
            '[I - Implicación] ' + skill.spinBank.I[0],
            '[N - Necesidad] ' + skill.spinBank.N[0]
        ].join('\n');

        return {
            skill: skill.skillName,
            nivel: skill.nivelLabel,
            subvertical: subv.label,
            correo_asunto: asunto,
            correo_cuerpo: correoCuerpo,
            whatsapp_inicial: waInicial,
            whatsapp_seguimiento: waSeguimiento,
            telefono_whatsapp: (cfg.telefonoWa || '').trim(),
            spin_resumen: spinResumen,
            objecion_titulo: objecion.label,
            objecion_respuesta: objecion.respuesta,
            generated_at: new Date().toISOString()
        };
    }

    /**
     * Genera guiones contextuales por defecto para documentos heredados sin .guiones.json
     */
    function buildDefaultScriptsForDoc(doc) {
        var lvl = String((doc && doc.nivel) || 'Básico').toLowerCase();
        var skillId = 'basico';
        if (lvl.indexOf('intermedio') !== -1) skillId = 'intermedio';
        else if (lvl.indexOf('avanzado') !== -1) skillId = 'avanzado';

        var skill = SKILL_CATALOG[skillId];
        var subId = skill.subverticales[0].id;
        var titleLow = String((doc && doc.titulo) || '').toLowerCase();
        if (skillId === 'basico' && titleLow.indexOf('que es') !== -1) subId = 'mixto_individual';

        return buildCommercialScripts({
            skillId: skillId,
            subverticalId: subId,
            conversacionId: skill.conversaciones[0].id,
            objetivoId: skill.objetivos[0].id,
            dolorId: skill.dolores[0].id,
            spinId: 'spin_completo',
            objecionId: skill.objeciones[0].id,
            prospecto: '{{nombre}}',
            clinica: '{{clinica}}',
            ejecutivo: document.getElementById('deckComercialApp')?.dataset.usuario || '[NOMBRE_EJECUTIVO]',
            telefonoWa: '',
            linkDemo: '[LINK_DEMO]'
        });
    }

    /**
     * Ensambla el Deck Comercial completo en HTML portable (11 x 8.5 in Carta Horizontal, ../img/..., cero <script>)
     */
    function buildDeckHtmlDocument(cfg) {
        var skill = SKILL_CATALOG[cfg.skillId] || SKILL_CATALOG.basico;
        var subv = findById(skill.subverticales, cfg.subverticalId);
        var conv = findById(skill.conversaciones, cfg.conversacionId);
        var obj = findById(skill.objetivos, cfg.objetivoId);
        var dolor = findById(skill.dolores, cfg.dolorId);
        var spin = findById(skill.enfoquesSpin, cfg.spinId);
        var objecion = findById(skill.objeciones, cfg.objecionId);
        var totalSlides = parseInt(cfg.numSlides, 10) || 8;
        if (totalSlides !== 6 && totalSlides !== 8 && totalSlides !== 10) totalSlides = 8;

        var prospectoTxt = (cfg.prospecto || '').trim();
        var clinicaTxt = (cfg.clinica || '').trim();
        var ejecutivoTxt = (cfg.ejecutivo || '').trim() || '[NOMBRE_EJECUTIVO]';
        var telWaTxt = (cfg.telefonoWa || '').trim() || '[TELEFONO_WHATSAPP]';
        var linkDemoTxt = (cfg.linkDemo || '').trim() || '[LINK_DEMO]';
        var hoyStr = new Date().toISOString().slice(0, 10);

        var targetBanner = clinicaTxt
            ? ('Preparado para: ' + clinicaTxt + (prospectoTxt ? ' · ' + prospectoTxt : ''))
            : ('Edición Comercial México · ' + subv.label);

        var slides = [];

        function footerBar(idx) {
            return '<div class="slide-foot"><span>OSpulso México · ' + escapeHtml(skill.tituloCorto) + ' · NOM-004 / NOM-024 / NOM-151 · INDAUTOR</span><span>' + idx + ' / ' + totalSlides + '</span></div>';
        }

        // SLIDE 1: PORTADA
        slides.push(
            '<section class="deck-slide slide-cover">' +
                '<div class="cover-top">' +
                    '<div class="logo-pill"><img src="../img/logo_ospulso.png" alt="OSpulso"></div>' +
                    '<span class="cover-tag">' + escapeHtml(skill.nivelLabel.toUpperCase()) + ' · ' + escapeHtml(hoyStr) + '</span>' +
                '</div>' +
                '<div class="cover-grid">' +
                    '<div>' +
                        '<div class="eyebrow">' + escapeHtml(targetBanner) + '</div>' +
                        '<h1>OSpulso para ' + escapeHtml(subv.label) + '</h1>' +
                        '<p class="lead">' + escapeHtml(skill.propuestaValor) + '</p>' +
                        '<div class="cover-pills">' +
                            '<span>NOM-004 / NOM-024 / NOM-151</span>' +
                            '<span>Zero-Trust · INDAUTOR</span>' +
                            '<span>100% Web · México</span>' +
                        '</div>' +
                    '</div>' +
                    '<div class="cover-visual"><img src="../img/platform-showcase.png" alt="Plataforma OSpulso"></div>' +
                '</div>' +
                '<div class="cover-foot"><span>' + escapeHtml(conv.label) + '</span><span>ospulso.com</span></div>' +
            '</section>'
        );

        // SLIDE 2: ¿QUÉ ES OSPULSO Y CÓMO FUNCIONA?
        var pasosHtml = skill.flujoPasos.map(function(p) {
            return '<div class="step-box"><div class="step-num">' + escapeHtml(p.num) + '</div><h4>' + escapeHtml(p.titulo) + '</h4><p>' + escapeHtml(p.desc) + '</p></div>';
        }).join('');
        slides.push(
            '<section class="deck-slide slide-light">' +
                '<div class="slide-head"><span class="kicker">¿QUÉ ES OSPULSO Y CÓMO FUNCIONA?</span><h2>Plataforma clínica y operativa 100% web adaptada a tu nivel</h2></div>' +
                '<div class="two-col-asymm">' +
                    '<div class="info-card accent-teal">' +
                        '<h3>Sistema Operativo Clínico Integral</h3>' +
                        '<p>' + escapeHtml(skill.segmento) + '. Centraliza agenda, expediente clínico polimórfico SOAP, imagenología DICOM, cobranza auditable y experiencia del paciente en un solo flujo sin fricción.</p>' +
                        '<div class="mini-highlight"><strong>Módulo Estrella:</strong> ' + escapeHtml(subv.moduloEstrella) + '</div>' +
                    '</div>' +
                    '<div class="visual-box"><img src="../img/orden_clinico_hero.png" alt="Orden Clínico OSpulso"></div>' +
                '</div>' +
                '<div class="steps-row">' + pasosHtml + '</div>' +
                footerBar(slides.length + 1) +
            '</section>'
        );

        // SLIDE 3: DIAGNÓSTICO SPIN
        slides.push(
            '<section class="deck-slide slide-light">' +
                '<div class="slide-head"><span class="kicker">DIAGNÓSTICO CONSULTIVO · ' + escapeHtml(spin.label.toUpperCase()) + '</span><h2>El costo oculto de operar sin control unificado</h2></div>' +
                '<div class="two-col">' +
                    '<div class="spin-stack">' +
                        '<div class="spin-card"><strong>Dolor Detonante:</strong> ' + escapeHtml(dolor.label) + '<p>' + escapeHtml(dolor.detalle) + '</p></div>' +
                        '<div class="spin-card"><strong>Situación &amp; Problema (S/P):</strong><p>' + escapeHtml(skill.spinBank.S[0]) + '</p><p>' + escapeHtml(skill.spinBank.P[0]) + '</p></div>' +
                        '<div class="spin-card warn"><strong>Implicación (I):</strong><p>' + escapeHtml(skill.spinBank.I[0]) + '</p></div>' +
                        '<div class="spin-card good"><strong>Necesidad-Beneficio (N):</strong><p>' + escapeHtml(skill.spinBank.N[0]) + '</p></div>' +
                    '</div>' +
                    '<div class="visual-box tall"><img src="../img/caos_administrativo_hero.png" alt="Caos vs Orden"></div>' +
                '</div>' +
                footerBar(slides.length + 1) +
            '</section>'
        );

        // SLIDE 4: PILARES PRODUCTIVOS HOY
        var verdeHtml = skill.pilaresVerde.slice(0, 6).map(function(txt, i) {
            return '<div class="pillar-item"><span class="dot-green">🟢</span><div><strong>Pilar 0' + (i + 1) + '</strong><p>' + escapeHtml(txt) + '</p></div></div>';
        }).join('');
        slides.push(
            '<section class="deck-slide slide-light">' +
                '<div class="slide-head"><span class="kicker">CAPACIDADES 🟢 EN PRODUCCIÓN HOY</span><h2>Arquitectura probada para ' + escapeHtml(subv.label) + '</h2></div>' +
                '<div class="pillars-grid">' + verdeHtml + '</div>' +
                footerBar(slides.length + 1) +
            '</section>'
        );

        // SLIDES 5 y 6 (en decks de 8 y 10 láminas)
        if (totalSlides >= 8) {
            slides.push(
                '<section class="deck-slide slide-light">' +
                    '<div class="slide-head"><span class="kicker">NÚCLEO CLÍNICO E IMAGENOLOGÍA NATIVA</span><h2>Visor DICOM PACS + Odontograma Digital Plus 3D</h2></div>' +
                    '<div class="two-col">' +
                        '<div class="shot-card"><div class="shot-head"><span>Visor DICOM PACS Nativo</span><span class="pill-tag">WW/WL · Medición mm</span></div><img src="../img/showcase-visor-dicom.png" alt="Visor DICOM PACS"><p>Inspección de estudios .dcm, RX y ultrasonidos en entorno oscuro tras proxy autenticado NOM-004, sin pagar visores externos.</p></div>' +
                        '<div class="shot-card"><div class="shot-head"><span>Odontograma Digital Plus 3D</span><span class="pill-tag">FDI / ISO 3950</span></div><img src="../img/showcase-odontograma.png" alt="Odontograma 3D"><p>32 piezas anatómicas 3D, evolución clínica Antes/Después y presupuesto conectado directo a caja sin doble captura.</p></div>' +
                    '</div>' +
                    footerBar(slides.length + 1) +
                '</section>'
            );

            slides.push(
                '<section class="deck-slide slide-light">' +
                    '<div class="slide-head"><span class="kicker">OPERACIÓN, AGENDA Y CONTROL FINANCIERO</span><h2>Agenda inteligente anti-colisión y finanzas auditables al centavo</h2></div>' +
                    '<div class="two-col">' +
                        '<div class="shot-card"><div class="shot-head"><span>Agenda Viva 7 Estados</span><span class="pill-tag">Regla 3 Clics</span></div><img src="../img/showcase-agenda-semanal.png" alt="Agenda Semanal"><p>Gestión visual anti-colisión por médico y espacio físico desde computadora, tablet o móvil (botones táctiles 48px).</p></div>' +
                        '<div class="shot-card"><div class="shot-head"><span>Tablero y Control Financiero</span><span class="pill-tag">Cero Doble Contabilidad</span></div><img src="../img/showcase-tablero-financiero.png" alt="Tablero Financiero"><p>Cortes limpios, recibos Carta 1:1 WYSIWYG, control de egresos/honorarios y segregación inviolable Efectivo Real vs. CXC.</p></div>' +
                    '</div>' +
                    footerBar(slides.length + 1) +
                '</section>'
            );
        }

        // SLIDES 7 y 8 adicionales (solo en decks de 10 láminas)
        if (totalSlides >= 10) {
            slides.push(
                '<section class="deck-slide slide-light">' +
                    '<div class="slide-head"><span class="kicker">EXPERIENCIA PREMIUM Y RETENCIÓN</span><h2>Entrega WYSIWYG (Correo + WhatsApp QR), Portal y Comunicación Masiva</h2></div>' +
                    '<div class="three-col">' +
                        '<div class="info-card"><h4>Envío Real Correo + WhatsApp</h4><p>Recetas, consentimientos y recibos emitidos con coincidencia exacta 1:1 (pantalla = mensaje = PDF Carta sin páginas huérfanas) y validador público QR ospulso.com.</p></div>' +
                        '<div class="info-card accent-teal"><h4>Portal del Paciente</h4><p>Bóveda personal Zero-Trust donde el paciente consulta sus citas, recetas, archivos complementarios, imagenología, odontogramas y consentimientos.</p></div>' +
                        '<div class="info-card"><h4>Comunicación Masiva Anti-SPAM</h4><p>Campañas 1-a-1 con variables {{nombre}}, {{clinica}}, {{medico}}, {{fecha}}, Termómetro Anti-SPAM, frontera RBAC/NOM-024 y auditoría de entrega.</p></div>' +
                    '</div>' +
                    '<div class="banner-strip"><strong>Cumplimiento Mexicano Nativo:</strong> NOM-004-SSA3-2012 · NOM-024-SSA3-2012 · NOM-151-SCFI-2016 · Obra Registrada ante INDAUTOR (LFDA).</div>' +
                    footerBar(slides.length + 1) +
                '</section>'
            );

            slides.push(
                '<section class="deck-slide slide-light">' +
                    '<div class="slide-head"><span class="kicker">IMPLEMENTACIÓN SIN DETENER TU OPERACIÓN</span><h2>Migración Blindada "Fricción Cero" en 3 Fases</h2></div>' +
                    '<div class="three-col">' +
                        '<div class="info-card"><div class="step-num">FASE 1</div><h4>Auditoría Estructural</h4><p>Revisamos tu padrón de pacientes, catálogos de servicios, roles RBAC y archivos en Excel o sistema previo para asegurar compatibilidad total.</p></div>' +
                        '<div class="info-card accent-teal"><div class="step-num">FASE 2</div><h4>Migración Encriptada</h4><p>Importamos históricos, servicios y perfiles con aislamiento multi-tenant estricto y verificación de integridad sin riesgo de fuga.</p></div>' +
                        '<div class="info-card"><div class="step-num">FASE 3</div><h4>Arranque Guiado</h4><p>Inicias operación con agendas precargadas, membretes configurados y acompañamiento práctico por perfil sin paralizar consultas.</p></div>' +
                    '</div>' +
                    '<div class="banner-strip"><strong>Objetivo de esta conversación:</strong> ' + escapeHtml(obj.label) + ' · Transición ordenada y medible.</div>' +
                    footerBar(slides.length + 1) +
                '</section>'
            );
        }

        // PENÚLTIMA SLIDE: OBJECIÓN CLAVE + SEMÁFORO 🟢 / 🟡
        var amarHtml = skill.pilaresAmarillo.map(function(txt) {
            return '<li>' + escapeHtml(txt) + '</li>';
        }).join('');
        slides.push(
            '<section class="deck-slide slide-light">' +
                '<div class="slide-head"><span class="kicker">TRANSPARENCIA COMERCIAL Y DESACTIVACIÓN DE RIESGOS</span><h2>Respuesta directa y Semáforo de Alcance (🟢 Hoy vs. 🟡 A Medida)</h2></div>' +
                '<div class="two-col">' +
                    '<div class="info-card accent-navy">' +
                        '<span class="pill-tag dark">Pregunta Frecuente</span>' +
                        '<h3>“' + escapeHtml(objecion.label) + '”</h3>' +
                        '<p>' + escapeHtml(objecion.respuesta) + '</p>' +
                    '</div>' +
                    '<div class="semaforo-stack">' +
                        '<div class="info-card good-box"><h4>🟢 Disponible Hoy en Producción</h4><p>Expediente SOAP 6 pasos, Dictado Voz, DICOM PACS, Odontograma 3D, Agenda 7 estados, RBAC Híbrido, Caja/Recibos WYSIWYG (Correo + WhatsApp QR), Portal del Paciente, Comunicación Masiva Anti-SPAM y Migración Blindada.</p></div>' +
                        '<div class="info-card warn-box"><h4>🟡 Configurable / Proyecto a Medida</h4><ul>' + amarHtml + '</ul></div>' +
                    '</div>' +
                '</div>' +
                footerBar(slides.length + 1) +
            '</section>'
        );

        // ÚLTIMA SLIDE: CIERRE CTA
        slides.push(
            '<section class="deck-slide slide-cover slide-close">' +
                '<div class="cover-top">' +
                    '<div class="logo-pill"><img src="../img/logo_ospulso.png" alt="OSpulso"></div>' +
                    '<span class="cover-tag">SIGUIENTE PASO · ' + escapeHtml(skill.demoMinutos.toUpperCase()) + '</span>' +
                '</div>' +
                '<div class="close-center">' +
                    '<div class="eyebrow">' + escapeHtml(obj.label) + '</div>' +
                    '<h1>' + escapeHtml(skill.ctaLabel) + '</h1>' +
                    '<p class="lead">Descubre en vivo sobre pantallas reales cómo OSpulso ordena ' + escapeHtml(clinicaTxt || subv.label) + ' con cumplimiento NOM-004, entrega instantánea por WhatsApp/Correo y esquema consultivo a tu medida.</p>' +
                    '<div class="cta-grid">' +
                        '<div class="cta-box"><span>Esquema / Cotización</span><strong>' + escapeHtml(skill.precioPlaceholder) + '</strong></div>' +
                        '<div class="cta-box"><span>Agenda tu Demo</span><strong>' + escapeHtml(linkDemoTxt) + '</strong></div>' +
                        '<div class="cta-box"><span>WhatsApp Directo</span><strong>' + escapeHtml(telWaTxt) + '</strong></div>' +
                        '<div class="cta-box"><span>Ejecutivo Asignado</span><strong>' + escapeHtml(ejecutivoTxt) + '</strong></div>' +
                    '</div>' +
                '</div>' +
                '<div class="cover-foot"><span>OSpulso México · Tecnología Médica Registrada ante INDAUTOR</span><span>' + totalSlides + ' / ' + totalSlides + ' · ospulso.com</span></div>' +
            '</section>'
        );

        var deckCss = [
            '@page { size: 11in 8.5in; margin: 0; }',
            '* { box-sizing: border-box; }',
            'body { margin: 0; padding: 24px 0; background: #e2e8f0; font-family: "Segoe UI", system-ui, -apple-system, sans-serif; color: #0f172a; }',
            '.deck-wrapper { display: flex; flex-direction: column; align-items: center; gap: 24px; }',
            '.deck-slide { width: 1056px; height: 816px; position: relative; overflow: hidden; display: flex; flex-direction: column; justify-content: space-between; padding: 38px 46px 32px; background: #f6f9fe; box-shadow: 0 18px 42px rgba(10, 42, 102, 0.16); page-break-after: always; }',
            '.slide-cover { background: linear-gradient(135deg, #071d49 0%, #0A2A66 58%, #0f4c6b 100%); color: #ffffff; }',
            '.cover-top, .cover-foot, .slide-foot { display: flex; justify-content: space-between; align-items: center; }',
            '.logo-pill { background: #ffffff; padding: 8px 16px; border-radius: 999px; display: inline-flex; align-items: center; }',
            '.logo-pill img { height: 34px; width: auto; display: block; }',
            '.cover-tag { font-size: 12px; font-weight: 800; letter-spacing: 0.08em; padding: 7px 14px; border-radius: 999px; background: rgba(25, 183, 165, 0.22); border: 1px solid rgba(25, 183, 165, 0.55); color: #99f6e4; }',
            '.cover-grid { display: grid; grid-template-columns: 1.15fr 0.85fr; gap: 32px; align-items: center; flex: 1; margin: 18px 0; }',
            '.eyebrow { font-size: 13px; font-weight: 800; text-transform: uppercase; letter-spacing: 0.07em; color: #5eead4; margin-bottom: 12px; }',
            '.slide-cover h1 { font-size: 38px; line-height: 1.12; margin: 0 0 16px; font-weight: 900; }',
            '.slide-cover .lead { font-size: 16px; line-height: 1.5; color: #dbeafe; margin: 0 0 22px; }',
            '.cover-pills { display: flex; flex-wrap: wrap; gap: 10px; }',
            '.cover-pills span { font-size: 12px; font-weight: 700; padding: 7px 14px; border-radius: 999px; background: rgba(255,255,255,0.12); border: 1px solid rgba(255,255,255,0.22); }',
            '.cover-visual { background: #ffffff; border-radius: 18px; padding: 14px; box-shadow: 0 16px 36px rgba(0,0,0,0.28); }',
            '.cover-visual img { width: 100%; height: 340px; object-fit: contain; display: block; }',
            '.cover-foot { font-size: 12px; color: #cbd5e1; border-top: 1px solid rgba(255,255,255,0.16); padding-top: 12px; }',
            '.slide-head { margin-bottom: 16px; }',
            '.kicker { display: inline-block; font-size: 11px; font-weight: 800; letter-spacing: 0.08em; color: #0f766e; background: #ccfbf1; padding: 4px 12px; border-radius: 999px; margin-bottom: 8px; }',
            '.slide-head h2 { margin: 0; font-size: 27px; font-weight: 900; color: #0A2A66; line-height: 1.18; }',
            '.two-col { display: grid; grid-template-columns: 1fr 1fr; gap: 22px; flex: 1; align-items: stretch; }',
            '.two-col-asymm { display: grid; grid-template-columns: 1.25fr 0.75fr; gap: 22px; margin-bottom: 16px; }',
            '.three-col { display: grid; grid-template-columns: repeat(3, 1fr); gap: 18px; flex: 1; align-items: stretch; }',
            '.info-card, .shot-card, .spin-card, .pillar-item { background: #ffffff; border: 1px solid #dbe5f1; border-radius: 16px; padding: 18px 20px; box-shadow: 0 6px 18px rgba(10, 42, 102, 0.05); }',
            '.info-card h3, .info-card h4 { margin: 0 0 8px; color: #0A2A66; font-weight: 800; }',
            '.info-card p, .shot-card p { margin: 0; font-size: 13.5px; line-height: 1.48; color: #334155; }',
            '.accent-teal { border-left: 5px solid #19B7A5; }',
            '.accent-navy { border-left: 5px solid #0A2A66; display: flex; flex-direction: column; justify-content: center; gap: 10px; }',
            '.mini-highlight { margin-top: 12px; padding: 10px 14px; border-radius: 10px; background: #eff6ff; color: #0A2A66; font-size: 13px; }',
            '.visual-box { background: #ffffff; border: 1px solid #dbe5f1; border-radius: 16px; padding: 10px; display: flex; align-items: center; justify-content: center; }',
            '.visual-box img { width: 100%; max-height: 220px; object-fit: contain; display: block; }',
            '.visual-box.tall img { max-height: 460px; }',
            '.steps-row { display: grid; grid-template-columns: repeat(5, 1fr); gap: 12px; }',
            '.step-box { background: #ffffff; border: 1px solid #dbe5f1; border-top: 4px solid #19B7A5; border-radius: 14px; padding: 14px; }',
            '.step-num { display: inline-block; font-size: 11px; font-weight: 900; color: #19B7A5; background: #f0fdfa; padding: 3px 8px; border-radius: 999px; margin-bottom: 6px; }',
            '.step-box h4 { margin: 0 0 6px; font-size: 14px; color: #0A2A66; font-weight: 800; }',
            '.step-box p { margin: 0; font-size: 12px; line-height: 1.4; color: #475569; }',
            '.spin-stack, .semaforo-stack { display: flex; flex-direction: column; gap: 12px; justify-content: space-between; }',
            '.spin-card { padding: 13px 16px; border-left: 4px solid #0A2A66; }',
            '.spin-card strong { color: #0A2A66; font-size: 13px; display: block; margin-bottom: 4px; }',
            '.spin-card p { margin: 2px 0 0; font-size: 12.5px; line-height: 1.42; color: #334155; }',
            '.spin-card.warn { border-left-color: #d97706; background: #fffbeb; }',
            '.spin-card.good { border-left-color: #19B7A5; background: #f0fdfa; }',
            '.pillars-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; flex: 1; }',
            '.pillar-item { display: flex; gap: 12px; align-items: flex-start; padding: 16px; }',
            '.dot-green { font-size: 16px; line-height: 1.2; }',
            '.pillar-item strong { color: #0A2A66; font-size: 13.5px; display: block; margin-bottom: 4px; }',
            '.pillar-item p { margin: 0; font-size: 13px; line-height: 1.45; color: #334155; }',
            '.shot-card { display: flex; flex-direction: column; gap: 10px; }',
            '.shot-head { display: flex; justify-content: space-between; align-items: center; gap: 8px; font-weight: 800; color: #0A2A66; font-size: 15px; }',
            '.pill-tag { font-size: 11px; font-weight: 800; padding: 4px 10px; border-radius: 999px; background: #e0f2fe; color: #0369a1; white-space: nowrap; flex-shrink: 0; }',
            '.pill-tag.dark { background: #0A2A66; color: #ffffff; align-self: flex-start; }',
            '.shot-card img { width: 100%; height: 340px; object-fit: contain; background: #ffffff; border: 1px solid #e2e8f0; border-radius: 12px; padding: 6px; }',
            '.good-box { border-left: 5px solid #16a34a; background: #f0fdf4; }',
            '.warn-box { border-left: 5px solid #d97706; background: #fffbeb; }',
            '.warn-box ul { margin: 6px 0 0; padding-left: 18px; font-size: 13px; line-height: 1.5; color: #475569; }',
            '.banner-strip { margin-top: 16px; padding: 14px 18px; border-radius: 12px; background: #0A2A66; color: #ffffff; font-size: 13px; }',
            '.close-center { text-align: center; max-width: 840px; margin: auto; }',
            '.cta-grid { display: grid; grid-template-columns: repeat(2, 1fr); gap: 14px; margin-top: 22px; }',
            '.cta-box { background: rgba(255,255,255,0.10); border: 1px solid rgba(255,255,255,0.22); border-radius: 14px; padding: 16px; text-align: left; }',
            '.cta-box span { display: block; font-size: 11.5px; text-transform: uppercase; letter-spacing: 0.06em; color: #99f6e4; margin-bottom: 4px; }',
            '.cta-box strong { font-size: 16px; color: #ffffff; word-break: break-word; }',
            '.slide-foot { font-size: 11.5px; color: #64748b; border-top: 1px solid #cbd5e1; padding-top: 10px; margin-top: 14px; }',
            '@media print { body { background: #ffffff; padding: 0; } .deck-wrapper { gap: 0; } .deck-slide { box-shadow: none; } }'
        ].join('\n');

        var titleDoc = 'OSpulso Deck ' + skill.nivelLabel + ' - ' + subv.label;

        return '<!DOCTYPE html>\n<html lang="es">\n<head>\n' +
            '<meta charset="UTF-8">\n' +
            '<meta name="viewport" content="width=device-width, initial-scale=1.0">\n' +
            '<title>' + escapeHtml(titleDoc) + '</title>\n' +
            '<style>\n' + deckCss + '\n</style>\n' +
            '</head>\n<body>\n<div class="deck-wrapper">\n' +
            slides.join('\n') +
            '\n</div>\n</body>\n</html>\n';
    }

    /**
     * Compila el HTML de láminas a PDF Carta Horizontal en Base64 usando OSpulsoWysiwygPdf
     */
    async function compileHtmlSlidesToPdfBase64(htmlDoc, filenameBase) {
        if (!global.OSpulsoWysiwygPdf || typeof global.OSpulsoWysiwygPdf.buildMultiSheetLetterPdf !== 'function') {
            throw new Error('El motor WYSIWYG PDF (doc_wysiwyg_pdf.js) no está disponible.');
        }

        var parser = new DOMParser();
        var parsed = parser.parseFromString(htmlDoc, 'text/html');
        var styleTag = parsed.querySelector('style');
        var slideNodes = Array.from(parsed.querySelectorAll('.deck-slide'));
        if (!slideNodes.length) {
            throw new Error('No se encontraron láminas para compilar el PDF.');
        }

        var host = document.createElement('div');
        host.id = 'ospulsoWizardPdfStage';
        host.style.position = 'fixed';
        host.style.left = '-14000px';
        host.style.top = '0';
        host.style.width = '1056px';
        host.style.background = '#ffffff';
        host.style.zIndex = '-1';

        if (styleTag) {
            var scopedStyle = document.createElement('style');
            // Evitar que reglas body globales del HTML del deck afecten la página CRM activa
            scopedStyle.textContent = styleTag.textContent.replace(/\bbody\s*\{[^}]*\}/g, '');
            host.appendChild(scopedStyle);
        }

        var importedSlides = slideNodes.map(function(node) {
            var clone = document.importNode(node, true);
            host.appendChild(clone);
            return clone;
        });

        document.body.appendChild(host);
        try {
            var pdfResult = await global.OSpulsoWysiwygPdf.buildMultiSheetLetterPdf(importedSlides, {
                filename: filenameBase + '.pdf',
                orientation: 'landscape',
                marginMm: 0,
                scale: 1.5
            });
            return pdfResult.base64;
        } finally {
            if (host.parentNode) host.parentNode.removeChild(host);
        }
    }

    /**
     * Inicializador completo de la vista Deck Comercial (DataTable Diamond + Borrado + Guiones + Log + Wizard)
     */
    function initDeckComercialView() {
        var appEl = document.getElementById('deckComercialApp');
        if (!appEl) return;

        // [SDM FIX] Mover los 3 modales a document.body para aislar stacking context (igual que pacientes_spa.js)
        ['modalWizardDeck', 'modalGuionesDeck', 'modalLogDecks'].forEach(function(mid) {
            var m = document.getElementById(mid);
            if (m && m.parentNode !== document.body) {
                document.body.appendChild(m);
            }
        });

        var apiUrl = appEl.dataset.apiUrl || '../api/decks_comerciales_api.pl';
        var canCreate = appEl.dataset.canCreate === '1';
        var canDelete = appEl.dataset.canDelete === '1';
        var usuarioActivo = appEl.dataset.usuario || '';

        var tablaWrapEl = document.getElementById('deckTablaWrap');
        var tablaEl = document.getElementById('tablaDecksComerciales');
        var stateEl = document.getElementById('deckListaEstado');
        var searchEl = document.getElementById('deckSearchInput');
        var tierEl = document.getElementById('deckTierFilter');
        var btnReload = document.getElementById('btnRecargarDecks');
        var btnOpenWizard = document.getElementById('btnAbrirWizardDeck');
        var btnOpenLog = document.getElementById('btnVerLogDecks');

        var allDocs = [];
        var activeFmt = 'ALL';
        var dtDecks = null;

        global.triggerDecksExport = function(btnIndex) {
            if (dtDecks && typeof dtDecks.button === 'function') {
                dtDecks.button(btnIndex).trigger();
            }
        };

        // Delegación de clics para Guiones y Borrado (funciona en todas las páginas de DataTables)
        if (tablaEl && !tablaEl._crmDelegated) {
            tablaEl.addEventListener('click', function(ev) {
                var btnGuion = ev.target.closest('.js-btn-guiones-deck');
                if (btnGuion) {
                    var fnameG = btnGuion.dataset.file || '';
                    var docObj = allDocs.find(function(d) { return d.archivo === fnameG; }) || { archivo: fnameG, titulo: fnameG, nivel: 'Básico' };
                    openScriptsModal(docObj);
                    return;
                }
                var btnDel = ev.target.closest('.js-btn-delete-deck');
                if (btnDel) {
                    confirmAndDeleteDeck(btnDel.dataset.file, btnDel.dataset.title, btnDel.dataset.pair);
                }
            });
            tablaEl._crmDelegated = true;
        }

        function setCountText(id, val) {
            var el = document.getElementById(id);
            if (el) el.textContent = String(val || 0);
        }

        // ---- 1. LISTADO EN DATATABLE DIAMOND (HOMOLOGADO CON PACIENTES) ----
        function renderDocs() {
            var term = (searchEl ? searchEl.value : '').trim().toLowerCase();
            var tier = tierEl ? tierEl.value : 'ALL';

            var filtered = allDocs.filter(function(doc) {
                if (activeFmt !== 'ALL' && doc.extension !== activeFmt) return false;
                if (tier !== 'ALL' && doc.nivel !== tier) return false;
                if (term) {
                    var hay = (doc.titulo + ' ' + doc.archivo + ' ' + doc.nivel + ' ' + doc.extension).toLowerCase();
                    if (hay.indexOf(term) === -1) return false;
                }
                return true;
            });

            if (dtDecks) {
                dtDecks.destroy();
                dtDecks = null;
            }

            if (!filtered.length) {
                if (tablaWrapEl) tablaWrapEl.classList.add('d-none');
                if (tablaEl) {
                    var tbEmpty = tablaEl.querySelector('tbody');
                    if (tbEmpty) tbEmpty.innerHTML = '';
                }
                stateEl.classList.remove('d-none');
                stateEl.innerHTML =
                    '<div class="py-4">' +
                        '<i class="bi bi-folder2-open display-5 text-muted opacity-50 d-block mb-2"></i>' +
                        '<h6 class="fw-bold text-dark mb-1">Sin documentos coincidentes</h6>' +
                        '<p class="text-muted small mb-0">No se encontraron archivos PDF o HTML con los filtros activos.</p>' +
                    '</div>';
                return;
            }

            var rowsHtml = filtered.map(function(doc) {
                var isPdf = (doc.extension === 'PDF');
                var iconWrapCls = isPdf ? 'crm-row-icon-pdf' : 'crm-row-icon-html';
                var iconCls = isPdf ? 'bi-file-earmark-pdf-fill' : 'bi-filetype-html';
                var badgeFmtCls = isPdf ? 'deck-badge-pdf' : 'deck-badge-html';
                var openTitle = isPdf ? 'Abrir PDF en nueva pestaña' : 'Abrir presentación HTML';

                var btnDeleteHtml = canDelete
                    ? '<button type="button" class="crm-act-btn crm-act-del js-btn-delete-deck" data-file="' + escapeHtml(doc.archivo) + '" data-title="' + escapeHtml(doc.titulo) + '" data-pair="' + escapeHtml((doc.archivos_par || []).join(', ')) + '" title="Eliminar paquete (PDF + HTML + guiones)">' +
                          '<i class="bi bi-trash3-fill"></i>' +
                      '</button>'
                    : '';

                return (
                    '<tr>' +
                        '<td data-label="DOCUMENTO">' +
                            '<div class="crm-identity-cell">' +
                                '<span class="crm-row-icon ' + iconWrapCls + '"><i class="bi ' + iconCls + '"></i></span>' +
                                '<div class="crm-row-stack">' +
                                    '<span class="crm-row-title">' + escapeHtml(doc.titulo) + '</span>' +
                                    '<span class="crm-row-sub">' + escapeHtml(doc.archivo) + (doc.tiene_par ? ' &bull; Par PDF+HTML' : '') + '</span>' +
                                '</div>' +
                            '</div>' +
                        '</td>' +
                        '<td data-label="FORMATO / NIVEL">' +
                            '<div class="d-flex flex-wrap align-items-center gap-1">' +
                                '<span class="deck-badge-fmt ' + badgeFmtCls + '">' + escapeHtml(doc.extension) + '</span>' +
                                '<span class="deck-badge-tier">' + escapeHtml(doc.nivel) + '</span>' +
                            '</div>' +
                        '</td>' +
                        '<td data-label="TAMAÑO" data-order="' + Number(doc.tamano_bytes || 0) + '"><span class="crm-meta-val">' + escapeHtml(doc.tamano_legible) + '</span></td>' +
                        '<td data-label="ACTUALIZACIÓN" data-order="' + Number(doc.mtime || 0) + '"><span class="crm-meta-val">' + escapeHtml(doc.fecha_mod) + '</span></td>' +
                        '<td data-label="ACCIONES" class="text-end">' +
                            '<div class="crm-actions-wrap">' +
                                '<a href="' + escapeHtml(doc.url_abrir) + '" target="_blank" rel="noopener" class="crm-act-btn" title="' + openTitle + '">' +
                                    '<i class="bi bi-box-arrow-up-right"></i>' +
                                '</a>' +
                                '<a href="' + escapeHtml(doc.url_descargar) + '" class="crm-act-btn crm-act-edit" title="Descargar archivo">' +
                                    '<i class="bi bi-download"></i>' +
                                '</a>' +
                                '<button type="button" class="crm-act-btn crm-act-teal js-btn-guiones-deck" data-file="' + escapeHtml(doc.archivo) + '" title="Guiones Correo y WhatsApp">' +
                                    '<i class="bi bi-chat-left-text-fill"></i>' +
                                '</button>' +
                                btnDeleteHtml +
                            '</div>' +
                        '</td>' +
                    '</tr>'
                );
            }).join('');

            var tbody = tablaEl ? tablaEl.querySelector('tbody') : null;
            if (tbody) tbody.innerHTML = rowsHtml;

            stateEl.classList.add('d-none');
            if (tablaWrapEl) tablaWrapEl.classList.remove('d-none');

            if (global.jQuery && global.jQuery.fn && global.jQuery.fn.DataTable && tablaEl) {
                dtDecks = global.jQuery(tablaEl).DataTable({
                    destroy: true,
                    deferRender: true,
                    pageLength: 10,
                    ordering: true,
                    order: [[3, 'desc']],
                    language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
                    dom: 'Brt<"crm-dt-footer p-2 p-md-3 d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
                    buttons: [
                        { extend: 'copy',  exportOptions: { columns: [0, 1, 2, 3] } },
                        { extend: 'excel', title: 'OSpulso - Inventario Deck Comercial', exportOptions: { columns: [0, 1, 2, 3] } },
                        { extend: 'pdf',   title: 'OSpulso - Inventario Deck Comercial', exportOptions: { columns: [0, 1, 2, 3] } },
                        { extend: 'print', title: 'OSpulso - Inventario Deck Comercial', exportOptions: { columns: [0, 1, 2, 3] } }
                    ],
                    initComplete: function() {
                        var slot = document.getElementById('decksExportSlot');
                        if (slot) {
                            slot.innerHTML = '';
                            this.api().buttons().container().appendTo(slot);
                        }
                    }
                });
            }
        }

        function loadDecks() {
            stateEl.classList.remove('d-none');
            if (tablaWrapEl) tablaWrapEl.classList.add('d-none');
            stateEl.innerHTML =
                '<div class="spinner-border text-primary mb-3" role="status"></div>' +
                '<p class="mb-0 small fw-semibold">Cargando inventario de decks comerciales...</p>';

            fetch(apiUrl + '?action=list', { credentials: 'same-origin', cache: 'no-store' })
                .then(function(res) {
                    if (!res.ok) throw new Error('HTTP ' + res.status);
                    return res.json();
                })
                .then(function(data) {
                    if (data.status !== 'success') throw new Error(data.message || 'Error al consultar decks.');
                    allDocs = Array.isArray(data.documentos) ? data.documentos : [];

                    setCountText('kpiTotalDecks', data.total);
                    setCountText('kpiTotalPdf', data.total_pdf);
                    setCountText('kpiTotalHtml', data.total_html);
                    setCountText('pillDeckCntAll', data.total);
                    setCountText('pillDeckCntPdf', data.total_pdf);
                    setCountText('pillDeckCntHtml', data.total_html);

                    var hdrBadge = document.getElementById('lbl_header_decks_total');
                    if (hdrBadge) {
                        hdrBadge.textContent = String(data.total || 0) + ' Documentos Disponibles';
                    }

                    renderDocs();
                })
                .catch(function(err) {
                    stateEl.classList.remove('d-none');
                    if (tablaWrapEl) tablaWrapEl.classList.add('d-none');
                    stateEl.innerHTML =
                        '<div class="alert alert-danger rounded-4 d-inline-block px-4 py-3 mb-0">' +
                            '<i class="bi bi-shield-exclamation me-2"></i>' + escapeHtml(err.message || 'No fue posible cargar el listado.') +
                        '</div>';
                });
        }

        // ---- 2. BORRADO EMPAREJADO (PDF + HTML + GUIONES) CON AUDITORÍA ----
        function confirmAndDeleteDeck(fileName, title, pairList) {
            if (!fileName) return;
            var msgHtml = '<p class="mb-2">Se eliminará el paquete comercial completo asociado a:</p>' +
                '<p class="fw-bold text-dark mb-2">' + escapeHtml(title || fileName) + '</p>' +
                '<div class="small text-muted bg-light rounded-3 p-2">Archivos a borrar: <strong>' + escapeHtml(pairList || fileName) + '</strong> (y guiones vinculados).<br>El movimiento quedará registrado en el log de auditoría.</div>';

            Swal.fire({
                title: '¿Eliminar Deck Comercial?',
                html: msgHtml,
                icon: 'warning',
                showCancelButton: true,
                confirmButtonColor: '#dc2626',
                confirmButtonText: 'Sí, eliminar ambos',
                cancelButtonText: 'Cancelar'
            }).then(function(res) {
                if (!res.isConfirmed) return;
                var fd = new FormData();
                fd.append('action', 'delete');
                fd.append('file', fileName);

                fetch(apiUrl, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function(r) { return r.json(); })
                    .then(function(data) {
                        if (data.status === 'success') {
                            Swal.fire({
                                icon: 'success',
                                title: 'Eliminado',
                                text: 'Se eliminaron: ' + (data.deleted || []).join(', '),
                                timer: 2200,
                                showConfirmButton: false
                            });
                            loadDecks();
                        } else {
                            Swal.fire('Error', data.message || 'No se pudo eliminar el documento.', 'error');
                        }
                    })
                    .catch(function() {
                        Swal.fire('Error', 'Falla de red al intentar eliminar.', 'error');
                    });
            });
        }

        // ---- 3. MODAL DE GUIONES (CORREO / WHATSAPP / ENVIAR A WHATSAPP) ----
        var modalGuionesEl = document.getElementById('modalGuionesDeck');
        var modalGuiones = (modalGuionesEl && global.bootstrap) ? new global.bootstrap.Modal(modalGuionesEl) : null;

        function populateScriptsModal(docObj, scripts) {
            var lblTitle = document.getElementById('modalGuionesTituloDoc');
            var inpAsunto = document.getElementById('modalGuionCorreoAsunto');
            var txtCorreo = document.getElementById('modalGuionCorreoTexto');
            var txtWa = document.getElementById('modalGuionWaTexto');
            var inpWaTel = document.getElementById('modalGuionWaTelefono');

            if (lblTitle) lblTitle.textContent = docObj.titulo || docObj.archivo || 'Deck Comercial';
            if (inpAsunto) inpAsunto.value = scripts.correo_asunto || '';
            if (txtCorreo) txtCorreo.value = scripts.correo_cuerpo || '';
            if (txtWa) txtWa.value = scripts.whatsapp_inicial || '';
            if (inpWaTel) inpWaTel.value = scripts.telefono_whatsapp || '';

            // Asegurar pestaña Correo activa al abrir
            var tabCorreoBtn = document.getElementById('tab-guion-correo-btn');
            if (tabCorreoBtn && global.bootstrap) {
                new global.bootstrap.Tab(tabCorreoBtn).show();
            }
        }

        function openScriptsModal(docObj) {
            if (!modalGuiones) return;
            var fallbackScripts = buildDefaultScriptsForDoc(docObj);
            populateScriptsModal(docObj, fallbackScripts);
            modalGuiones.show();

            fetch(apiUrl + '?action=scripts&file=' + encodeURIComponent(docObj.archivo), { credentials: 'same-origin', cache: 'no-store' })
                .then(function(r) { return r.json(); })
                .then(function(data) {
                    if (data && data.status === 'success' && data.found && data.guiones) {
                        populateScriptsModal(docObj, data.guiones);
                    }
                })
                .catch(function() { /* mantiene fallback contextual */ });
        }

        var btnCopyCorreoAsunto = document.getElementById('btnCopyModalCorreoAsunto');
        if (btnCopyCorreoAsunto) {
            btnCopyCorreoAsunto.addEventListener('click', function() {
                copyTextToClipboard(document.getElementById('modalGuionCorreoAsunto')?.value || '', btnCopyCorreoAsunto);
            });
        }
        var btnCopyCorreoTexto = document.getElementById('btnCopyModalCorreoTexto');
        if (btnCopyCorreoTexto) {
            btnCopyCorreoTexto.addEventListener('click', function() {
                var asunto = document.getElementById('modalGuionCorreoAsunto')?.value || '';
                var cuerpo = document.getElementById('modalGuionCorreoTexto')?.value || '';
                copyTextToClipboard((asunto ? 'Asunto: ' + asunto + '\n\n' : '') + cuerpo, btnCopyCorreoTexto);
            });
        }
        var btnCopyWaTexto = document.getElementById('btnCopyModalWaTexto');
        if (btnCopyWaTexto) {
            btnCopyWaTexto.addEventListener('click', function() {
                copyTextToClipboard(document.getElementById('modalGuionWaTexto')?.value || '', btnCopyWaTexto);
            });
        }
        var btnSendWaModal = document.getElementById('btnEnviarModalWa');
        if (btnSendWaModal) {
            btnSendWaModal.addEventListener('click', function() {
                var tel = document.getElementById('modalGuionWaTelefono')?.value || '';
                var msg = document.getElementById('modalGuionWaTexto')?.value || '';
                window.open(buildWhatsAppUrl(tel, msg), '_blank', 'noopener');
            });
        }

        // ---- 4. MODAL LOG DE MOVIMIENTOS ----
        var modalLogEl = document.getElementById('modalLogDecks');
        var modalLog = (modalLogEl && global.bootstrap) ? new global.bootstrap.Modal(modalLogEl) : null;

        function openLogModal() {
            if (!modalLog) return;
            var tbody = document.getElementById('tbodyLogDecks');
            if (tbody) {
                tbody.innerHTML = '<tr><td colspan="6" class="text-center py-4 text-muted"><span class="spinner-border spinner-border-sm me-2"></span>Cargando bitácora...</td></tr>';
            }
            modalLog.show();

            fetch(apiUrl + '?action=log', { credentials: 'same-origin', cache: 'no-store' })
                .then(function(r) { return r.json(); })
                .then(function(data) {
                    if (!tbody) return;
                    if (data.status !== 'success' || !Array.isArray(data.movimientos) || !data.movimientos.length) {
                        tbody.innerHTML = '<tr><td colspan="6" class="text-center py-4 text-muted">Aún no existen movimientos registrados.</td></tr>';
                        return;
                    }
                    tbody.innerHTML = data.movimientos.map(function(m) {
                        var badgeCls = (m.accion === 'ELIMINAR') ? 'bg-danger' : 'bg-success';
                        return '<tr>' +
                            '<td class="small text-nowrap fw-semibold">' + escapeHtml(m.timestamp) + '</td>' +
                            '<td><span class="badge ' + badgeCls + ' rounded-pill">' + escapeHtml(m.accion) + '</span></td>' +
                            '<td class="small fw-bold">' + escapeHtml(m.usuario) + '</td>' +
                            '<td class="small text-muted">' + escapeHtml(m.rol) + '</td>' +
                            '<td class="small font-monospace">' + escapeHtml(m.archivos) + '</td>' +
                            '<td class="small text-muted">' + escapeHtml(m.detalle) + '</td>' +
                        '</tr>';
                    }).join('');
                })
                .catch(function() {
                    if (tbody) {
                        tbody.innerHTML = '<tr><td colspan="6" class="text-center py-4 text-danger">Error al cargar el log de movimientos.</td></tr>';
                    }
                });
        }

        if (btnOpenLog) btnOpenLog.addEventListener('click', openLogModal);

        // ---- 5. WIZARD COMERCIAL INTERACTIVO ----
        var modalWizEl = document.getElementById('modalWizardDeck');
        var modalWiz = (modalWizEl && global.bootstrap) ? new global.bootstrap.Modal(modalWizEl) : null;

        var wizSkillSelected = 'basico';
        var wizCurrentStep = 1;

        function populateSelect(el, items) {
            if (!el) return;
            el.innerHTML = (items || []).map(function(it) {
                return '<option value="' + escapeHtml(it.id) + '">' + escapeHtml(it.label) + '</option>';
            }).join('');
        }

        function refreshSuggestedFileBase() {
            var skill = SKILL_CATALOG[wizSkillSelected] || SKILL_CATALOG.basico;
            var subvSel = document.getElementById('wizSubvertical');
            var subv = findById(skill.subverticales, subvSel ? subvSel.value : '');
            var clinica = (document.getElementById('wizClinica')?.value || '').trim();
            var suffix = clinica ? slugify(clinica) : slugify(subv ? subv.label : 'Presentacion');
            var nivelSlug = slugify(skill.nivelLabel);
            var baseInput = document.getElementById('wizFilenameBase');
            if (baseInput) {
                baseInput.value = 'OSpulso_Deck_' + nivelSlug + '_' + (suffix || 'Comercial');
            }
        }

        function updateObjecionPreview() {
            var skill = SKILL_CATALOG[wizSkillSelected] || SKILL_CATALOG.basico;
            var objSel = document.getElementById('wizObjecion');
            var obj = findById(skill.objeciones, objSel ? objSel.value : '');
            var prevEl = document.getElementById('wizObjecionPreview');
            if (prevEl && obj) {
                prevEl.textContent = obj.respuesta;
            }
        }

        function loadSkillOptions(skillId) {
            wizSkillSelected = SKILL_CATALOG[skillId] ? skillId : 'basico';
            var skill = SKILL_CATALOG[wizSkillSelected];

            document.querySelectorAll('.js-wiz-skill-card').forEach(function(card) {
                var active = (card.dataset.skillId === wizSkillSelected);
                card.classList.toggle('active', active);
                var radio = card.querySelector('input[type="radio"]');
                if (radio) radio.checked = active;
            });

            populateSelect(document.getElementById('wizSubvertical'), skill.subverticales);
            populateSelect(document.getElementById('wizConversacion'), skill.conversaciones);
            populateSelect(document.getElementById('wizObjetivo'), skill.objetivos);
            populateSelect(document.getElementById('wizDolor'), skill.dolores);
            populateSelect(document.getElementById('wizSpin'), skill.enfoquesSpin);
            populateSelect(document.getElementById('wizObjecion'), skill.objeciones);

            var lblSkillBadge = document.getElementById('wizSkillActivoLabel');
            if (lblSkillBadge) lblSkillBadge.textContent = skill.skillName + ' · ' + skill.tituloCorto;

            updateObjecionPreview();
            refreshSuggestedFileBase();
        }

        function setWizardStep(stepNum) {
            wizCurrentStep = stepNum;
            for (var s = 1; s <= 4; s++) {
                var pane = document.getElementById('wizStepPane' + s);
                if (pane) pane.classList.toggle('d-none', s !== stepNum);
                var pill = document.getElementById('wizStepIndicator' + s);
                if (pill) {
                    pill.classList.toggle('active', s === stepNum);
                    pill.classList.toggle('completed', s < stepNum);
                }
            }
            var btnPrev = document.getElementById('btnWizPrev');
            var btnNext = document.getElementById('btnWizNext');
            var btnCreate = document.getElementById('btnWizGenerar');
            var footerStd = document.getElementById('wizFooterNav');

            if (footerStd) footerStd.classList.toggle('d-none', stepNum === 4);
            if (btnPrev) btnPrev.classList.toggle('d-none', stepNum <= 1 || stepNum === 4);
            if (btnNext) btnNext.classList.toggle('d-none', stepNum >= 3);
            if (btnCreate) btnCreate.classList.toggle('d-none', stepNum !== 3);
        }

        function collectWizardConfig() {
            return {
                skillId: wizSkillSelected,
                subverticalId: document.getElementById('wizSubvertical')?.value || '',
                conversacionId: document.getElementById('wizConversacion')?.value || '',
                objetivoId: document.getElementById('wizObjetivo')?.value || '',
                dolorId: document.getElementById('wizDolor')?.value || '',
                spinId: document.getElementById('wizSpin')?.value || 'spin_completo',
                objecionId: document.getElementById('wizObjecion')?.value || '',
                numSlides: document.getElementById('wizSlides')?.value || '8',
                prospecto: document.getElementById('wizProspecto')?.value || '',
                clinica: document.getElementById('wizClinica')?.value || '',
                ejecutivo: document.getElementById('wizEjecutivo')?.value || usuarioActivo,
                telefonoWa: document.getElementById('wizTelefonoWa')?.value || '',
                linkDemo: document.getElementById('wizLinkDemo')?.value || '',
                filenameBase: document.getElementById('wizFilenameBase')?.value || ''
            };
        }

        async function runWizardGeneration() {
            var btnCreate = document.getElementById('btnWizGenerar');
            var statusBox = document.getElementById('wizBuildProgress');
            var cfg = collectWizardConfig();
            var skill = SKILL_CATALOG[cfg.skillId] || SKILL_CATALOG.basico;
            var subv = findById(skill.subverticales, cfg.subverticalId);

            var baseName = slugify(cfg.filenameBase) || ('OSpulso_Deck_' + slugify(skill.nivelLabel) + '_' + slugify(subv.label));

            if (btnCreate) btnCreate.disabled = true;
            if (statusBox) {
                statusBox.classList.remove('d-none');
                statusBox.innerHTML = '<span class="spinner-border spinner-border-sm me-2 text-primary"></span>Ensamblando láminas HTML y compilando PDF Carta Horizontal WYSIWYG...';
            }

            try {
                var htmlDoc = buildDeckHtmlDocument(cfg);
                var scripts = buildCommercialScripts(cfg);
                var pdfBase64 = await compileHtmlSlidesToPdfBase64(htmlDoc, baseName);

                if (statusBox) {
                    statusBox.innerHTML = '<span class="spinner-border spinner-border-sm me-2 text-teal"></span>Guardando paquete (PDF + HTML + Guiones) en bóveda comercial...';
                }

                var fd = new FormData();
                fd.append('action', 'create');
                fd.append('filename_base', baseName);
                fd.append('html_content', htmlDoc);
                fd.append('pdf_base64', pdfBase64);
                fd.append('guiones_json', JSON.stringify(scripts));
                fd.append('nivel', skill.nivelLabel);
                fd.append('detalle', skill.skillName + ' · ' + subv.label + (cfg.clinica ? (' · ' + cfg.clinica) : ''));

                var response = await fetch(apiUrl, { method: 'POST', body: fd, credentials: 'same-origin' });
                var data = await response.json();
                if (!response.ok || data.status !== 'success') {
                    throw new Error((data && data.message) || 'No se pudo guardar el paquete comercial.');
                }

                // Poblar Paso 4 (Resultados + Guiones copiables)
                var lnkPdf = document.getElementById('wizResAbrirPdf');
                var lnkHtml = document.getElementById('wizResAbrirHtml');
                var lblBase = document.getElementById('wizResNombreBase');
                if (lnkPdf) lnkPdf.href = data.url_abrir_pdf;
                if (lnkHtml) lnkHtml.href = data.url_abrir_html;
                if (lblBase) lblBase.textContent = data.pdf_file + '  +  ' + data.html_file;

                var resAsunto = document.getElementById('wizResCorreoAsunto');
                var resCorreo = document.getElementById('wizResCorreoTexto');
                var resWa = document.getElementById('wizResWaTexto');
                var resWaTel = document.getElementById('wizResWaTelefono');
                var resSpin = document.getElementById('wizResSpinTexto');

                if (resAsunto) resAsunto.value = scripts.correo_asunto;
                if (resCorreo) resCorreo.value = scripts.correo_cuerpo;
                if (resWa) resWa.value = scripts.whatsapp_inicial;
                if (resWaTel) resWaTel.value = scripts.telefono_whatsapp || '';
                if (resSpin) resSpin.value = scripts.spin_resumen + '\n\n[Objeción] ' + scripts.objecion_titulo + '\n[Respuesta] ' + scripts.objecion_respuesta;

                if (statusBox) statusBox.classList.add('d-none');
                setWizardStep(4);
                loadDecks();
            } catch (err) {
                if (statusBox) statusBox.classList.add('d-none');
                Swal.fire('Error al crear documento', err.message || 'Ocurrió un problema inesperado.', 'error');
            } finally {
                if (btnCreate) btnCreate.disabled = false;
            }
        }

        if (btnOpenWizard && modalWiz && canCreate) {
            btnOpenWizard.addEventListener('click', function() {
                var inpEjec = document.getElementById('wizEjecutivo');
                if (inpEjec && !inpEjec.value) inpEjec.value = usuarioActivo;
                var statusBox = document.getElementById('wizBuildProgress');
                if (statusBox) statusBox.classList.add('d-none');
                loadSkillOptions(wizSkillSelected);
                setWizardStep(1);
                modalWiz.show();
            });
        }

        document.querySelectorAll('.js-wiz-skill-card').forEach(function(card) {
            card.addEventListener('click', function() {
                loadSkillOptions(card.dataset.skillId);
            });
        });

        document.getElementById('wizSubvertical')?.addEventListener('change', refreshSuggestedFileBase);
        document.getElementById('wizClinica')?.addEventListener('input', refreshSuggestedFileBase);
        document.getElementById('wizObjecion')?.addEventListener('change', updateObjecionPreview);

        document.getElementById('btnWizPrev')?.addEventListener('click', function() {
            if (wizCurrentStep > 1) setWizardStep(wizCurrentStep - 1);
        });
        document.getElementById('btnWizNext')?.addEventListener('click', function() {
            if (wizCurrentStep < 3) setWizardStep(wizCurrentStep + 1);
        });
        document.getElementById('btnWizGenerar')?.addEventListener('click', runWizardGeneration);
        document.getElementById('btnWizNuevo')?.addEventListener('click', function() {
            setWizardStep(1);
        });

        // Botones copiar y WhatsApp del paso final del Wizard
        var btnWizCopyAsunto = document.getElementById('btnCopyWizCorreoAsunto');
        if (btnWizCopyAsunto) {
            btnWizCopyAsunto.addEventListener('click', function() {
                copyTextToClipboard(document.getElementById('wizResCorreoAsunto')?.value || '', btnWizCopyAsunto);
            });
        }
        var btnWizCopyCorreo = document.getElementById('btnCopyWizCorreoTexto');
        if (btnWizCopyCorreo) {
            btnWizCopyCorreo.addEventListener('click', function() {
                var a = document.getElementById('wizResCorreoAsunto')?.value || '';
                var c = document.getElementById('wizResCorreoTexto')?.value || '';
                copyTextToClipboard((a ? 'Asunto: ' + a + '\n\n' : '') + c, btnWizCopyCorreo);
            });
        }
        var btnWizCopyWa = document.getElementById('btnCopyWizWaTexto');
        if (btnWizCopyWa) {
            btnWizCopyWa.addEventListener('click', function() {
                copyTextToClipboard(document.getElementById('wizResWaTexto')?.value || '', btnWizCopyWa);
            });
        }
        var btnWizSendWa = document.getElementById('btnEnviarWizWa');
        if (btnWizSendWa) {
            btnWizSendWa.addEventListener('click', function() {
                var tel = document.getElementById('wizResWaTelefono')?.value || '';
                var msg = document.getElementById('wizResWaTexto')?.value || '';
                window.open(buildWhatsAppUrl(tel, msg), '_blank', 'noopener');
            });
        }

        // Filtros y recarga
        document.querySelectorAll('[data-filter-fmt]').forEach(function(btn) {
            btn.addEventListener('click', function() {
                document.querySelectorAll('[data-filter-fmt]').forEach(function(b) { b.classList.remove('active'); });
                btn.classList.add('active');
                activeFmt = btn.dataset.filterFmt || 'ALL';
                renderDocs();
            });
        });

        if (searchEl) searchEl.addEventListener('input', renderDocs);
        if (tierEl) tierEl.addEventListener('change', renderDocs);
        if (btnReload) btnReload.addEventListener('click', loadDecks);

        loadDecks();
    }

    global.OSpulsoDeckWizard = {
        SKILL_CATALOG: SKILL_CATALOG,
        buildCommercialScripts: buildCommercialScripts,
        buildDefaultScriptsForDoc: buildDefaultScriptsForDoc,
        buildDeckHtmlDocument: buildDeckHtmlDocument,
        initDeckComercialView: initDeckComercialView
    };

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', initDeckComercialView);
    } else {
        initDeckComercialView();
    }
})(window);
