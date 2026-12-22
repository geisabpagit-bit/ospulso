#!/usr/bin/perl
use strict;
use warnings;
use utf8;
use open qw(:std :utf8);
use Getopt::Long;
use File::Spec;
use File::Path qw(make_path);
use File::Copy qw(copy);
use FindBin;
use POSIX qw(strftime);

use lib File::Spec->catdir($FindBin::Bin, '..');
use utils::pacientes_repo qw(
    PACIENTES_HEADER
    ANTECEDENTES_HEADER
    DOMICILIO_HEADER
    resolver_dat_dir
    resolver_id_raiz_tenant
    asegurar_boveda_tenant
    reconstruir_indice_portal
);

my $dry_run = 0;
my $apply   = 0;

GetOptions(
    'dry-run!' => \$dry_run,
    'apply!'   => \$apply,
) or die "Uso: perl utils/migrar_pacientes_a_multitenant.pl [--dry-run | --apply]\n";

$dry_run = 1 if !$dry_run && !$apply;

my $dat_dir  = resolver_dat_dir();
my $pac_file = File::Spec->catfile($dat_dir, 'pacientes.dat');
my $ant_file = File::Spec->catfile($dat_dir, 'pacientes_antecedentes.dat');
my $dom_file = File::Spec->catfile($dat_dir, 'pacientes_domicilio.dat');
my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');

die "No existe $pac_file\n" unless -e $pac_file;

# 1. Identificar todas las organizaciones raíz registradas en negocios.dat
my %orgs_registradas = ();
if (-e $neg_file && open(my $nf, '<:encoding(UTF-8)', $neg_file)) {
    <$nf>;
    while (my $ln = <$nf>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @c = split /\|/, $ln, -1;
        next unless @c >= 3;
        my $cid = $c[0] // ''; $cid =~ s/^\s+|\s+$//g;
        my $mat = $c[2] // '0'; $mat =~ s/^\s+|\s+$//g;
        my $raiz = ($mat ne '' && $mat ne '0') ? $mat : $cid;
        $orgs_registradas{$raiz} = 1 if $raiz ne '';
    }
    close($nf);
}

# 2. Leer pacientes.dat y agrupar por ID_RAIZ del tenant
my %pac_by_org  = (); # id_raiz => [ lines ]
my %org_by_pid  = (); # id_paciente => id_raiz
my $total_pac   = 0;

open(my $pf, '<:encoding(UTF-8)', $pac_file) or die "No se pudo abrir $pac_file: $!\n";
while (my $ln = <$pf>) {
    $ln =~ s/\r?\n$//;
    next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
    my @f = split /\|/, $ln, -1;
    next unless @f >= 6;
    my $pid = $f[0] // '';
    next if $pid eq '';

    my $tenant = $f[13] // '';
    my ($p_org) = split /:/, $tenant;
    $p_org //= '0';
    my $id_raiz = resolver_id_raiz_tenant($p_org, $dat_dir);

    # Normalizar a 15 columnas (agregar ESTATUS=ACTIVO si faltaba)
    while (@f < 14) { push @f, ''; }
    $f[14] = 'ACTIVO' if !defined $f[14] || $f[14] eq '';

    push @{$pac_by_org{$id_raiz}}, join('|', @f[0..14]);
    $org_by_pid{$pid} = $id_raiz;
    $orgs_registradas{$id_raiz} = 1;
    $total_pac++;
}
close($pf);

# 3. Particionar pacientes_antecedentes.dat según org_by_pid (ignorando huérfanos sin paciente vivo)
my %ant_by_org   = ();
my $total_ant    = 0;
my $ant_huerfanos = 0;

if (-e $ant_file && open(my $af, '<:encoding(UTF-8)', $ant_file)) {
    while (my $ln = <$af>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
        my @f = split /\|/, $ln, -1;
        my $pid = $f[0] // '';
        next if $pid eq '';
        if (exists $org_by_pid{$pid}) {
            push @{$ant_by_org{$org_by_pid{$pid}}}, $ln;
            $total_ant++;
        } else {
            $ant_huerfanos++;
        }
    }
    close($af);
}

# 4. Particionar pacientes_domicilio.dat según org_by_pid
my %dom_by_org    = ();
my $total_dom     = 0;
my $dom_huerfanos = 0;

