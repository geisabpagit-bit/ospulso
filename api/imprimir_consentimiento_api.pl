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

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'mail_utils.pl');
use utils::db_manager qw(leer_tabla);
use utils::pacientes_repo qw(buscar_paciente_por_id);
use utils::tenant_vault qw(resolver_tabla_por_paciente listar_rutas_tabla_todas_bovedas);

$CGI::POST_MAX = 12 * 1024 * 1024;

my $q = CGI->new;
my $accion = $q->param('accion') || '';
my $session_data = check_session($q);

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDIN,  ':encoding(UTF-8)');

unless ($session_data && $session_data->{session_ok}) {
    if ($accion eq 'send_email') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '401 Unauthorized');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'Sesión expirada. Recargue e inicie sesión nuevamente.' });
        exit;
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
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '403 Forbidden');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'Acceso denegado por política RBAC.' });
        exit;
    }
    print $q->header(-type => 'text/html', -charset => 'UTF-8', -status => '403 Forbidden');
    print "<h3>Acceso denegado por política RBAC.</h3>";
    exit;
}

sub esc { return utils::org_branding_utils::escape_html($_[0]); }

sub _json_decode_safe {
    my ($raw) = @_;
    return undef unless defined $raw && $raw =~ /\S/;
    my $clean = $raw;
    $clean =~ s/\\n/\n/g;
    my $res = eval { JSON::PP->new->utf8(0)->decode($clean) };
    $res = eval { JSON::PP->new->utf8(1)->decode(encode_utf8($clean)) } unless $res;
    return $res;
}

my $id_consentimiento = $q->param('id_consentimiento') || '';
my $id_consulta       = $q->param('id_consulta') || '';
my $id_paciente_req   = $q->param('id_paciente') || $q->param('id') || '';
my $return_url_raw    = $q->param('return_url') || '';

$id_consentimiento =~ s/[^\w\-]//g;
$id_consulta       =~ s/[^\w\-]//g;
$id_paciente_req   =~ s/[^\w\-]//g;

