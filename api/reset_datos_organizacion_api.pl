#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON;
use FindBin;
use File::Spec;
use Fcntl qw(:flock);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'quirofano_purge_utils.pl');
use utils::pacientes_repo qw(leer_pacientes_tenant);
use utils::tenant_vault qw(resolver_tabla_tenant);

binmode STDOUT, ':raw';

my $q = CGI->new;
my $sd = check_session($q);

print $q->header(-type => 'application/json', -charset => 'UTF-8');

# 1. Validación de Sesión y RBAC
unless ($sd->{session_ok}) {
    print encode_json({ success => 0, error => 'Sesión inválida o expirada.' });
    exit;
}

my $role = $sd->{role} || '';
my $id_empresa = $sd->{id_empresa};
$id_empresa = '0' if (!defined $id_empresa || $id_empresa eq '');

unless ($role eq 'Administrador Organizacion') {
    print encode_json({ success => 0, error => 'Acceso denegado. Se requieren permisos de Administrador de Organización.' });
    exit;
}

my $action = $q->param('action') // $q->param('accion') // '';
if ($action eq 'scan_orphans' || $action eq 'purge_orphans') {
    my $ejecutar = ($action eq 'purge_orphans') ? 1 : 0;

    my @uids_list;
    my $uids_raw = $q->param('uids') // '';
    if ($uids_raw ne '') {
        if ($uids_raw =~ /^\s*\[/) {
            eval {
                my $arr = decode_json($uids_raw);
                @uids_list = @$arr if ref($arr) eq 'ARRAY';
            };
        } else {
            @uids_list = grep { $_ ne '' } split(/\|\|/, $uids_raw);
        }
    }

    my @modulos_list;
    my $modulos_raw = $q->param('modulos') // '';
    if ($modulos_raw ne '') {
        @modulos_list = grep { $_ ne '' } split(/,/, $modulos_raw);
    }

    my $res_h = utils::quirofano_purge_utils::auditar_y_purgar_huerfanos_org(
        $id_empresa,
        $ejecutar,
        scalar(@uids_list) ? \@uids_list : undef,
        scalar(@modulos_list) ? \@modulos_list : undef
    );
    my $purgados = $res_h->{total_purgados} // $res_h->{total_huerfanos} // 0;
    print encode_json({
        success         => 1,
        ok              => 1,
        ejecutado       => $res_h->{ejecutado},
        total_huerfanos => $res_h->{total_huerfanos},
        total_purgados  => $purgados,
        huerfanos       => $res_h->{huerfanos},
        msg             => $ejecutar
            ? "Purga forense completada: se eliminaron $purgados registro(s)/archivo(s) huérfano(s) sin afectar datos activos."
            : "Auditoría completada: se detectaron $res_h->{total_huerfanos} registro(s)/archivo(s) huérfano(s)."
    });
    exit;
}

my $id_raiz = catalogo_org_utils::resolver_id_raiz_catalogo($id_empresa);
my $dat_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat');

# Resolver CLUE de la organización
my $org_clues = '';
if ($id_empresa eq '0') {
    $org_clues = 'QTSMP000116';
} else {
    my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');
    if (-e $neg_file && open(my $fn, '<:encoding(UTF-8)', $neg_file)) {
        <$fn>;
        while (my $line = <$fn>) {
            chomp $line;
            my @f = split(/\|/, $line, -1);
            if ($f[0] eq $id_empresa) {
                $org_clues = $f[18] // '';
                last;
            }
        }
        close $fn;
    }
}
$org_clues ||= 'QTSMP000116' if ($id_empresa eq '0');

# Detección de Capacidades SaaS y Tipo de Organización
my $tipo_organizacion = 'Clínica';
my $has_pacientes_estado = 0;
my $cfg_file = File::Spec->catfile($dat_dir, 'negocios_config.dat');
if (-e $cfg_file && open(my $fh_cfg, '<:encoding(UTF-8)', $cfg_file)) {
    my $cnt = 0;
    while (my $line = <$fh_cfg>) {
        $cnt++;
        $line =~ s/\R//g;
        next if $cnt == 1 || $line =~ /^\s*$/;
        my @f = split(/\|/, $line);
        if ($f[0] eq $id_empresa) {
            if ($f[1] eq 'TIPO_ORGANIZACION') { $tipo_organizacion = $f[2] // 'Clínica'; }
            elsif ($f[1] eq 'PACIENTES_ESTADO') { $has_pacientes_estado = ($f[2] eq '1') ? 1 : 0; }
        }
    }
    close $fh_cfg;
}

my $has_clue = ($org_clues ne '' && $org_clues ne 'No asignada' && $org_clues ne '0') ? 1 : 0;
my $es_consultorio_ind = ($tipo_organizacion eq 'Consultorio Individual' || $tipo_organizacion eq 'Consultorio Compartido') ? 1 : 0;
# Los folios públicos y personalización solo aplican con CLUE y PACIENTES_ESTADO activo
my $maneja_folios_publicos = ($has_clue && $has_pacientes_estado && !$es_consultorio_ind) ? 1 : 0;

# Parámetros de entrada
my $folio_priv_inicio = int($q->param('folio_privados') || 1);
$folio_priv_inicio = 1 if ($folio_priv_inicio < 1);

my $folio_pub_inicio  = 1;
if ($maneja_folios_publicos) {
    $folio_pub_inicio  = int($q->param('folio_publicos') || 1);
    $folio_pub_inicio  = 1 if ($folio_pub_inicio < 1);
}

my $confirmacion = uc($q->param('confirmacion') || '');
unless ($confirmacion eq 'CONFIRMAR' || $confirmacion eq 'RESETEAR') {
    print encode_json({ success => 0, error => 'Debe escribir la palabra CONFIRMAR para autorizar la purga de datos.' });
    exit;
}

# 2. Identificar usuarios y médicos pertenecientes a esta organización (para filtrar consultas, citas y estado de cuenta)
# NOTA: En usuarios.dat NO se borra a ningún usuario ni médico del catálogo.
my %uids_org;
my $usr_file = File::Spec->catfile($dat_dir, 'usuarios.dat');
if (-e $usr_file && open(my $fu, '<:encoding(UTF-8)', $usr_file)) {
    <$fu>; # cabecera
    while (my $line = <$fu>) {
        chomp $line;
        next if $line =~ /^\s*$/;
        my @u = split(/!/, $line, -1);
        my $u_id = $u[0];
        my $u_nom = $u[1] // '';
        my $u_neg = $u[6] // '';
        my ($u_biz) = split(/:/, $u_neg);
        $u_biz //= '';
        if ($u_biz eq $id_empresa || ($id_empresa eq '0' && ($u_biz eq '0' || $u_biz eq ''))) {
            $uids_org{$u_id} = 1 if (defined $u_id && $u_id ne '');
            $uids_org{$u_nom} = 1 if (defined $u_nom && $u_nom ne '');
        }
    }
    close $fu;
}

# Incluir catálogo de médicos de la CLUE de la organización (si aplica)
if ($org_clues && $org_clues ne 'No asignada' && $org_clues ne '0') {
    my $med_cat_file = File::Spec->catfile($dat_dir, 'catalogos_CLUE', $org_clues, "medicos_${org_clues}.dat");
    if (-e $med_cat_file && open(my $fm, '<:encoding(UTF-8)', $med_cat_file)) {
        <$fm>; # cabecera
        while (my $line = <$fm>) {
            chomp $line; next if $line =~ /^\s*$/;
            my @m = split(/\|/, $line, -1);
            $uids_org{$m[0]} = 1 if (defined $m[0] && $m[0] ne '');
            $uids_org{$m[2]} = 1 if (defined $m[2] && $m[2] ne '');
        }
        close $fm;
    }
}

# Incluir médicos de la organización si tiene archivo medicos_${id_raiz}.dat
my $med_org_file = File::Spec->catfile($dat_dir, "medicos_${id_raiz}.dat");
if (-e $med_org_file && open(my $fmo, '<:encoding(UTF-8)', $med_org_file)) {
    <$fmo>;
    while (my $line = <$fmo>) {
        chomp $line; next if $line =~ /^\s*$/;
        my @m = split(/\|/, $line, -1);
        $uids_org{$m[0]} = 1 if (defined $m[0] && $m[0] ne '');
        $uids_org{$m[2]} = 1 if (defined $m[2] && $m[2] ne '');
    }
    close $fmo;
}

# Mapear pacientes de la organización para garantizar purga de cuentas por cobrar en estado_cuenta.dat
my %pacientes_org;
if ($org_clues && $org_clues ne 'No asignada' && $org_clues ne '0') {
    my $priv_file = File::Spec->catfile($dat_dir, 'catalogos_CLUE', $org_clues, "pacientes_privados_${org_clues}.dat");
    if (-e $priv_file && open(my $fhp, '<:encoding(UTF-8)', $priv_file)) {
        <$fhp>;
        while (my $line = <$fhp>) {
            chomp $line; next if $line =~ /^\s*$/;
            my @p = split(/\|/, $line, -1);
            $pacientes_org{$p[0]} = 1 if (defined $p[0] && $p[0] ne '');
        }
        close $fhp;
    }
    my $emp_file = File::Spec->catfile($dat_dir, 'catalogos_CLUE', $org_clues, "empleadosmun_${org_clues}.dat");
    if (-e $emp_file && open(my $fhe, '<:encoding(UTF-8)', $emp_file)) {
        <$fhe>;
        while (my $line = <$fhe>) {
            chomp $line; next if $line =~ /^\s*$/;
            my @e = split(/!/, $line, -1);
            if (@e >= 2 && $e[0] ne '$c_clinumempleado') {
                $pacientes_org{"EMP-$e[0]"} = 1;
                $pacientes_org{$e[0]} = 1;
            }
        }
        close $fhe;
    }
}

# Mapear pacientes del directorio del tenant (bóveda multitenant)
for my $p (@{ leer_pacientes_tenant($id_empresa, dat_dir => $dat_dir) }) {
    my $p_id   = $p->[0] // '';
    my $m_id   = $p->[1] // '';
    my $tenant = $p->[13] // '';
    my ($p_org) = split(/:/, $tenant);
    $p_org //= $tenant;
    if ($p_org eq $id_empresa || ($id_empresa eq '0' && ($p_org eq '0' || $p_org eq '')) || ($m_id ne '' && $uids_org{$m_id})) {
        $pacientes_org{$p_id} = 1 if $p_id ne '';
    }
}

# Función auxiliar para determinar si un registro transaccional pertenece a la organización a resetear
sub es_registro_de_org {
    my ($m_id) = @_;
    $m_id //= '';
    $m_id =~ s/^\s+|\s+$//g;
    return 0 if ($m_id eq '');
    
    # 1. Pertenencia por mapeo estricto de usuario o médico
    return 1 if ($uids_org{$m_id});
    
    # 2. Casos legacy en organización 0 (si el médico es 0 o 1 y no pertenece a otro tenant)
    if ($id_empresa eq '0' && ($m_id eq '0' || $m_id eq '1')) {
        return 1;
    }
    
    return 0;
}

eval {
    # 3. Purga en folios_recibos_privados.dat
    my $priv_rec_file = File::Spec->catfile($dat_dir, 'folios_recibos_privados.dat');
    if (-e $priv_rec_file && open(my $fh_rp, '<:encoding(UTF-8)', $priv_rec_file)) {
        my @lines = <$fh_rp>;
        close $fh_rp;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $neg = $c[2] // '';
            # Si no es de esta empresa, se conserva
            if ($neg ne $id_empresa && !($id_empresa eq '0' && ($neg eq '0' || $neg eq ''))) {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $priv_rec_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    # 4. Purga en folios_recibos_publicos.dat
    my $pub_rec_file = File::Spec->catfile($dat_dir, 'folios_recibos_publicos.dat');
    if (-e $pub_rec_file && open(my $fh_rpub, '<:encoding(UTF-8)', $pub_rec_file)) {
        my @lines = <$fh_rpub>;
        close $fh_rpub;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $neg = $c[2] // '';
            if ($neg ne $id_empresa && !($id_empresa eq '0' && ($neg eq '0' || $neg eq ''))) {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $pub_rec_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    # 5. Purga en estado_cuenta.dat
    my $edo_file = File::Spec->catfile($dat_dir, 'estado_cuenta.dat');
    if (-e $edo_file && open(my $fh_edo, '<:encoding(UTF-8)', $edo_file)) {
        my @lines = <$fh_edo>;
        close $fh_edo;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            # c[2]: ID_PACIENTE, c[9]: ID_MEDICO
            my $p_id = $c[2] // '';
            my $m_id = $c[9] // '';
            my $es_de_esta_org = (es_registro_de_org($m_id) || ($p_id ne '' && $pacientes_org{$p_id})) ? 1 : 0;
            push @conservar, $l unless $es_de_esta_org;
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $edo_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    # 6. Purga en citas.dat (bóveda multitenant)
    my $citas_file = resolver_tabla_tenant($id_empresa, 'citas.dat', dat_dir => $dat_dir);
    if (-e $citas_file && open(my $fh_cit, '<:encoding(UTF-8)', $citas_file)) {
        my @lines = <$fh_cit>;
        close $fh_cit;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $m_id = $c[1] // '';
            if (!es_registro_de_org($m_id)) {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $citas_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    # 7. Purga en consultas_clinicas.dat, recetas.dat, consentimientos.dat, consulta_draft.dat (bóveda multitenant)
    foreach my $fn_clinica ('consultas_clinicas.dat', 'recetas.dat', 'consentimientos.dat', 'consulta_draft.dat') {
        my $path_clin = resolver_tabla_tenant($id_empresa, $fn_clinica, dat_dir => $dat_dir);
        if (-e $path_clin && open(my $fh_cl, '<:encoding(UTF-8)', $path_clin)) {
            my @lines = <$fh_cl>;
            close $fh_cl;
            my $cab = shift @lines;
            chomp $cab if defined $cab;
            my @conservar;
            foreach my $l (@lines) {
                chomp $l; next if $l =~ /^\s*$/;
                my @c = split(/\|/, $l, -1);
                my $m_id = $c[3] // '';
                if (!es_registro_de_org($m_id)) {
                    push @conservar, $l;
                }
            }
            if (open(my $fh_out, '>:encoding(UTF-8)', $path_clin)) {
                flock($fh_out, LOCK_EX);
                print $fh_out "$cab\n" if defined $cab;
                print $fh_out "$_\n" foreach @conservar;
                close $fh_out;
            }
        }
    }

    # 8. Purga en gastos.dat
    my $gastos_file = File::Spec->catfile($dat_dir, 'gastos.dat');
    if (-e $gastos_file && open(my $fh_g, '<:encoding(UTF-8)', $gastos_file)) {
        my @lines = <$fh_g>;
        close $fh_g;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $m_neg = $c[11] // '';
            my $creador = $c[10] // '';

            my $es_de_esta_org = 0;
            if (defined $m_neg && $m_neg ne '') {
                $es_de_esta_org = ($m_neg eq $id_empresa || ($id_empresa eq '0' && $m_neg eq '0')) ? 1 : 0;
            } else {
                $es_de_esta_org = es_registro_de_org($creador);
            }

            push @conservar, $l unless $es_de_esta_org;
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $gastos_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    # 9. Purga en cotizaciones.dat, cotizaciones_items.dat, tratamientos.dat, estudios.dat
    my %cots_purgadas;
    my $cot_file = File::Spec->catfile($dat_dir, 'cotizaciones.dat');
    if (-e $cot_file && open(my $fh_cot, '<:encoding(UTF-8)', $cot_file)) {
        my @lines = <$fh_cot>;
        close $fh_cot;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $id_cot = $c[0] // '';
            my $m_id   = $c[5] // '';
            if (es_registro_de_org($m_id)) {
                $cots_purgadas{$id_cot} = 1 if $id_cot;
            } else {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $cot_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    my $coti_file = File::Spec->catfile($dat_dir, 'cotizaciones_items.dat');
    if (%cots_purgadas && -e $coti_file && open(my $fh_coti, '<:encoding(UTF-8)', $coti_file)) {
        my @lines = <$fh_coti>;
        close $fh_coti;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $id_cot = $c[0] // '';
            if (!$cots_purgadas{$id_cot}) {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $coti_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    my $trat_file = resolver_tabla_tenant($id_empresa, 'tratamientos.dat', dat_dir => $dat_dir);
    if (-e $trat_file && open(my $fh_tr, '<:encoding(UTF-8)', $trat_file)) {
        my @lines = <$fh_tr>;
        close $fh_tr;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $m_id = $c[6] // '';
            if (!es_registro_de_org($m_id)) {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $trat_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    # 10. Limpiar pacientes_privados_${org_clues}.dat (pacientes de mostrador)
    if ($org_clues) {
        my $priv_pac_file = File::Spec->catfile($dat_dir, 'catalogos_CLUE', $org_clues, "pacientes_privados_${org_clues}.dat");
        if (-e $priv_pac_file) {
            if (open(my $fh_pp, '>:encoding(UTF-8)', $priv_pac_file)) {
                flock($fh_pp, LOCK_EX);
                print $fh_pp "ID_PACIENTE|NOMBRE_COMPLETO|FECHA_REGISTRO\n";
                close $fh_pp;
            }
        }
    }

    # 10.1 Purga de Odontogramas Clínicos (tabla odontogramas.dat en bóveda multitenant y JSONs en dat/odontogramas/)
    my $odonto_file = resolver_tabla_tenant($id_empresa, 'odontogramas.dat', dat_dir => $dat_dir);
    my $odonto_dir  = File::Spec->catdir($dat_dir, 'odontogramas');
    if (-e $odonto_file && open(my $fh_od, '<:encoding(UTF-8)', $odonto_file)) {
        my @lines = <$fh_od>;
        close $fh_od;
        my $cab = shift @lines;
        chomp $cab if defined $cab;
        my @conservar;
        foreach my $l (@lines) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            my $p_id = $c[0] // '';
            if ($p_id ne '' && ($pacientes_org{$p_id} || ($id_empresa eq '0' && scalar(keys %pacientes_org) == 0))) {
                my $p_json = File::Spec->catfile($odonto_dir, "paciente_${p_id}.json");
                unlink $p_json if -e $p_json;
            } else {
                push @conservar, $l;
            }
        }
        if (open(my $fh_out, '>:encoding(UTF-8)', $odonto_file)) {
            flock($fh_out, LOCK_EX);
            print $fh_out "$cab\n" if defined $cab;
            print $fh_out "$_\n" foreach @conservar;
            close $fh_out;
        }
    }

    if (-d $odonto_dir) {
        foreach my $p_id (keys %pacientes_org) {
            my $p_json = File::Spec->catfile($odonto_dir, "paciente_${p_id}.json");
            unlink $p_json if -e $p_json;
        }
    }

    # 11. Actualizar Contadores de Folios
    # Tanto organizaciones CLUE como Consultorios Privados pueden definir su folio de inicio privado
    my $last_priv_target = $folio_priv_inicio - 1;
    $last_priv_target = 0 if $last_priv_target < 0;

    my $last_pub_target  = 0;
    if ($maneja_folios_publicos) {
        $last_pub_target  = $folio_pub_inicio - 1;
        $last_pub_target  = 0 if $last_pub_target < 0;
    }

    my $rutas_contadores = catalogo_org_utils::obtener_rutas_contadores($id_raiz);

    # Actualizar contador privado (aplica para todos los tipos de negocio)
    my $file_cont_priv = $rutas_contadores->{privados};
    my @lines_cp;
    my $enc_priv = 0;
    if (-e $file_cont_priv && open(my $fh_cp, '<:encoding(UTF-8)', $file_cont_priv)) {
        @lines_cp = <$fh_cp>;
        close $fh_cp;
    }
    my $cab_cp = shift @lines_cp;
    chomp $cab_cp if defined $cab_cp;
    $cab_cp ||= "ID_NEGOCIO|ID_SUCURSAL|LAST_FOLIO";
    my @nuevas_cp;
    foreach my $l (@lines_cp) {
        chomp $l; next if $l =~ /^\s*$/;
        my @c = split(/\|/, $l, -1);
        if ($c[0] eq $id_empresa) {
            $c[2] = $last_priv_target;
            $l = join('|', @c);
            $enc_priv = 1;
        }
        push @nuevas_cp, $l;
    }
    push @nuevas_cp, "$id_empresa|0|$last_priv_target" unless $enc_priv;
    if (open(my $fh_out_cp, '>:encoding(UTF-8)', $file_cont_priv)) {
        flock($fh_out_cp, LOCK_EX);
        print $fh_out_cp "$cab_cp\n";
        print $fh_out_cp "$_\n" foreach @nuevas_cp;
        close $fh_out_cp;
    }

    # Actualizar contador público ÚNICAMENTE si la organización maneja pacientes del estado
    if ($maneja_folios_publicos) {
        my $file_cont_pub = $rutas_contadores->{publicos};
        my @lines_cpub;
        my $enc_pub = 0;
        if (-e $file_cont_pub && open(my $fh_cpub, '<:encoding(UTF-8)', $file_cont_pub)) {
            @lines_cpub = <$fh_cpub>;
            close $fh_cpub;
        }
        my $cab_cpub = shift @lines_cpub;
        chomp $cab_cpub if defined $cab_cpub;
        $cab_cpub ||= "ID_NEGOCIO|ID_SUCURSAL|LAST_FOLIO";
        my @nuevas_cpub;
        foreach my $l (@lines_cpub) {
            chomp $l; next if $l =~ /^\s*$/;
            my @c = split(/\|/, $l, -1);
            if ($c[0] eq $id_empresa) {
                $c[2] = $last_pub_target;
                $l = join('|', @c);
                $enc_pub = 1;
            }
            push @nuevas_cpub, $l;
        }
        push @nuevas_cpub, "$id_empresa|0|$last_pub_target" unless $enc_pub;
        if (open(my $fh_out_cpub, '>:encoding(UTF-8)', $file_cont_pub)) {
            flock($fh_out_cpub, LOCK_EX);
            print $fh_out_cpub "$cab_cpub\n";
            print $fh_out_cpub "$_\n" foreach @nuevas_cpub;
            close $fh_out_cpub;
        }
    }
};

if ($@) {
    print encode_json({
        success => 0,
        error => "Error al ejecutar el reset de la organización: $@"
    });
    exit;
}

if ($maneja_folios_publicos) {
    print encode_json({
        success => 1,
        msg => "Reset operativo completado exitosamente. Todos los usuarios creados y catálogos permanecen intactos. Los folios iniciarán en: Recibos Privados #$folio_priv_inicio y Recibos Públicos #$folio_pub_inicio.",
        folio_privados => $folio_priv_inicio,
        folio_publicos => $folio_pub_inicio
    });
} else {
    print encode_json({
        success => 1,
        msg => "Reset operativo completado exitosamente. Los datos del médico titular, catálogo y configuración permanecen intactos. El contador de recibos privados se configuró para iniciar en el folio #$folio_priv_inicio.",
        folio_privados => $folio_priv_inicio,
        folio_publicos => 0
    });
}
