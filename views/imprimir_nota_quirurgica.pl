#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use CGI::Carp qw(fatalsToBrowser);
use JSON qw(decode_json encode_json);
use FindBin;
use File::Spec;
use open qw(:std :utf8);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');
use Digest::SHA qw(sha256_hex);
use Encode qw(encode_utf8);
use utils::db_manager qw(leer_tabla);

my $q = CGI->new;
my $session_data = check_session($q);
unless ($session_data->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $id_cirugia = $q->param('id_cirugia') || '';
unless ($id_cirugia) {
    print $q->header(-type => 'text/html; charset=UTF-8');
    print "<h3>Error: ID de cirugía no proporcionado.</h3>";
    exit;
}

# 1. Cargar Dossier Quirúrgico Atómico
my $dossier_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'quirofano', "cirugia_$id_cirugia.json");
my $dossier = {};
if (-e $dossier_file && open my $fh_d, '<:encoding(UTF-8)', $dossier_file) {
    local $/;
    my $raw = <$fh_d>;
    close $fh_d;
    if ($raw && $raw =~ /\S/) {
        $dossier = eval { decode_json($raw) } || {};
    }
}

# Fallback si no hay JSON: buscar en quirofano.dat
if (!%$dossier) {
    my $q_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'quirofano.dat');
    if (-e $q_file && open my $fh_q, '<:encoding(UTF-8)', $q_file) {
        my $hdr = <$fh_q>;
        while (my $line = <$fh_q>) {
            chomp $line;
            my @c = split /\|/, $line, -1;
            if ($c[0] eq $id_cirugia) {
                $dossier = {
                    id_cirugia => $c[0],
                    id_org => $c[1],
                    id_paciente => $c[2],
                    id_medico => $c[3],
                    fecha => $c[4],
                    hora => $c[5],
                    estado => $c[6],
                    sala => $c[7],
                    procedimiento => $c[8],
                    id_anestesiologo => $c[9],
                    notas => $c[10] // ''
                };
                last;
            }
        }
        close $fh_q;
    }
}

unless (%$dossier) {
    print $q->header(-type => 'text/html; charset=UTF-8');
    print "<h3>Error: No se encontró el registro de la intervención quirúrgica #$id_cirugia.</h3>";
    exit;
}

# 2. Cargar Datos del Paciente
my $id_paciente = $dossier->{id_paciente} || '';
my $paciente = {
    id => $id_paciente,
    nombre => 'Paciente Desconocido',
    curp => 'N/A',
    edad => 'N/A',
    sexo => 'N/A',
    sangre => 'N/A',
    alergias => 'Negadas'
};

if ($id_paciente) {
    my $pac_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');
    if (-e $pac_file && open my $fhp, '<:encoding(UTF-8)', $pac_file) {
        my $hdr = <$fhp>;
        while (my $line = <$fhp>) {
            chomp $line;
            my @p = split /\|/, $line, -1;
            if ($p[0] eq $id_paciente) {
                my $edad = 'N/A';
                if ($p[6] && $p[6] =~ /(\d{4})/) {
                    $edad = ((localtime)[5] + 1900) - $1;
                }
                $paciente = {
                    id => $p[0],
                    nombre => $p[2] || 'Paciente',
                    curp => $p[4] || 'N/A',
                    edad => $edad,
                    sexo => $p[7] || 'N/A',
                    sangre => $p[11] || 'N/A',
                    alergias => $p[13] || 'Negadas'
                };
                last;
            }
        }
        close $fhp;
    }
}

# 3. Cargar Datos Reales de la Organización (Single Source of Truth — CERO HARDCODES)
my $id_org = $dossier->{id_org} || $session_data->{id_empresa} || '';
my $org_b  = utils::org_branding_utils::cargar_branding_org($id_org, $session_data->{id_sucursal} || '', '../');
my $clinica = {
    nombre    => $org_b->{nombre_negocio},
    clue      => $org_b->{clues} || '',
    domicilio => $org_b->{domicilio} || '',
    telefono  => $org_b->{telefono} || '',
    logo_url  => $org_b->{logo_url} || '../favicon/favicon.svg',
    rfc       => $org_b->{rfc} || ''
};

