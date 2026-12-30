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
    reescribir_crm_tabla
    obtener_config_crm
    guardar_config_crm
    obtener_badge_estado_crm
    registrar_auditoria_crm
    es_tenant_protegido_satelite
    listar_tenants_protegidos_satelite
    leer_organizaciones_saas_readonly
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

my $action   = lc(_p('action', 'get_config'));
my $perm_req = ($action =~ /^(save_config|clear_dry_runs)$/) ? 'U' : 'R';

my ($ok_rbac, $msg_rbac) = validar_acceso_crm($sd, 'crm_config', $perm_req);
unless ($ok_rbac) {
    _json_out({ status => 'error', code => 403, message => $msg_rbac });
}

asegurar_repositorio_crm();

my $usuario    = $sd->{usuario} // 'Usuario';
my $role       = $sd->{role} // '';
my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';
my $is_global  = ($role eq 'Administrador Global') ? 1 : 0;
my $hoy        = strftime('%Y-%m-%d', localtime);

sub _badge_run {
    my ($est) = @_;
    my $e = uc($est // '');
    return { clase => 'crm-sem-azul',     icono => 'bi-play-circle-fill',          texto => 'Simulado (Dry-Run)' } if $e eq 'SIMULADO';
    return { clase => 'crm-sem-verde',    icono => 'bi-check-circle-fill',         texto => 'Ejecutado' }          if $e eq 'EJECUTADO';
    return { clase => 'crm-sem-amarillo', icono => 'bi-shield-lock-fill',          texto => 'Omitido Satélite' }   if $e eq 'OMITIDO_SATELITE';
    return { clase => 'crm-sem-gris',     icono => 'bi-shield-check',              texto => 'Omitido Excepción' }  if $e eq 'OMITIDO_EXCEPCION';
    return { clase => 'crm-sem-gris',     icono => 'bi-check2-all',                texto => 'Al Corriente' }       if $e eq 'OMITIDO_AL_CORRIENTE';
    return { clase => 'crm-sem-rojo',     icono => 'bi-exclamation-octagon-fill',  texto => 'Error' }              if $e eq 'ERROR';
    return obtener_badge_estado_crm($est);
}

# ==============================================================================
# 1. OBTENER CONFIGURACIÓN Y RESUMEN DE BLINDAJE SATÉLITE
# ==============================================================================
if ($action eq 'get_config') {
    my $cfg = obtener_config_crm();

    # Defaults canónicos para llaves nuevas de Gate 5B
    my %vals = (
        UMBRAL_POR_VENCER     => $cfg->{UMBRAL_POR_VENCER}     // '15',
        DIAS_GRACIA_DEFAULT   => $cfg->{DIAS_GRACIA_DEFAULT}   // '5',
        REGLAS_AVISO_DIAS     => $cfg->{REGLAS_AVISO_DIAS}     // '-15,-7,-3,0,+3,+7,+10',
        CRON_DRY_RUN          => defined($cfg->{CRON_DRY_RUN}) ? $cfg->{CRON_DRY_RUN} : '1',
        SYNC_ACCESO_NEGOCIOS  => defined($cfg->{SYNC_ACCESO_NEGOCIOS}) ? ($cfg->{SYNC_ACCESO_NEGOCIOS} eq '1' ? '1' : '0') : '0',
        TENANTS_MODO_SATELITE => $cfg->{TENANTS_MODO_SATELITE} // '723800,965257',
        REPLY_TO_COMERCIAL    => $cfg->{REPLY_TO_COMERCIAL}    // '',
        MAX_ENVIOS_CORRIDA    => $cfg->{MAX_ENVIOS_CORRIDA}    // '25',
        FACTURACION_MODO      => $cfg->{FACTURACION_MODO}      // 'DOCUMENTAL_HARDCODE',
    );

    my $orgs_ro = leer_organizaciones_saas_readonly($id_usuario, 'Administrador Global');
    my @tenants_vista = ();
    foreach my $o (@$orgs_ro) {
        my $oid = $o->{id_org} // '';
        next if $oid eq '';
        push @tenants_vista, {
            id_org       => $oid,
            nombre       => $o->{nombre} // $oid,
            id_matriz    => $o->{id_matriz} // '0',
            clues        => $o->{clues} // '',
            activo       => $o->{activo} // '0',
            fin          => $o->{fecha_fin} // '',
            es_protegido => es_tenant_protegido_satelite($oid) ? 1 : 0,
            es_inmutable => ($oid eq '0' || $oid eq '723800' || $oid eq '965257') ? 1 : 0,
        };
    }

    my $runs = leer_crm_tabla_hashes('crm_automation_runs.dat');
    my ($r_tot, $r_sim, $r_eje, $r_sat, $r_exc, $r_err) = (0) x 6;
    for my $r (@$runs) {
        $r_tot++;
        my $st = uc($r->{ESTADO} // '');
        if    ($st eq 'SIMULADO')          { $r_sim++; }
        elsif ($st eq 'EJECUTADO')         { $r_eje++; }
        elsif ($st eq 'OMITIDO_SATELITE')  { $r_sat++; }
        elsif ($st =~ /^OMITIDO_/)         { $r_exc++; }
        elsif ($st eq 'ERROR')             { $r_err++; }
    }

    _json_out({
        status               => 'success',
        hoy                  => $hoy,
        is_global            => $is_global,
        config               => \%vals,
        tenants_protegidos   => listar_tenants_protegidos_satelite(),
        tenants_inmutables   => ['0', '723800', '965257'],
        organizaciones       => \@tenants_vista,
        run_stats            => {
            total             => $r_tot,
            simulados         => $r_sim,
            ejecutados        => $r_eje,
            omitidos_satelite => $r_sat,
            omitidos_otros    => $r_exc,
            errores           => $r_err,
        },
    });
}

# ==============================================================================
# 2. GUARDAR CONFIGURACIÓN (EXCLUSIVO ADMINISTRADOR GLOBAL)
# ==============================================================================
if ($action eq 'save_config') {
    _json_out({ status => 'error', code => 403, message => 'Solo Administrador Global puede modificar la configuración del CRM.' })
        unless $is_global;

    my $umbral_pv  = int(_p('UMBRAL_POR_VENCER', '15'));
    my $gracia_def = int(_p('DIAS_GRACIA_DEFAULT', '5'));
    my $reglas_raw = _p('REGLAS_AVISO_DIAS', '-15,-7,-3,0,+3,+7,+10');
    my $dry_run    = _p('CRON_DRY_RUN', '1') eq '0' ? '0' : '1';
    my $sync_neg   = _p('SYNC_ACCESO_NEGOCIOS', '0') eq '1' ? '1' : '0';
    my $sat_raw    = _p('TENANTS_MODO_SATELITE', '723800,965257');
    my $reply_to   = lc(_p('REPLY_TO_COMERCIAL', ''));
    my $max_env    = int(_p('MAX_ENVIOS_CORRIDA', '25'));

    _json_out({ status => 'error', message => 'Umbral Por Vencer debe estar entre 1 y 90 días.' })
        if $umbral_pv < 1 || $umbral_pv > 90;
    _json_out({ status => 'error', message => 'Días de gracia default debe estar entre 0 y 60.' })
        if $gracia_def < 0 || $gracia_def > 60;
    _json_out({ status => 'error', message => 'Tope de envíos por corrida debe estar entre 1 y 500.' })
        if $max_env < 1 || $max_env > 500;
    if ($reply_to ne '' && $reply_to !~ /^[^\s\@,;<>]+\@[^\s\@,;<>]+\.[^\s\@,;<>]{2,}$/) {
        _json_out({ status => 'error', message => 'El correo Reply-To comercial no tiene formato válido.' });
    }

    # Normalizar lista de días de aviso (ej: -15,-7,-3,0,+3,+7,+10)
    my @reglas_ok = ();
    my %seen_r    = ();
    for my $tok (split /[,;\s]+/, $reglas_raw) {
        next if $tok eq '';
        _json_out({ status => 'error', message => "Regla de días inválida: '$tok'. Use enteros como -15,-7,-3,0,+3,+7,+10." })
            unless $tok =~ /^[+-]?\d{1,3}$/;
        my $n = int($tok);
        next if $seen_r{$n}++;
        push @reglas_ok, ($n > 0 ? "+$n" : "$n");
    }
    _json_out({ status => 'error', message => 'Debe capturar al menos una regla de días de aviso.' }) unless @reglas_ok;
    @reglas_ok = sort { int($a) <=> int($b) } @reglas_ok;
    my $reglas_norm = join(',', @reglas_ok);

    # Normalizar lista satélite asegurando SIEMPRE presencia de #723800 y #965257
    my %sat_set = ('723800' => 1, '965257' => 1);
    for my $tid (split /[,;\s]+/, $sat_raw) {
        $tid =~ s/[^A-Za-z0-9_-]//g;
        $sat_set{$tid} = 1 if $tid ne '' && $tid ne '0';
    }
    my $sat_norm = join(',', sort keys %sat_set);

    guardar_config_crm('UMBRAL_POR_VENCER',     "$umbral_pv",   'Umbral de días para clasificar suscripción como Por vencer', $usuario);
    guardar_config_crm('DIAS_GRACIA_DEFAULT',   "$gracia_def",  'Tolerancia autorizada predeterminada tras vencimiento (días)', $usuario);
    guardar_config_crm('REGLAS_AVISO_DIAS',     $reglas_norm,   'Disparadores de aviso relativos a vencimiento', $usuario);
    guardar_config_crm('CRON_DRY_RUN',          $dry_run,       '1=Simulación segura Dry-Run, 0=Ejecución activa sobre no-satélite', $usuario);
    guardar_config_crm('SYNC_ACCESO_NEGOCIOS',  $sync_neg,      '0=Shadow Mode, 1=Sync controlado Gate 5D (solo tenants no-satélite)', $usuario);
    guardar_config_crm('TENANTS_MODO_SATELITE', $sat_norm,      'Tenants protegidos en Modo Satélite (723800 y 965257 inmutables)', $usuario);
    guardar_config_crm('REPLY_TO_COMERCIAL',    $reply_to,      'Correo Reply-To comercial para envíos CRM', $usuario);
    guardar_config_crm('MAX_ENVIOS_CORRIDA',    "$max_env",     'Tope máximo de envíos por ejecución de cron', $usuario);

    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CONFIGURACION',
        id_entidad => 'CRM_CONFIG', accion => 'UPDATE_CONFIG', motivo => 'Actualización de parámetros y blindaje satélite CRM',
        detalle => {
            umbral_por_vencer => $umbral_pv, dias_gracia => $gracia_def,
            reglas => $reglas_norm, cron_dry_run => $dry_run,
            satelites => $sat_norm, max_envios => $max_env
        }
    );

    _json_out({
        status  => 'success',
        message => 'Configuración CRM guardada correctamente. Blindaje satélite (#723800, #965257) verificado.'
    });
}

# ==============================================================================
# 3. LIMPIAR SIMULACIONES DRY-RUN (SOLO PARA RE-PRUEBAS QA — EXCLUSIVO GLOBAL)
# ==============================================================================
if ($action eq 'clear_dry_runs') {
    _json_out({ status => 'error', code => 403, message => 'Solo Administrador Global puede limpiar corridas de simulación.' })
        unless $is_global;

    my $rows = leer_crm_tabla('crm_automation_runs.dat');
    my @kept = ();
    my $del  = 0;
    for my $r (@$rows) {
        if (uc($r->[5] // '') eq 'DRY_RUN') {
            $del++;
        } else {
            push @kept, $r;
        }
    }
    reescribir_crm_tabla('crm_automation_runs.dat', \@kept) if $del > 0;
    registrar_auditoria_crm(
        usuario => $usuario, rol => $role, entidad => 'CRON',
        id_entidad => 'DRY_RUN', accion => 'CLEAR_DRY_RUNS', motivo => 'Limpieza de simulaciones Dry-Run para QA',
        detalle => { eliminadas => $del }
    );
    _json_out({ status => 'success', eliminadas => $del, message => "Se limpiaron $del registro(s) de simulación Dry-Run (corridas LIVE intactas)." });
}

# ==============================================================================
# 4. LISTADO SERVER-SIDE DE BITÁCORA CRON (crm_automation_runs.dat)
# ==============================================================================
if ($action eq 'list_runs') {
    my $runs = leer_crm_tabla_hashes('crm_automation_runs.dat');
    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
    my %sub_map = map { ($_->{ID_SUSCRIPCION} // '') => $_ } @$subs;
    my %cli_map = map { ($_->{ID_CLIENTE}     // '') => $_ } @$clis;

    my $f_estado = uc(_p('estado', 'ALL'));
    my $search   = lc(_p('search[value]', _p('q', '')));

    my ($cnt_all, $cnt_sim, $cnt_eje, $cnt_sat, $cnt_exc, $cnt_err) = (0) x 6;
    my @out = ();

    for my $r (reverse @$runs) {
        my $st = uc($r->{ESTADO} // '');
        $cnt_all++;
        if    ($st eq 'SIMULADO')          { $cnt_sim++; }
        elsif ($st eq 'EJECUTADO')         { $cnt_eje++; }
        elsif ($st eq 'OMITIDO_SATELITE')  { $cnt_sat++; }
        elsif ($st =~ /^OMITIDO_/)         { $cnt_exc++; }
        elsif ($st eq 'ERROR')             { $cnt_err++; }

        next if $f_estado ne 'ALL' && $st ne $f_estado;

        my $sid = $r->{ID_SUSCRIPCION} // '';
        my $sub = $sub_map{$sid};
        my $cid = $sub ? ($sub->{ID_CLIENTE} // '') : '';
        my $cli = $cid ne '' ? $cli_map{$cid} : undef;

        my $item = {
            %$r,
            ID_CLIENTE     => $cid,
            CLIENTE_NOMBRE => ($cli ? $cli->{NOMBRE_COMERCIAL} : ($cid || '—')),
            BADGE          => _badge_run($st),
        };

        if ($search ne '') {
            my $hay = lc(join(' ',
                $item->{ID_RUN}, $item->{CLAVE_IDEMPOTENTE}, $item->{ID_SUSCRIPCION},
                $item->{CLIENTE_NOMBRE}, $item->{EVENTO}, $item->{MODO}, $item->{ESTADO}, $item->{DETALLE}
            ));
            next if index($hay, $search) == -1;
        }
        push @out, $item;
    }

    my $filtered = scalar(@out);
    my $draw     = int(_p('draw', 0));
    my $start    = int(_p('start', 0));
    my $length   = int(_p('length', 10));

    my @page = @out;
    if ($draw > 0 && $length > 0) {
        my $end = $start + $length - 1;
        $end = $#out if $end > $#out;
        @page = ($start <= $#out) ? @out[$start .. $end] : ();
    }

    _json_out({
        status          => 'success',
        draw            => $draw,
        recordsTotal    => $cnt_all,
        recordsFiltered => $filtered,
        counters        => { all => $cnt_all, simulados => $cnt_sim, ejecutados => $cnt_eje, satelite => $cnt_sat, omitidos => $cnt_exc, errores => $cnt_err },
        data            => \@page,
    });
}

_json_out({ status => 'error', message => "Acción no soportada: $action" });
