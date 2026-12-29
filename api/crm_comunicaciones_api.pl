#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use POSIX qw(strftime);
use Encode qw(decode_utf8 encode_utf8);
use MIME::Base64 qw(encode_base64);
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
    obtener_config_crm
    obtener_badge_estado_crm
    registrar_auditoria_crm
    calcular_estado_suscripcion
    es_tenant_protegido_satelite
);

# Nota técnica: NO usar `use open qw(:std :utf8)` para no corromper el pipe binario de sendmail/MIME::Lite.
my $sd = check_session();
my $q  = $sd->{q};

my $AUTHORIZED_FROM = 'notificaciones@ospulso.com';

sub _p {
    my ($name, $default) = @_;
    my $v = $q->param($name);
    return $default // '' unless defined $v;
    $v = eval { decode_utf8($v) } // $v unless utf8::is_utf8($v);
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub _p_raw {
    my ($name, $default) = @_;
    my $v = $q->param($name);
    return $default // '' unless defined $v;
    $v = eval { decode_utf8($v) } // $v unless utf8::is_utf8($v);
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

my $action   = lc(_p('action', 'list_log'));
my $perm_req = 'R';
if ($action =~ /^(send|retry)$/) {
    $perm_req = 'C';
} elsif ($action =~ /^(save_template|toggle_template|seed_templates)$/) {
    $perm_req = 'U';
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_comunicaciones', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;
my $hoy        = strftime('%Y-%m-%d', localtime);
my $ahora      = strftime('%Y-%m-%d %H:%M:%S', localtime);

# ==============================================================================
# CATÁLOGO CANÓNICO DE 11 PLANTILLAS BASE CRM SAAS (AUTO-SIEMBRA IDEMPOTENTE)
# ==============================================================================
my @PLANTILLAS_BASE = (
    {
        clave      => 'BIENVENIDA',
        nombre     => 'Bienvenida a OSpulso SaaS',
        disparador => 'Alta de Cliente',
        asunto     => 'Bienvenido a OSpulso SaaS — {{CLIENTE}}',
        cuerpo     => '<p>Hola <strong>{{CONTACTO}}</strong>,</p><p>Es un gusto darle la bienvenida a <strong>OSpulso</strong>. Hemos registrado exitosamente a <strong>{{CLIENTE}}</strong> ({{ID_CLIENTE}}) en nuestra plataforma comercial y de acompañamiento.</p><p>Su ejecutivo asignado es <strong>{{EJECUTIVO}}</strong> y estará disponible para apoyarle en el arranque y configuración de su operación clínica.</p><p>Quedamos a sus órdenes,<br>Equipo Comercial OSpulso</p>',
    },
    {
        clave      => 'ACTIVACION',
        nombre     => 'Activación de Suscripción y Acceso',
        disparador => 'Activación Suscripción',
        asunto     => 'Su suscripción {{PLAN}} ha sido activada — {{CLIENTE}}',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>Le confirmamos que la suscripción <strong>{{ID_SUSCRIPCION}}</strong> correspondiente a <strong>{{PRODUCTO}} — {{PLAN}}</strong> para <strong>{{CLIENTE}}</strong> se encuentra <strong>Activa</strong>.</p><p>Vigencia actual hasta: <strong>{{FECHA_VENCIMIENTO}}</strong> &bull; Importe contratado: <strong>{{IMPORTE}}</strong>.</p><p>Gracias por confiar en OSpulso,<br>Equipo Comercial OSpulso</p>',
    },
    {
        clave      => 'CONFIRMACION_PAGO',
        nombre     => 'Confirmación de Pago Recibido',
        disparador => 'Registro de Pago',
        asunto     => 'Confirmación de pago {{FOLIO_PAGO}} — {{CLIENTE}}',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>Confirmamos la recepción y aplicación de su pago (Referencia: <strong>{{FOLIO_PAGO}}</strong>) para <strong>{{CLIENTE}}</strong>.</p><p>Saldo pendiente actual en cartera: <strong>{{SALDO_PENDIENTE}}</strong>. Su comprobante de pago se encuentra disponible con su ejecutivo <strong>{{EJECUTIVO}}</strong>.</p><p>Agradecemos su puntualidad,<br>Administración y Cobranza OSpulso</p>',
    },
    {
        clave      => 'PROXIMO_VENCIMIENTO',
        nombre     => 'Aviso Preventivo de Próximo Vencimiento',
        disparador => 'Regla -15 / -7 / -3 días',
        asunto     => 'Recordatorio: su plan {{PLAN}} vence el {{FECHA_VENCIMIENTO}}',
        cuerpo     => '<p>Hola <strong>{{CONTACTO}}</strong>,</p><p>Le recordamos de forma preventiva que la suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PLAN}}) de <strong>{{CLIENTE}}</strong> tiene fecha de vencimiento el <strong>{{FECHA_VENCIMIENTO}}</strong>.</p><p>Importe de renovación: <strong>{{IMPORTE}}</strong>. Para garantizar la continuidad ininterrumpida de su operación, puede coordinar su renovación con <strong>{{EJECUTIVO}}</strong>.</p><p>Saludos cordiales,<br>Equipo OSpulso</p>',
    },
    {
        clave      => 'RECORDATORIO_PAGO',
        nombre     => 'Recordatorio de Pago Pendiente',
        disparador => 'Regla 0 días / Cargo Abierto',
        asunto     => 'Recordatorio de saldo pendiente ({{SALDO_PENDIENTE}}) — {{CLIENTE}}',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>Le compartimos el estado de cuenta de <strong>{{CLIENTE}}</strong>: actualmente presenta un saldo pendiente de <strong>{{SALDO_PENDIENTE}}</strong> correspondiente a su servicio <strong>{{PLAN}}</strong> (vencimiento {{FECHA_VENCIMIENTO}}).</p><p>Si ya realizó su transferencia o depósito, por favor comparta su comprobante respondiendo a este correo para aplicarlo de inmediato.</p><p>Atentamente,<br>Cobranza OSpulso</p>',
    },
    {
        clave      => 'PAGO_VENCIDO',
        nombre     => 'Notificación de Pago Vencido / Periodo de Gracia',
        disparador => 'Regla +3 días (En gracia)',
        asunto     => 'Aviso importante: pago vencido / periodo de gracia — {{CLIENTE}}',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>La suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PLAN}}) de <strong>{{CLIENTE}}</strong> venció el <strong>{{FECHA_VENCIMIENTO}}</strong> y cuenta con <strong>{{DIAS_GRACIA}} días de gracia</strong> para regularizar el saldo pendiente de <strong>{{SALDO_PENDIENTE}}</strong>.</p><p>Le invitamos a regularizar su pago a la brevedad para evitar interrupciones en el acceso a la plataforma.</p><p>Quedamos atentos,<br>Cobranza OSpulso</p>',
    },
    {
        clave      => 'AVISO_SUSPENSION',
        nombre     => 'Aviso Previo de Suspensión de Servicio',
        disparador => 'Regla +7 días (Previo bloqueo)',
        asunto     => 'Último aviso previo a suspensión — {{CLIENTE}} ({{ID_SUSCRIPCION}})',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>El periodo de gracia de la suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PLAN}}) de <strong>{{CLIENTE}}</strong> está por concluir con un saldo vencido de <strong>{{SALDO_PENDIENTE}}</strong>.</p><p>Por favor comuníquese con <strong>{{EJECUTIVO}}</strong> para registrar su pago o solicitar una prórroga autorizada y evitar la suspensión temporal del acceso. <em>Su información clínica permanece resguardada e íntegra en todo momento.</em></p><p>Atentamente,<br>Administración OSpulso</p>',
    },
    {
        clave      => 'SERVICIO_SUSPENDIDO',
        nombre     => 'Confirmación de Servicio Suspendido',
        disparador => 'Suspensión de Suscripción',
        asunto     => 'Servicio suspendido temporalmente — {{CLIENTE}} ({{ID_SUSCRIPCION}})',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>Le informamos que la suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PLAN}}) de <strong>{{CLIENTE}}</strong> ha sido suspendida temporalmente. Saldo pendiente: <strong>{{SALDO_PENDIENTE}}</strong>.</p><p><strong>Sus datos e historial clínico no han sido eliminados</strong> y se mantienen resguardados. En cuanto se regularice el saldo, reactivaremos el acceso de inmediato.</p><p>Atentamente,<br>Soporte y Cobranza OSpulso</p>',
    },
    {
        clave      => 'REACTIVACION',
        nombre     => 'Servicio Reactivado Correctamente',
        disparador => 'Reactivación de Suscripción',
        asunto     => 'Acceso reactivado — {{CLIENTE}} ({{ID_SUSCRIPCION}})',
        cuerpo     => '<p>Hola <strong>{{CONTACTO}}</strong>,</p><p>Nos da gusto confirmarle que la suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PLAN}}) de <strong>{{CLIENTE}}</strong> ha sido <strong>reactivada</strong> y su acceso a OSpulso opera con normalidad.</p><p>Vigencia actual hasta: <strong>{{FECHA_VENCIMIENTO}}</strong>. Gracias por continuar con nosotros.</p><p>Saludos,<br>Equipo OSpulso</p>',
    },
    {
        clave      => 'RENOVACION_EXITOSA',
        nombre     => 'Confirmación de Renovación de Periodo',
        disparador => 'Renovación de Suscripción',
        asunto     => 'Renovación confirmada hasta {{FECHA_VENCIMIENTO}} — {{CLIENTE}}',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>Confirmamos la renovación exitosa de la suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PRODUCTO}} — {{PLAN}}) para <strong>{{CLIENTE}}</strong>.</p><p>Nueva fecha de vigencia: <strong>{{FECHA_VENCIMIENTO}}</strong> &bull; Importe del periodo: <strong>{{IMPORTE}}</strong>.</p><p>Gracias por su preferencia,<br>Equipo Comercial OSpulso</p>',
    },
    {
        clave      => 'CANCELACION',
        nombre     => 'Confirmación de Cancelación de Suscripción',
        disparador => 'Cancelación de Suscripción',
        asunto     => 'Confirmación de cancelación {{ID_SUSCRIPCION}} — {{CLIENTE}}',
        cuerpo     => '<p>Estimado(a) <strong>{{CONTACTO}}</strong>,</p><p>Confirmamos el registro de cancelación de la suscripción <strong>{{ID_SUSCRIPCION}}</strong> ({{PLAN}}) para <strong>{{CLIENTE}}</strong> conforme a su solicitud/gestión administrativa.</p><p>Agradecemos el tiempo trabajado juntos. Para cualquier solicitud de respaldo o reactivación futura puede contactar a <strong>{{EJECUTIVO}}</strong>.</p><p>Atentamente,<br>Equipo OSpulso</p>',
    },
);

