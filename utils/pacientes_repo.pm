package utils::pacientes_repo;

use strict;
use warnings;
use utf8;
use JSON::PP;
use Encode qw(decode_utf8 is_utf8);
use Fcntl qw(:flock);
use File::Spec;
use File::Path qw(make_path remove_tree);
use File::Copy qw(move);
use FindBin;
use POSIX qw(strftime);
use Exporter 'import';

our @EXPORT_OK = qw(
    PACIENTES_HEADER
    ANTECEDENTES_HEADER
    DOMICILIO_HEADER
    INDICE_PORTAL_HEADER
    resolver_dat_dir
    resolver_id_raiz_tenant
    asegurar_boveda_tenant
    resolver_rutas_pacientes
    obtener_siguiente_id_paciente
    garantizar_id_quemado_paciente
    leer_pacientes_tenant
    leer_todos_pacientes
    leer_pacientes_para_sesion
    buscar_paciente_por_id
    guardar_paciente_tenant
    actualizar_pacientes_tenant
    eliminar_paciente_de_tenant
    leer_antecedentes_tenant
    cargar_antecedentes_paciente_tenant
    guardar_antecedentes_tenant
    cargar_domicilio_paciente_tenant
    guardar_domicilio_tenant
    actualizar_indice_portal
    eliminar_de_indice_portal
    purgar_tenant_indice_portal
    reconstruir_indice_portal
    buscar_tenants_por_correo
    resolver_tenant_por_id_paciente
    purgar_boveda_tenant
);

use constant {
    PACIENTES_HEADER     => 'ID_PACIENTE|ID_MEDICO|NOMBRE|RFC|CURP|CORREO|FECHA_NAC|SEXO|OCUPACION|ESTADO_CIVIL|NACIONALIDAD|TIPO_SANGRE|TELEFONO|TENANT|ESTATUS',
    ANTECEDENTES_HEADER  => 'ID_PACIENTE|TUTOR|ANTECEDENTES_JSON|FECHA_ACTUALIZACION',
    DOMICILIO_HEADER     => 'ID_PACIENTE|CP|ENTIDAD|MUNICIPIO|COLONIA|CALLE|NUM_EXT|NUM_INT|FECHA_ACTUALIZACION',
    INDICE_PORTAL_HEADER => 'ID_PACIENTE|ID_ORG|CORREO|ESTATUS',
    # Bandera de transición (Oleada 1 -> Oleadas 2-4):
    # Mantiene sincronizado el registro ligero de dat/pacientes.dat mientras
    # los scripts de Oleadas 2-4 concluyen su migración a pacientes_repo.pm.
    # NOTA: pacientes_antecedentes.dat (2.5MB+) YA opera 100% aislado por tenant.
    MIRROR_LEGACY_PACIENTES => 1,
};

sub _utf8 {
    my ($s) = @_;
    return '' unless defined $s;
    return is_utf8($s) ? $s : eval { decode_utf8($s) } // $s;
}

sub _clean_pipe {
    my ($s) = @_;
    $s = _utf8($s);
    $s =~ s/\|/ /g;
    $s =~ s/\r?\n/ /g;
    return $s;
}

sub _atomic_write_lines {
    my ($path, $header, $lines_ref) = @_;
    my ($vol, $dirs) = File::Spec->splitpath($path);
    my $dir = File::Spec->catpath($vol, $dirs, '');
    make_path($dir) if $dir && !-d $dir;

    my $lock_file = "${path}.lock";
    my $tmp_file  = "${path}.tmp.$$." . int(rand(100000));

    open(my $lfh, '>', $lock_file) or return 0;
    flock($lfh, LOCK_EX);

    my $ok = 0;
    if (open(my $out, '>:encoding(UTF-8)', $tmp_file)) {
        print $out "$header\n" if defined $header && $header ne '';
        for my $ln (@$lines_ref) {
            next unless defined $ln;
            my $c = $ln;
            $c =~ s/\r?\n$//;
            print $out "$c\n";
        }
        close($out);
        if (rename($tmp_file, $path) || move($tmp_file, $path)) {
            $ok = 1;
        } else {
            unlink($tmp_file) if -e $tmp_file;
        }
    }

    close($lfh);
    unlink($lock_file);
    return $ok;
}