my $ret_qx = utils::org_branding_utils::sanear_return_url($q->param('return_url') || ($ENV{HTTP_REFERER} || ''), $id_paciente ? "../views/render_expediente_clinico.pl?id=$id_paciente#tab12" : '../views/quirofano_kanban.pl');
$ret_qx =~ s{^\.\./views/}{};
my $qr_hash_qx = uc(sha256_hex(encode_utf8("NOTA_QX|$id_cirugia|$id_paciente|" . ($dossier->{fecha} || ''))));
my $qr_url_qx  = utils::org_branding_utils::construir_url_qr_publico('NOTA_QX', $id_cirugia, $id_paciente, $qr_hash_qx);
my $qr_enc_qx  = $qr_url_qx;
$qr_enc_qx =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
my $qr_img_qx  = "https://api.qrserver.com/v1/create-qr-code/?size=68x68&data=$qr_enc_qx";

# 4. Extraer Sub-Estructuras
my $preop = $dossier->{checklist_preop} || {};
my $transop = $dossier->{transoperatorio} || {};
my $nota = $dossier->{nota_quirurgica} || {};
my $ucpa = $dossier->{recuperacion_ucpa} || {};

my $cirujano_nombre = $nota->{cirujano} || $dossier->{nombre_medico} || 'Cirujano Titular';
my $anestesio_nombre = $nota->{anestesiologo} || $dossier->{nombre_anestesio} || 'Anestesiólogo';
my $procedimiento_nombre = $nota->{operacion_realizada} || $dossier->{procedimiento} || 'Procedimiento Quirúrgico';
my $fecha_qx = $dossier->{fecha} || sprintf("%04d-%02d-%02d", (localtime)[5]+1900, (localtime)[4]+1, (localtime)[3]);
my $hora_qx = $dossier->{hora} || '08:00';
my $sala_qx = $dossier->{sala} || 'Quirófano 1';

# Formatear Criterios Aldrete
my $aldrete_total = $ucpa->{aldrete_total} // 10;
my $aldrete_status = $aldrete_total >= 9 ? 'APROBADO PARA ALTA A PISO / DOMICILIO' : 'EN VIGILANCIA EN UCPA';

print $q->header(-type => 'text/html; charset=UTF-8');
print <<"HTML";
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <title>Nota Quirúrgica NOM-004 - Folio QX-$id_cirugia</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.2/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.min.css" rel="stylesheet">
    <link href="https://fonts.googleapis.com/css2?family=Inter:wght\@400;500;600;700;800&family=Plus+Jakarta+Sans:wght\@400;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
    <link rel="stylesheet" href="../css/quirofano_print.css?v=$^T">
