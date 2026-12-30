#!/usr/bin/perl
package utils::org_offboarding_utils;

use strict;
use warnings;
use utf8;
use JSON::PP;
use Fcntl qw(:flock);
use File::Spec;
use File::Path qw(make_path remove_tree);
use File::Copy qw(copy move);
use FindBin;
use POSIX qw(strftime);
use Exporter 'import';

use utils::pacientes_repo qw(
    resolver_dat_dir
    purgar_boveda_tenant
    buscar_tenants_por_correo
);

our @EXPORT_OK = qw(
    purgar_organizacion_integral
);

sub _copiar_dir_recursivo {
    my ($src, $dst) = @_;
    return unless -d $src;
    make_path($dst) unless -d $dst;
    opendir(my $dh, $src) or return;
    while (my $entry = readdir($dh)) {
        next if $entry eq '.' || $entry eq '..';
        my $s = File::Spec->catfile($src, $entry);
        my $d = File::Spec->catfile($dst, $entry);
        if (-d $s) {
            _copiar_dir_recursivo($s, $d);
        } else {
            copy($s, $d);
        }
    }
    closedir($dh);
}

sub _filtrar_tabla_atomica {
    my ($ruta, $sep, $debe_borrar_cb) = @_;
    return 0 unless -e $ruta;

    my $removed = 0;
    my @kept    = ();
    my $header  = undef;

    open(my $in, '<:encoding(UTF-8)', $ruta) or return 0;
    flock($in, LOCK_SH);
    my $first = 1;
    while (my $ln = <$in>) {
        $ln =~ s/\r?\n$//;
        if ($first) {
            $header = $ln;
            $first  = 0;
            next;
        }
        next if $ln =~ /^\s*$/;
        my @cols = split(/\Q$sep\E/, $ln, -1);
        if ($debe_borrar_cb->(\@cols)) {
            $removed++;
        } else {
            push @kept, $ln;
        }
    }
    close($in);

    return 0 if $removed == 0;

    my $tmp = "${ruta}.offb.$$." . int(rand(100000));
    open(my $out, '>:encoding(UTF-8)', $tmp) or return 0;
    flock($out, LOCK_EX);
    print $out "$header\n" if defined $header;
    print $out "$_\n" for @kept;
    close($out);
    if (!(rename($tmp, $ruta) || move($tmp, $ruta))) {
        unlink($tmp) if -e $tmp;
        return 0;
    }
    return $removed;
}

