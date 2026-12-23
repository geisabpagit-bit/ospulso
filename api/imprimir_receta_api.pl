#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use open qw(:std :utf8);
use CGI;
use JSON::PP ();
use Digest::SHA qw(sha256_hex);
use Encode qw(encode_utf8 decode_utf8);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

$CGI::POST_MAX = 12 * 1024 * 1024;

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'mail_utils.pl');
use utils::db_manager qw(leer_tabla);
use utils::pacientes_repo qw(buscar_paciente_por_id);
use utils::tenant_vault qw(resolver_tabla_por_paciente listar_rutas_tabla_todas_bovedas);

my $q = CGI->new;
my $session_data = eval { check_session($q) } || {};

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDIN,  ':encoding(UTF-8)');

# -------------------------------------------------------------------
# RUTINAS DE SANEAMIENTO UTF-8 Y ESCAPE HTML
# -------------------------------------------------------------------
sub fix_utf8 {
    my ($str) = @_;
    return '' unless defined $str;
    if (!utf8::is_utf8($str)) {
        my $dec = eval { decode_utf8($str) };
        $str = $dec if defined $dec;
    }
    if ($str =~ /Ã[\x80-\xBF]|Â[\x80-\xBF]/) {
        my $repaired = eval { Encode::decode('UTF-8', Encode::encode('iso-8859-1', $str)) };
        return $repaired if defined $repaired && length($repaired);
    }
    $str =~ s/Ã¡/á/g; $str =~ s/Ã©/é/g; $str =~ s/Ã­/í/g; $str =~ s/Ã³/ó/g; $str =~ s/Ãº/ú/g;
    $str =~ s/Ã±/ñ/g; $str =~ s/Ã‘/Ñ/g; $str =~ s/Â°/°/g; $str =~ s/Â¿/¿/g; $str =~ s/Â¡/¡/g;
    $str =~ s/â€¢/•/g; $str =~ s/â€”/—/g; $str =~ s/â€“/–/g;
    return $str;
}

sub fix_hash_utf8 {
    my ($h) = @_;
    return unless ref($h) eq 'HASH';
    for my $k (keys %$h) {
        if (ref($h->{$k}) eq 'HASH')      { fix_hash_utf8($h->{$k}); }
        elsif (ref($h->{$k}) eq 'ARRAY')  { fix_array_utf8($h->{$k}); }
        elsif (!ref($h->{$k}))            { $h->{$k} = fix_utf8($h->{$k}); }
    }
}

sub fix_array_utf8 {
    my ($arr) = @_;
    return unless ref($arr) eq 'ARRAY';
    for my $item (@$arr) {
        if (ref($item) eq 'HASH')         { fix_hash_utf8($item); }
        elsif (ref($item) eq 'ARRAY')     { fix_array_utf8($item); }
        elsif (!ref($item))               { $item = fix_utf8($item); }
    }
}

sub esc { return utils::org_branding_utils::escape_html($_[0]); }

sub _json_decode_safe {
    my ($raw) = @_;
    return undef unless defined $raw && $raw =~ /\S/;
    my $clean = $raw;
    $clean =~ s/\\n/\n/g;
    my $res = eval { JSON::PP->new->utf8(0)->decode($clean) };
    if (!$res) {
        $res = eval { JSON::PP->new->utf8(1)->decode(encode_utf8($clean)) };
    }
    return $res;
}

sub _json_response {
    my ($payload, $status) = @_;
    my %hdr = (-type => 'application/json', -charset => 'UTF-8');
    $hdr{-status} = $status if $status;
    print $q->header(%hdr);
    print JSON::PP->new->utf8(0)->encode($payload);
    exit;
}

my $accion = $q->param('accion') || '';

# -------------------------------------------------------------------
# GUARDIA DE SESIÓN Y RBAC (API-RBAC)
# -------------------------------------------------------------------
unless ($session_data && $session_data->{session_ok}) {
    if ($accion eq 'send_email') {
        _json_response({ ok => JSON::PP::false, msg => 'Sesión expirada. Recargue la página para iniciar sesión.' }, '401 Unauthorized');
    }
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $sess_emp  = $session_data->{id_empresa} // 0;
my $sess_suc  = $session_data->{id_sucursal} // '';
my $sess_role = $session_data->{role} // '';
my $sess_uid  = $session_data->{id_usuario} // $session_data->{id_registro} // '';

my $puede_leer = ($sess_role eq 'Paciente')
    ? 1
    : utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'R', $sess_uid);

unless ($puede_leer) {
    if ($accion eq 'send_email') {
        _json_response({ ok => JSON::PP::false, msg => 'Sin permiso RBAC para consultar o enviar recetas.' }, '403 Forbidden');
    }
    print $q->header(-type => 'text/html', -charset => 'UTF-8', -status => '403 Forbidden');
    print "<h3>Acceso denegado por política RBAC.</h3>";
    exit;
}