sub resolver_dat_dir {
    my ($override) = @_;
    return $override if defined $override && $override ne '' && -d $override;

    my ($vol, $dirs) = File::Spec->splitpath(__FILE__);
    my $this_dir = File::Spec->catpath($vol, $dirs, '');
    my $d1 = File::Spec->catdir($this_dir, '..', 'dat');
    return $d1 if -d $d1;

    my $d2 = File::Spec->catdir($FindBin::Bin, '..', 'dat');
    return $d2 if -d $d2;

    return File::Spec->catdir($FindBin::Bin, 'dat');
}

sub resolver_id_raiz_tenant {
    my ($id_empresa, $dat_dir) = @_;
    $id_empresa //= '0';
    $id_empresa =~ s/^\s+|\s+$//g;
    $id_empresa = '0' if $id_empresa eq '' || $id_empresa eq 'X';
    $id_empresa =~ s/[^A-Za-z0-9_-]//g;
    return '0' if $id_empresa eq '' || $id_empresa eq '0';

    $dat_dir = resolver_dat_dir($dat_dir);
    my $neg_file = File::Spec->catfile($dat_dir, 'negocios.dat');
    return $id_empresa unless -e $neg_file;

    if (open(my $fh, '<:encoding(UTF-8)', $neg_file)) {
        <$fh>; # cabecera
        while (my $line = <$fh>) {
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            next unless @c >= 3;
            my $cid = $c[0] // ''; $cid =~ s/^\s+|\s+$//g;
            if ($cid eq $id_empresa) {
                my $mat = $c[2] // '0'; $mat =~ s/^\s+|\s+$//g;
                close($fh);
                return ($mat ne '' && $mat ne '0') ? $mat : $id_empresa;
            }
        }
        close($fh);
    }
    return $id_empresa;
}

sub asegurar_boveda_tenant {
    my ($id_empresa, $dat_dir) = @_;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $id_raiz = resolver_id_raiz_tenant($id_empresa, $dat_dir);
    my $t_dir   = File::Spec->catdir($dat_dir, 'tenants', $id_raiz);
    make_path($t_dir) unless -d $t_dir;

    my @inits = (
        [ File::Spec->catfile($t_dir, 'pacientes.dat'),              PACIENTES_HEADER ],
        [ File::Spec->catfile($t_dir, 'pacientes_antecedentes.dat'), ANTECEDENTES_HEADER ],
        [ File::Spec->catfile($t_dir, 'pacientes_domicilio.dat'),    DOMICILIO_HEADER ],
    );
    for my $pair (@inits) {
        my ($fp, $hdr) = @$pair;
        if (!-e $fp || -z $fp) {
            _atomic_write_lines($fp, $hdr, []);
        }
    }
    return {
        id_raiz      => $id_raiz,
        dir          => $t_dir,
        pacientes    => File::Spec->catfile($t_dir, 'pacientes.dat'),
        antecedentes => File::Spec->catfile($t_dir, 'pacientes_antecedentes.dat'),
        domicilio    => File::Spec->catfile($t_dir, 'pacientes_domicilio.dat'),
        contador     => File::Spec->catfile($dat_dir, 'contador_pacientes.dat'),
        indice       => File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat'),
    };
}

