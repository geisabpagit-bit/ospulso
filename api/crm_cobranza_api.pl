#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use POSIX qw(strftime);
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
    obtener_badge_estado_crm
    registrar_auditoria_crm
);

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

my $action = lc(_p('action', 'list_cargos'));
my $perm_req = 'R';
if ($action =~ /^(save_cargo|register_payment|save_comprobante)$/) {
    $perm_req = 'C';
} elsif ($action eq 'apply_credit') {
    $perm_req = 'U';
} elsif ($action eq 'delete_cargo') {
    $perm_req = 'D';
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_cobranza', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();
my $usuario    = $sd->{usuario} // 'Sistema';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;
my $hoy        = strftime('%Y-%m-%d', localtime());
my $mes_actual = strftime('%Y-%m', localtime());
my $ahora      = strftime('%Y-%m-%d %H:%M:%S', localtime());

# Mapa de clientes accesibles según rol (segregación por ejecutivo)
sub _clientes_permitidos_map {
    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my %map = ();
    my @list = ();
    foreach my $c (@$clientes) {
        next unless $is_global || (($c->{ID_EJECUTIVO} // '') eq $id_usuario);
        $map{$c->{ID_CLIENTE}} = $c;
        push @list, $c;
    }
    return (\%map, \@list);
}

sub _estado_efectivo_cargo {
    my ($cg) = @_;
    my $imp   = ($cg->{IMPORTE} // 0) + 0;
    my $pag   = ($cg->{PAGADO}  // 0) + 0;
    my $saldo = ($cg->{SALDO}   // 0) + 0;
    my $flim  = $cg->{FECHA_LIMITE} // '';

    return 'Pagado'  if $saldo <= 0.009;
    return 'Vencido' if $flim ne '' && $hoy gt $flim;
    return 'Parcial' if $pag > 0.009 && $saldo > 0.009;
    return 'Pendiente';
}

sub _round2 {
    my ($n) = @_;
    return sprintf('%.2f', ($n // 0) + 0) + 0;
}

# ==============================================================================
# 1. METADATA (CLIENTES, SUSCRIPCIONES, CARGOS PENDIENTES Y SALDOS A FAVOR)
# ==============================================================================
if ($action eq 'metadata') {
    my ($cli_map, $cli_list) = _clientes_permitidos_map();
    my $subs   = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $cargos = leer_crm_tabla_hashes('crm_cargos.dat');
    my $pagos  = leer_crm_tabla_hashes('crm_pagos.dat');

    my @subs_ok = grep { exists $cli_map->{$_->{ID_CLIENTE} // ''} } @$subs;
    my @crg_pend = grep {
        exists $cli_map->{$_->{ID_CLIENTE} // ''} && (($_->{SALDO} // 0) + 0) > 0.009
    } @$cargos;
    my @pag_favor = grep {
        exists $cli_map->{$_->{ID_CLIENTE} // ''} && (($_->{SALDO_FAVOR} // 0) + 0) > 0.009
    } @$pagos;

    _json_out({
        status            => 'success',
        hoy               => $hoy,
        clientes          => $cli_list,
        suscripciones     => \@subs_ok,
        cargos_pendientes => \@crg_pend,
        pagos_con_favor   => \@pag_favor,
        metodos_pago      => ['Transferencia SPEI', 'Tarjeta Crédito/Débito', 'Depósito Bancario', 'Efectivo', 'Cheque'],
    });
}

# ==============================================================================
# 2. LISTAR CUENTAS POR COBRAR (DATATABLES SERVER-SIDE AJAX + KPIS CONCILIADOS)
# ==============================================================================
if ($action eq 'list_cargos') {
    my ($cli_map) = _clientes_permitidos_map();
    my $cargos    = leer_crm_tabla_hashes('crm_cargos.dat');
    my $pagos     = leer_crm_tabla_hashes('crm_pagos.dat');
    my $subs      = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my %sub_map   = map { $_->{ID_SUSCRIPCION} => $_ } @$subs;

    my $f_estado  = _p('estado', 'ALL');       # ALL | Pendiente | Parcial | Vencido | Pagado
    my $f_cliente = _p('id_cliente', '');
    my $f_sub     = _p('id_suscripcion', '');
    my $search    = lc(_p('search[value]', _p('q', '')));

    # Calcular KPIs consolidados al centavo sobre cartera permitida
    my ($kpi_pend, $kpi_venc, $kpi_cob_mes, $kpi_favor) = (0, 0, 0, 0);
    my %cnt = (all => 0, pendiente => 0, parcial => 0, vencido => 0, pagado => 0);

    foreach my $pg (@$pagos) {
        next unless exists $cli_map->{$pg->{ID_CLIENTE} // ''};
        next if $f_cliente ne '' && ($pg->{ID_CLIENTE} // '') ne $f_cliente;
        my $fp = $pg->{FECHA_PAGO} // '';
        $kpi_cob_mes += ($pg->{IMPORTE_TOTAL} // 0) + 0 if substr($fp, 0, 7) eq $mes_actual;
        $kpi_favor   += ($pg->{SALDO_FAVOR}   // 0) + 0;
    }

    my @rows_out = ();
    foreach my $cg (@$cargos) {
        my $cid = $cg->{ID_CLIENTE} // '';
        next unless exists $cli_map->{$cid};
        next if $f_cliente ne '' && $cid ne $f_cliente;
        next if $f_sub ne '' && ($cg->{ID_SUSCRIPCION} // '') ne $f_sub;

        my $est   = _estado_efectivo_cargo($cg);
        my $saldo = _round2($cg->{SALDO});
        $cnt{all}++;
        $cnt{lc($est)}++;

        if ($saldo > 0.009) {
            $kpi_pend += $saldo;
            $kpi_venc += $saldo if $est eq 'Vencido';
        }

        next if $f_estado ne 'ALL' && $f_estado ne '' && lc($est) ne lc($f_estado);

        my $cli = $cli_map->{$cid} || {};
        my $item = {
            %$cg,
            CLIENTE_NOMBRE  => $cli->{NOMBRE_COMERCIAL} || $cid,
            ESTADO_EFECTIVO => $est,
            BADGE           => obtener_badge_estado_crm($est),
        };

        if ($search ne '') {
            my $hay = lc(join(' ',
                $item->{ID_CARGO}, $item->{ID_CLIENTE}, $item->{CLIENTE_NOMBRE},
                $item->{ID_SUSCRIPCION}, $item->{CONCEPTO}, $item->{TIPO_CARGO},
                $item->{FECHA_LIMITE}, $item->{ESTADO_EFECTIVO}
            ));
            next if index($hay, $search) == -1;
        }
        push @rows_out, $item;
    }

    my $order_col = int(_p('order[0][column]', 0));
    my $order_dir = lc(_p('order[0][dir]', 'desc')) eq 'asc' ? 1 : -1;
    my @col_keys  = qw(ID_CARGO CLIENTE_NOMBRE FECHA_LIMITE IMPORTE SALDO ESTADO_EFECTIVO);
    my $sort_key  = $col_keys[$order_col] // 'ID_CARGO';

    @rows_out = sort {
        if ($sort_key eq 'IMPORTE' || $sort_key eq 'SALDO') {
            return $order_dir * (($a->{$sort_key} + 0) <=> ($b->{$sort_key} + 0));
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
        kpis            => {
            pendiente   => sprintf('%.2f', $kpi_pend),
            vencida     => sprintf('%.2f', $kpi_venc),
            cobrado_mes => sprintf('%.2f', $kpi_cob_mes),
            saldo_favor => sprintf('%.2f', $kpi_favor),
        },
        data            => \@page,
    });
}

# ==============================================================================
# 3. LISTAR PAGOS RECIBIDOS (DATATABLES SERVER-SIDE AJAX)
# ==============================================================================
if ($action eq 'list_pagos') {
    my ($cli_map) = _clientes_permitidos_map();
    my $pagos     = leer_crm_tabla_hashes('crm_pagos.dat');
    my $f_cliente = _p('id_cliente', '');
    my $search    = lc(_p('search[value]', _p('q', '')));

    my @rows_out = ();
    my $total = 0;
    foreach my $pg (@$pagos) {
        my $cid = $pg->{ID_CLIENTE} // '';
        next unless exists $cli_map->{$cid};
        next if $f_cliente ne '' && $cid ne $f_cliente;
        $total++;

        my $cli = $cli_map->{$cid} || {};
        my $item = {
            %$pg,
            CLIENTE_NOMBRE => $cli->{NOMBRE_COMERCIAL} || $cid,
            BADGE          => obtener_badge_estado_crm($pg->{ESTADO} || 'Pagado'),
        };

        if ($search ne '') {
            my $hay = lc(join(' ',
                $item->{ID_PAGO}, $item->{ID_CLIENTE}, $item->{CLIENTE_NOMBRE},
                $item->{METODO_PAGO}, $item->{REFERENCIA}, $item->{FECHA_PAGO}
            ));
            next if index($hay, $search) == -1;
        }
        push @rows_out, $item;
    }

    @rows_out = sort { ($b->{ID_PAGO} // '') cmp ($a->{ID_PAGO} // '') } @rows_out;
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
        recordsTotal    => $total,
        recordsFiltered => $filtered,
        data            => \@page,
    });
}

# ==============================================================================
# 4. LISTAR COMPROBANTES, FACTURAS Y NOTAS DE CRÉDITO (DATATABLES SERVER-SIDE)
# ==============================================================================
if ($action eq 'list_comprobantes') {
    my ($cli_map) = _clientes_permitidos_map();
    my $comps     = leer_crm_tabla_hashes('crm_comprobantes.dat');
    my $f_cliente = _p('id_cliente', '');
    my $search    = lc(_p('search[value]', _p('q', '')));

    my @rows_out = ();
    my $total = 0;
    foreach my $cp (@$comps) {
        my $cid = $cp->{ID_CLIENTE} // '';
        next unless exists $cli_map->{$cid};
        next if $f_cliente ne '' && $cid ne $f_cliente;
        $total++;

        my $cli = $cli_map->{$cid} || {};
        my $item = {
            %$cp,
            CLIENTE_NOMBRE => $cli->{NOMBRE_COMERCIAL} || $cid,
            BADGE          => obtener_badge_estado_crm($cp->{ESTATUS_FISCAL} || 'Confirmada'),
        };

        if ($search ne '') {
            my $hay = lc(join(' ',
                $item->{ID_COMPROBANTE}, $item->{FOLIO}, $item->{TIPO_DOC},
                $item->{CLIENTE_NOMBRE}, $item->{UUID_FISCAL}, $item->{ID_PAGO}, $item->{ID_CARGO}
            ));
            next if index($hay, $search) == -1;
        }
        push @rows_out, $item;
    }

    @rows_out = sort { ($b->{ID_COMPROBANTE} // '') cmp ($a->{ID_COMPROBANTE} // '') } @rows_out;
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
        recordsTotal    => $total,
        recordsFiltered => $filtered,
        data            => \@page,
    });
}

# ==============================================================================
# 5. DETALLE DE CARGO (PARA DRAWER LATERAL)
# ==============================================================================
if ($action eq 'get_cargo') {
    my $id_cargo = _p('id_cargo');
    _json_out({ status => 'error', message => 'ID de cargo requerido.' }) unless $id_cargo ne '';

    my ($cli_map) = _clientes_permitidos_map();
    my $cargos = leer_crm_tabla_hashes('crm_cargos.dat');
    my ($cg)   = grep { ($_->{ID_CARGO} // '') eq $id_cargo } @$cargos;
    _json_out({ status => 'error', message => 'Cargo no encontrado.' }) unless $cg;
    _json_out({ status => 'error', code => 403, message => 'Acceso denegado.' }) unless exists $cli_map->{$cg->{ID_CLIENTE} // ''};

    my $apps  = leer_crm_tabla_hashes('crm_aplicaciones_pago.dat');
    my $pagos = leer_crm_tabla_hashes('crm_pagos.dat');
    my %pg_map = map { $_->{ID_PAGO} => $_ } @$pagos;

    my @apps_cg = ();
    foreach my $a (@$apps) {
        next unless ($a->{ID_CARGO} // '') eq $id_cargo;
        my $pg = $pg_map{$a->{ID_PAGO} // ''} || {};
        push @apps_cg, {
            %$a,
            METODO_PAGO => $pg->{METODO_PAGO} || '',
            REFERENCIA  => $pg->{REFERENCIA}  || '',
            FECHA_PAGO  => $pg->{FECHA_PAGO}  || $a->{FECHA_APLICACION},
        };
    }

    my @pagos_favor = grep {
        ($_->{ID_CLIENTE} // '') eq ($cg->{ID_CLIENTE} // '') && (($_->{SALDO_FAVOR} // 0) + 0) > 0.009
    } @$pagos;

    my $est = _estado_efectivo_cargo($cg);
    my $cli = $cli_map->{$cg->{ID_CLIENTE}} || {};
    _json_out({
        status       => 'success',
        cargo        => {
            %$cg,
            CLIENTE_NOMBRE  => $cli->{NOMBRE_COMERCIAL} || $cg->{ID_CLIENTE},
            ESTADO_EFECTIVO => $est,
            BADGE           => obtener_badge_estado_crm($est),
        },
        aplicaciones => \@apps_cg,
        saldos_favor => \@pagos_favor,
    });
}

# ==============================================================================
# 6. EMITIR CARGO MANUAL O AJUSTE AUTORIZADO
# ==============================================================================
if ($action eq 'save_cargo') {
    my $id_cli   = _p('id_cliente');
    my $id_sub   = _p('id_suscripcion', '');
    my $concepto = _p('concepto');
    my $tipo     = _p('tipo_cargo', 'Mensualidad');
    my $flim     = _p('fecha_limite', $hoy);
    my $importe  = _p('importe', '0');
    my $ref_per  = _p('referencia_periodo', '');

    my ($cli_map) = _clientes_permitidos_map();
    _json_out({ status => 'error', message => 'Cliente no encontrado o sin permiso.' }) unless exists $cli_map->{$id_cli};
    _json_out({ status => 'error', message => 'Concepto e importe mayor a 0 son obligatorios.' })
        unless $concepto ne '' && $importe =~ /^\d+(?:\.\d{1,2})?$/ && ($importe + 0) > 0;

    my $imp_fmt  = sprintf('%.2f', $importe + 0);
    my $id_cargo = siguiente_folio_crm('CRG', 4);
    my $est_init = ($flim ne '' && $hoy gt $flim) ? 'Vencido' : 'Pendiente';

    guardar_crm_fila('crm_cargos.dat', [
        $id_cargo, $id_cli, $id_sub, $concepto, $tipo, $hoy, $flim,
        $imp_fmt, '0.00', $imp_fmt, $est_init, $ref_per, $usuario, $ahora
    ]);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CARGO',
        id_entidad => $id_cargo, accion => 'CREATE', motivo => "Emisión de cargo ($tipo)",
        detalle => { id_cliente => $id_cli, id_suscripcion => $id_sub, importe => $imp_fmt, limite => $flim }
    );
    _json_out({ status => 'success', id_cargo => $id_cargo, message => "Cargo $id_cargo emitido por \$$imp_fmt." });
}

# ==============================================================================
# 7. REGISTRAR PAGO + APLICAR PARCIALIDADES / FIFO / SALDO A FAVOR + COMPROBANTE
# ==============================================================================
if ($action eq 'register_payment') {
    my $id_cli   = _p('id_cliente');
    my $id_cargo = _p('id_cargo', '');          # Específico o vacío (FIFO / Anticipo)
    my $modo     = lc(_p('modo_aplicacion', 'cargo')); # cargo | fifo | anticipo
    my $fecha_pg = _p('fecha_pago', $hoy);
    my $imp_raw  = _p('importe_total', '0');
    my $metodo   = _p('metodo_pago', 'Transferencia SPEI');
    my $ref      = _p('referencia', '');
    my $notas    = _p('notas', '');

    my ($cli_map) = _clientes_permitidos_map();
    _json_out({ status => 'error', message => 'Cliente no encontrado o sin permiso.' }) unless exists $cli_map->{$id_cli};
    _json_out({ status => 'error', message => 'El importe recibido debe ser mayor a 0.' })
        unless $imp_raw =~ /^\d+(?:\.\d{1,2})?$/ && ($imp_raw + 0) > 0;

    my $total_recibido = _round2($imp_raw);
    my $restante       = $total_recibido;
    my $aplicado_total = 0;

    my $cargos_rows = leer_crm_tabla('crm_cargos.dat');
    my @aplicaciones_nuevas = ();

    if ($modo ne 'anticipo') {
        # Seleccionar índices de cargos elegibles del cliente
        my @indices_target = ();
        for (my $i = 0; $i < @$cargos_rows; $i++) {
            my $r = $cargos_rows->[$i];
            next unless ($r->[1] // '') eq $id_cli;
            my $sld = _round2($r->[9]);
            next if $sld <= 0.009;
            if ($modo eq 'cargo' && $id_cargo ne '') {
                push @indices_target, $i if ($r->[0] // '') eq $id_cargo;
            } else {
                push @indices_target, $i;
            }
        }
        # Ordenar por fecha límite ascendente (FIFO)
        @indices_target = sort { ($cargos_rows->[$a][6] // '') cmp ($cargos_rows->[$b][6] // '') } @indices_target;

        foreach my $idx (@indices_target) {
            last if $restante <= 0.009;
            my $r   = $cargos_rows->[$idx];
            my $sld = _round2($r->[9]);
            my $pag = _round2($r->[8]);
            my $ap  = ($restante >= $sld) ? $sld : $restante;
            $ap = _round2($ap);
            next if $ap <= 0.009;

            my $n_pag = _round2($pag + $ap);
            my $n_sld = _round2($sld - $ap);
            $n_sld = 0 if $n_sld < 0.009;

            $r->[8]  = sprintf('%.2f', $n_pag);
            $r->[9]  = sprintf('%.2f', $n_sld);
            $r->[10] = ($n_sld <= 0.009) ? 'Pagado' : (($r->[6] // '') ne '' && $hoy gt $r->[6] ? 'Vencido' : 'Parcial');

            $aplicado_total = _round2($aplicado_total + $ap);
            $restante       = _round2($restante - $ap);
            $restante       = 0 if $restante < 0.009;

            push @aplicaciones_nuevas, { id_cargo => $r->[0], importe => sprintf('%.2f', $ap) };
        }
    }

    my $id_pago = siguiente_folio_crm('PAG', 4);
    my $est_pag = ($restante > 0.009 && $aplicado_total <= 0.009) ? 'Anticipo' : ($restante > 0.009 ? 'Parcial' : 'Pagado');

    guardar_crm_fila('crm_pagos.dat', [
        $id_pago, $id_cli, $fecha_pg,
        sprintf('%.2f', $total_recibido),
        sprintf('%.2f', $aplicado_total),
        sprintf('%.2f', $restante),
        $metodo, $ref, $est_pag, $notas, $usuario, $ahora
    ]);

    if (@aplicaciones_nuevas) {
        reescribir_crm_tabla('crm_cargos.dat', $cargos_rows);
        foreach my $ap (@aplicaciones_nuevas) {
            my $id_app = siguiente_folio_crm('APP', 5);
            guardar_crm_fila('crm_aplicaciones_pago.dat', [
                $id_app, $id_pago, $ap->{id_cargo}, $ap->{importe}, $hoy, $usuario
            ]);
        }
    }

    # Emitir automáticamente comprobante interno documental en crm_comprobantes.dat
    my $id_comp   = siguiente_folio_crm('CMP', 4);
    my $first_crg = @aplicaciones_nuevas ? $aplicaciones_nuevas[0]{id_cargo} : '';
    guardar_crm_fila('crm_comprobantes.dat', [
        $id_comp, 'Comprobante de Pago', $id_comp, $id_cli, $id_pago, $first_crg,
        'INTERNO-NO-FISCAL', 'Confirmada', sprintf('%.2f', $total_recibido),
        "api/imprimir_comprobante_crm_api.pl?id_pago=$id_pago", '',
        "Comprobante generado automáticamente para pago $id_pago", $hoy, $usuario
    ]);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'PAGO',
        id_entidad => $id_pago, accion => 'REGISTER_PAYMENT', motivo => "Pago recibido ($metodo)",
        detalle => {
            id_cliente   => $id_cli,
            recibido     => sprintf('%.2f', $total_recibido),
            aplicado     => sprintf('%.2f', $aplicado_total),
            saldo_favor  => sprintf('%.2f', $restante),
            aplicaciones => \@aplicaciones_nuevas,
            comprobante  => $id_comp
        }
    );

    my $msg = sprintf('Pago %s registrado ($%.2f). Aplicado: $%.2f · Saldo a favor: $%.2f.', $id_pago, $total_recibido, $aplicado_total, $restante);
    _json_out({
        status         => 'success',
        id_pago        => $id_pago,
        id_comprobante => $id_comp,
        comprobante_url => "../api/imprimir_comprobante_crm_api.pl?id_pago=$id_pago",
        message        => $msg,
    });
}

# ==============================================================================
# 8. APLICAR SALDO A FAVOR EXISTENTE A UN CARGO PENDIENTE
# ==============================================================================
if ($action eq 'apply_credit') {
    my $id_pago  = _p('id_pago');
    my $id_cargo = _p('id_cargo');
    my $imp_raw  = _p('importe', '0');

    _json_out({ status => 'error', message => 'Pago, cargo e importe mayor a 0 son obligatorios.' })
        unless $id_pago ne '' && $id_cargo ne '' && $imp_raw =~ /^\d+(?:\.\d{1,2})?$/ && ($imp_raw + 0) > 0;

    my ($cli_map)   = _clientes_permitidos_map();
    my $pagos_rows  = leer_crm_tabla('crm_pagos.dat');
    my $cargos_rows = leer_crm_tabla('crm_cargos.dat');

    my ($pg_idx, $cg_idx) = (-1, -1);
    for (my $i = 0; $i < @$pagos_rows; $i++) {
        if (($pagos_rows->[$i][0] // '') eq $id_pago) { $pg_idx = $i; last; }
    }
    for (my $i = 0; $i < @$cargos_rows; $i++) {
        if (($cargos_rows->[$i][0] // '') eq $id_cargo) { $cg_idx = $i; last; }
    }
    _json_out({ status => 'error', message => 'Pago o cargo no encontrado.' }) if $pg_idx < 0 || $cg_idx < 0;

    my $cid_pg = $pagos_rows->[$pg_idx][1] // '';
    my $cid_cg = $cargos_rows->[$cg_idx][1] // '';
    _json_out({ status => 'error', message => 'El pago y el cargo deben pertenecer al mismo cliente.' }) if $cid_pg ne $cid_cg;
    _json_out({ status => 'error', code => 403, message => 'Sin permiso sobre este cliente.' }) unless exists $cli_map->{$cid_pg};

    my $favor_disp = _round2($pagos_rows->[$pg_idx][5]);
    my $saldo_cg   = _round2($cargos_rows->[$cg_idx][9]);
    my $monto_ap   = _round2($imp_raw);

    _json_out({ status => 'error', message => "El monto excede el saldo a favor disponible (\$$favor_disp)." }) if $monto_ap > $favor_disp + 0.009;
    _json_out({ status => 'error', message => "El monto excede el saldo pendiente del cargo (\$$saldo_cg)." }) if $monto_ap > $saldo_cg + 0.009;

    my $n_ap_pg  = _round2(_round2($pagos_rows->[$pg_idx][4]) + $monto_ap);
    my $n_fav_pg = _round2($favor_disp - $monto_ap);
    $n_fav_pg = 0 if $n_fav_pg < 0.009;
    $pagos_rows->[$pg_idx][4] = sprintf('%.2f', $n_ap_pg);
    $pagos_rows->[$pg_idx][5] = sprintf('%.2f', $n_fav_pg);
    $pagos_rows->[$pg_idx][8] = ($n_fav_pg <= 0.009) ? 'Pagado' : 'Parcial';

    my $n_pag_cg = _round2(_round2($cargos_rows->[$cg_idx][8]) + $monto_ap);
    my $n_sld_cg = _round2($saldo_cg - $monto_ap);
    $n_sld_cg = 0 if $n_sld_cg < 0.009;
    $cargos_rows->[$cg_idx][8]  = sprintf('%.2f', $n_pag_cg);
    $cargos_rows->[$cg_idx][9]  = sprintf('%.2f', $n_sld_cg);
    $cargos_rows->[$cg_idx][10] = ($n_sld_cg <= 0.009) ? 'Pagado' : (($cargos_rows->[$cg_idx][6] // '') ne '' && $hoy gt $cargos_rows->[$cg_idx][6] ? 'Vencido' : 'Parcial');

    reescribir_crm_tabla('crm_pagos.dat', $pagos_rows);
    reescribir_crm_tabla('crm_cargos.dat', $cargos_rows);

    my $id_app = siguiente_folio_crm('APP', 5);
    guardar_crm_fila('crm_aplicaciones_pago.dat', [
        $id_app, $id_pago, $id_cargo, sprintf('%.2f', $monto_ap), $hoy, $usuario
    ]);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'APLICACION',
        id_entidad => $id_cargo, accion => 'APPLY_CREDIT', motivo => "Aplicación de saldo a favor de $id_pago",
        detalle => { id_cliente => $cid_pg, id_pago => $id_pago, id_cargo => $id_cargo, importe => sprintf('%.2f', $monto_ap) }
    );
    _json_out({ status => 'success', message => sprintf('Saldo a favor aplicado ($%.2f) al cargo %s.', $monto_ap, $id_cargo) });
}

# ==============================================================================
# 9. REGISTRO DOCUMENTAL DE FACTURA / NOTA DE CRÉDITO (HARDCODE SIN PAC)
# ==============================================================================
if ($action eq 'save_comprobante') {
    my $id_cli   = _p('id_cliente');
    my $tipo_doc = _p('tipo_doc', 'Factura CFDI (Externa)');
    my $folio    = _p('folio');
    my $id_pago  = _p('id_pago', '');
    my $id_cargo = _p('id_cargo', '');
    my $uuid     = uc(_p('uuid_fiscal', 'PENDIENTE-PAC-HARDCODE'));
    my $estatus  = _p('estatus_fiscal', 'Confirmada');
    my $importe  = _p('importe', '0');
    my $notas    = _p('notas', '');

    my ($cli_map) = _clientes_permitidos_map();
    _json_out({ status => 'error', message => 'Cliente no encontrado o sin permiso.' }) unless exists $cli_map->{$id_cli};
    _json_out({ status => 'error', message => 'Folio e importe numérico son obligatorios.' })
        unless $folio ne '' && $importe =~ /^\d+(?:\.\d{1,2})?$/;

    my $id_comp = siguiente_folio_crm('CMP', 4);
    my $imp_fmt = sprintf('%.2f', $importe + 0);

    guardar_crm_fila('crm_comprobantes.dat', [
        $id_comp, $tipo_doc, $folio, $id_cli, $id_pago, $id_cargo,
        $uuid, $estatus, $imp_fmt, '', '', $notas, $hoy, $usuario
    ]);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'FACTURACION',
        id_entidad => $id_comp, accion => 'REGISTER_DOC', motivo => "Registro documental ($tipo_doc)",
        detalle => { id_cliente => $id_cli, folio => $folio, uuid => $uuid, importe => $imp_fmt }
    );
    _json_out({ status => 'success', id_comprobante => $id_comp, message => "$tipo_doc ($folio) registrada documentalmente." });
}

# ==============================================================================
# 10. ELIMINAR CARGO CREADO POR ERROR (RBAC D — SOLO SI NO TIENE PAGOS APLICADOS)
# ==============================================================================
if ($action eq 'delete_cargo') {
    my $id_cargo = _p('id_cargo');
    my $motivo   = _p('motivo');

    _json_out({ status => 'error', message => 'ID de cargo y motivo obligatorio (mín. 4 caracteres) son requeridos.' })
        unless $id_cargo ne '' && length($motivo) >= 4;

    my ($cli_map) = _clientes_permitidos_map();
    my $rows  = leer_crm_tabla('crm_cargos.dat');
    my $found = 0;
    my @kept  = ();
    my ($id_cli, $concepto, $importe) = ('', '', '0.00');

    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_cargo) {
            $id_cli   = $r->[1] // '';
            $concepto = $r->[3] // '';
            $importe  = $r->[7] // '0.00';
            unless (exists $cli_map->{$id_cli}) {
                _json_out({ status => 'error', code => 403, message => 'Solo puede eliminar cargos de clientes de su cartera.' });
            }
            my $pagado = ($r->[8] // 0) + 0;
            if ($pagado > 0.005) {
                _json_out({
                    status  => 'error',
                    message => "No se puede eliminar el cargo $id_cargo porque ya tiene abonos aplicados (\$$pagado). Registre una Nota de Crédito para conservar la integridad contable."
                });
            }
            $found = 1;
            next;
        }
        push @kept, $r;
    }
    _json_out({ status => 'error', message => 'Cargo no encontrado.' }) unless $found;

    # Doble verificación en tabla de aplicaciones de pago
    my $apps = leer_crm_tabla_hashes('crm_aplicaciones_pago.dat');
    if (grep { ($_->{ID_CARGO} // '') eq $id_cargo } @$apps) {
        _json_out({ status => 'error', message => "El cargo $id_cargo tiene aplicaciones de pago vinculadas y no puede eliminarse." });
    }

    reescribir_crm_tabla('crm_cargos.dat', \@kept);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CARGO',
        id_entidad => $id_cargo, accion => 'DELETE_CARGO', motivo => $motivo,
        detalle => { id_cliente => $id_cli, concepto => $concepto, importe => $importe }
    );

    _json_out({ status => 'success', message => "Cargo $id_cargo eliminado correctamente." });
}

_json_out({ status => 'error', message => "Acción no soportada: $action" });
