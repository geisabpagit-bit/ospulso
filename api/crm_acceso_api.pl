#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use Encode qw(decode_utf8);
use FindBin;
use File::Spec;

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla_hashes
    obtener_badge_estado_crm
    es_tenant_protegido_satelite
);
use utils::crm_access_controller qw(
    evaluar_precondiciones_acceso
    ejecutar_solicitud_acceso_saas
    confirmar_solicitud_acceso
);

my $sd = check_session();
my $q  = $sd->{q};

sub _p {
    my ($name, $default) = @_;
    my $v = $q->param($name);
    return $default // '' unless defined $v;
    $v = eval { decode_utf8($v) } // $v unless utf8::is_utf8($v);
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub _json_out {
    my ($ref) = @_;
    print $q->header(
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print JSON::PP->new->utf8(1)->encode($ref);
    exit;
}

my $action   = lc(_p('action', 'list_log'));
my $perm_req = ($action =~ /^(execute|confirm)$/) ? 'U' : 'R';

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_acceso', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;

sub _badge_acc_log {
    my ($est) = @_;
    my $e = lc($est // '');
    return { clase => 'crm-sem-verde',    icono => 'bi-check-circle-fill',         texto => 'Confirmada' }       if $e eq 'confirmada';
    return { clase => 'crm-sem-naranja',  icono => 'bi-hourglass-split',           texto => 'Solicitada' }       if $e eq 'solicitada';
    return { clase => 'crm-sem-azul',     icono => 'bi-arrow-repeat',              texto => 'En proceso' }       if $e eq 'en_proceso';
    return { clase => 'crm-sem-amarillo', icono => 'bi-shield-lock-fill',          texto => 'Omitida Satélite' } if $e eq 'omitida_satelite';
    return { clase => 'crm-sem-rojo',     icono => 'bi-exclamation-octagon-fill',  texto => 'Error técnico' }    if $e eq 'error';
    return obtener_badge_estado_crm($est);
}

sub _puede_ver_sub {
    my ($sub) = @_;
    return 1 if $is_global;
    return (($sub->{ID_EJECUTIVO} // '') eq $id_usuario) ? 1 : 0;
}

# ==============================================================================
# 1. METADATA DE SUSCRIPCIONES PARA SELECTOR DE CONTROL DE ACCESO
# ==============================================================================
if ($action eq 'metadata') {
    my $subs   = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $clis   = leer_crm_tabla_hashes('crm_clientes.dat');
    my $planes = leer_crm_tabla_hashes('crm_planes.dat');
    my %cli_map  = map { ($_->{ID_CLIENTE} // '') => $_ } @$clis;
    my %plan_map = map { ($_->{ID_PLAN}    // '') => ($_->{NOMBRE} // '') } @$planes;

    my @out = ();
    for my $s (@$subs) {
        next unless _puede_ver_sub($s);
        my $c = $cli_map{$s->{ID_CLIENTE} // ''};
        next if $c && ($c->{ESTADO_COMERCIAL} // '') eq 'Eliminado';
        my $oid = $s->{ID_ORG_SAAS} || ($c ? ($c->{ID_ORG_SAAS} // '') : '');
        push @out, {
            ID_SUSCRIPCION => $s->{ID_SUSCRIPCION},
            ID_CLIENTE     => $s->{ID_CLIENTE},
            CLIENTE_NOMBRE => $c ? $c->{NOMBRE_COMERCIAL} : $s->{ID_CLIENTE},
            PLAN_NOMBRE    => $plan_map{$s->{ID_PLAN} // ''} || $s->{ID_PLAN},
            ESTADO_ADMIN   => $s->{ESTADO_ADMIN},
            ESTADO_ACCESO  => $s->{ESTADO_ACCESO} || 'habilitado',
            ID_ORG_SAAS    => $oid,
            ES_SATELITE    => es_tenant_protegido_satelite($oid) ? 1 : 0,
        };
    }
    _json_out({ status => 'success', modo_shadow => 1, suscripciones => \@out });
}

# ==============================================================================
# 2. PREFLIGHT (EVALUACIÓN DE LOS 7 PASOS EN SOLO LECTURA)
# ==============================================================================
if ($action eq 'preflight') {
    my $id_sub = _p('id_suscripcion');
    my $op     = uc(_p('operacion', 'SUSPEND'));
    _json_out({ status => 'error', message => 'Suscripción requerida.' }) unless $id_sub ne '';

    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my ($sub) = grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$subs;
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $sub;
    _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' }) unless _puede_ver_sub($sub);

    my $pre = evaluar_precondiciones_acceso($id_sub, $op);
    _json_out({ status => ($pre->{ok} ? 'success' : 'error'), preflight => $pre, message => ($pre->{message} // '') });
}

# ==============================================================================
# 3. EJECUTAR FLUJO DE 7 PASOS (MODO SHADOW EN GATE 5C)
# ==============================================================================
if ($action eq 'execute') {
    my $id_sub    = _p('id_suscripcion');
    my $op        = uc(_p('operacion', 'SUSPEND'));
    my $cat       = lc(_p('categoria_motivo', 'administrativo'));
    my $motivo    = _p('motivo');
    my $forzar    = _p('forzar_override', '0') eq '1' ? 1 : 0;
    my $conf_ya   = _p('confirmar_inmediato', '1') eq '0' ? 0 : 1;

    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my ($sub) = grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$subs;
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $sub;
    _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' }) unless _puede_ver_sub($sub);

    my $res = ejecutar_solicitud_acceso_saas(
        id_suscripcion      => $id_sub,
        operacion           => $op,
        categoria_motivo    => $cat,
        motivo              => $motivo,
        usuario             => $usuario,
        role                => $role,
        forzar_override     => $forzar,
        confirmar_inmediato => $conf_ya,
    );

    _json_out({
        status => ($res->{ok} ? 'success' : 'error'),
        %$res,
    });
}

# ==============================================================================
# 4. CONFIRMAR SOLICITUD PENDIENTE EN crm_access_log.dat
# ==============================================================================
if ($action eq 'confirm') {
    my $id_acc = _p('id_acceso');
    my $motivo = _p('motivo', 'Confirmación manual en Modo Shadow');
    my $res = confirmar_solicitud_acceso(
        id_acceso => $id_acc,
        motivo    => $motivo,
        usuario   => $usuario,
        role      => $role,
    );
    _json_out({ status => ($res->{ok} ? 'success' : 'error'), %$res });
}

# ==============================================================================
# 5. LISTADO SERVER-SIDE DE BITÁCORA DE CONTROL DE ACCESO (crm_access_log.dat)
# ==============================================================================
my $logs = leer_crm_tabla_hashes('crm_access_log.dat');
my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
my %cli_map = map { ($_->{ID_CLIENTE}     // '') => $_ } @$clis;
my %sub_map = map { ($_->{ID_SUSCRIPCION} // '') => $_ } @$subs;

my $f_estado = lc(_p('estado', 'ALL'));
my $search   = lc(_p('search[value]', _p('q', '')));

my ($cnt_all, $cnt_sol, $cnt_conf, $cnt_sat, $cnt_err) = (0) x 5;
my @out = ();

for my $l (reverse @$logs) {
    my $sid = $l->{ID_SUSCRIPCION} // '';
    my $cid = $l->{ID_CLIENTE}     // '';
    my $sub = $sub_map{$sid};
    next if !$is_global && $sub && !_puede_ver_sub($sub);

    my $est = lc($l->{ESTADO_EJECUCION} // 'solicitada');
    $cnt_all++;
    if    ($est eq 'confirmada')       { $cnt_conf++; }
    elsif ($est eq 'solicitada')       { $cnt_sol++;  }
    elsif ($est eq 'omitida_satelite') { $cnt_sat++;  }
    elsif ($est eq 'error')            { $cnt_err++;  }

    next if $f_estado ne 'all' && $est ne $f_estado;

    my $cli = $cli_map{$cid};
    my $item = {
        %$l,
        CLIENTE_NOMBRE => ($cli ? $cli->{NOMBRE_COMERCIAL} : ($cid || '—')),
        BADGE          => _badge_acc_log($est),
    };

    if ($search ne '') {
        my $hay = lc(join(' ',
            $item->{ID_ACCESO}, $item->{ID_SUSCRIPCION}, $item->{CLIENTE_NOMBRE},
            $item->{OPERACION}, $item->{MOTIVO}, $item->{ESTADO_EJECUCION}, $item->{RESULTADO_TECNICO}
        ));
        next if index($hay, $search) == -1;
    }
    push @out, $item;
}

my $filtered = scalar(@out);
my $draw     = int(_p('draw', 0));
my $start    = int(_p('start', 0));
my $length   = int(_p('length', 10));

my @page = @out;
if ($draw > 0 && $length > 0) {
    my $end = $start + $length - 1;
    $end = $#out if $end > $#out;
    @page = ($start <= $#out) ? @out[$start .. $end] : ();
}

_json_out({
    status          => 'success',
    draw            => $draw,
    recordsTotal    => $cnt_all,
    recordsFiltered => $filtered,
    counters        => { all => $cnt_all, solicitadas => $cnt_sol, confirmadas => $cnt_conf, satelite => $cnt_sat, errores => $cnt_err },
    data            => \@page,
});
