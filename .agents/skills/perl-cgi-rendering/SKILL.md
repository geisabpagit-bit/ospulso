---
name: perl-cgi-rendering
description: >-
  Especialidad técnica de ingeniería Perl CGI, renderizado HEREDOC, aislamiento de
  JavaScript/CSS y diagnóstico de errores HTTP 500 en OSpulso. Activar al crear,
  editar, refactorizar o depurar cualquier script .pl o .pm en views/, api/, auth/
  o utils/.
---

# Ingeniería Perl CGI, HEREDOC y Diagnóstico Runtime

Aplica estas reglas en toda creación, modificación o depuración de scripts `.pl` / `.pm`.

## Reglas Cortas Obligatorias

1. **Aislamiento de Sigilos (Perl vs JS/CSS):**
   - Prohibido mezclar variables de Perl con bloques extensos de `<script>` o `<style>` dentro de un HEREDOC interpolado (`<<"HTML"`) o `qq{}`.
   - Si el bloque `<script>` no necesita interpolación Perl, cierra el HEREDOC interpolado y abre uno de comilla simple: `print <<'JS';`.
   - Si el JS necesita datos del backend, pásalos vía atributos `data-*` en el DOM y léelos con `element.dataset.*`.
   - En bloques interpolados inevitables, escapa siempre `@` (`\@media`, `\@keyframes`) y evita `\'` dentro de strings JS delimitadas por comillas simples (usa comillas dobles internas o backticks ES6).
2. **Integridad de Etiquetas HEREDOC:**
   - Al interrumpir un HEREDOC para insertar lógica Perl (`if`, `foreach`), cierra exactamente con el **mismo identificador** de apertura (`PAGE_HTML` con `PAGE_HTML`, nunca `HTML`) y reabre de forma limpia.
3. **Prohibición de `utils/sub_footer.pl`:**
   - Prohibido invocar `require '.../sub_footer.pl'` o `render_footer(...)` en scripts nuevos (salvo solicitud explícita).
   - Gestiona el cierre de vista exclusivamente con `utils/sub_bottom_nav.pl` (`render_bottom_nav(...)`) y `</body></html>`.
4. **Diagnóstico HTTP 500 sin Parches:**
   - Lee siempre primero la traza real en Apache `error_log` antes de proponer hipótesis.
   - Prohibido silenciar errores con `try/catch` vacíos o devolviendo arreglos vacíos.

## Verificación Mínima

- Ejecutar `perl -c <ruta_script.pl>` tras cada edición hasta obtener `syntax OK`.
- Revisar que no existan fugas de código Perl en el HTML renderizado ni `SyntaxError` en la consola del navegador.

## Ejemplos y Referencias (Carga Bajo Demanda)

- Patrones correctos e incorrectos de HEREDOC, sigilos y paso de datos `data-*`: [heredoc_y_js_patterns.md](./examples/heredoc_y_js_patterns.md)
- Protocolo de diagnóstico y mapeo a documentación oficial: [runtime_diagnostics.md](./references/runtime_diagnostics.md)
