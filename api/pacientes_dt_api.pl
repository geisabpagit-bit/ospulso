#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use JSON::PP;
use Encode qw(decode_utf8 is_utf8);
use FindBin;
use File::Spec;
use lib "$FindBin::Bin/..";

require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
use utils::db_manager qw(leer_tabla);
use utils::pacientes_repo qw(resolver_rutas_pacientes leer_pacientes_tenant);

my $q  = CGI->new;
my $sd = check_session($q);

unless ($sd->{session_ok}) {
    print $q->header(-type => 'application/json', -status => '403 Forbidden');
    print '{"error":"Sin sesion"}';
    exit;
}

my $mi_org      = $sd->{id_empresa} // '0';
my $mi_sucursal = $sd->{id_sucursal} // 0;
my $role        = $sd->{role} // '';

# --- RBAC ESTRICTO: Bloquear Administrador Global / Paciente ---
if ($role =~ /Administrador Global/i || $role =~ /^Paciente$/i) {
    print $q->header(-type => 'application/json', -status => '403 Forbidden');
    print '{"error":"Acceso denegado"}';
    exit;
}

sub asegurar_utf8 {
    my ($s) = @_;
    return '' unless defined $s;
    return is_utf8($s) ? $s : eval { decode_utf8($s) } // $s;
}

sub norm_search {
    my ($s) = @_;
    $s = asegurar_utf8($s);
    $s = lc($s);
    $s =~ tr/áéíóúüñÁÉÍÓÚÜÑ/aeiouunaeiouun/;
    $s =~ s/^\s+|\s+$//g;
    return $s;
}

sub esc_html {
    my ($s) = @_;
    $s = asegurar_utf8($s);
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    $s =~ s/'/&#39;/g;
    return $s;
}

# --- VERIFICAR CAPACIDAD SAAS (PACIENTES_ESTADO) ---
my $dat_dir        = File::Spec->catfile($FindBin::Bin, '..', 'dat');
my $negocios_file  = File::Spec->catfile($dat_dir, 'negocios.dat');
my $config_file    = File::Spec->catfile($dat_dir, 'negocios_config.dat');
my $rutas_pac      = resolver_rutas_pacientes($mi_org, dat_dir => $dat_dir);
my $archivo_pac    = $rutas_pac->{pacientes};
my $archivo_ant    = $rutas_pac->{antecedentes};

my $has_pacientes_estado   = 0;
my $found_pacientes_estado = 0;
my $org_clues              = '';

if (-e $negocios_file && open(my $fn, '<:raw', $negocios_file)) {
    while (my $ln = <$fn>) {
        chomp($ln);
        my @f = split(/\|/, $ln, -1);
        my $row_id = $f[0] // '';
        $row_id =~ s/\x00//g; $row_id =~ s/^\s+|\s+$//g;
        if ($row_id eq $mi_org || ($mi_org eq '0' && ($row_id eq '0' || $row_id eq ''))) {
            my $c_val = $f[18] // '';
            $c_val =~ s/\x00//g; $c_val =~ s/^\s+|\s+$//g;
            $org_clues = $c_val if $c_val;
            last;
        }
    }
    close($fn);
}

if (-e $config_file && open(my $cf, '<:encoding(UTF-8)', $config_file)) {
    while (my $line = <$cf>) {
        $line =~ s/\r?\n$//;
        next if $line =~ /^#|^\s*$/;
        my ($biz_id, $key, $val) = split(/\|/, $line);
        next unless defined $biz_id && defined $key;
        $biz_id =~ s/^\s+|\s+$//g;
        $key    =~ s/^\s+|\s+$//g;
        $val    = defined($val) ? $val : '';
        $val    =~ s/^\s+|\s+$//g;
        if ($biz_id eq $mi_org && $key eq 'PACIENTES_ESTADO') {
            $has_pacientes_estado   = ($val eq '1') ? 1 : 0;
            $found_pacientes_estado = 1;
            last;
        }
    }
    close($cf);
}
if (!$found_pacientes_estado && ($mi_org eq '0' || $mi_org eq '') && length($org_clues)) {
    $has_pacientes_estado = 1;
}

