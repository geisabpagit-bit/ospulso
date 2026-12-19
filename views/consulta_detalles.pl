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

$CGI::POST_MAX = 12 * 1024 * 1024;

my $q = CGI->new;
my $accion = $q->param('accion') || '';
my $session_data = eval { check_session($q) } || {};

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

# -------------------------------------------------------------------
# UTILIDADES UTF-8, JSON Y ESCAPE HTML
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
sub val_or_dash { my ($v, $fb) = @_; $fb //= 'Sin registro'; return (defined $v && $v =~ /\S/) ? esc($v) : qq{<span class="text-muted">$fb</span>}; }

sub _json_decode_safe {
    my ($raw) = @_;
    return undef unless defined $raw && $raw =~ /\S/;
    my $clean = $raw;
    $clean =~ s/\\n/\n/g;
    my $res = eval { JSON::PP->new->utf8(0)->decode($clean) };
    $res = eval { JSON::PP->new->utf8(1)->decode(encode_utf8($clean)) } unless $res;
    return $res;
}

my $id_consulta     = $q->param('id_consulta') || '';
my $id_cita         = $q->param('id_cita') || '';
my $id_paciente_req = $q->param('id_paciente') || $q->param('id') || '';
my $return_url_raw  = $q->param('return_url') || '';

$id_consulta     =~ s/[^\w\-]//g;
$id_cita         =~ s/[^\w\-]//g;
$id_paciente_req =~ s/[^\w\-]//g;

# 1. Cargar Consulta Real desde dat/consultas_clinicas.dat (CERO DEMO FALSO)
my $path_consultas = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consultas_clinicas.dat');
my $res_consultas  = -f $path_consultas ? (eval { leer_tabla($path_consultas, '\|') } || []) : [];
my $consulta = {};

foreach my $c (@$res_consultas) {
    next if ($c->[0] // '') =~ /^id_consulta$/i;
    my $match_consulta = ($id_consulta ne '' && ($c->[0] // '') eq $id_consulta);
    my $match_cita     = ($id_cita ne ''     && ($c->[2] // '') eq $id_cita);
    my $match_paciente = ($id_paciente_req ne '' && ($c->[1] // '') eq $id_paciente_req && $id_consulta eq '' && $id_cita eq '');

    if ($match_consulta || $match_cita || $match_paciente) {
        my $data = _json_decode_safe($c->[5] // '{}') || {};
        my $ts = $c->[4] || time();
        my @lt = localtime($ts);
        my $fecha_fmt = sprintf('%04d-%02d-%02d %02d:%02d', $lt[5]+1900, $lt[4]+1, $lt[3], $lt[2], $lt[1]);
        $consulta = {
            id_consulta => $c->[0],
            id_paciente => $c->[1],
            id_cita     => $c->[2] // '',
            id_medico   => $c->[3] // '',
            timestamp   => $ts,
            fecha       => $fecha_fmt,
            data        => $data
        };
        last;
    }
}

# Resolver return_url seguro hacia el invocador (preservando ancla)
my $pac_for_ret = $consulta->{id_paciente} || $id_paciente_req || '';
my $default_ret = $pac_for_ret ne '' ? "render_expediente_clinico.pl?id=$pac_for_ret#tab10" : 'mis_consultas.pl';
my $ret_saneado = utils::org_branding_utils::sanear_return_url($return_url_raw || ($ENV{HTTP_REFERER} || ''), "../views/$default_ret");
$ret_saneado =~ s{^\.\./views/}{};

my $ret_label = 'Volver al Expediente';
if ($ret_saneado =~ /#tab13\b/i)      { $ret_label = 'Volver a Archivos'; }
elsif ($ret_saneado =~ /#tab10\b/i)   { $ret_label = 'Volver al Hub de Consultas'; }
elsif ($ret_saneado =~ /mis_consultas/i) { $ret_label = 'Volver a Mis Consultas'; }

# Si no existe la consulta solicitada: pantalla limpia (CERO datos ficticios)
if (!keys %$consulta) {
    if ($accion eq 'send_email') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8', -status => '404 Not Found');
        print JSON::PP->new->utf8(0)->encode({ ok => 0, msg => 'No se encontró la nota médica solicitada.' });
        exit;
    }
    my $org_fb = utils::org_branding_utils::cargar_branding_org($sess_emp, $sess_suc, '../');
    fix_hash_utf8($org_fb);
    my $org_n_e = esc($org_fb->{nombre_negocio});
    my $ret_e   = esc($ret_saneado);
    my $lbl_e   = esc($ret_label);
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Consulta No Encontrada | $org_n_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght\@400;600;700;800&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
</head>
<body class="doc-viewer-body">
    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$ret_e" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>$lbl_e</span></a>
                <div class="doc-t1-identity">
                    <h1 class="doc-t1-title">Nota Médica SOAP</h1>
                    <div class="doc-t1-sub">$org_n_e</div>
                </div>
            </div>
        </div>
    </header>
    <main class="doc-empty-wrap">
        <div class="doc-empty-card">
            <i class="bi bi-journal-x fs-1 text-secondary d-block mb-3"></i>
            <h4 class="fw-bold mb-2">Consulta Clínica No Encontrada</h4>
            <p class="text-muted small mb-4">No se localizó ninguna nota médica registrada con el identificador solicitado.</p>
            <a href="$ret_e" class="btn btn-primary rounded-pill px-4 fw-bold"><i class="bi bi-arrow-left me-1"></i> $lbl_e</a>
        </div>
    </main>
</body>
</html>
HTML
    exit;
}

my $d = $consulta->{data} || {};
fix_hash_utf8($consulta);
fix_hash_utf8($d);

# 2. Cargar Paciente Real (dat/pacientes.dat)
my $path_pacientes = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');
my $res_pacientes  = -f $path_pacientes ? (eval { leer_tabla($path_pacientes, '\|') } || []) : [];
my $paciente = {
    id        => $consulta->{id_paciente} || '',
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

foreach my $p (@$res_pacientes) {
    next if ($p->[0] // '') =~ /^ID_PACIENTE$/i;
    if (($p->[0] // '') eq ($consulta->{id_paciente} || '')) {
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
        $paciente->{email}    =~ s/^\s+|\s+$//g;
        $paciente->{telefono} =~ s/^\s+|\s+$//g;
        last;
    }
}
if ($paciente->{fecha_nac} =~ /^(\d{4})-(\d{2})-(\d{2})$/) {
    my ($y, $m, $day) = ($1, $2, $3);
    my @lt = localtime();
    my $e = ($lt[5] + 1900) - $y;
    $e-- if (($lt[4] + 1) < $m || (($lt[4] + 1) == $m && $lt[3] < $day));
    $paciente->{edad} = "$e años";
}
fix_hash_utf8($paciente);

# 3. Cargar Médico y Organización Real (utils/org_branding_utils.pl — CERO HARDCODES)
my $medico = utils::org_branding_utils::cargar_datos_medico($consulta->{id_medico}, $session_data->{usuario}, '../');
$medico->{especialidad} = $d->{especialidad} if ($d->{especialidad} // '') =~ /\S/;
fix_hash_utf8($medico);

my ($pac_org_id) = split(/:/, $paciente->{tenant} || '');
my $id_org_real = ($sess_emp && $sess_emp ne '0') ? $sess_emp : ($medico->{id_negocio} || $pac_org_id || $sess_emp);
my $org = utils::org_branding_utils::cargar_branding_org($id_org_real, $sess_suc, '../');
fix_hash_utf8($org);

# 4. Medicamentos Prescritos (soporta llaves nuevas y legacy)
my $medicamentos = [];
if (ref($d->{medicamentos}) eq 'ARRAY' && @{$d->{medicamentos}}) {
    $medicamentos = $d->{medicamentos};
} elsif ($d->{receta_json}) {
    my $rj = ref($d->{receta_json}) eq 'ARRAY' ? $d->{receta_json} : _json_decode_safe($d->{receta_json});
    $medicamentos = $rj if ref($rj) eq 'ARRAY';
} elsif ($d->{medicamentos_json}) {
    my $mj = _json_decode_safe($d->{medicamentos_json});
    $medicamentos = $mj if ref($mj) eq 'ARRAY';
}
fix_array_utf8($medicamentos);

# 5. Signos Vitales, Talla con unidad correcta (cm vs m) e IMC
sub _num_val { my ($v) = @_; return 0 unless defined $v; $v =~ s/[^0-9.]//g; return $v ne '' ? $v + 0 : 0; }
my $peso_raw  = $d->{peso} // '';
my $talla_raw = $d->{talla} // '';
my $peso_num  = _num_val($peso_raw);
my $talla_num = _num_val($talla_raw);
my $talla_unit = ($talla_num > 3) ? 'cm' : 'm';
my $imc_val    = '--';
my $imc_status = '';
if ($peso_num > 0 && $talla_num > 0) {
    my $tm = $talla_num > 3 ? $talla_num / 100 : $talla_num;
    if ($tm > 0) {
        my $calc = $peso_num / ($tm * $tm);
        $imc_val = sprintf('%.1f', $calc);
        $imc_status = $calc < 18.5 ? 'Bajo peso' : $calc < 25.0 ? 'Peso normal' : $calc < 30.0 ? 'Sobrepeso' : 'Obesidad';
    }
}

# 6. Sincronización total con llaves del Wizard (Pasos 1-6)
my $eva_val = $d->{eva_dolor} // $d->{intensidad} // '';
my $es_nkda = (($d->{es_nkda} // '') eq '1') ? 1 : 0;
my $alergias_raw = $d->{alergias} || $paciente->{alergias} || '';
my $tiene_alergias = (!$es_nkda && $alergias_raw =~ /\S/ && $alergias_raw !~ /^(?:negad\w*|ningun\w*|sin alergia.*|nkda|no aplica|n\/a)$/i) ? 1 : 0;

# Diagnósticos secundarios reales (diagnosticos_secundarios_json -> array o string legacy)
my $dx_sec_txt = '';
if ($d->{diagnosticos_secundarios_json}) {
    my $s_arr = ref($d->{diagnosticos_secundarios_json}) eq 'ARRAY'
        ? $d->{diagnosticos_secundarios_json}
        : _json_decode_safe($d->{diagnosticos_secundarios_json});
    if (ref($s_arr) eq 'ARRAY' && @$s_arr) {
        my @lbls;
        for my $sd (@$s_arr) {
            if (ref($sd) eq 'HASH') {
                my $s = join(' ', grep { defined $_ && $_ ne '' } ($sd->{clave} || $sd->{codigo}, $sd->{descripcion} || $sd->{nombre}));
                push @lbls, fix_utf8($s) if $s ne '';
            } elsif (!ref($sd) && $sd =~ /\S/) {
                push @lbls, fix_utf8($sd);
            }
        }
        $dx_sec_txt = join('; ', @lbls);
    }
}
$dx_sec_txt ||= $d->{diagnosticos_secundarios} || '';

# Pronóstico dual real (pronostico_vida + pronostico_funcion o legacy pronostico)
my $pron_vida = $d->{pronostico_vida} || '';
my $pron_func = $d->{pronostico_funcion} || '';
my $pron_txt  = ($pron_vida || $pron_func)
    ? join(' · ', grep { $_ ne '' } ($pron_vida ? "Vida: $pron_vida" : '', $pron_func ? "Función: $pron_func" : ''))
    : ($d->{pronostico} || '');

# Indicaciones higiénico-dietéticas, extras de receta y datos de alarma
my @ind_arr;
push @ind_arr, $d->{indicaciones_higienico}    if ($d->{indicaciones_higienico} // '') =~ /\S/;
push @ind_arr, $d->{receta_indicaciones_extra} if ($d->{receta_indicaciones_extra} // '') =~ /\S/;
push @ind_arr, $d->{receta_indicaciones}       if !@ind_arr && ($d->{receta_indicaciones} // '') =~ /\S/;
my $indicaciones_txt = join("\n", @ind_arr);
my $datos_alarma_txt = $d->{datos_alarma} || '';

# Exploración cefalocaudal (6 regiones) y Especialidad (soap.objective.especialidad_data)
my $cefa = _json_decode_safe($d->{exploracion_cefalocaudal_json} || '') || {};
$cefa = {} unless ref($cefa) eq 'HASH';
fix_hash_utf8($cefa);
my %cefa_labels = (
    cabeza_cuello => 'Cabeza y Cuello',
    torax         => 'Tórax y Cardiorrespiratorio',
    abdomen       => 'Abdomen y Pelvis',
    extremidades  => 'Extremidades',
    neurologico   => 'Sistema Neurológico',
    piel_anexos   => 'Piel y Anexos'
);
my @cefa_items;
for my $k (qw(cabeza_cuello torax abdomen extremidades neurologico piel_anexos)) {
    if (($cefa->{$k} // '') =~ /\S/) {
        push @cefa_items, { label => $cefa_labels{$k}, val => $cefa->{$k} };
    }
}

my $esp_data = (ref($d->{soap}) eq 'HASH' && ref($d->{soap}{objective}) eq 'HASH' && ref($d->{soap}{objective}{especialidad_data}) eq 'HASH')
    ? $d->{soap}{objective}{especialidad_data}
    : (_json_decode_safe($d->{especialidad_data_json} || '') || {});
$esp_data = {} unless ref($esp_data) eq 'HASH';
fix_hash_utf8($esp_data);

my $esp_notas_html = '';
for my $ek (sort keys %$esp_data) {
    next if $ek =~ /^odonto_/i;
    my $ev = $esp_data->{$ek};
    next if ref($ev) || !defined $ev || $ev !~ /\S/;
    my $lbl = $ek; $lbl =~ s/_/ /g; $lbl = ucfirst($lbl);
    $esp_notas_html .= '<div><strong>' . esc($lbl) . ':</strong> ' . esc($ev) . '</div>';
}

# Acuerdos Paso 4 y Práctica Médica
my @acuerdos;
push @acuerdos, 'Diagnóstico y abordaje explicados' if ($d->{com_explicacion} // '') eq '1';
push @acuerdos, 'Riesgos informados'                if ($d->{com_riesgos} // '') eq '1';
push @acuerdos, 'Dudas resueltas y comprensión confirmada' if ($d->{com_dudas} // '') eq '1';
my $acuerdos_txt = @acuerdos ? join(' · ', @acuerdos) : '';
my $com_obs_txt  = $d->{com_observaciones} || '';

# Cumplimiento NOM-004 reactivo
my $compliance_score = 0;
$compliance_score += 15 if (($d->{motivo} // '') =~ /\S/ || ($d->{evolucion} // '') =~ /\S/);
$compliance_score += 15 if (($d->{ta} // '') =~ /\S/ || ($d->{temp} // '') =~ /\S/ || ($d->{fc} // '') =~ /\S/);
$compliance_score += 15 if (($d->{exploracion_hallazgos} // '') =~ /\S/ || @cefa_items || ($d->{inspeccion_general} // '') =~ /\S/);
$compliance_score += 20 if (($d->{diagnostico_principal} // '') =~ /\S/ || ($d->{clave_diagnostico_cie10} // '') =~ /\S/);
$compliance_score += 15 if (($d->{plan_tratamiento} // '') =~ /\S/ || @$medicamentos);
$compliance_score += 10 if ($paciente->{curp} ne '' || $paciente->{id} ne '');
$compliance_score += 10 if ($medico->{cedula_prof} ne '');
$compliance_score = 100 if $compliance_score > 100;

# Hash real NOM-151 + URL pública QR ospulso.com
my $anio_actual = (localtime())[5] + 1900;
my $cadena_original = "||NOM-024|$anio_actual|$consulta->{id_consulta}|" . ($paciente->{curp} || "EXP-$paciente->{id}") . "|" . ($medico->{cedula_prof} || $medico->{id}) . "|$consulta->{fecha}||";
my $hash_real = ($d->{hash_nom151} && $d->{hash_nom151} =~ /^[A-Fa-f0-9]{16,64}$/)
    ? uc($d->{hash_nom151})
    : uc(sha256_hex(encode_utf8($cadena_original)));
my $qr_public_url = utils::org_branding_utils::construir_url_qr_publico('NOTA_SOAP', $consulta->{id_consulta}, $paciente->{id}, $hash_real);
my $qr_enc = $qr_public_url;
$qr_enc =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
my $qr_img_src = "https://api.qrserver.com/v1/create-qr-code/?size=74x74&data=$qr_enc";

# Escapes de cabecera y metadatos
my $org_nom_e   = esc($org->{nombre_negocio});
my $org_razon_e = esc($org->{razon_social});
my $org_rfc_e   = esc($org->{rfc});
my $org_clues_e = esc($org->{clues});
my $org_dom_e   = esc($org->{domicilio});
my $org_tel_e   = esc($org->{telefono});
my $org_mail_e  = esc($org->{email});
my $org_logo_e  = esc($org->{logo_url});

my @org_reg_parts;
push @org_reg_parts, $org_razon_e if $org_razon_e ne '' && lc($org_razon_e) ne lc($org_nom_e);
push @org_reg_parts, "CLUES: <strong>$org_clues_e</strong>" if $org_clues_e ne '';
push @org_reg_parts, "RFC: <strong>$org_rfc_e</strong>" if $org_rfc_e ne '';
my $org_reg_line = join(' &bull; ', @org_reg_parts) || esc($org->{tipo_organizacion});

my @org_contact_parts;
push @org_contact_parts, $org_dom_e if $org_dom_e ne '';
push @org_contact_parts, "Tel: $org_tel_e" if $org_tel_e ne '';
push @org_contact_parts, $org_mail_e if $org_mail_e ne '';
my $org_contact_line = join(' &bull; ', @org_contact_parts);

my $pac_nom_e  = esc($paciente->{nombre});
my $pac_id_e   = esc($paciente->{id});
my $pac_curp_e = esc($paciente->{curp} || 'Sin registro');
my $pac_edad_e = esc($paciente->{edad} || 'Sin registro');
my $pac_sexo_e = esc($paciente->{sexo} || 'Sin registro');
my $pac_ts_e   = esc($paciente->{ts} || 'N/D');
my $pac_tel_e  = esc($paciente->{telefono});

my $med_nom_e  = esc($medico->{nombre_con_titulo});
my $med_esp_e  = esc($medico->{especialidad});
my $med_ced_e  = esc($medico->{cedula_prof} || 'Pendiente de registro');
my $med_cons_e = esc($medico->{consultorio} || $org->{tipo_organizacion});

my $folio_e    = esc($consulta->{id_consulta});
my $fecha_e    = esc($consulta->{fecha});
my $ret_e      = esc($ret_saneado);
my $ret_lbl_e  = esc($ret_label);
my $hash_e     = esc($hash_real);
my $cad_e      = esc($cadena_original);
my $qr_u_e     = esc($qr_public_url);
my $meds_cnt   = scalar @$medicamentos;

my $cefa_bento_html = '';
if (@cefa_items) {
    $cefa_bento_html = '<div class="row g-2 mb-2">';
    for my $ci (@cefa_items) {
        $cefa_bento_html .= '<div class="col-sm-6"><div class="p-2 rounded border bg-light small"><strong>' . esc($ci->{label}) . ':</strong> ' . esc($ci->{val}) . '</div></div>';
    }
    $cefa_bento_html .= '</div>';
}

my $rx_bento_rows = '';
my $rx_sheet_rows = '';
if (@$medicamentos) {
    my $i = 1;
    for my $med (@$medicamentos) {
        my $gen = esc($med->{generico} || $med->{farmaco} || 'Fármaco');
        my $com = esc($med->{comercial} || $med->{presentacion} || '');
        my $frm = esc($med->{forma} || '');
        my $cnc = esc($med->{concentracion} || $med->{dosis} || '--');
        my $pos = esc($med->{posologia} || $med->{frecuencia} || '--');
        my $dur = esc($med->{duracion} || '--');
        my $via = esc($med->{via} || 'Oral');
        $rx_bento_rows .= qq{<tr><td class="fw-bold text-muted">$i</td><td class="fw-bold text-dark">$gen</td><td>$com $frm</td><td><span class="badge bg-light text-dark border">$cnc</span></td><td>$pos</td><td>$dur</td><td><span class="badge bg-info bg-opacity-10 text-dark">$via</span></td></tr>};
        $rx_sheet_rows .= qq{<tr><td class="fw-bold text-muted">$i</td><td class="fw-bold text-dark">$gen</td><td>$com $frm</td><td>$cnc</td><td><strong>$pos</strong></td><td>$dur</td><td>$via</td></tr>};
        $i++;
    }
} else {
    $rx_bento_rows = qq{<tr><td colspan="7" class="text-center text-muted py-3">Sin prescripción farmacológica en esta consulta.</td></tr>};
    $rx_sheet_rows = qq{<tr><td colspan="7" class="text-center text-muted py-2">Sin prescripción farmacológica registrada.</td></tr>};
}

my $pac_mail_e   = esc($paciente->{email});
my $ultimo_dest  = utils::mail_utils::buscar_ultimo_destinatario($paciente->{id}, $consulta->{id_consulta}, 'Nota');
my $ultimo_dest_e = esc($ultimo_dest);

# ACCIÓN POST: ENVÍO WYSIWYG DE NOTA MÉDICA POR CORREO CON PDF ADJUNTO (MIME::Lite vía utils/mail_utils.pl)
if ($accion eq 'send_email') {
    my $para    = $q->param('para') || $paciente->{email} || '';
    my $asunto  = $q->param('asunto') || "Nota Médica SOAP - Folio $consulta->{id_consulta} | $org->{nombre_negocio}";
    my $pdf_b64 = $q->param('pdf_base64') || '';
    my $pdf_fn  = $q->param('pdf_filename') || "Nota_Medica_$consulta->{id_consulta}.pdf";

    my $dx_mail_e   = esc($d->{diagnostico_principal} || 'Sin diagnóstico registrado');
    my $mot_mail_e  = esc($d->{motivo} || 'Sin registro');
    my $plan_mail_e = esc($d->{plan_tratamiento} || 'Sin registro');
    my $ind_mail_e  = esc($indicaciones_txt || 'Sin indicaciones adicionales');
    my $meds_mail_html = '';
    if (@$medicamentos) {
        my $mi = 1;
        for my $med (@$medicamentos) {
            my $g = esc($med->{generico} || $med->{farmaco} || 'Fármaco');
            my $c = esc($med->{concentracion} || $med->{dosis} || '');
            my $p = esc($med->{posologia} || $med->{frecuencia} || '');
            $meds_mail_html .= qq{<tr><td style="padding:6px 8px;border-bottom:1px solid #e2e8f0;font-weight:700;color:#0A2A66;">$mi. $g $c</td><td style="padding:6px 8px;border-bottom:1px solid #e2e8f0;color:#0F172A;">$p</td></tr>};
            $mi++;
        }
    }

    my $cuerpo_html = qq{<!DOCTYPE html>
<html lang="es-MX">
<head><meta charset="UTF-8"><title>Nota Médica SOAP - $folio_e</title></head>
<body style="margin:0;padding:24px 12px;background:#EEF2F7;font-family:'Segoe UI',Arial,Helvetica,sans-serif;color:#0F172A;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
    <tr><td align="center">
      <table role="presentation" width="600" cellspacing="0" cellpadding="0" border="0" style="max-width:600px;width:100%;background:#FFFFFF;border-radius:16px;border:1px solid #E2E8F0;overflow:hidden;">
        <tr>
          <td style="background:#0A2A66;padding:20px 24px;color:#FFFFFF;">
            <div style="font-size:18px;font-weight:800;">$org_nom_e</div>
            <div style="font-size:12px;color:#CBD5E1;margin-top:3px;">Nota Médica Oficial SOAP (NOM-004-SSA3-2012) &bull; Folio: <strong>$folio_e</strong></div>
          </td>
        </tr>
        <tr>
          <td style="padding:20px 24px;font-size:13px;line-height:1.55;">
            <table width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:14px;">
              <tr><td style="padding:3px 0;color:#64748B;">Paciente:</td><td style="padding:3px 0;font-weight:700;text-align:right;">$pac_nom_e (EXP-$pac_id_e)</td></tr>
              <tr><td style="padding:3px 0;color:#64748B;">Médico Tratante:</td><td style="padding:3px 0;font-weight:700;text-align:right;">$med_nom_e &bull; Céd. $med_ced_e</td></tr>
              <tr><td style="padding:3px 0;color:#64748B;">Fecha de Atención:</td><td style="padding:3px 0;font-weight:700;text-align:right;">$fecha_e</td></tr>
            </table>
            <div style="background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;margin-bottom:12px;">
              <div><strong>Motivo de Consulta:</strong> $mot_mail_e</div>
              <div style="margin-top:6px;"><strong>Diagnóstico Principal:</strong> $dx_mail_e</div>
              <div style="margin-top:6px;"><strong>Plan Terapéutico:</strong> $plan_mail_e</div>
              <div style="margin-top:6px;"><strong>Indicaciones:</strong> $ind_mail_e</div>
            </div>
            @{[$meds_mail_html ne '' ? qq{<table width="100%" cellspacing="0" cellpadding="0" border="0" style="border-collapse:collapse;border:1px solid #E2E8F0;margin-bottom:14px;"><thead><tr style="background:#F1F5F9;font-size:11px;text-transform:uppercase;color:#475569;"><th style="padding:7px 8px;text-align:left;">Medicamento</th><th style="padding:7px 8px;text-align:left;">Posología</th></tr></thead><tbody>$meds_mail_html</tbody></table>} : '']}
            <table width="100%" cellspacing="0" cellpadding="0" border="0" style="border:1px solid #E2E8F0;border-radius:10px;padding:10px 12px;">
              <tr>
                <td style="vertical-align:middle;padding-right:10px;">
                  <div style="font-size:12px;font-weight:800;color:#0A2A66;">Constancia Digital NOM-024 / NOM-151</div>
                  <div style="font-size:11px;color:#64748B;margin:3px 0 8px 0;">Se adjunta su Nota Médica completa en formato PDF Hoja Carta idéntica a la vista oficial.</div>
                  <a href="$qr_u_e" style="display:inline-block;background:#0A2A66;color:#FFFFFF;text-decoration:none;font-size:11px;font-weight:700;padding:6px 14px;border-radius:999px;">Verificar autenticidad en ospulso.com</a>
                </td>
                <td width="64" align="right"><img src="$qr_img_src" width="60" height="60" alt="QR" style="display:block;border-radius:6px;border:1px solid #E2E8F0;"></td>
              </tr>
            </table>
          </td>
        </tr>
        <tr>
          <td style="background:#F8FAFC;border-top:1px solid #E2E8F0;padding:12px 20px;text-align:center;font-size:11px;color:#64748B;">
            Nota clínica emitida por <strong style="color:#0F172A;">$org_nom_e</strong> conforme a la NOM-004-SSA3-2012.
          </td>
        </tr>
      </table>
    </td></tr>
  </table>
</body>
</html>};

    my $cuerpo_txt = "Nota Médica SOAP - Folio $consulta->{id_consulta}\n"
        . "Organización: $org->{nombre_negocio}\n"
        . "Paciente: $paciente->{nombre}\n"
        . "Médico: $medico->{nombre_con_titulo} (Céd. " . ($medico->{cedula_prof} || 'Registrada') . ")\n"
        . "Fecha: $consulta->{fecha}\n"
        . "Verificar en ospulso.com:\n$qr_public_url\n";

    my $res_mail = utils::mail_utils::enviar_correo_documento(
        to           => $para,
        reply_to     => ($org->{email} || ''),
        subject      => $asunto,
        html_body    => $cuerpo_html,
        text_body    => $cuerpo_txt,
        pdf_base64   => $pdf_b64,
        pdf_filename => $pdf_fn,
        id_paciente  => ($paciente->{id} || '0'),
        resumen_log  => "Nota Médica Folio $consulta->{id_consulta}",
    );

    print $q->header(-type => 'application/json', -charset => 'UTF-8');
    print JSON::PP->new->utf8(0)->encode($res_mail);
    exit;
}

my $pill_email_nota_html = utils::mail_utils::render_pill_correo_tier2(
    $ultimo_dest,
    $paciente->{email},
    'abrirModalCorreoNota()',
    'pill-email-nota',
    'pill-email-nota-texto'
);

print $q->header(-type => 'text/html', -charset => 'UTF-8');
print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Nota Médica SOAP - Folio $folio_e | $org_nom_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link rel="icon" type="image/png" sizes="32x32" href="../favicon/favicon-32x32.png">
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght\@500;600;700;800&family=Plus+Jakarta+Sans:wght\@300;400;500;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/nota_clinica_soap_multipage.css?v=$^T">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <script src="https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js" defer></script>
    <script src="https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js" defer></script>
    <script src="../js/doc_wysiwyg_pdf.js?v=$^T" defer></script>
</head>
<body class="doc-viewer-body">

    <!-- CABECERA TWO-TIER UNIFICADA (.no-print) -->
    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$ret_e" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>$ret_lbl_e</span></a>
                <div class="doc-t1-identity">
                    <div class="doc-t1-title-row">
                        <i class="bi bi-file-earmark-medical-fill" style="color:#00C0B5;"></i>
                        <h1 class="doc-t1-title">Nota Médica SOAP</h1>
                        <span class="doc-t1-folio">$folio_e</span>
                    </div>
                    <div class="doc-t1-sub">$pac_nom_e &bull; EXP-$pac_id_e &bull; $org_nom_e</div>
                </div>
            </div>

            <div class="doc-t1-actions">
                <button type="button" id="btnDescargarPdfNota" class="doc-btn-t1 doc-btn-t1-secondary" onclick="descargarPdfNota()">
                    <i class="bi bi-file-earmark-pdf-fill"></i><span>Descargar PDF</span>
                </button>
                <button type="button" class="doc-btn-t1 doc-btn-t1-primary" onclick="ejecutarImpresion()">
                    <i class="bi bi-printer-fill"></i><span>Imprimir / PDF</span>
                </button>
            </div>
        </div>

        <div class="doc-mt-tier2">
            <div class="doc-t2-pills">
                <span class="doc-meta-pill is-norm"><i class="bi bi-shield-check"></i> NOM-004: $compliance_score%</span>
                <span class="doc-meta-pill"><i class="bi bi-calendar3"></i> $fecha_e</span>
                $pill_email_nota_html
            </div>

            <div class="doc-t2-controls">
                <div class="doc-mode-switch" role="group" aria-label="Modo de visualización">
                    <button type="button" id="btn-mode-bento" class="doc-mode-btn active" onclick="setMasterView('bento')">
                        <i class="bi bi-grid-1x2-fill"></i> Dashboard Bento
                    </button>
                    <button type="button" id="btn-mode-wysiwyg" class="doc-mode-btn" onclick="setMasterView('wysiwyg')">
                        <i class="bi bi-file-earmark-medical-fill"></i> Vista Previa Carta (2 Págs)
                    </button>
                </div>
                <button type="button" id="btn-wa-nota" class="doc-btn-t2-wa" onclick="compartirWhatsApp()">
                    <i class="bi bi-whatsapp"></i><span>Enviar por WhatsApp</span>
                </button>
            </div>
        </div>
    </header>

    <!-- ================================================================= -->
    <!-- 1. VISTA DASHBOARD BENTO (Pantalla Interactiva)                   -->
    <!-- ================================================================= -->
    <div id="view-bento-container" class="bento-wrapper">
HTML

if ($tiene_alergias) {
    my $al_e = esc($alergias_raw);
    print <<HTML;
        <div class="critical-allergy-banner shadow-sm">
            <i class="bi bi-exclamation-octagon-fill fs-4 flex-shrink-0"></i>
            <div>
                <strong class="d-block text-uppercase fw-bold">Alerta Médica de Alergias Registradas</strong>
                <span>El paciente presenta alergia documentada a: <strong>$al_e</strong>.</span>
            </div>
        </div>
HTML
}

print <<HTML;
        <div class="row g-3 mb-3">
            <div class="col-lg-8">
                <div class="bento-card-pro">
                    <div class="d-flex flex-wrap align-items-center justify-content-between mb-3 border-bottom pb-2 gap-2">
                        <div class="d-flex align-items-center gap-3">
                            <img src="$org_logo_e" alt="$org_nom_e" class="rounded" style="max-height:46px;max-width:120px;object-fit:contain;" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                            <div>
                                <h5 class="mb-0 fw-bold text-dark">$org_nom_e</h5>
                                <span class="text-muted small">$org_reg_line</span>
                            </div>
                        </div>
                        <div class="text-end">
                            <span class="badge bg-success bg-opacity-10 text-success border border-success border-opacity-25 px-2 py-1 fw-bold">
                                <i class="bi bi-shield-check me-1"></i> NOM-004: $compliance_score%
                            </span>
                            <div class="text-muted small mt-1">Fecha: $fecha_e</div>
                        </div>
                    </div>

                    <div class="row g-3">
                        <div class="col-sm-6 col-md-3">
                            <div class="data-label-bento">Paciente</div>
                            <div class="data-val-bento fw-bold text-primary">$pac_nom_e</div>
                        </div>
                        <div class="col-sm-6 col-md-3">
                            <div class="data-label-bento">Expediente / CURP</div>
                            <div class="data-val-bento">EXP-$pac_id_e<br><small class="text-muted font-monospace">$pac_curp_e</small></div>
                        </div>
                        <div class="col-sm-6 col-md-3">
                            <div class="data-label-bento">Edad / Sexo / Sangre</div>
                            <div class="data-val-bento">$pac_edad_e &middot; $pac_sexo_e<br><span class="badge bg-danger bg-opacity-10 text-danger border border-danger border-opacity-25">$pac_ts_e</span></div>
                        </div>
                        <div class="col-sm-6 col-md-3">
                            <div class="data-label-bento">Médico Tratante</div>
                            <div class="data-val-bento fw-bold">$med_nom_e<br><small class="text-muted">$med_esp_e &middot; Céd. $med_ced_e</small></div>
                        </div>
                    </div>
                </div>
            </div>

            <div class="col-lg-4">
                <div class="bento-card-pro bg-light border-0">
                    <div class="bento-header-badge"><i class="bi bi-patch-check-fill"></i> Integridad Digital NOM-151</div>
                    <div class="bento-title-main" style="font-size:1rem;">
                        <span>Sello Criptográfico</span>
                        <i class="bi bi-qr-code fs-4" style="color:#00847D;"></i>
                    </div>
                    <div class="p-2 bg-white rounded border mb-3">
                        <div class="text-muted" style="font-size:0.68rem;font-family:'JetBrains Mono',monospace;word-break:break-all;">
                            SHA256: $hash_e
                        </div>
                    </div>
                    <div class="d-grid">
                        <button type="button" class="btn btn-sm btn-outline-dark fw-bold rounded-pill" onclick="setMasterView('wysiwyg')">
                            <i class="bi bi-eye-fill me-1"></i> Abrir Vista Previa Hoja Carta (2 Págs)
                        </button>
                    </div>
                </div>
            </div>
        </div>

        <!-- Signos Vitales -->
        <div class="row g-3 mb-3">
            <div class="col-12">
                <div class="bento-card-pro">
                    <div class="bento-title-main">
                        <span><i class="bi bi-heart-pulse-fill text-danger me-2"></i>Signos Vitales y Somatometría</span>
                        <span class="text-muted small fw-normal">Triage de Consulta</span>
                    </div>
                    <div class="vital-box-grid">
                        <div class="vital-tile"><div class="vital-tile-val">@{[val_or_dash($d->{ta}, '--')]}</div><div class="vital-tile-lbl">T. Arterial (mmHg)</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[val_or_dash($d->{fc}, '--')]}</div><div class="vital-tile-lbl">F. Cardíaca (lpm)</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[val_or_dash($d->{fr}, '--')]}</div><div class="vital-tile-lbl">F. Resp (rpm)</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[($d->{temp} // '') ne '' ? esc($d->{temp}) . '°C' : '--']}</div><div class="vital-tile-lbl">Temperatura</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[($d->{spo2} // '') ne '' ? esc($d->{spo2}) . '%' : '--']}</div><div class="vital-tile-lbl">SpO2</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[val_or_dash($d->{glucosa}, '--')]}</div><div class="vital-tile-lbl">Glucosa (mg/dL)</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[$peso_raw ne '' ? esc($peso_raw) . ' kg' : '--']}</div><div class="vital-tile-lbl">Peso</div></div>
                        <div class="vital-tile"><div class="vital-tile-val">@{[$talla_raw ne '' ? esc($talla_raw) . " $talla_unit" : '--']}</div><div class="vital-tile-lbl">Estatura</div></div>
                        <div class="vital-tile"><div class="vital-tile-val" style="color:#00847D;">$imc_val</div><div class="vital-tile-lbl fw-bold">IMC@{[$imc_status ne '' ? " ($imc_status)" : '']}</div></div>
                    </div>
                </div>
            </div>
        </div>

        <!-- SOAP Grid -->
        <div class="row g-3 mb-3">
            <div class="col-md-6">
                <div class="bento-card-pro">
                    <div class="bento-title-main text-primary">
                        <span><i class="bi bi-1-circle-fill me-2"></i>Subjetivo (S)</span>
                        <span class="badge bg-primary bg-opacity-10 text-primary">Motivo &amp; Anamnesis</span>
                    </div>
                    <div class="data-label-bento">Motivo de Consulta</div>
                    <div class="data-val-bento">@{[val_or_dash($d->{motivo})]}</div>
                    <div class="data-label-bento">Evolución y Padecimiento Actual</div>
                    <div class="data-val-bento">@{[val_or_dash($d->{evolucion})]}@{[($d->{inicio_sintomas} // '') ne '' ? ' <span class="text-muted small">(Inicio: ' . esc($d->{inicio_sintomas}) . ')</span>' : '']}</div>
                    <div class="data-label-bento">Escala EVA del Dolor</div>
                    <div class="data-val-bento"><span class="badge bg-warning text-dark fw-bold px-2 py-1">@{[$eva_val ne '' ? esc($eva_val) . ' / 10' : 'Sin registro']}</span></div>
                    <div class="data-label-bento">Antecedentes &amp; Alergias</div>
                    <div class="small text-muted">
                        &bull; <strong>Alergias:</strong> @{[$tiene_alergias ? esc($alergias_raw) : 'Sin alergias conocidas (NKDA)']}<br>
                        &bull; <strong>Patológicos:</strong> @{[val_or_dash($d->{antecedentes_patologicos}, 'No registrados')]}<br>
                        @{[($d->{antecedentes_heredofamiliares} // '') ne '' ? '&bull; <strong>Heredofamiliares:</strong> ' . esc($d->{antecedentes_heredofamiliares}) . '<br>' : '']}
                        @{[($d->{antecedentes_no_patologicos} // '') ne '' ? '&bull; <strong>No Patológicos:</strong> ' . esc($d->{antecedentes_no_patologicos}) : '']}
                    </div>
                </div>
            </div>

            <div class="col-md-6">
                <div class="bento-card-pro">
                    <div class="bento-title-main text-success">
                        <span><i class="bi bi-2-circle-fill me-2"></i>Objetivo (O)</span>
                        <span class="badge bg-success bg-opacity-10 text-success">Exploración Física</span>
                    </div>
                    @{[($d->{inspeccion_general} // '') ne '' ? '<div class="data-label-bento">Habitus Exterior / Inspección General</div><div class="data-val-bento">' . esc($d->{inspeccion_general}) . '</div>' : '']}
                    $cefa_bento_html
                    <div class="data-label-bento">Hallazgos de Exploración Física</div>
                    <div class="data-val-bento">@{[val_or_dash($d->{exploracion_hallazgos})]}</div>
                    @{[$esp_notas_html ne '' ? '<div class="data-label-bento">Especialidad (' . $med_esp_e . ')</div><div class="small mb-2">' . $esp_notas_html . '</div>' : '']}
                    <div class="data-label-bento">Estudios de Laboratorio / Gabinete</div>
                    <div class="data-val-bento small">
                        <strong>Laboratorio:</strong> @{[val_or_dash($d->{laboratorios_solicitados}, 'No solicitados')]}<br>
                        <strong>Gabinete:</strong> @{[val_or_dash($d->{gabinete_solicitados}, 'No solicitados')]}<br>
                        <strong>Resultados previos:</strong> @{[val_or_dash($d->{resultados_estudios}, 'Sin registro')]}
                    </div>
                </div>
            </div>

            <div class="col-md-6">
                <div class="bento-card-pro">
                    <div class="bento-title-main text-danger">
                        <span><i class="bi bi-3-circle-fill me-2"></i>Análisis (A)</span>
                        <span class="badge bg-danger bg-opacity-10 text-danger">Diagnóstico CIE-10</span>
                    </div>
                    <div class="data-label-bento">Diagnóstico Principal</div>
                    <div class="data-val-bento fw-bold text-dark fs-6">
                        @{[($d->{clave_diagnostico_cie10} // '') ne '' ? '<span class="badge bg-danger me-1">' . esc($d->{clave_diagnostico_cie10}) . '</span>' : '']}
                        @{[val_or_dash($d->{diagnostico_principal}, 'Sin diagnóstico registrado')]}
                    </div>
                    <div class="data-label-bento">Diagnósticos Secundarios</div>
                    <div class="data-val-bento">@{[val_or_dash($dx_sec_txt, 'Ninguno registrado')]}</div>
                    <div class="data-label-bento">Impresión Clínica, Severidad &amp; Pronóstico</div>
                    <div class="data-val-bento">
                        @{[val_or_dash($d->{impresion_clinica})]}<br>
                        <small class="text-muted"><strong>Severidad:</strong> @{[val_or_dash($d->{severidad}, 'No especificada')]} &bull; <strong>Pronóstico:</strong> @{[val_or_dash($pron_txt, 'No especificado')]}</small>
                    </div>
                </div>
            </div>

            <div class="col-md-6">
                <div class="bento-card-pro">
                    <div class="bento-title-main text-info">
                        <span><i class="bi bi-4-circle-fill me-2"></i>Plan y Acuerdos (P)</span>
                        <span class="badge bg-info bg-opacity-10 text-dark">Terapéutica</span>
                    </div>
                    <div class="data-label-bento">Plan Terapéutico General</div>
                    <div class="data-val-bento">@{[val_or_dash($d->{plan_tratamiento})]}</div>
                    <div class="data-label-bento">Indicaciones Higiénico-Dietéticas</div>
                    <div class="data-val-bento">@{[val_or_dash($indicaciones_txt, 'Sin indicaciones adicionales')]}</div>
                    @{[$datos_alarma_txt ne '' ? '<div class="data-label-bento text-danger">Datos de Alarma</div><div class="data-val-bento text-danger small">' . esc($datos_alarma_txt) . '</div>' : '']}
                    @{[$acuerdos_txt ne '' || $com_obs_txt ne '' ? '<div class="data-label-bento">Acuerdos Médico-Paciente (NOM-004)</div><div class="small text-muted">' . esc($acuerdos_txt) . ($com_obs_txt ne '' ? '<br>' . esc($com_obs_txt) : '') . '</div>' : '']}
                </div>
            </div>
        </div>

        <!-- Prescripción Farmacológica -->
        <div class="row g-3 mb-3">
            <div class="col-12">
                <div class="bento-card-pro">
                    <div class="bento-title-main">
                        <span><i class="bi bi-prescription2 me-2" style="color:#00847D;"></i>Prescripción Farmacológica ($meds_cnt)</span>
                        <span class="badge bg-dark">COFEPRIS · NOM-024</span>
                    </div>
                    <div class="table-responsive">
                        <table class="table table-hover align-middle mb-0" style="font-size:0.86rem;">
                            <thead class="table-light">
                                <tr class="text-uppercase" style="font-size:0.74rem;">
                                    <th>#</th><th>Genérico</th><th>Comercial / Forma</th><th>Concentración</th><th>Posología</th><th>Duración</th><th>Vía</th>
                                </tr>
                            </thead>
                            <tbody>$rx_bento_rows</tbody>
                        </table>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <!-- ================================================================= -->
    <!-- 2. VISTA HOJA CARTA (WYSIWYG MULTI-PÁGINA NOM-004 / NOM-024)       -->
    <!-- ================================================================= -->
    <div id="view-wysiwyg-container">
        <div class="pdf-multipage-toolbar no-print">
            <div class="d-flex flex-wrap align-items-center justify-content-between gap-2">
                <div class="d-flex align-items-center gap-2">
                    <button type="button" class="btn btn-sm btn-outline-light rounded-pill px-3" onclick="setMasterView('bento')">
                        <i class="bi bi-arrow-left"></i> Volver al Dashboard
                    </button>
                    <span class="text-white-50 small d-none d-md-inline">Exp: EXP-$pac_id_e &bull; <strong class="text-white">$pac_nom_e</strong> &bull; $med_nom_e</span>
                </div>
                <div class="d-flex align-items-center gap-2">
                    <div class="btn-group btn-group-sm" role="group">
                        <button type="button" class="btn btn-outline-light active" id="btn-view-continuous" onclick="setDocViewerMode('continuous')">Continua</button>
                        <button type="button" class="btn btn-outline-light" id="btn-view-paginated" onclick="setDocViewerMode('paginated')">Por Página</button>
                    </div>
                    <div class="d-flex align-items-center gap-1 bg-dark bg-opacity-75 px-2 py-1 rounded border border-secondary border-opacity-50">
                        <button type="button" class="btn btn-sm btn-dark p-0 px-1 text-white" onclick="navDocPage(-1)"><i class="bi bi-chevron-left"></i></button>
                        <span id="doc-page-counter" class="text-white small px-1 fw-bold">Págs 1 y 2</span>
                        <button type="button" class="btn btn-sm btn-dark p-0 px-1 text-white" onclick="navDocPage(1)"><i class="bi bi-chevron-right"></i></button>
                    </div>
                    <select id="doc-zoom-select" class="form-select form-select-sm bg-dark text-white border-secondary" style="width:auto;" onchange="setDocViewerZoom(this.value)">
                        <option value="0.75">75%</option>
                        <option value="1.0" selected>100%</option>
                        <option value="1.25">125%</option>
                    </select>
                </div>
            </div>
        </div>

        <div class="pdf-sheets-scroll-area">
            <div id="doc-sheets-canvas" class="pdf-sheets-container mode-continuous zoom-100">

                <!-- HOJA 1 -->
                <div class="clinical-sheet page-1" id="doc-clinical-sheet-1">
                    <div class="sheet-header">
                        <div class="sheet-header-grid">
                            <div class="sheet-logo-zone">
                                <img src="$org_logo_e" alt="$org_nom_e" class="sheet-logo-img" width="44" height="44" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                            </div>
                            <div class="sheet-org-info">
                                <h1 class="sheet-org-title">$org_nom_e</h1>
                                <div class="sheet-org-subtitle">$org_reg_line</div>
                                <div class="sheet-org-meta">$org_contact_line</div>
                            </div>
                            <div class="sheet-folio-zone">
                                <div class="sheet-doc-badge">NOM-004-SSA3-2012</div>
                                <div class="sheet-folio-title">NOTA MÉDICA SOAP</div>
                                <div class="sheet-folio-num">FOLIO: $folio_e</div>
                                <div class="sheet-folio-date">Fecha: $fecha_e</div>
                            </div>
                        </div>
                    </div>

                    <div class="sheet-meta-box">
                        <div class="row g-2">
                            <div class="col-8"><div class="sheet-label-xs">Paciente</div><div class="sheet-val-sm fw-bold text-dark">$pac_nom_e</div></div>
                            <div class="col-4"><div class="sheet-label-xs">Expediente</div><div class="sheet-val-sm fw-bold">EXP-$pac_id_e</div></div>
                            <div class="col-4"><div class="sheet-label-xs">CURP</div><div class="sheet-val-xs font-mono">$pac_curp_e</div></div>
                            <div class="col-2"><div class="sheet-label-xs">Edad</div><div class="sheet-val-xs">$pac_edad_e</div></div>
                            <div class="col-2"><div class="sheet-label-xs">Sexo</div><div class="sheet-val-xs">$pac_sexo_e</div></div>
                            <div class="col-2"><div class="sheet-label-xs">Sangre</div><div class="sheet-val-xs fw-bold text-danger">$pac_ts_e</div></div>
                            <div class="col-2"><div class="sheet-label-xs">Consulta</div><div class="sheet-val-xs">@{[val_or_dash($d->{tipo_consulta}, 'General')]}</div></div>
                            <div class="col-12 mt-1 pt-1 border-top border-light-subtle">
                                <div class="d-flex align-items-center justify-content-between">
                                    <div><span class="sheet-label-xs me-2">Médico:</span><strong class="sheet-val-sm text-dark">$med_nom_e</strong> <span class="text-muted small">($med_esp_e &middot; Céd. <strong>$med_ced_e</strong>)</span></div>
                                    <div class="text-muted small">$med_cons_e</div>
                                </div>
                            </div>
                        </div>
                    </div>
HTML

if ($tiene_alergias) {
    my $al_e = esc($alergias_raw);
    print qq{<div class="alert-box-critical"><i class="bi bi-exclamation-triangle-fill me-1"></i><strong>ALERGIAS REPORTADAS:</strong> $al_e</div>};
}

print <<HTML;
                    <div class="sheet-section-title"><i class="bi bi-heart-pulse text-teal"></i> Signos Vitales y Somatometría</div>
                    <div class="sheet-vitals-grid">
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">T. Arterial</div><div class="sheet-vital-num">@{[val_or_dash($d->{ta}, '--')]}</div><div class="sheet-vital-unit">mmHg</div></div>
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">F. Cardíaca</div><div class="sheet-vital-num">@{[val_or_dash($d->{fc}, '--')]}</div><div class="sheet-vital-unit">lpm</div></div>
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">F. Resp</div><div class="sheet-vital-num">@{[val_or_dash($d->{fr}, '--')]}</div><div class="sheet-vital-unit">rpm</div></div>
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">Temp</div><div class="sheet-vital-num">@{[val_or_dash($d->{temp}, '--')]}</div><div class="sheet-vital-unit">°C</div></div>
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">SpO2</div><div class="sheet-vital-num">@{[val_or_dash($d->{spo2}, '--')]}</div><div class="sheet-vital-unit">%</div></div>
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">Glucosa</div><div class="sheet-vital-num">@{[val_or_dash($d->{glucosa}, '--')]}</div><div class="sheet-vital-unit">mg/dL</div></div>
                        <div class="sheet-vital-cell"><div class="sheet-vital-lbl">Peso / Talla</div><div class="sheet-vital-num">@{[$peso_raw ne '' ? esc($peso_raw) . ' kg' : '--']}</div><div class="sheet-vital-unit">@{[$talla_raw ne '' ? esc($talla_raw) . " $talla_unit" : '--']} (IMC: $imc_val)</div></div>
                    </div>

                    <div class="sheet-section-title"><i class="bi bi-chat-left-text text-teal"></i> Subjetivo (S)</div>
                    <div class="sheet-soap-card mb-2">
                        <div class="sheet-label-xs">Motivo de Consulta:</div>
                        <div class="sheet-text-p">@{[val_or_dash($d->{motivo})]}</div>
                        <div class="sheet-label-xs mt-1">Padecimiento Actual y Evolución:</div>
                        <div class="sheet-text-p">@{[val_or_dash($d->{evolucion})]}@{[$eva_val ne '' ? " (EVA: <strong>" . esc($eva_val) . "/10</strong>)" : '']}</div>
                    </div>

                    <div class="sheet-section-title"><i class="bi bi-eye text-teal"></i> Objetivo (O)</div>
                    <div class="sheet-soap-card mb-2">
                        <div class="sheet-label-xs">Hallazgos a la Exploración Física:</div>
                        <div class="sheet-text-p">@{[val_or_dash($d->{exploracion_hallazgos})]}</div>
                        @{[$esp_notas_html ne '' ? '<div class="mt-1 small">' . $esp_notas_html . '</div>' : '']}
                        <div class="row g-2 mt-1 pt-1 border-top border-light-subtle">
                            <div class="col-6"><div class="sheet-label-xs">Laboratorio:</div><div class="sheet-val-xs text-muted">@{[val_or_dash($d->{laboratorios_solicitados}, 'No solicitados')]}</div></div>
                            <div class="col-6"><div class="sheet-label-xs">Gabinete / Imagen:</div><div class="sheet-val-xs text-muted">@{[val_or_dash($d->{gabinete_solicitados}, 'No solicitados')]}</div></div>
                        </div>
                    </div>

                    <div class="sheet-footer">
                        <div class="d-flex justify-content-between align-items-center">
                            <span>$org_nom_e &bull; Documento confidencial NOM-004-SSA3-2012.</span>
                            <span class="sheet-page-indicator">Hoja 1 de 2 &bull; Folio: $folio_e</span>
                        </div>
                    </div>
                </div>

                <div class="page-break-indicator-web no-print">
                    <span class="badge bg-secondary px-3 py-1 fw-normal"><i class="bi bi-scissors me-1"></i> SALTO DE PÁGINA &middot; HOJA 2/2</span>
                </div>

                <!-- HOJA 2 -->
                <div class="clinical-sheet page-2" id="doc-clinical-sheet-2">
                    <div class="sheet-header">
                        <div class="sheet-header-grid">
                            <div class="sheet-logo-zone">
                                <img src="$org_logo_e" alt="$org_nom_e" class="sheet-logo-img" width="44" height="44" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                            </div>
                            <div class="sheet-org-info">
                                <h1 class="sheet-org-title">$org_nom_e</h1>
                                <div class="sheet-org-meta">$org_reg_line &bull; $org_contact_line</div>
                            </div>
                            <div class="sheet-folio-zone">
                                <div class="sheet-doc-badge">NOM-024 / NOM-151</div>
                                <div class="sheet-folio-title">ANÁLISIS Y PLAN</div>
                                <div class="sheet-folio-num">FOLIO: $folio_e</div>
                                <div class="sheet-folio-date">Fecha: $fecha_e</div>
                            </div>
                        </div>
                    </div>

                    <div class="sheet-section-title"><i class="bi bi-journal-medical text-teal"></i> Análisis (A) — Diagnóstico CIE-10 y Pronóstico</div>
                    <div class="sheet-soap-card mb-2">
                        <div class="sheet-val-sm fw-bold text-dark">
                            @{[($d->{clave_diagnostico_cie10} // '') ne '' ? '<span class="badge bg-dark me-1">' . esc($d->{clave_diagnostico_cie10}) . '</span>' : '']}
                            @{[val_or_dash($d->{diagnostico_principal}, 'Sin diagnóstico registrado')]}
                        </div>
                        @{[$dx_sec_txt ne '' ? '<div class="sheet-val-xs text-muted mt-1"><strong>Secundarios:</strong> ' . esc($dx_sec_txt) . '</div>' : '']}
                        <div class="sheet-text-p mt-1">@{[val_or_dash($d->{impresion_clinica})]}</div>
                        <div class="sheet-val-xs text-muted mt-1"><strong>Severidad:</strong> @{[val_or_dash($d->{severidad}, 'No especificada')]} &bull; <strong>Pronóstico:</strong> @{[val_or_dash($pron_txt, 'No especificado')]}</div>
                    </div>

                    <div class="sheet-section-title"><i class="bi bi-card-checklist text-teal"></i> Plan y Tratamiento (P)</div>
                    <div class="sheet-soap-card mb-2">
                        <div class="sheet-text-p">@{[val_or_dash($d->{plan_tratamiento})]}</div>
                        @{[$indicaciones_txt ne '' ? '<div class="sheet-val-xs mt-1"><strong>Indicaciones:</strong> ' . esc($indicaciones_txt) . '</div>' : '']}
                        @{[$datos_alarma_txt ne '' ? '<div class="sheet-val-xs text-danger mt-1"><strong>Datos de Alarma:</strong> ' . esc($datos_alarma_txt) . '</div>' : '']}
                    </div>

                    <div class="sheet-section-title"><i class="bi bi-prescription2 text-teal"></i> Prescripción Farmacológica</div>
                    <table class="sheet-rx-table mb-3">
                        <thead>
                            <tr><th>#</th><th>Genérico</th><th>Forma / Comercial</th><th>Dosis</th><th>Posología</th><th>Duración</th><th>Vía</th></tr>
                        </thead>
                        <tbody>$rx_sheet_rows</tbody>
                    </table>

                    <div class="sheet-cert-box mb-3">
                        <div class="d-flex align-items-center justify-content-between gap-2">
                            <div style="max-width:80%;">
                                <div class="sheet-label-xs fw-bold text-dark mb-1"><i class="bi bi-shield-check text-success me-1"></i> Sello Digital de Integridad NOM-151 / NOM-024</div>
                                <div class="sheet-val-xs text-muted font-mono" style="font-size:0.6rem;word-break:break-all;">
                                    CADENA: $cad_e<br>
                                    SHA-256: $hash_e
                                </div>
                            </div>
                            <div class="text-center">
                                <img src="$qr_img_src" crossorigin="anonymous" alt="QR Validación Oficial" class="doc-qr-img">
                                <div style="font-size:0.55rem;color:#64748B;font-weight:700;margin-top:2px;">OSPULSO.COM</div>
                            </div>
                        </div>
                    </div>

                    <div class="sheet-signatures-grid">
                        <div class="sheet-sig-box">
                            <div class="sheet-sig-line"></div>
                            <div class="sheet-sig-name">$pac_nom_e</div>
                            <div class="sheet-sig-role">Firma del Paciente / Tutor</div>
                        </div>
                        <div class="sheet-sig-box">
                            <div class="sheet-sig-line"></div>
                            <div class="sheet-sig-name">$med_nom_e</div>
                            <div class="sheet-sig-role">$med_esp_e &middot; Céd. Prof. $med_ced_e</div>
                        </div>
                    </div>

                    <div class="sheet-footer">
                        <div class="d-flex justify-content-between align-items-center">
                            <span>$org_nom_e &bull; Expediente Clínico NOM-004-SSA3-2012.</span>
                            <span class="sheet-page-indicator">Hoja 2 de 2 &bull; Folio: $folio_e</span>
                        </div>
                    </div>
                </div>

            </div>
        </div>
    </div>

    <div id="consulta-detalles-dom"
         class="d-none"
         data-id-consulta="$folio_e"
         data-id-paciente="$pac_id_e"
         data-paciente-nombre="$pac_nom_e"
         data-paciente-correo="$pac_mail_e"
         data-paciente-tel="$pac_tel_e"
         data-org-nombre="$org_nom_e"
         data-qr-url="$qr_u_e"></div>

    <!-- Modal WYSIWYG Envío de Correo con PDF Adjunto (Mismo diseño/estilo de Recibo) -->
    <div id="modalCorreoNota" class="doc-share-modal-backdrop no-print" role="dialog" aria-modal="true" aria-labelledby="modalCorreoNotaTitle">
        <div class="doc-share-modal">
            <div class="doc-share-modal-head">
                <h2 id="modalCorreoNotaTitle" class="doc-share-modal-title"><i class="bi bi-envelope-paper-fill" style="color:#5EEAD4;"></i> Enviar Nota Médica por Correo (PDF)</h2>
                <button type="button" class="doc-share-modal-close" onclick="cerrarModalCorreoNota()" aria-label="Cerrar"><i class="bi bi-x-lg"></i></button>
            </div>
            <div class="doc-share-modal-body">
                <div class="doc-share-field">
                    <label for="inpNotaEmailDest">Correo del destinatario (Paciente)</label>
                    <input type="email" id="inpNotaEmailDest" value="@{[$ultimo_dest_e ne '' ? $ultimo_dest_e : $pac_mail_e]}" placeholder="paciente\@correo.com" required>
                </div>
                <div class="doc-share-field">
                    <label for="inpNotaEmailAsunto">Asunto</label>
                    <input type="text" id="inpNotaEmailAsunto" value="Nota Médica SOAP - Folio $folio_e | $org_nom_e">
                </div>
                <div class="doc-share-note">
                    <strong>Regla WYSIWYG activa:</strong> se enviará la Nota Médica en formato visual legible junto con el archivo <strong>Nota_Medica_$folio_e.pdf</strong> (hojas Carta oficiales).
                </div>
            </div>
            <div class="doc-share-modal-foot">
                <button type="button" class="doc-share-btn-cancel" onclick="cerrarModalCorreoNota()">Cancelar</button>
                <button type="button" id="btnConfirmarEnvioCorreoNota" class="doc-share-btn-submit" onclick="confirmarEnvioCorreoNota()">
                    <i class="bi bi-send-fill"></i><span>Enviar Nota + PDF</span>
                </button>
            </div>
        </div>
    </div>

    <div id="notaToast" class="doc-toast no-print" role="status" aria-live="polite"></div>

    <script src="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/js/bootstrap.bundle.min.js"></script>
HTML

print <<'JS';
    <script>
    let currentMasterView = 'bento';
    let currentDocMode = 'continuous';
    let currentDocPage = 1;

    function getConsultaMeta() {
        const el = document.getElementById('consulta-detalles-dom');
        return el ? el.dataset : {};
    }

    function setMasterView(mode) {
        currentMasterView = mode;
        const bento = document.getElementById('view-bento-container');
        const wysiwyg = document.getElementById('view-wysiwyg-container');
        const btnB = document.getElementById('btn-mode-bento');
        const btnW = document.getElementById('btn-mode-wysiwyg');
        if (mode === 'wysiwyg') {
            if (bento) bento.style.display = 'none';
            if (wysiwyg) wysiwyg.style.display = 'block';
            if (btnB) btnB.classList.remove('active');
            if (btnW) btnW.classList.add('active');
        } else {
            if (wysiwyg) wysiwyg.style.display = 'none';
            if (bento) bento.style.display = 'block';
            if (btnW) btnW.classList.remove('active');
            if (btnB) btnB.classList.add('active');
        }
        window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    function setDocViewerMode(mode) {
        currentDocMode = mode;
        const canvas = document.getElementById('doc-sheets-canvas');
        const btnCont = document.getElementById('btn-view-continuous');
        const btnPag = document.getElementById('btn-view-paginated');
        const p1 = document.getElementById('doc-clinical-sheet-1');
        const p2 = document.getElementById('doc-clinical-sheet-2');
        if (mode === 'continuous') {
            if (canvas) { canvas.classList.remove('mode-paginated'); canvas.classList.add('mode-continuous'); }
            if (btnCont) btnCont.classList.add('active');
            if (btnPag) btnPag.classList.remove('active');
            if (p1) p1.style.display = 'flex';
            if (p2) p2.style.display = 'flex';
            const cnt = document.getElementById('doc-page-counter');
            if (cnt) cnt.textContent = 'Págs 1 y 2';
        } else {
            if (canvas) { canvas.classList.remove('mode-continuous'); canvas.classList.add('mode-paginated'); }
            if (btnPag) btnPag.classList.add('active');
            if (btnCont) btnCont.classList.remove('active');
            gotoDocPage(currentDocPage);
        }
    }

    function navDocPage(delta) {
        if (currentDocMode === 'continuous') setDocViewerMode('paginated');
        let t = currentDocPage + delta;
        if (t < 1) t = 1;
        if (t > 2) t = 2;
        gotoDocPage(t);
    }

    function gotoDocPage(p) {
        currentDocPage = p;
        const p1 = document.getElementById('doc-clinical-sheet-1');
        const p2 = document.getElementById('doc-clinical-sheet-2');
        const cnt = document.getElementById('doc-page-counter');
        if (currentDocMode === 'paginated') {
            if (p1) p1.style.display = p === 1 ? 'flex' : 'none';
            if (p2) p2.style.display = p === 2 ? 'flex' : 'none';
            if (cnt) cnt.textContent = 'Página ' + p + ' de 2';
        } else {
            const target = p === 1 ? p1 : p2;
            if (target) target.scrollIntoView({ behavior: 'smooth' });
        }
    }

    function setDocViewerZoom(z) {
        const canvas = document.getElementById('doc-sheets-canvas');
        if (!canvas) return;
        canvas.classList.remove('zoom-75', 'zoom-100', 'zoom-125');
        canvas.classList.add(z === '0.75' ? 'zoom-75' : z === '1.25' ? 'zoom-125' : 'zoom-100');
    }

    function ejecutarImpresion() {
        setMasterView('wysiwyg');
        setDocViewerMode('continuous');
        setTimeout(() => { window.print(); }, 150);
    }

    let notaToastTimer = null;
    function mostrarToastNota(mensaje, tipo) {
        const toast = document.getElementById('notaToast');
        if (!toast) return;
        toast.className = 'doc-toast no-print is-visible' + (tipo ? (' is-' + tipo) : '');
        const icon = tipo === 'success' ? 'bi-check-circle-fill'
                   : tipo === 'warn'    ? 'bi-exclamation-triangle-fill'
                   : tipo === 'error'   ? 'bi-x-octagon-fill'
                   : 'bi-info-circle-fill';
        toast.innerHTML = '<i class="bi ' + icon + '" style="font-size:1rem;margin-top:1px;"></i><div>' + mensaje + '</div>';
        clearTimeout(notaToastTimer);
        notaToastTimer = setTimeout(function() { toast.classList.remove('is-visible'); }, 5500);
    }

    function actualizarPillEnviadoNota(destinatario) {
        const pill = document.getElementById('pill-email-nota');
        const txt = document.getElementById('pill-email-nota-texto');
        if (!pill || !txt) return;
        pill.classList.remove('is-email-ready', 'is-warn');
        pill.classList.add('is-sent');
        const icon = pill.querySelector('i');
        if (icon) icon.className = 'bi bi-envelope-check-fill';
        txt.textContent = 'Enviado a ' + destinatario;
    }

    async function generarPdfWysiwygNota() {
        const meta = getConsultaMeta();
        const folSafe = (meta.idConsulta || 'NOTA_MEDICA').replace(/[^A-Za-z0-9_\-]/g, '_');
        const filename = 'Nota_Medica_' + folSafe + '.pdf';
        if (!window.OSpulsoWysiwygPdf) {
            return { blob: null, base64: '', filename: filename };
        }
        const wysiwyg = document.getElementById('view-wysiwyg-container');
        const bento = document.getElementById('view-bento-container');
        const p1 = document.getElementById('doc-clinical-sheet-1');
        const p2 = document.getElementById('doc-clinical-sheet-2');
        const wasBento = (currentMasterView !== 'wysiwyg');
        const prevP1Disp = p1 ? p1.style.display : '';
        const prevP2Disp = p2 ? p2.style.display : '';
        try {
            if (wasBento && wysiwyg) {
                if (bento) bento.style.display = 'none';
                wysiwyg.style.display = 'block';
            }
            if (p1) p1.style.display = 'flex';
            if (p2) p2.style.display = 'flex';
            const sheets = [p1, p2].filter(Boolean);
            return await window.OSpulsoWysiwygPdf.buildMultiSheetLetterPdf(sheets, {
                filename: filename,
                marginMm: 6,
                scale: 2
            });
        } finally {
            if (p1) p1.style.display = prevP1Disp;
            if (p2) p2.style.display = prevP2Disp;
            if (wasBento && wysiwyg) {
                wysiwyg.style.display = 'none';
                if (bento) bento.style.display = 'block';
            }
        }
    }

    async function descargarPdfNota() {
        const btn = document.getElementById('btnDescargarPdfNota');
        const prev = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Generando PDF...</span>';
        }
        try {
            const pdfRes = await generarPdfWysiwygNota();
            if (pdfRes.blob && window.OSpulsoWysiwygPdf) {
                window.OSpulsoWysiwygPdf.downloadBlob(pdfRes.blob, pdfRes.filename);
            } else {
                ejecutarImpresion();
            }
        } catch (err) {
            console.error('[OSpulso::NotaPDF] Error:', err);
            ejecutarImpresion();
        } finally {
            if (btn) {
                btn.disabled = false;
                btn.innerHTML = prev;
            }
        }
    }

    function abrirModalCorreoNota() {
        const modal = document.getElementById('modalCorreoNota');
        if (modal) modal.classList.add('is-open');
        const inp = document.getElementById('inpNotaEmailDest');
        if (inp) inp.focus();
    }

    function cerrarModalCorreoNota() {
        const modal = document.getElementById('modalCorreoNota');
        if (modal) modal.classList.remove('is-open');
    }

    async function confirmarEnvioCorreoNota() {
        const meta = getConsultaMeta();
        const inpDest = document.getElementById('inpNotaEmailDest');
        const inpAsunto = document.getElementById('inpNotaEmailAsunto');
        const btn = document.getElementById('btnConfirmarEnvioCorreoNota');
        const para = inpDest ? inpDest.value.trim() : '';
        const asunto = inpAsunto ? inpAsunto.value.trim() : '';

        if (!para || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(para)) {
            mostrarToastNota('Ingrese un correo electrónico válido para el destinatario.', 'error');
            if (inpDest) inpDest.focus();
            return;
        }

        const origHtml = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Generando PDF y enviando...</span>';
        }

        try {
            const pdfRes = await generarPdfWysiwygNota();
            const fd = new FormData();
            fd.append('accion', 'send_email');
            fd.append('id_consulta', meta.idConsulta || '');
            fd.append('id_paciente', meta.idPaciente || '');
            fd.append('para', para);
            fd.append('asunto', asunto);
            if (pdfRes.base64) fd.append('pdf_base64', pdfRes.base64);
            if (pdfRes.filename) fd.append('pdf_filename', pdfRes.filename);

            const res = await fetch('consulta_detalles.pl', {
                method: 'POST',
                body: fd,
                credentials: 'same-origin'
            });
            const data = await res.json();

            if (data && data.ok) {
                cerrarModalCorreoNota();
                actualizarPillEnviadoNota(data.recipient || para);
                mostrarToastNota(data.msg || ('Nota Médica enviada a ' + para + ' con PDF adjunto.'), 'success');
            } else if (data && data.local_fallback) {
                cerrarModalCorreoNota();
                if (pdfRes.blob && window.OSpulsoWysiwygPdf) {
                    window.OSpulsoWysiwygPdf.downloadBlob(pdfRes.blob, pdfRes.filename);
                }
                mostrarToastNota(
                    (data.msg || 'SMTP local no disponible.') +
                    (data.mailto_url ? ' <a href="' + data.mailto_url + '" style="color:#CCFBF1;font-weight:800;text-decoration:underline;">Abrir cliente de correo</a>' : ''),
                    'warn'
                );
            } else {
                mostrarToastNota((data && data.msg) ? data.msg : 'No fue posible enviar la Nota Médica por correo.', 'error');
            }
        } catch (err) {
            console.error('[OSpulso::NotaMail] Error:', err);
            mostrarToastNota('Error de conexión al enviar el correo con PDF adjunto.', 'error');
        } finally {
            if (btn) {
                btn.disabled = false;
                btn.innerHTML = origHtml;
            }
        }
    }

    async function compartirWhatsApp() {
        const meta = getConsultaMeta();
        const btn = document.getElementById('btn-wa-nota');
        const origHtml = btn ? btn.innerHTML : '';
        if (btn) {
            btn.disabled = true;
            btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Preparando PDF...</span>';
        }
        try {
            const pdfRes = await generarPdfWysiwygNota();
            const enlace = meta.qrUrl || window.location.href;
            const texto = 'Hola ' + (meta.pacienteNombre || 'Paciente')
                + ', te compartimos tu Nota Médica Oficial SOAP (Folio: ' + (meta.idConsulta || '')
                + ') emitida por ' + (meta.orgNombre || 'Consultorio')
                + '. Verificación oficial: ' + enlace;

            if (pdfRes.blob && typeof File !== 'undefined' && navigator.share && navigator.canShare) {
                const pdfFile = new File([pdfRes.blob], pdfRes.filename, { type: 'application/pdf' });
                if (navigator.canShare({ files: [pdfFile] })) {
                    await navigator.share({
                        title: 'Nota Médica Folio ' + (meta.idConsulta || ''),
                        text: texto,
                        files: [pdfFile]
                    });
                    mostrarToastNota('Nota Médica PDF compartida correctamente.', 'success');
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
            mostrarToastNota(
                pdfRes.blob
                    ? ('PDF exacto descargado (' + pdfRes.filename + '). Arrástralo en el chat de WhatsApp que se abrió.')
                    : 'Chat de WhatsApp abierto con el enlace oficial de la Nota Médica.',
                'success'
            );
        } catch (err) {
            if (err && err.name === 'AbortError') return;
            console.error('[OSpulso::NotaWA] Error:', err);
            mostrarToastNota('No se pudo preparar el envío por WhatsApp.', 'error');
        } finally {
            if (btn) {
                btn.disabled = false;
                btn.innerHTML = origHtml;
            }
        }
    }

    (function() {
        const modalBackdrop = document.getElementById('modalCorreoNota');
        if (modalBackdrop) {
            modalBackdrop.addEventListener('click', function(e) {
                if (e.target === modalBackdrop) cerrarModalCorreoNota();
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
