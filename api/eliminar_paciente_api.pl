#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use JSON::PP;
use Encode qw(decode_utf8 is_utf8);
use Fcntl qw(:flock);
use File::Path qw(remove_tree);
use POSIX qw(strftime);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

use utils::db_manager qw(leer_tabla eliminar_registro actualizar_archivo);
use utils::audit_manager qw(log_audit);
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sync_empleadosmun_utils.pl');

binmode STDOUT, ":utf8";

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');

my $q  = CGI->new;
my $sd = check_session($q);

sub json_reply {
    my ($data) = @_;
    print "Content-Type: application/json; charset=UTF-8\n\n";
    print JSON::PP->new->utf8(0)->encode($data);
    exit;
}

unless ($sd->{session_ok}) {
    json_reply({ ok => 0, msg => 'Sesión expirada. Por favor recarga la página.' });
}

my $role        = $sd->{role} // '';
my $usuario     = $sd->{usuario} // 'Sistema';
my $mi_org      = $sd->{id_empresa} // '0';
my $mi_sucursal = $sd->{id_sucursal} // 0;

# --- GOBERNANZA RBAC ---
if ($role =~ /Administrador Global/i || $role =~ /^Paciente$/i || $role !~ /Administrador|Recepcion|Medico|Asistente|Soporte/i) {
    json_reply({ ok => 0, msg => 'Acceso denegado: tu perfil no tiene permisos para dar de baja o archivar expedientes.' });
}

my $accion = $q->param('accion') // 'inspeccionar';
my $id_pac = $q->param('id') // '';
$id_pac =~ s/^\s+|\s+$//g;

if ($id_pac eq '' || $id_pac =~ /[^a-zA-Z0-9_\-]/) {
    json_reply({ ok => 0, msg => 'Identificador de paciente inválido.' });
}

my $dat_dir        = File::Spec->catfile($FindBin::Bin, '..', 'dat');
my $pacientes_file = File::Spec->catfile($dat_dir, 'pacientes.dat');
my $ant_file       = File::Spec->catfile($dat_dir, 'pacientes_antecedentes.dat');
my $dom_file       = File::Spec->catfile($dat_dir, 'pacientes_domicilio.dat');
my $usuarios_file  = File::Spec->catfile($dat_dir, 'usuarios.dat');
my $contador_file  = File::Spec->catfile($dat_dir, 'contador_pacientes.dat');

sub asegurar_utf8 {
    my ($s) = @_;
    return '' unless defined $s;
    return is_utf8($s) ? $s : eval { decode_utf8($s) } // $s;
}

# --- LOCALIZAR PACIENTE Y VALIDAR AISLAMIENTO MULTI-TENANT ---
my $regs = leer_tabla($pacientes_file, '\|');
my $paciente_row;
my $acceso_permitido = 0;

