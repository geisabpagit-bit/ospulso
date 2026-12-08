# Ejemplos: Contrato JSON SOAP Canónico y Plugin Slot

## 1. Payload JSON SOAP Canónico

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
      "temp": 36.6
    },
    "exploracion_fisica": "...",
    "especialidad_data": {
      "especialidad_codigo": "odontologia",
      "schema_version": "1.0",
      "campos": {
        "indice_placa": 0.4,
        "piezas_evaluadas": ["16", "26"]
      }
    }
  },
  "assessment": {
    "diagnostico_principal": "...",
    "cie10": "K02.1"
  },
  "plan": {
    "indicaciones": "...",
    "seguimiento": "14 días"
  }
}
```

## 2. Resolución Desacoplada de Subformulario con Fallback (Perl)

```perl
my $slug = lc($especialidad_slug // 'general');
$slug =~ s/[^a-z0-9_]//g;

my $partial_path = "$base_dir/views/partials/especialidades/${slug}.pl";
if (-f $partial_path) {
    require $partial_path;
    render_subformulario_especialidad($contexto_consulta);
} else {
    # Fallback obligatorio: Signos Vitales + leyenda de módulo dinámico sin romper flujo
    require "$base_dir/views/partials/consultas/fallback_signos_vitales.pl";
    render_fallback_consulta($contexto_consulta);
}
```
