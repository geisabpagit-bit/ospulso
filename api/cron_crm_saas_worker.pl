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
use utils::crm_saas_core qw(
    asegurar_repositorio_crm
    validar_acceso_crm
    leer_crm_tabla_hashes
    guardar_crm_fila
    siguiente_folio_crm
    obtener_config_crm
    calcular_estado_suscripcion
    registrar_auditoria_crm
    es_tenant_protegido_satelite
);

# ==============================================================================
# OSpulso CRM SaaS — Sub-Fase 5B: Motor Cron Idempotente (Modo Dry-Run Estricto)
# Invariantes:
#   1. Jamás escribe en dat/negocios.dat ni altera sesiones/usuarios.
#   2. Blindaje inmutable: #0, #723800 y #965257 siempre quedan en OMITIDO_SATELITE.
#   3. Idempotencia estricta: YYYY-MM-DD|ID_SUSCRIPCION|REGLA_<D> evita duplicados.
#   4. Soporta ejecución Web (Admin Global) y CLI (`perl api/cron_crm_saas_worker.pl --dry-run`).
# ==============================================================================

my $es_cli = (!$ENV{REQUEST_METHOD} && !$ENV{GATEWAY_INTERFACE}) ? 1 : 0;

my ($usuario, $role) = ('CRON_CLI', 'Sistema');
my $forzar_dry_run   = 0;
my $fecha_simulada   = '';
my $q;