if (ref $regs eq 'ARRAY') {
    foreach my $r (@$regs) {
        next unless @$r >= 6;
        if (($r->[0] // '') eq $id_pac) {
            $paciente_row = $r;
            my $tenant_pac = $r->[13] // '';
            my ($org_pac, $suc_pac) = split(/:/, $tenant_pac);

            if ($role =~ /Administrador Organizacion|Soporte/i) {
                $acceso_permitido = 1 if (($org_pac && $org_pac eq $mi_org) || !$org_pac);
            } elsif ($role =~ /Medico|Asistente|Recepcion/i) {
                if ($org_pac && $org_pac eq $mi_org) {
                    $acceso_permitido = 1 if (($suc_pac // '') eq $mi_sucursal || !$suc_pac || !$mi_sucursal);
                } elsif (!$org_pac) {
                    $acceso_permitido = 1;
                }
            }
            last;
        }
    }
}

unless ($paciente_row) {
    json_reply({ ok => 0, msg => 'Expediente no localizado en el sistema.' });
}
unless ($acceso_permitido) {
    json_reply({ ok => 0, msg => 'Acceso denegado: este expediente pertenece a otra organización o sucursal.' });
}

my $nombre_pac  = asegurar_utf8($paciente_row->[2] // '');
my $estatus_act = (defined $paciente_row->[14] && uc($paciente_row->[14]) eq 'INACTIVO') ? 'INACTIVO' : 'ACTIVO';

# --- AUDITORÍA PROFUNDA DE ACTIVIDAD CLÍNICA, FINANCIERA Y ARCHIVOS FÍSICOS ---
sub contar_en_tabla {
    my ($filename, $col_idx, $tiene_cabecera, $incluir_prefijo_pac) = @_;
    my $path = File::Spec->catfile($dat_dir, $filename);
    return 0 unless -e $path;
    open my $fh, '<:encoding(UTF-8)', $path or return 0;
    flock($fh, LOCK_SH);
    my $primera = 1;
    my $cnt = 0;
    while (my $line = <$fh>) {
        $line =~ s/\r?\n$//;
        next if $line =~ /^\s*$/;
        if ($primera && $tiene_cabecera) {
            $primera = 0;
            next;
        }
        $primera = 0;
        my @f = split /\|/, $line, -1;
        my $val = $f[$col_idx] // '';
        $val =~ s/^\s+|\s+$//g;
        if ($val eq $id_pac || ($incluir_prefijo_pac && ($val eq "PAC-$id_pac" || $val eq "PAC-TEST-$id_pac"))) {
            $cnt++;
        }
    }
    close $fh;
    return $cnt;
}

sub contar_archivos_dir {
    my ($dir_path) = @_;
    return 0 unless -d $dir_path;
    my $cnt = 0;
    opendir(my $dh, $dir_path) or return 0;
    while (my $entry = readdir($dh)) {
        next if $entry eq '.' || $entry eq '..';
        my $full = File::Spec->catfile($dir_path, $entry);
        if (-d $full) {
            $cnt += contar_archivos_dir($full);
        } else {
            $cnt++;
        }
    }
    closedir($dh);
    return $cnt;
}

sub auditar_actividad_paciente {
    my @checks = (
        { key => 'consultas',       label => 'Consultas clínicas (SOAP)',   cnt => contar_en_tabla('consultas_clinicas.dat',      1, 1, 0) },
        { key => 'borradores',      label => 'Borradores de consulta',      cnt => contar_en_tabla('consulta_draft.dat',          1, 1, 0) },
        { key => 'citas',           label => 'Citas en agenda',             cnt => contar_en_tabla('citas.dat',                   2, 1, 0) },
        { key => 'recetas',         label => 'Recetas médicas',             cnt => contar_en_tabla('recetas.dat',                 2, 1, 0) },
        { key => 'consentimientos', label => 'Consentimientos informados',  cnt => contar_en_tabla('consentimientos.dat',         2, 1, 0) },
        { key => 'tratamientos',    label => 'Tratamientos clínicos',       cnt => contar_en_tabla('tratamientos.dat',            1, 1, 0) },
        { key => 'odontogramas',    label => 'Odontogramas',                cnt => contar_en_tabla('odontogramas.dat',            0, 1, 0) },
        { key => 'quirofano',       label => 'Cirugías / Quirófano',        cnt => contar_en_tabla('quirofano.dat',               2, 1, 0) },
        { key => 'estudios',        label => 'Estudios registrados',        cnt => contar_en_tabla('estudios.dat',                1, 1, 0) },
        { key => 'estado_cuenta',   label => 'Movimientos estado de cuenta',cnt => contar_en_tabla('estado_cuenta.dat',           2, 0, 0) },
        { key => 'cotizaciones',    label => 'Cotizaciones',                cnt => contar_en_tabla('cotizaciones.dat',            1, 1, 0) },
        { key => 'recibos_priv',    label => 'Recibos de caja (privados)',  cnt => contar_en_tabla('folios_recibos_privados.dat', 5, 1, 1) },
        { key => 'recibos_pub',     label => 'Recibos de convenio/estado',  cnt => contar_en_tabla('folios_recibos_publicos.dat', 5, 1, 1) },
    );

    # Archivos físicos PACS y odontograma JSON atómico
    my $rx_dir    = File::Spec->catfile($dat_dir, 'estudiosRX', $id_pac);
    my $rx_files  = contar_archivos_dir($rx_dir);
    push @checks, { key => 'archivos_rx', label => 'Archivos médicos / DICOM (estudiosRX)', cnt => $rx_files };

    my $odo_json  = File::Spec->catfile($dat_dir, 'odontogramas', "paciente_${id_pac}.json");
    push @checks, { key => 'odontograma_json', label => 'Archivo atómico de odontograma', cnt => (-e $odo_json ? 1 : 0) };

    my @detalle = ();
    my $total   = 0;
    for my $c (@checks) {
        if ($c->{cnt} > 0) {
            $total += $c->{cnt};
            push @detalle, { key => $c->{key}, modulo => $c->{label}, cantidad => $c->{cnt} };
        }
    }
    return ($total, \@detalle);
}

sub garantizar_id_quemado {
    my ($id_num) = @_;
    return unless $id_num =~ /^\d+$/;
    my $actual = 0;
    if (-e $contador_file && open(my $fh, '<:encoding(UTF-8)', $contador_file)) {
        my $ln = <$fh>;
        close($fh);
        chomp $ln if defined $ln;
        $actual = int($ln) if defined $ln && $ln =~ /^\d+$/;
    }
    if ($actual < int($id_num)) {
        if (open(my $out, '>:encoding(UTF-8)', $contador_file)) {
            flock($out, LOCK_EX);
            print $out int($id_num) . "\n";
            close($out);
        }
    }
}

sub actualizar_usuario_portal {
    my ($modo) = @_; # 'eliminar' | 'desactivar' | 'activar'
    return unless -e $usuarios_file;
    open my $in, '<:encoding(UTF-8)', $usuarios_file or return;
    flock($in, LOCK_SH);
    my @lines = <$in>;
    close $in;

    my @out_lines = ();
    my $changed   = 0;
    my $primera   = 1;
    foreach my $ln (@lines) {
        if ($primera) {
            push @out_lines, $ln;
            $primera = 0;
            next;
        }
        my $raw = $ln;
        $raw =~ s/\r?\n$//;
        my @f = split /!/, $raw, -1;
        if (@f >= 6 && ($f[0] // '') eq $id_pac && ($f[5] // '') eq 'Paciente') {
            $changed = 1;
            if ($modo eq 'eliminar') {
                next; # Remover cuenta portal exclusiva del paciente purgado
            } elsif ($modo eq 'desactivar') {
                $f[4] = '0';
                push @out_lines, join('!', @f) . "\n";
                next;
            } elsif ($modo eq 'activar') {
                $f[4] = '1';
                push @out_lines, join('!', @f) . "\n";
                next;
            }
        }
        push @out_lines, $ln;
    }

    if ($changed && scalar(@out_lines) > 1) {
        open my $out, '>:encoding(UTF-8)', $usuarios_file or return;
        flock($out, LOCK_EX);
        print $out @out_lines;
        close $out;
    }
}

sub actualizar_estatus_en_pacientes_y_antecedentes {
    my ($nuevo_estatus, $motivo) = @_;
    $motivo //= '';
    $motivo =~ s/\|/ /g;
    $motivo =~ s/\r?\n/ /g;
    my $fecha_actual = strftime("%Y-%m-%d %H:%M:%S", localtime);

    # 1. Actualizar columna 14 en pacientes.dat
    my $todas = leer_tabla($pacientes_file, '\|');
    my @nuevas = ();
    foreach my $r (@$todas) {
        next unless @$r >= 6;
        if (($r->[0] // '') eq $id_pac) {
            my @cols = @$r;
            while (@cols < 14) { push @cols, ''; }
            $cols[14] = $nuevo_estatus;
            push @nuevas, join('|', @cols[0..14]);
        } else {
            push @nuevas, join('|', @$r);
        }
    }
    actualizar_archivo(
        $pacientes_file,
        "ID_PACIENTE|ID_MEDICO|NOMBRE|RFC|CURP|CORREO|FECHA_NAC|SEXO|OCUPACION|ESTADO_CIVIL|NACIONALIDAD|TIPO_SANGRE|TELEFONO|TENANT|ESTATUS",
        \@nuevas
    );

    # 2. Actualizar metadato de archivo en pacientes_antecedentes.dat
    my @ant_lines = ();
    my $found_ant = 0;
    if (-e $ant_file && open(my $afh, '<:encoding(UTF-8)', $ant_file)) {
        flock($afh, LOCK_SH);
        while (my $line = <$afh>) {
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/ || $line =~ /^ID_PACIENTE/i;
            my @av = split /\|/, $line, -1;
            if (@av >= 3 && ($av[0] // '') eq $id_pac) {
                $found_ant = 1;
                my $json_raw = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : $av[2];
                my $obj = eval { JSON::PP->new->decode($json_raw) } || eval { JSON::PP->new->utf8(1)->decode($json_raw) } || {};
                $obj = {} unless ref $obj eq 'HASH';
                $obj->{estatus_expediente} = $nuevo_estatus;
                if ($nuevo_estatus eq 'INACTIVO') {
                    $obj->{fecha_archivo} = $fecha_actual;
                    $obj->{archivado_por} = $usuario;
                    $obj->{motivo_archivo} = $motivo;
                } else {
                    $obj->{fecha_reactivacion} = $fecha_actual;
                    $obj->{reactivado_por}     = $usuario;
                }
                my $json_out = eval { JSON::PP->new->encode($obj) } || '{}';
                $json_out =~ s/\r?\n//g;
                push @ant_lines, "$id_pac|" . ($av[1] // '') . "|$json_out|$fecha_actual";
            } else {
                push @ant_lines, $line;
            }
        }
        close $afh;
    }
    unless ($found_ant) {
        my $obj = {
            estatus_expediente => $nuevo_estatus,
            fecha_archivo      => $fecha_actual,
            archivado_por      => $usuario,
            motivo_archivo     => $motivo,
        };
        my $json_out = eval { JSON::PP->new->encode($obj) } || '{}';
        push @ant_lines, "$id_pac||$json_out|$fecha_actual";
    }
    if (open(my $out_a, '>:encoding(UTF-8)', $ant_file)) {
        flock($out_a, LOCK_EX);
        print $out_a "ID_PACIENTE|TUTOR|ANTECEDENTES_JSON|FECHA_ACTUALIZACION\n";
        print $out_a "$_\n" for @ant_lines;
        close $out_a;
    }
}

# =====================================================================
# ACCIÓN 1: INSPECCIONAR (Determina Nivel 1 físico vs Nivel 2 archivo)
# =====================================================================
if ($accion eq 'inspeccionar') {
    my ($total_act, $detalle) = auditar_actividad_paciente();
    json_reply({
        ok                    => 1,
        id                    => $id_pac,
        nombre                => $nombre_pac,
        estatus               => $estatus_act,
        puede_eliminar_fisico => ($total_act == 0) ? JSON::PP::true : JSON::PP::false,
        total_actividad       => $total_act,
        detalle_actividad     => $detalle,
    });
}

# =====================================================================
# ACCIÓN 2: ELIMINACIÓN FÍSICA ATÓMICA EN CASCADA (SOLO NIVEL 1)
# =====================================================================
if ($accion eq 'eliminar_fisico') {
    my ($total_act, $detalle) = auditar_actividad_paciente();
    if ($total_act > 0) {
        json_reply({
            ok                => 0,
            blocked_nom004    => 1,
            msg               => "No es posible eliminar físicamente este expediente porque cuenta con $total_act registro(s) clínicos o financieros vinculados (NOM-004). Debes archivarlo para preservar su historial.",
            total_actividad   => $total_act,
            detalle_actividad => $detalle,
        });
    }

    # Purga atómica en cascada de tablas del expediente sin actividad
    eliminar_registro($pacientes_file, $id_pac, '\|', "ID_PACIENTE|ID_MEDICO|NOMBRE|RFC|CURP|CORREO|FECHA_NAC|SEXO|OCUPACION|ESTADO_CIVIL|NACIONALIDAD|TIPO_SANGRE|TELEFONO|TENANT|ESTATUS");
    eliminar_registro($ant_file,       $id_pac, '\|', "ID_PACIENTE|TUTOR|ANTECEDENTES_JSON|FECHA_ACTUALIZACION") if -e $ant_file;
    eliminar_registro($dom_file,       $id_pac, '\|', "ID_PACIENTE|CP|ENTIDAD|MUNICIPIO|COLONIA|CALLE|NUM_EXT|NUM_INT|FECHA_ACTUALIZACION") if -e $dom_file;

    # Purga de cuenta de portal exclusiva si existiera
    actualizar_usuario_portal('eliminar');

    # Limpieza de posibles directorios vacíos / archivos residuales
    my $rx_dir = File::Spec->catfile($dat_dir, 'estudiosRX', $id_pac);
    remove_tree($rx_dir) if -d $rx_dir;
    my $odo_json = File::Spec->catfile($dat_dir, 'odontogramas', "paciente_${id_pac}.json");
    unlink($odo_json) if -e $odo_json;

    # Garantía de ID quemado (no reutilizable jamás)
    garantizar_id_quemado($id_pac);

    # Proyección SSOT al vuelo hacia empleadosmun_<CLUES>.dat si aplica
    eval {
        utils::sync_empleadosmun_utils::sincronizar_empleadosmun_desde_pacientes(
            id_empresa => $mi_org,
            usuario    => $usuario,
            dat_dir    => $dat_dir,
        );
    };

    log_audit(
        'Pacientes',
        'EliminarFisico',
        "Eliminación física atómica en cascada (sin historial clínico/financiero): $nombre_pac (ID quemado: $id_pac)",
        $id_pac,
        $usuario
    );

    json_reply({
        ok   => 1,
        modo => 'fisico',
        msg  => "Expediente de $nombre_pac eliminado permanentemente. Su ID interno quedó bloqueado para no reutilizarse.",
    });
}

# =====================================================================
# ACCIÓN 3: ARCHIVAR / SOFT-DELETE NOM-004 (NIVEL 2)
# =====================================================================
if ($accion eq 'archivar') {
    my $motivo = asegurar_utf8($q->param('motivo') // 'Baja operativa con historial clínico/financiero');
    $motivo =~ s/^\s+|\s+$//g;

    actualizar_estatus_en_pacientes_y_antecedentes('INACTIVO', $motivo);
    actualizar_usuario_portal('desactivar');

    # Proyección SSOT al vuelo hacia empleadosmun_<CLUES>.dat (cambia estatus a Baja)
    eval {
        utils::sync_empleadosmun_utils::sincronizar_empleadosmun_desde_pacientes(
            id_empresa => $mi_org,
            usuario    => $usuario,
            dat_dir    => $dat_dir,
        );
    };

    log_audit(
        'Pacientes',
        'ArchivarExpediente',
        "Expediente archivado (NOM-004): $nombre_pac (ID: $id_pac). Motivo: $motivo",
        $id_pac,
        $usuario
    );

    json_reply({
        ok   => 1,
        modo => 'archivado',
        msg  => "Expediente de $nombre_pac archivado correctamente. Se ocultó del directorio activo preservando su historial clínico y financiero.",
    });
}

# =====================================================================
# ACCIÓN 4: REACTIVAR EXPEDIENTE ARCHIVADO
# =====================================================================
if ($accion eq 'reactivar') {
    actualizar_estatus_en_pacientes_y_antecedentes('ACTIVO', '');
    actualizar_usuario_portal('activar');

    # Proyección SSOT al vuelo hacia empleadosmun_<CLUES>.dat (restaura estatus a Activo)
    eval {
        utils::sync_empleadosmun_utils::sincronizar_empleadosmun_desde_pacientes(
            id_empresa => $mi_org,
            usuario    => $usuario,
            dat_dir    => $dat_dir,
        );
    };

    log_audit(
        'Pacientes',
        'ReactivarExpediente',
        "Expediente reactivado al directorio activo: $nombre_pac (ID: $id_pac)",
        $id_pac,
        $usuario
    );

    json_reply({
        ok   => 1,
        modo => 'reactivado',
        msg  => "Expediente de $nombre_pac reactivado y visible nuevamente en el directorio clínico.",
    });
}

json_reply({ ok => 0, msg => "Acción no reconocida: $accion" });
1;
