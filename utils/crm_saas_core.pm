package utils::crm_saas_core;

use strict;
use warnings;
use utf8;
use Fcntl qw(:flock);
use File::Spec;
use File::Basename qw(dirname);
use File::Path qw(make_path remove_tree);
use Cwd qw(abs_path);
use Time::Local qw(timelocal);
use POSIX qw(strftime);
use JSON::PP qw(encode_json decode_json);
use Encode qw(encode_utf8);
use MIME::Base64 qw(encode_base64);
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
    resolver_cliente_por_tenant
    contar_tickets_activos_tenant
    obtener_correo_usuario_readonly
    notificar_ticket_crm
    resolver_dir_adjuntos_ticket
    validar_adjuntos_ticket_crm
    persistir_adjuntos_ticket_crm
    guardar_adjuntos_ticket_crm
    listar_adjuntos_ticket_crm
    resolver_archivo_adjunto_ticket
    eliminar_adjuntos_ticket_crm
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
    'crm_tickets.dat'             => [qw(ID_TICKET ID_CLIENTE ID_SUSCRIPCION CATEGORIA PRIORIDAD RESPONSABLE ESTADO ASUNTO DESCRIPCION FECHA_APERTURA FECHA_CIERRE ULTIMA_ACTUALIZACION ORIGEN REPORTADO_POR_ID REPORTADO_POR_NOMBRE REPORTADO_POR_CORREO)],
    'crm_ticket_seguimientos.dat' => [qw(ID_SEG ID_TICKET TIPO MENSAJE USUARIO FECHA_HORA)],
    'crm_ticket_adjuntos.dat'     => [qw(ID_ADJUNTO ID_TICKET ID_SEGUIMIENTO ID_CLIENTE ID_ORG_MATRIZ NOMBRE_ORIGINAL NOMBRE_FISICO MIME_TYPE TAMANO_BYTES ES_INTERNO SUBIDO_POR_ROL SUBIDO_POR_NOMBRE FECHA_SUBIDA)],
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