if ($es_cli) {
    for my $arg (@ARGV) {
        $forzar_dry_run = 1 if $arg eq '--dry-run';
        if ($arg =~ /^--fecha=(\d{4}-\d{2}-\d{2})$/) {
            $fecha_simulada = $1;
        }
    }
} else {
    require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
    my $sd = check_session();
    $q     = $sd->{q};

    my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_config', 'U');
    if (!$ok_rbac || ($sd->{role} // '') ne 'Administrador Global') {
        print $q->header(-type => 'application/json', -charset => 'UTF-8');
        print JSON::PP->new->utf8(1)->encode({
            status  => 'error',
            code    => 403,
            message => 'Solo Administrador Global puede ejecutar corridas del Motor Cron CRM.'
        });
        exit;
    }

    $usuario = $sd->{usuario} // 'Administrador Global';
    $role    = $sd->{role}    // 'Administrador Global';
    my $dr_p = $q->param('dry_run') // '1';
    $forzar_dry_run = ($dr_p eq '0') ? 0 : 1;
    my $fs_p = $q->param('fecha_simulada') // '';
    $fecha_simulada = $fs_p if $fs_p =~ /^\d{4}-\d{2}-\d{2}$/;
}

asegurar_repositorio_crm();

my $cfg          = obtener_config_crm();
my $hoy_real     = strftime('%Y-%m-%d', localtime);
my $ahora        = strftime('%Y-%m-%d %H:%M:%S', localtime);
my $cfg_dry_run  = defined($cfg->{CRON_DRY_RUN}) ? ($cfg->{CRON_DRY_RUN} eq '0' ? 0 : 1) : 1;
my $es_dry_run   = ($forzar_dry_run || $cfg_dry_run) ? 1 : 0;
my $modo_str     = $es_dry_run ? 'DRY_RUN' : 'LIVE';

# Solo permitir fecha simulada cuando se corre en modo DRY_RUN
my $fecha_eval = ($es_dry_run && $fecha_simulada ne '') ? $fecha_simulada : $hoy_real;
my $periodo_ym = substr($fecha_eval, 0, 7);

my $reglas_raw = $cfg->{REGLAS_AVISO_DIAS} // '-15,-7,-3,0,+3,+7,+10';
my @reglas_dias = ();
for my $tok (split /[,;\s]+/, $reglas_raw) {
    next unless $tok =~ /^[+-]?\d{1,3}$/;
    push @reglas_dias, int($tok);
}
@reglas_dias = (-15, -7, -3, 0, 3, 7, 10) unless @reglas_dias;

my $max_envios = int($cfg->{MAX_ENVIOS_CORRIDA} // 25);
$max_envios = 25 if $max_envios <= 0;

sub _iso_epoch {
    my ($iso) = @_;
    return undef unless defined $iso && $iso =~ /^(\d{4})-(\d{2})-(\d{2})$/;
    return eval { timelocal(0, 0, 12, $3, $2 - 1, $1 - 1900) };
}

sub _plantilla_por_dia {
    my ($d) = @_;
    return 'PROXIMO_VENCIMIENTO' if $d < 0;
    return 'RECORDATORIO_PAGO'   if $d == 0;
    return 'PAGO_VENCIDO'        if $d > 0 && $d <= 5;
    return 'AVISO_SUSPENSION';
}

# Cargar tablas en modo lectura y mapa de llaves idempotentes existentes
my $clientes = leer_crm_tabla_hashes('crm_clientes.dat');
my $subs     = leer_crm_tabla_hashes('crm_suscripciones.dat');
my $cargos   = leer_crm_tabla_hashes('crm_cargos.dat');
my $runs_old = leer_crm_tabla_hashes('crm_automation_runs.dat');

my %cli_map = map { ($_->{ID_CLIENTE} // '') => $_ } @$clientes;

my %saldo_by_sub = ();
for my $cg (@$cargos) {
    next if ($cg->{ESTADO} // '') =~ /^(Anulado|Cancelado)$/;
    my $sid = $cg->{ID_SUSCRIPCION} // '';
    $saldo_by_sub{$sid} += ($cg->{SALDO} // 0) + 0 if $sid ne '';
}

my %llaves_ya_corridas = ();
for my $ro (@$runs_old) {
    my $k = ($ro->{CLAVE_IDEMPOTENTE} // '') . '::' . uc($ro->{MODO} // '');
    $llaves_ya_corridas{$k} = 1 if ($ro->{CLAVE_IDEMPOTENTE} // '') ne '';
}

my $ep_eval = _iso_epoch($fecha_eval);
my %resumen = (
    modo                => $modo_str,
    fecha_evaluada      => $fecha_eval,
    evaluadas           => 0,
    coincidencias       => 0,
    simulados           => 0,
    ejecutados          => 0,
    omitidos_satelite   => 0,
    omitidos_excepcion  => 0,
    omitidos_corriente  => 0,
    duplicados_evitados => 0,
    tope_alcanzado      => 0,
);
my @detalle_corrida = ();
my $envios_en_lote  = 0;

for my $s (@$subs) {
    my $sid = $s->{ID_SUSCRIPCION} // '';
    my $cid = $s->{ID_CLIENTE}     // '';
    next unless $sid ne '' && $cid ne '';

    my $cli = $cli_map{$cid};
    next unless $cli;
    next if ($cli->{ESTADO_COMERCIAL} // '') eq 'Eliminado';

    my $est_adm = $s->{ESTADO_ADMIN} // '';
    next if $est_adm =~ /^(Cancelada|Finalizada|Pendiente)$/;

    $resumen{evaluadas}++;

    my $ffin   = $s->{FECHA_FIN} // '';
    my $ep_fin = _iso_epoch($ffin);
    next unless defined $ep_eval && defined $ep_fin;

    # dias_rel: negativo = antes de vencer (-7), 0 = día de vencimiento, positivo = días vencidos (+3)
    my $dias_rel = int(sprintf('%.0f', ($ep_eval - $ep_fin) / 86400));

    # Verificar si coincide exactamente con alguna regla configurada
    my ($match_d) = grep { $_ == $dias_rel } @reglas_dias;
    next unless defined $match_d;

    $resumen{coincidencias}++;
    my $regla_lbl = ($match_d > 0) ? "REGLA_+$match_d" : "REGLA_$match_d";
    my $plantilla = _plantilla_por_dia($match_d);
    my $clave_id  = "${fecha_eval}:${sid}:${regla_lbl}";

    # Guardia 1: Idempotencia anti-duplicados (usa ':' para no colisionar con el delimitador '|' de flat-file)
    if ($llaves_ya_corridas{"${clave_id}::${modo_str}"}) {
        $resumen{duplicados_evitados}++;
        push @detalle_corrida, {
            id_suscripcion => $sid,
            cliente        => $cli->{NOMBRE_COMERCIAL} // $cid,
            regla          => $regla_lbl,
            plantilla      => $plantilla,
            estado         => 'DUPLICADO_EVITADO',
            detalle        => "Llave idempotente $clave_id ya procesada hoy en modo $modo_str.",
        };
        next;
    }

    my $id_org = $s->{ID_ORG_SAAS} || $cli->{ID_ORG_SAAS} || '';
    my $saldo  = $saldo_by_sub{$sid} // 0;
    my $excep  = (($s->{EXCEPCION_NO_BLOQUEAR} // '0') eq '1') ? 1 : 0;

    my ($estado_run, $detalle_txt);

    # Guardia 2: Blindaje Inmutable de Tenant Productivo Satélite (#0, #723800, #965257)
    if (es_tenant_protegido_satelite($id_org)) {
        $estado_run  = 'OMITIDO_SATELITE';
        $detalle_txt = "Tenant #$id_org en Modo Satélite Blindado: excluido de envíos/bloqueos automáticos ($plantilla).";
        $resumen{omitidos_satelite}++;
    }
    # Guardia 3: Reglas de atraso (+3/+7/+10) con saldo ya liquidado ($0.00)
    elsif ($match_d > 0 && $saldo <= 0.009) {
        $estado_run  = 'OMITIDO_AL_CORRIENTE';
        $detalle_txt = "Suscripción sin saldo adeudado (\$0.00) para regla $regla_lbl ($plantilla).";
        $resumen{omitidos_corriente}++;
    }
    # Guardia 4: Reglas de aviso previo a suspensión (+7/+10) con Excepción de No-Bloqueo activa
    elsif ($match_d >= 7 && $excep) {
        $estado_run  = 'OMITIDO_EXCEPCION';
        $detalle_txt = "Excepción de No-Bloqueo activa en $sid: aviso de suspensión omitido.";
        $resumen{omitidos_excepcion}++;
    }
    # Guardia 5: Tope de envíos por corrida
    elsif ($envios_en_lote >= $max_envios) {
        $resumen{tope_alcanzado} = 1;
        next;
    }
    else {
        $envios_en_lote++;
        if ($es_dry_run) {
            $estado_run  = 'SIMULADO';
            $detalle_txt = sprintf("Dry-Run: dispararía plantilla %s a %s (Vence: %s, Saldo: \$%.2f).", $plantilla, ($cli->{CORREO} || 'sin-correo'), $ffin, $saldo);
            $resumen{simulados}++;
        } else {
            # En Gate 5B/5C nunca modifica negocios.dat; en modo LIVE registra la intención para despacho controlado
            $estado_run  = 'EJECUTADO';
            $detalle_txt = sprintf("Encolado/Evaluado %s para %s (Vence: %s, Saldo: \$%.2f; negocios.dat intacto).", $plantilla, ($cli->{CORREO} || 'sin-correo'), $ffin, $saldo);
            $resumen{ejecutados}++;
        }
    }

    my $id_run = siguiente_folio_crm('RUN', 5);
    guardar_crm_fila('crm_automation_runs.dat', [
        $id_run,
        $clave_id,
        $sid,
        "$regla_lbl ($plantilla)",
        $periodo_ym,
        $modo_str,
        $estado_run,
        $detalle_txt,
        $ahora
    ]);
    $llaves_ya_corridas{"${clave_id}::${modo_str}"} = 1;

    push @detalle_corrida, {
        id_run         => $id_run,
        id_suscripcion => $sid,
        cliente        => $cli->{NOMBRE_COMERCIAL} // $cid,
        regla          => $regla_lbl,
        plantilla      => $plantilla,
        estado         => $estado_run,
        detalle        => $detalle_txt,
    };
}

registrar_auditoria_crm(
    usuario => $usuario, rol => $role, entidad => 'CRON',
    id_entidad => $fecha_eval, accion => "CRON_$modo_str",
    motivo => "Ejecución de worker CRM ($modo_str) para fecha $fecha_eval",
    detalle => \%resumen
);

my $payload = {
    status  => 'success',
    resumen => \%resumen,
    detalle => \@detalle_corrida,
    message => sprintf(
        'Corrida %s (%s) finalizada: %d evaluada(s), %d coincidencia(s), %d simulada(s), %d omitida(s) satélite, %d duplicado(s) evitado(s).',
        $modo_str, $fecha_eval, $resumen{evaluadas}, $resumen{coincidencias},
        $resumen{simulados}, $resumen{omitidos_satelite}, $resumen{duplicados_evitados}
    ),
};

if ($es_cli) {
    print JSON::PP->new->utf8(1)->pretty(1)->encode($payload);
} else {
    print $q->header(
        -type          => 'application/json',
        -charset       => 'UTF-8',
        -cache_control => 'no-store, no-cache, must-revalidate, max-age=0'
    );
    print JSON::PP->new->utf8(1)->encode($payload);
}
exit 0;
