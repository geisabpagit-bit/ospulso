#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use JSON qw(encode_json decode_json);
use File::Spec;
use FindBin;
use POSIX qw(strftime);

use lib "$FindBin::Bin/..";
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::audit_manager qw(log_audit);

my $sd      = check_session();
my $q       = $sd->{q};
my $usuario = $sd->{usuario} || '';
my $role    = $sd->{role}    || '';

binmode STDOUT, ":utf8";
print $q->header('application/json; charset=UTF-8');

unless ($sd->{session_ok}) {
    print encode_json({ ok => 0, error => 'Sesión no autorizada' });
    exit;
}

# Gobernanza RBAC estricta en Backend (API-RBAC)
if ($role !~ /Recepcionista|Administrador/i) {
    print encode_json({ ok => 0, error => 'Acceso denegado: rol sin permisos para administrar empleados municipales' });
    exit;
}

my $action = $q->param('action') || '';
my $clues  = $q->param('clues')  || '';
$clues =~ s/[^A-Za-z0-9_-]//g;

if (!$clues) {
    print encode_json({ ok => 0, error => 'CLUES no proporcionado' });
    exit;
}

require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
my $rutas     = catalogo_org_utils::obtener_rutas_por_clue($clues);
my $file_path = $rutas->{empleadosmun};

sub limpiar_campo {
    my ($v) = @_;
    return '' unless defined $v;
    $v =~ s/\r|\n/ /g;
    $v =~ s/!/ /g;
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub norm_key {
    my ($s) = @_;
    $s = '' unless defined $s;
    $s = lc($s);
    $s =~ tr/áéíóúüñÁÉÍÓÚÜÑ/aeiouunaeiouun/;
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    return $s;
}

sub cargar_mapa_catalogo {
    my ($path) = @_;
    my %map;
    if ($path && -e $path && open(my $fh, '<:encoding(UTF-8)', $path)) {
        my $hdr = <$fh>;
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @f = split(/!/, $ln, -1);
            my $k = $f[0] // '';
            my $v = $f[1] // '';
            $k =~ s/^\s+|\s+$//g;
            $v =~ s/^\s+|\s+$//g;
            $map{$k} = $v if $k ne '' && $k !~ /^\$/;
        }
        close($fh);
    }
    return \%map;
}

sub escribir_atomico {
    my ($path, $lines_ref) = @_;
    my $tmp = "$path.tmp.$$";
    open(my $fw, '>:encoding(UTF-8)', $tmp) or return 0;
    for my $nl (@$lines_ref) {
        print $fw "$nl\n";
    }
    close($fw) or return 0;
    rename($tmp, $path) or do {
        unlink($tmp);
        return 0;
    };
    return 1;
}

