package utils::sub_sidebar;

use strict;
use warnings;
use utf8;
use File::Spec;
use FindBin;
use Exporter 'import';

our @EXPORT_OK = qw(render_sidebar render_sidebar_footer);

sub render_sidebar {
    my %args = @_;
    my $usuario       = $args{usuario} || 'Usuario';
    my $role          = $args{role} || 'Visitante';
    my $id_medico     = $args{id_medico} || '';
    my $pagina_actual = $args{pagina_actual} || ''; # 'dashboard', 'pacientes', 'agenda', etc.
    my $id_paciente   = $args{id_paciente} || '';

    if (!$id_paciente) {
        eval {
            require CGI;
            my $qc = CGI->new;
            $id_paciente = $qc->param('id') || $qc->param('id_paciente') || '';
        };
    }

    my $iniciales = '';
    my @nombres = split(/\s+/, $usuario);
    $iniciales .= uc(substr($nombres[0], 0, 1)) if @nombres > 0;
    $iniciales .= uc(substr($nombres[1], 0, 1)) if @nombres > 1;

    # Rutas de datos
    my $dat_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat');
    my $menu_file  = File::Spec->catfile($dat_dir, 'menu_cards.dat');
    my $roles_file = File::Spec->catfile($dat_dir, 'roles.dat');

    my %menu_registry = ();
    if (-e $menu_file) {
        open(my $mf, '<:utf8', $menu_file) or die $!;
        while(my $line = <$mf>) {
            chomp($line);
            next if $line =~ /^#|^\s*$/;
            my @f = split(/\|/, $line);
            $menu_registry{$f[0]} = {
                url => $f[1],
                title => $f[2],
                desc => $f[3],
                icon => $f[4],
                color => $f[5]
            };
        }
        close($mf);
    }

    my @allowed_modules = ();
    if (-e $roles_file) {
        open(my $rf, '<:utf8', $roles_file) or die $!;
        while(my $line = <$rf>) {
            chomp($line);
            next if $line =~ /^#|^\s*$/;
            my @f = split(/\|/, $line);
            if ($f[0] eq $role) {
                @allowed_modules = @f[2..$#f];
                last;
            }
        }
        close($rf);
    }

    # --- CONTROL DINÁMICO DE CAPACIDADES SAAS Y ESPECIALIDAD PRINCIPAL ---
    my $id_empresa   = 0;
    my $id_usr_sess  = $id_medico || '';
    eval {
        my $sd = main::check_session();
        $id_empresa  = $sd->{id_empresa} || 0;
        $id_usr_sess = $sd->{id_registro} || $sd->{id_medico} || $id_usr_sess;
    };

    my %capacidades = ();
    my $tipo_org = '';
    my $org_espe_principal = '';

    my $config_file = File::Spec->catfile($dat_dir, 'negocios_config.dat');
    if (-e $config_file && open(my $cf, '<:utf8', $config_file)) {
        while (my $line = <$cf>) {
            chomp($line);
            next if $line =~ /^#|^\s*$/;
            my ($biz_id, $key, $val) = split(/\|/, $line);
            if ($biz_id eq $id_empresa) {
                if ($key eq 'CAPACIDAD') {
                    $capacidades{$val} = 1;
                } elsif ($key eq 'TIPO_ORGANIZACION') {
                    $tipo_org = $val;
                } elsif ($key eq 'ESPECIALIDAD_PRINCIPAL' || $key eq 'ESPECIALIDAD') {
                    $org_espe_principal = $val;
                }
            }
        }
        close($cf);
    }

    # Si no se encontró en negocios_config.dat, consultar en usuarios.dat la especialidad de la organización
    if (!$org_espe_principal) {
        my $usr_file = File::Spec->catfile($dat_dir, 'usuarios.dat');
        if (-e $usr_file && open(my $uf, '<:utf8', $usr_file)) {
            while (my $line = <$uf>) {
                chomp($line);
                next if $line =~ /^#|^\s*$/;
                my @f = split(/!/, $line);
                next if @f < 8;
                my ($u_org) = split(/:/, $f[6] // '');
                if (defined $u_org && $u_org eq $id_empresa) {
                    if ($f[5] =~ /Administrador Organizacion/i || $f[5] =~ /Medico/i) {
                        if ($f[7] && $f[7] ne '' && $f[7] ne '0') {
                            $org_espe_principal = $f[7];
                            last;
                        }
                    }
                }
            }
            close($uf);
        }
    }

    my $org_es_odontologia = 0;
    if ($org_espe_principal eq '100' || lc($org_espe_principal) =~ /odonto/i) {
        $org_es_odontologia = 1;
    }

    if ($id_empresa && $role ne 'Administrador Global') {
        # Si tenemos capacidades configuradas, filtramos
        if (keys %capacidades) {
            my %modulo_capacidad = (
                'agenda'    => 'Agenda',
                'pacientes' => 'Expediente Clínico',
                'finanzas'  => 'Facturación',
                'reportes'  => 'Facturación',
                'productos' => 'Inventario',
                'servicios' => 'Facturación',
            );

            my @filtered_modules = ();
            foreach my $mod (@allowed_modules) {
                my $trimmed_mod = $mod;
                $trimmed_mod =~ s/^\s+|\s+$//g;
                if (exists $modulo_capacidad{$trimmed_mod}) {
                    # --- REGLA DE BYPASS DE CAPACIDADES ---
                    # 1. 'pacientes' siempre visible para Administrador Organizacion, Medico y Recepcionista
                    if ($trimmed_mod eq 'pacientes' && ($role eq 'Administrador Organizacion' || $role eq 'Medico' || $role =~ /Recepcionista/i)) {
                        push @filtered_modules, $mod;
                        next;
                    }
                    # 2. 'servicios' y 'productos' siempre visibles para Administrador Organizacion
                    if ($role eq 'Administrador Organizacion' && ($trimmed_mod eq 'servicios' || $trimmed_mod eq 'productos')) {
                        push @filtered_modules, $mod;
                        next;
                    }
                    # 3. 'finanzas' y 'reportes' siempre visibles para Administrador Organizacion y Recepcionista
                    if ($trimmed_mod eq 'finanzas' || $trimmed_mod eq 'reportes') {
                        if ($role eq 'Administrador Organizacion' || $role =~ /Recepcionista/i) {
                            push @filtered_modules, $mod;
                            next;
                        }
                    }

                    my $required_cap = $modulo_capacidad{$trimmed_mod};
                    if ($capacidades{$required_cap}) {
                        push @filtered_modules, $mod;
                    }
                } else {
                    push @filtered_modules, $mod; # Módulos core sin restricción (ej: clinicas, usuarios)
                }
            }
            @allowed_modules = @filtered_modules;
        }
    }

    my %module_styles = (
        'agenda'           => { icon => 'calendar_month',   bg => 'var(--calendar-bg)',    color => 'var(--calendar-event)' },
        'pacientes'        => { icon => 'groups',           bg => 'var(--surface-secondary)', color => 'var(--icon-purple)' },
        'finanzas'         => { icon => 'payments',         bg => 'var(--surface-info)',      color => 'var(--income)' },
        'clinicas'         => { icon => 'domain',           bg => 'var(--surface-blue)',      color => 'var(--primary-blue)' },
        'usuarios'         => { icon => 'person_add',       bg => 'var(--surface-secondary)', color => 'var(--icon-purple)' },
        'servicios'        => { icon => 'medical_services', bg => 'var(--surface-info)',      color => 'var(--confirmation)' },
        'productos'        => { icon => 'inventory_2',      bg => 'var(--surface-warn)',      color => 'var(--alert)' },
        'reportes'         => { icon => 'analytics',        bg => 'var(--surface-info)',      color => 'var(--confirmation)' },
        'tecnico'          => { icon => 'build',            bg => 'var(--surface-warn)',      color => 'var(--alert)' },
        'sync_google'      => { icon => 'sync',             bg => 'var(--calendar-bg)',       color => 'var(--calendar-event)' },
        'mis_citas'        => { icon => 'event_available',  bg => 'var(--surface-blue)',      color => 'var(--primary-blue)' },
        'mi_historial'     => { icon => 'medical_information', bg => 'var(--surface-secondary)', color => 'var(--icon-purple)' },
        'mi_estado_cuenta' => { icon => 'account_balance_wallet', bg => 'var(--surface-info)', color => 'var(--income)' },
        'inbox_paciente'   => { icon => 'inbox',            bg => 'var(--surface-warn)',      color => 'var(--alert)' }
    );

    # The Google Auth script needs to know the correct base URL
    # So we use standard relative paths since this is called from views/
    
    print <<HTML;
<link rel="stylesheet" href="../css/sub_sidebar.css?v=$^T">
<script src="../js/spa_router.js?v=$^T" defer></script>
<script src="../js/sub_sidebar.js?v=$^T" defer></script>

<div class="sdm-layout-wrapper">
    <!-- Sidebar Left -->
    <nav class="diamond-sidebar" id="moduleSidebar">
        <div class="sidebar-brand" id="sidebarBrandContainer">
            <div class="avatar-diamond" id="sidebarAvatarBrand" title="$usuario" data-sidebar-title="Perfil: $usuario" onclick="handleSidebarBrandClick()">$iniciales</div>

            <button class="btn btn-sm btn-sidebar-nav-trigger btn-sidebar-close-mobile d-lg-none ms-auto d-flex align-items-center justify-content-center shadow-sm" onclick="toggleSidebar()" aria-label="Cerrar menú" type="button">
                <i class="bi bi-x-lg text-teal fs-5"></i>
            </button>
            <button class="btn btn-sm btn-sidebar-nav-trigger d-none d-lg-flex ms-auto align-items-center justify-content-center shadow-sm" id="btnToggleDesktopSidebar" onclick="toggleDesktopSidebar()" title="Colapsar menú lateral (Alt+M)" aria-label="Colapsar menú lateral" type="button" data-sidebar-title="Colapsar menú (Alt+M)">
                <i class="bi bi-layout-sidebar-inset text-teal fs-5" id="iconToggleDesktopSidebar"></i>
            </button>
        </div>

        <div class="sidebar-menu accordion accordion-flush flex-grow-1 mt-1 px-1" id="accordionSidebar">
HTML
    

    my $id_usuario_sesion = '';
    eval {
        my $sd = main::check_session();
        $id_usuario_sesion = $sd->{id_registro} // $sd->{id_medico} // '';
    };

    require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');

    my @modulos_evaluar = ('pacientes', 'agenda', 'agenda_espacios', 'quirofano', 'finanzas', 'servicios', 'productos', 'usuarios', 'gestion_permisos', 'reportes', 'gestion_catalogos', 'tecnico', 'reset_datos_org', 'clinicas');
    my %is_allowed = ();

    # Evaluar permisos de lectura (R) por módulo incluyendo excepciones por usuario ($id_usuario_sesion)
    foreach my $mod (@modulos_evaluar) {
        $is_allowed{$mod} = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, $mod, 'R', $id_usuario_sesion);
    }

    # Fallback adicional para módulos de roles.dat
    foreach my $mod (@allowed_modules) {
        my $trimmed = $mod;
        $trimmed =~ s/^\s+|\s+$//g;
        if (!exists $is_allowed{$trimmed}) {
            $is_allowed{$trimmed} = 1;
        }
    }

    if ($role =~ /Administrador/i) {
        $is_allowed{'gestion_permisos'} = 1;
    }

    # --- PRIVACIDAD Y SEGREGACIÓN MULTI-TENANT (NOM-004) ---
    # El Administrador Global es un rol técnico de plataforma/infraestructura.
    # No debe tener visibilidad de datos operacionales de organizaciones:
    # Finanzas, Pacientes, Agenda Dinámica, Quirófano, Clínicas, Personal, Servicios y Reset quedan estrictamente restringidos.
    if ($role =~ /Administrador Global/i) {
        $is_allowed{finanzas}        = 0;
        $is_allowed{pacientes}       = 0;
        $is_allowed{agenda}          = 0;
        $is_allowed{agenda_espacios} = 0;
        $is_allowed{quirofano}       = 0;
        $is_allowed{clinicas}        = 0;
        $is_allowed{usuarios}        = 0;
        $is_allowed{servicios}       = 0;
        $is_allowed{productos}       = 0;
        $is_allowed{reset_datos_org} = 0;
    }

    # --- GOBERNANZA SAAS: CAPACIDAD HOSPITALIZACIÓN ---
    # REGLA: Si en las capacidades del SaaS "Hospitalización" no está activa
    # o si la organización carece de quirófanos (quirofanos == 0), no debe mostrarse en el menú
    my $has_hospitalizacion = 0;
    my $found_hospitalizacion = 0;
    my $total_quirofanos_org = 0;

    # Identificar sucursales de esta organización
    my %org_ids_map = ($id_empresa => 1);
    my $negocios_file = File::Spec->catfile($dat_dir, 'negocios.dat');
    if (-e $negocios_file && open(my $fn_map, '<:utf8', $negocios_file)) {
        while (my $ln = <$fn_map>) {
            chomp($ln);
            my @f = split(/\|/, $ln, -1);
            if (scalar(@f) >= 3 && ($f[2] eq $id_empresa || $f[0] eq $id_empresa)) {
                $org_ids_map{$f[0]} = 1;
            }
        }
        close($fn_map);
    }

    $config_file = File::Spec->catfile($dat_dir, 'negocios_config.dat');
    if (-e $config_file && open(my $cf, '<:utf8', $config_file)) {
        while (my $line = <$cf>) {
            chomp($line);
            next if $line =~ /^#|^\s*$/;
            my ($biz_id, $key, $val) = split(/\|/, $line);
            if ($biz_id eq $id_empresa && $key eq 'MANEJA_HOSPITALIZACION') {
                $has_hospitalizacion = ($val eq '1') ? 1 : 0;
                $found_hospitalizacion = 1;
            }
            if ($org_ids_map{$biz_id} && $key eq 'QUIROFANOS') {
                my $q_num = int($val // 0);
                $total_quirofanos_org += $q_num if $q_num > 0;
            }
        }
        close($cf);
    }

    # Fallback para organización matriz (0 o vacía) sin configuración explícita previa pero con CLUE
    if (!$found_hospitalizacion && ($id_empresa eq '0' || $id_empresa eq '')) {
        if (-e $negocios_file && open(my $fn, '<:raw', $negocios_file)) {
            while(my $ln = <$fn>) {
                chomp($ln);
                my @f = split(/\|/, $ln, -1);
                my $row_id = $f[0] // '';
                $row_id =~ s/\x00//g;
                $row_id =~ s/^\s+|\s+$//g;
                my $c_val = $f[18] // '';
                $c_val =~ s/\x00//g;
                $c_val =~ s/^\s+|\s+$//g;
                if ($row_id eq '0' && length($c_val)) {
                    $has_hospitalizacion = 1;
                    $total_quirofanos_org = 1 if $total_quirofanos_org <= 0;
                    last;
                }
            }
            close($fn);
        }
    }

    # Si la organización carece de quirófanos o no maneja hospitalización, no mostrar en el menú
    if (!$has_hospitalizacion || $total_quirofanos_org <= 0) {
        $is_allowed{quirofano} = 0;
    }

    # --- GOBERNANZA SAAS: CAPACIDAD RENTA DE ESPACIOS ---
    # REGLA: La Agenda de Espacios solo es visible si la organización tiene marcada la capacidad "Renta de Espacios"
    my $has_renta_espacios = ($capacidades{'Renta de Espacios'}) ? 1 : 0;
    if (!$has_renta_espacios) {
        $is_allowed{agenda_espacios} = 0;
    }

    # Contadores ligeros de alertas CRM SaaS (evaluados de forma aislada sobre /dat/crm/)
    my %crm_alertas = ();
    my ($cnt_al_total, $cnt_al_subs, $cnt_al_cobr, $cnt_al_tkts) = (0, 0, 0, 0);
    my ($badge_dash, $badge_subs, $badge_cobr, $badge_tkts) = ('', '', '', '');
    if ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') {
        eval {
            require utils::crm_saas_core;
            my $res_al = utils::crm_saas_core::obtener_resumen_alertas_crm($id_usuario_sesion, $role);
            %crm_alertas = %$res_al if ref($res_al) eq 'HASH';
        };
        $cnt_al_total = int($crm_alertas{total_alertas} // 0);
        $cnt_al_subs  = int(($crm_alertas{por_vencer} // 0) + ($crm_alertas{vencidas} // 0));
        $cnt_al_cobr  = int($crm_alertas{pagos_atrasados} // 0);
        $cnt_al_tkts  = int($crm_alertas{tickets_abiertos} // 0);

        $badge_dash = $cnt_al_total > 0 ? qq{<span class="badge rounded-pill bg-danger ms-auto sidebar-text">$cnt_al_total</span>} : '';
        $badge_subs = $cnt_al_subs  > 0 ? qq{<span class="badge rounded-pill bg-warning text-dark ms-auto sidebar-text">$cnt_al_subs</span>} : '';
        $badge_cobr = $cnt_al_cobr  > 0 ? qq{<span class="badge rounded-pill bg-danger ms-auto sidebar-text">$cnt_al_cobr</span>} : '';
        $badge_tkts = $cnt_al_tkts  > 0 ? qq{<span class="badge rounded-pill bg-primary ms-auto sidebar-text">$cnt_al_tkts</span>} : '';
    }

    # 1. Dashboard (Para Ejecutivo Ventas se reemplaza en raíz por Dashboard CRM para eliminar redundancia primaria)
    if ($role eq 'Ejecutivo Ventas') {
        my $dash_crm_active = ($pagina_actual eq 'crm_dashboard') ? 'active' : '';
        print qq{
            <a href="../views/crm_dashboard.pl" class="sub-link $dash_crm_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Dashboard CRM">
                <i class="bi bi-speedometer2 text-teal me-2" style="font-size:1.2rem;"></i> <span class="sidebar-text">Dashboard CRM</span>$badge_dash
            </a>
        };
    } else {
        my $dash_active = ($pagina_actual eq 'dashboard') ? 'active' : '';
        print qq{
            <a href="inicial.pl" class="sub-link $dash_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Dashboard">
                <i class="bi bi-grid-1x2-fill text-primary me-2" style="font-size:1.2rem;"></i> <span class="sidebar-text">Dashboard</span>
            </a>
        };
    }

    # 2. Pacientes (Flat Link)
    if ($is_allowed{pacientes}) {
        my $m = $menu_registry{pacientes};
        my $style = $module_styles{pacientes};
        my $active_class = ($pagina_actual eq 'pacientes') ? 'active' : '';
        print qq{
            <a href="../$m->{url}" class="sub-link $active_class w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="$m->{title}">
                <span class="material-icons me-2" style="color: $style->{color}; font-size:1.2rem;">$style->{icon}</span> <span class="sidebar-text">$m->{title}</span>
            </a>
        };
    }

    # 3. Agendas (Bifurcación Dinámica por Capacidad SaaS "Renta de Espacios")
    if ($has_renta_espacios && ($is_allowed{agenda} || $is_allowed{agenda_espacios})) {
        my $ag_has_active = ($pagina_actual eq 'agenda' || $pagina_actual eq 'agenda_espacios') ? 1 : 0;
        my $ag_show = $ag_has_active ? 'show' : '';
        my $ag_collapsed = $ag_has_active ? '' : 'collapsed';
        my $ag_aria = $ag_has_active ? 'true' : 'false';
        my $ag_badge = $ag_has_active ? '<span class="active-dot ms-auto"></span>' : '';
        my $style = $module_styles{agenda};

        my $link_ag_pacientes = '';
        if ($is_allowed{agenda}) {
            my $act_pac = ($pagina_actual eq 'agenda') ? 'active' : '';
            $link_ag_pacientes = qq{
                        <a href="../views/agenda_main.pl" class="sub-link $act_pac w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Agenda Pacientes">
                            <i class="bi bi-people-fill text-primary me-2"></i><span class="sidebar-text fw-bold">Pacientes</span>
                        </a>
            };
        }

        my $link_ag_espacios = '';
        if ($is_allowed{agenda_espacios}) {
            my $act_esp = ($pagina_actual eq 'agenda_espacios') ? 'active' : '';
            $link_ag_espacios = qq{
                        <a href="../views/agenda_espacios.pl" class="sub-link $act_esp w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Agenda Espacios">
                            <i class="bi bi-door-open-fill text-teal me-2"></i><span class="sidebar-text fw-bold">Espacios</span>
                        </a>
            };
        }

        print qq{
            <!-- Agendas (Pacientes & Espacios) -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-agendas">
                    <button class="accordion-button $ag_collapsed" type="button" data-bs-toggle="collapse" data-bs-target="#c-agendas" aria-expanded="$ag_aria" aria-controls="c-agendas" data-sidebar-title="Agendas">
                        <span class="material-icons" style="color: $style->{color}; font-size:1.2rem;">$style->{icon}</span> <span class="sidebar-text ms-2">Agendas</span>$ag_badge
                    </button>
                </h2>
                <div id="c-agendas" class="accordion-collapse collapse $ag_show" aria-labelledby="h-agendas">
                    <div class="accordion-body pb-0 pt-1">
                        $link_ag_pacientes
                        $link_ag_espacios
                    </div>
                </div>
            </div>
        };
    } elsif ($is_allowed{agenda}) {
        my $m = $menu_registry{agenda};
        my $style = $module_styles{agenda};
        my $active_class = ($pagina_actual eq 'agenda') ? 'active' : '';
        print qq{
            <a href="../$m->{url}" class="sub-link $active_class w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="$m->{title}">
                <span class="material-icons me-2" style="color: $style->{color}; font-size:1.2rem;">$style->{icon}</span> <span class="sidebar-text">$m->{title}</span>
            </a>
        };
    }
    
    # 4. Quirófano / Hospitalización (RBAC y Excepciones Activas)
    if ($is_allowed{quirofano}) {
        my $qx_has_active = ($pagina_actual eq 'quirofano_kanban' || $pagina_actual eq 'quirofano_ingreso') ? 1 : 0;
        my $qx_show = $qx_has_active ? 'show' : '';
        my $qx_collapsed = $qx_has_active ? '' : 'collapsed';
        my $qx_aria = $qx_has_active ? 'true' : 'false';
        my $qx_badge = $qx_has_active ? '<span class="active-dot ms-auto"></span>' : '';

        my $act_tablero = ($pagina_actual eq 'quirofano_kanban') ? 'active' : '';
        my $act_ingreso = ($pagina_actual eq 'quirofano_ingreso') ? 'active' : '';

        print qq{
            <!-- Quirofano (Tablero & Nuevo Ingreso) -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-quirofano">
                    <button class="accordion-button $qx_collapsed" type="button" data-bs-toggle="collapse" data-bs-target="#c-quirofano" aria-expanded="$qx_aria" aria-controls="c-quirofano" data-sidebar-title="Quirofano">
                        <i class="bi bi-heart-pulse-fill text-danger" style="font-size:1.2rem;"></i> <span class="sidebar-text ms-2">Quirofano</span>$qx_badge
                    </button>
                </h2>
                <div id="c-quirofano" class="accordion-collapse collapse $qx_show" aria-labelledby="h-quirofano">
                    <div class="accordion-body pb-0 pt-1">
                        <a href="../views/quirofano_kanban.pl" class="sub-link $act_tablero w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Tablero">
                            <i class="bi bi-kanban-fill text-danger me-2"></i><span class="sidebar-text fw-bold">Tablero</span>
                        </a>
                        <a href="../views/quirofano_ingreso.pl" class="sub-link $act_ingreso w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Nuevo Ingreso">
                            <i class="bi bi-plus-square-fill text-teal me-2"></i><span class="sidebar-text fw-bold">Nuevo Ingreso</span>
                        </a>
                    </div>
                </div>
            </div>
        };
    }

    # Separador después de Pacientes / Agenda Dinámica / Quirófano
    if ($is_allowed{pacientes} || $is_allowed{agenda} || $is_allowed{agenda_espacios} || $is_allowed{quirofano}) {
        print qq{<hr class="my-2 opacity-25 sidebar-separator">};
    }

    # Menú del Expediente Clínico (Se muestra en 'expediente' o cuando existe id_paciente activo en 'consultas')
    my $mostrar_menu_paciente = ($pagina_actual eq 'expediente' || ($id_paciente && $pagina_actual eq 'consultas')) ? 1 : 0;
    if ($mostrar_menu_paciente) {
        my $is_in_expediente = ($pagina_actual eq 'expediente');

        my $lnk = sub {
            my ($tab_id, $icon, $label, $is_active) = @_;
            my $act_cls = $is_active ? ' active' : '';
            if ($is_in_expediente) {
                return qq{<button class="sub-link$act_cls w-100 text-start border-0 bg-transparent mb-1 d-flex align-items-center" onclick="swTab('$tab_id', this)" data-sidebar-title="$label"><i class="$icon text-muted me-2"></i><span class="sidebar-text">$label</span></button>};
            } else {
                my $href = "render_expediente_clinico.pl?id=$id_paciente#$tab_id";
                return qq{<a href="$href" class="sub-link$act_cls w-100 text-start border-0 bg-transparent mb-1 d-flex align-items-center text-decoration-none" data-sidebar-title="$label"><i class="$icon text-muted me-2"></i><span class="sidebar-text">$label</span></a>};
            }
        };

        my $es_medico = ($role eq 'Medico' || $role =~ /\bMedico\b/i) ? 1 : 0;
        my $mostrar_odonto = ($es_medico && $org_es_odontologia) ? 1 : 0;
        my $mostrar_imagenologia = ($capacidades{'Imagenología'} || $capacidades{'Imagenologia'}) ? 1 : 0;

        my $link_resumen   = $lnk->('tab2',  'bi bi-grid-1x2',            'Resumen',                ($is_in_expediente ? 1 : 0));
        my $link_ficha     = $lnk->('tab3',  'bi bi-person-gear',          'Ficha de Identificación', 0);
        my $link_consultas = $lnk->('tab10', 'bi bi-activity',             'Consultas',              (!$is_in_expediente ? 1 : 0));
        my $link_consentimientos = $lnk->('tab11', 'bi bi-file-earmark-check-fill', 'Consentimientos Legales', 0);
        my $link_archivos        = $lnk->('tab13', 'bi bi-folder2-open',            'Archivos',                0);
        my $link_quirofano = ($has_hospitalizacion && $total_quirofanos_org > 0) ? $lnk->('tab12', 'bi bi-heart-pulse-fill text-danger', 'Quirófano & Cirugías', 0) : '';
        my $link_odonto    = $mostrar_odonto ? $lnk->('tab6',  'bi bi-diagram-3-fill',       'Odontograma',            0) : '';
        my $link_rayos_x   = $mostrar_imagenologia ? $lnk->('tab7',  'bi bi-camera-video-fill',    'Imagenología',           0) : '';
        my $link_finanzas  = $lnk->('tab1',  'bi bi-wallet2',              '3.1 Finanzas',           0);
        my $link_inbox     = $lnk->('tab5',  'bi bi-inbox',                '3.2 Inbox',              0);
        my $link_fhir      = $lnk->('tab8',  'bi bi-braces',               '4.1 FHIR',               0);
        my $link_hl7       = $lnk->('tab9',  'bi bi-pci-card',             '4.2 HL7',                0);

        my $diag_body = "$link_odonto$link_rayos_x";
        my $diag_html = '';
        if ($diag_body ne '') {
            $diag_html = qq{
            <!-- 2. Diagnóstico -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-diag">
                    <button class="accordion-button collapsed" type="button" data-bs-toggle="collapse" data-bs-target="#c-diag" aria-expanded="false" aria-controls="c-diag" data-sidebar-title="Diagnóstico">
                        <i class="bi bi-search text-primary" style="font-size: 1.1rem;"></i><span class="sidebar-text ms-2">Diagn&oacute;stico</span>
                    </button>
                </h2>
                <div id="c-diag" class="accordion-collapse collapse" aria-labelledby="h-diag">
                    <div class="accordion-body pb-0 pt-1">
                        $diag_body
                    </div>
                </div>
            </div>
            };
        }

        print qq{
            <!-- 1. Expediente Clínico -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-clinica">
                    <button class="accordion-button" type="button" data-bs-toggle="collapse" data-bs-target="#c-clinica" aria-expanded="true" aria-controls="c-clinica" data-sidebar-title="Expediente Clínico">
                        <i class="bi bi-heart-pulse-fill text-danger" style="font-size: 1.1rem;"></i><span class="sidebar-text ms-2">Expediente Cl&iacute;nico</span>
                    </button>
                </h2>
                <div id="c-clinica" class="accordion-collapse collapse show" aria-labelledby="h-clinica">
                    <div class="accordion-body pb-0 pt-1">
                        $link_resumen
                        $link_ficha
                        $link_consultas
                        $link_consentimientos
                        $link_archivos
                        $link_quirofano
                    </div>
                </div>
            </div>

            $diag_html

            <!-- 3. Administración (Expediente) -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-admin-exp">
                    <button class="accordion-button collapsed" type="button" data-bs-toggle="collapse" data-bs-target="#c-admin-exp" aria-expanded="false" aria-controls="c-admin-exp" data-sidebar-title="Administración Expediente">
                        <i class="bi bi-briefcase-fill text-success" style="font-size: 1.1rem;"></i><span class="sidebar-text ms-2">Administraci&oacute;n</span>
                    </button>
                </h2>
                <div id="c-admin-exp" class="accordion-collapse collapse" aria-labelledby="h-admin-exp">
                    <div class="accordion-body pb-0 pt-1">
                        $link_finanzas
                        $link_inbox
                    </div>
                </div>
            </div>

            <!-- 4. Interoperabilidad -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-inter">
                    <button class="accordion-button collapsed" type="button" data-bs-toggle="collapse" data-bs-target="#c-inter" aria-expanded="false" aria-controls="c-inter" data-sidebar-title="Interoperabilidad">
                        <i class="bi bi-share-fill text-info" style="font-size: 1.1rem;"></i><span class="sidebar-text ms-2">Interoperabilidad</span>
                    </button>
                </h2>
                <div id="c-inter" class="accordion-collapse collapse" aria-labelledby="h-inter">
                    <div class="accordion-body pb-0 pt-1">
                        $link_fhir
                        $link_hl7
                    </div>
                </div>
            </div>
        };
    }

    # --- FINANZAS Y ADMINISTRACIÓN ---
    # 5. Finanzas Accordion (Ubicado antes de Administración)
    # Regla: Exclusivo de vistas generales (Dashboard, etc.). No mostrar dentro del expediente ($mostrar_menu_paciente)
    if ($is_allowed{finanzas} && !$mostrar_menu_paciente) {
        my $has_pacientes_estado = 0;
        my $id_empresa_fin = $args{id_empresa} || $id_empresa || '';
        my $config_file = File::Spec->catfile($dat_dir, 'negocios_config.dat');
        if (-e $config_file && open(my $cf, '<:utf8', $config_file)) {
            while (my $line = <$cf>) {
                chomp($line);
                next if $line =~ /^#|^\s*$/;
                my ($biz_id, $key, $val) = split(/\|/, $line);
                if ($biz_id eq $id_empresa_fin) {
                    if ($key eq 'PACIENTES_ESTADO') {
                        $has_pacientes_estado = ($val eq '1') ? 1 : 0;
                    } elsif ($key eq 'TIPO_ORGANIZACION' && !$tipo_org) {
                        $tipo_org = $val;
                    }
                }
            }
            close($cf);
        }

        my $fin_has_active = ($pagina_actual eq 'finanzas' || $pagina_actual eq 'caja_rapida' || $pagina_actual eq 'caja_consultorio' || $pagina_actual eq 'resumen_ejecutivo') ? 1 : 0;
        my $fin_active = $fin_has_active ? 'show' : '';
        my $collapsed_class = ($fin_active eq 'show') ? '' : 'collapsed';
        my $fin_aria = ($fin_active eq 'show') ? 'true' : 'false';
        my $fin_badge = $fin_has_active ? '<span class="active-dot ms-auto"></span>' : '';

        my $es_consultorio_privado = (($tipo_org eq 'Consultorio Individual' || $tipo_org eq 'Consultorio Compartido') && !$has_pacientes_estado) ? 1 : 0;
        my $link_caja_recibo_html = $es_consultorio_privado 
            ? qq{<a href="../views/caja_consultorio.pl" class="sub-link w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Caja"><i class="bi bi-cart-check-fill text-success me-2"></i><span class="sidebar-text fw-bold">Caja</span></a>}
            : qq{<a href="../views/generar_recibo.pl" class="sub-link w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Generar Recibo"><i class="bi bi-receipt-cutoff text-success me-2"></i><span class="sidebar-text fw-bold">Generar Recibo</span></a>};

        my $resumen_active = ($pagina_actual eq 'resumen_ejecutivo') ? 'active' : '';
        my $link_resumen_html = '';
        if ($role eq 'Administrador Organizacion' || $role eq 'Administrador Global') {
            $link_resumen_html = qq{
                <a href="../views/resumen_ejecutivo.pl" class="sub-link $resumen_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Resumen Ejecutivo">
                    <i class="bi bi-bar-chart-line-fill text-info me-2"></i><span class="sidebar-text fw-bold">Resumen Ejecutivo</span>
                    <span class="badge bg-primary bg-opacity-10 text-primary ms-auto sidebar-text" style="font-size:0.65rem;">Semanal</span>
                </a>
            };
        }

        print qq{
            <!-- Finanzas Integradas -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-finanzas">
                    <button class="accordion-button $collapsed_class" type="button" data-bs-toggle="collapse" data-bs-target="#c-finanzas" aria-expanded="$fin_aria" aria-controls="c-finanzas" data-sidebar-title="Finanzas" onclick="window.handleNavFinanzas(event)">
                        <i class="bi bi-cash-stack text-success" style="color: var(--md-teal-clinical) !important;"></i> <span class="sidebar-text ms-2">Finanzas</span>$fin_badge
                    </button>
                </h2>
                <div id="c-finanzas" class="accordion-collapse collapse $fin_active" aria-labelledby="h-finanzas">
                    <div class="accordion-body pb-0 pt-1">
                        $link_caja_recibo_html
                        <a href="../views/finanzas.pl?tab=corte_caja" class="sub-link w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Corte de Caja"><i class="bi bi-safe text-primary me-2"></i><span class="sidebar-text fw-bold">Corte de Caja</span></a>
                        $link_resumen_html
                        <hr class="my-2 opacity-25">
                        <a href="../views/finanzas.pl?tab=ingresos" class="sub-link w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Ingresos"><i class="bi bi-arrow-down-circle-fill text-success me-2"></i><span class="sidebar-text">Ingresos</span></a>
                        <a href="../views/finanzas.pl?tab=gastos" class="sub-link w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Egresos"><i class="bi bi-arrow-up-circle-fill text-danger me-2"></i><span class="sidebar-text">Egresos</span></a>
                    </div>
                </div>
            </div>
        };
    }

    # 6. Administración Accordion
    # Regla: Exclusivo de vistas generales (Dashboard, etc.). No mostrar dentro del expediente ($mostrar_menu_paciente)
    my $show_admin = 0;
    if (($is_allowed{registros} || $is_allowed{clinicas} || $is_allowed{usuarios} || $is_allowed{comunicacion_masiva} || $is_allowed{servicios} || $is_allowed{productos} || $is_allowed{tecnico} || $is_allowed{sync_google} || $role eq 'Administrador Global') && !$mostrar_menu_paciente) {
        $show_admin = 1;
    }

    if ($show_admin) {
        my $admin_has_active = ($pagina_actual eq 'clinicas' || $pagina_actual eq 'usuarios' || $pagina_actual eq 'comunicacion_masiva' || $pagina_actual eq 'servicios' || $pagina_actual eq 'productos' || $pagina_actual eq 'gestion_permisos' || $pagina_actual eq 'usuarios_online' || $pagina_actual eq 'gestion_odontograma' || $pagina_actual eq 'tecnico' || $pagina_actual eq 'gestion_catalogos' || $pagina_actual eq 'cards_inicio' || $pagina_actual eq 'reset_datos_org') ? 1 : 0;
        my $admin_active = $admin_has_active ? 'show' : '';
        my $collapsed_class = ($admin_active eq 'show') ? '' : 'collapsed';
        my $admin_aria = ($admin_active eq 'show') ? 'true' : 'false';
        my $admin_badge = $admin_has_active ? '<span class="active-dot ms-auto"></span>' : '';
        
        print qq{
            <!-- Administración Accordion -->
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-administracion">
                    <button class="accordion-button $collapsed_class" type="button" data-bs-toggle="collapse" data-bs-target="#c-administracion" aria-expanded="$admin_aria" aria-controls="c-administracion" data-sidebar-title="Administración">
                        <i class="bi bi-shield-lock-fill text-primary" style="font-size:1.2rem; color: var(--md-teal-clinical) !important;"></i> <span class="sidebar-text ms-2">Administraci&oacute;n</span>$admin_badge
                    </button>
                </h2>
                <div id="c-administracion" class="accordion-collapse collapse $admin_active" aria-labelledby="h-administracion">
                    <div class="accordion-body pb-0 pt-1">
        };
        
        my %admin_mod_names = (
            'registros'   => { file => 'manage_registros.pl', icon => 'bi-person-lines-fill text-primary', title => 'Gesti&oacute;n de Registros' },
            'clinicas'    => { file => 'manage_clinicas.pl', icon => 'bi-building-gear', title => 'Gesti&oacute;n de Cl&iacute;nicas' },
            'usuarios'    => { file => 'administracion_usuarios.pl', icon => 'bi-people-fill', title => 'Gesti&oacute;n de Personal' },
            'comunicacion_masiva' => { file => 'comunicacion_masiva.pl', icon => 'bi-envelope-paper-fill text-teal', title => 'Comunicaci&oacute;n' },
            'gestion_permisos' => { file => 'gestion_permisos_roles.pl', icon => 'bi-shield-lock-fill text-info', title => 'Matriz de Permisos' },
            'usuarios_online' => { file => 'usuarios_online.pl', icon => 'bi-activity text-success', title => 'Usuarios en L&iacute;nea' },
            'servicios'   => { file => 'manage_servicios.pl', icon => 'bi-heart-pulse-fill', title => 'Gesti&oacute;n de Servicios' },
            'productos'   => { file => 'manage_productos.pl', icon => 'bi-box-seam-fill', title => 'Gesti&oacute;n de Productos' },
            'gestion_odontograma' => { file => 'manage_catalogo_odontograma.pl', icon => 'bi-diagram-3-fill text-primary', title => 'Gesti&oacute;n Odontograma' },
            'tecnico'     => { file => 'administracion_catalogo.pl', icon => 'bi-tools', title => 'Cat&aacute;logos y Mantenimiento' },
            'gestion_catalogos' => { file => 'gestion_catalogos.pl', icon => 'bi-database-gear', title => 'Gesti&oacute;n de Cat&aacute;logos' },
            'cards_inicio'      => { file => 'gestion_cards_inicio.pl', icon => 'bi-window-stack text-info', title => 'Cards Vista Inicio' },
            'reset_datos_org'   => { file => 'admin_organizacion_reset.pl', icon => 'bi-arrow-counterclockwise text-danger', title => 'Reset Operativo Org' },
            'sync_google' => { file => '#', icon => 'bi-google', title => 'Sincronizaci&oacute;n Google', onclick => "iniciarVinculacionGoogle('$id_medico'); return false;" }
        );

        my $org_clues = '';
        if (defined $id_empresa && $id_empresa ne '') {
            if ($id_empresa eq '0') {
                $org_clues = 'QTSMP000116';
            } else {
                my $n_file = File::Spec->catfile($dat_dir, 'negocios.dat');
                if (-e $n_file && open(my $nf, '<:encoding(UTF-8)', $n_file)) {
                    <$nf>;
                    while (my $line = <$nf>) {
                        chomp $line; my @f = split(/\|/, $line, -1);
                        if ($f[0] eq $id_empresa) { $org_clues = $f[18] // ''; last; }
                    }
                    close $nf;
                }
            }
        }
        
        if ($org_clues eq 'QTSMP000116') {
            $admin_mod_names{'servicios'} = { file => 'manage_catalogo_universal.pl', icon => 'bi-globe', title => 'Cat&aacute;logo Universal' };
            $is_allowed{'productos'} = 0;
        }
        
        # Permitir CRUD de Cards de Vista Inicio exclusivamente para Administrador Global
        if ($role eq 'Administrador Global') {
            $is_allowed{'cards_inicio'} = 1;
        } else {
            $is_allowed{'cards_inicio'} = 0;
        }

        # Saneamiento de Administración para Administrador Global:
        # Se omiten expresamente de su submenú: Gestión de Clínicas, Gestión de Personal, Catálogo Universal / Servicios / Productos y Reset Operativo Org
        if ($role =~ /Administrador Global/i) {
            $is_allowed{'clinicas'}        = 0;
            $is_allowed{'usuarios'}        = 0;
            $is_allowed{'servicios'}       = 0;
            $is_allowed{'productos'}       = 0;
            $is_allowed{'reset_datos_org'} = 0;
        }

        # Only allow gestion_catalogos for Administrador Global with CLUE (omitido para Administrador Organizacion)
        if ($role eq 'Administrador Global' && $org_clues ne '') {
            $is_allowed{'gestion_catalogos'} = 1;
        } else {
            $is_allowed{'gestion_catalogos'} = 0;
        }
        
        # Allow reset_datos_org ONLY for Administrador Organizacion (omitido para Administrador Global)
        if ($role eq 'Administrador Organizacion') {
            $is_allowed{'reset_datos_org'} = 1;
        } else {
            $is_allowed{'reset_datos_org'} = 0;
        }

        # Allow gestion_odontograma ONLY for Administrador Global if org is Odontología (omitido para Administrador Organizacion)
        if ($role eq 'Administrador Global' && $org_es_odontologia) {
            $is_allowed{'gestion_odontograma'} = 1;
        } else {
            $is_allowed{'gestion_odontograma'} = 0;
        }

        # Omitir expresamente en la vista para el rol Administrador Organizacion:
        # "Catálogos y Mantenimiento" (tecnico), "Gestión Odontograma" (gestion_odontograma) y "Gestión de Catálogos" (gestion_catalogos)
        if ($role eq 'Administrador Organizacion') {
            $is_allowed{'tecnico'} = 0;
            $is_allowed{'gestion_odontograma'} = 0;
            $is_allowed{'gestion_catalogos'} = 0;
        }

        # Allow usuarios_online for all admins
        $is_allowed{'usuarios_online'} = 1;
        
        # Allow gestion_permisos for Administrador Organizacion & Global
        if ($role =~ /Administrador/i) {
            $is_allowed{'gestion_permisos'} = 1;
        }

        # Habilitar comunicacion_masiva para personal administrativo
        if ($role =~ /Administrador/i) {
            $is_allowed{'comunicacion_masiva'} = 1;
        }

        foreach my $k ('clinicas', 'usuarios', 'comunicacion_masiva', 'gestion_permisos', 'usuarios_online', 'servicios', 'productos', 'gestion_odontograma', 'tecnico', 'gestion_catalogos', 'cards_inicio', 'reset_datos_org', 'sync_google') {
            if ($is_allowed{$k}) {
                my $active_sub = ($pagina_actual eq $k) ? 'active' : '';
                my $cfg = $admin_mod_names{$k};
                my $onclick_attr = $cfg->{onclick} ? "onclick=\"$cfg->{onclick}\"" : "";
                print qq{
                    <a href="../views/$cfg->{file}" $onclick_attr class="sub-link $active_sub w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="$cfg->{title}">
                        <i class="bi $cfg->{icon} me-2 text-muted" style="font-size:1.1rem;"></i> <span class="sidebar-text">$cfg->{title}</span>
                    </a>
                };
            }
        }
        
        print qq{
                    </div>
                </div>
            </div>
        };
    }

    # Separador después de Finanzas y Administración
    if (($is_allowed{finanzas} || $show_admin) && !$mostrar_menu_paciente) {
        print qq{<hr class="my-2 opacity-25 sidebar-separator">};
    }

    # 7. Ventas Accordion (Ejecutivo Ventas o Administrador Global)
    if (( ($is_allowed{crm_ventas} && $role eq 'Ejecutivo Ventas') || ($is_allowed{admin_global} && $role eq 'Administrador Global') ) && !$mostrar_menu_paciente) {
        my %crm_saas_pages = map { $_ => 1 } qw(
            crm_clientes crm_planes crm_suscripciones
            crm_cobranza crm_comunicaciones crm_tickets crm_reportes crm_config crm_capacitacion
        );
        $crm_saas_pages{crm_dashboard} = 1 if $role eq 'Administrador Global';

        my $ventas_has_active = ($pagina_actual eq 'crm_ventas' || $pagina_actual eq 'deck_comercial' || $pagina_actual eq 'admin_ejecutivos' || $pagina_actual eq 'registros' || $crm_saas_pages{$pagina_actual}) ? 1 : 0;
        my $ventas_active = $ventas_has_active ? 'show' : '';
        my $collapsed_class = ($ventas_active eq 'show') ? '' : 'collapsed';
        my $ventas_aria = ($ventas_active eq 'show') ? 'true' : 'false';
        my $ventas_badge = $ventas_has_active ? '<span class="active-dot ms-auto"></span>' : '';

        my $crm_html = '';
        if ($role eq 'Ejecutivo Ventas') {
            my $crm_active = ($pagina_actual eq 'crm_ventas') ? 'active' : '';
            $crm_html = qq{
                <a href="../views/crm_ventas.pl" class="sub-link $crm_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="CRM Ventas">
                    <i class="bi bi-shop me-2 text-primary" style="font-size:1.1rem;"></i> <span class="sidebar-text">CRM Ventas</span>
                </a>
            };
        }
        my $deck_html = '';
        if ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') {
            my $deck_active = ($pagina_actual eq 'deck_comercial') ? 'active' : '';
            $deck_html = qq{
                <a href="../views/crm_ventas.pl?seccion=deck_comercial" class="sub-link $deck_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Deck Comercial">
                    <i class="bi bi-file-earmark-easel-fill me-2 text-teal" style="font-size:1.1rem;"></i> <span class="sidebar-text">Deck Comercial</span>
                </a>
            };
        }
        my $cap_html = '';
        if (($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global')
            && utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, 'crm_capacitacion', 'R', $id_usuario_sesion)) {
            my $cap_active = ($pagina_actual eq 'crm_capacitacion') ? 'active' : '';
            $cap_html = qq{
                <a href="../views/crm_capacitacion.pl" class="sub-link $cap_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Capacitación">
                    <i class="bi bi-mortarboard-fill me-2 text-teal" style="font-size:1.1rem;"></i> <span class="sidebar-text">Capacitaci&oacute;n</span>
                </a>
            };
        }
        my $ejec_html = '';
        my $registros_html = '';
        if ($role eq 'Administrador Global') {
            my $reg_active = ($pagina_actual eq 'registros') ? 'active' : '';
            $registros_html = qq{
                <a href="../views/manage_registros.pl" class="sub-link $reg_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Gestión de Registros">
                    <i class="bi bi-person-lines-fill me-2 text-primary" style="font-size:1.1rem;"></i> <span class="sidebar-text">Gesti&oacute;n de Registros</span>
                </a>
            };

            my $ejec_active = ($pagina_actual eq 'admin_ejecutivos') ? 'active' : '';
            $ejec_html = qq{
                <a href="../views/admin_ejecutivos.pl" class="sub-link $ejec_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Ejecutivos">
                    <i class="bi bi-people-fill me-2 text-primary" style="font-size:1.1rem;"></i> <span class="sidebar-text">Ejecutivos</span>
                </a>
            };
        }

        # Suite CRM SaaS (Aditiva — sin modificar accesos blindados previos)
        # Nota: Para Ejecutivo Ventas, 'Dashboard CRM' vive en la raíz del menú (ítem #1) para eliminar redundancia primaria.
        my @crm_saas_items = ();
        if ($role eq 'Administrador Global') {
            push @crm_saas_items, { key => 'crm_dashboard', href => 'crm_dashboard.pl', icon => 'bi-speedometer2 text-teal', label => 'Dashboard CRM', badge => $badge_dash };
        }
        push @crm_saas_items, (
            { key => 'crm_clientes',       href => 'crm_clientes.pl',                  icon => 'bi-building-check text-primary',     label => 'Clientes y Prospectos', badge => '' },
            { key => 'crm_planes',         href => 'crm_planes.pl',                    icon => 'bi-layers-fill text-info',           label => 'Productos y Planes',    badge => '' },
            { key => 'crm_suscripciones',  href => 'crm_suscripciones.pl',             icon => 'bi-arrow-repeat text-success',       label => 'Suscripciones',         badge => $badge_subs },
            { key => 'crm_cobranza',       href => 'crm_cobranza.pl',                  icon => 'bi-cash-coin text-warning',          label => 'Cobranza y Fact.',      badge => $badge_cobr },
            { key => 'crm_comunicaciones', href => 'crm_comunicaciones.pl',            icon => 'bi-envelope-check-fill text-teal',   label => 'Comunicaciones',        badge => '' },
            { key => 'crm_tickets',        href => 'crm_tickets.pl',                     icon => 'bi-life-preserver text-primary',     label => 'Atenci&oacute;n Clientes', badge => $badge_tkts },
            { key => 'crm_reportes',       href => 'crm_reportes.pl',                    icon => 'bi-graph-up-arrow text-secondary',   label => 'Reportes Gerenciales',  badge => '' },
            { key => 'crm_config',         href => 'crm_configuracion.pl',               icon => 'bi-sliders2 text-teal',              label => 'Config. &amp; Cron',    badge => '' },
        );

        my $crm_saas_html = '';
        if ($role eq 'Ejecutivo Ventas' || $role eq 'Administrador Global') {
            $crm_saas_html .= qq{<div class="crm-sidebar-divider sidebar-text"><span>CRM SaaS</span></div>};
            foreach my $item (@crm_saas_items) {
                my $perm_ok = utils::permisos_utils::tiene_permiso_modulo($id_empresa, $role, $item->{key}, 'R', $id_usuario_sesion);
                next unless $perm_ok;
                my $act_cls = ($pagina_actual eq $item->{key}) ? 'active' : '';
                $crm_saas_html .= qq{
                <a href="../views/$item->{href}" class="sub-link $act_cls w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="$item->{label}">
                    <i class="bi $item->{icon} me-2" style="font-size:1.05rem;"></i> <span class="sidebar-text">$item->{label}</span>$item->{badge}
                </a>
                };
            }
        }
        
        print qq{
            <div class="accordion-item bg-transparent border-0 mb-1">
                <h2 class="accordion-header" id="h-ventas">
                    <button class="accordion-button $collapsed_class" type="button" data-bs-toggle="collapse" data-bs-target="#c-ventas" aria-expanded="$ventas_aria" aria-controls="c-ventas" data-sidebar-title="Ventas">
                        <i class="bi bi-briefcase-fill text-primary" style="font-size:1.2rem; color: var(--md-teal-clinical) !important;"></i> <span class="sidebar-text ms-2">Ventas</span>$ventas_badge
                    </button>
                </h2>
                <div id="c-ventas" class="accordion-collapse collapse $ventas_active" aria-labelledby="h-ventas">
                    <div class="accordion-body pb-0 pt-1">
                        $registros_html
                        $crm_html
                        $deck_html
                        $cap_html
                        $ejec_html
                        $crm_saas_html
                    </div>
                </div>
            </div>
            <hr class="my-2 opacity-25 sidebar-separator">
        };
    }

    # 7. Cualquier otro módulo permitido plano que no hayamos dibujado aún (ej: tecnico, sync_google, etc.)
    my %grouped_or_drawn = (
        'clinicas'   => 1,
        'usuarios'   => 1,
        'servicios'  => 1,
        'productos'  => 1,
        'pacientes'  => 1,
        'agenda'     => 1,
        'finanzas'   => 1,
        'crm_ventas' => 1,
        'admin_global' => 1,
        'tecnico'    => 1,
        'sync_google'=> 1,
        'reportes'   => 1
    );
    if ($role eq 'Administrador Organizacion') {
        # Ya están agrupados, no necesitamos hacer nada especial aquí
    }

    foreach my $raw_mod (@allowed_modules) {
        next if $mostrar_menu_paciente;
        my $mod_key = $raw_mod;
        $mod_key =~ s/^\s+|\s+$//g;
        next if $grouped_or_drawn{$mod_key};
        next unless $menu_registry{$mod_key};
        my $m = $menu_registry{$mod_key};
        my $u = $m->{url} || '#';
        my $href = ($u =~ /^#|sync_google_handler/) ? "#" : "../$u";
        my $onclick = ($u eq 'sync_google_handler.pl') ? "onclick=\"iniciarVinculacionGoogle('$id_medico'); return false;\"" : "";
        
        my $style = $module_styles{$mod_key} || { icon => 'grid_view', bg => 'var(--surface-blue)', color => 'var(--primary-blue)' };
        my $active_class = ($pagina_actual eq $mod_key) ? 'active' : '';

        print qq{
            <a href="$href" $onclick class="sub-link $active_class w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="$m->{title}">
                <span class="material-icons me-2" style="color: $style->{color}; font-size:1.2rem;">$style->{icon}</span> <span class="sidebar-text">$m->{title}</span>
            </a>
        };
    }

    # 8. Portal de Soporte y Tickets (Exclusivo personal de Organizaciones SaaS; oculto a Pacientes y Back-Office CRM)
    if (!$mostrar_menu_paciente && $role ne 'Paciente' && $role ne 'Administrador Global' && $role ne 'Ejecutivo Ventas' && $id_empresa && $id_empresa ne '0') {
        my $tkt_activos_org = 0;
        eval {
            require utils::crm_saas_core;
            $tkt_activos_org = utils::crm_saas_core::contar_tickets_activos_tenant($id_empresa, $role, $id_usr_sess) || 0;
        };
        my $sop_badge = ($tkt_activos_org > 0)
            ? qq{ <span class="badge rounded-pill bg-warning text-dark ms-auto" style="font-size:0.65rem;">$tkt_activos_org</span>}
            : '';
        my $sop_active = ($pagina_actual eq 'soporte_tickets') ? 'active' : '';
        print qq{
            <hr class="my-2 opacity-25 sidebar-separator">
            <a href="../views/soporte_tickets.pl" class="sub-link $sop_active w-100 text-start text-decoration-none d-flex align-items-center mb-1" data-sidebar-title="Soporte / Tickets">
                <i class="bi bi-life-preserver me-2" style="color: var(--md-teal-clinical); font-size:1.15rem;"></i> <span class="sidebar-text">Soporte / Tickets</span>$sop_badge
            </a>
        };
    }

    print <<HTML;
        </div>
    </nav>

    <!-- Overlay para cerrar el menú en móvil -->
    <div class="sidebar-overlay" id="sidebarOverlay" onclick="toggleSidebar()"></div>

    <!-- Main Content -->
    <div class="sdm-main-content">
        <div class="sdm-content mt-2 mt-lg-0">
HTML
}

sub render_sidebar_footer {
    print <<HTML;
        </div> <!-- Fin de sdm-content -->
    </div> <!-- Fin de sdm-main-content -->
</div> <!-- Fin de sdm-layout-wrapper -->
HTML
}

1;