sub resolver_rutas_pacientes {
    my ($id_empresa, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $id_raiz = resolver_id_raiz_tenant($id_empresa, $dat_dir);
    my $t_dir   = File::Spec->catdir($dat_dir, 'tenants', $id_raiz);
    my $t_pac   = File::Spec->catfile($t_dir, 'pacientes.dat');
    my $t_ant   = File::Spec->catfile($t_dir, 'pacientes_antecedentes.dat');
    my $t_dom   = File::Spec->catfile($t_dir, 'pacientes_domicilio.dat');

    my $usar_tenant = ($opts{force_tenant} || (-e $t_pac)) ? 1 : 0;
    if ($opts{auto_create} && !$usar_tenant) {
        asegurar_boveda_tenant($id_raiz, $dat_dir);
        $usar_tenant = 1;
    }

    return {
        id_raiz      => $id_raiz,
        es_tenant    => $usar_tenant,
        dat_dir      => $dat_dir,
        dir          => $t_dir,
        pacientes    => $usar_tenant ? $t_pac : File::Spec->catfile($dat_dir, 'pacientes.dat'),
        antecedentes => ($usar_tenant && (-e $t_ant || $opts{force_tenant})) ? $t_ant : File::Spec->catfile($dat_dir, 'pacientes_antecedentes.dat'),
        domicilio    => ($usar_tenant && (-e $t_dom || $opts{force_tenant})) ? $t_dom : File::Spec->catfile($dat_dir, 'pacientes_domicilio.dat'),
        contador     => File::Spec->catfile($dat_dir, 'contador_pacientes.dat'),
        indice       => File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat'),
        legacy_pac   => File::Spec->catfile($dat_dir, 'pacientes.dat'),
    };
}

sub garantizar_id_quemado_paciente {
    my ($id_num, $dat_dir) = @_;
    return unless defined $id_num && $id_num =~ /^\d+$/;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $cnt_file  = File::Spec->catfile($dat_dir, 'contador_pacientes.dat');
    my $lock_file = "${cnt_file}.lock";
    open(my $lfh, '>', $lock_file) or return;
    flock($lfh, LOCK_EX);

    my $actual = 0;
    if (-e $cnt_file && open(my $fh, '<:encoding(UTF-8)', $cnt_file)) {
        my $ln = <$fh>;
        close($fh);
        $actual = int($ln) if defined $ln && $ln =~ /^\s*(\d+)/;
    }
    if ($actual < int($id_num)) {
        if (open(my $out, '>:encoding(UTF-8)', $cnt_file)) {
            print $out int($id_num) . "\n";
            close($out);
        }
    }
    close($lfh);
    unlink($lock_file);
}

sub obtener_siguiente_id_paciente {
    my ($id_empresa, $dat_dir) = @_;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $cnt_file  = File::Spec->catfile($dat_dir, 'contador_pacientes.dat');
    my $lock_file = "${cnt_file}.lock";
    open(my $lfh, '>', $lock_file) or die "No se pudo bloquear $lock_file: $!";
    flock($lfh, LOCK_EX);

    my $actual = 0;
    if (-e $cnt_file && open(my $fh, '<:encoding(UTF-8)', $cnt_file)) {
        my $ln = <$fh>;
        close($fh);
        $actual = int($ln) if defined $ln && $ln =~ /^\s*(\d+)/;
    }

    # Seguridad extra contra contador desfasado: revisar max_id del tenant
    my $rutas = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir);
    if (-e $rutas->{pacientes} && open(my $pfh, '<:encoding(UTF-8)', $rutas->{pacientes})) {
        <$pfh>;
        while (my $l = <$pfh>) {
            if ($l =~ /^(\d+)\|/) {
                $actual = int($1) if int($1) > $actual;
            }
        }
        close($pfh);
    }

    my $nuevo = $actual + 1;
    if (open(my $out, '>:encoding(UTF-8)', $cnt_file)) {
        print $out "$nuevo\n";
        close($out);
    }
    close($lfh);
    unlink($lock_file);
    return $nuevo;
}

sub leer_pacientes_tenant {
    my ($id_empresa, %opts) = @_;
    my $rutas = resolver_rutas_pacientes($id_empresa, %opts);
    my $path  = $rutas->{pacientes};
    my @rows  = ();
    return \@rows unless -e $path;

    open(my $fh, '<:encoding(UTF-8)', $path) or return \@rows;
    flock($fh, LOCK_SH);
    my $primera = 1;
    while (my $line = <$fh>) {
        $line =~ s/\r?\n$//;
        next if $line =~ /^\s*$/ || $line =~ /^\s*#/;
        if ($primera && $line =~ /^ID_PACIENTE\|/i) {
            $primera = 0;
            next;
        }
        $primera = 0;
        my @cols = split /\|/, $line, -1;
        push @rows, \@cols;
    }
    close($fh);
    return \@rows;
}

