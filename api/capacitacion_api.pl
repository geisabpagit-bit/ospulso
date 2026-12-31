#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP;
use MIME::Base64 qw(decode_base64);
use Encode qw(decode_utf8);
use Fcntl qw(:flock);
use FindBin;
use File::Spec;
use POSIX qw(strftime);

binmode STDIN,  ':raw';
binmode STDOUT, ':raw';
$CGI::POST_MAX = 30 * 1024 * 1024; # Permite PDF Base64 hasta 25 MB

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    registrar_auditoria_crm
);
use utils::capacitacion_compiler qw(
    resolver_capacitacion_dir
    compilar_manual_html
    listar_manuales_capacitacion
);

my $q_in = CGI->new;
if ($q_in->cgi_error) {
    print $q_in->header(-type => 'application/json', -charset => 'UTF-8', -status => '413 Payload Too Large');
    print JSON::PP->new->utf8(1)->encode({ status => 'error', code => 413, message => 'El archivo PDF excede el tamaño máximo permitido.' });
    exit;
}

my $sd = check_session($q_in);
my $q  = $sd->{q} || $q_in;

sub _p {
    my ($name, $default) = @_;
    my $v = $q->param($name);
    return $default // '' unless defined $v;
    $v = eval { decode_utf8($v) } // $v unless utf8::is_utf8($v);
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub _json_out {
    my ($ref, $status_hdr) = @_;
    $status_hdr ||= '200 OK';
    print $q->header(
        -status        => $status_hdr,
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print JSON::PP->new->utf8(1)->encode($ref);
    exit;
}

sub _uri_enc {
    my ($s) = @_;
    $s //= '';
    $s =~ s/([^A-Za-z0-9._~-])/sprintf("%%%02X", ord($1))/ge;
    return $s;
}

my $action   = lc(_p('action', 'list'));
my $perm_req = ($action eq 'rebuild' || $action eq 'save_pdf') ? 'U' : 'R';

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_capacitacion', $perm_req);
unless ($ok_rbac) {
    if ($action eq 'view' || $action eq 'download') {
        print $q->header(-status => '403 Forbidden', -type => 'text/plain', -charset => 'UTF-8');
        print 'Acceso denegado.';
        exit;
    }
    _json_out({ status => 'error', code => 403, message => $msg_rbac }, '403 Forbidden');
}

asegurar_repositorio_crm();

my $usuario = $sd->{usuario} // 'Usuario';
my $role    = $sd->{role} // '';
my $cap_dir = resolver_capacitacion_dir();

# Catálogo de matriz de acciones por perfil (para vista previa rápida en Drawer)
my %MATRIZ_PERFIL = (
    'Ejecutivo Ventas' => {
        resumen => 'Prospección, alta técnica de organizaciones, sincronización desacoplada y operación comercial/posventa de cartera propia.',
        permitido => [
            'Registrar nuevas organizaciones en CRM Ventas (Configurador SaaS) y generar Deck Comercial (HTML/PDF/Guiones).',
            'Ejecutar "Sincronizar Tenants" (solo-lectura) en Clientes y Prospectos para incorporar cartera a /dat/crm/.',
            'Administrar Suscripciones 1:N, Cobranza SaaS aislada, Comprobantes PDF, Comunicaciones (11 plantillas) y Tickets con adjuntos (3 x 5 MB/envío).',
            'Aplicar Soft Delete (archivar/restaurar) sobre clientes de su cartera y exportar los 10 Reportes Gerenciales propios.',
            'Consultar y recompilar en vivo este manual de capacitación en HTML5 y PDF.',
        ],
        restringido => [
            'Prohibido ejecutar Hard Delete definitivo de organizaciones (exclusivo Administrador Global).',
            'Prohibido bloquear, suspender o alterar el Tenant Satélite productivo #723800 y su sucursal #965257.',
            'Sin acceso a carteras de otros ejecutivos ni a la gobernanza de Config. & Cron / SYNC_ACCESO_NEGOCIOS.',
        ],
    },
);

# ==============================================================================
# 1. VER / DESCARGAR MANUAL (HTML5 O PDF POR PROXY AUTENTICADO)
# ==============================================================================
if ($action eq 'view' || $action eq 'download') {
    my $raw_file = _p('file', '');
    if ($raw_file eq '' || $raw_file =~ m{[/\\]|\.\.|\x00} || $raw_file !~ /^([A-Za-z0-9._-]+)\.(html|pdf)$/i) {
        print $q->header(-status => '400 Bad Request', -type => 'text/plain', -charset => 'UTF-8');
        print 'Archivo inválido.';
        exit;
    }
    my ($base, $ext) = ($1, lc($2));
    my $fp = File::Spec->catfile($cap_dir, $raw_file);

    # Si piden HTML y aún no existe en disco, compilarlo al vuelo desde el .md
    if ($ext eq 'html' && !-f $fp) {
        compilar_manual_html($base);
    }

    unless (-f $fp) {
        print $q->header(-status => '404 Not Found', -type => 'text/plain', -charset => 'UTF-8');
        print 'Documento de capacitación no encontrado. Usa el botón Actualizar para generarlo.';
        exit;
    }

    my $mime = ($ext eq 'pdf') ? 'application/pdf' : 'text/html; charset=UTF-8';
    my $disp = ($action eq 'download') ? 'attachment' : 'inline';
    my $safe = $raw_file;
    $safe =~ s/["\r\n\\\/]//g;

    if (open(my $fh, '<:raw', $fp)) {
        print "Content-Type: $mime\r\n";
        print "X-Content-Type-Options: nosniff\r\n";
        print "Cache-Control: private, no-store, max-age=0\r\n";
        print "Content-Disposition: $disp; filename=\"$safe\"\r\n\r\n";
        my $buf;
        while (read($fh, $buf, 65536)) {
            print $buf;
        }
        close($fh);
        exit;
    }
    print $q->header(-status => '500 Internal Server Error', -type => 'text/plain', -charset => 'UTF-8');
    print 'Error al leer el documento.';
    exit;
}

# ==============================================================================
# 2. RECOMPILAR MANUAL DESDE FUENTE .MD -> HTML5 EN VIVO [POST]
# ==============================================================================
if ($action eq 'rebuild') {
    my $base = _p('base_name', '');
    $base =~ s/[^A-Za-z0-9._-]//g;
    _json_out({ status => 'error', message => 'Identificador de manual requerido.' }, '400 Bad Request')
        unless $base ne '';

    my $res = compilar_manual_html($base);
    _json_out({ status => 'error', message => $res->{error} }, '404 Not Found') unless $res->{ok};

    my $n_inc = $res->{imagenes_incrustadas} // 0;
    my $n_pur = scalar(@{$res->{imagenes_purgadas} || []});

    registrar_auditoria_crm(
        usuario    => $usuario,
        rol        => $role,
        entidad    => 'CAPACITACION',
        id_entidad => ($res->{meta}{folio} || $base),
        accion     => 'REBUILD_HTML5',
        motivo     => "Recompilación bajo demanda del manual $base desde fuente Markdown",
        detalle    => {
            base_name            => $base,
            version              => ($res->{meta}{version} || '1.0'),
            perfil               => ($res->{meta}{perfil}  || 'General'),
            imagenes_incrustadas => $n_inc,
            imagenes_purgadas    => ($res->{imagenes_purgadas} || []),
        },
    );

    my $extra_gc = $n_pur > 0 ? " ($n_pur imagen(es) huérfana(s) sanitizada(s))" : '';
    _json_out({
        status               => 'success',
        base_name            => $base,
        meta                 => $res->{meta},
        html                 => $res->{html},
        imagenes_incrustadas => $n_inc,
        imagenes_purgadas    => ($res->{imagenes_purgadas} || []),
        message              => "Manual HTML5 ($base) recompilado desde su fuente de verdad$extra_gc.",
    });
}

# ==============================================================================
# 3. GUARDAR PDF 1:1 REGENERADO DESDE HTML5 [POST]
# ==============================================================================
if ($action eq 'save_pdf') {
    my $base    = _p('base_name', '');
    my $pdf_b64 = $q->param('pdf_base64') // '';
    $base =~ s/[^A-Za-z0-9._-]//g;

    _json_out({ status => 'error', message => 'Manual inválido.' }, '400 Bad Request')
        unless $base ne '' && -f File::Spec->catfile($cap_dir, "${base}.md");

    $pdf_b64 =~ s/^data:application\/pdf(?:;[^,]*)?,//i;
    $pdf_b64 =~ s/\s+//g;
    _json_out({ status => 'error', message => 'Contenido PDF requerido.' }, '400 Bad Request')
        unless length($pdf_b64);

    my $pdf_bin = decode_base64($pdf_b64);
    if (!defined $pdf_bin || length($pdf_bin) < 100 || substr($pdf_bin, 0, 5) ne '%PDF-') {
        _json_out({ status => 'error', message => 'El PDF recibido no es válido.' }, '400 Bad Request');
    }
    if (length($pdf_bin) > 25 * 1024 * 1024) {
        _json_out({ status => 'error', message => 'El PDF excede el tamaño máximo de 25 MB.' }, '413 Payload Too Large');
    }

    my $pdf_path = File::Spec->catfile($cap_dir, "${base}.pdf");
    open(my $fh, '>:raw', $pdf_path)
        or _json_out({ status => 'error', message => "No se pudo guardar el PDF: $!" }, '500 Internal Server Error');
    flock($fh, LOCK_EX);
    print $fh $pdf_bin;
    flock($fh, LOCK_UN);
    close($fh);

    registrar_auditoria_crm(
        usuario    => $usuario,
        rol        => $role,
        entidad    => 'CAPACITACION',
        id_entidad => $base,
        accion     => 'UPDATE_PDF',
        motivo     => "Actualización 1:1 del PDF de capacitación ($base.pdf)",
        detalle    => { bytes => length($pdf_bin) },
    );

    my $enc_pdf = _uri_enc("${base}.pdf");
    _json_out({
        status            => 'success',
        base_name         => $base,
        pdf_file          => "${base}.pdf",
        tamano_bytes      => length($pdf_bin),
        url_abrir_pdf     => "../api/capacitacion_api.pl?action=view&file=$enc_pdf",
        url_descargar_pdf => "../api/capacitacion_api.pl?action=download&file=$enc_pdf",
        message           => "Manual actualizado correctamente en HTML5 y PDF.",
    });
}

# ==============================================================================
# 4. LISTADO DE MANUALES DE CAPACITACIÓN (DATATABLES / VISTA SENCILLA)
# ==============================================================================
my $all      = listar_manuales_capacitacion();
my $f_perfil = _p('perfil', 'ALL');
my $search   = lc(_p('search[value]', _p('q', '')));

my ($cnt_all, $cnt_html, $cnt_pdf) = (0, 0, 0);
my %perfiles_set = ();
my $ultima_fecha = '—';
my @out = ();

for my $m (@$all) {
    $cnt_all++;
    $cnt_html++ if $m->{tiene_html};
    $cnt_pdf++  if $m->{tiene_pdf};
    $perfiles_set{$m->{perfil}} = 1 if $m->{perfil};
    $ultima_fecha = $m->{fecha_actualiz} if $ultima_fecha eq '—' || ($m->{fecha_actualiz} gt $ultima_fecha);

    next if $f_perfil ne 'ALL' && lc($m->{perfil}) ne lc($f_perfil);

    my $enc_h = _uri_enc($m->{html_file});
    my $enc_p = _uri_enc($m->{pdf_file});
    my $mat   = $MATRIZ_PERFIL{$m->{perfil}} || {
        resumen     => $m->{subtitle} || 'Manual oficial de capacitación por perfil.',
        permitido   => [],
        restringido => [],
    };

    my $row = {
        %$m,
        url_ver_html       => "../api/capacitacion_api.pl?action=view&file=$enc_h",
        url_descargar_html => "../api/capacitacion_api.pl?action=download&file=$enc_h",
        url_ver_pdf        => "../api/capacitacion_api.pl?action=view&file=$enc_p",
        url_descargar_pdf  => "../api/capacitacion_api.pl?action=download&file=$enc_p",
        matriz_perfil      => $mat,
    };

    if ($search ne '') {
        my $hay = lc(join(' ', $row->{folio}, $row->{title}, $row->{perfil}, $row->{version}, $row->{base_name}));
        next if index($hay, $search) == -1;
    }

    push @out, $row;
}

_json_out({
    status          => 'success',
    draw            => int(_p('draw', 0)),
    recordsTotal    => $cnt_all,
    recordsFiltered => scalar(@out),
    counters        => {
        total        => $cnt_all,
        con_html     => $cnt_html,
        con_pdf      => $cnt_pdf,
        perfiles     => scalar(keys %perfiles_set),
        ultima_fecha => $ultima_fecha,
    },
    perfiles        => [ sort keys %perfiles_set ],
    data            => \@out,
});
