# Inventario de Revisión Posterior: Elementos en Desuso o Legacy del Flujo Clínico

> Este documento separa los componentes **no utilizados por el pipeline privado actual (`views/render_consultas_privado.pl`)** o **inexistentes en disco** detectados durante la auditoría del skill `polymorphic-soap-plugins` (2026-12-08). Ningún archivo ha sido eliminado todavía; quedan clasificados para decisión y depuración controlada.

---

## 1. Huérfanos / Inexistentes (0 referencias en código activo)

| Elemento | Evidencia de Auditoría | Acción Sugerida en Revisión |
| :--- | :--- | :--- |
| `views/partials/consultas/modal_carrito_universal2.pl` | **0 referencias** en `views/`, `api/`, `utils/` y `js/`. Copia/variante aparentemente abandonada de `modal_carrito_universal.pl`. | Confirmar con `git log` si tiene código útil; de lo contrario archivar/eliminar (`git rm`). |
| Ruta `views/partials/especialidades/` | **El directorio no existe en disco** (`Test-Path == False`) y tiene **0 referencias** en código. El slot dinámico hoy vive en `#especialidad-subformulario-container` dentro de `step_exploracion.pl`. | Decidir si se formaliza esa carpeta para futuras especialidades o se retira su mención de `docs/02_data_and_rules/reglas_negocio_sistema.md`. |
| `views/partials/consultas/fallback_signos_vitales.pl` | **No existe en disco** y tiene **0 referencias** en código (era un ejemplo conceptual en la versión inicial del skill). | Ya retirado del ejemplo activo del skill; sin acción adicional. |

---

## 2. Flujo Legado de 7 Pasos (`views/render_consultas.pl`) — Aún con Enlaces Vivos

Los siguientes archivos **no** forman parte de `views/render_consultas_privado.pl`, pero **NO deben borrarse** sin antes migrar los enlaces que aún apuntan a `views/render_consultas.pl`:

* **Vista legada:** `views/render_consultas.pl`
* **Partials exclusivos de esa vista legada:**
  * `views/partials/consultas/step_registro.pl`
  * `views/partials/consultas/step_anamnesis.pl`
  * `views/partials/consultas/step_estudios.pl`
  * `views/partials/consultas/step_cierre.pl`
* **Referencias vivas detectadas en el repositorio:**
  * `utils/sub_bottom_nav.pl` (L63, L129, L152, L175, L192)
  * `js/agenda_espacios_spa.js` (L4504)
  * `js/agenda_spa_new.js` (L3979)
  * `js/pacientes_spa.js` (L210)
* **Acción sugerida en revisión:** Evaluar si `render_consultas.pl` sigue siendo necesario para un perfil/organización pública específica o si esas 4 fuentes deben converger hacia `render_consultas_privado.pl` para tener 100% un solo wizard activo.

---

## 3. Verificado Como ACTIVO (No Tocar / No Confundir con Legacy)

* `views/partials/consultas/modal_carrito_universal.pl`: Referenciado activamente en `views/estado_cuenta.pl` (L288).