# -------------------------------------------------------------------
# ACCIÓN AJAX: ENVÍO REAL DE RECETA POR CORREO ELECTRÓNICO (POST)
# -------------------------------------------------------------------
if ($accion eq 'send_email') {
    my $para         = fix_utf8($q->param('para') // '');
    my $asunto       = fix_utf8($q->param('asunto') // '');
    my $mensaje_usr  = fix_utf8($q->param('mensaje') // '');
    my $id_pac_mail  = $q->param('id_paciente') // '';
    my $folio_mail   = fix_utf8($q->param('folio') // '');
    my $pac_nom_mail = fix_utf8($q->param('paciente_nombre') // '');
    my $med_nom_mail = fix_utf8($q->param('medico_nombre') // '');
    my $med_ced_mail = fix_utf8($q->param('medico_cedula') // '');
    my $med_esp_mail = fix_utf8($q->param('medico_espe') // '');
    my $vence_mail   = fix_utf8($q->param('fecha_vence') // '');
    my $qr_url_mail  = fix_utf8($q->param('qr_url') // '');
    my $items_j_mail = fix_utf8($q->param('items_json') // '[]');
    my $pdf_b64_raw  = $q->param('pdf_base64') // '';
    my $pdf_fname_in = fix_utf8($q->param('pdf_filename') // "Receta_Medica_$folio_mail.pdf");

    $para =~ s/^\s+|\s+$//g;
    $id_pac_mail =~ s/[^\w\-]//g;

    unless ($para =~ /^[^\s\@]+\@[^\s\@]+\.[^\s\@]+$/) {
        _json_response({ ok => JSON::PP::false, msg => "El correo destinatario no es válido ($para)." });
    }

    my $org_mail = utils::org_branding_utils::cargar_branding_org($sess_emp, $sess_suc, '../');
    fix_hash_utf8($org_mail);
    $asunto ||= "Receta Médica Digital - Folio $folio_mail | $org_mail->{nombre_negocio}";

    my $items_mail = _json_decode_safe($items_j_mail);
    $items_mail = [] unless ref($items_mail) eq 'ARRAY';

    my $meds_html_rows = '';
    my $meds_txt_list  = '';
    my $n_idx = 1;
    foreach my $m (@$items_mail) {
        my $g = esc($m->{generico} || $m->{farmaco} || '');
        my $c = esc($m->{concentracion} || $m->{dosis} || '');
        my $f = esc($m->{forma} || $m->{presentacion} || '');
        my $p = esc($m->{posologia} || $m->{frecuencia} || '');
        my $d = esc($m->{duracion} || '');
        my $v = esc($m->{via} || 'Oral');
        next if $g eq '';
        $meds_html_rows .= qq{
            <tr>
                <td style="padding:8px 10px;border-bottom:1px solid #e2e8f0;font-weight:700;color:#0A2A66;">$n_idx. $g $c</td>
                <td style="padding:8px 10px;border-bottom:1px solid #e2e8f0;color:#334155;">$f ($v)</td>
                <td style="padding:8px 10px;border-bottom:1px solid #e2e8f0;color:#0f172a;">$p @{[$d ? "($d)" : '']}</td>
            </tr>
        };
        $meds_txt_list .= "$n_idx. " . ($m->{generico} || $m->{farmaco} || '') . ($m->{concentracion} ? " $m->{concentracion}" : '') . " - " . ($m->{posologia} || '') . "\n";
        $n_idx++;
    }

    my $msg_usr_html = esc($mensaje_usr);
    $msg_usr_html =~ s/\r?\n/<br>/g;
    my $org_nom_e = esc($org_mail->{nombre_negocio});
    my $org_dom_e = esc($org_mail->{domicilio});
    my $org_tel_e = esc($org_mail->{telefono});
    my $org_em_e  = esc($org_mail->{email});
    my $pac_nom_e = esc($pac_nom_mail || 'Paciente');
    my $med_nom_e = esc($med_nom_mail || 'Médico Tratante');
    my $med_ced_e = esc($med_ced_mail);
    my $med_esp_e = esc($med_esp_mail);
    my $fol_e     = esc($folio_mail);
    my $vence_e   = esc($vence_mail);
    my $qr_e      = esc($qr_url_mail);

    my $cuerpo_html = qq{
<!DOCTYPE html>
<html lang="es-MX">
<body style="font-family:'Plus Jakarta Sans',Arial,sans-serif;background:#f1f5f9;margin:0;padding:20px;color:#0f172a;">
  <div style="max-width:640px;margin:0 auto;background:#ffffff;border-radius:14px;border:1px solid #e2e8f0;overflow:hidden;">
    <div style="background:linear-gradient(135deg,#0A2A66 0%,#0E4D7C 100%);color:#ffffff;padding:20px 24px;">
      <div style="font-size:18px;font-weight:800;">$org_nom_e</div>
      <div style="font-size:12px;opacity:0.88;margin-top:4px;">Receta Médica Digital &bull; Folio: <strong>$fol_e</strong></div>
    </div>
    <div style="padding:22px 24px;font-size:14px;line-height:1.55;">
      <p style="margin-top:0;">Estimado(a) <strong>$pac_nom_e</strong>,</p>
      @{[$msg_usr_html ? qq{<p style="background:#f8fafc;border-left:3px solid #00C0B5;padding:10px 14px;border-radius:6px;margin:14px 0;">$msg_usr_html</p>} : '']}
      <div style="margin:14px 0;font-size:13px;color:#334155;">
        <strong>Médico Prescriptor:</strong> $med_nom_e @{[$med_esp_e ? "($med_esp_e)" : '']} @{[$med_ced_e ? "&bull; Céd. Prof. $med_ced_e" : '']}<br>
        @{[$vence_e ? "<strong>Vigencia de receta:</strong> $vence_e (30 días naturales)<br>" : '']}
      </div>
      @{[$meds_html_rows ? qq{
      <table style="width:100%;border-collapse:collapse;font-size:13px;margin:14px 0;border:1px solid #e2e8f0;">
        <thead>
          <tr style="background:#f1f5f9;text-align:left;font-size:11px;text-transform:uppercase;color:#475569;">
            <th style="padding:8px 10px;">Medicamento</th>
            <th style="padding:8px 10px;">Presentación / Vía</th>
            <th style="padding:8px 10px;">Posología</th>
          </tr>
        </thead>
        <tbody>$meds_html_rows</tbody>
      </table>} : '']}
      @{[$qr_e ? qq{
      <div style="margin:18px 0;text-align:center;">
        <a href="$qr_e" style="display:inline-block;background:#0A2A66;color:#ffffff;text-decoration:none;font-weight:700;padding:10px 22px;border-radius:999px;font-size:13px;">Verificar Autenticidad de Receta</a>
      </div>} : '']}
      <hr style="border:none;border-top:1px solid #e2e8f0;margin:18px 0;">
      <div style="font-size:12px;color:#64748b;">
        <strong>$org_nom_e</strong>@{[$org_dom_e ? "<br>$org_dom_e" : '']}@{[$org_tel_e ? "<br>Tel. $org_tel_e" : '']}@{[$org_em_e ? " &bull; $org_em_e" : '']}
      </div>
    </div>
  </div>
</body>
</html>
    };

    # Despacho unificado con MIME::Lite vía utils/mail_utils.pl (mismo método de comunicacion_masiva.pl, previene exit 256)
    my $body_plain = "Estimado(a) $pac_nom_mail,\n\n"
        . ($mensaje_usr ne '' ? "$mensaje_usr\n\n" : '')
        . "Folio de Receta: $folio_mail\n"
        . "Médico: $med_nom_mail" . ($med_ced_mail ? " (Céd. $med_ced_mail)" : '') . "\n"
        . ($vence_mail ? "Vigencia: $vence_mail\n" : '')
        . ($meds_txt_list ne '' ? "\nMedicamentos prescritos:\n$meds_txt_list" : '')
        . ($qr_url_mail ne '' ? "\nEnlace de verificación oficial:\n$qr_url_mail\n" : '')
        . "\nAtentamente,\n$org_mail->{nombre_negocio}";

    my $res_mail = utils::mail_utils::enviar_correo_documento(
        to           => $para,
        reply_to     => ($org_mail->{email} || ''),
        subject      => $asunto,
        html_body    => $cuerpo_html,
        text_body    => $body_plain,
        pdf_base64   => $pdf_b64_raw,
        pdf_filename => $pdf_fname_in,
        id_paciente  => ($id_pac_mail ne '' ? $id_pac_mail : '0'),
        resumen_log  => "Receta Folio $folio_mail" . ($mensaje_usr ne '' ? " · $mensaje_usr" : ''),
    );

    _json_response({
        ok               => $res_mail->{ok} ? JSON::PP::true : JSON::PP::false,
        sent             => $res_mail->{sent} ? JSON::PP::true : JSON::PP::false,
        local_fallback   => $res_mail->{local_fallback} ? JSON::PP::true : JSON::PP::false,
        smtp_unavailable => $res_mail->{smtp_unavailable} ? JSON::PP::true : JSON::PP::false,
        recipient        => $res_mail->{recipient} || $para,
        pdf_attached     => $res_mail->{pdf_attached} ? JSON::PP::true : JSON::PP::false,
        pdf_filename     => $res_mail->{pdf_filename} || $pdf_fname_in,
        mailto_url       => $res_mail->{mailto_url} || '',
        msg              => $res_mail->{msg} || '',
    });
}

# -------------------------------------------------------------------
# 1. IDENTIFICADORES DE SOLICITUD Y PARÁMETROS DE PREVIEW / RETORNO
# -------------------------------------------------------------------
my $id_receta       = $q->param('id_receta') || '';
my $id_consulta     = $q->param('id_consulta') || '';
my $id_paciente_req = $q->param('id_paciente') || $q->param('id') || '';
my $is_preview      = ($q->param('preview') || $q->param('wizard_preview')) ? 1 : 0;
my $return_url_raw  = $q->param('return_url') || '';

$id_receta       =~ s/[^\w\-]//g;
$id_consulta     =~ s/[^\w\-]//g;
$id_paciente_req =~ s/[^\w\-]//g;

# -------------------------------------------------------------------
# 2. CARGAR RECETA DESDE bóveda multitenant (recetas.dat) Y CONSULTA (consultas_clinicas.dat)
# -------------------------------------------------------------------
my $_rec_emp = $session_data->{id_empresa} // '0';
my $_rec_rol = $session_data->{role} // '';
my $receta_paths = ($_rec_rol eq 'Paciente' || $_rec_rol eq 'Administrador Global' || !$_rec_emp || $_rec_emp eq '0')
    ? listar_rutas_tabla_todas_bovedas('recetas.dat')
    : [ resolver_tabla_por_paciente($id_paciente_req, $_rec_emp, 'recetas.dat') ];
my $receta_row;

if (!$is_preview) {
    REC_SEARCH: for my $receta_file (@$receta_paths) {
        next unless -e $receta_file && open(my $fh, '<:encoding(UTF-8)', $receta_file);
        my $header = <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            if (($id_receta ne '' && $c[0] eq $id_receta) || ($id_consulta ne '' && $c[1] eq $id_consulta)) {
                $receta_row = \@c;
                close($fh);
                last REC_SEARCH;
            }
        }
        close($fh);
    }
}

my $cons_paths = ($_rec_rol eq 'Paciente' || $_rec_rol eq 'Administrador Global' || !$_rec_emp || $_rec_emp eq '0')
    ? listar_rutas_tabla_todas_bovedas('consultas_clinicas.dat')
    : [ resolver_tabla_por_paciente($id_paciente_req || ($receta_row ? $receta_row->[2] : ''), $_rec_emp, 'consultas_clinicas.dat') ];
my $consulta_raw = {};

if (!$is_preview && ($id_consulta ne '' || $receta_row)) {
    CONS_SEARCH: for my $cons_file (@$cons_paths) {
        next unless -e $cons_file && open(my $fhc, '<:encoding(UTF-8)', $cons_file);
        my $h = <$fhc>;
        while (my $line = <$fhc>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            my $match_c = ($id_consulta ne '' && $c[0] eq $id_consulta);
            my $match_r = ($receta_row && $receta_row->[1] && $c[0] eq $receta_row->[1]);
            if ($match_c || $match_r) {
                my $p = _json_decode_safe($c[5] // '{}') || {};
                my $ts = $c[4] || time();
                my @lt = localtime($ts);
                my $f_str = sprintf('%04d-%02d-%02d', $lt[5]+1900, $lt[4]+1, $lt[3]);
                my $h_str = sprintf('%02d:%02d', $lt[2], $lt[1]);

                $consulta_raw = {
                    id_consulta => $c[0],
                    id_paciente => $c[1],
                    id_cita     => $c[2],
                    id_medico   => $c[3],
                    timestamp   => $ts,
                    fecha       => $f_str,
                    hora        => $h_str,
                    data        => $p
                };

                if (!$receta_row && ref($p) eq 'HASH' && (($p->{requiere_receta} // '') eq '1' || (ref($p->{medicamentos}) eq 'ARRAY' && @{$p->{medicamentos}}))) {
                    my $meds_str = eval { JSON::PP->new->utf8(0)->encode($p->{medicamentos} || []) } || '[]';
                    $receta_row = [
                        'REC-' . $ts,
                        $c[0],
                        $c[1],
                        $c[3],
                        $f_str,
                        $p->{receta_folio} || "REC-$f_str",
                        $p->{diagnostico_principal} || '',
                        $meds_str
                    ];
                }
                close($fhc);
                last CONS_SEARCH;
            }
        }
        close($fhc);
    }
}

# -------------------------------------------------------------------
# 3. PARSEAR MEDICAMENTOS Y DATOS CLÍNICOS (BD o POST LIVE PREVIEW)
# -------------------------------------------------------------------
my $items  = [];
my $d_cons = $consulta_raw->{data} || {};

if ($is_preview) {
    # Sobrescribir con el borrador vivo enviado por POST desde el Wizard SOAP
    for my $field (qw(
        ta peso talla diagnostico_principal clave_diagnostico_cie10
        diagnosticos_secundarios_json alergias es_nkda antecedentes_patologicos
        indicaciones_higienico receta_indicaciones_extra datos_alarma
        laboratorios_solicitados gabinete_solicitados receta_folio
        hash_nom151 especialidad
    )) {
        my $v = $q->param($field);
        $d_cons->{$field} = fix_utf8($v) if defined $v && $v ne '';
    }
    my $rj_post = $q->param('receta_json');
    if (defined $rj_post && $rj_post =~ /\S/) {
        my $decoded_post = _json_decode_safe(fix_utf8($rj_post));
        $items = $decoded_post if ref($decoded_post) eq 'ARRAY';
    }
} else {
    if ($receta_row && $receta_row->[7]) {
        my $parsed = _json_decode_safe($receta_row->[7]);
        if (ref($parsed) eq 'ARRAY') {
            $items = $parsed;
        } elsif (ref($parsed) eq 'HASH') {
            if (ref($parsed->{receta_json}) eq 'ARRAY') {
                $items = $parsed->{receta_json};
            } elsif ($parsed->{receta_json}) {
                my $sub = _json_decode_safe($parsed->{receta_json});
                $items = $sub if ref($sub) eq 'ARRAY';
            } elsif (ref($parsed->{medicamentos}) eq 'ARRAY') {
                $items = $parsed->{medicamentos};
            }
        }
    }
    if (!@$items && ref($d_cons->{medicamentos}) eq 'ARRAY') {
        $items = $d_cons->{medicamentos};
    }
    if (!@$items && $d_cons->{receta_json}) {
        my $rj = ref($d_cons->{receta_json}) eq 'ARRAY' ? $d_cons->{receta_json} : _json_decode_safe($d_cons->{receta_json});
        $items = $rj if ref($rj) eq 'ARRAY';
    }
}

if (ref($items) eq 'ARRAY') {
    @$items = grep {
        ref($_) eq 'HASH' && (
            (defined $_->{generico}  && $_->{generico}  =~ /\S/) ||
            (defined $_->{comercial} && $_->{comercial} =~ /\S/) ||
            (defined $_->{farmaco}   && $_->{farmaco}   =~ /\S/)
        )
    } @$items;
} else {
    $items = [];
}

# -------------------------------------------------------------------
# 4. RESOLVER PACIENTE, MÉDICO, ORGANIZACIÓN REAL Y URL DE RETORNO
# -------------------------------------------------------------------
my $target_pac_id = ($receta_row ? $receta_row->[2] : '') || $consulta_raw->{id_paciente} || $id_paciente_req || '';

my $paciente = {
    id        => $target_pac_id,
    nombre    => 'Sin registro',
    curp      => '',
    email     => '',
    fecha_nac => '',
    edad      => '',
    sexo      => '',
    telefono  => '',
    ts        => '',
    alergias  => '',
    tenant    => ''
};

if ($target_pac_id ne '') {
    my $p = buscar_paciente_por_id($target_pac_id, $session_data->{id_empresa} // '0');
    if ($p) {
        $paciente->{id}        = $p->[0];
        $paciente->{nombre}    = $p->[2] // 'Sin registro';
        $paciente->{curp}      = $p->[4] // '';
        $paciente->{email}     = $p->[5] // '';
        $paciente->{fecha_nac} = $p->[6] // '';
        $paciente->{sexo}      = $p->[7] // '';
        $paciente->{ts}        = $p->[11] // '';
        $paciente->{telefono}  = $p->[12] // '';
        $paciente->{tenant}    = $p->[13] // '';
        $paciente->{alergias}  = $p->[15] // '';
    }
}

my @now_lt = localtime();
my $anio_actual = $now_lt[5] + 1900;
if ($paciente->{fecha_nac} =~ /^(\d{4})-(\d{2})-(\d{2})$/) {
    my ($py, $pm, $pd) = ($1, $2, $3);
    my $e = $anio_actual - $py;
    $e-- if (($now_lt[4] + 1) < $pm || (($now_lt[4] + 1) == $pm && $now_lt[3] < $pd));
    $paciente->{edad} = "$e años";
}

# Resolver Médico Real (sin hardcodes)
my $target_med_id = ($receta_row ? $receta_row->[3] : '') || $consulta_raw->{id_medico} || $session_data->{id_medico} || $sess_uid || '';
my $medico = utils::org_branding_utils::cargar_datos_medico($target_med_id, $session_data->{usuario}, '../');
$medico->{especialidad} = $d_cons->{especialidad} if $d_cons->{especialidad} && $d_cons->{especialidad} =~ /\S/;

# Resolver Organización Real (prioridad: sesión -> negocio del médico -> tenant del paciente)
my ($pac_org_id) = split(/:/, $paciente->{tenant} || '');
my $id_org_real = ($sess_emp && $sess_emp ne '0') ? $sess_emp : ($medico->{id_negocio} || $pac_org_id || $sess_emp);
my $org = utils::org_branding_utils::cargar_branding_org($id_org_real, $sess_suc, '../');

# Resolver Return URL + Ancla exactos de quien invocó la receta
my $default_return = $target_pac_id ne ''
    ? "../views/render_expediente_clinico.pl?id=$target_pac_id#tab10"
    : '../views/mis_consultas.pl';
my $referer_raw = $ENV{HTTP_REFERER} || '';
my $return_url  = utils::org_branding_utils::sanear_return_url($return_url_raw || $referer_raw, $default_return);

my $return_label = 'Volver al Origen';
if ($return_url =~ /render_consultas_privado\.pl/i) {
    $return_label = 'Volver a la Consulta';
} elsif ($return_url =~ /#tab13\b/i) {
    $return_label = 'Volver a Archivos';
} elsif ($return_url =~ /#tab10\b/i) {
    $return_label = 'Volver al Hub de Consultas';
} elsif ($return_url =~ /render_expediente_clinico\.pl/i) {
    $return_label = 'Volver al Expediente';
} elsif ($return_url =~ /mis_consultas\.pl/i) {
    $return_label = 'Volver a Mis Consultas';
}

fix_hash_utf8($org);
fix_hash_utf8($paciente);
fix_hash_utf8($medico);
fix_array_utf8($items);

# -------------------------------------------------------------------
# 5. ESTADO VACÍO (SIN RECETA / SIN FÁRMACOS — CERO DEMO INVENTADO)
# -------------------------------------------------------------------
if (!@$items) {
    my $ret_e     = esc($return_url);
    my $ret_lbl_e = esc($return_label);
    my $org_tit_e = esc($org->{nombre_negocio});
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Sin Receta Médica | $org_tit_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght\@400;600;700;800&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <link rel="stylesheet" href="../css/receta_medica_digital.css?v=$^T">
    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js" defer></script>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js" defer></script>
    <script src="../js/doc_wysiwyg_pdf.js?v=$^T" defer></script>
</head>
<body>
    <header class="receta-mt-shell no-print">
        <div class="receta-mt-tier1">
            <div class="receta-t1-left">
                <a href="$ret_e" class="receta-btn-back"><i class="bi bi-arrow-left"></i><span>$ret_lbl_e</span></a>
                <div class="receta-t1-identity">
                    <div class="receta-t1-title-row">
                        <h1 class="receta-t1-title">Receta Médica Digital</h1>
                    </div>
                    <div class="receta-t1-patient">$org_tit_e</div>
                </div>
            </div>
        </div>
    </header>
    <main class="receta-empty-wrap">
        <div class="receta-empty-card">
            <div class="receta-empty-icon"><i class="bi bi-capsule"></i></div>
            <h4 class="fw-bold mb-2">Sin Receta Médica Emitida</h4>
            <p class="text-muted small mb-4">Esta consulta no cuenta con medicamentos prescritos registrados para generar una receta médica oficial.</p>
            <a href="$ret_e" class="btn btn-primary rounded-pill px-4 fw-bold"><i class="bi bi-arrow-left me-1"></i> $ret_lbl_e</a>
        </div>
    </main>
</body>
</html>
HTML
    exit;
}

# -------------------------------------------------------------------
# 6. METADATOS CLÍNICOS REALES (SIN FALLBACKS DEMO INVENTADOS)
# -------------------------------------------------------------------
my $f_hoy_cst = sprintf('%02d/%02d/%04d', $now_lt[3], $now_lt[4]+1, $anio_actual);
my $h_hoy_cst = sprintf('%02d:%02d', $now_lt[2], $now_lt[1]);

my $ts_base = $consulta_raw->{timestamp} || time();
my @em_lt   = localtime($ts_base);
my $fecha_emision_iso = ($receta_row ? $receta_row->[4] : '') || $consulta_raw->{fecha} || sprintf('%04d-%02d-%02d', $em_lt[5]+1900, $em_lt[4]+1, $em_lt[3]);
my $fecha_emision_vis = $fecha_emision_iso =~ /^(\d{4})-(\d{2})-(\d{2})$/ ? "$3/$2/$1" : $f_hoy_cst;
my $hora_emision      = $consulta_raw->{hora} || $h_hoy_cst;

my @vence_lt  = localtime($ts_base + (30 * 86400));
my @meses_nom = qw(Enero Febrero Marzo Abril Mayo Junio Julio Agosto Septiembre Octubre Noviembre Diciembre);
my $fecha_vence_str = sprintf('%02d de %s de %04d', $vence_lt[3], $meses_nom[$vence_lt[4]], $vence_lt[5]+1900);

my $folio = ($receta_row ? $receta_row->[5] : '') || $d_cons->{receta_folio} || ($is_preview ? "PREV-$anio_actual" . sprintf('%02d%02d', $now_lt[4]+1, $now_lt[3]) : "REC-$fecha_emision_iso");
$folio = fix_utf8($folio);

# Signos vitales reales (solo mostrar si existen)
my $ta_val    = fix_utf8($d_cons->{ta} // '');
my $peso_val  = fix_utf8($d_cons->{peso} // '');
my $talla_val = fix_utf8($d_cons->{talla} // '');
my $imc_val   = '';
my $p_num = $peso_val;  $p_num =~ s/[^0-9.]//g;
my $t_num = $talla_val; $t_num =~ s/[^0-9.]//g;
if ($p_num ne '' && $p_num > 0 && $t_num ne '' && $t_num > 0) {
    my $tm = $t_num > 3 ? $t_num / 100 : $t_num;
    $imc_val = sprintf('%.1f', $p_num / ($tm * $tm)) if $tm > 0;
}

# Diagnósticos reales (soportando diagnosticos_secundarios_json del wizard)
my $dx_principal = fix_utf8($d_cons->{diagnostico_principal} || ($receta_row ? $receta_row->[6] : '') || '');
my $dx_cie10     = fix_utf8($d_cons->{clave_diagnostico_cie10} || '');
my $dx_sec_str   = '';
if ($d_cons->{diagnosticos_secundarios_json}) {
    my $sec_arr = ref($d_cons->{diagnosticos_secundarios_json}) eq 'ARRAY'
        ? $d_cons->{diagnosticos_secundarios_json}
        : _json_decode_safe($d_cons->{diagnosticos_secundarios_json});
    if (ref($sec_arr) eq 'ARRAY' && @$sec_arr) {
        my @labels;
        for my $sd (@$sec_arr) {
            if (ref($sd) eq 'HASH') {
                my $lbl = join(' ', grep { defined $_ && $_ ne '' } ($sd->{clave} || $sd->{codigo}, $sd->{descripcion} || $sd->{nombre}));
                push @labels, fix_utf8($lbl) if $lbl ne '';
            } elsif (!ref($sd) && $sd =~ /\S/) {
                push @labels, fix_utf8($sd);
            }
        }
        $dx_sec_str = join('; ', @labels);
    }
}
if ($dx_sec_str eq '' && $d_cons->{diagnosticos_secundarios}) {
    $dx_sec_str = fix_utf8($d_cons->{diagnosticos_secundarios});
}

# Alergias reales (condicional: nunca inventar betalactámicos)
my $es_nkda = (($d_cons->{es_nkda} // '') eq '1') ? 1 : 0;
my $alergias_raw = fix_utf8($d_cons->{alergias} || $paciente->{alergias} || '');
my $tiene_alergias = (!$es_nkda && $alergias_raw =~ /\S/ && $alergias_raw !~ /^(?:negad\w*|ningun\w*|sin alergias.*|nkda|no aplica|n\/a)$/i) ? 1 : 0;

# Indicaciones higiénico-dietéticas, estudios y datos de alarma reales
my @indic_parts;
push @indic_parts, fix_utf8($d_cons->{indicaciones_higienico})     if ($d_cons->{indicaciones_higienico} // '') =~ /\S/;
push @indic_parts, fix_utf8($d_cons->{receta_indicaciones_extra})  if ($d_cons->{receta_indicaciones_extra} // '') =~ /\S/;
push @indic_parts, fix_utf8($d_cons->{receta_indicaciones})        if !@indic_parts && ($d_cons->{receta_indicaciones} // '') =~ /\S/;
my $indicaciones_txt = @indic_parts ? join("\n", @indic_parts) : '';

my @est_parts;
push @est_parts, fix_utf8($d_cons->{laboratorios_solicitados}) if ($d_cons->{laboratorios_solicitados} // '') =~ /\S/;
push @est_parts, fix_utf8($d_cons->{gabinete_solicitados})     if ($d_cons->{gabinete_solicitados} // '') =~ /\S/;
my $estudios_txt = @est_parts ? join(' · ', @est_parts) : '';

my $datos_alarma_txt = fix_utf8($d_cons->{datos_alarma} || '');

# Hash criptográfico real NOM-151 + URL pública QR en ospulso.com
my $anio_doc = ($fecha_emision_iso =~ /^(\d{4})/) ? $1 : $anio_actual;
my $cadena_original = "||NOM-024|$anio_doc|$folio|" . ($paciente->{curp} || "EXP-$paciente->{id}") . "|" . ($medico->{cedula_prof} || $medico->{id}) . "|$fecha_emision_iso||";
my $hash_real = ($d_cons->{hash_nom151} && $d_cons->{hash_nom151} =~ /^[A-Fa-f0-9]{16,64}$/)
    ? uc($d_cons->{hash_nom151})
    : uc(sha256_hex(encode_utf8($cadena_original)));
my $qr_public_url = utils::org_branding_utils::construir_url_qr_publico('RECETA', $folio, $paciente->{id}, $hash_real);
my $qr_url_enc = $qr_public_url;
$qr_url_enc =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
my $qr_img_src = "https://api.qrserver.com/v1/create-qr-code/?size=72x72&data=$qr_url_enc";

# -------------------------------------------------------------------
# 7. BLOQUES HTML DINÁMICOS (CERO HARDCODES)
# -------------------------------------------------------------------
my $org_nom_e   = esc($org->{nombre_negocio});
my $org_razon_e = esc($org->{razon_social});
my $org_dom_e   = esc($org->{domicilio});
my $org_tel_e   = esc($org->{telefono});
my $org_mail_e  = esc($org->{email});
my $org_rfc_e   = esc($org->{rfc});
my $org_clues_e = esc($org->{clues});
my $org_lic_e   = esc($org->{licencia_ssa});
my $org_sede_e  = esc($org->{sede});
my $org_tipo_e  = esc($org->{tipo_organizacion});
my $org_logo_e  = esc($org->{logo_url});

my $sede_badge_html = $org_sede_e ne '' ? qq{ <span class="receta-sede-badge">$org_sede_e</span>} : '';
my $razon_html = ($org_razon_e ne '' && lc($org_razon_e) ne lc($org_nom_e))
    ? qq{<div class="receta-inst-razon">$org_razon_e</div>}
    : '';

my @meta_contact;
push @meta_contact, "Tel: <strong>$org_tel_e</strong>" if $org_tel_e ne '';
push @meta_contact, "Email: <strong>$org_mail_e</strong>" if $org_mail_e ne '';
my $contact_line = @meta_contact ? join(' &bull; ', @meta_contact) : '';

my @reg_lines;
push @reg_lines, "Lic. Sanitaria: <strong>$org_lic_e</strong>" if $org_lic_e ne '';
push @reg_lines, "CLUES: <strong>$org_clues_e</strong>" if $org_clues_e ne '';
push @reg_lines, "RFC: <strong>$org_rfc_e</strong>" if $org_rfc_e ne '';
push @reg_lines, "Emisión: <strong>$fecha_emision_vis &bull; $hora_emision hrs</strong>";
my $reg_lines_html = join('<br>', @reg_lines);

my $med_nom_e  = esc($medico->{nombre_con_titulo});
my $med_esp_e  = esc($medico->{especialidad});
my $med_ced_e  = esc($medico->{cedula_prof} || 'Pendiente de registro');
my $med_cons_e = esc($medico->{consultorio} || $org->{tipo_organizacion});
my $med_firm_e = esc($medico->{firma_url});

my $pac_nom_e  = esc($paciente->{nombre});
my $pac_id_e   = esc($paciente->{id} || 'S/N');
my $pac_curp_e = esc($paciente->{curp});
my $pac_edad_e = esc($paciente->{edad});
my $pac_sexo_e = esc($paciente->{sexo});
my $pac_fnac_e = esc($paciente->{fecha_nac});
my $pac_tel_e  = esc($paciente->{telefono});
my $pac_mail_e = esc($paciente->{email});

my $folio_e       = esc($folio);
my $id_cons_e     = esc($consulta_raw->{id_consulta} || ($is_preview ? 'BORRADOR' : ''));
my $vence_e       = esc($fecha_vence_str);
my $ret_e         = esc($return_url);
my $ret_lbl_e     = esc($return_label);
my $count_meds    = scalar @$items;

# Signos vitales HTML sin valores inventados
my $vitales_line1 = '';
my $vitales_line2 = '';
my @v1;
push @v1, 'T/A: <strong>' . esc($ta_val) . '</strong> mmHg' if $ta_val ne '';
push @v1, 'Peso: <strong>' . esc($peso_val) . '</strong> kg' if $peso_val ne '';
$vitales_line1 = @v1 ? join(' &bull; ', @v1) : '<span class="text-muted">Sin registro</span>';

my @v2;
push @v2, 'Talla: <strong>' . esc($talla_val) . '</strong>' . ($talla_val =~ /cm|m/i ? '' : ' cm') if $talla_val ne '';
push @v2, 'IMC: <strong>' . esc($imc_val) . '</strong> kg/m&sup2;' if $imc_val ne '';
$vitales_line2 = @v2 ? join(' &bull; ', @v2) : '';

# Diagnóstico HTML sin valores inventados
my $dx_html = '';
if ($dx_cie10 ne '' || $dx_principal ne '') {
    my $cie_badge = $dx_cie10 ne '' ? '<span class="badge bg-danger text-white me-1">' . esc($dx_cie10) . '</span>' : '';
    $dx_html = '<div class="p-field-val text-danger">' . $cie_badge . esc($dx_principal) . '</div>';
    $dx_html .= '<div class="p-field-sub">Sec: ' . esc($dx_sec_str) . '</div>' if $dx_sec_str ne '';
} else {
    $dx_html = '<div class="p-field-val text-muted">Sin diagnóstico registrado</div>';
}

# Banner de Alergias condicional
my $alergias_banner_html = '';
if ($tiene_alergias) {
    my $al_e = esc($alergias_raw);
    $alergias_banner_html = qq{
        <div class="receta-alerta-critica">
            <div class="d-flex align-items-center gap-2">
                <i class="bi bi-exclamation-octagon-fill fs-5 text-danger flex-shrink-0"></i>
                <div>
                    <strong class="d-block text-uppercase" style="letter-spacing:0.4px;">ALERTA DE ALERGIAS REGISTRADAS: $al_e</strong>
                    <span class="text-muted" style="font-size:0.66rem;">Verificar compatibilidad farmacológica antes de dispensar o administrar.</span>
                </div>
            </div>
            <span class="badge bg-danger badge-regulatorio">EXPEDIENTE CLÍNICO</span>
        </div>
    };
} else {
    $alergias_banner_html = qq{
        <div class="receta-alerta-segura">
            <div class="d-flex align-items-center gap-2">
                <i class="bi bi-shield-check fs-6 flex-shrink-0"></i>
                <span><strong>Alergias medicamentosas:</strong> Sin alergias conocidas registradas (NKDA).</span>
            </div>
            <span class="badge bg-success bg-opacity-10 text-success border border-success border-opacity-25 badge-regulatorio">VERIFICADO</span>
        </div>
    };
}

# Indicaciones / Estudios / Alarmas HTML reales
my $indic_html = $indicaciones_txt ne ''
    ? do { my $t = esc($indicaciones_txt); $t =~ s/\r?\n/<br>/g; $t; }
    : '<span class="text-muted">Seguir puntualmente la posología y horario indicado por el médico tratante.</span>';

my $estudios_html = $estudios_txt ne ''
    ? '<strong>Estudios Solicitados:</strong> ' . esc($estudios_txt) . '<br>'
    : '<strong>Estudios Solicitados:</strong> <span class="text-muted">No solicitados</span><br>';

my $alarma_html = $datos_alarma_txt ne ''
    ? '<span class="receta-alarma-txt">(*) SIGNOS DE ALARMA: ' . esc($datos_alarma_txt) . '</span>'
    : '<span class="receta-alarma-txt">(*) Acudir a valoración médica inmediata ante empeoramiento de síntomas o reacción adversa.</span>';

my $firma_img_html = $med_firm_e ne ''
    ? qq{<img src="$med_firm_e" alt="Firma de $med_nom_e" class="receta-sig-img">}
    : qq{<span class="text-muted" style="font-size:0.68rem;font-style:italic;">Firma autógrafa / electrónica</span>};

my $status_pill_html = $is_preview
    ? qq{<span class="receta-meta-pill is-preview"><i class="bi bi-eye-fill"></i> Vista Previa de Borrador</span>}
    : qq{<span class="receta-meta-pill is-norm"><i class="bi bi-check-circle-fill"></i> Receta Vigente &bull; Vence: $vence_e</span>};

my $ultimo_dest_receta = utils::mail_utils::buscar_ultimo_destinatario($paciente->{id}, $folio, 'Receta');
my $pill_email_receta_html = utils::mail_utils::render_pill_correo_tier2(
    $ultimo_dest_receta,
    $paciente->{email},
    'abrirModalEmailReceta()',
    'pill-email-receta',
    'pill-email-receta-texto'
);

my $items_json_safe = JSON::PP->new->utf8(0)->encode($items);
$items_json_safe =~ s{</script>}{<\\/script>}gi;

# -------------------------------------------------------------------
# 8. RENDERIZADO HTML TWO-TIER + HOJA CARTA + MODAL DE CORREO
# -------------------------------------------------------------------
print $q->header(-type => 'text/html', -charset => 'UTF-8');
print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Receta Médica Digital - Folio $folio_e | $org_nom_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link rel="icon" type="image/png" sizes="32x32" href="../favicon/favicon-32x32.png">
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght\@300;400;500;600;700;800&family=JetBrains+Mono:wght\@400;600;700&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <link rel="stylesheet" href="../css/receta_medica_digital.css?v=$^T">
    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js" defer></script>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js" defer></script>
    <script src="../js/doc_wysiwyg_pdf.js?v=$^T" defer></script>
</head>
<body>

    <!-- ================================================================= -->
    <!-- 1. CABECERA TWO-TIER DEL VISOR DOCUMENTAL (.no-print)            -->
    <!-- ================================================================= -->
    <header class="receta-mt-shell no-print">
        <!-- TIER 1: Retorno al origen exacto + Identidad + Acciones Primarias -->
        <div class="receta-mt-tier1">
            <div class="receta-t1-left">
                <a href="$ret_e" id="btnRegresarOrigen" class="receta-btn-back" title="$ret_lbl_e">
                    <i class="bi bi-arrow-left"></i>
                    <span>$ret_lbl_e</span>
                </a>
                <div class="receta-t1-identity">
                    <div class="receta-t1-title-row">
                        <i class="bi bi-prescription2" style="color:#00C0B5;font-size:1.1rem;"></i>
                        <h1 class="receta-t1-title">Receta Médica Digital</h1>
                        <span class="receta-t1-folio">$folio_e</span>
                    </div>
                    <div class="receta-t1-patient">
                        $pac_nom_e &bull; EXP-$pac_id_e@{[$pac_curp_e ? " &bull; $pac_curp_e" : '']} &bull; $org_nom_e
                    </div>
                </div>
            </div>

            <div class="receta-t1-actions">
                <button type="button" id="btnDescargarPdfReceta" class="receta-btn-t1 receta-btn-t1-email" onclick="descargarPdfReceta()" title="Descargar PDF Carta WYSIWYG">
                    <i class="bi bi-file-earmark-pdf-fill"></i>
                    <span>Descargar PDF</span>
                </button>
                <button type="button" class="receta-btn-t1 receta-btn-t1-print" onclick="ejecutarImpresionReceta()" title="Imprimir o guardar PDF en hoja Carta">
                    <i class="bi bi-printer-fill"></i>
                    <span>Imprimir / PDF</span>
                </button>
            </div>
        </div>

        <!-- TIER 2: Píldoras normativas, vigencia, pill Enviar a [destinatario], zoom y WhatsApp -->
        <div class="receta-mt-tier2">
            <div class="receta-t2-pills">
                <span class="receta-meta-pill is-norm"><i class="bi bi-shield-check"></i> NOM-004 &bull; NOM-072 &bull; COFEPRIS</span>
                $status_pill_html
                <span class="receta-meta-pill is-count"><i class="bi bi-capsule-pill"></i> $count_meds fármaco(s)</span>
                $pill_email_receta_html
            </div>

            <div class="receta-t2-controls">
                <div class="receta-zoom-group" role="group" aria-label="Control de zoom">
                    <button type="button" class="receta-zoom-btn" onclick="ajustarZoom(-0.1)" title="Reducir zoom"><i class="bi bi-dash-lg"></i></button>
                    <span id="txt-zoom-lvl" class="receta-zoom-val">100%</span>
                    <button type="button" class="receta-zoom-btn" onclick="ajustarZoom(0.1)" title="Aumentar zoom"><i class="bi bi-plus-lg"></i></button>
                    <button type="button" class="receta-zoom-btn" onclick="resetZoom()" title="Restablecer 100%">1:1</button>
                </div>
                <button type="button" class="receta-btn-t2-ghost" onclick="copiarEnlaceVerificacion()" title="Copiar enlace oficial de verificación QR">
                    <i class="bi bi-link-45deg"></i>
                    <span class="d-none d-xl-inline">Copiar QR</span>
                </button>
                <button type="button" id="btn-wa-receta" class="doc-btn-t2-wa" onclick="enviarWhatsAppReceta()">
                    <i class="bi bi-whatsapp"></i><span>Enviar por WhatsApp</span>
                </button>
            </div>
        </div>
    </header>

    <!-- ================================================================= -->
    <!-- 2. HOJA DE RECETA MÉDICA OFICIAL (Letter Portrait 8.5" x 11")     -->
    <!-- ================================================================= -->
    <main class="recipe-workspace-area">
        <div class="recipe-letter-sheet" id="receta-imprimible-sheet">

            <div>
                <!-- A. Encabezado de la Organización Real -->
                <div class="receta-header-inst">
                    <div class="receta-header-left">
                        <img src="$org_logo_e" alt="$org_nom_e" class="receta-logo-sq" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                        <div>
                            <div class="d-flex align-items-center flex-wrap gap-2">
                                <span class="receta-inst-name">$org_nom_e</span>$sede_badge_html
                            </div>
                            $razon_html
                            <div class="receta-inst-meta">
                                @{[$org_dom_e ne '' ? "$org_dom_e<br>" : '']}
                                $contact_line
                            </div>
                        </div>
                    </div>

                    <div class="receta-header-right">
                        <span class="receta-org-badge">$org_tipo_e</span>
                        <div class="receta-org-reg">$reg_lines_html</div>
                    </div>
                </div>

                <!-- B. Bloque de Identificación y Cédula del Médico Prescriptor -->
                <div class="receta-medico-card">
                    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2">
                        <div class="d-flex align-items-center flex-wrap gap-2">
                            <span class="receta-medico-nombre">$med_nom_e</span>
                            <span class="receta-esp-badge">$med_esp_e</span>
                        </div>
                        <div class="text-end text-white-50 small" style="font-size:0.68rem;">
                            @{[$id_cons_e ne '' ? qq{Consulta: <strong class="text-white">$id_cons_e</strong> &bull; } : '']}
                            Folio: <strong class="text-white font-monospace">$folio_e</strong>
                        </div>
                    </div>

                    <div class="receta-cedulas-grid">
                        <div class="receta-cedula-cell">
                            <div class="receta-cedula-lbl">Cédula Profesional</div>
                            <div class="receta-cedula-val">$med_ced_e</div>
                        </div>
                        <div class="receta-cedula-cell">
                            <div class="receta-cedula-lbl">Establecimiento / Área</div>
                            <div class="receta-cedula-val" style="font-family:inherit;font-size:0.72rem;">$med_cons_e</div>
                        </div>
                        <div class="receta-cedula-cell">
                            <div class="receta-cedula-lbl">Vigencia Receta (LGS)</div>
                            <div class="receta-cedula-val" style="font-family:inherit;font-size:0.72rem;">$vence_e</div>
                        </div>
                    </div>
                </div>

                <!-- C. Ficha Demográfica del Paciente, Somatometría y Diagnóstico -->
                <div class="receta-paciente-grid">
                    <div>
                        <div class="p-field-lbl">Paciente</div>
                        <div class="p-field-val text-primary">$pac_nom_e</div>
                        <div class="p-field-sub">Exp: <strong>EXP-$pac_id_e</strong>@{[$pac_curp_e ne '' ? " &bull; $pac_curp_e" : '']}</div>
                    </div>
                    <div>
                        <div class="p-field-lbl">Demográficos</div>
                        <div class="p-field-val">@{[join(' &bull; ', grep { $_ ne '' } ($pac_edad_e, $pac_sexo_e)) || 'Sin registro']}</div>
                        @{[$pac_fnac_e ne '' ? qq{<div class="p-field-sub">F. Nac: $pac_fnac_e</div>} : '']}
                    </div>
                    <div>
                        <div class="p-field-lbl">Signos Vitales</div>
                        <div class="p-field-val" style="font-weight:500;">$vitales_line1</div>
                        @{[$vitales_line2 ne '' ? qq{<div class="p-field-sub">$vitales_line2</div>} : '']}
                    </div>
                    <div>
                        <div class="p-field-lbl">Diagnóstico Clínico (CIE-10)</div>
                        $dx_html
                    </div>
                </div>

                <!-- D. Alergias del Paciente (Condicional) -->
                $alergias_banner_html

                <!-- E. Prescripción Médica Farmacológica -->
                <div class="receta-section-bar">
                    <div class="receta-section-title">
                        <i class="bi bi-capsule-pill" style="color:#00C0B5;"></i> Prescripción Médica Farmacológica
                    </div>
                    <span class="badge bg-dark badge-regulatorio">$count_meds MEDICAMENTO(S) INDICADO(S)</span>
                </div>

                <div class="mb-2">
HTML

my $idx = 1;
foreach my $it (@$items) {
    my $gen   = esc($it->{generico} || $it->{farmaco} || 'Medicamento');
    my $conc  = esc($it->{concentracion} || $it->{dosis} || '');
    my $forma = esc($it->{forma} || $it->{presentacion} || '');
    my $com   = esc($it->{comercial} || '');
    my $via   = esc($it->{via} || 'Oral');
    my $pos   = esc($it->{posologia} || $it->{frecuencia} || 'Según indicación médica.');
    my $dur   = esc($it->{duracion} || '');
    my $frac  = esc($it->{fraccion_lgs} || 'Art. 226 LGS');
    my $surt  = esc($it->{surtir} || 'Según indicación');
    my $pres  = esc($it->{presentacion} || join(' ', grep { $_ ne '' } ($forma, $conc)) || 'Estándar');
    my $com_badge = $com ne '' ? qq{ <span class="text-muted small">($com)</span>} : '';

    print <<HTML;
                    <div class="med-item-card">
                        <div class="d-flex justify-content-between align-items-center flex-wrap gap-1">
                            <div>
                                <span class="med-num-pill">$idx</span>
                                <span class="med-generico-title">$gen $conc</span>$com_badge
                                @{[$forma ne '' ? qq{ <span class="text-muted small">&bull; $forma</span>} : '']}
                            </div>
                            <span class="badge bg-light text-secondary border" style="font-size:0.62rem;">$frac</span>
                        </div>
                        <div class="med-meta-line">
                            <strong>Vía:</strong> $via | <strong>Presentación:</strong> $pres | <strong>Cantidad:</strong> <span class="text-dark fw-bold">$surt</span>
                        </div>
                        <div class="med-posologia-box">
                            <strong>Posología:</strong> $pos
                        </div>
                        @{[$dur ne '' ? qq{<div class="text-muted mt-1" style="font-size:0.65rem;"><strong>Duración:</strong> $dur</div>} : '']}
                    </div>
HTML
    $idx++;
}

my $cad_e  = esc($cadena_original);
my $hash_e = esc($hash_real);
my $qr_u_e = esc($qr_public_url);

print <<HTML;
                </div>

                <!-- F. Indicaciones Higiénico-Dietéticas, Estudios y Signos de Alarma -->
                <div class="receta-indicaciones-grid">
                    <div class="receta-subcard">
                        <div class="receta-subcard-title">
                            <i class="bi bi-heart-pulse text-danger"></i> Indicaciones Higiénico-Dietéticas y Cuidados
                        </div>
                        <div>$indic_html</div>
                    </div>

                    <div class="receta-subcard">
                        <div class="receta-subcard-title">
                            <i class="bi bi-file-earmark-medical" style="color:#00847D;"></i> Estudios Paraclínicos &amp; Datos de Alarma
                        </div>
                        <div>
                            $estudios_html
                            $alarma_html
                        </div>
                    </div>
                </div>

                <!-- G. Sello Digital NOM-151, Firma del Médico y Código QR -->
                <div class="receta-legal-signatures">
                    <div class="receta-fiel-box">
                        <span class="badge bg-light text-dark border mb-1 fw-bold" style="font-size:0.58rem;">
                            <i class="bi bi-patch-check-fill text-success me-1"></i> Sello de Integridad NOM-024 / NOM-151
                        </span>
                        <div class="font-monospace text-muted" style="font-size:0.54rem;word-break:break-all;">
                            SHA-256: $hash_e
                        </div>
                        <div class="text-secondary" style="font-size:0.53rem;word-break:break-all;">
                            Cadena: $cad_e
                        </div>
                    </div>

                    <div class="receta-sig-doc">
                        <div class="receta-sig-line">$firma_img_html</div>
                        <div class="fw-bold" style="font-size:0.74rem;color:var(--navy-brand);">$med_nom_e</div>
                        <div class="text-muted" style="font-size:0.61rem;">$med_esp_e &bull; Céd. Prof. <strong>$med_ced_e</strong></div>
                    </div>

                    <div class="receta-qr-col">
                        <img src="$qr_img_src" crossorigin="anonymous" alt="QR Validación Oficial" class="receta-qr-img">
                        <div style="font-size:0.54rem;color:#64748B;font-weight:700;margin-top:2px;">VALIDAR EN OSPULSO.COM</div>
                    </div>
                </div>

                <div class="receta-disclaimer-legal">
                    Documento médico expedido por <strong>$org_nom_e</strong> conforme a la NOM-004-SSA3-2012 y NOM-072-SSA1-2012. Prohibida la automedicación o sustitución de fórmula activa. Cualquier tachadura o enmendadura invalida este documento. Vigencia: 30 días naturales a partir de su expedición ($fecha_emision_vis).
                </div>
            </div>

            <!-- H. Talón Desprendible de Dispensación Farmacéutica -->
            <div>
                <div class="receta-talon-cut">
                    <span class="receta-cut-badge">
                        <i class="bi bi-scissors me-1"></i> LÍNEA DE DESPRENDIMIENTO PARA CONTROL DE FARMACIA
                    </span>
                </div>

                <div class="receta-talon-box">
                    <div class="talon-header">
                        <div>
                            <strong style="color:var(--navy-brand);font-size:0.7rem;">Talón de Control y Dispensación Farmacéutica</strong>
                            <span class="badge bg-secondary ms-1" style="font-size:0.56rem;">COPIA FARMACIA</span>
                        </div>
                        <div class="text-muted" style="font-size:0.6rem;">
                            Folio: <strong class="text-dark">$folio_e</strong> | Paciente: <strong>$pac_nom_e</strong> | $med_nom_e (Céd. $med_ced_e)
                        </div>
                    </div>

                    <table class="talon-table">
                        <thead>
                            <tr>
                                <th style="width:35%;">Medicamento Prescrito</th>
                                <th style="width:25%;">Presentación / Dosis</th>
                                <th style="width:25%;">Registro de Surtido</th>
                                <th style="width:15%;">Lote Farmacia</th>
                            </tr>
                        </thead>
                        <tbody>
HTML

foreach my $it (@$items) {
    my $gen  = esc($it->{generico} || $it->{farmaco} || '');
    my $conc = esc($it->{concentracion} || $it->{dosis} || '');
    my $pres = esc($it->{presentacion} || $it->{forma} || '');
    print <<HTML;
                            <tr>
                                <td><strong>$gen</strong></td>
                                <td>$pres $conc</td>
                                <td>[ &nbsp; ] Total &nbsp;&nbsp; [ &nbsp; ] Parcial</td>
                                <td>Lote: _________</td>
                            </tr>
HTML
}

print <<HTML;
                        </tbody>
                    </table>

                    <div class="d-flex justify-content-between align-items-center mt-1 pt-1 border-top" style="font-size:0.58rem;color:#475569;">
                        <div>FECHA DE SURTIDO: ____ / ____ / $anio_actual &nbsp;&nbsp;&nbsp;&nbsp; FIRMA Y SELLO FARMACIA: ___________________________</div>
                        <div class="text-end"><span class="text-success fw-bold">&#9679; $org_nom_e</span></div>
                    </div>
                </div>
            </div>

        </div>
    </main>

    <!-- ================================================================= -->
    <!-- 3. MODAL DE ENVÍO REAL DE RECETA POR CORREO ELECTRÓNICO (.no-print)-->
    <!-- ================================================================= -->
    <div class="modal fade no-print" id="modalEnviarRecetaCorreo" tabindex="-1" aria-hidden="true">
        <div class="modal-dialog modal-dialog-centered">
            <div class="modal-content rounded-4 border-0 shadow-lg overflow-hidden">
                <div class="modal-header receta-modal-header px-4 py-3">
                    <div>
                        <h6 class="modal-title fw-bold mb-0"><i class="bi bi-envelope-paper-fill me-2" style="color:#00C0B5;"></i>Enviar Receta por Correo Electrónico</h6>
                        <small class="text-white-50">Folio $folio_e &bull; $org_nom_e</small>
                    </div>
                    <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
                <div class="modal-body p-4">
                    <div id="emailRecetaAlert" class="alert d-none small mb-3" role="alert"></div>

                    <div class="mb-3">
                        <label for="inpEmailPara" class="form-label small fw-bold text-dark">Correo del Destinatario <span class="text-danger">*</span></label>
                        <input type="email" id="inpEmailPara" class="form-control" value="$pac_mail_e" placeholder="paciente\@correo.com" required>
                        <div class="form-text small">Precargado desde la ficha del paciente; puedes editarlo si deseas enviarlo a un familiar o correo alterno.</div>
                    </div>

                    <div class="mb-3">
                        <label for="inpEmailAsunto" class="form-label small fw-bold text-dark">Asunto</label>
                        <input type="text" id="inpEmailAsunto" class="form-control" value="Receta Médica Digital - Folio $folio_e | $org_nom_e">
                    </div>

                    <div class="mb-3">
                        <label for="inpEmailMensaje" class="form-label small fw-bold text-dark">Mensaje para el Paciente</label>
                        <textarea id="inpEmailMensaje" class="form-control" rows="3">Adjuntamos el detalle y enlace oficial de verificación de su Receta Médica Digital. Siga las indicaciones de posología y vigencia.</textarea>
                    </div>

                    <div class="receta-email-preview-box">
                        <div class="fw-bold text-dark mb-1"><i class="bi bi-paperclip me-1"></i>Contenido incluido automáticamente:</div>
                        <ul class="mb-0 ps-3 small">
                            <li>Identidad de <strong>$org_nom_e</strong> y médico prescriptor (<strong>$med_nom_e</strong>).</li>
                            <li>Listado de <strong>$count_meds fármaco(s)</strong> con presentación y posología.</li>
                            <li>Vigencia hasta <strong>$vence_e</strong> y enlace de verificación oficial.</li>
                        </ul>
                    </div>
                </div>
                <div class="modal-footer bg-light px-4 py-2.5">
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill px-3 fw-semibold" data-bs-dismiss="modal">Cancelar</button>
                    <a id="btnFallbackMailto" href="#" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-semibold d-none">
                        <i class="bi bi-box-arrow-up-right me-1"></i>Abrir Cliente de Correo
                    </a>
                    <button type="button" id="btnConfirmarEnviarCorreo" class="btn btn-sm btn-primary rounded-pill px-4 fw-bold" onclick="despacharCorreoReceta()">
                        <i class="bi bi-send-fill me-1"></i>Enviar Receta
                    </button>
                </div>
            </div>
        </div>
    </div>

    <!-- Contenedor DOM de metadatos + JSON data island (Cero interpolación Perl en JS) -->
    <div id="receta-meta-dom"
         class="d-none"
         data-folio="$folio_e"
         data-id-paciente="$pac_id_e"
         data-paciente-nombre="$pac_nom_e"
         data-paciente-tel="$pac_tel_e"
         data-paciente-email="$pac_mail_e"
         data-medico-nombre="$med_nom_e"
         data-medico-cedula="$med_ced_e"
         data-medico-espe="$med_esp_e"
         data-org-nombre="$org_nom_e"
         data-fecha-vence="$vence_e"
         data-qr-url="$qr_u_e"
         data-return-url="$ret_e"></div>
    <script type="application/json" id="receta-items-json">$items_json_safe</script>

    <div id="recetaToast" class="doc-toast no-print" role="status" aria-live="polite"></div>

    <script src="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/js/bootstrap.bundle.min.js"></script>
HTML

print <<'JS';
    <script>
    let currentZoom = 1.0;

    function getRecetaMeta() {
        const el = document.getElementById('receta-meta-dom');
        return el ? el.dataset : {};
    }

    function getRecetaItemsJson() {
        const el = document.getElementById('receta-items-json');
        return el ? (el.textContent || '[]') : '[]';
    }

    function ajustarZoom(delta) {
        currentZoom = Math.round((currentZoom + delta) * 10) / 10;
        if (currentZoom < 0.6) currentZoom = 0.6;
        if (currentZoom > 1.4) currentZoom = 1.4;
        aplicarZoom();
    }

    function resetZoom() {
        currentZoom = 1.0;
        aplicarZoom();
    }

    function aplicarZoom() {
        const sheet = document.getElementById('receta-imprimible-sheet');
        const txtZoom = document.getElementById('txt-zoom-lvl');
        if (sheet) sheet.style.transform = 'scale(' + currentZoom + ')';
        if (txtZoom) txtZoom.textContent = Math.round(currentZoom * 100) + '%';
    }

    function ejecutarImpresionReceta() {
        const sheet = document.getElementById('receta-imprimible-sheet');
        const originalTransform = sheet ? sheet.style.transform : '';
        if (sheet) sheet.style.transform = 'none';
        setTimeout(() => {
            window.print();
            if (sheet) sheet.style.transform = originalTransform;
        }, 120);
    }

    function copiarEnlaceVerificacion() {
        const meta = getRecetaMeta();
        const link = meta.qrUrl || window.location.href;
        if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(link).then(() => {
                const btn = document.querySelector('[onclick="copiarEnlaceVerificacion()"]');
                if (btn) {
                    const prev = btn.innerHTML;
                    btn.innerHTML = '<i class="bi bi-check2 text-success"></i><span>Copiado</span>';
                    setTimeout(() => { btn.innerHTML = prev; }, 1800);
                }
            }).catch(() => {
                window.prompt('Copia el enlace oficial de verificación:', link);
            });
        } else {
            window.prompt('Copia el enlace oficial de verificación:', link);
        }
    }

    let recetaToastTimer = null;
    function mostrarToastReceta(mensaje, tipo) {
        const toast = document.getElementById('recetaToast');
        if (!toast) return;
        toast.className = 'doc-toast no-print is-visible' + (tipo ? (' is-' + tipo) : '');
        const icon = tipo === 'success' ? 'bi-check-circle-fill'
                   : tipo === 'warn'    ? 'bi-exclamation-triangle-fill'
                   : tipo === 'error'   ? 'bi-x-octagon-fill'
                   : 'bi-info-circle-fill';
        toast.innerHTML = '<i class="bi ' + icon + '" style="font-size:1rem;margin-top:1px;"></i><div>' + mensaje + '</div>';
        clearTimeout(recetaToastTimer);
        recetaToastTimer = setTimeout(function() { toast.classList.remove('is-visible'); }, 5500);
    }

    function actualizarPillEnviadoReceta(destinatario) {
        const pill = document.getElementById('pill-email-receta');
        const txt = document.getElementById('pill-email-receta-texto');
        if (!pill || !txt) return;
        pill.classList.remove('is-email-ready', 'is-warn');
        pill.classList.add('is-sent');
        const icon = pill.querySelector('i');
        if (icon) icon.className = 'bi bi-envelope-check-fill';
        txt.textContent = 'Enviado a ' + destinatario;
    }

    async function enviarWhatsAppReceta() {
        const meta = getRecetaMeta();
        const btn = document.getElementById('btn-wa-receta');
        const origHtml = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Preparando PDF...</span>';
        }
        try {
            const pdfRes = await generarPdfWysiwygReceta();
            const folio = meta.folio || '';
            const paciente = meta.pacienteNombre || 'Paciente';
            const org = meta.orgNombre || 'Consultorio';
            const enlace = meta.qrUrl || window.location.href;
            const texto = 'Hola ' + paciente + ', te compartimos tu Receta Médica Digital (Folio: ' + folio + ') emitida por ' + org + '. Verificación oficial: ' + enlace;

            if (pdfRes.blob && typeof File !== 'undefined' && navigator.share && navigator.canShare) {
                const pdfFile = new File([pdfRes.blob], pdfRes.filename, { type: 'application/pdf' });
                if (navigator.canShare({ files: [pdfFile] })) {
                    await navigator.share({
                        title: 'Receta Médica Folio ' + folio,
                        text: texto,
                        files: [pdfFile]
                    });
                    mostrarToastReceta('Receta PDF compartida correctamente.', 'success');
                    return;
                }
            }

            let tel = (meta.pacienteTel || '').replace(/[^0-9]/g, '');
            if (tel.length === 10) tel = '52' + tel;
            if (!tel) {
                const capturado = window.prompt('El paciente no tiene teléfono registrado. Ingrese el número de WhatsApp (10 dígitos o con código de país):', '52');
                if (!capturado) return;
                tel = capturado.replace(/[^0-9]/g, '');
                if (tel.length === 10) tel = '52' + tel;
            }
            if (pdfRes.blob && window.OSpulsoWysiwygPdf) {
                window.OSpulsoWysiwygPdf.downloadBlob(pdfRes.blob, pdfRes.filename);
            }
            window.open('https://wa.me/' + tel + '?text=' + encodeURIComponent(texto), '_blank', 'noopener');
            mostrarToastReceta(
                pdfRes.blob
                    ? ('PDF exacto descargado (' + pdfRes.filename + '). Arrástralo en el chat de WhatsApp que se abrió.')
                    : 'Chat de WhatsApp abierto con el enlace oficial de la receta.',
                'success'
            );
        } catch (err) {
            if (err && err.name === 'AbortError') return;
            console.error('[OSpulso::RecetaWA] Error:', err);
            mostrarToastReceta('No se pudo preparar el envío por WhatsApp.', 'error');
        } finally {
            if (btn) {
                btn.disabled = false;
                btn.innerHTML = origHtml;
            }
        }
    }

    function abrirModalEmailReceta() {
        const alertEl = document.getElementById('emailRecetaAlert');
        const fallbackBtn = document.getElementById('btnFallbackMailto');
        if (alertEl) {
            alertEl.className = 'alert d-none small mb-3';
            alertEl.textContent = '';
        }
        if (fallbackBtn) fallbackBtn.classList.add('d-none');

        const modalEl = document.getElementById('modalEnviarRecetaCorreo');
        if (modalEl && window.bootstrap) {
            bootstrap.Modal.getOrCreateInstance(modalEl).show();
        }
    }

    async function generarPdfWysiwygReceta() {
        const sheet = document.getElementById('receta-imprimible-sheet');
        const meta = getRecetaMeta();
        const folSafe = (meta.folio || 'RECETA').replace(/[^A-Za-z0-9_\-]/g, '_');
        const filename = 'Receta_Medica_' + folSafe + '.pdf';
        if (!sheet || !window.OSpulsoWysiwygPdf) {
            return { blob: null, base64: '', filename: filename };
        }
        return await window.OSpulsoWysiwygPdf.buildLetterPdf(sheet, {
            filename: filename,
            mode: 'smart-letter',
            marginMm: 8,
            orphanThreshold: 0.15,
            scale: 2
        });
    }

    async function descargarPdfReceta() {
        const btn = document.getElementById('btnDescargarPdfReceta');
        const prev = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<span class="spinner-border spinner-border-sm"></span>';
        }
        try {
            const pdfRes = await generarPdfWysiwygReceta();
            if (pdfRes.blob && window.OSpulsoWysiwygPdf) {
                window.OSpulsoWysiwygPdf.downloadBlob(pdfRes.blob, pdfRes.filename);
            } else {
                ejecutarImpresionReceta();
            }
        } catch (err) {
            console.error('[OSpulso::RecetaPDF] Error:', err);
            ejecutarImpresionReceta();
        } finally {
            if (btn) {
                btn.disabled = false;
                btn.innerHTML = prev;
            }
        }
    }

    async function despacharCorreoReceta() {
        const meta = getRecetaMeta();
        const paraEl = document.getElementById('inpEmailPara');
        const asuntoEl = document.getElementById('inpEmailAsunto');
        const msgEl = document.getElementById('inpEmailMensaje');
        const alertEl = document.getElementById('emailRecetaAlert');
        const btn = document.getElementById('btnConfirmarEnviarCorreo');
        const fallbackBtn = document.getElementById('btnFallbackMailto');

        const para = paraEl ? paraEl.value.trim() : '';
        if (!para || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(para)) {
            if (alertEl) {
                alertEl.className = 'alert alert-warning small mb-3';
                alertEl.textContent = 'Ingresa un correo electrónico válido para enviar la receta.';
            }
            if (paraEl) paraEl.focus();
            return;
        }

        const prevBtnHtml = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<span class="spinner-border spinner-border-sm me-1"></span>Generando PDF y enviando...';
        }
        if (alertEl) alertEl.className = 'alert d-none small mb-3';
        if (fallbackBtn) fallbackBtn.classList.add('d-none');

        try {
            const pdfRes = await generarPdfWysiwygReceta();
            const fd = new FormData();
            fd.append('accion', 'send_email');
            fd.append('para', para);
            fd.append('asunto', asuntoEl ? asuntoEl.value.trim() : '');
            fd.append('mensaje', msgEl ? msgEl.value.trim() : '');
            fd.append('id_paciente', meta.idPaciente || '');
            fd.append('folio', meta.folio || '');
            fd.append('paciente_nombre', meta.pacienteNombre || '');
            fd.append('medico_nombre', meta.medicoNombre || '');
            fd.append('medico_cedula', meta.medicoCedula || '');
            fd.append('medico_espe', meta.medicoEspe || '');
            fd.append('fecha_vence', meta.fechaVence || '');
            fd.append('qr_url', meta.qrUrl || '');
            fd.append('items_json', getRecetaItemsJson());
            if (pdfRes.base64) fd.append('pdf_base64', pdfRes.base64);
            if (pdfRes.filename) fd.append('pdf_filename', pdfRes.filename);

            const res = await fetch('imprimir_receta_api.pl', {
                method: 'POST',
                body: fd,
                credentials: 'same-origin'
            });

            const json = await res.json();
            if (json.ok) {
                actualizarPillEnviadoReceta(json.recipient || para);
                if (alertEl) {
                    alertEl.className = 'alert alert-success small mb-3';
                    alertEl.innerHTML = '<i class="bi bi-check-circle-fill me-1"></i>' + (json.msg || 'Receta enviada correctamente con PDF adjunto.');
                }
                mostrarToastReceta(json.msg || ('Receta enviada a ' + para + ' con PDF adjunto.'), 'success');
            } else {
                if (pdfRes.blob && window.OSpulsoWysiwygPdf && (json.fallback_mailto || json.smtp_unavailable)) {
                    window.OSpulsoWysiwygPdf.downloadBlob(pdfRes.blob, pdfRes.filename);
                }
                if (alertEl) {
                    alertEl.className = 'alert alert-warning small mb-3';
                    alertEl.innerHTML = '<i class="bi bi-exclamation-triangle-fill me-1"></i>' + (json.msg || 'No se pudo enviar el correo.');
                }
                if (json.fallback_mailto || json.smtp_unavailable) {
                    if (fallbackBtn && json.mailto_url) {
                        fallbackBtn.href = json.mailto_url;
                        fallbackBtn.classList.remove('d-none');
                    }
                }
            }
        } catch (err) {
            if (alertEl) {
                alertEl.className = 'alert alert-danger small mb-3';
                alertEl.textContent = 'Error de conexión al intentar despachar el correo: ' + (err && err.message ? err.message : 'Fallo de red');
            }
        } finally {
            if (btn) {
                btn.disabled = false;
                btn.innerHTML = prevBtnHtml;
            }
        }
    }
    </script>
JS

print <<'HTML';
</body>
</html>
HTML

1;