# --- PARÁMETROS DATATABLES & FILTROS ---
my $draw          = int($q->param('draw') || 1);
my $start         = int($q->param('start') || 0);
my $length        = int($q->param('length') // 10);
my $search_raw    = asegurar_utf8($q->param('search[value]') // '');
$search_raw =~ s/^\s+|\s+$//g;
my $search_norm   = norm_search($search_raw);
(my $search_emp_q = $search_raw) =~ s/^#//;

my $filtro_origen_raw = $q->param('filtro_origen') // 'todos';
my $filtro_origen = ($filtro_origen_raw eq 'archivados')
    ? 'archivados'
    : ($has_pacientes_estado ? $filtro_origen_raw : 'todos');
my $filtro_dep    = $has_pacientes_estado ? asegurar_utf8($q->param('filtro_dep') // '') : '';
my $filtro_emp    = $has_pacientes_estado ? ($q->param('filtro_emp') // '') : '';
my $agrupar_rama  = ($has_pacientes_estado && ($q->param('agrupar_rama') // '0') eq '1') ? 1 : 0;

$filtro_dep =~ s/^\s+|\s+$//g;
$filtro_emp =~ s/^\s+|\s+$//g;
$filtro_emp =~ s/^#//;
my $filtro_dep_norm = norm_search($filtro_dep);

# --- LEER PACIENTES DEL TENANT (AISLADO EN dat/tenants/<ID_ORG>/ CON FALLBACK) ---
my $regs = leer_pacientes_tenant($mi_org, dat_dir => $dat_dir);
my @raw_tenant_rows = ();
my %tenant_ids      = ();

if ($regs) {
    my @reversed = reverse @$regs;
    foreach my $r (@reversed) {
        next if @$r < 6;
        my $id = $r->[0] // '';
        next if $id eq '' || $id =~ /^id_paciente/i;

        my $tenant_pac = $r->[13] // '';
        my ($org_pac, $suc_pac) = split(/:/, $tenant_pac);

        my $es_mi_tenant = 0;
        if ($role =~ /Administrador Organizacion|Soporte/i) {
            $es_mi_tenant = 1 if (($org_pac && $org_pac eq $mi_org) || !$org_pac);
        } elsif ($role =~ /Medico|Asistente|Recepcion/i) {
            if ($org_pac && $org_pac eq $mi_org) {
                $es_mi_tenant = 1 if (($suc_pac // '') eq $mi_sucursal || !$suc_pac || !$mi_sucursal);
            } elsif (!$org_pac) {
                $es_mi_tenant = 1;
            }
        }
        next unless $es_mi_tenant;

        $tenant_ids{$id} = 1;
        push @raw_tenant_rows, $r;
    }
}

# --- CARGAR METADATOS MUNICIPALES DE ANTECEDENTES (SOLO PACIENTES DEL TENANT Y SI PACIENTES_ESTADO = 1) ---
my %ant_meta = (); # id_paciente => { num_emp, dep, rel, tutor, origen }
if ($has_pacientes_estado && %tenant_ids && -e $archivo_ant && open(my $afh, '<:encoding(UTF-8)', $archivo_ant)) {
    my $json_dec = JSON::PP->new;
    while (my $aline = <$afh>) {
        $aline =~ s/\r?\n$//;
        next if $aline =~ /^\s*$/ || $aline =~ /^ID_PACIENTE/i;
        my @av = split /\|/, $aline, -1;
        next unless @av >= 3;
        my $pid = $av[0] // '';
        next unless exists $tenant_ids{$pid};
        my $json_raw = (@av >= 4) ? join('|', @av[2 .. $#av - 1]) : $av[2];
        my $obj = eval { $json_dec->decode($json_raw) } || eval { JSON::PP->new->utf8(1)->decode($json_raw) };
        next unless ref $obj eq 'HASH';
        my $num_est = $obj->{num_empleado_estado} // '';
        $num_est =~ s/^\s+|\s+$//g;
        my $dep = asegurar_utf8($obj->{dependencia} // '');
        $dep =~ s/^\s+|\s+$//g;
        my $rel = asegurar_utf8($obj->{relacion_municipio} // '');
        $rel =~ s/^\s+|\s+$//g;
        my $tutor = asegurar_utf8($av[1] // '');
        $tutor =~ s/^\s+|\s+$//g;
        $ant_meta{$pid} = {
            num_emp => $num_est,
            dep     => $dep,
            rel     => $rel,
            tutor   => $tutor,
            origen  => $obj->{origen_importacion} // '',
        };
    }
    close($afh);
}

# --- ENSAMBLAR LISTA DE ITEMS Y CONTADORES DEL TENANT ---
my @tenant_items = ();
my %rama_stats   = (); # num_emp => { count => N, titular => ..., dep => ... }
my %counts       = (
    todos       => 0,
    privados    => 0,
    municipio   => 0,
    incompletas => 0,
    archivados  => 0,
);

foreach my $r (@raw_tenant_rows) {
    my $id        = $r->[0] // '';
    my $nombre    = asegurar_utf8($r->[2] // '');
    my $curp      = asegurar_utf8($r->[4] // '');
    my $correo    = asegurar_utf8($r->[5] // '');
    my $fecha_nac = $r->[6] // '';
    my $sexo      = asegurar_utf8($r->[7] // '');
    my $telefono  = $r->[12] // '';

    my $meta     = $ant_meta{$id} || {};
    my $num_emp  = $has_pacientes_estado ? ($meta->{num_emp} // '') : '';
    my $dep      = $has_pacientes_estado ? ($meta->{dep} // '') : '';
    my $rel      = $has_pacientes_estado ? ($meta->{rel} // '') : '';
    my $tutor    = $has_pacientes_estado ? ($meta->{tutor} // '') : '';

    my $es_muni     = ($has_pacientes_estado && $num_emp ne '') ? 1 : 0;
    my $es_tit      = ($es_muni && ($rel eq '' || $rel =~ /^Empleado$/i)) ? 1 : 0;
    my $ficha_inc   = ($fecha_nac eq '' || $sexo eq '') ? 1 : 0;
    my $es_archiv   = (defined $r->[14] && uc($r->[14]) eq 'INACTIVO') ? 1 : 0;

    if ($es_archiv) {
        $counts{archivados}++;
    } else {
        $counts{todos}++;
        if ($es_muni) {
            $counts{municipio}++;
            $rama_stats{$num_emp} ||= { count => 0, titular => '', dep => '' };
            $rama_stats{$num_emp}->{count}++;
            if ($es_tit && !$rama_stats{$num_emp}->{titular}) {
                $rama_stats{$num_emp}->{titular} = $nombre;
            }
            if ($dep ne '' && !$rama_stats{$num_emp}->{dep}) {
                $rama_stats{$num_emp}->{dep} = $dep;
            }
        } else {
            $counts{privados}++;
        }
        $counts{incompletas}++ if $ficha_inc;
    }

    push @tenant_items, {
        id         => $id,
        nombre     => $nombre,
        curp       => $curp,
        correo     => $correo,
        fecha_nac  => $fecha_nac,
        sexo       => $sexo,
        telefono   => $telefono,
        num_emp    => $num_emp,
        dep        => $dep,
        rel        => $rel,
        tutor      => $tutor,
        es_muni    => $es_muni,
        es_tit     => $es_tit,
        ficha_inc  => $ficha_inc,
        es_archiv  => $es_archiv,
    };
}

# Fallback titular de rama si solo existe beneficiario en directorio
for my $it (@tenant_items) {
    if ($it->{es_muni} && !$rama_stats{$it->{num_emp}}->{titular}) {
        $rama_stats{$it->{num_emp}}->{titular} = $it->{tutor} || $it->{nombre};
    }
}

# --- APLICAR FILTROS Y BÚSQUEDA ---
my @filtered_items = ();
foreach my $it (@tenant_items) {
    # 0. Segregación Activos vs Archivados (NOM-004)
    if ($filtro_origen eq 'archivados') {
        next unless $it->{es_archiv};
    } else {
        next if $it->{es_archiv};
    }

    # 1. Filtro origen / estado ficha
    if ($filtro_origen eq 'privado' && $it->{es_muni}) {
        next;
    } elsif ($filtro_origen eq 'municipio' && !$it->{es_muni}) {
        next;
    } elsif ($filtro_origen eq 'incompleta' && !$it->{ficha_inc}) {
        next;
    }

    # 2. Filtro por dependencia
    if ($filtro_dep_norm ne '') {
        next unless $it->{es_muni} && norm_search($it->{dep}) eq $filtro_dep_norm;
    }

    # 3. Filtro exacto por número de empleado (botón "Ver rama")
    if ($filtro_emp ne '') {
        next unless $it->{es_muni} && $it->{num_emp} eq $filtro_emp;
    }

    # 4. Búsqueda global inteligente
    if ($search_norm ne '') {
        my $match = 0;
        $match = 1 if index(norm_search($it->{nombre}), $search_norm) >= 0;
        $match = 1 if !$match && $it->{curp} ne '' && index(norm_search($it->{curp}), $search_norm) >= 0;
        $match = 1 if !$match && $it->{correo} ne '' && index(norm_search($it->{correo}), $search_norm) >= 0;
        $match = 1 if !$match && $it->{telefono} ne '' && index(lc($it->{telefono}), lc($search_raw)) >= 0;
        $match = 1 if !$match && lc($it->{id}) eq lc($search_raw);
        if (!$match && $has_pacientes_estado && $it->{es_muni}) {
            my $rel_label = $it->{es_tit} ? 'titular empleado' : ('beneficiario ' . $it->{rel});
            $match = 1 if $search_emp_q ne '' && ($it->{num_emp} eq $search_emp_q || index($it->{num_emp}, $search_emp_q) == 0);
            $match = 1 if !$match && $it->{dep} ne '' && index(norm_search($it->{dep}), $search_norm) >= 0;
            $match = 1 if !$match && index(norm_search($rel_label), $search_norm) >= 0;
        }
        next unless $match;
    }

    push @filtered_items, $it;
}

# --- ORDENAMIENTO CUANDO ESTÁ ACTIVO "AGRUPAR POR RAMA FAMILIAR" ---
if ($agrupar_rama) {
    @filtered_items = sort {
        # Municipales primero (0), Privados al final (1)
        (($a->{es_muni} ? 0 : 1) <=> ($b->{es_muni} ? 0 : 1))
        || (
            $a->{es_muni}
            ? (
                (($a->{num_emp} =~ /^\d+$/ ? int($a->{num_emp}) : 99999999) <=> ($b->{num_emp} =~ /^\d+$/ ? int($b->{num_emp}) : 99999999))
                || ($a->{num_emp} cmp $b->{num_emp})
                || ($b->{es_tit} <=> $a->{es_tit})
                || ($a->{nombre} cmp $b->{nombre})
            )
            : (int($b->{id} =~ /^\d+$/ ? $b->{id} : 0) <=> int($a->{id} =~ /^\d+$/ ? $a->{id} : 0))
        )
    } @filtered_items;
}

my $recordsTotal    = ($filtro_origen eq 'archivados') ? $counts{archivados} : $counts{todos};
my $recordsFiltered = scalar(@filtered_items);

# --- PAGINACIÓN ---
my @page_items = ();
if ($length > 0) {
    my $end = $start + $length - 1;
    $end = $#filtered_items if $end > $#filtered_items;
    @page_items = @filtered_items[$start .. $end] if $start <= $#filtered_items;
} else {
    @page_items = @filtered_items;
}

# --- FORMATEAR FILAS DE SALIDA (SIN COLUMNA ID, DISTRIBUCIÓN COMPACTA ANTI-DESBORDAMIENTO) ---
my @data = ();
foreach my $it (@page_items) {
    my $id = $it->{id};

    my $nom_esc  = esc_html($it->{nombre});
    my $curp_esc = esc_html($it->{curp});
    my $tel_esc  = esc_html($it->{telefono});
    my $cor_esc  = esc_html($it->{correo});
    my $fnac_esc = esc_html($it->{fecha_nac});
    my $sexo_esc = esc_html($it->{sexo});

    # Contacto limpio y compacto (sin desbordar correos largos)
    my @contacto_parts;
    push @contacto_parts, "<span class='pac-meta-line'><i class='bi bi-telephone me-1 text-teal-muted'></i>$tel_esc</span>" if $tel_esc ne '';
    push @contacto_parts, "<span class='pac-meta-line pac-email-trunc' title='$cor_esc'><i class='bi bi-envelope me-1 text-teal-muted'></i>$cor_esc</span>" if $cor_esc ne '';
    my $contacto_html = @contacto_parts
        ? "<div class='pac-stack'>" . join('', @contacto_parts) . "</div>"
        : "<span class='pac-meta-empty'><i class='bi bi-dash-circle me-1'></i>Sin contacto</span>";

    # Bloque F. Nac / Sexo o badge compacto "Completar ficha"
    my $fnac_html = '';
    if ($it->{ficha_inc}) {
        my $parcial = '';
        $parcial .= "<span class='pac-meta-line'><i class='bi bi-calendar3 me-1'></i>$fnac_esc</span>" if $fnac_esc ne '';
        $parcial .= "<span class='pac-meta-line text-uppercase'><i class='bi bi-gender-ambiguous me-1'></i>$sexo_esc</span>" if $sexo_esc ne '';
        $fnac_html = "<div class='pac-stack'>"
            . $parcial
            . "<a href='crud_paciente.pl?id=$id&from=directorio' class='badge rounded-pill text-decoration-none badge-completar-ficha' title='Completar fecha de nacimiento, género y CURP'>"
            . "<i class='bi bi-pencil-fill me-1'></i>Completar</a></div>";
    } else {
        $fnac_html = "<div class='pac-stack'><span class='pac-meta-line'><i class='bi bi-calendar3 me-1'></i>$fnac_esc</span><span class='pac-meta-line text-uppercase'><i class='bi bi-gender-ambiguous me-1'></i>$sexo_esc</span></div>";
    }

    my $badge_archivado = $it->{es_archiv}
        ? "<span class='badge rounded-pill bg-secondary-subtle text-secondary border ms-1' style='font-size:0.62rem;'>Archivado</span>"
        : "";
    my $btn_baja_o_reactivar = $it->{es_archiv}
        ? "<button type='button' onclick=\"reactivarExpediente('$id')\" class='pac-act-btn pac-act-rama' title='Reactivar expediente al directorio activo'><i class='bi bi-arrow-counterclockwise'></i></button>"
        : "<button type='button' onclick=\"confirmBorrar('$id')\" class='pac-act-btn pac-act-del' title='Eliminar o archivar'><i class='bi bi-trash'></i></button>";

    if (!$has_pacientes_estado) {
        # Esquema privado: 4 columnas compactas (PACIENTE, CONTACTO, F. NAC / SEXO, ACCIONES)
        my $sub_priv = $curp_esc ne ''
            ? "<span class='pac-sub-line'><i class='bi bi-person-badge me-1'></i>$curp_esc</span>"
            : "";
        my $acciones_priv = "<div class='pac-actions-wrap'>"
            . "<button type='button' class='pac-act-btn btn-expediente' data-id='$id' title='Resumen'><i class='bi bi-eye'></i></button>"
            . "<a href='crud_paciente.pl?id=$id&from=directorio' class='pac-act-btn pac-act-edit' title='Editar ficha'><i class='bi bi-pencil-square'></i></a>"
            . $btn_baja_o_reactivar
            . "</div>";

        push @data, [
            "<div class='pac-identity'><span class='pac-name'>$nom_esc$badge_archivado</span>$sub_priv</div>",
            $contacto_html,
            $fnac_html,
            $acciones_priv
        ];
    } else {
        # Esquema con PACIENTES_ESTADO: 5 columnas visibles + [5] clave RowGroup oculta
        my $sub_nombre_html = '';
        if ($curp_esc ne '') {
            $sub_nombre_html = "<span class='pac-sub-line'><i class='bi bi-person-badge me-1'></i>$curp_esc</span>";
        } elsif ($it->{es_muni} && !$it->{es_tit} && $it->{tutor} ne '') {
            my $tit_esc = esc_html($it->{tutor});
            $sub_nombre_html = "<span class='pac-sub-line' title='Titular: $tit_esc'><i class='bi bi-diagram-2 me-1'></i>Titular: $tit_esc</span>";
        }

        my $origen_html = '';
        my $group_meta  = '';
        if ($it->{es_muni}) {
            my $num_esc = esc_html($it->{num_emp});
            my $dep_esc = esc_html($it->{dep} || 'Sin dependencia');
            my $rel_badge = $it->{es_tit}
                ? "<span class='badge rounded-pill badge-muni-titular'>Titular</span>"
                : "<span class='badge rounded-pill badge-muni-benef'>" . esc_html($it->{rel} || 'Beneficiario') . "</span>";
            $origen_html = "<div class='pac-stack'>"
                . "<div class='d-flex align-items-center gap-1 flex-wrap'>"
                . "<span class='badge rounded-pill badge-muni-num'>#$num_esc</span>"
                . $rel_badge
                . "</div>"
                . "<span class='pac-dep-line' title='$dep_esc'><i class='bi bi-building me-1'></i>$dep_esc</span>"
                . "</div>";

            my $rs = $rama_stats{$it->{num_emp}} || { count => 1, titular => $it->{nombre}, dep => $it->{dep} };
            my $g_tit = $rs->{titular} // $it->{nombre}; $g_tit =~ s/\|/ /g;
            my $g_dep = $rs->{dep} // $it->{dep} // '';  $g_dep =~ s/\|/ /g;
            $group_meta = "EMP|" . $it->{num_emp} . "|" . $g_tit . "|" . $g_dep . "|" . ($rs->{count} || 1);
        } else {
            $origen_html = "<span class='badge rounded-pill badge-origen-privado'><i class='bi bi-person-check me-1'></i>Privado</span>";
            $group_meta  = "PRIV|0|Pacientes Privados|Consulta Privada|" . $counts{privados};
        }

        my $btn_rama = '';
        if ($it->{es_muni} && !$it->{es_archiv}) {
            my $num_esc = esc_html($it->{num_emp});
            $btn_rama = "<button type='button' onclick=\"filtrarPorRama('$num_esc')\" class='pac-act-btn pac-act-rama' title='Ver rama familiar #$num_esc'><i class='bi bi-diagram-3'></i></button>";
        }

        my $acciones_html = "<div class='pac-actions-wrap'>"
            . "<button type='button' class='pac-act-btn btn-expediente' data-id='$id' title='Resumen'><i class='bi bi-eye'></i></button>"
            . $btn_rama
            . "<a href='crud_paciente.pl?id=$id&from=directorio' class='pac-act-btn pac-act-edit' title='Editar ficha'><i class='bi bi-pencil-square'></i></a>"
            . $btn_baja_o_reactivar
            . "</div>";

        push @data, [
            "<div class='pac-identity'><span class='pac-name'>$nom_esc$badge_archivado</span>$sub_nombre_html</div>",
            $origen_html,
            $contacto_html,
            $fnac_html,
            $acciones_html,
            $group_meta
        ];
    }
}

my %response = (
    draw            => $draw,
    recordsTotal    => int($recordsTotal),
    recordsFiltered => int($recordsFiltered),
    has_estado      => $has_pacientes_estado ? JSON::PP::true : JSON::PP::false,
    counts          => \%counts,
    data            => \@data,
);

print $q->header(-type => 'application/json', -charset => 'UTF-8');
binmode STDOUT, ":raw";
print JSON::PP->new->utf8(1)->encode(\%response);
1;