sub _asegurar_plantillas_base {
    my $exist = leer_crm_tabla_hashes('crm_plantillas.dat');
    my %ya    = map { uc($_->{CLAVE} // '') => 1 } @$exist;
    my $added = 0;
    foreach my $p (@PLANTILLAS_BASE) {
        next if $ya{uc($p->{clave})};
        my $pid = siguiente_folio_crm('PLT', 3);
        guardar_crm_fila('crm_plantillas.dat', [
            $pid, $p->{clave}, $p->{nombre}, $p->{disparador},
            $p->{asunto}, $p->{cuerpo}, '1', $ahora
        ]);
        $added++;
    }
    return $added;
}

_asegurar_plantillas_base();

# ==============================================================================
# HELPERS DE CONTEXTO, VARIABLES DINÁMICAS Y DESPACHO SMTP BLINDADO
# ==============================================================================
sub _clean_hdr {
    my ($v) = @_;
    return '' unless defined $v;
    $v =~ s/[\r\n\0]+/ /g;
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub _es_correo_valido {
    my ($addr) = @_;
    return 0 unless defined $addr;
    $addr =~ s/^\s+|\s+$//g;
    return ($addr =~ /^[^\s\@,;<>]+\@[^\s\@,;<>]+\.[^\s\@,;<>]{2,}$/) ? 1 : 0;
}

sub _encode_rfc2047 {
    my ($subj) = @_;
    $subj = _clean_hdr($subj);
    return '' if $subj eq '';
    my $bytes = utf8::is_utf8($subj) ? encode_utf8($subj) : $subj;
    return $bytes if $bytes =~ /^[\x20-\x7E]+$/;
    return '=?UTF-8?B?' . encode_base64($bytes, '') . '?=';
}

sub _html_a_texto {
    my ($html) = @_;
    my $t = $html // '';
    $t =~ s/<br\s*\/?>/\n/gi;
    $t =~ s/<\/p>/\n\n/gi;
    $t =~ s/<[^>]+>//g;
    $t =~ s/&nbsp;/ /gi;
    $t =~ s/&bull;/•/gi;
    $t =~ s/&amp;/&/gi;
    $t =~ s/&lt;/</gi;
    $t =~ s/&gt;/>/gi;
    $t =~ s/&quot;/"/gi;
    $t =~ s/\n{3,}/\n\n/g;
    $t =~ s/^\s+|\s+$//g;
    return $t;
}

sub _url_enc {
    my ($s) = @_;
    $s //= '';
    my $b = utf8::is_utf8($s) ? encode_utf8($s) : $s;
    $b =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
    return $b;
}

sub _cargar_ejecutivos_map {
    my %map = ();
    my $ufile = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $ufile && open(my $fh, '<:encoding(UTF-8)', $ufile)) {
        while (my $ln = <$fh>) {
            chomp($ln);
            next if $ln =~ /^#|^\s*$/;
            my @f = split(/!/, $ln);
            next if @f < 2;
            $map{$f[0]} = $f[1] if defined $f[0] && $f[0] ne '';
        }
        close($fh);
    }
    return \%map;
}

sub _money {
    my ($n) = @_;
    return '$' . sprintf('%.2f', ($n // 0) + 0);
}

sub _puede_ver_cliente {
    my ($cl) = @_;
    return 1 if $is_global;
    return (($cl->{ID_EJECUTIVO} // '') eq $id_usuario) ? 1 : 0;
}

sub _construir_variables {
    my ($id_cli, $id_sub) = @_;
    my $clis   = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli)  = grep { ($_->{ID_CLIENTE} // '') eq ($id_cli // '') } @$clis;
    my $ej_map = _cargar_ejecutivos_map();

    my $subs   = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $sub    = undef;
    if (($id_sub // '') ne '') {
        ($sub) = grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$subs;
    } elsif ($cli) {
        my @scli = grep { ($_->{ID_CLIENTE} // '') eq $cli->{ID_CLIENTE} } @$subs;
        ($sub) = grep { ($_->{ESTADO_ADMIN} // '') eq 'Activa' } @scli;
        $sub ||= $scli[0];
    }

    my %pmap  = map { ($_->{ID_PRODUCTO} // '') => ($_->{NOMBRE} // '') } @{ leer_crm_tabla_hashes('crm_productos.dat') };
    my %plmap = map { ($_->{ID_PLAN}     // '') => ($_->{NOMBRE} // '') } @{ leer_crm_tabla_hashes('crm_planes.dat') };

    my $saldo = 0;
    if ($cli) {
        for my $cg (@{ leer_crm_tabla_hashes('crm_cargos.dat') }) {
            next unless ($cg->{ID_CLIENTE} // '') eq $cli->{ID_CLIENTE};
            next if ($cg->{ESTADO} // '') =~ /^(Anulado|Cancelado)$/;
            $saldo += ($cg->{SALDO} // 0) + 0;
        }
    }

    my $ult_pago = 'Sin pagos registrados';
    if ($cli) {
        my @pgs = grep { ($_->{ID_CLIENTE} // '') eq $cli->{ID_CLIENTE} && ($_->{ESTADO} // '') ne 'Anulado' } @{ leer_crm_tabla_hashes('crm_pagos.dat') };
        $ult_pago = $pgs[-1]{ID_PAGO} if @pgs;
    }

    my $importe_sub = 0;
    if ($sub) {
        my $p = ($sub->{PRECIO_CONTRATADO} // 0) + 0;
        my $d = ($sub->{DESCUENTO_PCT} // 0) + 0;
        $importe_sub = $p * (1 - $d / 100);
        $importe_sub = 0 if $importe_sub < 0;
    }

    my %vars = (
        ID_CLIENTE        => ($cli ? $cli->{ID_CLIENTE} : 'CLI-0000'),
        CLIENTE           => ($cli ? $cli->{NOMBRE_COMERCIAL} : 'Cliente OSpulso'),
        CONTACTO          => ($cli ? ($cli->{CONTACTO_PRINCIPAL} || 'Administrador') : 'Administrador'),
        CORREO            => ($cli ? ($cli->{CORREO} || '') : ''),
        TELEFONO          => ($cli ? ($cli->{TELEFONO} || '') : ''),
        EJECUTIVO         => ($cli ? ($ej_map->{$cli->{ID_EJECUTIVO} // ''} || $usuario) : $usuario),
        ID_SUSCRIPCION    => ($sub ? $sub->{ID_SUSCRIPCION} : 'Sin suscripción'),
        PRODUCTO          => ($sub ? ($pmap{$sub->{ID_PRODUCTO} // ''} || 'OSpulso') : 'OSpulso'),
        PLAN              => ($sub ? ($plmap{$sub->{ID_PLAN} // ''} || 'Plan SaaS') : 'Plan SaaS'),
        IMPORTE           => _money($importe_sub),
        FECHA_VENCIMIENTO => ($sub ? ($sub->{FECHA_FIN} || $hoy) : $hoy),
        DIAS_GRACIA       => ($sub ? ($sub->{DIAS_GRACIA} // '5') : '5'),
        SALDO_PENDIENTE   => _money($saldo),
        FOLIO_PAGO        => $ult_pago,
    );
    return (\%vars, $cli, $sub);
}

sub _interpolar_vars {
    my ($texto, $vars) = @_;
    my $out = $texto // '';
    $out =~ s/\{\{([A-Z0-9_]+)\}\}/exists $vars->{$1} ? $vars->{$1} : "{{$1}}"/ge;
    return $out;
}

sub _envolver_html_correo {
    my ($asunto, $cuerpo_html) = @_;
    my $a_esc = $asunto // 'Notificación OSpulso';
    $a_esc =~ s/&/&amp;/g; $a_esc =~ s/</&lt;/g; $a_esc =~ s/>/&gt;/g;
    return qq{<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><title>$a_esc</title></head>
<body style="margin:0;padding:24px;background:#F8FBFF;font-family:'Plus Jakarta Sans',Arial,sans-serif;color:#102A43;">
  <div style="max-width:620px;margin:0 auto;background:#FFFFFF;border:1px solid #D9E2EC;border-radius:12px;overflow:hidden;">
    <div style="background:#F8FBFF;border-bottom:2px solid #19B7A5;padding:18px 24px;">
      <div style="font-size:18px;font-weight:700;color:#0A2A66;">OSpulso SaaS</div>
      <div style="font-size:12px;color:#486581;">Comunicaci&oacute;n Comercial y de Servicio</div>
    </div>
    <div style="padding:22px 24px;font-size:14px;line-height:1.6;color:#102A43;">
      $cuerpo_html
    </div>
    <div style="background:#F8FBFF;border-top:1px solid #D9E2EC;padding:12px 24px;font-size:11px;color:#627D98;">
      Mensaje enviado desde OSpulso CRM SaaS &bull; Este correo cuenta con trazabilidad auditable.
    </div>
  </div>
</body></html>};
}

sub _despachar_correo_crm {
    my (%args) = @_;
    my $para     = _clean_hdr($args{para});
    my $reply_to = _clean_hdr($args{reply_to});
    my $asunto   = _clean_hdr($args{asunto});
    my $cuerpo   = $args{cuerpo_html} // '';
    my $tel      = $args{telefono} // '';

    my $txt_plano = _html_a_texto($cuerpo);
    my $mailto    = 'mailto:' . _url_enc($para) . '?subject=' . _url_enc($asunto) . '&body=' . _url_enc($txt_plano);
    my $wa_num    = $tel; $wa_num =~ s/\D//g;
    $wa_num = '52' . $wa_num if length($wa_num) == 10;
    my $wa_url    = ($wa_num ne '')
        ? ('https://wa.me/' . $wa_num . '?text=' . _url_enc($asunto . "\n\n" . $txt_plano))
        : ('https://wa.me/?text=' . _url_enc($asunto . "\n\n" . $txt_plano));

    unless (_es_correo_valido($para)) {
        return {
            ok => 0, estado => 'Error', proveedor_id => '', error => "Correo destinatario inválido ($para)",
            mailto_url => $mailto, whatsapp_url => $wa_url, msg => "Correo destinatario inválido ($para)."
        };
    }

    my $html_full   = _envolver_html_correo($asunto, $cuerpo);
    my $has_ml      = eval "use MIME::Lite; 1;";
    unless ($has_ml) {
        return {
            ok => 1, estado => 'Fallback Local', proveedor_id => 'LOCAL_MAILTO',
            error => 'MIME::Lite no disponible en servidor local (XAMPP)',
            mailto_url => $mailto, whatsapp_url => $wa_url,
            msg => 'Registrado en bitácora CRM (Modo local sin SMTP). Usa "Abrir en cliente de correo" o "WhatsApp" para entregarlo.'
        };
    }

    my $subj_hdr    = _encode_rfc2047($asunto);
    my $html_octets = utf8::is_utf8($html_full) ? encode_utf8($html_full) : $html_full;
    my %hdrs = (
        From    => $AUTHORIZED_FROM,
        To      => $para,
        Subject => $subj_hdr,
    );
    $hdrs{'Reply-To'} = $reply_to if _es_correo_valido($reply_to);

    my $sent_ok = 0;
    my $err_msg = '';
    eval {
        my $msg = MIME::Lite->new(
            %hdrs,
            Type     => 'text/html; charset=UTF-8',
            Data     => $html_octets,
            Encoding => 'quoted-printable',
        );
        my $ok1 = eval { $msg->send('sendmail', FromSender => $AUTHORIZED_FROM); 1; };
        if (!$ok1) {
            $msg->send;
        }
        $sent_ok = 1;
    };
    $err_msg = $@ ? "$@" : '';
    $err_msg =~ s/[\r\n\|]+/ /g;

    if ($sent_ok) {
        return {
            ok => 1, estado => 'Enviado', proveedor_id => 'SENDMAIL_' . time(),
            error => '', mailto_url => $mailto, whatsapp_url => $wa_url,
            msg => "Correo despachado correctamente a $para."
        };
    }

    # Si estamos en Windows/XAMPP sin sendmail configurado, ofrecer fallback limpio sin falsear Enviado
    my $es_local_win = ($^O =~ /MSWin32/i) ? 1 : 0;
    return {
        ok           => $es_local_win ? 1 : 0,
        estado       => $es_local_win ? 'Fallback Local' : 'Error',
        proveedor_id => $es_local_win ? 'LOCAL_WIN_FALLBACK' : '',
        error        => $err_msg || 'Error SMTP/Sendmail',
        mailto_url   => $mailto,
        whatsapp_url => $wa_url,
        msg          => $es_local_win
            ? 'Registrado en bitácora CRM (entorno Windows local sin sendmail). Puedes abrir tu cliente de correo o WhatsApp.'
            : "Error al despachar correo: $err_msg",
    };
}

# ==============================================================================
# 1. METADATA PARA COMPOSITOR (CLIENTES, SUSCRIPCIONES, PLANTILLAS ACTIVAS)
# ==============================================================================
if ($action eq 'metadata') {
    my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $plts = leer_crm_tabla_hashes('crm_plantillas.dat');
    my %plmap = map { ($_->{ID_PLAN} // '') => ($_->{NOMBRE} // '') } @{ leer_crm_tabla_hashes('crm_planes.dat') };

    my @clis_out = ();
    my %cli_ok   = ();
    foreach my $c (@$clis) {
        next if ($c->{ESTADO_COMERCIAL} // '') eq 'Eliminado';
        next unless _puede_ver_cliente($c);
        $cli_ok{$c->{ID_CLIENTE}} = 1;
        push @clis_out, {
            ID_CLIENTE            => $c->{ID_CLIENTE},
            NOMBRE_COMERCIAL      => $c->{NOMBRE_COMERCIAL},
            CONTACTO_PRINCIPAL    => $c->{CONTACTO_PRINCIPAL},
            CORREO                => $c->{CORREO},
            TELEFONO              => $c->{TELEFONO},
            ID_ORG_SAAS           => $c->{ID_ORG_SAAS},
            ES_SATELITE_PROTEGIDO => es_tenant_protegido_satelite($c->{ID_ORG_SAAS} // '') ? 1 : 0,
        };
    }

    my @subs_out = ();
    foreach my $s (@$subs) {
        next unless $cli_ok{$s->{ID_CLIENTE} // ''};
        push @subs_out, {
            ID_SUSCRIPCION => $s->{ID_SUSCRIPCION},
            ID_CLIENTE     => $s->{ID_CLIENTE},
            PLAN_NOMBRE    => $plmap{$s->{ID_PLAN} // ''} || $s->{ID_PLAN},
            FECHA_FIN      => $s->{FECHA_FIN},
            ESTADO_ADMIN   => $s->{ESTADO_ADMIN},
        };
    }

    my @plts_act = grep { ($_->{ACTIVA} // '1') eq '1' } @$plts;
    my $cfg      = obtener_config_crm();

    _json_out({
        status     => 'success',
        hoy        => $hoy,
        reply_to   => ($cfg->{REPLY_TO_COMERCIAL} // ''),
        clientes   => \@clis_out,
        suscripciones => \@subs_out,
        plantillas => \@plts_act,
        variables  => [qw(CLIENTE CONTACTO CORREO ID_CLIENTE ID_SUSCRIPCION PRODUCTO PLAN IMPORTE SALDO_PENDIENTE FECHA_VENCIMIENTO DIAS_GRACIA FOLIO_PAGO EJECUTIVO)],
    });
}

# ==============================================================================
# 2. LISTADO DE PLANTILLAS (11 BASE + EDITABLES)
# ==============================================================================
if ($action eq 'list_templates') {
    my $plts = leer_crm_tabla_hashes('crm_plantillas.dat');
    foreach my $p (@$plts) {
        my $act = (($p->{ACTIVA} // '1') eq '1');
        $p->{BADGE} = obtener_badge_estado_crm($act ? 'Activo' : 'Inactivo');
    }
    _json_out({ status => 'success', data => $plts });
}

if ($action eq 'save_template') {
    my $id_plt = _p('id_plantilla');
    my $nombre = _p('nombre');
    my $disp   = _p('disparador', 'Manual');
    my $asunto = _p('asunto');
    my $cuerpo = _p_raw('cuerpo_html');
    my $activa = _p('activa', '1') eq '1' ? '1' : '0';

    _json_out({ status => 'error', message => 'ID de plantilla, nombre, asunto y cuerpo son obligatorios.' })
        unless $id_plt ne '' && $nombre ne '' && $asunto ne '' && $cuerpo ne '';

    # Sanitizar saltos de línea y pipes para flat-file seguro
    $cuerpo =~ s/\r?\n/ /g;
    $cuerpo =~ s/\|/&#124;/g;

    my $rows  = leer_crm_tabla('crm_plantillas.dat');
    my $found = 0;
    my $clave = '';
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_plt) {
            $clave  = $r->[1] // '';
            $r->[2] = $nombre;
            $r->[3] = $disp;
            $r->[4] = $asunto;
            $r->[5] = $cuerpo;
            $r->[6] = $activa;
            $r->[7] = $ahora;
            $found  = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Plantilla no encontrada.' }) unless $found;
    reescribir_crm_tabla('crm_plantillas.dat', $rows);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'PLANTILLA',
        id_entidad => $id_plt, accion => 'UPDATE_TEMPLATE', motivo => "Edición de plantilla $clave",
        detalle => { clave => $clave, nombre => $nombre, activa => $activa }
    );
    _json_out({ status => 'success', message => "Plantilla '$nombre' actualizada correctamente." });
}

if ($action eq 'seed_templates') {
    my $added = _asegurar_plantillas_base();
    _json_out({ status => 'success', added => $added, message => "Verificación completada: $added plantilla(s) restaurada(s)." });
}

# ==============================================================================
# 3. PREVIEW EN VIVO DE PLANTILLA CON VARIABLES REALES DEL CLIENTE/SUSCRIPCIÓN
# ==============================================================================
if ($action eq 'preview') {
    my $id_cli  = _p('id_cliente');
    my $id_sub  = _p('id_suscripcion');
    my $clave   = uc(_p('clave_plantilla'));
    my $as_in   = _p('asunto');
    my $cuer_in = _p_raw('cuerpo_html');

    my ($vars, $cli, $sub) = _construir_variables($id_cli, $id_sub);

    if ($clave ne '' && ($as_in eq '' || $cuer_in eq '')) {
        my $plts = leer_crm_tabla_hashes('crm_plantillas.dat');
        my ($p)  = grep { uc($_->{CLAVE} // '') eq $clave } @$plts;
        if ($p) {
            $as_in   = $p->{ASUNTO}      if $as_in eq '';
            $cuer_in = $p->{CUERPO_HTML} if $cuer_in eq '';
        }
    }

    my $asunto_fin = _interpolar_vars($as_in, $vars);
    my $cuerpo_fin = _interpolar_vars($cuer_in, $vars);

    _json_out({
        status                => 'success',
        asunto                => $asunto_fin,
        cuerpo_html           => $cuerpo_fin,
        cuerpo_texto          => _html_a_texto($cuerpo_fin),
        destinatario          => $vars->{CORREO} || '',
        telefono              => $vars->{TELEFONO} || '',
        es_satelite_protegido => ($cli && es_tenant_protegido_satelite($cli->{ID_ORG_SAAS} // '')) ? 1 : 0,
        variables             => $vars,
    });
}

# ==============================================================================
# 4. ENVÍO REAL DE COMUNICACIÓN Y REINTENTO (TRAZABILIDAD EN crm_comunicaciones_log.dat)
# ==============================================================================
if ($action eq 'send') {
    my $id_cli   = _p('id_cliente');
    my $id_sub   = _p('id_suscripcion');
    my $clave    = uc(_p('clave_plantilla', 'PERSONALIZADO'));
    my $dest     = lc(_p('destinatario'));
    my $asunto   = _p('asunto');
    my $cuerpo   = _p_raw('cuerpo_html');
    my $canal    = _p('canal', 'Correo');

    _json_out({ status => 'error', message => 'Cliente, destinatario, asunto y mensaje son obligatorios.' })
        unless $id_cli ne '' && $dest ne '' && $asunto ne '' && $cuerpo ne '';

    my ($vars, $cli, $sub) = _construir_variables($id_cli, $id_sub);
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $cli;
    _json_out({ status => 'error', code => 403, message => 'Sin acceso a este cliente.' }) unless _puede_ver_cliente($cli);

    my $asunto_fin = _interpolar_vars($asunto, $vars);
    my $cuerpo_fin = _interpolar_vars($cuerpo, $vars);
    my $cfg        = obtener_config_crm();
    my $reply_to   = $cfg->{REPLY_TO_COMERCIAL} // '';

    my $res;
    if ($canal eq 'WhatsApp') {
        my $txt = _html_a_texto($cuerpo_fin);
        my $wa_num = $cli->{TELEFONO} // ''; $wa_num =~ s/\D//g;
        $wa_num = '52' . $wa_num if length($wa_num) == 10;
        my $wa_url = ($wa_num ne '')
            ? ('https://wa.me/' . $wa_num . '?text=' . _url_enc($asunto_fin . "\n\n" . $txt))
            : ('https://wa.me/?text=' . _url_enc($asunto_fin . "\n\n" . $txt));
        $res = {
            ok => 1, estado => 'Enviado', proveedor_id => 'WA_LINK_' . time(),
            error => '', mailto_url => '', whatsapp_url => $wa_url,
            msg => 'Mensaje de WhatsApp registrado en bitácora y listo para abrir en WhatsApp Web.'
        };
    } else {
        $res = _despachar_correo_crm(
            para        => $dest,
            reply_to    => $reply_to,
            asunto      => $asunto_fin,
            cuerpo_html => $cuerpo_fin,
            telefono    => $cli->{TELEFONO} // '',
        );
    }

    my $id_log = siguiente_folio_crm('COM', 4);
    guardar_crm_fila('crm_comunicaciones_log.dat', [
        $id_log,
        $id_cli,
        $id_sub,
        $clave,
        $dest,
        $asunto_fin,
        $canal,
        $res->{estado},
        $res->{proveedor_id} // '',
        $res->{error} // '',
        $usuario,
        $ahora
    ]);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'COMUNICACION',
        id_entidad => $id_cli, accion => 'SEND_' . uc($canal), motivo => "Envío $clave a $dest ($res->{estado})",
        detalle => { id_log => $id_log, plantilla => $clave, estado => $res->{estado}, destinatario => $dest, id_suscripcion => $id_sub }
    );

    _json_out({
        status       => ($res->{ok} ? 'success' : 'error'),
        id_log       => $id_log,
        estado_envio => $res->{estado},
        mailto_url   => $res->{mailto_url} // '',
        whatsapp_url => $res->{whatsapp_url} // '',
        message      => $res->{msg},
    });
}

if ($action eq 'retry') {
    my $id_log = _p('id_log');
    _json_out({ status => 'error', message => 'ID de registro requerido.' }) unless $id_log ne '';

    my $logs = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
    my ($orig) = grep { ($_->{ID_LOG} // '') eq $id_log } @$logs;
    _json_out({ status => 'error', message => 'Registro de comunicación no encontrado.' }) unless $orig;

    my ($vars, $cli, $sub) = _construir_variables($orig->{ID_CLIENTE}, $orig->{ID_SUSCRIPCION});
    _json_out({ status => 'error', code => 403, message => 'Sin acceso a este cliente.' }) if $cli && !_puede_ver_cliente($cli);

    my $plts = leer_crm_tabla_hashes('crm_plantillas.dat');
    my ($p)  = grep { uc($_->{CLAVE} // '') eq uc($orig->{CLAVE_PLANTILLA} // '') } @$plts;
    my $cuerpo = $p ? _interpolar_vars($p->{CUERPO_HTML}, $vars) : '<p>' . ($orig->{ASUNTO} // 'Seguimiento OSpulso') . '</p>';
    my $cfg    = obtener_config_crm();

    my $res = _despachar_correo_crm(
        para        => $orig->{DESTINATARIO},
        reply_to    => ($cfg->{REPLY_TO_COMERCIAL} // ''),
        asunto      => $orig->{ASUNTO},
        cuerpo_html => $cuerpo,
        telefono    => ($cli ? $cli->{TELEFONO} : ''),
    );

    # Actualizar fila del log original
    my $rows = leer_crm_tabla('crm_comunicaciones_log.dat');
    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_log) {
            $r->[7]  = $res->{estado};
            $r->[8]  = $res->{proveedor_id} // '';
            $r->[9]  = $res->{error} // '';
            $r->[10] = $usuario;
            $r->[11] = $ahora;
            last;
        }
    }
    reescribir_crm_tabla('crm_comunicaciones_log.dat', $rows);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'COMUNICACION',
        id_entidad => ($orig->{ID_CLIENTE} || $id_log), accion => 'RETRY_SEND', motivo => "Reintento $id_log -> $res->{estado}",
        detalle => { id_log => $id_log, estado => $res->{estado} }
    );

    _json_out({
        status       => ($res->{ok} ? 'success' : 'error'),
        estado_envio => $res->{estado},
        mailto_url   => $res->{mailto_url} // '',
        whatsapp_url => $res->{whatsapp_url} // '',
        message      => $res->{msg},
    });
}

# ==============================================================================
# 5. DETALLE PARA DRAWER Y LISTADO SERVER-SIDE DE BITÁCORA
# ==============================================================================
if ($action eq 'get_log') {
    my $id_log = _p('id_log');
    my $logs   = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
    my ($row)  = grep { ($_->{ID_LOG} // '') eq $id_log } @$logs;
    _json_out({ status => 'error', message => 'Registro no encontrado.' }) unless $row;

    my %cli_map = map { ($_->{ID_CLIENTE} // '') => $_ } @{ leer_crm_tabla_hashes('crm_clientes.dat') };
    my $cli = $cli_map{$row->{ID_CLIENTE} // ''};
    _json_out({ status => 'error', code => 403, message => 'Sin acceso.' }) if $cli && !_puede_ver_cliente($cli);

    $row->{CLIENTE_NOMBRE} = $cli ? $cli->{NOMBRE_COMERCIAL} : ($row->{ID_CLIENTE} || '—');
    $row->{BADGE}          = obtener_badge_estado_crm(lc($row->{ESTADO_ENVIO} // '') eq 'fallback local' ? 'En proceso' : ($row->{ESTADO_ENVIO} || 'Enviado'));

    my $all_aud = leer_crm_tabla_hashes('crm_auditoria.dat');
    my @aud = reverse grep { (($_->{DETALLE_JSON} // '') =~ /\Q$id_log\E/) || (($_->{ID_ENTIDAD} // '') eq ($row->{ID_CLIENTE} // '') && ($_->{ENTIDAD} // '') eq 'COMUNICACION') } @$all_aud;
    @aud = @aud[0..5] if @aud > 6;

    _json_out({ status => 'success', log => $row, auditoria => \@aud });
}

# Acción por defecto: list_log (DataTables Server-Side)
my $logs     = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
my $clis     = leer_crm_tabla_hashes('crm_clientes.dat');
my %cli_map  = map { ($_->{ID_CLIENTE} // '') => $_ } @$clis;

my $f_estado  = _p('estado', 'ALL');
my $f_cliente = _p('id_cliente', '');
my $search    = lc(_p('search[value]', _p('q', '')));

my ($cnt_all, $cnt_env, $cnt_fb, $cnt_err) = (0, 0, 0, 0);
my @rows_out = ();

foreach my $l (reverse @$logs) {
    my $cid = $l->{ID_CLIENTE} // '';
    my $cli = $cli_map{$cid};
    next if $cli && !_puede_ver_cliente($cli);

    my $est = $l->{ESTADO_ENVIO} || 'Enviado';
    $cnt_all++;
    if    (lc($est) eq 'enviado')        { $cnt_env++; }
    elsif (lc($est) eq 'fallback local') { $cnt_fb++;  }
    else                                 { $cnt_err++; }

    next if $f_cliente ne '' && $cid ne $f_cliente;
    next if $f_estado ne 'ALL' && lc($est) ne lc($f_estado);

    my $b = (lc($est) eq 'fallback local')
        ? { clase => 'crm-sem-azul', icono => 'bi-laptop', texto => 'Fallback Local' }
        : obtener_badge_estado_crm($est);

    my $item = {
        %$l,
        CLIENTE_NOMBRE => ($cli ? $cli->{NOMBRE_COMERCIAL} : ($cid || '—')),
        BADGE          => $b,
    };

    if ($search ne '') {
        my $hay = lc(join(' ',
            $item->{ID_LOG}, $item->{ID_CLIENTE}, $item->{CLIENTE_NOMBRE},
            $item->{DESTINATARIO}, $item->{ASUNTO}, $item->{CLAVE_PLANTILLA}, $item->{ESTADO_ENVIO}
        ));
        next if index($hay, $search) == -1;
    }

    push @rows_out, $item;
}

my $filtered = scalar(@rows_out);
my $draw     = int(_p('draw', 0));
my $start    = int(_p('start', 0));
my $length   = int(_p('length', 10));

my @page = @rows_out;
if ($draw > 0 && $length > 0) {
    my $end = $start + $length - 1;
    $end = $#rows_out if $end > $#rows_out;
    @page = ($start <= $#rows_out) ? @rows_out[$start .. $end] : ();
}

_json_out({
    status          => 'success',
    draw            => $draw,
    recordsTotal    => $cnt_all,
    recordsFiltered => $filtered,
    counters        => { all => $cnt_all, enviados => $cnt_env, fallback => $cnt_fb, errores => $cnt_err },
    data            => \@page,
});
