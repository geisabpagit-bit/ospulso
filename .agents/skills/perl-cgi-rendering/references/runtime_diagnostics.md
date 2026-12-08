# Referencias de Runtime Perl CGI y Diagnóstico

## Documentación Canónica del Proyecto
- Protocolos de diagnóstico HTTP 500, sigilos y blindaje CGI: `docs/04_standards_and_ops/protocolos_diagnostico_errores.md`
- Cumplimiento y estándares de contribución: `docs/04_standards_and_ops/cumplimiento_y_contribucion.md`

## Utilidades Relacionadas
- `utils/sub_header.pl`: Encabezado global canónico.
- `utils/sub_sidebar.pl`: Navegación lateral dinámica.
- `utils/sub_bottom_nav.pl`: Barra móvil inferior (reemplaza a `utils/sub_footer.pl`).
- `utils/render_error_sesion.pl`: Manejo estándar de sesión inválida.

## Comandos de Verificación Rápida (PowerShell / Windows)
```powershell
perl -c views/<vista>.pl
perl -c api/<endpoint>.pl
```
