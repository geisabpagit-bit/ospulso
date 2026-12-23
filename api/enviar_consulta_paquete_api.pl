#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP ();
use Encode qw(encode_utf8 decode_utf8);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

$CGI::POST_MAX = 28 * 1024 * 1024; # Permite hasta 4 PDFs Carta de alta calidad

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'mail_utils.pl');
use utils::pacientes_repo qw(buscar_paciente_por_id);
use utils::tenant_vault qw(resolver_tabla_por_paciente listar_rutas_tabla_todas_bovedas);

my $q = CGI->new;
my $session_data = eval { check_session($q) } || {};

sub _json_out {
    my ($payload, $status) = @_;
    my %hdr = (-type => 'application/json', -charset => 'UTF-8');
    $hdr{-status} = $status if defined $status;
    print $q->header(%hdr);
    print JSON::PP->new->utf8(1)->encode($payload);
    exit;
}

unless ($session_data && $session_data->{session_ok}) {
    _json_out({ ok => JSON::PP::false, msg => 'Sesión expirada. Inicie sesión nuevamente.' }, '401 Unauthorized');
}

my $sess_emp  = $session_data->{id_empresa} // 0;
my $sess_suc  = $session_data->{id_sucursal} // '';
my $sess_role = $session_data->{role} // '';
my $sess_uid  = $session_data->{id_usuario} // $session_data->{id_registro} // '';

my $puede_leer = ($sess_role eq 'Paciente')
    ? 1
    : utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'R', $sess_uid);

unless ($puede_leer) {
    _json_out({ ok => JSON::PP::false, msg => 'Acceso denegado por política RBAC.' }, '403 Forbidden');
}

sub _fix_u8 {
    my ($s) = @_;
    return '' unless defined $s;
    if (!utf8::is_utf8($s)) {
        my $d = eval { decode_utf8($s) };
        $s = $d if defined $d;
    }
    return $s;
}

sub _dec_json {
    my ($raw) = @_;
    return undef unless defined $raw && $raw =~ /\S/;
    my $clean = $raw;
    $clean =~ s/\\n/\n/g;
    my $res = eval { JSON::PP->new->utf8(0)->decode($clean) };
    $res = eval { JSON::PP->new->utf8(1)->decode(encode_utf8($clean)) } unless $res;
    return $res;
}

sub esc { return utils::org_branding_utils::escape_html($_[0]); }

my $id_consulta = $q->param('id_consulta') || '';
my $id_paciente = $q->param('id_paciente') || '';
my $para        = _fix_u8($q->param('para') || '');
my $asunto_in   = _fix_u8($q->param('asunto') || '');
my $nota_extra  = _fix_u8($q->param('mensaje') || '');
my $adj_json    = _fix_u8($q->param('adjuntos_json') || '[]');

$id_consulta =~ s/[^\w\-]//g;
$id_paciente =~ s/[^\w\-]//g;
$para        =~ s/^\s+|\s+$//g;

if ($id_consulta eq '') {
    _json_out({ ok => JSON::PP::false, msg => 'Falta el identificador de la consulta.' }, '400 Bad Request');
}
unless ($para =~ /^[^\s\@,;<>]+\@[^\s\@,;<>]+\.[^\s\@,;<>]{2,}$/) {
    _json_out({ ok => JSON::PP::false, msg => "Correo destinatario no válido ($para)." }, '400 Bad Request');
}

# 1. Cargar Consulta Real desde bóveda multitenant (consultas_clinicas.dat)
my $dat_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat');
my $cons_paths = ($sess_role eq 'Paciente' || $sess_role eq 'Administrador Global' || !$sess_emp || $sess_emp eq '0')
    ? listar_rutas_tabla_todas_bovedas('consultas_clinicas.dat', dat_dir => $dat_dir)
    : [ resolver_tabla_por_paciente($id_paciente, $sess_emp, 'consultas_clinicas.dat', dat_dir => $dat_dir) ];
