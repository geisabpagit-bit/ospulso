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
use utils::db_manager qw(leer_tabla);

my $q = CGI->new;
my $session_data = check_session($q);

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDIN,  ':encoding(UTF-8)');

unless ($session_data && $session_data->{session_ok}) {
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
    my $consultas_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consultas_clinicas.dat');
    if (-e $consultas_file && open(my $fhc, '<:encoding(UTF-8)', $consultas_file)) {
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
                last;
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
    my $cons_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consentimientos.dat');
    if (-e $cons_file && open(my $fh, '<:encoding(UTF-8)', $cons_file)) {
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
                last;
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

# 3. Cargar Paciente y Médico Reales (CERO HARDCODES)
my $id_paciente = $doc->{id_paciente} || '';
my $pac_nom = 'Sin registro';
my $pac_curp = '';
my $pac_tenant = '';
my $pac_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');
my $pacientes = -f $pac_file ? (eval { leer_tabla($pac_file, '\|') } || []) : [];
for my $p (@$pacientes) {
    if (($p->[0] // '') eq $id_paciente) {
        $pac_nom    = $p->[2] // 'Sin registro';
        $pac_curp   = $p->[4] // '';
        $pac_tenant = $p->[13] // '';
        last;
    }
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
            </div>
            <div class="doc-t2-controls">
                <span class="doc-meta-pill"><i class="bi bi-person-badge"></i> $med_nom_e</span>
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
HTML

print <<'JS';
    <script>
        async function descargarPdfConsentimiento() {
            const card = document.getElementById('consentimiento-wysiwyg-card');
            const btn = document.getElementById('btnDescargarPdfCons');
            if (!card || !window.OSpulsoWysiwygPdf) {
                window.print();
                return;
            }
            const folio = (card.getAttribute('data-folio') || 'CONSENTIMIENTO').replace(/[^A-Za-z0-9_\-]/g, '_');
            const prevHtml = btn ? btn.innerHTML : '';
            if (btn) {
                btn.disabled = true;
                btn.innerHTML = '<i class="bi bi-hourglass-split"></i><span>Generando PDF...</span>';
            }
            try {
                const res = await window.OSpulsoWysiwygPdf.buildLetterPdf(card, {
                    filename: 'Consentimiento_' + folio + '.pdf',
                    mode: 'smart-letter',
                    marginMm: 10,
                    orphanThreshold: 0.15,
                    scale: 2
                });
                window.OSpulsoWysiwygPdf.downloadBlob(res.blob, res.filename);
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
    </script>
JS

print <<'HTML';
</body>
</html>
HTML

1;
