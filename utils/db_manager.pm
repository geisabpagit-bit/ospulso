package utils::db_manager;

use strict;
use warnings;
use utf8;
eval { require cPanelUserConfig; cPanelUserConfig->import; };
use Fcntl qw(:flock);
use Digest::SHA qw(sha256_hex);
use Exporter 'import';

our @EXPORT_OK = qw(
    obtener_usuarios
    autenticar_usuario
    guardar_registro
    leer_tabla
    actualizar_archivo
    obtener_nuevo_id
    eliminar_registro
    verificar_estado_negocio
    crear_nuevo_negocio
);

use FindBin;
use File::Spec;
use File::Basename qw(basename);

# Rutas Absolutas Basadas en FindBin (Protocolo 11.1)
my $USUARIOS_FILE = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');

use constant MIN_CAMPOS_USUARIO => 6;

# -------------------------------------------------------------------
# LECTURA GENÉRICA DE TABLA
# -------------------------------------------------------------------
sub leer_tabla {
    my ($archivo, $separador) = @_;
    $separador //= '\|'; # Por defecto (pacientes, citas usan '|')
    $separador = '!' if $archivo =~ /usuarios\.dat/ || $archivo =~ /tokens\.dat/;
    
    my @registros;
    return \@registros unless -e $archivo;

    open my $fh, '<:encoding(UTF-8)', $archivo or return \@registros;
    flock($fh, LOCK_SH) or warn "No se pudo bloquear (LOCK_SH) el archivo $archivo: $!";
    my $header = <$fh>; # Asumimos línea 1 como cabecera estricta
    
    while (my $linea = <$fh>) {
        chomp $linea;
        next if $linea =~ /^\s*$/;
        next if $linea =~ /^\s*#/; 
        
        my @campos = split /$separador/, $linea, -1;
        push @registros, \@campos;
    }
    close $fh;
    return \@registros;
}

# -------------------------------------------------------------------
# ESCRITURA GENÉRICA (SEGURO CON FLOCK)
# -------------------------------------------------------------------
sub guardar_registro {
    my ($archivo, $linea_string) = @_;
    open my $fh, '>>:encoding(UTF-8)', $archivo or die "No se pudo abrir $archivo para escribir: $!";
    flock($fh, LOCK_EX) or die "No se pudo bloquear el archivo $archivo: $!";
    print $fh "$linea_string\n";
    close $fh; 
    return 1;
}

sub actualizar_archivo {
    my ($archivo, $cabecera, $registros_str_array, $forzar_vaciado) = @_;
    
    # Blindaje de integridad estructural: Prevenir vaciado accidental de tablas críticas
    my $nombre_base = File::Basename::basename($archivo);
    my %tablas_protegidas = (
        'usuarios.dat'        => 1,
        'negocios.dat'        => 1,
        'negocios_config.dat' => 1,
        'perfiles.dat'        => 1,
    );
    
    if ($tablas_protegidas{$nombre_base} && (!$registros_str_array || scalar(@$registros_str_array) == 0) && !$forzar_vaciado) {
        if (-e $archivo && -s $archivo > 120) {
            die "BLOQUEO DE SEGURIDAD DB_MANAGER: Intento de vaciar tabla crítica '$nombre_base' con 0 registros abortado.\n";
        }
    }

    open my $fh, '>:encoding(UTF-8)', $archivo or die "No se pudo abrir $archivo para reescribir: $!";
    flock($fh, LOCK_EX) or die "No se pudo bloquear el archivo $archivo: $!";
    print $fh "$cabecera\n" if defined $cabecera && $cabecera ne '';
    if ($registros_str_array) {
        foreach my $linea (@$registros_str_array) {
            print $fh "$linea\n";
        }
    }
    close $fh;
    return 1;
}

# -------------------------------------------------------------------
# CONTADOR AUTO-INCREMENTABLE SEGURO (CON FLOCK)
# -------------------------------------------------------------------
sub obtener_nuevo_id {
    my ($archivo) = @_;
    my $id = 1;
    open my $fh, '+<:encoding(UTF-8)', $archivo or do {
        # Si no existe, crearlo
        open my $fh_new, '>:encoding(UTF-8)', $archivo or die "No se pudo crear contador $archivo";
        print $fh_new "1\n";
        close $fh_new;
        return 1;
    };
    flock($fh, LOCK_EX) or die "No se pudo bloquear contador $archivo: $!";
    my $linea = <$fh>;
    chomp $linea if defined $linea;
    $id = $linea + 1 if defined $linea && $linea =~ /^\d+$/;
    
    seek($fh, 0, 0); # rebobinar
    truncate($fh, 0);
    print $fh "$id\n";
    close $fh;
    return $id;
}