# ------------------------------------------------------------------------------
# Portal de Soporte Tenant-Scoped: Resolución Tenant -> Cliente CRM (Read-Only)
# y Motor Dual de Notificaciones de Tickets (In-App + Correo MIME::Lite + Log CRM)
# ------------------------------------------------------------------------------
sub obtener_correo_usuario_readonly {
    my ($id_usuario, $usuario_nombre) = @_;
    $id_usuario     //= '';
    $usuario_nombre //= '';
    my $ufile = File::Spec->catfile(_root_dir(), 'dat', 'usuarios.dat');
    return '' unless -e $ufile && open(my $fh, '<:encoding(UTF-8)', $ufile);
    my $correo = '';
    while (my $ln = <$fh>) {
        chomp($ln);
        $ln =~ s/\r$//;
        next if $ln =~ /^#|^\s*$/ || $ln =~ /^id!nombre!/i;
        my @f = split(/!/, $ln, -1);
        next if @f < 6;
        if (($id_usuario ne '' && ($f[0] // '') eq $id_usuario)
            || ($usuario_nombre ne '' && lc($f[1] // '') eq lc($usuario_nombre))) {
            $correo = $f[2] // '';
            last;
        }
    }
    close($fh);
    $correo =~ s/^\s+|\s+$//g;
    return $correo;
}

sub resolver_cliente_por_tenant {
    my ($id_empresa) = @_;
    $id_empresa //= '';
    $id_empresa =~ s/^\s+|\s+$//g;
    return undef if $id_empresa eq '' || $id_empresa eq '0';

    my $nfile = File::Spec->catfile(_root_dir(), 'dat', 'negocios.dat');
    my %orgs  = ();
    if (-e $nfile && open(my $fh, '<:encoding(UTF-8)', $nfile)) {
        while (my $ln = <$fh>) {
            chomp($ln);
            $ln =~ s/\r$//;
            next if $ln =~ /^#|^\s*$/ || $ln =~ /^ID\|/i;
            my @f = split(/\|/, $ln, -1);
            next if @f < 3 || ($f[0] // '') eq '';
            $orgs{$f[0]} = {
                id        => $f[0],
                nombre    => $f[1] // '',
                id_matriz => $f[2] // '0',
                activo    => $f[3] // '1',
                clue      => $f[18] // '',
            };
        }
        close($fh);
    }

    my $org_actual = $orgs{$id_empresa};
    my $id_matriz  = ($org_actual && ($org_actual->{id_matriz} // '') ne '' && $org_actual->{id_matriz} ne '0')
        ? $org_actual->{id_matriz}
        : $id_empresa;
    my $org_matriz = $orgs{$id_matriz} || $org_actual;

    my $clis = leer_crm_tabla_hashes('crm_clientes.dat');
    my ($cli) = grep {
        (($_->{ESTADO_COMERCIAL} // '') ne 'Eliminado')
        && (($_->{ID_ORG_SAAS} // '') eq $id_matriz || ($_->{ID_ORG_SAAS} // '') eq $id_empresa)
    } @$clis;

    my $nombre_org    = ($org_actual && $org_actual->{nombre}) ? $org_actual->{nombre} : ($cli ? $cli->{NOMBRE_COMERCIAL} : "Organización #$id_empresa");
    my $nombre_matriz = ($org_matriz && $org_matriz->{nombre}) ? $org_matriz->{nombre} : $nombre_org;

    return {
        id_org        => $id_empresa,
        id_org_matriz => $id_matriz,
        es_sucursal   => ($id_matriz ne $id_empresa) ? 1 : 0,
        nombre_org    => $nombre_org,
        nombre_matriz => $nombre_matriz,
        id_cliente    => $cli ? $cli->{ID_CLIENTE} : "ORG-$id_matriz",
        vinculado_crm => $cli ? 1 : 0,
        id_ejecutivo  => $cli ? ($cli->{ID_EJECUTIVO} // '') : '',
        correo_cli    => $cli ? ($cli->{CORREO} // '') : '',
        cliente       => $cli,
    };
}

sub contar_tickets_activos_tenant {
    my ($id_empresa, $role, $id_usuario) = @_;
    return 0 unless defined $id_empresa && $id_empresa ne '' && $id_empresa ne '0';
    $role       //= '';
    $id_usuario //= '';
    return 0 if $role eq 'Paciente' || $role eq 'Administrador Global' || $role eq 'Ejecutivo Ventas';

    my $ctx = resolver_cliente_por_tenant($id_empresa);
    return 0 unless $ctx;

    my $id_cli      = $ctx->{id_cliente};
    my $es_admin_org = ($role =~ /Administrador Organizacion/i) ? 1 : 0;
    my $tkts        = leer_crm_tabla_hashes('crm_tickets.dat');
    my $activos     = 0;

    for my $t (@$tkts) {
        next unless ($t->{ID_CLIENTE} // '') eq $id_cli;
        if (!$es_admin_org) {
            next unless ($t->{REPORTADO_POR_ID} // '') ne '' && ($t->{REPORTADO_POR_ID} // '') eq $id_usuario;
        }
        my $est = lc($t->{ESTADO} // '');
        $activos++ if $est ne '' && $est ne 'resuelto' && $est ne 'cerrado' && $est ne 'cancelado';
    }
    return $activos;
}

sub _tkt_clean_hdr {
    my ($s) = @_;
    $s //= '';
    $s =~ s/[\r\n]+/ /g;
    $s =~ s/^\s+|\s+$//g;
    return $s;
}

sub _tkt_esc_html {
    my ($s) = @_;
    $s //= '';
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    return $s;
}

sub _tkt_rfc2047 {
    my ($s) = @_;
    $s = _tkt_clean_hdr($s);
    return $s if $s =~ /^[\x20-\x7E]*$/;
    my $oct = utf8::is_utf8($s) ? encode_utf8($s) : $s;
    my $b64 = encode_base64($oct, '');
    return "=?UTF-8?B?$b64?=";
}

sub _tkt_es_correo {
    my ($m) = @_;
    return (defined $m && $m =~ /^[A-Za-z0-9._%+\-]+\@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$/) ? 1 : 0;
}

sub _tkt_html_wrapper {
    my ($asunto, $subtitulo, $cuerpo_html) = @_;
    my $a_esc = _tkt_esc_html($asunto);
    my $s_esc = _tkt_esc_html($subtitulo);
    return qq{<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><title>$a_esc</title></head>
<body style="margin:0;padding:24px;background:#F8FBFF;font-family:'Plus Jakarta Sans',Arial,sans-serif;color:#102A43;">
  <div style="max-width:620px;margin:0 auto;background:#FFFFFF;border:1px solid #D9E2EC;border-radius:12px;overflow:hidden;">
    <div style="background:#F8FBFF;border-bottom:2px solid #19B7A5;padding:18px 24px;">
      <div style="font-size:18px;font-weight:700;color:#0A2A66;">OSpulso SaaS</div>
      <div style="font-size:12px;color:#486581;">$s_esc</div>
    </div>
    <div style="padding:22px 24px;font-size:14px;line-height:1.6;color:#102A43;">
      $cuerpo_html
    </div>
    <div style="background:#F8FBFF;border-top:1px solid #D9E2EC;padding:12px 24px;font-size:11px;color:#627D98;">
      Notificaci&oacute;n autom&aacute;tica de Mesa de Soporte OSpulso &bull; Registro auditable en CRM SaaS.
    </div>
  </div>
</body></html>};
}

sub _tkt_despachar_correo {
    my ($para, $reply_to, $asunto, $html_full) = @_;
    my $from = 'notificaciones@ospulso.com';
    $para     = _tkt_clean_hdr($para);
    $reply_to = _tkt_clean_hdr($reply_to);
    $asunto   = _tkt_clean_hdr($asunto);

    unless (_tkt_es_correo($para)) {
        return { estado => 'Error', proveedor_id => '', error => "Correo destinatario inválido ($para)" };
    }

    my $has_ml = eval "use MIME::Lite; 1;";
    unless ($has_ml) {
        return { estado => 'Fallback Local', proveedor_id => 'LOCAL_NO_MIMELITE', error => 'MIME::Lite no disponible en entorno local' };
    }

    my $subj_hdr    = _tkt_rfc2047($asunto);
    my $html_octets = utf8::is_utf8($html_full) ? encode_utf8($html_full) : $html_full;
    my %hdrs = (
        From    => $from,
        To      => $para,
        Subject => $subj_hdr,
    );
    $hdrs{'Reply-To'} = $reply_to if _tkt_es_correo($reply_to);

    my $sent_ok = 0;
    eval {
        my $msg = MIME::Lite->new(
            %hdrs,
            Type     => 'text/html; charset=UTF-8',
            Data     => $html_octets,
            Encoding => 'quoted-printable',
        );
        my $ok1 = eval { $msg->send('sendmail', FromSender => $from); 1; };
        if (!$ok1) {
            $msg->send;
        }
        $sent_ok = 1;
    };
    my $err_msg = $@ ? "$@" : '';
    $err_msg =~ s/[\r\n\|]+/ /g;

    if ($sent_ok) {
        return { estado => 'Enviado', proveedor_id => 'SENDMAIL_' . time(), error => '' };
    }

    my $es_win = ($^O =~ /MSWin32/i) ? 1 : 0;
    return {
        estado       => $es_win ? 'Fallback Local' : 'Error',
        proveedor_id => $es_win ? 'LOCAL_WIN_FALLBACK' : '',
        error        => $err_msg || 'Error de transporte sendmail/SMTP',
    };
}

sub notificar_ticket_crm {
    my (%args) = @_;
    asegurar_repositorio_crm();

    my $evento          = lc($args{evento} // 'nuevo_portal');
    my $id_ticket       = $args{id_ticket} // '';
    my $id_cliente      = $args{id_cliente} // '';
    my $id_sub          = $args{id_suscripcion} // '';
    my $nombre_cliente  = $args{nombre_cliente} || $id_cliente;
    my $asunto_tkt      = $args{asunto} // 'Solicitud de soporte';
    my $categoria       = $args{categoria} // 'Consulta general';
    my $prioridad       = $args{prioridad} // 'Media';
    my $estado          = $args{estado} // 'Abierto';
    my $mensaje         = $args{mensaje} // '';
    my $reporta_nombre  = $args{reporta_nombre} // 'Usuario';
    my $reporta_correo  = $args{reporta_correo} // '';
    my $id_ejecutivo    = $args{id_ejecutivo} // '';
    my $usuario_proceso = $args{usuario_proceso} || $reporta_nombre || 'SYSTEM';
    my $ahora           = _ahora_iso();

    my @destinatarios = ();
    my %visto_correo  = ();
    my $add_dest = sub {
        my ($correo, $nombre, $rol_dest) = @_;
        $correo //= '';
        $correo =~ s/^\s+|\s+$//g;
        return unless _tkt_es_correo($correo);
        my $lc_c = lc($correo);
        return if $visto_correo{$lc_c};
        $visto_correo{$lc_c} = 1;
        push @destinatarios, { correo => $correo, nombre => ($nombre || $correo), rol => ($rol_dest || '') };
    };

    if ($evento eq 'nuevo_portal' || $evento eq 'respuesta_cliente') {
        my $ufile = File::Spec->catfile(_root_dir(), 'dat', 'usuarios.dat');
        my @all_ejec = ();
        my $ejec_encontrado = 0;
        if (-e $ufile && open(my $fh, '<:encoding(UTF-8)', $ufile)) {
            while (my $ln = <$fh>) {
                chomp($ln);
                $ln =~ s/\r$//;
                next if $ln =~ /^#|^\s*$/ || $ln =~ /^id!nombre!/i;
                my @f = split(/!/, $ln, -1);
                next if @f < 6;
                my ($uid, $unom, $ucor, $uact, $urol) = ($f[0] // '', $f[1] // '', $f[2] // '', $f[4] // '1', $f[5] // '');
                next if $uact eq '0' || lc($uact) eq 'inactivo';
                if ($urol =~ /Administrador Global/i) {
                    $add_dest->($ucor, $unom, 'Administrador Global');
                }
                if ($urol =~ /Ejecutivo Ventas/i) {
                    push @all_ejec, { id => $uid, nombre => $unom, correo => $ucor };
                    if ($id_ejecutivo ne '' && ($uid eq $id_ejecutivo || lc($unom) eq lc($id_ejecutivo))) {
                        $add_dest->($ucor, $unom, 'Ejecutivo Ventas');
                        $ejec_encontrado = 1;
                    }
                }
            }
            close($fh);
        }
        # Si el cliente no tiene ejecutivo asignado aún, notificar a todos los Ejecutivos de Ventas activos
        if (!$ejec_encontrado) {
            for my $ej (@all_ejec) {
                $add_dest->($ej->{correo}, $ej->{nombre}, 'Ejecutivo Ventas');
            }
        }
    } elsif ($evento eq 'respuesta_soporte') {
        $add_dest->($reporta_correo, $reporta_nombre, 'Solicitante');
        if (!@destinatarios && _tkt_es_correo($args{correo_cliente})) {
            $add_dest->($args{correo_cliente}, $nombre_cliente, 'Cliente');
        }
    }

    my ($clave_tpl, $asunto_mail, $subtitulo, $cuerpo_html, $reply_to);
    my $t_esc   = _tkt_esc_html($id_ticket);
    my $cli_esc = _tkt_esc_html($nombre_cliente);
    my $asu_esc = _tkt_esc_html($asunto_tkt);
    my $cat_esc = _tkt_esc_html($categoria);
    my $pri_esc = _tkt_esc_html($prioridad);
    my $est_esc = _tkt_esc_html($estado);
    my $rep_esc = _tkt_esc_html($reporta_nombre);
    my $rco_esc = _tkt_esc_html($reporta_correo);
    my $msg_esc = _tkt_esc_html($mensaje);
    $msg_esc =~ s/\r?\n/<br>/g;

    if ($evento eq 'nuevo_portal') {
        $clave_tpl   = 'TICKET_NUEVO_PORTAL';
        $asunto_mail = "[OSpulso Soporte] Nuevo Ticket $id_ticket — $nombre_cliente ($prioridad)";
        $subtitulo   = 'Alerta de Nuevo Ticket desde Portal de Organización';
        $reply_to    = $reporta_correo;
        $cuerpo_html = qq{
            <p style="margin-top:0;">Se ha registrado un nuevo ticket de soporte desde el portal del cliente:</p>
            <table style="width:100%;border-collapse:collapse;font-size:13px;margin:12px 0;">
                <tr><td style="padding:6px 8px;background:#F8FBFF;border:1px solid #D9E2EC;width:34%;"><strong>Folio</strong></td><td style="padding:6px 8px;border:1px solid #D9E2EC;">$t_esc</td></tr>
                <tr><td style="padding:6px 8px;background:#F8FBFF;border:1px solid #D9E2EC;"><strong>Organizaci&oacute;n</strong></td><td style="padding:6px 8px;border:1px solid #D9E2EC;">$cli_esc</td></tr>
                <tr><td style="padding:6px 8px;background:#F8FBFF;border:1px solid #D9E2EC;"><strong>Reportado por</strong></td><td style="padding:6px 8px;border:1px solid #D9E2EC;">$rep_esc ($rco_esc)</td></tr>
                <tr><td style="padding:6px 8px;background:#F8FBFF;border:1px solid #D9E2EC;"><strong>Categor&iacute;a / Prioridad</strong></td><td style="padding:6px 8px;border:1px solid #D9E2EC;">$cat_esc &bull; $pri_esc</td></tr>
                <tr><td style="padding:6px 8px;background:#F8FBFF;border:1px solid #D9E2EC;"><strong>Asunto</strong></td><td style="padding:6px 8px;border:1px solid #D9E2EC;">$asu_esc</td></tr>
            </table>
            <div style="padding:12px 14px;background:#F8FBFF;border-left:3px solid #19B7A5;border-radius:6px;margin:12px 0;">$msg_esc</div>
            <p style="font-size:12px;color:#486581;">Ingresa a <strong>Ventas &rarr; Atenci&oacute;n Clientes</strong> en OSpulso para atender y responder este ticket.</p>
        };
    } elsif ($evento eq 'respuesta_cliente') {
        $clave_tpl   = 'TICKET_RESPUESTA_PORTAL';
        $asunto_mail = "[OSpulso Soporte] Respuesta del cliente en $id_ticket — $nombre_cliente";
        $subtitulo   = 'Actualización de Ticket desde Portal de Organización';
        $reply_to    = $reporta_correo;
        $cuerpo_html = qq{
            <p style="margin-top:0;">El usuario <strong>$rep_esc</strong> ($cli_esc) agreg&oacute; una nueva respuesta al ticket <strong>$t_esc</strong> ($asu_esc):</p>
            <div style="padding:12px 14px;background:#F8FBFF;border-left:3px solid #0A2A66;border-radius:6px;margin:12px 0;">$msg_esc</div>
            <p style="font-size:12px;color:#486581;">Estado actual: <strong>$est_esc</strong>. Consulta el hilo completo en <strong>Ventas &rarr; Atenci&oacute;n Clientes</strong>.</p>
        };
    } else {
        $clave_tpl   = 'TICKET_RESPUESTA_SOPORTE';
        $asunto_mail = "[OSpulso Soporte] Respuesta a tu Ticket $id_ticket — $asunto_tkt";
        $subtitulo   = 'Respuesta del Equipo de Soporte OSpulso';
        $reply_to    = 'notificaciones@ospulso.com';
        $cuerpo_html = qq{
            <p style="margin-top:0;">Hola <strong>$rep_esc</strong>,</p>
            <p>Nuestro equipo ha registrado una respuesta en tu ticket <strong>$t_esc</strong> (<em>$asu_esc</em>):</p>
            <div style="padding:12px 14px;background:#F8FBFF;border-left:3px solid #19B7A5;border-radius:6px;margin:12px 0;">$msg_esc</div>
            <p style="font-size:12px;color:#486581;">Estado actual del ticket: <strong>$est_esc</strong>. Puedes responder o consultar el historial completo entrando a <strong>Soporte / Tickets</strong> en tu panel de OSpulso.</p>
        };
    }

    my $html_full = _tkt_html_wrapper($asunto_mail, $subtitulo, $cuerpo_html);
    my @resultados = ();

    for my $d (@destinatarios) {
        my $res_env = _tkt_despachar_correo($d->{correo}, $reply_to, $asunto_mail, $html_full);
        my $id_log  = siguiente_folio_crm('COM', 4);
        guardar_crm_fila('crm_comunicaciones_log.dat', [
            $id_log,
            $id_cliente,
            $id_sub,
            $clave_tpl,
            $d->{correo},
            $asunto_mail,
            'Correo',
            $res_env->{estado},
            $res_env->{proveedor_id},
            $res_env->{error},
            $usuario_proceso,
            $ahora,
        ]);
        push @resultados, {
            id_log  => $id_log,
            correo  => $d->{correo},
            nombre  => $d->{nombre},
            rol     => $d->{rol},
            estado  => $res_env->{estado},
        };
    }

    return {
        total_notificados => scalar(@resultados),
        destinatarios     => \@resultados,
    };
}

# ------------------------------------------------------------------------------
# Adjuntos de Tickets de Soporte (Imágenes JPG/PNG/WEBP y PDF, máx. 3 x 5 MB)
# Almacenamiento físico en dat/tenants/<ID_ORG_MATRIZ>/tickets_adjuntos/<ID_TICKET>/
# ------------------------------------------------------------------------------
my %ADJ_ALLOWED_MIME = (
    jpg  => 'image/jpeg',
    jpeg => 'image/jpeg',
    png  => 'image/png',
    webp => 'image/webp',
    pdf  => 'application/pdf',
);

sub _asegurar_htaccess_privado {
    my ($dir) = @_;
    return unless defined $dir && -d $dir;
    my $hta = File::Spec->catfile($dir, '.htaccess');
    return if -e $hta;
    if (open(my $fh, '>:encoding(UTF-8)', $hta)) {
        print $fh "Order deny,allow\nDeny from all\n<IfModule mod_authz_core.c>\nRequire all denied\n</IfModule>\n";
        close($fh);
    }
}

sub _validar_magic_bytes_adjunto {
    my ($ext, $bytes) = @_;
    return 0 unless defined $bytes && length($bytes) >= 4;
    return (substr($bytes, 0, 5) eq '%PDF-') ? 1 : 0 if $ext eq 'pdf';
    return (length($bytes) >= 8 && substr($bytes, 0, 8) eq "\x89PNG\r\n\x1a\n") ? 1 : 0 if $ext eq 'png';
    return (substr($bytes, 0, 3) eq "\xFF\xD8\xFF") ? 1 : 0 if $ext eq 'jpg' || $ext eq 'jpeg';
    return (length($bytes) >= 12 && substr($bytes, 0, 4) eq 'RIFF' && substr($bytes, 8, 4) eq 'WEBP') ? 1 : 0 if $ext eq 'webp';
    return 0;
}

sub resolver_dir_adjuntos_ticket {
    my ($id_org_matriz, $id_cliente, $id_ticket, $crear) = @_;
    $id_org_matriz //= ''; $id_org_matriz =~ s/[^A-Za-z0-9_-]//g;
    $id_cliente    //= ''; $id_cliente    =~ s/[^A-Za-z0-9_-]//g;
    $id_ticket     //= ''; $id_ticket     =~ s/[^A-Za-z0-9_-]//g;
    return '' if $id_ticket eq '';

    my $dat_dir = File::Spec->catdir(_root_dir(), 'dat');
    my ($base_priv, $target_dir);

    if ($id_org_matriz ne '' && $id_org_matriz ne '0') {
        my $tenants_root = File::Spec->catdir($dat_dir, 'tenants');
        $base_priv       = File::Spec->catdir($tenants_root, $id_org_matriz, 'tickets_adjuntos');
        $target_dir      = File::Spec->catdir($base_priv, $id_ticket);
        if ($crear) {
            make_path($tenants_root) unless -d $tenants_root;
            _asegurar_htaccess_privado($tenants_root);
            make_path($target_dir) unless -d $target_dir;
            _asegurar_htaccess_privado($base_priv);
        }
    } else {
        my $cli_seg = $id_cliente ne '' ? $id_cliente : 'SIN_CLIENTE';
        $base_priv  = File::Spec->catdir(resolver_crm_dat_dir(), 'adjuntos', 'tickets', $cli_seg);
        $target_dir = File::Spec->catdir($base_priv, $id_ticket);
        if ($crear) {
            make_path($target_dir) unless -d $target_dir;
            _asegurar_htaccess_privado(File::Spec->catdir(resolver_crm_dat_dir(), 'adjuntos'));
        }
    }

    return $target_dir;
}

sub validar_adjuntos_ticket_crm {
    my (%args) = @_;
    my $q            = $args{q};
    my $max_archivos = $args{max_archivos} || 3;
    my $max_bytes    = $args{max_bytes}    || (5 * 1024 * 1024);
    my $field_names  = $args{field_names}  || [ 'adjuntos', 'adjuntos[]', 'archivos', 'archivos[]' ];

    return { ok => 1, preparados => [], total => 0 } unless $q;

    my @handles     = ();
    my @nombres_raw = ();
    my %seen_fh     = ();
    for my $fld (@$field_names) {
        my @f_names   = $q->multi_param($fld);
        my @f_handles = $q->upload($fld);
        next unless @f_handles;
        for my $i (0 .. $#f_handles) {
            my $fh = $f_handles[$i];
            next unless defined $fh;
            my $key = "$fh";
            next if $seen_fh{$key};
            $seen_fh{$key} = 1;
            push @handles, $fh;
            push @nombres_raw, (defined $f_names[$i] ? "$f_names[$i]" : 'adjunto');
        }
    }

    return { ok => 1, preparados => [], total => 0 } unless @handles;

    if (scalar(@handles) > $max_archivos) {
        return {
            ok    => 0,
            error => "Solo se permiten hasta $max_archivos archivos por envío (recibidos: " . scalar(@handles) . ").",
        };
    }

    my @preparados = ();
    for my $idx (0 .. $#handles) {
        my $fh_up = $handles[$idx];
        my $orig  = $nombres_raw[$idx] // 'archivo';
        $orig =~ s{^.*[/\\]}{}g;
        $orig =~ s/[\r\n\|<>:"\*\?]+/ /g;
        $orig =~ s/^\s+|\s+$//g;
        $orig ||= 'archivo';

        my ($ext) = ($orig =~ /\.([A-Za-z0-9]+)$/);
        $ext = lc($ext // '');
        unless ($ext ne '' && exists $ADJ_ALLOWED_MIME{$ext}) {
            return {
                ok    => 0,
                error => "Archivo '$orig' no permitido. Solo se aceptan imágenes (JPG, PNG, WEBP) y PDF.",
            };
        }

        my $bytes_data = '';
        my $chunk;
        my $total_len = 0;
        eval { binmode $fh_up, ':raw'; };
        while (my $n = read($fh_up, $chunk, 65536)) {
            $total_len += $n;
            if ($total_len > $max_bytes) {
                my $mb = sprintf('%.0f', $max_bytes / (1024 * 1024));
                return {
                    ok    => 0,
                    error => "El archivo '$orig' excede el tamaño máximo permitido de ${mb} MB.",
                };
            }
            $bytes_data .= $chunk;
        }

        if ($total_len == 0) {
            return { ok => 0, error => "El archivo '$orig' está vacío (0 bytes)." };
        }
        unless (_validar_magic_bytes_adjunto($ext, $bytes_data)) {
            return {
                ok    => 0,
                error => "El contenido binario de '$orig' no corresponde a un archivo $ext válido.",
            };
        }

        push @preparados, {
            orig  => $orig,
            ext   => $ext,
            mime  => $ADJ_ALLOWED_MIME{$ext},
            size  => $total_len,
            bytes => $bytes_data,
        };
    }

    return { ok => 1, preparados => \@preparados, total => scalar(@preparados) };
}

sub persistir_adjuntos_ticket_crm {
    my (%args) = @_;
    asegurar_repositorio_crm();

    my $preparados    = $args{preparados} || [];
    return { ok => 1, guardados => [], total => 0 } unless ref($preparados) eq 'ARRAY' && @$preparados;

    my $id_ticket     = $args{id_ticket} // '';
    my $id_seg        = $args{id_seguimiento} // '';
    my $id_cliente    = $args{id_cliente} // '';
    my $id_org_matriz = $args{id_org_matriz} // '';
    my $es_interno    = $args{es_interno} ? 1 : 0;
    my $subido_rol    = $args{subido_por_rol} // '';
    my $subido_nombre = $args{subido_por_nombre} // 'Usuario';

    my $dest_dir = resolver_dir_adjuntos_ticket($id_org_matriz, $id_cliente, $id_ticket, 1);
    return { ok => 0, error => 'No fue posible resolver el directorio de adjuntos de la organización.' }
        unless $dest_dir ne '' && -d $dest_dir;

    my $ahora     = _ahora_iso();
    my @guardados = ();
    for my $item (@$preparados) {
        my $id_adj  = siguiente_folio_crm('ADJ', 5);
        my $fisico  = "${id_adj}.$item->{ext}";
        my $dest_fp = File::Spec->catfile($dest_dir, $fisico);

        open(my $out, '>:raw', $dest_fp) or return {
            ok    => 0,
            error => "No se pudo escribir el archivo '$item->{orig}' en disco.",
        };
        flock($out, LOCK_EX);
        print $out $item->{bytes};
        flock($out, LOCK_UN);
        close($out);

        guardar_crm_fila('crm_ticket_adjuntos.dat', [
            $id_adj,
            $id_ticket,
            $id_seg,
            $id_cliente,
            $id_org_matriz,
            $item->{orig},
            $fisico,
            $item->{mime},
            $item->{size},
            $es_interno,
            $subido_rol,
            $subido_nombre,
            $ahora,
        ]);

        push @guardados, {
            ID_ADJUNTO      => $id_adj,
            ID_SEGUIMIENTO  => $id_seg,
            NOMBRE_ORIGINAL => $item->{orig},
            MIME_TYPE       => $item->{mime},
            TAMANO_BYTES    => $item->{size},
            ES_INTERNO      => $es_interno,
            FECHA_SUBIDA    => $ahora,
        };
    }

    return { ok => 1, guardados => \@guardados, total => scalar(@guardados) };
}

sub guardar_adjuntos_ticket_crm {
    my (%args) = @_;
    my $val = validar_adjuntos_ticket_crm(%args);
    return $val unless $val->{ok};
    return persistir_adjuntos_ticket_crm(%args, preparados => $val->{preparados});
}

sub listar_adjuntos_ticket_crm {
    my ($id_ticket, $incluir_internos) = @_;
    $id_ticket //= '';
    return [] if $id_ticket eq '';
    my $all = leer_crm_tabla_hashes('crm_ticket_adjuntos.dat');
    my @out = ();
    for my $a (@$all) {
        next unless ($a->{ID_TICKET} // '') eq $id_ticket;
        next if !$incluir_internos && ($a->{ES_INTERNO} // '0') eq '1';
        push @out, $a;
    }
    return \@out;
}

sub resolver_archivo_adjunto_ticket {
    my ($adj) = @_;
    return '' unless $adj && ref($adj) eq 'HASH';
    my $fisico = $adj->{NOMBRE_FISICO} // '';
    $fisico =~ s{[^A-Za-z0-9._\-]}{}g;
    return '' if $fisico eq '' || $fisico =~ /^\./;

    my $dir = resolver_dir_adjuntos_ticket(
        $adj->{ID_ORG_MATRIZ} // '',
        $adj->{ID_CLIENTE}    // '',
        $adj->{ID_TICKET}     // '',
        0
    );
    return '' if $dir eq '';
    my $fp = File::Spec->catfile($dir, $fisico);
    return (-f $fp) ? $fp : '';
}

sub eliminar_adjuntos_ticket_crm {
    my ($id_ticket) = @_;
    $id_ticket //= '';
    $id_ticket =~ s/[^A-Za-z0-9_-]//g;
    return { archivos_eliminados => 0, carpetas_eliminadas => 0 } if $id_ticket eq '';

    my $rows = leer_crm_tabla('crm_ticket_adjuntos.dat');
    my @kept = ();
    my %dirs_a_limpiar = ();
    my $archivos_del   = 0;
    my $carpetas_del   = 0;

    for my $r (@$rows) {
        if (($r->[1] // '') eq $id_ticket) {
            my $id_cli = $r->[3] // '';
            my $id_org = $r->[4] // '';
            my $fisico = $r->[6] // '';
            $fisico =~ s{[^A-Za-z0-9._\-]}{}g;

            my $dir = resolver_dir_adjuntos_ticket($id_org, $id_cli, $id_ticket, 0);
            if ($dir ne '') {
                $dirs_a_limpiar{$dir} = 1;
                if ($fisico ne '') {
                    my $fp = File::Spec->catfile($dir, $fisico);
                    if (-f $fp && unlink($fp)) {
                        $archivos_del++;
                    }
                }
            }
            next;
        }
        push @kept, $r;
    }

    if (scalar(@kept) != scalar(@$rows)) {
        reescribir_crm_tabla('crm_ticket_adjuntos.dat', \@kept);
    }

    # También limpiar carpeta del ticket aunque hubiera quedado vacía o con residuos
    my $dat_root = abs_path(File::Spec->catdir(_root_dir(), 'dat'));
    for my $dir (keys %dirs_a_limpiar) {
        next unless -d $dir;
        my $abs_d = abs_path($dir) // '';
        next unless $dat_root && $abs_d ne '' && index($abs_d, $dat_root) == 0;
        next unless $abs_d =~ m{[/\\](?:tickets_adjuntos|adjuntos[/\\]tickets)[/\\]}i;
        my $removed = remove_tree($abs_d);
        $carpetas_del++ if $removed && !-d $abs_d;
    }

    return {
        archivos_eliminados => $archivos_del,
        carpetas_eliminadas => $carpetas_del,
    };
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