# =========================================================================
# ACCIÓN: LIST (Catálogo completo con catálogos resueltos y métricas)
# =========================================================================
if ($action eq 'list') {
    my $map_mun = cargar_mapa_catalogo($rutas->{municipios});
    my $map_dep = cargar_mapa_catalogo($rutas->{dependencia});

    my @raw_rows = ();
    my %rama_stats = ();
    my %counts = (
        todos         => 0,
        empleados     => 0,
        beneficiarios => 0,
        activos       => 0,
        bajas         => 0,
        ramas         => 0,
    );

    if ($file_path && -e $file_path && open(my $fh, '<:encoding(UTF-8)', $file_path)) {
        my $header = <$fh>; # skip header
        my $line_idx = 1;
        while (my $line = <$fh>) {
            $line_idx++;
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/ || $line =~ /^(\$|#)/;
            my @cols = split(/!/, $line, -1);
            next unless scalar(@cols) >= 8;

            my $num   = limpiar_campo($cols[0]);
            my $nom   = limpiar_campo($cols[1]);
            my $rel   = limpiar_campo($cols[2]) || 'Beneficiario';
            my $mun   = limpiar_campo($cols[3]);
            my $dep   = limpiar_campo($cols[4]);
            my $tel   = limpiar_campo($cols[5]);
            my $email = limpiar_campo($cols[6]);
            my $est   = limpiar_campo($cols[7]) || 'Activo';
            my $falta = limpiar_campo($cols[8]);
            my $l1    = limpiar_campo($cols[12]);
            my $id_pac = ($l1 =~ /^PAC-(\d+)$/) ? $1 : '';

            next if $num eq '' && $nom eq '';

            my $es_tit = ($rel =~ /^Empleado$/i) ? 1 : 0;
            my $es_act = ($est =~ /^Activo$/i)   ? 1 : 0;

            my $nom_mun = $map_mun->{$mun} || ($mun ne '' ? "Mun. $mun" : '');
            my $nom_dep = $map_dep->{$dep} || ($dep ne '' ? "Dep. $dep" : 'Sin dependencia');

            $counts{todos}++;
            if ($es_tit) { $counts{empleados}++; } else { $counts{beneficiarios}++; }
            if ($es_act) { $counts{activos}++;   } else { $counts{bajas}++;         }

            $rama_stats{$num} ||= { count => 0, titular => '', dep => '' };
            $rama_stats{$num}->{count}++;
            if ($es_tit && !$rama_stats{$num}->{titular}) {
                $rama_stats{$num}->{titular} = $nom;
            }
            if ($nom_dep ne 'Sin dependencia' && !$rama_stats{$num}->{dep}) {
                $rama_stats{$num}->{dep} = $nom_dep;
            }

            push @raw_rows, {
                num_empleado       => $num,
                nombre             => $nom,
                relacion           => $es_tit ? 'Empleado' : 'Beneficiario',
                es_titular         => $es_tit,
                id_municipio       => $mun,
                nombre_municipio   => $nom_mun,
                id_dependencia     => $dep,
                nombre_dependencia => $nom_dep,
                telefono           => ($tel =~ /^0+$/) ? '' : $tel,
                telefono_raw       => $tel,
                email              => $email,
                estatus            => $es_act ? 'Activo' : 'Baja',
                fecha_alta         => $falta,
                id_paciente        => $id_pac,
            };
        }
        close($fh);
    }

    $counts{ramas} = scalar(keys %rama_stats);

    # Enriquecer cada registro con metadatos de su rama y ordenar por rama (titular primero)
    foreach my $r (@raw_rows) {
        my $rs = $rama_stats{$r->{num_empleado}} || { count => 1, titular => $r->{nombre}, dep => $r->{nombre_dependencia} };
        $r->{miembros_rama} = $rs->{count} || 1;
        $r->{titular_rama}  = $rs->{titular} || $r->{nombre};
        my $g_tit = $r->{titular_rama};       $g_tit =~ s/\|/ /g;
        my $g_dep = $rs->{dep} || $r->{nombre_dependencia}; $g_dep =~ s/\|/ /g;
        $r->{rama_group}    = "EMP|" . $r->{num_empleado} . "|" . $g_tit . "|" . $g_dep . "|" . $r->{miembros_rama};
    }

    @raw_rows = sort {
        (($a->{num_empleado} =~ /^\d+$/ ? int($a->{num_empleado}) : 99999999) <=> ($b->{num_empleado} =~ /^\d+$/ ? int($b->{num_empleado}) : 99999999))
        || ($a->{num_empleado} cmp $b->{num_empleado})
        || ($b->{es_titular} <=> $a->{es_titular})
        || (lc($a->{nombre}) cmp lc($b->{nombre}))
    } @raw_rows;

    print encode_json({ ok => 1, data => \@raw_rows, counts => \%counts });
    exit;
}

# =========================================================================
# ACCIÓN: INSPECCIONAR_RAMA (Consulta miembros de la rama antes de borrar)
# =========================================================================
if ($action eq 'inspeccionar_rama') {
    my $num = limpiar_campo($q->param('num_empleado'));
    if ($num eq '') {
        print encode_json({ ok => 0, error => 'Número de empleado requerido' });
        exit;
    }

    my @miembros = ();
    my @beneficiarios = ();
    if ($file_path && -e $file_path && open(my $fh, '<:encoding(UTF-8)', $file_path)) {
        my $hdr = <$fh>;
        while (my $line = <$fh>) {
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/ || $line =~ /^(\$|#)/;
            my @cols = split(/!/, $line, -1);
            my $c_num = limpiar_campo($cols[0]);
            next unless $c_num eq $num;
            my $c_nom = limpiar_campo($cols[1]);
            my $c_rel = limpiar_campo($cols[2]) || 'Beneficiario';
            my $c_est = limpiar_campo($cols[7]) || 'Activo';
            my $item = {
                num_empleado => $c_num,
                nombre       => $c_nom,
                relacion     => ($c_rel =~ /^Empleado$/i) ? 'Empleado' : 'Beneficiario',
                estatus      => $c_est,
            };
            push @miembros, $item;
            push @beneficiarios, $item unless $c_rel =~ /^Empleado$/i;
        }
        close($fh);
    }

    print encode_json({
        ok             => 1,
        num_empleado   => $num,
        total_miembros => scalar(@miembros),
        miembros       => \@miembros,
        beneficiarios  => \@beneficiarios,
    });
    exit;
}

# =========================================================================
# ACCIÓN: CHECK_NUM (Verifica si ya existe titular para el número)
# =========================================================================
if ($action eq 'check_num') {
    my $num = limpiar_campo($q->param('num_empleado'));
    my $exists = 0;
    my $titular_nombre = '';
    my $titular_mun = '';
    my $titular_dep = '';

    if ($num ne '' && $file_path && -e $file_path && open(my $fh, '<:encoding(UTF-8)', $file_path)) {
        my $header = <$fh>;
        while (my $line = <$fh>) {
            $line =~ s/\r?\n$//;
            my @cols = split(/!/, $line, -1);
            if (limpiar_campo($cols[0]) eq $num && (limpiar_campo($cols[2]) =~ /^Empleado$/i)) {
                $exists         = 1;
                $titular_nombre = limpiar_campo($cols[1]);
                $titular_mun    = limpiar_campo($cols[3]);
                $titular_dep    = limpiar_campo($cols[4]);
                last;
            }
        }
        close($fh);
    }
    print encode_json({
        ok             => 1,
        exists         => $exists,
        titular_nombre => $titular_nombre,
        id_municipio   => $titular_mun,
        id_dependencia => $titular_dep,
    });
    exit;
}

# =========================================================================
# ACCIÓN: ELIMINAR / CREAR / EDITAR — BLOQUEADAS (MODO SOLO LECTURA SSOT)
# =========================================================================
if ($action eq 'eliminar' || $action eq 'crear' || $action eq 'editar') {
    print encode_json({
        ok       => 0,
        readonly => 1,
        error    => 'Módulo desactivado para escritura: el padrón municipal ahora se proyecta automáticamente desde Directorio de Pacientes (views/pacientes.pl). Realice altas, ediciones o bajas desde Pacientes.',
    });
    exit;
}

# Código legado de escritura deshabilitado permanentemente por gobernanza SSOT.
if (0 && $action eq 'eliminar') {
    my $num  = limpiar_campo($q->param('num_empleado'));
    my $nom  = limpiar_campo($q->param('nombre'));
    my $rel  = limpiar_campo($q->param('relacion'));
    my $modo = limpiar_campo($q->param('modo')) || 'registro'; # 'registro' | 'rama'

    if ($num eq '' || ($modo ne 'rama' && $nom eq '')) {
        print encode_json({ ok => 0, error => 'Faltan parámetros para identificar el registro a eliminar' });
        exit;
    }

    my $fh;
    unless ($file_path && -e $file_path && open($fh, '<:encoding(UTF-8)', $file_path)) {
        print encode_json({ ok => 0, error => 'No se pudo leer el archivo del padrón municipal' });
        exit;
    }
    my @lines = <$fh>;
    close($fh);

    my $target_nom_key = norm_key($nom);
    my $eliminados = 0;
    my @eliminados_nombres = ();
    my @new_lines = ();

    foreach my $line (@lines) {
        $line =~ s/\r?\n$//;
        if ($line =~ /^(\$|#)/ || $line =~ /^\s*$/) {
            push @new_lines, $line;
            next;
        }
        my @cols = split(/!/, $line, -1);
        my $c_num = limpiar_campo($cols[0]);
        my $c_nom = limpiar_campo($cols[1]);
        my $c_rel = limpiar_campo($cols[2]);

        my $borrar = 0;
        if ($modo eq 'rama') {
            # Borrar toda la rama (Titular Empleado + todos sus Beneficiarios con el mismo número)
            $borrar = 1 if $c_num eq $num;
        } else {
            # Borrar solo el registro puntual (coincidencia de número, nombre y relación si se envió)
            if ($c_num eq $num && (norm_key($c_nom) eq $target_nom_key || $c_nom eq $nom)) {
                if ($rel eq '' || lc($c_rel) eq lc($rel)) {
                    $borrar = 1 if $eliminados == 0; # evitar borrar dos si hubiera duplicado exacto salvo intención
                }
            }
        }

        if ($borrar) {
            $eliminados++;
            push @eliminados_nombres, "$c_nom ($c_rel)";
            next;
        }
        push @new_lines, $line;
    }

    if ($eliminados == 0) {
        print encode_json({ ok => 0, error => 'No se encontró el registro especificado en el padrón' });
        exit;
    }

    unless (escribir_atomico($file_path, \@new_lines)) {
        print encode_json({ ok => 0, error => 'No se pudo guardar la actualización en el padrón' });
        exit;
    }

    eval {
        my $detalle = ($modo eq 'rama')
            ? "Baja de rama completa #$num ($eliminados registros): " . join(', ', @eliminados_nombres)
            : "Baja de registro en padrón #$num: " . join(', ', @eliminados_nombres);
        log_audit($usuario, 'crud_empleados', ($modo eq 'rama' ? 'EliminarRama' : 'EliminarRegistro'), $detalle);
    };

    my $msg = ($modo eq 'rama')
        ? "Se eliminó la rama completa #$num ($eliminados registro(s))."
        : "Se eliminó el registro de $nom correctamente.";

    print encode_json({ ok => 1, eliminados => $eliminados, modo => $modo, msg => $msg });
    exit;
}

# =========================================================================
# ACCIÓN: CREAR / EDITAR
# =========================================================================
if (0 && ($action eq 'crear' || $action eq 'editar')) {
    my $num   = limpiar_campo($q->param('num_empleado'));
    my $nom   = limpiar_campo($q->param('nombre'));
    my $rel   = limpiar_campo($q->param('relacion')) || 'Beneficiario';
    my $mun   = limpiar_campo($q->param('municipio'));
    my $dep   = limpiar_campo($q->param('dependencia'));
    my $tel   = limpiar_campo($q->param('telefono'));
    my $email = limpiar_campo($q->param('email'));
    my $est   = limpiar_campo($q->param('estatus')) || 'Activo';

    my $orig_num  = limpiar_campo($q->param('original_num'));
    my $orig_name = limpiar_campo($q->param('original_name'));

    if ($num eq '' || $nom eq '') {
        print encode_json({ ok => 0, error => 'Faltan datos obligatorios (Número de Empleado y Nombre Completo).' });
        exit;
    }
    if ($num =~ /^0+$/) {
        print encode_json({ ok => 0, error => 'El número de empleado no puede ser cero (0000).' });
        exit;
    }
    $rel = ($rel =~ /^Empleado$/i) ? 'Empleado' : 'Beneficiario';
    $est = ($est =~ /^Baja$/i)     ? 'Baja'     : 'Activo';

    my $fecha_actual = strftime("%d/%m/%Y", localtime);
    my @lines = ();

    if ($file_path && -e $file_path && open(my $fh, '<:encoding(UTF-8)', $file_path)) {
        @lines = <$fh>;
        close($fh);
    } else {
        push @lines, '$c_clinumempleado!$c_nombreCompleto!$c_clirelacion!$c_climunicipio!$c_cliiddependencia!$c_clitelefono!$c_cliemail!$c_clistatus!$c_clifecha!$c_cliusualta!$c_cliusumod!$c_clifechamod!$c_libre1!$c_libre2!';
    }

    # Pre-validaciones de integridad (evitar duplicados y doble titular en la misma rama)
    my $new_nom_key  = norm_key($nom);
    my $orig_nom_key = norm_key($orig_name);
    foreach my $ln (@lines) {
        my $c_ln = $ln;
        $c_ln =~ s/\r?\n$//;
        next if $c_ln =~ /^(\$|#)/ || $c_ln =~ /^\s*$/;
        my @cols = split(/!/, $c_ln, -1);
        my $c_num = limpiar_campo($cols[0]);
        my $c_nom = limpiar_campo($cols[1]);
        my $c_rel = limpiar_campo($cols[2]);

        # Omitir la propia fila en modo edición
        if ($action eq 'editar' && $c_num eq $orig_num && norm_key($c_nom) eq $orig_nom_key) {
            next;
        }
        if ($c_num eq $num && norm_key($c_nom) eq $new_nom_key) {
            print encode_json({ ok => 0, error => "Ya existe un registro con el nombre '$c_nom' dentro de la rama #$num." });
            exit;
        }
        if ($rel eq 'Empleado' && $c_num eq $num && $c_rel =~ /^Empleado$/i) {
            print encode_json({ ok => 0, error => "La rama #$num ya cuenta con un titular Empleado ('$c_nom'). Registra este integrante como Beneficiario." });
            exit;
        }
    }

    my $modificado = 0;
    my @new_lines  = ();

    foreach my $line (@lines) {
        $line =~ s/\r?\n$//;
        if ($line =~ /^(\$|#)/ || $line =~ /^\s*$/) {
            push @new_lines, $line;
            next;
        }
        my @cols = split(/!/, $line, -1);
        if ($action eq 'editar' && !$modificado && limpiar_campo($cols[0]) eq $orig_num && norm_key(limpiar_campo($cols[1])) eq $orig_nom_key) {
            while (scalar(@cols) < 15) { push @cols, ''; }
            $cols[0]  = $num;
            $cols[1]  = $nom;
            $cols[2]  = $rel;
            $cols[3]  = $mun;
            $cols[4]  = $dep;
            $cols[5]  = $tel;
            $cols[6]  = $email;
            $cols[7]  = $est;
            $cols[10] = $usuario;
            $cols[11] = $fecha_actual;
            $line = join('!', @cols);
            $modificado = 1;
        }
        push @new_lines, $line;
    }

    if ($action eq 'crear') {
        my $nueva_linea = join('!', $num, $nom, $rel, $mun, $dep, $tel, $email, $est, $fecha_actual, $usuario, '', '', '', '', '');
        push @new_lines, $nueva_linea;
        $modificado = 1;
    }

    if ($modificado) {
        unless (escribir_atomico($file_path, \@new_lines)) {
            print encode_json({ ok => 0, error => 'No se pudo escribir el archivo del padrón municipal.' });
            exit;
        }
        eval {
            log_audit($usuario, 'crud_empleados', ($action eq 'crear' ? 'AltaEmpleado' : 'EditarEmpleado'), "Rama #$num - $nom ($rel) [$est]");
        };
        print encode_json({ ok => 1, msg => ($action eq 'crear' ? 'Registro creado exitosamente.' : 'Registro actualizado exitosamente.') });
    } else {
        print encode_json({ ok => 0, error => 'No se encontró el registro a editar.' });
    }
    exit;
}

print encode_json({ ok => 0, error => 'Acción inválida' });
exit;