my $consulta = {};
PAQ_CONS: for my $cons_file (@$cons_paths) {
    next unless -e $cons_file && open(my $fh, '<:encoding(UTF-8)', $cons_file);
    <$fh>;
    while (my $l = <$fh>) {
        chomp $l;
        next if $l =~ /^\s*$/;
        my @c = split /\|/, $l, -1;
        if (($c[0] // '') eq $id_consulta) {
            my $ts = $c[4] || time();
            my @lt = localtime($ts);
            $consulta = {
                id_consulta => $c[0],
                id_paciente => $c[1] // '',
                id_cita     => $c[2] // '',
                id_medico   => $c[3] // '',
                fecha       => sprintf('%04d-%02d-%02d %02d:%02d', $lt[5]+1900, $lt[4]+1, $lt[3], $lt[2], $lt[1]),
                data        => (_dec_json($c[5] // '{}') || {}),
            };
            $id_paciente ||= $consulta->{id_paciente};
            close($fh);
            last PAQ_CONS;
        }
    }
    close($fh);
}

unless (keys %$consulta) {
    _json_out({ ok => JSON::PP::false, msg => "No se localizó la consulta $id_consulta." }, '404 Not Found');
}

# 2. Cargar Paciente, Médico y Organización Real (bóveda multitenant)
my $pac_nom = 'Paciente';
my $pac_tenant = '';
if ($id_paciente ne '') {
    my $p_row = buscar_paciente_por_id($id_paciente, $session_data->{id_empresa} // '0', dat_dir => $dat_dir);
    if ($p_row) {
        $pac_nom    = $p_row->[2] || 'Paciente';
        $pac_tenant = $p_row->[13] || '';
    }
}

my $medico = utils::org_branding_utils::cargar_datos_medico($consulta->{id_medico}, $session_data->{usuario}, '../');
my ($pac_org) = split(/:/, $pac_tenant || '');
my $id_org_real = ($sess_emp && $sess_emp ne '0') ? $sess_emp : ($medico->{id_negocio} || $pac_org || $sess_emp);
my $org = utils::org_branding_utils::cargar_branding_org($id_org_real, $sess_suc, '../');

my $d = $consulta->{data} || {};
my $motivo = $d->{motivo} || 'Consulta Médica';
my $dx_pri = $d->{diagnostico_principal} || $d->{diagnostico} || 'Sin diagnóstico registrado';
my $cie10  = $d->{clave_diagnostico_cie10} || '';
my $plan   = $d->{plan_tratamiento} || '';
my $indic  = $d->{indicaciones_higienico} || $d->{receta_indicaciones_extra} || '';

# 3. Parsear adjuntos PDF (hasta 4: Nota Médica, Receta, Consentimiento, Recibo)
my $adj_raw = _dec_json($adj_json);
$adj_raw = [] unless ref($adj_raw) eq 'ARRAY';
my @attachments;
my @anexos_html;
my @anexos_txt;

for my $item (@$adj_raw) {
    next unless ref($item) eq 'HASH';
    my $b64   = $item->{pdf_base64} // '';
    my $fname = _fix_u8($item->{filename} // 'Documento.pdf');
    my $label = _fix_u8($item->{label} // $fname);
    next unless $b64 ne '';
    push @attachments, { pdf_base64 => $b64, pdf_filename => $fname };
    push @anexos_html, qq{
        <tr>
            <td style="padding:7px 10px;border-bottom:1px solid #e2e8f0;font-weight:700;color:#0A2A66;">&#128196; @{[esc($label)]}</td>
            <td style="padding:7px 10px;border-bottom:1px solid #e2e8f0;font-family:monospace;font-size:12px;color:#475569;text-align:right;">@{[esc($fname)]}</td>
        </tr>
    };
    push @anexos_txt, "- $label ($fname)";
}

my $asunto = $asunto_in ne ''
    ? $asunto_in
    : "Resumen y Documentos de tu Consulta ($consulta->{fecha}) | $org->{nombre_negocio}";

my $org_nom_e = esc($org->{nombre_negocio});
my $org_dom_e = esc($org->{domicilio});
my $org_tel_e = esc($org->{telefono});
my $pac_nom_e = esc($pac_nom);
my $med_nom_e = esc($medico->{nombre_con_titulo});
my $med_esp_e = esc($medico->{especialidad});
my $med_ced_e = esc($medico->{cedula_prof} || 'Registrada');
my $fol_e     = esc($id_consulta);
my $fec_e     = esc($consulta->{fecha});
my $mot_e     = esc($motivo);
my $dx_e      = esc($cie10 ne '' ? "$cie10 - $dx_pri" : $dx_pri);
my $plan_e    = esc($plan);
my $ind_e     = esc($indic);
my $extra_e   = esc($nota_extra);
$extra_e =~ s/\r?\n/<br>/g;

my $anexos_rows = @anexos_html
    ? join('', @anexos_html)
    : qq{<tr><td colspan="2" style="padding:8px 10px;color:#64748b;">Resumen ejecutivo de consulta sin archivos PDF adjuntos.</td></tr>};

my $cuerpo_html = qq{<!DOCTYPE html>
<html lang="es-MX">
<head><meta charset="UTF-8"><title>Resumen de Consulta - $fol_e</title></head>
<body style="margin:0;padding:24px 12px;background:#EEF2F7;font-family:'Segoe UI',Arial,Helvetica,sans-serif;color:#0F172A;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
    <tr><td align="center">
      <table role="presentation" width="620" cellspacing="0" cellpadding="0" border="0" style="max-width:620px;width:100%;background:#FFFFFF;border-radius:16px;border:1px solid #E2E8F0;overflow:hidden;box-shadow:0 8px 24px rgba(10,42,102,0.08);">
        <tr>
          <td style="background:#0A2A66;padding:20px 24px;color:#FFFFFF;">
            <div style="font-size:18px;font-weight:800;">$org_nom_e</div>
            <div style="font-size:12px;color:#CBD5E1;margin-top:3px;">Expediente de Atención Médica &bull; Folio: <strong>$fol_e</strong></div>
          </td>
        </tr>
        <tr>
          <td style="padding:20px 24px;font-size:13px;line-height:1.55;">
            <p style="margin-top:0;">Estimado(a) <strong>$pac_nom_e</strong>,</p>
            @{[$extra_e ne '' ? qq{<p style="background:#F8FAFC;border-left:3px solid #00C0B5;padding:10px 14px;border-radius:6px;margin:12px 0;">$extra_e</p>} : qq{<p style="margin:8px 0 14px 0;color:#334155;">Compartimos el resumen de su atención médica junto con los documentos oficiales en formato PDF adjuntos a este correo.</p>}]}

            <div style="font-size:12px;font-weight:800;color:#0A2A66;text-transform:uppercase;letter-spacing:0.4px;margin:14px 0 6px 0;">Resumen de la Consulta</div>
            <table width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:14px;">
              <tr><td style="padding:4px 0;color:#64748B;">Fecha y Hora:</td><td style="padding:4px 0;font-weight:700;text-align:right;">$fec_e</td></tr>
              <tr><td style="padding:4px 0;color:#64748B;">Médico Tratante:</td><td style="padding:4px 0;font-weight:700;text-align:right;">$med_nom_e ($med_esp_e &bull; Céd. $med_ced_e)</td></tr>
              <tr><td style="padding:4px 0;color:#64748B;">Motivo de Atención:</td><td style="padding:4px 0;font-weight:700;text-align:right;">$mot_e</td></tr>
              <tr><td style="padding:4px 0;color:#64748B;">Diagnóstico:</td><td style="padding:4px 0;font-weight:700;color:#0A2A66;text-align:right;">$dx_e</td></tr>
            </table>

            @{[($plan_e ne '' || $ind_e ne '') ? qq{
            <div style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:14px;">
              @{[$plan_e ne '' ? qq{<div><strong>Plan Terapéutico:</strong> $plan_e</div>} : '']}
              @{[$ind_e ne '' ? qq{<div style="margin-top:6px;"><strong>Indicaciones:</strong> $ind_e</div>} : '']}
            </div>} : '']}

            <div style="font-size:12px;font-weight:800;color:#0A2A66;text-transform:uppercase;letter-spacing:0.4px;margin:14px 0 6px 0;">Archivos PDF Anexos (@{[scalar @attachments]})</div>
            <table width="100%" cellspacing="0" cellpadding="0" border="0" style="border-collapse:collapse;border:1px solid #E2E8F0;border-radius:10px;overflow:hidden;margin-bottom:12px;">
              <thead>
                <tr style="background:#F1F5F9;font-size:11px;text-transform:uppercase;color:#475569;">
                  <th style="padding:7px 10px;text-align:left;">Documento Oficial</th>
                  <th style="padding:7px 10px;text-align:right;">Archivo Adjunto</th>
                </tr>
              </thead>
              <tbody>$anexos_rows</tbody>
            </table>
          </td>
        </tr>
        <tr>
          <td style="background:#F8FAFC;border-top:1px solid #E2E8F0;padding:12px 20px;text-align:center;font-size:11px;color:#64748B;">
            <strong style="color:#0F172A;">$org_nom_e</strong>@{[$org_dom_e ne '' ? " &bull; $org_dom_e" : '']}@{[$org_tel_e ne '' ? " &bull; Tel. $org_tel_e" : '']}<br>
            Documentación emitida conforme a la NOM-004-SSA3-2012.
          </td>
        </tr>
      </table>
    </td></tr>
  </table>
</body>
</html>};

my $cuerpo_txt = "Estimado(a) $pac_nom,\n\n"
    . "Resumen de su Consulta (Folio $id_consulta · $consulta->{fecha}):\n"
    . "Médico: $medico->{nombre_con_titulo} (Céd. " . ($medico->{cedula_prof} || 'Registrada') . ")\n"
    . "Motivo: $motivo\n"
    . "Diagnóstico: " . ($cie10 ne '' ? "$cie10 - $dx_pri" : $dx_pri) . "\n"
    . ($plan ne '' ? "Plan: $plan\n" : '')
    . "\nDocumentos anexos:\n"
    . (@anexos_txt ? join("\n", @anexos_txt) : "- Resumen de consulta") . "\n\n"
    . "Atentamente,\n$org->{nombre_negocio}\n";

my $res_mail = utils::mail_utils::enviar_correo_documento(
    to          => $para,
    reply_to    => ($org->{email} || ''),
    subject     => $asunto,
    html_body   => $cuerpo_html,
    text_body   => $cuerpo_txt,
    attachments => \@attachments,
    id_paciente => $id_paciente || '0',
    resumen_log => "Paquete Consulta $id_consulta (" . scalar(@attachments) . " PDFs)",
);

_json_out({
    ok               => $res_mail->{ok} ? JSON::PP::true : JSON::PP::false,
    sent             => $res_mail->{sent} ? JSON::PP::true : JSON::PP::false,
    local_fallback   => $res_mail->{local_fallback} ? JSON::PP::true : JSON::PP::false,
    smtp_unavailable => $res_mail->{smtp_unavailable} ? JSON::PP::true : JSON::PP::false,
    recipient        => $res_mail->{recipient} || $para,
    pdf_count        => $res_mail->{pdf_count} || 0,
    pdf_files        => $res_mail->{pdf_files} || [],
    mailto_url       => $res_mail->{mailto_url} || '',
    msg              => $res_mail->{msg} || '',
});