# 1. Si se buscó por id_consulta, verificar primero si la consulta tiene un id_consentimiento_vinculado real
my $consulta_payload_fb;
if ($id_consulta ne '' && $id_consentimiento eq '') {
    my $c_paths = ($sess_role eq 'Paciente' || $sess_role eq 'Administrador Global' || !$sess_emp || $sess_emp eq '0')
        ? listar_rutas_tabla_todas_bovedas('consultas_clinicas.dat')
        : [ resolver_tabla_por_paciente($id_paciente_req, $sess_emp, 'consultas_clinicas.dat') ];
    CONS_VINC: for my $consultas_file (@$c_paths) {
        next unless -e $consultas_file && open(my $fhc, '<:encoding(UTF-8)', $consultas_file);
        <$fhc>;
        while (my $line = <$fhc>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            if (($c[0] // '') eq $id_consulta) {
                $id_paciente_req ||= ($c[1] // '');
                my $p = _json_decode_safe($c[5] // '{}') || {};
                if ($p->{id_consentimiento_vinculado}) {
                    $id_consentimiento = $p->{id_consentimiento_vinculado};
                }
                $consulta_payload_fb = { row => \@c, data => $p };
                close($fhc);
                last CONS_VINC;
            }
        }
        close($fhc);
    }
}

# 2. Buscar en Repositorio Atómico JSON (dat/consentimientos/paciente_<id>.json) y en dat/consentimientos.dat
my $doc;
if ($id_paciente_req ne '') {
    my $atom_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consentimientos', "paciente_${id_paciente_req}.json");
    if (-e $atom_file && open(my $fhj, '<:encoding(UTF-8)', $atom_file)) {
        local $/;
        my $raw_j = <$fhj>;
        close($fhj);
        my $parsed = _json_decode_safe($raw_j);
        if (ref($parsed) eq 'HASH' && ref($parsed->{consentimientos}) eq 'ARRAY') {
            for my $it (@{$parsed->{consentimientos}}) {
                if (($id_consentimiento ne '' && ($it->{id_consentimiento} // '') eq $id_consentimiento)
                    || ($id_consulta ne '' && ($it->{id_consulta} // '') eq $id_consulta)) {
                    $doc = {
                        id_consentimiento => $it->{id_consentimiento} || '',
                        id_consulta       => $it->{id_consulta} || '',
                        id_paciente       => $it->{id_paciente} || $id_paciente_req,
                        id_medico         => $it->{id_medico} || '',
                        fecha             => $it->{fecha} || '',
                        hora              => $it->{hora} || '',
                        tipo              => $it->{tipo} || 'CONSULTA_PROCEDIMIENTO',
                        ambito_uso        => $it->{ambito_uso} || 'USO_CONSULTA',
                        procedimiento     => $it->{procedimiento} || '',
                        objetivo          => $it->{objetivo} || '',
                        beneficios        => $it->{beneficios} || '',
                        riesgos           => $it->{riesgos} || '',
                        alternativas      => $it->{alternativas} || '',
                        firma_paciente    => (ref($it->{firmas}) eq 'HASH' ? ($it->{firmas}{paciente} || '') : ''),
                        firma_medico      => (ref($it->{firmas}) eq 'HASH' ? ($it->{firmas}{medico} || '') : ''),
                        estado            => $it->{estado} || 'Firmado',
                    };
                    last;
                }
            }
        }
    }
}

if (!$doc) {
    my $cn_paths = ($sess_role eq 'Paciente' || $sess_role eq 'Administrador Global' || !$sess_emp || $sess_emp eq '0')
        ? listar_rutas_tabla_todas_bovedas('consentimientos.dat')
        : [ resolver_tabla_por_paciente($id_paciente_req, $sess_emp, 'consentimientos.dat') ];
    CN_SEARCH: for my $cons_file (@$cn_paths) {
        next unless -e $cons_file && open(my $fh, '<:encoding(UTF-8)', $cons_file);
        <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            if (($id_consentimiento ne '' && ($c[0] // '') eq $id_consentimiento)
                || ($id_consulta ne '' && ($c[1] // '') eq $id_consulta)) {
                my $cd = _json_decode_safe($c[6] // '{}') || {};
                $doc = {
                    id_consentimiento => $c[0] || '',
                    id_consulta       => $c[1] || '',
                    id_paciente       => $c[2] || $id_paciente_req,
                    id_medico         => $c[3] || '',
                    fecha             => $c[4] || '',
                    hora              => $cd->{hora_consulta} || '',
                    tipo              => $cd->{tipo_consentimiento} || 'CONSULTA_PROCEDIMIENTO',
                    ambito_uso        => $cd->{ambito_uso} || 'USO_CONSULTA',
                    procedimiento     => $c[5] || $cd->{procedimiento_descripcion} || '',
                    objetivo          => $cd->{procedimiento_objetivo} || '',
                    beneficios        => $cd->{procedimiento_beneficios} || '',
                    riesgos           => $cd->{procedimiento_riesgos} || '',
                    alternativas      => $cd->{procedimiento_alternativas} || '',
                    firma_paciente    => $cd->{firma_paciente_data} || '',
                    firma_medico      => $cd->{firma_medico_data} || '',
                    estado            => 'Firmado',
                };
                close($fh);
                last CN_SEARCH;
            }
        }
        close($fh);
    }
}

# Fallback desde consultas_clinicas.dat solo si realmente fue marcado requiere_consentimiento=1 con datos
if (!$doc && $consulta_payload_fb) {
    my $p = $consulta_payload_fb->{data};
    my $c = $consulta_payload_fb->{row};
    if (($p->{requiere_consentimiento} // '') eq '1' && (($p->{procedimiento_descripcion} // '') =~ /\S/ || ($p->{firma_paciente_data} // '') =~ /\S/)) {
        my @lt = localtime($c->[4] || time());
        $doc = {
            id_consentimiento => 'CNS-' . ($c->[4] || time()),
            id_consulta       => $c->[0],
            id_paciente       => $c->[1],
            id_medico         => $c->[3],
            fecha             => sprintf('%04d-%02d-%02d', $lt[5]+1900, $lt[4]+1, $lt[3]),
            hora              => sprintf('%02d:%02d', $lt[2], $lt[1]),
            tipo              => $p->{tipo_consentimiento} || 'CONSULTA_PROCEDIMIENTO',
            ambito_uso        => $p->{ambito_uso} || 'USO_CONSULTA',
            procedimiento     => $p->{procedimiento_descripcion} || '',
            objetivo          => $p->{procedimiento_objetivo} || '',
            beneficios        => $p->{procedimiento_beneficios} || '',
            riesgos           => $p->{procedimiento_riesgos} || '',
            alternativas      => $p->{procedimiento_alternativas} || '',
            firma_paciente    => $p->{firma_paciente_data} || '',
            firma_medico      => $p->{firma_medico_data} || '',
            estado            => 'Firmado',
        };
    }
}

my $pac_for_ret = ($doc ? $doc->{id_paciente} : '') || $id_paciente_req || '';
my $default_ret = $pac_for_ret ne '' ? "../views/render_expediente_clinico.pl?id=$pac_for_ret#tab11" : '../views/mis_consultas.pl';
my $return_url  = utils::org_branding_utils::sanear_return_url($return_url_raw || ($ENV{HTTP_REFERER} || ''), $default_ret);
my $ret_label   = ($return_url =~ /#tab10\b/i) ? 'Volver al Hub de Consultas'
                : ($return_url =~ /#tab13\b/i) ? 'Volver a Archivos'
                : ($return_url =~ /render_consultas_privado/i) ? 'Volver a la Consulta'
                : 'Volver a Consentimientos';

# Cargar organización para estado vacío o documento real
my $org = utils::org_branding_utils::cargar_branding_org($sess_emp, $sess_suc, '../');

if (!$doc) {
    if ($accion eq 'send_email') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '404 Not Found');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'No se encontró el consentimiento informado solicitado.' });
        exit;
    }
    my $org_e = esc($org->{nombre_negocio});
    my $ret_e = esc($return_url);
    my $lbl_e = esc($ret_label);
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Sin Consentimiento Informado | $org_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght\@400;600;700;800&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js" defer></script>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js" defer></script>
    <script src="../js/doc_wysiwyg_pdf.js?v=$^T" defer></script>
</head>
<body class="doc-viewer-body">
    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$ret_e" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>$lbl_e</span></a>
                <div class="doc-t1-identity">
                    <h1 class="doc-t1-title">Consentimiento Informado</h1>
                    <div class="doc-t1-sub">$org_e</div>
                </div>
            </div>
        </div>
    </header>
    <main class="doc-empty-wrap">
        <div class="doc-empty-card">
            <i class="bi bi-file-earmark-medical text-secondary fs-1 d-block mb-3"></i>
            <h4 class="fw-bold mb-2">Sin Consentimiento Informado</h4>
            <p class="text-muted small mb-4">No se encontró un consentimiento informado emitido o vinculado para este registro.</p>
            <a href="$ret_e" class="btn btn-primary rounded-pill px-4 fw-bold"><i class="bi bi-arrow-left me-1"></i> $lbl_e</a>
        </div>
    </main>
</body>
</html>
HTML
    exit;
}

# 3. Cargar Paciente y Médico Reales (CERO HARDCODES, bóveda multitenant)
my $id_paciente = $doc->{id_paciente} || '';
my $pac_nom = 'Sin registro';
my $pac_curp = '';
my $pac_correo = '';
my $pac_tel = '';
my $pac_tenant = '';
my $p_doc = buscar_paciente_por_id($id_paciente, $session_data->{id_empresa} // '0');
if ($p_doc) {
    $pac_nom    = $p_doc->[2] // 'Sin registro';
    $pac_curp   = $p_doc->[4] // '';
    $pac_correo = $p_doc->[5] // '';
    $pac_tel    = $p_doc->[12] // '';
    $pac_tenant = $p_doc->[13] // '';
    $pac_correo =~ s/^\s+|\s+$//g;
    $pac_tel    =~ s/^\s+|\s+$//g;
}

my $medico = utils::org_branding_utils::cargar_datos_medico($doc->{id_medico}, $session_data->{usuario}, '../');
my ($pac_org_id) = split(/:/, $pac_tenant || '');
my $id_org_real = ($sess_emp && $sess_emp ne '0') ? $sess_emp : ($medico->{id_negocio} || $pac_org_id || $sess_emp);
$org = utils::org_branding_utils::cargar_branding_org($id_org_real, $sess_suc, '../');

my $firma_pac_url = $doc->{firma_paciente} || '';
$firma_pac_url = "../$firma_pac_url" if $firma_pac_url =~ m{^uploads/};
my $firma_med_url = $doc->{firma_medico} || $medico->{firma_url} || '';
$firma_med_url = "../$firma_med_url" if $firma_med_url =~ m{^uploads/};

my @now_lt = localtime();
my $fecha_doc = $doc->{fecha} || sprintf('%04d-%02d-%02d', $now_lt[5]+1900, $now_lt[4]+1, $now_lt[3]);
my $folio_doc = $doc->{id_consentimiento} || 'SIN-FOLIO';

my $cadena = "||NOM-004|CONSENTIMIENTO|$folio_doc|$id_paciente|" . ($medico->{cedula_prof} || $medico->{id}) . "|$fecha_doc||";
my $hash_real = uc(sha256_hex(encode_utf8($cadena)));
my $qr_public_url = utils::org_branding_utils::construir_url_qr_publico('CONSENTIMIENTO', $folio_doc, $id_paciente, $hash_real);
my $qr_enc = $qr_public_url;
$qr_enc =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
my $qr_img_src = "https://api.qrserver.com/v1/create-qr-code/?size=72x72&data=$qr_enc";

my $org_nom_e   = esc($org->{nombre_negocio});
my $org_razon_e = esc($org->{razon_social});
my $org_rfc_e   = esc($org->{rfc});
my $org_clues_e = esc($org->{clues});
my $org_dom_e   = esc($org->{domicilio});
my $org_tel_e   = esc($org->{telefono});
my $org_logo_e  = esc($org->{logo_url});

my @org_meta_l;
push @org_meta_l, $org_dom_e if $org_dom_e ne '';
push @org_meta_l, "Tel: $org_tel_e" if $org_tel_e ne '';
push @org_meta_l, "CLUES: $org_clues_e" if $org_clues_e ne '';
push @org_meta_l, "RFC: $org_rfc_e" if $org_rfc_e ne '';
my $org_meta_str = join(' &bull; ', @org_meta_l);

my $pac_nom_e  = esc($pac_nom);
my $pac_curp_e = esc($pac_curp);
my $med_nom_e  = esc($medico->{nombre_con_titulo});
my $med_esp_e  = esc($medico->{especialidad});
my $med_ced_e  = esc($medico->{cedula_prof} || 'Pendiente de registro');
my $folio_e    = esc($folio_doc);
my $fecha_e    = esc($fecha_doc . ($doc->{hora} ? " $doc->{hora}" : ''));
my $ambito_e   = esc($doc->{ambito_uso} eq 'USO_QUIROFANO' ? 'Quirófano / Cirugía' : 'Atención en Consulta');
my $proc_e     = esc($doc->{procedimiento} || 'Sin registro');
my $obj_e      = esc($doc->{objetivo} || 'Sin registro');
my $ben_e      = esc($doc->{beneficios} || 'Sin registro');
my $ries_e     = esc($doc->{riesgos} || 'Sin registro');
my $alt_e      = esc($doc->{alternativas} || 'Sin registro');
my $ret_e      = esc($return_url);
my $lbl_e      = esc($ret_label);
my $hash_e     = esc($hash_real);
my $pac_mail_e = esc($pac_correo);
my $pac_tel_e  = esc($pac_tel);
my $qr_u_e     = esc($qr_public_url);
my $id_cons_e  = esc($doc->{id_consulta} || $id_consulta);
my $ultimo_dest = utils::mail_utils::buscar_ultimo_destinatario($id_paciente, $folio_doc, 'Consentimiento');
my $ultimo_dest_e = esc($ultimo_dest);

# ACCIÓN POST: ENVÍO WYSIWYG POR CORREO CON PDF ADJUNTO (MIME::Lite vía utils/mail_utils.pl)
if ($accion eq 'send_email') {
    my $para   = $q->param('para') || $pac_correo || '';
    my $asunto = $q->param('asunto') || "Consentimiento Informado - Folio $folio_doc | $org->{nombre_negocio}";
    my $pdf_b64 = $q->param('pdf_base64') || '';
    my $pdf_fn  = $q->param('pdf_filename') || "Consentimiento_$folio_doc.pdf";

    my $cuerpo_html = qq{<!DOCTYPE html>
<html lang="es-MX">
<head><meta charset="UTF-8"><title>Consentimiento Informado - $folio_e</title></head>
<body style="margin:0;padding:24px 12px;background:#EEF2F7;font-family:'Segoe UI',Arial,Helvetica,sans-serif;color:#0F172A;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
    <tr><td align="center">
      <table role="presentation" width="600" cellspacing="0" cellpadding="0" border="0" style="max-width:600px;width:100%;background:#FFFFFF;border-radius:16px;border:1px solid #E2E8F0;overflow:hidden;">
        <tr>
          <td style="background:#0A2A66;padding:20px 24px;color:#FFFFFF;">
            <div style="font-size:18px;font-weight:800;">$org_nom_e</div>
            <div style="font-size:12px;color:#CBD5E1;margin-top:3px;">Consentimiento Informado NOM-004-SSA3-2012 &bull; Folio: <strong>$folio_e</strong></div>
          </td>
        </tr>
        <tr>
          <td style="padding:20px 24px;font-size:13px;line-height:1.55;">
            <table width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:14px;">
              <tr><td style="padding:3px 0;color:#64748B;">Paciente Otorgante:</td><td style="padding:3px 0;font-weight:700;text-align:right;">$pac_nom_e</td></tr>
              <tr><td style="padding:3px 0;color:#64748B;">Médico Responsable:</td><td style="padding:3px 0;font-weight:700;text-align:right;">$med_nom_e (Céd. $med_ced_e)</td></tr>
              <tr><td style="padding:3px 0;color:#64748B;">Ámbito / Fecha:</td><td style="padding:3px 0;font-weight:700;text-align:right;">$ambito_e &bull; $fecha_e</td></tr>
            </table>
            <div style="font-weight:800;color:#0A2A66;margin:12px 0 6px 0;">1. Descripción del Procedimiento y Objetivos</div>
            <div style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:12px;">
              <div><strong>Procedimiento Autorizado:</strong> $proc_e</div>
              <div style="margin-top:4px;"><strong>Objetivo Clínico:</strong> $obj_e</div>
              <div style="margin-top:4px;"><strong>Beneficios Esperados:</strong> $ben_e</div>
            </div>
            <div style="font-weight:800;color:#0A2A66;margin:12px 0 6px 0;">2. Riesgos, Complicaciones y Alternativas</div>
            <div style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:12px;">
              <div><strong>Riesgos y Complicaciones:</strong> $ries_e</div>
              <div style="margin-top:4px;"><strong>Alternativas Terapéuticas:</strong> $alt_e</div>
            </div>
            <div style="background:#FFFBEB;border:1px solid #FDE68A;border-left:4px solid #D97706;border-radius:10px;padding:12px 14px;font-size:12px;color:#78350F;margin-bottom:14px;">
              El paciente o representante legal manifiesta haber sido informado de manera oportuna, clara y comprensible y confirma su derecho a <strong>revocar de forma libre y voluntaria</strong> este consentimiento en cualquier momento antes de la intervención.
            </div>
            <table width="100%" cellspacing="0" cellpadding="0" border="0" style="border:1px solid #E2E8F0;border-radius:10px;padding:10px 12px;">
              <tr>
                <td style="vertical-align:middle;padding-right:10px;">
                  <div style="font-size:12px;font-weight:800;color:#0A2A66;">Constancia de Integridad NOM-004</div>
                  <div style="font-size:11px;color:#64748B;margin:3px 0 8px 0;">Se adjunta copia fiel en PDF Carta con firmas y sello digital SHA-256.</div>
                  <a href="$qr_u_e" style="display:inline-block;background:#0A2A66;color:#FFFFFF;text-decoration:none;font-size:11px;font-weight:700;padding:6px 14px;border-radius:999px;">Verificar autenticidad en ospulso.com</a>
                </td>
                <td width="64" align="right"><img src="$qr_img_src" width="60" height="60" alt="QR" style="display:block;border-radius:6px;border:1px solid #E2E8F0;"></td>
              </tr>
            </table>
          </td>
        </tr>
        <tr>
          <td style="background:#F8FAFC;border-top:1px solid #E2E8F0;padding:12px 20px;text-align:center;font-size:11px;color:#64748B;">
            Documento médico-legal emitido por <strong style="color:#0F172A;">$org_nom_e</strong> conforme a la NOM-004-SSA3-2012.
          </td>
        </tr>
      </table>
    </td></tr>
  </table>
</body>
</html>};

    my $cuerpo_txt = "Consentimiento Informado - Folio $folio_doc\n"
        . "Organización: $org->{nombre_negocio}\n"
        . "Paciente: $pac_nom\n"
        . "Médico: $medico->{nombre_con_titulo} (Céd. " . ($medico->{cedula_prof} || 'Registrada') . ")\n"
        . "Procedimiento: " . ($doc->{procedimiento} || 'Sin registro') . "\n"
        . "Verificar en ospulso.com:\n$qr_public_url\n";

    my $res_mail = utils::mail_utils::enviar_correo_documento(
        to           => $para,
        reply_to     => ($org->{email} || ''),
        subject      => $asunto,
        html_body    => $cuerpo_html,
        text_body    => $cuerpo_txt,
        pdf_base64   => $pdf_b64,
        pdf_filename => $pdf_fn,
        id_paciente  => $id_paciente || '0',
        resumen_log  => "Consentimiento Folio $folio_doc ($doc->{procedimiento})",
    );

    print $q->header(-type => 'application/json', -charset => 'UTF-8');
    print JSON::PP->new->utf8(0)->encode($res_mail);
    exit;
}

my $pill_email_html = utils::mail_utils::render_pill_correo_tier2(
    $ultimo_dest,
    $pac_correo,
    'abrirModalCorreoDoc()',
    'pill-email-doc',
    'pill-email-texto'
);

my $fpac_html = $firma_pac_url ne ''
    ? qq{<img src="@{[esc($firma_pac_url)]}" alt="Firma del paciente" class="doc-sig-img">}
    : qq{<span class="text-muted small fst-italic">Firma autógrafa del paciente / tutor</span>};
my $fmed_html = $firma_med_url ne ''
    ? qq{<img src="@{[esc($firma_med_url)]}" alt="Firma del médico" class="doc-sig-img">}
    : qq{<span class="text-muted small fst-italic">Firma autógrafa del médico responsable</span>};

print $q->header(-type => 'text/html', -charset => 'UTF-8');
print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Consentimiento Informado - $folio_e | $org_nom_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link rel="icon" type="image/png" sizes="32x32" href="../favicon/favicon-32x32.png">
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght\@600;700;800&family=Plus+Jakarta+Sans:wght\@400;500;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js" defer></script>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js" defer></script>
    <script src="../js/doc_wysiwyg_pdf.js?v=$^T" defer></script>
</head>
<body class="doc-viewer-body">

    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$ret_e" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>$lbl_e</span></a>
                <div class="doc-t1-identity">
                    <div class="doc-t1-title-row">
                        <i class="bi bi-file-earmark-check-fill" style="color:#00C0B5;"></i>
                        <h1 class="doc-t1-title">Consentimiento Informado</h1>
                        <span class="doc-t1-folio">$folio_e</span>
                    </div>
                    <div class="doc-t1-sub">$pac_nom_e &bull; $org_nom_e</div>
                </div>
            </div>
            <div class="doc-t1-actions">
                <button type="button" id="btnDescargarPdfCons" class="doc-btn-t1 doc-btn-t1-secondary" onclick="descargarPdfConsentimiento()">
                    <i class="bi bi-file-earmark-pdf-fill"></i><span>Descargar PDF</span>
                </button>
                <button type="button" class="doc-btn-t1 doc-btn-t1-primary" onclick="window.print()">
                    <i class="bi bi-printer-fill"></i><span>Imprimir / PDF</span>
                </button>
            </div>
        </div>
        <div class="doc-mt-tier2">
            <div class="doc-t2-pills">
                <span class="doc-meta-pill is-norm"><i class="bi bi-shield-check"></i> NOM-004-SSA3-2012</span>
                <span class="doc-meta-pill is-info"><i class="bi bi-tag"></i> $ambito_e</span>
                <span class="doc-meta-pill"><i class="bi bi-calendar3"></i> $fecha_e</span>
                $pill_email_html
            </div>
            <div class="doc-t2-controls">
                <span class="doc-meta-pill d-none d-lg-inline-flex"><i class="bi bi-person-badge"></i> $med_nom_e</span>
                <button type="button" id="btn-wa-doc" class="doc-btn-t2-wa" onclick="enviarDocWhatsApp()">
                    <i class="bi bi-whatsapp"></i><span>Enviar por WhatsApp</span>
                </button>
            </div>
        </div>
    </header>

    <main class="doc-paper-stage">
        <article class="doc-paper-card" id="consentimiento-wysiwyg-card" data-folio="$folio_e">
            <div class="doc-org-header">
                <div class="doc-org-brand">
                    <img src="$org_logo_e" alt="$org_nom_e" class="doc-org-logo" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                    <div>
                        <h2 class="doc-org-title">$org_nom_e</h2>
                        @{[($org_razon_e ne '' && lc($org_razon_e) ne lc($org_nom_e)) ? qq{<div class="doc-org-razon">$org_razon_e</div>} : '']}
                        <div class="doc-org-meta">$org_meta_str</div>
                    </div>
                </div>
                <div class="doc-org-folio-col">
                    <span class="doc-norm-tag">NOM-004-SSA3-2012</span>
                    <div class="doc-folio-heading">CONSENTIMIENTO INFORMADO</div>
                    <div class="doc-folio-meta">FOLIO: $folio_e</div>
                    <div class="doc-folio-meta">Fecha: $fecha_e</div>
                </div>
            </div>

            <div class="doc-info-box mb-3">
                <div class="row g-3">
                    <div class="col-md-6">
                        <div class="small text-muted fw-bold text-uppercase">Paciente Otorgante</div>
                        <div class="fw-bold fs-5 text-dark">$pac_nom_e</div>
                        <div class="small text-muted">EXP-@{[esc($id_paciente)]}@{[$pac_curp_e ne '' ? " &bull; CURP: $pac_curp_e" : '']}</div>
                    </div>
                    <div class="col-md-6 border-start ps-md-3">
                        <div class="small text-muted fw-bold text-uppercase">Médico Responsable</div>
                        <div class="fw-bold text-dark">$med_nom_e</div>
                        <div class="small text-muted">$med_esp_e &bull; Céd. Prof. $med_ced_e</div>
                    </div>
                </div>
            </div>

            <div class="doc-section-heading"><i class="bi bi-diagram-3-fill"></i> 1. Descripción del Procedimiento y Objetivos</div>
            <div class="doc-info-box">
                <div><strong>Procedimiento Autorizado:</strong> $proc_e</div>
                <div class="mt-1"><strong>Objetivo Clínico:</strong> $obj_e</div>
                <div class="mt-1"><strong>Beneficios Esperados:</strong> $ben_e</div>
            </div>

            <div class="doc-section-heading"><i class="bi bi-exclamation-triangle-fill"></i> 2. Riesgos, Complicaciones y Alternativas</div>
            <div class="doc-info-box">
                <div><strong>Riesgos y Complicaciones Posibles:</strong> $ries_e</div>
                <div class="mt-1"><strong>Alternativas Terapéuticas:</strong> $alt_e</div>
            </div>

            <div class="doc-section-heading"><i class="bi bi-shield-check"></i> 3. Derechos del Paciente y Revocación</div>
            <div class="doc-legal-box">
                El paciente o representante legal manifiesta haber sido informado de manera oportuna, clara y comprensible sobre la naturaleza de su padecimiento, el procedimiento propuesto, los riesgos inherentes y las alternativas médicas. Asimismo, confirma su derecho a <strong>revocar de forma libre y voluntaria</strong> este consentimiento en cualquier momento antes de la intervención.
            </div>

            <div class="doc-sig-grid">
                <div class="doc-sig-box">
                    <div class="doc-sig-pad">$fpac_html</div>
                    <div class="fw-bold small text-dark">Firma del Paciente / Tutor</div>
                    <div class="small text-muted">$pac_nom_e</div>
                </div>
                <div class="doc-sig-box">
                    <div class="doc-sig-pad">$fmed_html</div>
                    <div class="fw-bold small text-dark">Firma del Médico Responsable</div>
                    <div class="small text-muted">$med_nom_e &bull; Céd. $med_ced_e</div>
                </div>
            </div>

            <div class="doc-qr-strip">
                <div class="small">
                    <div class="fw-bold text-dark"><i class="bi bi-patch-check-fill text-success me-1"></i>Constancia de Integridad NOM-004</div>
                    <div class="font-monospace text-muted" style="font-size:0.65rem;word-break:break-all;">SHA-256: $hash_e</div>
                    <div class="text-muted" style="font-size:0.68rem;">Verificable en ospulso.com escaneando el código QR.</div>
                </div>
                <img src="$qr_img_src" crossorigin="anonymous" alt="QR Validación Oficial" class="doc-qr-img">
            </div>

            <div class="doc-footer-legal">
                <span>Documento médico-legal registrado conforme a la NOM-004-SSA3-2012.</span>
                <strong>$org_nom_e &bull; Página 1 de 1</strong>
            </div>
        </article>
    </main>

    <!-- Metadatos seguros para JS aislado -->
    <div id="doc-meta" style="display:none;"
         data-id-consentimiento="$folio_e"
         data-id-consulta="$id_cons_e"
         data-id-paciente="@{[esc($id_paciente)]}"
         data-folio="$folio_e"
         data-paciente-nombre="$pac_nom_e"
         data-paciente-correo="$pac_mail_e"
         data-paciente-tel="$pac_tel_e"
         data-org-nombre="$org_nom_e"
         data-qr-url="$qr_u_e"></div>

    <!-- Modal WYSIWYG Envío de Correo con PDF Adjunto (Mismo diseño/estilo de Recibo) -->
    <div id="modalCorreoDoc" class="doc-share-modal-backdrop no-print" role="dialog" aria-modal="true" aria-labelledby="modalCorreoDocTitle">
        <div class="doc-share-modal">
            <div class="doc-share-modal-head">
                <h2 id="modalCorreoDocTitle" class="doc-share-modal-title"><i class="bi bi-envelope-paper-fill" style="color:#5EEAD4;"></i> Enviar Consentimiento por Correo (PDF)</h2>
                <button type="button" class="doc-share-modal-close" onclick="cerrarModalCorreoDoc()" aria-label="Cerrar"><i class="bi bi-x-lg"></i></button>
            </div>
            <div class="doc-share-modal-body">
                <div class="doc-share-field">
                    <label for="inpDocEmailDest">Correo del destinatario (Paciente)</label>
                    <input type="email" id="inpDocEmailDest" value="@{[$ultimo_dest_e ne '' ? $ultimo_dest_e : $pac_mail_e]}" placeholder="paciente\@correo.com" required>
                </div>
                <div class="doc-share-field">
                    <label for="inpDocEmailAsunto">Asunto</label>
                    <input type="text" id="inpDocEmailAsunto" value="Consentimiento Informado - Folio $folio_e | $org_nom_e">
                </div>
                <div class="doc-share-note">
                    <strong>Regla WYSIWYG activa:</strong> se enviará el consentimiento informado junto con el archivo <strong>Consentimiento_$folio_e.pdf</strong> idéntico al mostrado en pantalla (ajuste inteligente Carta).
                </div>
            </div>
            <div class="doc-share-modal-foot">
                <button type="button" class="doc-share-btn-cancel" onclick="cerrarModalCorreoDoc()">Cancelar</button>
                <button type="button" id="btnConfirmarEnvioCorreoDoc" class="doc-share-btn-submit" onclick="confirmarEnvioCorreoDoc()">
                    <i class="bi bi-send-fill"></i><span>Enviar Consentimiento + PDF</span>
                </button>
            </div>
        </div>
    </div>

    <div id="docToast" class="doc-toast no-print" role="status" aria-live="polite"></div>
HTML

print <<'JS';
    <script>
        (function() {
            let toastTimer = null;

            function getDocMeta() {
                const el = document.getElementById('doc-meta');
                return el ? el.dataset : {};
            }

            function mostrarToastDoc(mensaje, tipo) {
                const toast = document.getElementById('docToast');
                if (!toast) return;
                toast.className = 'doc-toast no-print is-visible' + (tipo ? (' is-' + tipo) : '');
                const icon = tipo === 'success' ? 'bi-check-circle-fill'
                           : tipo === 'warn'    ? 'bi-exclamation-triangle-fill'
                           : tipo === 'error'   ? 'bi-x-octagon-fill'
                           : 'bi-info-circle-fill';
                toast.innerHTML = '<i class="bi ' + icon + '" style="font-size:1rem;margin-top:1px;"></i><div>' + mensaje + '</div>';
                clearTimeout(toastTimer);
                toastTimer = setTimeout(function() {
                    toast.classList.remove('is-visible');
                }, 5500);
            }

            async function generarPdfConsentimiento() {
                const card = document.getElementById('consentimiento-wysiwyg-card');
                const meta = getDocMeta();
                const folio = (meta.folio || 'CONSENTIMIENTO').replace(/[^A-Za-z0-9_\-]/g, '_');
                const filename = 'Consentimiento_' + folio + '.pdf';
                if (!card || !window.OSpulsoWysiwygPdf) {
                    return { blob: null, base64: '', filename: filename };
                }
                return await window.OSpulsoWysiwygPdf.buildLetterPdf(card, {
                    filename: filename,
                    mode: 'smart-letter',
                    marginMm: 10,
                    orphanThreshold: 0.15,
                    scale: 2
                });
            }

            async function descargarPdfConsentimiento() {
                const btn = document.getElementById('btnDescargarPdfCons');
                const prevHtml = btn ? btn.innerHTML : '';
                if (btn) {
                    btn.disabled = true;
                    btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Generando PDF...</span>';
                }
                try {
                    const res = await generarPdfConsentimiento();
                    if (res.blob && window.OSpulsoWysiwygPdf) {
                        window.OSpulsoWysiwygPdf.downloadBlob(res.blob, res.filename);
                    } else {
                        window.print();
                    }
                } catch (err) {
                    console.error('[OSpulso::ConsentimientoPDF] Error generando PDF Carta:', err);
                    window.print();
                } finally {
                    if (btn) {
                        btn.disabled = false;
                        btn.innerHTML = prevHtml;
                    }
                }
            }

            function actualizarPillEnviado(destinatario) {
                const pill = document.getElementById('pill-email-doc');
                const txt = document.getElementById('pill-email-texto');
                if (!pill || !txt) return;
                pill.classList.remove('is-email-ready', 'is-warn');
                pill.classList.add('is-sent');
                const icon = pill.querySelector('i');
                if (icon) icon.className = 'bi bi-envelope-check-fill';
                txt.textContent = 'Enviado a ' + destinatario;
            }

            function abrirModalCorreoDoc() {
                const modal = document.getElementById('modalCorreoDoc');
                if (modal) modal.classList.add('is-open');
                const inp = document.getElementById('inpDocEmailDest');
                if (inp) inp.focus();
            }

            function cerrarModalCorreoDoc() {
                const modal = document.getElementById('modalCorreoDoc');
                if (modal) modal.classList.remove('is-open');
            }

            async function confirmarEnvioCorreoDoc() {
                const meta = getDocMeta();
                const inpDest = document.getElementById('inpDocEmailDest');
                const inpAsunto = document.getElementById('inpDocEmailAsunto');
                const btn = document.getElementById('btnConfirmarEnvioCorreoDoc');

                const para = inpDest ? inpDest.value.trim() : '';
                const asunto = inpAsunto ? inpAsunto.value.trim() : '';
                if (!para || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(para)) {
                    mostrarToastDoc('Ingrese un correo electrónico válido para el destinatario.', 'error');
                    if (inpDest) inpDest.focus();
                    return;
                }

                const origHtml = btn ? btn.innerHTML : '';
                if (btn) {
                    btn.disabled = true;
                    btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Generando PDF y enviando...</span>';
                }

                try {
                    const pdfRes = await generarPdfConsentimiento();
                    const fd = new FormData();
                    fd.append('accion', 'send_email');
                    fd.append('id_consentimiento', meta.idConsentimiento || '');
                    fd.append('id_consulta', meta.idConsulta || '');
                    fd.append('id_paciente', meta.idPaciente || '');
                    fd.append('para', para);
                    fd.append('asunto', asunto);
                    if (pdfRes.base64) fd.append('pdf_base64', pdfRes.base64);
                    if (pdfRes.filename) fd.append('pdf_filename', pdfRes.filename);

                    const res = await fetch('imprimir_consentimiento_api.pl', {
                        method: 'POST',
                        body: fd,
                        credentials: 'same-origin'
                    });
                    const data = await res.json();

                    if (data && data.ok) {
                        cerrarModalCorreoDoc();
                        actualizarPillEnviado(data.recipient || para);
                        mostrarToastDoc(data.msg || ('Consentimiento enviado a ' + para + ' con PDF adjunto.'), 'success');
                    } else if (data && data.local_fallback) {
                        cerrarModalCorreoDoc();
                        if (pdfRes.blob && window.OSpulsoWysiwygPdf) {
                            window.OSpulsoWysiwygPdf.downloadBlob(pdfRes.blob, pdfRes.filename);
                        }
                        mostrarToastDoc(
                            (data.msg || 'SMTP local no disponible.') +
                            (data.mailto_url ? ' <a href="' + data.mailto_url + '" style="color:#CCFBF1;font-weight:800;text-decoration:underline;">Abrir cliente de correo</a>' : ''),
                            'warn'
                        );
                    } else {
                        mostrarToastDoc((data && data.msg) ? data.msg : 'No fue posible enviar el consentimiento por correo.', 'error');
                    }
                } catch (err) {
                    console.error('[OSpulso::ConsentimientoMail] Error enviando correo:', err);
                    mostrarToastDoc('Error de conexión al enviar el correo con PDF adjunto.', 'error');
                } finally {
                    if (btn) {
                        btn.disabled = false;
                        btn.innerHTML = origHtml;
                    }
                }
            }

            async function enviarDocWhatsApp() {
                const meta = getDocMeta();
                const btn = document.getElementById('btn-wa-doc');
                const origHtml = btn ? btn.innerHTML : '';
                if (btn) {
                    btn.disabled = true;
                    btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Preparando PDF...</span>';
                }
                try {
                    const pdfRes = await generarPdfConsentimiento();
                    const texto = 'Hola ' + (meta.pacienteNombre || 'Paciente')
                        + ', te compartimos tu Consentimiento Informado (Folio ' + (meta.folio || '')
                        + ') emitido por ' + (meta.orgNombre || 'Consultorio')
                        + '. Verificación oficial: ' + (meta.qrUrl || window.location.href);

                    if (pdfRes.blob && typeof File !== 'undefined' && navigator.share && navigator.canShare) {
                        const pdfFile = new File([pdfRes.blob], pdfRes.filename, { type: 'application/pdf' });
                        if (navigator.canShare({ files: [pdfFile] })) {
                            await navigator.share({
                                title: 'Consentimiento Folio ' + (meta.folio || ''),
                                text: texto,
                                files: [pdfFile]
                            });
                            mostrarToastDoc('Consentimiento PDF compartido correctamente.', 'success');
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
                    mostrarToastDoc(
                        pdfRes.blob
                            ? ('PDF exacto descargado (' + pdfRes.filename + '). Arrástralo en el chat de WhatsApp que se abrió.')
                            : 'Chat de WhatsApp abierto con el enlace oficial del consentimiento.',
                        'success'
                    );
                } catch (err) {
                    if (err && err.name === 'AbortError') return;
                    console.error('[OSpulso::ConsentimientoWA] Error:', err);
                    mostrarToastDoc('No se pudo preparar el envío por WhatsApp.', 'error');
                } finally {
                    if (btn) {
                        btn.disabled = false;
                        btn.innerHTML = origHtml;
                    }
                }
            }

            window.generarPdfConsentimiento = generarPdfConsentimiento;
            window.descargarPdfConsentimiento = descargarPdfConsentimiento;
            window.abrirModalCorreoDoc = abrirModalCorreoDoc;
            window.cerrarModalCorreoDoc = cerrarModalCorreoDoc;
            window.confirmarEnvioCorreoDoc = confirmarEnvioCorreoDoc;
            window.enviarDocWhatsApp = enviarDocWhatsApp;

            const modalBackdrop = document.getElementById('modalCorreoDoc');
            if (modalBackdrop) {
                modalBackdrop.addEventListener('click', function(e) {
                    if (e.target === modalBackdrop) cerrarModalCorreoDoc();
                });
            }
        })();
    </script>
JS

print <<'HTML';
</body>
</html>
HTML

1;
