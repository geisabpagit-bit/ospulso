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
    validar_acceso_crm
    leer_crm_tabla
    leer_crm_tabla_hashes
    guardar_crm_fila
    reescribir_crm_tabla
    siguiente_folio_crm
    obtener_badge_estado_crm
    registrar_auditoria_crm
    notificar_ticket_crm
    resolver_cliente_por_tenant
    validar_adjuntos_ticket_crm
    persistir_adjuntos_ticket_crm
    listar_adjuntos_ticket_crm
    resolver_archivo_adjunto_ticket
    eliminar_adjuntos_ticket_crm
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

my $action   = lc(_p('action', 'list'));
my $perm_req = 'R';
if ($action eq 'save') {
    $perm_req = _p('id_ticket') ne '' ? 'U' : 'C';
} elsif ($action =~ /^(add_followup|change_status)$/) {
    $perm_req = 'U';
} elsif ($action eq 'delete') {
    $perm_req = 'D';
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_tickets', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;
my $ahora      = strftime('%Y-%m-%d %H:%M:%S', localtime);

my @CATEGORIAS = (
    'Acceso',
    'Cobro',
    'Renovación',
    'Cambio de plan',
    'Cancelación',
    'Facturación',
    'Reactivación',
    'Consulta general',
);
my @PRIORIDADES = ('Baja', 'Media', 'Alta', 'Crítica');
my @ESTADOS     = ('Abierto', 'En proceso', 'Esperando cliente', 'Resuelto', 'Cerrado');

sub _badge_prio {
    my ($p) = @_;
    my $l = lc($p // 'media');
    return { clase => 'crm-sem-rojo',     icono => 'bi-fire',                  texto => 'Crítica' } if $l =~ /^cr/;
    return { clase => 'crm-sem-naranja',  icono => 'bi-arrow-up-circle-fill',  texto => 'Alta' }    if $l eq 'alta';
    return { clase => 'crm-sem-azul',     icono => 'bi-dash-circle-fill',      texto => 'Media' }   if $l eq 'media';
    return { clase => 'crm-sem-gris',     icono => 'bi-arrow-down-circle',     texto => 'Baja' };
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

sub _cargar_responsables {
    my @list = ();
    my %map  = ();
    my $ufile = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $ufile && open(my $fh, '<:encoding(UTF-8)', $ufile)) {
        while (my $ln = <$fh>) {
            chomp($ln);
            next if $ln =~ /^#|^\s*$/;
            my @f = split(/!/, $ln);
            next if @f < 6;
            my ($uid, $nom, $rol) = ($f[0] // '', $f[1] // '', $f[5] // '');
            next unless $uid ne '' && ($rol eq 'Administrador Global' || $rol eq 'Ejecutivo Ventas');
            $map{$uid} = $nom;
            push @list, { id => $uid, nombre => $nom, rol => $rol };
        }
        close($fh);
    }
    return (\@list, \%map);
}

sub _clientes_scope {
    my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
    my %map  = ();
    my @list = ();
    for my $c (@$clis) {
        next if ($c->{ESTADO_COMERCIAL} // '') eq 'Eliminado';
        next unless $is_global || (($c->{ID_EJECUTIVO} // '') eq $id_usuario);
        $map{$c->{ID_CLIENTE}} = $c;
        push @list, $c;
    }
    return (\%map, \@list);
}

# ==============================================================================
# 1. METADATA (CLIENTES, SUSCRIPCIONES, CATEGORÍAS, RESPONSABLES)
# ==============================================================================
if ($action eq 'metadata') {
    my ($cli_map, $cli_list) = _clientes_scope();
    my ($resp_list)          = _cargar_responsables();
    my $subs   = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $planes = leer_crm_tabla_hashes('crm_planes.dat');
    my %plmap  = map { ($_->{ID_PLAN} // '') => ($_->{NOMBRE} // '') } @$planes;

    my @subs_out = ();
    for my $s (@$subs) {
        next unless exists $cli_map->{$s->{ID_CLIENTE} // ''};
        push @subs_out, {
            ID_SUSCRIPCION => $s->{ID_SUSCRIPCION},
            ID_CLIENTE     => $s->{ID_CLIENTE},
            PLAN_NOMBRE    => $plmap{$s->{ID_PLAN} // ''} || $s->{ID_PLAN},
            ESTADO_ADMIN   => $s->{ESTADO_ADMIN},
        };
    }

    _json_out({
        status        => 'success',
        categorias    => \@CATEGORIAS,
        prioridades   => \@PRIORIDADES,
        estados       => \@ESTADOS,
        responsables  => $resp_list,
        usuario_actual => $usuario,
        clientes      => [ map { { ID_CLIENTE => $_->{ID_CLIENTE}, NOMBRE_COMERCIAL => $_->{NOMBRE_COMERCIAL} } } @$cli_list ],
        suscripciones => \@subs_out,
    });
}

sub _org_matriz_de_cliente {
    my ($cli) = @_;
    return '' unless $cli && ref($cli) eq 'HASH';
    my $oid = $cli->{ID_ORG_SAAS} // '';
    $oid =~ s/[^A-Za-z0-9_-]//g;
    return '' if $oid eq '' || $oid eq '0';
    my $ctx = resolver_cliente_por_tenant($oid);
    return ($ctx && $ctx->{id_org_matriz}) ? $ctx->{id_org_matriz} : $oid;
}

# ==============================================================================
# 1B. PROXY AUTENTICADO DE ADJUNTOS CRM (VER / DESCARGAR)
# ==============================================================================
if ($action eq 'view_attachment') {
    my $id_adj   = _p('id_adjunto', '');
    my $download = _p('download', '0') eq '1' ? 1 : 0;
    $id_adj =~ s/[^A-Za-z0-9_-]//g;
    _json_out({ status => 'error', code => 400, message => 'ID de adjunto requerido.' }) unless $id_adj ne '';

    my $adjs = leer_crm_tabla_hashes('crm_ticket_adjuntos.dat');
    my ($adj) = grep { ($_->{ID_ADJUNTO} // '') eq $id_adj } @$adjs;
    _json_out({ status => 'error', code => 404, message => 'Archivo adjunto no encontrado.' }) unless $adj;

    my ($cli_map) = _clientes_scope();
    my $cid = $adj->{ID_CLIENTE} // '';
    _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre este adjunto.' })
        unless $is_global || exists $cli_map->{$cid};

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
# 2. OBTENER DETALLE DEL TICKET + HILO DE SEGUIMIENTO + AUDITORÍA
# ==============================================================================
if ($action eq 'get') {
    my $id_tkt = _p('id_ticket');
    my $tkts   = leer_crm_tabla_hashes('crm_tickets.dat');
    my ($t)    = grep { ($_->{ID_TICKET} // '') eq $id_tkt } @$tkts;
    _json_out({ status => 'error', message => 'Ticket no encontrado.' }) unless $t;

    my ($cli_map) = _clientes_scope();
    my $cli = $cli_map->{$t->{ID_CLIENTE} // ''};
    _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre este ticket.' }) unless $is_global || $cli;

    my $segs_all = leer_crm_tabla_hashes('crm_ticket_seguimientos.dat');
    my @segs     = grep { ($_->{ID_TICKET} // '') eq $id_tkt } @$segs_all;

    my $adjs_all = listar_adjuntos_ticket_crm($id_tkt, 1);

    my $aud_all  = leer_crm_tabla_hashes('crm_auditoria.dat');
    my @aud      = reverse grep { (($_->{ID_ENTIDAD} // '') eq $id_tkt) } @$aud_all;
    @aud = @aud[0..7] if @aud > 8;

    $t->{CLIENTE_NOMBRE} = $cli ? $cli->{NOMBRE_COMERCIAL} : ($t->{ID_CLIENTE} // '');
    $t->{BADGE}          = _badge_estado_tkt($t->{ESTADO});
    $t->{BADGE_PRIO}     = _badge_prio($t->{PRIORIDAD});

    _json_out({
        status       => 'success',
        ticket       => $t,
        seguimientos => \@segs,
        adjuntos     => $adjs_all,
        auditoria    => \@aud,
    });
}

# ==============================================================================
# 3. CREAR / EDITAR TICKET
# ==============================================================================
if ($action eq 'save') {
    my $id_tkt = _p('id_ticket');
    my $id_cli = _p('id_cliente');
    my $id_sub = _p('id_suscripcion');
    my $cat    = _p('categoria', 'Consulta general');
    my $prio   = _p('prioridad', 'Media');
    my $resp   = _p('responsable', $usuario);
    my $est    = _p('estado', 'Abierto');
    my $asunto = _p('asunto');
    my $desc   = _p('descripcion');

    _json_out({ status => 'error', message => 'Cliente, asunto y descripción son obligatorios.' })
        unless $id_cli ne '' && $asunto ne '' && $desc ne '';

    my ($cli_map) = _clientes_scope();
    _json_out({ status => 'error', code => 403, message => 'Cliente no encontrado o fuera de su cartera.' })
        unless exists $cli_map->{$id_cli};

    my $f_cierre = ($est eq 'Cerrado' || $est eq 'Resuelto') ? $ahora : '';

    if ($id_tkt ne '') {
        my $rows  = leer_crm_tabla('crm_tickets.dat');
        my $found = 0;
        for my $r (@$rows) {
            if (($r->[0] // '') eq $id_tkt) {
                $r->[1]  = $id_cli;
                $r->[2]  = $id_sub;
                $r->[3]  = $cat;
                $r->[4]  = $prio;
                $r->[5]  = $resp;
                $r->[6]  = $est;
                $r->[7]  = $asunto;
                $r->[8]  = $desc;
                $r->[10] = $f_cierre if $f_cierre ne '' && ($r->[10] // '') eq '';
                $r->[10] = '' if $est !~ /^(Cerrado|Resuelto)$/;
                $r->[11] = $ahora;
                $found   = 1;
                last;
            }
        }
        _json_out({ status => 'error', message => 'Ticket no encontrado.' }) unless $found;
        reescribir_crm_tabla('crm_tickets.dat', $rows);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'TICKET',
            id_entidad => $id_tkt, accion => 'UPDATE_TICKET', motivo => "Actualización ($est / $prio)",
            detalle => { id_cliente => $id_cli, categoria => $cat, estado => $est, prioridad => $prio }
        );
        _json_out({ status => 'success', id_ticket => $id_tkt, message => "Ticket $id_tkt actualizado." });
    } else {
        my $val_adj = validar_adjuntos_ticket_crm(q => $q, max_archivos => 3, max_bytes => 5 * 1024 * 1024);
        _json_out({ status => 'error', message => $val_adj->{error} }) unless $val_adj->{ok};

        my $nid = siguiente_folio_crm('TKT', 4);
        guardar_crm_fila('crm_tickets.dat', [
            $nid, $id_cli, $id_sub, $cat, $prio, $resp, $est, $asunto, $desc, $ahora, $f_cierre, $ahora,
            'CRM_INTERNO', $id_usuario, $usuario, ''
        ]);
        # Entrada inicial automática en el hilo de seguimiento
        my $sid_seg = siguiente_folio_crm('SEG', 5);
        guardar_crm_fila('crm_ticket_seguimientos.dat', [
            $sid_seg, $nid, 'Apertura', "Ticket creado ($cat / Prioridad $prio): $desc", $usuario, $ahora
        ]);

        my $id_org_m = _org_matriz_de_cliente($cli_map->{$id_cli});
        my $pers_adj = persistir_adjuntos_ticket_crm(
            preparados        => $val_adj->{preparados},
            id_ticket         => $nid,
            id_seguimiento    => $sid_seg,
            id_cliente        => $id_cli,
            id_org_matriz     => $id_org_m,
            es_interno        => 0,
            subido_por_rol    => $role,
            subido_por_nombre => $usuario,
        );

        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'TICKET',
            id_entidad => $nid, accion => 'CREATE_TICKET', motivo => "Alta de ticket: $asunto",
            detalle => { id_cliente => $id_cli, id_suscripcion => $id_sub, categoria => $cat, prioridad => $prio, adjuntos => ($pers_adj->{total} // 0) }
        );
        my $adj_txt = ($pers_adj->{total} // 0) > 0 ? " ($pers_adj->{total} adjunto(s))" : '';
        _json_out({ status => 'success', id_ticket => $nid, adjuntos => ($pers_adj->{guardados} // []), message => "Ticket $nid creado correctamente$adj_txt." });
    }
}

# ==============================================================================
# 4. AGREGAR SEGUIMIENTO / COMENTARIO AL HILO
# ==============================================================================
if ($action eq 'add_followup') {
    my $id_tkt   = _p('id_ticket');
    my $tipo     = _p('tipo', 'Respuesta');
    my $msg      = _p('mensaje');
    my $n_est    = _p('nuevo_estado', '');
    my $notif_ok = _p('notificar_cliente', '1') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'Ticket y mensaje de seguimiento son obligatorios.' })
        unless $id_tkt ne '' && length($msg) >= 3;

    my $val_adj = validar_adjuntos_ticket_crm(q => $q, max_archivos => 3, max_bytes => 5 * 1024 * 1024);
    _json_out({ status => 'error', message => $val_adj->{error} }) unless $val_adj->{ok};

    my ($cli_map) = _clientes_scope();
    my $rows  = leer_crm_tabla('crm_tickets.dat');
    my $found = 0;
    my ($id_cli, $id_sub, $asunto_t, $cat_t, $prio_t, $est_final, $rep_nom, $rep_cor) = ('', '', '', '', '', '', '', '');
    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_tkt) {
            $id_cli   = $r->[1] // '';
            $id_sub   = $r->[2] // '';
            $cat_t    = $r->[3] // '';
            $prio_t   = $r->[4] // 'Media';
            $asunto_t = $r->[7] // '';
            $rep_nom  = $r->[14] // '';
            $rep_cor  = $r->[15] // '';
            _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre este ticket.' })
                unless $is_global || exists $cli_map->{$id_cli};
            if ($n_est ne '' && grep { $_ eq $n_est } @ESTADOS) {
                $r->[6]  = $n_est;
                $r->[10] = ($n_est eq 'Cerrado' || $n_est eq 'Resuelto') ? $ahora : '';
            }
            $est_final = $r->[6] // 'Abierto';
            $r->[11] = $ahora;
            $found   = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Ticket no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_tickets.dat', $rows);

    my $sid_seg = siguiente_folio_crm('SEG', 5);
    guardar_crm_fila('crm_ticket_seguimientos.dat', [
        $sid_seg, $id_tkt, $tipo, $msg, $usuario, $ahora
    ]);

    my $es_interno = (lc($tipo) eq 'nota interna') ? 1 : 0;
    my $id_org_m   = _org_matriz_de_cliente($cli_map->{$id_cli});
    my $pers_adj   = persistir_adjuntos_ticket_crm(
        preparados        => $val_adj->{preparados},
        id_ticket         => $id_tkt,
        id_seguimiento    => $sid_seg,
        id_cliente        => $id_cli,
        id_org_matriz     => $id_org_m,
        es_interno        => $es_interno,
        subido_por_rol    => $role,
        subido_por_nombre => $usuario,
    );

    my $notificados = 0;
    if ($notif_ok && !$es_interno && $tipo eq 'Respuesta') {
        my $cli = $cli_map->{$id_cli};
        my $res_n = notificar_ticket_crm(
            evento          => 'respuesta_soporte',
            id_ticket       => $id_tkt,
            id_cliente      => $id_cli,
            id_suscripcion  => $id_sub,
            nombre_cliente  => ($cli ? $cli->{NOMBRE_COMERCIAL} : $id_cli),
            asunto          => $asunto_t,
            categoria       => $cat_t,
            prioridad       => $prio_t,
            estado          => $est_final,
            mensaje         => $msg,
            reporta_nombre  => ($rep_nom || ($cli ? $cli->{CONTACTO_PRINCIPAL} : 'Cliente')),
            reporta_correo  => $rep_cor,
            correo_cliente  => ($cli ? $cli->{CORREO} : ''),
            usuario_proceso => $usuario,
        );
        $notificados = $res_n->{total_notificados} // 0;
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'TICKET',
        id_entidad => $id_tkt, accion => 'ADD_FOLLOWUP', motivo => "[$tipo] Seguimiento registrado",
        detalle => { id_seg => $sid_seg, id_cliente => $id_cli, nuevo_estado => $n_est, notificados => $notificados, adjuntos => ($pers_adj->{total} // 0) }
    );
    _json_out({
        status      => 'success',
        id_seg      => $sid_seg,
        adjuntos    => $pers_adj->{guardados} // [],
        notificados => $notificados,
        message     => ($notificados > 0 ? 'Seguimiento guardado y notificado al solicitante.' : 'Seguimiento guardado en el hilo del ticket.'),
    });
}

# ==============================================================================
# 5. CAMBIO RÁPIDO DE ESTADO (RESUELTO / CERRADO / REABRIR)
# ==============================================================================
if ($action eq 'change_status') {
    my $id_tkt = _p('id_ticket');
    my $n_est  = _p('estado');
    my $motivo = _p('motivo', 'Cambio de estado de ticket');

    _json_out({ status => 'error', message => 'Estado inválido.' }) unless grep { $_ eq $n_est } @ESTADOS;
    my ($cli_map) = _clientes_scope();
    my $rows  = leer_crm_tabla('crm_tickets.dat');
    my $found = 0;
    my ($prev, $id_cli) = ('', '');
    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_tkt) {
            $id_cli = $r->[1] // '';
            _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre este ticket.' })
                unless $is_global || exists $cli_map->{$id_cli};
            $prev    = $r->[6] // '';
            $r->[6]  = $n_est;
            $r->[10] = ($n_est eq 'Cerrado' || $n_est eq 'Resuelto') ? $ahora : '';
            $r->[11] = $ahora;
            $found   = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Ticket no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_tickets.dat', $rows);

    my $sid_seg = siguiente_folio_crm('SEG', 5);
    guardar_crm_fila('crm_ticket_seguimientos.dat', [
        $sid_seg, $id_tkt, 'Cambio Estado', "De '$prev' a '$n_est': $motivo", $usuario, $ahora
    ]);
    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'TICKET',
        id_entidad => $id_tkt, accion => 'STATUS_CHANGE', motivo => $motivo,
        detalle => { de => $prev, a => $n_est, id_cliente => $id_cli }
    );
    _json_out({ status => 'success', message => "Ticket $id_tkt actualizado a '$n_est'." });
}

# ==============================================================================
# 6. ELIMINAR TICKET CREADO POR ERROR (RBAC D)
# ==============================================================================
if ($action eq 'delete') {
    my $id_tkt = _p('id_ticket');
    my $motivo = _p('motivo');
    _json_out({ status => 'error', message => 'Ticket y motivo obligatorio (mín. 4 caracteres) son requeridos.' })
        unless $id_tkt ne '' && length($motivo) >= 4;

    my ($cli_map) = _clientes_scope();
    my $rows  = leer_crm_tabla('crm_tickets.dat');
    my $found = 0;
    my @kept  = ();
    my ($id_cli, $asunto) = ('', '');
    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_tkt) {
            $id_cli = $r->[1] // '';
            $asunto = $r->[7] // '';
            _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre este ticket.' })
                unless $is_global || exists $cli_map->{$id_cli};
            $found = 1;
            next;
        }
        push @kept, $r;
    }
    _json_out({ status => 'error', message => 'Ticket no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_tickets.dat', \@kept);

    my $srows = leer_crm_tabla('crm_ticket_seguimientos.dat');
    my @skept = grep { ($_->[1] // '') ne $id_tkt } @$srows;
    reescribir_crm_tabla('crm_ticket_seguimientos.dat', \@skept);

    # Borrado en cascada de archivos adjuntos físicos y subcarpeta del ticket
    my $del_adj = eliminar_adjuntos_ticket_crm($id_tkt);
    my $n_arch  = $del_adj->{archivos_eliminados} // 0;
    my $n_carp  = $del_adj->{carpetas_eliminadas} // 0;

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'TICKET',
        id_entidad => $id_tkt, accion => 'DELETE_TICKET', motivo => $motivo,
        detalle => {
            id_cliente          => $id_cli,
            asunto              => $asunto,
            archivos_eliminados => $n_arch,
            carpetas_eliminadas => $n_carp,
        }
    );
    my $adj_msg = $n_arch > 0 ? " y $n_arch archivo(s) adjunto(s) físico(s)" : '';
    _json_out({
        status              => 'success',
        archivos_eliminados => $n_arch,
        carpetas_eliminadas => $n_carp,
        message             => "Ticket $id_tkt eliminado$adj_msg.",
    });
}

# ==============================================================================
# 7. LISTADO SERVER-SIDE DE TICKETS
# ==============================================================================
my ($cli_map) = _clientes_scope();
my $tkts      = leer_crm_tabla_hashes('crm_tickets.dat');
my $adjs_list = leer_crm_tabla_hashes('crm_ticket_adjuntos.dat');
my %adj_cnt   = ();
$adj_cnt{$_->{ID_TICKET} // ''}++ for @$adjs_list;
my $f_estado  = _p('estado', 'ALL');
my $f_prio    = _p('prioridad', 'ALL');
my $f_cliente = _p('id_cliente', '');
my $search    = lc(_p('search[value]', _p('q', '')));

my ($cnt_all, $cnt_ab, $cnt_proc, $cnt_res, $cnt_cer) = (0, 0, 0, 0, 0);
my @out = ();

for my $t (reverse @$tkts) {
    my $cid = $t->{ID_CLIENTE} // '';
    next unless $is_global || exists $cli_map->{$cid};
    next if $f_cliente ne '' && $cid ne $f_cliente;

    my $est = $t->{ESTADO} || 'Abierto';
    $cnt_all++;
    if    ($est eq 'Abierto')           { $cnt_ab++;   }
    elsif ($est eq 'En proceso' || $est eq 'Esperando cliente') { $cnt_proc++; }
    elsif ($est eq 'Resuelto')          { $cnt_res++;  }
    elsif ($est eq 'Cerrado')           { $cnt_cer++;  }

    if ($f_estado eq 'EN_CURSO') {
        next unless $est eq 'En proceso' || $est eq 'Esperando cliente';
    } elsif ($f_estado ne 'ALL') {
        next if lc($est) ne lc($f_estado);
    }
    next if $f_prio ne 'ALL' && lc($t->{PRIORIDAD} // '') ne lc($f_prio);

    my $cli = $cli_map->{$cid};
    my $item = {
        %$t,
        CLIENTE_NOMBRE => $cli ? $cli->{NOMBRE_COMERCIAL} : ($cid || '—'),
        ADJUNTO_COUNT  => $adj_cnt{$t->{ID_TICKET} // ''} || 0,
        BADGE          => _badge_estado_tkt($est),
        BADGE_PRIO     => _badge_prio($t->{PRIORIDAD}),
    };

    if ($search ne '') {
        my $hay = lc(join(' ',
            $item->{ID_TICKET}, $item->{ID_CLIENTE}, $item->{CLIENTE_NOMBRE},
            $item->{CATEGORIA}, $item->{PRIORIDAD}, $item->{ASUNTO}, $item->{RESPONSABLE}, $item->{ESTADO},
            ($item->{ORIGEN} // ''), ($item->{REPORTADO_POR_NOMBRE} // '')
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
