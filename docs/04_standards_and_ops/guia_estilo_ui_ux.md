# Guía de Estilo, Tokens de Diseño y Componentes UI (SDM / OSPulso 2.0)

## 1. Paleta de Colores y Tokens CSS

La interfaz utiliza variables de color CSS alineadas con la estética clínica Medentia Aura:

```css
:root {
    --md-blue-deep: #0A2A66;      /* Azul Profundo Institucional */
    --md-teal-clinical: #19B7A5;  /* Teal Clínico Primario */
    --md-teal-dark: #0D9488;      /* Teal Oscuro para Bordes */
    --md-accent-gold: #F59E0B;    /* Dorado de Énfasis / Estado */
    --md-bg-light: #F8FBFF;       /* Fondo Claro Medentia Aura */
    --md-surface: #FFFFFF;        /* Superficie de Tarjetas */
}
```

---

## 2. Componentes UI Estandarizados

1. **Campos de Entrada Armor (`.custom-input-caja`, `.diamond-input-armor`)**:
   - Fondo `#F8FBFF`, bordes suavizados `border-radius: 1rem`, foco reactivo con anillo `rgba(25, 183, 165, 0.15)`.
2. **Botones de Acción Standard (`.btn-mobile-standard`, `.btn-mobile-action`)**:
   - Garantizan un **Touch Target mínimo de 48px** para interacción táctil fluida en dispositivos móviles.
3. **Tarjetas Adaptables de Carrito y Resumen (`.cart-item-card`)**:
   - Estilo flexible con bordes `#e9ecef`, sombras `shadow-sm` y hover animado.

---

## 3. Estilo de Barra de Exportación DataTables

Las tablas del sistema incorporan controles de exportación estandarizados estilizados según los tokens de la guía de estilo:
- **Excel**: Exportación limpia a XLSX.
- **PDF**: Generación de reportes PDF vectoriales.
- **Imprimir**: Formato plano libre de elementos de control `.no-print`.

---

## 4. Normas de Responsividad Móvil (`css/sdm_mobile_standards.css`)

- Utilizar `.container-mobile-flush` en contenedores principales para comprimir márgenes estorbosos en resoluciones menores a 768px.
- Utilizar `.mobile-edge-to-edge` para expandir tarjetas al 100% de la pantalla cuando se requiera espacio máximo.