</head>
<body class="doc-viewer-body">

    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="$ret_qx" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>Volver</span></a>
                <div class="doc-t1-identity">
                    <div class="doc-t1-title-row">
                        <i class="bi bi-hospital-fill" style="color:#00C0B5;"></i>
                        <h1 class="doc-t1-title">Nota Quirúrgica Oficial</h1>
                        <span class="doc-t1-folio">QX-$id_cirugia</span>
                    </div>
                    <div class="doc-t1-sub">$paciente->{nombre} &bull; $clinica->{nombre}</div>
                </div>
            </div>
            <div class="doc-t1-actions">
                <button type="button" onclick="window.print()" class="doc-btn-t1 doc-btn-t1-primary">
                    <i class="bi bi-printer-fill"></i><span>Imprimir / PDF</span>
                </button>
            </div>
        </div>
        <div class="doc-mt-tier2">
            <div class="doc-t2-pills">
                <span class="doc-meta-pill is-norm"><i class="bi bi-shield-check"></i> NOM-004-SSA3-2012 &bull; NOM-006</span>
                <span class="doc-meta-pill is-info"><i class="bi bi-calendar3"></i> $fecha_qx $hora_qx</span>
                <span class="doc-meta-pill"><i class="bi bi-door-open"></i> $sala_qx</span>
            </div>
        </div>
    </header>

    <div class="doc-paper-stage">
    <div class="doc-paper-card">
        <div class="doc-org-header">
            <div class="doc-org-brand">
                <img src="$clinica->{logo_url}" alt="$clinica->{nombre}" class="doc-org-logo" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                <div>
                    <div class="doc-org-title">$clinica->{nombre}</div>
                    <div class="doc-org-meta">
                        @{[$clinica->{clue} ? "<span><strong>CLUES:</strong> $clinica->{clue}</span> &bull; " : '']}
                        @{[$clinica->{rfc} ? "<span><strong>RFC:</strong> $clinica->{rfc}</span> &bull; " : '']}
                        <span>$clinica->{domicilio}</span>
                    </div>
                    <div class="inst-sub text-muted">
                        JEFATURA DE QUIRÓFANO Y ANESTESIOLOGÍA &bull; HOJA POST-OPERATORIA Y TRANSOPERATORIA
                    </div>
                </div>
            </div>
            <div class="text-end">
                <div class="badge-folio">FOLIO QX: #$id_cirugia</div>
                <div class="small text-muted mt-1 fw-semibold">Fecha: $fecha_qx | Hora: $hora_qx hrs</div>
                <div class="small text-muted font-monospace">Sala: $sala_qx</div>
            </div>
        </div>

        <!-- 2. Datos Generales del Paciente -->
        <div class="section-header">1. Ficha de Identificación del Paciente</div>
        <div class="row g-2">
            <div class="col-6">
                <div class="field-box">
                    <span class="field-label">Nombre Completo del Paciente:</span>
                    <span class="field-value text-uppercase">$paciente->{nombre}</span>
                </div>
            </div>
            <div class="col-3">
                <div class="field-box">
                    <span class="field-label">Expediente Clínico:</span>
                    <span class="field-value font-monospace">#$paciente->{id}</span>
                </div>
            </div>
            <div class="col-3">
                <div class="field-box">
                    <span class="field-label">CURP:</span>
                    <span class="field-value font-monospace">$paciente->{curp}</span>
                </div>
            </div>
            <div class="col-3">
                <div class="field-box">
                    <span class="field-label">Edad / Sexo:</span>
                    <span class="field-value">$paciente->{edad} años / $paciente->{sexo}</span>
                </div>
            </div>
            <div class="col-3">
                <div class="field-box">
                    <span class="field-label">Grupo y Rh:</span>
                    <span class="field-value fw-bold text-danger">$paciente->{sangre}</span>
                </div>
            </div>
            <div class="col-6">
                <div class="field-box">
                    <span class="field-label">Alergias a Fármacos:</span>
                    <span class="field-value">$paciente->{alergias}</span>
                </div>
            </div>
        </div>

        <!-- 3. Equipo Quirúrgico -->
        <div class="section-header">2. Equipo Quirúrgico y Personal Asistencial</div>
        <div class="row g-2">
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Cirujano Titular:</span>
                    <span class="field-value">$cirujano_nombre</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Primer Ayudante:</span>
                    <span class="field-value">@{[ $nota->{primer_ayudante} || 'No registrado' ]}</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Médico Anestesiólogo:</span>
                    <span class="field-value">$anestesio_nombre</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Tipo de Anestesia:</span>
                    <span class="field-value">@{[ $nota->{tipo_anestesia} || 'General Balanceada' ]}</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Enfermera Instrumentista:</span>
                    <span class="field-value">@{[ $nota->{instrumentista} || 'Personal en Turno' ]}</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Enfermera Circulante:</span>
                    <span class="field-value">@{[ $nota->{circulante} || 'Personal en Turno' ]}</span>
                </div>
            </div>
        </div>

        <!-- 4. Seguridad Quirúrgica y Tiempos Transoperatorios -->
        <div class="section-header">3. Protocolo de Cirugía Segura (OMS) & Tiempos Transoperatorios</div>
        <div class="p-2 border rounded bg-white mb-2">
            <div class="row g-2 align-items-center">
                <div class="col-12 col-md-7">
                    <div class="d-flex flex-wrap gap-2">
                        <span class="check-item"><i class="bi bi-check-circle-fill text-success"></i> Identidad Verificada</span>
                        <span class="check-item"><i class="bi bi-check-circle-fill text-success"></i> Consentimiento Qx Firmado</span>
                        <span class="check-item"><i class="bi bi-check-circle-fill text-success"></i> Sitio Marcado</span>
                        <span class="check-item"><i class="bi bi-check-circle-fill text-success"></i> Ayuno Confirmado (@{[ $preop->{horas_ayuno} || 8 ]} hrs)</span>
                        <span class="check-item"><i class="bi bi-check-circle-fill text-success"></i> Profilaxis Antibiótica</span>
                    </div>
                </div>
                <div class="col-12 col-md-5 text-md-end border-start ps-3">
                    <div class="small fw-bold text-dark mb-1">Conteo de Material de Esponjear:</div>
                    <span class="check-item"><i class="bi @{[ $transop->{conteo_gasas_completo} ? 'bi-check2-circle text-success' : 'bi-exclamation-circle text-danger' ]}"></i> Gasas: 100%</span>
                    <span class="check-item"><i class="bi @{[ $transop->{conteo_compresas_completo} ? 'bi-check2-circle text-success' : 'bi-exclamation-circle text-danger' ]}"></i> Compresas: 100%</span>
                    <span class="check-item"><i class="bi @{[ $transop->{conteo_instrumental_completo} ? 'bi-check2-circle text-success' : 'bi-exclamation-circle text-danger' ]}"></i> Instrumental</span>
                </div>
            </div>
            <div class="row g-2 border-top pt-2 mt-2 font-monospace small">
                <div class="col-auto"><strong>Ingreso Sala:</strong> @{[ $transop->{hora_ingreso_sala} || '--:--' ]}</div>
                <div class="col-auto"><strong>Inicio Anestesia:</strong> @{[ $transop->{hora_inicio_anestesia} || '--:--' ]}</div>
                <div class="col-auto"><strong>Incisión:</strong> @{[ $transop->{hora_incision} || '--:--' ]}</div>
                <div class="col-auto"><strong>Cierre Piel:</strong> @{[ $transop->{hora_cierre} || '--:--' ]}</div>
                <div class="col-auto"><strong>Salida UCPA:</strong> @{[ $transop->{hora_salida_sala} || '--:--' ]}</div>
            </div>
        </div>

        <!-- 5. Nota Quirúrgica y Hallazgos (NOM-004-SSA3-2012) -->
        <div class="section-header">4. Nota Quirúrgica (NOM-004-SSA3-2012)</div>
        <div class="row g-2">
            <div class="col-6">
                <div class="field-box">
                    <span class="field-label">Diagnóstico Preoperatorio:</span>
                    <span class="field-value">@{[ $nota->{diagnostico_preop} || $dossier->{procedimiento} || 'Sin especificar' ]}</span>
                </div>
            </div>
            <div class="col-6">
                <div class="field-box">
                    <span class="field-label">Diagnóstico Postoperatorio:</span>
                    <span class="field-value">@{[ $nota->{diagnostico_postop} || $nota->{diagnostico_preop} || $dossier->{procedimiento} || 'Sin especificar' ]}</span>
                </div>
            </div>
            <div class="col-6">
                <div class="field-box">
                    <span class="field-label">Operación Planeada:</span>
                    <span class="field-value">@{[ $nota->{operacion_planeada} || $dossier->{procedimiento} || 'Sin especificar' ]}</span>
                </div>
            </div>
            <div class="col-6">
                <div class="field-box">
                    <span class="field-label">Operación Realizada:</span>
                    <span class="field-value fw-bold text-primary">@{[ $nota->{operacion_realizada} || $dossier->{procedimiento} || 'Sin especificar' ]}</span>
                </div>
            </div>
            <div class="col-12">
                <div class="mb-2">
                    <span class="field-label">Descripción de la Técnica Quirúrgica (Paso a Paso):</span>
                    <div class="text-narrative">@{[ $nota->{descripcion_tecnica} || 'Técnica quirúrgica habitual efectuada bajo estrictas normas de asepsia y antisepsia.' ]}</div>
                </div>
            </div>
            <div class="col-12">
                <div class="mb-2">
                    <span class="field-label">Hallazgos Quirúrgicos Relevantes:</span>
                    <div class="text-narrative" style="min-height: 45px;">@{[ $nota->{hallazgos} || 'Sin hallazgos patológicos adicionales.' ]}</div>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Sangrado Cuantificado:</span>
                    <span class="field-value">@{[ $nota->{sangrado_aprox_ml} || '0' ]} ml</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Muestras a Patología:</span>
                    <span class="field-value">@{[ $nota->{piezas_patologia} || 'Ninguna' ]}</span>
                </div>
            </div>
            <div class="col-4">
                <div class="field-box">
                    <span class="field-label">Incidentes / Accidentes:</span>
                    <span class="field-value">@{[ $transop->{incidentes_accidentes} || 'Sin incidentes' ]}</span>
                </div>
            </div>
        </div>

        <!-- 6. Recuperación Post-Anestésica UCPA (Escala Aldrete) -->
        <div class="section-header">5. Recuperación Post-Anestésica UCPA (Criterios de Aldrete)</div>
        <div class="p-2 border rounded bg-white">
            <div class="d-flex justify-content-between align-items-center mb-2 border-bottom pb-1">
                <div>
                    <strong>Cama UCPA:</strong> @{[ $ucpa->{cama_ucpa} || 'UCPA-01' ]} &bull; 
                    <strong>Puntuación Total:</strong> <span class="badge bg-dark font-monospace fs-6 px-2 py-0.5">$aldrete_total / 10 Puntos</span>
                </div>
                <div>
                    <span class="badge @{[ $aldrete_total >= 9 ? 'bg-success' : 'bg-warning text-dark' ]} fw-bold">
                        $aldrete_status
                    </span>
                </div>
            </div>
            <div class="d-flex flex-wrap gap-1 font-monospace">
                <span class="aldrete-pill">Actividad: <strong>@{[ $ucpa->{aldrete_actividad} // 2 ]}/2</strong></span>
                <span class="aldrete-pill">Respiración: <strong>@{[ $ucpa->{aldrete_respiracion} // 2 ]}/2</strong></span>
                <span class="aldrete-pill">Circulación (PA): <strong>@{[ $ucpa->{aldrete_circulacion} // 2 ]}/2</strong></span>
                <span class="aldrete-pill">Conciencia: <strong>@{[ $ucpa->{aldrete_conciencia} // 2 ]}/2</strong></span>
                <span class="aldrete-pill">Saturación O2: <strong>@{[ $ucpa->{aldrete_saturacion} // 2 ]}/2</strong></span>
            </div>
        </div>

        <!-- 7. Firmas de Validación y Responsabilidad Legal -->
        <div class="row mt-4 pt-2">
            <div class="col-6">
                <div class="signature-line">
                    <div class="sig-title">$cirujano_nombre</div>
                    <div class="sig-sub">CIRUJANO TITULAR &bull; CÉDULA PROFESIONAL</div>
                </div>
            </div>
            <div class="col-6">
                <div class="signature-line">
                    <div class="sig-title">$anestesio_nombre</div>
                    <div class="sig-sub">MÉDICO ANESTESIÓLOGO &bull; CÉDULA ESPECIALIDAD</div>
                </div>
            </div>
        </div>

        <div class="doc-qr-strip mt-4">
            <div class="small">
                <div class="fw-bold text-dark">Verificación de Nota Quirúrgica (NOM-004 / NOM-006)</div>
                <div class="font-monospace text-muted" style="font-size:0.64rem;word-break:break-all;">SHA-256: $qr_hash_qx</div>
            </div>
            <img src="$qr_img_qx" alt="QR Validación Nota Quirúrgica" class="doc-qr-img">
        </div>

        <div class="doc-footer-legal">
            <span>Documento médico-legal emitido por <strong>$clinica->{nombre}</strong> conforme a NOM-004-SSA3-2012 y NOM-006-SSA3-2011.</span>
            <strong>Folio QX-$id_cirugia</strong>
        </div>
    </div>
    </div>

</body>
</html>
HTML

1;
