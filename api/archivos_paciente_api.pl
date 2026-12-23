#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP ();
use Encode qw(decode encode_utf8);
use File::Spec;
use File::Path qw(make_path);
use FindBin;
use Fcntl qw(:flock);
use Digest::SHA qw(sha256_hex);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
use utils::db_manager qw(actualizar_archivo);
use utils::tenant_vault qw(resolver_tabla_por_paciente);

# CRÍTICO en Windows/CGI multipart: STDIN y STDOUT en modo binario (:raw)
# antes de instanciar CGI->new (nunca usar "use open qw(:std :utf8)" en endpoints de upload).
binmode STDIN,  ':raw';
binmode STDOUT, ':raw';

# Permite lotes de carga múltiple (límite estricto por archivo: 10 MB)
$CGI::POST_MAX = 1024 * 1024 * 80;
my $MAX_FILE_BYTES = 10 * 1024 * 1024; # 10 MB exactos por archivo

my $JSON_ENCODER = JSON::PP->new->utf8(1);
sub _to_json { return $JSON_ENCODER->encode($_[0]); }

my %ALLOWED_EXT_MIME = (
    pdf  => 'application/pdf',
    jpg  => 'image/jpeg',
    jpeg => 'image/jpeg',
    png  => 'image/png',
    webp => 'image/webp',
    doc  => 'application/msword',
    docx => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
);

my $q = CGI->new;
if ($q->cgi_error) {
    print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '413 Payload Too Large');
    print _to_json({ ok => 0, error => 'La solicitud excede el tamaño máximo permitido por el servidor.' });
    exit;
}

my $sd = check_session($q);
unless ($sd && $sd->{session_ok}) {
    print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '401 Unauthorized');
    print _to_json({ ok => 0, error => 'Sesión no válida o expirada.' });
    exit;
}

my $usuario_sesion    = $sd->{usuario}    || 'Usuario';
my $id_medico_sesion  = $sd->{id_medico}  // $sd->{id_registro} // '';
my $id_empresa_sesion = $sd->{id_empresa} // 0;
my $role_sesion       = $sd->{role}       // '';
my $id_usuario_sesion = $sd->{id_usuario} // $sd->{id_registro} // '';

my $accion      = $q->param('accion') || $q->param('action') || 'list';
my $id_paciente = $q->param('id_paciente') || $q->param('id') || '';
$id_paciente =~ s/[^\w\-]//g;

sub _json_error {
    my ($status, $msg) = @_;
    print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => $status);
    print _to_json({ ok => 0, error => $msg });
    exit;
}

# --- GUARDIA API-RBAC ESTRICTA ---
# Subir y Eliminar: ROL MEDICO EXCLUSIVAMENTE + permiso C/D en 'pacientes'
if ($accion eq 'upload') {
    my $ok_med = ($role_sesion eq 'Medico')
        && utils::permisos_utils::tiene_permiso_modulo($id_empresa_sesion, $role_sesion, 'pacientes', 'C', $id_usuario_sesion);
    _json_error('403 Forbidden', 'Acceso denegado: solo el rol Médico autorizado puede subir archivos al expediente.') unless $ok_med;
} elsif ($accion eq 'delete') {
    my $ok_med = ($role_sesion eq 'Medico')
        && utils::permisos_utils::tiene_permiso_modulo($id_empresa_sesion, $role_sesion, 'pacientes', 'D', $id_usuario_sesion);
    _json_error('403 Forbidden', 'Acceso denegado: solo el rol Médico autorizado puede eliminar archivos del expediente.') unless $ok_med;
} elsif ($accion eq 'list' || $accion eq 'view') {
    my $ok_read = ($role_sesion eq 'Paciente')
        ? 1
        : utils::permisos_utils::tiene_permiso_modulo($id_empresa_sesion, $role_sesion, 'pacientes', 'R', $id_usuario_sesion);
    _json_error('403 Forbidden', 'Sin permiso RBAC para consultar archivos del expediente.') unless $ok_read;
} else {
    _json_error('400 Bad Request', 'Acción no reconocida.');
}

