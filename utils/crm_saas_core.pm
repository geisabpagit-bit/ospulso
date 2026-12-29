package utils::crm_saas_core;

use strict;
use warnings;
use utf8;
use Fcntl qw(:flock);
use File::Spec;
use File::Basename qw(dirname);
use File::Path qw(make_path);
use Cwd qw(abs_path);
use Time::Local qw(timelocal);
use POSIX qw(strftime);
use JSON::PP qw(encode_json decode_json);
use Exporter 'import';

our @EXPORT_OK = qw(
    resolver_crm_dat_dir
    resolver_crm_tabla
    obtener_esquema_crm
    asegurar_repositorio_crm
    limpiar_campo_dat
    leer_crm_tabla
    leer_crm_tabla_hashes
    guardar_crm_fila
    reescribir_crm_tabla
    siguiente_folio_crm
    obtener_config_crm
    guardar_config_crm
    calcular_estado_suscripcion
    normalizar_mrr
    registrar_auditoria_crm
    validar_acceso_crm
    obtener_badge_estado_crm
    obtener_resumen_alertas_crm
    leer_organizaciones_saas_readonly
    leer_config_organizacion_readonly
    obtener_cliente_unificado
    estado_repositorio_crm
    es_tenant_protegido_satelite
    listar_tenants_protegidos_satelite
);

# ==============================================================================
# OSpulso CRM SaaS — Núcleo de Persistencia Aislada (/dat/crm/), Reglas y Auditoría
# ==============================================================================
# Invariantes:
#   1. Toda tabla operativa del nuevo CRM vive exclusivamente en dat/crm/.
#   2. Jamás escribe en dat/negocios.dat, dat/estado_cuenta.dat ni tablas clínicas.
#   3. Todas las operaciones de escritura utilizan bloqueo flock(LOCK_EX).
#   4. Los estados 'Por vencer' y 'En gracia' se calculan dinámicamente.
# ==============================================================================

my %ESQUEMA_TABLAS = (
    'crm_clientes.dat'            => [qw(ID_CLIENTE TIPO_CLIENTE NOMBRE_COMERCIAL RAZON_SOCIAL RFC CONTACTO_PRINCIPAL CORREO TELEFONO ESTADO_COMERCIAL ID_EJECUTIVO ID_ORG_SAAS ORIGEN FECHA_REGISTRO FECHA_ACTUALIZACION NOTAS)],
    'crm_clientes_perfil.dat'     => [qw(ID_CLIENTE CP_ORG ENTIDAD_ORG MUNICIPIO_ORG COLONIA_ORG CLUES_ORG DIR_ORG EXT_ORG NATURALEZA_JURIDICA TIPO_ORGANIZACION REPORTA_INSTITUCION INSTITUCIONES PACIENTES_ESTADO PORTAL_PACIENTE MANEJA_HOSPITALIZACION CAPACIDADES ID_ESPE_ADMIN ID_SUBESPE_ADMIN CEDULA_ADMIN CLAVE_ADMIN_HASH)],
    'crm_contactos.dat'           => [qw(ID_CONTACTO ID_CLIENTE NOMBRE CARGO CORREO TELEFONO WHATSAPP ES_PRINCIPAL ACTIVO FECHA_ALTA)],
    'crm_productos.dat'           => [qw(ID_PRODUCTO CODIGO NOMBRE DESCRIPCION TIPO_PRODUCTO ACTIVO FECHA_ALTA)],
    'crm_planes.dat'              => [qw(ID_PLAN ID_PRODUCTO CODIGO NOMBRE PERIODICIDAD PRECIO_BASE MONEDA DIAS_GRACIA_DEFAULT CAPACIDADES_PRESET VIGENCIA_DESDE VIGENCIA_HASTA ACTIVO FECHA_ALTA)],
    'crm_suscripciones.dat'       => [qw(ID_SUSCRIPCION ID_CLIENTE ID_ORG_SAAS ID_PRODUCTO ID_PLAN PRECIO_CONTRATADO DESCUENTO_PCT PERIODICIDAD FECHA_INICIO FECHA_FIN POLITICA_RENOVACION DIAS_GRACIA ESTADO_ADMIN ESTADO_ACCESO EXCEPCION_NO_BLOQUEAR MOTIVO_ESTADO ID_EJECUTIVO FECHA_CREACION FECHA_ACTUALIZACION)],
    'crm_cargos.dat'              => [qw(ID_CARGO ID_CLIENTE ID_SUSCRIPCION CONCEPTO TIPO_CARGO FECHA_EMISION FECHA_LIMITE IMPORTE PAGADO SALDO ESTADO REFERENCIA_PERIODO USUARIO_CREA FECHA_CREACION)],
    'crm_pagos.dat'               => [qw(ID_PAGO ID_CLIENTE FECHA_PAGO IMPORTE_TOTAL IMPORTE_APLICADO SALDO_FAVOR METODO_PAGO REFERENCIA ESTADO NOTAS USUARIO_REGISTRA FECHA_REGISTRO)],
    'crm_aplicaciones_pago.dat'   => [qw(ID_APLICACION ID_PAGO ID_CARGO IMPORTE_APLICADO FECHA_APLICACION USUARIO)],
    'crm_comprobantes.dat'        => [qw(ID_COMPROBANTE TIPO_DOC FOLIO ID_CLIENTE ID_PAGO ID_CARGO UUID_FISCAL ESTATUS_FISCAL IMPORTE ARCHIVO_PDF ARCHIVO_XML NOTAS FECHA_EMISION USUARIO)],
    'crm_plantillas.dat'          => [qw(ID_PLANTILLA CLAVE NOMBRE DISPARADOR ASUNTO CUERPO_HTML ACTIVA FECHA_ACTUALIZACION)],
    'crm_comunicaciones_log.dat'  => [qw(ID_LOG ID_CLIENTE ID_SUSCRIPCION CLAVE_PLANTILLA DESTINATARIO ASUNTO CANAL ESTADO_ENVIO PROVEEDOR_ID ERROR_DETALLE USUARIO_PROCESO FECHA_HORA)],
    'crm_tickets.dat'             => [qw(ID_TICKET ID_CLIENTE ID_SUSCRIPCION CATEGORIA PRIORIDAD RESPONSABLE ESTADO ASUNTO DESCRIPCION FECHA_APERTURA FECHA_CIERRE ULTIMA_ACTUALIZACION)],
    'crm_ticket_seguimientos.dat' => [qw(ID_SEG ID_TICKET TIPO MENSAJE USUARIO FECHA_HORA)],
    'crm_auditoria.dat'           => [qw(ID_AUDIT FECHA_HORA USUARIO ROL ENTIDAD ID_ENTIDAD ACCION MOTIVO DETALLE_JSON)],
    'crm_config.dat'              => [qw(CLAVE VALOR DESCRIPCION ACTUALIZADO_POR FECHA_ACTUALIZACION)],
    'crm_access_log.dat'          => [qw(ID_ACCESO ID_SUSCRIPCION ID_CLIENTE ID_ORG_SAAS OPERACION MOTIVO ESTADO_EJECUCION RESULTADO_TECNICO USUARIO FECHA_SOLICITUD FECHA_CONFIRMACION)],
    'crm_automation_runs.dat'     => [qw(ID_RUN CLAVE_IDEMPOTENTE ID_SUSCRIPCION EVENTO PERIODO MODO ESTADO DETALLE FECHA_HORA)],
);

