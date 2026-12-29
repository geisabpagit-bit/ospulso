package utils::finanzas_control_utils;

use strict;
use warnings;
use utf8;
use Exporter 'import';
use File::Spec;
use JSON qw(decode_json);
use Encode qw(encode_utf8 decode_utf8 is_utf8);

our @EXPORT_OK = qw(
    reparar_utf8
    es_categoria_reembolso_control
    es_categoria_honorarios
    es_origen_caja_fisica
    es_item_deposito_control
    clasificar_recibo_deposito_control
    extraer_folios_de_texto
    construir_indice_reembolsos_control
    construir_indice_recibos_liquidados_honorarios
    cargar_indice_catalogo_consultas
    resolver_honorario_recibo
    normalizar_folio_corto
);

sub reparar_utf8 {
    my ($str) = @_;
    return '' unless defined $str;
    # Repara hasta 2 capas de doble codificación UTF-8 (ej. C3 83 C2 93 -> Ó, C3 83 C2 89 -> É)
    # Priorizando iso-8859-1 (latin1) estricto (FB_CROAK) para preservar bytes 0x80..0x9F como Ó/É/Ñ,
    # y cp1252 estricto como respaldo para mojibake proveniente de Windows-1252 (ej. Ã“ con U+201C).
    for (1 .. 2) {
        last unless (
            $str =~ /[\x{00C2}\x{00C3}][\x{0080}-\x{00BF}]/
            || $str =~ /[ÃÂ][\x{2018}-\x{203A}\x{0152}\x{0153}\x{0160}\x{0161}\x{0178}\x{017D}\x{017E}\x{0192}\x{02C6}\x{02DC}\x{2122}\x{0080}-\x{00BF}]/
        );
        my $fixed;
        eval {
            require Encode;
            my $bytes = Encode::encode('iso-8859-1', $str, Encode::FB_CROAK());
            $fixed    = Encode::decode('UTF-8', $bytes, Encode::FB_CROAK());
        };
        if (!defined $fixed || $@) {
            $fixed = undef;
            eval {
                require Encode;
                my $bytes = Encode::encode('cp1252', $str, Encode::FB_CROAK());
                $fixed    = Encode::decode('UTF-8', $bytes, Encode::FB_CROAK());
            };
        }
        if (defined $fixed && $fixed ne '' && $fixed ne $str) {
            $str = $fixed;
        } else {
            last;
        }
    }
    return $str;
}

sub normalizar_folio_corto {
    my ($folio) = @_;
    return '' unless defined $folio;
    $folio =~ s/^\s+|\s+$//g;
    $folio =~ s/^#//;
    if ($folio =~ /([^-]+)$/) {
        my $tail = $1;
        $tail =~ s/^0+//;
        return $tail if $tail ne '';
    }
    return $folio;
}

sub es_categoria_reembolso_control {
    my ($nombre) = @_;
    return 0 unless defined $nombre && $nombre ne '';
    my $n = reparar_utf8($nombre);
    return ($n =~ /re{1,2}mbolso.*control/i || $n =~ /devoluci[oó]n.*control/i) ? 1 : 0;
}

sub es_categoria_honorarios {
    my ($nombre) = @_;
    return 0 unless defined $nombre && $nombre ne '';
    my $n = reparar_utf8($nombre);
    return (
        $n =~ /honorarios/i
        || $n =~ /consultas?\s*especialidad/i
        || $n =~ /consultas?\s*generales?/i
    ) ? 1 : 0;
}

