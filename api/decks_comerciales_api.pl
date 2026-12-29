#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP;
use FindBin;
use File::Spec;
use File::Basename;
use POSIX qw(strftime);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');

my $sd = check_session();
my $q  = $sd->{q} || CGI->new;

my $action     = lc($q->param('action') // 'list');
my $role       = $sd->{role}       // '';
my $id_empresa = $sd->{id_empresa} // 0;
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';

# Validación estricta API-RBAC (Sesión + Rol Comercial/Admin Global + Permiso Híbrido 5 parámetros)
my $rol_autorizado = ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') ? 1 : 0;
my $permiso_ok     = ($sd->{session_ok} && $rol_autorizado)
    ? utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_ventas', 'R', $id_usuario)
    : 0;

if (!$permiso_ok) {
    if ($action eq 'list') {
        print $q->header(-status => '403 Forbidden', -type => 'application/json', -charset => 'UTF-8');
        print JSON::PP->new->utf8(1)->encode({
            status  => 'error',
            message => 'Acceso denegado. Sección exclusiva para Fuerza de Ventas.'
        });
    } else {
        print $q->header(-status => '403 Forbidden', -type => 'text/plain', -charset => 'UTF-8');
        print "Acceso denegado.";
    }
    exit;
}

my $decks_dir = File::Spec->catdir($FindBin::Bin, '..', 'docs', 'decks_comerciales');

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

# ==========================================================
# ACCIÓN: LISTAR DOCUMENTOS PDF Y HTML
# ==========================================================
if ($action eq 'list') {
    my @docs       = ();
    my $total_pdf  = 0;
    my $total_html = 0;

    if (-d $decks_dir && opendir(my $dh, $decks_dir)) {
        while (my $entry = readdir($dh)) {
            next if $entry =~ /^\./;
            next unless $entry =~ /^[A-Za-z0-9._-]+\.(pdf|html)$/i;

            my $ext = uc($1);
            my $full_path = File::Spec->catfile($decks_dir, $entry);
            next unless (-f $full_path && !-l $full_path);

            my @st    = stat($full_path);
            my $size  = $st[7] // 0;
            my $mtime = $st[9] // 0;
            my $fecha = $mtime ? strftime('%Y-%m-%d %H:%M', localtime($mtime)) : 'N/A';

            $total_pdf++  if $ext eq 'PDF';
            $total_html++ if $ext eq 'HTML';

            my $encoded_file = _uri_encode_simple($entry);
            push @docs, {
                archivo        => $entry,
                titulo         => _formatear_titulo($entry),
                extension      => $ext,
                nivel          => _inferir_nivel($entry),
                tamano_bytes   => int($size),
                tamano_legible => _formatear_tamano($size),
                mtime          => int($mtime),
                fecha_mod      => $fecha,
                url_abrir      => "../api/decks_comerciales_api.pl?action=view&file=$encoded_file",
                url_descargar  => "../api/decks_comerciales_api.pl?action=download&file=$encoded_file",
            };
        }
        closedir($dh);
    }

    @docs = sort { ($b->{mtime} <=> $a->{mtime}) || (lc($a->{archivo}) cmp lc($b->{archivo})) } @docs;

    print $q->header(
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print JSON::PP->new->utf8(1)->encode({
        status     => 'success',
        total      => scalar(@docs),
        total_pdf  => $total_pdf,
        total_html => $total_html,
        documentos => \@docs,
    });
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

print $q->header(-status => '400 Bad Request', -type => 'application/json', -charset => 'UTF-8');
print JSON::PP->new->utf8(1)->encode({
    status  => 'error',
    message => 'Acción no soportada.'
});
exit;
