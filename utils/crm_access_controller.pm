package utils::crm_access_controller;

use strict;
use warnings;
use utf8;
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
        sync_activo  => 0, # Shadow Mode estricto en Gate 5C (solo habilitable en Gate 5D)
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
            estado => 'info',
            nota   => 'Modo Shadow activo (SYNC_ACCESO_NEGOCIOS=0): actualiza exclusivamente /dat/crm/ sin escribir en dat/negocios.dat.',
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
        modo_shadow        => 1,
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

    # Paso 5 & 6: Ejecución en Modo Shadow estricto (SYNC_ACCESO_NEGOCIOS=0; cero borrado de datos; cero escritura en negocios.dat)
    my $nuevo_acc = ($operacion eq 'SUSPEND')
        ? ($confirmar_ya ? 'bloqueado' : 'pendiente_bloqueo')
        : ($confirmar_ya ? 'habilitado' : 'pendiente_reactivacion');

    my $nuevo_adm = ($operacion eq 'SUSPEND') ? 'Suspendida' : 'Activa';
    my $est_log   = $confirmar_ya ? 'confirmada' : 'solicitada';
    my $res_tec   = sprintf('SHADOW_ONLY (SYNC_ACCESO_NEGOCIOS=0): acceso=%s, admin=%s. dat/negocios.dat 100%% intacto, cero borrado de datos.', $nuevo_acc, $nuevo_adm);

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
        id_entidad => $id_sub, accion => "SHADOW_$operacion", motivo => $motivo_full,
        detalle => {
            id_acceso        => $id_acc,
            id_cliente       => $cid,
            id_org_saas      => $id_org,
            estado_admin     => $nuevo_adm,
            estado_acceso    => $nuevo_acc,
            estado_ejecucion => $est_log,
            modo             => 'SHADOW_ONLY',
        }
    );

    my $plt_sug = ($operacion eq 'SUSPEND') ? 'SERVICIO_SUSPENDIDO' : 'REACTIVACION';
    return {
        ok                  => 1,
        id_acceso           => $id_acc,
        id_suscripcion      => $id_sub,
        id_cliente          => $cid,
        estado_admin        => $nuevo_adm,
        estado_acceso       => $nuevo_acc,
        estado_ejecucion    => $est_log,
        modo                => 'SHADOW_ONLY',
        plantilla_sugerida  => $plt_sug,
        url_notificar       => "crm_comunicaciones.pl?cliente=$cid&suscripcion=$id_sub&plantilla=$plt_sug&nuevo=1",
        message             => "Flujo de 7 pasos completado en Modo Shadow ($id_acc -> $est_log). Acceso CRM actualizado a '" . obtener_badge_estado_crm($nuevo_acc)->{texto} . "' sin modificar dat/negocios.dat.",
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

    my $nuevo_acc = ($op =~ /SUSPEND|BLOCK/) ? 'bloqueado' : 'habilitado';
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