my @CONFIG_DEFAULT = (
    ['DIAS_AVISO_1',        '15', 'Correo preventivo antes de vencimiento (días)'],
    ['DIAS_AVISO_2',        '7',  'Recordatorio de renovación cercana (días)'],
    ['DIAS_AVISO_3',        '3',  'Segundo aviso antes de vencimiento (días)'],
    ['DIAS_ATRASO_1',       '3',  'Aviso de atraso tras vencimiento (días)'],
    ['DIAS_ATRASO_2',       '7',  'Alerta de posible suspensión por adeudo (días)'],
    ['DIAS_EVAL_BLOQUEO',   '10', 'Días tras vencimiento para evaluar suspensión conforme a política'],
    ['DIAS_GRACIA_DEFAULT', '5',  'Tolerancia autorizada predeterminada tras vencimiento (días)'],
    ['UMBRAL_POR_VENCER',   '15', 'Umbral de días para clasificar suscripción como Por vencer'],
    ['CRON_DRY_RUN',        '1',  '1=Modo simulación segura (sin envíos ni bloqueos reales), 0=Ejecución activa'],
    ['FACTURACION_MODO',    'DOCUMENTAL_HARDCODE', 'Modo fiscal actual sin PAC externo (comprobantes + registro UUID/PDF/XML)'],
);

sub _root_dir {
    my $dir = abs_path(File::Spec->catdir(dirname(__FILE__), '..'));
    return $dir if defined $dir && -d $dir;
    return File::Spec->catdir(dirname(__FILE__), '..');
}

sub resolver_crm_dat_dir {
    return File::Spec->catdir(_root_dir(), 'dat', 'crm');
}

sub resolver_crm_tabla {
    my ($nombre_tabla) = @_;
    $nombre_tabla //= '';
    $nombre_tabla =~ s/[^A-Za-z0-9_\.\-]//g;
    return File::Spec->catfile(resolver_crm_dat_dir(), $nombre_tabla);
}

sub obtener_esquema_crm {
    return \%ESQUEMA_TABLAS;
}

sub _ahora_iso {
    return strftime('%Y-%m-%d %H:%M:%S', localtime());
}

