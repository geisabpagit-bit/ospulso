#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use POSIX qw(strftime mktime);
use Encode qw(decode_utf8);
use FindBin;
use File::Spec;

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla_hashes
    obtener_config_crm
    calcular_estado_suscripcion
    normalizar_mrr
    es_tenant_protegido_satelite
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

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_reportes', 'R');
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;
my $hoy        = strftime('%Y-%m-%d', localtime);
my $ahora      = strftime('%Y-%m-%d %H:%M:%S', localtime);
my $cfg        = obtener_config_crm();

sub _num {
    my ($v) = @_;
    $v //= 0;
    $v =~ s/[^0-9\.\-]//g;
    return ($v =~ /^-?\d+(?:\.\d+)?$/) ? ($v + 0) : 0;
}

sub _mrr_sub {
    my ($s) = @_;
    return 0 unless $s;
    return _num(normalizar_mrr($s->{PRECIO_CONTRATADO}, $s->{PERIODICIDAD}, $s->{DESCUENTO_PCT}));
}

sub _money {
    my ($v) = @_;
    my $n = _num($v);
    my $neg = $n < 0 ? '-' : '';
    my $s = sprintf('%.2f', abs($n));
    $s =~ s/(\d)(?=(\d{3})+\.)/$1,/g;
    return "${neg}\$${s}";
}

sub _pct {
    my ($num, $den) = @_;
    return '0.0%' if !$den || $den == 0;
    return sprintf('%.1f%%', ($num / $den) * 100);
}

