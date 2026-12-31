package utils::capacitacion_compiler;

use strict;
use warnings;
use utf8;
use Fcntl qw(:flock);
use File::Spec;
use File::Basename qw(dirname);
use Cwd qw(abs_path);
use POSIX qw(strftime);
use MIME::Base64 qw(encode_base64);
use Exporter 'import';

our @EXPORT_OK = qw(
    resolver_capacitacion_dir
    parsear_manual_md
    renderizar_manual_html5
    compilar_manual_html
    sanitizar_assets_manual
    listar_manuales_capacitacion
);

# ==============================================================================
# OSpulso / GEISABPA — Compilador Nativo Markdown (YAML Frontmatter) -> HTML5
# Fuente de verdad: docs/capacitacion/CAP-YYYY-XXX_<Perfil>.md
# ==============================================================================

sub _root_dir {
    my $dir = abs_path(File::Spec->catdir(dirname(__FILE__), '..'));
    return $dir if defined $dir && -d $dir;
    return File::Spec->catdir(dirname(__FILE__), '..');
}

sub resolver_capacitacion_dir {
    return File::Spec->catdir(_root_dir(), 'docs', 'capacitacion');
}

sub _esc_html {
    my ($s) = @_;
    return '' unless defined $s;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    return $s;
}

sub _slugify {
    my ($txt) = @_;
    $txt //= '';
    $txt = lc($txt);
    $txt =~ s/[`*_~]//g;
    $txt =~ s/[^\p{L}\p{N}\s-]//g;
    $txt =~ s/\s+/-/g;
    $txt =~ s/-+/-/g;
    $txt =~ s/^-+|-+$//g;
    return $txt;
}

sub _parse_yaml_frontmatter {
    my ($raw) = @_;
    my %meta = (
        title             => 'Manual de Capacitación',
        subtitle          => 'Manual de Capacitación — GEISABPA Plataformas Digitales de México',
        folio             => 'CAP-2026-000',
        version           => '1.0',
        date              => strftime('%d/%m/%Y', localtime()),
        perfil            => 'General',
        orientation       => 'portrait',
        page_size         => 'letter',
        margins           => '26mm 18mm 22mm 18mm',
        first_page_header => 'false',
        font_family       => "'Helvetica Neue', Helvetica, Arial, sans-serif",
        text_align        => 'justify',
        header_running    => 'GEISABPA PLATAFORMAS DIGITALES DE MÉXICO',
        footer_running    => 'Sierra Madre Oriental #163, Col. La Pradera, GAM, CDMX | israel.garay@gmail.com | pdigitalesm.com | Página {{page}} de {{pages}}',
        colors            => {
            primary       => '#0f2542',
            secondary     => '#1e3a5f',
            accent        => '#0284c7',
            border_accent => '#2b6cb0',
            surface_light => '#f8fafc',
            surface_muted => '#f1f5f9',
            text_main     => '#1e293b',
            text_muted    => '#475569',
        },
    );

    my $body = $raw // '';
    $body =~ s/\r\n/\n/g;
    $body =~ s/\r/\n/g;

    if ($body =~ s/\A---\n(.*?)\n---\n?//s) {
        my $yaml = $1;
        my $in_colors = 0;
        for my $ln (split /\n/, $yaml) {
            next if $ln =~ /^\s*$/ || $ln =~ /^\s*#/;
            if ($ln =~ /^colors\s*:\s*$/) {
                $in_colors = 1;
                next;
            }
            if ($in_colors && $ln =~ /^\s{2,}([A-Za-z0-9_]+)\s*:\s*(.+?)\s*$/) {
                my ($k, $v) = ($1, $2);
                $v =~ s/^["']|["']$//g;
                $meta{colors}{$k} = $v;
                next;
            }
            $in_colors = 0;
            if ($ln =~ /^([A-Za-z0-9_]+)\s*:\s*(.*?)\s*$/) {
                my ($k, $v) = ($1, $2);
                $v =~ s/^["']|["']$//g;
                $meta{$k} = $v;
            }
        }
    }

    return (\%meta, $body);
}

sub _inline_md {
    my ($txt) = @_;
    $txt = _esc_html($txt);
    # Etiquetas de guía EC0366: `[Diagnóstico]`, `[Lectura/Video]`, `[Caso práctico]`, `[Evidencia]`, `[Tip en campo]`
    $txt =~ s/`(\[(?:Diagn[oó]stico|Lectura\/Video|Caso pr[aá]ctico|Evidencia|Tip en campo)\])`/<span class="cap-tag">$1<\/span>/gi;
    # Inline code
    $txt =~ s/`([^`]+)`/<code>$1<\/code>/g;
    # Links [label](#anchor) o [label](url)
    $txt =~ s/\[([^\]]+)\]\(([^)]+)\)/<a href="$2">$1<\/a>/g;
    # Bold + Italic
    $txt =~ s/\*\*\*([^\*]+)\*\*\*/<strong><em>$1<\/em><\/strong>/g;
    # Bold
    $txt =~ s/\*\*([^\*]+)\*\*/<strong>$1<\/strong>/g;
    # Italic
    $txt =~ s/\*([^\*]+)\*/<em>$1<\/em>/g;
    return $txt;
}

my %IMG_MIME_MAP = (
    png  => 'image/png',
    jpg  => 'image/jpeg',
    jpeg => 'image/jpeg',
    webp => 'image/webp',
);

sub _resolver_y_embeber_figura {
    my ($alt, $rel_path, $fig_num, $stats) = @_;
    $alt      //= '';
    $rel_path //= '';
    $rel_path =~ s/^\s+|\s+$//g;
    $rel_path =~ s{\\}{/}g;

    # Validar estrictamente que viva dentro de assets/<FOLIO>/<archivo>.(png|jpg|jpeg|webp)
    if ($rel_path !~ m{^assets/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+\.(?:png|jpe?g|webp))$}i) {
        return '<div class="cap-figure-missing"><strong>Figura ' . $fig_num . '.</strong> Ruta de imagen no permitida: ' . _esc_html($rel_path) . '</div>';
    }
    my ($folio_dir, $fname) = ($1, $2);
    my ($ext) = ($fname =~ /\.([A-Za-z0-9]+)$/);
    $ext = lc($ext // '');
    my $mime = $IMG_MIME_MAP{$ext} || 'image/png';

    $stats->{referenciadas}{"$folio_dir/$fname"} = 1 if $stats;

    my $cap_dir  = resolver_capacitacion_dir();
    my $img_path = File::Spec->catfile($cap_dir, 'assets', $folio_dir, $fname);

    my $fh;
    unless (-f $img_path && open($fh, '<:raw', $img_path)) {
        push @{$stats->{faltantes}}, "$folio_dir/$fname" if $stats;
        return '<figure class="cap-figure cap-figure-missing">'
            . '<div class="cap-missing-box">Captura pendiente de cargar: <code>' . _esc_html($rel_path) . '</code></div>'
            . '<figcaption class="cap-figcaption"><strong>Figura ' . $fig_num . '.</strong> ' . _inline_md($alt) . '</figcaption>'
            . '</figure>';
    }

    local $/;
    my $bin = <$fh>;
    close($fh);

    my $b64 = encode_base64($bin, '');
    $stats->{incrustadas}++ if $stats;

    my $alt_esc = _esc_html($alt);
    return '<figure class="cap-figure">'
        . '<img class="cap-figure-img" src="data:' . $mime . ';base64,' . $b64 . '" alt="' . $alt_esc . '">'
        . '<figcaption class="cap-figcaption"><strong>Figura ' . $fig_num . '.</strong> ' . _inline_md($alt) . '</figcaption>'
        . '</figure>';
}

sub _markdown_a_html {
    my ($body, $img_stats) = @_;
    my @lines = split /\n/, ($body // '');
    my @html  = ();
    my $i     = 0;
    my $n     = scalar(@lines);
    my $fig_n = 0;

    while ($i < $n) {
        my $ln = $lines[$i];

        # Líneas vacías
        if ($ln =~ /^\s*$/) {
            $i++;
            next;
        }

        # Bloque de figura Markdown: ![Pie de figura](assets/CAP-2026-XXX/01_archivo.jpg)
        if ($ln =~ /^\s*!\[([^\]]*)\]\(([^)]+)\)\s*$/) {
            $fig_n++;
            push @html, _resolver_y_embeber_figura($1, $2, $fig_n, $img_stats);
            $i++;
            next;
        }

        # Saltos explícitos <br>
        if ($ln =~ /^\s*(?:<br\s*\/?>\s*)+$/i) {
            push @html, '<div class="cap-spacer"></div>';
            $i++;
            next;
        }

        # Regla horizontal ---
        if ($ln =~ /^\s*---+\s*$/) {
            push @html, '<hr class="cap-hr">';
            $i++;
            next;
        }

        # Encabezados H1..H4
        if ($ln =~ /^(#{1,4})\s+(.+?)\s*$/) {
            my $lvl  = length($1);
            my $text = $2;
            my $id   = _slugify($text);
            my $cls  = $lvl == 1 ? ' class="cap-h1"' : ($lvl == 2 ? ' class="cap-h2"' : ' class="cap-h3"');
            push @html, "<h${lvl} id=\"$id\"$cls>" . _inline_md($text) . "</h${lvl}>";
            $i++;
            next;
        }

        # Blockquote >
        if ($ln =~ /^>\s?(.*)$/) {
            my @bq = ();
            while ($i < $n && $lines[$i] =~ /^>\s?(.*)$/) {
                push @bq, _inline_md($1);
                $i++;
            }
            push @html, '<blockquote class="cap-callout">' . join('<br>', @bq) . '</blockquote>';
            next;
        }

        # Tablas Markdown (header | --- | rows)
        if ($ln =~ /^\|.*\|$/ && ($i + 1) < $n && $lines[$i + 1] =~ /^\|[\s:\-\|]+\|$/) {
            my @hdrs   = grep { defined $_ } map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split(/\|/, substr($ln, 1, length($ln) - 2));
            my @aligns = map {
                my $c = $_; $c =~ s/^\s+|\s+$//g;
                ($c =~ /^:.*:$/) ? 'center' : (($c =~ /:$/) ? 'right' : 'left');
            } split(/\|/, substr($lines[$i + 1], 1, length($lines[$i + 1]) - 2));
            $i += 2;

            my $tbl = '<div class="cap-table-wrap"><table class="cap-table"><thead><tr>';
            for my $cidx (0 .. $#hdrs) {
                my $al = $aligns[$cidx] || 'left';
                $tbl .= '<th style="text-align:' . $al . ';">' . _inline_md($hdrs[$cidx]) . '</th>';
            }
            $tbl .= '</tr></thead><tbody>';

            while ($i < $n && $lines[$i] =~ /^\|.*\|$/) {
                my $rln   = $lines[$i];
                my @cells = map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split(/\|/, substr($rln, 1, length($rln) - 2), -1);
                $tbl .= '<tr>';
                for my $cidx (0 .. $#hdrs) {
                    my $al  = $aligns[$cidx] || 'left';
                    my $val = defined $cells[$cidx] ? $cells[$cidx] : '';
                    $tbl .= '<td style="text-align:' . $al . ';">' . _inline_md($val) . '</td>';
                }
                $tbl .= '</tr>';
                $i++;
            }
            $tbl .= '</tbody></table></div>';
            push @html, $tbl;
            next;
        }

        # Listas ordenadas (1. ...)
        if ($ln =~ /^\s*\d+\.\s+(.+)$/) {
            my $ol = '<ol class="cap-ol">';
            while ($i < $n && $lines[$i] =~ /^\s*\d+\.\s+(.+)$/) {
                $ol .= '<li>' . _inline_md($1) . '</li>';
                $i++;
            }
            $ol .= '</ol>';
            push @html, $ol;
            next;
        }

        # Listas de verificación / Checklists EC0366 (- [ ] o - [x])
        if ($ln =~ /^\s*-\s+\[([ xX])\]\s+(.+)$/) {
            my $cl = '<ul class="cap-checklist">';
            while ($i < $n && $lines[$i] =~ /^\s*-\s+\[([ xX])\]\s+(.+)$/) {
                my ($mark, $txt) = (lc($1) eq 'x' ? '&#9745;' : '&#9744;', $2);
                $cl .= '<li><span class="cap-chk-box">' . $mark . '</span><span>' . _inline_md($txt) . '</span></li>';
                $i++;
            }
            $cl .= '</ul>';
            push @html, $cl;
            next;
        }

        # Listas con viñetas (* o -) con soporte de sublista indentada
        if ($ln =~ /^(\s*)[*-]\s+(.+)$/) {
            my $ul = '<ul class="cap-ul">';
            my $in_sub = 0;
            while ($i < $n && $lines[$i] =~ /^(\s*)[*-]\s+(.+)$/) {
                my ($ind, $content) = (length($1), $2);
                if ($ind >= 2) {
                    if (!$in_sub) {
                        $ul =~ s/<\/li>\z//;
                        $ul .= '<ul class="cap-ul-sub">';
                        $in_sub = 1;
                    }
                    $ul .= '<li>' . _inline_md($content) . '</li>';
                } else {
                    if ($in_sub) {
                        $ul .= '</ul></li>';
                        $in_sub = 0;
                    }
                    $ul .= '<li>' . _inline_md($content) . '</li>';
                }
                $i++;
            }
            $ul .= '</ul></li>' if $in_sub;
            $ul .= '</ul>';
            push @html, $ul;
            next;
        }

        # Párrafo normal (puede agrupar líneas consecutivas con trailing 2 spaces -> <br>)
        my @para = ();
        while ($i < $n
               && $lines[$i] !~ /^\s*$/
               && $lines[$i] !~ /^#{1,4}\s+/
               && $lines[$i] !~ /^>\s?/
               && $lines[$i] !~ /^\s*---+\s*$/
               && $lines[$i] !~ /^\|.*\|$/
               && $lines[$i] !~ /^\s*(?:\d+\.|[*-])\s+/
               && $lines[$i] !~ /^\s*!\[[^\]]*\]\([^)]+\)\s*$/
               && $lines[$i] !~ /^\s*(?:<br\s*\/?>\s*)+$/i) {
            my $pl = $lines[$i];
            my $hard_br = ($pl =~ s/\s{2,}$//) ? 1 : 0;
            push @para, _inline_md($pl) . ($hard_br ? '<br>' : '');
            $i++;
        }
        my $p_html = join(' ', @para);
        $p_html =~ s/<br> /<br>/g;
        # Detectar subtítulo inmediato debajo del H1 (**...**)
        if (@html && $html[-1] =~ /class="cap-h1"/ && $p_html =~ /^<strong>.*<\/strong>$/) {
            push @html, '<p class="cap-subtitle-lead">' . $p_html . '</p>';
        } else {
            push @html, '<p class="cap-p">' . $p_html . '</p>';
        }
    }

    return join("\n", @html);
}

