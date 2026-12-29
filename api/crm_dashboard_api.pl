#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use FindBin;
use File::Spec;
use JSON::PP qw(encode_json);
use POSIX qw(strftime);
use Time::Local qw(timelocal);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla_hashes
    calcular_estado_suscripcion
    normalizar_mrr
    obtener_badge_estado_crm
    obtener_config_crm
);

binmode(STDOUT, ':utf8');

my $sd = check_session();
my $q  = $sd->{q};

sub _json_out {
    my ($data) = @_;
    print $q->header(
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print encode_json($data);
    exit;
}

unless ($sd->{session_ok}) {
    _json_out({ status => 'error', code => 401, message => 'Sesión no válida o expirada.' });
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_dashboard', 'R');
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();

my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;

my $action       = $q->param('action') // 'summary';
my $mes_filtro   = $q->param('mes') // '';
my $ej_filtro    = $is_global ? ($q->param('id_ejecutivo') // 'ALL') : $id_usuario;
$ej_filtro = 'ALL' if $is_global && $ej_filtro eq '';

my $hoy      = strftime('%Y-%m-%d', localtime);
my $mes_hoy  = substr($hoy, 0, 7);
$mes_filtro  = $mes_hoy unless $mes_filtro =~ /^\d{4}-\d{2}$/;

my $cfg_crm      = obtener_config_crm();
my $dias_pv      = int($cfg_crm->{UMBRAL_POR_VENCER} // 15);
my $dias_gr_def  = int($cfg_crm->{DIAS_GRACIA_DEFAULT} // 5);

sub _round2 {
    my ($v) = @_;
    return sprintf('%.2f', ($v // 0) + 0) + 0;
}

sub _cargar_ejecutivos_map {
    my %map = ();
    my @list = ();
    my $ufile = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $ufile && open(my $fh, '<:encoding(UTF-8)', $ufile)) {
        while (my $ln = <$fh>) {
            chomp($ln);
            next if $ln =~ /^#|^\s*$/;
            my @f = split(/!/, $ln);
            next if @f < 6;
            my $uid  = $f[0] // '';
            my $nom  = $f[1] // $f[3] // $uid;
            my $rol  = $f[5] // '';
            $map{$uid} = $nom if $uid ne '';
            if ($rol eq 'Ejecutivo Ventas' || $rol eq 'Administrador Global') {
                push @list, { id => $uid, nombre => $nom, rol => $rol };
            }
        }
        close($fh);
    }
    @list = sort { lc($a->{nombre}) cmp lc($b->{nombre}) } @list;
    return (\%map, \@list);
}

sub _ultimos_6_meses {
    my ($ym) = @_;
    my ($y, $m) = split(/-/, $ym);
    $y = int($y || 2026);
    $m = int($m || 1);
    my @meses_lbl = qw(Ene Feb Mar Abr May Jun Jul Ago Sep Oct Nov Dic);
    my @out = ();
    for (my $i = 5; $i >= 0; $i--) {
        my $mm = $m - $i;
        my $yy = $y;
        while ($mm <= 0) { $mm += 12; $yy--; }
        my $key = sprintf('%04d-%02d', $yy, $mm);
        my $lbl = $meses_lbl[$mm - 1] . ' ' . substr($yy, 2, 2);
        push @out, { mes => $key, etiqueta => $lbl, cobrado => 0, emitido => 0 };
    }
    return \@out;
}

# ==============================================================================
# CARGA Y FILTRADO POR CARTERA / EJECUTIVO
# ==============================================================================
my $clientes_all = leer_crm_tabla_hashes('crm_clientes.dat');
my $subs_all     = leer_crm_tabla_hashes('crm_suscripciones.dat');
my $cargos_all   = leer_crm_tabla_hashes('crm_cargos.dat');
my $pagos_all    = leer_crm_tabla_hashes('crm_pagos.dat');
my $comms_all    = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
my $tkts_all     = leer_crm_tabla_hashes('crm_tickets.dat');
my $acc_all      = leer_crm_tabla_hashes('crm_access_log.dat');
my $planes_all   = leer_crm_tabla_hashes('crm_planes.dat');
my $prods_all    = leer_crm_tabla_hashes('crm_productos.dat');

my %cli_ok  = ();
my %cli_map = ();
my @clientes_scope = ();

foreach my $c (@$clientes_all) {
    my $cid = $c->{ID_CLIENTE} // '';
    next unless $cid ne '';
    next if ($c->{ESTADO_COMERCIAL} // '') eq 'Eliminado';
    if ($ej_filtro ne 'ALL' && ($c->{ID_EJECUTIVO} // '') ne $ej_filtro) {
        next;
    }
    $cli_ok{$cid}  = 1;
    $cli_map{$cid} = $c;
    push @clientes_scope, $c;
}

my %plan_nom = map { ($_->{ID_PLAN} // '') => ($_->{NOMBRE} // '') } @$planes_all;
my %prod_nom = map { ($_->{ID_PRODUCTO} // '') => ($_->{NOMBRE} // '') } @$prods_all;

# Evaluar suscripciones del alcance
my %cli_tiene_sub_activa = ();
my ($subs_total, $subs_activas, $subs_por_vencer, $subs_en_gracia, $subs_vencidas, $subs_suspendidas, $subs_canceladas, $subs_pendientes, $subs_finalizadas) = (0) x 9;
my ($cnt_susp_pend, $cnt_react_pend, $cnt_err_acc) = (0, 0, 0);
my $mrr_total = 0;
my @proximos_venc = ();
my %mrr_por_plan  = ();

foreach my $s (@$subs_all) {
    my $cid = $s->{ID_CLIENTE} // '';
    next unless $cli_ok{$cid};
    $subs_total++;

    my $calc     = calcular_estado_suscripcion($s, $hoy, $cfg_crm);
    my $est_calc = $calc->{estado_efectivo} // ($s->{ESTADO_ADMIN} // 'Pendiente');
    my $dias_rem = defined $calc->{dias_restantes} ? $calc->{dias_restantes} : 0;

    my $precio   = ($s->{PRECIO_CONTRATADO} // 0) + 0;
    my $desc_pct = ($s->{DESCUENTO_PCT} // 0) + 0;
    my $neto     = $precio * (1 - ($desc_pct / 100));
    $neto = 0 if $neto < 0;
    my $mrr_sub  = normalizar_mrr($neto, $s->{PERIODICIDAD} // 'Mensual');

    my $acc_st = lc($s->{ESTADO_ACCESO} // 'habilitado');
    $cnt_err_acc++   if $acc_st eq 'error';
    $cnt_react_pend++ if $acc_st eq 'pendiente_reactivacion';

    my $excep = (($s->{EXCEPCION_NO_BLOQUEAR} // '0') eq '1') ? 1 : 0;

    if ($est_calc eq 'Activa' || $est_calc eq 'Por vencer' || $est_calc eq 'En gracia') {
        $subs_activas++;
        $cli_tiene_sub_activa{$cid} = 1;
        $mrr_total += $mrr_sub;

        my $pkey = ($s->{ID_PLAN} // '') || 'PLAN';
        my $pnom = $plan_nom{$pkey} || $pkey;
        my $prn  = $prod_nom{$s->{ID_PRODUCTO} // ''} || 'OSpulso';
        $mrr_por_plan{$pkey} ||= { id_plan => $pkey, plan => $pnom, producto => $prn, suscripciones => 0, mrr => 0 };
        $mrr_por_plan{$pkey}{suscripciones}++;
        $mrr_por_plan{$pkey}{mrr} += $mrr_sub;

        $subs_por_vencer++ if $est_calc eq 'Por vencer';
        $subs_en_gracia++  if $est_calc eq 'En gracia';
    } elsif ($est_calc eq 'Vencida') {
        $subs_vencidas++;
        $cnt_susp_pend++ if (!$excep && $acc_st ne 'bloqueado') || $acc_st eq 'pendiente_bloqueo';
    } elsif ($est_calc eq 'Suspendida') {
        $subs_suspendidas++;
        $cnt_susp_pend++ if $acc_st eq 'pendiente_bloqueo';
    } elsif ($est_calc eq 'Cancelada') {
        $subs_canceladas++;
    } elsif ($est_calc eq 'Pendiente') {
        $subs_pendientes++;
    } elsif ($est_calc eq 'Finalizada') {
        $subs_finalizadas++;
    }

    if ($est_calc eq 'Por vencer' || $est_calc eq 'En gracia' || $est_calc eq 'Vencida') {
        push @proximos_venc, {
            id_suscripcion => $s->{ID_SUSCRIPCION},
            id_cliente     => $cid,
            cliente        => $cli_map{$cid}{NOMBRE_COMERCIAL} // $cid,
            plan           => $plan_nom{$s->{ID_PLAN} // ''} || ($s->{ID_PLAN} // ''),
            periodicidad   => $s->{PERIODICIDAD} // 'Mensual',
            fecha_fin      => $s->{FECHA_FIN} // '',
            dias_restantes => $dias_rem,
            importe_neto   => _round2($neto),
            estado         => $est_calc,
            badge          => $calc->{badge} || obtener_badge_estado_crm($est_calc),
            excepcion      => $excep,
        };
    }
}

# Evaluar cargos y cobranza del alcance
my $cobranza_pendiente = 0;
my $cobranza_vencida   = 0;
my ($cargos_pend_cnt, $cargos_venc_cnt) = (0, 0);
my $emitido_mes = 0;
my %saldo_por_cliente = ();
my %vencido_por_cliente = ();

my $serie_6m = _ultimos_6_meses($mes_filtro);
my %idx_6m   = map { $serie_6m->[$_]{mes} => $_ } (0 .. $#$serie_6m);

foreach my $cg (@$cargos_all) {
    my $cid = $cg->{ID_CLIENTE} // '';
    next unless $cli_ok{$cid};
    my $est = $cg->{ESTADO} // '';
    next if $est eq 'Anulado' || $est eq 'Cancelado';

    my $imp   = ($cg->{IMPORTE} // 0) + 0;
    my $saldo = ($cg->{SALDO} // 0) + 0;
    my $f_emi = $cg->{FECHA_EMISION} // '';
    my $f_lim = $cg->{FECHA_LIMITE} // '';

    my $ym_emi = length($f_emi) >= 7 ? substr($f_emi, 0, 7) : '';
    $emitido_mes += $imp if $ym_emi eq $mes_filtro;
    if (exists $idx_6m{$ym_emi}) {
        $serie_6m->[$idx_6m{$ym_emi}]{emitido} += $imp;
    }

    if ($saldo > 0.005) {
        $cobranza_pendiente += $saldo;
        $cargos_pend_cnt++;
        $saldo_por_cliente{$cid} += $saldo;
        if (($f_lim ne '' && $f_lim lt $hoy) || $est eq 'Vencido') {
            $cobranza_vencida += $saldo;
            $cargos_venc_cnt++;
            $vencido_por_cliente{$cid} += $saldo;
        }
    }
}

# Evaluar pagos recibidos del alcance (fuente de ingresos reales)
my $cobrado_mes       = 0;
my $pagos_mes_cnt     = 0;
my $saldos_favor_tot  = 0;

foreach my $pg (@$pagos_all) {
    my $cid = $pg->{ID_CLIENTE} // '';
    next unless $cli_ok{$cid};
    next if ($pg->{ESTADO} // '') eq 'Anulado';

    my $imp = ($pg->{IMPORTE_TOTAL} // 0) + 0;
    my $fav = ($pg->{SALDO_FAVOR} // 0) + 0;
    my $fp  = $pg->{FECHA_PAGO} // '';
    my $ym  = length($fp) >= 7 ? substr($fp, 0, 7) : '';

    $saldos_favor_tot += $fav if $fav > 0.005;

    if ($ym eq $mes_filtro) {
        $cobrado_mes += $imp;
        $pagos_mes_cnt++;
    }
    if (exists $idx_6m{$ym}) {
        $serie_6m->[$idx_6m{$ym}]{cobrado} += $imp;
    }
}

# Clientes y prospectos pendientes de seguimiento
my ($cli_total, $cli_activos_com, $cli_prospectos, $cli_inactivos, $cli_nuevos_mes, $cnt_cli_seg) = (0) x 6;
foreach my $c (@clientes_scope) {
    $cli_total++;
    my $ec = $c->{ESTADO_COMERCIAL} // 'Prospecto';
    $cli_activos_com++ if $ec eq 'Activo';
    $cli_prospectos++  if $ec eq 'Prospecto';
    $cli_inactivos++   if $ec eq 'Inactivo';

    my $freg = $c->{FECHA_REGISTRO} // '';
    $cli_nuevos_mes++ if length($freg) >= 7 && substr($freg, 0, 7) eq $mes_filtro;

    if ($ec eq 'Prospecto') {
        $cnt_cli_seg++;
    }
}
my $cli_con_sub_activa = scalar(keys %cli_tiene_sub_activa);

# Comunicaciones con error y tickets abiertos
my $cnt_err_notif = 0;
foreach my $cm (@$comms_all) {
    my $cid = $cm->{ID_CLIENTE} // '';
    next if $cid ne '' && !$cli_ok{$cid};
    $cnt_err_notif++ if lc($cm->{ESTADO_ENVIO} // '') eq 'error';
}
$cnt_err_notif += $cnt_err_acc;

my $cnt_tkts_abiertos = 0;
foreach my $tk (@$tkts_all) {
    my $cid = $tk->{ID_CLIENTE} // '';
    next unless $cli_ok{$cid};
    my $est = lc($tk->{ESTADO} // '');
    $cnt_tkts_abiertos++ if $est ne 'cerrado' && $est ne 'resuelto' && $est ne 'cancelado';
}

my $total_alertas = $subs_por_vencer + $cargos_venc_cnt + $cnt_cli_seg + $cnt_susp_pend + $cnt_react_pend + $cnt_err_notif;

# ==============================================================================
# ACCIÓN 1: BADGES LIGEROS PARA MENÚ LATERAL
# ==============================================================================
if ($action eq 'badges') {
    _json_out({
        status                    => 'success',
        total_alertas             => $total_alertas,
        vencimientos_proximos     => $subs_por_vencer,
        pagos_atrasados           => $cargos_venc_cnt,
        clientes_seguimiento      => $cnt_cli_seg,
        suspensiones_pendientes   => $cnt_susp_pend,
        reactivaciones_pendientes => $cnt_react_pend,
        errores_notificacion      => $cnt_err_notif,
        subs_badge                => ($subs_por_vencer + $subs_vencidas),
        cobranza_badge            => $cargos_venc_cnt,
        tickets_badge             => $cnt_tkts_abiertos,
    });
}

# ==============================================================================
# ACCIÓN 2: SUMMARY COMPLETO DEL DASHBOARD COMERCIAL (FASE 4)
# ==============================================================================
my ($ej_map, $ej_list) = _cargar_ejecutivos_map();

# Ordenar próximos vencimientos por fecha más urgente
@proximos_venc = sort { ($a->{dias_restantes} <=> $b->{dias_restantes}) || ($a->{fecha_fin} cmp $b->{fecha_fin}) } @proximos_venc;
@proximos_venc = @proximos_venc[0..5] if @proximos_venc > 6;

# Top clientes con saldo pendiente
my @top_morosos = ();
foreach my $cid (sort { ($saldo_por_cliente{$b} <=> $saldo_por_cliente{$a}) } keys %saldo_por_cliente) {
    push @top_morosos, {
        id_cliente      => $cid,
        cliente         => $cli_map{$cid}{NOMBRE_COMERCIAL} // $cid,
        contacto        => $cli_map{$cid}{CONTACTO_PRINCIPAL} // '',
        saldo_pendiente => _round2($saldo_por_cliente{$cid}),
        saldo_vencido   => _round2($vencido_por_cliente{$cid} // 0),
        estado_cli      => $cli_map{$cid}{ESTADO_COMERCIAL} // 'Activo',
    };
    last if @top_morosos >= 6;
}

# Distribución de MRR por plan
my @dist_planes = sort { $b->{mrr} <=> $a->{mrr} } values %mrr_por_plan;
foreach my $dp (@dist_planes) {
    $dp->{mrr} = _round2($dp->{mrr});
    $dp->{pct} = $mrr_total > 0 ? _round2(($dp->{mrr} / $mrr_total) * 100) : 0;
}

# Redondear serie 6m
foreach my $sm (@$serie_6m) {
    $sm->{cobrado} = _round2($sm->{cobrado});
    $sm->{emitido} = _round2($sm->{emitido});
}

# Actividad reciente auditable (últimos 8 eventos)
my $audit_all = leer_crm_tabla_hashes('crm_auditoria.dat');
my @actividad = ();
foreach my $a (reverse @$audit_all) {
    push @actividad, {
        id_audit   => $a->{ID_AUDIT} // '',
        fecha_hora => $a->{FECHA_HORA} // '',
        usuario    => $a->{USUARIO} // '',
        rol        => $a->{ROL} // '',
        entidad    => $a->{ENTIDAD} // '',
        id_entidad => $a->{ID_ENTIDAD} // '',
        accion     => $a->{ACCION} // '',
        motivo     => $a->{MOTIVO} // '',
    };
    last if @actividad >= 8;
}

my $arr_total       = $mrr_total * 12;
my $tasa_cobranza   = $emitido_mes > 0 ? _round2(($cobrado_mes / $emitido_mes) * 100) : ($cobrado_mes > 0 ? 100 : 0);
my $ticket_prom_mrr = $subs_activas > 0 ? _round2($mrr_total / $subs_activas) : 0;

my @alertas_accionables = (
    {
        clave       => 'vencimientos_proximos',
        titulo      => 'Vencimientos próximos',
        descripcion => "Suscripciones por vencer en <= $dias_pv días",
        conteo      => $subs_por_vencer,
        severidad   => $subs_por_vencer > 0 ? 'alert-amarillo' : 'alert-azul',
        icono       => 'bi-clock-history text-warning',
        url         => 'crm_suscripciones.pl?estado=Por%20vencer',
        cta         => 'Revisar vencimientos',
    },
    {
        clave       => 'pagos_atrasados',
        titulo      => 'Pagos atrasados',
        descripcion => 'Cargos vencidos con saldo pendiente en cobranza',
        conteo      => $cargos_venc_cnt,
        severidad   => $cargos_venc_cnt > 0 ? 'alert-rojo' : 'alert-azul',
        icono       => 'bi-cash-coin text-danger',
        url         => 'crm_cobranza.pl?vista=cargos&estado=Vencido',
        cta         => 'Gestionar cartera',
    },
    {
        clave       => 'clientes_seguimiento',
        titulo      => 'Prospectos en seguimiento',
        descripcion => 'Leads comerciales pendientes de cierre o activación',
        conteo      => $cnt_cli_seg,
        severidad   => $cnt_cli_seg > 0 ? 'alert-azul' : 'alert-azul',
        icono       => 'bi-person-lines-fill text-primary',
        url         => 'crm_clientes.pl?estado=Prospecto',
        cta         => 'Abrir cartera leads',
    },
    {
        clave       => 'suspensiones_pendientes',
        titulo      => 'Suspensiones por ejecutar',
        descripcion => 'Suscripciones vencidas sin excepción o bloqueo pendiente',
        conteo      => $cnt_susp_pend,
        severidad   => $cnt_susp_pend > 0 ? 'alert-naranja' : 'alert-azul',
        icono       => 'bi-shield-exclamation text-warning',
        url         => 'crm_suscripciones.pl?estado=Vencida',
        cta         => 'Validar bloqueos',
    },
    {
        clave       => 'reactivaciones_pendientes',
        titulo      => 'Solicitudes de reactivación',
        descripcion => 'Accesos SaaS pendientes de confirmación técnica',
        conteo      => $cnt_react_pend,
        severidad   => $cnt_react_pend > 0 ? 'alert-naranja' : 'alert-azul',
        icono       => 'bi-arrow-counterclockwise text-teal',
        url         => 'crm_suscripciones.pl?estado=Activa',
        cta         => 'Confirmar acceso',
    },
    {
        clave       => 'errores_notificacion',
        titulo      => 'Errores de notificación / acceso',
        descripcion => 'Correos fallidos o sincronizaciones con error',
        conteo      => $cnt_err_notif,
        severidad   => $cnt_err_notif > 0 ? 'alert-rojo' : 'alert-azul',
        icono       => 'bi-envelope-exclamation text-danger',
        url         => 'crm_saas_hub.pl?mod=comunicaciones',
        cta         => 'Revisar bitácora',
    },
);

_json_out({
    status      => 'success',
    hoy         => $hoy,
    mes         => $mes_filtro,
    ejecutivo   => $ej_filtro,
    is_global   => $is_global,
    ejecutivos  => ($is_global ? $ej_list : []),
    kpis        => {
        clientes_total           => $cli_total,
        clientes_activos_com     => $cli_activos_com,
        clientes_con_sub_activa  => $cli_con_sub_activa,
        clientes_prospectos      => $cli_prospectos,
        clientes_inactivos       => $cli_inactivos,
        clientes_nuevos_mes      => $cli_nuevos_mes,
        subs_total               => $subs_total,
        subs_activas             => $subs_activas,
        subs_por_vencer          => $subs_por_vencer,
        subs_en_gracia           => $subs_en_gracia,
        subs_vencidas            => $subs_vencidas,
        subs_suspendidas         => $subs_suspendidas,
        subs_canceladas          => $subs_canceladas,
        subs_pendientes          => $subs_pendientes,
        subs_finalizadas         => $subs_finalizadas,
        cobranza_pendiente       => _round2($cobranza_pendiente),
        cobranza_vencida         => _round2($cobranza_vencida),
        cargos_pendientes_cnt    => $cargos_pend_cnt,
        cargos_vencidos_cnt      => $cargos_venc_cnt,
        emitido_mes              => _round2($emitido_mes),
        cobrado_mes              => _round2($cobrado_mes),
        pagos_mes_cnt            => $pagos_mes_cnt,
        saldos_favor_total       => _round2($saldos_favor_tot),
        mrr                      => _round2($mrr_total),
        arr                      => _round2($arr_total),
        tasa_cobranza_mes        => $tasa_cobranza,
        ticket_promedio_mrr      => $ticket_prom_mrr,
        tickets_abiertos         => $cnt_tkts_abiertos,
        total_alertas            => $total_alertas,
    },
    alertas              => \@alertas_accionables,
    ingresos_6m          => $serie_6m,
    distribucion_planes  => \@dist_planes,
    proximos_vencimientos => \@proximos_venc,
    top_morosos          => \@top_morosos,
    actividad_reciente   => \@actividad,
});