# Lee TODOS los pacientes de todas las bóvedas dat/tenants/*/pacientes.dat (o fallback legado)
sub leer_todos_pacientes {
    my (%opts) = @_;
    my $dat_dir      = resolver_dat_dir($opts{dat_dir});
    my $tenants_root = File::Spec->catdir($dat_dir, 'tenants');
    my @all_rows     = ();
    my %seen_ids     = ();

    if (-d $tenants_root && opendir(my $dh, $tenants_root)) {
        for my $entry (sort readdir($dh)) {
            next if $entry =~ /^\./;
            my $pf = File::Spec->catfile($tenants_root, $entry, 'pacientes.dat');
            next unless -e $pf;
            if (open(my $fh, '<:encoding(UTF-8)', $pf)) {
                flock($fh, LOCK_SH);
                my $primera = 1;
                while (my $line = <$fh>) {
                    $line =~ s/\r?\n$//;
                    next if $line =~ /^\s*$/ || $line =~ /^\s*#/;
                    if ($primera && $line =~ /^ID_PACIENTE\|/i) {
                        $primera = 0;
                        next;
                    }
                    $primera = 0;
                    my @cols = split /\|/, $line, -1;
                    my $pid  = $cols[0] // '';
                    next if $pid eq '' || $seen_ids{$pid}++;
                    push @all_rows, \@cols;
                }
                close($fh);
            }
        }
        closedir($dh);
        return \@all_rows if @all_rows;
    }

    # Fallback a dat/pacientes.dat legado si aún no hay bóvedas
    my $leg = File::Spec->catfile($dat_dir, 'pacientes.dat');
    if (-e $leg && open(my $fh, '<:encoding(UTF-8)', $leg)) {
        flock($fh, LOCK_SH);
        my $primera = 1;
        while (my $line = <$fh>) {
            $line =~ s/\r?\n$//;
            next if $line =~ /^\s*$/ || $line =~ /^\s*#/;
            if ($primera && $line =~ /^ID_PACIENTE\|/i) {
                $primera = 0;
                next;
            }
            $primera = 0;
            my @cols = split /\|/, $line, -1;
            push @all_rows, \@cols;
        }
        close($fh);
    }
    return \@all_rows;
}

