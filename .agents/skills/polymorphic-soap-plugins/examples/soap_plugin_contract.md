# Ejemplos: Contrato JSON SOAP Canónico, Macro-Fases y Práctica Médica

## 1. Payload JSON SOAP Canónico (NOM-004 / NOM-024)

```json
{
  "subjective": {
    "motivo_consulta": "Control de seguimiento",
    "padecimiento_actual": "..."
  },
  "objective": {
    "signos_vitales": {
      "ta": "120/80",
      "fc": 72,
      "temp": 36.6,
      "spo2": 98
    },
    "exploracion_fisica": "...",
    "practica_medica": {
      "inicio_ts": "2026-12-08T21:10:00.000Z",
      "fin_ts": "2026-12-08T21:25:00.000Z",
      "duracion_seg": 900,
      "consentimiento_verificado": true,
      "consentimiento_folio": "CNS-1733690000-412"
    },
    "especialidad_data": {
      "especialidad_codigo": "odontologia",
      "schema_version": "1.0",
      "odonto_estudios_seleccionados": ["ODO-102"]
    }
  },
  "assessment": {
    "diagnostico_principal": "...",
    "cie10": "K02.1",
    "pronostico_vida": "BUENO",
    "pronostico_funcion": "BUENO"
  },
  "plan": {
    "plan_tratamiento": "...",
    "indicaciones_higienico": "...",
    "datos_alarma": "..."
  }
}
```

## 2. Composición Real de los 6 Pasos Activos (`views/render_consultas_privado.pl`)

```perl
require File::Spec->catfile($FindBin::Bin, 'partials', 'consultas', 'step_registro_privado.pl');
require File::Spec->catfile($FindBin::Bin, 'partials', 'consultas', 'step_exploracion.pl');
require File::Spec->catfile($FindBin::Bin, 'partials', 'consultas', 'step_soap.pl');
require File::Spec->catfile($FindBin::Bin, 'partials', 'consultas', 'step_comunicacion.pl');
require File::Spec->catfile($FindBin::Bin, 'partials', 'consultas', 'step_cierre_privado.pl');
require File::Spec->catfile($FindBin::Bin, 'partials', 'consultas', 'step_caja_privado.pl');
```

## 3. Toolbar Estándar de Dictado por Voz (`js/dictado_voz.js`)

```html
<div class="d-flex justify-content-between align-items-center mb-1">
  <span class="wizard-section-title">Campo Clínico</span>
  <div class="d-flex gap-1">
    <button type="button" class="btn btn-sm btn-dictado-voz rounded-pill px-2 py-0"
            onclick="toggleDictadoVoz('textarea[name=campo_clinico]', this)">
      <i class="bi bi-mic-fill"></i>
    </button>
    <button type="button" class="btn btn-sm btn-limpiar-campo rounded-pill px-2 py-0"
            onclick="limpiarCampoTexto('textarea[name=campo_clinico]')">
      <i class="bi bi-eraser-fill"></i>
    </button>
  </div>
</div>
```
