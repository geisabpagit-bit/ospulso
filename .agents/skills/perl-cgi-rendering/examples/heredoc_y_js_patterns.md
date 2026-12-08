# Ejemplos: Aislamiento Perl HEREDOC vs JavaScript y Cierre de Vistas

## 1. Intercambio Seguro Backend Perl → Frontend JS (`data-*`)

### ❌ Incorrecto (colisión de sigilos y escape `\'` roto por Perl)
```perl
print <<"PAGE_HTML";
<script>
  const usuario = "$usuario";
  const html = '<div style="font-family: \'Arial\'">' + \$('#campo').val() + '</div>';
</script>
PAGE_HTML
```

### ✅ Correcto (HEREDOC interpolado corto + `data-*` + HEREDOC literal `<<'JS'`)
```perl
print <<"PAGE_HTML";
<div id="vistaConfig"
     data-usuario="$usuario"
     data-clue="$clue_actual"
     data-rol="$rol">
</div>
PAGE_HTML

print <<'JS';
<script>
  const cfg = document.getElementById('vistaConfig').dataset;
  const html = `<div class="texto-destacado">${cfg.usuario}</div>`;
  $('#campo').val(cfg.clue);
</script>
JS
```

## 2. Interrupción Limpia de HEREDOC con Lógica Condicional

### ❌ Incorrecto (fuga de código Perl a pantalla por cierre con tag distinto)
```perl
print <<"PAGE_HTML";
<main>
HTML
if ($puede_editar) { ... }
```

### ✅ Correcto (mismo tag exacto al cerrar y reabrir)
```perl
print <<"PAGE_HTML";
<main>
PAGE_HTML

if ($puede_editar) {
    print <<'PAGE_HTML';
  <button type="button" class="btn-mobile-standard btn-mobile-action">Guardar</button>
PAGE_HTML
}

print <<'PAGE_HTML';
</main>
PAGE_HTML
```

## 3. Cierre Estándar de Vista (Sin `sub_footer.pl`)

```perl
require "$base_dir/utils/sub_bottom_nav.pl";
render_bottom_nav($modulo_activo, $rol);

print <<'PAGE_HTML';
</body>
</html>
PAGE_HTML
```
