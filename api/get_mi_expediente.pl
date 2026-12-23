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
use utils::db_manager qw(leer_tabla);
use utils::pacientes_repo qw(buscar_tenants_por_correo);
use utils::tenant_vault qw(leer_tabla_para_sesion);

# Forzamos STDOUT a utf8
binmode STDOUT, ":utf8";

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
my $session_data = check_session();
unless ($session_data->{session_ok}) {
    print "Content-Type: application/json; charset=UTF-8\n\n";
    print JSON::PP->new->utf8(0)->encode({ok => 0, msg => "Sesión caducada."});
    exit;
}

my $correo_paciente = lc($session_data->{uid} // '');
if ($session_data->{role} ne 'Paciente' || !$correo_paciente) {
    print "Content-Type: application/json; charset=UTF-8\n\n";
    print JSON::PP->new->utf8(0)->encode({ok => 0, msg => "Acceso denegado."});
    exit;
}

# 1. Obtener mis IDs vía índice multitenant (O(1) por correo)
my %mis_ids = ();
my @alergias_global = ();
my @padecimientos_global = ();
for my $m (@{ buscar_tenants_por_correo($correo_paciente) }) {
    $mis_ids{$m->{id_paciente}} = 1 if $m->{id_paciente};
}

# 2. Recetas (bóvedas multitenant del paciente)
my @recetas = ();
my %seen_recetas = ();
my $regs_rec = leer_tabla_para_sesion($session_data, 'recetas.dat');
if ($regs_rec) {
    foreach my $r (@$regs_rec) {
        next if @$r < 7;
        if (exists $mis_ids{$r->[2]} && !$seen_recetas{$r->[0]}) {
            $seen_recetas{$r->[0]} = 1;
            push @recetas, {
                id_receta => $r->[0],
                id_consulta => $r->[1],
                fecha => $r->[4],
                folio => $r->[5],
                diagnostico => $r->[6]
            };
        }
    }
}

# 3. Estudios (bóvedas multitenant del paciente)
my @estudios = ();
my %seen_estudios = ();
my $regs_est = leer_tabla_para_sesion($session_data, 'estudios.dat');
if ($regs_est) {
    foreach my $e (@$regs_est) {
        next if @$e < 6;
        if (exists $mis_ids{$e->[1]} && !$seen_estudios{$e->[0]}) {
            $seen_estudios{$e->[0]} = 1;
            push @estudios, {
                id_estudio => $e->[0],
                fecha => $e->[2],
                modalidad => $e->[3],
                descripcion => $e->[4],
                ruta => $e->[5]
            };
        }
    }
}

# 4. Consultas (Solo metadatos, bóvedas multitenant del paciente)
my @consultas = ();
my %seen_consultas = ();
my $regs_cons = leer_tabla_para_sesion($session_data, 'consultas_clinicas.dat');
if ($regs_cons) {
    foreach my $c (@$regs_cons) {
        next if @$c < 5;
        if (exists $mis_ids{$c->[1]} && !$seen_consultas{$c->[0]}) {
            $seen_consultas{$c->[0]} = 1;
            push @consultas, {
                id_consulta => $c->[0],
                fecha_ts => $c->[4]
            };
        }
    }
}

# Ordenamiento
@recetas = sort { $b->{fecha} cmp $a->{fecha} } @recetas;
@estudios = sort { $b->{fecha} cmp $a->{fecha} } @estudios;
@consultas = sort { $b->{fecha_ts} <=> $a->{fecha_ts} } @consultas;

print "Content-Type: application/json; charset=UTF-8\n\n";
print JSON::PP->new->utf8(0)->encode({
    ok => 1,
    recetas => \@recetas,
    estudios => \@estudios,
    consultas => \@consultas
});
exit;
