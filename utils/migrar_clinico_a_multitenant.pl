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
    resolver_dat_dir
    resolver_id_raiz_tenant
);
use utils::tenant_vault qw(
    %TABLAS_CLINICAS_HEADERS
    asegurar_tablas_clinicas_tenant
);

my $dry_run = 0;
my $apply   = 0;

GetOptions(
    'dry-run!' => \$dry_run,
    'apply!'   => \$apply,
) or die "Uso: perl utils/migrar_clinico_a_multitenant.pl [--dry-run | --apply]\n";

$dry_run = 1 if !$dry_run && !$apply;

my $dat_dir = resolver_dat_dir();

# 1. Construir mapas de pertenencia: orgs raíz, usuarios -> org raíz, pacientes -> org raíz, campañas -> org raíz
my %orgs_raiz  = ();
my %org_by_uid = ();
my %org_by_pid = ();
my %org_by_cmp = ();

my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');
if (-e $neg_file && open(my $nf, '<:encoding(UTF-8)', $neg_file)) {
    <$nf>;
    while (my $ln = <$nf>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @c = split /\|/, $ln, -1;
        next unless @c >= 3;
        my $cid  = $c[0] // ''; $cid =~ s/^\s+|\s+$//g;
        my $mat  = $c[2] // '0'; $mat =~ s/^\s+|\s+$//g;
        my $raiz = ($mat ne '' && $mat ne '0') ? $mat : $cid;
        $orgs_raiz{$raiz} = 1 if $raiz ne '';
    }
    close($nf);
}