# =====================================================================
# purgar_organizacion_integral(%args)
# Offboarding completo NOM-004 cero basura:
#   id_org         => ID de la organización a purgar (requerido, != 0)
#   usuario        => Operador para bitácora de auditoría
#   dat_dir        => Ruta base de dat/ (opcional; útil para sandbox)
#   crear_respaldo => 1 (default) para custodia previa en dat/backups/
# =====================================================================
sub purgar_organizacion_integral {
    my (%args) = @_;
    my $id_org = $args{id_org} // '';
    $id_org =~ s/[^A-Za-z0-9_-]//g;
    if ($id_org eq '' || $id_org eq '0' || $id_org eq '723800' || $id_org eq '965257') {
        return { ok => 0, error => "ID de organización inválido o protegido (#$id_org no puede purgarse: matriz 0 / tenant satélite de producción #723800-#965257)." };
    }

    my $usuario        = $args{usuario} // 'Administrador Global';
    my $dat_dir        = resolver_dat_dir($args{dat_dir});
    my $crear_respaldo = defined $args{crear_respaldo} ? $args{crear_respaldo} : 1;
    my $ts_now         = strftime("%Y-%m-%d %H:%M:%S", localtime);
    my $stamp          = strftime("%Y%m%d_%H%M%S", localtime);

    my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');
    my $usr_file = File::Spec->catfile($dat_dir, 'usuarios.dat');

    # 1. Identificar organización y todas sus sucursales + CLUES compartidas vs exclusivas
    my %ids_org        = ($id_org => 1);
    my %clues_objetivo = ();
    my %clues_ajenos   = ();
    my $nombre_org     = "Organización #$id_org";
    my $existe_negocio = 0;

    if (-e $neg_file && open(my $nf, '<:encoding(UTF-8)', $neg_file)) {
        <$nf>;
        while (my $ln = <$nf>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @c = split(/\|/, $ln, -1);
            my $nid  = $c[0]  // ''; $nid  =~ s/^\s+|\s+$//g;
            my $nmat = $c[2]  // '0'; $nmat =~ s/^\s+|\s+$//g;
            my $clue = $c[18] // ''; $clue =~ s/[^A-Za-z0-9_-]//g;

            if ($nid eq $id_org || $nmat eq $id_org) {
                $ids_org{$nid} = 1 if $nid ne '';
                $existe_negocio = 1;
                $nombre_org = $c[1] if $nid eq $id_org && defined $c[1] && $c[1] ne '';
                $clues_objetivo{$clue} = 1 if $clue ne '' && $clue ne '0';
            } elsif ($clue ne '' && $clue ne '0') {
                $clues_ajenos{$clue} = 1;
            }
        }
        close($nf);
    }

    # 2. Recolectar IDs de pacientes de todas las bóvedas del árbol organizacional (+ legado)
    my %ids_pacientes = ();
    for my $oid (keys %ids_org) {
        my $t_pac = File::Spec->catfile($dat_dir, 'tenants', $oid, 'pacientes.dat');
        if (-e $t_pac && open(my $pf, '<:encoding(UTF-8)', $t_pac)) {
            <$pf>;
            while (my $ln = <$pf>) {
                $ln =~ s/\r?\n$//;
                next if $ln =~ /^\s*$/;
                my ($pid) = split(/\|/, $ln, 2);
                $ids_pacientes{$pid} = 1 if defined $pid && $pid ne '';
            }
            close($pf);
        }
    }
    my $leg_pac = File::Spec->catfile($dat_dir, 'pacientes.dat');
    if (-e $leg_pac && open(my $lpf, '<:encoding(UTF-8)', $leg_pac)) {
        <$lpf>;
        while (my $ln = <$lpf>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @f = split(/\|/, $ln, -1);
            my ($p_org, $p_suc) = split(/:/, $f[13] // '');
            if ($ids_org{$p_org // ''} || $ids_org{$p_suc // ''}) {
                $ids_pacientes{$f[0]} = 1 if defined $f[0] && $f[0] ne '';
            }
        }
        close($lpf);
    }

    # 3. Recolectar usuarios de la org separados por tipo (Staff del Tenant vs Pacientes)
    #    BLINDAJE ANTI-COLISIÓN: Los IDs de pacientes (1, 2, 3...) pueden coincidir con el ID=1
    #    del Administrador Global u otros usuarios. Por ello:
    #    - Roles globales (Administrador Global / Ejecutivo Ventas) y matriz 0:0 son INTOCABLES.
    #    - Pacientes se identifican por clave compuesta (ID + correo) y rol exacto 'Paciente'.
    #    - Staff del tenant se identifica por clave compuesta (ID + org + suc + correo) y nunca entra a IDs compartidos si ID es '0' o vacío.
    my %ids_staff_usuarios   = ();
    my %staff_rows_borrar    = ();
    my %paciente_rows_borrar = ();
    my $total_usuarios_purge = 0;

    if (-e $usr_file && open(my $uf, '<:encoding(UTF-8)', $usr_file)) {
        <$uf>;
        while (my $ln = <$uf>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/;
            my @u = split(/!/, $ln, -1);
            next unless @u >= 7;
            my $uid = $u[0] // ''; $uid =~ s/^\s+|\s+$//g;
            my $cor = lc($u[2] // ''); $cor =~ s/^\s+|\s+$//g;
            my $rol = $u[5] // ''; $rol =~ s/^\s+|\s+$//g;
            my ($u_org, $u_suc) = split(/:/, $u[6] // '');
            $u_org //= ''; $u_org =~ s/^\s+|\s+$//g;
            $u_suc //= ''; $u_suc =~ s/^\s+|\s+$//g;

            # Candado absoluto: jamás tocar cuentas globales de la plataforma
            next if $rol =~ /^(Administrador Global|Ejecutivo Ventas)$/i;

            if ($rol eq 'Paciente') {
                next unless $uid ne '' && $ids_pacientes{$uid};
                # Verificar en el índice si este correo pertenece a otra clínica distinta antes de borrar su cuenta portal
                my $otras = 0;
                for my $m (@{ buscar_tenants_por_correo($cor, $dat_dir) }) {
                    $otras++ unless $ids_org{$m->{id_org} // ''};
                }
                if ($otras == 0) {
                    $paciente_rows_borrar{"${uid}|${cor}"} = 1;
                    $total_usuarios_purge++;
                }
            } elsif (($u_org ne '' && $u_org ne '0' && $ids_org{$u_org})
                  || ($u_suc ne '' && $u_suc ne '0' && $ids_org{$u_suc})) {
                $staff_rows_borrar{"${uid}|${u_org}|${u_suc}|${cor}"} = 1;
                $ids_staff_usuarios{$uid} = 1 if $uid ne '' && $uid ne '0' && $uid ne '1';
                $total_usuarios_purge++;
            }
        }
        close($uf);
    }

    # 4. Respaldo de Custodia NOM-004 antes de mutar cualquier archivo
    my $backup_dir = '';
    if ($crear_respaldo) {
        $backup_dir = File::Spec->catdir($dat_dir, 'backups', "offboarding_${id_org}_${stamp}");
        make_path($backup_dir);
        copy($usr_file, File::Spec->catfile($backup_dir, 'usuarios.dat')) if -e $usr_file;
        copy($neg_file, File::Spec->catfile($backup_dir, 'negocios.dat')) if -e $neg_file;
        for my $oid (keys %ids_org) {
            my $t_dir = File::Spec->catdir($dat_dir, 'tenants', $oid);
            _copiar_dir_recursivo($t_dir, File::Spec->catdir($backup_dir, 'tenants', $oid)) if -d $t_dir;
        }
        for my $clue (keys %clues_objetivo) {
            next if $clues_ajenos{$clue};
            my $c_dir = File::Spec->catdir($dat_dir, 'catalogos_CLUE', $clue);
            _copiar_dir_recursivo($c_dir, File::Spec->catdir($backup_dir, 'catalogos_CLUE', $clue)) if -d $c_dir;
        }
        my $manifest = {
            fecha           => $ts_now,
            operador        => $usuario,
            id_org          => $id_org,
            nombre_org      => $nombre_org,
            ids_org         => [ sort keys %ids_org ],
            total_pacientes => scalar(keys %ids_pacientes),
            total_usuarios  => $total_usuarios_purge,
            clues_exclusivo => [ grep { !$clues_ajenos{$_} } sort keys %clues_objetivo ],
        };
        if (open(my $mf, '>:encoding(UTF-8)', File::Spec->catfile($backup_dir, 'manifest.json'))) {
            print $mf JSON::PP->new->pretty(1)->canonical(1)->encode($manifest);
            close($mf);
        }
    }

    my %stats = (
        negocios         => 0,
        config           => 0,
        usuarios         => 0,
        pacientes_boveda => 0,
        archivos_org     => 0,
        clues_purgados   => 0,
        transaccionales  => 0,
        carpetas_fisicas => 0,
    );

    # 5. Purga O(1) de bóvedas multitenant de pacientes + índice portal
    for my $oid (keys %ids_org) {
        my $ids_purg = purgar_boveda_tenant($oid, $dat_dir);
        $stats{pacientes_boveda} += scalar(@$ids_purg);
    }

    # 6. Purga de archivos per-org en dat/ y catálogos CLUE exclusivos
    for my $oid (keys %ids_org) {
        for my $fname (
            "productos_${oid}.dat",
            "servicios_${oid}.dat",
            "catalogo_odontograma_${oid}.dat",
            "contadores_recibos_privados_${oid}.dat",
            "agenda_config_sucursal_${oid}.dat",
            "permisos_roles_${oid}.dat",
            "permisos_usuarios_${oid}.dat",
        ) {
            my $fp = File::Spec->catfile($dat_dir, $fname);
            if (-e $fp && unlink($fp)) {
                $stats{archivos_org}++;
            }
        }
    }
    for my $mid (keys %ids_staff_usuarios) {
        my $fp = File::Spec->catfile($dat_dir, "agenda_config_medico_${mid}.dat");
        if (-e $fp && unlink($fp)) {
            $stats{archivos_org}++;
        }
    }
    for my $clue (keys %clues_objetivo) {
        next if $clues_ajenos{$clue};
        my $c_dir = File::Spec->catdir($dat_dir, 'catalogos_CLUE', $clue);
        if (-d $c_dir) {
            remove_tree($c_dir);
            $stats{clues_purgados}++;
        }
    }

    # 7. Purga atómica de filas de la organización en tablas compartidas
    $stats{negocios} = _filtrar_tabla_atomica($neg_file, '|', sub {
        my $c = shift;
        return ($ids_org{$c->[0] // ''} || $ids_org{$c->[2] // ''}) ? 1 : 0;
    });
    $stats{config} = _filtrar_tabla_atomica(File::Spec->catfile($dat_dir, 'negocios_config.dat'), '|', sub {
        my $c = shift;
        return $ids_org{$c->[0] // ''} ? 1 : 0;
    });
    $stats{usuarios} = _filtrar_tabla_atomica($usr_file, '!', sub {
        my $c = shift;
        my $uid = $c->[0] // ''; $uid =~ s/^\s+|\s+$//g;
        my $cor = lc($c->[2] // ''); $cor =~ s/^\s+|\s+$//g;
        my $rol = $c->[5] // ''; $rol =~ s/^\s+|\s+$//g;
        my ($u_org, $u_suc) = split(/:/, $c->[6] // '');
        $u_org //= ''; $u_org =~ s/^\s+|\s+$//g;
        $u_suc //= ''; $u_suc =~ s/^\s+|\s+$//g;

        # Segunda barrera inmutable: jamás eliminar cuentas globales ni tenants fuera de %ids_org
        return 0 if $rol =~ /^(Administrador Global|Ejecutivo Ventas)$/i;
        if ($rol eq 'Paciente') {
            return $paciente_rows_borrar{"${uid}|${cor}"} ? 1 : 0;
        }
        return 0 unless ($u_org ne '' && $u_org ne '0' && $ids_org{$u_org})
                     || ($u_suc ne '' && $u_suc ne '0' && $ids_org{$u_suc});
        return $staff_rows_borrar{"${uid}|${u_org}|${u_suc}|${cor}"} ? 1 : 0;
    });

    # Tablas legadas de pacientes (limpieza total si existieran residuos históricos)
    _filtrar_tabla_atomica($leg_pac, '|', sub { my $c = shift; return $ids_pacientes{$c->[0] // ''} ? 1 : 0; });
    _filtrar_tabla_atomica(File::Spec->catfile($dat_dir, 'pacientes_antecedentes.dat'), '|', sub { my $c = shift; return $ids_pacientes{$c->[0] // ''} ? 1 : 0; });
    _filtrar_tabla_atomica(File::Spec->catfile($dat_dir, 'pacientes_domicilio.dat'),    '|', sub { my $c = shift; return $ids_pacientes{$c->[0] // ''} ? 1 : 0; });

    # Tablas clínicas y financieras compartidas (usa %ids_staff_usuarios para evitar colisión con ID=1)
    my @shared_specs = (
        [ 'citas.dat',                   '|', sub { my $c = shift; ($ids_org{$c->[14] // ''} || $ids_pacientes{$c->[2] // ''} || $ids_staff_usuarios{$c->[1] // ''}) ? 1 : 0 } ],
        [ 'consultas_clinicas.dat',      '|', sub { my $c = shift; ($ids_pacientes{$c->[1] // ''} || $ids_staff_usuarios{$c->[2] // ''}) ? 1 : 0 } ],
        [ 'consulta_draft.dat',          '|', sub { my $c = shift; ($ids_pacientes{$c->[1] // ''} || $ids_staff_usuarios{$c->[2] // ''}) ? 1 : 0 } ],
        [ 'recetas.dat',                 '|', sub { my $c = shift; ($ids_pacientes{$c->[2] // ''} || $ids_staff_usuarios{$c->[3] // ''}) ? 1 : 0 } ],
        [ 'consentimientos.dat',         '|', sub { my $c = shift; ($ids_pacientes{$c->[2] // ''} || $ids_staff_usuarios{$c->[3] // ''}) ? 1 : 0 } ],
        [ 'tratamientos.dat',            '|', sub { my $c = shift; $ids_pacientes{$c->[1] // ''} ? 1 : 0 } ],
        [ 'odontogramas.dat',            '|', sub { my $c = shift; $ids_pacientes{$c->[0] // ''} ? 1 : 0 } ],
        [ 'quirofano.dat',               '|', sub { my $c = shift; ($ids_org{$c->[1] // ''} || $ids_pacientes{$c->[2] // ''}) ? 1 : 0 } ],
        [ 'estudios.dat',                '|', sub { my $c = shift; $ids_pacientes{$c->[1] // ''} ? 1 : 0 } ],
        [ 'archivos_pacientes.dat',      '|', sub { my $c = shift; ($ids_org{$c->[2] // ''} || $ids_pacientes{$c->[1] // ''}) ? 1 : 0 } ],
        [ 'estado_cuenta.dat',           '|', sub { my $c = shift; ($ids_pacientes{$c->[2] // ''} || $ids_staff_usuarios{$c->[9] // ''}) ? 1 : 0 } ],
        [ 'cotizaciones.dat',            '|', sub { my $c = shift; $ids_pacientes{$c->[1] // ''} ? 1 : 0 } ],
        [ 'folios_recibos_privados.dat', '|', sub { my $c = shift; ($ids_org{$c->[2] // ''} || $ids_pacientes{$c->[5] // ''}) ? 1 : 0 } ],
        [ 'folios_recibos_publicos.dat', '|', sub { my $c = shift; ($ids_org{$c->[2] // ''} || $ids_pacientes{$c->[5] // ''}) ? 1 : 0 } ],
        [ 'gastos.dat',                  '|', sub { my $c = shift; ($ids_org{$c->[10] // ''} || $ids_org{$c->[11] // ''}) ? 1 : 0 } ],
        [ 'rentas_espacios.dat',         '|', sub { my $c = shift; $ids_org{$c->[1] // ''} ? 1 : 0 } ],
        [ 'historial_correos.dat',       '|', sub { my $c = shift; $ids_pacientes{$c->[1] // ''} ? 1 : 0 } ],
    );
    for my $sp (@shared_specs) {
        my ($fname, $sep, $cb) = @$sp;
        $stats{transaccionales} += _filtrar_tabla_atomica(File::Spec->catfile($dat_dir, $fname), $sep, $cb);
    }

    # Carpetas físicas por paciente (estudiosRX, odontogramas, archivos_pacientes)
    for my $pid (keys %ids_pacientes) {
        my $rx_dir = File::Spec->catdir($dat_dir, 'estudiosRX', $pid);
        if (-d $rx_dir) { remove_tree($rx_dir); $stats{carpetas_fisicas}++; }
        my $odo_j  = File::Spec->catfile($dat_dir, 'odontogramas', "paciente_${pid}.json");
        if (-e $odo_j && unlink($odo_j)) { $stats{carpetas_fisicas}++; }
        my $arc_d  = File::Spec->catdir($dat_dir, 'archivos_pacientes', $pid);
        if (-d $arc_d) { remove_tree($arc_d); $stats{carpetas_fisicas}++; }
    }

    # 8. Bitácora forense en audit_logs.dat
    my $audit_file = File::Spec->catfile($dat_dir, 'audit_logs.dat');
    if (-e $audit_file && open(my $af, '>>:encoding(UTF-8)', $audit_file)) {
        flock($af, LOCK_EX);
        my $aid = time() . int(rand(999));
        print $af join('|',
            $aid, $ts_now, $usuario, 'OffboardingIntegral', 'Organizaciones', $id_org,
            "Offboarding integral CERO BASURA de '$nombre_org' (#$id_org): negocios=$stats{negocios}, usuarios=$stats{usuarios}, pacientes_boveda=$stats{pacientes_boveda}, archivos_org=$stats{archivos_org}, clues=$stats{clues_purgados}, transaccionales=$stats{transaccionales}, fisicos=$stats{carpetas_fisicas}. Custodia: $backup_dir"
        ) . "\n";
        close($af);
    }

    return {
        ok          => 1,
        id_org      => $id_org,
        nombre_org  => $nombre_org,
        respaldo    => $backup_dir,
        stats       => \%stats,
        message     => "Organización '$nombre_org' (#$id_org) eliminada íntegramente sin residuos ($stats{pacientes_boveda} expedientes en bóveda, $stats{usuarios} usuarios, $stats{archivos_org} catálogos locales y $stats{transaccionales} registros transaccionales purgados).",
    };
}

1;
