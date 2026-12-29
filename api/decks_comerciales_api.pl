#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP;
use MIME::Base64 qw(decode_base64);
use Encode qw(decode_utf8 encode_utf8);
use FindBin;
use File::Spec;
use File::Basename;
use POSIX qw(strftime);

# Permitir carga de Decks PDF WYSIWYG en Base64 hasta 35 MB
$CGI::POST_MAX = 35 * 1024 * 1024;

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');

my $sd = check_session();
my $q  = $sd->{q} || CGI->new;

my $action     = lc($q->param('action') // 'list');
my $role       = $sd->{role}        // '';
my $usuario    = $sd->{usuario}     // 'Usuario';
my $id_empresa = $sd->{id_empresa}  // 0;
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $method     = uc($ENV{REQUEST_METHOD} // 'GET');

my $decks_dir = File::Spec->catdir($FindBin::Bin, '..', 'docs', 'decks_comerciales');
my $log_file  = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'decks_comerciales_movimientos.log');

# Determinar permiso CRUD requerido según acción
my $crud_req = 'R';
$crud_req = 'C' if $action eq 'create';
$crud_req = 'D' if $action eq 'delete';

my $rol_autorizado = ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') ? 1 : 0;
my $permiso_ok     = ($sd->{session_ok} && $rol_autorizado)
    ? utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', $crud_req, $id_usuario)
    : 0;

sub _responder_json {
    my ($status_hdr, $payload) = @_;
    print $q->header(
        -status        => $status_hdr,
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print JSON::PP->new->utf8(1)->encode($payload);
    exit;
}

if (!$permiso_ok) {
    if ($action eq 'view' || $action eq 'download' || $action eq 'log_view') {
        print $q->header(-status => '403 Forbidden', -type => 'text/plain', -charset => 'UTF-8');
        print "Acceso denegado.";
        exit;
    }
    _responder_json('403 Forbidden', {
        status  => 'error',
        message => 'Acceso denegado. Permisos insuficientes en Fuerza de Ventas.'
    });
}

sub _inferir_nivel {
    my ($fname) = @_;
    return 'Básico'     if $fname =~ /(?:basico|consultorio|individual)/i;
    return 'Intermedio' if $fname =~ /(?:intermedio|clinica|policlinica)/i;
    return 'Avanzado'   if $fname =~ /(?:avanzado|enterprise|hospital|clues|diamond)/i;
    return 'General';
}

sub _formatear_titulo {
    my ($fname) = @_;
    my $t = $fname;
    $t =~ s/\.(?:pdf|html)$//i;
    $t =~ s/[_-]+/ /g;
    $t =~ s/\s+/ /g;
    $t =~ s/^\s+|\s+$//g;
    return $t;
}

sub _formatear_tamano {
    my ($bytes) = @_;
    $bytes ||= 0;
    return sprintf('%.2f MB', $bytes / 1048576) if $bytes >= 1048576;
    return sprintf('%.1f KB', $bytes / 1024)    if $bytes >= 1024;
    return "$bytes B";
}

sub _uri_encode_simple {
    my ($str) = @_;
    $str =~ s/([^A-Za-z0-9._~-])/sprintf("%%%02X", ord($1))/ge;
    return $str;
}

sub _limpiar_campo_log {
    my ($val) = @_;
    $val //= '';
    $val =~ s/[\r\n]+/ /g;
    $val =~ s/\|/\//g;
    $val =~ s/^\s+|\s+$//g;
    return $val;
}

sub _registrar_movimiento {
    my ($accion_log, $deck_base, $archivos_ref, $detalle) = @_;
    my $ts = strftime('%Y-%m-%d %H:%M:%S', localtime());
    my $archivos_str = ref($archivos_ref) eq 'ARRAY' ? join(', ', @$archivos_ref) : ($archivos_ref // '');

    my $existe = (-e $log_file && -s $log_file) ? 1 : 0;
    if (open(my $lf, '>>:encoding(UTF-8)', $log_file)) {
        flock($lf, 2); # LOCK_EX
        if (!$existe) {
            print $lf "TIMESTAMP|ACCION|USUARIO|ROL|ID_USUARIO|DECK_BASE|ARCHIVOS|DETALLE\n";
        }
        print $lf join('|',
            $ts,
            _limpiar_campo_log($accion_log),
            _limpiar_campo_log($usuario),
            _limpiar_campo_log($role),
            _limpiar_campo_log($id_usuario),
            _limpiar_campo_log($deck_base),
            _limpiar_campo_log($archivos_str),
            _limpiar_campo_log($detalle)
        ) . "\n";
        close($lf);
    }
}

sub _leer_movimientos {
    my ($limit) = @_;
    $limit ||= 200;
    my @rows = ();
    if (-e $log_file && open(my $lf, '<:encoding(UTF-8)', $log_file)) {
        while (my $line = <$lf>) {
            chomp($line);
            next if $line =~ /^\s*$/ || $line =~ /^TIMESTAMP\|/;
            my @f = split(/\|/, $line, -1);
            next if @f < 7;
            push @rows, {
                timestamp  => $f[0] // '',
                accion     => $f[1] // '',
                usuario    => $f[2] // '',
                rol        => $f[3] // '',
                id_usuario => $f[4] // '',
                deck_base  => $f[5] // '',
                archivos   => $f[6] // '',
                detalle    => $f[7] // '',
            };
        }
        close($lf);
    }
    @rows = reverse @rows;
    if (@rows > $limit) {
        @rows = @rows[0 .. $limit - 1];
    }
    return \@rows;
}

sub _escape_html_basic {
    my ($s) = @_;
    $s //= '';
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    return $s;
}

# ==========================================================
# ACCIÓN: LISTAR DOCUMENTOS PDF Y HTML
# ==========================================================
if ($action eq 'list') {
    my @docs       = ();
    my $total_pdf  = 0;
    my $total_html = 0;

    my %pares_por_base = ();
    my %guiones_por_base = ();
    my @entries = ();

    if (-d $decks_dir && opendir(my $dh, $decks_dir)) {
        while (my $entry = readdir($dh)) {
            next if $entry =~ /^\./;
            my $full_path = File::Spec->catfile($decks_dir, $entry);
            next unless (-f $full_path && !-l $full_path);

            if ($entry =~ /^([A-Za-z0-9._-]+)\.guiones\.json$/i) {
                $guiones_por_base{$1} = 1;
                next;
            }
            if ($entry =~ /^([A-Za-z0-9._-]+)\.(pdf|html)$/i) {
                my ($base, $ext) = ($1, uc($2));
                $pares_por_base{$base}{$ext} = $entry;
                push @entries, [ $entry, $base, $ext, $full_path ];
            }
        }
        closedir($dh);
    }

    foreach my $item (@entries) {
        my ($entry, $base, $ext, $full_path) = @$item;
        my @st    = stat($full_path);
        my $size  = $st[7] // 0;
        my $mtime = $st[9] // 0;
        my $fecha = $mtime ? strftime('%Y-%m-%d %H:%M', localtime($mtime)) : 'N/A';

        $total_pdf++  if $ext eq 'PDF';
        $total_html++ if $ext eq 'HTML';

        my @hermanos = ();
        push @hermanos, $pares_por_base{$base}{PDF}  if $pares_por_base{$base}{PDF};
        push @hermanos, $pares_por_base{$base}{HTML} if $pares_por_base{$base}{HTML};

        my $encoded_file = _uri_encode_simple($entry);
        push @docs, {
            archivo        => $entry,
            base_name      => $base,
            titulo         => _formatear_titulo($entry),
            extension      => $ext,
            nivel          => _inferir_nivel($entry),
            tamano_bytes   => int($size),
            tamano_legible => _formatear_tamano($size),
            mtime          => int($mtime),
            fecha_mod      => $fecha,
            tiene_par      => (scalar(@hermanos) > 1 ? 1 : 0),
            archivos_par   => \@hermanos,
            tiene_guiones  => ($guiones_por_base{$base} ? 1 : 0),
            url_abrir      => "../api/decks_comerciales_api.pl?action=view&file=$encoded_file",
            url_descargar  => "../api/decks_comerciales_api.pl?action=download&file=$encoded_file",
        };
    }

    @docs = sort { ($b->{mtime} <=> $a->{mtime}) || (lc($a->{archivo}) cmp lc($b->{archivo})) } @docs;

    _responder_json('200 OK', {
        status     => 'success',
        total      => scalar(@docs),
        total_pdf  => $total_pdf,
        total_html => $total_html,
        documentos => \@docs,
    });
}

# ==========================================================
# ACCIÓN: OBTENER GUIONES DE CORREO Y WHATSAPP DE UN DECK
# ==========================================================
if ($action eq 'scripts') {
    my $raw_file = $q->param('file') // '';
    if ($raw_file eq '' || $raw_file =~ m{[/\\]|\.\.|\x00} || $raw_file !~ /^([A-Za-z0-9._-]+)\.(?:pdf|html)$/i) {
        _responder_json('400 Bad Request', { status => 'error', message => 'Nombre de archivo inválido.' });
    }

    my $base = $1;
    my $json_path = File::Spec->catfile($decks_dir, "$base.guiones.json");
    if (-e $json_path && -f $json_path && !-l $json_path) {
        local $/;
        if (open(my $fh, '<:raw', $json_path)) {
            my $raw = <$fh>;
            close($fh);
            my $decoded = eval { JSON::PP->new->utf8(1)->decode($raw) };
            if ($decoded && ref($decoded) eq 'HASH') {
                _responder_json('200 OK', {
                    status  => 'success',
                    found   => 1,
                    base    => $base,
                    guiones => $decoded,
                });
            }
        }
    }

    _responder_json('200 OK', {
        status  => 'success',
        found   => 0,
        base    => $base,
        guiones => undef,
    });
}

# ==========================================================
# ACCIÓN: CREAR PAQUETE DECK (HTML + PDF + GUIONES) [POST]
# ==========================================================
if ($action eq 'create') {
    if ($method ne 'POST') {
        _responder_json('405 Method Not Allowed', { status => 'error', message => 'Se requiere método POST.' });
    }

    my $raw_base     = decode_utf8($q->param('filename_base') // '');
    my $html_content = decode_utf8($q->param('html_content')  // '');
    my $pdf_b64      = $q->param('pdf_base64')                // '';
    my $guiones_raw  = decode_utf8($q->param('guiones_json')  // '');
    my $nivel_meta   = decode_utf8($q->param('nivel')         // '');
    my $detalle_meta = decode_utf8($q->param('detalle')       // '');

    # Sanitizar nombre base estrictamente
    $raw_base =~ s/[^A-Za-z0-9_-]+/_/g;
    $raw_base =~ s/_+/_/g;
    $raw_base =~ s/^_+|_+$//g;
    $raw_base = 'OSpulso_Deck_Comercial' unless length($raw_base);
    $raw_base = substr($raw_base, 0, 80);

    # Validar HTML obligatorio y bloquear etiquetas <script> inyectadas
    if (!length($html_content)) {
        _responder_json('400 Bad Request', { status => 'error', message => 'Contenido HTML requerido.' });
    }
    if (length(encode_utf8($html_content)) > 3 * 1024 * 1024) {
        _responder_json('400 Bad Request', { status => 'error', message => 'El documento HTML excede el límite de 3 MB.' });
    }
    if ($html_content =~ /<script\b/i) {
        _responder_json('400 Bad Request', { status => 'error', message => 'El HTML contiene etiquetas <script> no permitidas.' });
    }

    # Validar PDF obligatorio (ambos formatos siempre se generan juntos)
    $pdf_b64 =~ s/^data:application\/pdf(?:;[^,]*)?,//i;
    $pdf_b64 =~ s/\s+//g;
    if (!length($pdf_b64)) {
        _responder_json('400 Bad Request', { status => 'error', message => 'Contenido PDF requerido.' });
    }
    my $pdf_bin = decode_base64($pdf_b64);
    if (!defined($pdf_bin) || length($pdf_bin) < 100 || substr($pdf_bin, 0, 5) ne '%PDF-') {
        _responder_json('400 Bad Request', { status => 'error', message => 'Archivo PDF inválido o corrupto.' });
    }
    if (length($pdf_bin) > 25 * 1024 * 1024) {
        _responder_json('400 Bad Request', { status => 'error', message => 'El PDF excede el límite de 25 MB.' });
    }

    # Validar guiones JSON opcionales
    my $guiones_hash;
    if (length($guiones_raw)) {
        $guiones_hash = eval { JSON::PP->new->utf8(0)->decode($guiones_raw) };
        if (!$guiones_hash || ref($guiones_hash) ne 'HASH') {
            _responder_json('400 Bad Request', { status => 'error', message => 'Formato JSON de guiones inválido.' });
        }
    }

    mkdir $decks_dir unless -d $decks_dir;

    # Evitar sobrescritura accidental
    my $final_base = $raw_base;
    if (-e File::Spec->catfile($decks_dir, "$final_base.pdf") || -e File::Spec->catfile($decks_dir, "$final_base.html")) {
        my $stamp = strftime('%Y%m%d_%H%M%S', localtime());
        $final_base = "${raw_base}_${stamp}";
    }

    my $pdf_name  = "$final_base.pdf";
    my $html_name = "$final_base.html";
    my $json_name = "$final_base.guiones.json";

    my $pdf_path  = File::Spec->catfile($decks_dir, $pdf_name);
    my $html_path = File::Spec->catfile($decks_dir, $html_name);
    my $json_path = File::Spec->catfile($decks_dir, $json_name);

    # Guardar HTML
    my $fh_h;
    if (!open($fh_h, '>:encoding(UTF-8)', $html_path)) {
        _responder_json('500 Internal Server Error', { status => 'error', message => "No se pudo guardar HTML: $!" });
    }
    flock($fh_h, 2);
    print $fh_h $html_content;
    close($fh_h);

    # Guardar PDF
    my $fh_p;
    if (!open($fh_p, '>:raw', $pdf_path)) {
        unlink $html_path;
        _responder_json('500 Internal Server Error', { status => 'error', message => "No se pudo guardar PDF: $!" });
    }
    flock($fh_p, 2);
    print $fh_p $pdf_bin;
    close($fh_p);

    my @creados = ($pdf_name, $html_name);

    # Guardar sidecar de guiones Correo/WhatsApp/SPIN
    if ($guiones_hash) {
        if (open(my $fh_g, '>:raw', $json_path)) {
            flock($fh_g, 2);
            print $fh_g JSON::PP->new->utf8(1)->canonical(1)->encode($guiones_hash);
            close($fh_g);
            push @creados, $json_name;
        }
    }

    my $det = $detalle_meta || ($nivel_meta ? "Wizard ($nivel_meta)" : 'Wizard Comercial');
    _registrar_movimiento('CREAR', $final_base, \@creados, $det);

    my $enc_pdf  = _uri_encode_simple($pdf_name);
    my $enc_html = _uri_encode_simple($html_name);

    _responder_json('200 OK', {
        status            => 'success',
        message           => 'Deck comercial (PDF + HTML) y guiones creados correctamente.',
        base              => $final_base,
        pdf_file          => $pdf_name,
        html_file         => $html_name,
        url_abrir_pdf     => "../api/decks_comerciales_api.pl?action=view&file=$enc_pdf",
        url_descargar_pdf => "../api/decks_comerciales_api.pl?action=download&file=$enc_pdf",
        url_abrir_html    => "../api/decks_comerciales_api.pl?action=view&file=$enc_html",
        url_descargar_html => "../api/decks_comerciales_api.pl?action=download&file=$enc_html",
    });
}

# ==========================================================
# ACCIÓN: ELIMINAR PAQUETE DECK (PDF + HTML + GUIONES) [POST]
# ==========================================================
if ($action eq 'delete') {
    if ($method ne 'POST') {
        _responder_json('405 Method Not Allowed', { status => 'error', message => 'Se requiere método POST.' });
    }

    my $raw_file = $q->param('file') // '';
    if ($raw_file eq '' || $raw_file =~ m{[/\\]|\.\.|\x00} || $raw_file !~ /^([A-Za-z0-9._-]+)\.(?:pdf|html)$/i) {
        _responder_json('400 Bad Request', { status => 'error', message => 'Nombre de archivo inválido.' });
    }

    my $safe_file = File::Basename::basename($raw_file);
    $safe_file =~ /^([A-Za-z0-9._-]+)\.(?:pdf|html)$/i;
    my $base = $1;

    # Regla del negocio: eliminar siempre ambos archivos del par (PDF + HTML) y sus guiones asociados
    my @candidatos = ("$base.pdf", "$base.html", "$base.guiones.json");
    my @eliminados = ();
    my @errores    = ();

    foreach my $fname (@candidatos) {
        my $fpath = File::Spec->catfile($decks_dir, $fname);
        if (-e $fpath && -f $fpath && !-l $fpath) {
            if (unlink($fpath)) {
                push @eliminados, $fname;
            } else {
                push @errores, "$fname: $!";
            }
        }
    }

    if (!@eliminados && !@errores) {
        _responder_json('404 Not Found', { status => 'error', message => 'No se encontraron archivos para eliminar.' });
    }
    if (@errores) {
        _responder_json('500 Internal Server Error', {
            status  => 'error',
            message => 'Error al eliminar archivos: ' . join('; ', @errores),
            deleted => \@eliminados,
        });
    }

    _registrar_movimiento('ELIMINAR', $base, \@eliminados, "Eliminación de paquete completo desde $safe_file");

    _responder_json('200 OK', {
        status  => 'success',
        message => 'Documento y archivos asociados eliminados correctamente.',
        base    => $base,
        deleted => \@eliminados,
    });
}

# ==========================================================
# ACCIÓN: CONSULTAR LOG DE MOVIMIENTOS (JSON)
# ==========================================================
if ($action eq 'log') {
    my $rows = _leer_movimientos(200);
    _responder_json('200 OK', {
        status      => 'success',
        total       => scalar(@$rows),
        movimientos => $rows,
    });
}

# ==========================================================
# ACCIÓN: VISTA DIRECTA DEL LOG DE MOVIMIENTOS (HTML / TXT)
# ==========================================================
if ($action eq 'log_view') {
    my $fmt  = lc($q->param('format') // 'html');
    my $rows = _leer_movimientos(500);

    if ($fmt eq 'txt') {
        print $q->header(
            -type                => 'text/plain',
            -charset             => 'UTF-8',
            -Content_Disposition => 'inline; filename="decks_comerciales_movimientos.log"',
            -X_Content_Type_Options => 'nosniff'
        );
        print "TIMESTAMP|ACCION|USUARIO|ROL|ID_USUARIO|DECK_BASE|ARCHIVOS|DETALLE\n";
        foreach my $r (@$rows) {
            print join('|', $r->{timestamp}, $r->{accion}, $r->{usuario}, $r->{rol}, $r->{id_usuario}, $r->{deck_base}, $r->{archivos}, $r->{detalle}) . "\n";
        }
        exit;
    }

    print $q->header(
        -type                   => 'text/html',
        -charset                => 'UTF-8',
        -X_Content_Type_Options => 'nosniff',
        -Cache_Control          => 'private, no-cache'
    );

    my $tbody = '';
    if (@$rows) {
        foreach my $r (@$rows) {
            my $badge_cls = ($r->{accion} eq 'ELIMINAR') ? 'bg-danger' : 'bg-success';
            $tbody .= '<tr>'
                . '<td class="text-nowrap small fw-semibold">' . _escape_html_basic($r->{timestamp}) . '</td>'
                . '<td><span class="badge ' . $badge_cls . ' rounded-pill">' . _escape_html_basic($r->{accion}) . '</span></td>'
                . '<td class="small fw-bold">' . _escape_html_basic($r->{usuario}) . '</td>'
                . '<td class="small text-muted">' . _escape_html_basic($r->{rol}) . '</td>'
                . '<td class="small font-monospace">' . _escape_html_basic($r->{archivos}) . '</td>'
                . '<td class="small text-muted">' . _escape_html_basic($r->{detalle}) . '</td>'
                . '</tr>';
        }
    } else {
        $tbody = '<tr><td colspan="6" class="text-center py-5 text-muted">Aún no existen movimientos registrados en el log de Decks Comerciales.</td></tr>';
    }

    print <<HTML;
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Log de Movimientos - Deck Comercial OSpulso</title>
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.2/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.1/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/ospulso_master_v2.css?v=$^T">
</head>
<body class="bg-light">
    <div class="container py-4">
        <div class="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-3">
            <div>
                <h4 class="fw-bold mb-0 text-primary"><i class="bi bi-journal-text me-2"></i>Log de Movimientos — Deck Comercial</h4>
                <p class="text-muted small mb-0">Bitácora auditable de creaciones y eliminaciones de paquetes comerciales (RBAC Fuerza de Ventas)</p>
            </div>
            <div class="d-flex gap-2">
                <a href="decks_comerciales_api.pl?action=log_view&format=txt" target="_blank" rel="noopener" class="btn btn-sm btn-outline-secondary rounded-pill px-3 fw-semibold"><i class="bi bi-filetype-txt me-1"></i>Ver TXT plano</a>
                <a href="../views/crm_ventas.pl?seccion=deck_comercial" class="btn btn-sm btn-blue-deep rounded-pill px-3 fw-bold"><i class="bi bi-arrow-left me-1"></i>Volver a Deck Comercial</a>
            </div>
        </div>
        <div class="card card-medentia-aura border-0 shadow-sm rounded-4">
            <div class="card-body p-0">
                <div class="table-responsive">
                    <table class="table table-hover align-middle mb-0">
                        <thead class="table-light">
                            <tr>
                                <th class="small text-uppercase text-muted">Fecha y Hora</th>
                                <th class="small text-uppercase text-muted">Acción</th>
                                <th class="small text-uppercase text-muted">Usuario</th>
                                <th class="small text-uppercase text-muted">Rol</th>
                                <th class="small text-uppercase text-muted">Archivos Afectados</th>
                                <th class="small text-uppercase text-muted">Detalle</th>
                            </tr>
                        </thead>
                        <tbody>
                            $tbody
                        </tbody>
                    </table>
                </div>
            </div>
        </div>
    </div>
</body>
</html>
HTML
    exit;
}

# ==========================================================
# ACCIÓN: ABRIR (INLINE) O DESCARGAR (ATTACHMENT)
# ==========================================================
if ($action eq 'view' || $action eq 'download') {
    my $raw_file = $q->param('file') // '';

    # Blindaje estricto anti Path Traversal e inyección de nombres
    if ($raw_file eq '' || $raw_file =~ m{[/\\]|\.\.|\x00} || $raw_file !~ /^[A-Za-z0-9._-]+\.(pdf|html)$/i) {
        print $q->header(-status => '400 Bad Request', -type => 'text/plain', -charset => 'UTF-8');
        print "Nombre de archivo inválido.";
        exit;
    }

    my $ext       = lc($1);
    my $safe_file = File::Basename::basename($raw_file);
    my $abs_path  = File::Spec->catfile($decks_dir, $safe_file);

    if (!-e $abs_path || !-f $abs_path || -l $abs_path) {
        print $q->header(-status => '404 Not Found', -type => 'text/plain', -charset => 'UTF-8');
        print "Documento comercial no encontrado.";
        exit;
    }

    my $mime = ($ext eq 'pdf') ? 'application/pdf' : 'text/html; charset=UTF-8';
    my $disp = ($action eq 'download')
        ? qq{attachment; filename="$safe_file"}
        : qq{inline; filename="$safe_file"};
    my $size = -s $abs_path;

    print $q->header(
        -type                    => $mime,
        -Content_length          => $size,
        -Content_Disposition     => $disp,
        -X_Content_Type_Options  => 'nosniff',
        -Cache_Control           => 'private, no-cache'
    );

    open(my $fh, '<', $abs_path) or exit;
    binmode $fh;
    binmode STDOUT;
    my $buffer;
    while (read($fh, $buffer, 16384)) {
        print $buffer;
    }
    close($fh);
    exit;
}

_responder_json('400 Bad Request', {
    status  => 'error',
    message => 'Acción no soportada.'
});