sub es_origen_caja_fisica {
    my ($origen_nombre) = @_;
    my $o = lc(reparar_utf8($origen_nombre // ''));
    $o =~ s/^\s+|\s+$//g;
    return 1 if ($o eq '' || $o eq 'no especificado' || $o eq 'desconocido');
    return 0 if ($o =~ /administraci[oó]n|administracion|transferencia|tarjeta|banco|bancaria|cheque|terminal|spei|dep[oó]sito\s+banc/);
    return 1 if ($o =~ /efectivo|caja/);
    return 0;
}

sub es_item_deposito_control {
    my ($texto) = @_;
    return 0 unless defined $texto && $texto ne '';
    my $t = reparar_utf8($texto);

    # Exclusiones clínicas estrictas (evitar falsos positivos médicos)
    return 0 if $t =~ /rx\s+de\s+control|control\s+rx|control\s+prenatal|control\s+de\s+ni[ñn]o|control\s+de\s+peso|control\s+m[eé]dico|consulta.*control|control\s+de\s+glucosa|control\s+de\s+presi[oó]n|control\s+post|control\s+de\s+embarazo/i;

    return 1 if $t =~ /dep[oó]sito.*(?:control|ctrl)/i;
    return 1 if $t =~ /(?:control|ctrl)\s*(?:de\s*)?(?:t\.?\s*v\.?|televisi[oó]n|aire|a\/?c|clima)/i;
    return 1 if $t =~ /re{1,2}mbolso\s+de\s+controles?/i;
    return 1 if $t =~ /devoluci[oó]n\s+de\s+controles?/i;
    return 0;
}

sub _decode_items_json {
    my ($raw) = @_;
    return [] unless defined $raw && $raw ne '' && $raw ne '[]';
    my $arr;
    eval { $arr = decode_json($raw); };
    if ($@ || ref($arr) ne 'ARRAY') {
        eval { $arr = decode_json(encode_utf8($raw)); };
    }
    return (ref($arr) eq 'ARRAY') ? $arr : [];
}

sub clasificar_recibo_deposito_control {
    my ($concepto_hdr, $items_raw, $total_abonos) = @_;
    my $monto_total = defined $total_abonos ? $total_abonos : 0;
    $monto_total =~ s/[^\d\.]//g;
    $monto_total = ($monto_total eq '') ? 0 : ($monto_total + 0);

    my $items = _decode_items_json($items_raw);
    my $sum_ctrl  = 0;
    my $sum_otros = 0;
    my $has_ctrl  = 0;
    my @ctrl_desc = ();
    my $habitacion = '';

    for my $it (@$items) {
        next unless ref($it) eq 'HASH';
        my $nom = reparar_utf8($it->{nombre} || $it->{concepto} || $it->{descripcion} || '');
        $nom =~ s/^\s+|\s+$//g;

        my $precio = defined $it->{precio_paciente} ? $it->{precio_paciente} : ($it->{precio} // 0);
        $precio =~ s/[^\d\.]//g if defined $precio;
        $precio = (defined $precio && $precio ne '') ? ($precio + 0) : 0;

        my $cant = defined $it->{cantidad} ? $it->{cantidad} : 1;
        $cant =~ s/[^\d\.]//g if defined $cant;
        $cant = (defined $cant && $cant ne '' && $cant > 0) ? ($cant + 0) : 1;

        my $iva = defined $it->{iva_monto} ? $it->{iva_monto} : 0;
        $iva =~ s/[^\d\.]//g if defined $iva;
        $iva = (defined $iva && $iva ne '') ? ($iva + 0) : 0;

        my $sub = ($precio * $cant) + $iva;

        if (!$habitacion && $nom =~ /\b(?:HAB(?:ITACI[OÓ]N)?\.?)\s*[-\s#]*(\d+[A-Z]?)\b/i) {
            $habitacion = "HAB $1";
        }

        if (es_item_deposito_control($nom)) {
            $has_ctrl = 1;
            $sum_ctrl += $sub;
            push @ctrl_desc, $nom if $nom ne '';
        } else {
            $sum_otros += $sub;
        }
    }

    if (!$has_ctrl && (!@$items || $sum_otros == 0)) {
        if (es_item_deposito_control($concepto_hdr)) {
            $has_ctrl  = 1;
            $sum_ctrl  = $monto_total;
            push @ctrl_desc, reparar_utf8($concepto_hdr);
            if (!$habitacion && ($concepto_hdr // '') =~ /\b(?:HAB(?:ITACI[OÓ]N)?\.?)\s*[-\s#]*(\d+[A-Z]?)\b/i) {
                $habitacion = "HAB $1";
            }
        }
    }

    if (!$has_ctrl) {
        return {
            es_deposito_control => 0,
            es_mixto            => 0,
            monto_control       => 0,
            monto_operativo     => $monto_total,
            habitacion          => '',
            detalle             => ''
        };
    }

    # Si los otros renglones son notas en $0 (ej. "HAB 10" con precio $0), el recibo es 100% custodia
    my $es_mixto = ($sum_otros > 0.009) ? 1 : 0;
    my ($monto_control, $monto_operativo);

    if (!$es_mixto) {
        $monto_control   = $monto_total;
        $monto_operativo = 0;
    } else {
        $monto_control   = ($sum_ctrl > $monto_total) ? $monto_total : $sum_ctrl;
        $monto_operativo = $monto_total - $monto_control;
        $monto_operativo = 0 if $monto_operativo < 0.005;
    }

    return {
        es_deposito_control => 1,
        es_mixto            => $es_mixto,
        monto_control       => sprintf("%.2f", $monto_control) + 0,
        monto_operativo     => sprintf("%.2f", $monto_operativo) + 0,
        habitacion          => $habitacion,
        detalle             => join(' + ', @ctrl_desc) || 'Depósito de Control'
    };
}

sub extraer_folios_de_texto {
    my ($texto) = @_;
    return () unless defined $texto && $texto ne '';
    my %seen;
    my @folios;

    # 1. Patrón estructurado "(Recibos: #30781, #30780)"
    if ($texto =~ /Recibos:\s*#?([0-9,\s#\/]+)/i) {
        my $blk = $1;
        while ($blk =~ /(\d{4,7})/g) {
            my $f = normalizar_folio_corto($1);
            push @folios, $f if $f ne '' && !$seen{$f}++;
        }
    }

    # 2. Patrón "F-29392/29405", "F:28807", "F#30321", "FOLIO: 30690"
    while ($texto =~ /(?:FOLIOS?|F)\s*[:#\-\.]?\s*(\d{4,7}(?:\s*[\/,#-]\s*\d{4,7})*)/ig) {
        my $blk = $1;
        while ($blk =~ /(\d{4,7})/g) {
            my $f = normalizar_folio_corto($1);
            push @folios, $f if $f ne '' && !$seen{$f}++;
        }
    }

    # 3. Patrón simple al inicio "29116/ HAB 10" (folio de 5 dígitos aislado)
    if (!@folios && $texto =~ /^\s*(\d{5,6})\b/) {
        my $f = normalizar_folio_corto($1);
        push @folios, $f if $f ne '' && !$seen{$f}++;
    }

    return @folios;
}

sub _cargar_mapa_categorias_tenant {
    my ($dat_dir, $id_empresa, $es_admin_global) = @_;
    my %cat_map = ();
    my %cat_fallback = ();
    my $cat_file = File::Spec->catfile($dat_dir, 'categorias.dat');
    if (-e $cat_file && open(my $fh, '<:encoding(UTF-8)', $cat_file)) {
        <$fh>;
        while (my $ln = <$fh>) {
            chomp $ln;
            next if $ln =~ /^\s*$/;
            my @c = split(/\|/, $ln, -1);
            next unless @c >= 2 && defined $c[0] && $c[0] ne '';
            my $cid = $c[0];
            my $cnom = reparar_utf8($c[1] // '');
            my $cneg = $c[3] // '0';
            $cneg =~ s/^\s+|\s+$//g;
            $cat_fallback{$cid} ||= $cnom;
            if ($es_admin_global || (defined $id_empresa && $id_empresa ne '' && $cneg eq $id_empresa) || ((!defined $id_empresa || $id_empresa eq '' || $id_empresa eq '0') && ($cneg eq '0' || $cneg eq ''))) {
                $cat_map{$cid} = $cnom;
            }
        }
        close $fh;
    }
    for my $k (keys %cat_fallback) {
        $cat_map{$k} = $cat_fallback{$k} unless exists $cat_map{$k};
    }
    return \%cat_map;
}

sub construir_indice_reembolsos_control {
    my (%opts) = @_;
    my $dat_dir         = $opts{dat_dir} || '';
    my $id_empresa      = defined $opts{id_empresa} ? $opts{id_empresa} : '';
    my $es_admin_global = $opts{es_admin_global} ? 1 : 0;
    my $exclude_id      = defined $opts{exclude_id_gasto} ? $opts{exclude_id_gasto} : '';
    my $monto_rec_map   = $opts{monto_recibo_map} || {};

    $id_empresa =~ s/^\s+|\s+$//g;
    my $cat_map = _cargar_mapa_categorias_tenant($dat_dir, $id_empresa, $es_admin_global);

    my %indice = ();
    my $gastos_file = File::Spec->catfile($dat_dir, 'gastos.dat');
    return \%indice unless -e $gastos_file && open(my $fh, '<:encoding(UTF-8)', $gastos_file);

    <$fh>; # cabecera
    while (my $ln = <$fh>) {
        chomp $ln;
        next if $ln =~ /^\s*$/;
        my @g = split(/\|/, $ln, -1);
        next if @g < 7;

        my $gid = $g[0] // '';
        next if ($exclude_id ne '' && $gid eq $exclude_id);

        my $g_neg = $g[11] // '0';
        $g_neg =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
            next if ($g_neg ne $id_empresa);
        }

        my $id_cat   = $g[2] // '';
        my $cat_nom  = $cat_map->{$id_cat} // '';
        my $concepto = reparar_utf8($g[5] // '');
        next unless es_categoria_reembolso_control($cat_nom);

        my $monto = $g[6] // 0;
        $monto =~ s/[^\d\.]//g;
        $monto = ($monto eq '') ? 0 : ($monto + 0);
        next if $monto <= 0;

        my $fecha = $g[1] // '';
        my $rec_col = $g[14] // '';
        $rec_col =~ s/^\s+|\s+$//g;

        my @folios = ();
        if ($rec_col ne '') {
            my %s;
            for my $raw_f (split(/\s*,\s*/, $rec_col)) {
                my $f = normalizar_folio_corto($raw_f);
                push @folios, $f if $f ne '' && !$s{$f}++;
            }
        } else {
            @folios = extraer_folios_de_texto($concepto);
        }
        next unless @folios;

        # Asignación exacta de monto en reembolsos 1-a-1 o 1-a-N
        my $restante = $monto;
        my $n_fol = scalar(@folios);
        for (my $i = 0; $i < $n_fol; $i++) {
            my $f = $folios[$i];
            my $asignado = 0;
            if ($n_fol == 1 || $i == $n_fol - 1) {
                $asignado = $restante;
            } elsif (exists $monto_rec_map->{$f} && $monto_rec_map->{$f} > 0) {
                my $ya = ($indice{$f} ? $indice{$f}->{monto_reembolsado} : 0);
                my $disp = $monto_rec_map->{$f} - $ya;
                $disp = $monto_rec_map->{$f} if $disp <= 0;
                $asignado = ($restante >= $disp) ? $disp : $restante;
            } else {
                $asignado = $restante / ($n_fol - $i);
            }
            $restante -= $asignado;
            $restante = 0 if $restante < 0;

            $indice{$f} ||= {
                monto_reembolsado => 0,
                gastos            => [],
                ultima_fecha      => ''
            };
            $indice{$f}->{monto_reembolsado} += $asignado;
            push @{$indice{$f}->{gastos}}, {
                id_gasto => $gid,
                folio_egr => ($gid =~ /^\d+$/) ? sprintf("EGR-%05d", $gid) : "EGR-$gid",
                fecha    => $fecha,
                monto    => sprintf("%.2f", $asignado) + 0
            };
            if ($fecha gt $indice{$f}->{ultima_fecha}) {
                $indice{$f}->{ultima_fecha} = $fecha;
            }
        }
    }
    close $fh;

    return \%indice;
}

sub construir_indice_recibos_liquidados_honorarios {
    my (%opts) = @_;
    my $dat_dir         = $opts{dat_dir} || '';
    my $id_empresa      = defined $opts{id_empresa} ? $opts{id_empresa} : '';
    my $es_admin_global = $opts{es_admin_global} ? 1 : 0;
    my $exclude_id      = defined $opts{exclude_id_gasto} ? $opts{exclude_id_gasto} : '';

    $id_empresa =~ s/^\s+|\s+$//g;
    my $cat_map = _cargar_mapa_categorias_tenant($dat_dir, $id_empresa, $es_admin_global);

    my %indice = ();
    my $gastos_file = File::Spec->catfile($dat_dir, 'gastos.dat');
    return \%indice unless -e $gastos_file && open(my $fh, '<:encoding(UTF-8)', $gastos_file);

    <$fh>; # cabecera
    while (my $ln = <$fh>) {
        chomp $ln;
        next if $ln =~ /^\s*$/;
        my @g = split(/\|/, $ln, -1);
        next if @g < 7;

        my $gid = $g[0] // '';
        next if ($exclude_id ne '' && $gid eq $exclude_id);

        my $g_neg = $g[11] // '0';
        $g_neg =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
            next if ($g_neg ne $id_empresa);
        }

        my $id_cat   = $g[2] // '';
        my $cat_nom  = $cat_map->{$id_cat} // '';
        next unless es_categoria_honorarios($cat_nom);

        my $monto = $g[6] // 0;
        $monto =~ s/[^\d\.]//g;
        $monto = ($monto eq '') ? 0 : ($monto + 0);

        my $rec_col  = $g[14] // '';
        $rec_col =~ s/^\s+|\s+$//g;
        my $concepto = reparar_utf8($g[5] // '');

        my @folios = ();
        if ($rec_col ne '') {
            my %s;
            for my $raw_f (split(/\s*,\s*/, $rec_col)) {
                my $f = normalizar_folio_corto($raw_f);
                push @folios, $f if $f ne '' && !$s{$f}++;
            }
        } elsif ($monto > 0) {
            @folios = extraer_folios_de_texto($concepto);
        }
        next unless @folios;

        my $folio_egr = ($gid =~ /^\d+$/) ? sprintf("EGR-%05d", $gid) : "EGR-$gid";
        for my $f (@folios) {
            # Solo bloquear como LIQUIDADO si el egreso tuvo monto > 0; los históricos en $0 quedan marcados como advertencia
            if ($monto > 0) {
                $indice{$f} = {
                    estatus   => 'LIQUIDADO',
                    id_gasto  => $gid,
                    folio_egr => $folio_egr,
                    fecha     => $g[1] // '',
                    monto     => $monto
                };
            } elsif (!exists $indice{$f}) {
                $indice{$f} = {
                    estatus   => 'REGISTRADO_CERO',
                    id_gasto  => $gid,
                    folio_egr => $folio_egr,
                    fecha     => $g[1] // '',
                    monto     => 0
                };
            }
        }
    }
    close $fh;

    return \%indice;
}

sub cargar_indice_catalogo_consultas {
    my ($dat_dir, $org_clues) = @_;
    my $idx = {
        clue           => $org_clues || '',
        dep_consultas  => {},
        cats_consultas => {},
        items          => {},
        items_consultas => [],
        precios_by_key => {},
        precios_by_item => {}
    };
    return $idx unless $org_clues;

    my $clue_dir  = File::Spec->catdir($dat_dir, 'catalogos_CLUE', $org_clues);
    my $dep_file  = File::Spec->catfile($clue_dir, "departamentos_${org_clues}.dat");
    my $cat_file  = File::Spec->catfile($clue_dir, "categorias_${org_clues}.dat");
    my $item_file = File::Spec->catfile($clue_dir, "catalogo_items_${org_clues}.dat");
    my $prec_file = File::Spec->catfile($clue_dir, "catalogo_precios_${org_clues}.dat");

    # 1. Departamentos -> identificar CONSULTAS
    if (-e $dep_file && open(my $fd, '<:encoding(UTF-8)', $dep_file)) {
        <$fd>;
        while (my $ln = <$fd>) {
            chomp $ln;
            next if $ln =~ /^\s*$/;
            my @d = split(/\|/, $ln, -1);
            next unless @d >= 2;
            my $did  = $d[0] // '';
            my $dnom = uc(reparar_utf8($d[1] // ''));
            if ($dnom =~ /CONSULTA/i) {
                $idx->{dep_consultas}{$did} = $dnom;
            }
        }
        close $fd;
    }
    $idx->{dep_consultas}{'1'} = 'CONSULTAS' unless keys %{$idx->{dep_consultas}};

    # 2. Categorías pertenecientes al departamento CONSULTAS
    if (-e $cat_file && open(my $fc, '<:encoding(UTF-8)', $cat_file)) {
        <$fc>;
        while (my $ln = <$fc>) {
            chomp $ln;
            next if $ln =~ /^\s*$/;
            my @c = split(/\|/, $ln, -1);
            next unless @c >= 3;
            if ($idx->{dep_consultas}{$c[1]}) {
                $idx->{cats_consultas}{$c[0]} = reparar_utf8($c[2] // '');
            }
        }
        close $fc;
    }

    # 3. Ítems del catálogo
    if (-e $item_file && open(my $fi, '<:encoding(UTF-8)', $item_file)) {
        <$fi>;
        while (my $ln = <$fi>) {
            chomp $ln;
            next if $ln =~ /^\s*$/;
            my @it = split(/\|/, $ln, -1);
            next unless @it >= 4 && defined $it[0] && $it[0] ne '';
            my $id_item = $it[0];
            my $id_cat  = $it[2] // '';
            my $conc    = reparar_utf8($it[3] // '');
            my $es_cons = exists $idx->{cats_consultas}{$id_cat} ? 1 : 0;
            my $info = {
                id_item            => $id_item,
                sku                => $it[1] // '',
                id_cat             => $id_cat,
                concepto           => $conc,
                es_depto_consultas => $es_cons,
                cat_nombre         => $idx->{cats_consultas}{$id_cat} || ''
            };
            $idx->{items}{$id_item} = $info;
            push @{$idx->{items_consultas}}, $info if $es_cons;
        }
        close $fi;
    }

    # 4. Precios y Costos / Honorarios
    if (-e $prec_file && open(my $fp, '<:encoding(UTF-8)', $prec_file)) {
        <$fp>;
        while (my $ln = <$fp>) {
            chomp $ln;
            next if $ln =~ /^\s*$/;
            my @p = split(/\|/, $ln, -1);
            next unless @p >= 5 && defined $p[1] && $p[1] ne '';
            my $id_item = $p[1];
            my $tarifa  = uc($p[2] // 'ESTANDAR');
            $tarifa =~ s/^\s+|\s+$//g;
            my $ppub = ($p[3] // 0) + 0;
            my $cpro = ($p[4] // 0) + 0;
            my $rec = {
                id_precio       => $p[0] // '',
                id_item         => $id_item,
                tipo_tarifa     => $tarifa,
                precio_publico  => $ppub,
                costo_proveedor => $cpro,
                id_prov         => $p[5] // '1'
            };
            $idx->{precios_by_key}{"${id_item}|${tarifa}"} = $rec;
            push @{$idx->{precios_by_item}{$id_item}}, $rec;
        }
        close $fp;
    }

    return $idx;
}

sub resolver_honorario_recibo {
    my ($catalogo_idx, $items_raw, $id_med_col, $monto_recibo, $nombre_med_hint) = @_;
    my $monto = defined $monto_recibo ? $monto_recibo : 0;
    $monto =~ s/[^\d\.]//g;
    $monto = ($monto eq '') ? 0 : ($monto + 0);

    my $items = _decode_items_json($items_raw);
    my $id_item_found = '';
    my $tarifa_found  = 'ESTANDAR';
    my $med_name      = uc(reparar_utf8($nombre_med_hint || ''));
    my $espe_name     = '';

    for my $it (@$items) {
        next unless ref($it) eq 'HASH';
        my $cand_id = $it->{id_item} || $it->{id} || '';
        my $cand_tar = uc($it->{tipo_tarifa} || 'ESTANDAR');
        my $cand_med = uc(reparar_utf8($it->{nombre_medico} || $it->{medico} || ''));
        my $cand_esp = uc(reparar_utf8($it->{especialidad} || ''));
        $med_name  ||= $cand_med if $cand_med;
        $espe_name ||= $cand_esp if $cand_esp;

        if ($cand_id && $cand_id !~ /^MAN-/ && exists $catalogo_idx->{items}{$cand_id}) {
            $id_item_found = $cand_id;
            $tarifa_found  = $cand_tar || 'ESTANDAR';
            last if $catalogo_idx->{items}{$cand_id}{es_depto_consultas};
        }
    }

    # Fallback 1: columna id_medico del recibo a veces guarda el ID_ITEM de catálogo (Caja Rápida)
    if (!$id_item_found && $id_med_col && exists $catalogo_idx->{items}{$id_med_col}) {
        $id_item_found = $id_med_col;
    }

    # Fallback 2: buscar ítem de CONSULTAS por tokens del nombre del médico
    if (!$id_item_found && $med_name) {
        my $clean = $med_name;
        $clean =~ s/^(?:DR|DRA|LIC|MTRO|ING)\.?\s*//i;
        $clean =~ s/^\s+|\s+$//g;
        my @tks = grep { length($_) > 2 && $_ !~ /^(?:DEL?|LAS?|LOS)$/i } split(/\s+/, $clean);
        if (@tks) {
            my $best_item;
            my $best_hits = 0;
            for my $ci (@{$catalogo_idx->{items_consultas}}) {
                my $cu = uc($ci->{concepto});
                my $hits = 0;
                for my $tk (@tks) { $hits++ if index($cu, $tk) != -1; }
                if ($hits > $best_hits && ($hits >= 2 || ($hits == 1 && scalar(@tks) == 1))) {
                    $best_hits = $hits;
                    $best_item = $ci;
                }
            }
            $id_item_found = $best_item->{id_item} if $best_item;
        }
    }

    my $item_obj = $id_item_found ? $catalogo_idx->{items}{$id_item_found} : undef;
    my $es_cons  = $item_obj ? ($item_obj->{es_depto_consultas} ? 1 : 0) : 0;

    my $precio_obj;
    if ($id_item_found) {
        $precio_obj = $catalogo_idx->{precios_by_key}{"${id_item_found}|${tarifa_found}"};
        if (!$precio_obj) {
            $precio_obj = $catalogo_idx->{precios_by_key}{"${id_item_found}|ESTANDAR"};
        }
        if (!$precio_obj && $catalogo_idx->{precios_by_item}{$id_item_found}) {
            # Preferir la tarifa cuyo precio coincida con el monto cobrado o tenga costo_proveedor > 0
            for my $p (@{$catalogo_idx->{precios_by_item}{$id_item_found}}) {
                if (abs($p->{precio_publico} - $monto) < 0.01) {
                    $precio_obj = $p;
                    last;
                }
            }
            $precio_obj ||= $catalogo_idx->{precios_by_item}{$id_item_found}[0];
        }
    }

    my $hon_cat = $precio_obj ? ($precio_obj->{costo_proveedor} + 0) : 0;
    my $tiene_hon = ($hon_cat > 0) ? 1 : 0;
    my $retencion = $tiene_hon ? ($monto - $hon_cat) : 0;
    $retencion = 0 if $retencion < 0;

    return {
        id_item                  => $id_item_found || '',
        tipo_tarifa              => $precio_obj ? $precio_obj->{tipo_tarifa} : ($tarifa_found || 'ESTANDAR'),
        concepto_catalogo        => $item_obj ? $item_obj->{concepto} : '',
        precio_publico_catalogo  => $precio_obj ? ($precio_obj->{precio_publico} + 0) : $monto,
        honorario_catalogo       => sprintf("%.2f", $hon_cat) + 0,
        retencion_clinica        => sprintf("%.2f", $retencion) + 0,
        es_depto_consultas       => $es_cons,
        tiene_honorario_catalogo => $tiene_hon
    };
}

1;
