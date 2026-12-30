#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use POSIX qw(strftime);
use Time::Local qw(timelocal);
use Encode qw(decode_utf8);
use FindBin;
use File::Spec;

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla
    leer_crm_tabla_hashes
    guardar_crm_fila
    reescribir_crm_tabla
    siguiente_folio_crm
    obtener_config_crm
    calcular_estado_suscripcion
    normalizar_mrr
    obtener_badge_estado_crm
    registrar_auditoria_crm
);
use utils::crm_access_controller qw(sincronizar_estado_tenant_si_activo);

my $sd = check_session();
my $q  = $sd->{q};

print $q->header(-type => 'application/json', -charset => 'UTF-8');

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
    print JSON::PP->new->utf8(1)->encode($ref);
    exit;
}

my $action = lc(_p('action', 'list'));
my $perm_req = 'R';
if ($action eq 'save') {
    $perm_req = _p('id_suscripcion') ne '' ? 'U' : 'C';
} elsif ($action =~ /^(renew|change_plan|grant_grace|change_lifecycle|confirm_access|unlock_access)$/) {
    $perm_req = 'U';
} elsif ($action eq 'delete') {
    $perm_req = 'D';
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_suscripciones', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();
my $usuario    = $sd->{usuario} // 'Sistema';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;
my $hoy        = strftime('%Y-%m-%d', localtime());
my $ahora      = strftime('%Y-%m-%d %H:%M:%S', localtime());

# Utilidad de calendario determinista para sumar meses según periodicidad
sub _sumar_meses_iso {
    my ($iso, $meses) = @_;
    return $iso unless defined $iso && $iso =~ /^(\d{4})-(\d{2})-(\d{2})/;
    my ($y, $m, $d) = ($1, $2, $3);
    my $total_m = ($m - 1) + int($meses || 1);
    $y += int($total_m / 12);
    $m  = ($total_m % 12) + 1;
    my @dim = (0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31);
    $dim[2] = 29 if (($y % 4 == 0 && $y % 100 != 0) || ($y % 400 == 0));
    $d = $dim[$m] if $d > $dim[$m];
    return sprintf('%04d-%02d-%02d', $y, $m, $d);
}

sub _meses_por_periodicidad {
    my ($per) = @_;
    my $p = lc($per // 'mensual');
    return 12 if $p =~ /anual/;
    return 6  if $p =~ /semestral/;
    return 3  if $p =~ /trimestral/;
    return 2  if $p =~ /bimestral/;
    return 1;
}

sub _sumar_dias_iso {
    my ($iso, $dias) = @_;
    return $iso unless defined $iso && $iso =~ /^(\d{4})-(\d{2})-(\d{2})/;
    my $ep = eval { timelocal(0, 0, 12, $3, $2 - 1, $1 - 1900) };
    return $iso unless defined $ep;
    my $n = $ep + (int($dias || 0) * 86400);
    return strftime('%Y-%m-%d', localtime($n));
}

sub _puede_ver_sub {
    my ($sub) = @_;
    return 1 if $is_global;
    return (($sub->{ID_EJECUTIVO} // '') eq $id_usuario) ? 1 : 0;
}

sub _crear_cargo_automatico {
    my (%args) = @_;
    my $importe = sprintf('%.2f', ($args{importe} // 0) + 0);
    return '' if ($importe + 0) <= 0;
    my $id_cargo = siguiente_folio_crm('CRG', 4);
    my $flim = $args{fecha_limite} || _sumar_dias_iso($hoy, 5);
    guardar_crm_fila('crm_cargos.dat', [
        $id_cargo,
        $args{id_cliente},
        $args{id_suscripcion},
        $args{concepto} || 'Suscripción SaaS',
        $args{tipo_cargo} || 'Suscripción',
        $hoy,
        $flim,
        $importe,
        '0.00',
        $importe,
        'Pendiente',
        $args{referencia_periodo} || '',
        $usuario,
        $ahora,
    ]);
    return $id_cargo;
}

# ==============================================================================
# 1. METADATA (CLIENTES, PRODUCTOS Y PLANES PARA MODALES)
# ==============================================================================
if ($action eq 'metadata') {
    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my $prods    = leer_crm_tabla_hashes('crm_productos.dat');
    my $planes   = leer_crm_tabla_hashes('crm_planes.dat');
    my $cfg      = obtener_config_crm();

    my @cli_ok = grep { $is_global || (($_->{ID_EJECUTIVO} // '') eq $id_usuario) } @$clientes;
    my @prd_ok = grep { ($_->{ACTIVO} // '1') eq '1' } @$prods;
    my @pln_ok = grep { ($_->{ACTIVO} // '1') eq '1' } @$planes;

    _json_out({
        status        => 'success',
        hoy           => $hoy,
        dias_gracia   => int($cfg->{DIAS_GRACIA_DEFAULT} // 5),
        clientes      => \@cli_ok,
        productos     => \@prd_ok,
        planes        => \@pln_ok,
    });
}

# ==============================================================================
# 2. LISTAR SUSCRIPCIONES (DATATABLES SERVER-SIDE AJAX)
# ==============================================================================
if ($action eq 'list') {
    my $subs     = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my $prods    = leer_crm_tabla_hashes('crm_productos.dat');
    my $planes   = leer_crm_tabla_hashes('crm_planes.dat');
    my $cargos   = leer_crm_tabla_hashes('crm_cargos.dat');
    my $cfg      = obtener_config_crm();

    my %cli_map = map { $_->{ID_CLIENTE}  => $_ } @$clientes;
    my %prd_map = map { $_->{ID_PRODUCTO} => $_ } @$prods;
    my %pln_map = map { $_->{ID_PLAN}     => $_ } @$planes;

    my %saldo_by_sub = ();
    foreach my $cg (@$cargos) {
        my $sid = $cg->{ID_SUSCRIPCION} // '';
        $saldo_by_sub{$sid} += ($cg->{SALDO} // 0) + 0 if $sid ne '';
    }

    my $f_estado  = _p('estado', 'ALL');
    my $f_cliente = _p('id_cliente', '');
    my $f_prod    = _p('id_producto', 'ALL');
    my $search    = lc(_p('search[value]', _p('q', '')));

    my %cnt = (
        all        => 0,
        activas    => 0,
        por_vencer => 0,
        en_gracia  => 0,
        vencidas   => 0,
        suspendidas => 0,
        canceladas => 0,
        pendientes => 0,
    );
    my $mrr_total_activo = 0;
    my @rows_out = ();

    foreach my $s (@$subs) {
        next unless _puede_ver_sub($s);
        next if $f_cliente ne '' && ($s->{ID_CLIENTE} // '') ne $f_cliente;

        my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
        my $est  = $calc->{estado_efectivo};
        my $mrr  = normalizar_mrr($s->{PRECIO_CONTRATADO}, $s->{PERIODICIDAD}, $s->{DESCUENTO_PCT});
        my $neto = (($s->{PRECIO_CONTRATADO} // 0) + 0) * (1 - ((($s->{DESCUENTO_PCT} // 0) + 0) / 100));

        $cnt{all}++;
        if    ($est eq 'Activa')     { $cnt{activas}++;     $mrr_total_activo += $mrr; }
        elsif ($est eq 'Por vencer') { $cnt{por_vencer}++;  $cnt{activas}++; $mrr_total_activo += $mrr; }
        elsif ($est eq 'En gracia')  { $cnt{en_gracia}++;   $mrr_total_activo += $mrr; }
        elsif ($est eq 'Vencida')    { $cnt{vencidas}++;    }
        elsif ($est eq 'Suspendida') { $cnt{suspendidas}++; }
        elsif ($est eq 'Pendiente')  { $cnt{pendientes}++;  }
        else                         { $cnt{canceladas}++;  }

        if ($f_estado ne 'ALL' && $f_estado ne '') {
            if ($f_estado eq 'Activas_Grupo') {
                next unless $est eq 'Activa' || $est eq 'Por vencer';
            } elsif ($f_estado eq 'Canceladas_Grupo') {
                next unless $est eq 'Cancelada' || $est eq 'Finalizada';
            } else {
                next unless lc($est) eq lc($f_estado);
            }
        }
        next if $f_prod ne 'ALL' && $f_prod ne '' && ($s->{ID_PRODUCTO} // '') ne $f_prod;

        my $c_obj = $cli_map{$s->{ID_CLIENTE} // ''}  || {};
        my $p_obj = $prd_map{$s->{ID_PRODUCTO} // ''} || {};
        my $l_obj = $pln_map{$s->{ID_PLAN} // ''}     || {};

        my $item = {
            %$s,
            CLIENTE_NOMBRE  => $c_obj->{NOMBRE_COMERCIAL} || $s->{ID_CLIENTE},
            PRODUCTO_NOMBRE => $p_obj->{NOMBRE}           || $s->{ID_PRODUCTO},
            PLAN_NOMBRE     => $l_obj->{NOMBRE}           || $s->{ID_PLAN},
            IMPORTE_NETO    => sprintf('%.2f', $neto),
            MRR_NORMALIZADO => sprintf('%.2f', $mrr),
            SALDO_ADEUDO    => sprintf('%.2f', ($saldo_by_sub{$s->{ID_SUSCRIPCION}} // 0) + 0),
            ESTADO_EFECTIVO => $est,
            ES_CALCULADO    => $calc->{es_calculado},
            DIAS_RESTANTES  => $calc->{dias_restantes},
            BADGE           => $calc->{badge},
            BADGE_ACCESO    => obtener_badge_estado_crm($s->{ESTADO_ACCESO} || 'habilitado'),
        };

        if ($search ne '') {
            my $hay = lc(join(' ',
                $item->{ID_SUSCRIPCION}, $item->{ID_CLIENTE}, $item->{CLIENTE_NOMBRE},
                $item->{PRODUCTO_NOMBRE}, $item->{PLAN_NOMBRE}, $item->{PERIODICIDAD},
                $item->{ESTADO_EFECTIVO}, $item->{ESTADO_ACCESO}, $item->{FECHA_FIN}
            ));
            next if index($hay, $search) == -1;
        }

        push @rows_out, $item;
    }

    my $order_col = int(_p('order[0][column]', 0));
    my $order_dir = lc(_p('order[0][dir]', 'desc')) eq 'asc' ? 1 : -1;
    my @col_keys  = qw(ID_SUSCRIPCION PLAN_NOMBRE FECHA_FIN IMPORTE_NETO ESTADO_EFECTIVO ESTADO_ACCESO);
    my $sort_key  = $col_keys[$order_col] // 'ID_SUSCRIPCION';

    @rows_out = sort {
        if ($sort_key eq 'IMPORTE_NETO') {
            return $order_dir * (($a->{IMPORTE_NETO} + 0) <=> ($b->{IMPORTE_NETO} + 0));
        }
        return $order_dir * (lc($a->{$sort_key} // '') cmp lc($b->{$sort_key} // ''));
    } @rows_out;

    my $filtered = scalar(@rows_out);
    my $draw     = int(_p('draw', 0));
    my $start    = int(_p('start', 0));
    my $length   = int(_p('length', 10));

    my @page = @rows_out;
    if ($draw > 0 && $length > 0) {
        my $end = $start + $length - 1;
        $end = $#rows_out if $end > $#rows_out;
        @page = ($start <= $#rows_out) ? @rows_out[$start .. $end] : ();
    }

    _json_out({
        status          => 'success',
        draw            => $draw,
        recordsTotal    => $cnt{all},
        recordsFiltered => $filtered,
        counters        => \%cnt,
        mrr_activo      => sprintf('%.2f', $mrr_total_activo),
        data            => \@page,
    });
}

# ==============================================================================
# 3. OBTENER DETALLE DE SUSCRIPCIÓN (PARA DRAWER)
# ==============================================================================
if ($action eq 'get') {
    my $id_sub = _p('id_suscripcion');
    _json_out({ status => 'error', message => 'ID de suscripción requerido.' }) unless $id_sub ne '';

    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my ($s)  = grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$subs;
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $s;
    _json_out({ status => 'error', code => 403, message => 'Acceso denegado a esta suscripción.' }) unless _puede_ver_sub($s);

    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my $prods    = leer_crm_tabla_hashes('crm_productos.dat');
    my $planes   = leer_crm_tabla_hashes('crm_planes.dat');
    my ($cli)    = grep { ($_->{ID_CLIENTE}  // '') eq ($s->{ID_CLIENTE}  // '') } @$clientes;
    my ($prd)    = grep { ($_->{ID_PRODUCTO} // '') eq ($s->{ID_PRODUCTO} // '') } @$prods;
    my ($pln)    = grep { ($_->{ID_PLAN}     // '') eq ($s->{ID_PLAN}     // '') } @$planes;

    my $cfg  = obtener_config_crm();
    my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
    my $mrr  = normalizar_mrr($s->{PRECIO_CONTRATADO}, $s->{PERIODICIDAD}, $s->{DESCUENTO_PCT});
    my $neto = (($s->{PRECIO_CONTRATADO} // 0) + 0) * (1 - ((($s->{DESCUENTO_PCT} // 0) + 0) / 100));

    my $all_cargos = leer_crm_tabla_hashes('crm_cargos.dat');
    my @cargos_sub = grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$all_cargos;
    my $adeudo = 0;
    foreach my $cg (@cargos_sub) { $adeudo += ($cg->{SALDO} // 0) + 0; }

    my $all_acc = leer_crm_tabla_hashes('crm_access_log.dat');
    my @acc_sub = reverse grep { ($_->{ID_SUSCRIPCION} // '') eq $id_sub } @$all_acc;

    my $all_aud = leer_crm_tabla_hashes('crm_auditoria.dat');
    my @aud_sub = reverse grep {
        (($_->{ID_ENTIDAD} // '') eq $id_sub) || (($_->{DETALLE_JSON} // '') =~ /\Q$id_sub\E/)
    } @$all_aud;

    _json_out({
        status      => 'success',
        suscripcion => {
            %$s,
            CLIENTE_NOMBRE  => ($cli ? $cli->{NOMBRE_COMERCIAL} : $s->{ID_CLIENTE}),
            PRODUCTO_NOMBRE => ($prd ? $prd->{NOMBRE}           : $s->{ID_PRODUCTO}),
            PLAN_NOMBRE     => ($pln ? $pln->{NOMBRE}           : $s->{ID_PLAN}),
            IMPORTE_NETO    => sprintf('%.2f', $neto),
            MRR_NORMALIZADO => sprintf('%.2f', $mrr),
            SALDO_ADEUDO    => sprintf('%.2f', $adeudo),
            ESTADO_EFECTIVO => $calc->{estado_efectivo},
            DIAS_RESTANTES  => $calc->{dias_restantes},
            BADGE           => $calc->{badge},
            BADGE_ACCESO    => obtener_badge_estado_crm($s->{ESTADO_ACCESO} || 'habilitado'),
        },
        cargos      => \@cargos_sub,
        access_log  => \@acc_sub,
        auditoria   => \@aud_sub,
    });
}

# ==============================================================================
# 4. CREAR / EDITAR CONDICIONES DE SUSCRIPCIÓN
# ==============================================================================
if ($action eq 'save') {
    my $id_sub   = _p('id_suscripcion');
    my $id_cli   = _p('id_cliente');
    my $id_prod  = _p('id_producto');
    my $id_plan  = _p('id_plan');
    my $precio   = _p('precio_contratado', '0');
    my $desc_pct = _p('descuento_pct', '0');
    my $per      = _p('periodicidad', 'Mensual');
    my $f_ini    = _p('fecha_inicio', $hoy);
    my $f_fin    = _p('fecha_fin', '');
    my $politica = _p('politica_renovacion', 'Manual');
    my $gracia   = int(_p('dias_gracia', 5));
    my $est_adm  = _p('estado_admin', 'Activa');
    my $excep    = _p('excepcion_no_bloquear', '0') eq '1' ? '1' : '0';
    my $motivo   = _p('motivo_estado', 'Contratación comercial');
    my $gen_crg  = _p('generar_cargo', '0') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'Cliente, producto, plan y fecha de inicio son obligatorios.' })
        unless $id_cli ne '' && $id_prod ne '' && $id_plan ne '' && $f_ini =~ /^\d{4}-\d{2}-\d{2}$/;
    _json_out({ status => 'error', message => 'El precio contratado debe ser numérico válido.' })
        unless $precio =~ /^\d+(?:\.\d{1,2})?$/;
    _json_out({ status => 'error', message => 'El descuento debe estar entre 0 y 100.' })
        unless $desc_pct =~ /^\d+(?:\.\d{1,2})?$/ && ($desc_pct + 0) <= 100;

    if ($f_fin !~ /^\d{4}-\d{2}-\d{2}$/) {
        $f_fin = _sumar_meses_iso($f_ini, _meses_por_periodicidad($per));
    }
    _json_out({ status => 'error', message => 'La fecha de vencimiento no puede ser anterior a la fecha de inicio.' })
        if $f_fin lt $f_ini;

    $precio   = sprintf('%.2f', $precio + 0);
    $desc_pct = sprintf('%.2f', $desc_pct + 0);
    $gracia   = 0 if $gracia < 0;

    # Validar cliente y resolver ID_ORG_SAAS y ejecutivo
    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli)    = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$clientes;
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $cli;
    if (!$is_global && ($cli->{ID_EJECUTIVO} // '') ne $id_usuario) {
        _json_out({ status => 'error', code => 403, message => 'Solo puede contratar suscripciones para clientes de su cartera.' });
    }
    my $id_org_saas = $cli->{ID_ORG_SAAS} // '';
    my $id_ej       = $cli->{ID_EJECUTIVO} || $id_usuario;

    if ($id_sub ne '') {
        my $rows  = leer_crm_tabla('crm_suscripciones.dat');
        my $found = 0;
        foreach my $r (@$rows) {
            if (($r->[0] // '') eq $id_sub) {
                if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                    _json_out({ status => 'error', code => 403, message => 'Sin permiso para editar esta suscripción.' });
                }
                $r->[3]  = $id_prod;
                $r->[4]  = $id_plan;
                $r->[5]  = $precio;
                $r->[6]  = $desc_pct;
                $r->[7]  = $per;
                $r->[8]  = $f_ini;
                $r->[9]  = $f_fin;
                $r->[10] = $politica;
                $r->[11] = $gracia;
                $r->[14] = $excep;
                $r->[15] = $motivo;
                $r->[18] = $ahora;
                $found   = 1;
                last;
            }
        }
        _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;
        reescribir_crm_tabla('crm_suscripciones.dat', $rows);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
            id_entidad => $id_sub, accion => 'UPDATE_CONDITIONS', motivo => $motivo,
            detalle => { id_cliente => $id_cli, precio => $precio, descuento => $desc_pct, periodicidad => $per, inicio => $f_ini, fin => $f_fin }
        );
        _json_out({ status => 'success', id_suscripcion => $id_sub, message => 'Condiciones de suscripción actualizadas.' });
    } else {
        $est_adm = 'Activa' unless $est_adm eq 'Pendiente' || $est_adm eq 'Activa';
        my $est_acc = ($est_adm eq 'Activa') ? 'habilitado' : 'pendiente';
        my $nid     = siguiente_folio_crm('SUB', 4);

        guardar_crm_fila('crm_suscripciones.dat', [
            $nid, $id_cli, $id_org_saas, $id_prod, $id_plan, $precio, $desc_pct,
            $per, $f_ini, $f_fin, $politica, $gracia, $est_adm, $est_acc,
            $excep, $motivo, $id_ej, $hoy, $ahora
        ]);

        my $cargo_id = '';
        if ($gen_crg) {
            my $neto = ($precio + 0) * (1 - (($desc_pct + 0) / 100));
            $cargo_id = _crear_cargo_automatico(
                id_cliente         => $id_cli,
                id_suscripcion     => $nid,
                concepto           => "Suscripción $nid ($per $f_ini a $f_fin)",
                tipo_cargo         => $per,
                importe            => $neto,
                fecha_limite       => _sumar_dias_iso($f_ini, $gracia > 0 ? $gracia : 5),
                referencia_periodo => "$f_ini..$f_fin",
            );
        }

        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
            id_entidad => $nid, accion => 'CREATE', motivo => $motivo,
            detalle => { id_cliente => $id_cli, id_plan => $id_plan, precio => $precio, descuento => $desc_pct, inicio => $f_ini, fin => $f_fin, cargo_generado => $cargo_id }
        );
        my $msg = $cargo_id ne ''
            ? "Suscripción $nid creada y cargo $cargo_id generado en Cobranza."
            : "Suscripción $nid creada correctamente.";
        _json_out({ status => 'success', id_suscripcion => $nid, id_cargo => $cargo_id, message => $msg });
    }
}

# ==============================================================================
# 5. RENOVAR SUSCRIPCIÓN (INDEPENDIENTE DEL PAGO)
# ==============================================================================
if ($action eq 'renew') {
    my $id_sub   = _p('id_suscripcion');
    my $n_ini    = _p('nueva_fecha_inicio');
    my $n_fin    = _p('nueva_fecha_fin');
    my $n_precio = _p('precio_contratado');
    my $n_desc   = _p('descuento_pct', '0');
    my $motivo   = _p('motivo');
    my $gen_crg  = _p('generar_cargo', '1') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'Suscripción, fechas y motivo son obligatorios para renovar.' })
        unless $id_sub ne '' && $n_ini =~ /^\d{4}-\d{2}-\d{2}$/ && $n_fin =~ /^\d{4}-\d{2}-\d{2}$/ && $motivo ne '';
    _json_out({ status => 'error', message => 'La fecha de vencimiento debe ser posterior al inicio.' })
        if $n_fin lt $n_ini;

    my $rows  = leer_crm_tabla('crm_suscripciones.dat');
    my $found = 0;
    my ($id_cli, $per, $prev_fin) = ('', 'Mensual', '');
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_sub) {
            if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' });
            }
            $id_cli   = $r->[1];
            $per      = $r->[7] || 'Mensual';
            $prev_fin = $r->[9] || '';
            $r->[5]   = sprintf('%.2f', $n_precio + 0) if $n_precio =~ /^\d+(?:\.\d{1,2})?$/;
            $r->[6]   = sprintf('%.2f', $n_desc + 0)   if $n_desc   =~ /^\d+(?:\.\d{1,2})?$/;
            $r->[8]   = $n_ini;
            $r->[9]   = $n_fin;
            $r->[12]  = 'Activa';
            $r->[15]  = $motivo;
            $r->[18]  = $ahora;
            $n_precio = $r->[5];
            $n_desc   = $r->[6];
            $found    = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;
    reescribir_crm_tabla('crm_suscripciones.dat', $rows);

    my $cargo_id = '';
    if ($gen_crg) {
        my $neto = ($n_precio + 0) * (1 - (($n_desc + 0) / 100));
        $cargo_id = _crear_cargo_automatico(
            id_cliente         => $id_cli,
            id_suscripcion     => $id_sub,
            concepto           => "Renovación $id_sub ($per $n_ini a $n_fin)",
            tipo_cargo         => 'Renovación',
            importe            => $neto,
            fecha_limite       => _sumar_dias_iso($n_ini, 5),
            referencia_periodo => "$n_ini..$n_fin",
        );
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
        id_entidad => $id_sub, accion => 'RENEW', motivo => $motivo,
        detalle => { id_cliente => $id_cli, fin_anterior => $prev_fin, nuevo_inicio => $n_ini, nuevo_fin => $n_fin, cargo_generado => $cargo_id }
    );
    _json_out({
        status  => 'success',
        id_cargo => $cargo_id,
        message => $cargo_id ne ''
            ? "Suscripción $id_sub renovada hasta $n_fin y cargo $cargo_id emitido."
            : "Suscripción $id_sub renovada hasta $n_fin (sin cargo automático)."
    });
}

# ==============================================================================
# 6. CAMBIO DE PLAN (UPGRADE / DOWNGRADE)
# ==============================================================================
if ($action eq 'change_plan') {
    my $id_sub   = _p('id_suscripcion');
    my $n_prod   = _p('id_producto');
    my $n_plan   = _p('id_plan');
    my $n_per    = _p('periodicidad', 'Mensual');
    my $n_precio = _p('precio_contratado', '0');
    my $n_desc   = _p('descuento_pct', '0');
    my $motivo   = _p('motivo');

    _json_out({ status => 'error', message => 'Suscripción, nuevo plan y motivo son obligatorios.' })
        unless $id_sub ne '' && $n_prod ne '' && $n_plan ne '' && $motivo ne '';

    my $rows  = leer_crm_tabla('crm_suscripciones.dat');
    my $found = 0;
    my ($id_cli, $plan_ant) = ('', '');
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_sub) {
            if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' });
            }
            $id_cli   = $r->[1];
            $plan_ant = $r->[4];
            $r->[3]   = $n_prod;
            $r->[4]   = $n_plan;
            $r->[5]   = sprintf('%.2f', $n_precio + 0);
            $r->[6]   = sprintf('%.2f', $n_desc + 0);
            $r->[7]   = $n_per;
            $r->[15]  = $motivo;
            $r->[18]  = $ahora;
            $found    = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;
    reescribir_crm_tabla('crm_suscripciones.dat', $rows);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
        id_entidad => $id_sub, accion => 'CHANGE_PLAN', motivo => $motivo,
        detalle => { id_cliente => $id_cli, plan_anterior => $plan_ant, plan_nuevo => $n_plan, precio => $n_precio, periodicidad => $n_per }
    );
    _json_out({ status => 'success', message => "Plan actualizado correctamente en suscripción $id_sub." });
}

# ==============================================================================
# 7. AUTORIZAR GRACIA Y EXCEPCIÓN DE NO-BLOQUEO
# ==============================================================================
if ($action eq 'grant_grace') {
    my $id_sub = _p('id_suscripcion');
    my $gracia = int(_p('dias_gracia', 5));
    my $excep  = _p('excepcion_no_bloquear', '0') eq '1' ? '1' : '0';
    my $motivo = _p('motivo');

    _json_out({ status => 'error', message => 'Suscripción y motivo son obligatorios.' })
        unless $id_sub ne '' && $motivo ne '';
    $gracia = 0 if $gracia < 0;

    my $rows  = leer_crm_tabla('crm_suscripciones.dat');
    my $found = 0;
    my $id_cli = '';
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_sub) {
            if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' });
            }
            $id_cli  = $r->[1];
            $r->[11] = $gracia;
            $r->[14] = $excep;
            $r->[15] = $motivo;
            $r->[18] = $ahora;
            $found   = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;
    reescribir_crm_tabla('crm_suscripciones.dat', $rows);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
        id_entidad => $id_sub, accion => 'GRANT_GRACE', motivo => $motivo,
        detalle => { id_cliente => $id_cli, dias_gracia => $gracia, excepcion_no_bloquear => $excep }
    );
    _json_out({ status => 'success', message => "Tolerancia de gracia ($gracia días) actualizada." });
}

# ==============================================================================
# 8. CAMBIO DE CICLO DE VIDA SENSIBLE (ACTIVAR / SUSPENDER / REACTIVAR / CANCELAR / FINALIZAR)
#    Nota de blindaje: No escribe en dat/negocios.dat. Registra solicitud de acceso en dat/crm/crm_access_log.dat
# ==============================================================================
if ($action eq 'change_lifecycle') {
    my $id_sub    = _p('id_suscripcion');
    my $op        = lc(_p('operacion')); # activate | suspend | reactivate | cancel | finish
    my $cat_mot   = _p('categoria_motivo', 'administrativo');
    my $motivo    = _p('motivo');
    my $forzar    = _p('forzar_excepcion', '0') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'Suscripción, operación y motivo detallado son obligatorios.' })
        unless $id_sub ne '' && $op =~ /^(activate|suspend|reactivate|cancel|finish)$/ && $motivo ne '';

    my $rows  = leer_crm_tabla('crm_suscripciones.dat');
    my $found = 0;
    my ($id_cli, $id_org, $prev_est, $nuevo_est, $nuevo_acc, $id_acc_log) = ('', '', '', '', '', '');

    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_sub) {
            if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' });
            }
            $id_cli   = $r->[1];
            $id_org   = $r->[2] // '';
            $prev_est = $r->[12] // '';

            if ($op eq 'suspend' && ($r->[14] // '0') eq '1' && !$forzar) {
                _json_out({
                    status => 'error',
                    code   => 'EXCEPCION_ACTIVA',
                    message => 'Esta suscripción tiene activa una Excepción de No-Bloqueo. Confirme explícitamente o retire la excepción antes de suspender.'
                });
            }

            my $tiene_tenant = ($id_org ne '') ? 1 : 0;

            if    ($op eq 'activate')   { $nuevo_est = 'Activa';     $nuevo_acc = 'habilitado'; }
            elsif ($op eq 'suspend')    { $nuevo_est = 'Suspendida'; $nuevo_acc = $tiene_tenant ? 'pendiente_bloqueo' : 'bloqueado'; }
            elsif ($op eq 'reactivate') { $nuevo_est = 'Activa';     $nuevo_acc = $tiene_tenant ? 'pendiente_reactivacion' : 'habilitado'; }
            elsif ($op eq 'cancel')     { $nuevo_est = 'Cancelada';  $nuevo_acc = $tiene_tenant ? 'pendiente_bloqueo' : 'bloqueado'; }
            elsif ($op eq 'finish')     { $nuevo_est = 'Finalizada'; $nuevo_acc = $tiene_tenant ? 'pendiente_bloqueo' : 'bloqueado'; }

            $r->[12] = $nuevo_est;
            $r->[13] = $nuevo_acc;
            $r->[15] = "[$cat_mot] $motivo";
            $r->[18] = $ahora;
            $found   = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;
    reescribir_crm_tabla('crm_suscripciones.dat', $rows);

    # Registrar trazabilidad de acceso en dat/crm/crm_access_log.dat
    if ($op eq 'suspend' || $op eq 'reactivate' || $op eq 'cancel') {
        my $es_pend = ($nuevo_acc =~ /^pendiente_/) ? 1 : 0;
        $id_acc_log = siguiente_folio_crm('ACC', 5);
        guardar_crm_fila('crm_access_log.dat', [
            $id_acc_log,
            $id_sub,
            $id_cli,
            $id_org,
            uc($op),
            "[$cat_mot] $motivo",
            ($es_pend ? 'solicitada' : 'confirmada'),
            ($es_pend
                ? 'En espera de confirmación técnica sobre Tenant SaaS (negocios.dat blindado)'
                : 'Confirmado automáticamente (suscripción sin tenant externo vinculado)'),
            $usuario,
            $ahora,
            ($es_pend ? '' : $ahora)
        ]);
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
        id_entidad => $id_sub, accion => uc($op), motivo => "[$cat_mot] $motivo",
        detalle => { id_cliente => $id_cli, de => $prev_est, a => $nuevo_est, estado_acceso => $nuevo_acc, solicitud_acceso => $id_acc_log }
    );

    my $msg = ($nuevo_acc =~ /^pendiente_/)
        ? "Estado actualizado a '$nuevo_est'. Solicitud técnica $id_acc_log pendiente de confirmación (negocios.dat blindado)."
        : "Suscripción actualizada a '$nuevo_est' y acceso técnico confirmado como '" . obtener_badge_estado_crm($nuevo_acc)->{texto} . "'.";
    _json_out({ status => 'success', estado_admin => $nuevo_est, estado_acceso => $nuevo_acc, id_access_log => $id_acc_log, message => $msg });
}

# ==============================================================================
# 9. CONFIRMAR ACCESO TÉCNICO PENDIENTE (PENDIENTE_REACTIVACION -> HABILITADO / PENDIENTE_BLOQUEO -> BLOQUEADO)
#    Nota de blindaje: Opera 100% sobre /dat/crm/ sin escribir en dat/negocios.dat
# ==============================================================================
if ($action eq 'confirm_access' || $action eq 'unlock_access') {
    my $id_sub = _p('id_suscripcion');
    my $motivo = _p('motivo', 'Verificación y confirmación de estado técnico de acceso');
    _json_out({ status => 'error', message => 'ID de suscripción requerido.' }) unless $id_sub ne '';

    my $rows  = leer_crm_tabla('crm_suscripciones.dat');
    my $found = 0;
    my ($id_cli, $id_org, $acc_prev, $acc_new) = ('', '', '', '');

    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_sub) {
            if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre esta suscripción.' });
            }
            $id_cli   = $r->[1];
            $id_org   = $r->[2] // '';
            $acc_prev = $r->[13] // '';
            if ($action eq 'unlock_access') {
                $acc_new = 'habilitado';
            } elsif ($acc_prev eq 'pendiente_reactivacion' || $acc_prev eq 'bloqueado' || $acc_prev eq 'error' || ($r->[12] // '') eq 'Activa') {
                $acc_new = 'habilitado';
            } elsif ($acc_prev eq 'pendiente_bloqueo') {
                $acc_new = 'bloqueado';
            } else {
                _json_out({ status => 'error', message => 'Esta suscripción ya tiene acceso habilitado.' });
            }
            $r->[13] = $acc_new;
            $r->[18] = $ahora;
            $found   = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;
    reescribir_crm_tabla('crm_suscripciones.dat', $rows);

    # Sincronizar con dat/negocios.dat si Gate 5D (SYNC_ACCESO_NEGOCIOS=1) está activo y el tenant NO es satélite
    my $sync_info = sincronizar_estado_tenant_si_activo($id_org, ($acc_new eq 'habilitado' ? 1 : 0));
    my $res_tec_txt = ($sync_info->{mode} eq 'SYNC_NEGOCIOS_5D')
        ? sprintf('SYNC_NEGOCIOS_5D (desde Suscripciones): Tenant #%s Activo=%d (%s)', $id_org, ($acc_new eq 'habilitado' ? 1 : 0), $motivo)
        : sprintf('%s: Acceso confirmado como %s (%s)', $sync_info->{mode}, $acc_new, $motivo);

    # Actualizar último registro pendiente en crm_access_log.dat a confirmada
    my $acc_rows = leer_crm_tabla('crm_access_log.dat');
    my $updated_log = 0;
    for (my $i = $#$acc_rows; $i >= 0; $i--) {
        if (($acc_rows->[$i][1] // '') eq $id_sub && ($acc_rows->[$i][6] // '') eq 'solicitada') {
            $acc_rows->[$i][6]  = 'confirmada';
            $acc_rows->[$i][7]  = $res_tec_txt;
            $acc_rows->[$i][10] = $ahora;
            $updated_log = 1;
            last;
        }
    }
    if ($updated_log) {
        reescribir_crm_tabla('crm_access_log.dat', $acc_rows);
    } else {
        my $nid_acc = siguiente_folio_crm('ACC', 5);
        guardar_crm_fila('crm_access_log.dat', [
            $nid_acc, $id_sub, $id_cli, $id_org, uc($action), $motivo,
            'confirmada', $res_tec_txt, $usuario, $ahora, $ahora
        ]);
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'ACCESO_SAAS',
        id_entidad => $id_sub, accion => uc($action), motivo => $motivo,
        detalle => { id_cliente => $id_cli, de => $acc_prev, a => $acc_new, sync_mode => $sync_info->{mode} }
    );

    my $lbl = obtener_badge_estado_crm($acc_new)->{texto};
    my $extra = ($sync_info->{mode} eq 'SYNC_NEGOCIOS_5D')
        ? " y sincronizado en dat/negocios.dat (Tenant #$id_org)."
        : ($sync_info->{mode} eq 'SATELITE_PROTEGIDO' ? ' (Tenant satélite protegido: negocios.dat intacto).' : '.');
    _json_out({ status => 'success', estado_acceso => $acc_new, sync_mode => $sync_info->{mode}, message => "Acceso técnico actualizado a '$lbl'$extra" });
}

# ==============================================================================
# 9. ELIMINAR SUSCRIPCIÓN (RBAC D — CON GUARDIA ANTI-BORRADO SI TIENE PAGOS)
# ==============================================================================
if ($action eq 'delete') {
    my $id_sub      = _p('id_suscripcion');
    my $motivo      = _p('motivo');
    my $del_cargos  = _p('eliminar_cargos', '1') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'ID de suscripción y motivo obligatorio son requeridos.' })
        unless $id_sub ne '' && length($motivo) >= 4;

    my $rows  = leer_crm_tabla('crm_suscripciones.dat');
    my $found = 0;
    my @kept  = ();
    my ($id_cli, $plan_id, $est_prev) = ('', '', '');

    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_sub) {
            if (!$is_global && ($r->[16] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Solo puede eliminar suscripciones de su cartera.' });
            }
            $id_cli   = $r->[1] // '';
            $plan_id  = $r->[4] // '';
            $est_prev = $r->[12] // '';
            $found    = 1;
            next;
        }
        push @kept, $r;
    }
    _json_out({ status => 'error', message => 'Suscripción no encontrada.' }) unless $found;

    # Guardia financiera: impedir borrar si existen cargos con abonos aplicados
    my $cargos = leer_crm_tabla('crm_cargos.dat');
    my @cargos_kept = ();
    my $cargos_del  = 0;
    foreach my $cg (@$cargos) {
        if (($cg->[2] // '') eq $id_sub) {
            my $pagado = ($cg->[8] // 0) + 0;
            if ($pagado > 0.005) {
                _json_out({
                    status  => 'error',
                    message => "No se puede eliminar $id_sub porque tiene un cargo ($cg->[0]) con pagos cobrados (\$$pagado). Utilice 'Cancelar' para preservar la trazabilidad contable."
                });
            }
            if ($del_cargos) {
                $cargos_del++;
                next;
            }
        }
        push @cargos_kept, $cg;
    }

    reescribir_crm_tabla('crm_suscripciones.dat', \@kept);
    reescribir_crm_tabla('crm_cargos.dat', \@cargos_kept) if $cargos_del > 0;

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'SUSCRIPCION',
        id_entidad => $id_sub, accion => 'DELETE_SUB', motivo => $motivo,
        detalle => { id_cliente => $id_cli, id_plan => $plan_id, estado_previo => $est_prev, cargos_sin_pago_eliminados => $cargos_del }
    );

    _json_out({
        status  => 'success',
        message => "Suscripción $id_sub eliminada correctamente" . ($cargos_del > 0 ? " (junto con $cargos_del cargo(s) sin pagos)." : '.')
    });
}

_json_out({ status => 'error', message => "Acción no soportada: $action" });
