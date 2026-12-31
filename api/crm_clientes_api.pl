#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI;
use JSON::PP qw(encode_json);
use POSIX qw(strftime);
use Digest::SHA qw(sha256_hex);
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
    leer_config_organizacion_readonly
    obtener_cliente_unificado
    es_tenant_protegido_satelite
    eliminar_adjuntos_ticket_crm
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
} elsif ($action =~ /^(change_status|bulk_status|save_contacto|delete_contacto|sync_from_negocios|restore)$/) {
    $perm_req = ($action eq 'delete_contacto') ? 'D' : 'U';
} elsif ($action =~ /^(soft_delete|hard_delete|delete_preview)$/) {
    $perm_req = 'D';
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

    my $f_estado = _p('estado', 'ALL');       # ALL | Prospecto | Activo | Inactivo | Eliminado
    my $f_desde  = _p('fecha_desde', '');
    my $f_hasta  = _p('fecha_hasta', '');
    my $search   = lc(_p('search[value]', _p('q', '')));

    my ($cnt_all, $cnt_pros, $cnt_act, $cnt_ina, $cnt_elim) = (0, 0, 0, 0, 0);
    my @rows_out = ();

    foreach my $cl (@$clientes) {
        next unless _puede_ver_cliente($cl);

        my $est = $cl->{ESTADO_COMERCIAL} || 'Prospecto';
        if ($est eq 'Eliminado') {
            $cnt_elim++;
        } else {
            $cnt_all++;
            if    ($est eq 'Prospecto') { $cnt_pros++; }
            elsif ($est eq 'Activo')    { $cnt_act++;  }
            else                        { $cnt_ina++;  }
        }

        if ($f_estado eq 'ALL') {
            next if $est eq 'Eliminado';
        } else {
            next if lc($est) ne lc($f_estado);
        }

        my $freg = substr($cl->{FECHA_REGISTRO} // '', 0, 10);
        next if $f_desde ne '' && $freg ne '' && $freg lt $f_desde;
        next if $f_hasta ne '' && $freg ne '' && $freg gt $f_hasta;

        my $cid   = $cl->{ID_CLIENTE};
        my $s_tot = int($sub_stats{$cid}{total} // 0);
        my $s_act = int($sub_stats{$cid}{activas} // 0);
        my $pvenc = $sub_stats{$cid}{prox_venc} // '';
        my $saldo = sprintf('%.2f', ($saldo_by_cli{$cid} // 0) + 0);
        my $es_sat = es_tenant_protegido_satelite($cl->{ID_ORG_SAAS} // '') ? 1 : 0;

        my $item = {
            %$cl,
            EJECUTIVO_NOMBRE      => $ej_map->{$cl->{ID_EJECUTIVO} // ''} || 'Sin asignar',
            SUSCRIPCIONES_TOTAL   => $s_tot,
            SUSCRIPCIONES_ACTIVAS => $s_act,
            SALDO_PENDIENTE       => $saldo,
            PROXIMO_VENCIMIENTO   => $pvenc,
            ES_SATELITE_PROTEGIDO => $es_sat,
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
        counters        => { all => $cnt_all, prospectos => $cnt_pros, activos => $cnt_act, inactivos => $cnt_ina, eliminados => $cnt_elim },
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

    my $unif = obtener_cliente_unificado($id_cli);
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $unif;
    my $cli  = $unif;
    my $perf = $unif->{perfil} || {};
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
            ES_SATELITE_PROTEGIDO => (es_tenant_protegido_satelite($cli->{ID_ORG_SAAS} // '') ? 1 : 0),
            BADGE                 => obtener_badge_estado_crm($cli->{ESTADO_COMERCIAL} || 'Prospecto'),
        },
        perfil         => $perf,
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
# 3. GUARDAR CLIENTE / PROSPECTO + PERFIL TÉCNICO SAAS (CREAR / ACTUALIZAR)
#    Homologado 1:1 con los nombres de campo del Configurador SaaS (crm_ventas.pl)
#    y retrocompatible con nombres base CRM.
# ==============================================================================
sub _upsert_perfil_saas {
    my ($id_cli, $p) = @_;
    my $rows  = leer_crm_tabla('crm_clientes_perfil.dat');
    my $found = 0;

    my $inst_str = join(';', grep { $_ ne '' } @{$p->{instituciones} || []});
    my $caps_str = join(';', grep { $_ ne '' } @{$p->{capacidades}   || []});

    my @fila = (
        $id_cli,
        $p->{cp_org}                 // '',
        $p->{entidad_org}            // '',
        $p->{municipio_org}          // '',
        $p->{colonia_org}            // '',
        $p->{clues_org}              // '',
        $p->{dir_org}                // '',
        $p->{ext_org}                // '0',
        $p->{naturaleza_juridica}    || 'Privado',
        $p->{tipo_organizacion}      || 'Clínica',
        $p->{reporta_institucion}    || 'No',
        $inst_str,
        $p->{pacientes_estado}       // '0',
        $p->{portal_paciente}        // '1',
        $p->{maneja_hospitalizacion} // '0',
        $caps_str,
        $p->{id_espe_admin}          // '0',
        $p->{id_subespe_admin}       // '0',
        $p->{cedula_admin}           // '',
        $p->{clave_admin_hash}       // '',
    );

    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_cli) {
            # Conservar hash previo si no se envió nueva clave
            $fila[19] = ($r->[19] // '') if $fila[19] eq '';
            @$r = @fila;
            $found = 1;
            last;
        }
    }
    push @$rows, \@fila unless $found;
    reescribir_crm_tabla('crm_clientes_perfil.dat', $rows);
}

if ($action eq 'save') {
    my $id_cli   = _p('id_cliente');
    my $solo_gen = _p('solo_general', '0') eq '1' ? 1 : 0;

    # Campos homologados 1:1 con Configurador SaaS (con fallback retrocompatible)
    my $nombre   = _p('nombre_org',          _p('nombre_comercial', ''));
    my $razon    = _p('razon_org',           _p('razon_social', ''));
    my $rfc      = uc(_p('rfc_org',          _p('rfc', '')));
    my $contacto = _p('nombre_admin',        _p('contacto_principal', ''));
    my $correo   = lc(_p('correo_admin',     _p('correo', '')));
    my $telefono = _p('tel_org',             _p('telefono', ''));
    my $clave    = _p('clave_admin',         '');

    # Campos comerciales CRM propios conservados
    my $estado   = _p('estado_comercial',    'Prospecto');
    my $tipo_org = _p('tipo_organizacion',   _p('tipo_cliente', 'Clínica'));
    my $tipo_cli = _p('tipo_cliente',        $tipo_org);
    my $id_ej    = $is_global ? (_p('id_ejecutivo') || $id_usuario) : $id_usuario;
    my $id_org   = _p('id_org_saas',         '');
    my $origen   = _p('origen',              'Prospección Directa');
    my $notas    = _p('notas',               '');

    # Campos técnicos extendidos del Configurador SaaS
    my $cp_org        = _p('cp_org', '');
    my $entidad_org   = _p('entidad_org', '');
    my $municipio_org = _p('municipio_org', '');
    my $colonia_org   = _p('colonia_org', '');
    my $clues_org     = _p('clues_org', '');
    my $dir_org       = _p('dir_org', '');
    my $ext_org       = _p('ext_org', '0');
    my $nat_jur       = _p('naturaleza_juridica', 'Privado');
    my $rep_inst      = _p('reporta_institucion', 'No');
    my $pac_est       = defined $q->param('pacientes_estado')       ? _p('pacientes_estado', '0')       : '0';
    my $por_pac       = defined $q->param('portal_paciente')        ? _p('portal_paciente', '0')        : '0';
    my $man_hosp      = defined $q->param('maneja_hospitalizacion') ? _p('maneja_hospitalizacion', '0') : '0';
    my $id_espe       = _p('id_espe_admin', '0');
    my $id_subespe    = _p('id_subespe_admin', '0');
    my $cedula        = _p('cedula_admin', '');
    my @instituciones = map { my $v = $_ // ''; $v = eval { decode_utf8($v) } // $v unless utf8::is_utf8($v); $v =~ s/^\s+|\s+$//g; $v } $q->multi_param('institucion[]');
    my @capacidades   = map { my $v = $_ // ''; $v = eval { decode_utf8($v) } // $v unless utf8::is_utf8($v); $v =~ s/^\s+|\s+$//g; $v } $q->multi_param('capacidades[]');

    _json_out({ status => 'error', message => 'Nombre comercial, nombre del administrador/contacto y correo principal son obligatorios.' })
        unless $nombre ne '' && $contacto ne '' && $correo ne '';
    _json_out({ status => 'error', message => 'Estado comercial inválido.' })
        unless $estado =~ /^(Prospecto|Activo|Inactivo)$/;

    # Regla de Activación (Prospecto -> Activo):
    # Mientras sea Prospecto, clave_admin es opcional. Al crearse o promoverse a Activo (o editar Activo en Configurador)
    # sin tenant ya vinculado ni hash previo, exigir contraseña inicial (>=6 chars).
    my $prev_tiene_hash = 0;
    my $prev_id_org     = '';
    my $prev_estado_ini = '';
    if ($id_cli ne '') {
        my $unif_prev = obtener_cliente_unificado($id_cli);
        if ($unif_prev) {
            $prev_tiene_hash = $unif_prev->{perfil}{tiene_clave_admin} ? 1 : 0;
            $prev_id_org     = $unif_prev->{ID_ORG_SAAS} // '';
            $prev_estado_ini = $unif_prev->{ESTADO_COMERCIAL} // '';
        }
    }
    my $es_promocion_activo = ($estado eq 'Activo' && ($id_cli eq '' || $prev_estado_ini ne 'Activo')) ? 1 : 0;
    if (($es_promocion_activo || (!$solo_gen && $estado eq 'Activo'))
        && $clave eq '' && !$prev_tiene_hash && $id_org eq '' && $prev_id_org eq '') {
        _json_out({
            status  => 'error',
            code    => 'CLAVE_REQUERIDA_ACTIVO',
            message => 'Para marcar o promover al cliente como Activo debes capturar una Contraseña Inicial de administrador (mínimo 6 caracteres) en el Configurador SaaS.'
        });
    }
    if ($clave ne '' && length($clave) < 6) {
        _json_out({ status => 'error', message => 'La Contraseña Inicial debe tener al menos 6 caracteres.' });
    }
    my $clave_hash = ($clave ne '') ? sha256_hex($clave) : '';

    # Normalizar reglas de Consultorio Individual / Compartido (espejo de crm_ventas.pl)
    if ($tipo_org eq 'Consultorio Individual') {
        $man_hosp = '0';
        @capacidades = grep { $_ ne 'Renta de Espacios' } @capacidades;
        $id_espe = '100' if !$id_espe || $id_espe eq '0';
    } else {
        $man_hosp = '0' if $tipo_org eq 'Consultorio Compartido';
        $id_espe    = '0';
        $id_subespe = '0';
        $cedula     = '';
    }
    @instituciones = () if $rep_inst ne 'Sí';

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

    my $perfil_payload = {
        cp_org                 => $cp_org,
        entidad_org            => $entidad_org,
        municipio_org          => $municipio_org,
        colonia_org            => $colonia_org,
        clues_org              => $clues_org,
        dir_org                => $dir_org,
        ext_org                => $ext_org,
        naturaleza_juridica    => $nat_jur,
        tipo_organizacion      => $tipo_org,
        reporta_institucion    => $rep_inst,
        instituciones          => \@instituciones,
        pacientes_estado       => $pac_est,
        portal_paciente        => $por_pac,
        maneja_hospitalizacion => $man_hosp,
        capacidades            => \@capacidades,
        id_espe_admin          => $id_espe,
        id_subespe_admin       => $id_subespe,
        cedula_admin           => $cedula,
        clave_admin_hash       => $clave_hash,
    };

    if ($id_cli ne '') {
        my $found = 0;
        my $prev_estado = '';
        foreach my $r (@$rows) {
            if (($r->[0] // '') eq $id_cli) {
                if (!$is_global && ($r->[9] // '') ne $id_usuario) {
                    _json_out({ status => 'error', code => 403, message => 'Solo puede editar clientes de su cartera.' });
                }
                $prev_estado = $r->[8] // '';
                $r->[1]  = $tipo_cli;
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
        _upsert_perfil_saas($id_cli, $perfil_payload) unless $solo_gen;

        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'CLIENTE',
            id_entidad => $id_cli, accion => ($prev_estado eq 'Prospecto' && $estado eq 'Activo' ? 'PROMOTE_ACTIVE' : 'UPDATE'),
            motivo => 'Actualización de ficha comercial y perfil SaaS',
            detalle => { nombre => $nombre, de => $prev_estado, estado => $estado, tipo_org => $tipo_org, clues => $clues_org, id_org_saas => $id_org }
        );
        _json_out({ status => 'success', id_cliente => $id_cli, message => 'Cliente y perfil SaaS actualizados correctamente.' });
    } else {
        my $nuevo_id = siguiente_folio_crm('CLI', 4);
        guardar_crm_fila('crm_clientes.dat', [
            $nuevo_id, $tipo_cli, $nombre, $razon, $rfc, $contacto, $correo,
            $telefono, $estado, $id_ej, $id_org, $origen, $hoy, $ahora, $notas
        ]);
        _upsert_perfil_saas($nuevo_id, $perfil_payload);

        # Registrar automáticamente el contacto principal en crm_contactos.dat
        my $cid_ct = siguiente_folio_crm('CTC', 4);
        guardar_crm_fila('crm_contactos.dat', [
            $cid_ct, $nuevo_id, $contacto, 'Administrador / Contacto Principal', $correo, $telefono, $telefono, '1', '1', $hoy
        ]);

        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'CLIENTE',
            id_entidad => $nuevo_id, accion => 'CREATE', motivo => 'Alta en CRM SaaS (Configurador homologado)',
            detalle => { nombre => $nombre, estado => $estado, tipo_org => $tipo_org, clues => $clues_org, origen => $origen }
        );
        _json_out({ status => 'success', id_cliente => $nuevo_id, message => 'Cliente y perfil SaaS registrados correctamente.' });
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

    if ($estado eq 'Activo') {
        my @sin_clave = ();
        foreach my $r (@$rows) {
            my $cid = $r->[0] // '';
            next unless $targets{$cid};
            next if !$is_global && ($r->[9] // '') ne $id_usuario;
            my $prev_st = $r->[8] // '';
            my $org_v   = $r->[10] // '';
            next if $prev_st eq 'Activo' || $org_v ne '';
            my $unif = obtener_cliente_unificado($cid);
            my $has_hash = ($unif && $unif->{perfil}{tiene_clave_admin}) ? 1 : 0;
            push @sin_clave, $cid unless $has_hash;
        }
        if (@sin_clave) {
            my $lista = join(', ', @sin_clave);
            _json_out({
                status   => 'error',
                code     => 'CLAVE_REQUERIDA_ACTIVO',
                faltantes => \@sin_clave,
                message  => "No se puede activar ($lista) porque falta capturar su Contraseña Inicial de administrador en el Configurador SaaS."
            });
        }
    }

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

        my $cfg_org = leer_config_organizacion_readonly($oid);
        guardar_crm_fila('crm_clientes.dat', [
            $nuevo_id,
            ($cfg_org->{tipo_organizacion} || ($org->{clues} ? 'Institución CLUES' : 'Clínica')),
            $nom,
            $razon,
            $rfc,
            'Administrador Tenant',
            $correo,
            $tel,
            $est_com,
            $ej_asig,
            $oid,
            'Tenant Existente',
            ($org->{fecha_inicio} || $hoy),
            $ahora,
            "Importado sin modificar negocios.dat (Tenant #$oid)"
        ]);

        _upsert_perfil_saas($nuevo_id, {
            cp_org                 => $org->{cp}        // '',
            entidad_org            => $org->{entidad}   // '',
            municipio_org          => $org->{municipio} // '',
            colonia_org            => $org->{colonia}   // '',
            clues_org              => $org->{clues}     // '',
            dir_org                => $org->{domicilio} // '',
            ext_org                => $org->{extension} // '0',
            naturaleza_juridica    => $cfg_org->{naturaleza_juridica},
            tipo_organizacion      => $cfg_org->{tipo_organizacion},
            reporta_institucion    => $cfg_org->{reporta_institucion},
            instituciones          => $cfg_org->{instituciones},
            pacientes_estado       => $cfg_org->{pacientes_estado},
            portal_paciente        => $cfg_org->{portal_paciente},
            maneja_hospitalizacion => $cfg_org->{maneja_hospitalizacion},
            capacidades            => $cfg_org->{capacidades},
            id_espe_admin          => $cfg_org->{id_espe_admin},
            id_subespe_admin       => '0',
            cedula_admin           => '',
            clave_admin_hash       => '',
        });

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

# ==============================================================================
# 7. BORRADO SOFT (ARCHIVADO REVERSIBLE) Y RESTAURACIÓN
# ==============================================================================
if ($action eq 'soft_delete') {
    my $id_cli     = _p('id_cliente');
    my $motivo     = _p('motivo');
    my $canc_subs  = _p('cancelar_suscripciones', '0') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'ID de cliente y motivo obligatorio son requeridos.' })
        unless $id_cli ne '' && length($motivo) >= 4;

    my $rows  = leer_crm_tabla('crm_clientes.dat');
    my $found = 0;
    my ($prev_est, $nom_cli, $id_org_v) = ('', '', '');

    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_cli) {
            if (!$is_global && ($r->[9] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Solo puede archivar clientes de su cartera.' });
            }
            $prev_est = $r->[8] // '';
            $nom_cli  = $r->[2] // $id_cli;
            $id_org_v = $r->[10] // '';
            $r->[8]   = 'Eliminado';
            $r->[13]  = $ahora;
            $found    = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $found;

    reescribir_crm_tabla('crm_clientes.dat', $rows);

    # Cancelar suscripciones CRM si se solicitó (salvo tenant satélite productivo blindado)
    my $subs_canceladas = 0;
    if ($canc_subs && !es_tenant_protegido_satelite($id_org_v)) {
        my $srows = leer_crm_tabla('crm_suscripciones.dat');
        my $mod_s = 0;
        foreach my $sr (@$srows) {
            if (($sr->[1] // '') eq $id_cli && ($sr->[12] // '') !~ /^(Cancelada|Finalizada)$/) {
                $sr->[12] = 'Cancelada';
                $sr->[15] = "Baja Soft de cliente: $motivo";
                $sr->[18] = $ahora;
                $subs_canceladas++;
                $mod_s = 1;
            }
        }
        reescribir_crm_tabla('crm_suscripciones.dat', $srows) if $mod_s;
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CLIENTE',
        id_entidad => $id_cli, accion => 'SOFT_DELETE', motivo => $motivo,
        detalle => {
            nombre => $nom_cli, estado_anterior => $prev_est, id_org_saas => $id_org_v,
            satelite_protegido => es_tenant_protegido_satelite($id_org_v) ? 1 : 0,
            suscripciones_canceladas => $subs_canceladas
        }
    );

    _json_out({
        status  => 'success',
        message => "Cliente '$nom_cli' enviado a papelera (Soft Delete). Ningún archivo ni tabla de organización fue eliminado."
    });
}

if ($action eq 'restore') {
    my $id_cli  = _p('id_cliente');
    my $destino = _p('estado_destino', 'Prospecto');
    my $motivo  = _p('motivo', 'Restauración desde papelera Soft Delete');
    $destino = 'Prospecto' unless $destino =~ /^(Prospecto|Activo|Inactivo)$/;

    _json_out({ status => 'error', message => 'ID de cliente requerido.' }) unless $id_cli ne '';

    my $rows  = leer_crm_tabla('crm_clientes.dat');
    my $found = 0;
    my $nom   = '';
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $id_cli) {
            if (!$is_global && ($r->[9] // '') ne $id_usuario) {
                _json_out({ status => 'error', code => 403, message => 'Solo puede restaurar clientes de su cartera.' });
            }
            $nom    = $r->[2] // $id_cli;
            $r->[8] = $destino;
            $r->[13] = $ahora;
            $found  = 1;
            last;
        }
    }
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $found;
    reescribir_crm_tabla('crm_clientes.dat', $rows);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CLIENTE',
        id_entidad => $id_cli, accion => 'RESTORE', motivo => $motivo,
        detalle => { nombre => $nom, estado_destino => $destino }
    );
    _json_out({ status => 'success', message => "Cliente '$nom' restaurado a estado '$destino'." });
}

# ==============================================================================
# 8. PREVIEW DE IMPACTO Y BORRADO HARD INTEGRAL (SOLO ADMINISTRADOR GLOBAL)
#    Incluye árbol de organización, bóveda multitenant, archivos y tablas CRM.
#    CANDADO INMUTABLE: Prohíbe tocar #723800, #965257 y matriz 0.
# ==============================================================================
sub _inspeccionar_impacto_cliente {
    my ($id_cli) = @_;
    my $all_c = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli) = grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @$all_c;
    return undef unless $cli;

    my $id_org    = $cli->{ID_ORG_SAAS} // '';
    my $protegido = es_tenant_protegido_satelite($id_org) ? 1 : 0;

    my $cnt_ctc  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_contactos.dat') });
    my $cnt_sub  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_suscripciones.dat') });
    my $cnt_crg  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_cargos.dat') });
    my $cnt_pag  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_pagos.dat') });
    my $cnt_cmp  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_comprobantes.dat') });
    my $cnt_tkt  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_tickets.dat') });
    my $cnt_com  = scalar(grep { ($_->{ID_CLIENTE} // '') eq $id_cli } @{ leer_crm_tabla_hashes('crm_comunicaciones_log.dat') });

    my %org_imp = (
        existe               => 0,
        id_org               => $id_org,
        sucursales           => [],
        bovedas              => [],
        pacientes            => 0,
        usuarios             => 0,
        archivos_org         => [],
        clues_exclusivo      => [],
        estudios_rx_dirs     => 0,
        archivos_pac_dirs    => 0,
        odontogramas_json    => 0,
        consentimientos_json => 0,
        tablas_boveda        => 0,
    );

    if ($id_org ne '' && !$protegido) {
        my $dat_dir  = File::Spec->catdir($FindBin::Bin, '..', 'dat');
        my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');
        my %ids_org  = ($id_org => 1);
        my %clues_obj = ();
        my %clues_aje = ();

        if (-e $neg_file && open(my $nf, '<:encoding(UTF-8)', $neg_file)) {
            <$nf>;
            while (my $ln = <$nf>) {
                $ln =~ s/\r?\n$//;
                next if $ln =~ /^\s*$/;
                my @c = split(/\|/, $ln, -1);
                my $nid  = $c[0] // ''; $nid =~ s/^\s+|\s+$//g;
                my $nmat = $c[2] // '0'; $nmat =~ s/^\s+|\s+$//g;
                my $clue = $c[18] // ''; $clue =~ s/[^A-Za-z0-9_-]//g;
                if ($nid eq $id_org || $nmat eq $id_org) {
                    $org_imp{existe} = 1;
                    $ids_org{$nid} = 1 if $nid ne '';
                    push @{$org_imp{sucursales}}, { id => $nid, nombre => ($c[1] // '') } if $nid ne $id_org;
                    $clues_obj{$clue} = 1 if $clue ne '' && $clue ne '0';
                } elsif ($clue ne '' && $clue ne '0') {
                    $clues_aje{$clue} = 1;
                }
            }
            close($nf);
        }

        my %ids_pac = ();
        for my $oid (sort keys %ids_org) {
            my $t_dir = File::Spec->catdir($dat_dir, 'tenants', $oid);
            if (-d $t_dir) {
                push @{$org_imp{bovedas}}, "dat/tenants/$oid/";
                if (opendir(my $dh, $t_dir)) {
                    my @f = grep { /\.dat$/ } readdir($dh);
                    closedir($dh);
                    $org_imp{tablas_boveda} += scalar(@f);
                }
                my $t_pac = File::Spec->catfile($t_dir, 'pacientes.dat');
                if (-e $t_pac && open(my $pf, '<:encoding(UTF-8)', $t_pac)) {
                    <$pf>;
                    while (my $ln = <$pf>) {
                        $ln =~ s/\r?\n$//;
                        next if $ln =~ /^\s*$/;
                        my ($pid) = split(/\|/, $ln, 2);
                        $ids_pac{$pid} = 1 if defined $pid && $pid ne '';
                    }
                    close($pf);
                }
            }
            for my $fname (
                "productos_${oid}.dat", "servicios_${oid}.dat", "catalogo_odontograma_${oid}.dat",
                "contadores_recibos_privados_${oid}.dat", "agenda_config_sucursal_${oid}.dat",
                "permisos_roles_${oid}.dat", "permisos_usuarios_${oid}.dat"
            ) {
                push @{$org_imp{archivos_org}}, $fname if -e File::Spec->catfile($dat_dir, $fname);
            }
        }

        my $usr_file = File::Spec->catfile($dat_dir, 'usuarios.dat');
        if (-e $usr_file && open(my $uf, '<:encoding(UTF-8)', $usr_file)) {
            <$uf>;
            while (my $ln = <$uf>) {
                $ln =~ s/\r?\n$//;
                next if $ln =~ /^\s*$/;
                my @u = split(/!/, $ln, -1);
                next unless @u >= 7;
                my ($uo, $us) = split(/:/, $u[6] // '');
                $org_imp{usuarios}++ if $ids_org{$uo // ''} || $ids_org{$us // ''};
            }
            close($uf);
        }

        $org_imp{pacientes} = scalar(keys %ids_pac);
        for my $pid (keys %ids_pac) {
            $org_imp{estudios_rx_dirs}++     if -d File::Spec->catdir($dat_dir, 'estudiosRX', $pid);
            $org_imp{archivos_pac_dirs}++    if -d File::Spec->catdir($dat_dir, 'archivos_pacientes', $pid);
            $org_imp{odontogramas_json}++    if -e File::Spec->catfile($dat_dir, 'odontogramas', "paciente_${pid}.json");
            $org_imp{consentimientos_json}++ if -e File::Spec->catfile($dat_dir, 'consentimientos', "paciente_${pid}.json");
        }
        for my $clue (sort keys %clues_obj) {
            next if $clues_aje{$clue};
            push @{$org_imp{clues_exclusivo}}, $clue if -d File::Spec->catdir($dat_dir, 'catalogos_CLUE', $clue);
        }
    }

    return {
        id_cliente            => $id_cli,
        nombre                => $cli->{NOMBRE_COMERCIAL} // $id_cli,
        estado_comercial      => $cli->{ESTADO_COMERCIAL} // '',
        id_org_saas           => $id_org,
        es_satelite_protegido => $protegido,
        crm                   => {
            contactos      => $cnt_ctc,
            suscripciones  => $cnt_sub,
            cargos         => $cnt_crg,
            pagos          => $cnt_pag,
            comprobantes   => $cnt_cmp,
            tickets        => $cnt_tkt,
            comunicaciones => $cnt_com,
        },
        organizacion => \%org_imp,
    };
}

if ($action eq 'delete_preview') {
    _json_out({ status => 'error', code => 403, message => 'Solo Administrador Global puede ejecutar análisis de borrado Hard.' })
        unless $is_global;
    my $id_cli = _p('id_cliente');
    _json_out({ status => 'error', message => 'ID de cliente requerido.' }) unless $id_cli ne '';

    my $imp = _inspeccionar_impacto_cliente($id_cli);
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $imp;

    _json_out({ status => 'success', impacto => $imp });
}

if ($action eq 'hard_delete') {
    _json_out({ status => 'error', code => 403, message => 'Solo Administrador Global puede ejecutar un borrado Hard definitivo.' })
        unless $is_global;

    my $id_cli         = _p('id_cliente');
    my $confirm_folio  = uc(_p('confirm_folio'));
    my $motivo         = _p('motivo');
    my $purgar_tenant  = _p('purgar_tenant', '1') eq '1' ? 1 : 0;
    my $crear_respaldo = _p('crear_respaldo', '1') eq '1' ? 1 : 0;

    _json_out({ status => 'error', message => 'ID de cliente y motivo detallado son obligatorios.' })
        unless $id_cli ne '' && length($motivo) >= 5;
    _json_out({ status => 'error', message => "Confirmación inválida: debe escribir exactamente '$id_cli'." })
        unless $confirm_folio eq uc($id_cli);

    my $imp = _inspeccionar_impacto_cliente($id_cli);
    _json_out({ status => 'error', message => 'Cliente no encontrado.' }) unless $imp;

    my $id_org = $imp->{id_org_saas} // '';
    if (es_tenant_protegido_satelite($id_org)) {
        _json_out({
            status  => 'error',
            code    => 'TENANT_PRODUCCION_PROTEGIDO',
            message => "BLOQUEO DE SEGURIDAD: El Tenant #$id_org está protegido en Modo Satélite de Producción (#723800 / #965257). El borrado Hard está permanentemente prohibido para este cliente."
        });
    }

    my $offb_res = undef;
    my $consent_purgados = 0;

    if ($id_org ne '' && $purgar_tenant) {
        my $dat_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat');
        # Recolectar IDs de pacientes antes de purgar la bóveda para limpiar también dat/consentimientos/paciente_<pid>.json
        my @pids_consent = ();
        my $t_pac = File::Spec->catfile($dat_dir, 'tenants', $id_org, 'pacientes.dat');
        if (-e $t_pac && open(my $pf, '<:encoding(UTF-8)', $t_pac)) {
            <$pf>;
            while (my $ln = <$pf>) {
                $ln =~ s/\r?\n$//;
                my ($pid) = split(/\|/, $ln, 2);
                push @pids_consent, $pid if defined $pid && $pid ne '';
            }
            close($pf);
        }

        require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'org_offboarding_utils.pl');
        $offb_res = utils::org_offboarding_utils::purgar_organizacion_integral(
            id_org         => $id_org,
            usuario        => $usuario,
            crear_respaldo => $crear_respaldo,
        );
        unless ($offb_res && $offb_res->{ok}) {
            _json_out({
                status  => 'error',
                message => 'Error al purgar la organización vinculada: ' . ($offb_res->{error} // 'falla desconocida')
            });
        }

        for my $pid (@pids_consent) {
            my $cf = File::Spec->catfile($dat_dir, 'consentimientos', "paciente_${pid}.json");
            if (-e $cf && unlink($cf)) {
                $consent_purgados++;
            }
        }
    }

    # Purga atómica en todas las tablas operativas de /dat/crm/ (preservando crm_auditoria.dat)
    my %crm_purg = ();
    my @pag_ids_del = ();
    my @tkt_ids_del = ();

    for my $p (@{ leer_crm_tabla_hashes('crm_pagos.dat') }) {
        push @pag_ids_del, $p->{ID_PAGO} if ($p->{ID_CLIENTE} // '') eq $id_cli;
    }
    for my $t (@{ leer_crm_tabla_hashes('crm_tickets.dat') }) {
        push @tkt_ids_del, $t->{ID_TICKET} if ($t->{ID_CLIENTE} // '') eq $id_cli;
    }
    for my $tid (@tkt_ids_del) {
        eliminar_adjuntos_ticket_crm($tid);
    }
    my %pag_set = map { $_ => 1 } @pag_ids_del;
    my %tkt_set = map { $_ => 1 } @tkt_ids_del;

    my @crm_specs = (
        [ 'crm_clientes.dat',            0, sub { ($_[0]->[0] // '') eq $id_cli } ],
        [ 'crm_clientes_perfil.dat',     0, sub { ($_[0]->[0] // '') eq $id_cli } ],
        [ 'crm_contactos.dat',           1, sub { ($_[0]->[1] // '') eq $id_cli } ],
        [ 'crm_suscripciones.dat',       1, sub { ($_[0]->[1] // '') eq $id_cli } ],
        [ 'crm_cargos.dat',              1, sub { ($_[0]->[1] // '') eq $id_cli } ],
        [ 'crm_pagos.dat',               1, sub { ($_[0]->[1] // '') eq $id_cli } ],
        [ 'crm_aplicaciones_pago.dat',   1, sub { $pag_set{$_[0]->[1] // ''} ? 1 : 0 } ],
        [ 'crm_comprobantes.dat',        3, sub { ($_[0]->[3] // '') eq $id_cli } ],
        [ 'crm_comunicaciones_log.dat',  1, sub { ($_[0]->[1] // '') eq $id_cli } ],
        [ 'crm_tickets.dat',             1, sub { ($_[0]->[1] // '') eq $id_cli } ],
        [ 'crm_ticket_seguimientos.dat', 1, sub { $tkt_set{$_[0]->[1] // ''} ? 1 : 0 } ],
        [ 'crm_ticket_adjuntos.dat',     3, sub { ($_[0]->[3] // '') eq $id_cli || $tkt_set{$_[0]->[1] // ''} } ],
        [ 'crm_access_log.dat',          2, sub { ($_[0]->[2] // '') eq $id_cli } ],
    );

    for my $sp (@crm_specs) {
        my ($tbl, undef, $pred) = @$sp;
        my $trows = leer_crm_tabla($tbl);
        my @kept  = ();
        my $rem   = 0;
        for my $r (@$trows) {
            if ($pred->($r)) { $rem++; }
            else             { push @kept, $r; }
        }
        if ($rem > 0) {
            reescribir_crm_tabla($tbl, \@kept);
            $crm_purg{$tbl} = $rem;
        }
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CLIENTE',
        id_entidad => $id_cli, accion => 'HARD_DELETE', motivo => $motivo,
        detalle => {
            nombre              => $imp->{nombre},
            id_org_saas         => $id_org,
            purgo_organizacion  => ($offb_res ? 1 : 0),
            respaldo_custodia   => ($offb_res ? ($offb_res->{respaldo} // '') : ''),
            consentimientos_del => $consent_purgados,
            crm_purgados        => \%crm_purg,
            org_stats           => ($offb_res ? $offb_res->{stats} : {}),
        }
    );

    my $extra_msg = $offb_res
        ? " Organización #$id_org eliminada íntegramente (Custodia NOM-004: " . ($offb_res->{respaldo} || 'sin respaldo') . ")."
        : '';

    _json_out({
        status    => 'success',
        respaldo  => ($offb_res ? ($offb_res->{respaldo} // '') : ''),
        crm_stats => \%crm_purg,
        org_stats => ($offb_res ? $offb_res->{stats} : undef),
        message   => "Eliminación definitiva (Hard Delete) de '$imp->{nombre}' ($id_cli) completada sin residuos.$extra_msg"
    });
}

_json_out({ status => 'error', message => "Acción no soportada: $action" });