sub parsear_manual_md {
    my ($base_name) = @_;
    $base_name //= '';
    $base_name =~ s/[^A-Za-z0-9._-]//g;
    return undef if $base_name eq '';

    my $md_path = File::Spec->catfile(resolver_capacitacion_dir(), "${base_name}.md");
    return undef unless -f $md_path;

    open(my $fh, '<:encoding(UTF-8)', $md_path) or return undef;
    local $/;
    my $raw = <$fh>;
    close($fh);

    my ($meta, $body) = _parse_yaml_frontmatter($raw);
    $meta->{base_name} = $base_name;
    return {
        meta => $meta,
        body => $body,
    };
}

sub renderizar_manual_html5 {
    my ($parsed, $img_stats) = @_;
    return '' unless $parsed && ref($parsed) eq 'HASH';

    my $m = $parsed->{meta} || {};
    my $c = $m->{colors} || {};
    my $primary       = $c->{primary}       || '#0f2542';
    my $secondary     = $c->{secondary}     || '#1e3a5f';
    my $accent        = $c->{accent}        || '#0284c7';
    my $border_accent = $c->{border_accent} || '#2b6cb0';
    my $surface_light = $c->{surface_light} || '#f8fafc';
    my $surface_muted = $c->{surface_muted} || '#f1f5f9';
    my $text_main     = $c->{text_main}     || '#1e293b';
    my $text_muted    = $c->{text_muted}    || '#475569';
    my $font_family   = $m->{font_family}   || "'Helvetica Neue', Helvetica, Arial, sans-serif";
    my $text_align    = $m->{text_align}    || 'justify';
    my $margins       = $m->{margins}       || '26mm 18mm 22mm 18mm';
    my $title_esc     = _esc_html($m->{title}    || 'Manual de Capacitación');
    my $sub_esc       = _esc_html($m->{subtitle} || 'Manual de Capacitación — GEISABPA Plataformas Digitales de México');
    my $folio_esc     = _esc_html($m->{folio}    || 'CAP-2026-001');
    my $ver_esc       = _esc_html($m->{version}  || '1.0');
    my $date_esc      = _esc_html($m->{date}     || strftime('%d/%m/%Y', localtime()));
    my $perfil_esc    = _esc_html($m->{perfil}   || 'Ejecutivo Ventas');
    my $hdr_run       = _esc_html($m->{header_running} || "GEISABPA PLATAFORMAS DIGITALES DE MÉXICO | FOLIO: $folio_esc");
    my $ftr_run_raw   = $m->{footer_running} || 'Sierra Madre Oriental #163, Col. La Pradera, GAM, CDMX | israel.garay@gmail.com | pdigitalesm.com | Página {{page}} de {{pages}}';
    my $ftr_run_html  = _esc_html($ftr_run_raw);
    $ftr_run_html =~ s/\{\{page\}\}/1/g;
    $ftr_run_html =~ s/\{\{pages\}\}/1/g;

    # Escapar cadenas CSS para margin boxes de @page (soportado por Chromium/Chrome Print-to-PDF)
    my $hdr_css = $m->{header_running} || "GEISABPA PLATAFORMAS DIGITALES DE MÉXICO | FOLIO: $folio_esc";
    $hdr_css =~ s/\\/\\\\/g; $hdr_css =~ s/"/\\"/g;
    my $ftr_css = $ftr_run_raw;
    $ftr_css =~ s/\\/\\\\/g; $ftr_css =~ s/"/\\"/g;
    $ftr_css =~ s/\{\{page\}\}/" counter(page) "/g;
    $ftr_css =~ s/\{\{pages\}\}/" counter(pages) "/g;
    my $first_hdr_css = (($m->{first_page_header} // 'false') =~ /^(1|true|si|sí)$/i)
        ? ''
        : "\@page :first {\n    \@top-left { content: none; border-bottom: none; }\n    \@top-center { content: none; border-bottom: none; }\n    \@top-right { content: none; border-bottom: none; }\n}";

    my $built_at      = strftime('%Y-%m-%d %H:%M:%S', localtime());
    my $body_html     = _markdown_a_html($parsed->{body}, $img_stats);

    return <<HTML;
<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>$title_esc — $folio_esc</title>
<style>
:root {
    --cap-primary: $primary;
    --cap-secondary: $secondary;
    --cap-accent: $accent;
    --cap-border-accent: $border_accent;
    --cap-surface-light: $surface_light;
    --cap-surface-muted: $surface_muted;
    --cap-text-main: $text_main;
    --cap-text-muted: $text_muted;
}
\@page {
    size: letter portrait;
    margin: $margins;
    \@top-left {
        content: "$hdr_css";
        font-family: $font_family;
        font-size: 7.8pt;
        font-weight: 600;
        color: $secondary;
        border-bottom: 0.75pt solid $border_accent;
        padding-bottom: 4pt;
        margin-bottom: 8pt;
        vertical-align: bottom;
        width: 100%;
    }
    \@bottom-center {
        content: "$ftr_css";
        font-family: $font_family;
        font-size: 7.2pt;
        color: $text_muted;
        border-top: 0.5pt solid #cbd5e1;
        padding-top: 4pt;
        margin-top: 6pt;
        vertical-align: top;
    }
}
$first_hdr_css
* { box-sizing: border-box; }
html { scroll-behavior: smooth; }
body {
    margin: 0;
    padding: 0;
    background: var(--cap-surface-muted);
    color: var(--cap-text-main);
    font-family: $font_family;
    font-size: 10.5pt;
    line-height: 1.55;
    -webkit-font-smoothing: antialiased;
}
.cap-topbar {
    position: sticky;
    top: 0;
    z-index: 50;
    background: var(--cap-primary);
    color: #ffffff;
    padding: 10px 20px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    flex-wrap: wrap;
    border-bottom: 3px solid var(--cap-accent);
    box-shadow: 0 2px 10px rgba(15, 37, 66, 0.18);
}
.cap-topbar-meta {
    display: flex;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
    font-size: 12px;
}
.cap-topbar-badge {
    background: rgba(255, 255, 255, 0.14);
    border: 1px solid rgba(255, 255, 255, 0.25);
    padding: 2px 10px;
    border-radius: 999px;
    font-size: 11px;
    letter-spacing: 0.4px;
}
.cap-topbar-actions {
    display: flex;
    align-items: center;
    gap: 8px;
}
.cap-btn {
    appearance: none;
    border: 1px solid rgba(255, 255, 255, 0.35);
    background: rgba(255, 255, 255, 0.12);
    color: #ffffff;
    padding: 6px 14px;
    border-radius: 999px;
    font-size: 12px;
    cursor: pointer;
    text-decoration: none;
}
.cap-btn:hover { background: var(--cap-accent); border-color: var(--cap-accent); }
.cap-btn-accent { background: var(--cap-accent); border-color: var(--cap-accent); }
.cap-sheet {
    max-width: 215.9mm;
    margin: 22px auto 34px auto;
    background: #ffffff;
    padding: 18mm 18mm 16mm 18mm;
    border: 1px solid #cbd5e1;
    border-radius: 6px;
    box-shadow: 0 10px 30px rgba(15, 37, 66, 0.08);
}
.cap-doc-banner {
    display: flex;
    justify-content: space-between;
    align-items: flex-end;
    padding-bottom: 10px;
    margin-bottom: 16px;
    border-bottom: 2.5px solid var(--cap-primary);
    gap: 12px;
    flex-wrap: wrap;
}
.cap-doc-org {
    font-size: 9.5pt;
    letter-spacing: 0.8px;
    color: var(--cap-secondary);
    text-transform: uppercase;
}
.cap-doc-folio {
    font-size: 9pt;
    color: var(--cap-accent);
    background: var(--cap-surface-light);
    border: 1px solid #bae6fd;
    padding: 2px 10px;
    border-radius: 4px;
}
.cap-h1 {
    font-size: 19pt;
    line-height: 1.22;
    color: var(--cap-primary);
    margin: 0 0 6px 0;
    font-weight: 700;
}
.cap-subtitle-lead {
    font-size: 11pt;
    color: var(--cap-secondary);
    margin: 0 0 16px 0;
    text-align: left;
}
.cap-h2 {
    font-size: 13.5pt;
    color: var(--cap-primary);
    margin: 22px 0 8px 0;
    padding-bottom: 4px;
    border-bottom: 1.5px solid var(--cap-border-accent);
    page-break-after: avoid;
    break-after: avoid;
}
.cap-h3 {
    font-size: 11.2pt;
    color: var(--cap-secondary);
    margin: 15px 0 6px 0;
    page-break-after: avoid;
    break-after: avoid;
}
.cap-p {
    margin: 0 0 10px 0;
    text-align: $text_align;
}
.cap-ul, .cap-ol {
    margin: 4px 0 12px 0;
    padding-left: 20px;
    text-align: $text_align;
}
.cap-ul li, .cap-ol li { margin-bottom: 5px; }
.cap-ul-sub {
    margin: 4px 0 4px 0;
    padding-left: 18px;
    list-style-type: circle;
}
.cap-callout {
    margin: 12px 0 14px 0;
    padding: 10px 14px;
    background: var(--cap-surface-light);
    border-left: 4px solid var(--cap-accent);
    border-radius: 0 6px 6px 0;
    color: var(--cap-text-main);
    text-align: $text_align;
    font-size: 9.8pt;
    page-break-inside: avoid;
    break-inside: avoid;
}
.cap-table-wrap {
    width: 100%;
    overflow-x: auto;
    margin: 10px 0 14px 0;
}
.cap-table {
    width: 100%;
    border-collapse: collapse;
    font-size: 9.2pt;
    line-height: 1.42;
}
.cap-table thead th {
    background: var(--cap-primary);
    color: #ffffff;
    font-weight: 600;
    padding: 7px 9px;
    border: 1px solid var(--cap-primary);
}
.cap-table tbody td {
    padding: 6.5px 9px;
    border: 1px solid #cbd5e1;
    vertical-align: top;
}
.cap-table tbody tr:nth-child(even) {
    background: var(--cap-surface-light);
}
.cap-table tbody tr {
    page-break-inside: avoid;
    break-inside: avoid;
}
code {
    background: var(--cap-surface-muted);
    color: var(--cap-primary);
    padding: 1px 5px;
    border-radius: 3px;
    font-family: Consolas, 'Courier New', monospace;
    font-size: 8.8pt;
}
.cap-tag {
    display: inline-block;
    background: #e0f2fe;
    color: var(--cap-primary);
    border: 1px solid #bae6fd;
    border-radius: 999px;
    padding: 1px 8px;
    font-size: 8.3pt;
    font-weight: 600;
    letter-spacing: 0.2px;
    vertical-align: baseline;
}
.cap-checklist {
    list-style: none;
    margin: 6px 0 12px 0;
    padding: 10px 14px;
    background: var(--cap-surface-light);
    border: 1px solid #cbd5e1;
    border-radius: 6px;
    page-break-inside: avoid;
    break-inside: avoid;
}
.cap-checklist li {
    display: flex;
    align-items: flex-start;
    gap: 8px;
    margin-bottom: 5px;
    text-align: left;
}
.cap-checklist li:last-child { margin-bottom: 0; }
.cap-chk-box {
    color: var(--cap-accent);
    font-size: 11.5pt;
    line-height: 1.25;
    flex-shrink: 0;
}
.cap-figure {
    margin: 12px 0 16px 0;
    padding: 8px;
    background: var(--cap-surface-light);
    border: 1px solid #cbd5e1;
    border-radius: 6px;
    text-align: center;
    page-break-inside: avoid;
    break-inside: avoid;
}
.cap-figure-img {
    display: block;
    margin: 0 auto;
    max-width: 100%;
    max-height: 118mm;
    width: auto;
    height: auto;
    border: 1px solid #e2e8f0;
    border-radius: 4px;
    box-shadow: 0 2px 8px rgba(15, 37, 66, 0.08);
}
.cap-figcaption {
    margin-top: 7px;
    font-size: 8.4pt;
    color: var(--cap-text-muted);
    text-align: center;
    line-height: 1.35;
}
.cap-figure-missing {
    border-style: dashed;
    border-color: #94a3b8;
}
.cap-missing-box {
    padding: 18px 12px;
    font-size: 8.8pt;
    color: var(--cap-text-muted);
    background: var(--cap-surface-muted);
    border-radius: 4px;
}
a { color: var(--cap-accent); text-decoration: none; }
a:hover { text-decoration: underline; }
.cap-hr {
    border: 0;
    border-top: 1px solid #cbd5e1;
    margin: 16px 0;
}
.cap-spacer { height: 14px; }
.cap-doc-footer-screen {
    margin-top: 24px;
    padding-top: 10px;
    border-top: 1px solid #cbd5e1;
    font-size: 8.2pt;
    color: var(--cap-text-muted);
    display: flex;
    justify-content: space-between;
    gap: 10px;
    flex-wrap: wrap;
}
\@media print {
    body { background: #ffffff; }
    .no-print { display: none !important; }
    .cap-sheet {
        max-width: none;
        margin: 0;
        padding: 0;
        border: none;
        border-radius: 0;
        box-shadow: none;
    }
    .cap-doc-footer-screen { display: none; }
}
\@media (max-width: 768px) {
    .cap-sheet {
        margin: 10px;
        padding: 16px;
    }
}
</style>
</head>
<body>
<div class="cap-topbar no-print">
    <div class="cap-topbar-meta">
        <strong>$hdr_run</strong>
        <span class="cap-topbar-badge">Perfil: $perfil_esc</span>
        <span class="cap-topbar-badge">v$ver_esc &bull; $date_esc</span>
    </div>
    <div class="cap-topbar-actions">
        <button type="button" class="cap-btn cap-btn-accent" onclick="window.print()">Imprimir / Guardar PDF</button>
    </div>
</div>
<main class="cap-sheet" id="capDocSheet">
    <div class="cap-doc-banner">
        <div class="cap-doc-org">$sub_esc</div>
        <div class="cap-doc-folio">FOLIO: $folio_esc &bull; v$ver_esc</div>
    </div>
    $body_html
    <div class="cap-doc-footer-screen">
        <span>$ftr_run_html</span>
        <span>Compilado: $built_at</span>
    </div>
</main>
</body>
</html>
HTML
}

# ------------------------------------------------------------------------------
# Sanitización Cero Basura: elimina imágenes huérfanas dentro de assets/<FOLIO>/
# que ya no estén referenciadas en el Markdown vigente del manual.
# ------------------------------------------------------------------------------
sub sanitizar_assets_manual {
    my ($folio, $referenciadas_ref) = @_;
    $folio //= '';
    $folio =~ s/[^A-Za-z0-9._-]//g;
    return [] if $folio eq '';

    my $cap_dir    = resolver_capacitacion_dir();
    my $assets_abs = abs_path(File::Spec->catdir($cap_dir, 'assets'));
    my $folio_dir  = File::Spec->catdir($cap_dir, 'assets', $folio);
    return [] unless $assets_abs && -d $folio_dir;

    my $folio_abs = abs_path($folio_dir) // '';
    return [] unless $folio_abs ne '' && index($folio_abs, $assets_abs) == 0;

    my %refs = (ref($referenciadas_ref) eq 'HASH') ? %$referenciadas_ref : ();
    my @purgadas = ();

    if (opendir(my $dh, $folio_abs)) {
        while (my $entry = readdir($dh)) {
            next if $entry =~ /^\./;
            next unless $entry =~ /\.(?:png|jpe?g|webp)$/i;
            my $rel_key = "$folio/$entry";
            next if $refs{$rel_key};
            my $fp = File::Spec->catfile($folio_abs, $entry);
            if (-f $fp && !-l $fp && unlink($fp)) {
                push @purgadas, $rel_key;
            }
        }
        closedir($dh);
    }

    return \@purgadas;
}

sub compilar_manual_html {
    my ($base_name, %opts) = @_;
    my $parsed = parsear_manual_md($base_name);
    return { ok => 0, error => "No se encontró el archivo fuente ${base_name}.md" } unless $parsed;

    my $limpiar = exists $opts{limpiar_huerfanas} ? $opts{limpiar_huerfanas} : 1;
    my %img_stats = (
        incrustadas   => 0,
        faltantes     => [],
        referenciadas => {},
    );

    my $html      = renderizar_manual_html5($parsed, \%img_stats);
    my $html_path = File::Spec->catfile(resolver_capacitacion_dir(), "${base_name}.html");

    open(my $fh, '>:encoding(UTF-8)', $html_path)
        or return { ok => 0, error => "No se pudo escribir $html_path: $!" };
    flock($fh, LOCK_EX);
    print $fh $html;
    flock($fh, LOCK_UN);
    close($fh);

    my $purgadas = [];
    if ($limpiar && ($parsed->{meta}{folio} // '') ne '') {
        $purgadas = sanitizar_assets_manual($parsed->{meta}{folio}, $img_stats{referenciadas});
    }

    return {
        ok                  => 1,
        base_name           => $base_name,
        html_path           => $html_path,
        html                => $html,
        meta                => $parsed->{meta},
        imagenes_incrustadas => $img_stats{incrustadas},
        imagenes_faltantes   => $img_stats{faltantes},
        imagenes_purgadas    => $purgadas,
    };
}

sub _fmt_bytes {
    my ($b) = @_;
    $b ||= 0;
    return sprintf('%.2f MB', $b / 1048576) if $b >= 1048576;
    return sprintf('%.1f KB', $b / 1024)    if $b >= 1024;
    return "$b B";
}

sub listar_manuales_capacitacion {
    my $dir = resolver_capacitacion_dir();
    my @out = ();
    return \@out unless -d $dir && opendir(my $dh, $dir);

    my @mds = ();
    while (my $entry = readdir($dh)) {
        next if $entry =~ /^\./;
        if ($entry =~ /^([A-Za-z0-9._-]+)\.md$/i) {
            push @mds, $1;
        }
    }
    closedir($dh);

    for my $base (sort @mds) {
        my $parsed = parsear_manual_md($base);
        next unless $parsed;
        my $m = $parsed->{meta} || {};

        my $md_p   = File::Spec->catfile($dir, "${base}.md");
        my $html_p = File::Spec->catfile($dir, "${base}.html");
        my $pdf_p  = File::Spec->catfile($dir, "${base}.pdf");

        # Si existe .md pero aún no se ha compilado el .html, generarlo automáticamente
        if (!-f $html_p) {
            compilar_manual_html($base);
        }

        my @st_md   = stat($md_p);
        my @st_html = -f $html_p ? stat($html_p) : ();
        my @st_pdf  = -f $pdf_p  ? stat($pdf_p)  : ();

        my $mtime_latest = $st_md[9] || 0;
        $mtime_latest = $st_html[9] if @st_html && ($st_html[9] || 0) > $mtime_latest;
        $mtime_latest = $st_pdf[9]  if @st_pdf  && ($st_pdf[9]  || 0) > $mtime_latest;

        push @out, {
            base_name         => $base,
            folio             => $m->{folio}    || $base,
            title             => $m->{title}    || $base,
            subtitle          => $m->{subtitle} || '',
            perfil            => $m->{perfil}   || 'General',
            version           => $m->{version}  || '1.0',
            date              => $m->{date}     || '',
            header_running    => $m->{header_running} || '',
            footer_running    => $m->{footer_running} || '',
            first_page_header => (($m->{first_page_header} // 'false') =~ /^(1|true|si|sí)$/i) ? 1 : 0,
            margins           => $m->{margins} || '26mm 18mm 22mm 18mm',
            tiene_html        => (-f $html_p ? 1 : 0),
            tiene_pdf         => (-f $pdf_p  ? 1 : 0),
            html_file         => "${base}.html",
            pdf_file          => "${base}.pdf",
            html_size_bytes   => @st_html ? int($st_html[7] || 0) : 0,
            html_size_legible => @st_html ? _fmt_bytes($st_html[7] || 0) : '—',
            pdf_size_bytes    => @st_pdf  ? int($st_pdf[7]  || 0) : 0,
            pdf_size_legible  => @st_pdf  ? _fmt_bytes($st_pdf[7]  || 0) : 'Pendiente',
            fecha_actualiz    => $mtime_latest ? strftime('%Y-%m-%d %H:%M', localtime($mtime_latest)) : 'N/A',
            mtime             => int($mtime_latest),
        };
    }

    return \@out;
}

1;