# -------------------------------------------------------------------
# ELIMINAR REGISTRO POR ID (COLUMNA 0)
# -------------------------------------------------------------------
sub eliminar_registro {
    my ($archivo, $id_eliminar, $separador, $cabecera) = @_;
    $separador //= '\|';
    $cabecera //= '';

    open my $fh_in, '<:encoding(UTF-8)', $archivo or return 0;
    flock($fh_in, 1); # LOCK_SH = 1
    my @lineas = <$fh_in>;
    close $fh_in;

    my @nuevas;
    my $primera = 1;
    foreach my $linea (@lineas) {
        if ($primera && $cabecera ne '') {
            push @nuevas, $linea; # Mantener cabecera
            $primera = 0;
            next;
        }
        $primera = 0;
        my @campos = split /$separador/, $linea, -1;
        # Asumiendo que el ID siempre está en la primera columna
        chomp(my $col_id = $campos[0] // '');
        if ($col_id ne $id_eliminar) {
            push @nuevas, $linea;
        }
    }

    open my $fh_out, '>:encoding(UTF-8)', $archivo or return 0;
    flock($fh_out, 2); # LOCK_EX = 2
    print $fh_out @nuevas;
    close $fh_out;
    return 1;
}

# -------------------------------------------------------------------
# AUTENTICACIÓN (Migrado con soporte Multi-Tenant Empresa > Sucursal)
# Formato: id!nombre!correo!clave!activo!rol!extra
# extra = id_empresa:id_sucursal
# -------------------------------------------------------------------
sub autenticar_usuario {
    my ($correo_ingresado, $clave_ingresada) = @_;
    my $registros = leer_tabla($USUARIOS_FILE, '!');
    
    my $hash_ingresado = sha256_hex($clave_ingresada);

    foreach my $campos (@$registros) {
        next unless @$campos >= MIN_CAMPOS_USUARIO;
        
        my $correo = lc($campos->[2] // '');
        my $clave  = $campos->[3];
        
        if ($correo eq lc($correo_ingresado)) {
            if ($clave eq $hash_ingresado) {
                my $estado_activo = $campos->[4];
                if ($estado_activo == 1) {
                    
                    # Parsear futuro Multi-Tenant desde campo "extra"
                    my $extra = $campos->[6] // '';
                    my ($id_empresa, $id_sucursal) = split /:/, $extra;
                    $id_empresa //= ''; 
                    $id_sucursal //= '';
                    
                    my $rol_raw = $campos->[5] // 'Invitado';
                    my @roles_lista = split /,/, $rol_raw;
                    my $rol_activo = $roles_lista[0] // 'Invitado';
                    my $roles_disponibles_str = join(',', @roles_lista);

                    my $id_espe    = $campos->[7] // '0';
                    my $id_subespe = $campos->[8] // '0';
                    my $cedula     = $campos->[9] // '';

                    # Si el rol es Administrador Organizacion con especialidad activa, habilitar multirrol
                    if ($rol_raw =~ /Administrador/ && $id_espe ne '0' && $id_espe ne '' && $roles_disponibles_str !~ /Medico/) {
                        $roles_disponibles_str .= ',Medico';
                    }
                    
                    my %data = (
                        id                => $campos->[0],
                        nombre            => $campos->[1],
                        correo            => $campos->[2],
                        rol               => $rol_activo,
                        roles_disponibles => $roles_disponibles_str,
                        id_empresa        => $id_empresa,
                        id_sucursal       => $id_sucursal,
                        id_espe           => $id_espe,
                        id_subespe        => $id_subespe,
                        cedula            => $cedula
                    );
                    return (1, "OK", \%data);
                } else {
                    return (0, "PENDIENTE", undef);
                }
            }
            last; # Contraseña incorrecta
        }
    }
    return (0, "Acceso Denegado", undef);
}

# -------------------------------------------------------------------
# VERIFICACIÓN DE ESTADO DE NEGOCIO (Automatización de Suscripción)
# Gate 5D (Quirúrgico):
#   1. Cabecera canónica completa de 22 columnas (preserva CLUES/CP/Geo).
#   2. Bypass inmutable para producción satélite (#0, #723800, #965257):
#      lectura pura, jamás auto-desactiva ni reescribe dat/negocios.dat.
#   3. Fail-open respetando EXCEPCION_NO_BLOQUEAR y días de gracia del CRM.
#   4. Solo reescribe dat/negocios.dat si realmente cambió Activo (1 -> 0).
# -------------------------------------------------------------------
sub verificar_estado_negocio {
    my ($id_negocio) = @_;
    my $NEGOCIOS_FILE = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
    my $registros = leer_tabla($NEGOCIOS_FILE, '\|');

    use Time::Local;
    my ($sec,$min,$hour,$mday,$mon,$year) = localtime();
    my $hoy_str = sprintf("%04d-%02d-%02d", $year + 1900, $mon + 1, $mday);

    my $resultado = { activo => 0, tipo => 'Matriz', inicio => '', fin => '', expired => 0 };
    my $found       = 0;
    my $hubo_cambio = 0;
    my @nuevas_lineas;
    my $header = "ID|NOMBRE_NEGOCIO|ID_MATRIZ|Activo|inicio_suscripcion|fin_suscripcion|domicilio|telefono|contacto_email|logo_url|rfc|razon_social|id_tienda|id_vendedor|codigo_postal|entidad|municipio|colonia|clues|extension|latitud|longitud";

    # Candado inmutable de producción satélite (#0, #723800, #965257)
    my $id_norm = defined($id_negocio) ? "$id_negocio" : '';
    $id_norm =~ s/^\s+|\s+$//g;
    my $es_satelite_protegido = ($id_norm eq '0' || $id_norm eq '723800' || $id_norm eq '965257') ? 1 : 0;
    if (!$es_satelite_protegido && $id_norm ne '') {
        eval {
            require utils::crm_saas_core;
            $es_satelite_protegido = 1 if utils::crm_saas_core::es_tenant_protegido_satelite($id_norm);
        };
    }

    foreach my $campos (@$registros) {
        if (($campos->[0] // '') eq $id_norm) {
            $found = 1;
            $resultado->{tipo}   = (($campos->[2] // '0') eq '0') ? 'Matriz' : 'Sucursal';
            $resultado->{inicio} = $campos->[4] // '';
            $resultado->{fin}    = $campos->[5] // '';
            $resultado->{activo} = $campos->[3];

            # Bypass total para tenants en Modo Satélite Blindado: lectura pura sin mutar negocios.dat
            if (!$es_satelite_protegido && $resultado->{fin} && $hoy_str gt $resultado->{fin}) {
                # Verificar fail-open si el CRM protege al tenant con gracia vigente o Excepción No-Bloqueo
                my $protegido_por_crm = 0;
                eval {
                    require utils::crm_saas_core;
                    my $subs = utils::crm_saas_core::leer_crm_tabla_hashes('crm_suscripciones.dat');
                    my $cfg  = utils::crm_saas_core::obtener_config_crm();
                    for my $s (@$subs) {
                        next unless ($s->{ID_ORG_SAAS} // '') eq $id_norm;
                        next if ($s->{ESTADO_ADMIN} // '') =~ /^(Cancelada|Finalizada|Suspendida)$/;
                        if (($s->{EXCEPCION_NO_BLOQUEAR} // '0') eq '1') {
                            $protegido_por_crm = 1;
                            last;
                        }
                        my $calc = utils::crm_saas_core::calcular_estado_suscripcion($s, $hoy_str, $cfg);
                        if (($calc->{estado_efectivo} // '') =~ /^(Activa|Por vencer|En gracia)$/) {
                            $protegido_por_crm = 1;
                            last;
                        }
                    }
                };

                if (!$protegido_por_crm) {
                    $resultado->{expired} = 1;
                    if (($campos->[3] // 0) == 1) {
                        $campos->[3] = 0; # Desactivar en el archivo
                        $resultado->{activo} = 0;
                        $hubo_cambio = 1;
                    }
                } else {
                    $resultado->{protegido_crm} = 1;
                }
            }
        }
        push @nuevas_lineas, join('|', @$campos);
    }

    if ($found && $hubo_cambio) {
        # Reescribir solo cuando realmente cambió Activo (1 -> 0), preservando cabecera de 22 columnas
        actualizar_archivo($NEGOCIOS_FILE, $header, \@nuevas_lineas);
    }

    return $resultado;
}

# -------------------------------------------------------------------
# CREAR NUEVO NEGOCIO MULTI-TENANT
# -------------------------------------------------------------------
sub crear_nuevo_negocio {
    my ($nombre_negocio, $correo_contacto, $tipo_unidad) = @_;
    my $NEGOCIOS_FILE = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
    
    my $registros = leer_tabla($NEGOCIOS_FILE, '\|');
    my $max_id = 0;
    foreach my $r (@$registros) {
        $max_id = $r->[0] if $r->[0] > $max_id;
    }
    my $nuevo_id = $max_id + 1;
    
    my ($sec,$min,$hour,$mday,$mon,$year) = localtime();
    my $hoy_str = sprintf("%04d-%02d-%02d", $year + 1900, $mon + 1, $mday);
    
    # 30 días de trial
    my $fin_time = time() + (30 * 24 * 60 * 60);
    my ($fsec,$fmin,$fhour,$fmday,$fmon,$fyear) = localtime($fin_time);
    my $fin_str = sprintf("%04d-%02d-%02d", $fyear + 1900, $fmon + 1, $fmday);
    
    # Construir línea. razonsocial = $tipo_unidad temporalmente
    my @campos = (
        $nuevo_id,         # 0 ID
        $nombre_negocio,   # 1 NOMBRE_NEGOCIO
        0,                 # 2 ID_MATRIZ
        1,                 # 3 Activo
        $hoy_str,          # 4 inicio
        $fin_str,          # 5 fin
        "",                # 6 domicilio
        "",                # 7 telefono
        $correo_contacto,  # 8 contacto_email
        "",                # 9 logo_url
        "",                # 10 rfc
        $tipo_unidad,      # 11 razon_social
        "",                # 12 id_tienda
        "",                # 13 id_vendedor
        "",                # 14 codigo_postal
        "",                # 15 entidad
        "",                # 16 municipio
        "",                # 17 colonia
        "",                # 18 clues
        "",                # 19 extension
        "",                # 20 latitud
        ""                 # 21 longitud
    );
    
    my $linea = join('|', @campos);
    guardar_registro($NEGOCIOS_FILE, $linea);
    
    return $nuevo_id;
}

1;