my $usr_file = File::Spec->catfile($dat_dir, 'usuarios.dat');
if (-e $usr_file && open(my $uf, '<:encoding(UTF-8)', $usr_file)) {
    <$uf>;
    while (my $ln = <$uf>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @u = split /!/, $ln, -1;
        next unless @u >= 7;
        my $uid = $u[0] // '';
        my ($u_org) = split /:/, ($u[6] // '');
        $u_org //= '0';
        my $raiz = resolver_id_raiz_tenant($u_org, $dat_dir);
        $org_by_uid{$uid} = $raiz if $uid ne '' && $raiz ne '0';
    }
    close($uf);
}

my $cmp_file = File::Spec->catfile($dat_dir, 'campanas_comunicacion.dat');
if (-e $cmp_file && open(my $cf, '<:encoding(UTF-8)', $cmp_file)) {
    <$cf>;
    while (my $ln = <$cf>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @f = split /\|/, $ln, -1;
        next unless @f >= 7;
        my $cid   = $f[0] // '';
        my $c_org = $f[6] // '0';
        my $raiz  = resolver_id_raiz_tenant($c_org, $dat_dir);
        $org_by_cmp{$cid} = $raiz if $cid ne '' && $raiz ne '0';
    }
    close($cf);
}

# Cargar mapa de pacientes desde bóvedas existentes + índice + legado
my $tenants_root = File::Spec->catdir($dat_dir, 'tenants');
if (-d $tenants_root && opendir(my $dh, $tenants_root)) {
    for my $entry (sort readdir($dh)) {
        next if $entry =~ /^\./;
        $orgs_raiz{$entry} = 1;
        my $pf = File::Spec->catfile($tenants_root, $entry, 'pacientes.dat');
        if (-e $pf && open(my $fh, '<:encoding(UTF-8)', $pf)) {
            <$fh>;
            while (my $ln = <$fh>) {
                $ln =~ s/\r?\n$//;
                next if $ln =~ /^\s*$/;
                my ($pid) = split /\|/, $ln, 2;
                $org_by_pid{$pid} = $entry if defined $pid && $pid ne '';
            }
            close($fh);
        }
    }
    closedir($dh);
}
my $leg_pac = File::Spec->catfile($dat_dir, 'pacientes.dat');
if (-e $leg_pac && open(my $fh, '<:encoding(UTF-8)', $leg_pac)) {
    <$fh>;
    while (my $ln = <$fh>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @f = split /\|/, $ln, -1;
        my $pid = $f[0] // '';
        next if $pid eq '' || exists $org_by_pid{$pid};
        my ($po) = split /:/, ($f[13] // '');
        $org_by_pid{$pid} = resolver_id_raiz_tenant($po // '0', $dat_dir);
    }
    close($fh);
}

sub resolve_org_clean {
    my ($cand_org, $cand_pid, $cand_uid) = @_;
    if (defined $cand_org && $cand_org ne '' && $cand_org ne '0' && $cand_org ne 'ORG-000') {
        my ($first) = split /:/, $cand_org;
        $first //= '';
        $first =~ s/^\s+|\s+$//g;
        if ($first =~ /^\d+$/) {
            my $r = resolver_id_raiz_tenant($first, $dat_dir);
            return $r if $r ne '' && $r ne '0' && exists $orgs_raiz{$r};
        }
    }
    if (defined $cand_pid && $cand_pid ne '' && exists $org_by_pid{$cand_pid} && $org_by_pid{$cand_pid} ne '0') {
        return $org_by_pid{$cand_pid};
    }
    if (defined $cand_uid && $cand_uid ne '' && exists $org_by_uid{$cand_uid} && $org_by_uid{$cand_uid} ne '0') {
        return $org_by_uid{$cand_uid};
    }
    return '0';
}

my %resolvers = (
    'citas.dat'              => sub { my $c = shift; resolve_org_clean($c->[14], $c->[2], $c->[1]) },
    'rentas_espacios.dat'    => sub { my $c = shift; resolve_org_clean($c->[17] || $c->[8], '', $c->[1]) },
    'consultas_clinicas.dat' => sub { my $c = shift; resolve_org_clean('', $c->[1], $c->[3]) },
    'consulta_draft.dat'     => sub { my $c = shift; resolve_org_clean('', $c->[1], $c->[3]) },
    'recetas.dat'            => sub { my $c = shift; resolve_org_clean('', $c->[2], $c->[3]) },
    'consentimientos.dat'    => sub { my $c = shift; resolve_org_clean('', $c->[2], $c->[3]) },
    'tratamientos.dat'       => sub { my $c = shift; resolve_org_clean('', $c->[1], $c->[6]) },
    'odontogramas.dat'       => sub { my $c = shift; resolve_org_clean('', $c->[0], '') },
    'estudios.dat'           => sub { my $c = shift; resolve_org_clean('', $c->[1], '') },
    'archivos_pacientes.dat' => sub { my $c = shift; resolve_org_clean($c->[2], $c->[1], $c->[10]) },
    'quirofano.dat'          => sub { my $c = shift; resolve_org_clean($c->[1], $c->[2], $c->[3]) },
    'historial_correos.dat'  => sub {
        my $c = shift;
        my $p1 = $c->[1] // '';
        if ($p1 =~ /^(CMP_\d+_\d+)/ && exists $org_by_cmp{$1}) {
            return $org_by_cmp{$1};
        }
        return resolve_org_clean('', $p1, '');
    },
);

my @tablas = sort keys %TABLAS_CLINICAS_HEADERS;
my %plan_data   = (); # tabla => { org => [ lines ] }
my %plan_totals = (); # tabla => total_read
my %plan_hdr    = (); # tabla => header_real

print "===================================================================\n";
print " PARTICIONAMIENTO MULTITENANT FASE 2A — BLOQUE CLÍNICO & AGENDA\n";
print " Modo: " . ($apply ? "APPLY (EJECUCIÓN REAL)" : "DRY-RUN (SIMULACIÓN)") . "\n";
print "===================================================================\n";

for my $tbl (@tablas) {
    my $src = File::Spec->catfile($dat_dir, $tbl);
    $plan_data{$tbl}   = {};
    $plan_totals{$tbl} = 0;
    $plan_hdr{$tbl}    = $TABLAS_CLINICAS_HEADERS{$tbl};

    if (-e $src && open(my $fh, '<:encoding(UTF-8)', $src)) {
        my $first = 1;
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            if ($first) {
                if ($ln ne '') {
                    my $c_src = scalar(split /\|/, $ln, -1);
                    my $c_can = scalar(split /\|/, $plan_hdr{$tbl}, -1);
                    $plan_hdr{$tbl} = $ln if $c_src >= $c_can;
                }
                $first = 0;
                next;
            }
            next if $ln =~ /^\s*$/;
            my @cols = split /\|/, $ln, -1;
            # Normalizar fila recorrida histórica en citas.dat (estado duplicado en col 9)
            if ($tbl eq 'citas.dat' && @cols == 16 && ($cols[9] // '') =~ /^Consulta en proceso$/i && ($cols[14] // '') !~ /^\d+$/ && ($cols[15] // '') =~ /^\d+$/) {
                splice(@cols, 9, 1); # quita estado duplicado en col 9
                push @cols, '';      # restaura col 15 (elaborado_por)
                $ln = join('|', @cols);
            }
            my $org  = $resolvers{$tbl}->(\@cols);
            $orgs_raiz{$org} = 1 if $org ne '0';
            push @{ $plan_data{$tbl}{$org} }, $ln;
            $plan_totals{$tbl}++;
        }
        close($fh);
    }

    my @dist = map { "$_:" . scalar(@{ $plan_data{$tbl}{$_} }) } sort keys %{ $plan_data{$tbl} };
    printf "  %-24s : %4d filas | %s\n", $tbl, $plan_totals{$tbl}, (@dist ? join(', ', @dist) : '(vacía)');
}
print "===================================================================\n";

if (!$apply) {
    print "Ejecute con --apply para materializar las 12 tablas clínicas en dat/tenants/<ID_ORG>/.\n";
    exit 0;
}

# Respaldo previo
my $stamp = strftime("%Y%m%d_%H%M%S", localtime);
my $bdir  = File::Spec->catdir($dat_dir, 'backups', "multitenant_fase2a_${stamp}");
make_path($bdir);
for my $tbl (@tablas) {
    my $src = File::Spec->catfile($dat_dir, $tbl);
    copy($src, File::Spec->catfile($bdir, $tbl)) if -e $src;
}
print "[OK] Respaldo creado en: $bdir\n";

# Asegurar bóvedas para todas las organizaciones raíz (y '0' solo si tiene filas huérfanas)
my %orgs_finales = %orgs_raiz;
for my $tbl (@tablas) {
    for my $o (keys %{ $plan_data{$tbl} }) {
        $orgs_finales{$o} = 1;
    }
}

for my $org (sort keys %orgs_finales) {
    asegurar_tablas_clinicas_tenant($org, $dat_dir);
}

# Escribir tablas y verificar invariante exacta por tabla
for my $tbl (@tablas) {
    my $written = 0;
    for my $org (sort keys %orgs_finales) {
        my $dst  = File::Spec->catfile($dat_dir, 'tenants', $org, $tbl);
        my $rows = $plan_data{$tbl}{$org} || [];
        open(my $out, '>:encoding(UTF-8)', $dst) or die "No se pudo escribir $dst: $!\n";
        print $out "$plan_hdr{$tbl}\n";
        print $out "$_\n" for @$rows;
        close($out);
        $written += scalar(@$rows);
    }
    die "ERROR INVARIANTE en $tbl: written=$written != read=$plan_totals{$tbl}!\n"
        unless $written == $plan_totals{$tbl};
}

print "[OK] Invariante 100% verificado en las 12 tablas clínicas sobre " . scalar(keys %orgs_finales) . " bóveda(s).\n";
exit 0;
