package utils::crm_access_controller;

use strict;
use warnings;
use utf8;
use Fcntl qw(:flock);
use File::Spec;
use File::Basename qw(dirname);
use File::Copy qw(move);
use Cwd qw(abs_path);
use POSIX qw(strftime);
use Exporter 'import';

use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    leer_crm_tabla
    leer_crm_tabla_hashes
    guardar_crm_fila
    reescribir_crm_tabla
    siguiente_folio_crm
    obtener_config_crm
    calcular_estado_suscripcion
    obtener_badge_estado_crm
    registrar_auditoria_crm
    es_tenant_protegido_satelite
);

our @EXPORT_OK = qw(
    evaluar_precondiciones_acceso
    ejecutar_solicitud_acceso_saas
    confirmar_solicitud_acceso
    sincronizar_estado_tenant_si_activo
);

# ==============================================================================
# OSpulso CRM SaaS — Sub-Fase 5C: Controlador de Acceso SaaS (Flujo 7 Pasos)
# Invariantes de Blindaje:
#   1. Jamás elimina datos clínicos, usuarios, pacientes ni bóvedas.
#   2. Candado Inmutable Satélite (#0, #723800, #965257): siempre registra
#      'omitida_satelite' y jamás intenta modificar dat/negocios.dat.
#   3. Durante Gate 5C opera en Modo Shadow estricto (SYNC_ACCESO_NEGOCIOS=0):
#      nunca escribe en dat/negocios.dat ni invalida sesiones activas.
# ==============================================================================

# ------------------------------------------------------------------------------
# Hook Controlado de Sincronización hacia dat/negocios.dat (Gate 5D)
#   - Doble candado inmutable: JAMÁS toca #0, #723800, #965257 ni satélites.
#   - Preserva siempre la cabecera exacta de 22 columnas y escritura atómica.
# ------------------------------------------------------------------------------
sub _sincronizar_activo_negocios_dat {
    my ($id_org, $nuevo_activo) = @_;
    return { synced => 0, reason => 'ID_ORG vacío' } unless defined $id_org && $id_org ne '';
    return { synced => 0, reason => 'SATELITE_PROTEGIDO' } if es_tenant_protegido_satelite($id_org);

    my $root     = abs_path(File::Spec->catdir(dirname(__FILE__), '..'));
    my $neg_file = File::Spec->catfile($root, 'dat', 'negocios.dat');
    return { synced => 0, reason => 'negocios.dat no encontrado' } unless -e $neg_file;

    my $header_22 = 'ID|NOMBRE_NEGOCIO|ID_MATRIZ|Activo|inicio_suscripcion|fin_suscripcion|domicilio|telefono|contacto_email|logo_url|rfc|razon_social|id_tienda|id_vendedor|codigo_postal|entidad|municipio|colonia|clues|extension|latitud|longitud';
    my @lineas = ();
    my $modificadas = 0;

    open(my $in, '<:encoding(UTF-8)', $neg_file) or return { synced => 0, reason => "Error lectura: $!" };
    flock($in, LOCK_SH);
    my $hdr_in = <$in>;
    while (my $ln = <$in>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/;
        my @c = split(/\|/, $ln, -1);
        my $nid  = $c[0] // ''; $nid  =~ s/^\s+|\s+$//g;
        my $nmat = $c[2] // '0'; $nmat =~ s/^\s+|\s+$//g;
        # Doble guarda por fila: nunca mutar 0, 723800 ni 965257 bajo ninguna circunstancia
        if (!es_tenant_protegido_satelite($nid) && ($nid eq $id_org || $nmat eq $id_org)) {
            $c[3] = $nuevo_activo ? '1' : '0';
            $modificadas++;
        }
        push @lineas, join('|', @c);
    }
    close($in);

    return { synced => 0, reason => "Tenant #$id_org no encontrado en negocios.dat" } unless $modificadas > 0;

    my $tmp = "${neg_file}.sync5d.$$." . int(rand(100000));
    open(my $out, '>:encoding(UTF-8)', $tmp) or return { synced => 0, reason => "Error escritura tmp: $!" };
    flock($out, LOCK_EX);
    print $out "$header_22\n";
    print $out "$_\n" for @lineas;
    close($out);

    unless (rename($tmp, $neg_file) || move($tmp, $neg_file)) {
        unlink($tmp) if -e $tmp;
        return { synced => 0, reason => 'Falla al renombrar archivo atómico' };
    }

    return { synced => 1, filas => $modificadas, nuevo_activo => ($nuevo_activo ? 1 : 0) };
}