sub _hoy_iso {
    return strftime('%Y-%m-%d', localtime());
}

sub limpiar_campo_dat {
    my ($val) = @_;
    return '' unless defined $val;
    $val =~ s/\r?\n/ /g;
    $val =~ s/\|/ /g;
    $val =~ s/\0//g;
    $val =~ s/^\s+|\s+$//g;
    return $val;
}

# ------------------------------------------------------------------------------
# Auto-bootstrap seguro e idempotente de /dat/crm/ (jamás sobrescribe datos)
# ------------------------------------------------------------------------------
sub asegurar_repositorio_crm {
    my $crm_dir = resolver_crm_dat_dir();
    my $adj_dir = File::Spec->catdir($crm_dir, 'adjuntos');
    make_path($crm_dir) unless -d $crm_dir;
    make_path($adj_dir) unless -d $adj_dir;

    my $hta_file = File::Spec->catfile($crm_dir, '.htaccess');
    if (!-e $hta_file) {
        if (open(my $fh, '>:encoding(UTF-8)', $hta_file)) {
            flock($fh, LOCK_EX);
            print $fh "Options -Indexes\nRequire all denied\n";
            close($fh);
        }
    }

    foreach my $tabla (sort keys %ESQUEMA_TABLAS) {
        my $ruta = File::Spec->catfile($crm_dir, $tabla);
        if (!-e $ruta) {
            my $cabecera = join('|', @{$ESQUEMA_TABLAS{$tabla}});
            if (open(my $fh, '>:encoding(UTF-8)', $ruta)) {
                flock($fh, LOCK_EX);
                print $fh "$cabecera\n";
                close($fh);
            }
        }
    }

    # Sembrar configuración por defecto si crm_config.dat está vacía
    my $cfg_rows = leer_crm_tabla('crm_config.dat');
    if (!@$cfg_rows) {
        my $now = _ahora_iso();
        foreach my $c (@CONFIG_DEFAULT) {
            guardar_crm_fila('crm_config.dat', [$c->[0], $c->[1], $c->[2], 'SYSTEM_BOOTSTRAP', $now]);
        }
    }

    return 1;
}

# ------------------------------------------------------------------------------
# Lectura / Escritura segura con flock en /dat/crm/
# ------------------------------------------------------------------------------
sub leer_crm_tabla {
    my ($nombre_tabla) = @_;
    my $ruta = resolver_crm_tabla($nombre_tabla);
    my @filas = ();
    return \@filas unless -e $ruta;

    open(my $fh, '<:encoding(UTF-8)', $ruta) or return \@filas;
    flock($fh, LOCK_SH);
    my $header = <$fh>; # Saltar cabecera
    while (my $line = <$fh>) {
        chomp($line);
        $line =~ s/\r$//;
        next if $line =~ /^\s*$/ || $line =~ /^\s*#/;
        my @cols = split(/\|/, $line, -1);
        push @filas, \@cols;
    }
    close($fh);
    return \@filas;
}

sub leer_crm_tabla_hashes {
    my ($nombre_tabla) = @_;
    my $cols_def = $ESQUEMA_TABLAS{$nombre_tabla};
    return [] unless $cols_def;

    my $filas = leer_crm_tabla($nombre_tabla);
    my @out = ();
    foreach my $r (@$filas) {
        my %h = ();
        for (my $i = 0; $i < @$cols_def; $i++) {
            $h{$cols_def->[$i]} = defined $r->[$i] ? $r->[$i] : '';
        }
        push @out, \%h;
    }
    return \@out;
}

