package utils::org_branding_utils;
use strict;
use warnings;
use utf8;
use File::Spec;
use File::Basename qw(dirname);
use Cwd qw(abs_path);
use FindBin;
use Digest::SHA qw(sha256_hex);
use Encode qw(encode_utf8);

# ==============================================================================
# OSpulso / SDM 2.0 - Helper Canónico de Identidad Organizacional, Médico y QR
# Single Source of Truth (Cero Hardcodes Demo en Documentos Clínicos)
# ==============================================================================

sub _clean_val {
    my ($v) = @_;
    return '' unless defined $v;
    $v =~ s/\x00//g;
    $v =~ s/^\s+|\s+$//g;
    return '' if $v =~ /^(No aplica|N\/A|null|undefined|-)$/i;
    return $v;
}

sub escape_html {
    my ($s) = @_;
    return '' unless defined $s;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    $s =~ s/'/&#39;/g;
    return $s;
}

sub _root_dir {
    my $dir = abs_path(File::Spec->catdir(dirname(__FILE__), '..'));
    return $dir if defined $dir && -d $dir;
    return File::Spec->catdir($FindBin::Bin, '..');
}

# Cargar configuración clave=valor de dat/negocios_config.dat para una organización
sub _cargar_negocio_config {
    my ($id_org) = @_;
    my %cfg;
    return \%cfg unless defined $id_org && $id_org ne '';
    my $cfg_file = File::Spec->catfile(_root_dir(), 'dat', 'negocios_config.dat');
    if (-e $cfg_file && open(my $fh, '<:encoding(UTF-8)', $cfg_file)) {
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/ || $line =~ /^#/;
            my @f = split /\|/, $line, -1;
            next unless @f >= 3;
            my $f0 = _clean_val($f[0]);
            if ($f0 eq $id_org) {
                my $k = _clean_val($f[1]);
                my $v = _clean_val($f[2]);
                $cfg{$k} = $v if $k ne '';
            }
        }
        close($fh);
    }
    return \%cfg;
}

