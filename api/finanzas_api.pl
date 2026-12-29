#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use CGI::Carp qw(fatalsToBrowser);
use JSON qw(decode_json encode_json);
use FindBin;
use lib "$FindBin::Bin/..";

require "$FindBin::Bin/../auth/check_session.pl";
use utils::db_manager qw(leer_tabla guardar_registro eliminar_registro obtener_nuevo_id);
use utils::pacientes_repo qw(leer_pacientes_para_sesion leer_todos_pacientes);
use utils::finanzas_control_utils qw(
    reparar_utf8
    es_categoria_reembolso_control
    es_categoria_honorarios
    es_origen_caja_fisica
    clasificar_recibo_deposito_control
    construir_indice_reembolsos_control
    construir_indice_recibos_liquidados_honorarios
    cargar_indice_catalogo_consultas
    resolver_honorario_recibo
    normalizar_folio_corto
);
use Fcntl qw(:flock);
use POSIX qw(strftime);

$CGI::POST_MAX = 1024 * 1024 * 10; # 10MB limit
binmode STDIN,  ':encoding(UTF-8)';
binmode STDOUT, ':raw'; # JSON outputs UTF-8 octets directly via encode_json sin doble encoding
my $q = CGI->new;
my $session_data = check_session();

print $q->header(-type => 'application/json', -charset => 'UTF-8');

if (!$session_data->{session_ok}) {
    print encode_json({ success => 0, message => "Sesión expirada" });
    exit;
}

my $id_empresa = $session_data->{id_empresa} // '';
$id_empresa =~ s/^\s+|\s+$//g;
my $role = $session_data->{role} // '';
if ($role !~ /Administrador|Caja|Recepcionista|Director|Medico/i) {
    print encode_json({ success => 0, message => "Acceso denegado: perfil sin permisos financieros." });
    exit;
}
my $es_admin_global = ($role eq 'Administrador Global');
my $es_admin_org    = ($role =~ /Administrador/i) ? 1 : 0;
my $action = $q->param('action') || '';
my $dat_dir_api = "$FindBin::Bin/../dat";

