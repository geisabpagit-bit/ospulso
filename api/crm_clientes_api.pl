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
use utils::db_manager qw(leer_tabla);
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla
    leer_crm_tabla_hashes
    guardar_crm_fila
    reescribir_crm_tabla
    siguiente_folio_crm
    calcular_estado_suscripcion
    obtener_config_crm
    obtener_badge_estado_crm
    registrar_auditoria_crm
    leer_organizaciones_saas_readonly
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

my $action = lc(_p('action', 'list'));
my $perm_req = 'R';
if ($action eq 'save') {
    $perm_req = _p('id_cliente') ne '' ? 'U' : 'C';
} elsif ($action =~ /^(change_status|bulk_status|save_contacto|delete_contacto|sync_from_negocios)$/) {
    $perm_req = ($action eq 'delete_contacto') ? 'D' : 'U';
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_clientes', $perm_req);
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

# Mapa de ejecutivos de ventas (solo lectura de usuarios.dat)
sub _mapa_ejecutivos {
    my $u_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    my $regs   = leer_tabla($u_file, '!');
    my %map    = ();
    my @lista  = ();
    if ($regs) {
        foreach my $r (@$regs) {
            next if @$r < 6;
            my $rol_u = $r->[5] // '';
            if ($rol_u =~ /Ejecutivo Ventas|Administrador Global/i) {
                $map{$r->[0]} = $r->[1] || $r->[2] || $r->[0];
                push @lista, { id => $r->[0], nombre => $r->[1], correo => $r->[2], rol => $rol_u, activo => $r->[4] // '1' };
            }
        }
    }
    return (\%map, \@lista);
}

sub _puede_ver_cliente {
    my ($cli) = @_;
    return 1 if $is_global;
    return (($cli->{ID_EJECUTIVO} // '') eq $id_usuario) ? 1 : 0;
}

# ==============================================================================
# 1. LISTAR CLIENTES Y PROSPECTOS (DATATABLES SERVER-SIDE AJAX — 10 COLUMNAS)
# ==============================================================================
if ($action eq 'list') {
    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my $subs     = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $cargos   = leer_crm_tabla_hashes('crm_cargos.dat');
    my $cfg      = obtener_config_crm();
    my ($ej_map, $ej_list) = _mapa_ejecutivos();

    # Indexar suscripciones y saldos por cliente
    my %sub_stats = ();
    foreach my $s (@$subs) {
        my $cid  = $s->{ID_CLIENTE} // '';
        next unless $cid ne '';
        my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
        $sub_stats{$cid}{total}++;
        if ($calc->{estado_efectivo} eq 'Activa' || $calc->{estado_efectivo} eq 'Por vencer' || $calc->{estado_efectivo} eq 'En gracia') {
            $sub_stats{$cid}{activas}++;
        }
        my $ffin = $s->{FECHA_FIN} // '';
        if ($ffin ne '' && $calc->{estado_efectivo} ne 'Cancelada' && $calc->{estado_efectivo} ne 'Finalizada') {
            if (!defined $sub_stats{$cid}{prox_venc} || $ffin lt $sub_stats{$cid}{prox_venc}) {
                $sub_stats{$cid}{prox_venc} = $ffin;
            }
        }
    }

    my %saldo_by_cli = ();
    foreach my $c (@$cargos) {
        my $cid = $c->{ID_CLIENTE} // '';
        next unless $cid ne '';
        $saldo_by_cli{$cid} += ($c->{SALDO} // 0) + 0;
    }

    my $f_estado = _p('estado', 'ALL');       # ALL | Prospecto | Activo | Inactivo
    my $f_desde  = _p('fecha_desde', '');
    my $f_hasta  = _p('fecha_hasta', '');
    my $search   = lc(_p('search[value]', _p('q', '')));

    my ($cnt_all, $cnt_pros, $cnt_act, $cnt_ina) = (0, 0, 0, 0);
    my @rows_out = ();

    foreach my $cl (@$clientes) {
        next unless _puede_ver_cliente($cl);

        my $est = $cl->{ESTADO_COMERCIAL} || 'Prospecto';
        $cnt_all++;
        if    ($est eq 'Prospecto') { $cnt_pros++; }
        elsif ($est eq 'Activo')    { $cnt_act++;  }
        else                        { $cnt_ina++;  }

        next if $f_estado ne 'ALL' && lc($est) ne lc($f_estado);

        my $freg = substr($cl->{FECHA_REGISTRO} // '', 0, 10);
        next if $f_desde ne '' && $freg ne '' && $freg lt $f_desde;
        next if $f_hasta ne '' && $freg ne '' && $freg gt $f_hasta;

        my $cid   = $cl->{ID_CLIENTE};
        my $s_tot = int($sub_stats{$cid}{total} // 0);
        my $s_act = int($sub_stats{$cid}{activas} // 0);
        my $pvenc = $sub_stats{$cid}{prox_venc} // '';
        my $saldo = sprintf('%.2f', ($saldo_by_cli{$cid} // 0) + 0);

        my $item = {
            %$cl,
            EJECUTIVO_NOMBRE      => $ej_map->{$cl->{ID_EJECUTIVO} // ''} || 'Sin asignar',
            SUSCRIPCIONES_TOTAL   => $s_tot,
            SUSCRIPCIONES_ACTIVAS => $s_act,
            SALDO_PENDIENTE       => $saldo,
            PROXIMO_VENCIMIENTO   => $pvenc,
            BADGE                 => obtener_badge_estado_crm($est),
        };

        if ($search ne '') {
            my $hay = lc(join(' ',
                $item->{ID_CLIENTE}, $item->{NOMBRE_COMERCIAL}, $item->{RAZON_SOCIAL},
                $item->{RFC}, $item->{CONTACTO_PRINCIPAL}, $item->{CORREO},
                $item->{TELEFONO}, $item->{ESTADO_COMERCIAL}, $item->{ID_ORG_SAAS},
                $item->{EJECUTIVO_NOMBRE}
            ));
            next if index($hay, $search) == -1;
        }

        push @rows_out, $item;
    }

    # Ordenamiento DataTables Server-Side (col 0 checkbox; cols 1..5 datos)
    my $order_col = int(_p('order[0][column]', 1));
    my $order_dir = lc(_p('order[0][dir]', 'desc')) eq 'asc' ? 1 : -1;
    my @col_keys  = qw(ID_CLIENTE NOMBRE_COMERCIAL CONTACTO_PRINCIPAL SUSCRIPCIONES_TOTAL ESTADO_COMERCIAL SALDO_PENDIENTE);
    my $sort_key  = $col_keys[$order_col] // 'ID_CLIENTE';

    @rows_out = sort {
        if ($sort_key eq 'SALDO_PENDIENTE' || $sort_key eq 'SUSCRIPCIONES_TOTAL') {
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
        recordsTotal    => $cnt_all,
        recordsFiltered => $filtered,
        counters        => { all => $cnt_all, prospectos => $cnt_pros, activos => $cnt_act, inactivos => $cnt_ina },
        ejecutivos      => $ej_list,
        data            => \@page,
    });
}

# ==============================================================================
# 2. OBTENER EXPEDIENTE COMPLETO 360° (PARA DRAWER Y views/crm_expediente.pl)
# ==============================================================================
if ($action eq 'get') {
    my $id_cli = _p('id_cliente');
    _json_out({ status => 'error', message => 'ID de cliente requerido.' }) unless $id_cli ne '';

    my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli)    = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$clientes;
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $cli;
    _json_out({ status => 'error', code => 403, message => 'No tiene acceso a este cliente.' }) unless _puede_ver_cliente($cli);

    my ($ej_map, $ej_list) = _mapa_ejecutivos();
    my $cfg = obtener_config_crm();

    # Contactos
    my $all_contactos = leer_crm_tabla_hashes('crm_contactos.dat');
    my @contactos = grep { ($_->{ID_CLIENTE} // '') eq $id_cli && ($_->{ACTIVO} // '1') eq '1' } @$all_contactos;

    # Suscripciones + cálculo dinámico
    my $prods  = leer_crm_tabla_hashes('crm_productos.dat');
    my $planes = leer_crm_tabla_hashes('crm_planes.dat');
    my %pmap   = map { $_->{ID_PRODUCTO} => $_->{NOMBRE} } @$prods;
    my %plmap  = map { $_->{ID_PLAN}     => $_->{NOMBRE} } @$planes;

    my $all_subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my @subs_cli = ();
    my ($subs_activas, $prox_venc) = (0, '');
    foreach my $s (@$all_subs) {
        next unless ($s->{ID_CLIENTE} // '') eq $id_cli;
        my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
        $subs_activas++ if $calc->{estado_efectivo} =~ /^(Activa|Por vencer|En gracia)$/;
        my $ff = $s->{FECHA_FIN} // '';
        if ($ff ne '' && $calc->{estado_efectivo} !~ /^(Cancelada|Finalizada)$/) {
            $prox_venc = $ff if $prox_venc eq '' || $ff lt $prox_venc;
        }
        push @subs_cli, {
            %$s,
            PRODUCTO_NOMBRE => $pmap{$s->{ID_PRODUCTO} // ''} || $s->{ID_PRODUCTO},
            PLAN_NOMBRE     => $plmap{$s->{ID_PLAN} // ''}    || $s->{ID_PLAN},
            ESTADO_EFECTIVO => $calc->{estado_efectivo},
            DIAS_RESTANTES  => $calc->{dias_restantes},
            BADGE           => $calc->{badge},
            BADGE_ACCESO    => obtener_badge_estado_crm($s->{ESTADO_ACCESO} || 'habilitado'),
        };
    }

    # Cobranza (Cargos y Pagos)
    my $all_cargos = leer_crm_tabla_hashes('crm_cargos.dat');
    my @cargos_cli = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$all_cargos;
    my $saldo_total = 0;
    foreach my $cg (@cargos_cli) { $saldo_total += ($cg->{SALDO} // 0) + 0; }

    my $all_pagos = leer_crm_tabla_hashes('crm_pagos.dat');
    my @pagos_cli = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$all_pagos;

    # Facturación / Comprobantes
    my $all_comp = leer_crm_tabla_hashes('crm_comprobantes.dat');
    my @comp_cli = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$all_comp;

    # Comunicaciones
    my $all_com = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
    my @com_cli = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$all_com;

    # Tickets
    my $all_tkt = leer_crm_tabla_hashes('crm_tickets.dat');
    my @tkt_cli = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$all_tkt;

    # Auditoría (línea de tiempo del cliente)
    my $all_aud = leer_crm_tabla_hashes('crm_auditoria.dat');
    my %sub_ids = map { $_->{ID_SUSCRIPCION} => 1 } @subs_cli;
    my @aud_cli = reverse grep {
        (($_->{ID_ENTIDAD} // '') eq $id_cli) ||
        ($sub_ids{$_->{ID_ENTIDAD} // ''}) ||
        (($_->{DETALLE_JSON} // '') =~ /\Q$id_cli\E/)
    } @$all_aud;

    # Información solo-lectura de Tenant SaaS si está vinculado
    my $tenant_info = undef;
    if (($cli->{ID_ORG_SAAS} // '') ne '') {
        my $orgs = leer_organizaciones_saas_readonly($id_usuario, 'Administrador Global');
        ($tenant_info) = grep { ($_->{id_org} // '') eq $cli->{ID_ORG_SAAS} } @$orgs;
    }

    _json_out({
        status  => 'success',
        cliente => {
            %$cli,
            EJECUTIVO_NOMBRE      => $ej_map->{$cli->{ID_EJECUTIVO} // ''} || 'Sin asignar',
            SUSCRIPCIONES_TOTAL   => scalar(@subs_cli),
            SUSCRIPCIONES_ACTIVAS => $subs_activas,
            SALDO_PENDIENTE       => sprintf('%.2f', $saldo_total),
            PROXIMO_VENCIMIENTO   => $prox_venc,
            BADGE                 => obtener_badge_estado_crm($cli->{ESTADO_COMERCIAL} || 'Prospecto'),
        },
        tenant_saas    => $tenant_info,
        contactos      => \@contactos,
        suscripciones  => \@subs_cli,
        cargos         => \@cargos_cli,
        pagos          => \@pagos_cli,
        comprobantes   => \@comp_cli,
        comunicaciones => \@com_cli,
        tickets        => \@tkt_cli,
        auditoria      => \@aud_cli,
        ejecutivos     => $ej_list,
    });
}

# ==============================================================================
# 3. GUARDAR CLIENTE / PROSPECTO (CREAR / ACTUALIZAR)
# ==============================================================================
if ($action eq 'save') {
    my $id_cli   = _p('id_cliente');
    my $tipo     = _p('tipo_cliente', 'Clínica');
    my $nombre   = _p('nombre_comercial');
    my $razon    = _p('razon_social');
    my $rfc      = uc(_p('rfc'));
    my $contacto = _p('contacto_principal');
    my $correo   = lc(_p('correo'));
    my $telefono = _p('telefono');
    my $estado   = _p('estado_comercial', 'Prospecto');
    my $id_ej    = $is_global ? (_p('id_ejecutivo') || $id_usuario) : $id_usuario;
    my $id_org   = _p('id_org_saas');
    my $origen   = _p('origen', 'Directo');
    my $notas    = _p('notas');

    _json_out({ status => 'error', message => 'Nombre comercial, contacto y correo principal son obligatorios.' })
        unless $nombre ne '' && $contacto ne '' && $correo ne '';
    _json_out({ status => 'error', message => 'Estado comercial inválido.' })
        unless $estado =~ /^(Prospecto|Activo|Inactivo)$/;

    my $rows = leer_crm_tabla('crm_clientes.dat');
    foreach my $r (@$rows) {
        next if $id_cli ne '' && ($r->[0] // '') eq $id_cli;
        if (lc($r->[2] // '') eq lc($nombre)) {
            _json_out({ status => 'error', message => "Ya existe un cliente con el nombre comercial '$nombre'." });
        }
        if ($rfc ne '' && $rfc ne 'NO APLICA' && uc($r->[4] // '') eq $rfc) {
            _json_out({ status => 'error', message => "Ya existe un cliente registrado con el RFC '$rfc'." });
        }
    }

    if ($id_cli ne '') {
        my $found = 0;
        foreach my $r (@$rows) {
            if (($r->[0] // '') eq $id_cli) {
                if (!$is_global && ($r->[9] // '') ne $id_usuario) {
                    _json_out({ status => 'error', code => 403, message => 'Solo puede editar clientes de su cartera.' });
                }
                $r->[1]  = $tipo;
                $r->[2]  = $nombre;
                $r->[3]  = $razon;
                $r->[4]  = $rfc;
                $r->[5]  = $contacto;
                $r->[6]  = $correo;
                $r->[7]  = $telefono;
                $r->[8]  = $estado;
                $r->[9]  = $id_ej if $is_global && $id_ej ne '';
                $r->[10] = $id_org;
                $r->[11] = $origen;
                $r->[13] = $ahora;
                $r->[14] = $notas;
                $found   = 1;
                last;
            }
        }
        _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $found;
        reescribir_crm_tabla('crm_clientes.dat', $rows);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'CLIENTE',
            id_entidad => $id_cli, accion => 'UPDATE', motivo => 'Actualización de ficha comercial',
            detalle => { nombre => $nombre, estado => $estado, id_org_saas => $id_org }
        );
        _json_out({ status => 'success', id_cliente => $id_cli, message => 'Cliente actualizado correctamente.' });
    } else {
        my $nuevo_id = siguiente_folio_crm('CLI', 4);
        guardar_crm_fila('crm_clientes.dat', [
            $nuevo_id, $tipo, $nombre, $razon, $rfc, $contacto, $correo,
            $telefono, $estado, $id_ej, $id_org, $origen, $hoy, $ahora, $notas
        ]);

        # Registrar automáticamente el contacto principal en crm_contactos.dat
        my $cid_ct = siguiente_folio_crm('CTC', 4);
        guardar_crm_fila('crm_contactos.dat', [
            $cid_ct, $nuevo_id, $contacto, 'Contacto Principal', $correo, $telefono, $telefono, '1', '1', $hoy
        ]);

        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'CLIENTE',
            id_entidad => $nuevo_id, accion => 'CREATE', motivo => 'Alta en CRM SaaS',
            detalle => { nombre => $nombre, estado => $estado, origen => $origen }
        );
        _json_out({ status => 'success', id_cliente => $nuevo_id, message => 'Cliente registrado correctamente.' });
    }
}

# ==============================================================================
# 4. CAMBIO DE ESTADO COMERCIAL (INDIVIDUAL O MASIVO CON MOTIVO AUDITABLE)
# ==============================================================================
if ($action eq 'change_status' || $action eq 'bulk_status') {
    my $ids_raw = _p('ids', _p('id_cliente', ''));
    my $estado  = _p('estado_comercial');
    my $motivo  = _p('motivo', 'Actualización de estado comercial');

    _json_out({ status => 'error', message => 'Seleccione al menos un cliente.' }) unless $ids_raw ne '';
    _json_out({ status => 'error', message => 'Estado comercial inválido.' })
        unless $estado =~ /^(Prospecto|Activo|Inactivo)$/;

    my %targets = map { $_ => 1 } grep { $_ ne '' } split(/,/, $ids_raw);
    my $rows    = leer_crm_tabla('crm_clientes.dat');
    my $changed = 0;

    foreach my $r (@$rows) {
        my $cid = $r->[0] // '';
        next unless $targets{$cid};
        next if !$is_global && ($r->[9] // '') ne $id_usuario;
        my $prev = $r->[8] // '';
        $r->[8]  = $estado;
        $r->[13] = $ahora;
        $changed++;
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'CLIENTE',
            id_entidad => $cid, accion => 'STATUS_CHANGE', motivo => $motivo,
            detalle => { de => $prev, a => $estado }
        );
    }

    _json_out({ status => 'error', message => 'No se actualizó ningún cliente.' }) unless $changed > 0;
    reescribir_crm_tabla('crm_clientes.dat', $rows);
    _json_out({ status => 'success', updated => $changed, message => "Estado actualizado a '$estado' en $changed registro(s)." });
}

# ==============================================================================
# 5. GUARDAR / ELIMINAR CONTACTOS DEL EXPEDIENTE 360°
# ==============================================================================
if ($action eq 'save_contacto') {
    my $id_cli   = _p('id_cliente');
    my $id_ct    = _p('id_contacto');
    my $nombre   = _p('nombre');
    my $cargo    = _p('cargo', 'Contacto');
    my $correo   = lc(_p('correo'));
    my $tel      = _p('telefono');
    my $wa       = _p('whatsapp', $tel);
    my $es_prin  = _p('es_principal', '0') eq '1' ? '1' : '0';

    _json_out({ status => 'error', message => 'Cliente y nombre del contacto son obligatorios.' })
        unless $id_cli ne '' && $nombre ne '';

    my $rows = leer_crm_tabla('crm_contactos.dat');
    if ($es_prin eq '1') {
        foreach my $r (@$rows) {
            $r->[7] = '0' if ($r->[1] // '') eq $id_cli;
        }
    }

    if ($id_ct ne '') {
        my $found = 0;
        foreach my $r (@$rows) {
            if (($r->[0] // '') eq $id_ct && ($r->[1] // '') eq $id_cli) {
                $r->[2] = $nombre;
                $r->[3] = $cargo;
                $r->[4] = $correo;
                $r->[5] = $tel;
                $r->[6] = $wa;
                $r->[7] = $es_prin;
                $found  = 1;
                last;
            }
        }
        _json_out({ status => 'error', message => 'Contacto no encontrado.' }) unless $found;
        reescribir_crm_tabla('crm_contactos.dat', $rows);
    } else {
        my $nid = siguiente_folio_crm('CTC', 4);
        push @$rows, [$nid, $id_cli, $nombre, $cargo, $correo, $tel, $wa, $es_prin, '1', $hoy];
        reescribir_crm_tabla('crm_contactos.dat', $rows);
        $id_ct = $nid;
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CONTACTO',
        id_entidad => $id_cli, accion => 'SAVE_CONTACTO', motivo => 'Gestión de contactos',
        detalle => { id_contacto => $id_ct, nombre => $nombre, cargo => $cargo }
    );
    _json_out({ status => 'success', id_contacto => $id_ct, message => 'Contacto guardado.' });
}

if ($action eq 'delete_contacto') {
    my $id_cli = _p('id_cliente');
    my $id_ct  = _p('id_contacto');
    _json_out({ status => 'error', message => 'IDs requeridos.' }) unless $id_cli ne '' && $id_ct ne '';

    my $rows  = leer_crm_tabla('crm_contactos.dat');
    my $found = 0;
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_ct && ($r->[1] // '') eq $id_cli) {
            $r->[8] = '0'; # Soft delete
            $found  = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Contacto no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_contactos.dat', $rows);
    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CONTACTO',
        id_entidad => $id_cli, accion => 'DELETE_CONTACTO', motivo => 'Baja lógica de contacto',
        detalle => { id_contacto => $id_ct }
    );
    _json_out({ status => 'success', message => 'Contacto removido.' });
}

# ==============================================================================
# 6. SINCRONIZAR SOLO-LECTURA DESDE dat/negocios.dat -> dat/crm/crm_clientes.dat
#    (JAMAŚ ESCRIBE EN dat/negocios.dat)
# ==============================================================================
if ($action eq 'sync_from_negocios') {
    my $orgs_ro  = leer_organizaciones_saas_readonly($id_usuario, $role);
    my $exist    = leer_crm_tabla_hashes('crm_clientes.dat');
    my %ya_vinc  = ();
    my %ya_nom   = ();
    foreach my $cl (@$exist) {
        $ya_vinc{$cl->{ID_ORG_SAAS}} = 1 if ($cl->{ID_ORG_SAAS} // '') ne '';
        $ya_nom{lc($cl->{NOMBRE_COMERCIAL} // '')} = 1 if ($cl->{NOMBRE_COMERCIAL} // '') ne '';
    }

    my $importados = 0;
    my $omitidos   = 0;
    foreach my $org (@$orgs_ro) {
        my $oid = $org->{id_org} // '';
        my $nom = $org->{nombre} // '';
        next unless $oid ne '' && $nom ne '';

        if ($ya_vinc{$oid} || $ya_nom{lc($nom)}) {
            $omitidos++;
            next;
        }

        my $nuevo_id = siguiente_folio_crm('CLI', 4);
        my $est_com  = (($org->{activo} // '0') eq '1') ? 'Activo' : 'Inactivo';
        my $ej_asig  = $org->{id_vendedor} || $id_usuario;
        my $correo   = lc($org->{correo} || 'sin-correo@ospulso.com');
        my $tel      = $org->{telefono} || '';
        my $razon    = $org->{razon_social} || $nom;
        my $rfc      = ($org->{rfc} && uc($org->{rfc}) ne 'NO APLICA') ? uc($org->{rfc}) : '';

        guardar_crm_fila('crm_clientes.dat', [
            $nuevo_id,
            ($org->{clues} ? 'Institución CLUES' : 'Clínica / Consultorio'),
            $nom,
            $razon,
            $rfc,
            'Administrador Tenant',
            $correo,
            $tel,
            $est_com,
            $ej_asig,
            $oid,
            'Sincronización Solo-Lectura Tenant',
            ($org->{fecha_inicio} || $hoy),
            $ahora,
            "Importado sin modificar negocios.dat (Tenant #$oid)"
        ]);

        my $cid_ct = siguiente_folio_crm('CTC', 4);
        guardar_crm_fila('crm_contactos.dat', [
            $cid_ct, $nuevo_id, 'Administrador Tenant', 'Administrador Organización', $correo, $tel, $tel, '1', '1', $hoy
        ]);

        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'CLIENTE',
            id_entidad => $nuevo_id, accion => 'IMPORT_READONLY', motivo => 'Vinculación desde negocios.dat',
            detalle => { id_org_saas => $oid, nombre => $nom }
        );
        $ya_vinc{$oid} = 1;
        $importados++;
    }

    _json_out({
        status     => 'success',
        importados => $importados,
        omitidos   => $omitidos,
        message    => "Sincronización solo-lectura completada: $importados cliente(s) importado(s), $omitidos ya existente(s)."
    });
}

_json_out({ status => 'error', message => "Acción no soportada: $action" });