_json_error('400 Bad Request', 'ID de paciente requerido.') unless $id_paciente;

my $dat_dir     = File::Spec->catdir($FindBin::Bin, '..', 'dat');
my $storage_dir = File::Spec->catdir($dat_dir, 'archivos_pacientes');
my $pac_dir     = File::Spec->catdir($storage_dir, $id_paciente);
my $meta_file   = resolver_tabla_por_paciente($id_paciente, $id_empresa_sesion, 'archivos_pacientes.dat', dat_dir => $dat_dir, auto_create => 1);
my $CABECERA    = 'id_archivo|id_paciente|id_empresa|categoria|nombre_original|nombre_fisico|mime_type|tamano_bytes|descripcion|subido_por|id_medico|fecha_subida|activo';

sub _leer_archivos_dat {
    my @rows = ();
    return \@rows unless -e $meta_file;
    if (open(my $fh, '<:encoding(UTF-8)', $meta_file)) {
        my $hdr = <$fh>;
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @c = split(/\|/, $ln, -1);
            next unless scalar(@c) >= 13;
            push @rows, {
                id_archivo      => $c[0],
                id_paciente     => $c[1],
                id_empresa      => $c[2],
                categoria       => $c[3],
                nombre_original => $c[4],
                nombre_fisico   => $c[5],
                mime_type       => $c[6],
                tamano_bytes    => int($c[7] || 0),
                descripcion     => $c[8],
                subido_por      => $c[9],
                id_medico       => $c[10],
                fecha_subida    => $c[11],
                activo          => int($c[12] // 1),
            };
        }
        close($fh);
    }
    return \@rows;
}