sub resolver_clues_org_api {
    my ($emp_id) = @_;
    my $org_clues = '';
    my $negocios_file = "$dat_dir_api/negocios.dat";
    if (-e $negocios_file && open(my $fhn, '<:encoding(UTF-8)', $negocios_file)) {
        <$fhn>;
        while (my $ln = <$fhn>) {
            chomp $ln;
            my @n = split /\|/, $ln, -1;
            if ((defined $emp_id && $emp_id ne '' && $n[0] eq $emp_id) || ((!defined $emp_id || $emp_id eq '' || $emp_id eq '0') && $n[0])) {
                $org_clues = $n[18] // '';
                last if $n[0] eq ($emp_id // '');
            }
        }
        close $fhn;
    }
    $org_clues =~ s/^\s+|\s+$//g;
    $org_clues ||= 'QTSMP000116' if (!defined $emp_id || $emp_id eq '' || $emp_id eq '0' || $emp_id eq '723800');
    return $org_clues;
}

sub cargar_mapas_cat_orig_tenant {
    my ($target_org) = @_;
    my (%c_map, %c_fb, %s_map, %s_fb, %s3_map, %s3_fb, %o_map, %o_fb);
    for my $c (@{ leer_tabla("$dat_dir_api/categorias.dat") }) {
        my $biz = $c->[3] // '0'; $biz =~ s/^\s+|\s+$//g;
        $c_fb{$c->[0]} ||= $c->[1];
        $c_map{$c->[0]} = $c->[1] if ($es_admin_global || $biz eq $target_org);
    }
    for my $k (keys %c_fb) { $c_map{$k} = $c_fb{$k} unless exists $c_map{$k}; }

    for my $s (@{ leer_tabla("$dat_dir_api/sub_categoria.dat") }) {
        my $biz = $s->[4] // '0'; $biz =~ s/^\s+|\s+$//g;
        $s_fb{$s->[0]} ||= $s->[2];
        $s_map{$s->[0]} = $s->[2] if ($es_admin_global || $biz eq $target_org);
    }
    for my $k (keys %s_fb) { $s_map{$k} = $s_fb{$k} unless exists $s_map{$k}; }

    for my $s3 (@{ leer_tabla("$dat_dir_api/sub_categoria_nivel3.dat") }) {
        my $biz = $s3->[3] // '0'; $biz =~ s/^\s+|\s+$//g;
        $s3_fb{$s3->[0]} ||= $s3->[2];
        $s3_map{$s3->[0]} = $s3->[2] if ($es_admin_global || $biz eq $target_org);
    }
    for my $k (keys %s3_fb) { $s3_map{$k} = $s3_fb{$k} unless exists $s3_map{$k}; }

    my $origen_file = "$dat_dir_api/origen_dinero.dat";
    if (-e $origen_file) {
        for my $o (@{ leer_tabla($origen_file) }) {
            my $biz = $o->[3] // '0'; $biz =~ s/^\s+|\s+$//g;
            $o_fb{$o->[0]} ||= $o->[1];
            $o_map{$o->[0]} = $o->[1] if ($es_admin_global || $biz eq $target_org);
        }
        for my $k (keys %o_fb) { $o_map{$k} = $o_fb{$k} unless exists $o_map{$k}; }
    }
    return (\%c_map, \%s_map, \%s3_map, \%o_map);
}

sub cargar_mapas_pacientes_org {
    my ($org_clues) = @_;
    my (%pacientes_map, %folio_paciente_map);
    if ($org_clues) {
        my $priv_pac_file = "$dat_dir_api/catalogos_CLUE/$org_clues/pacientes_privados_${org_clues}.dat";
        if (-e $priv_pac_file && open(my $fpp, '<:encoding(UTF-8)', $priv_pac_file)) {
            <$fpp>;
            while (my $lp = <$fpp>) {
                chomp $lp;
                my @p = split /\|/, $lp, -1;
                $pacientes_map{$p[0]} = $p[1] if (@p >= 2 && $p[0] ne '');
            }
            close $fpp;
        }
        my $emp_file = "$dat_dir_api/catalogos_CLUE/$org_clues/empleadosmun_${org_clues}.dat";
        if (-e $emp_file && open(my $fe, '<:encoding(UTF-8)', $emp_file)) {
            <$fe>;
            while (my $le = <$fe>) {
                chomp $le;
                my @e = split /!/, $le, -1;
                if (@e >= 2 && $e[0] ne '') {
                    $pacientes_map{$e[0]} = $e[1];
                    $pacientes_map{"EMP-$e[0]"} = $e[1];
                }
            }
            close $fe;
        }
    }
    for my $p (@{ leer_pacientes_para_sesion($session_data) }) {
        if (@$p >= 3 && ($p->[0] // '') ne '') {
            $pacientes_map{$p->[0]} = $p->[2];
        }
    }
    my $edo_file = "$dat_dir_api/estado_cuenta.dat";
    if (-e $edo_file && open(my $fe_edo, '<:encoding(UTF-8)', $edo_file)) {
        while (my $le = <$fe_edo>) {
            chomp $le;
            my @e = split /\|/, $le, -1;
            if (@e >= 12 && $e[11]) {
                $pacientes_map{$e[2]} = $e[11] if $e[2] && !$pacientes_map{$e[2]};
                $folio_paciente_map{$e[0]} = $e[11] if $e[0];
            }
        }
        close $fe_edo;
    }
    return (\%pacientes_map, \%folio_paciente_map);
}

sub auto_seed_origenes_org {
    my ($org_id) = @_;
    return if (!defined $org_id || $org_id eq '' || $org_id eq '0');

    my $orig_file = "$FindBin::Bin/../dat/origen_dinero.dat";
    return unless (-e $orig_file);

    my $origs = leer_tabla($orig_file);
    my $has_org = 0;
    foreach my $o (@$origs) {
        my $biz = $o->[3] // '';
        $biz =~ s/^\s+|\s+$//g;
        if ($biz eq $org_id) {
            $has_org = 1;
            last;
        }
    }
    return if $has_org;

    foreach my $o (@$origs) {
        my $biz = $o->[3] // '0';
        $biz =~ s/^\s+|\s+$//g;
        if ($biz eq '0') {
            my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_origen_dinero.counter");
            open(my $fh, ">>:encoding(UTF-8)", $orig_file);
            print $fh "$nid|$o->[1]|$o->[2]|$org_id\n";
            close $fh;
        }
    }
}

sub auto_seed_categorias_org {
    my ($org_id) = @_;
    return if (!defined $org_id || $org_id eq '' || $org_id eq '0');
    
    my $cat_file = "$FindBin::Bin/../dat/categorias.dat";
    my $sub_file = "$FindBin::Bin/../dat/sub_categoria.dat";
    my $sub3_file = "$FindBin::Bin/../dat/sub_categoria_nivel3.dat";
    return unless (-e $cat_file);

    my $cats = leer_tabla($cat_file);
    my $has_org = 0;
    foreach my $c (@$cats) {
        my $biz = $c->[3] // '';
        $biz =~ s/^\s+|\s+$//g;
        if ($biz eq $org_id) {
            $has_org = 1;
            last;
        }
    }
    return if $has_org;

    my %cat_id_map = ();
    foreach my $c (@$cats) {
        my $biz = $c->[3] // '0';
        $biz =~ s/^\s+|\s+$//g;
        if ($biz eq '0') {
            my $old_id = $c->[0];
            my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_cat.counter");
            $cat_id_map{$old_id} = $nid;
            open(my $fh, ">>:encoding(UTF-8)", $cat_file);
            print $fh "$nid|$c->[1]|$c->[2]|$org_id\n";
            close $fh;
        }
    }

    my %sub_id_map = ();
    if (-e $sub_file) {
        my $subs = leer_tabla($sub_file);
        foreach my $s (@$subs) {
            my $biz = $s->[4] // '0';
            $biz =~ s/^\s+|\s+$//g;
            if ($biz eq '0' && exists $cat_id_map{$s->[1]}) {
                my $old_sub_id = $s->[0];
                my $new_cat_id = $cat_id_map{$s->[1]};
                my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_subcat.counter");
                $sub_id_map{$old_sub_id} = $nid;
                open(my $fh, ">>:encoding(UTF-8)", $sub_file);
                print $fh "$nid|$new_cat_id|$s->[2]|$s->[3]|$org_id\n";
                close $fh;
            }
        }
    }

    if (-e $sub3_file) {
        my $sub3s = leer_tabla($sub3_file);
        foreach my $s3 (@$sub3s) {
            my $biz = $s3->[3] // '0';
            $biz =~ s/^\s+|\s+$//g;
            if ($biz eq '0' && exists $sub_id_map{$s3->[1]}) {
                my $new_sub_id = $sub_id_map{$s3->[1]};
                my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_subcat3.counter");
                open(my $fh, ">>:encoding(UTF-8)", $sub3_file);
                print $fh "$nid|$new_sub_id|$s3->[2]|$org_id\n";
                close $fh;
            }
        }
    }
}

if ($action eq 'get_cxc') {
    # Cuentas por Cobrar: se recorre estado_cuenta.dat y bóvedas multitenant de pacientes
    my @pacientes_raw = @{ leer_todos_pacientes() };
    my %nombres_pacientes;
    for my $p (@pacientes_raw) {
        $nombres_pacientes{$p->[0]} = "$p->[1] $p->[2]";
    }

    my @movimientos_raw = @{ leer_tabla("$FindBin::Bin/../dat/estado_cuenta.dat") };
    
    my %saldos;
    for my $mov (@movimientos_raw) {
        my $id_paciente = $mov->[2];
        my $tipo = $mov->[3] || '';
        my $notas = $mov->[10] || '';
        
        # Ignorar Cotizaciones (no son ingresos reales)
        next if $tipo eq 'Cargo' && $notas =~ /Presupuesto|Cotizacion/i;
        
        # Filtro de médico si el rol es Medico
        if ($session_data->{role} eq 'Medico') {
            next if ($mov->[9] || '') ne $session_data->{id_medico};
        }
        
        my $cargo = ($tipo eq 'Cargo') ? ($mov->[7] || 0) : 0;
        my $abono = ($tipo eq 'Abono') ? ($mov->[7] || 0) : 0;
        my $fecha = $mov->[8] || '';
        
        if (!exists $saldos{$id_paciente}) {
            $saldos{$id_paciente} = {
                id_paciente => $id_paciente,
                nombre => $nombres_pacientes{$id_paciente} || "Desconocido",
                cargos_acumulados => 0,
                abonos_acumulados => 0,
                saldo_pendiente => 0,
                ultimo_movimiento => ''
            };
        }
        
        $saldos{$id_paciente}{cargos_acumulados} += $cargo;
        $saldos{$id_paciente}{abonos_acumulados} += $abono;
        # Update latest date if this is newer
        if ($fecha gt $saldos{$id_paciente}{ultimo_movimiento}) {
            $saldos{$id_paciente}{ultimo_movimiento} = $fecha;
        }
    }
    
    my $filter_estado = $q->param('filter_estado') || '0';
    
    my @cxc;
    for my $id (keys %saldos) {
        if ($filter_estado eq '1') {
            next unless $id =~ /^EMP-/;
        } else {
            next if $id =~ /^EMP-/;
        }
        
        $saldos{$id}{saldo_pendiente} = $saldos{$id}{cargos_acumulados} - $saldos{$id}{abonos_acumulados};
        if ($saldos{$id}{saldo_pendiente} > 0.01) { # Tolerance for floats
            push @cxc, $saldos{$id};
        }
    }
    
    print encode_json({ success => 1, data => \@cxc });
}
elsif ($action eq 'get_gastos') {
    auto_seed_origenes_org($id_empresa);
    auto_seed_categorias_org($id_empresa);

    my @gastos_raw = @{ leer_tabla("$FindBin::Bin/../dat/gastos.dat") };
    my $target_org_g = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my ($c_map_ref, $s_map_ref, $s3_map_ref, $o_map_ref) = cargar_mapas_cat_orig_tenant($target_org_g);
    my %c_map  = %$c_map_ref;
    my %s_map  = %$s_map_ref;
    my %s3_map = %$s3_map_ref;
    my %o_map  = %$o_map_ref;
    
    my $f_inicio = $q->param('f_inicio') || '';
    my $f_fin = $q->param('f_fin') || '';
    my $f_cat = $q->param('id_cat') || '';
    my $f_subcat = $q->param('id_subcat') || '';

    my @gastos;
    for my $g (@gastos_raw) {
        # Filtro multi-tenant estricto por ID_NEGOCIO (columna 11)
        my $g_empresa = $g->[11] // '0';
        $g_empresa =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
            next if ($g_empresa ne $id_empresa);
        }

        my $fecha_gasto = $g->[1] || '';
        
        # Filtrar por fecha
        if ($f_inicio && $f_fin) {
            next if ($fecha_gasto lt $f_inicio || $fecha_gasto gt $f_fin);
        }
        
        my $id_creador = $g->[10] || '';
        if (($session_data->{role} // '') eq 'Recepcionista') {
            next unless ($id_creador eq ($session_data->{usuario} // '') || $id_creador eq ($session_data->{uid} // ''));
        }

        my $id_cat = $g->[2] || '';
        my $id_subcat = $g->[3] || '';
        my $id_subcat3 = $g->[4] || '';
        my $id_origen = $g->[9] || '';
        
        # Filtros de Categoría y Subcategoría
        if ($f_cat ne '') {
            next if ($id_cat ne $f_cat);
        }
        if ($f_subcat ne '' && $f_subcat ne '0') {
            next if ($id_subcat ne $f_subcat);
        }
        
        my $cat_nom_clean  = reparar_utf8($c_map{$id_cat} || 'N/A');
        my $orig_nom_clean = reparar_utf8($o_map{$id_origen} || 'Efectivo / Caja General');
        push @gastos, {
            id_gasto            => $g->[0],
            fecha               => $fecha_gasto,
            id_cat              => $id_cat,
            id_subcat           => $id_subcat,
            id_subcat3          => $id_subcat3,
            concepto            => reparar_utf8($g->[5]),
            monto               => $g->[6],
            proveedor           => reparar_utf8($g->[7] || ''),
            factura_path        => $g->[8] || '',
            id_origen           => $id_origen,
            origen_nombre       => $orig_nom_clean,
            cat_nombre          => $cat_nom_clean,
            subcat_nombre       => reparar_utf8($s_map{$id_subcat} || 'N/A'),
            subcat3_nombre      => reparar_utf8($s3_map{$id_subcat3} || 'N/A'),
            id_negocio          => $g_empresa,
            id_especialidad     => $g->[12] || '',
            id_medico           => $g->[13] || '',
            recibos_asociados   => $g->[14] || '',
            es_reembolso_control => es_categoria_reembolso_control($cat_nom_clean),
            es_honorarios       => es_categoria_honorarios($cat_nom_clean),
            es_caja_fisica      => es_origen_caja_fisica($orig_nom_clean)
        };
    }
    
    # Sort by fecha desc
    @gastos = sort { $b->{fecha} cmp $a->{fecha} } @gastos;
    print encode_json({ success => 1, data => \@gastos });
}
elsif ($action eq 'save_gasto') {
    my $id_gasto = $q->param('id_gasto') || '';
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    
    # Manejar subida de archivo factura
    my $factura_file = $q->upload('factura_file');
    my $factura_path = "";
    if ($factura_file) {
        my $filename = $q->param('factura_file');
        my ($ext) = $filename =~ /(\.[^.]+)$/;
        $ext = lc($ext || '');
        my $new_filename = time() . "_" . int(rand(10000)) . $ext;
        
        my $upload_dir = "$FindBin::Bin/../uploads";
        mkdir $upload_dir unless -d $upload_dir;
        $upload_dir .= "/facturas";
        mkdir $upload_dir unless -d $upload_dir;
        
        my $save_path = "$upload_dir/$new_filename";
        if (open(my $out_fh, '>', $save_path)) {
            binmode $out_fh;
            while (my $bytesread = read($factura_file, my $buffer, 1024)) {
                print $out_fh $buffer;
            }
            close $out_fh;
            $factura_path = "uploads/facturas/$new_filename";
        }
    }
    
    my $id_espe = $q->param('id_especialidad') || '';
    my $id_med  = $q->param('id_medico') || '';
    my $rec_asc = $q->param('recibos_asociados') || '';
    my $excepcion_sin_folio = ($q->param('excepcion_sin_folio') || '') eq '1' ? 1 : 0;
    $id_espe =~ s/^\s+|\s+$//g;
    $id_med  =~ s/^\s+|\s+$//g;
    $rec_asc =~ s/^\s+|\s+$//g;

    my $concepto_in = $q->param('concepto') || '';
    if (!$rec_asc && $concepto_in =~ /Recibos:\s*#?([0-9,\s#]+)\)/i) {
        my $f_str = $1;
        $f_str =~ s/#//g;
        $f_str =~ s/\s+//g;
        $rec_asc = $f_str;
    }

    # --- VALIDACIONES ESTRICTAS DE INTEGRIDAD FINANCIERA (Honorarios y Reembolso de Control) ---
    my $id_cat_in = $q->param('id_cat') || '';
    my $monto_in  = $q->param('monto') // '';
    $monto_in =~ s/[^\d\.\-]//g;
    my $monto_val = ($monto_in ne '' && $monto_in =~ /^-?\d+(?:\.\d+)?$/) ? ($monto_in + 0) : 0;

    my ($c_map_v) = cargar_mapas_cat_orig_tenant($target_org);
    my $cat_nombre_sel = reparar_utf8($c_map_v->{$id_cat_in} // '');
    my $es_reemb_ctrl  = es_categoria_reembolso_control($cat_nombre_sel);
    my $es_hon_cat     = es_categoria_honorarios($cat_nombre_sel);

    my @folios_sel = ();
    if ($rec_asc ne '') {
        my %fseen;
        for my $rf (split(/\s*,\s*/, $rec_asc)) {
            my $nf = normalizar_folio_corto($rf);
            push @folios_sel, $nf if $nf ne '' && !$fseen{$nf}++;
        }
        $rec_asc = join(',', @folios_sel);
    }

    if ($es_reemb_ctrl || $es_hon_cat) {
        if ($monto_val <= 0) {
            print encode_json({
                success => 0,
                message => 'El monto del egreso debe ser mayor a $0.00. Si el pago se cubre por Administración o Transferencia, capture el monto real (no afecta su arqueo de efectivo físico).'
            });
            exit;
        }
        if (!@folios_sel) {
            if (!($excepcion_sin_folio && $es_admin_org)) {
                my $msg_req = $es_reemb_ctrl
                    ? 'Debe seleccionar al menos un recibo de Depósito de Control pendiente para compensar este reembolso.'
                    : 'Debe vincular al menos un recibo de ingreso (del médico o mediante búsqueda por #Folio) para amparar los honorarios.';
                print encode_json({ success => 0, message => $msg_req });
                exit;
            }
        }
    }

    if ($es_hon_cat && @folios_sel) {
        # Validar que cada folio exista como recibo activo del tenant actual (integridad referencial)
        my %recibos_activos_hon = ();
        my $rf_hon = "$dat_dir_api/folios_recibos_privados.dat";
        if (-e $rf_hon && open(my $frh, '<:encoding(UTF-8)', $rf_hon)) {
            <$frh>;
            while (my $ln = <$frh>) {
                chomp $ln;
                next if $ln =~ /^\s*$/;
                my @r = split /\|/, $ln, -1;
                next if @r < 15;
                my $r_neg = $r[2] // '0'; $r_neg =~ s/^\s+|\s+$//g;
                if (defined $target_org && $target_org ne '' && !$es_admin_global) {
                    next if ($r_neg ne $target_org);
                }
                next if (($r[14] // '') =~ /Cancelado/i);
                my $fc = normalizar_folio_corto($r[1] // '');
                $recibos_activos_hon{$fc} = 1 if $fc ne '';
            }
            close $frh;
        }
        my @folios_inexistentes = grep { !$recibos_activos_hon{$_} } @folios_sel;
        if (@folios_inexistentes) {
            print encode_json({
                success => 0,
                message => 'Operación bloqueada: los siguientes folios no corresponden a recibos activos de esta organización: ' . join(', ', map { "#$_" } @folios_inexistentes)
            });
            exit;
        }

        my $idx_liq = construir_indice_recibos_liquidados_honorarios(
            dat_dir          => $dat_dir_api,
            id_empresa       => $target_org,
            es_admin_global  => $es_admin_global,
            exclude_id_gasto => $id_gasto
        );
        my @duplicados = ();
        for my $f (@folios_sel) {
            if ($idx_liq->{$f} && $idx_liq->{$f}->{estatus} eq 'LIQUIDADO') {
                push @duplicados, "#$f (ya liquidado en $idx_liq->{$f}->{folio_egr})";
            }
        }
        if (@duplicados) {
            print encode_json({
                success => 0,
                message => 'Operación bloqueada para evitar doble pago de honorarios: ' . join(', ', @duplicados)
            });
            exit;
        }
    }

    if ($es_reemb_ctrl && @folios_sel) {
        # Leer montos originales de los recibos de depósito seleccionados
        my %monto_deposito_folio = ();
        my $rf_priv = "$dat_dir_api/folios_recibos_privados.dat";
        if (-e $rf_priv && open(my $frp, '<:encoding(UTF-8)', $rf_priv)) {
            <$frp>;
            while (my $ln = <$frp>) {
                chomp $ln;
                next if $ln =~ /^\s*$/;
                my @r = split /\|/, $ln, -1;
                next if @r < 15;
                my $r_neg = $r[2] // '0'; $r_neg =~ s/^\s+|\s+$//g;
                if (defined $target_org && $target_org ne '' && !$es_admin_global) {
                    next if ($r_neg ne $target_org);
                }
                next if (($r[14] // '') =~ /Cancelado/i);
                my $fol_c = normalizar_folio_corto($r[1] // '');
                my $cls = clasificar_recibo_deposito_control($r[12] // '', $r[13] // '', $r[9] // $r[8] // 0);
                if ($cls->{es_deposito_control}) {
                    $monto_deposito_folio{$fol_c} = $cls->{monto_control};
                }
            }
            close $frp;
        }

        my $idx_reemb = construir_indice_reembolsos_control(
            dat_dir          => $dat_dir_api,
            id_empresa       => $target_org,
            es_admin_global  => $es_admin_global,
            exclude_id_gasto => $id_gasto,
            monto_recibo_map => \%monto_deposito_folio
        );

        my $saldo_disponible_total = 0;
        my @err_folios = ();
        for my $f (@folios_sel) {
            if (!exists $monto_deposito_folio{$f}) {
                push @err_folios, "#$f no corresponde a un recibo activo de Depósito de Control";
                next;
            }
            my $ya = $idx_reemb->{$f} ? ($idx_reemb->{$f}->{monto_reembolsado} + 0) : 0;
            my $disp = $monto_deposito_folio{$f} - $ya;
            if ($disp <= 0.009) {
                my $egr_prev = ($idx_reemb->{$f} && @{$idx_reemb->{$f}->{gastos}})
                    ? $idx_reemb->{$f}->{gastos}[-1]{folio_egr}
                    : 'egreso previo';
                push @err_folios, "#$f ya fue compensado al 100% ($egr_prev)";
            } else {
                $saldo_disponible_total += $disp;
            }
        }
        if (@err_folios) {
            print encode_json({
                success => 0,
                message => 'Operación bloqueada (anti-doble reembolso): ' . join('; ', @err_folios)
            });
            exit;
        }
        if ($monto_val > $saldo_disponible_total + 0.01) {
            print encode_json({
                success => 0,
                message => sprintf("El monto a devolver (\$%.2f) excede el saldo pendiente en custodia (\$%.2f) de los recibos seleccionados.", $monto_val, $saldo_disponible_total)
            });
            exit;
        }
    }

    if (!$id_gasto) {
        my $nuevo_id = obtener_nuevo_id("$FindBin::Bin/../dat/id_gasto.counter");
        my $concepto_save  = reparar_utf8($q->param('concepto') || '');
        my $proveedor_save = reparar_utf8($q->param('proveedor') || '');
        my $linea = join("|", 
            $nuevo_id,
            $q->param('fecha') || '',
            $q->param('id_cat') || '',
            $q->param('id_subcat') || '',
            $q->param('id_subcat3') || '',
            $concepto_save,
            $q->param('monto') || 0,
            $proveedor_save,
            $factura_path,
            $q->param('id_origen') || '',
            $session_data->{usuario} || '',
            $target_org,
            $id_espe,
            $id_med,
            $rec_asc
        );
        guardar_registro("$FindBin::Bin/../dat/gastos.dat", $linea);
    } else {
        # Update existente con blindaje multi-tenant y propiedad para Recepcionista
        my $archivo = "$FindBin::Bin/../dat/gastos.dat";
        my $actualizado_ok = 0;
        my $encontrado_sin_permiso = 0;
        my $mi_user_u = $session_data->{usuario} // '';
        my $mi_uid_u  = $session_data->{uid} // '';

        if (-e $archivo && open(my $fh_rw, '+<:encoding(UTF-8)', $archivo)) {
            flock($fh_rw, LOCK_EX);
            seek($fh_rw, 0, 0);
            my @lineas = <$fh_rw>;
            my @out = ();
            foreach my $l (@lineas) {
                chomp $l;
                my @campos = split(/\|/, $l, -1);
                if (@campos && ($campos[0] // '') eq $id_gasto) {
                    my $g_neg = $campos[11] // '0';
                    $g_neg =~ s/^\s+|\s+$//g;
                    my $g_crea = $campos[10] // '';
                    my $tenant_ok = ($es_admin_global || $g_neg eq $target_org) ? 1 : 0;
                    my $owner_ok  = ($role eq 'Recepcionista')
                        ? (($g_crea eq $mi_user_u || $g_crea eq $mi_uid_u) ? 1 : 0)
                        : 1;

                    if ($tenant_ok && $owner_ok) {
                        my $final_factura = $factura_path ne "" ? $factura_path : ($campos[8] || '');
                        my $final_espe = defined $q->param('id_especialidad') ? $id_espe : ($campos[12] || '');
                        my $final_med  = defined $q->param('id_medico') ? $id_med : ($campos[13] || '');
                        my $final_rec  = defined $q->param('recibos_asociados') ? $rec_asc : ($campos[14] || '');
                        my $final_concepto  = defined $q->param('concepto')  ? reparar_utf8($q->param('concepto'))  : $campos[5];
                        my $final_proveedor = defined $q->param('proveedor') ? reparar_utf8($q->param('proveedor')) : $campos[7];

                        $l = join("|",
                            $id_gasto,
                            $q->param('fecha') || $campos[1],
                            $q->param('id_cat') || $campos[2],
                            $q->param('id_subcat') || '',
                            $q->param('id_subcat3') || '',
                            $final_concepto,
                            $q->param('monto') || $campos[6],
                            $final_proveedor,
                            $final_factura,
                            $q->param('id_origen') || $campos[9],
                            $campos[10] || $session_data->{usuario} || '',
                            $campos[11] // $target_org,
                            $final_espe,
                            $final_med,
                            $final_rec
                        );
                        $actualizado_ok = 1;
                    } else {
                        $encontrado_sin_permiso = 1;
                    }
                }
                push @out, $l;
            }
            if ($actualizado_ok) {
                seek($fh_rw, 0, 0);
                truncate($fh_rw, 0);
                print $fh_rw "$_\n" for @out;
            }
            flock($fh_rw, LOCK_UN);
            close $fh_rw;
        }
        if ($encontrado_sin_permiso || !$actualizado_ok) {
            print encode_json({
                success => 0,
                message => $encontrado_sin_permiso
                    ? 'Acceso denegado: no tiene permisos para editar este registro de egreso.'
                    : 'No se encontró el registro de egreso especificado.'
            });
            exit;
        }
    }
    print encode_json({ success => 1, message => "Gasto guardado correctamente" });
}
elsif ($action eq 'delete_gasto') {
    my $id_gasto = $q->param('id_gasto') || '';
    $id_gasto =~ s/^\s+|\s+$//g;
    if (!$id_gasto) {
        print encode_json({ success => 0, message => "ID no especificado" });
        exit;
    }

    my $target_org_del = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my $mi_user_del = $session_data->{usuario} // '';
    my $mi_uid_del  = $session_data->{uid} // '';
    my $archivo_del = "$FindBin::Bin/../dat/gastos.dat";
    my $borrado_ok = 0;
    my $denegado_del = 0;

    if (-e $archivo_del && open(my $fh_del, '+<:encoding(UTF-8)', $archivo_del)) {
        flock($fh_del, LOCK_EX);
        seek($fh_del, 0, 0);
        my @lines_del = <$fh_del>;
        my @out_del = ();
        my $is_hdr = 1;
        foreach my $ln (@lines_del) {
            chomp $ln;
            if ($is_hdr) {
                $is_hdr = 0;
                push @out_del, $ln;
                next;
            }
            my @c = split(/\|/, $ln, -1);
            if (@c && ($c[0] // '') eq $id_gasto) {
                my $g_neg = $c[11] // '0'; $g_neg =~ s/^\s+|\s+$//g;
                my $g_crea = $c[10] // '';
                my $tenant_ok = ($es_admin_global || $g_neg eq $target_org_del) ? 1 : 0;
                my $owner_ok  = ($role eq 'Recepcionista')
                    ? (($g_crea eq $mi_user_del || $g_crea eq $mi_uid_del) ? 1 : 0)
                    : 1;
                if ($tenant_ok && $owner_ok) {
                    $borrado_ok = 1;
                    next; # Omitir fila eliminada
                } else {
                    $denegado_del = 1;
                }
            }
            push @out_del, $ln;
        }
        if ($borrado_ok) {
            seek($fh_del, 0, 0);
            truncate($fh_del, 0);
            print $fh_del "$_\n" for @out_del;
        }
        flock($fh_del, LOCK_UN);
        close $fh_del;
    }

    if ($borrado_ok) {
        print encode_json({ success => 1, message => "Gasto eliminado" });
    } elsif ($denegado_del) {
        print encode_json({ success => 0, message => "Acceso denegado: no tiene permisos para eliminar este egreso." });
    } else {
        print encode_json({ success => 0, message => "Registro de egreso no encontrado." });
    }
}
elsif ($action eq 'get_medicos_especialidades') {
    my $org_clues = '';
    my $negocios_file = "$FindBin::Bin/../dat/negocios.dat";
    if (-e $negocios_file && open(my $fhn, '<:encoding(UTF-8)', $negocios_file)) {
        <$fhn>;
        while (my $ln = <$fhn>) {
            chomp $ln;
            my @n = split /\|/, $ln, -1;
            if ($n[0] eq $id_empresa || ($id_empresa eq '0' && $n[0])) {
                $org_clues = $n[18] // '';
                last;
            }
        }
        close $fhn;
    }
    $org_clues =~ s/^\s+|\s+$//g;
    
    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
    my $rutas = $org_clues ? catalogo_org_utils::obtener_rutas_por_clue($org_clues) : catalogo_org_utils::obtener_rutas_catalogo($id_empresa);
    
    my @especialidades = ();
    my %espe_seen = ();
    
    my $espe_file = $rutas->{especialidades};
    if ($espe_file && -e $espe_file && open(my $fe, '<:encoding(UTF-8)', $espe_file)) {
        while (my $le = <$fe>) {
            chomp $le;
            next if $le =~ /^\s*$/ || $le =~ /^#/;
            my @e = split /\|/, $le, -1;
            if (@e >= 2 && $e[1]) {
                my $eid = $e[0];
                my $enom = $e[1];
                $enom =~ s/^\s+|\s+$//g;
                if (!$espe_seen{$eid}++) {
                    push @especialidades, { id => $eid, nombre => $enom };
                }
            }
        }
        close $fe;
    }
    
    if (!@especialidades) {
        my $espe_dat = "$FindBin::Bin/../dat/especialidades.dat";
        if (-e $espe_dat && open(my $fed, '<:encoding(UTF-8)', $espe_dat)) {
            while (my $le = <$fed>) {
                chomp $le;
                next if $le =~ /^\s*$/;
                my @e = split /\|/, $le, -1;
                if (@e >= 2 && $e[1] && !$espe_seen{$e[0]}++) {
                    push @especialidades, { id => $e[0], nombre => $e[1] };
                }
            }
            close $fed;
        }
    }
    
    @especialidades = sort { $a->{nombre} cmp $b->{nombre} } @especialidades;
    
    my @medicos = ();
    my %med_seen = ();
    my %med_espe_nom_seen = ();

    my $norm_med_key = sub {
        my ($s) = @_;
        $s = uc(reparar_utf8($s // ''));
        $s =~ s/^\s+|\s+$//g;
        $s =~ s/^(?:DR|DRA|LIC|MTRO|ING)\.?\s+//i;
        $s =~ s/[.,]+/ /g;
        $s =~ s/\s+/ /g;
        $s =~ s/^\s+|\s+$//g;
        return $s;
    };

    my $med_file = $rutas->{medicos};
    if ($med_file && -e $med_file && open(my $fm, '<:encoding(UTF-8)', $med_file)) {
        while (my $lm = <$fm>) {
            chomp $lm;
            next if $lm =~ /^\s*$/ || $lm =~ /^#/;
            my @m = split /\|/, $lm, -1;
            if (@m >= 3 && $m[2]) {
                my $mid = $m[0];
                my $mespe = $m[1] // '';
                my $mnom = reparar_utf8($m[2]);
                $mnom =~ s/^\s+|\s+$//g;
                my $mkey = $norm_med_key->($mnom);
                next if $mkey eq '';
                my $dedup_k = "${mespe}|${mkey}";
                if (!$med_seen{$mid}++ && !$med_espe_nom_seen{$dedup_k}++) {
                    push @medicos, { id => $mid, id_especialidad => $mespe, nombre => uc($mnom) };
                }
            }
        }
        close $fm;
    }

    # Fusionar SIEMPRE con el Departamento CONSULTAS del Catálogo Universal (incluye altas recientes sin prefijo "CONSULTA ... - ")
    if ($org_clues) {
        my $cat_idx_me = cargar_indice_catalogo_consultas($dat_dir_api, $org_clues);
        my $items_map_me = $cat_idx_me->{items} || {};
        my @item_ids_ord = sort {
            (($a =~ /^\d+$/ && $b =~ /^\d+$/) ? ($a <=> $b) : ($a cmp $b))
        } keys %$items_map_me;

        for my $iid (@item_ids_ord) {
            my $it = $items_map_me->{$iid};
            next unless $it && $it->{es_depto_consultas};
            my $raw_conc = reparar_utf8($it->{concepto} // '');
            $raw_conc =~ s/^\s+|\s+$//g;
            next if $raw_conc eq '';

            my ($esp_c, $med_c) = ('', '');
            if ($raw_conc =~ /^CONSULTA\s+([^-]+?)\s*-\s*(.+)$/i) {
                $esp_c = $1;
                $med_c = $2;
            } elsif ($raw_conc =~ /^CONSULTA\b/i) {
                # Omitir conceptos genéricos de turno sin médico específico (ej. CONSULTA MATUTINA Y VESPERTINA DOMINICAL)
                next;
            } else {
                # Alta directa con nombre del médico bajo categoría de especialidad (ej. CONS-0843 DR IVAN GARCIA, CONS-0844 DR YAEL ORTEGA)
                $esp_c = reparar_utf8($it->{cat_nombre} // '');
                $med_c = $raw_conc;
            }

            $esp_c =~ s/^\s+|\s+$//g;
            $med_c =~ s/\s*\(.*?\)//g;
            $med_c =~ s/^\s+|\s+$//g;
            next if $med_c eq '';

            my $match_espe_id = '';
            if ($esp_c ne '') {
                my $esp_u = uc($esp_c);
                $esp_u =~ s/\s+/ /g;
                foreach my $esp_obj (@especialidades) {
                    my $eo_u = uc(reparar_utf8($esp_obj->{nombre} // ''));
                    $eo_u =~ s/\s+/ /g;
                    if ($eo_u eq $esp_u) {
                        $match_espe_id = $esp_obj->{id};
                        last;
                    }
                }
                if (!$match_espe_id) {
                    my $new_eid = 'ESP_CAT_' . ($it->{id_cat} || (scalar(@especialidades) + 1));
                    if (!$espe_seen{$new_eid}++) {
                        push @especialidades, { id => $new_eid, nombre => $esp_u };
                    }
                    $match_espe_id = $new_eid;
                }
            }

            my $mkey = $norm_med_key->($med_c);
            next if $mkey eq '';
            my $dedup_k = "${match_espe_id}|${mkey}";
            if (!$med_espe_nom_seen{$dedup_k}++) {
                push @medicos, {
                    id              => $iid,
                    id_especialidad => $match_espe_id,
                    nombre          => uc($med_c)
                };
            }
        }
    }

    my $usr_file = "$FindBin::Bin/../dat/usuarios.dat";
    if (-e $usr_file && open(my $fu, '<:encoding(UTF-8)', $usr_file)) {
        <$fu>;
        while (my $lu = <$fu>) {
            chomp $lu;
            next if $lu =~ /^\s*$/ || $lu =~ /^#/;
            my @u = split /!/, $lu, -1;
            if (@u >= 7 && ($u[4] // '') eq '1' && (($u[5] // '') =~ /m[eé]dico|especialista/i)) {
                my ($u_org) = split(/:/, ($u[6] // '0'));
                if (!$es_admin_global && defined $id_empresa && $id_empresa ne '' && $id_empresa ne '0') {
                    next unless defined $u_org && $u_org eq $id_empresa;
                }
                my $unom = reparar_utf8($u[1] // '');
                $unom =~ s/^\s+|\s+$//g;
                my $mkey = $norm_med_key->($unom);
                next if $mkey eq '';
                my $ya_existe_en_cat = grep { $norm_med_key->($_->{nombre}) eq $mkey } @medicos;
                if (!$med_seen{$u[0]}++ && !$ya_existe_en_cat) {
                    push @medicos, { id => $u[0], id_especialidad => '', nombre => uc($unom) };
                }
            }
        }
        close $fu;
    }

    @especialidades = sort { uc($a->{nombre}) cmp uc($b->{nombre}) } @especialidades;
    @medicos = sort { uc($a->{nombre}) cmp uc($b->{nombre}) } @medicos;
    print encode_json({ success => 1, especialidades => \@especialidades, medicos => \@medicos });
}
elsif ($action eq 'get_recibos_medico') {
    my $target_med_id = $q->param('id_medico') || '';
    my $target_med_nom = uc($q->param('nombre_medico') || '');
    $target_med_id =~ s/^\s+|\s+$//g;
    $target_med_nom =~ s/^\s+|\s+$//g;
    
    my $exclude_id_gasto = $q->param('exclude_id_gasto') || '';
    $exclude_id_gasto =~ s/^\s+|\s+$//g;

    # 1. Resolver CLUE de la Organización
    my $org_clues = resolver_clues_org_api($id_empresa);
    my $target_org_rm = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my $catalogo_consultas_idx = cargar_indice_catalogo_consultas($dat_dir_api, $org_clues);
    my $idx_liquidados_hon = construir_indice_recibos_liquidados_honorarios(
        dat_dir          => $dat_dir_api,
        id_empresa       => $target_org_rm,
        es_admin_global  => $es_admin_global,
        exclude_id_gasto => $exclude_id_gasto
    );
    
    # 2. Mapa Exhaustivo de Pacientes (Privados, Clínicos y Estado de Cuenta)
    my ($pacientes_map_ref, $folio_paciente_map_ref) = cargar_mapas_pacientes_org($org_clues);
    my %pacientes_map      = %$pacientes_map_ref;
    my %folio_paciente_map = %$folio_paciente_map_ref;

    # 2.5 Resolver y normalizar tokens del Médico Buscado
    if (!$target_med_nom && $target_med_id) {
        my $mf = "$FindBin::Bin/../dat/catalogos_CLUE/$org_clues/medicos_${org_clues}.dat";
        if (-e $mf && open(my $fmed, '<:encoding(UTF-8)', $mf)) {
            while (my $lm = <$fmed>) {
                chomp $lm;
                my @fm = split /\|/, $lm, -1;
                if ($fm[0] eq $target_med_id) {
                    $target_med_nom = uc($fm[2] || '');
                    last;
                }
            }
            close $fmed;
        }
        if (!$target_med_nom && $catalogo_consultas_idx->{items}{$target_med_id}) {
            my $ic = $catalogo_consultas_idx->{items}{$target_med_id}{concepto} // '';
            $ic =~ s/^CONSULTA\s+[^-]+?\s*-\s*//i;
            $ic =~ s/\s*\(.*?\)//g;
            $ic =~ s/^\s+|\s+$//g;
            $target_med_nom = uc($ic);
        }
    }

    my $nom_clean = uc($target_med_nom);
    $nom_clean =~ s/^(DR|DRA|LIC|MTRO|ING)\.?\s*//i;
    $nom_clean =~ s/^\s+|\s+$//g;
    my @target_tokens = grep { length($_) > 2 && $_ !~ /^(DR|DRA|LIC|DEL?|LAS?|LOS)$/i } split(/\s+/, $nom_clean);

    # 2.6 Mapeo Cruzado de IDs de Ítems del Departamento CONSULTAS asignados al Médico
    my %item_ids_del_medico = ();
    for my $iid (keys %{ $catalogo_consultas_idx->{items} || {} }) {
        my $it_obj = $catalogo_consultas_idx->{items}{$iid};
        next unless $it_obj && $it_obj->{es_depto_consultas};
        my $conc_upper = uc($it_obj->{concepto} // '');
        if (@target_tokens) {
            my $hits = 0;
            for my $tk (@target_tokens) {
                $hits++ if $conc_upper =~ /\Q$tk\E/;
            }
            if ($hits >= 2 || ($hits >= 1 && scalar(@target_tokens) == 1) || ($nom_clean && $conc_upper =~ /\Q$nom_clean\E/)) {
                $item_ids_del_medico{$iid} = 1;
            }
        }
    }
    
    # 3. Leer Recibos Privados del Médico
    my $recibos_file = "$FindBin::Bin/../dat/folios_recibos_privados.dat";
    my @recibos = ();
    
    if (-e $recibos_file && open(my $fh, '<:encoding(UTF-8)', $recibos_file)) {
        <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @r = split /\|/, $line, -1;
            
            my $r_neg = $r[2] // '0';
            $r_neg =~ s/^\s+|\s+$//g;
            if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
                next if ($r_neg ne $id_empresa && !($r_neg eq '0' && $id_empresa eq '0'));
            }
            
            my $estatus = $r[14] || 'Cobrado';
            next if $estatus eq 'Cancelado';
            
            my $rec_med_id = $r[15] // '';
            my $rec_conc = uc($r[12] // '');
            my $rec_items = $r[13] // '';
            
            my $match = 0;
            # 1. Match por ID exacto de médico o ID cruzado de ítem de consulta
            if ($target_med_id ne '' && ($rec_med_id eq $target_med_id || $item_ids_del_medico{$rec_med_id})) {
                $match = 1;
            }
            
            # 2. Match inteligente por nombre bidireccional y tokens en items/concepto
            if (!$match && @target_tokens) {
                # A. Extraer nombres explícitos de médicos desde items_json
                my @medicos_en_recibo = ();
                if ($rec_items) {
                    eval {
                        my $arr = decode_json($rec_items);
                        if (ref($arr) eq 'ARRAY') {
                            for my $it (@$arr) {
                                push @medicos_en_recibo, uc($it->{nombre_medico}) if $it->{nombre_medico};
                                push @medicos_en_recibo, uc($it->{medico}) if $it->{medico};
                            }
                        }
                    };
                }

                # B. Comparación bidireccional (ignora si el recibo tiene solo un apellido o el nombre completo)
                for my $mr (@medicos_en_recibo) {
                    my $mr_clean = $mr;
                    $mr_clean =~ s/^(DR|DRA|LIC|MTRO|ING)\.?\s*//i;
                    $mr_clean =~ s/^\s+|\s+$//g;
                    if ($mr_clean && ($nom_clean =~ /\Q$mr_clean\E/ || $mr_clean =~ /\Q$nom_clean\E/)) {
                        $match = 1;
                        last;
                    }
                }

                # C. Coincidencia por tokens significativos en items o concepto
                if (!$match) {
                    my $hits = 0;
                    for my $tk (@target_tokens) {
                        if ($rec_items =~ /\Q$tk\E/i || $rec_conc =~ /\Q$tk\E/i) {
                            $hits++;
                        }
                    }
                    if ($hits >= 2 || ($hits >= 1 && scalar(@target_tokens) == 1)) {
                        $match = 1;
                    }
                }
            }
            
            if ($match) {
                my $pac_id = $r[5] // '';
                my $pac_nom = $pacientes_map{$pac_id} || $folio_paciente_map{$r[1]} || $folio_paciente_map{$r[0]} || '';
                if (!$pac_nom || $pac_nom =~ /^PRIV-/ || $pac_nom =~ /^EMP-/) {
                    $pac_nom = "Paciente #$pac_id";
                }
                
                # Desglose del concepto desde el array de items si está disponible
                my $concepto_detalle = '';
                if ($rec_items) {
                    eval {
                        my $items_arr = decode_json($rec_items);
                        if (ref($items_arr) eq 'ARRAY' && @$items_arr) {
                            my @names = ();
                            for my $it (@$items_arr) {
                                my $nom_it = $it->{nombre} || $it->{concepto} || '';
                                push @names, $nom_it if $nom_it ne '';
                            }
                            $concepto_detalle = join(', ', @names) if @names;
                        }
                    };
                }
                $concepto_detalle ||= $r[12] || 'Consulta Médica';
                
                my $monto_rec_val = $r[9] || $r[8] || 0;
                $monto_rec_val =~ s/[^\d\.]//g;
                $monto_rec_val = ($monto_rec_val eq '') ? 0 : ($monto_rec_val + 0);
                my $fol_corto = normalizar_folio_corto($r[1] // '');
                my $hon_info = resolver_honorario_recibo($catalogo_consultas_idx, $rec_items, $rec_med_id, $monto_rec_val, $target_med_nom);
                my $liq_info = $idx_liquidados_hon->{$fol_corto};

                push @recibos, {
                    id_recibo                => $r[0],
                    folio                    => $r[1],
                    fecha                    => $r[6],
                    hora                     => $r[7],
                    monto                    => $monto_rec_val,
                    forma_pago               => $r[10] || 'Efectivo',
                    paciente                 => reparar_utf8($pac_nom),
                    concepto                 => reparar_utf8($concepto_detalle),
                    id_item                  => $hon_info->{id_item},
                    tipo_tarifa              => $hon_info->{tipo_tarifa},
                    concepto_catalogo        => $hon_info->{concepto_catalogo},
                    precio_publico_catalogo  => $hon_info->{precio_publico_catalogo},
                    honorario_catalogo       => $hon_info->{honorario_catalogo},
                    retencion_clinica        => $hon_info->{retencion_clinica},
                    es_depto_consultas       => $hon_info->{es_depto_consultas},
                    tiene_honorario_catalogo => $hon_info->{tiene_honorario_catalogo},
                    estatus_liquidacion      => $liq_info ? $liq_info->{estatus} : 'PENDIENTE',
                    egreso_vinculado         => $liq_info ? $liq_info->{folio_egr} : ''
                };
            }
        }
        close $fh;
    }
    
    @recibos = sort { $b->{fecha} cmp $a->{fecha} || $b->{folio} cmp $a->{folio} } @recibos;
    print encode_json({ success => 1, data => \@recibos });
}
elsif ($action eq 'buscar_recibo_por_folio') {
    my $folio_q = normalizar_folio_corto($q->param('folio') || '');
    my $exclude_id_gasto = $q->param('exclude_id_gasto') || '';
    $exclude_id_gasto =~ s/^\s+|\s+$//g;
    if (!$folio_q) {
        print encode_json({ success => 0, message => 'Ingrese un número de folio válido.' });
        exit;
    }

    my $org_clues = resolver_clues_org_api($id_empresa);
    my $target_org_bf = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my $catalogo_consultas_idx = cargar_indice_catalogo_consultas($dat_dir_api, $org_clues);
    my $idx_liquidados_hon = construir_indice_recibos_liquidados_honorarios(
        dat_dir          => $dat_dir_api,
        id_empresa       => $target_org_bf,
        es_admin_global  => $es_admin_global,
        exclude_id_gasto => $exclude_id_gasto
    );
    my ($pacientes_map_ref, $folio_paciente_map_ref) = cargar_mapas_pacientes_org($org_clues);

    my $recibo_encontrado;
    my $recibos_file = "$dat_dir_api/folios_recibos_privados.dat";
    if (-e $recibos_file && open(my $fh, '<:encoding(UTF-8)', $recibos_file)) {
        <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @r = split /\|/, $line, -1;
            next if @r < 15;
            my $r_neg = $r[2] // '0'; $r_neg =~ s/^\s+|\s+$//g;
            if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
                next if ($r_neg ne $id_empresa && !($r_neg eq '0' && $id_empresa eq '0'));
            }
            next if (($r[14] // '') =~ /Cancelado/i);
            my $fol_c = normalizar_folio_corto($r[1] // '');
            if ($fol_c eq $folio_q || ($r[1] // '') eq $folio_q) {
                my $pac_id = $r[5] // '';
                my $pac_nom = $pacientes_map_ref->{$pac_id} || $folio_paciente_map_ref->{$r[1]} || $folio_paciente_map_ref->{$r[0]} || "Paciente #$pac_id";
                my $concepto_detalle = '';
                if ($r[13]) {
                    eval {
                        my $items_arr = decode_json($r[13]);
                        if (ref($items_arr) eq 'ARRAY' && @$items_arr) {
                            my @names = grep { $_ ne '' } map { $_->{nombre} || $_->{concepto} || '' } @$items_arr;
                            $concepto_detalle = join(', ', @names) if @names;
                        }
                    };
                }
                $concepto_detalle ||= $r[12] || 'Servicio Clínico';
                my $monto_v = $r[9] || $r[8] || 0;
                $monto_v =~ s/[^\d\.]//g;
                $monto_v = ($monto_v eq '') ? 0 : ($monto_v + 0);
                my $hon_info = resolver_honorario_recibo($catalogo_consultas_idx, $r[13] // '', $r[15] // '', $monto_v, '');
                my $liq_info = $idx_liquidados_hon->{$fol_c};
                $recibo_encontrado = {
                    id_recibo                => $r[0],
                    folio                    => $r[1],
                    fecha                    => $r[6],
                    hora                     => $r[7],
                    monto                    => $monto_v,
                    forma_pago               => $r[10] || 'Efectivo',
                    paciente                 => reparar_utf8($pac_nom),
                    concepto                 => reparar_utf8($concepto_detalle),
                    id_item                  => $hon_info->{id_item},
                    tipo_tarifa              => $hon_info->{tipo_tarifa},
                    concepto_catalogo        => $hon_info->{concepto_catalogo},
                    precio_publico_catalogo  => $hon_info->{precio_publico_catalogo},
                    honorario_catalogo       => $hon_info->{honorario_catalogo},
                    retencion_clinica        => $hon_info->{retencion_clinica},
                    es_depto_consultas       => $hon_info->{es_depto_consultas},
                    tiene_honorario_catalogo => $hon_info->{tiene_honorario_catalogo},
                    estatus_liquidacion      => $liq_info ? $liq_info->{estatus} : 'PENDIENTE',
                    egreso_vinculado         => $liq_info ? $liq_info->{folio_egr} : ''
                };
                last;
            }
        }
        close $fh;
    }

    if ($recibo_encontrado) {
        print encode_json({ success => 1, data => $recibo_encontrado });
    } else {
        print encode_json({ success => 0, message => "No se encontró el recibo activo #$folio_q en esta organización." });
    }
}
elsif ($action eq 'update_costo_honorario_consulta') {
    # RBAC acotado: solo Recepcionista y Administradores, únicamente col [4] COSTO_PROVEEDOR del Depto. CONSULTAS
    if ($role !~ /Recepcionista|Administrador/i) {
        print encode_json({ success => 0, message => 'Sin permisos para actualizar Costo/Honorario de consultas.' });
        exit;
    }
    my $id_item_u   = $q->param('id_item') || '';
    my $tarifa_u    = uc($q->param('tipo_tarifa') || 'ESTANDAR');
    my $costo_raw   = $q->param('costo_honorario') // '';
    $id_item_u =~ s/^\s+|\s+$//g;
    $tarifa_u  =~ s/^\s+|\s+$//g;
    $tarifa_u  =~ s/\|//g;
    $costo_raw =~ s/[^\d\.]//g;

    if (!$id_item_u || $costo_raw eq '' || $costo_raw !~ /^\d+(?:\.\d+)?$/) {
        print encode_json({ success => 0, message => 'Parámetros inválidos (id_item y costo_honorario requeridos).' });
        exit;
    }
    my $nuevo_costo = sprintf("%.2f", $costo_raw + 0);

    my $org_clues = resolver_clues_org_api($id_empresa);
    if (!$org_clues) {
        print encode_json({ success => 0, message => 'Organización sin Catálogo Universal CLUE configurado.' });
        exit;
    }

    my $cat_idx = cargar_indice_catalogo_consultas($dat_dir_api, $org_clues);
    my $item_obj = $cat_idx->{items}{$id_item_u};
    if (!$item_obj || !$item_obj->{es_depto_consultas}) {
        print encode_json({ success => 0, message => 'Restricción de seguridad: solo se permite actualizar el Costo/Honorario de servicios pertenecientes al departamento CONSULTAS.' });
        exit;
    }

    my $prec_file = "$dat_dir_api/catalogos_CLUE/$org_clues/catalogo_precios_${org_clues}.dat";
    if (!-e $prec_file) {
        print encode_json({ success => 0, message => 'Archivo de precios del Catálogo Universal no encontrado.' });
        exit;
    }

    my $precio_ref = $cat_idx->{precios_by_key}{"${id_item_u}|${tarifa_u}"}
                  || $cat_idx->{precios_by_key}{"${id_item_u}|ESTANDAR"};
    my $tarifa_efectiva = $precio_ref ? $precio_ref->{tipo_tarifa} : $tarifa_u;

    if ($precio_ref && $precio_ref->{precio_publico} > 0 && ($nuevo_costo + 0) > $precio_ref->{precio_publico} + 0.001) {
        print encode_json({
            success => 0,
            message => sprintf("El Costo/Honorario (\$%.2f) no puede superar el Precio Público (\$%.2f) de la tarifa %s.", $nuevo_costo, $precio_ref->{precio_publico}, $tarifa_efectiva)
        });
        exit;
    }

    my $valor_anterior = '0.00';
    my $actualizado = 0;
    my @out_lines = ();
    my $hdr = "ID_PRECIO|ID_ITEM|TIPO_TARIFA|PRECIO_PUBLICO|COSTO_PROVEEDOR|ID_PROV";
    my $max_id_p = 0;

    open(my $f_rw, '+<:encoding(UTF-8)', $prec_file) or do {
        print encode_json({ success => 0, message => "Error al abrir catálogo de precios." });
        exit;
    };
    flock($f_rw, LOCK_EX);
    seek($f_rw, 0, 0);
    my $first = <$f_rw>;
    if (defined $first) {
        $first =~ s/[\r\n]+$//;
        $hdr = $first if $first ne '';
    }
    while (my $ln = <$f_rw>) {
        $ln =~ s/[\r\n]+$//;
        next if $ln =~ /^\s*$/;
        my @c = split(/\|/, $ln, -1);
        $max_id_p = $c[0] if (@c >= 1 && $c[0] =~ /^\d+$/ && $c[0] > $max_id_p);
        if (@c >= 6 && $c[1] eq $id_item_u && uc($c[2]) eq $tarifa_efectiva && !$actualizado) {
            $valor_anterior = $c[4] // '0.00';
            $c[4] = $nuevo_costo;
            $ln = join('|', @c);
            $actualizado = 1;
        }
        push @out_lines, $ln;
    }
    if (!$actualizado) {
        my $nid_p = $max_id_p + 1;
        my $ppub = $precio_ref ? sprintf("%.2f", $precio_ref->{precio_publico}) : '0.00';
        push @out_lines, join('|', $nid_p, $id_item_u, $tarifa_efectiva, $ppub, $nuevo_costo, '1');
        $actualizado = 1;
    }
    seek($f_rw, 0, 0);
    truncate($f_rw, 0);
    print $f_rw "$hdr\n";
    print $f_rw "$_\n" for @out_lines;
    flock($f_rw, LOCK_UN);
    close $f_rw;

    # Bitácora de auditoría
    my $audit_file = "$dat_dir_api/audit_honorarios_catalogo.log";
    if (open(my $fa, '>>:encoding(UTF-8)', $audit_file)) {
        flock($fa, LOCK_EX);
        my $ts_now = strftime("%Y-%m-%d %H:%M:%S", localtime);
        my $usr_a  = $session_data->{usuario} || $session_data->{uid} || 'Sistema';
        print $fa join('|', $ts_now, $id_empresa, $org_clues, $usr_a, $role, $id_item_u, $item_obj->{concepto}, $tarifa_efectiva, $valor_anterior, $nuevo_costo) . "\n";
        flock($fa, LOCK_UN);
        close $fa;
    }

    print encode_json({
        success         => 1,
        message         => "Costo / Honorario actualizado a \$$nuevo_costo en el Catálogo Universal ($tarifa_efectiva).",
        id_item         => $id_item_u,
        tipo_tarifa     => $tarifa_efectiva,
        valor_anterior  => $valor_anterior,
        costo_honorario => $nuevo_costo + 0
    });
}
elsif ($action eq 'get_recibos_deposito_control') {
    my $solo_pendientes  = defined $q->param('solo_pendientes') ? ($q->param('solo_pendientes') eq '0' ? 0 : 1) : 1;
    my $exclude_id_gasto = $q->param('exclude_id_gasto') || '';
    $exclude_id_gasto =~ s/^\s+|\s+$//g;

    my $org_clues = resolver_clues_org_api($id_empresa);
    my $target_org_rc = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my ($pacientes_map_ref, $folio_paciente_map_ref) = cargar_mapas_pacientes_org($org_clues);

    # Paso 1: recolectar todos los recibos de Depósito de Control del tenant
    my @candidatos = ();
    my %monto_recibo_map = ();
    my $recibos_file = "$dat_dir_api/folios_recibos_privados.dat";
    if (-e $recibos_file && open(my $fh, '<:encoding(UTF-8)', $recibos_file)) {
        <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @r = split /\|/, $line, -1;
            next if @r < 15;
            my $r_neg = $r[2] // '0'; $r_neg =~ s/^\s+|\s+$//g;
            if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
                next if ($r_neg ne $id_empresa && !($r_neg eq '0' && $id_empresa eq '0'));
            }
            next if (($r[14] // '') =~ /Cancelado/i);

            my $monto_ab = $r[9] || $r[8] || 0;
            my $cls = clasificar_recibo_deposito_control($r[12] // '', $r[13] // '', $monto_ab);
            next unless $cls->{es_deposito_control} && $cls->{monto_control} > 0;

            my $fol_c = normalizar_folio_corto($r[1] // '');
            $monto_recibo_map{$fol_c} = $cls->{monto_control};

            my $pac_id  = $r[5] // '';
            my $pac_nom = $pacientes_map_ref->{$pac_id} || $folio_paciente_map_ref->{$r[1]} || $folio_paciente_map_ref->{$r[0]} || '';
            if (!$pac_nom || $pac_nom =~ /^PRIV-|^EMP-/) {
                $pac_nom = "Paciente #$pac_id";
            }

            push @candidatos, {
                id_recibo       => $r[0],
                folio           => $fol_c || $r[1],
                folio_raw       => $r[1],
                fecha           => $r[6] // '',
                hora            => $r[7] // '',
                forma_pago      => $r[10] || 'Efectivo',
                paciente        => reparar_utf8($pac_nom),
                habitacion      => $cls->{habitacion},
                concepto        => $cls->{detalle},
                monto_deposito  => $cls->{monto_control},
                es_mixto        => $cls->{es_mixto}
            };
        }
        close $fh;
    }

    # Paso 2: cruzar contra reembolsos existentes en gastos.dat
    my $idx_reemb = construir_indice_reembolsos_control(
        dat_dir          => $dat_dir_api,
        id_empresa       => $target_org_rc,
        es_admin_global  => $es_admin_global,
        exclude_id_gasto => $exclude_id_gasto,
        monto_recibo_map => \%monto_recibo_map
    );

    my @resultado = ();
    my $saldo_custodia_total = 0;
    my $pendientes_total = 0;

    for my $c (@candidatos) {
        my $f = $c->{folio};
        my $info = $idx_reemb->{$f};
        my $ya_dev = $info ? ($info->{monto_reembolsado} + 0) : 0;
        my $saldo  = $c->{monto_deposito} - $ya_dev;
        $saldo = 0 if $saldo < 0.005;

        my $estatus_c = 'PENDIENTE';
        if ($saldo <= 0.009) {
            $estatus_c = 'COMPENSADO';
        } elsif ($ya_dev > 0.009) {
            $estatus_c = 'PARCIAL';
        }

        if ($saldo > 0.009) {
            $saldo_custodia_total += $saldo;
            $pendientes_total++;
        }

        next if ($solo_pendientes && $estatus_c eq 'COMPENSADO');

        $c->{monto_reembolsado} = sprintf("%.2f", $ya_dev) + 0;
        $c->{saldo_pendiente}   = sprintf("%.2f", $saldo) + 0;
        $c->{estatus_custodia}  = $estatus_c;
        $c->{gastos_vinculados} = $info ? $info->{gastos} : [];
        push @resultado, $c;
    }

    @resultado = sort { $b->{fecha} cmp $a->{fecha} || $b->{folio} cmp $a->{folio} } @resultado;
    print encode_json({
        success              => 1,
        data                 => \@resultado,
        saldo_custodia_total => sprintf("%.2f", $saldo_custodia_total) + 0,
        pendientes_count     => $pendientes_total
    });
}
elsif ($action eq 'get_ingresos') {
    my @movimientos_raw = @{ leer_tabla("$FindBin::Bin/../dat/estado_cuenta.dat") };
    my @pacientes_raw = @{ leer_todos_pacientes() };
    
    my %nombres;
    for my $p (@pacientes_raw) {
        $nombres{$p->[0]} = "$p->[1] $p->[2]";
    }
    
    my @ingresos;
    for my $m (@movimientos_raw) {
        my $tipo = $m->[3] || '';
        my $notas = $m->[10] || '';
        my $total = $m->[7] || 0;
        
        # Ignorar cotizaciones en ingresos (no son ingresos reales)
        next if $tipo eq 'Cargo' && $notas =~ /Presupuesto|Cotizacion/i;
        
        # Filtro de médico si el rol es Medico
        if ($session_data->{role} eq 'Medico') {
            next if ($m->[9] || '') ne $session_data->{id_medico};
        }
        
        if ($total > 0) {
            push @ingresos, {
                id_movimiento => $m->[1],
                id_paciente => $m->[2],
                id_os => $m->[0],
                fecha => $m->[8],
                tipo => $tipo,
                concepto => $m->[4],
                cargo => ($tipo eq 'Cargo') ? $total : 0,
                abono => ($tipo eq 'Abono') ? $total : 0,
                paciente_nombre => $m->[11] || $nombres{$m->[2]} || 'Desconocido'
            };
        }
    }
    
    @ingresos = sort { $b->{fecha} cmp $a->{fecha} } @ingresos;
    print encode_json({ success => 1, data => \@ingresos });
}
elsif ($action eq 'get_dashboard') {
    my $f_inicio = $q->param('f_inicio') || '';
    my $f_fin    = $q->param('f_fin') || '';
    
    my $id_empresa = $session_data->{id_empresa} // '';
    my $role       = $session_data->{role} // 'Invitado';
    my $id_medico  = $session_data->{id_medico} // '';
    my $es_admin_global = ($role eq 'Administrador Global') ? 1 : 0;
    my ($sec,$min,$hour,$mday,$mon,$year) = localtime(time);
    my $hoy_str = sprintf("%04d-%02d-%02d", $year+1900, $mon+1, $mday);

    # 0. Resolver CLUES de la organización
    my $org_clues = '';
    my $negocios_file = "$FindBin::Bin/../dat/negocios.dat";
    if (-e $negocios_file) {
        my $neg_data = leer_tabla($negocios_file);
        foreach my $n (@$neg_data) {
            if ($n->[0] eq $id_empresa || (!$id_empresa && $n->[0] eq '0')) {
                $org_clues = $n->[18] // '';
                last;
            }
        }
    }
    $org_clues ||= 'QTSMP000116';

    # 1. Mapear pacientes y médicos de la organización
    my %pacientes_org;
    my %medicos_org;

    # 1.1 Pacientes estándar (bóveda multitenant; Admin Global consolida todos los tenants)
    for my $f (@{ leer_pacientes_para_sesion($session_data) }) {
        my $id_pac = $f->[0];
        next unless defined $id_pac && $id_pac ne '';
        my $tenant_pac = $f->[13] // '';
        my ($org_pac) = split(/:/, $tenant_pac);
        if ($es_admin_global || (defined $org_pac && $org_pac ne '' && $org_pac eq $id_empresa) || (($id_empresa eq '0' || $id_empresa eq '') && (!defined $org_pac || $org_pac eq '' || $org_pac eq '0'))) {
            $pacientes_org{$id_pac} = 1;
        }
    }

    # 1.2 Pacientes Privados y Empleados Municipio (CLUE)
    if ($org_clues) {
        my $priv_file = "$FindBin::Bin/../dat/catalogos_CLUE/$org_clues/pacientes_privados_${org_clues}.dat";
        if (-e $priv_file && open(my $fhpriv, '<:utf8', $priv_file)) {
            while (my $line = <$fhpriv>) {
                chomp $line;
                next if $line =~ /^ID_PACIENTE/ || $line =~ /^\s*$/;
                my @f = split(/\|/, $line);
                $pacientes_org{$f[0]} = 1 if $f[0];
            }
            close $fhpriv;
        }

        my $emp_file = "$FindBin::Bin/../dat/catalogos_CLUE/$org_clues/empleadosmun_${org_clues}.dat";
        if (-e $emp_file && open(my $fhemp, '<:utf8', $emp_file)) {
            while (my $line = <$fhemp>) {
                chomp $line;
                my @f = split(/!/, $line);
                if (@f >= 2 && $f[0] ne '$c_clinumempleado') {
                    $pacientes_org{"EMP-$f[0]"} = 1;
                    $pacientes_org{$f[0]} = 1;
                }
            }
            close $fhemp;
        }

        my $med_file = "$FindBin::Bin/../dat/catalogos_CLUE/$org_clues/medicos_${org_clues}.dat";
        if (-e $med_file && open(my $fhmed, '<:utf8', $med_file)) {
            while (my $line = <$fhmed>) {
                chomp $line;
                my @f = split(/\|/, $line);
                $medicos_org{$f[0]} = 1 if $f[0];
            }
            close $fhmed;
        }
    }

    # 2. Mapear usuarios de la organización (para gastos y autorizaciones)
    my %usuarios_org;
    my $user_file = "$FindBin::Bin/../dat/usuarios.dat";
    if (-e $user_file && open(my $fhu, '<:utf8', $user_file)) {
        while (my $l = <$fhu>) {
            chomp $l;
            next if $l =~ /^id!/ || $l =~ /^\s*$/;
            my @u = split(/!/, $l, -1);
            my $u_name = $u[1] || '';
            my $u_biz  = $u[6] || '0:0';
            my ($u_org) = split(/:/, $u_biz);
            if ($es_admin_global || (defined $u_org && $u_org ne '' && $u_org eq $id_empresa) || (($id_empresa eq '0' || $id_empresa eq '') && ($u_biz eq '0:0' || !defined $u_org || $u_org eq '0'))) {
                $usuarios_org{$u_name} = 1;
            }
        }
        close $fhu;
    }

    # 3. Recibos Emitidos e Ingresos en Caja (folios_recibos_privados y publicos)
    my $total_recibos_periodo = 0;
    my $total_recibos_hoy = 0;
    my $ingresos_recibos = 0;
    my %metodos_pago;

    # Pre-cargar meses para serie histórica
    my @meses_info;
    my %meses_ingresos;
    my %meses_gastos;
    my @nombres_mes = qw(Ene Feb Mar Abr May Jun Jul Ago Sep Oct Nov Dic);

    for (my $i = 5; $i >= 0; $i--) {
        my ($s,$mn,$h,$md,$mo,$yr) = localtime(time - ($i * 30 * 86400));
        my $ym = sprintf("%04d-%02d", $yr+1900, $mo+1);
        my $label = $nombres_mes[$mo] . " " . substr($yr+1900, 2, 2);
        push @meses_info, { ym => $ym, label => $label };
        $meses_ingresos{$ym} = 0;
        $meses_gastos{$ym} = 0;
    }

    my $cxc_estado = 0;
    my $depositos_control_periodo = 0;
    my $depositos_control_total_hist = 0;
    my %monto_deposito_hist_map = ();

    foreach my $rf ("$FindBin::Bin/../dat/folios_recibos_privados.dat", "$FindBin::Bin/../dat/folios_recibos_publicos.dat") {
        if (-e $rf && open(my $fhr, '<:encoding(UTF-8)', $rf)) {
            <$fhr>; # cabecera
            my $es_publico = ($rf =~ /folios_recibos_publicos\.dat/) ? 1 : 0;
            while (my $rline = <$fhr>) {
                chomp $rline;
                next if $rline =~ /^\s*$/;
                my @r = split(/\|/, $rline, -1);
                next if scalar(@r) < 7;
                my $r_negocio = $r[2] // '0';
                $r_negocio =~ s/^\s+|\s+$//g;
                my $r_fecha   = $r[6] // '';
                my $r_estatus = $r[14] // '';
                my $r_metodo  = $r[10] // 'Efectivo';
                my $r_monto   = $r[9] || 0;
                $r_monto =~ s/[^\d\.]//g;
                $r_monto = ($r_monto eq '') ? 0 : ($r_monto + 0);
                my $r_cargos  = $r[8] || 0;
                $r_cargos =~ s/[^\d\.]//g;
                $r_cargos = ($r_cargos eq '') ? 0 : ($r_cargos + 0);

                # Filtro multi-tenant por negocio conforme a regla 2.6
                if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
                    next if ($r_negocio ne $id_empresa);
                }

                # Filtro por rol
                if ($role eq 'Recepcionista') {
                    my $r_elab = $r[11] || '';
                    my $mi_user = $session_data->{usuario} // '';
                    my $mi_uid  = $session_data->{uid} // '';
                    my $mi_mail = $session_data->{correo_login} // '';
                    next unless ($r_elab eq $mi_user || $r_elab eq $mi_uid || $r_elab eq $mi_mail);
                } elsif ($role eq 'Medico') {
                    my $r_med = $r[15] || '';
                    my $r_elab = $r[11] || '';
                    next unless ($r_med eq $id_medico || ($r_elab && ($r_elab eq $session_data->{usuario} || $r_elab eq $session_data->{uid})));
                }

                # Clasificación de Depósito de Control (Ingreso Temporal Aislado)
                my $cls_ctrl = (!$es_publico)
                    ? clasificar_recibo_deposito_control($r[12] // '', $r[13] // '', $r_monto)
                    : { es_deposito_control => 0, monto_control => 0, monto_operativo => $r_monto };
                my $monto_op_rec   = $cls_ctrl->{monto_operativo};
                my $monto_ctrl_rec = $cls_ctrl->{monto_control};

                if (!$es_publico && $r_estatus !~ /Cancelado/i && $cls_ctrl->{es_deposito_control} && $monto_ctrl_rec > 0) {
                    my $fol_c = normalizar_folio_corto($r[1] // '');
                    $monto_deposito_hist_map{$fol_c} = $monto_ctrl_rec if $fol_c ne '';
                    $depositos_control_total_hist += $monto_ctrl_rec;
                }

                if ($r_fecha eq $hoy_str && (!$cls_ctrl->{es_deposito_control} || $cls_ctrl->{es_mixto})) {
                    $total_recibos_hoy++;
                }

                # Histórico semestral (solo ingresos operativos cobrados de recibos privados)
                my ($ym_r) = $r_fecha =~ /^(\d{4}-\d{2})/;
                if ($ym_r && exists $meses_ingresos{$ym_r} && $r_estatus !~ /Cancelado/i && !$es_publico && $monto_op_rec > 0) {
                    $meses_ingresos{$ym_r} += $monto_op_rec;
                }

                # Filtro por rango
                if ($f_inicio && $f_fin) {
                    next if ($r_fecha lt $f_inicio || $r_fecha gt $f_fin);
                } elsif ($f_inicio) {
                    next if ($r_fecha lt $f_inicio);
                } elsif ($f_fin) {
                    next if ($r_fecha gt $f_fin);
                }

                if (!$cls_ctrl->{es_deposito_control} || $cls_ctrl->{es_mixto}) {
                    $total_recibos_periodo++;
                }

                if ($r_estatus !~ /Cancelado/i) {
                    if (!$es_publico) {
                        if ($monto_op_rec > 0) {
                            $ingresos_recibos += $monto_op_rec;
                            $metodos_pago{$r_metodo} += $monto_op_rec;
                        }
                        if ($monto_ctrl_rec > 0) {
                            $depositos_control_periodo += $monto_ctrl_rec;
                        }
                    } else {
                        # Pilar 2.4: Subsidios del Estado computan a CxC Estado (col 8 TOTAL_CARGOS)
                        # Exclusivo de Administrador; la recepcionista no gestiona cartera pública
                        $cxc_estado += $r_cargos if ($role ne 'Recepcionista');
                    }
                }
            }
            close $fhr;
        }
    }

    # 4. Movimientos y Cuentas por Cobrar (desde estado_cuenta.dat)
    # RBAC: Para Recepcionista NO se procesa estado_cuenta.dat ya que la cartera global y abonos
    # son de gestión administrativa/médica, y su flujo de caja real proviene exclusivamente de sus recibos en caja.
    my ($ingresos_edc, $cxc) = (0, 0);
    my %saldos;

    if ($role ne 'Recepcionista') {
        my @movs = @{ leer_tabla("$FindBin::Bin/../dat/estado_cuenta.dat") };

        for my $m (@movs) {
            my $id_pac = $m->[2] || '';
            my $tipo   = $m->[3] || '';
            my $notas  = $m->[10] || '';
            my $total  = $m->[7] || 0;
            my $fecha  = $m->[8] || '';
            my $id_med = $m->[9] || '';

            # Excluir cotizaciones del balance de cargos
            next if $tipo eq 'Cargo' && $notas =~ /Presupuesto|Cotizacion/i;

            # Filtro multi-tenant permisivo e inteligente
            my $pertenece = $es_admin_global ? 1 : 0;
            $pertenece = 1 if $pacientes_org{$id_pac};
            $pertenece = 1 if $id_med && $medicos_org{$id_med};
            $pertenece = 1 if ($id_pac =~ /^PRIV-|^EMP-/ && ($pacientes_org{$id_pac} || $id_empresa eq '0'));
            next unless $pertenece;

            if ($role eq 'Medico') {
                next if ($id_med ne $id_medico);
            }

            $saldos{$id_pac} ||= { cargo => 0, abono => 0 };
            if ($tipo eq 'Cargo') { $saldos{$id_pac}{cargo} += $total; }
            if ($tipo eq 'Abono') { $saldos{$id_pac}{abono} += $total; }

            my $dentro_de_rango = 1;
            if ($f_inicio && $f_fin) {
                $dentro_de_rango = ($fecha ge $f_inicio && $fecha le $f_fin) ? 1 : 0;
            } elsif ($f_inicio) {
                $dentro_de_rango = ($fecha ge $f_inicio) ? 1 : 0;
            } elsif ($f_fin) {
                $dentro_de_rango = ($fecha le $f_fin) ? 1 : 0;
            }

            if ($dentro_de_rango && $tipo eq 'Abono') {
                $ingresos_edc += $total;
            }

            # Complementar histórico si no hubo recibos en ese mes
            my ($ym_m) = $fecha =~ /^(\d{4}-\d{2})/;
            if ($ym_m && exists $meses_ingresos{$ym_m} && $tipo eq 'Abono' && $ingresos_recibos == 0) {
                $meses_ingresos{$ym_m} += $total;
            }
        }

        # Calcular CxC privada estrictamente desde saldos de pacientes privados (no EMP-)
        for my $id (keys %saldos) {
            next if $id =~ /^EMP-/;
            my $pend = $saldos{$id}{cargo} - $saldos{$id}{abono};
            if ($pend > 0.01) {
                $cxc += $pend;
            }
        }
    }

    # Ingreso mandante: Para Recepcionista es 100% sus recibos en caja; para otros roles recibos o edc
    my $ingresos_totales = ($role eq 'Recepcionista') 
        ? $ingresos_recibos 
        : (($ingresos_recibos > 0) ? $ingresos_recibos : $ingresos_edc);

    # 5. Egresos (desde gastos.dat, aislando Reembolso de Control de Gastos Operativos)
    my $target_org_dash = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my ($c_map_dash) = cargar_mapas_cat_orig_tenant($target_org_dash);
    my @gastos_raw = @{ leer_tabla("$FindBin::Bin/../dat/gastos.dat") };
    my $egresos_totales = 0;
    my $reembolsos_control_periodo = 0;
    my $reembolsos_control_total_hist = 0;

    for my $g (@gastos_raw) {
        my $g_fecha   = $g->[1] || '';
        my $g_creador = $g->[10] || '';
        my $monto     = $g->[6] || 0;
        $monto =~ s/[^\d\.]//g;
        $monto = ($monto eq '') ? 0 : ($monto + 0);

        # Filtro multi-tenant estricto por ID_NEGOCIO real (columna 11)
        my $g_negocio = $g->[11] // '0';
        $g_negocio =~ s/^\s+|\s+$//g;
        if (defined $id_empresa && $id_empresa ne '' && !$es_admin_global) {
            next if ($g_negocio ne $id_empresa);
        }

        if ($role eq 'Recepcionista') {
            my $mi_user = $session_data->{usuario} // '';
            my $mi_uid  = $session_data->{uid} // '';
            my $mi_mail = $session_data->{correo_login} // '';
            next unless ($g_creador eq $mi_user || $g_creador eq $mi_uid || $g_creador eq $mi_mail);
        }

        my $g_cat_nom = $c_map_dash->{$g->[2] // ''} // '';
        my $es_reemb_g = es_categoria_reembolso_control($g_cat_nom);

        if ($es_reemb_g) {
            $reembolsos_control_total_hist += $monto;
        } else {
            # Serie histórica de gastos operativos
            my ($ym_g) = $g_fecha =~ /^(\d{4}-\d{2})/;
            if ($ym_g && exists $meses_gastos{$ym_g}) {
                $meses_gastos{$ym_g} += $monto;
            }
        }

        # Filtro por rango
        if ($f_inicio && $f_fin) {
            next if ($g_fecha lt $f_inicio || $g_fecha gt $f_fin);
        } elsif ($f_inicio) {
            next if ($g_fecha lt $f_inicio);
        } elsif ($f_fin) {
            next if ($g_fecha gt $f_fin);
        }

        if ($es_reemb_g) {
            $reembolsos_control_periodo += $monto;
        } else {
            $egresos_totales += $monto;
        }
    }

    # Calcular Saldo Vivo en Custodia (recibos de depósito de control pendientes de devolución)
    my $idx_reemb_dash = construir_indice_reembolsos_control(
        dat_dir          => $dat_dir_api,
        id_empresa       => $target_org_dash,
        es_admin_global  => $es_admin_global,
        monto_recibo_map => \%monto_deposito_hist_map
    );
    my $saldo_custodia_abierto = 0;
    my $pendientes_custodia_cnt = 0;
    for my $f_dep (keys %monto_deposito_hist_map) {
        my $dev = $idx_reemb_dash->{$f_dep} ? ($idx_reemb_dash->{$f_dep}->{monto_reembolsado} + 0) : 0;
        my $pend = $monto_deposito_hist_map{$f_dep} - $dev;
        if ($pend > 0.009) {
            $saldo_custodia_abierto += $pend;
            $pendientes_custodia_cnt++;
        }
    }
    my $tiene_actividad_custodia = ($depositos_control_total_hist > 0 || $reembolsos_control_total_hist > 0) ? 1 : 0;

    # 6. Cotizaciones activas (desde cotizaciones.dat)
    # Exclusivas de Administrador/Médico; la recepcionista no gestiona presupuestos clínicos
    my $cotizaciones = 0;
    if ($role ne 'Recepcionista') {
        my $cot_dat = "$FindBin::Bin/../dat/cotizaciones.dat";
        if (-e $cot_dat && open(my $fhc, '<:encoding(UTF-8)', $cot_dat)) {
            <$fhc>; # cabecera
            while (my $cline = <$fhc>) {
                chomp $cline;
                next if $cline =~ /^\s*$/;
                my @cv = split /\|/, $cline, -1;
                next unless scalar(@cv) >= 5;
                my $c_id_pac = $cv[1] || '';
                my $c_monto  = $cv[3] + 0;
                my $c_fecha  = $cv[4] || '';
                my $c_estado = $cv[6] // 'Pendiente';
                next if $c_estado =~ /Convertida|Cerrada/i;

                # Filtro multi-tenant
                next unless $es_admin_global || $pacientes_org{$c_id_pac} || $c_id_pac =~ /^PRIV-|^EMP-/;

                if ($f_inicio && $f_fin) {
                    next if ($c_fecha lt $f_inicio || $c_fecha gt $f_fin);
                } elsif ($f_inicio) {
                    next if ($c_fecha lt $f_inicio);
                } elsif ($f_fin) {
                    next if ($c_fecha gt $f_fin);
                }
                $cotizaciones += $c_monto;
            }
            close $fhc;
        }
    }

    my $ticket_promedio = $total_recibos_periodo > 0 ? ($ingresos_totales / $total_recibos_periodo) : 0;
    my $utilidad_neta = $ingresos_totales - $egresos_totales;

    my @chart_labels   = map { $_->{label} } @meses_info;
    my @chart_ingresos = map { $meses_ingresos{$_->{ym}} || 0 } @meses_info;
    my @chart_gastos   = map { $meses_gastos{$_->{ym}} || 0 } @meses_info;

    print encode_json({
        success         => 1,
        ingresos        => $ingresos_totales,
        cxc             => $cxc,
        cxc_estado      => $cxc_estado,
        gastos          => $egresos_totales,
        utilidad        => $utilidad_neta,
        cotizaciones    => $cotizaciones,
        facturacion     => 0,
        recibos_periodo => $total_recibos_periodo,
        recibos_hoy     => $total_recibos_hoy,
        ticket_promedio => sprintf("%.2f", $ticket_promedio),
        metodos_pago    => \%metodos_pago,
        custodia_controles => {
            tiene_actividad        => $tiene_actividad_custodia,
            depositos_periodo      => sprintf("%.2f", $depositos_control_periodo) + 0,
            reembolsos_periodo     => sprintf("%.2f", $reembolsos_control_periodo) + 0,
            neto_periodo           => sprintf("%.2f", $depositos_control_periodo - $reembolsos_control_periodo) + 0,
            saldo_custodia_abierto => sprintf("%.2f", $saldo_custodia_abierto) + 0,
            pendientes_count       => $pendientes_custodia_cnt
        },
        chart_series    => {
            labels   => \@chart_labels,
            ingresos => \@chart_ingresos,
            gastos   => \@chart_gastos
        }
    });
}
elsif ($action eq 'get_categorias_gastos') {
    auto_seed_categorias_org($id_empresa);

    my @cat = @{ leer_tabla("$FindBin::Bin/../dat/categorias.dat") };
    my @subcat = @{ leer_tabla("$FindBin::Bin/../dat/sub_categoria.dat") };
    my @subcat3 = @{ leer_tabla("$FindBin::Bin/../dat/sub_categoria_nivel3.dat") };
    
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';

    my @cat_map = ();
    for my $c (@cat) {
        my $biz = $c->[3] // '0';
        $biz =~ s/^\s+|\s+$//g;
        if ($es_admin_global || $biz eq $target_org) {
            push @cat_map, { id => $c->[0], nombre => $c->[1], desc => $c->[2], id_negocio => $biz };
        }
    }

    my @subcat_map = ();
    for my $s (@subcat) {
        my $biz = $s->[4] // '0';
        $biz =~ s/^\s+|\s+$//g;
        if ($es_admin_global || $biz eq $target_org) {
            push @subcat_map, { id => $s->[0], id_cat => $s->[1], nombre => $s->[2], desc => $s->[3], id_negocio => $biz };
        }
    }

    my @subcat3_map = ();
    for my $s3 (@subcat3) {
        my $biz = $s3->[3] // '0';
        $biz =~ s/^\s+|\s+$//g;
        if ($es_admin_global || $biz eq $target_org) {
            push @subcat3_map, { id => $s3->[0], id_subcat => $s3->[1], nombre => $s3->[2], id_negocio => $biz };
        }
    }
    
    print encode_json({ success => 1, categorias => \@cat_map, subcategorias => \@subcat_map, subcategorias3 => \@subcat3_map });
}
elsif ($action eq 'add_categoria') {
    my $nivel = $q->param('nivel') || '1';
    my $nombre = $q->param('nombre') || '';
    my $parent_id = $q->param('parent_id') || '';
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    
    if (!$nombre) {
        print encode_json({ success => 0, message => 'Nombre requerido' });
        exit;
    }
    
    if ($nivel eq '1') {
        my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_cat.counter");
        my $l = "$nid|$nombre||$target_org";
        open(my $f, ">>:encoding(UTF-8)", "$FindBin::Bin/../dat/categorias.dat");
        print $f "$l\n";
        close $f;
    } elsif ($nivel eq '2') {
        if (!$parent_id) { print encode_json({ success=>0, message=>'Padre requerido' }); exit; }
        my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_subcat.counter");
        my $l = "$nid|$parent_id|$nombre||$target_org";
        open(my $f, ">>:encoding(UTF-8)", "$FindBin::Bin/../dat/sub_categoria.dat");
        print $f "$l\n";
        close $f;
    } elsif ($nivel eq '3') {
        if (!$parent_id) { print encode_json({ success=>0, message=>'Padre requerido' }); exit; }
        my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_subcat3.counter");
        my $l = "$nid|$parent_id|$nombre|$target_org";
        open(my $f, ">>:encoding(UTF-8)", "$FindBin::Bin/../dat/sub_categoria_nivel3.dat");
        print $f "$l\n";
        close $f;
    }
    print encode_json({ success => 1 });
}
elsif ($action eq 'edit_categoria') {
    my $id = $q->param('id');
    my $nivel = $q->param('nivel');
    my $nombre = $q->param('nombre') || '';
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    
    if (!$id || !$nivel || !$nombre) {
        print encode_json({ success=>0, message=>'ID, nivel o nombre faltante' });
        exit;
    }
    
    my $file = "";
    if ($nivel eq '1') { $file = "categorias.dat"; }
    elsif ($nivel eq '2') { $file = "sub_categoria.dat"; }
    elsif ($nivel eq '3') { $file = "sub_categoria_nivel3.dat"; }
    
    my $path = "$FindBin::Bin/../dat/$file";
    my @lines;
    open(my $in, "<:encoding(UTF-8)", $path);
    while(<$in>) {
        my $line = $_;
        chomp($line);
        my @cols = split(/\|/, $line, -1);
        my $biz = $cols[-1] // '0';
        $biz =~ s/^\s+|\s+$//g;
        my $es_propio = ($es_admin_global || $biz eq $target_org);

        if ($cols[0] eq $id && $es_propio) {
            if ($nivel eq '1') {
                $cols[1] = $nombre;
            } elsif ($nivel eq '2' || $nivel eq '3') {
                $cols[2] = $nombre;
            }
            push @lines, join("|", @cols);
        } else {
            push @lines, $line;
        }
    }
    close $in;
    
    open(my $out, ">:encoding(UTF-8)", $path);
    for my $l (@lines) {
        print $out "$l\n";
    }
    close $out;
    
    print encode_json({ success => 1 });
}
elsif ($action eq 'delete_categoria') {
    my $id = $q->param('id');
    my $nivel = $q->param('nivel');
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    
    if (!$id || !$nivel) { print encode_json({ success=>0, message=>'ID o nivel faltante' }); exit; }
    
    # Validation against gastos del tenant actual
    my @gastos = @{ leer_tabla("$FindBin::Bin/../dat/gastos.dat") };
    for my $g (@gastos) {
        my $g_neg = $g->[11] // '0';
        $g_neg =~ s/^\s+|\s+$//g;
        next unless ($es_admin_global || $g_neg eq $target_org);

        # g[2] is id_cat, g[3] is id_subcat, g[4] is id_subcat3
        if ($nivel eq '1' && $g->[2] eq $id) {
            print encode_json({ success=>0, message=>'No se puede borrar porque hay gastos registrados con esta categoría.' });
            exit;
        } elsif ($nivel eq '2' && $g->[3] eq $id) {
            print encode_json({ success=>0, message=>'No se puede borrar porque hay gastos registrados con esta subcategoría.' });
            exit;
        } elsif ($nivel eq '3' && $g->[4] eq $id) {
            print encode_json({ success=>0, message=>'No se puede borrar porque hay gastos registrados con este detalle.' });
            exit;
        }
    }
    
    # Do deletion aislada por tenant
    my $file = "";
    if ($nivel eq '1') { $file = "categorias.dat"; }
    elsif ($nivel eq '2') { $file = "sub_categoria.dat"; }
    elsif ($nivel eq '3') { $file = "sub_categoria_nivel3.dat"; }
    
    my $path = "$FindBin::Bin/../dat/$file";
    my @lines;
    open(my $in, "<:encoding(UTF-8)", $path);
    while(<$in>) {
        my $line = $_;
        chomp($line);
        my @cols = split(/\|/, $line, -1);
        my $biz = $cols[-1] // '0';
        $biz =~ s/^\s+|\s+$//g;
        my $es_propio = ($es_admin_global || $biz eq $target_org);

        if ($cols[0] eq $id && $cols[0] ne 'id' && $es_propio) {
            # Skip this line
        } else {
            push @lines, $line;
        }
    }
    close $in;
    
    open(my $out, ">:encoding(UTF-8)", $path);
    for my $l (@lines) {
        print $out "$l\n";
    }
    close $out;
    
    print encode_json({ success => 1 });
}
elsif ($action eq 'get_origenes_dinero') {
    auto_seed_origenes_org($id_empresa);

    my $origen_file = "$FindBin::Bin/../dat/origen_dinero.dat";
    my @orig = ();
    if (-e $origen_file) {
        @orig = @{ leer_tabla($origen_file) };
    }
    
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    my @orig_map = ();
    for my $o (@orig) {
        my $biz = $o->[3] // '0';
        $biz =~ s/^\s+|\s+$//g;
        if ($es_admin_global || $biz eq $target_org) {
            push @orig_map, { id => $o->[0], nombre => $o->[1], desc => $o->[2], id_negocio => $biz };
        }
    }
    
    print encode_json({ success => 1, origenes => \@orig_map });
}
elsif ($action eq 'add_origen_dinero') {
    my $nombre = $q->param('nombre') || '';
    my $desc = $q->param('desc') || '';
    my $target_org = (defined $id_empresa && $id_empresa ne '') ? $id_empresa : '0';
    if (!$nombre) {
        print encode_json({ success => 0, message => 'Nombre requerido' });
        exit;
    }
    my $nid = obtener_nuevo_id("$FindBin::Bin/../dat/id_origen_dinero.counter");
    my $l = "$nid|$nombre|$desc|$target_org";
    open(my $f, ">>:encoding(UTF-8)", "$FindBin::Bin/../dat/origen_dinero.dat");
    print $f "$l\n";
    close $f;
    print encode_json({ success => 1 });
}
elsif ($action eq 'edit_origen_dinero') {
    my $id = $q->param('id');
    my $nombre = $q->param('nombre') || '';
    my $desc = $q->param('desc') || '';
    
    if (!$id || !$nombre) {
        print encode_json({ success=>0, message=>'ID o nombre faltante' });
        exit;
    }
    
    my $path = "$FindBin::Bin/../dat/origen_dinero.dat";
    my @lines;
    open(my $in, "<:encoding(UTF-8)", $path);
    while(<$in>) {
        my $line = $_;
        chomp($line);
        my @cols = split(/\|/, $line, -1);
        if ($cols[0] eq $id) {
            $cols[1] = $nombre;
            $cols[2] = $desc;
            push @lines, join("|", @cols);
        } else {
            push @lines, $line;
        }
    }
    close $in;
    
    open(my $out, ">:encoding(UTF-8)", $path);
    for my $l (@lines) {
        print $out "$l\n";
    }
    close $out;
    
    print encode_json({ success => 1 });
}
elsif ($action eq 'delete_origen_dinero') {
    my $id = $q->param('id');
    if (!$id) { print encode_json({ success=>0, message=>'ID faltante' }); exit; }
    
    my @gastos = @{ leer_tabla("$FindBin::Bin/../dat/gastos.dat") };
    for my $g (@gastos) {
        if (($g->[9] || '') eq $id) {
            print encode_json({ success=>0, message=>'No se puede borrar porque hay gastos registrados con este origen de dinero.' });
            exit;
        }
    }
    
    my $path = "$FindBin::Bin/../dat/origen_dinero.dat";
    my @lines;
    open(my $in, "<:encoding(UTF-8)", $path);
    while(<$in>) {
        my $line = $_;
        chomp($line);
        my @cols = split(/\|/, $line, -1);
        if ($cols[0] eq $id && $cols[0] ne 'id') {
            # Skip this line
        } else {
            push @lines, $line;
        }
    }
    close $in;
    
    open(my $out, ">:encoding(UTF-8)", $path);
    for my $l (@lines) {
        print $out "$l\n";
    }
    close $out;
    
    print encode_json({ success => 1 });
}
else {
    print encode_json({ success => 0, message => "Acción desconocida" });
}
