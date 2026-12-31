#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use POSIX qw(strftime);
use Encode qw(decode_utf8);
use FindBin;
use File::Spec;

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    leer_crm_tabla
    leer_crm_tabla_hashes
    guardar_crm_fila
    reescribir_crm_tabla
    siguiente_folio_crm
    obtener_badge_estado_crm
    registrar_auditoria_crm
    resolver_cliente_por_tenant
    obtener_correo_usuario_readonly
    notificar_ticket_crm
    validar_adjuntos_ticket_crm
    persistir_adjuntos_ticket_crm
    listar_adjuntos_ticket_crm
    resolver_archivo_adjunto_ticket
);

# Modo binario seguro para cargas multipart en Windows/XAMPP y Linux cPanel
binmode STDIN,  ':raw';
binmode STDOUT, ':raw';
$CGI::POST_MAX = 18 * 1024 * 1024; # 3 archivos x 5 MB + cabeceras multipart

my $q_in = CGI->new;
if ($q_in->cgi_error) {
    print $q_in->header(-type => 'application/json', -charset => 'UTF-8', -status => '413 Payload Too Large');
    print JSON::PP->new->utf8(1)->encode({
        status  => 'error',
        code    => 413,
        message => 'El envío excede el tamaño máximo permitido (máx. 3 archivos de 5 MB cada uno).'
    });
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
    my ($ref) = @_;
    print $q->header(
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print JSON::PP->new->utf8(1)->encode($ref);
    exit;
}

unless ($sd->{session_ok}) {
    _json_out({ status => 'error', code => 401, message => 'Sesión no válida o expirada.' });
}

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $id_empresa = $sd->{id_empresa} // '';
my $ahora      = strftime('%Y-%m-%d %H:%M:%S', localtime);

# Guardia estricta de roles: prohibido para Pacientes y separado de consola Back-Office CRM
if ($role eq 'Paciente') {
    _json_out({
        status  => 'error',
        code    => 403,
        message => 'Acceso denegado. El Portal de Soporte es exclusivo para personal de organizaciones SaaS.'
    });
}
if ($role eq 'Administrador Global' || $role eq 'Ejecutivo Ventas') {
    _json_out({
        status  => 'error',
        code    => 403,
        message => 'Este portal es para clientes de organizaciones. Gestione tickets desde Ventas -> Atención a Clientes (crm_tickets.pl).'
    });
}
if ($id_empresa eq '' || $id_empresa eq '0') {
    _json_out({
        status  => 'error',
        code    => 403,
        message => 'Tu sesión no está vinculada a una organización operativa activa.'
    });
}

asegurar_repositorio_crm();

my $tenant_ctx = resolver_cliente_por_tenant($id_empresa);
unless ($tenant_ctx) {
    _json_out({ status => 'error', code => 403, message => 'No fue posible resolver la organización de tu sesión.' });
}

my $id_cliente   = $tenant_ctx->{id_cliente};
my $es_admin_org = ($role =~ /Administrador Organizacion/i) ? 1 : 0;
my $mi_correo    = obtener_correo_usuario_readonly($id_usuario, $usuario);
my $action       = lc(_p('action', 'list'));

my @CATEGORIAS_PORTAL = (
    'Acceso al sistema',
    'Facturación / Cobros',
    'Cambio de plan / Renovación',
    'Error técnico / Soporte',
    'Consulta general',
);

my @PRIORIDADES_PORTAL = ('Baja', 'Media', 'Alta', 'Crítica');

sub _map_categoria_crm {
    my ($c) = @_;
    my $l = lc($c // '');
    return 'Acceso'           if $l =~ /acceso/;
    return 'Facturación'      if $l =~ /factur|cobro|pago/;
    return 'Cambio de plan'   if $l =~ /plan|renov/;
    return 'Error técnico'    if $l =~ /t[eé]cnico|error|soporte/;
    return $c ne '' ? $c : 'Consulta general';
}

sub _badge_prio {
    my ($p) = @_;
    my $l = lc($p // 'media');
    return { clase => 'crm-sem-rojo',    icono => 'bi-fire',                 texto => 'Crítica' } if $l =~ /^cr|^urg/;
    return { clase => 'crm-sem-naranja', icono => 'bi-arrow-up-circle-fill', texto => 'Alta' }    if $l eq 'alta';
    return { clase => 'crm-sem-azul',    icono => 'bi-dash-circle-fill',     texto => 'Media' }   if $l eq 'media';
    return { clase => 'crm-sem-gris',    icono => 'bi-arrow-down-circle',    texto => 'Baja' };
}

sub _badge_estado_tkt {
    my ($e) = @_;
    my $l = lc($e // 'abierto');
    return { clase => 'crm-sem-naranja',  icono => 'bi-exclamation-circle-fill', texto => 'Abierto' }           if $l eq 'abierto';
    return { clase => 'crm-sem-azul',     icono => 'bi-arrow-repeat',            texto => 'En proceso' }        if $l eq 'en proceso';
    return { clase => 'crm-sem-amarillo', icono => 'bi-hourglass-split',         texto => 'Esperando cliente' } if $l eq 'esperando cliente';
    return { clase => 'crm-sem-verde',    icono => 'bi-check-circle-fill',       texto => 'Resuelto' }          if $l eq 'resuelto';
    return { clase => 'crm-sem-gris',     icono => 'bi-lock-fill',               texto => 'Cerrado' }           if $l eq 'cerrado';
    return obtener_badge_estado_crm($e);
}

sub _puede_ver_ticket {
    my ($t) = @_;
    return 0 unless $t && ($t->{ID_CLIENTE} // '') eq $id_cliente;
    return 1 if $es_admin_org;
    return (($t->{REPORTADO_POR_ID} // '') ne '' && ($t->{REPORTADO_POR_ID} // '') eq $id_usuario) ? 1 : 0;
}

sub _nombre_ejecutivo_readonly {
    my ($id_ej) = @_;
    return 'Administrador Global' unless defined $id_ej && $id_ej ne '';
    my $ufile = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $ufile && open(my $fh, '<:encoding(UTF-8)', $ufile)) {
        while (my $ln = <$fh>) {
            chomp($ln);
            $ln =~ s/\r$//;
            next if $ln =~ /^#|^\s*$/ || $ln =~ /^id!nombre!/i;
            my @f = split(/!/, $ln, -1);
            next if @f < 6;
            if (($f[0] // '') eq $id_ej && ($f[1] // '') ne '') {
                close($fh);
                return $f[1];
            }
        }
        close($fh);
    }
    return 'Administrador Global';
}

sub _suscripciones_tenant {
    my $subs   = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $planes = leer_crm_tabla_hashes('crm_planes.dat');
    my %plmap  = map { ($_->{ID_PLAN} // '') => ($_->{NOMBRE} // '') } @$planes;
    my @out    = ();
    for my $s (@$subs) {
        next unless ($s->{ID_CLIENTE} // '') eq $id_cliente;
        next if lc($s->{ESTADO_ADMIN} // '') eq 'eliminada';
        push @out, {
            ID_SUSCRIPCION => $s->{ID_SUSCRIPCION},
            PLAN_NOMBRE    => $plmap{$s->{ID_PLAN} // ''} || $s->{ID_PLAN} || 'Plan SaaS',
            ESTADO_ADMIN   => $s->{ESTADO_ADMIN} || 'Activa',
        };
    }
    return \@out;
}

# ==============================================================================
# 1. METADATA DEL PORTAL (TENANT + SUSCRIPCIONES PROPIAS + CATÁLOGOS)
# ==============================================================================
if ($action eq 'metadata') {
    my $subs_out = _suscripciones_tenant();
    _json_out({
        status        => 'success',
        organizacion  => {
            id_org        => $tenant_ctx->{id_org},
            id_org_matriz => $tenant_ctx->{id_org_matriz},
            es_sucursal   => $tenant_ctx->{es_sucursal},
            nombre_org    => $tenant_ctx->{nombre_org},
            nombre_matriz => $tenant_ctx->{nombre_matriz},
            id_cliente    => $id_cliente,
            vinculado_crm => $tenant_ctx->{vinculado_crm},
        },
        usuario       => {
            id           => $id_usuario,
            nombre       => $usuario,
            rol          => $role,
            correo       => $mi_correo,
            es_admin_org => $es_admin_org,
        },
        categorias    => \@CATEGORIAS_PORTAL,
        prioridades   => \@PRIORIDADES_PORTAL,
        suscripciones => $subs_out,
    });
}

# ==============================================================================
# 1B. PROXY AUTENTICADO DE ADJUNTOS (VER / DESCARGAR — ANTI-FUGA NOTA INTERNA)
# ==============================================================================
if ($action eq 'view_attachment') {
    my $id_adj   = _p('id_adjunto', '');
    my $download = _p('download', '0') eq '1' ? 1 : 0;
    $id_adj =~ s/[^A-Za-z0-9_-]//g;
    _json_out({ status => 'error', code => 400, message => 'ID de adjunto requerido.' }) unless $id_adj ne '';

    my $adjs = leer_crm_tabla_hashes('crm_ticket_adjuntos.dat');
    my ($adj) = grep { ($_->{ID_ADJUNTO} // '') eq $id_adj } @$adjs;
    _json_out({ status => 'error', code => 404, message => 'Archivo adjunto no encontrado.' }) unless $adj;

    # Anti-fuga estricta: jamás exponer adjuntos internos al portal cliente
    if (($adj->{ES_INTERNO} // '0') eq '1') {
        _json_out({ status => 'error', code => 403, message => 'No tienes permiso para acceder a este archivo.' });
    }

    my $tkts = leer_crm_tabla_hashes('crm_tickets.dat');
    my ($t)  = grep { ($_->{ID_TICKET} // '') eq ($adj->{ID_TICKET} // '') } @$tkts;
    _json_out({ status => 'error', code => 403, message => 'No tienes permiso para consultar este archivo.' })
        unless $t && _puede_ver_ticket($t);

    my $ruta = resolver_archivo_adjunto_ticket($adj);
    _json_out({ status => 'error', code => 404, message => 'El archivo físico ya no está disponible en disco.' })
        unless $ruta ne '' && -f $ruta;

    my $mime = $adj->{MIME_TYPE} || 'application/octet-stream';
    my $disp = $download ? 'attachment' : 'inline';
    my $safe = $adj->{NOMBRE_ORIGINAL} || $adj->{NOMBRE_FISICO} || 'adjunto';
    $safe =~ s/["\r\n\\\/]//g;

    if (open(my $fh_bin, '<:raw', $ruta)) {
        print "Content-Type: $mime\r\n";
        print "X-Content-Type-Options: nosniff\r\n";
        print "Cache-Control: private, no-store, max-age=0\r\n";
        print "Content-Disposition: $disp; filename=\"$safe\"\r\n\r\n";
        my $buf;
        while (read($fh_bin, $buf, 65536)) {
            print $buf;
        }
        close($fh_bin);
        exit;
    }
    _json_out({ status => 'error', code => 500, message => 'No fue posible leer el archivo adjunto.' });
}

# ==============================================================================
# 2. DETALLE DEL TICKET + HILO PÚBLICO (ANTI-FUGA: SIN NOTAS INTERNAS)
# ==============================================================================
if ($action eq 'get') {
    my $id_tkt = _p('id_ticket');
    my $tkts   = leer_crm_tabla_hashes('crm_tickets.dat');
    my ($t)    = grep { ($_->{ID_TICKET} // '') eq $id_tkt } @$tkts;
    _json_out({ status => 'error', code => 404, message => 'Ticket no encontrado.' }) unless $t;
    _json_out({ status => 'error', code => 403, message => 'No tienes permiso para consultar este ticket.' })
        unless _puede_ver_ticket($t);

    my $segs_all = leer_crm_tabla_hashes('crm_ticket_seguimientos.dat');
    # Filtro estricto server-side anti-fuga: jamás retornar 'Nota interna' al cliente
    my @segs_pub = grep {
        (($_->{ID_TICKET} // '') eq $id_tkt)
        && (lc($_->{TIPO} // '') ne 'nota interna')
    } @$segs_all;

    my $adjs_raw = listar_adjuntos_ticket_crm($id_tkt, 0);
    my @adjs_pub = map {
        {
            ID_ADJUNTO        => $_->{ID_ADJUNTO},
            ID_SEGUIMIENTO    => $_->{ID_SEGUIMIENTO},
            NOMBRE_ORIGINAL   => $_->{NOMBRE_ORIGINAL},
            MIME_TYPE         => $_->{MIME_TYPE},
            TAMANO_BYTES      => int($_->{TAMANO_BYTES} || 0),
            SUBIDO_POR_NOMBRE => $_->{SUBIDO_POR_NOMBRE},
            FECHA_SUBIDA      => $_->{FECHA_SUBIDA},
        }
    } @$adjs_raw;

    my %tkt_pub = (
        ID_TICKET            => $t->{ID_TICKET},
        ID_SUSCRIPCION       => $t->{ID_SUSCRIPCION},
        CATEGORIA            => $t->{CATEGORIA},
        PRIORIDAD            => $t->{PRIORIDAD},
        RESPONSABLE          => $t->{RESPONSABLE} || 'Equipo OSpulso',
        ESTADO               => $t->{ESTADO} || 'Abierto',
        ASUNTO               => $t->{ASUNTO},
        DESCRIPCION          => $t->{DESCRIPCION},
        FECHA_APERTURA       => $t->{FECHA_APERTURA},
        FECHA_CIERRE         => $t->{FECHA_CIERRE},
        ULTIMA_ACTUALIZACION => $t->{ULTIMA_ACTUALIZACION},
        ORIGEN               => $t->{ORIGEN} || 'CRM_INTERNO',
        REPORTADO_POR_NOMBRE => $t->{REPORTADO_POR_NOMBRE} || $tenant_ctx->{nombre_org},
        REPORTADO_POR_CORREO => $t->{REPORTADO_POR_CORREO} || '',
        BADGE                => _badge_estado_tkt($t->{ESTADO}),
        BADGE_PRIO           => _badge_prio($t->{PRIORIDAD}),
    );

    _json_out({
        status       => 'success',
        ticket       => \%tkt_pub,
        seguimientos => \@segs_pub,
        adjuntos     => \@adjs_pub,
    });
}

# ==============================================================================
# 3. LEVANTAR NUEVO TICKET DESDE PORTAL DE ORGANIZACIÓN + NOTIFICACIÓN DUAL
# ==============================================================================
if ($action eq 'create') {
    my $id_sub = _p('id_suscripcion', '');
    my $cat_in = _p('categoria', 'Consulta general');
    my $prio   = _p('prioridad', 'Media');
    my $asunto = _p('asunto', '');
    my $desc   = _p('descripcion', '');

    _json_out({ status => 'error', message => 'El asunto debe tener al menos 4 caracteres.' })
        unless length($asunto) >= 4;
    _json_out({ status => 'error', message => 'La descripción debe tener al menos 8 caracteres.' })
        unless length($desc) >= 8;

    # Validar adjuntos ANTES de persistir el ticket (máx. 3 por envío, 5 MB c/u, JPG/PNG/WEBP/PDF)
    my $val_adj = validar_adjuntos_ticket_crm(q => $q, max_archivos => 3, max_bytes => 5 * 1024 * 1024);
    _json_out({ status => 'error', message => $val_adj->{error} }) unless $val_adj->{ok};

    $prio = 'Crítica' if lc($prio) =~ /^urg|^cr/;
    $prio = 'Media'   unless grep { $_ eq $prio } @PRIORIDADES_PORTAL;

    # Validar que la suscripción opcional realmente pertenezca al tenant
    if ($id_sub ne '') {
        my $subs_t = _suscripciones_tenant();
        my $valida = grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$subs_t;
        $id_sub = '' unless $valida;
    }

    my $cat_crm     = _map_categoria_crm($cat_in);
    my $responsable = _nombre_ejecutivo_readonly($tenant_ctx->{id_ejecutivo});
    my $nid         = siguiente_folio_crm('TKT', 4);

    guardar_crm_fila('crm_tickets.dat', [
        $nid,
        $id_cliente,
        $id_sub,
        $cat_crm,
        $prio,
        $responsable,
        'Abierto',
        $asunto,
        $desc,
        $ahora,
        '',
        $ahora,
        'PORTAL_CLIENTE',
        $id_usuario,
        $usuario,
        $mi_correo,
    ]);

    my $sid_seg = siguiente_folio_crm('SEG', 5);
    guardar_crm_fila('crm_ticket_seguimientos.dat', [
        $sid_seg,
        $nid,
        'Apertura',
        "Ticket levantado desde Portal ($cat_in / Prioridad $prio): $desc",
        "$usuario ($role)",
        $ahora,
    ]);

    my $pers_adj = persistir_adjuntos_ticket_crm(
        preparados        => $val_adj->{preparados},
        id_ticket         => $nid,
        id_seguimiento    => $sid_seg,
        id_cliente        => $id_cliente,
        id_org_matriz     => $tenant_ctx->{id_org_matriz},
        es_interno        => 0,
        subido_por_rol    => $role,
        subido_por_nombre => $usuario,
    );

    registrar_auditoria_crm(
        usuario    => $usuario,
        rol        => $role,
        entidad    => 'TICKET',
        id_entidad => $nid,
        accion     => 'CREATE_TICKET_PORTAL',
        motivo     => "Ticket levantado desde portal cliente ($tenant_ctx->{nombre_org}): $asunto",
        detalle    => {
            id_cliente     => $id_cliente,
            id_org         => $tenant_ctx->{id_org},
            id_org_matriz  => $tenant_ctx->{id_org_matriz},
            id_suscripcion => $id_sub,
            categoria      => $cat_crm,
            prioridad      => $prio,
            reporta_id     => $id_usuario,
            adjuntos       => $pers_adj->{total} // 0,
        },
    );

    my $notif = notificar_ticket_crm(
        evento          => 'nuevo_portal',
        id_ticket       => $nid,
        id_cliente      => $id_cliente,
        id_suscripcion  => $id_sub,
        nombre_cliente  => $tenant_ctx->{nombre_matriz},
        asunto          => $asunto,
        categoria       => $cat_crm,
        prioridad       => $prio,
        estado          => 'Abierto',
        mensaje         => $desc,
        reporta_nombre  => $usuario,
        reporta_correo  => $mi_correo,
        id_ejecutivo    => $tenant_ctx->{id_ejecutivo},
        usuario_proceso => $usuario,
    );

    my $adj_txt = ($pers_adj->{total} // 0) > 0 ? " con $pers_adj->{total} archivo(s) adjunto(s)" : '';
    _json_out({
        status        => 'success',
        id_ticket     => $nid,
        adjuntos      => $pers_adj->{guardados} // [],
        notificados   => $notif->{total_notificados} // 0,
        destinatarios => $notif->{destinatarios} // [],
        message       => "Ticket $nid registrado correctamente$adj_txt. Se notificó al equipo de soporte y ejecutivo asignado.",
    });
}

# ==============================================================================
# 4. RESPONDER / REABRIR TICKET DESDE PORTAL DE ORGANIZACIÓN
# ==============================================================================
if ($action eq 'reply') {
    my $id_tkt  = _p('id_ticket', '');
    my $msg     = _p('mensaje', '');
    my $reabrir = _p('reabrir', '0') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'Indica el ticket y escribe un mensaje de al menos 3 caracteres.' })
        unless $id_tkt ne '' && length($msg) >= 3;

    my $tkts = leer_crm_tabla_hashes('crm_tickets.dat');
    my ($t_obj) = grep { ($_->{ID_TICKET} // '') eq $id_tkt } @$tkts;
    _json_out({ status => 'error', code => 404, message => 'Ticket no encontrado.' }) unless $t_obj;
    _json_out({ status => 'error', code => 403, message => 'No tienes permiso para responder este ticket.' })
        unless _puede_ver_ticket($t_obj);

    my $est_actual = $t_obj->{ESTADO} || 'Abierto';
    if (($est_actual eq 'Cerrado' || $est_actual eq 'Resuelto') && !$reabrir) {
        _json_out({
            status  => 'error',
            message => "El ticket $id_tkt se encuentra '$est_actual'. Usa la opción 'Reabrir y responder' si el incidente persiste."
        });
    }

    # Validar adjuntos de la respuesta ANTES de mutar el ticket (máx. 3 por envío, 5 MB c/u)
    my $val_adj = validar_adjuntos_ticket_crm(q => $q, max_archivos => 3, max_bytes => 5 * 1024 * 1024);
    _json_out({ status => 'error', message => $val_adj->{error} }) unless $val_adj->{ok};

    my $nuevo_est = $est_actual;
    if (($est_actual eq 'Cerrado' || $est_actual eq 'Resuelto') && $reabrir) {
        $nuevo_est = 'Abierto';
    } elsif ($est_actual eq 'Esperando cliente') {
        $nuevo_est = 'En proceso';
    }

    my $rows = leer_crm_tabla('crm_tickets.dat');
    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_tkt) {
            $r->[6]  = $nuevo_est;
            $r->[10] = '' if $nuevo_est eq 'Abierto' || $nuevo_est eq 'En proceso';
            $r->[11] = $ahora;
            last;
        }
    }
    reescribir_crm_tabla('crm_tickets.dat', $rows);

    my $sid_seg = siguiente_folio_crm('SEG', 5);
    my $tipo_s  = $reabrir ? 'Respuesta cliente (Reapertura)' : 'Respuesta cliente';
    guardar_crm_fila('crm_ticket_seguimientos.dat', [
        $sid_seg,
        $id_tkt,
        $tipo_s,
        $msg,
        "$usuario ($role)",
        $ahora,
    ]);

    my $pers_adj = persistir_adjuntos_ticket_crm(
        preparados        => $val_adj->{preparados},
        id_ticket         => $id_tkt,
        id_seguimiento    => $sid_seg,
        id_cliente        => $id_cliente,
        id_org_matriz     => $tenant_ctx->{id_org_matriz},
        es_interno        => 0,
        subido_por_rol    => $role,
        subido_por_nombre => $usuario,
    );

    registrar_auditoria_crm(
        usuario    => $usuario,
        rol        => $role,
        entidad    => 'TICKET',
        id_entidad => $id_tkt,
        accion     => ($reabrir ? 'REOPEN_TICKET_PORTAL' : 'CLIENT_REPLY_PORTAL'),
        motivo     => ($reabrir ? "Ticket reabierto por cliente ($est_actual -> $nuevo_est)" : 'Respuesta del cliente desde portal'),
        detalle    => {
            id_seg          => $sid_seg,
            id_cliente      => $id_cliente,
            estado_anterior => $est_actual,
            estado_nuevo    => $nuevo_est,
            adjuntos        => $pers_adj->{total} // 0,
        },
    );

    my $notif = notificar_ticket_crm(
        evento          => 'respuesta_cliente',
        id_ticket       => $id_tkt,
        id_cliente      => $id_cliente,
        id_suscripcion  => $t_obj->{ID_SUSCRIPCION} // '',
        nombre_cliente  => $tenant_ctx->{nombre_matriz},
        asunto          => $t_obj->{ASUNTO} // '',
        categoria       => $t_obj->{CATEGORIA} // '',
        prioridad       => $t_obj->{PRIORIDAD} // 'Media',
        estado          => $nuevo_est,
        mensaje         => $msg,
        reporta_nombre  => $usuario,
        reporta_correo  => $mi_correo,
        id_ejecutivo    => $tenant_ctx->{id_ejecutivo},
        usuario_proceso => $usuario,
    );

    _json_out({
        status      => 'success',
        id_seg      => $sid_seg,
        estado      => $nuevo_est,
        adjuntos    => $pers_adj->{guardados} // [],
        notificados => $notif->{total_notificados} // 0,
        message     => ($reabrir ? "Ticket $id_tkt reabierto y respuesta enviada al equipo de soporte." : 'Tu respuesta fue agregada al hilo del ticket.'),
    });
}

# ==============================================================================
# 5. LISTADO SERVER-SIDE DE TICKETS DEL TENANT
# ==============================================================================
my $tkts     = leer_crm_tabla_hashes('crm_tickets.dat');
my $adjs_all = leer_crm_tabla_hashes('crm_ticket_adjuntos.dat');
my %adj_cnt  = ();
for my $a (@$adjs_all) {
    next if ($a->{ES_INTERNO} // '0') eq '1';
    $adj_cnt{$a->{ID_TICKET} // ''}++;
}
my $f_estado = _p('estado', 'ALL');
my $f_prio   = _p('prioridad', 'ALL');
my $search   = lc(_p('search[value]', _p('q', '')));

my ($cnt_all, $cnt_ab, $cnt_proc, $cnt_res, $cnt_cer) = (0, 0, 0, 0, 0);
my @out = ();

for my $t (reverse @$tkts) {
    next unless _puede_ver_ticket($t);

    my $est = $t->{ESTADO} || 'Abierto';
    $cnt_all++;
    if    ($est eq 'Abierto')                                   { $cnt_ab++;   }
    elsif ($est eq 'En proceso' || $est eq 'Esperando cliente') { $cnt_proc++; }
    elsif ($est eq 'Resuelto')                                  { $cnt_res++;  }
    elsif ($est eq 'Cerrado')                                   { $cnt_cer++;  }

    if ($f_estado eq 'EN_CURSO') {
        next unless $est eq 'En proceso' || $est eq 'Esperando cliente';
    } elsif ($f_estado ne 'ALL') {
        next if lc($est) ne lc($f_estado);
    }
    next if $f_prio ne 'ALL' && lc($t->{PRIORIDAD} // '') ne lc($f_prio);

    my $item = {
        ID_TICKET            => $t->{ID_TICKET},
        ID_SUSCRIPCION       => $t->{ID_SUSCRIPCION},
        CATEGORIA            => $t->{CATEGORIA},
        PRIORIDAD            => $t->{PRIORIDAD},
        RESPONSABLE          => $t->{RESPONSABLE} || 'Equipo OSpulso',
        ESTADO               => $est,
        ASUNTO               => $t->{ASUNTO},
        FECHA_APERTURA       => $t->{FECHA_APERTURA},
        FECHA_CIERRE         => $t->{FECHA_CIERRE},
        ULTIMA_ACTUALIZACION => $t->{ULTIMA_ACTUALIZACION},
        ORIGEN               => $t->{ORIGEN} || 'CRM_INTERNO',
        REPORTADO_POR_NOMBRE => $t->{REPORTADO_POR_NOMBRE} || $tenant_ctx->{nombre_org},
        ADJUNTO_COUNT        => $adj_cnt{$t->{ID_TICKET} // ''} || 0,
        BADGE                => _badge_estado_tkt($est),
        BADGE_PRIO           => _badge_prio($t->{PRIORIDAD}),
    };

    if ($search ne '') {
        my $hay = lc(join(' ',
            $item->{ID_TICKET}, $item->{CATEGORIA}, $item->{PRIORIDAD},
            $item->{ASUNTO}, $item->{RESPONSABLE}, $item->{ESTADO}, $item->{REPORTADO_POR_NOMBRE}
        ));
        next if index($hay, $search) == -1;
    }
    push @out, $item;
}

my $filtered = scalar(@out);
my $draw     = int(_p('draw', 0));
my $start    = int(_p('start', 0));
my $length   = int(_p('length', 10));

my @page = @out;
if ($draw > 0 && $length > 0) {
    my $end = $start + $length - 1;
    $end = $#out if $end > $#out;
    @page = ($start <= $#out) ? @out[$start .. $end] : ();
}

_json_out({
    status          => 'success',
    draw            => $draw,
    recordsTotal    => $cnt_all,
    recordsFiltered => $filtered,
    counters        => { all => $cnt_all, abiertos => $cnt_ab, en_curso => $cnt_proc, resueltos => $cnt_res, cerrados => $cnt_cer },
    data            => \@page,
});