sub sincronizar_estado_tenant_si_activo {
    my ($id_org, $nuevo_activo) = @_;
    return { synced => 0, mode => 'NO_TENANT', reason => 'Sin Tenant externo vinculado' }
        unless defined $id_org && $id_org ne '';
    return { synced => 0, mode => 'SATELITE_PROTEGIDO', reason => "Tenant #$id_org protegido en Modo Satélite (#723800/#965257)" }
        if es_tenant_protegido_satelite($id_org);

    my $cfg = obtener_config_crm();
    unless (($cfg->{SYNC_ACCESO_NEGOCIOS} // '0') eq '1') {
        return { synced => 0, mode => 'SHADOW_ONLY', reason => 'SYNC_ACCESO_NEGOCIOS=0 (Shadow Mode)' };
    }
    my $res = _sincronizar_activo_negocios_dat($id_org, $nuevo_activo);
    $res->{mode} = $res->{synced} ? 'SYNC_NEGOCIOS_5D' : 'SYNC_ERROR';
    return $res;
}

sub _cargar_contexto_sub {
    my ($id_sub) = @_;
    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my ($sub) = grep { ($_->{ID_SUSCRIPCION} // '') eq ($id_sub // '') } @$subs;
    return undef unless $sub;

    my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli) = grep { ($_->{ID_CLIENTE} // '') eq ($sub->{ID_CLIENTE} // '') } @$clis;

    my $cargos = leer_crm_tabla_hashes('crm_cargos.dat');
    my $saldo_sub = 0;
    my $saldo_cli = 0;
    for my $cg (@$cargos) {
        next if ($cg->{ESTADO} // '') =~ /^(Anulado|Cancelado)$/;
        my $s = ($cg->{SALDO} // 0) + 0;
        $saldo_sub += $s if ($cg->{ID_SUSCRIPCION} // '') eq $id_sub;
        $saldo_cli += $s if ($cg->{ID_CLIENTE}     // '') eq ($sub->{ID_CLIENTE} // '');
    }

    my $pagos = leer_crm_tabla_hashes('crm_pagos.dat');
    my $saldo_favor = 0;
    my $ultimo_pago = '';
    for my $pg (@$pagos) {
        next if ($pg->{ESTADO} // '') eq 'Anulado';
        next unless ($pg->{ID_CLIENTE} // '') eq ($sub->{ID_CLIENTE} // '');
        $saldo_favor += ($pg->{SALDO_FAVOR} // 0) + 0;
        $ultimo_pago  = $pg->{FECHA_PAGO} if ($pg->{FECHA_PAGO} // '') gt $ultimo_pago;
    }

    my $cfg  = obtener_config_crm();
    my $hoy  = strftime('%Y-%m-%d', localtime);
    my $calc = calcular_estado_suscripcion($sub, $hoy, $cfg);

    my $id_org = $sub->{ID_ORG_SAAS} || ($cli ? ($cli->{ID_ORG_SAAS} // '') : '');

    return {
        sub          => $sub,
        cli          => $cli,
        id_org       => $id_org,
        calc         => $calc,
        cfg          => $cfg,
        hoy          => $hoy,
        saldo_sub    => sprintf('%.2f', $saldo_sub) + 0,
        saldo_cli    => sprintf('%.2f', $saldo_cli) + 0,
        saldo_favor  => sprintf('%.2f', $saldo_favor) + 0,
        ultimo_pago  => $ultimo_pago,
        es_satelite  => es_tenant_protegido_satelite($id_org) ? 1 : 0,
        sync_activo  => (($cfg->{SYNC_ACCESO_NEGOCIOS} // '0') eq '1') ? 1 : 0,
    };
}

# ------------------------------------------------------------------------------
# PRE-EVALUACIÓN (PASOS 1-5 SIN EFECTOS SECUNDARIOS)
# ------------------------------------------------------------------------------
sub evaluar_precondiciones_acceso {
    my ($id_sub, $operacion) = @_;
    asegurar_repositorio_crm();
    $operacion = uc($operacion // 'SUSPEND');

    my $ctx = _cargar_contexto_sub($id_sub);
    return { ok => 0, message => 'Suscripción no encontrada.' } unless $ctx;

    my $sub   = $ctx->{sub};
    my $cli   = $ctx->{cli};
    my $calc  = $ctx->{calc};
    my $excep = (($sub->{EXCEPCION_NO_BLOQUEAR} // '0') eq '1') ? 1 : 0;
    my $en_gr = (($calc->{estado_efectivo} // '') eq 'En gracia') ? 1 : 0;

    my @pasos = (
        {
            paso   => 1,
            nombre => 'Identidad y Vigencia',
            estado => 'ok',
            nota   => sprintf('%s (%s) • Estado actual: %s / Acceso: %s',
                $sub->{ID_SUSCRIPCION}, ($cli ? $cli->{NOMBRE_COMERCIAL} : $sub->{ID_CLIENTE}),
                $calc->{estado_efectivo}, ($sub->{ESTADO_ACCESO} || 'habilitado')),
        },
        {
            paso   => 2,
            nombre => 'Candado Satélite de Producción (#723800 / #965257)',
            estado => $ctx->{es_satelite} ? 'bloqueado' : 'ok',
            nota   => $ctx->{es_satelite}
                ? "BLOQUEO ACTIVO: Tenant #$ctx->{id_org} está en Modo Satélite Blindado. Cualquier mutación técnica será omitida automáticamente (omitida_satelite)."
                : ($ctx->{id_org} ne '' ? "Tenant #$ctx->{id_org} en Modo CRM Nativo (Shadow)." : 'Suscripción CRM sin Tenant externo vinculado.'),
        },
        {
            paso   => 3,
            nombre => 'Verificación de Pagos y Saldo',
            estado => ($operacion eq 'SUSPEND' && $ctx->{saldo_sub} <= 0.005) ? 'alerta' : 'ok',
            nota   => sprintf('Saldo suscripción: $%.2f • Saldo cliente: $%.2f • Saldo a favor: $%.2f%s',
                $ctx->{saldo_sub}, $ctx->{saldo_cli}, $ctx->{saldo_favor},
                ($ctx->{ultimo_pago} ? " • Último pago: $ctx->{ultimo_pago}" : '')),
        },
        {
            paso   => 4,
            nombre => 'Excepción No-Bloqueo y Días de Gracia',
            estado => ($operacion eq 'SUSPEND' && ($excep || $en_gr)) ? 'alerta' : 'ok',
            nota   => sprintf('Excepción No-Bloqueo: %s • Gracia: %d día(s) (%s)',
                ($excep ? 'ACTIVA' : 'No'), ($calc->{dias_gracia} // 0), ($en_gr ? 'En periodo de gracia' : 'Fuera de gracia')),
        },
        {
            paso   => 5,
            nombre => 'Garantía de Integridad de Datos',
            estado => 'ok',
            nota   => 'CERO borrado de datos: pacientes, citas, consultas, recetas y archivos permanecen íntegros.',
        },
        {
            paso   => 6,
            nombre => 'Modo de Ejecución Técnica',
            estado => $ctx->{sync_activo} ? 'alerta' : 'info',
            nota   => $ctx->{sync_activo}
                ? ($ctx->{es_satelite}
                    ? 'Sync Activo habilitado, pero bloqueado por Candado Satélite (#723800/#965257).'
                    : 'SYNC_ACCESO_NEGOCIOS=1 (Gate 5D): actualizará Activo (1/0) en dat/negocios.dat SOLO para este tenant no protegido.')
                : 'Modo Shadow activo (SYNC_ACCESO_NEGOCIOS=0): actualiza exclusivamente /dat/crm/ sin escribir en dat/negocios.dat.',
        },
        {
            paso   => 7,
            nombre => 'Auditoría y Notificación',
            estado => 'ok',
            nota   => 'Se registrará trazabilidad en crm_access_log.dat + crm_auditoria.dat con plantilla sugerida ' . ($operacion eq 'SUSPEND' ? 'SERVICIO_SUSPENDIDO' : 'REACTIVACION') . '.',
        },
    );

    return {
        ok                 => 1,
        id_suscripcion     => $id_sub,
        id_cliente         => $sub->{ID_CLIENTE},
        cliente_nombre     => $cli ? $cli->{NOMBRE_COMERCIAL} : $sub->{ID_CLIENTE},
        id_org_saas        => $ctx->{id_org},
        operacion          => $operacion,
        es_satelite        => $ctx->{es_satelite},
        saldo_sub          => $ctx->{saldo_sub},
        excepcion_activa   => $excep,
        en_gracia          => $en_gr,
        requiere_forzar    => ($operacion eq 'SUSPEND' && !$ctx->{es_satelite} && ($excep || $en_gr || $ctx->{saldo_sub} <= 0.005)) ? 1 : 0,
        modo_shadow        => $ctx->{sync_activo} ? 0 : 1,
        pasos              => \@pasos,
    };
}

# ------------------------------------------------------------------------------
# EJECUCIÓN DEL FLUJO COMPLETO DE 7 PASOS (MODO SHADOW EN GATE 5C)
# ------------------------------------------------------------------------------
sub ejecutar_solicitud_acceso_saas {
    my (%args) = @_;
    asegurar_repositorio_crm();

    my $id_sub      = $args{id_suscripcion} // '';
    my $operacion   = uc($args{operacion}   // '');
    my $categoria   = lc($args{categoria_motivo} // 'administrativo');
    my $motivo      = $args{motivo}         // '';
    my $usuario     = $args{usuario}        // 'Sistema';
    my $role        = $args{role}           // 'Sistema';
    my $forzar      = $args{forzar_override} ? 1 : 0;
    my $confirmar_ya = defined($args{confirmar_inmediato}) ? ($args{confirmar_inmediato} ? 1 : 0) : 1;

    my $ahora = strftime('%Y-%m-%d %H:%M:%S', localtime);

    # Paso 1: Validar parámetros y motivo obligatorio
    return { ok => 0, code => 'DATOS_INCOMPLETOS', message => 'Suscripción, operación (SUSPEND/REACTIVATE) y motivo (mín. 4 caracteres) son obligatorios.' }
        unless $id_sub ne '' && $operacion =~ /^(SUSPEND|REACTIVATE)$/ && length($motivo) >= 4;
    return { ok => 0, code => 'CATEGORIA_INVALIDA', message => 'Categoría de motivo inválida.' }
        unless $categoria =~ /^(falta_pago|administrativo|voluntario|tecnico)$/;

    my $ctx = _cargar_contexto_sub($id_sub);
    return { ok => 0, code => 'NO_ENCONTRADA', message => "Suscripción $id_sub no encontrada." } unless $ctx;

    my $sub   = $ctx->{sub};
    my $cli   = $ctx->{cli};
    my $calc  = $ctx->{calc};
    my $cid   = $sub->{ID_CLIENTE} // '';
    my $id_org = $ctx->{id_org};
    my $excep = (($sub->{EXCEPCION_NO_BLOQUEAR} // '0') eq '1') ? 1 : 0;
    my $en_gr = (($calc->{estado_efectivo} // '') eq 'En gracia') ? 1 : 0;
    my $motivo_full = "[$categoria] $motivo";

    # Paso 2: Candado Inmutable Satélite (#0, #723800, #965257)
    if ($ctx->{es_satelite}) {
        my $id_acc = siguiente_folio_crm('ACC', 5);
        my $res_txt = "OMITIDO_SATELITE: Tenant #$id_org protegido en Modo Satélite de Producción. dat/negocios.dat intacto.";
        guardar_crm_fila('crm_access_log.dat', [
            $id_acc, $id_sub, $cid, $id_org, $operacion, $motivo_full,
            'omitida_satelite', $res_txt, $usuario, $ahora, $ahora
        ]);
        registrar_auditoria_crm(
            usuario => $usuario, rol => $role, entidad => 'ACCESO_SAAS',
            id_entidad => $id_sub, accion => "BYPASS_SATELITE_$operacion", motivo => $motivo_full,
            detalle => { id_acceso => $id_acc, id_cliente => $cid, id_org_saas => $id_org, resultado => 'omitida_satelite' }
        );
        return {
            ok               => 0,
            code             => 'SATELITE_PROTEGIDO',
            id_acceso        => $id_acc,
            estado_ejecucion => 'omitida_satelite',
            message          => "Operación omitida automáticamente: el Tenant #$id_org opera en Modo Satélite Blindado (#723800 / #965257). Su operación productiva permanece 100% intacta."
        };
    }

    # Paso 3: Verificación de pagos recientes / saldo $0.00 en suspensión por falta de pago
    if ($operacion eq 'SUSPEND' && $categoria eq 'falta_pago' && $ctx->{saldo_sub} <= 0.005 && !$forzar) {
        return {
            ok      => 0,
            code    => 'PAGO_RECIENTE_DETECTADO',
            message => "Suspensión detenida en Paso 3: la suscripción $id_sub tiene saldo \$0.00 (al corriente). Marque confirmación expresa si desea forzarla."
        };
    }

    # Paso 4: Verificación de Excepción No-Bloqueo y periodo de gracia
    if ($operacion eq 'SUSPEND' && ($excep || $en_gr) && !$forzar) {
        my $razon_prot = $excep ? 'Excepción de No-Bloqueo activa' : 'periodo de gracia vigente';
        return {
            ok      => 0,
            code    => 'PROTEGIDO_GRACIA_EXCEPCION',
            message => "Suspensión detenida en Paso 4: $id_sub cuenta con $razon_prot. Confirme la anulación expresa para proceder."
        };
    }

    # Paso 5 & 6: Ejecución en Modo Shadow (0) o Sync Controlado Gate 5D (1, solo tenants NO satélite)
    my $nuevo_acc = ($operacion eq 'SUSPEND')
        ? ($confirmar_ya ? 'bloqueado' : 'pendiente_bloqueo')
        : ($confirmar_ya ? 'habilitado' : 'pendiente_reactivacion');

    my $nuevo_adm = ($operacion eq 'SUSPEND') ? 'Suspendida' : 'Activa';
    my $est_log   = $confirmar_ya ? 'confirmada' : 'solicitada';
    my $modo_exec = 'SHADOW_ONLY';
    my $res_tec   = sprintf('SHADOW_ONLY (SYNC_ACCESO_NEGOCIOS=0): acceso=%s, admin=%s. dat/negocios.dat 100%% intacto, cero borrado de datos.', $nuevo_acc, $nuevo_adm);

    if ($confirmar_ya && $ctx->{sync_activo} && $id_org ne '' && !$ctx->{es_satelite}) {
        my $act_val  = ($operacion eq 'SUSPEND') ? 0 : 1;
        my $sync_res = _sincronizar_activo_negocios_dat($id_org, $act_val);
        if ($sync_res->{synced}) {
            $modo_exec = 'SYNC_NEGOCIOS_5D';
            $res_tec   = sprintf('SYNC_NEGOCIOS_5D: Tenant #%s Activo=%d (%d fila(s) en negocios.dat, 22 cols). Cero borrado de datos.', $id_org, $act_val, $sync_res->{filas});
        } else {
            $est_log   = 'error';
            $nuevo_acc = 'error';
            $modo_exec = 'SYNC_ERROR';
            $res_tec   = 'ERROR SYNC_NEGOCIOS_5D: ' . ($sync_res->{reason} // 'falla desconocida');
        }
    }

    my $srows = leer_crm_tabla('crm_suscripciones.dat');
    for my $r (@$srows) {
        if (($r->[0] // '') eq $id_sub) {
            $r->[12] = $nuevo_adm;
            $r->[13] = $nuevo_acc;
            $r->[15] = $motivo_full;
            $r->[18] = $ahora;
            last;
        }
    }
    reescribir_crm_tabla('crm_suscripciones.dat', $srows);

    my $id_acc = siguiente_folio_crm('ACC', 5);
    guardar_crm_fila('crm_access_log.dat', [
        $id_acc, $id_sub, $cid, $id_org, $operacion, $motivo_full,
        $est_log, $res_tec, $usuario, $ahora, ($confirmar_ya ? $ahora : '')
    ]);

    # Paso 7: Auditoría inmutable y plantilla recomendada
    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'ACCESO_SAAS',
        id_entidad => $id_sub, accion => "${modo_exec}_${operacion}", motivo => $motivo_full,
        detalle => {
            id_acceso        => $id_acc,
            id_cliente       => $cid,
            id_org_saas      => $id_org,
            estado_admin     => $nuevo_adm,
            estado_acceso    => $nuevo_acc,
            estado_ejecucion => $est_log,
            modo             => $modo_exec,
        }
    );

    my $plt_sug = ($operacion eq 'SUSPEND') ? 'SERVICIO_SUSPENDIDO' : 'REACTIVACION';
    return {
        ok                  => ($est_log eq 'error' ? 0 : 1),
        id_acceso           => $id_acc,
        id_suscripcion      => $id_sub,
        id_cliente          => $cid,
        estado_admin        => $nuevo_adm,
        estado_acceso       => $nuevo_acc,
        estado_ejecucion    => $est_log,
        modo                => $modo_exec,
        plantilla_sugerida  => $plt_sug,
        url_notificar       => "crm_comunicaciones.pl?cliente=$cid&suscripcion=$id_sub&plantilla=$plt_sug&nuevo=1",
        message             => ($modo_exec eq 'SYNC_NEGOCIOS_5D')
            ? "Flujo de 7 pasos completado y sincronizado en dat/negocios.dat ($id_acc -> Tenant #$id_org: " . obtener_badge_estado_crm($nuevo_acc)->{texto} . ")."
            : "Flujo de 7 pasos completado en Modo Shadow ($id_acc -> $est_log). Acceso CRM actualizado a '" . obtener_badge_estado_crm($nuevo_acc)->{texto} . "' sin modificar dat/negocios.dat.",
    };
}

# ------------------------------------------------------------------------------
# CONFIRMAR SOLICITUD PENDIENTE EN crm_access_log.dat
# ------------------------------------------------------------------------------
sub confirmar_solicitud_acceso {
    my (%args) = @_;
    asegurar_repositorio_crm();

    my $id_acc  = $args{id_acceso} // '';
    my $motivo  = $args{motivo}    || 'Confirmación técnica en Modo Shadow';
    my $usuario = $args{usuario}   // 'Sistema';
    my $role    = $args{role}      // 'Sistema';
    my $ahora   = strftime('%Y-%m-%d %H:%M:%S', localtime);

    return { ok => 0, message => 'ID de solicitud requerido.' } unless $id_acc ne '';

    my $rows  = leer_crm_tabla('crm_access_log.dat');
    my $found = 0;
    my ($id_sub, $id_cli, $id_org, $op) = ('', '', '', '');

    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_acc) {
            $id_sub = $r->[1] // '';
            $id_cli = $r->[2] // '';
            $id_org = $r->[3] // '';
            $op     = uc($r->[4] // '');
            if (es_tenant_protegido_satelite($id_org)) {
                $r->[6]  = 'omitida_satelite';
                $r->[7]  = "OMITIDO_SATELITE: Tenant #$id_org blindado.";
                $r->[10] = $ahora;
                reescribir_crm_tabla('crm_access_log.dat', $rows);
                return { ok => 0, code => 'SATELITE_PROTEGIDO', message => "Tenant #$id_org protegido en Modo Satélite." };
            }
            $r->[6]  = 'confirmada';
            $r->[7]  = "SHADOW_ONLY confirmado por $usuario: $motivo (dat/negocios.dat intacto)";
            $r->[10] = $ahora;
            $found   = 1;
            last;
        }
    }
    return { ok => 0, message => "Solicitud $id_acc no encontrada." } unless $found;
    reescribir_crm_tabla('crm_access_log.dat', $rows);

    my $cfg       = obtener_config_crm();
    my $sync_on   = (($cfg->{SYNC_ACCESO_NEGOCIOS} // '0') eq '1') ? 1 : 0;
    my $nuevo_acc = ($op =~ /SUSPEND|BLOCK/) ? 'bloqueado' : 'habilitado';
    my $modo_conf = 'SHADOW_ONLY';

    for my $r (@$rows) {
        if (($r->[0] // '') eq $id_acc) {
            if ($sync_on && $id_org ne '' && !es_tenant_protegido_satelite($id_org)) {
                my $act_v = ($nuevo_acc eq 'bloqueado') ? 0 : 1;
                my $sr    = _sincronizar_activo_negocios_dat($id_org, $act_v);
                if ($sr->{synced}) {
                    $modo_conf = 'SYNC_NEGOCIOS_5D';
                    $r->[7]    = "SYNC_NEGOCIOS_5D confirmado por $usuario: Tenant #$id_org Activo=$act_v ($motivo)";
                } else {
                    $r->[6]    = 'error';
                    $r->[7]    = 'ERROR SYNC_NEGOCIOS_5D: ' . ($sr->{reason} // 'falla');
                    $nuevo_acc = 'error';
                }
            }
            last;
        }
    }
    reescribir_crm_tabla('crm_access_log.dat', $rows) if $modo_conf ne 'SHADOW_ONLY' || $nuevo_acc eq 'error';

    if ($id_sub ne '') {
        my $srows = leer_crm_tabla('crm_suscripciones.dat');
        for my $sr (@$srows) {
            if (($sr->[0] // '') eq $id_sub) {
                $sr->[13] = $nuevo_acc;
                $sr->[18] = $ahora;
                last;
            }
        }
        reescribir_crm_tabla('crm_suscripciones.dat', $srows);
    }

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'ACCESO_SAAS',
        id_entidad => ($id_sub || $id_acc), accion => 'CONFIRM_ACCESS_SHADOW', motivo => $motivo,
        detalle => { id_acceso => $id_acc, estado_acceso => $nuevo_acc, modo => 'SHADOW_ONLY' }
    );

    return {
        ok            => 1,
        estado_acceso => $nuevo_acc,
        message       => "Solicitud $id_acc confirmada en Modo Shadow (Acceso: " . obtener_badge_estado_crm($nuevo_acc)->{texto} . ").",
    };
}

1;