# Resolver logo físico seguro (relativo a api/ o views/: ../...)
sub _resolver_logo_url {
    my ($raw_logo, $prefix) = @_;
    $prefix = '../' unless defined $prefix;
    my $clean = _clean_val($raw_logo);
    return "${prefix}favicon/favicon.svg" unless $clean ne '';
    return $clean if $clean =~ m{^https?://}i;

    my $rel = $clean;
    $rel =~ s{^\.\./}{};
    $rel =~ s{^/+}{};
    my $abs = File::Spec->catfile(_root_dir(), split('/', $rel));
    if (-f $abs) {
        return "${prefix}${rel}";
    }
    return "${prefix}favicon/favicon.svg";
}

# Cargar branding real de la organización desde dat/negocios.dat (+ herencia de matriz si es sucursal)
sub cargar_branding_org {
    my ($id_empresa, $id_sucursal, $prefix) = @_;
    $id_empresa  = defined $id_empresa  ? "$id_empresa"  : '';
    $id_sucursal = defined $id_sucursal ? "$id_sucursal" : '';
    $id_empresa  =~ s/^\s+|\s+$//g;
    $id_sucursal =~ s/^\s+|\s+$//g;
    if ($id_empresa =~ /^([^:]+):(.*)$/) {
        $id_empresa  = $1;
        $id_sucursal = $2 if $id_sucursal eq '' && $2 ne '' && $2 ne '0';
    }
    $prefix = '../' unless defined $prefix;

    my $neg_file = File::Spec->catfile(_root_dir(), 'dat', 'negocios.dat');
    my %by_id;
    my $first_valid_id = '';

    if (-e $neg_file && open(my $fh, '<:encoding(UTF-8)', $neg_file)) {
        my $hdr = <$fh>;
        while (my $line = <$fh>) {
            $line =~ s/\x00//g;
            chomp $line;
            next if $line =~ /^\s*$/;
            my @r = split /\|/, $line, -1;
            my $rid = _clean_val($r[0]);
            next if $rid eq '' || $rid =~ /^ID$/i;
            $by_id{$rid} = \@r;
            $first_valid_id = $rid if $first_valid_id eq '' && $rid ne '0';
        }
        close($fh);
    }

    my $row_main   = ($id_empresa ne '' && exists $by_id{$id_empresa}) ? $by_id{$id_empresa} : undef;
    my $row_branch = ($id_sucursal ne '' && $id_sucursal ne '0' && exists $by_id{$id_sucursal}) ? $by_id{$id_sucursal} : undef;

    if (!$row_main && $row_branch) {
        $row_main = $row_branch;
    }
    if (!$row_main && $first_valid_id ne '' && exists $by_id{$first_valid_id}) {
        $row_main = $by_id{$first_valid_id};
    }

    # Si row_main es una sucursal con ID_MATRIZ > 0, heredar campos faltantes de la matriz
    my $row_parent;
    if ($row_main) {
        my $id_mat = _clean_val($row_main->[2]);
        if ($id_mat ne '' && $id_mat ne '0' && exists $by_id{$id_mat}) {
            $row_parent = $by_id{$id_mat};
        }
    }

    my $pick = sub {
        my ($idx) = @_;
        for my $src ($row_branch, $row_main, $row_parent) {
            next unless $src;
            my $val = _clean_val($src->[$idx]);
            return $val if $val ne '';
        }
        return '';
    };

    my $org_id         = $row_main ? _clean_val($row_main->[0]) : ($id_empresa || '');
    my $nombre_negocio = $row_main ? (_clean_val($row_main->[1]) || ($row_parent ? _clean_val($row_parent->[1]) : '')) : '';
    $nombre_negocio    = 'Organización Médica' if $nombre_negocio eq '';

    my $sede = '';
    if ($row_branch && $row_main && _clean_val($row_branch->[0]) ne _clean_val($row_main->[0])) {
        my $nom_suc = _clean_val($row_branch->[1]);
        $sede = $nom_suc if $nom_suc ne '' && lc($nom_suc) ne lc($nombre_negocio);
    }

    my $calle     = $pick->(6);
    my $telefono  = $pick->(7);
    my $email     = $pick->(8);
    my $logo_raw  = $pick->(9);
    my $rfc       = $pick->(10);
    my $razon     = $pick->(11);
    my $cp        = $pick->(14);
    my $entidad   = $pick->(15);
    my $municipio = $pick->(16);
    my $colonia   = $pick->(17);
    my $clues     = $pick->(18);
    $clues = '' if $clues eq '0';

    my @dir_parts;
    push @dir_parts, $calle if $calle ne '';
    push @dir_parts, "Col. $colonia" if $colonia ne '' && ($calle eq '' || $calle !~ /\Q$colonia\E/i);
    push @dir_parts, $municipio if $municipio ne '' && ($calle eq '' || $calle !~ /\Q$municipio\E/i);
    push @dir_parts, $entidad if $entidad ne '' && ($calle eq '' || $calle !~ /\Q$entidad\E/i);
    push @dir_parts, "C.P. $cp" if $cp ne '' && ($calle eq '' || $calle !~ /\Q$cp\E/i);
    my $domicilio = join(', ', @dir_parts);

    my $cfg = _cargar_negocio_config($org_id);
    my $tipo_org = $cfg->{TIPO_ORGANIZACION} || '';
    if ($tipo_org eq '') {
        $tipo_org = ($clues ne '') ? 'Clínica' : 'Consultorio Privado';
    }
    my $licencia_ssa = $cfg->{LICENCIA_SANITARIA} || '';
    $sede = $cfg->{SEDE} if $sede eq '' && ($cfg->{SEDE} || '') ne '';

    return {
        id                => $org_id,
        nombre_negocio    => $nombre_negocio,
        razon_social      => $razon,
        rfc               => $rfc,
        clues             => $clues,
        licencia_ssa      => $licencia_ssa,
        sede              => $sede,
        domicilio         => $domicilio,
        calle             => $calle,
        colonia           => $colonia,
        municipio         => $municipio,
        entidad           => $entidad,
        cp                => $cp,
        telefono          => $telefono,
        email             => $email,
        logo_url          => _resolver_logo_url($logo_raw, $prefix),
        tipo_organizacion => $tipo_org,
        es_consultorio    => ($clues eq '' || $tipo_org =~ /Consultorio/i) ? 1 : 0,
    };
}

# Cargar datos reales del médico desde dat/usuarios.dat + dat/especialidades.dat
sub cargar_datos_medico {
    my ($id_medico, $fallback_usuario, $prefix) = @_;
    $id_medico        = defined $id_medico        ? "$id_medico"        : '';
    $fallback_usuario = defined $fallback_usuario ? "$fallback_usuario" : '';
    $id_medico        =~ s/^\s+|\s+$//g;
    $fallback_usuario =~ s/^\s+|\s+$//g;
    $prefix = '../' unless defined $prefix;

    my %med = (
        id                => $id_medico,
        nombre            => '',
        nombre_con_titulo => '',
        iniciales         => 'MD',
        correo            => '',
        rol               => '',
        id_negocio        => '',
        id_espe           => '',
        especialidad      => '',
        cedula_prof       => '',
        consultorio       => '',
        firma_url         => '',
    );

    my $usr_file = File::Spec->catfile(_root_dir(), 'dat', 'usuarios.dat');
    if (-e $usr_file && open(my $fh, '<:encoding(UTF-8)', $usr_file)) {
        my $hdr = <$fh>;
        while (my $line = <$fh>) {
            $line =~ s/\x00//g;
            chomp $line;
            next if $line =~ /^\s*$/;
            my @u = split /!/, $line, -1;
            my $uid = _clean_val($u[0]);
            next if $uid eq '' || $uid =~ /^id$/i;

            my $doc_fmt = ($uid =~ /^\d+$/) ? ('DOC-' . sprintf('%03d', $uid)) : '';
            my $match = 0;
            if ($id_medico ne '' && ($uid eq $id_medico || ($doc_fmt ne '' && $doc_fmt eq $id_medico))) {
                $match = 1;
            } elsif ($id_medico eq '' && $fallback_usuario ne '' && (lc(_clean_val($u[2])) eq lc($fallback_usuario) || lc(_clean_val($u[1])) eq lc($fallback_usuario))) {
                $match = 1;
            }
            next unless $match;

            $med{id}          = $uid;
            $med{nombre}      = _clean_val($u[1]);
            $med{correo}      = _clean_val($u[2]);
            $med{rol}         = _clean_val($u[5]);
            $med{id_negocio}  = _clean_val($u[6]);
            $med{id_espe}     = _clean_val($u[7]);
            my $ced           = _clean_val($u[9]);
            $med{cedula_prof} = ($ced ne '' && $ced ne '0') ? $ced : '';
            $med{consultorio} = _clean_val($u[10]);

            my $firma_raw = _clean_val($u[11]);
            if ($firma_raw ne '') {
                my $rel = $firma_raw;
                $rel =~ s{^\.\./}{};
                $rel =~ s{^/+}{};
                my $abs = File::Spec->catfile(_root_dir(), split('/', $rel));
                $med{firma_url} = "${prefix}${rel}" if -f $abs;
            }
            last;
        }
        close($fh);
    }

    if ($med{nombre} eq '') {
        $med{nombre} = $fallback_usuario ne '' ? $fallback_usuario : 'Médico Tratante';
    }

    # Evitar doble prefijo Dr(a).
    my $limpio = $med{nombre};
    $limpio =~ s/^(?:Dr(?:\(a\))?\.?|Dra\.?|Doctor(?:a)?)\s+//i;
    $med{nombre}            = $limpio;
    $med{nombre_con_titulo} = ($med{nombre} ne '' && $med{nombre} ne 'Médico Tratante')
        ? "Dr(a). $med{nombre}"
        : 'Médico Tratante';

    my @palabras = grep { length($_) > 0 } split(/\s+/, $med{nombre});
    if (@palabras >= 2) {
        $med{iniciales} = uc(substr($palabras[0], 0, 1) . substr($palabras[1], 0, 1));
    } elsif (@palabras == 1) {
        $med{iniciales} = uc(substr($palabras[0], 0, 2));
    }

    # Resolver especialidad real desde dat/especialidades.dat
    if ($med{id_espe} ne '' && $med{id_espe} ne '0') {
        my $esp_file = File::Spec->catfile(_root_dir(), 'dat', 'especialidades.dat');
        if (-e $esp_file && open(my $fhe, '<:encoding(UTF-8)', $esp_file)) {
            <$fhe>;
            while (my $le = <$fhe>) {
                chomp $le;
                next if $le =~ /^\s*$/;
                my @e = split /\|/, $le, -1;
                if (_clean_val($e[0]) eq $med{id_espe}) {
                    $med{especialidad} = _clean_val($e[1]);
                    last;
                }
            }
            close($fhe);
        }
    }
    $med{especialidad} ||= 'Medicina General';

    return \%med;
}

# Token determinístico anti-enumeración (16 hex) y URL pública de validación en ospulso.com
sub generar_token_qr_doc {
    my ($tipo, $folio, $id_paciente, $hash_base) = @_;
    $tipo        //= 'DOC';
    $folio       //= '';
    $id_paciente //= '';
    $hash_base   //= '';
    my $seed = join('|', 'OSPULSO-NOM024-QR', uc($tipo), $folio, $id_paciente, $hash_base);
    return uc(substr(sha256_hex(encode_utf8($seed)), 0, 16));
}

sub construir_url_qr_publico {
    my ($tipo, $folio, $id_paciente, $hash_base) = @_;
    $tipo  = uc($tipo || 'RECETA');
    $folio //= '';
    my $tok = generar_token_qr_doc($tipo, $folio, $id_paciente, $hash_base);
    my $enc_folio = $folio;
    $enc_folio =~ s/([^A-Za-z0-9\-_.~])/sprintf("%%%02X", ord($1))/ge;
    return "https://ospulso.com/views/validar_documento.pl?tipo=${tipo}&folio=${enc_folio}&v=${tok}";
}

# Enmascaramiento LFPDPPP para vista pública sin login
sub enmascarar_nombre_paciente {
    my ($nombre) = @_;
    $nombre = _clean_val($nombre);
    return 'P***' if $nombre eq '';
    my @parts = grep { length($_) > 0 } split(/\s+/, $nombre);
    my @masked = map {
        my $w = $_;
        length($w) <= 1 ? $w : (substr($w, 0, 1) . ('*' x (length($w) > 4 ? 3 : length($w) - 1)))
    } @parts;
    return join(' ', @masked);
}

sub enmascarar_curp {
    my ($curp) = @_;
    $curp = _clean_val($curp);
    return 'No registrada' if $curp eq '';
    return length($curp) > 4 ? ('**************' . substr($curp, -4)) : '****';
}

# Validar return_url seguro (sin open-redirect), preservando query string y #ancla
sub sanear_return_url {
    my ($raw_url, $fallback_url) = @_;
    $fallback_url ||= '../views/render_expediente_clinico.pl';
    return $fallback_url unless defined $raw_url && $raw_url ne '';
    my $u = $raw_url;
    $u =~ s/[\r\n\x00]//g;
    $u =~ s/^\s+|\s+$//g;

    # Bloquear esquemas peligrosos o protocol-relative externos
    return $fallback_url if $u =~ m{^(?:javascript|data|vbscript):}i;
    return $fallback_url if $u =~ m{^//};

    # Si viene URL absoluta http(s), convertir solo si contiene /views/ o /api/
    if ($u =~ m{^https?://[^/]+(/.*)$}i) {
        my $path_part = $1;
        if ($path_part =~ m{/(views/[^"'<>]+)$}) {
            return "../$1";
        }
        return $fallback_url;
    }

    # Permitir rutas relativas seguras hacia views/
    if ($u =~ m{^(?:\.\./)?views/[A-Za-z0-9_\-\.]+\.pl(?:\?[A-Za-z0-9_\-=&%.\+]*?)?(?:#[A-Za-z0-9_\-]+)?$}) {
        $u = "../$u" if $u =~ m{^views/};
        return $u;
    }
    if ($u =~ m{^[A-Za-z0-9_\-]+\.pl(?:\?[A-Za-z0-9_\-=&%.\+]*?)?(?:#[A-Za-z0-9_\-]+)?$}) {
        return "../views/$u";
    }

    return $fallback_url;
}

1;