sub _sanitizar_campo {
    my ($v) = @_;
    $v //= '';
    if (!utf8::is_utf8($v)) {
        eval { $v = decode('UTF-8', $v, Encode::FB_DEFAULT); };
    }
    $v =~ s/\|/ /g;
    $v =~ s/[\r\n]+/ /g;
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub _formatear_tamano {
    my ($b) = @_;
    $b = int($b || 0);
    return sprintf('%.2f MB', $b / (1024 * 1024)) if $b >= 1024 * 1024;
    return sprintf('%.1f KB', $b / 1024) if $b >= 1024;
    return "$b B";
}

# --- ACCIÓN: LIST ---
if ($accion eq 'list') {
    my $todos = _leer_archivos_dat();
    my @propios = grep {
        $_->{activo} == 1 && $_->{id_paciente} eq $id_paciente
    } @$todos;
    @propios = sort { ($b->{fecha_subida} cmp $a->{fecha_subida}) || ($b->{id_archivo} cmp $a->{id_archivo}) } @propios;

    my @out = map {
        my $it = $_;
        {
            %$it,
            tamano_legible => _formatear_tamano($it->{tamano_bytes}),
            url_view       => "../api/archivos_paciente_api.pl?accion=view&id_archivo=$it->{id_archivo}&id_paciente=$id_paciente",
            url_download   => "../api/archivos_paciente_api.pl?accion=view&download=1&id_archivo=$it->{id_archivo}&id_paciente=$id_paciente",
        }
    } @propios;

    print $q->header(-type => 'application/json', -charset => 'UTF-8');
    print _to_json({
        ok          => 1,
        id_paciente => $id_paciente,
        total       => scalar(@out),
        archivos    => \@out,
    });
    exit;
}

# --- ACCIÓN: VIEW (PROXY AUTENTICADO NOM-004) ---
if ($accion eq 'view') {
    my $id_archivo = $q->param('id_archivo') || '';
    $id_archivo =~ s/[^\w\-]//g;
    my $download = ($q->param('download') || '') eq '1' ? 1 : 0;

    _json_error('400 Bad Request', 'ID de archivo requerido.') unless $id_archivo;

    my $todos = _leer_archivos_dat();
    my ($item) = grep { $_->{activo} == 1 && $_->{id_archivo} eq $id_archivo && $_->{id_paciente} eq $id_paciente } @$todos;
    _json_error('404 Not Found', 'Archivo no encontrado en el expediente.') unless $item;

    my $fisico = $item->{nombre_fisico};
    $fisico =~ s{[^A-Za-z0-9._\-]}{}g;
    my $ruta = File::Spec->catfile($pac_dir, $fisico);
    _json_error('404 Not Found', 'Recurso físico no disponible en disco.') unless -f $ruta;

    my $mime = $item->{mime_type} || 'application/octet-stream';
    my $is_office = ($mime =~ /msword|wordprocessingml/i) ? 1 : 0;
    my $disp = ($download || $is_office) ? 'attachment' : 'inline';
    my $safe_name = $item->{nombre_original} || $fisico;
    $safe_name =~ s/["\r\n\\\/]//g;

    if (open(my $fh_bin, '<:raw', $ruta)) {
        print "Content-Type: $mime\r\n";
        print "X-Content-Type-Options: nosniff\r\n";
        print "Cache-Control: private, no-store, max-age=0\r\n";
        print "Content-Disposition: $disp; filename=\"$safe_name\"\r\n\r\n";
        my $buf;
        while (read($fh_bin, $buf, 65536)) {
            print $buf;
        }
        close($fh_bin);
        exit;
    }
    _json_error('500 Internal Server Error', 'No se pudo leer el archivo solicitado.');
}

# --- ACCIÓN: UPLOAD (CARGA MÚLTIPLE <= 10 MB POR ARCHIVO · SOLO MÉDICO) ---
if ($accion eq 'upload') {
    my $descripcion = _sanitizar_campo($q->param('descripcion') || '');
    my $categoria   = _sanitizar_campo($q->param('categoria')   || 'OTROS');
    $categoria = 'OTROS' unless $categoria =~ /^(OTROS|LAB|PACS|LEGAL)$/;

    my @nombres_raw = ();
    my @handles     = ();
    foreach my $field ('archivos', 'archivos[]', 'archivo') {
        my @f_names   = $q->multi_param($field);
        my @f_handles = $q->upload($field);
        if (@f_handles) {
            for my $i (0 .. $#f_handles) {
                next unless defined $f_handles[$i];
                push @handles, $f_handles[$i];
                push @nombres_raw, (defined $f_names[$i] ? "$f_names[$i]" : 'archivo');
            }
        }
    }

    _json_error('400 Bad Request', 'Selecciona al menos un archivo para subir.') unless @handles;

    make_path($pac_dir) unless -d $pac_dir;

    my ($sec,$min,$hour,$mday,$mon,$year) = localtime(time);
    my $fecha_hoy = sprintf('%04d-%02d-%02d %02d:%02d', $year + 1900, $mon + 1, $mday, $hour, $min);

    my @subidos    = ();
    my @rechazados = ();
    my @nuevas_filas = ();

    for my $idx (0 .. $#handles) {
        my $fh_up = $handles[$idx];
        my $orig  = $nombres_raw[$idx] || 'documento';
        $orig =~ s{^.*[/\\]}{}g;
        $orig = _sanitizar_campo($orig);
        $orig ||= 'documento';

        my ($ext) = ($orig =~ /\.([A-Za-z0-9]+)$/);
        $ext = lc($ext || '');

        unless ($ext && exists $ALLOWED_EXT_MIME{$ext}) {
            push @rechazados, { nombre => $orig, motivo => "Formato no permitido (.$ext). Permitidos: PDF, JPG, PNG, WEBP, DOC, DOCX." };
            next;
        }

        my $bytes_data = '';
        my $chunk;
        my $total_len = 0;
        my $excede = 0;
        binmode $fh_up, ':raw';
        while (my $n = read($fh_up, $chunk, 65536)) {
            $total_len += $n;
            if ($total_len > $MAX_FILE_BYTES) {
                $excede = 1;
                last;
            }
            $bytes_data .= $chunk;
        }

        if ($excede) {
            push @rechazados, { nombre => $orig, motivo => 'Excede el límite máximo de 10 MB por archivo.' };
            next;
        }
        if ($total_len == 0) {
            push @rechazados, { nombre => $orig, motivo => 'El archivo está vacío (0 bytes).' };
            next;
        }

        my $rand_hex   = substr(sha256_hex(encode_utf8(time() . $$ . $idx . rand() . $orig)), 0, 8);
        my $id_archivo = 'ARC-' . time() . '-' . uc($rand_hex);
        my $fisico     = "${id_archivo}.${ext}";
        my $dest_path  = File::Spec->catfile($pac_dir, $fisico);

        if (open(my $fh_out, '>:raw', $dest_path)) {
            flock($fh_out, LOCK_EX);
            print $fh_out $bytes_data;
            flock($fh_out, LOCK_UN);
            close($fh_out);
        } else {
            push @rechazados, { nombre => $orig, motivo => 'Error al guardar el archivo en el servidor.' };
            next;
        }

        my $mime = $ALLOWED_EXT_MIME{$ext};
        my $fila = join('|',
            $id_archivo,
            $id_paciente,
            $id_empresa_sesion,
            $categoria,
            $orig,
            $fisico,
            $mime,
            $total_len,
            $descripcion,
            _sanitizar_campo($usuario_sesion),
            _sanitizar_campo($id_medico_sesion),
            $fecha_hoy,
            1
        );
        push @nuevas_filas, $fila;
        push @subidos, {
            id_archivo      => $id_archivo,
            nombre_original => $orig,
            mime_type       => $mime,
            tamano_bytes    => $total_len,
            tamano_legible  => _formatear_tamano($total_len),
            fecha_subida    => $fecha_hoy,
        };
    }

    if (@nuevas_filas) {
        my @existentes = ();
        if (-e $meta_file && open(my $fh_r, '<:encoding(UTF-8)', $meta_file)) {
            my $h = <$fh_r>;
            while (my $ln = <$fh_r>) {
                $ln =~ s/\r?\n$//;
                next if $ln =~ /^\s*$/;
                push @existentes, $ln;
            }
            close($fh_r);
        }
        push @existentes, @nuevas_filas;
        utils::db_manager::actualizar_archivo($meta_file, $CABECERA, \@existentes);
    }

    print $q->header(-type => 'application/json', -charset => 'UTF-8');
    print _to_json({
        ok         => (@subidos > 0 ? 1 : 0),
        subidos    => \@subidos,
        rechazados => \@rechazados,
        msg        => scalar(@subidos) . ' archivo(s) cargado(s)' . (@rechazados ? (', ' . scalar(@rechazados) . ' rechazado(s)') : ''),
    });
    exit;
}

# --- ACCIÓN: DELETE (SOLO MÉDICO) ---
if ($accion eq 'delete') {
    my $id_archivo = $q->param('id_archivo') || '';
    $id_archivo =~ s/[^\w\-]//g;
    _json_error('400 Bad Request', 'ID de archivo requerido.') unless $id_archivo;

    my $encontrado = 0;
    my $fisico_del = '';
    my @restantes  = ();

    if (-e $meta_file && open(my $fh_r, '<:encoding(UTF-8)', $meta_file)) {
        my $h = <$fh_r>;
        while (my $ln = <$fh_r>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @c = split(/\|/, $ln, -1);
            if (scalar(@c) >= 13 && $c[0] eq $id_archivo && $c[1] eq $id_paciente) {
                $encontrado = 1;
                $fisico_del = $c[5];
                next;
            }
            push @restantes, $ln;
        }
        close($fh_r);
    }

    _json_error('404 Not Found', 'Archivo no encontrado para eliminar.') unless $encontrado;

    utils::db_manager::actualizar_archivo($meta_file, $CABECERA, \@restantes);

    if ($fisico_del) {
        $fisico_del =~ s{[^A-Za-z0-9._\-]}{}g;
        my $ruta_del = File::Spec->catfile($pac_dir, $fisico_del);
        unlink($ruta_del) if -f $ruta_del;
    }

    print $q->header(-type => 'application/json', -charset => 'UTF-8');
    print _to_json({ ok => 1, msg => 'Archivo eliminado del expediente exitosamente.' });
    exit;
}

1;
