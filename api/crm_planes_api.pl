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
    normalizar_mrr
    registrar_auditoria_crm
    limpiar_campo_dat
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

my $action = lc(_p('action', 'list_planes'));
my $perm_req = 'R';
if ($action =~ /^(save_|seed_)/) {
    $perm_req = _p('id_plan') || _p('id_producto') ? 'U' : 'C';
} elsif ($action =~ /^(toggle_|delete_)/) {
    $perm_req = 'U';
}

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_planes', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();
my $usuario = $sd->{usuario} // 'Sistema';
my $role    = $sd->{role} // '';
my $hoy     = strftime('%Y-%m-%d', localtime());

# ==============================================================================
# 1. LISTAR PRODUCTOS
# ==============================================================================
if ($action eq 'list_productos') {
    my $prods  = leer_crm_tabla_hashes('crm_productos.dat');
    my $planes = leer_crm_tabla_hashes('crm_planes.dat');
    my %cnt_by_prod = ();
    foreach my $pl (@$planes) {
        $cnt_by_prod{$pl->{ID_PRODUCTO}}++ if ($pl->{ACTIVO} // '1') eq '1';
    }
    foreach my $pr (@$prods) {
        $pr->{PLANES_ACTIVOS} = int($cnt_by_prod{$pr->{ID_PRODUCTO}} // 0);
    }
    _json_out({ status => 'success', data => $prods });
}

# ==============================================================================
# 2. GUARDAR PRODUCTO (CREAR / ACTUALIZAR)
# ==============================================================================
if ($action eq 'save_producto') {
    my $id_prod = _p('id_producto');
    my $codigo  = uc(_p('codigo'));
    my $nombre  = _p('nombre');
    my $desc    = _p('descripcion');
    my $tipo    = _p('tipo_producto', 'SaaS Core');
    my $activo  = _p('activo', '1') eq '0' ? '0' : '1';

    _json_out({ status => 'error', message => 'El nombre y código del producto son obligatorios.' })
        unless $nombre ne '' && $codigo ne '';

    my $rows = leer_crm_tabla('crm_productos.dat');
    foreach my $r (@$rows) {
        next if $id_prod ne '' && ($r->[0] // '') eq $id_prod;
        if (uc($r->[1] // '') eq $codigo) {
            _json_out({ status => 'error', message => "Ya existe otro producto con el código '$codigo'." });
        }
    }

    if ($id_prod ne '') {
        my $found = 0;
        foreach my $r (@$rows) {
            if (($r->[0] // '') eq $id_prod) {
                $r->[1] = $codigo;
                $r->[2] = $nombre;
                $r->[3] = $desc;
                $r->[4] = $tipo;
                $r->[5] = $activo;
                $found = 1;
                last;
            }
        }
        _json_out({ status => 'error', message => 'Producto no encontrado.' }) unless $found;
        reescribir_crm_tabla('crm_productos.dat', $rows);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'PRODUCTO',
            id_entidad => $id_prod, accion => 'UPDATE', motivo => 'Edición de catálogo comercial',
            detalle => { codigo => $codigo, nombre => $nombre, activo => $activo }
        );
        _json_out({ status => 'success', id_producto => $id_prod, message => 'Producto actualizado correctamente.' });
    } else {
        my $nuevo_id = siguiente_folio_crm('PRD', 4);
        guardar_crm_fila('crm_productos.dat', [$nuevo_id, $codigo, $nombre, $desc, $tipo, $activo, $hoy]);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'PRODUCTO',
            id_entidad => $nuevo_id, accion => 'CREATE', motivo => 'Alta de producto SaaS',
            detalle => { codigo => $codigo, nombre => $nombre, tipo => $tipo }
        );
        _json_out({ status => 'success', id_producto => $nuevo_id, message => 'Producto creado correctamente.' });
    }
}

# ==============================================================================
# 3. ACTIVAR / DESACTIVAR PRODUCTO
# ==============================================================================
if ($action eq 'toggle_producto') {
    my $id_prod = _p('id_producto');
    _json_out({ status => 'error', message => 'ID de producto requerido.' }) unless $id_prod ne '';

    my $rows = leer_crm_tabla('crm_productos.dat');
    my $found = 0;
    my $nuevo_est = '1';
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_prod) {
            $nuevo_est = (($r->[5] // '1') eq '1') ? '0' : '1';
            $r->[5] = $nuevo_est;
            $found = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Producto no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_productos.dat', $rows);
    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'PRODUCTO',
        id_entidad => $id_prod, accion => ($nuevo_est eq '1' ? 'ACTIVATE' : 'DEACTIVATE'),
        motivo => 'Cambio de disponibilidad comercial'
    );
    _json_out({ status => 'success', activo => $nuevo_est, message => ($nuevo_est eq '1' ? 'Producto activado.' : 'Producto desactivado.') });
}

# ==============================================================================
# 4. LISTAR PLANES (DATATABLES SERVER-SIDE AJAX + CATÁLOGO LIGERO)
# ==============================================================================
if ($action eq 'list_planes') {
    my $prods  = leer_crm_tabla_hashes('crm_productos.dat');
    my $planes = leer_crm_tabla_hashes('crm_planes.dat');
    my %prod_map = map { $_->{ID_PRODUCTO} => $_ } @$prods;

    my $f_estado = _p('estado', 'ALL');       # ALL | 1 | 0
    my $f_prod   = _p('id_producto', 'ALL');
    my $f_per    = _p('periodicidad', 'ALL');
    my $search   = lc(_p('search[value]', _p('q', '')));

    my ($cnt_all, $cnt_act, $cnt_ina) = (0, 0, 0);
    my @enriched = ();

    foreach my $pl (@$planes) {
        $cnt_all++;
        my $act = ($pl->{ACTIVO} // '1') eq '1' ? '1' : '0';
        if ($act eq '1') { $cnt_act++; } else { $cnt_ina++; }

        my $p_obj = $prod_map{$pl->{ID_PRODUCTO}} || {};
        my $mrr   = normalizar_mrr($pl->{PRECIO_BASE}, $pl->{PERIODICIDAD}, 0);

        my $row = {
            %$pl,
            PRODUCTO_NOMBRE => $p_obj->{NOMBRE} || 'Sin producto',
            PRODUCTO_CODIGO => $p_obj->{CODIGO} || '',
            MRR_EQUIVALENTE => sprintf('%.2f', $mrr),
        };

        next if $f_estado ne 'ALL' && $act ne $f_estado;
        next if $f_prod ne 'ALL' && $f_prod ne '' && ($pl->{ID_PRODUCTO} // '') ne $f_prod;
        next if $f_per ne 'ALL' && $f_per ne '' && lc($pl->{PERIODICIDAD} // '') ne lc($f_per);

        if ($search ne '') {
            my $hay = lc(join(' ',
                $row->{ID_PLAN}, $row->{CODIGO}, $row->{NOMBRE},
                $row->{PRODUCTO_NOMBRE}, $row->{PERIODICIDAD}, $row->{PRECIO_BASE}, $row->{CAPACIDADES_PRESET}
            ));
            next if index($hay, $search) == -1;
        }

        push @enriched, $row;
    }

    # Ordenamiento DataTables Server-Side
    my $order_col = int(_p('order[0][column]', 0));
    my $order_dir = lc(_p('order[0][dir]', 'desc')) eq 'asc' ? 1 : -1;
    my @col_keys  = qw(ID_PLAN PRODUCTO_NOMBRE NOMBRE PERIODICIDAD PRECIO_BASE MRR_EQUIVALENTE ACTIVO);
    my $sort_key  = $col_keys[$order_col] // 'ID_PLAN';

    @enriched = sort {
        if ($sort_key eq 'PRECIO_BASE' || $sort_key eq 'MRR_EQUIVALENTE') {
            return $order_dir * (($a->{$sort_key} + 0) <=> ($b->{$sort_key} + 0));
        }
        return $order_dir * (lc($a->{$sort_key} // '') cmp lc($b->{$sort_key} // ''));
    } @enriched;

    my $total_filtered = scalar(@enriched);
    my $draw   = int(_p('draw', 0));
    my $start  = int(_p('start', 0));
    my $length = int(_p('length', 10));

    my @page = @enriched;
    if ($draw > 0 && $length > 0) {
        my $end = $start + $length - 1;
        $end = $#enriched if $end > $#enriched;
        @page = ($start <= $#enriched) ? @enriched[$start .. $end] : ();
    }

    _json_out({
        status          => 'success',
        draw            => $draw,
        recordsTotal    => $cnt_all,
        recordsFiltered => $total_filtered,
        counters        => { all => $cnt_all, activos => $cnt_act, inactivos => $cnt_ina, productos => scalar(@$prods) },
        productos       => $prods,
        data            => \@page,
    });
}

# ==============================================================================
# 5. GUARDAR PLAN (CREAR / ACTUALIZAR)
# ==============================================================================
if ($action eq 'save_plan') {
    my $id_plan      = _p('id_plan');
    my $id_prod      = _p('id_producto');
    my $codigo       = uc(_p('codigo'));
    my $nombre       = _p('nombre');
    my $periodicidad = _p('periodicidad', 'Mensual');
    my $precio_base  = _p('precio_base', '0');
    my $moneda       = uc(_p('moneda', 'MXN'));
    my $dias_gracia  = int(_p('dias_gracia_default', 5));
    my $capacidades  = _p('capacidades_preset');
    my $vig_desde    = _p('vigencia_desde', $hoy);
    my $vig_hasta    = _p('vigencia_hasta', '');
    my $activo       = _p('activo', '1') eq '0' ? '0' : '1';

    _json_out({ status => 'error', message => 'Producto, código y nombre del plan son obligatorios.' })
        unless $id_prod ne '' && $codigo ne '' && $nombre ne '';
    _json_out({ status => 'error', message => 'El precio base debe ser un número mayor o igual a 0.' })
        unless $precio_base =~ /^\d+(?:\.\d{1,2})?$/;

    $precio_base = sprintf('%.2f', $precio_base + 0);
    $dias_gracia = 0 if $dias_gracia < 0;

    my $rows = leer_crm_tabla('crm_planes.dat');
    foreach my $r (@$rows) {
        next if $id_plan ne '' && ($r->[0] // '') eq $id_plan;
        if (uc($r->[2] // '') eq $codigo) {
            _json_out({ status => 'error', message => "Ya existe otro plan con el código '$codigo'." });
        }
    }

    if ($id_plan ne '') {
        my $found = 0;
        foreach my $r (@$rows) {
            if (($r->[0] // '') eq $id_plan) {
                $r->[1]  = $id_prod;
                $r->[2]  = $codigo;
                $r->[3]  = $nombre;
                $r->[4]  = $periodicidad;
                $r->[5]  = $precio_base;
                $r->[6]  = $moneda;
                $r->[7]  = $dias_gracia;
                $r->[8]  = $capacidades;
                $r->[9]  = $vig_desde;
                $r->[10] = $vig_hasta;
                $r->[11] = $activo;
                $found   = 1;
                last;
            }
        }
        _json_out({ status => 'error', message => 'Plan no encontrado.' }) unless $found;
        reescribir_crm_tabla('crm_planes.dat', $rows);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'PLAN',
            id_entidad => $id_plan, accion => 'UPDATE', motivo => 'Actualización de plan/tarifa SaaS',
            detalle => { codigo => $codigo, nombre => $nombre, precio => $precio_base, periodicidad => $periodicidad }
        );
        _json_out({ status => 'success', id_plan => $id_plan, message => 'Plan actualizado correctamente.' });
    } else {
        my $nuevo_id = siguiente_folio_crm('PLN', 4);
        guardar_crm_fila('crm_planes.dat', [
            $nuevo_id, $id_prod, $codigo, $nombre, $periodicidad, $precio_base,
            $moneda, $dias_gracia, $capacidades, $vig_desde, $vig_hasta, $activo, $hoy
        ]);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'PLAN',
            id_entidad => $nuevo_id, accion => 'CREATE', motivo => 'Alta de plan comercial SaaS',
            detalle => { codigo => $codigo, nombre => $nombre, precio => $precio_base, periodicidad => $periodicidad }
        );
        _json_out({ status => 'success', id_plan => $nuevo_id, message => 'Plan creado correctamente.' });
    }
}

# ==============================================================================
# 6. ACTIVAR / DESACTIVAR PLAN
# ==============================================================================
if ($action eq 'toggle_plan') {
    my $id_plan = _p('id_plan');
    _json_out({ status => 'error', message => 'ID de plan requerido.' }) unless $id_plan ne '';

    my $rows = leer_crm_tabla('crm_planes.dat');
    my $found = 0;
    my $nuevo_est = '1';
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_plan) {
            $nuevo_est = (($r->[11] // '1') eq '1') ? '0' : '1';
            $r->[11] = $nuevo_est;
            $found = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Plan no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_planes.dat', $rows);
    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'PLAN',
        id_entidad => $id_plan, accion => ($nuevo_est eq '1' ? 'ACTIVATE' : 'DEACTIVATE'),
        motivo => 'Cambio de vigencia de plan SaaS'
    );
    _json_out({ status => 'success', activo => $nuevo_est, message => ($nuevo_est eq '1' ? 'Plan activado.' : 'Plan desactivado.') });
}

# ==============================================================================
# 7. SEMBRAR CATÁLOGO BASE OSPULSO (IDEMPOTENTE — SOLO SI ESTÁ VACÍO)
# ==============================================================================
if ($action eq 'seed_default') {
    my $prods = leer_crm_tabla('crm_productos.dat');
    if (@$prods) {
        _json_out({ status => 'error', message => 'Ya existen productos registrados en el catálogo.' });
    }

    my $id_core  = siguiente_folio_crm('PRD', 4);
    my $id_addon = siguiente_folio_crm('PRD', 4);
    guardar_crm_fila('crm_productos.dat', [$id_core,  'OSPULSO-CORE',   'OSpulso Expediente & Clínica', 'Plataforma SaaS clínica, agenda, expediente NOM-004 y finanzas', 'SaaS Core', '1', $hoy]);
    guardar_crm_fila('crm_productos.dat', [$id_addon, 'OSPULSO-ADDONS', 'Módulos Add-On OSpulso',       'Capacidades adicionales: DICOM/PACS, Renta de Espacios, Hospitalización', 'Add-On', '1', $hoy]);

    my @seed_planes = (
        [$id_core,  'OSP-BAS-M', 'Básico Consultorio (Mensual)',   'Mensual', '499.00',  'MXN', 5,  'Expediente Clínico, Agenda, Portal del Paciente'],
        [$id_core,  'OSP-INT-M', 'Intermedio Clínica (Mensual)',   'Mensual', '899.00',  'MXN', 5,  'Expediente Clínico, Agenda, Facturación, Inventario, RBAC'],
        [$id_core,  'OSP-PRO-A', 'Intermedio Clínica (Anual)',     'Anual',   '8990.00', 'MXN', 10, 'Expediente Clínico, Agenda, Facturación, Inventario, RBAC'],
        [$id_core,  'OSP-DIA-M', 'Diamond Enterprise (Mensual)',   'Mensual', '2499.00', 'MXN', 10, 'Hospitalización, CLUES, Multi-Sucursal, DICOM, API REST'],
        [$id_addon, 'ADD-ESP-M', 'Add-On Renta de Espacios',       'Mensual', '299.00',  'MXN', 5,  'Renta de Espacios'],
    );
    foreach my $sp (@seed_planes) {
        my $pid = siguiente_folio_crm('PLN', 4);
        guardar_crm_fila('crm_planes.dat', [$pid, $sp->[0], $sp->[1], $sp->[2], $sp->[3], $sp->[4], $sp->[5], $sp->[6], $sp->[7], $hoy, '', '1', $hoy]);
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CATALOGO',
        id_entidad => 'SEED_BASE', accion => 'SEED', motivo => 'Carga inicial de catálogo base OSpulso'
    );
    _json_out({ status => 'success', message => 'Catálogo base OSpulso cargado exitosamente (2 productos y 5 planes referenciales).' });
}

_json_out({ status => 'error', message => "Acción no soportada: $action" });