# Helper inteligente: si es Administrador Global lee todos los tenants; si es usuario de org lee solo su bóveda
sub leer_pacientes_para_sesion {
    my ($sd, %opts) = @_;
    my $role   = (ref $sd eq 'HASH') ? ($sd->{role} // '') : '';
    my $id_emp = (ref $sd eq 'HASH') ? ($sd->{id_empresa} // '0') : ($sd // '0');
    if ($role eq 'Administrador Global' || $role eq 'Paciente') {
        return leer_todos_pacientes(%opts);
    }
    return leer_pacientes_tenant($id_emp, %opts);
}

# Busca un paciente por ID (usa id_empresa si se conoce; si no, resuelve vía índice portal O(1) o escaneo)
sub buscar_paciente_por_id {
    my ($id_pac, $id_empresa, %opts) = @_;
    return undef unless defined $id_pac && $id_pac ne '';
    my $dat_dir = resolver_dat_dir($opts{dat_dir});

    my $org_target = (defined $id_empresa && $id_empresa ne '' && $id_empresa ne '0')
        ? $id_empresa
        : resolver_tenant_por_id_paciente($id_pac, $dat_dir);

    if ($org_target ne '') {
        my $rows = leer_pacientes_tenant($org_target, dat_dir => $dat_dir);
        for my $r (@$rows) {
            return $r if defined $r->[0] && $r->[0] eq $id_pac;
        }
    }

    # Fallback: buscar en el índice si aún no se intentó o en todos los tenants
    my $idx_org = resolver_tenant_por_id_paciente($id_pac, $dat_dir);
    if ($idx_org ne '' && $idx_org ne $org_target) {
        my $rows = leer_pacientes_tenant($idx_org, dat_dir => $dat_dir);
        for my $r (@$rows) {
            return $r if defined $r->[0] && $r->[0] eq $id_pac;
        }
    }

    my $all = leer_todos_pacientes(dat_dir => $dat_dir);
    for my $r (@$all) {
        return $r if defined $r->[0] && $r->[0] eq $id_pac;
    }
    return undef;
}

# --- ÍNDICE GLOBAL LIGERO PARA PORTAL PACIENTE Y VALIDACIÓN QR ---
sub actualizar_indice_portal {
    my ($id_pac, $id_raiz, $correo, $estatus, $dat_dir) = @_;
    return unless defined $id_pac && $id_pac ne '';
    $dat_dir = resolver_dat_dir($dat_dir);
    my $idx_file = File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat');
    $correo  = lc(_clean_pipe($correo // ''));
    $correo  =~ s/^\s+|\s+$//g;
    $estatus = (defined $estatus && uc($estatus) eq 'INACTIVO') ? 'INACTIVO' : 'ACTIVO';
    $id_raiz = resolver_id_raiz_tenant($id_raiz, $dat_dir);

    my @lines = ();
    my $found = 0;
    if (-e $idx_file && open(my $fh, '<:encoding(UTF-8)', $idx_file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $ln, -1;
            if (($f[0] // '') eq $id_pac) {
                $found = 1;
                push @lines, join('|', $id_pac, $id_raiz, $correo, $estatus);
            } else {
                push @lines, $ln;
            }
        }
        close($fh);
    }
    unless ($found) {
        push @lines, join('|', $id_pac, $id_raiz, $correo, $estatus);
    }
    _atomic_write_lines($idx_file, INDICE_PORTAL_HEADER, \@lines);
}

sub eliminar_de_indice_portal {
    my ($id_pac, $dat_dir) = @_;
    return unless defined $id_pac && $id_pac ne '';
    $dat_dir = resolver_dat_dir($dat_dir);
    my $idx_file = File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat');
    return unless -e $idx_file;

    my @lines = ();
    if (open(my $fh, '<:encoding(UTF-8)', $idx_file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $ln, -1;
            next if ($f[0] // '') eq $id_pac;
            push @lines, $ln;
        }
        close($fh);
    }
    _atomic_write_lines($idx_file, INDICE_PORTAL_HEADER, \@lines);
}

sub purgar_tenant_indice_portal {
    my ($id_raiz, $dat_dir) = @_;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $idx_file = File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat');
    return unless -e $idx_file;

    my @lines = ();
    if (open(my $fh, '<:encoding(UTF-8)', $idx_file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $ln, -1;
            next if ($f[1] // '') eq $id_raiz;
            push @lines, $ln;
        }
        close($fh);
    }
    _atomic_write_lines($idx_file, INDICE_PORTAL_HEADER, \@lines);
}

sub reconstruir_indice_portal {
    my ($dat_dir) = @_;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $tenants_root = File::Spec->catdir($dat_dir, 'tenants');
    my @lines = ();
    my %seen  = ();

    if (-d $tenants_root && opendir(my $dh, $tenants_root)) {
        for my $entry (sort readdir($dh)) {
            next if $entry =~ /^\./;
            my $pf = File::Spec->catfile($tenants_root, $entry, 'pacientes.dat');
            next unless -e $pf;
            if (open(my $fh, '<:encoding(UTF-8)', $pf)) {
                flock($fh, LOCK_SH);
                while (my $ln = <$fh>) {
                    $ln =~ s/\r?\n$//;
                    next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
                    my @f = split /\|/, $ln, -1;
                    my $pid = $f[0] // '';
                    next if $pid eq '' || $seen{$pid}++;
                    my $cor = lc(_clean_pipe($f[5] // '')); $cor =~ s/^\s+|\s+$//g;
                    my $est = (defined $f[14] && uc($f[14]) eq 'INACTIVO') ? 'INACTIVO' : 'ACTIVO';
                    push @lines, join('|', $pid, $entry, $cor, $est);
                }
                close($fh);
            }
        }
        closedir($dh);
    }
    my $idx_file = File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat');
    _atomic_write_lines($idx_file, INDICE_PORTAL_HEADER, \@lines);
    return scalar(@lines);
}

sub buscar_tenants_por_correo {
    my ($correo, $dat_dir) = @_;
    $correo = lc($correo // '');
    $correo =~ s/^\s+|\s+$//g;
    return [] if $correo eq '';
    $dat_dir = resolver_dat_dir($dat_dir);
    my $idx_file = File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat');
    my @matches = ();
    if (-e $idx_file && open(my $fh, '<:encoding(UTF-8)', $idx_file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $ln, -1;
            if (lc($f[2] // '') eq $correo) {
                push @matches, { id_paciente => $f[0], id_org => $f[1], estatus => $f[3] // 'ACTIVO' };
            }
        }
        close($fh);
    }
    return \@matches;
}

sub resolver_tenant_por_id_paciente {
    my ($id_pac, $dat_dir) = @_;
    return '' unless defined $id_pac && $id_pac ne '';
    $dat_dir = resolver_dat_dir($dat_dir);
    my $idx_file = File::Spec->catfile($dat_dir, 'indice_pacientes_portal.dat');
    if (-e $idx_file && open(my $fh, '<:encoding(UTF-8)', $idx_file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $ln, -1;
            if (($f[0] // '') eq $id_pac) {
                close($fh);
                return $f[1] // '';
            }
        }
        close($fh);
    }
    return '';
}

# --- ESPEJO TRANSITORIO LIGERO EN dat/pacientes.dat (SOLO MIENTRAS OLEADAS 2-4 TERMINAN) ---
sub _mirror_legacy_append {
    my ($dat_dir, $linea_str) = @_;
    return unless MIRROR_LEGACY_PACIENTES;
    my $leg = File::Spec->catfile($dat_dir, 'pacientes.dat');
    return unless -e $leg;
    if (open(my $fh, '>>:encoding(UTF-8)', $leg)) {
        flock($fh, LOCK_EX);
        print $fh "$linea_str\n";
        close($fh);
    }
}

sub _mirror_legacy_upsert_or_delete {
    my ($dat_dir, $id_pac, $new_line_or_undef) = @_;
    return unless MIRROR_LEGACY_PACIENTES && defined $id_pac && $id_pac ne '';
    my $leg = File::Spec->catfile($dat_dir, 'pacientes.dat');
    return unless -e $leg;

    my @lines = ();
    my $found = 0;
    if (open(my $fh, '<:encoding(UTF-8)', $leg)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @f = split /\|/, $ln, -1;
            if (($f[0] // '') eq $id_pac) {
                $found = 1;
                push @lines, $new_line_or_undef if defined $new_line_or_undef;
            } else {
                push @lines, $ln;
            }
        }
        close($fh);
    }
    if (!$found && defined $new_line_or_undef) {
        push @lines, $new_line_or_undef;
    }
    _atomic_write_lines($leg, PACIENTES_HEADER, \@lines);
}

# --- ESCRITURA DE PACIENTES POR TENANT ---
sub guardar_paciente_tenant {
    my ($id_empresa, $linea_str, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $rutas   = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir, auto_create => 1);

    if (open(my $fh, '>>:encoding(UTF-8)', $rutas->{pacientes})) {
        flock($fh, LOCK_EX);
        print $fh "$linea_str\n";
        close($fh);
    } else {
        die "No se pudo escribir en $rutas->{pacientes}: $!";
    }

    my @f = split /\|/, $linea_str, -1;
    if (@f >= 6 && ($f[0] // '') ne '') {
        actualizar_indice_portal($f[0], $rutas->{id_raiz}, $f[5] // '', $f[14] // 'ACTIVO', $dat_dir)
            unless $opts{skip_index};
    }

    if ($rutas->{es_tenant} && !$opts{skip_mirror}) {
        _mirror_legacy_append($dat_dir, $linea_str);
    }
    return 1;
}

sub actualizar_pacientes_tenant {
    my ($id_empresa, $lines_ref, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $rutas   = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir, auto_create => 1);

    my $ok = _atomic_write_lines($rutas->{pacientes}, PACIENTES_HEADER, $lines_ref);
    return 0 unless $ok;

    if (defined $opts{sync_id} && defined $opts{sync_line}) {
        my @f = split /\|/, $opts{sync_line}, -1;
        actualizar_indice_portal($opts{sync_id}, $rutas->{id_raiz}, $f[5] // '', $f[14] // 'ACTIVO', $dat_dir)
            unless $opts{skip_index};
        if ($rutas->{es_tenant} && !$opts{skip_mirror}) {
            _mirror_legacy_upsert_or_delete($dat_dir, $opts{sync_id}, $opts{sync_line});
        }
    } elsif (defined $opts{delete_id}) {
        eliminar_de_indice_portal($opts{delete_id}, $dat_dir) unless $opts{skip_index};
        if ($rutas->{es_tenant} && !$opts{skip_mirror}) {
            _mirror_legacy_upsert_or_delete($dat_dir, $opts{delete_id}, undef);
        }
    }
    return 1;
}

sub eliminar_paciente_de_tenant {
    my ($id_empresa, $id_pac, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $rutas   = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir);

    for my $spec (
        [ $rutas->{pacientes},    PACIENTES_HEADER ],
        [ $rutas->{antecedentes}, ANTECEDENTES_HEADER ],
        [ $rutas->{domicilio},    DOMICILIO_HEADER ],
    ) {
        my ($fp, $hdr) = @$spec;
        next unless -e $fp;
        my @kept = ();
        if (open(my $fh, '<:encoding(UTF-8)', $fp)) {
            flock($fh, LOCK_SH);
            while (my $ln = <$fh>) {
                $ln =~ s/\r?\n$//;
                next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
                my @f = split /\|/, $ln, -1;
                next if ($f[0] // '') eq $id_pac;
                push @kept, $ln;
            }
            close($fh);
        }
        _atomic_write_lines($fp, $hdr, \@kept);
    }

    eliminar_de_indice_portal($id_pac, $dat_dir);
    if ($rutas->{es_tenant} && !$opts{skip_mirror}) {
        _mirror_legacy_upsert_or_delete($dat_dir, $id_pac, undef);
    }
    return 1;
}

# --- ANTECEDENTES Y DOMICILIO POR TENANT ---
sub leer_antecedentes_tenant {
    my ($id_empresa, $filter_ids_ref, %opts) = @_;
    my $rutas = resolver_rutas_pacientes($id_empresa, %opts);
    my $path  = $rutas->{antecedentes};
    my %map   = ();
    return \%map unless -e $path;

    if (open(my $fh, '<:encoding(UTF-8)', $path)) {
        flock($fh, LOCK_SH);
        my $json_dec = JSON::PP->new;
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @av = split /\|/, $ln, -1;
            next unless @av >= 3;
            my $pid = $av[0] // '';
            next if $pid eq '';
            next if ref $filter_ids_ref eq 'HASH' && !exists $filter_ids_ref->{$pid};

            my $json_raw = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : $av[2];
            my $obj = eval { $json_dec->decode($json_raw) } || eval { JSON::PP->new->utf8(1)->decode($json_raw) };
            next unless ref $obj eq 'HASH';
            $map{$pid} = {
                tutor => _utf8($av[1] // ''),
                obj   => $obj,
                fecha => $av[-1] // '',
            };
        }
        close($fh);
    }
    return \%map;
}

sub cargar_antecedentes_paciente_tenant {
    my ($id_empresa, $id_pac, %opts) = @_;
    return ('', {}) unless defined $id_pac && $id_pac ne '';
    my $map = leer_antecedentes_tenant($id_empresa, { $id_pac => 1 }, %opts);
    if (exists $map->{$id_pac}) {
        return ($map->{$id_pac}->{tutor}, $map->{$id_pac}->{obj});
    }
    return ('', {});
}

sub guardar_antecedentes_tenant {
    my ($id_empresa, $id_pac, $tutor, $obj, %opts) = @_;
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $rutas   = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir, auto_create => 1);
    my $file    = $rutas->{antecedentes};

    my $json_str = eval { JSON::PP->new->encode($obj || {}) } || '{}';
    $json_str =~ s/\r?\n//g;
    my $tutor_clean  = _clean_pipe($tutor // '');
    my $fecha_actual = strftime("%Y-%m-%d %H:%M:%S", localtime);
    my $new_line     = "$id_pac|$tutor_clean|$json_str|$fecha_actual";

    if ($opts{append_only} && -e $file && !-z $file) {
        if (open(my $out, '>>:encoding(UTF-8)', $file)) {
            flock($out, LOCK_EX);
            print $out "$new_line\n";
            close($out);
            return 1;
        }
    }

    my @lines = ();
    my $found = 0;
    if (-e $file && open(my $fh, '<:encoding(UTF-8)', $file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @v = split /\|/, $ln, -1;
            if (($v[0] // '') eq $id_pac) {
                $found = 1;
                push @lines, $new_line;
            } else {
                push @lines, $ln;
            }
        }
        close($fh);
    }
    push @lines, $new_line unless $found;
    return _atomic_write_lines($file, ANTECEDENTES_HEADER, \@lines);
}

sub cargar_domicilio_paciente_tenant {
    my ($id_empresa, $id_pac, %opts) = @_;
    my $empty = { cp => '', entidad => '', municipio => '', colonia => '', calle => '', num_ext => '', num_int => '' };
    return $empty unless defined $id_pac && $id_pac ne '';
    my $rutas = resolver_rutas_pacientes($id_empresa, %opts);
    my $file  = $rutas->{domicilio};
    return $empty unless -e $file;

    if (open(my $fh, '<:encoding(UTF-8)', $file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @dv = split /\|/, $ln, -1;
            if (@dv >= 8 && ($dv[0] // '') eq $id_pac) {
                close($fh);
                return {
                    cp        => $dv[1] // '',
                    entidad   => $dv[2] // '',
                    municipio => $dv[3] // '',
                    colonia   => $dv[4] // '',
                    calle     => $dv[5] // '',
                    num_ext   => $dv[6] // '',
                    num_int   => $dv[7] // '',
                };
            }
        }
        close($fh);
    }
    return $empty;
}

sub guardar_domicilio_tenant {
    my ($id_empresa, $id_pac, $dom_obj, %opts) = @_;
    return 0 unless defined $id_pac && $id_pac ne '';
    my $dat_dir = resolver_dat_dir($opts{dat_dir});
    my $rutas   = resolver_rutas_pacientes($id_empresa, dat_dir => $dat_dir, auto_create => 1);
    my $file    = $rutas->{domicilio};

    $dom_obj = {} unless ref $dom_obj eq 'HASH';
    my @vals = map { _clean_pipe($dom_obj->{$_} // '') } qw(cp entidad municipio colonia calle num_ext num_int);
    my $fecha_actual = strftime("%Y-%m-%d %H:%M:%S", localtime);
    my $new_line     = join('|', $id_pac, @vals, $fecha_actual);

    my @lines = ();
    my $found = 0;
    if (-e $file && open(my $fh, '<:encoding(UTF-8)', $file)) {
        flock($fh, LOCK_SH);
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my @v = split /\|/, $ln, -1;
            if (($v[0] // '') eq $id_pac) {
                $found = 1;
                push @lines, $new_line;
            } else {
                push @lines, $ln;
            }
        }
        close($fh);
    }
    push @lines, $new_line unless $found;
    return _atomic_write_lines($file, DOMICILIO_HEADER, \@lines);
}

sub purgar_boveda_tenant {
    my ($id_org, $dat_dir) = @_;
    $dat_dir = resolver_dat_dir($dat_dir);
    my $id_raiz = resolver_id_raiz_tenant($id_org, $dat_dir);
    my $t_dir   = File::Spec->catdir($dat_dir, 'tenants', $id_raiz);

    my @ids = ();
    my $t_pac = File::Spec->catfile($t_dir, 'pacientes.dat');
    if (-e $t_pac && open(my $fh, '<:encoding(UTF-8)', $t_pac)) {
        while (my $ln = <$fh>) {
            $ln =~ s/\r?\n$//;
            next if $ln =~ /^\s*$/ || $ln =~ /^ID_PACIENTE\|/i;
            my ($pid) = split /\|/, $ln, 2;
            push @ids, $pid if defined $pid && $pid ne '';
        }
        close($fh);
    }

    remove_tree($t_dir) if -d $t_dir;
    purgar_tenant_indice_portal($id_raiz, $dat_dir);
    return \@ids;
}

1;