### 4.1 Unicidad del Botón Hamburguesa de Menú Lateral
- **Fuente Única Canónica**: El botón de alternancia del menú desplegable de navegación móvil (botón hamburguesa `<button class="btn btn-menu-toggle-inline me-2 d-lg-none" onclick="toggleSidebar()">`) reside exclusivamente dentro del componente del encabezado global ([`utils/sub_header.pl`](file:///c:/xampp/htdocs/ospulso/utils/sub_header.pl)).
- **Prohibición**: Queda prohibido duplicar o renderizar botones adicionales de alternancia de menú dentro de los encabezados de módulo o tarjetas secundarias (ej. en `.diamond-header-compact` o `.profile-hero`).

### 4.2 Identidad del Encabezado Global (`utils/sub_header.pl`)
- **Logo Marca Vectorizado Sin Solapamiento**: La animación de la línea EKG en el SVG vectorial de `OsPulso` se despliega a la derecha de la palabra "Pulso" (`d="M108 32 H112 L118 18 L124 38..."`) evitando la colisión o encimado de trazos sobre las letras del nombre.
- **Multilínea de Organización & CLUE/ID**: El nombre del establecimiento se renderiza en Línea 1 (`$nombre_org` en negrita), mientras que en Línea 2 se despliegan de forma subordinada los metadatos estructurados `CLUE : [CLUES]  ID : [SUCURSAL]`.
- **Title y Breadcrumb Institucional (Sin Legado SDM)**: El `<title>` renderizado por `render_header()` en `utils/sub_header.pl` usa el formato `<Vista> - OSpulso` (sin duplicar la marca cuando `titulo` ya incluye `OSpulso`, y con fallback `'OSpulso'` en lugar del nombre legacy `'Software Dental Mexicano'`). El breadcrumb admite los parámetros opcionales `breadcrumb` y `breadcrumb_parent` (hashref o arrayref `{ label, href }`) y limpia prefijos legacy (`SDM Digital`, `Software Dental Mexicano`). En `views/render_expediente_clinico.pl`, el `<title>` es **`Expediente Paciente - OSpulso`** y el breadcrumb muestra **`Inicio / Pacientes / Expediente Paciente`** (u omite `Pacientes` para rol `Paciente`).

### 4.3 Fecha y Hora en Formato 24 Horas en Encabezado Global
- **Ubicación & Alineación**: Centrada de forma armónica directamente bajo el buscador de expediente `#globalSearch` en `utils/sub_header.pl`. Los elementos del navbar se alinean al top (`align-items-start`) con espaciado consistente (`gap-3`).
- **Formato Desktop**: `[Día de la semana], [Día] de [Mes] de [Año] • [HH:MM] hrs` (ej. `Jueves, 24 de Septiembre de 2026 • 14:14 hrs`).
- **Formato Móvil**: Formato compacto `[Día] [Mes corto] [Año] • [HH:MM] hrs` (ej. `24 Sep 2026 • 14:14 hrs`), garantizando legibilidad en pantallas táctiles sin desbordamientos.

### 4.4 Erradicación Estricta de Secciones `<style>` en Archivos `.pl`
- **Regla Mandatoria**: Queda estrictamente prohibida la presencia de etiquetas `<style>` dentro de cualquier archivo con extensión `.pl` (`views/*.pl`, `utils/*.pl`).
- **Hojas de Estilo Mandantes**: Todo estilo personalizado, animación o regla de diseño debe alojarse en los archivos CSS correspondientes (`css/ospulso_master_v2.css`, `css/agenda_diamond.css`, `css/theme_acrilico.css`).

### 4.5 Arquitectura Móvil Ultra Compacta del Encabezado y Gaveta Lateral
- **Encabezado en 2 Micro-Filas (`utils/sub_header.pl`)**:
  - En pantallas `<768px`, el header se desacopla del flujo horizontal de escritorio y conmuta a un contenedor vertical `.d-flex.d-md-none` de dos filas ultra-compactas:
    - **Fila 1 (Controles)**: Botón hamburguesa mini (32x32px `.btn-menu-toggle-mobile`), logo miniatura `.header-mobile-logo`, botón conmutador de perfil ultra-compacto `.btn-role-pill-mobile` (0.62rem) y avatar miniatura (30x30px `.avatar-diamond-mobile`).
    - **Fila 2 (Buscador y Tiempo)**: Input de búsqueda expandido al 100% (30px de alto, 0.72rem) y fecha/hora en una sola línea no rompible (`0.62rem`, `white-space: nowrap`) para evitar saltos indeseados.
- **Gaveta Lateral Izquierda (Drawer Móvil Premium) (`css/sub_sidebar.css` / `css/expediente_completo.css`)**:
  - En móviles (`@media (max-width: 991px)`), `.diamond-sidebar` opera como un offcanvas/drawer full-height ubicado estrictamente al `top: 0 !important;` y `left: 0 !important;` con altura `100vh`/`100dvh` y ancho adaptable `295px` (`max-width: 86vw`).
  - Permanece oculto en `transform: translateX(-100%)` y se desliza con animación fluida a `transform: translateX(0)` al activarse la clase `.show`, alineándose de forma impecable sin desajustes flotantes ni desfases de píxeles.
  - Posee borde redondeado hacia la derecha (`border-radius: 0 1.5rem 1.5rem 0`), acrílico satinado con `backdrop-filter: blur(25px)`, borde derecho turquesa clínico y sombra profunda (`box-shadow: 15px 0 45px rgba(10, 42, 102, 0.28)`).
  - La cortina `.sidebar-overlay` posee `z-index: 10490` con desenfoque de fondo y el drawer `z-index: 10500`, garantizando cierre inmediato al tocar el exterior o seleccionar cualquier módulo.
- **Hero del Paciente Anti-Distorsión en Expediente (`views/render_expediente_clinico.pl` / `css/expediente_completo.css`)**:
  - Encapsulado bajo `.expediente-hero-header` con gradiente médico profundo (`#0A2A66` a `#124A9E`), desacoplado de las reglas genéricas de `.bg-medentia-gradient` para erradicar el estiramiento elíptico anómalo de `.rounded-circle` en flex columns.
  - El avatar circular posee dimensiones fijas y controladas (`width: 44px; height: 44px; min-width: 44px; border-radius: 50%`) en móvil, alineado armónicamente con el nombre del paciente y chips demográficos visibles (`CURP`, `Edad`, `Sexo`) formateados con micro-píldoras satinadas (`.patient-hero-chip`).
- **Micro-Tipografía y Paddings Nulos/Mínimos en Dashboard Móvil**:
  - En `.sdm-content` y tarjetas KPI acrílicas, padding comprimido a `0.5rem 0.2rem` en móvil, con títulos KPI en `0.58rem` y valores en `1.05rem`.
  - Tarjetas de Citas en el Dashboard aplican `.appointment-card-mobile` con botones de acción compactos (`.btn-sm`, iconos en `me-1`) evitando botones gigantescos desproporcionados.

### 4.6 Homologación del Menú Lateral de Usuario (`#sdmSidebar`), Capas Z-Index y Avatar Polimórfico
- **Contenedor Flotante Estándar (`.mobile-sidebar`)**: El offcanvas de usuario `#sdmSidebar` en [`utils/sub_header.pl`](file:///c:/xampp/htdocs/ospulso/utils/sub_header.pl) adopta exactamente la misma arquitectura y clases visuales del menú responsivo de `index.html`:
  - Contenedor con borde turquesa clínico (`1.5px solid var(--md-teal-clinical)`), esquinas redondeadas (`border-radius: var(--radius-lg)`), fondo acrílico satinado con `backdrop-filter: blur(25px)`.
  - Botón de cierre cuadrado flotante `.btn-close-sidebar` (`width: 40px; height: 40px; border-radius: 12px;`) con ícono `bi-x-lg`.
  - Opciones de navegación con clase unificada `.sidebar-nav-link` (fondo blanco, borde `#e2e8f0`, hover con elevación sutil y borde turquesa).
  - Botón de cierre de sesión con estilo `.btn-solicitar-cita-mobile` adaptado con fondo semántico rojo peligroso (`background: #dc3545 !important;`).
- **Gobernanza de Capas (Z-Index Anti-Oclusión)**:
  - Para evitar que la cortina oscura de Bootstrap (`.offcanvas-backdrop` en `z-index: 105400`) tape y atrape al menú de usuario, `.offcanvas.mobile-sidebar` posee estrictamente `z-index: 105600 !important;`. El panel flota límpido y nítido por encima de la capa oscurecedora.
- **Avatar Polimórfico (`.avatar-diamond`)**:
  - El avatar preserva su contenedor canónico `class="avatar-diamond shadow-sm flex-shrink-0"`.
  - **Resolución Foto / Siglas**: Mediante [`utils/sub_header.pl`](file:///c:/xampp/htdocs/ospulso/utils/sub_header.pl), se consulta el ID de usuario en `dat/usuarios.dat` a partir de `$session_data->{usuario}` y se busca su registro en `dat/perfiles.dat`. Si existe `avatar_url` físico en el servidor, se renderiza la imagen `<img>`; en su ausencia, se generan de forma automática las iniciales en mayúscula envueltas en `.avatar-initials`.
- **Integridad Estructural en Vistas Privadas (`views/perfil.pl`)**:
  - Toda vista que requiera el sub-header DEBE encapsular su cuerpo dentro de `utils::sub_sidebar::render_sidebar(...)` y `utils::sub_sidebar::render_sidebar_footer()` finalizando con `render_bottom_nav(...)`, quedando totalmente prohibido el uso del obsoleto `utils/sub_footer.pl`.
  - [`utils/sub_header.pl`](file:///c:/xampp/htdocs/ospulso/utils/sub_header.pl) declara directamente en el `<head>` las funciones globales `window.toggleSidebar` y `window.toggleDesktopSidebar` para garantizar disponibilidad inmediata ante cualquier evento táctil o clic.
  - En [`utils/sub_edita_perfil.pl`](file:///c:/xampp/htdocs/ospulso/utils/sub_edita_perfil.pl), el botón de envío "Actualizar Perfil" se ubica en el paso final (tab Seguridad) a la derecha del botón "Anterior", y los campos de contraseña incorporan los atributos estándares de accesibilidad `autocomplete="current-password"` y `autocomplete="new-password"`.

### 4.7 Gobernanza del Menú Inferior Móvil y Estándar de Avatar en Perfil
- **Segregación RBAC en Barra Inferior Móvil (`utils/sub_bottom_nav.pl`)**:
  - El ícono del corazón (`<i class="bi bi-heart-pulse"></i>`, enlace a `render_consultas.pl`) está estrictamente restringido a nivel global para el rol **Médico**.
  - Para los demás perfiles operativos y administrativos (Administrador de Organización, Administrador Global, Recepcionista, Cajero, etc.), la barra inferior prescinde de la opción clínica manteniendo únicamente accesos a Inicio, Citas y Pacientes.
- **Unificación de Carga de Avatar en Perfil (`views/perfil.pl` / `utils/sub_edita_perfil.pl`)**:
  - Se erradica la duplicidad de componentes de subida de foto eliminando el bloque redundante en Panel 0 (Identidad de Acceso), permitiendo que los campos de datos ocupen el ancho completo.
  - La foto reside exclusivamente en la cabecera superior dentro de un **círculo perfecto** (`.profile-avatar-circle` con `aspect-ratio: 1/1`, `border-radius: 50%`, `92x92px`) con borde turquesa de 3px.
  - En presencia de foto, se renderiza con `object-fit: cover` garantizando cero deformaciones o distorsiones.
  - En ausencia de foto, se renderiza un ícono centrado `<i class="bi bi-person-fill"></i>`.
  - La interacción de cambio de fotografía se asiste con una insignia flotante `.avatar-badge-edit`.
- **Estándares y Límites para Subida de Foto**:
  - Formatos admitidos: JPG, JPEG, PNG y WebP.
  - Peso máximo: **2 MB**, con validación inmediata en frontend (`validarYPrevisualizarAvatar`) y validación en backend (`api/update_perfil.pl`).
- **Borde Turquesa Corporativo en Contenedores de Perfil**:
  - Todos los contenedores de `views/perfil.pl` (`.card-medentia-aura`, `.wizard-panel`, alertas informativas y previews de firma) portan de forma mandatoria el borde turquesa clínico corporativo (`border: 1.5px solid var(--md-teal-clinical)`).

### 4.8 Gobernanza del Menú Lateral Izquierdo (Expand / Collapse, Unificación de Controles y Responsividad)
- **Persistencia y Modos de Visualización (`utils/sub_sidebar.pl`, `css/sub_sidebar.css`, `js/sub_sidebar.js`)**:
  - **Modo Expandido (280px)**: Ancho por defecto en pantallas grandes ($\ge 992\text{px}$). Muestra avatares, textos descriptivos, chevrons y agrupaciones de menú accordion.
  - **Modo Compacto (80px)**: Activado mediante toggle de usuario. Persistido en `localStorage` con la clave `ospulso_sidebar_compact`.
- **Unificación de Controles y Erradicación de Redundancias**:
  1. **Control de Navbar Superior (`utils/sub_header.pl`) Exclusivo para Móviles y Tabletas (`d-lg-none`)**:
     - El botón de apertura lateral en el header reside únicamente para modos responsivos (`< 992px`), invocando `toggleSidebar()`. En escritorios ($\ge 992\text{px}$), se oculta por completo del navbar para evitar sobreabundancia de controles en la cabecera.
  2. **Botón Unificado en Cabecera del Sidebar (`#btnToggleDesktopSidebar`)**:
     - Ubicado en la cabecera del sidebar (`.sidebar-brand`). Tanto en modo expandido como en modo compacto, utiliza la **misma clase (`.btn-sidebar-nav-trigger`) y el mismo tamaño estandarizado (38x38px con `border-radius: 10px`)** que el botón que abre el menú.
     - En modo expandido: Se sitúa a la derecha del avatar (`ms-auto`) con ícono `bi-layout-sidebar-inset` y tooltip *"Colapsar menú (Alt+M)"*.
     - En modo compacto: Se centra armónicamente debajo del avatar (`margin: 0 auto;`) con ícono `bi-chevron-double-right` y tooltip flotante *"Expandir menú (Alt+M)"*, eliminando deformaciones o estilos de píldora divergentes.
  3. **Erradicación del Footer Toggle Redundante**:
     - Se eliminó el botón duplicado al pie del menú lateral (`.sidebar-compact-toggle-footer`), concentrando toda la interacción en el control superior y despejando el espacio útil vertical.
  4. **Atajo Universal de Teclado**: Presionar `Alt + M` alterna de forma inmediata entre el modo compacto y expandido (o despliega el drawer en móviles).
  5. **Aislamiento Estricto de la X de Cierre y Capa Traslúcida (Overlay)**:
     - La "X" de cierre (`.btn-sidebar-close-mobile`) y la capa de fondo traslúcida con desenfoque (`.sidebar-overlay`) son **exclusivas del modo Drawer en móviles y tabletas (< 992px)**.
     - En pantallas de escritorio ($\ge 992\text{px}$), tanto la "X" como el overlay están **estrictamente anulados** (`display: none !important; opacity: 0 !important; pointer-events: none !important;`). Se previene cualquier colisión en selectores CSS que pudiera forzar la visibilidad del botón de cierre en el modo colapsado o activar el oscurecimiento traslúcido de la pantalla.
- **Sincronización Visual Reactiva (`window.syncSidebarToggleVisuals`)**:
  - Unifica el estado de los íconos (`bi-layout-sidebar-inset` en expandido vs `bi-chevron-double-right` en compacto) y actualiza dinámicamente los tooltips y atributos de accesibilidad (`aria-label`, `data-sidebar-title`).
- **Gobernanza Responsiva Móvil y Tableta (< 992px)**:
  - El modo `.compact` (80px) queda **estrictamente deshabilitado** en pantallas táctiles y tabletas. En resoluciones `< 992px`, el menú opera exclusivamente como un Drawer offcanvas flotante (295px) con touch-targets de al menos 44px, fondo backdrop y auto-cierre al seleccionar cualquier sub-enlace.

---

## 5. Tarjetas KPI Acrílicas Centradas (`.kpi-acrilico`)

Todas las tarjetas KPI superiores exhibidas en el Dashboard Principal (`views/inicial.pl` / `views/render_dashboard_principal.pl`) para los roles Recepcionista, Médico y Administrador, así como en Finanzas / Corte de Caja (`views/finanzas.pl`), mantienen **estricta consistencia visual y acabado acrílico 3D premium**:
1. **Acabado Glassmorphism Acrílico Idéntico**:
   - Fondo de degradado translúcido: `linear-gradient(135deg, rgba(255, 255, 255, 0.55) 0%, rgba(255, 255, 255, 0.12) 100%)`.
   - Filtro de desenfoque de cristal profundo: `backdrop-filter: blur(16px)`.
   - Bisel especular cian luminoso: `border-top: 1.5px solid rgba(0, 255, 255, 0.7); border-left: 1.5px solid rgba(0, 255, 255, 0.5); border-bottom/right: 1px solid rgba(0, 255, 255, 0.15)`.
   - Iluminación 3D multidireccional con cuatro sombras internas (`inset 0px 4px 8px rgba(255, 255, 255, 0.85)`, `inset 0px -6px 10px rgba(0, 77, 77, 0.15)`, etc.) y sombra flotante (`0 15px 35px rgba(0, 0, 0, 0.16)`).
   - Micro-animación de elevación táctil en hover (`transform: translateY(-5px)`).
2. **Estructura Vertical Centrada**:
   - Ícono superior centrado (`.kpi-icono` con tamaño responsivo ~1.85rem e ícono adhoc con color semántico).
   - Título en mayúsculas centrado (`.kpi-titulo` en `Plus Jakarta Sans`, bold, `text-truncate`).
   - Valor numérico / monetario destacado (`.kpi-valor` en `Outfit`, 800 weight, con animación `counter-up` en una sola línea horizontal).
3. **Homogenización Financiera de Etiquetas**:
   - **Ingresos** (antes Cargos): Ícono `bi-arrow-down-circle` verde (`text-success`), calcula recaudación cobrada.
   - **Egresos** (antes Abonos): Ícono `bi-arrow-up-circle` rojo (`text-danger`), calcula erogaciones operativas desde `gastos.dat`.
4. **Gobierno y Visibilidad Condicional de "CxC Estado" por CLUE**:
   - La métrica **"CxC Estado"** (Cuentas por Cobrar de Pacientes Estado/Convenios) se muestra de forma **exclusiva y condicional si la organización cuenta con CLUE activo** registrado en `dat/negocios.dat`.
   - **Adaptabilidad de Fila Única**: Si la organización cuenta con CLUE (5 tarjetas activas: Citas Hoy, Pacientes, Ingresos, Egresos, CxC Estado), el contenedor aplica `row-cols-md-5`. Si la organización no cuenta con CLUE (4 tarjetas activas), el contenedor conmuta dinámicamente a `row-cols-md-4`, garantizando un despliegue armónico en una sola fila continua sin desbordes.

---

## 6. Estándares Visuales de la Agenda Diamond (`views/agenda_main.pl`, `css/agenda_diamond.css`)

> **Arquitectura Unificada de 2 Hojas de Estilo**:
> - **Hoja Mandante Global (`css/ospulso_master_v2.css`)**: Centraliza tokens corporativos globales, jerarquía z-index y componentes universales compartidos como `#modalCita` (formulario, `.floating-label-premium`, `.dur-bar-premium`, slots horarios y `.ui-autocomplete`), utilizables tanto en Agenda como en Consultas Privadas.
> - **Hoja Especializada de Agenda (`css/agenda_diamond.css v4.3.0`)**: Centraliza exclusivamente el layout SPA, cabecera sticky, timeline diaria, carrusel semanal smart, vista mensual grid, mini-calendario lateral y reportes ejecutivos DataTables sin duplicidades ni @import bloqueantes.

1. **Borde Teal Distintivo en Contenedores (`.agenda-side-card`)**:
   - Tarjetas laterales, mini calendario y paneles modales aplican `border: 1px solid rgba(25, 183, 165, 0.4)` con acabado glassmorphism `backdrop-filter: blur(12px)`.
2. **Mini Calendario Lateral Dinámico**:
   - Controles de navegación mensual `< MES AÑO >` con botones circulares (`.side-cal-nav-btn`) y foco teal.
   - Píldoras de día interactivas, con resaltado de día actual (`.side-cal-day.is-today`), días con citas registradas (`.has-apts`) y día activo seleccionado (`.active`).
3. **Manejo de Días Pasados en Vista Diaria**:
   - **Empty State con Ícono Teal (`.agenda-empty-day-card`)**: Si no existió actividad registrada en una fecha pasada, se muestra una tarjeta premium centrada con el mensaje *"Sin actividad registrada para este día"* y botón de retorno rápido *"Volver al Día de Hoy"*.
   - **Historial Ejecutivo de Citas (`.agenda-past-day-container`)**: Si existieron citas pasadas, se muestra una lista cronológica ejecutiva detallando horario, paciente, motivo, badge de estado y accesos directos al expediente y ficha.
4. **Estado de Citas "No realizada"**:
   - Representación visual con tarjeta en tinte rojo sutil (`.apt-card-dia.no-realizada`), badge rojo (`.badge-no-realizada`) y acciones habilitadas para ver expediente, re-agendar o eliminar.

### 6.5 Modo Responsivo Móvil en Reportes de Agenda y DataTables (Reglas Mandantes)

1. **Barra de Exportación Icon-Only con Tooltip**:
   - En pantallas móviles (`<768px`), los botones de exportación (Copiar, Excel, PDF, Imprimir) muestran exclusivamente su ícono vectorial centrado dentro de una cápsula circular de 36x36px (`border-radius: 50%`) con borde turquesa clínico y sombra sutil.
   - Las leyendas de texto se ocultan en móvil (`d-none d-md-inline`) y se transforman en tooltips flotantes Bootstrap (`titleAttr`) activados al interactuar.
2. **Paginación y Navegación DataTables en 2 Filas Desacopladas**:
   - **Fila 1 (Información)**: `.dataTables_info` se ubica centrada horizontalmente, ocupando el 100% del ancho con micro-tipografía de `0.65rem` y peso bold (`color: #64748b`).
   - **Fila 2 (Navegación)**: `.dataTables_paginate` se posiciona inmediatamente debajo, centrada con micro-botones compactos (`height: 24px; min-width: 24px; font-size: 0.65rem`).
   - La página activa se resalta con el turquesa clínico corporativo (`#19B7A5`) y sombra suave.
3. **Buscador Reactivo Integrado**:
   - Se integra obligatoriamente el control de búsqueda (`f`) en el DOM de DataTables (`Bf`) con borde turquesa corporativo (`1.5px solid var(--md-teal-clinical)`), esquinas redondeadas en píldora (`border-radius: 50rem`) y ancho completo en vista móvil.
4. **Cards Móviles con Acento Lateral Turquesa y Cero Scroll Horizontal**:
   - Cada fila de citas transmuta en una tarjeta compacta (`border-left: 3.5px solid var(--md-teal-clinical)`).
   - Márgenes y paddings reducidos al mínimo (`padding: 6px 10px; margin-bottom: 6px`), eliminando espacios vacíos innecesarios.
   - Forzado de `overflow-x: hidden !important` en `.agenda-table-responsive` para erradicar cualquier barra de desplazamiento horizontal indeseada.
5. **Gobernanza de Drag & Drop y Vista Semanal Smart**:
   - **Exclusividad de Drag & Drop**: El arrastre de citas solo existe en la **Vista Mensual Grid** (`currentView === 'calendario'`). En la Vista Diaria (`currentView === 'dia'`), al carecer de slots de destino, el clic abre de inmediato la ficha y no se activa el modo arrastre.
   - **Drop con Validación Temporal >= Momento Actual**: El drop únicamente permite soltar citas en fechas y horas iguales o superiores a la fecha y hora presente (`isFuture(fecha, hora)`).
   - **Tarjetas de 7 Días con Acabado Acrílico (`.card-acrilico`)**: Los 7 días visibles de la Vista Semanal Smart aplican la clase `.card-acrilico` con micro-paddings, bisel translúcido y elevación 3D.
   - **Atenuación y Glassmorphism en Slots Pasados**:
     - *Horarios pasados vacíos*: Atenuados (`.slot-pasado-atenuado`) con tooltip explicativo *"No se pueden agendar citas en horarios que ya han pasado"*.
     - *Horarios pasados ocupados*: Resaltados con cristal satinado (`.slot-reservado-pasado-glass`), ícono de candado turquesa y ficha bloqueada contra re-agendamiento.
   - **Bordes Corporativos**: Todos los contenedores principales (encabezado, tarjetas de reporte, categorías y calendario) incorporan el borde turquesa corporativo (`border: 1.5px solid var(--md-teal-clinical)`).
6. **Erradicación de Doble Scroll Vertical y Anti-Solapamiento de Etiquetas**:
   - En pantallas móviles (`@media (max-width: 991px)`), `.sdm-main-content` opera estrictamente con `height: auto !important; overflow-y: visible !important;` eliminando el conflicto de doble barra de desplazamiento entre el contenedor interno y el viewport global del navegador.
   - En las tarjetas móviles de DataTables, las pseudo-etiquetas `::before` portan obligatoriamente `position: static !important; float: none !important; width: auto !important;`, anulando colisiones de posicionamiento absoluto heredadas y garantizando que la etiqueta (izquierda) y el valor (derecha) coexistan limpios en `display: flex; justify-content: space-between`.
   - El viewport principal `#app-viewport` incorpora `padding-bottom: 95px !important` para garantizar que la barra de navegación inferior fija y su botón de acción flotante no obstruyan la paginación ni los controles de reporte.
7. **Unificación Tipográfica en Tablas de Reportes (Semanal y Mensual)**:
   - Las tablas `#agendaTable` y `#mesTable` portan la clase corporativa `.table-diamond` y comparten la tipografía idéntica a la tabla del Directorio de Pacientes (`'Inter', sans-serif`).
   - **Cabeceras Sin Negritas (`thead th`)**: Se establece de forma canónica `font-weight: 500 !important;` en tamaño `0.75rem`, erradicando negritas agresivas y unificando el color con `var(--md-text-secondary, #486581)` y fondo clínico `#F8FBFF`.
   - **Cuerpo (`tbody td`)**: Tipografía en `0.8125rem` (13px), `font-weight: 400`, color `#102A43` y espaciado consistente.

### 6.6 Arquitectura de Barra de Herramientas en Dos Niveles (Two-Tier Toolbar)

Las vistas de agendas (`views/agenda_main.pl` y `views/agenda_espacios.pl`), el Directorio Clínico de Pacientes (`views/pacientes.pl`) y el Padrón de Empleados Municipales (`views/crud_empleados.pl`) comparten el estándar global de barra en dos niveles (`.agenda-header-two-tier`), centralizado en `css/ospulso_master_v2.css` para desacoplar el contexto institucional de los controles operativos diarios:

1. **Nivel 1 (Cabecera Navy Contextual `.agenda-toolbar-tier1`)**:
   - Fondo institucional azul profundo `var(--md-blue-deep, #0A2A66)` con borde inferior teal clínico `var(--md-teal-clinical, #19B7A5)`.
   - **Contexto y Métricas en Tiempo Real**: Despliega el título del módulo (`Agenda Médica & Pacientes` o `Renta de Espacios Clínicos`) junto al badge de métricas dinámicas (`#lbl_header_citas_activas` o `#lbl_header_espacios_habilitados`).
   - **Botón de Acción Primario (`.btn-tier1-reservar`)**: Botón verde esmeralda institucional (`#10b981` / `.btn-emerald`) que dispara la creación de citas o reservas.
   - **Botón de Ajustes Rápidos (`.btn-tier1-config`)**: Abre la configuración de jornada y apertura (`#modalAjustes`).
2. **Nivel 2 (Bandeja Operativa Blanca `.agenda-toolbar-tier2`)**:
   - Fondo blanco con sombra sutil y borde inferior `#e2e8f0`.
   - **Navegación Temporal**: Botón `HOY`, botón interactivo `Ahora` (Timeline Live Snap-To-Now) con dot animado, y controles de desplazamiento temporal `< MES AÑO >`.
   - **Conmutador de Vistas**: Botones segmentados (`Día`, `Semana`, `Mes`) con estado activo en azul marino contrastado.
   - **Menú Compacto de Reportes (`#dropdownReportesExport`)**: Consolida en un dropdown tipo píldora los accesos a Reporte Diario, Reporte Semanal, Reporte Mensual e Impresión Oficial Hospitalaria, ahorrando más de 150px de espacio horizontal.
   - **Selectores Ejecutivos Desplegables**: Botones con badge numérico (`.tier2-executive-select-btn`) para filtrar Médicos, Espacios Físicos, Estados de Cita, y el alternador de visibilidad del mini-calendario lateral.

### 6.7 Estándar de Línea de Tiempo en Vivo (Timeline Live) y Elementos UX en Vista Diaria

La vista diaria incorpora un sistema de geolocalización temporal reactiva:

1. **Línea Roja en Vivo (`.timeline-live-indicator`)**:
   - Línea de 2px de espesor en rojo puro `#FF0000` con halo resplandeciente doble (`box-shadow: 0 0 8px rgba(255,0,0,0.85), 0 0 18px rgba(255,0,0,0.45)`).
   - Se sitúa en `z-index: 22` con `pointer-events: none` para no obstaculizar la interacción con tarjetas y celdas.
   - Cálculo vertical matemático suave (`transition: top 0.4s ease`):
     $$\text{top} = \text{tbody.offsetTop} + \left(\frac{\text{minutos\_transcurridos\_jornada}}{\text{minutos\_totales\_jornada}}\right) \times \text{tbody.offsetHeight}$$
   - Se actualiza cada 15 segundos y al redimensionar la ventana.
2. **Etiqueta Flotante con Estado de Próximo Evento**:
   - En el eje izquierdo: Píldora roja (`.timeline-live-time-pill`) con hora actual exacta (ej. `14:12`) y punto blanco pulsante (`@keyframes pulse-live-dot`).
   - Flotando sobre la cuadrícula: Badge dinámico (`.timeline-live-next-badge`) que identifica en tiempo real si existe una cita en curso, el tiempo restante o el tiempo previo al próximo evento programado.
3. **Mini-Mapa del Día (`.timeline-day-minimap`)**:
   - Situado sobre la matriz horaria, proyecta la jornada completa (`08:00 - 20:00`), un reloj digital sincronizado, sombreado del tiempo transcurrido (`.minimap-past-fill`), bloques de citas (`.minimap-event-block`) y marcador circular rojo pulsante (`.minimap-marker`).
   - Soporta navegación por clic: al pulsar en cualquier punto del mini-mapa, la grilla realiza un scroll suave automático hacia esa hora específica.
4. **Botón Snap-To-Now ("Ir a Ahora")**:
   - Disponible en el toolbar (`#btn-snap-now-toolbar`) y en el mini-mapa (`.btn-timeline-now`). Si el usuario está en otra fecha, regresa automáticamente al día de hoy y centra suavemente la pantalla sobre la línea de tiempo en vivo con un destello de confirmación (`.timeline-snap-flash`).
5. **Progreso Dinámico y Pulso de Anticipación**:
   - Las citas en curso proyectan en su base una barra de progreso animada verde esmeralda (`.apt-progress-bar`).
   - Las citas que comienzan en menos de 15 minutos despliegan un pulso visual perimetral (`.apt-imminent-pulse`).

### 6.8 Celdas de Días Adyacentes en Vista Mensual Grid (`.calendar-cell-other-month`)

Se erradican los bloques grises ciegos en la cuadrícula mensual:

1. **Identidad Visual Distintiva**:
   - Fondo con micro-trama punteada (`background-image: radial-gradient(#cbd5e1 0.75px, transparent 0.75px); background-size: 8px 8px; background-color: #f8fafc;`).
   - Número de día en gris atenuado (`.other-month-day-num`), badge con mes abreviado (`.other-month-badge`, ej. `oct`, `dic`) y borde punteado teal al hacer hover (`outline: 2px dashed #0d9488`).
2. **Operatividad Total**:
   - Visualización íntegra de citas con colores de estado.
   - Clic directo para agendar (`handleSlotClick`) precargando la fecha exacta.
   - Soporte total para Drag & Drop entre meses (`dropS`).
   - Navegación al día (`goDay`) mediante clic en el número de día.

### 6.9 Modal de Configuración Operativa Premium (`#modalAjustes` / `.modal-apertura-premium`)

1. **Estructura y Escala Visual**:
   - Estilo unificado de dos columnas (`zoom: 0.75`), cabecera con `.modal-top-bar`, `.icon-header-badge` y píldora descriptiva `.badge-pill-teal`.
2. **Columna Izquierda (Jornada y Horarios)**:
   - Tarjetas `.field-card` para horas de apertura y cierre.
   - Píldoras táctiles de días hábiles (`.btn-day-pill`) con micro-dot luminoso y badge reactivo de días activos (`#badgeDiasActivos`).
   - Interruptor reactivo para omitir horario de comida sin recarga de página.
3. **Columna Derecha (Intervalos y Días Inhábiles)**:
   - Selector dual de intervalo de atención (botones segmentados + slider interactivo).
   - Gestión visual de fechas inhábiles con tags ámbar (`.date-tag-amber`), selector de motivo (Feriado, Vacaciones, Mantenimiento) y aviso legal NOM-004.

### 6.10 Modal de Gestión de Citas y Reservas (`#modalCita` / `.modal-diamond`)

1. **Diseño de Dos Columnas Áureas (7 Cols Izquierda / 5 Cols Derecha)**:
   - Cabecera corporativa con fondo navy, borde teal de 2px y badge contextual de fecha/hora.
2. **Columna Izquierda (Ficha Clínica / Datos de Reserva)**:
   - Búsqueda predictiva con autocompletado y lupa teal (`#f_paciente`).
   - Selectores compactos para médico, sucursal, consultorio, motivo, estado y prioridad.
   - Selector de color de bloque (`#f_color`) integrado en tarjeta limpia.
   - Badge semántico para consultas pagadas en recepción (`#leyenda-cita-pagada`).
3. **Columna Derecha (Duración Estimada Táctil & Anticolisión)**:
   - **Badge de Duración**: `#lbl_slider_duracion_badge` refleja en tiempo real la duración calculada.
   - **Slider Táctil Continuo (`#slider_duracion_renta`)**: Rango de 15m a 240m con marcas inferiores y sincronización bidireccional (`window.onDuracionSliderChange`).
   - **Píldoras Segmentadas Rápidas (`#btn-group-duracion`)**: Opciones de 15m, 30m, 45m, 1h, 1h 30m, 2h, HASTA CIERRE y DÍA COMPLETO con estado activo amarillo avena suave (`.dur-avena-active`).
   - **Tarjeta de Bloqueo Horario (`#bloqueo-horario-avena`)**: Muestra con candado el rango exacto apartado (`#bloqueo-horario-rango`).
   - **Cuadrícula Anticolisión (`#slots-container`)**: Horarios disponibles filtrados en tiempo real para evitar solapamientos médicos o de espacios físicos.
4. **Footer de Acciones**:
   - Botón `Eliminar Cita` a la izquierda.
   - Botones `Cancelar`, `Cobrar en Recepción`, `Tomar Cita` (icono de verificación esmeralda) y `Guardar Cita` (botón primario teal) a la derecha.

---

## 7. Estándares UI Móviles del Directorio de Pacientes (`views/pacientes.pl`, `css/tabla_pacientes.css`)

1. **Supresión Absoluta del Hero Header en Modo Móvil (Imagen 2)**:
   - El encabezado superior azul (`<header id="pacientesHeroHeader" class="bg-medentia-gradient ...">`) con el título *"Directorio de Pacientes"* y el botón *"Agregar nuevo paciente"* queda estrictamente oculto en móvil mediante el selector `header#pacientesHeroHeader, #pacientesHeroHeader { display: none !important; }` anulando la especificidad de `header.bg-medentia-gradient`.
   - **Razón Arquitectónica**: Al estar en vista móvil, la barra de navegación inferior global (`utils/sub_bottom_nav.pl`) ya proporciona el botón central flotante (`+`) para el registro de nuevos pacientes, eliminando redundancia visual.
2. **Barra de Exportación Idéntica al Menú Inferior Flotante**:
   - Se erradica el borde grueso de píldora verde en el contenedor y los bordes circulares individuales de los botones.
   - En su lugar, el dock de exportación adopta el estilo del menú inferior flotante (`.sdm-main-bottom-nav`):
     - Fondo con tinte azul translúcido: `background: rgba(232, 243, 255, 0.96)`.
     - Desenfoque de cristal: `backdrop-filter: blur(15px)`.
     - Borde sutil de 1px: `border: 1px solid var(--md-teal-clinical, #19B7A5)`.
     - Esquinas ligeramente redondeadas: `border-radius: 5px`.
     - Altura compacta de `48px`, ancho de `220px a 280px` centrado.
     - Botones sin borde individual: `background: transparent; border: 1px solid transparent; color: #0A2A66; font-size: 1.25rem;` con hover suave (`transform: translateY(-2px)`).
3. **Erradicación de Solapamiento de Etiquetas (`::before`) en Tarjetas**:
   - Las pseudo-etiquetas de datos (`CONTACTO`, `F. NAC / SEXO`) utilizan de forma mandatoria `position: static !important; float: none !important; display: block !important; margin: 0 0 4px 0 !important;`.
   - Esto anula la colisión generada por `position: absolute` en resoluciones móviles, garantizando que la etiqueta quede ubicada limpia y ordenadamente arriba de los datos (teléfono, correo, fecha de nacimiento y sexo).
4. **Barra Inferior de Navegación Desacoplada en 2 Filas y Despeje Ampliado**:
   - **Fila 1 (Información de Registros)**: `.dataTables_info` se centra horizontalmente en una sola fila con tipografía nítida `0.72rem` (`#64748b`).
   - **Fila 2 (Paginador)**: `.dataTables_paginate` se ubica centrada inmediatamente abajo, con micro-botones de `28x28px`, borde suave y resaltado de página activa en turquesa corporativo (`#19b7a5`).
   - **Despeje Ampliado (Anti-Solapamiento FAB `+`)**: Se asigna `padding-bottom: 110px !important` a `#tablaPacientes_wrapper` y `margin-bottom: 120px !important` a los contenedores móviles para asegurar que el botón flotante central `+` del dock inferior flote sobre el área libre y nunca solape los controles de paginación.
5. **Optimización de Espacios y Densidad de Tarjetas**:
   - Se reduce el margen inferior entre tarjetas a solo `8px`.
   - Padding interno de celdas optimizado a `6px 12px`, suprimiendo huecos vacíos innecesarios.
   - Borde lateral izquierdo turquesa de `3.5px` (`var(--medentia-success, #19b7a5)`) para rápida jerarquía visual.

---

## 8. Estándares UI Móviles y Responsividad en Expediente Clínico (`views/render_expediente_clinico.pl`, `css/expediente_mobile.css`)

1. **Drawer de Navegación Lateral Móvil (Sidebar Drawer)**:
   - En pantallas táctiles (`< 992px`), el menú lateral de navegación se transforma en un **Drawer Flotante** anclado estrictamente a `position: fixed; top: 0; left: 0; bottom: 0; width: 280px; z-index: 1060;`.
   - Posee un backdrop/overlay semitransparente con desenfoque de cristal (`backdrop-filter: blur(4px); background: rgba(10, 42, 102, 0.45);`).
   - Se oculta de forma fluida (`transform: translateX(-100%)`) y se activa con la clase `.open` (`transform: translateX(0)`).
   - Se cierra automáticamente al pulsar fuera del panel, al interactuar con el botón de cierre (`<button class="btn-close">`) o al seleccionar cualquiera de las pestañas (`.sdm-tab-btn`).
2. **Hero Header Anti-Distorsión del Paciente**:
   - El contenedor azul superior (`.card-hero-paciente`) adapta su layout de horizontal a vertical en móviles (`flex-direction: column; align-items: center; text-align: center;`).
   - **Avatar Proporcional**: Se fija con `flex-shrink: 0; width: 72px; height: 72px; min-width: 72px; border-radius: 50%; object-fit: cover;` evitando aplastamientos o deformaciones elípticas.
   - **Tipografía Escalable**: El nombre del paciente escala a `1.25rem` con `word-break: break-word;` y las insignias (edad, sexo, tipo de sangre, estado) se ajustan con `flex-wrap: wrap; justify-content: center; gap: 4px;`.
3. **Erradicación de Doble Scroll Vertical**:
   - Se elimina la regla heredada de altura fija en `.sdm-main-content` y `#app-viewport`, fijando `height: auto !important; overflow-y: visible !important;` en móviles.
   - El scroll vertical recae de forma unificada y natural en el `window` / `body`, eliminando barras de scroll anidadas y desbordamientos indeseados.
4. **Priorización de Signos Vitales y KPIs Clínicos**:
   - En el Tab 1 (*Resumen Clínico*), las tarjetas somatométricas (Presión Arterial, Frecuencia Cardíaca, Temperatura, IMC, Glucosa) se despliegan en una cuadrícula compacta de 2 columnas (`grid-template-columns: repeat(2, 1fr)`), permitiendo al médico escanear los signos vitales de un vistazo sin necesidad de scroll horizontal.
5. **Gobernanza de Acciones Rápidas (Timeline)**:
   - En las tarjetas del historial de atenciones (Tab 10), los botones de acción (`Detalles`, `Receta`, `Consentimiento`, `Recibo`) se agrupan con `.flex-wrap` y borde redondeado tipo píldora (`rounded-pill px-3 py-1`).
   - El botón **Receta** se oculta si no hubo prescripción de fármacos y el botón **Consentimiento** se oculta si la atención no requirió dicho documento legal.

---

## 9. Estándares de Interacción del Menú Lateral y Acordeones (`utils/sub_sidebar.pl`, `css/sub_sidebar.css`, `js/sub_sidebar.js`)

1. **Alineación Total a la Izquierda y Cero Desfase (Erradicación de Cápsulas Flotantes)**:
   - En Desktop y Móvil, `.diamond-sidebar` se ancla estrictamente al margen izquierdo absoluto (`left: 0; top: 0; margin: 0 !important; border-radius: 0 !important; height: 100vh; position: sticky;`). Queda prohibido el uso de márgenes exteriores (`margin: 1rem`) o bordes redondeados en los 4 vértices que despeguen la barra de la pantalla o simulen islas flotantes que generen espacio muerto.
   - En modo expandido: ancho constante de `260px` con borde derecho sutil `1.5px solid rgba(25, 183, 165, 0.25)`.
   - En modo compacto (`.compact`): ancho constante de `68px` alineado al extremo izquierdo.
2. **Consistencia Visual y Erradicación de Desbordes en Modo Compacto (Desktop >= 992px)**:
   - **Cuadrícula Unificada de 42x42px**: Todos los elementos interactivos del menú colapsado (tanto botones de acordeón `.accordion-button` como enlaces directos y sub-enlaces `.sub-link`) comparten dimensiones idénticas: `width: 42px !important; height: 42px !important; margin: 3px auto !important; border-radius: 10px !important;`.
   - **Armonía Cromática en Estados Activos**: Se erradicó el bloque azul marino oscuro opaco `#0A2A66` que rompía la simetría. Los ítems activos se presentan bajo el estándar institucional: `background: rgba(25, 183, 165, 0.16); border: 1.5px solid var(--md-teal-clinical, #19B7A5); color: var(--md-blue-deep, #0A2A66);` con ícono teal `#19B7A5`.
   - **Simetría en Acordeones Desplegados**: Al abrirse un acordeón en modo compacto, el botón padre se mantiene como un recuadro de `42x42px` con fondo y borde teal suave (`border-left` grueso de 3px queda anulado), preservando la verticalidad pura de la columna.
   - **Cabecera Proporcional y Ergonómica**: `.sidebar-brand` aplica `padding: 12px 4px 8px 4px`, avatar `.avatar-diamond` de `38x38px` centrado y botón toggle de `34x34px`, garantizando que las iniciales no rocen ni se solapen con la barra superior.
   - **Contenedor Scrolleable con Flexbox**: `.diamond-sidebar` opera con `display: flex; flex-direction: column; overflow: hidden;` y el `.sidebar-menu` aplica `flex: 1; min-height: 0; overflow-y: auto; padding-bottom: 40px !important;`, previniendo que los últimos ítems (ej. ingresos, egresos) queden truncados por el marco de la pantalla.
3. **Rotación Coherente del Chevron en Acordeones**:
   - Cerrado (`.accordion-button.collapsed::after`): rota `0deg` apuntando hacia abajo suavemente.
   - Expandido (`.accordion-button:not(.collapsed)::after`): rota `180deg` hacia arriba mediante transición fluida `cubic-bezier(0.2, 0, 0, 1)`.
4. **Apertura Múltiple Independiente y Jerarquía Ergonómica**:
   - Se retiró el atributo `data-bs-parent="#accordionSidebar"` de todos los grupos colapsables (*Expediente*, *Diagnóstico*, *Finanzas*, *Administración*, *Ventas*), permitiendo que el usuario mantenga abiertas múltiples secciones simultáneamente sin canibalización involuntaria de menús.
   - **Precedencia Operativa de Finanzas**: Debido a su alta frecuencia de interacción en el día a día clínico (Caja, Corte de Caja, Recibos), la sección de **Finanzas** precede jerárquicamente a **Administración** en la estructura vertical del menú.
5. **Indicador de Hijo Activo (`.active-dot`)**:
   - Si una sección colapsable cerrada contiene la página en curso, se renderiza un micro-indicador luminoso turquesa (`.active-dot`) en la cabecera del acordeón, manteniendo la retroalimentación visual de la ubicación del usuario. Al desplegarse la sección, el punto se oculta automáticamente para dar protagonismo al `.sub-link.active`.
6. **Comportamiento Responsivo en Móvil y Tableta (`< 992px`)**:
   - **Drawer Completo**: La clase `.compact` queda estrictamente anulada en pantallas menores a 992px; el sidebar opera exclusivamente como un Drawer off-canvas completo de 260px con fondo blanco y borde derecho teal (`border-radius: 0 16px 16px 0 !important; z-index: 10500 !important;`).
   - **Touch Targets Estandarizados**: Botones de acordeón con `min-height: 44px;` y sub-enlaces con `min-height: 38px;` para navegación táctil sin fallos.
   - **Auto-cierre Táctil**: Al pulsar cualquier enlace o pestaña del menú en móvil/tableta, el drawer y su backdrop se cierran automáticamente para revelar el contenido sin requerir una pulsación manual en el botón de cierre o en el overlay.
7. **Tooltips Flotantes Dinámicos (`.sidebar-floating-tooltip`)**:
   - En lugar de flyouts invasivos, el sistema despliega un tooltip flotante anclado a `position: fixed` con fondo azul marino institucional translúcido (`rgba(10, 42, 102, 0.95)`), borde teal suave y sombra de elevación. Lee el atributo `data-sidebar-title` de avatares, toggles, botones de acordeón y sub-enlaces con posicionamiento vertical centrado a la derecha del ítem.

---

## 10. Estándares UI Móviles para Wizards Clínicos y Dock Inferior (`consulta_flow.css`, `sub_bottom_nav.pl`, `render_consultas_privado.pl`, `crud_paciente.pl`)

1. **Componente `.wizard-hero-header` (App-Bar Móvil No Invasiva)**:
   - **Desacoplamiento Estricto**: Todo formulario wizard clínico y administrativo de alta densidad debe utilizar `.wizard-hero-header` en sustitución del genérico `header.bg-medentia-gradient`.
   - **Erradicación de Elipses**: Los contenedores `.hero-icon-box` e íconos `.rounded-circle` mantienen forzado `flex-shrink: 0; width: 36px; height: 36px; max-width: fit-content !important;` en móvil, garantizando esferas perfectas sin estiramiento horizontal.
   - **Altura Compacta (~55px)**: El encabezado opera como una barra de aplicación móvil que no excede los 60px de altura, estructurando el ícono, título y chips de metadatos en una sola fila compacta, reservando más del 85% del viewport útil para el stepper y los campos clínicos.
2. **Dock Inferior Anclado al Fondo con Gobernanza RBAC y Simetría Canónica (`bottom_nav.css`, `utils/sub_bottom_nav.pl`)**:
   - **Single Source of Truth (`css/bottom_nav.css`)**: Centralización absoluta de las propiedades de la barra inferior anclada (`bottom: 0`, `left: 0`, `right: 0`, `width: 100%`, `height: calc(56px + env(safe-area-inset-bottom, 0px))`, `border-radius: 16px 16px 0 0`, `border-top: 1.5px solid var(--md-teal-clinical, #19B7A5)`, `background: rgba(232, 243, 255, 0.96)`, `backdrop-filter: blur(16px)`).
   - **Soporte Ergonómico Notch y Safe Area**: Soporte integrado para `env(safe-area-inset-bottom)` previniendo colisiones con el indicador gestual de inicio en iOS y Android.
   - **Arquitectura Simétrica de 5 Slots con FAB Elevado**: En todas las vistas e instancias del sistema, la barra presenta una estructura balanceada de 5 posiciones con el botón central de acción contextualmente elevado (`.dock-fab` de 48px, fondo turquesa `#00C4C4`, elevación `-12px`, esquinas redondeadas circulares).
   - **Coordinación Anti-Solapamiento con Menú Lateral**: Cuando el menú lateral izquierdo se abre en móvil (`body.sidebar-open`), la barra inferior desciende reactivamente (`transform: translateY(115%)`) para no obstruir los submenús del drawer.
   - **Segregación Estricta por Rol (RBAC)**:
     - **Rol Médico**: Acceso al FAB central y opciones de Consulta Médica (`bi-heart-pulse-fill`) en Expediente, Consulta, Agenda, Pacientes y Dashboard.
     - **Roles Administrativos / Recepción**: La opción de consulta médica se omite íntegramente por seguridad funcional; el FAB central se reconfigura hacia *Nueva Cita* (`bi-calendar-plus`), *Nuevo Paciente* (`bi-person-plus-fill`) o *Finanzas* (`bi-wallet2`).
     - **Rol Paciente**: Barra simétrica con *Inicio*, *Inbox*, FAB central *Agendar Cita* (`agendar_cita_paciente.pl`), *Mis Citas* e *Historial Clínico*.
   - **Resaltado Activo Homogéneo**: Los ítems regulares activos (`.main-tab-item.active`) proyectan un borde azul marino sutil (`1.5px solid #0A2A66`) con elevación de `-2px`, mientras el FAB activo (`.dock-fab.active`) resalta con borde blanco de `2.5px`, resplandor turquesa, escala `1.06` y elevación `-12px`.
3. **Hub de Consultas Responsivo**:
   - Las citas programadas e historial clínico implementan tarjetas flexibles (`flex-column flex-sm-row`) con micro-píldoras de estado y fecha/hora que previenen recortes de texto.
   - Touch target mínimo de 48px para los botones de acción en celulares y ancho adaptativo (`w-100 w-sm-auto`) respaldado por la utilidad `.w-sm-auto` (`width: auto !important;` en `>=576px`) en `css/sdm_mobile_standards.css` y `css/ospulso_master_v2.css`, erradicando desbordes del botón de acción fuera de la tarjeta.
   - **Gobernanza de Etiquetas en Modal de Gestión de Citas (`#modalCita`)**: Uso de etiquetas superiores canónicas `.form-label-compact` y controles compactos `.form-control-compact` / `.form-select` (38px de altura), erradicando colisiones y recortes de texto horizontal causados por `form-floating` en grids densos.
4. **Menú Lateral Móvil Compacto y Ergonómico (`css/sub_sidebar.css`, `utils/sub_sidebar.pl`)**:
   - **Anchura Ergonómica**: Limitado a `268px` (`max-width: 80vw`), reservando un 20% visible de backdrop para cierre ágil con un solo toque.
   - **Densidad Táctil Compacta**: Cabecera reducida a 56px de alto (`padding: 0.65rem 1rem`), avatar de 38px, ítems principales a 40px de altura (`padding: 8px 10px`) y sub-enlaces a 34px (`padding: 6px 10px`). Esto optimiza en un 40% el espacio vertical visible, reduciendo drásticamente la necesidad de scroll.
   - **Desacoplamiento de Stacking Context**: Eliminación de trampas de apilamiento en `.sdm-layout-wrapper` asegurando que el sidebar (`z-index: 10500`) y su overlay (`z-index: 10490`) siempre prevalezcan sobre la barra inferior.
   - **Ocultamiento Limpio**: En estado colapsado (`@media (max-width: 991px)`), `.diamond-sidebar` aplica `transform: translateX(-105%) !important; visibility: hidden !important; pointer-events: none !important; box-shadow: none !important;`, previniendo que bordes o sombras proyectadas asomen en el margen izquierdo del dispositivo.

---

## 11. Regla de Desuso y Prohibición Estricta de `utils/sub_footer.pl`

1. **Deprecación Estricta**: Queda terminantemente PROHIBIDO incluir o invocar el componente legacy `utils/sub_footer.pl` (`require '.../sub_footer.pl'` o `render_footer(...)`) en cualquier nuevo script `.pl` (vistas o endpoints), a menos que el usuario lo solicite de forma explícita.
2. **Sustitución Canónica**:
   - La navegación móvil contextualmente adaptada se delega de forma exclusiva a `utils/sub_bottom_nav.pl` invocando la subrutina `render_bottom_nav(...)`.
   - El cierre del documento HTML en las vistas debe realizarse de forma directa y limpia con `print "</body>\n</html>";` sin inyectar pies de página estáticos que colisionen o empujen innecesariamente la barra de navegación flotante.

---

## 12. Jerarquía Canónica Universal de Z-Index y Ciclo de Vida de Modales

1. **Jerarquía Z-Index Universal del Sistema (`css/ospulso_master_v2.css`)**:
   - Para erradicar solapamientos y trampas de apilamiento entre barras superiores fijas (`.sdm-navbar`, `sticky-top`), overlays laterales (`.sidebar-overlay`), modales, telones (`.modal-backdrop`) y alertas de confirmación, la escala oficial se define canónicamente:
     * **Alertas y Diálogos de Confirmación (`.swal2-container`, `Swal.fire`)**: `z-index: 110000 !important;` (Cota máxima del sistema para garantizar visibilidad sobre cualquier nivel de modales anidados)
     * **Modales Anidados de Sub-procesos (`#modalNuevaCot`, `#modalCotizaciones`)**: `z-index: 107000 - 108000 !important;`
     * **Desplegables / Autocomplete sobre Modales (`.ui-autocomplete`)**: `z-index: 106000 !important;` (Garantiza visibilidad sobre modales activos `105150` y diálogos `105160`)
     * **Modales y Diálogos Activos (`.modal`, `.modal.show`, `#expedienteModal`, `.dispatch-progress-modal`)**: `z-index: 105150 !important;` (Diálogos: `105160 !important;`)
     * **Telones de fondo (`.modal-backdrop`, `.modal-backdrop.show`, `.modal-backdrop.fade.show`)**: `z-index: 105000 !important;`
     * **Overlays de Menú Lateral Móvil (`.sidebar-overlay`)**: `z-index: 10400 !important;`
     * **Docks Inferiores y Navegación Flotante (`.bottom-bar-dock`, `.nav-dock`)**: `z-index: 1030 !important;`
     * **Cabeceras y Barras Superiores Fijas (`.sdm-navbar`, `.glass-navbar`, `nav.navbar.sticky-top`)**: `z-index: 1020 !important;`
2. **Motor Universal de Auto-Hoisting en el DOM (`utils/sub_header.pl`)**:
   - Todo diálogo modal (`.modal`) en cualquier vista del sistema queda blindado contra trampas de apilamiento (*CSS Stacking Context Traps* causadas por contenedores padres con `transform`, `filter`, `opacity`, `overflow` o clases de animación como `animate__animated animate__fadeIn`).
   - El script canónico en `utils/sub_header.pl` intercepta de manera reactiva en fase de captura (`document.addEventListener('show.bs.modal', ..., true)`) cualquier apertura de modal y lo reubica (*hoisting*) inmediatamente como hijo directo de `document.body` si aún no lo está, forzando `z-index: 105150 !important` al contenedor y `105160 !important` a `.modal-dialog`. Adicionalmente, realiza un barrido inicial en `DOMContentLoaded` para modales pre-renderizados.
   - Esta solución omnipotente garantiza que NINGÚN modal quede atrapado detrás del `sub_header.pl` (`z-index: 1020`) ni detrás del backdrop (`z-index: 105000`).
3. **Mecanismo Seguro de Cierre y Limpieza de Telón (Backdrop)**:
   - Todo modal dinámico que ejecute procesos asíncronos o por lotes debe proveer cierre multi-vía visible (botón X en cabecera y botón de acción en pie).
   - El desmonte debe limpiar exhaustivamente los telones huérfanos (`.modal-backdrop`) y remover las clases residuales `modal-open` del `<body>`, asegurando que el scroll de la interfaz nunca quede bloqueado tras la finalización de un proceso.
4. **Caso Canónico: Blindaje del Modal de Expediente y Cotizaciones (`views/pacientes.pl`)**:
   - El diálogo `#expedienteModal` se renderiza de forma estricta con posterioridad al cierre de layout mediante `utils::sub_sidebar::render_sidebar_footer()`, erradicando subordinaciones al stacking context del panel lateral o del grid de datos.
   - Su cota de apilamiento se fija en `z-index: 105100 !important;`, garantizando su elevación sobre el telón general de 105000.
   - Al interactuar con el sub-modal `#modalCotizaciones` (`z-index: 107000`), las alertas de SweetAlert2 (`Swal.fire` para "¿Eliminar cotización?") operan en `z-index: 110000 !important;`, manteniéndose siempre visibles en primer plano.

---

## 13. Estándar Universal de Jerarquía Visual en Capas para DataTables y Paneles Financieros

Para garantizar una experiencia de usuario corporativa, limpia y de alto valor estético en paneles analíticos y tablas DataTables:

1. **Patrón Cromático Mandante (Azul Marino + Blanco Clínico + Bordes Teal)**:
   - **Superficie de Tarjeta**: Fondo blanco clínico puro (`background: #FFFFFF`), sin gradientes 3D ni auras difusas residuales (`card-medentia-aura` o `.bento-card` quedan totalmente proscritas).
   - **Borde Perimetral Estándar**: Trazo sólido y sutil en Teal clínico institucional: `border: 1.5px solid var(--md-teal-clinical, #19B7A5) !important;`.
   - **Sombra Multicapa**: Elevación suave no invasiva: `box-shadow: 0 4px 15px rgba(10, 42, 102, 0.05);`.
   - **Espaciado y Esquinas**: Bordes redondeados consistentes (`rounded-4`) con padding responsive simétrico (`p-3 p-md-4`).

2. **Anatomía Canónica de Cabecera de Tabla**:
   - Todo contenedor de tabla DataTables (`#dtIngresosPrivados`, `#dtIngresosMunicipio`, `#tablaGastos`) debe incorporar una cabecera flex homogénea estructurada en dos bloques:
     * **Bloque Izquierdo (Identidad y Contexto)**:
       - *Cápsula Circular de Ícono (38x38 px)*: Círculo con fondo translúcido al 10% del color temático (Verde para ingresos privados, Cyan para convenios institucionales, Rojo para egresos/gastos).
       - *Título Jerárquico*: `font-size: 1.15rem`, `font-weight: 700`, tipografía `Plus Jakarta Sans`, color Azul Marino Profundo (`var(--md-blue-deep, #0A2A66)`).
       - *Subtítulo Descriptivo*: `font-size: 0.82rem`, color `#64748B`, explicando el alcance de los registros en el periodo.
     * **Bloque Derecho (Badge Temático Píldora)**:
       - Badge discreto en cápsula (`rounded-pill px-3 py-1 fw-semibold small`) que identifica la naturaleza del flujo contable (*Efectivo / Ventanilla*, *Convenio Institucional*, *Egresos / Salidas*).

3. **Botonería de Control y Filtrado**:
   - Botones de acción secundaria o filtros (ej. "Filtrar") utilizan Azul Marino institucional sólido (`background: var(--md-blue-deep, #0A2A66); color: #FFFFFF; border-radius: 50rem;`) erradicando la clase heredada `btn-aura-save`.
   - Botones de acción primaria (ej. "Registrar Gasto") utilizan Teal clínico (`background: var(--md-teal-clinical, #19B7A5); color: #FFFFFF; border-radius: 50rem;`).

4. **Principio de No Redundancia y Descarte de Vistas Huérfanas**:
   - Las vistas de datos no deben duplicar listados que se operan con mayor eficiencia en otros módulos.
   - La cobranza y saldos de pacientes pertenecen al punto de atención clínico (**Expediente del Paciente** en `views/pacientes.pl`); los paneles de finanzas muestran indicadores macro ejecutivos sin necesidad de arrastrar tablas secundarias desconectadas del flujo de trabajo diario.

---

## 14. Estándar Bento Grid de Cero Scroll para Modales Ejecutivos (`expedienteModal`, `tabla_pacientes.css`, `pacientes_spa.js`)

1. **Arquitectura Cero-Scroll Vertical**:
   - Todo modal de consulta rápida o resumen clínico (ej. `#expedienteModal` en `views/pacientes.pl`) debe estructurarse para desplegar su contenido completo dentro de una altura máxima de 320px en móvil y 460px en escritorio, erradicando por completo el scroll vertical del viewport.
   - Se elimina el `.modal-footer` redundante cuando la cabecera ya integra botón de cierre accesible (`.btn-close`), ahorrando entre 45px y 55px de espacio vertical crítico.
2. **Distribución Adaptable de KPIs Financieros**:
   - **En Escritorio (`>= 992px`)**: Grid simétrico 2x2 (`col-6`) en la columna izquierda, con tarjetas acrílicas de 46px de altura, etiquetas en `0.58rem` y cifras en `1.05rem`.
   - **En Móvil (`< 768px`)**: Los 4 indicadores (Cargos, Abonos, Saldo, Cotizaciones) se transforman automáticamente a 1 sola fila horizontal de 4 columnas (`col-3 col-lg-6`) de 38px de altura, ahorrando más de 90px de scroll vertical.
3. **Botonera Bento Grid Compacta**:
   - 8 accesos directos estructurados en matriz 4x2 (`.bento-action-btn-compact`), con altura máxima de 46px en desktop y 42px en móvil, iconografía vectorial de 1.15rem y etiquetas condensadas en `0.52rem` / `0.46rem`.
4. **Historial de Consultas y Empty State Lineal**:
   - El estado vacío de citas se compacta a un cintillo horizontal de 1 sola fila (`.empty-consultas-compact`, 36px) con icono alineado (`bi-clipboard2-x`), reemplazando tarjetas sobredimensionadas con paddings heredados de `p-5`.

---

## 15. Estándar Editorial de Impresión Hospitalaria y Visor de Vista Previa Modal (2 Páginas Carta)

Para erradicar la degradación visual provocada por imprimir directamente la interfaz gráfica del navegador (`window.print()` ciego sobre pantallas web):

1. **Visor de Previsualización Interactivo (`.preview-paper-stage`)**:
   - Todo módulo con capacidad de emitir informes o actas ejecutivas (ej. `views/resumen_ejecutivo.pl`) debe anteponer un modal de previsualización antes de disparar la impresora.
   - El modal despliega un fondo gris pizarra oscuro (`background-color: #525659; min-height: 80vh;`) sobre el cual se montan las hojas físicas de papel (`.report-sheet`) con fondo blanco, sombra de elevación (`box-shadow: 0 10px 30px rgba(0, 0, 0, 0.4)`), borde sutil y dimensiones estándar Carta (8.5in x 11in, `816px` de ancho en pantalla).
   - Permite al directivo auditar cifras, firmas y saltos de página con total fidelidad previa.

2. **Aislamiento Inmune Total en `@media print`**:
   - Queda estrictamente PROHIBIDO imprimir elementos de interfaz gráfica (barras de navegación, docks inferiores fijos, menús laterales, toolbars, breadcrumbs, botones o telones de modales).
   - Se aplica la técnica de aislamiento por visibilidad:
     ```css
     @media print {
         body * { visibility: hidden !important; }
         #reporteImpresionOficial, #reporteImpresionOficial * { visibility: visible !important; }
         #reporteImpresionOficial {
             position: absolute !important;
             left: 0 !important; top: 0 !important;
             width: 100% !important; margin: 0 !important; padding: 0 !important;
         }
         .diamond-sidebar, .sdm-main-bottom-nav, .bottom-nav, .btn, .no-print {
             display: none !important;
         }
     }
     ```
   - Esto erradica de raíz que componentes con `position: fixed` (como el dock móvil `.sdm-main-bottom-nav`) se repitan flotando como cabeceras indeseadas en cada página impresa.

3. **Arquitectura Rígida de 2 Páginas Carta (Anti-Desbordes)**:
   - **Hoja 1 (`.report-page-1`)**: Alberga el membrete formal, dictamen de validez, KPIs macro, desglose cronológico de recaudación, control de medios de pago (arqueo de caja) y distribución departamental. Aplica `page-break-after: always !important; break-after: page !important;` y pie con foliado *"Página 1 de 2"*.
   - **Hoja 2 (`.report-page-2`)**: Alberga el sub-membrete de continuidad, la matriz 2x2 de los 4 Ejes Estratégicos con sus acciones de decisión, la leyenda de certificación forense de integridad contable y el bloque formal de 3 firmas (*Caja/Finanzas*, *Dirección General / Médico Titular*, *Auditoría Suite OSPulso*). Aplica `page-break-after: avoid !important; break-after: avoid !important;` y pie con foliado *"Página 2 de 2"*, impidiendo la generación de hojas huérfanas en blanco.
   - **Preservación Cromática Obligatoria**: Integración de `-webkit-print-color-adjust: exact !important; print-color-adjust: exact !important;` en badges, tablas y barras de progreso.

---

## 16. Estándar de Documentos Clínicos Imprimibles Autónomos (`.doc-card` / `api/imprimir_*_api.pl`)

Para la emisión de reportes clínicos y operacionales autónomos (ej. `api/imprimir_reporte_agenda_api.pl`, `api/imprimir_consentimiento_api.pl`, `api/imprimir_receta_api.pl`):

1. **Apertura Desacoplada y Ventana Dedicada**:
   - Todo botón de exportación a impresión en módulos SPA (Agenda, Recetas, Consentimientos) abre un endpoint CGI autónomo en una pestaña nueva (`window.open(url, '_blank')`).
   - Se prohíbe terminantemente la invocación directa de `window.print()` sobre la pantalla activa del usuario, ya que captura barras de navegación, botones y viewports reducidos.
2. **Tarjeta de Documento `.doc-card` y Control de Márgenes**:
   - En pantalla, el documento se monta centrado sobre fondo slate suave (`#f1f5f9`), contenido en `.doc-card` (`max-width: 980px; border-radius: 18px; border: 1.5px solid #0A2A66; box-shadow: 0 15px 35px rgba(10, 42, 102, 0.08); padding: 2.5rem; background: #ffffff;`).
   - En impresión (`@media print`), la tarjeta remueve márgenes, bordes y sombras (`border: none !important; box-shadow: none !important; padding: 0 !important; max-width: 100% !important;`), ajustándose automáticamente a las dimensiones `@page { size: letter portrait; margin: 10mm 12mm; }`.
3. **Barra de Acciones Flotante `.no-print`**:
   - Encabezando la vista se coloca una barra de utilidades `.no-print` con el botón primario `[Imprimir Reporte]` (`window.print()`) y el botón secundario `[Cerrar]` (`window.close()`).
4. **Logotipos Institucionales en Base64 Data URI**:
   - Para eliminar fallos HTTP 403 Forbidden derivados de directivas de Apache en carpetas protegidas como `dat/`, el servidor lee el archivo gráfico directamente de disco (`dat/logos/logo_<CLUES>.jpg` o `img/logos/`) y lo codifica en Base64 inline (`data:image/jpeg;base64,...`) dentro del HTML.
5. **Avisos Legales y Bloque de Firmas**:
   - En la parte inferior se incluye la cláusula de Secreto Médico y Confidencialidad NOM-004-SSA3-2012 y la línea formal centrada con la leyenda mandante: *"Nombre y Firma de Autorización"* y el cargo responsable (*Coordinación Médica / Recepción*).

---

## 8. Landing Page y Suite Metodológica 5S (`index.html`)

### 8.1. Principio de Separación Estricta (CSS y JavaScript)
Conforme a las directrices de `AGENTS.md`, la página principal `index.html` opera bajo desacoplamiento absoluto de presentación y comportamiento:
1. **Cero bloques `<style>` en HTML**: Todas las clases (`.icon-5s`, `.card-5s`, `.trust-banner`, `.step-circle`, `.showcase-wrapper`, `.scroll-reveal`, `.footer-glass`) residen centralizadas en `css/ospulso_master.css`.
2. **Cero scripts embebidos**: La lógica de interacción (menú drawer responsivo, calculadora gamificada de retorno de inversión y `IntersectionObserver` de scroll reveal) reside en `js/indexLogic.js`.
3. **Respaldo de Versión Canónica**: Antes de cualquier refactorización profunda, se preserva el snapshot histórico (ej. `index_old_oct2026.html`).
4. **Cumplimiento Móvil Nativo**: Se incluye `css/sdm_mobile_standards.css` para unificar el viewport táctil y los touch targets en dispositivos móviles.

### 8.2. Gobernanza de Contraste Visual y Clases Mandantes
Para garantizar accesibilidad universal (WCAG 2.1 AA/AAA) y consistencia editorial:
1. **Contraste de Tipografía Secundaria**: Sustitución de `.text-muted` o `.text-secondary` genéricos por `.text-secondary-clinical` (`#334e68`), elevando el contraste de 3.2:1 a 7.4:1 sobre fondos claros.
2. **Iconografía de Alto Contraste**: 
   - En componentes numéricos (`.icon-5s`), texto azul profundo (`#0A2A66`) sobre fondo blanco con borde teal (`#19B7A5`) para contraste > 12:1.
   - En listas de verificación, reemplazo de `.text-info` cyan por `.text-teal-clinical` (`#0f766e`) y `.text-success` médico.
   - En el Trust Banner (`.trust-logo`), opacidad de 0.9 y texto `#1e293b` con íconos teal accesibles.
3. **Reutilización de Componentes Mandantes**:
   - Sustitución de contenedores ad-hoc por `.icon-container-acrylic` del sistema Diamond.
   - Eliminación total de estilos en línea (`style="..."`), sustituidos por utilidades semánticas (`.brand-tagline`, `.footer-brand-title`, `.footer-brand-sub`, `.footer-info-block`, `.footer-nav-link`, `.footer-copyright`, `.card-notice-note`, `.modal-footer-nav`).
4. **Showcase Visual de Plataforma (Carrusel Interactivo de 5 Vistas Homologadas)**:
   - Implementación del carrusel interactivo `.showcase-wrapper` con navegación por pills superiores (`.showcase-indicators`), controles flotantes ergonómicos y tarjetas de pie descriptivas (`.showcase-caption-card`). Todas las diapositivas comparten la misma paleta de color clínico claro (*Light Mode / Clinical Serenity*):
     - **1a. Tablero Financiero** (`img/showcase-tablero-financiero.png`): Control de ingresos en caja, métricas de recuperación y flujo operativo en tiempo real.
     - **2a. Agenda Semanal** (`img/showcase-agenda-semanal.png`): Reporte interactivo con búsqueda predictiva instantánea por paciente, ordenamiento dinámico multidireccional por columnas, trazabilidad de estados de atención, acciones de edición rápida y exportación ejecutiva directa a Excel, PDF, portapapeles o impresión; respetando el principio de anonimización NOM-004 e HIPAA.
     - **3a. Odontograma** (`img/showcase-odontograma.png`): Refactorizado en tonos clínicos claros (#F8FBFF, azul marino y teal), con mapeo anatómico 3D, selector radial y estandarización visual.
     - **4a. Vista detalle** (`img/showcase-vista-detalle.png`): Refactorizado en tema claro clínico, con exploración sagital en porcelana HD, categorización de patologías y presupuesto instantáneo.
     - **5a. Visor DICOM** (`img/showcase-visor-dicom.png`): Visualizador radiológico avanzado integrado al expediente clínico con reconstrucción tridimensional craneofacial, ajuste de calibradores milimétricos, paleta clara clínica (#F8FBFF y teal) y anonimización rigurosa de datos del paciente conforme a NOM-004 e HIPAA.
5. **Iconografía Holográfica 3D de Módulos del Ecosistema (`img/holo/`)**:
   - Refactorización de las ilustraciones de los 9 módulos de la plataforma para garantizar máxima legibilidad, identidad cohesiva y fusión perfecta con el fondo de las tarjetas (altura 120px, `.holo-module-img`):
     - **Agenda Inteligente** (`img/holo/agenda.png`): Bloque de cristal translúcido biselado con calendario digital 3D, cuadrícula de citas, reloj clínico e iluminación perimetral en neón cyan/teal.
     - **Expediente Clínico 5.0** (`img/holo/expediente.png`): Bloque de cristal biselado con carpeta médica / portapapeles 3D, cruz clínica, monitor de pulso ECG y rótulo de alta legibilidad *"EXPEDIENTE CLÍNICO"*.
     - **Caja Inteligente** (`img/holo/caja.png`): Bloque de cristal biselado con terminal de cobro digital inteligente / caja registradora POS 3D, ranura de tarjeta, teclado numérico, símbolo monetario y rótulo *"CAJA Y FINANZAS"*.
     - **Catálogos Maestros** (`img/holo/catalogos.png`): Bloque de cristal con servidores de base de datos cilíndricos, engranes clínicos, árbol de catálogos CIE-10/servicios y rótulo *"CATÁLOGOS"*.
     - **Visor Radiológico** (`img/holo/visor_radiologico.png`): Bloque de cristal con radiografía ósea digital en neón cyan, calibradores y retículas milimétricas DICOM, y rótulo *"VISOR DICOM"*.
     - **Auditoría y Trazabilidad** (`img/holo/auditoria.png`): Bloque de cristal con escáner biométrico de huella digital, escudo de candado criptográfico, cronología de accesos y rótulo *"AUDITORÍA Y TRAZABILIDAD"*.
     - **Portal del Paciente** (`img/holo/portal_paciente.png`): Bloque de cristal con credencial médica digital, escudo clínico verificado, lista de servicios (citas, laboratorio, recetas) y rótulo *"PORTAL DEL PACIENTE"*.
     - **Mensajería Integrada** (`img/holo/mensajeria.png`): Bloque de cristal con sobre de correo clínico flotante, pulso ECG interno, checkmark de entrega garantizada y rótulo *"MENSAJERÍA INTEGRADA"*.
     - **Alertas WhatsApp** (`img/holo/whatsapp.png`): Bloque de cristal con isotipo de globo conversacional WhatsApp, campana médica de notificación en neón esmeralda y rótulo *"ALERTAS WHATSAPP"*.
   - **Técnica de Difuminado Radial al Blanco (Seamless Card Blending)**: Las 9 imágenes aplican un algoritmo de fundido radial (`smoothstep` entre radio 370px y 485px, más margen perimetral) que degrada matemáticamente cualquier tinte de fondo hacia blanco puro (`#FFFFFF`) en los bordes, eliminando bordes duros y fusionando cada imagen de forma invisible con el fondo de las tarjetas `.holo-card`.
   - **Homologación**: Mismo tamaño (1024x1024), misma perspectiva frontal/isométrica suave, idéntico acabado en cristal acrílico con reflejos de estudio y supresión de elementos satelitales diminutos.
6. **Arquitectura del Menú Principal y Botones de Cabecera (`index.html`, `css/ospulso_master.css`)**:
   - **Distribución Horizontal Unificada (Single Row Navigation)**: El encabezado opera con `.container-fluid.max-w-1400`, garantizando que en resoluciones de escritorio (1280px, 1440px y superiores) los 5 enlaces (`Filosofía 5S`, `Interfaz`, `Ecosistema`, `Migración`, `Planes`) y los botones de acción convivan en una sola fila sin forzar quiebres de línea.
   - **Supresión de Quiebres de Texto (`white-space: nowrap`)**: Se aplica `white-space: nowrap !important;` tanto a los enlaces (`.navbar .menu a`) como a los botones de sesión y acceso, erradicando que términos compuestos como *"Filosofía 5S"* o *"Iniciar Sesión"* se partan en dos renglones.
   - **Dimensionamiento Ergonómico y Compacto de Botones**:
     - `.btn-nav-login`: Botón translúcido suave con borde tenue, tipografía `0.825rem`, padding `0.35rem 0.95rem` y esquinas redondeadas completas (`rounded-pill`).
     - `.btn-nav-cta`: Botón degradado en teal médico (#19B7A5 a #0d9488), tipografía `0.825rem`, padding `0.35rem 1.05rem` y sombra sutil sin sobrecargar visualmente el cuadrante superior derecho.
   - **Gobernanza Tipográfica Antidistorsión**:
     - Carga canónica de Google Fonts (`Outfit` para titulares/menú y `Plus Jakarta Sans` para lectura/subtítulos) mediante `<link rel="preconnect">` y `@import` unificado.
     - Integración de `-webkit-font-smoothing: antialiased; -moz-osx-font-smoothing: grayscale; text-rendering: optimizeLegibility;` para un renderizado ultra-nítido, eliminando aberraciones, engrosamientos artificiales o deformaciones de fuentes del sistema.

### 8.3. Estándares PWA Standalone Fullscreen, Safe Areas y Adaptabilidad a Smartphones
Para que la plataforma se renderice en dispositivos móviles con la apariencia de una **aplicación nativa instalada** (sin barras del navegador, aprovechando toda la altura de la pantalla y respetando la barra de estado del sistema):

1. **Manifiesto de Aplicación PWA (`manifest.json` y `favicon/site.webmanifest`)**:
   - Declaración de `"display": "standalone"` para eliminar la barra de URL y botones de navegación web, manteniendo la barra de estado nativa (batería, reloj) para máxima seriedad profesional.
   - Parámetros de color unificados (`"background_color": "#0A2A66"`, `"theme_color": "#0A2A66"`) que eliminan parpadeos blancos durante el arranque.
   - Rutas relativas (`"start_url": "./index.html"`, `"scope": "./"`) para compatibilidad universal en localhost, dominios de producción y subdirectorios.
   - Catálogo de íconos de alta resolución (192x192, 512x512 maskable/any, 180x180 apple-touch, SVG vectorial).

2. **Metadatos en `<head>` (`index.html`)**:
   - `viewport-fit=cover`: Permite que los fondos y colores fluyan detrás de muescas (notch), islas dinámicas y barras de gestos de Android e iOS.
   - Control de barra de estado en Safari iOS: `<meta name="apple-mobile-web-app-capable" content="yes">`, `<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">`, `<meta name="apple-mobile-web-app-title" content="OsPulso">`.
   - Soporte Android: `<meta name="mobile-web-app-capable" content="yes">`, `<meta name="theme-color" content="#0A2A66">`.

3. **Arquitectura CSS para Áreas Seguras (Safe Areas) y Densidad Móvil (`css/sdm_mobile_standards.css`)**:
   - `touch-action: pan-y;` y `-webkit-overflow-scrolling: touch;`: Desplazamiento táctil vertical fluido en smartphones sin intercepciones ni congelamiento de gestos.
   - `-webkit-text-size-adjust: 100%;`: Evita que teléfonos con fuentes aumentadas por accesibilidad descuadren los layouts.
   - Padding dinámico mediante variables de entorno `env(safe-area-inset-top)` y `env(safe-area-inset-bottom)` en el encabezado `.glass-navbar`, el drawer `.mobile-sidebar` y el stack flotante de acciones `.floating-actions-stack`.
   - **Desactivación de Sticky Bar Redundante (`.mobile-sticky-cta`)**:
     - Se eliminó la barra inferior fija en móvil por redundancia funcional con el botón de WhatsApp (ambos invocaban el mismo CTA de agendar/chatear) y por canibalizar ~65px de espacio vertical que tapaba los botones principales de la tarjeta Hero.
   - **Stack Flotante Ergonómico (FAB Stack)**:
     - Ubicado en la esquina inferior derecha con `z-index: 9999` y respetando `safe-area-inset-bottom` y `safe-area-inset-right`.
     - **Botón Back to Top (`.btn-back-to-top`)**: Ubicado verticalmente **justo arriba** del botón de WhatsApp, circular (42px) en azul marino OsPulso acrílico con icono chevron y comportamiento smooth scroll a `#inicio`.
     - **Botón WhatsApp (`.btn-whatsapp-global`)**: Ubicado en la base del stack (50px), verde esmeralda oficial con sombra suave.
   - **Hero Welcome Card Premium con Padding Mínimo Lateral**:
     - Utiliza `.container-mobile-flush` con márgenes laterales de 6px para aprovechar al máximo el ancho de pantalla.
     - `.hero-glass-card`: Padding mínimo lateral optimizado (`1.25rem 0.85rem`) y esquinas satinadas de `1.35rem`.
     - Tipografía fluida calibrada (`.hero-title-responsive`: `clamp(1.42rem, 5.8vw, 1.85rem)`, `.hero-subtitle-responsive`: `clamp(0.85rem, 3.4vw, 0.96rem)`), garantizando que todo el mensaje de bienvenida y sus 2 botones de acción quepan 100% visibles "above the fold" en cualquier smartphone moderno (360px a 430px).

4. **Soporte Offline y Service Worker (`sw.js`)**:
   - Registro en `index.html` de `sw.js` con precaché de recursos estáticos críticos (HTML, CSS, íconos y manifiesto) bajo estrategia Stale-While-Revalidate, permitiendo la instalación directa como PWA nativa y disponibilidad ante intermitencias de red.



---

## 9. Homologación Multi-Tier Global del Expediente Clínico (`views/render_expediente_clinico.pl`, `css/expediente_completo.css`, `api/consentimientos_api.pl`)

1. **Integración sin Duplicidad de Tier 1 (`#mainPatientHeader.two-tier-attached`)**:
   - `swTab()` y el arranque inicial sincronizan `MULTI_TIER_TABS` (`tab1`, `tab2`, `tab3`, `tab5`, `tab6`, `tab7`, `tab10`, `tab11`, `tab13`), aplicando `.two-tier-attached` sobre `#mainPatientHeader` y `.mt-attached` sobre `#expTabsContainer` para compactar la cabecera del paciente (`Nombre`, `CURP`, `Edad`, `Sexo`) como **Tier 1** fusionado al shell de cada destino sin alterar `#tab8`, `#tab9` ni `#tab12`.
2. **Sistema CSS Compartido `.exp-mt-*` (`css/expediente_completo.css`)**:
   - **Tier 2 (`.exp-mt-tier2`)**: Subtítulo institucional, icono contextual, badges de estado/normativa y acciones prioritarias (`.exp-btn-tier-primary` / `.exp-btn-tier-secondary`) condicionadas por UI-RBAC.
   - **Tier 3 (`.exp-mt-tier3`)**: Píldoras interactivas con contadores y filtrado en vivo (`.exp-mt-pills` / `.exp-mt-filter-pill`) más buscador en píldora (`.exp-mt-search-pill`) en todos los destinos homologados (`Resumen`, `Ficha de Identificación`, `Consultas`, `Consentimientos Legales`, `Archivos`, `Odontograma`, `Imagenología`, `3.1 Finanzas`, `3.2 Inbox`).
3. **DataTables Homologadas, Exportación y Píldoras WCAG AA**:
   - `#tablaConsentimientosHub` (`#tab11`), `#tablaArchivosBoveda` (`#tab13`), `#tablaOdontoHub` (`#tab6`), `#tablaEstudiosRX` (`#tab7`) y `#tablaMovimientosExp` (`#tab1`) comparten la tipografía `.exp-mt-table-diamond` (`'Inter'`, `thead th` `0.75rem`/`500`, `tbody td` `0.8125rem`/`400`), barra de exportación `.exp-mt-export-bar` (icon-only circular en móvil) y footer en 2 filas (`.exp-dt-footer`).
   - Las píldoras de estado/categoría (`.exp-pill-badge`) y acciones por fila (`.exp-action-pill`: `is-view`, `is-edit`, `is-toggle`, `is-delete`) están encapsuladas bajo `.exp-mt-sec` con contraste WCAG AA homogéneo.
   - En `#tab13` (*Archivos & Bóveda Clínica*), la carga múltiple (`<= 10 MB` por archivo) y el borrado de `"Otros archivos"` son exclusivos del rol **`Medico`** tanto en UI-RBAC como en `api/archivos_paciente_api.pl`.
4. **Blindaje RBAC Híbrido y Seguridad Perl/JS**:
   - `views/render_expediente_clinico.pl` evalúa capacidades UI-RBAC mediante `utils::permisos_utils::tiene_permiso_modulo` (5 parámetros) en `pacientes` y `finanzas`, usando atributos `data-*` y bloques JS aislados `print <<'JS';` (incluyendo la lectura de mensajes de `#tab5` sin comillas escapadas en `onclick`).
   - `api/consentimientos_api.pl` exige API-RBAC híbrido en `list/get` (`R`), `save` (`C`), `marcar_uso` (`U`) y `delete` (`D`, restringido a `Medico`, `Administrador Organizacion` y `Soporte`).


---

## 10. Visor Documental Two-Tier — Receta Médica Digital (`api/imprimir_receta_api.pl`, `css/receta_medica_digital.css`, `utils/org_branding_utils.pl`)

1. **Cabecera Sticky Two-Tier (`.receta-mt-shell.no-print`)**:
   - **Tier 1 (`.receta-mt-tier1`, Navy Medentia Gradient)**: Botón de retorno dinámico al invocador y ancla exactos (`return_url` saneado vía `utils::org_branding_utils::sanear_return_url`, ej. `#tab10`, `#tab13`, `#step-panel-2`), identidad de receta + folio + datos del paciente y acciones primarias (**Enviar por Correo**, **WhatsApp**, **Imprimir / PDF**).
   - **Tier 2 (`.receta-mt-tier2`, Crystal White)**: Píldoras de cumplimiento (`NOM-004 · NOM-072 · COFEPRIS`), vigencia / modo vista previa, conteo de fármacos, médico prescriptor, controles de Zoom (`- / 100% / + / 1:1`) y copiado rápido del enlace QR oficial (`ospulso.com`).
2. **Cero Hardcodes y Single Source of Truth (`utils/org_branding_utils.pl`)**:
   - Toda identidad institucional (nombre comercial, razón social, RFC, CLUES, domicilio compuesto, teléfono, correo, logo, tipo de organización) y médica (nombre sin doble `Dr(a).`, cédula, especialidad, firma) se resuelve dinámicamente desde `dat/negocios.dat`, `dat/negocios_config.dat`, `dat/usuarios.dat` y `dat/especialidades.dat`.
   - Campos clínicos vacíos muestran estado real (`Sin registro` / `No solicitados` / `NKDA`), prohibiendo texto demo inventado.
3. **Envío Real por Correo (`accion=send_email`) y Vista Previa Viva del Wizard**:
   - Modal Bootstrap `#modalEnviarRecetaCorreo` precargado con el correo del paciente (`pacientes.dat`), despacho real vía `MIME::Lite` con bitácora en `dat/historial_correos.dat` y fallback `mailto:` si SMTP no está disponible en entorno local.
   - `SOAPReactiveEngine.abrirModalRecetaPreview()` envía el borrador vivo del wizard por `POST` (`preview=1`) junto con `return_url` al paso exacto (`#step-panel-N`).


---

## 11. Sistema CSS Unificado de Visores Documentales Two-Tier (`css/documentos_clinicos_print.css`)

- Homologa la cabecera sticky Two-Tier (`.doc-mt-shell.no-print` → `.doc-mt-tier1` + `.doc-mt-tier2`), membrete organizacional (`.doc-org-header`), tarjetas Bento/Carta, recibo de consultorio (`.ticket-wrapper`), reglas `@media print` y tarjeta aislada del Validador Público QR (`.qr-public-card`) eliminando bloques `<style>` inline de los scripts `.pl`.
- **Regla Universal WYSIWYG y Paginación Inteligente (`js/doc_wysiwyg_pdf.js`):**
  - Todo envío por correo electrónico o WhatsApp desde un visor documental mantiene fidelidad 1:1 entre la vista en pantalla, el cuerpo HTML enviado y el archivo PDF adjunto generado en Hoja Carta (`215.9 × 279.4 mm`) mediante `OSpulsoWysiwygPdf.buildLetterPdf(...)`.
  - **Modo `single-page-letter` (Recibo de Consultorio `api/imprimir_recibo_caja_consultorio.pl`)**: ajusta el nivel de zoom automáticamente para encajar el comprobante centrado en **1 sola hoja Carta exacta**, tanto para descarga/envío WhatsApp como para el PDF adjunto al correo.
  - **Modo `smart-letter` (Consentimiento `api/imprimir_consentimiento_api.pl`, Receta `api/imprimir_receta_api.pl` y documentos clínicos extensos)**: genera tantas hojas Carta como el contenido requiera según líneas estándar (~45 líneas/hoja), pero si una página secundaria final ocupa **menos del 15% de la altura útil de una hoja Carta (`orphanThreshold: 0.15`)**, ajusta proporcionalmente la escala en las páginas precedentes y libera la hoja huérfana.
  - **Controles Tier-2 Homologados en los 4 Visores de Consulta (`imprimir_recibo_caja_consultorio.pl`, `imprimir_receta_api.pl`, `consulta_detalles.pl`, `imprimir_consentimiento_api.pl`):**
    - Píldora interactiva unificada en Tier-2 (`utils::mail_utils::render_pill_correo_tier2`: `Enviar a [destinatario]` → `Enviado a [destinatario]` persistida en `dat/historial_correos.dat` con adjunto PDF archivado en `dat/adjuntos_crm/<id_paciente>/`).
    - Botón **`Enviar por WhatsApp`** (`.doc-btn-t2-wa`) en Tier-2 en las 4 vistas: adjunta el PDF Carta exacto vía Web Share API Level 2 en dispositivos compatibles, o descarga el PDF exacto y abre `wa.me` con el resumen y enlace QR oficial `ospulso.com` en escritorio.
    - Todos los correos despachan mediante el motor compartido `utils/mail_utils.pl` (`MIME::Lite`, remitente autorizado `notificaciones@ospulso.com` + `Reply-To` de la clínica + `Subject` RFC-2047 + `-f notificaciones@ospulso.com`), igual al método de `views/comunicacion_masiva.pl` (`api/despachar_lote_correos_api.pl`), erradicando el error `/usr/lib/sendmail exit 256` en cPanel.
  - **Homologación UI/UX de Modales de Consentimiento (`step_comunicacion.pl` y `#tab11` en `render_expediente_clinico.pl`):**
    - Se eliminó `.form-floating` y los placeholders redundantes; ambos modales comparten etiquetas semibold limpias encima de cada campo, controles de dictado por voz (`toggleDictadoVoz`) y limpieza (`limpiarCampoTexto`) en los 5 campos narrativos, inputs redondeados suaves (`9px`), botón primario Navy `#0A2A66` y captura independiente de firmas digitales (paciente y médico) sin colisión de listeners.

---

## 12. Patrón Diamond Finanzas-Compact v1.0 (Estándar Oficial de Tablas Ejecutivas y Reportes)

> **Etiqueta Canónica para Referencia Futura:** **`Patrón Diamond Finanzas-Compact v1.0`**
> **Implementaciones de Referencia (Suite Completa CRM SaaS — 10/10 vistas):** `views/crm_reportes.pl`, `views/crm_cobranza.pl`, `views/crm_clientes.pl`, `views/crm_planes.pl`, `views/crm_suscripciones.pl`, `views/crm_comunicaciones.pl`, `views/crm_tickets.pl`, `views/crm_configuracion.pl`, `views/crm_expediente.pl` y `views/crm_dashboard.pl` (homologado con `views/finanzas.pl` `tab=ingresos` + cabecera 2-Tier de `views/pacientes.pl`).
> **Hoja Mandante:** `css/ospulso_master_v2.css` (familia de clases `.crm-rep-*`).

### Reglas Estructurales del Patrón
1. **Cabecera 2-Tier Estandarizada (`.agenda-header-two-tier.crm-rep-header`):**
   - Contenedor con esquinas redondeadas globales (`border-radius: 14px`; `13px` superiores en `.agenda-toolbar-tier1` e inferiores en `.agenda-toolbar-tier2`, `overflow: visible` para no recortar menús desplegables).
   - **Tier 1 (Navy `#0A2A66` + acento Teal `#19B7A5`)**: botones de altura uniforme (`38px` desktop / `44px` móvil) con peso `500` (sin negritas) y contraste WCAG AA (`>= 4.5:1`) en `default`/`hover`/`active`.
   - **Tier 2 (Bandeja blanca limpia)**: conmutador segmentado `.tier2-view-group` (`30px` alto), menú compacto `Exportar` (`.tier2-executive-select-btn` + `#...ExportSlot.d-none` en `initComplete` para ocultar los botones nativos de DataTables sin duplicación) y buscador completo `.tier2-search-pill` (`36px`, cápsula `#F8FAFC`, foco Teal).
2. **Franja Única de 4 KPIs (`.crm-rep-kpi-grid`):**
   - 4 tarjetas horizontales (2×2 en móvil/tablet) con borde lateral semántico (`tone-primary`, `tone-teal`, `tone-info`, `tone-warning`, `tone-danger`), cifras `Outfit` `500` en `1.15rem` con `font-variant-numeric: tabular-nums` y cero duplicidad con la cabecera.
3. **Tarjeta y Tabla Compacta Estilo `finanzas.pl` (`tab=ingresos`):**
   - Contenedor `.crm-rep-table-card` con borde `1.5px solid var(--md-teal-clinical, #19B7A5)` y cabecera blanca `.crm-rep-table-head` (círculo pastel `.crm-rep-head-icon` `34×34px` + título `Outfit` `500` `0.94rem` + subtítulo `0.72rem` + píldora `.crm-rep-rango-pill`).
   - **Máximo 6 columnas jerárquicas** por tabla con anchos porcentuales que suman `100%` (erradicando el desbordamiento horizontal).
   - **Celdas apiladas (`.crm-rep-stack`)**: línea primaria `.crm-rep-primary` (`0.74rem`, peso `500`) + metadato secundario `.crm-rep-secondary` (`0.67rem`, peso `400`, `#64748B`), con `orthogonal: 'export'` para que Excel/CSV/PDF/Copy/Print exporten texto plano limpio.
   - **Tipografía sin negritas**: `tbody td` en `0.74rem` (`400`), `thead th` en `0.66rem` (`500`, `padding-right: 1.35rem` anti-solapamiento de flechas de ordenamiento), montos con `.crm-rep-amount` (`tabular-nums`, `nowrap`) y pie de tabla `<tfoot>` con totales conciliados.
   - **Badges y Acciones Compactas**: `.crm-rep-badge-*` (`0.67rem`, peso `500`) y botones de fila `.crm-rep-row-btn` (`28×28px`, WCAG AA).
