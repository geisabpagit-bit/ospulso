package utils::tenant_vault;

use strict;
use warnings;
use utf8;
use Fcntl qw(:flock);
use File::Spec;
use File::Path qw(make_path);
use File::Copy qw(move);
use Exporter 'import';

use utils::pacientes_repo qw(
    resolver_dat_dir
    resolver_id_raiz_tenant
    buscar_tenants_por_correo
    resolver_tenant_por_id_paciente
);

our @EXPORT_OK = qw(
    %TABLAS_CLINICAS_HEADERS
    asegurar_tablas_clinicas_tenant
    resolver_tabla_tenant
    resolver_tabla_por_paciente
    listar_rutas_tabla_todas_bovedas
    leer_tabla_tenant
    leer_tabla_todos_tenants
    leer_tabla_por_orgs
    leer_tabla_para_sesion
);

our %TABLAS_CLINICAS_HEADERS = (
    'citas.dat'              => 'id_cita|id_medico|id_paciente|fecha|hora_ini|hora_fin|motivo|notas|estado|event_id|color|prioridad|sucursal|consultorio|id_negocio|elaborado_por',
    'rentas_espacios.dat'    => 'id_renta|id_arrendatario|nombre_arrendatario|telefono_arrendatario|correo_arrendatario|fecha|hora_ini|hora_fin|sucursal|espacio|tipo_espacio|motivo|notas|estado|monto_renta|pagado|folio_recibo|id_negocio|elaborado_por',
    'consultas_clinicas.dat' => 'id_consulta|id_paciente|id_cita|id_medico|timestamp|payload_json',
    'consulta_draft.dat'     => 'id_draft|id_paciente|id_cita|id_medico|current_step|payload_json|timestamp',
    'recetas.dat'            => 'id_receta|id_consulta|id_paciente|id_medico|fecha|folio|diagnostico|payload_json',
    'consentimientos.dat'    => 'id_consentimiento|id_consulta|id_paciente|id_medico|fecha|procedimiento|payload_json',
    'tratamientos.dat'       => 'ID_TRATAMIENTO|ID_PACIENTE|ID_COT|ESTADO|FECHA_INICIO|FECHA_FIN|ID_MEDICO|TOTAL|ID_CITA',
    'odontogramas.dat'       => 'ID_PACIENTE|TIPO|FECHA|NOTAS|DATOS_FDI',
    'estudios.dat'           => 'id_estudio|id_paciente|fecha|modalidad|descripcion|ruta|size',
    'archivos_pacientes.dat' => 'id_archivo|id_paciente|id_empresa|categoria|nombre_original|nombre_fisico|mime_type|tamano_bytes|descripcion|subido_por|id_medico|fecha_subida|activo',
    'quirofano.dat'          => 'ID_CIRUGIA|ID_ORG|ID_PACIENTE|ID_MEDICO|FECHA_PROGRAMADA|HORA_PROGRAMADA|ESTADO|SALA_QUIROFANO|PROCEDIMIENTO|ID_ANESTESIOLOGO|NOTAS|TIPO_CIRUGIA|ID_RENTA_ESPACIO|FOLIO_EXPEDIENTE',
    'historial_correos.dat'  => 'TIMESTAMP|ID_PACIENTE|FECHA_CORREO|ASUNTO|TIPO|ADJUNTO',
);

sub _init_file_if_missing {
    my ($path, $header) = @_;
    return if -e $path && !-z $path;
    my ($vol, $dirs) = File::Spec->splitpath($path);
    my $dir = File::Spec->catpath($vol, $dirs, '');
    make_path($dir) if $dir && !-d $dir;
    if (open(my $fh, '>:encoding(UTF-8)', $path)) {
        flock($fh, LOCK_EX);
        print $fh "$header\n" if defined $header && $header ne '';
        close($fh);
    }
}

sub asegurar_tablas_clinicas_tenant {
    my ($id_empresa, $dat_dir) = @_;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $id_raiz = resolver_id_raiz_tenant($id_empresa, $dat_dir);
    my $t_dir   = File::Spec->catdir($dat_dir, 'tenants', $id_raiz);
    make_path($t_dir) unless -d $t_dir;

    for my $tbl (sort keys %TABLAS_CLINICAS_HEADERS) {
        my $fp = File::Spec->catfile($t_dir, $tbl);
        _init_file_if_missing($fp, $TABLAS_CLINICAS_HEADERS{$tbl});
    }
    return $t_dir;
}

