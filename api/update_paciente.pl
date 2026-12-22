#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP;
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::pacientes_repo qw(leer_pacientes_tenant actualizar_pacientes_tenant);

my $q  = CGI->new;
my $sd = check_session($q);

binmode(STDOUT, ":utf8");
print $q->header(-type => "application/json", -charset => "utf-8");

unless ($sd->{session_ok}) {
    print JSON::PP->new->utf8(0)->encode({ status => 'error', message => 'Sesión no autorizada.' });
    exit;
}

my $role = $sd->{role} // '';
if ($role =~ /Administrador Global/i || $role =~ /^Paciente$/i || $role !~ /Administrador|Recepcion|Medico|Asistente|Soporte/i) {
    print JSON::PP->new->utf8(0)->encode({ status => 'error', message => 'Acceso denegado.' });
    exit;
}

my $id = $q->param('id_paciente') || '';
unless ($id) {
    print JSON::PP->new->utf8(0)->encode({ status => 'error', message => "ID de paciente no proporcionado." });
    exit;
}

my $mi_org    = $sd->{id_empresa} // '0';
my $registros = leer_pacientes_tenant($mi_org);
my @nuevos;
my $actualizado = 0;
my $linea_upd   = '';

foreach my $f (@$registros) {
    if (@$f > 1 && $f->[0] eq $id) {
        my ($org_pac) = split(/:/, $f->[13] // '');
        $org_pac //= '';
        if ($org_pac eq $mi_org || ($mi_org eq '0' && $org_pac eq '')) {
            $f->[2]  = $q->param('nombre')       // $f->[2];
            $f->[3]  = uc($q->param('rfc')       // $f->[3]);
            $f->[4]  = uc($q->param('curp')      // $f->[4]);
            $f->[5]  = lc($q->param('email')     // $f->[5]);
            $f->[6]  = $q->param('f_nac')        // $f->[6];
            $f->[7]  = $q->param('sexo')         // $f->[7];
            $f->[8]  = $q->param('ocupacion')    // $f->[8];
            $f->[9]  = $q->param('e_civil')      // $f->[9];
            $f->[10] = $q->param('nacionalidad') // $f->[10];
            $f->[11] = $q->param('sangre')       // $f->[11];
            $f->[12] = $q->param('telefono')     // $f->[12];
            while (@$f < 14) { push @$f, ''; }
            $f->[14] = 'ACTIVO' if !defined $f->[14] || $f->[14] eq '';
            $linea_upd   = join("|", @$f[0..14]);
            $actualizado = 1;
            push @nuevos, $linea_upd;
            next;
        }
    }
    push @nuevos, join("|", @$f);
}

if ($actualizado) {
    actualizar_pacientes_tenant($mi_org, \@nuevos, sync_id => $id, sync_line => $linea_upd);
    print JSON::PP->new->utf8(0)->encode({ status => 'success', message => "Expediente sincronizado correctamente." });
} else {
    print JSON::PP->new->utf8(0)->encode({ status => 'error', message => "Registro $id no encontrado en tu organización." });
}
exit;