if (-e $dom_file && open(my $df, '<:encoding(UTF-8)', $dom_file)) {
    while (my $ln = <$df>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
        my @f = split /\|/, $ln, -1;
        my $pid = $f[0] // '';
        next if $pid eq '';
        if (exists $org_by_pid{$pid}) {
            push @{$dom_by_org{$org_by_pid{$pid}}}, $ln;
            $total_dom++;
        } else {
            $dom_huerfanos++;
        }
    }
    close($df);
}

print "================================================================\n";
print " PARTICIONAMIENTO MULTITENANT DE PACIENTES (dat/tenants/<ORG>/)\n";
print " Modo: " . ($apply ? "APPLY (EJECUCIÓN REAL)" : "DRY-RUN (SIMULACIÓN)") . "\n";
print "================================================================\n";
print "Pacientes totales leídos      : $total_pac\n";
print "Antecedentes vinculados       : $total_ant (huérfanos omitidos: $ant_huerfanos)\n";
print "Domicilios vinculados         : $total_dom (huérfanos omitidos: $dom_huerfanos)\n";
print "----------------------------------------------------------------\n";
for my $org (sort keys %orgs_registradas) {
    my $np = scalar(@{$pac_by_org{$org} || []});
    my $na = scalar(@{$ant_by_org{$org} || []});
    my $nd = scalar(@{$dom_by_org{$org} || []});
    printf "  Tenant %-10s : %5d pacientes | %5d antecedentes | %4d domicilios\n", $org, $np, $na, $nd;
}
print "================================================================\n";

if (!$apply) {
    print "Ejecute con --apply para materializar dat/tenants/<ID_ORG>/ e indice_pacientes_portal.dat.\n";
    exit 0;
}

# Respaldo previo
my $stamp = strftime("%Y%m%d_%H%M%S", localtime);
my $bdir  = File::Spec->catdir($dat_dir, 'backups', "multitenant_pacientes_${stamp}");
make_path($bdir);
for my $f ('pacientes.dat', 'pacientes_antecedentes.dat', 'pacientes_domicilio.dat', 'contador_pacientes.dat') {
    my $src = File::Spec->catfile($dat_dir, $f);
    copy($src, File::Spec->catfile($bdir, $f)) if -e $src;
}
print "[OK] Respaldo creado en: $bdir\n";

# Escribir bóveda por tenant
my $verif_pac = 0;
my $verif_ant = 0;
my $verif_dom = 0;

for my $org (sort keys %orgs_registradas) {
    my $vault = asegurar_boveda_tenant($org, $dat_dir);

    my $p_arr = $pac_by_org{$org} || [];
    open(my $op, '>:encoding(UTF-8)', $vault->{pacientes}) or die $!;
    print $op PACIENTES_HEADER . "\n";
    print $op "$_\n" for @$p_arr;
    close($op);
    $verif_pac += scalar(@$p_arr);

    my $a_arr = $ant_by_org{$org} || [];
    open(my $oa, '>:encoding(UTF-8)', $vault->{antecedentes}) or die $!;
    print $oa ANTECEDENTES_HEADER . "\n";
    print $oa "$_\n" for @$a_arr;
    close($oa);
    $verif_ant += scalar(@$a_arr);

    my $d_arr = $dom_by_org{$org} || [];
    open(my $od, '>:encoding(UTF-8)', $vault->{domicilio}) or die $!;
    print $od DOMICILIO_HEADER . "\n";
    print $od "$_\n" for @$d_arr;
    close($od);
    $verif_dom += scalar(@$d_arr);
}

die "ERROR INVARIANTE: verif_pac=$verif_pac != total_pac=$total_pac!\n" unless $verif_pac == $total_pac;
die "ERROR INVARIANTE: verif_ant=$verif_ant != total_ant=$total_ant!\n" unless $verif_ant == $total_ant;
die "ERROR INVARIANTE: verif_dom=$verif_dom != total_dom=$total_dom!\n" unless $verif_dom == $total_dom;

my $idx_count = reconstruir_indice_portal($dat_dir);
print "[OK] Invariante verificado: $verif_pac pacientes, $verif_ant antecedentes, $verif_dom domicilios particionados.\n";
print "[OK] Índice Portal Paciente / QR generado: dat/indice_pacientes_portal.dat ($idx_count entradas).\n";
exit 0;