# Devuelve la ruta física de $tabla dentro de dat/tenants/<ID_RAIZ>/$tabla
# con fallback automático a dat/$tabla si aún no existe en la bóveda.
sub resolver_tabla_tenant {
    my ($id_empresa, $tabla, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $id_raiz = resolver_id_raiz_tenant($id_empresa, $dat_dir);
    my $t_dir   = File::Spec->catdir($dat_dir, 'tenants', $id_raiz);
    my $t_path  = File::Spec->catfile($t_dir, $tabla);

    if (-e $t_path) {
        return $t_path;
    }
    if ($opts{force_tenant} || ($opts{auto_create} && -d $t_dir)) {
        _init_file_if_missing($t_path, $TABLAS_CLINICAS_HEADERS{$tabla} // '');
        return $t_path;
    }
    return File::Spec->catfile($dat_dir, $tabla);
}

# Resuelve ruta de $tabla priorizando id_empresa si es válido, o vía ID_PACIENTE en índice portal
sub resolver_tabla_por_paciente {
    my ($id_paciente, $id_empresa_hint, $tabla, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $org_k = (defined $id_empresa_hint && $id_empresa_hint ne '' && $id_empresa_hint ne '0' && $id_empresa_hint ne 'X')
        ? $id_empresa_hint
        : resolver_tenant_por_id_paciente($id_paciente, $dat_dir);
    return resolver_tabla_tenant($org_k || '0', $tabla, %opts, dat_dir => $dat_dir);
}

# Lista todas las rutas existentes de $tabla en dat/tenants/*/$tabla (con fallback a dat/$tabla)
sub listar_rutas_tabla_todas_bovedas {
    my ($tabla, %opts) = @_;
    my $dat_dir      = resolver_dat_dir($opts{dat_dir});
    my $tenants_root = File::Spec->catdir($dat_dir, 'tenants');
    my @paths        = ();

    if (-d $tenants_root && opendir(my $dh, $tenants_root)) {
        for my $entry (sort readdir($dh)) {
            next if $entry =~ /^\./;
            my $fp = File::Spec->catfile($tenants_root, $entry, $tabla);
            push @paths, $fp if -e $fp;
        }
        closedir($dh);
    }

    if (!@paths) {
        my $leg = File::Spec->catfile($dat_dir, $tabla);
        push @paths, $leg if -e $leg;
    }
    return \@paths;
}

sub _leer_archivo_filas {
    my ($path, $sep) = @_;
    $sep //= '\|';
    my @rows = ();
    return \@rows unless defined $path && -e $path;

    open(my $fh, '<:encoding(UTF-8)', $path) or return \@rows;
    flock($fh, LOCK_SH);
    my $header = <$fh>; # omitir cabecera línea 1
    while (my $ln = <$fh>) {
        $ln =~ s/\r?\n$//;
        next if $ln =~ /^\s*$/ || $ln =~ /^\s*#/;
        my @cols = split /$sep/, $ln, -1;
        push @rows, \@cols;
    }
    close($fh);
    return \@rows;
}

sub leer_tabla_tenant {
    my ($id_empresa, $tabla, %opts) = @_;
    my $path = resolver_tabla_tenant($id_empresa, $tabla, %opts);
    return _leer_archivo_filas($path, $opts{sep} // '\|');
}

sub leer_tabla_todos_tenants {
    my ($tabla, %opts) = @_;
    my $paths = listar_rutas_tabla_todas_bovedas($tabla, %opts);
    my $sep   = $opts{sep} // '\|';
    my @all   = ();
    for my $fp (@$paths) {
        my $rows = _leer_archivo_filas($fp, $sep);
        push @all, @$rows if @$rows;
    }
    return \@all;
}

sub leer_tabla_por_orgs {
    my ($orgs_ref, $tabla, %opts) = @_;
    my $sep     = $opts{sep} // '\|';
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my %seen_p  = ();
    my @all     = ();
    for my $org (@{ $orgs_ref || [] }) {
        my $fp = resolver_tabla_tenant($org, $tabla, dat_dir => $dat_dir);
        next if $seen_p{$fp}++;
        my $rows = _leer_archivo_filas($fp, $sep);
        push @all, @$rows if @$rows;
    }
    return \@all;
}

sub leer_tabla_para_sesion {
    my ($sd, $tabla, %opts) = @_;
    my $role   = (ref $sd eq 'HASH') ? ($sd->{role} // '') : '';
    my $id_emp = (ref $sd eq 'HASH') ? ($sd->{id_empresa} // '0') : ($sd // '0');
    my $dat_dir = resolver_dat_dir($opts{dat_dir});

    if ($role eq 'Administrador Global') {
        return leer_tabla_todos_tenants($tabla, %opts, dat_dir => $dat_dir);
    }
    if ($role eq 'Paciente') {
        my $uid = (ref $sd eq 'HASH') ? lc($sd->{uid} // '') : '';
        my $matches = buscar_tenants_por_correo($uid, $dat_dir);
        if (@$matches) {
            my @orgs = map { $_->{id_org} } @$matches;
            return leer_tabla_por_orgs(\@orgs, $tabla, %opts, dat_dir => $dat_dir);
        }
        return leer_tabla_todos_tenants($tabla, %opts, dat_dir => $dat_dir);
    }
    return leer_tabla_tenant($id_emp, $tabla, %opts, dat_dir => $dat_dir);
}

1;
