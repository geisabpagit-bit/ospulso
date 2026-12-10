#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use Encode qw(decode encode);
use POSIX qw(strftime);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_branding_utils.pl');

my $q = CGI->new;
my $session_data = check_session($q);
unless ($session_data->{session_ok}) {
    print $q->header(-status => '302 Found', -location => '../index.html');
    exit;
}

my $id_paciente = $q->param('id') || '';
$id_paciente =~ s/[^\w\-]//g;
my $p = {};

eval {
    binmode STDOUT, ':utf8';
    my $archivo = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat');
    die "No se pudo abrir $archivo" unless -e $archivo;

    open(my $fh, '<:encoding(UTF-8)', $archivo) or die "Error IO: $!";
    while (my $l = <$fh>) {
        chomp $l;
        my @c = split /\|/, $l, -1;
        if (($c[0] // '') eq $id_paciente) {
            $p = {
                id           => $c[0],
                nombre       => $c[2] // 'Sin registro',
                rfc          => $c[3] // 'Sin registro',
                curp         => $c[4] // 'Sin registro',
                correo       => $c[5] // 'Sin registro',
                fnac         => $c[6] // 'Sin registro',
                sexo         => $c[7] // 'Sin registro',
                ocupacion    => $c[8] // 'Sin registro',
                estado_civil => $c[9] // 'Sin registro',
                nacionalidad => $c[10] // 'Sin registro',
                sangre       => $c[11] // 'N/D',
                telefono     => $c[12] // 'Sin registro',
                tenant       => $c[13] // ''
            };
            last;
        }
    }
    close($fh);
    die "Paciente no hallado" unless $p->{id};
};
if ($@) {
    my $error = $@;
    if (open(my $log, '>>:encoding(UTF-8)', File::Spec->catfile($FindBin::Bin, '..', 'logs', 'execution.log'))) {
        print $log "[" . strftime("%Y-%m-%d %H:%M:%S", localtime) . "] [ERROR 500] imprime_ficha_identificacion.pl: $error\n";
        close($log);
    }
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    print qq{<!DOCTYPE html><html lang="es-MX"><head><meta charset="UTF-8"><title>Ficha No Encontrada</title><link rel="stylesheet" href="../css/documentos_clinicos_print.css"></head><body class="doc-viewer-body"><main class="doc-empty-wrap"><div class="doc-empty-card"><h3>Ficha de Identificación No Disponible</h3><p>No se encontró el expediente solicitado.</p><a href="render_expediente_clinico.pl" class="doc-btn-t1 doc-btn-t1-primary">Volver</a></div></main></body></html>};
    exit;
}

sub esc { return utils::org_branding_utils::escape_html($_[0]); }

my ($pac_org) = split(/:/, $p->{tenant} || '');
my $id_org = ($session_data->{id_empresa} && $session_data->{id_empresa} ne '0') ? $session_data->{id_empresa} : ($pac_org || '');
my $org = utils::org_branding_utils::cargar_branding_org($id_org, $session_data->{id_sucursal} || '', '../');
my $fecha_actual = strftime("%d/%m/%Y", localtime);

my $ret_url = utils::org_branding_utils::sanear_return_url($q->param('return_url') || ($ENV{HTTP_REFERER} || ''), "../views/render_expediente_clinico.pl?id=$p->{id}#tab1");
$ret_url =~ s{^\.\./views/}{};

my $org_nom_e = esc($org->{nombre_negocio});
my $org_dom_e = esc($org->{domicilio});
my $org_tel_e = esc($org->{telefono});
my $org_em_e  = esc($org->{email});
my $org_rfc_e = esc($org->{rfc});
my $org_clu_e = esc($org->{clues});
my $org_log_e = esc($org->{logo_url});

my @pie_parts;
push @pie_parts, "<strong>Dirección:</strong> $org_dom_e" if $org_dom_e ne '';
push @pie_parts, "<strong>Teléfono:</strong> $org_tel_e" if $org_tel_e ne '';
push @pie_parts, "<strong>Correo:</strong> $org_em_e" if $org_em_e ne '';
my $pie_org_html = join(' &bull; ', @pie_parts);

print $q->header(-type => 'text/html', -charset => 'UTF-8');
print <<HTML;
<!DOCTYPE html>
<html lang="es-MX">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Ficha de Identificación EXP-$p->{id} | $org_nom_e</title>
    <link rel="icon" type="image/svg+xml" href="../favicon/favicon.svg">
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght\@600;700;800&family=Plus+Jakarta+Sans:wght\@400;600;700;800&family=JetBrains+Mono:wght\@400;600&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap\@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap-icons\@1.11.3/font/bootstrap-icons.css" rel="stylesheet">
    <link rel="stylesheet" href="../css/documentos_clinicos_print.css?v=$^T">
</head>
<body class="doc-viewer-body">
    <header class="doc-mt-shell no-print">
        <div class="doc-mt-tier1">
            <div class="doc-t1-left">
                <a href="@{[esc($ret_url)]}" class="doc-btn-back"><i class="bi bi-arrow-left"></i><span>Volver a Ficha</span></a>
                <div class="doc-t1-identity">
                    <div class="doc-t1-title-row">
                        <i class="bi bi-person-vcard-fill" style="color:#00C0B5;"></i>
                        <h1 class="doc-t1-title">Ficha de Identificación</h1>
                        <span class="doc-t1-folio">EXP-@{[esc($p->{id})]}</span>
                    </div>
                    <div class="doc-t1-sub">@{[esc($p->{nombre})]} &bull; $org_nom_e</div>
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
                <span class="doc-meta-pill is-norm"><i class="bi bi-shield-check"></i> NOM-004-SSA3-2012</span>
                <span class="doc-meta-pill"><i class="bi bi-calendar3"></i> Emisión: $fecha_actual</span>
            </div>
        </div>
    </header>

    <main class="doc-paper-stage">
        <article class="doc-paper-card">
            <div class="doc-org-header">
                <div class="doc-org-brand">
                    <img src="$org_log_e" alt="$org_nom_e" class="doc-org-logo" onerror="this.onerror=null;this.src='../favicon/favicon.svg';">
                    <div>
                        <h2 class="doc-org-title">$org_nom_e</h2>
                        <div class="doc-org-meta">
                            @{[$org_clu_e ne '' ? "CLUES: <strong>$org_clu_e</strong> &bull; " : '']}
                            @{[$org_rfc_e ne '' ? "RFC: <strong>$org_rfc_e</strong> &bull; " : '']}
                            $org_dom_e
                        </div>
                    </div>
                </div>
                <div class="doc-org-folio-col">
                    <span class="doc-norm-tag">EXPEDIENTE CLÍNICO</span>
                    <div class="doc-folio-heading">FICHA DE IDENTIFICACIÓN</div>
                    <div class="doc-folio-meta">EXP-@{[esc($p->{id})]} &bull; $fecha_actual</div>
                </div>
            </div>

            <div class="mb-3">
                <div class="small text-muted fw-bold text-uppercase">Nombre Completo del Paciente</div>
                <div class="fs-4 fw-bold text-dark">@{[esc($p->{nombre})]}</div>
            </div>

            <div class="row g-3">
                <div class="col-md-6"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">RFC / CURP</div><div class="fw-bold">@{[esc($p->{rfc})]} / @{[esc($p->{curp})]}</div></div></div>
                <div class="col-md-6"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">Fecha de Nacimiento</div><div class="fw-bold">@{[esc($p->{fnac})]}</div></div></div>
                <div class="col-md-6"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">Sexo / Grupo Sanguíneo</div><div class="fw-bold">@{[esc($p->{sexo})]} | <span class="text-danger">@{[esc($p->{sangre})]}</span></div></div></div>
                <div class="col-md-6"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">Estado Civil / Nacionalidad</div><div class="fw-bold">@{[esc($p->{estado_civil})]} / @{[esc($p->{nacionalidad})]}</div></div></div>
                <div class="col-12"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">Ocupación</div><div class="fw-bold">@{[esc($p->{ocupacion})]}</div></div></div>
                <div class="col-md-6"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">Correo Electrónico</div><div class="fw-bold">@{[esc($p->{correo})]}</div></div></div>
                <div class="col-md-6"><div class="doc-info-box"><div class="small text-muted fw-bold text-uppercase">Teléfono</div><div class="fw-bold">@{[esc($p->{telefono})]}</div></div></div>
            </div>

            <div class="doc-footer-legal">
                <div>$pie_org_html</div>
                <div><strong>$org_nom_e</strong> &bull; Página 1 de 1</div>
            </div>
        </article>
    </main>
</body>
</html>
HTML

1;