sub guardar_crm_fila {
    my ($nombre_tabla, $campos_ref) = @_;
    die "Tabla CRM desconocida: $nombre_tabla" unless exists $ESQUEMA_TABLAS{$nombre_tabla};
    asegurar_repositorio_crm() unless -e resolver_crm_tabla($nombre_tabla);

    my $cols_def = $ESQUEMA_TABLAS{$nombre_tabla};
    my @limpios = ();
    for (my $i = 0; $i < @$cols_def; $i++) {
        push @limpios, limpiar_campo_dat($campos_ref->[$i] // '');
    }

    my $ruta = resolver_crm_tabla($nombre_tabla);
    open(my $fh, '>>:encoding(UTF-8)', $ruta) or die "No se pudo abrir $ruta: $!";
    flock($fh, LOCK_EX) or die "No se pudo bloquear $ruta: $!";
    print $fh join('|', @limpios) . "\n";
    close($fh);
    return 1;
}

sub reescribir_crm_tabla {
    my ($nombre_tabla, $filas_ref) = @_;
    die "Tabla CRM desconocida: $nombre_tabla" unless exists $ESQUEMA_TABLAS{$nombre_tabla};
    asegurar_repositorio_crm();

    my $cols_def = $ESQUEMA_TABLAS{$nombre_tabla};
    my $cabecera = join('|', @$cols_def);
    my $ruta     = resolver_crm_tabla($nombre_tabla);

    open(my $fh, '>:encoding(UTF-8)', $ruta) or die "No se pudo reescribir $ruta: $!";
    flock($fh, LOCK_EX) or die "No se pudo bloquear $ruta: $!";
    print $fh "$cabecera\n";
    if ($filas_ref && ref($filas_ref) eq 'ARRAY') {
        foreach my $r (@$filas_ref) {
            my @limpios = ();
            for (my $i = 0; $i < @$cols_def; $i++) {
                push @limpios, limpiar_campo_dat($r->[$i] // '');
            }
            print $fh join('|', @limpios) . "\n";
        }
    }
    close($fh);
    return 1;
}

# ------------------------------------------------------------------------------
# Generador atómico de folios secuenciales en dat/crm/contadores_crm.dat
# ------------------------------------------------------------------------------
sub siguiente_folio_crm {
    my ($prefijo, $pad) = @_;
    $prefijo = uc($prefijo || 'CRM');
    $prefijo =~ s/[^A-Z0-9]//g;
    $pad ||= 4;

    asegurar_repositorio_crm();
    my $ruta_cnt = resolver_crm_tabla('contadores_crm.dat');

    if (!-e $ruta_cnt) {
        open(my $fnew, '>:encoding(UTF-8)', $ruta_cnt) or die "No se pudo crear contadores_crm.dat: $!";
        flock($fnew, LOCK_EX);
        print $fnew "PREFIJO|CONSECUTIVO\n";
        close($fnew);
    }

    open(my $fh, '+<:encoding(UTF-8)', $ruta_cnt) or die "No se pudo abrir contadores_crm.dat: $!";
    flock($fh, LOCK_EX) or die "No se pudo bloquear contadores_crm.dat: $!";

    my %contadores = ();
    my $hdr = <$fh>;
    while (my $ln = <$fh>) {
        chomp($ln);
        $ln =~ s/\r$//;
        next if $ln =~ /^\s*$/;
        my ($k, $v) = split(/\|/, $ln, -1);
        $contadores{$k} = int($v // 0) if defined $k && $k ne '';
    }

    my $next_val = ($contadores{$prefijo} // 0) + 1;
    $contadores{$prefijo} = $next_val;

    seek($fh, 0, 0);
    truncate($fh, 0);
    print $fh "PREFIJO|CONSECUTIVO\n";
    foreach my $k (sort keys %contadores) {
        print $fh "$k|$contadores{$k}\n";
    }
    close($fh);

    return sprintf("%s-%0*d", $prefijo, $pad, $next_val);
}

# ------------------------------------------------------------------------------
# Configuración del Motor CRM SaaS (dat/crm/crm_config.dat)
# ------------------------------------------------------------------------------
sub obtener_config_crm {
    asegurar_repositorio_crm();
    my $rows = leer_crm_tabla_hashes('crm_config.dat');
    my %cfg = ();
    foreach my $r (@$rows) {
        $cfg{$r->{CLAVE}} = $r->{VALOR};
    }
    return \%cfg;
}

sub guardar_config_crm {
    my ($clave, $valor, $descripcion, $usuario) = @_;
    asegurar_repositorio_crm();
    my $rows = leer_crm_tabla('crm_config.dat');
    my $now = _ahora_iso();
    my $found = 0;
    foreach my $r (@$rows) {
        if (($r->[0] // '') eq $clave) {
            $r->[1] = $valor;
            $r->[2] = $descripcion if defined $descripcion && $descripcion ne '';
            $r->[3] = $usuario || 'Sistema';
            $r->[4] = $now;
            $found = 1;
            last;
        }
    }
    if (!$found) {
        push @$rows, [$clave, $valor, ($descripcion // ''), ($usuario || 'Sistema'), $now];
    }
    return reescribir_crm_tabla('crm_config.dat', $rows);
}

# ------------------------------------------------------------------------------
# Lógica de Dominio SaaS: Fechas, Estados Calculados, MRR y Badges Semánticos
# ------------------------------------------------------------------------------
sub _iso_a_epoch {
    my ($iso) = @_;
    return undef unless defined $iso && $iso =~ /^(\d{4})-(\d{2})-(\d{2})/;
    my ($y, $m, $d) = ($1, $2, $3);
    my $ep = eval { timelocal(0, 0, 12, $d, $m - 1, $y - 1900) };
    return $ep;
}

sub obtener_badge_estado_crm {
    my ($estado) = @_;
    my $e = lc($estado // '');
    $e =~ s/^\s+|\s+$//g;

    # Normalización de etiquetas técnicas snake_case -> texto legible en español
    my %etiquetas_legibles = (
        'habilitado'             => 'Habilitado',
        'bloqueado'              => 'Bloqueado',
        'pendiente'              => 'Pendiente',
        'pendiente_bloqueo'      => 'Bloqueo solicitado',
        'pendiente_reactivacion' => 'Reactivación solicitada',
        'en_proceso'             => 'En proceso',
        'solicitada'             => 'Solicitada',
        'confirmada'             => 'Confirmada',
        'error'                  => 'Error técnico',
    );
    my $lbl = $etiquetas_legibles{$e} // ($estado || '');

    # Mapa semántico oficial de la especificación (Color nunca es el único indicador: siempre ícono + texto)
    return { clase => 'crm-sem-gris',     icono => 'bi-archive-fill',              texto => 'Eliminado (Soft)' }
        if $e eq 'eliminado';

    return { clase => 'crm-sem-verde',    icono => 'bi-check-circle-fill',         texto => $lbl || 'Activo' }
        if $e =~ /^(activa|activo|pagado|confirmada|habilitado|resuelto|cerrado|entregado)$/;

    return { clase => 'crm-sem-azul',     icono => 'bi-info-circle-fill',          texto => $lbl || 'En proceso' }
        if $e =~ /^(prospecto|en proceso|en_proceso|solicitada|enviado|aceptado|abierto|parcial|pendiente_reactivacion)$/;

    return { clase => 'crm-sem-amarillo', icono => 'bi-clock-history',             texto => $lbl || 'Por vencer' }
        if $e =~ /^(por vencer|proximo|aviso)$/;

    return { clase => 'crm-sem-naranja',  icono => 'bi-exclamation-triangle-fill', texto => $lbl || 'Pendiente' }
        if $e =~ /^(pendiente|en gracia|pendiente_bloqueo)$/;

    return { clase => 'crm-sem-rojo',     icono => 'bi-x-octagon-fill',            texto => $lbl || 'Vencida' }
        if $e =~ /^(vencida|vencido|suspendida|suspendido|bloqueado|error|rechazado|alta|critica)$/;

    return { clase => 'crm-sem-gris',     icono => 'bi-dash-circle-fill',          texto => $lbl || 'Finalizada' };
}

sub calcular_estado_suscripcion {
    my ($sub, $fecha_ref, $cfg) = @_;
    $cfg ||= obtener_config_crm();
    $fecha_ref ||= _hoy_iso();

    my $estado_persistido = $sub->{ESTADO_ADMIN} // 'Pendiente';
    my $umbral_por_vencer = int($cfg->{UMBRAL_POR_VENCER} // 15);
    my $dias_gracia       = defined($sub->{DIAS_GRACIA}) && $sub->{DIAS_GRACIA} ne ''
        ? int($sub->{DIAS_GRACIA})
        : int($cfg->{DIAS_GRACIA_DEFAULT} // 5);

    my $ep_hoy = _iso_a_epoch($fecha_ref);
    my $ep_fin = _iso_a_epoch($sub->{FECHA_FIN} // '');
    my $dias_restantes = (defined $ep_hoy && defined $ep_fin)
        ? int(sprintf('%.0f', ($ep_fin - $ep_hoy) / 86400))
        : undef;

    my $estado_efectivo = $estado_persistido;

    # Estados terminales o administrativos explícitos no se sobrescriben
    if ($estado_persistido eq 'Activa' && defined $dias_restantes) {
        if ($dias_restantes < 0) {
            my $dias_vencidos = abs($dias_restantes);
            if ($dias_gracia > 0 && $dias_vencidos <= $dias_gracia) {
                $estado_efectivo = 'En gracia';
            } else {
                $estado_efectivo = 'Vencida';
            }
        } elsif ($dias_restantes <= $umbral_por_vencer) {
            $estado_efectivo = 'Por vencer';
        }
    }

    my $badge = obtener_badge_estado_crm($estado_efectivo);
    return {
        estado_persistido => $estado_persistido,
        estado_efectivo   => $estado_efectivo,
        es_calculado      => ($estado_efectivo ne $estado_persistido) ? 1 : 0,
        dias_restantes    => $dias_restantes,
        dias_gracia       => $dias_gracia,
        badge             => $badge,
    };
}

sub normalizar_mrr {
    my ($precio, $periodicidad, $descuento_pct) = @_;
    my $p = ($precio // 0) + 0;
    my $d = ($descuento_pct // 0) + 0;
    $d = 0 if $d < 0;
    $d = 100 if $d > 100;

    my $neto = $p * (1 - ($d / 100));
    my $per  = lc($periodicidad // 'mensual');
    my $divisor = 1;
    if    ($per =~ /anual/)      { $divisor = 12; }
    elsif ($per =~ /semestral/)  { $divisor = 6;  }
    elsif ($per =~ /trimestral/) { $divisor = 3;  }
    elsif ($per =~ /bimestral/)  { $divisor = 2;  }

    return sprintf('%.2f', $neto / $divisor) + 0;
}

# ------------------------------------------------------------------------------
# Auditoría Inmutable (dat/crm/crm_auditoria.dat)
# ------------------------------------------------------------------------------
sub registrar_auditoria_crm {
    my (%args) = @_;
    asegurar_repositorio_crm();
    my $id_audit = siguiente_folio_crm('AUD', 6);
    my $detalle_str = '';
    if (ref($args{detalle}) eq 'HASH' || ref($args{detalle}) eq 'ARRAY') {
        $detalle_str = eval { encode_json($args{detalle}) } // '';
    } else {
        $detalle_str = $args{detalle} // '';
    }

    guardar_crm_fila('crm_auditoria.dat', [
        $id_audit,
        _ahora_iso(),
        $args{usuario}    // 'Sistema',
        $args{rol}        // '',
        $args{entidad}    // '',
        $args{id_entidad} // '',
        $args{accion}     // '',
        $args{motivo}     // '',
        $detalle_str,
    ]);
    return $id_audit;
}

# ------------------------------------------------------------------------------
# Guardia RBAC Híbrida CRM SaaS (Ejecutivo Ventas + Administrador Global)
# ------------------------------------------------------------------------------
sub validar_acceso_crm {
    my ($sd, $modulo, $accion) = @_;
    $modulo ||= 'crm_ventas';
    $accion ||= 'R';

    return (0, 'Sesión inválida o expirada.') unless $sd && $sd->{session_ok};

    my $role       = $sd->{role} // '';
    my $id_empresa = $sd->{id_empresa} // 0;
    my $id_usuario = $sd->{id_registro} // $sd->{id_medico} // '';

    unless ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') {
        return (0, 'Esta sección del CRM SaaS es exclusiva para Fuerza de Ventas y Administración Global.');
    }

    require File::Spec->catfile(_root_dir(), 'utils', 'permisos_utils.pl');
    my $ok = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, $modulo, $accion, $id_usuario);
    return (0, "No cuenta con permiso '$accion' en el módulo '$modulo'.") unless $ok;

    return (1, 'OK');
}

# ------------------------------------------------------------------------------
# Lectura SOLO-LECTURA de dat/negocios.dat (Blindado — jamás escribe)
# ------------------------------------------------------------------------------
sub leer_organizaciones_saas_readonly {
    my ($id_ejecutivo, $role) = @_;
    my $ruta = File::Spec->catfile(_root_dir(), 'dat', 'negocios.dat');
    my @orgs = ();
    return \@orgs unless -e $ruta;

    open(my $fh, '<:encoding(UTF-8)', $ruta) or return \@orgs;
    flock($fh, LOCK_SH);
    my $hdr = <$fh>;
    while (my $ln = <$fh>) {
        chomp($ln);
        $ln =~ s/\r$//;
        next if $ln =~ /^\s*$/;
        my @r = split(/\|/, $ln, -1);
        next if @r < 14;
        next unless ($r[2] // '') eq '0'; # Solo organizaciones matriz
        if (($role // '') ne 'Administrador Global') {
            next unless defined $id_ejecutivo && ($r[13] // '') eq $id_ejecutivo;
        }
        push @orgs, {
            id_org       => $r[0]  // '',
            nombre       => $r[1]  // '',
            activo       => $r[3]  // '0',
            fecha_inicio => $r[4]  // '',
            fecha_fin    => $r[5]  // '',
            domicilio    => $r[6]  // '',
            telefono     => $r[7]  // '',
            correo       => $r[8]  // '',
            rfc          => $r[10] // '',
            razon_social => $r[11] // '',
            id_vendedor  => $r[13] // '',
            cp           => $r[14] // '',
            entidad      => $r[15] // '',
            municipio    => $r[16] // '',
            colonia      => $r[17] // '',
            clues        => $r[18] // '',
            extension    => $r[19] // '0',
        };
    }
    close($fh);
    return \@orgs;
}

# Lectura SOLO-LECTURA de dat/negocios_config.dat para hidratar perfil técnico SaaS
sub leer_config_organizacion_readonly {
    my ($id_org) = @_;
    my %cfg = (
        tipo_organizacion      => 'Clínica',
        naturaleza_juridica    => 'Privado',
        reporta_institucion    => 'No',
        pacientes_estado       => '0',
        portal_paciente        => '1',
        maneja_hospitalizacion => '0',
        id_espe_admin          => '0',
        instituciones          => [],
        capacidades            => [],
    );
    return \%cfg unless defined $id_org && $id_org ne '';

    my $ruta = File::Spec->catfile(_root_dir(), 'dat', 'negocios_config.dat');
    return \%cfg unless -e $ruta;

    open(my $fh, '<:encoding(UTF-8)', $ruta) or return \%cfg;
    flock($fh, LOCK_SH);
    my $hdr = <$fh>;
    while (my $ln = <$fh>) {
        chomp($ln);
        $ln =~ s/\r$//;
        next if $ln =~ /^\s*$/ || $ln =~ /^\s*#/;
        my ($biz, $k, $v) = split(/\|/, $ln, -1);
        next unless defined $biz && $biz eq $id_org;
        $v //= '';
        if    ($k eq 'TIPO_ORGANIZACION')      { $cfg{tipo_organizacion}      = $v; }
        elsif ($k eq 'NATURALEZA_JURIDICA')    { $cfg{naturaleza_juridica}    = $v; }
        elsif ($k eq 'REPORTE_INSTITUCION')    { $cfg{reporta_institucion}    = $v; }
        elsif ($k eq 'PACIENTES_ESTADO')       { $cfg{pacientes_estado}       = $v; }
        elsif ($k eq 'PORTAL_PACIENTE')        { $cfg{portal_paciente}        = $v; }
        elsif ($k eq 'MANEJA_HOSPITALIZACION') { $cfg{maneja_hospitalizacion} = $v; }
        elsif ($k eq 'ESPECIALIDAD_PRINCIPAL') { $cfg{id_espe_admin}          = $v; }
        elsif ($k eq 'INSTITUCION' && $v ne '' && lc($v) ne 'no aplica') { push @{$cfg{instituciones}}, $v; }
        elsif ($k eq 'CAPACIDAD'   && $v ne '')                          { push @{$cfg{capacidades}},   $v; }
    }
    close($fh);
    return \%cfg;
}

# Abstracción unificada 1:1 (crm_clientes.dat + crm_clientes_perfil.dat) preparada para futura unificación física
sub obtener_cliente_unificado {
    my ($id_cliente) = @_;
    return undef unless defined $id_cliente && $id_cliente ne '';
    asegurar_repositorio_crm();
    my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli) = grep { ($_->{ID_CLIENTE} // '') eq $id_cliente } @$clis;
    return undef unless $cli;

    my $perfiles = leer_crm_tabla_hashes('crm_clientes_perfil.dat');
    my ($perf)   = grep { ($_->{ID_CLIENTE} // '') eq $id_cliente } @$perfiles;
    $perf ||= {};

    my @insts = grep { $_ ne '' } split(/;/, $perf->{INSTITUCIONES} // '');
    my @caps  = grep { $_ ne '' } split(/;/, $perf->{CAPACIDADES}   // '');

    return {
        %$cli,
        perfil => {
            cp_org                 => $perf->{CP_ORG}                 // '',
            entidad_org            => $perf->{ENTIDAD_ORG}            // '',
            municipio_org          => $perf->{MUNICIPIO_ORG}          // '',
            colonia_org            => $perf->{COLONIA_ORG}            // '',
            clues_org              => $perf->{CLUES_ORG}              // '',
            dir_org                => $perf->{DIR_ORG}                // '',
            ext_org                => $perf->{EXT_ORG}                // '0',
            naturaleza_juridica    => $perf->{NATURALEZA_JURIDICA}    || 'Privado',
            tipo_organizacion      => $perf->{TIPO_ORGANIZACION}      || $cli->{TIPO_CLIENTE} || 'Clínica',
            reporta_institucion    => $perf->{REPORTA_INSTITUCION}    || 'No',
            instituciones          => \@insts,
            pacientes_estado       => $perf->{PACIENTES_ESTADO}       // '0',
            portal_paciente        => (defined $perf->{PORTAL_PACIENTE} && $perf->{PORTAL_PACIENTE} ne '') ? $perf->{PORTAL_PACIENTE} : '1',
            maneja_hospitalizacion => $perf->{MANEJA_HOSPITALIZACION} // '0',
            capacidades            => \@caps,
            id_espe_admin          => $perf->{ID_ESPE_ADMIN}          // '100',
            id_subespe_admin       => $perf->{ID_SUBESPE_ADMIN}       // '0',
            cedula_admin           => $perf->{CEDULA_ADMIN}           // '',
            tiene_clave_admin      => (($perf->{CLAVE_ADMIN_HASH} // '') ne '' ? 1 : 0),
        }
    };
}

# ------------------------------------------------------------------------------
# Resumen rápido de alertas y salud del repositorio /dat/crm/
# ------------------------------------------------------------------------------
sub obtener_resumen_alertas_crm {
    my ($id_usuario, $role) = @_;
    asegurar_repositorio_crm();
    my $cfg  = obtener_config_crm();
    my $hoy  = _hoy_iso();
    my $subs = leer_crm_tabla_hashes('crm_suscripciones.dat');
    my $crgs = leer_crm_tabla_hashes('crm_cargos.dat');
    my $tkts = leer_crm_tabla_hashes('crm_tickets.dat');
    my $logs = leer_crm_tabla_hashes('crm_comunicaciones_log.dat');
    my $accs = leer_crm_tabla_hashes('crm_access_log.dat');

    my %res = (
        por_vencer        => 0,
        vencidas          => 0,
        en_gracia         => 0,
        suspendidas       => 0,
        pagos_atrasados   => 0,
        tickets_abiertos  => 0,
        errores_notif     => 0,
        accesos_pendiente => 0,
        total_alertas     => 0,
    );

    my $is_global = (($role // '') eq 'Administrador Global') ? 1 : 0;

    foreach my $s (@$subs) {
        next if !$is_global && ($s->{ID_EJECUTIVO} // '') ne ($id_usuario // '');
        my $calc = calcular_estado_suscripcion($s, $hoy, $cfg);
        my $est  = $calc->{estado_efectivo};
        $res{por_vencer}++  if $est eq 'Por vencer';
        $res{en_gracia}++   if $est eq 'En gracia';
        $res{vencidas}++    if $est eq 'Vencida';
        $res{suspendidas}++ if $est eq 'Suspendida';
    }

    foreach my $c (@$crgs) {
        my $saldo = ($c->{SALDO} // 0) + 0;
        my $flim  = $c->{FECHA_LIMITE} // '';
        if ($saldo > 0.009 && $flim ne '' && $hoy gt $flim) {
            $res{pagos_atrasados}++;
        }
    }

    foreach my $t (@$tkts) {
        my $est = lc($t->{ESTADO} // '');
        $res{tickets_abiertos}++ if $est ne 'cerrado' && $est ne 'resuelto' && $est ne 'cancelado' && $est ne '';
    }

    foreach my $l (@$logs) {
        my $est = lc($l->{ESTADO_ENVIO} // '');
        $res{errores_notif}++ if $est eq 'error' || $est eq 'rechazado';
    }

    foreach my $a (@$accs) {
        my $est = lc($a->{ESTADO_EJECUCION} // '');
        $res{accesos_pendiente}++ if $est eq 'solicitada' || $est eq 'en_proceso' || $est eq 'error';
    }

    $res{total_alertas} = $res{por_vencer} + $res{vencidas} + $res{pagos_atrasados} + $res{tickets_abiertos} + $res{errores_notif} + $res{accesos_pendiente};
    return \%res;
}

# ------------------------------------------------------------------------------
# Blindaje Híbrido / Satélite de Producción (#723800, sucursal #965257 y matriz 0)
# Garantiza que ningún proceso destructivo (Hard Delete, Cron o Acceso) pueda
# modificar o purgar al tenant productivo en dat/negocios.dat ni su bóveda.
# ------------------------------------------------------------------------------
my %TENANTS_BLINDADOS_INMUTABLES = (
    '0'      => 1,
    '723800' => 1,
    '965257' => 1,
);

sub listar_tenants_protegidos_satelite {
    my %set = %TENANTS_BLINDADOS_INMUTABLES;
    my $cfg = eval { obtener_config_crm() } || {};
    my $raw = $cfg->{TENANTS_MODO_SATELITE} // '';
    for my $id (split /[,;\s]+/, $raw) {
        $id =~ s/[^A-Za-z0-9_-]//g;
        $set{$id} = 1 if $id ne '';
    }
    return [ sort keys %set ];
}

sub es_tenant_protegido_satelite {
    my ($id_org) = @_;
    return 0 unless defined $id_org;
    $id_org =~ s/^\s+|\s+$//g;
    return 0 if $id_org eq '';
    return 1 if $TENANTS_BLINDADOS_INMUTABLES{$id_org};
    my $lista = listar_tenants_protegidos_satelite();
    for my $p (@$lista) {
        return 1 if $p eq $id_org;
    }
    return 0;
}

sub estado_repositorio_crm {
    asegurar_repositorio_crm();
    my $crm_dir = resolver_crm_dat_dir();
    my @detalle = ();
    foreach my $tabla (sort keys %ESQUEMA_TABLAS) {
        my $ruta = File::Spec->catfile($crm_dir, $tabla);
        my $rows = leer_crm_tabla($tabla);
        push @detalle, {
            tabla     => $tabla,
            ruta_rel  => "dat/crm/$tabla",
            columnas  => scalar(@{$ESQUEMA_TABLAS{$tabla}}),
            registros => scalar(@$rows),
            existe    => (-e $ruta ? 1 : 0),
        };
    }
    return {
        directorio   => 'dat/crm/',
        htaccess_ok  => (-e File::Spec->catfile($crm_dir, '.htaccess') ? 1 : 0),
        total_tablas => scalar(@detalle),
        tablas       => \@detalle,
    };
}

1;