sub _fecha_a_epoch {
    my ($f) = @_;
    return undef unless defined $f && $f =~ /^(\d{4})-(\d{2})-(\d{2})(?:\s+(\d{2}):(\d{2})(?::(\d{2}))?)?/;
    my ($Y, $M, $D, $h, $m, $s) = ($1, $2, $3, $4 // 0, $5 // 0, $6 // 0);
    return mktime($s, $m, $h, $D, $M - 1, $Y - 1900);
}

sub _dias_entre {
    my ($f1, $f2) = @_;
    my $e1 = _fecha_a_epoch($f1);
    my $e2 = _fecha_a_epoch($f2);
    return undef unless defined $e1 && defined $e2;
    return int(($e2 - $e1) / 86400);
}

sub _horas_entre {
    my ($f1, $f2) = @_;
    my $e1 = _fecha_a_epoch($f1);
    my $e2 = _fecha_a_epoch($f2);
    return undef unless defined $e1 && defined $e2;
    my $diff = ($e2 - $e1) / 3600;
    return $diff < 0 ? 0 : $diff;
}

sub _fecha_en_rango {
    my ($f_raw, $desde, $hasta) = @_;
    my $f = substr(($f_raw // ''), 0, 10);
    return 1 if $desde eq '' && $hasta eq '';
    return 0 if $f !~ /^\d{4}-\d{2}-\d{2}$/;
    return 0 if $desde ne '' && $f lt $desde;
    return 0 if $hasta ne '' && $f gt $hasta;
    return 1;
}

sub _leer_ejecutivos_readonly {
    my %map = ();
    my @list = ();
    my $ruta = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $ruta && open(my $fh, '<:encoding(UTF-8)', $ruta)) {
        <$fh>;
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @u = split(/!/, $ln, -1);
            next unless @u >= 6;
            my $id  = $u[0] // '';
            my $nom = $u[1] // '';
            my $rol = $u[5] // '';
            if ($rol eq 'Ejecutivo Ventas' || $rol eq 'Administrador Global') {
                $map{$id} = $nom || $id;
                push @list, { id => $id, nombre => ($nom || $id), rol => $rol };
            }
        }
        close($fh);
    }
    return (\%map, \@list);
}

my ($ej_map, $ej_list) = _leer_ejecutivos_readonly();
my $prods_arr = leer_crm_tabla_hashes('crm_productos.dat');
my $plans_arr = leer_crm_tabla_hashes('crm_planes.dat');
my %prod_map  = map { ($_->{ID_PRODUCTO} // '') => $_ } @$prods_arr;
my %plan_map  = map { ($_->{ID_PLAN}     // '') => $_ } @$plans_arr;

my @CATALOGO_REPORTES = (
    { clave => 'r01_cartera',        numero => 1,  grupo => 'Comercial',     icono => 'bi-building-check',        titulo => 'Cartera de Clientes y Conversión',            subtitulo => 'Prospectos, clientes activos, inactivos, origen de leads y tasa de conversión' },
    { clave => 'r02_mrr_plan',       numero => 2,  grupo => 'Ingresos SaaS', icono => 'bi-layers-fill',           titulo => 'MRR / ARR por Plan y Producto',               subtitulo => 'Ingreso mensual recurrente normalizado, anualizado y participación por plan' },
    { clave => 'r03_ingresos',       numero => 3,  grupo => 'Cobranza',      icono => 'bi-cash-coin',             titulo => 'Ingresos Cobrados Reales',                    subtitulo => 'Conciliación exacta desde crm_pagos.dat por método de pago y saldos a favor' },
    { clave => 'r04_morosidad',      numero => 4,  grupo => 'Cobranza',      icono => 'bi-exclamation-diamond',   titulo => 'Cuentas por Cobrar y Antigüedad (Aging)',     subtitulo => 'Saldos abiertos clasificados por tramos: Al corriente, 1-15, 16-30, 31-60 y +60 días' },
    { clave => 'r05_vencimientos',   numero => 5,  grupo => 'Retención',     icono => 'bi-calendar-event',        titulo => 'Próximos Vencimientos y Renovaciones',        subtitulo => 'Calendario de renovaciones próximas, política de renovación e importe esperado' },
    { clave => 'r06_churn',          numero => 6,  grupo => 'Retención',     icono => 'bi-graph-down-arrow',      titulo => 'Churn, Cancelaciones y Suspensiones',         subtitulo => 'Suscripciones canceladas o suspendidas, motivos auditables y MRR impactado' },
    { clave => 'r07_productividad',  numero => 7,  grupo => 'Comercial',     icono => 'bi-people-fill',           titulo => 'Productividad por Ejecutivo Comercial',       subtitulo => 'Cartera, conversión, suscripciones vigentes, MRR y cobranza lograda por ejecutivo' },
    { clave => 'r08_acceso',         numero => 8,  grupo => 'Gobernanza',    icono => 'bi-shield-lock-fill',      titulo => 'Trazabilidad de Control de Acceso SaaS',      subtitulo => 'Auditoría de bloqueos, reactivaciones, modo Shadow/Sync y omisiones satélite #723800' },
    { clave => 'r09_comunicaciones', numero => 9,  grupo => 'Operación',     icono => 'bi-envelope-check-fill',   titulo => 'Efectividad de Comunicaciones y Cron',        subtitulo => 'Historial de envíos por plantilla/canal, fallos y corridas idempotentes del Cron' },
    { clave => 'r10_tickets',        numero => 10, grupo => 'Posventa',      icono => 'bi-life-preserver',        titulo => 'SLA y Volumen de Atención a Clientes',        subtitulo => 'Tickets por categoría, prioridad, estado, seguimientos y tiempo promedio de cierre' },
);
my %CAT_MAP = map { $_->{clave} => $_ } @CATALOGO_REPORTES;

my $action = lc(_p('action', 'run'));

if ($action eq 'catalog') {
    my @prods_out = map { { id => $_->{ID_PRODUCTO}, nombre => $_->{NOMBRE} } } @$prods_arr;
    _json_out({
        status     => 'success',
        hoy        => $hoy,
        is_global  => $is_global,
        reportes   => \@CATALOGO_REPORTES,
        ejecutivos => ($is_global ? $ej_list : []),
        productos  => \@prods_out,
    });
}

my $rep_key = lc(_p('reporte', 'r01_cartera'));
$rep_key = 'r01_cartera' unless exists $CAT_MAP{$rep_key};
my $meta = $CAT_MAP{$rep_key};

my $desde       = _p('desde', '');
my $hasta       = _p('hasta', '');
my $f_ejecutivo = $is_global ? _p('id_ejecutivo', '') : $id_usuario;
my $f_producto  = _p('id_producto', '');

$desde = '' unless $desde =~ /^\d{4}-\d{2}-\d{2}$/;
$hasta = '' unless $hasta =~ /^\d{4}-\d{2}-\d{2}$/;

# Carga aislada desde /dat/crm/
my $clientes_all = leer_crm_tabla_hashes('crm_clientes.dat');
my $subs_all     = leer_crm_tabla_hashes('crm_suscripciones.dat');
my $cargos_all   = leer_crm_tabla_hashes('crm_cargos.dat');
my $pagos_all    = leer_crm_tabla_hashes('crm_pagos.dat');
my $acc_all      = leer_crm_tabla_hashes('crm_access_log.dat');
my $com_all      = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
my $runs_all     = leer_crm_tabla_hashes('crm_automation_runs.dat');
my $tkts_all     = leer_crm_tabla_hashes('crm_tickets.dat');
my $segs_all     = leer_crm_tabla_hashes('crm_ticket_seguimientos.dat');

my %cli_map = map { ($_->{ID_CLIENTE} // '') => $_ } @$clientes_all;
my %sub_map = map { ($_->{ID_SUSCRIPCION} // '') => $_ } @$subs_all;

# Conjunto de clientes permitidos por alcance de ejecutivo
my %cli_permitidos = ();
for my $c (@$clientes_all) {
    my $cid = $c->{ID_CLIENTE} // '';
    next if $cid eq '';
    if ($f_ejecutivo ne '') {
        next unless ($c->{ID_EJECUTIVO} // '') eq $f_ejecutivo;
    }
    $cli_permitidos{$cid} = 1;
}

sub _sub_permitida {
    my ($s) = @_;
    return 0 unless $s;
    if ($f_ejecutivo ne '') {
        my $ej_sub = $s->{ID_EJECUTIVO} // '';
        my $cid    = $s->{ID_CLIENTE} // '';
        return 0 unless $ej_sub eq $f_ejecutivo || $cli_permitidos{$cid};
    }
    if ($f_producto ne '') {
        return 0 unless ($s->{ID_PRODUCTO} // '') eq $f_producto;
    }
    return 1;
}

my @kpis    = ();
my @columns = ();
my @rows    = ();
my $fuente  = 'dat/crm/';

# ==============================================================================
# REPORTE 1: CARTERA DE CLIENTES Y CONVERSIÓN
# ==============================================================================
if ($rep_key eq 'r01_cartera') {
    $fuente = 'dat/crm/crm_clientes.dat + crm_suscripciones.dat';
    my %subs_act_cli = ();
    for my $s (@$subs_all) {
        next if ($s->{ESTADO_ADMIN} // '') =~ /^(Cancelada|Suspendida)$/i;
        $subs_act_cli{$s->{ID_CLIENTE} // ''}++;
    }

    my ($tot, $act, $pros, $inact) = (0, 0, 0, 0);
    for my $c (@$clientes_all) {
        my $cid = $c->{ID_CLIENTE} // '';
        next unless $cli_permitidos{$cid};
        next unless _fecha_en_rango($c->{FECHA_REGISTRO}, $desde, $hasta);

        my $st = $c->{ESTADO_COMERCIAL} // 'Prospecto';
        $tot++;
        $act++   if $st eq 'Activo';
        $pros++  if $st eq 'Prospecto';
        $inact++ if $st eq 'Inactivo';

        my $org = $c->{ID_ORG_SAAS} // '';
        my $org_lbl = $org ne ''
            ? (es_tenant_protegido_satelite($org) ? "#$org (Satélite)" : "#$org")
            : 'Sin tenant';

        push @rows, {
            id_cliente   => $cid,
            nombre       => $c->{NOMBRE_COMERCIAL} // '',
            tipo         => $c->{TIPO_CLIENTE} // '',
            estado       => $st,
            origen       => $c->{ORIGEN} // 'Directo',
            ejecutivo    => $ej_map->{$c->{ID_EJECUTIVO} // ''} // ($c->{ID_EJECUTIVO} || 'Sin asignar'),
            tenant       => $org_lbl,
            subs_activas => int($subs_act_cli{$cid} // 0),
            fecha        => $c->{FECHA_REGISTRO} // '',
        };
    }

    @kpis = (
        { label => 'Total Cartera',       value => "$tot",          icon => 'bi-buildings',        tone => 'primary' },
        { label => 'Clientes Activos',    value => "$act",          icon => 'bi-check-circle',     tone => 'teal'    },
        { label => 'Prospectos',          value => "$pros",         icon => 'bi-person-plus',      tone => 'info'    },
        { label => 'Tasa de Conversión',  value => _pct($act, $tot),icon => 'bi-graph-up-arrow',   tone => 'warning' },
    );
    @columns = (
        { key => 'id_cliente',   label => 'ID Cliente',      align => 'left'   },
        { key => 'nombre',       label => 'Nombre Comercial',align => 'left'   },
        { key => 'tipo',         label => 'Tipo',            align => 'left'   },
        { key => 'estado',       label => 'Estado',          align => 'center' },
        { key => 'origen',       label => 'Origen Lead',     align => 'left'   },
        { key => 'ejecutivo',    label => 'Ejecutivo',       align => 'left'   },
        { key => 'tenant',       label => 'Tenant SaaS',     align => 'center' },
        { key => 'subs_activas', label => 'Subs. Activas',   align => 'right'  },
        { key => 'fecha',        label => 'Registro',        align => 'center' },
    );
}

# ==============================================================================
# REPORTE 2: MRR / ARR POR PLAN Y PRODUCTO
# ==============================================================================
elsif ($rep_key eq 'r02_mrr_plan') {
    $fuente = 'dat/crm/crm_suscripciones.dat + crm_productos.dat + crm_planes.dat';
    my %grp = ();
    my ($mrr_total, $subs_tot) = (0, 0);

    for my $s (@$subs_all) {
        next unless _sub_permitida($s);
        my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
        next if ($s->{ESTADO_ADMIN} // '') =~ /^(Cancelada|Suspendida)$/i;
        next if $desde ne '' || $hasta ne '' ? !_fecha_en_rango($s->{FECHA_INICIO}, $desde, $hasta) : 0;

        my $mrr = _mrr_sub($s);
        my $pid = $s->{ID_PRODUCTO} // '';
        my $plid = $s->{ID_PLAN} // '';
        my $per = $s->{PERIODICIDAD} // 'Mensual';
        my $key = "${pid}|${plid}|${per}";

        $grp{$key} ||= {
            producto => ($prod_map{$pid}{NOMBRE} // $pid || 'Sin producto'),
            plan     => ($plan_map{$plid}{NOMBRE} // $plid || 'Plan personalizado'),
            per      => $per,
            subs     => 0,
            mrr      => 0,
        };
        $grp{$key}{subs}++;
        $grp{$key}{mrr} += $mrr;
        $mrr_total += $mrr;
        $subs_tot++;
    }

    for my $g (sort { $b->{mrr} <=> $a->{mrr} } values %grp) {
        my $arr = $g->{mrr} * 12;
        my $tkt = $g->{subs} > 0 ? ($g->{mrr} / $g->{subs}) : 0;
        push @rows, {
            producto     => $g->{producto},
            plan         => $g->{plan},
            periodicidad => $g->{per},
            subs         => $g->{subs},
            mrr          => _money($g->{mrr}),
            arr          => _money($arr),
            ticket_prom  => _money($tkt),
            participacion=> _pct($g->{mrr}, $mrr_total),
        };
    }

    my $ticket_g = $subs_tot > 0 ? ($mrr_total / $subs_tot) : 0;
    @kpis = (
        { label => 'MRR Vigente',         value => _money($mrr_total),      icon => 'bi-currency-dollar', tone => 'teal'    },
        { label => 'ARR Proyectado',      value => _money($mrr_total * 12), icon => 'bi-graph-up',        tone => 'primary' },
        { label => 'Suscripciones Activas',value => "$subs_tot",            icon => 'bi-arrow-repeat',    tone => 'info'    },
        { label => 'Ticket Promedio MRR', value => _money($ticket_g),       icon => 'bi-tag-fill',        tone => 'warning' },
    );
    @columns = (
        { key => 'producto',      label => 'Producto',        align => 'left'   },
        { key => 'plan',          label => 'Plan',            align => 'left'   },
        { key => 'periodicidad',  label => 'Periodicidad',    align => 'center' },
        { key => 'subs',          label => 'Suscripciones',   align => 'right'  },
        { key => 'mrr',           label => 'MRR Normalizado', align => 'right'  },
        { key => 'arr',           label => 'ARR Anualizado',  align => 'right'  },
        { key => 'ticket_prom',   label => 'Ticket Prom.',    align => 'right'  },
        { key => 'participacion', label => '% Participación', align => 'right'  },
    );
}

# ==============================================================================
# REPORTE 3: INGRESOS COBRADOS REALES (crm_pagos.dat)
# ==============================================================================
elsif ($rep_key eq 'r03_ingresos') {
    $fuente = 'dat/crm/crm_pagos.dat (aislado de finanzas clínicas)';
    my ($tot_rec, $tot_apl, $tot_fav, $cnt) = (0, 0, 0, 0);

    for my $p (@$pagos_all) {
        next if ($p->{ESTADO} // '') eq 'Anulado';
        my $cid = $p->{ID_CLIENTE} // '';
        next unless $cli_permitidos{$cid};
        next unless _fecha_en_rango($p->{FECHA_PAGO}, $desde, $hasta);

        my $rec = _num($p->{IMPORTE_TOTAL});
        my $apl = _num($p->{IMPORTE_APLICADO});
        my $fav = _num($p->{SALDO_FAVOR});
        $tot_rec += $rec;
        $tot_apl += $apl;
        $tot_fav += $fav;
        $cnt++;

        push @rows, {
            id_pago    => $p->{ID_PAGO} // '',
            fecha      => $p->{FECHA_PAGO} // '',
            cliente    => $cli_map{$cid}{NOMBRE_COMERCIAL} // $cid,
            metodo     => $p->{METODO_PAGO} // '',
            referencia => $p->{REFERENCIA} || 'Sin referencia',
            recibido   => _money($rec),
            aplicado   => _money($apl),
            saldo_fav  => _money($fav),
            usuario    => $p->{USUARIO_REGISTRA} // '',
        };
    }
    @rows = sort { ($b->{fecha} cmp $a->{fecha}) || ($b->{id_pago} cmp $a->{id_pago}) } @rows;

    @kpis = (
        { label => 'Ingresos Cobrados',   value => _money($tot_rec), icon => 'bi-cash-stack',     tone => 'teal'    },
        { label => 'Aplicado a Cargos',   value => _money($tot_apl), icon => 'bi-check2-all',     tone => 'primary' },
        { label => 'Saldos a Favor',      value => _money($tot_fav), icon => 'bi-wallet2',        tone => 'info'    },
        { label => 'Pagos Registrados',   value => "$cnt",           icon => 'bi-receipt-cutoff', tone => 'warning' },
    );
    @columns = (
        { key => 'id_pago',    label => 'Folio Pago',  align => 'left'   },
        { key => 'fecha',      label => 'Fecha Pago',  align => 'center' },
        { key => 'cliente',    label => 'Cliente',     align => 'left'   },
        { key => 'metodo',     label => 'Método',      align => 'left'   },
        { key => 'referencia', label => 'Referencia',  align => 'left'   },
        { key => 'recibido',   label => 'Recibido',    align => 'right'  },
        { key => 'aplicado',   label => 'Aplicado',    align => 'right'  },
        { key => 'saldo_fav',  label => 'Saldo Favor', align => 'right'  },
        { key => 'usuario',    label => 'Registró',    align => 'left'   },
    );
}

# ==============================================================================
# REPORTE 4: CUENTAS POR COBRAR Y ANTIGÜEDAD DE MOROSIDAD (AGING)
# ==============================================================================
elsif ($rep_key eq 'r04_morosidad') {
    $fuente = 'dat/crm/crm_cargos.dat';
    my ($cxc_tot, $b_corr, $b_1_30, $b_31_mas) = (0, 0, 0, 0);

    for my $g (@$cargos_all) {
        next if ($g->{ESTADO} // '') eq 'Cancelado';
        my $saldo = _num($g->{SALDO});
        next unless $saldo > 0.009;
        my $cid = $g->{ID_CLIENTE} // '';
        next unless $cli_permitidos{$cid};
        my $sid = $g->{ID_SUSCRIPCION} // '';
        if ($f_producto ne '' && $sid ne '' && exists $sub_map{$sid}) {
            next unless ($sub_map{$sid}{ID_PRODUCTO} // '') eq $f_producto;
        }
        next unless _fecha_en_rango($g->{FECHA_LIMITE}, $desde, $hasta);

        my $flim = $g->{FECHA_LIMITE} // $hoy;
        my $dias = _dias_entre($flim, $hoy);
        $dias = 0 unless defined $dias;
        $dias = 0 if $dias < 0;

        my $bucket = 'Al corriente';
        if ($dias == 0) {
            $bucket = 'Al corriente';
            $b_corr += $saldo;
        } elsif ($dias <= 15) {
            $bucket = '1-15 días';
            $b_1_30 += $saldo;
        } elsif ($dias <= 30) {
            $bucket = '16-30 días';
            $b_1_30 += $saldo;
        } elsif ($dias <= 60) {
            $bucket = '31-60 días';
            $b_31_mas += $saldo;
        } else {
            $bucket = '+60 días';
            $b_31_mas += $saldo;
        }
        $cxc_tot += $saldo;

        push @rows, {
            id_cargo  => $g->{ID_CARGO} // '',
            cliente   => $cli_map{$cid}{NOMBRE_COMERCIAL} // $cid,
            sub_id    => $sid || 'Manual',
            concepto  => $g->{CONCEPTO} // '',
            fecha_lim => $flim,
            dias      => $dias,
            bucket    => $bucket,
            importe   => _money($g->{IMPORTE}),
            pagado    => _money($g->{PAGADO}),
            saldo     => _money($saldo),
            _sort_d   => $dias,
        };
    }
    @rows = sort { $b->{_sort_d} <=> $a->{_sort_d} } @rows;
    delete $_->{_sort_d} for @rows;

    @kpis = (
        { label => 'Saldo Total CXC',     value => _money($cxc_tot),  icon => 'bi-cash-coin',           tone => 'primary' },
        { label => 'Al Corriente',        value => _money($b_corr),   icon => 'bi-check-circle-fill',   tone => 'teal'    },
        { label => 'Vencido (1-30 días)', value => _money($b_1_30),   icon => 'bi-clock-history',       tone => 'warning' },
        { label => 'Crítico (+30 días)',  value => _money($b_31_mas), icon => 'bi-exclamation-triangle',tone => 'danger'  },
    );
    @columns = (
        { key => 'id_cargo',  label => 'Folio Cargo',  align => 'left'   },
        { key => 'cliente',   label => 'Cliente',      align => 'left'   },
        { key => 'sub_id',    label => 'Suscripción',  align => 'center' },
        { key => 'concepto',  label => 'Concepto',     align => 'left'   },
        { key => 'fecha_lim', label => 'Fecha Límite', align => 'center' },
        { key => 'dias',      label => 'Días Atraso',  align => 'right'  },
        { key => 'bucket',    label => 'Antigüedad',   align => 'center' },
        { key => 'importe',   label => 'Importe',      align => 'right'  },
        { key => 'pagado',    label => 'Pagado',       align => 'right'  },
        { key => 'saldo',     label => 'Saldo',        align => 'right'  },
    );
}

# ==============================================================================
# REPORTE 5: PRÓXIMOS VENCIMIENTOS Y RENOVACIONES
# ==============================================================================
elsif ($rep_key eq 'r05_vencimientos') {
    $fuente = 'dat/crm/crm_suscripciones.dat';
    my ($cnt, $imp_tot, $mrr_tot, $auto_cnt) = (0, 0, 0, 0);

    for my $s (@$subs_all) {
        next unless _sub_permitida($s);
        next if ($s->{ESTADO_ADMIN} // '') =~ /^(Cancelada|Suspendida)$/i;
        my $ffin = $s->{FECHA_FIN} // '';
        next unless _fecha_en_rango($ffin, $desde, $hasta);

        my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
        my $dias_rest = _dias_entre($hoy, $ffin);
        $dias_rest = 0 unless defined $dias_rest;

        my $precio = _num($s->{PRECIO_CONTRATADO});
        my $desc   = _num($s->{DESCUENTO_PCT});
        my $neto   = $precio * (1 - ($desc / 100));
        my $mrr    = _mrr_sub($s);
        my $cid    = $s->{ID_CLIENTE} // '';
        my $pol    = $s->{POLITICA_RENOVACION} // 'Manual';

        $cnt++;
        $imp_tot += $neto;
        $mrr_tot += $mrr;
        $auto_cnt++ if lc($pol) =~ /auto/;

        push @rows, {
            id_sub       => $s->{ID_SUSCRIPCION} // '',
            cliente      => $cli_map{$cid}{NOMBRE_COMERCIAL} // $cid,
            plan         => ($prod_map{$s->{ID_PRODUCTO} // ''}{NOMBRE} // '') . ' / ' . ($plan_map{$s->{ID_PLAN} // ''}{NOMBRE} // $s->{ID_PLAN} // ''),
            periodicidad => $s->{PERIODICIDAD} // '',
            fecha_fin    => $ffin,
            dias_rest    => $dias_rest,
            politica     => $pol,
            importe      => _money($neto),
            estado_calc  => $calc->{estado_calculado} // ($s->{ESTADO_ADMIN} // 'Activa'),
        };
    }
    @rows = sort { ($a->{fecha_fin} cmp $b->{fecha_fin}) } @rows;

    @kpis = (
        { label => 'Renovaciones',      value => "$cnt",            icon => 'bi-calendar2-check', tone => 'primary' },
        { label => 'Importe Esperado',  value => _money($imp_tot),  icon => 'bi-cash-stack',      tone => 'teal'    },
        { label => 'MRR en Renovación', value => _money($mrr_tot),  icon => 'bi-graph-up',        tone => 'info'    },
        { label => 'Renov. Automática', value => "$auto_cnt / $cnt",icon => 'bi-arrow-repeat',    tone => 'warning' },
    );
    @columns = (
        { key => 'id_sub',       label => 'Suscripción',      align => 'left'   },
        { key => 'cliente',      label => 'Cliente',          align => 'left'   },
        { key => 'plan',         label => 'Producto / Plan',  align => 'left'   },
        { key => 'periodicidad', label => 'Periodicidad',     align => 'center' },
        { key => 'fecha_fin',    label => 'Vencimiento',      align => 'center' },
        { key => 'dias_rest',    label => 'Días Restantes',   align => 'right'  },
        { key => 'politica',     label => 'Política',         align => 'center' },
        { key => 'importe',      label => 'Importe Neto',     align => 'right'  },
        { key => 'estado_calc',  label => 'Estado',           align => 'center' },
    );
}

# ==============================================================================
# REPORTE 6: CHURN, CANCELACIONES Y SUSPENSIONES
# ==============================================================================
elsif ($rep_key eq 'r06_churn') {
    $fuente = 'dat/crm/crm_suscripciones.dat';
    my ($tot_subs, $canc, $susp, $mrr_perd) = (0, 0, 0, 0);

    for my $s (@$subs_all) {
        next unless _sub_permitida($s);
        $tot_subs++;
        my $st_adm = $s->{ESTADO_ADMIN} // '';
        my $st_acc = $s->{ESTADO_ACCESO} // '';
        next unless $st_adm =~ /^(Cancelada|Suspendida)$/i || $st_acc eq 'bloqueado';
        next unless _fecha_en_rango($s->{FECHA_ACTUALIZACION} || $s->{FECHA_CREACION}, $desde, $hasta);

        my $mrr = _mrr_sub($s);
        $canc++ if $st_adm eq 'Cancelada';
        $susp++ if $st_adm eq 'Suspendida' || ($st_adm ne 'Cancelada' && $st_acc eq 'bloqueado');
        $mrr_perd += $mrr;

        my $cid = $s->{ID_CLIENTE} // '';
        push @rows, {
            id_sub      => $s->{ID_SUSCRIPCION} // '',
            cliente     => $cli_map{$cid}{NOMBRE_COMERCIAL} // $cid,
            plan        => ($plan_map{$s->{ID_PLAN} // ''}{NOMBRE} // $s->{ID_PLAN} // ''),
            estado_adm  => $st_adm,
            estado_acc  => $st_acc,
            mrr_impacto => _money($mrr),
            motivo      => $s->{MOTIVO_ESTADO} || 'Sin motivo registrado',
            ejecutivo   => $ej_map->{$s->{ID_EJECUTIVO} // ''} // ($s->{ID_EJECUTIVO} || 'N/A'),
            fecha_act   => substr(($s->{FECHA_ACTUALIZACION} // ''), 0, 10),
        };
    }

    @kpis = (
        { label => 'Canceladas',       value => "$canc",                 icon => 'bi-x-octagon',     tone => 'danger'  },
        { label => 'Suspendidas/Bloq.',value => "$susp",                 icon => 'bi-pause-circle',  tone => 'warning' },
        { label => 'MRR Impactado',    value => _money($mrr_perd),       icon => 'bi-graph-down',    tone => 'primary' },
        { label => 'Tasa Churn Base',  value => _pct($canc, $tot_subs),  icon => 'bi-percent',       tone => 'info'    },
    );
    @columns = (
        { key => 'id_sub',      label => 'Suscripción',    align => 'left'   },
        { key => 'cliente',     label => 'Cliente',        align => 'left'   },
        { key => 'plan',        label => 'Plan',           align => 'left'   },
        { key => 'estado_adm',  label => 'Estado Admin',   align => 'center' },
        { key => 'estado_acc',  label => 'Acceso SaaS',    align => 'center' },
        { key => 'mrr_impacto', label => 'MRR Impactado',  align => 'right'  },
        { key => 'motivo',      label => 'Motivo',         align => 'left'   },
        { key => 'ejecutivo',   label => 'Ejecutivo',      align => 'left'   },
        { key => 'fecha_act',   label => 'Actualización',  align => 'center' },
    );
}

# ==============================================================================
# REPORTE 7: PRODUCTIVIDAD POR EJECUTIVO COMERCIAL
# ==============================================================================
elsif ($rep_key eq 'r07_productividad') {
    $fuente = 'dat/crm/crm_clientes.dat + crm_suscripciones.dat + crm_pagos.dat + crm_cargos.dat';
    my %ej_stats = ();
    my $ensure_ej = sub {
        my ($id) = @_;
        $id = 'SIN_ASIGNAR' if !defined $id || $id eq '';
        $ej_stats{$id} ||= {
            id        => $id,
            nombre    => ($ej_map->{$id} // ($id eq 'SIN_ASIGNAR' ? 'Sin asignar' : $id)),
            clientes  => 0,
            activos   => 0,
            prospectos=> 0,
            subs_act  => 0,
            mrr       => 0,
            cobrado   => 0,
            saldo_cxc => 0,
        };
        return $ej_stats{$id};
    };

    for my $c (@$clientes_all) {
        my $cid = $c->{ID_CLIENTE} // '';
        next unless $cli_permitidos{$cid};
        my $st = $ensure_ej->($c->{ID_EJECUTIVO});
        $st->{clientes}++;
        $st->{activos}++    if ($c->{ESTADO_COMERCIAL} // '') eq 'Activo';
        $st->{prospectos}++ if ($c->{ESTADO_COMERCIAL} // '') eq 'Prospecto';
    }
    for my $s (@$subs_all) {
        next unless _sub_permitida($s);
        next if ($s->{ESTADO_ADMIN} // '') =~ /^(Cancelada|Suspendida)$/i;
        my $eid = $s->{ID_EJECUTIVO} || ($cli_map{$s->{ID_CLIENTE} // ''}{ID_EJECUTIVO} // '');
        my $st = $ensure_ej->($eid);
        $st->{subs_act}++;
        $st->{mrr} += _mrr_sub($s);
    }
    for my $p (@$pagos_all) {
        next if ($p->{ESTADO} // '') eq 'Anulado';
        my $cid = $p->{ID_CLIENTE} // '';
        next unless $cli_permitidos{$cid};
        next unless _fecha_en_rango($p->{FECHA_PAGO}, $desde, $hasta);
        my $eid = $cli_map{$cid}{ID_EJECUTIVO} // '';
        my $st = $ensure_ej->($eid);
        $st->{cobrado} += _num($p->{IMPORTE_TOTAL});
    }
    for my $g (@$cargos_all) {
        next if ($g->{ESTADO} // '') eq 'Cancelado';
        my $saldo = _num($g->{SALDO});
        next unless $saldo > 0.009;
        my $cid = $g->{ID_CLIENTE} // '';
        next unless $cli_permitidos{$cid};
        my $eid = $cli_map{$cid}{ID_EJECUTIVO} // '';
        my $st = $ensure_ej->($eid);
        $st->{saldo_cxc} += $saldo;
    }

    my ($tot_ej, $mrr_sum, $cob_sum, $cli_sum, $act_sum) = (0, 0, 0, 0, 0);
    for my $st (sort { $b->{mrr} <=> $a->{mrr} || $b->{cobrado} <=> $a->{cobrado} } values %ej_stats) {
        $tot_ej++;
        $mrr_sum += $st->{mrr};
        $cob_sum += $st->{cobrado};
        $cli_sum += $st->{clientes};
        $act_sum += $st->{activos};
        push @rows, {
            ejecutivo  => $st->{nombre},
            clientes   => $st->{clientes},
            activos    => $st->{activos},
            prospectos => $st->{prospectos},
            conversion => _pct($st->{activos}, $st->{clientes}),
            subs_act   => $st->{subs_act},
            mrr        => _money($st->{mrr}),
            cobrado    => _money($st->{cobrado}),
            cxc        => _money($st->{saldo_cxc}),
        };
    }

    @kpis = (
        { label => 'Ejecutivos Evaluados', value => "$tot_ej",                icon => 'bi-people',       tone => 'primary' },
        { label => 'MRR Gestionado',       value => _money($mrr_sum),         icon => 'bi-graph-up',     tone => 'teal'    },
        { label => 'Cobranza Lograda',     value => _money($cob_sum),         icon => 'bi-cash-coin',    tone => 'info'    },
        { label => 'Conversión Global',    value => _pct($act_sum, $cli_sum), icon => 'bi-trophy-fill',  tone => 'warning' },
    );
    @columns = (
        { key => 'ejecutivo',  label => 'Ejecutivo',      align => 'left'  },
        { key => 'clientes',   label => 'Cartera',        align => 'right' },
        { key => 'activos',    label => 'Activos',        align => 'right' },
        { key => 'prospectos', label => 'Prospectos',     align => 'right' },
        { key => 'conversion', label => 'Conversión',     align => 'right' },
        { key => 'subs_act',   label => 'Subs. Activas',  align => 'right' },
        { key => 'mrr',        label => 'MRR Vigente',    align => 'right' },
        { key => 'cobrado',    label => 'Cobranza Real',  align => 'right' },
        { key => 'cxc',        label => 'CXC Pendiente',  align => 'right' },
    );
}

# ==============================================================================
# REPORTE 8: TRAZABILIDAD DE CONTROL DE ACCESO SAAS
# ==============================================================================
elsif ($rep_key eq 'r08_acceso') {
    $fuente = 'dat/crm/crm_access_log.dat';
    my ($tot, $conf, $sat, $pend_err) = (0, 0, 0, 0);

    for my $a (@$acc_all) {
        my $cid = $a->{ID_CLIENTE} // '';
        next if $f_ejecutivo ne '' && !$cli_permitidos{$cid};
        next unless _fecha_en_rango($a->{FECHA_SOLICITUD}, $desde, $hasta);

        my $st = lc($a->{ESTADO_EJECUCION} // '');
        $tot++;
        $conf++     if $st eq 'confirmada';
        $sat++      if $st eq 'omitida_satelite';
        $pend_err++ if $st =~ /^(solicitada|en_proceso|error)$/;

        my $org = $a->{ID_ORG_SAAS} // '';
        push @rows, {
            id_acceso => $a->{ID_ACCESO} // '',
            fecha     => $a->{FECHA_SOLICITUD} // '',
            sub_id    => $a->{ID_SUSCRIPCION} // '',
            cliente   => $cli_map{$cid}{NOMBRE_COMERCIAL} // ($cid || 'N/A'),
            tenant    => $org ne '' ? "#$org" : 'Sin tenant',
            operacion => $a->{OPERACION} // '',
            estado    => $a->{ESTADO_EJECUCION} // '',
            motivo    => $a->{MOTIVO} // '',
            resultado => $a->{RESULTADO_TECNICO} // '',
            usuario   => $a->{USUARIO} // '',
        };
    }
    @rows = sort { ($b->{fecha} cmp $a->{fecha}) } @rows;

    @kpis = (
        { label => 'Eventos de Acceso', value => "$tot",      icon => 'bi-shield-check',       tone => 'primary' },
        { label => 'Confirmados',       value => "$conf",     icon => 'bi-check-circle-fill',  tone => 'teal'    },
        { label => 'Blindaje Satélite', value => "$sat",      icon => 'bi-lock-fill',          tone => 'info'    },
        { label => 'Pendientes/Error',  value => "$pend_err", icon => 'bi-exclamation-circle', tone => 'warning' },
    );
    @columns = (
        { key => 'id_acceso', label => 'Folio',       align => 'left'   },
        { key => 'fecha',     label => 'Solicitud',   align => 'center' },
        { key => 'sub_id',    label => 'Suscripción', align => 'center' },
        { key => 'cliente',   label => 'Cliente',     align => 'left'   },
        { key => 'tenant',    label => 'Tenant',      align => 'center' },
        { key => 'operacion', label => 'Operación',   align => 'center' },
        { key => 'estado',    label => 'Estado',      align => 'center' },
        { key => 'motivo',    label => 'Motivo',      align => 'left'   },
        { key => 'resultado', label => 'Resultado',   align => 'left'   },
        { key => 'usuario',   label => 'Operador',    align => 'left'   },
    );
}

# ==============================================================================
# REPORTE 9: EFECTIVIDAD DE COMUNICACIONES Y CRON
# ==============================================================================
elsif ($rep_key eq 'r09_comunicaciones') {
    $fuente = 'dat/crm/crm_comunicaciones_log.dat + crm_automation_runs.dat';
    my ($tot_c, $ok_c, $err_c, $cron_cnt) = (0, 0, 0, 0);

    for my $r (@$runs_all) {
        next unless _fecha_en_rango($r->{FECHA_HORA}, $desde, $hasta);
        $cron_cnt++;
    }

    for my $m (@$com_all) {
        my $cid = $m->{ID_CLIENTE} // '';
        next if $f_ejecutivo ne '' && !$cli_permitidos{$cid};
        next unless _fecha_en_rango($m->{FECHA_HORA}, $desde, $hasta);

        my $st = $m->{ESTADO_ENVIO} // '';
        $tot_c++;
        if ($st =~ /Error/i) { $err_c++; }
        else                 { $ok_c++;  }

        push @rows, {
            id_log    => $m->{ID_LOG} // '',
            fecha     => $m->{FECHA_HORA} // '',
            cliente   => $cli_map{$cid}{NOMBRE_COMERCIAL} // ($cid || 'N/A'),
            plantilla => $m->{CLAVE_PLANTILLA} || 'Libre',
            canal     => $m->{CANAL} // 'Correo',
            destino   => $m->{DESTINATARIO} // '',
            estado    => $st,
            usuario   => $m->{USUARIO_PROCESO} // '',
            detalle   => $m->{ERROR_DETALLE} || $m->{ASUNTO} || '',
        };
    }
    @rows = sort { ($b->{fecha} cmp $a->{fecha}) } @rows;

    @kpis = (
        { label => 'Envíos Registrados', value => "$tot_c",           icon => 'bi-envelope-paper',   tone => 'primary' },
        { label => 'Exitosos / Local',   value => "$ok_c",            icon => 'bi-check2-circle',    tone => 'teal'    },
        { label => 'Con Error',          value => "$err_c",           icon => 'bi-x-circle',         tone => 'danger'  },
        { label => 'Corridas Cron',      value => "$cron_cnt",        icon => 'bi-cpu',              tone => 'info'    },
    );
    @columns = (
        { key => 'id_log',    label => 'Folio',       align => 'left'   },
        { key => 'fecha',     label => 'Fecha/Hora',  align => 'center' },
        { key => 'cliente',   label => 'Cliente',     align => 'left'   },
        { key => 'plantilla', label => 'Plantilla',   align => 'left'   },
        { key => 'canal',     label => 'Canal',       align => 'center' },
        { key => 'destino',   label => 'Destinatario',align => 'left'   },
        { key => 'estado',    label => 'Estado',      align => 'center' },
        { key => 'usuario',   label => 'Proceso/Usr', align => 'left'   },
        { key => 'detalle',   label => 'Asunto/Det.', align => 'left'   },
    );
}

# ==============================================================================
# REPORTE 10: SLA Y VOLUMEN DE ATENCIÓN A CLIENTES (TICKETS)
# ==============================================================================
elsif ($rep_key eq 'r10_tickets') {
    $fuente = 'dat/crm/crm_tickets.dat + crm_ticket_seguimientos.dat';
    my %seg_cnt = ();
    for my $sg (@$segs_all) {
        $seg_cnt{$sg->{ID_TICKET} // ''}++;
    }

    my ($tot, $abiertos, $cerrados, $hrs_sum, $hrs_n) = (0, 0, 0, 0, 0);
    for my $t (@$tkts_all) {
        my $cid = $t->{ID_CLIENTE} // '';
        next if $f_ejecutivo ne '' && !$cli_permitidos{$cid};
        next unless _fecha_en_rango($t->{FECHA_APERTURA}, $desde, $hasta);

        my $st = $t->{ESTADO} // 'Abierto';
        $tot++;
        if ($st =~ /^(Resuelto|Cerrado)$/i) { $cerrados++; }
        else                                { $abiertos++; }

        my $sla_txt = 'En curso';
        if (($t->{FECHA_CIERRE} // '') ne '') {
            my $h = _horas_entre($t->{FECHA_APERTURA}, $t->{FECHA_CIERRE});
            if (defined $h) {
                $hrs_sum += $h;
                $hrs_n++;
                $sla_txt = sprintf('%.1f h', $h);
            }
        }

        push @rows, {
            id_ticket    => $t->{ID_TICKET} // '',
            apertura     => $t->{FECHA_APERTURA} // '',
            cliente      => $cli_map{$cid}{NOMBRE_COMERCIAL} // ($cid || 'N/A'),
            categoria    => $t->{CATEGORIA} // '',
            prioridad    => $t->{PRIORIDAD} // '',
            estado       => $st,
            responsable  => $t->{RESPONSABLE} // '',
            seguimientos => int($seg_cnt{$t->{ID_TICKET} // ''} // 0),
            sla          => $sla_txt,
            cierre       => $t->{FECHA_CIERRE} || 'Abierto',
        };
    }
    @rows = sort { ($b->{apertura} cmp $a->{apertura}) } @rows;

    my $sla_prom = $hrs_n > 0 ? sprintf('%.1f hrs', $hrs_sum / $hrs_n) : 'N/A';
    @kpis = (
        { label => 'Total Tickets',      value => "$tot",      icon => 'bi-ticket-perforated', tone => 'primary' },
        { label => 'Abiertos / En curso',value => "$abiertos", icon => 'bi-exclamation-circle',tone => 'warning' },
        { label => 'Resueltos / Cerrados',value => "$cerrados",icon => 'bi-check-circle-fill', tone => 'teal'    },
        { label => 'SLA Prom. Cierre',   value => $sla_prom,   icon => 'bi-stopwatch',         tone => 'info'    },
    );
    @columns = (
        { key => 'id_ticket',    label => 'Ticket',       align => 'left'   },
        { key => 'apertura',     label => 'Apertura',     align => 'center' },
        { key => 'cliente',      label => 'Cliente',      align => 'left'   },
        { key => 'categoria',    label => 'Categoría',    align => 'left'   },
        { key => 'prioridad',    label => 'Prioridad',    align => 'center' },
        { key => 'estado',       label => 'Estado',       align => 'center' },
        { key => 'responsable',  label => 'Responsable',  align => 'left'   },
        { key => 'seguimientos', label => 'Seg.',         align => 'right'  },
        { key => 'sla',          label => 'SLA Cierre',   align => 'right'  },
        { key => 'cierre',       label => 'Cierre',       align => 'center' },
    );
}

_json_out({
    status  => 'success',
    reporte => {
        clave       => $meta->{clave},
        numero      => $meta->{numero},
        grupo       => $meta->{grupo},
        icono       => $meta->{icono},
        titulo      => $meta->{titulo},
        subtitulo   => $meta->{subtitulo},
        fuente      => $fuente,
        generado_en => $ahora,
        rango       => ($desde || $hasta) ? (($desde || 'Inicio') . ' a ' . ($hasta || 'Hoy')) : 'Histórico completo',
    },
    kpis    => \@kpis,
    columns => \@columns,
    rows    => \@rows,
    total   => scalar(@rows),
});
