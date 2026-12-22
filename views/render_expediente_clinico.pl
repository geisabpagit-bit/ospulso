#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use open qw(:std :utf8);
use CGI;
use CGI::Session;
use CGI::Carp qw(fatalsToBrowser);
use JSON qw(decode_json encode_json);
use JSON::PP ();
use Encode qw(encode_utf8);
use FindBin;
use lib "$FindBin::Bin/..";
use File::Spec;

# --- CONFIGURACIÓN DE RUTAS ABSOLUTAS (Protocolo 11.1) ---
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_header.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_bottom_nav.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'sub_sidebar.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'permisos_utils.pl');
use utils::db_manager qw(leer_tabla);

my $q = CGI->new;
my $session_data = check_session();

# Redireccionar si no hay sesión
if (!$session_data->{session_ok}) {
    print $q->header(-type => 'text/html', -charset => 'UTF-8');
    print <<HTML;
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <title>Sesión Expirada</title>
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <script src="https://cdn.jsdelivr.net/npm/sweetalert2\@11"></script>
    <link href="https://fonts.googleapis.com/css2?family=Inter:wght\@400;600;800&display=swap" rel="stylesheet">
</head>
<body>
HTML
    print <<'JS';
    <script>
        document.addEventListener('DOMContentLoaded', function() {
            Swal.fire({
                title: 'Sesión Expirada',
                text: 'Por seguridad, tu sesión ha terminado. Serás redirigido al inicio.',
                icon: 'warning',
                confirmButtonText: 'Aceptar',
                confirmButtonColor: '#0d6efd',
                allowOutsideClick: false,
                timer: 4000,
                timerProgressBar: true
            }).then(() => {
                window.location.href = '../index.html';
            });
        });
    </script>
JS
    print <<'HTML';
</body>
</html>
HTML
}

my $id_target = $q->param('id') || '';
my $paciente = cargar_datos_paciente($id_target);

if ($paciente) {
    my $tenant_pac = $paciente->{tenant} // '';
    my ($org_pac, $suc_pac) = split(/:/, $tenant_pac);
    my $mi_org = $session_data->{id_empresa} || 'X';
    my $mi_sucursal = $session_data->{id_sucursal} // 0;
    my $role = $session_data->{role};
    my $id_medico = $session_data->{id_medico};
    
    my $acceso_permitido = 0;
    if ($role eq 'Administrador Global') {
        $acceso_permitido = 1;
    } elsif ($org_pac && $org_pac eq $mi_org) {
        # Si el paciente pertenece a esta organización, todos los de la org pueden verlo
        $acceso_permitido = 1;
    } elsif (!$org_pac) {
        # Paciente legado sin org
        if ($role =~ /Administrador Organizacion|Soporte/i) {
            $acceso_permitido = 1;
        } elsif ($role eq 'Medico' && $paciente->{id_medico} eq $id_medico) {
            $acceso_permitido = 1;
        }
    }
    
    if (!$acceso_permitido) {
        render_acceso_denegado(
            q => $q, usuario => ($session_data->{usuario} // 'Usuario'), role => $role,
            mensaje => 'No tienes los permisos necesarios para visualizar este expediente clínico.',
            rol_requerido => 'Personal Médico o Administrador de la Organización'
        );
        exit;
    }
}

print $q->header(-type => 'text/html', -charset => 'UTF-8');
my $bc_parent_exp = (($session_data->{role} // '') eq 'Paciente')
    ? undef
    : { label => 'Pacientes', href => 'pacientes.pl' };
render_header(
    usuario           => $session_data->{usuario}, 
    role              => $session_data->{role}, 
    titulo            => 'Expediente Paciente - OSpulso', 
    breadcrumb        => 'Expediente Paciente',
    breadcrumb_parent => $bc_parent_exp,
    skip_header       => 1
);

if ($paciente) {
    my $id_negocio_activo = ($session_data->{id_sucursal} && $session_data->{id_sucursal} ne '0') ? $session_data->{id_sucursal} : ($session_data->{id_empresa} // '0');
    my $tipo_organizacion = 'Consultorio Individual';
    my $org_nombre = '';
    my $org_clues  = '';

    my $config_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios_config.dat');
    if (-e $config_file && open(my $fhc, '<:encoding(UTF-8)', $config_file)) {
        while (my $line = <$fhc>) {
            chomp $line;
            next if $line =~ /^#|^\s*$/;
            my @f = split /\|/, $line;
            if ($f[0] eq $id_negocio_activo && $f[1] eq 'TIPO_ORGANIZACION') {
                $tipo_organizacion = $f[2] // 'Consultorio Individual';
                last;
            }
        }
        close $fhc;
    }

    my $negocios_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
    if (-e $negocios_file && open(my $fhn, '<:encoding(UTF-8)', $negocios_file)) {
        <$fhn>;
        while (my $line = <$fhn>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @f = split /\|/, $line, -1;
            if ($f[0] eq $id_negocio_activo || ($id_negocio_activo eq '0' && ($f[0] eq '0' || $f[0] eq 'ORG-000'))) {
                $org_nombre = $f[1] // '';
                $org_clues  = $f[18] // '';
                last;
            }
        }
        close $fhn;
    }

    # Heurística canónica: si no tiene CLUE institucional o el nombre indica consultorio:
    if ($tipo_organizacion eq 'Clínica') {
        if (!$org_clues || $org_clues eq '0' || $org_nombre =~ /consultorio|dental/i) {
            $tipo_organizacion = 'Consultorio Individual';
        }
    }
    my $es_consultorio = ($tipo_organizacion =~ /Consultorio/i) ? 1 : 0;
    my $recibo_script = $es_consultorio ? 'imprimir_recibo_caja_consultorio.pl' : 'imprimir_recibo_caja.pl';

    my @citas = cargar_citas_paciente($id_target);
    my @correos = cargar_historial_correos($id_target);
    my $consultas = cargar_historial_consultas($id_target);
    render_expediente_completo($paciente, \@citas, \@correos, $consultas, $session_data->{id_medico}, $recibo_script);
}

print "</main>\n";
render_bottom_nav('expediente', id_paciente => $id_target);
print "</body></html>\n";

sub parseFloatVal {
    my ($val) = @_;
    return 0 unless defined $val;
    $val =~ s/[^0-9.]//g;
    return $val ne '' ? $val + 0 : 0;
}

sub render_expediente_completo {
    my ($d, $citas_ref, $correos_ref, $consultas_ref, $id_medico_actual, $recibo_script) = @_;
    $recibo_script ||= 'imprimir_recibo_caja_consultorio.pl';
    my $count_c = scalar @$citas_ref;
    my $count_m = scalar @$correos_ref;
    my $count_consultas = scalar @$consultas_ref;
    my $edad = calcular_edad($d->{f_nac});
    my $curp = $d->{curp} || 'Sin CURP';
    my $sexo = $d->{sexo} || 'N/A';

    # --- CAPACIDADES UI-RBAC GLOBALES DEL EXPEDIENTE ---
    my $sess_emp  = $session_data->{id_empresa} // 0;
    my $sess_role = $session_data->{role} // '';
    my $sess_uid  = $session_data->{id_usuario} // $session_data->{id_registro} // '';
    my $es_paciente_rol = ($sess_role eq 'Paciente') ? 1 : 0;
    my $cons_can_create = (!$es_paciente_rol && utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'C', $sess_uid)) ? 1 : 0;
    my $cons_can_update = (!$es_paciente_rol && utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'U', $sess_uid)) ? 1 : 0;
    my $cons_can_delete = (!$es_paciente_rol && $sess_role =~ /^(Medico|Administrador Organizacion|Soporte)$/ && utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'D', $sess_uid)) ? 1 : 0;
    my $fin_can_create  = (!$es_paciente_rol && utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'finanzas', 'C', $sess_uid)) ? 1 : 0;
    # Subir y eliminar archivos en #tab13: ROL MEDICO EXCLUSIVAMENTE
    my $arch_can_upload = ($sess_role eq 'Medico' && utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'C', $sess_uid)) ? 1 : 0;
    my $arch_can_delete = ($sess_role eq 'Medico' && utils::permisos_utils::tiene_permiso_modulo($sess_emp, $sess_role, 'pacientes', 'D', $sess_uid)) ? 1 : 0;
    my $btn_subir_archivos_html = $arch_can_upload
        ? qq{<button type="button" class="exp-btn-tier-primary" onclick="abrirModalSubirArchivosExp()"><i class="bi bi-cloud-arrow-up-fill"></i><span>Subir Archivos</span></button>}
        : '';
    my $btn_emitir_cons_html = $cons_can_create
        ? qq{<button type="button" class="exp-btn-tier-primary" onclick="abrirModalNuevoConsentimientoExp()"><i class="bi bi-plus-circle-fill"></i><span>Emitir Consentimiento</span></button>}
        : '';
    my $btn_editar_ficha_html = $cons_can_update
        ? qq{<a href="crud_paciente.pl?id=$d->{id_paciente}&from=expediente" class="exp-btn-tier-primary"><i class="bi bi-pencil-square"></i><span>Editar Ficha</span></a>}
        : '';
    my $btn_nueva_consulta_html = $cons_can_create
        ? qq{<a href="render_consultas_privado.pl?id=$d->{id_paciente}&origen=express" onclick="return intentarConsultaExpress(event)" class="exp-btn-tier-primary"><i class="bi bi-lightning-charge-fill"></i><span>Consulta Express</span></a>}
        : '';
    my $btn_nuevo_odonto_html = $cons_can_create
        ? qq{<button type="button" onclick="abrirModalNuevoOdonto()" class="exp-btn-tier-primary"><i class="bi bi-plus-circle-fill"></i><span>Nuevo Odontograma</span></button>}
        : '';
    my $btns_finanzas_html = $fin_can_create
        ? qq{<button type="button" class="exp-btn-tier-secondary" onclick="abrirModalAbono()"><i class="bi bi-cash-coin"></i><span>Registrar Pago</span></button><button type="button" class="exp-btn-tier-primary" onclick="abrirModalCarrito()"><i class="bi bi-cart-plus-fill"></i><span>Nuevo Cargo</span></button>}
        : '';

    # --- MÉTRICAS Y KPIS PARA RESUMEN CLÍNICO EJECUTIVO (SINCRONIZADO CON CONSULTA_DETALLES.PL) ---
    my $ultima_cons = (@$consultas_ref) ? $consultas_ref->[0] : undef;

    my $has_val = sub {
        my ($v) = @_;
        return 0 unless defined $v;
        $v =~ s/^\s+|\s+$//g;
        return ($v ne '' && $v ne '--' && $v ne '0' && $v !~ /^N\/A$/i) ? 1 : 0;
    };

    # Buscar la consulta más reciente que contenga signos vitales / somatometría registrados
    my $cons_con_signos = undef;
    foreach my $c (@$consultas_ref) {
        my $cd = $c->{data} || {};
        my $obj = (ref($cd->{soap}) eq 'HASH' && ref($cd->{soap}->{objective}) eq 'HASH') ? $cd->{soap}->{objective} : {};
        if ($has_val->($cd->{ta} // $obj->{ta})
            || $has_val->($cd->{fc} // $obj->{fc})
            || $has_val->($cd->{fr} // $obj->{fr})
            || $has_val->($cd->{temp} // $obj->{temp})
            || $has_val->($cd->{spo2} // $obj->{spo2})
            || $has_val->($cd->{glucosa} // $obj->{glucosa})
            || $has_val->($cd->{peso} // $obj->{peso})
            || $has_val->($cd->{talla} // $obj->{talla})) {
            $cons_con_signos = $c;
            last;
        }
    }
    my $cons_signos_ref = $cons_con_signos || $ultima_cons;
    my $ult_data = $cons_signos_ref ? ($cons_signos_ref->{data} || {}) : {};
    my $ult_obj  = (ref($ult_data->{soap}) eq 'HASH' && ref($ult_data->{soap}->{objective}) eq 'HASH') ? $ult_data->{soap}->{objective} : {};
    my $ult_ass  = (ref($ult_data->{soap}) eq 'HASH' && ref($ult_data->{soap}->{assessment}) eq 'HASH') ? $ult_data->{soap}->{assessment} : {};
    my $fecha_signos = $cons_signos_ref ? ($cons_signos_ref->{fecha} || $cons_signos_ref->{fecha_orden} || '') : '';
    my $badge_fecha_signos = $fecha_signos
        ? qq{<span class="exp-resumen-date-pill"><i class="bi bi-clock-history"></i><span>&Uacute;ltima Consulta: $fecha_signos</span></span>}
        : qq{<span class="exp-resumen-date-pill is-empty"><i class="bi bi-clock"></i><span>Sin consultas previas</span></span>};

    my $ta_val = $ult_data->{ta} || $ult_data->{TA} || $ult_data->{presion} || $ult_obj->{ta} || $ult_obj->{TA} || '--';
    my $fc_val = $ult_data->{fc} || $ult_data->{FC} || $ult_data->{frecuencia_cardiaca} || $ult_obj->{fc} || $ult_obj->{FC} || '--';
    my $fr_val = $ult_data->{fr} || $ult_data->{FR} || $ult_data->{frecuencia_respiratoria} || $ult_obj->{fr} || $ult_obj->{FR} || '--';
    my $temp_raw = $ult_data->{temp} || $ult_data->{TEMP} || $ult_data->{temperatura} || $ult_obj->{temp} || $ult_obj->{TEMP} || '';
    my $temp_val = ($temp_raw ne '' && $temp_raw ne '--') ? ($temp_raw =~ /°|C/i ? $temp_raw : "$temp_raw°C") : '--';
    my $spo2_raw = $ult_data->{spo2} || $ult_data->{SPO2} || $ult_data->{oximetria} || $ult_data->{saturacion} || $ult_obj->{spo2} || $ult_obj->{SPO2} || '';
    my $spo2_val = ($spo2_raw ne '' && $spo2_raw ne '--') ? ($spo2_raw =~ /%/ ? $spo2_raw : "$spo2_raw%") : '--';
    my $glucosa_val = $ult_data->{glucosa} || $ult_data->{GLUCOSA} || $ult_data->{glicemia} || $ult_obj->{glucosa} || $ult_obj->{GLUCOSA} || '--';

    my $peso_raw = $ult_data->{peso} || $ult_data->{PESO} || $ult_obj->{peso} || $ult_obj->{PESO} || $d->{peso} || '';
    my $talla_raw = $ult_data->{talla} || $ult_data->{TALLA} || $ult_data->{estatura} || $ult_obj->{talla} || $ult_obj->{TALLA} || $d->{talla} || '';

    my $peso_val  = parseFloatVal($peso_raw);
    my $talla_val = parseFloatVal($talla_raw);
    my $peso_disp  = $peso_val > 0 ? sprintf("%.1f kg", $peso_val) : '--';
    my $talla_disp = $talla_val > 0 ? ($talla_val > 3 ? sprintf("%.0f cm", $talla_val) : sprintf("%.2f m", $talla_val)) : '--';

    # Datos clínicos únicos de la última consulta (cero repetición con encabezado)
    my $u_data_real = $ultima_cons ? ($ultima_cons->{data} || {}) : {};
    my $id_cons_ult = $ultima_cons ? ($ultima_cons->{id_consulta} || '') : '';
    my $motivo_ult  = $u_data_real->{motivo} || 'Sin motivo registrado';
    my $medico_ult_nom = $ultima_cons ? obtener_nombre_medico($ultima_cons->{id_medico}) : 'Sin asignar';
    my $diag_activo = $u_data_real->{diagnostico_principal} || $u_data_real->{diagnostico}
        || $ult_data->{diagnostico_principal} || $ult_ass->{diagnostico_principal}
        || 'Sin diagnóstico registrado';
    my $cie10_activo = $u_data_real->{clave_diagnostico_cie10}
        || $ult_data->{clave_diagnostico_cie10} || $ult_ass->{clave_diagnostico_cie10}
        || '';
    my $plan_ult = $u_data_real->{plan_tratamiento} || $u_data_real->{indicaciones_higienico} || 'Sin plan terapéutico registrado';
    my $eva_ult  = defined $u_data_real->{escala_dolor} && $u_data_real->{escala_dolor} ne '' ? "$u_data_real->{escala_dolor} / 10" : '';
    my $meds_ult_ref = ($ultima_cons && ref($ultima_cons->{medicamentos_resumen}) eq 'ARRAY') ? $ultima_cons->{medicamentos_resumen} : [];

    # Cálculo de IMC y Clasificación Nutricional (homologado con consulta_detalles.pl)
    my $imc_val = '--';
    my $imc_status = 'Sin registro';
    my $imc_cls = 'is-muted';
    if ($peso_val > 0 && $talla_val > 0) {
        my $t_m = $talla_val > 3 ? $talla_val / 100 : $talla_val;
        my $calc = $peso_val / ($t_m * $t_m);
        $imc_val = sprintf("%.1f", $calc);
        if ($calc < 18.5) {
            $imc_status = 'Bajo Peso'; $imc_cls = 'is-imc-warn';
        } elsif ($calc < 25.0) {
            $imc_status = 'Peso Normal'; $imc_cls = 'is-imc-ok';
        } elsif ($calc < 30.0) {
            $imc_status = 'Sobrepeso'; $imc_cls = 'is-imc-warn';
        } else {
            $imc_status = 'Obesidad'; $imc_cls = 'is-imc-high';
        }
    }

    # Asistencia a Citas (%) y Próxima Cita
    my $citas_atendidas = scalar(grep { ($_->{estado} // '') =~ /Atendida|Realizada|Finalizada/i } @$citas_ref);
    my $pct_asistencia = $count_c > 0 ? sprintf("%.0f", ($citas_atendidas / $count_c) * 100) : 100;
    my $prox_cita_str = 'Sin citas futuras programadas';
    for my $ct (@$citas_ref) {
        if (($ct->{estado} // '') =~ /Pendiente|Confirmada|Programada|En Espera|En Consulta/i) {
            $prox_cita_str = ($ct->{fecha} // '') . (($ct->{hora} // '') ne '' ? " · $ct->{hora}" : '') . " ($ct->{estado})";
            last;
        }
    }

    # Alergias (prioriza registro de última consulta si existe)
    my $alergias_raw_res = ($u_data_real->{es_nkda} && $u_data_real->{es_nkda} eq '1')
        ? 'Negadas (NKDA)'
        : ($u_data_real->{alergias} || $d->{alergias} || 'Negadas');
    my $alergias_txt = $alergias_raw_res;
    my $tiene_alergias = ($alergias_txt ne '' && $alergias_txt !~ /Negad|Ningun|Sin|NKDA|No aplica/i);

    print <<HTML;
<link rel="stylesheet" href="../css/expediente_completo.css?v=$^T">
<link rel="stylesheet" href="../css/odontograma_plus.css?v=$^T">
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.6/css/dataTables.bootstrap5.min.css">
<link rel="stylesheet" href="https://cdn.datatables.net/buttons/2.4.2/css/buttons.bootstrap5.min.css">
<script src="https://cdn.datatables.net/1.13.6/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.6/js/dataTables.bootstrap5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/dataTables.buttons.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.bootstrap5.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jszip/3.10.1/jszip.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/pdfmake.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdfmake/0.1.53/vfs_fonts.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.html5.min.js"></script>
<script src="https://cdn.datatables.net/buttons/2.4.2/js/buttons.print.min.js"></script>
HTML

    utils::sub_sidebar::render_sidebar(
        usuario => $session_data->{usuario},
        role => $session_data->{role},
        id_medico => $session_data->{id_medico},
        pagina_actual => 'expediente',
        id_paciente => $paciente->{id_paciente}
    );

    print <<'JS';
<script>
    let odontogramaInit = false;
    const MULTI_TIER_TABS = new Set(['tab1', 'tab2', 'tab3', 'tab5', 'tab6', 'tab7', 'tab10', 'tab11', 'tab13']);

    function syncMultiTierHeader(tabId) {
        const mainHeader = document.getElementById('mainPatientHeader');
        const tabsContainer = document.getElementById('expTabsContainer');
        const isMultiTier = MULTI_TIER_TABS.has(tabId);
        if (mainHeader) {
            mainHeader.classList.remove('d-none');
            mainHeader.classList.toggle('two-tier-attached', isMultiTier);
        }
        if (tabsContainer) {
            tabsContainer.classList.toggle('mt-attached', isMultiTier);
        }
    }

    function swTab(id, b) {
        if (window.innerWidth <= 991) {
            if(b && b.classList.contains('sub-link')){
                const sidebar = document.getElementById('moduleSidebar');
                const overlay = document.getElementById('sidebarOverlay');
                if (sidebar && sidebar.classList.contains('show')) toggleSidebar();
            }
        }

        document.querySelectorAll('.sdm-tab-sec').forEach(s => s.classList.add('d-none'));
        const target = document.getElementById(id);
        if(target) target.classList.remove('d-none');

        syncMultiTierHeader(id);

        if (b && b.classList.contains('sub-link')) {
            document.querySelectorAll('.sub-link').forEach(n => n.classList.remove('active'));
            b.classList.add('active');
        }
        
        if (id === 'tab6') {
            setTimeout(() => {
                if (window.jQuery && $.fn.DataTable && $.fn.DataTable.isDataTable('#tablaOdontoHub')) {
                    $('#tablaOdontoHub').DataTable().columns.adjust().draw();
                }
            }, 60);
        }

        if (id === 'tab7') {
            setTimeout(() => {
                if (window.jQuery && $.fn.DataTable && $.fn.DataTable.isDataTable('#tablaEstudiosRX')) {
                    $('#tablaEstudiosRX').DataTable().columns.adjust().draw();
                }
            }, 60);
        }

        if (id === 'tab11') {
            setTimeout(() => {
                if (typeof cargarConsentimientosHub === 'function') {
                    cargarConsentimientosHub();
                }
            }, 60);
        }

        if (id === 'tab13') {
            setTimeout(() => {
                if (typeof cargarArchivosBovedaTab === 'function') {
                    cargarArchivosBovedaTab();
                }
            }, 60);
        }

        if (id === 'tab12') {
            setTimeout(() => {
                if (typeof cargarCirugiasExpediente === 'function') {
                    cargarCirugiasExpediente();
                }
            }, 60);
        }

        if(b && b.classList.contains('sub-link')){
            window.scrollTo({ top: 0, behavior: 'smooth' });
            const mainContent = document.querySelector('.sdm-main-content');
            if (mainContent) mainContent.scrollTop = 0;
        }
    }
    
    function checkHashTab() {
        const hash = window.location.hash;
        if (hash) {
            let tabId = hash.substring(1);
            if (tabId === 'tab0' || tabId === 'tab4') tabId = 'tab10';
            const targetBtn = document.querySelector('.sub-link[onclick*="' + tabId + '"]');
            if (targetBtn) {
                swTab(tabId, targetBtn);
            } else {
                swTab(tabId);
            }
        }
    }
    document.addEventListener('DOMContentLoaded', function() {
        window.scrollTo(0, 0);
        const mainContent = document.querySelector('.sdm-main-content');
        if (mainContent) mainContent.scrollTop = 0;
        checkHashTab();
    });
    window.addEventListener('hashchange', checkHashTab);
</script>
JS

    print <<HTML;

        <!-- TOPBAR / HEADER CORPORATIVO (EXPEDIENTE HERO / TIER 1 MULTI-TIER) -->
        <header id="mainPatientHeader" class="expediente-hero-header two-tier-attached text-white mb-3 container-mobile-flush">
            <div class="patient-hero-inner d-flex align-items-center gap-3">
                <div class="patient-hero-avatar flex-shrink-0 d-flex align-items-center justify-content-center">
                    <i class="bi bi-person-vcard-fill fs-3 text-white"></i>
                </div>
                <div class="patient-hero-content flex-grow-1">
                    <h2 class="patient-hero-name mb-0 text-white">$d->{nombre}</h2>
                    <div class="patient-hero-chips d-flex flex-wrap align-items-center gap-2 mt-2">
                        <span class="patient-hero-chip"><i class="bi bi-fingerprint me-1"></i><strong class="patient-chip-lbl">CURP:</strong> $curp</span>
                        <span class="patient-hero-chip"><i class="bi bi-calendar3 me-1"></i><strong class="patient-chip-lbl">Edad:</strong> $edad a&ntilde;os</span>
                        <span class="patient-hero-chip"><i class="bi bi-gender-ambiguous me-1"></i><strong class="patient-chip-lbl">Sexo:</strong> $sexo</span>
                    </div>
                </div>
            </div>
        </header>

        <div id="expTabsContainer" class="mt-4 exp-tabs-container mt-attached">
HTML

    # --- PROCESAMIENTO DEL HUB MULTI-ODONTOGRAMA ---
    my $ODONTO_FILE_PATH = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'odontogramas.dat');
    my $ODONTO_JSON_PATH = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'odontogramas', "paciente_$d->{id_paciente}.json");

    my %PRECIOS_MAP = (
        CARIES           => { nom => 'Caries Dental (Activa)',      cat => 'PENDING',  precio => 850.00 },
        CARIES_RECURRENT => { nom => 'Caries Recurrente',           cat => 'PENDING',  precio => 950.00 },
        FRACTURE         => { nom => 'Fractura Dental',             cat => 'PENDING',  precio => 1200.00 },
        SEALANT_REQ      => { nom => 'Sellador Requerido',          cat => 'PENDING',  precio => 450.00 },
        CROWN_REQ        => { nom => 'Corona Requerida',            cat => 'PENDING',  precio => 3500.00 },
        ENDO_REQ         => { nom => 'Endodoncia Indicada',         cat => 'PENDING',  precio => 2800.00 },
        EXO_REQ          => { nom => 'Exodoncia Requerida',         cat => 'PENDING',  precio => 1100.00 },
        EXTRACTION_REQ   => { nom => 'Exodoncia Requerida',         cat => 'PENDING',  precio => 1100.00 },
        COMPOSITE        => { nom => 'Obturación con Resina',       cat => 'EXISTING', precio => 850.00 },
        AMALGAM          => { nom => 'Obturación con Amalgama',     cat => 'EXISTING', precio => 700.00 },
        CROWN_DONE       => { nom => 'Corona Existente',            cat => 'EXISTING', precio => 3500.00 },
        ENDO_DONE        => { nom => 'Endodoncia Realizada',        cat => 'EXISTING', precio => 2800.00 },
        IMPLANT          => { nom => 'Implante Dental',             cat => 'EXISTING', precio => 14000.00 },
        ABSENT           => { nom => 'Pieza Ausente',               cat => 'EXISTING', precio => 0.00 },
    );

    my %DENTAL_NAMES = (
        18 => 'Tercer Molar Sup. Der.',    17 => 'Segundo Molar Sup. Der.',    16 => 'Primer Molar Sup. Der.',
        15 => 'Segundo Premolar Sup. Der.', 14 => 'Primer Premolar Sup. Der.',   13 => 'Canino Sup. Der.',
        12 => 'Incisivo Lateral Sup. Der.', 11 => 'Incisivo Central Sup. Der.',
        21 => 'Incisivo Central Sup. Izq.', 22 => 'Incisivo Lateral Sup. Izq.', 23 => 'Canino Sup. Izq.',
        24 => 'Primer Premolar Sup. Izq.',  25 => 'Segundo Premolar Sup. Izq.', 26 => 'Primer Molar Sup. Izq.',
        27 => 'Segundo Molar Sup. Izq.',    28 => 'Tercer Molar Sup. Izq.',
        38 => 'Tercer Molar Inf. Izq.',    37 => 'Segundo Molar Inf. Izq.',    36 => 'Primer Molar Inf. Izq.',
        35 => 'Segundo Premolar Inf. Izq.', 34 => 'Primer Premolar Inf. Izq.',   33 => 'Canino Inf. Izq.',
        32 => 'Incisivo Lateral Inf. Izq.', 31 => 'Incisivo Central Inf. Izq.',
        41 => 'Incisivo Central Inf. Der.', 42 => 'Incisivo Lateral Inf. Der.', 43 => 'Canino Inf. Der.',
        44 => 'Primer Premolar Inf. Der.',  45 => 'Segundo Premolar Inf. Der.', 46 => 'Primer Molar Inf. Der.',
        47 => 'Segundo Molar Inf. Der.',    48 => 'Tercer Molar Inf. Der.',
    );

    my @odontogramas_list;
    my $loaded_from_json = 0;

    if (-e $ODONTO_JSON_PATH) {
        my $json_raw = '';
        if (open my $fh_j, '<:raw', $ODONTO_JSON_PATH) {
            local $/;
            $json_raw = <$fh_j>;
            close $fh_j;
        }
        my $patient_data = eval { decode_json($json_raw) };
        if ($patient_data && ref($patient_data) eq 'HASH') {
            $loaded_from_json = 1;
            if (exists $patient_data->{odontogramas} && ref($patient_data->{odontogramas}) eq 'ARRAY') {
                foreach my $od_item (@{ $patient_data->{odontogramas} }) {
                    if ($od_item->{alias}) {
                        $od_item->{alias} =~ s/ÃƒÂ­/í/g;
                        $od_item->{alias} =~ s/Ã­/í/g;
                        $od_item->{alias} =~ s/Ã³/ó/g;
                        $od_item->{alias} =~ s/Ã¡/á/g;
                        $od_item->{alias} =~ s/Ã©/é/g;
                        $od_item->{alias} =~ s/Ãº/ú/g;
                        $od_item->{alias} =~ s/Ã±/ñ/g;
                    }
                    if ($od_item->{notas}) {
                        $od_item->{notas} =~ s/ÃƒÂ­/í/g;
                        $od_item->{notas} =~ s/Ã­/í/g;
                        $od_item->{notas} =~ s/Ã³/ó/g;
                        $od_item->{notas} =~ s/Ã¡/á/g;
                        $od_item->{notas} =~ s/Ã©/é/g;
                        $od_item->{notas} =~ s/Ãº/ú/g;
                        $od_item->{notas} =~ s/Ã±/ñ/g;
                    }
                }
                @odontogramas_list = @{ $patient_data->{odontogramas} };
            } elsif (exists $patient_data->{teeth} && ref($patient_data->{teeth}) eq 'HASH') {
                my $legacy_alias = $patient_data->{alias} || 'Diagnóstico Inicial';
                $legacy_alias =~ s/ÃƒÂ­/í/g; $legacy_alias =~ s/Ã­/í/g;
                my $legacy_notas = $patient_data->{notas} || '';
                $legacy_notas =~ s/ÃƒÂ­/í/g; $legacy_notas =~ s/Ã­/í/g;
                push @odontogramas_list, {
                    id_odonto             => "OD-$d->{id_paciente}-1",
                    alias                 => $legacy_alias,
                    fecha                 => $patient_data->{fechaLocal} || $patient_data->{updatedAt} || 'Recientemente',
                    estado                => $patient_data->{estado} || 'En Proceso',
                    importe               => $patient_data->{financialTotalPending} || 0,
                    notas                 => $legacy_notas,
                    teeth                 => $patient_data->{teeth} || {},
                    periodontalSummary    => $patient_data->{periodontalSummary} || {}
                };
            }
        }
    }

    if (!$loaded_from_json) {
        my $odonto_registros = -e $ODONTO_FILE_PATH ? leer_tabla($ODONTO_FILE_PATH, '\|') : [];
        my %teeth_found;
        my $fecha_found = '';
        my $notas_found = '';
        foreach my $f (@$odonto_registros) {
            if ($f->[0] eq $d->{id_paciente}) {
                $fecha_found = $f->[2] if $f->[2];
                $notas_found = $f->[3] if $f->[3];
                for (my $i = 4; $i < @$f; $i++) {
                    if ($f->[$i] =~ /^(\d+)=(.+)$/) {
                        my $tooth = $1;
                        my $val_hash = eval { decode_json($2) } || {};
                        $teeth_found{$tooth} = $val_hash;
                    }
                }
            }
        }
        if (%teeth_found) {
            push @odontogramas_list, {
                id_odonto          => "OD-$d->{id_paciente}-1",
                alias              => 'Diagnóstico Base',
                fecha              => $fecha_found || 'Recientemente',
                estado             => 'En Proceso',
                importe            => 0.00,
                notas              => $notas_found,
                teeth              => \%teeth_found,
                periodontalSummary => {}
            };
        }
    }

    # Procesar hallazgos de cada odontograma y calcular métricas globales
    my $total_presupuesto_hub = 0.00;
    my $count_pendientes_hub = 0;
    my $count_existentes_hub = 0;
    my $odonto_fecha_act = 'Sin registros';
    my $odonto_notas = 'Sin observaciones clínicas registradas.';
    my %odonto_collection_client;

    foreach my $od (@odontogramas_list) {
        my @od_hallazgos;
        my $od_presupuesto = 0.00;
        my $od_pendientes = 0;
        my $od_existentes = 0;
        my %od_piezas_map;

        my $teeth_map = (ref($od->{teeth}) eq 'HASH') ? $od->{teeth} : {};
        foreach my $tooth (sort { $a <=> $b } keys %$teeth_map) {
            my $t_data = $teeth_map->{$tooth};
            next unless ref($t_data) eq 'HASH';
            $od_piezas_map{$tooth} = 1;
            my $tooth_nom = $DENTAL_NAMES{$tooth} || "Pieza #$tooth";

            if ($t_data->{status} && ($t_data->{status} eq 'ABSENT' || $t_data->{absent})) {
                push @od_hallazgos, {
                    pieza       => $tooth,
                    nombre      => $tooth_nom,
                    cara        => 'Pieza Completa',
                    diagnostico => 'Pieza Ausente ✕',
                    categoria   => 'EXISTING',
                    costo       => 0.00,
                };
                $od_existentes++;
            }

            if ($t_data->{status} && $t_data->{status} eq 'EXTRACTION_REQUIRED') {
                push @od_hallazgos, {
                    pieza       => $tooth,
                    nombre      => $tooth_nom,
                    cara        => 'Pieza Completa',
                    diagnostico => 'Exodoncia Requerida',
                    categoria   => 'PENDING',
                    costo       => 1100.00,
                };
                $od_presupuesto += 1100.00;
                $od_pendientes++;
            }

            if ($t_data->{surfaces} && ref($t_data->{surfaces}) eq 'HASH') {
                foreach my $surf (keys %{$t_data->{surfaces}}) {
                    my $item = $t_data->{surfaces}->{$surf};
                    my $code = ref($item) eq 'HASH' ? ($item->{code} || 'DESCONOCIDO') : $item;
                    my $info = $PRECIOS_MAP{$code} || { nom => $code, cat => 'PENDING', precio => 850.00 };
                    my $costo = (ref($item) eq 'HASH' && defined($item->{price})) ? $item->{price} : $info->{precio};

                    if ($info->{cat} eq 'PENDING') {
                        $od_presupuesto += $costo;
                        $od_pendientes++;
                    } else {
                        $od_existentes++;
                    }

                    push @od_hallazgos, {
                        pieza       => $tooth,
                        nombre      => $tooth_nom,
                        cara        => ucfirst($surf),
                        diagnostico => $info->{nom},
                        categoria   => $info->{cat},
                        costo       => $costo,
                    };
                }
            } elsif (ref($t_data) eq 'HASH') {
                foreach my $surf (keys %$t_data) {
                    next if $surf eq 'absent' || $surf eq 'surfaces' || $surf eq 'status';
                    my $code = $t_data->{$surf};
                    my $info = $PRECIOS_MAP{$code} || { nom => $code, cat => 'PENDING', precio => 850.00 };
                    if ($info->{cat} eq 'PENDING') {
                        $od_presupuesto += $info->{precio};
                        $od_pendientes++;
                    } else {
                        $od_existentes++;
                    }
                    push @od_hallazgos, {
                        pieza       => $tooth,
                        nombre      => $tooth_nom,
                        cara        => ucfirst($surf),
                        diagnostico => $info->{nom},
                        categoria   => $info->{cat},
                        costo       => $info->{precio},
                    };
                }
            }
        }

        # Actualizar importe si no estaba fijado
        $od->{importe} = $od_presupuesto if (!defined($od->{importe}) || $od->{importe} == 0);
        $od->{alias} ||= 'Odontograma General';
        $od->{estado} ||= 'En Proceso';
        $od->{fecha} ||= 'Recientemente';

        $total_presupuesto_hub += $od->{importe};
        $count_pendientes_hub += $od_pendientes;
        $count_existentes_hub += $od_existentes;
        $odonto_fecha_act = $od->{fecha} if $od->{fecha} && $odonto_fecha_act eq 'Sin registros';
        $odonto_notas = $od->{notas} if $od->{notas} && $odonto_notas eq 'Sin observaciones clínicas registradas.';

        $odonto_collection_client{$od->{id_odonto}} = {
            id_odonto  => $od->{id_odonto},
            alias      => $od->{alias},
            fecha      => $od->{fecha},
            estado     => $od->{estado},
            importe    => sprintf("%.2f", $od->{importe}),
            notas      => $od->{notas} || '',
            hallazgos  => \@od_hallazgos,
            tot_piezas => scalar(keys %od_piezas_map),
        };
    }

    my $presupuesto_fmt = sprintf("%.2f", $total_presupuesto_hub);
    my $total_odonto_registros = scalar(@odontogramas_list);
    my $odonto_json_data = eval { JSON->new->utf8(0)->encode(\%odonto_collection_client) } || '{}';
    $odonto_json_data =~ s/</\\u003c/g;

    print <<HTML;
        <!-- 6: ODONTOGRAMA (HUB EJECUTIVO MULTI-TIER) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab6">
            <div class="exp-mt-shell">
                <!-- TIER 2: SUBTÍTULO + PRESUPUESTO + ACCIÓN -->
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-diagram-3-fill"></i></span>
                        <h3 class="exp-mt-subtitle">Hub Cl&iacute;nico Odontol&oacute;gico</h3>
                        <span class="exp-mt-norm-badge">FDI / ISO 3950</span>
                        <span class="exp-mt-norm-badge is-danger">Presupuesto: \$$presupuesto_fmt MXN</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <span class="exp-pill-badge exp-pill-amber"><i class="bi bi-exclamation-triangle-fill"></i>$count_pendientes_hub Pendientes</span>
                        <span class="exp-pill-badge exp-pill-navy"><i class="bi bi-shield-check"></i>$count_existentes_hub Previos</span>
                        $btn_nuevo_odonto_html
                    </div>
                </div>

                <!-- TIER 3: PÍLDORAS INTERACTIVAS + BUSCADOR -->
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="odontoFiltroPills" aria-label="Filtros de odontogramas">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="todos" onclick="filtrarOdontoTab('todos', this)">
                            <span>Todos</span>
                            <span class="exp-mt-pill-count" id="cntOdontoTodos">$total_odonto_registros</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="En Proceso" onclick="filtrarOdontoTab('En Proceso', this)">
                            <span>En Proceso</span>
                            <span class="exp-mt-pill-count" id="cntOdontoProceso">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="Planificado" onclick="filtrarOdontoTab('Planificado', this)">
                            <span>Planificado</span>
                            <span class="exp-mt-pill-count" id="cntOdontoPlan">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="Finalizado" onclick="filtrarOdontoTab('Finalizado', this)">
                            <span>Finalizado</span>
                            <span class="exp-mt-pill-count" id="cntOdontoFin">0</span>
                        </button>
                    </div>

                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="odontoBuscadorLocal" placeholder="Buscar odontograma, fecha o estado..." aria-label="Buscar odontograma">
                    </div>
                </div>
            </div>

            <!-- BANNER COMPACTO DE OBSERVACIONES CLÍNICAS -->
            <div class="card card-mobile-flush exp-mt-table-card p-3 mb-3 d-flex flex-row align-items-center justify-content-between flex-wrap gap-2">
                <div class="d-flex align-items-center gap-2">
                    <span class="exp-pill-badge exp-pill-teal"><i class="bi bi-chat-left-quote-fill"></i>Observaciones</span>
                    <span class="small fw-semibold text-dark">$odonto_notas</span>
                </div>
                <span class="exp-mt-norm-badge"><i class="bi bi-clock-history me-1"></i>Actualizado: $odonto_fecha_act</span>
            </div>

            <!-- TARJETA DATATABLE HOMOLOGADA -->
            <div class="card card-mobile-flush exp-mt-table-card mb-4">
                <div class="card-body p-2.5 p-md-3">
                    <div class="exp-mt-export-bar">
                        <div id="odontoExportSlot" class="d-flex justify-content-center justify-content-md-start"></div>
                        <div class="d-flex align-items-center gap-2 ms-auto">
                            <span class="exp-mt-norm-badge">$total_odonto_registros odontogramas</span>
                        </div>
                    </div>
HTML

    if (@odontogramas_list) {
        print <<HTML;
                <div class="table-responsive">
                    <table class="table table-hover align-middle w-100 exp-mt-table-diamond" id="tablaOdontoHub">
                        <thead>
                            <tr>
                                <th>NOMBRE / ESTUDIO</th>
                                <th>FECHA</th>
                                <th class="text-center">ESTADO</th>
                                <th class="text-end">IMPORTE</th>
                                <th class="text-end">ACCIONES</th>
                            </tr>
                        </thead>
                        <tbody>
HTML

        foreach my $od (@odontogramas_list) {
            my $od_id = $od->{id_odonto} || '';
            my $od_alias = $od->{alias} || 'Odontograma General';
            my $od_fecha = $od->{fecha} || 'Sin fecha';
            my $od_estado = $od->{estado} || 'En Proceso';
            my $od_imp_fmt = sprintf("%.2f", $od->{importe} || 0);

            # Escape para atributos JS
            my $od_alias_js = $od_alias; $od_alias_js =~ s/'/\\'/g; $od_alias_js =~ s/"/&quot;/g;
            my $od_id_js = $od_id; $od_id_js =~ s/'/\\'/g;
            my $od_alias_html = $od_alias;
            my $od_fecha_html = $od_fecha;

            my $badge_estado = '<span class="exp-pill-badge exp-pill-slate">Hist&oacute;rico</span>';
            if ($od_estado =~ /En Proceso|Activo/i) {
                $badge_estado = '<span class="exp-pill-badge exp-pill-amber"><i class="bi bi-clock-history"></i>En Proceso</span>';
            } elsif ($od_estado =~ /Planificado|Presupuesto/i) {
                $badge_estado = '<span class="exp-pill-badge exp-pill-cyan"><i class="bi bi-calendar-check"></i>Planificado</span>';
            } elsif ($od_estado =~ /Finalizado|Completado/i) {
                $badge_estado = '<span class="exp-pill-badge exp-pill-emerald"><i class="bi bi-check-circle-fill"></i>Finalizado</span>';
            }

            my $cnt_piezas = 0;
            if (ref($od->{teeth}) eq 'HASH') {
                $cnt_piezas = scalar(keys %{ $od->{teeth} });
            }

            my $btn_od_edit = $cons_can_update
                ? qq{<button type="button" class="exp-action-pill is-edit" title="Editar Alias, Estado u Observaciones" onclick="editarOdontoMeta('$od_id_js')"><i class="bi bi-tag-fill"></i><span>Metadatos</span></button>}
                : '';
            my $btn_od_del = $cons_can_delete
                ? qq{<button type="button" class="exp-action-pill is-delete" title="Eliminar Odontograma" onclick="eliminarOdonto('$od_id_js', '$od_alias_js')"><i class="bi bi-trash3-fill"></i><span>Eliminar</span></button>}
                : '';

            print <<HTML;
                            <tr>
                                <td>
                                    <div class="exp-proc-title">$od_alias_html</div>
                                    <div class="d-flex align-items-center gap-2 mt-1 flex-wrap">
                                        <span class="exp-folio-code">#$od_id</span>
                                        <span class="exp-proc-sub"><i class="bi bi-diagram-3 me-1"></i>$cnt_piezas piezas con registro</span>
                                    </div>
                                </td>
                                <td>$od_fecha_html</td>
                                <td class="text-center">$badge_estado</td>
                                <td class="text-end fw-bold text-danger">\$$od_imp_fmt <span class="text-muted small fw-normal">MXN</span></td>
                                <td class="text-end">
                                    <div class="exp-action-group">
                                        <button type="button" class="exp-action-pill is-toggle" title="Ver Detalle Clínico Anatómico" onclick="verDetalleOdonto('$od_id_js')">
                                            <i class="bi bi-eye-fill"></i><span>Detalle</span>
                                        </button>
                                        <a href="render_visor_odontograma.pl?id=$d->{id_paciente}&id_odonto=$od_id" target="_blank" class="exp-action-pill is-view" title="Abrir en OSOdontograma Viewer">
                                            <i class="bi bi-display"></i><span>Visor</span>
                                        </a>
                                        $btn_od_edit
                                        $btn_od_del
                                    </div>
                                </td>
                            </tr>
HTML
        }

        print <<HTML;
                        </tbody>
                    </table>
                </div>
HTML
    } else {
        print <<HTML;
                <div class="text-center py-4">
                    <i class="bi bi-journal-plus fs-1 text-muted opacity-50 d-block mb-2"></i>
                    <div class="fw-semibold text-dark mb-1">Sin odontogramas registrados</div>
                    <p class="text-muted small mb-3">La dentici&oacute;n permanente del paciente no tiene estudios ni planes de tratamiento registrados a&uacute;n.</p>
                    $btn_nuevo_odonto_html
                </div>
HTML
    }

    print <<HTML;
                </div>
            </div>

            <!-- Contenedor JSON seguro para hidratar cliente JS -->
            <script id="odontoCollectionJson" type="application/json">$odonto_json_data</script>
        </section>
HTML

    print <<'JS';
        <!-- Controladores y DataTables para el Hub Odontológico Multi-Estudio -->
        <script>
            window.ID_PACIENTE_ODONTO = '';
            const urlParams = new URLSearchParams(window.location.search);
            window.ID_PACIENTE_ODONTO = urlParams.get('id') || '';

            try {
                const elJson = document.getElementById('odontoCollectionJson');
                window.ODONTO_COLLECTION = elJson ? JSON.parse(elJson.textContent || '{}') : {};
            } catch(e) {
                console.error('Error parseando ODONTO_COLLECTION:', e);
                window.ODONTO_COLLECTION = {};
            }

            document.addEventListener('DOMContentLoaded', function() {
                // Mover modales odontológicos directamente a document.body para evitar trampas de apilamiento
                ['modalDetalleOdonto', 'modalNuevoOdonto', 'modalRenombrarOdonto'].forEach(function(id) {
                    var m = document.getElementById(id);
                    if (m && m.parentNode !== document.body) {
                        document.body.appendChild(m);
                    }
                });

                // 1. Inicializar DataTable Maestro de Odontogramas homologado (Multi-Tier)
                if (document.getElementById('tablaOdontoHub') && window.jQuery && $.fn.DataTable && !$.fn.DataTable.isDataTable('#tablaOdontoHub')) {
                    const dtOd = $('#tablaOdontoHub').DataTable({
                        deferRender: true,
                        language: { url: 'https://cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
                        pageLength: 10,
                        order: [[1, 'desc']],
                        dom: 'Brt<"exp-dt-footer d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
                        columnDefs: [{ orderable: false, searchable: false, targets: 4 }],
                        buttons: {
                            dom: {
                                container: { className: 'dt-buttons exp-export-toolbar' },
                                button: { className: 'exp-btn-export' }
                            },
                            buttons: [
                                { extend: 'copy', text: '<i class="bi bi-clipboard"></i><span class="d-none d-md-inline">Copiar</span>', titleAttr: 'Copiar', exportOptions: { columns: [0, 1, 2, 3] } },
                                { extend: 'excel', text: '<i class="bi bi-file-earmark-excel"></i><span class="d-none d-md-inline">Excel</span>', titleAttr: 'Excel', exportOptions: { columns: [0, 1, 2, 3] } },
                                { extend: 'pdf', text: '<i class="bi bi-file-earmark-pdf"></i><span class="d-none d-md-inline">PDF</span>', titleAttr: 'PDF', exportOptions: { columns: [0, 1, 2, 3] } },
                                { extend: 'print', text: '<i class="bi bi-printer"></i><span class="d-none d-md-inline">Imprimir</span>', titleAttr: 'Imprimir', exportOptions: { columns: [0, 1, 2, 3] } }
                            ]
                        }
                    });
                    dtOd.buttons().container().appendTo('#odontoExportSlot');

                    // Conteos reales para píldoras Tier 3
                    const estCols = dtOd.column(2).data().toArray().map(v => String(v || '').replace(/<[^>]*>/g, '').trim());
                    const setC = (id, n) => { const el = document.getElementById(id); if (el) el.textContent = String(n); };
                    setC('cntOdontoTodos', estCols.length);
                    setC('cntOdontoProceso', estCols.filter(x => /En Proceso|Activo/i.test(x)).length);
                    setC('cntOdontoPlan', estCols.filter(x => /Planificado|Presupuesto/i.test(x)).length);
                    setC('cntOdontoFin', estCols.filter(x => /Finalizado|Completado/i.test(x)).length);

                    const inpOd = document.getElementById('odontoBuscadorLocal');
                    if (inpOd) {
                        inpOd.addEventListener('input', function() { dtOd.search(this.value).draw(); });
                    }
                    window.filtrarOdontoTab = function(estado, btn) {
                        document.querySelectorAll('#odontoFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
                        if (btn) btn.classList.add('active');
                        dtOd.column(2).search(estado === 'todos' ? '' : estado, false, false).draw();
                    };
                }

                // 2. Inicializar DataTable de Detalle Anatómico (dentro del modal)
                if (window.jQuery && $.fn.DataTable && !$.fn.DataTable.isDataTable('#tablaDetalleHallazgos')) {
                    $('#tablaDetalleHallazgos').DataTable({
                        language: { url: 'https://cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
                        pageLength: 10,
                        order: [[0, 'asc']],
                        dom: "<'row mb-3 align-items-center'<'col-sm-12 col-md-6'l><'col-sm-12 col-md-6'f>>" +
                             "<'row'<'col-sm-12'tr>>" +
                             "<'row mt-3'<'col-sm-12 col-md-5'i><'col-sm-12 col-md-7'p>>"
                    });
                    $('#tablaDetalleHallazgos_filter input').attr('placeholder', 'Filtrar piezas o condiciones...').addClass('form-control rounded-pill px-3 shadow-sm').css('border-color', '#e2e8f0');
                }
            });

            // Función: Ver Detalle Anatómico en Modal (Ojo 👁️)
            window.verDetalleOdonto = function(idOdonto) {
                const item = window.ODONTO_COLLECTION[idOdonto];
                if (!item) {
                    if (window.Swal) Swal.fire({ icon: 'warning', title: 'Aviso', text: 'No se encontraron hallazgos registrados para este odontograma.' });
                    return;
                }

                document.getElementById('detalleOdontoAlias').textContent = item.alias || 'Odontograma General';
                document.getElementById('detalleOdontoFecha').innerHTML = '<i class="bi bi-clock-history me-1"></i>' + (item.fecha || 'Sin fecha');
                
                let badgeClass = 'bg-secondary-subtle text-secondary';
                if (item.estado === 'En Proceso' || item.estado === 'Activo') badgeClass = 'bg-warning-subtle text-warning-emphasis border border-warning-subtle';
                else if (item.estado === 'Planificado') badgeClass = 'bg-info-subtle text-info-emphasis border border-info-subtle';
                else if (item.estado === 'Finalizado') badgeClass = 'bg-success-subtle text-success border border-success-subtle';

                document.getElementById('detalleOdontoEstado').className = 'badge ' + badgeClass + ' px-3 py-1';
                document.getElementById('detalleOdontoEstado').textContent = item.estado || 'En Proceso';

                document.getElementById('detalleOdontoPiezas').textContent = (item.tot_piezas || 0) + ' Piezas Afectadas';
                document.getElementById('detalleOdontoImporte').textContent = '$' + (item.importe || '0.00') + ' MXN';

                const notasEl = document.getElementById('detalleOdontoNotas');
                if (item.notas && item.notas.trim() !== '') {
                    notasEl.innerHTML = '<div class="alert alert-light border small text-dark mb-3"><i class="bi bi-chat-quote-fill me-2 text-teal"></i><strong>Observaciones:</strong> ' + $('<div>').text(item.notas).html() + '</div>';
                } else {
                    notasEl.innerHTML = '';
                }

                const btnVisor = document.getElementById('btnVisorDesdeModal');
                if (btnVisor) {
                    btnVisor.href = 'render_visor_odontograma.pl?id=' + window.ID_PACIENTE_ODONTO + '&id_odonto=' + encodeURIComponent(idOdonto);
                }

                if (window.jQuery && $.fn.DataTable) {
                    const dt = $('#tablaDetalleHallazgos').DataTable();
                    dt.clear();
                    if (item.hallazgos && item.hallazgos.length > 0) {
                        item.hallazgos.forEach(h => {
                            const isPending = (h.categoria === 'PENDING');
                            const badgeEst = isPending
                                ? '<span class="badge bg-danger-subtle text-danger border border-danger-subtle"><i class="bi bi-exclamation-circle-fill me-1"></i>Pendiente</span>'
                                : '<span class="badge bg-primary-subtle text-primary border border-primary-subtle"><i class="bi bi-check-circle-fill me-1"></i>Existente</span>';
                            const costoClass = isPending ? 'text-danger fw-black' : 'text-primary fw-bold';
                            const costoFmt = '$' + parseFloat(h.costo || 0).toFixed(2) + ' MXN';

                            dt.row.add([
                                '<span class="badge bg-light border text-navy fs-6 px-3 py-1">#' + h.pieza + '</span>',
                                '<div class="fw-bold text-dark">' + h.nombre + '</div>',
                                '<span class="badge bg-secondary-subtle text-secondary border px-2 py-1">' + h.cara + '</span>',
                                '<div class="fw-bold">' + h.diagnostico + '</div>',
                                '<div class="text-center">' + badgeEst + '</div>',
                                '<div class="text-end ' + costoClass + ' fs-6">' + costoFmt + '</div>'
                            ]);
                        });
                    }
                    dt.draw();
                }

                const modalEl = document.getElementById('modalDetalleOdonto');
                if (modalEl && modalEl.parentNode !== document.body) {
                    document.body.appendChild(modalEl);
                }
                const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
                modal.show();
            };

            // Función: Abrir modal para crear nuevo odontograma
            window.abrirModalNuevoOdonto = function() {
                document.getElementById('formNuevoOdonto').reset();
                const now = new Date();
                const fechaStr = now.toLocaleDateString('es-MX', { year: 'numeric', month: 'short', day: 'numeric' });
                document.getElementById('nuevo_alias').value = 'Plan Odontología ' + fechaStr;
                const modalEl = document.getElementById('modalNuevoOdonto');
                if (modalEl && modalEl.parentNode !== document.body) {
                    document.body.appendChild(modalEl);
                }
                const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
                modal.show();
            };

            // Función: Guardar nuevo odontograma vía API
            window.guardarNuevoOdonto = function() {
                const alias = document.getElementById('nuevo_alias').value.trim();
                const estado = document.getElementById('nuevo_estado').value;
                const notas = document.getElementById('nuevo_notas').value.trim();

                if (!alias) {
                    if (window.Swal) Swal.fire({ icon: 'warning', title: 'Atención', text: 'Por favor asigna un nombre o alias al odontograma.' });
                    return;
                }

                const formData = new FormData();
                formData.append('accion', 'save');
                formData.append('id_paciente', window.ID_PACIENTE_ODONTO);
                formData.append('id_odonto', 'new');
                formData.append('alias', alias);
                formData.append('estado', estado);
                formData.append('notas', notas);
                formData.append('data', JSON.stringify({}));

                fetch('../api/odontograma_api.pl', {
                    method: 'POST',
                    body: formData
                })
                .then(r => r.json())
                .then(res => {
                    if (res.ok) {
                        const modalEl = document.getElementById('modalNuevoOdonto');
                        const modal = bootstrap.Modal.getInstance(modalEl);
                        if (modal) modal.hide();

                        const redirectUrl = 'render_visor_odontograma.pl?id=' + encodeURIComponent(window.ID_PACIENTE_ODONTO) + '&id_odonto=' + encodeURIComponent(res.id_odonto);
                        const hubUrl = 'render_expediente_clinico.pl?id=' + encodeURIComponent(window.ID_PACIENTE_ODONTO) + '#tab6';
                        if (window.Swal) {
                            Swal.fire({
                                icon: 'success',
                                title: '¡Odontograma Creado!',
                                text: 'Se ha creado el odontograma "' + alias + '". Abriendo visor...',
                                timer: 1500,
                                showConfirmButton: false
                            }).then(() => {
                                window.open(redirectUrl, '_blank');
                                window.location.href = hubUrl;
                                window.location.reload();
                            });
                        } else {
                            window.open(redirectUrl, '_blank');
                            window.location.href = hubUrl;
                            window.location.reload();
                        }
                    } else {
                        if (window.Swal) Swal.fire({ icon: 'error', title: 'Error', text: res.error || 'No se pudo crear el odontograma.' });
                        else alert(res.error || 'Error al crear odontograma');
                    }
                })
                .catch(err => {
                    console.error(err);
                    if (window.Swal) Swal.fire({ icon: 'error', title: 'Error de Red', text: 'No se pudo contactar al servidor.' });
                });
            };

            // Función: Abrir modal para editar metadatos
            window.editarOdontoMeta = function(idOdonto) {
                const item = window.ODONTO_COLLECTION[idOdonto];
                if (!item) return;

                document.getElementById('edit_id_odonto').value = idOdonto;
                document.getElementById('edit_alias').value = item.alias || '';
                document.getElementById('edit_estado').value = item.estado || 'En Proceso';
                document.getElementById('edit_notas').value = item.notas || '';

                const modalEl = document.getElementById('modalRenombrarOdonto');
                if (modalEl && modalEl.parentNode !== document.body) {
                    document.body.appendChild(modalEl);
                }
                const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
                modal.show();
            };

            // Función: Guardar cambios de metadatos vía API
            window.guardarRenombrarOdonto = function() {
                const idOdonto = document.getElementById('edit_id_odonto').value;
                const alias = document.getElementById('edit_alias').value.trim();
                const estado = document.getElementById('edit_estado').value;
                const notas = document.getElementById('edit_notas').value.trim();

                if (!alias) {
                    if (window.Swal) Swal.fire({ icon: 'warning', title: 'Atención', text: 'El alias no puede estar vacío.' });
                    return;
                }

                const formData = new FormData();
                formData.append('accion', 'rename');
                formData.append('id_paciente', window.ID_PACIENTE_ODONTO);
                formData.append('id_odonto', idOdonto);
                formData.append('alias', alias);
                formData.append('estado', estado);
                formData.append('notas', notas);

                fetch('../api/odontograma_api.pl', {
                    method: 'POST',
                    body: formData
                })
                .then(r => r.json())
                .then(res => {
                    if (res.ok) {
                        const modalEl = document.getElementById('modalRenombrarOdonto');
                        const modal = bootstrap.Modal.getInstance(modalEl);
                        if (modal) modal.hide();

                        const hubUrl = 'render_expediente_clinico.pl?id=' + encodeURIComponent(window.ID_PACIENTE_ODONTO) + '#tab6';
                        if (window.Swal) {
                            Swal.fire({
                                icon: 'success',
                                title: 'Actualizado',
                                text: 'Metadatos del odontograma actualizados correctamente.',
                                timer: 1200,
                                showConfirmButton: false
                            }).then(() => {
                                window.location.href = hubUrl;
                                window.location.reload();
                            });
                        } else {
                            window.location.href = hubUrl;
                            window.location.reload();
                        }
                    } else {
                        if (window.Swal) Swal.fire({ icon: 'error', title: 'Error', text: res.error || 'No se pudo actualizar.' });
                        else alert(res.error || 'Error al actualizar');
                    }
                })
                .catch(err => {
                    console.error(err);
                    if (window.Swal) Swal.fire({ icon: 'error', title: 'Error de Red', text: 'No se pudo contactar al servidor.' });
                });
            };

            // Función: Eliminar odontograma con confirmación SweetAlert2
            window.eliminarOdonto = function(idOdonto, alias) {
                const procederEliminar = () => {
                    const formData = new FormData();
                    formData.append('accion', 'delete');
                    formData.append('id_paciente', window.ID_PACIENTE_ODONTO);
                    formData.append('id_odonto', idOdonto);

                    fetch('../api/odontograma_api.pl', {
                        method: 'POST',
                        body: formData
                    })
                    .then(r => r.json())
                    .then(res => {
                        if (res.ok) {
                            const hubUrl = 'render_expediente_clinico.pl?id=' + encodeURIComponent(window.ID_PACIENTE_ODONTO) + '#tab6';
                            if (window.Swal) {
                                Swal.fire({
                                    icon: 'success',
                                    title: 'Eliminado',
                                    text: 'El odontograma ha sido eliminado.',
                                    timer: 1200,
                                    showConfirmButton: false
                                }).then(() => {
                                    window.location.href = hubUrl;
                                    window.location.reload();
                                });
                            } else {
                                window.location.href = hubUrl;
                                window.location.reload();
                            }
                        } else {
                            if (window.Swal) Swal.fire({ icon: 'error', title: 'Error', text: res.error || 'No se pudo eliminar el odontograma.' });
                            else alert(res.error || 'Error al eliminar');
                        }
                    })
                    .catch(err => {
                        console.error(err);
                        if (window.Swal) Swal.fire({ icon: 'error', title: 'Error de Red', text: 'No se pudo contactar al servidor.' });
                    });
                };

                if (window.Swal) {
                    Swal.fire({
                        title: '¿Eliminar odontograma?',
                        html: 'Se eliminará el odontograma <strong>"' + $('<div>').text(alias).html() + '"</strong> y todos sus hallazgos asociados.<br><span class="text-danger small">Esta acción no se puede deshacer.</span>',
                        icon: 'warning',
                        showCancelButton: true,
                        confirmButtonColor: '#d33',
                        cancelButtonColor: '#64748b',
                        confirmButtonText: '<i class="bi bi-trash3 me-1"></i> Sí, eliminar',
                        cancelButtonText: 'Cancelar'
                    }).then((result) => {
                        if (result.isConfirmed) {
                            procederEliminar();
                        }
                    });
                } else {
                    if (confirm('¿Eliminar el odontograma "' + alias + '"? Esta acción no se puede deshacer.')) {
                        procederEliminar();
                    }
                }
            };
        </script>
JS

    print <<HTML;
        <!-- 10: CONSULTAS (HUB CLÍNICO) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab10">
            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-activity"></i></span>
                        <h3 class="exp-mt-subtitle">Hub de Consultas &amp; Trazabilidad</h3>
                        <span class="exp-mt-norm-badge">Atenci&oacute;n Cl&iacute;nica NOM-004</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <a href="agenda_main.pl?id=$paciente->{id_paciente}" class="exp-btn-tier-secondary">
                            <i class="bi bi-calendar-event"></i><span>Gestionar Agenda</span>
                        </a>
                        $btn_nueva_consulta_html
                    </div>
                </div>
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="consultasFiltroPills" aria-label="Filtros de consultas">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="todas" onclick="filtrarConsultasTab('todas', this)">
                            <span>Todas</span>
                            <span class="exp-mt-pill-count">$count_consultas</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="cita" onclick="filtrarConsultasTab('cita', this)">
                            <span>Con Cita</span>
                            <span class="exp-mt-pill-count" id="cntConsConCita">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="receta" onclick="filtrarConsultasTab('receta', this)">
                            <span>Con Receta</span>
                            <span class="exp-mt-pill-count" id="cntConsConReceta">0</span>
                        </button>
                    </div>
                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="consultasBuscadorLocal" placeholder="Buscar motivo, diagn&oacute;stico o m&eacute;dico..." aria-label="Buscar consulta">
                    </div>
                </div>
            </div>

            <!-- Panel Superior: Citas Pendientes de Atención (Estilo Finanzas Hub) -->
            <div class="d-flex align-items-center justify-content-between mb-3 flex-wrap gap-2">
                <div>
                    <h5 class="fw-bold plus-jakarta mb-1 d-flex align-items-center gap-2" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.05rem; letter-spacing: -0.3px;">
                        <i class="bi bi-calendar-check" style="color: var(--md-teal-clinical, #19B7A5);"></i>
                        Citas Programadas Listas para Atenderse
                    </h5>
                    <p class="text-muted small mb-0" style="font-size: 0.72rem; line-height: 1.25;">Pacientes en turno, citas confirmadas en espera o con consulta activa en curso</p>
                </div>
            </div>
            <div class="row g-3 mb-5" id="contenedorCitasPendientes">
HTML
    my $hay_citas_pendientes = 0;
    foreach my $c (@$citas_ref) {
        if ($c->{estado} !~ /Realizada|Atendida|Cancelada/i) {
            $hay_citas_pendientes = 1;
            my $is_en_consulta = ($c->{estado} =~ /En consulta|proceso/i);
            my $medico_nombre_pend = obtener_nombre_medico($c->{id_medico});
            my $id_cita_card = $c->{id_cita};

            my ($badge_estado, $card_style, $btn_label);
            if ($is_en_consulta) {
                $card_style = "background: #FFFFFF; border: 1.5px solid rgba(25, 183, 165, 0.45) !important; border-left: 5px solid #00C0B5 !important;";
                $badge_estado = qq{<span class="badge rounded-pill px-2.5 py-1 text-white fw-semibold d-inline-flex align-items-center gap-1.5" style="background: linear-gradient(135deg, #00C0B5 0%, #00847D 100%); font-size: 0.72rem;"><span class="spinner-grow spinner-grow-sm text-white" style="width: 0.45rem; height: 0.45rem;" role="status"></span>Consulta en proceso</span>};
                $btn_label = "Continuar con la consulta";
            } else {
                my $color_st = ($c->{estado} =~ /Confirmada/i) ? 'success' : ($c->{estado} =~ /No Asist/i) ? 'warning' : 'primary';
                $card_style = "background: #FFFFFF; border: 1px solid #E2E8F0 !important; border-left: 4px solid var(--md-blue-deep, #0A2A66) !important;";
                $badge_estado = qq{<span class="badge bg-${color_st}-subtle text-${color_st} border-0 rounded-pill px-2.5 py-1 fw-semibold" style="font-size: 0.72rem;">$c->{estado}</span>};
                $btn_label = "Iniciar Consulta";
            }

            my $btn_cancel_html = '';
            if ($is_en_consulta) {
                $btn_cancel_html = qq{
                    <button type="button" 
                            class="btn btn-sm btn-outline-danger rounded-circle p-0 d-inline-flex align-items-center justify-content-center shadow-xs flex-shrink-0" 
                            style="width: 36px; height: 36px; border-color: #FCA5A5;" 
                            title="Cancelar consulta activa y descartar borrador" 
                            onclick="confirmarCancelarConsultaActiva('$id_cita_card', '$paciente->{id_paciente}', this)">
                        <i class="bi bi-trash3-fill fs-6 text-danger"></i>
                    </button>
                };
            }

            my $motivo_attr = $c->{motivo} // 'Consulta en curso';
            $motivo_attr =~ s/&/&amp;/g;
            $motivo_attr =~ s/"/&quot;/g;
            $motivo_attr =~ s/</&lt;/g;
            $motivo_attr =~ s/>/&gt;/g;
            my $activa_attrs = $is_en_consulta
                ? qq{ data-consulta-activa="1" data-id-cita="$id_cita_card" data-id-medico="$c->{id_medico}" data-fecha="$c->{fecha}" data-hora="$c->{hora}" data-motivo="$motivo_attr"}
                : '';

            print <<HTML;
                <div class="col-12 col-xl-6" id="card-cita-$id_cita_card"$activa_attrs>
                    <div class="card card-mobile-flush p-3 p-md-3.5 h-100 d-flex flex-column flex-sm-row justify-content-between align-items-start align-items-sm-center gap-3 shadow-sm rounded-4 position-relative overflow-hidden" style="$card_style">
                        <div class="flex-grow-1 min-w-0">
                            <div class="d-flex align-items-center gap-2 flex-wrap mb-2">
                                $badge_estado
                                <span class="badge bg-light text-secondary border rounded-pill px-2.5 py-1 fw-normal" style="font-size: 0.72rem; border-color: #E2E8F0 !important;">
                                    <i class="bi bi-clock me-1 text-muted"></i>$c->{fecha} &bull; $c->{hora}
                                </span>
                            </div>
                            <h5 class="fw-semibold plus-jakarta m-0 text-truncate text-wrap" style="color: var(--md-blue-deep, #0A2A66); font-size: 1.02rem; line-height: 1.35;">$c->{motivo}</h5>
                            <p class="small text-muted m-0 mt-1.5 d-flex align-items-center" style="font-size: 0.8rem;">
                                <i class="bi bi-person-badge me-1.5" style="color: var(--md-teal-clinical, #19B7A5);"></i>
                                <span><strong>M&eacute;dico:</strong>&nbsp;$medico_nombre_pend</span>
                            </p>
                        </div>
                        <div class="w-100 w-sm-auto flex-shrink-0 mt-2 mt-sm-0 d-flex align-items-center gap-2 justify-content-sm-end">
                            <a href="render_consultas_privado.pl?id=$paciente->{id_paciente}&id_cita=$id_cita_card" 
                               onclick="notificarInicioConsultaAgenda('$id_cita_card', '$paciente->{id_paciente}')"
                               class="btn btn-sm rounded-pill text-white px-3.5 py-1.5 fw-semibold d-inline-flex align-items-center justify-content-center text-nowrap shadow-xs" 
                               style="background: var(--md-blue-deep, #0A2A66); font-size: 0.82rem; min-height: 36px;">
                                $btn_label <i class="bi bi-arrow-right-short ms-1 fs-5"></i>
                            </a>
                            $btn_cancel_html
                        </div>
                    </div>
                </div>
HTML
        }
    }
    my $d_none_empty = $hay_citas_pendientes ? "d-none" : "";
    print <<HTML;
                <div class="col-12 $d_none_empty" id="citasVaciasMsg">
                    <div class="card card-mobile-flush text-center p-4 p-md-5 border-0 shadow-sm rounded-4" style="background: #FFFFFF; border: 1px dashed #CBD5E1 !important;">
                        <div class="rounded-circle d-inline-flex align-items-center justify-content-center mx-auto mb-2" style="width: 48px; height: 48px; background: rgba(10, 42, 102, 0.06);">
                            <i class="bi bi-calendar-check fs-4" style="color: var(--md-blue-deep, #0A2A66);"></i>
                        </div>
                        <h6 class="fw-bold plus-jakarta mb-1" style="color: var(--md-blue-deep, #0A2A66); font-size: 0.95rem;">Sin Citas Pendientes de Atención</h6>
                        <p class="text-muted small mb-0" style="font-size: 0.78rem;">No hay citas programadas ni consultas en proceso para este paciente en el sistema.</p>
                    </div>
                </div>
            </div>

            <!-- Panel Inferior: Historial Cronológico de Consultas -->
            <h5 class="fw-black mb-4" style="color: var(--md-blue-deep);"><i class="bi bi-journal-medical me-2" style="color: var(--md-teal-clinical);"></i>Historial de Consultas</h5>
            <div class="timeline-diamond mb-5">
HTML
    if (@$consultas_ref) {
        foreach my $cons (@$consultas_ref) {
            my $diagnostico = $cons->{data}->{diagnostico_principal} || $cons->{data}->{diagnostico} || 'Sin diagnóstico registrado';
            my $motivo = $cons->{data}->{motivo} || 'Consulta general';
            # Truncar textos largos
            my $diag_trunc = length($diagnostico) > 80 ? substr($diagnostico, 0, 80) . '...' : $diagnostico;
            
            my $badge_cita = $cons->{id_cita}
                ? '<span class="exp-pill-badge exp-pill-cyan mb-2"><i class="bi bi-link-45deg"></i>Vinculado a Cita</span>'
                : '<span class="exp-pill-badge exp-pill-slate mb-2">Consulta Express</span>';
            my $data_con_cita = $cons->{id_cita} ? '1' : '0';
            
            my $meds_count = $cons->{meds_count} // 0;
            if (!$meds_count && $cons->{data}->{medicamentos} && ref($cons->{data}->{medicamentos}) eq 'ARRAY') {
                $meds_count = scalar @{$cons->{data}->{medicamentos}};
            }
            my $tiene_receta = $cons->{tiene_receta} // (($cons->{data}->{requiere_receta} && $cons->{data}->{requiere_receta} eq '1' && $meds_count > 0) ? 1 : 0);
            my $receta_html = ($meds_count > 0)
                ? "<div class='mt-3 pt-3 border-top'><span class='exp-pill-badge exp-pill-teal'><i class='bi bi-prescription2'></i>$meds_count F&aacute;rmaco(s) recetado(s)</span></div>"
                : "";
            my $ret_rec_hub = "..%2Fviews%2Frender_expediente_clinico.pl%3Fid%3D$paciente->{id_paciente}%23tab10";
            my $url_nota_c   = "consulta_detalles.pl?id_consulta=$cons->{id_consulta}&return_url=$ret_rec_hub";
            my $url_receta_c = $tiene_receta ? "../api/imprimir_receta_api.pl?id_consulta=$cons->{id_consulta}&return_url=$ret_rec_hub" : "";
            my $tiene_consentimiento = $cons->{tiene_consentimiento} // (($cons->{data}->{requiere_consentimiento} && $cons->{data}->{requiere_consentimiento} eq '1') ? 1 : 0);
            my $url_cons_c   = $tiene_consentimiento ? "../api/imprimir_consentimiento_api.pl?id_consulta=$cons->{id_consulta}&return_url=$ret_rec_hub" : "";

            my $btn_receta = $tiene_receta ? qq{<a href="$url_receta_c" class="exp-action-pill is-toggle" title="Receta Médica Digital COFEPRIS"><i class="bi bi-prescription2"></i><span>Receta</span></a>} : "";
            my $btn_consentimiento = $tiene_consentimiento ? qq{<a href="$url_cons_c" class="exp-action-pill is-view" title="Ver Consentimiento Informado"><i class="bi bi-file-earmark-text"></i><span>Consentimiento</span></a>} : "";

            my $nombre_medico = obtener_nombre_medico($cons->{id_medico});

            my $recibo_param_str = $cons->{folio_recibo} ? "id_consulta=$cons->{folio_recibo}&folio=$cons->{folio_recibo}&return_url=$ret_rec_hub" : "id_consulta=$cons->{id_consulta}&return_url=$ret_rec_hub";
            my $url_recibo_c = "../api/$recibo_script?$recibo_param_str";
            my $es_recibo_cons_pdf = ($recibo_script eq 'imprimir_recibo_caja_consultorio.pl') ? '1' : '0';

            my $mot_attr = $motivo;        $mot_attr =~ s/"/&quot;/g;
            my $med_attr = $nombre_medico; $med_attr =~ s/"/&quot;/g;
            my $dx_attr  = $diag_trunc;    $dx_attr  =~ s/"/&quot;/g;
            my $pac_mail_attr = $paciente->{email} // ''; $pac_mail_attr =~ s/"/&quot;/g;

            print <<HTML;
                <div class="timeline-item exp-consulta-item" data-con-cita="$data_con_cita" data-con-receta="$tiene_receta">
                    <div class="timeline-dot" style="border-color: var(--md-teal-clinical)"></div>
                    <div class="timeline-card card-medentia-aura p-3 p-md-4 border-0 shadow-sm" style="border-radius: 1.25rem;">
                        <div class="d-flex justify-content-between align-items-start mb-2 flex-column flex-md-row gap-3">
                            <div>
                                $badge_cita
                                <h5 class="fw-bold m-0" style="color: var(--md-blue-deep);">$motivo</h5>
                                <p class="text-muted small mt-2 mb-0"><strong>Dx:</strong> $diag_trunc</p>
                            </div>
                            <div class="text-start text-md-end w-100 w-md-auto">
                                <div class="fw-black" style="font-size: 1.1rem; color: var(--md-teal-clinical);">$cons->{fecha}</div>
                                <div class="small text-muted fw-bold">M&eacute;dico: $nombre_medico</div>
                                <div class="exp-action-group justify-content-start justify-content-md-end mt-2">
                                    <a href="$url_nota_c" class="exp-action-pill is-view" title="Ver Nota Médica SOAP"><i class="bi bi-file-earmark-medical-fill"></i><span>Nota M&eacute;dica</span></a>
                                    $btn_receta
                                    $btn_consentimiento
                                    <a href="$url_recibo_c" class="exp-action-pill is-edit" title="Ver Recibo de Pago"><i class="bi bi-receipt"></i><span>Recibo</span></a>
                                    <button type="button" class="exp-action-pill is-send"
                                            onclick="abrirModalEnviarConsulta(this)"
                                            data-id-consulta="$cons->{id_consulta}"
                                            data-id-paciente="$paciente->{id_paciente}"
                                            data-fecha="$cons->{fecha}"
                                            data-motivo="$mot_attr"
                                            data-medico="$med_attr"
                                            data-dx="$dx_attr"
                                            data-pac-email="$pac_mail_attr"
                                            data-url-nota="$url_nota_c"
                                            data-url-receta="$url_receta_c"
                                            data-url-consentimiento="$url_cons_c"
                                            data-url-recibo="@{[$es_recibo_cons_pdf eq '1' ? $url_recibo_c : '']}"
                                            title="Enviar resumen y PDFs adjuntos de esta consulta en un solo correo">
                                        <i class="bi bi-send-fill"></i><span>Enviar Consulta</span>
                                    </button>
                                </div>
                            </div>
                        </div>
                        $receta_html
                    </div>
                </div>
HTML
        }
    } else {
        print <<HTML;
                <div class="card-medentia-aura text-center p-5">
                    <i class="bi bi-folder2-open display-1 opacity-25 mb-3 d-block" style="color: var(--md-blue-deep);"></i>
                    <h4 class="fw-black" style="color: var(--md-blue-deep);">Sin Historial Cl&iacute;nico</h4>
                    <p class="mx-auto text-muted" style="max-width: 500px;">A&uacute;n no hay consultas médicas finalizadas para este paciente.</p>
                </div>
HTML
    }
    print <<HTML;
            </div>
        </section>

        <!-- 11: REPOSITORIO DE CONSENTIMIENTOS INFORMADOS Y DOCS LEGALES (NOM-004-SSA3) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab11">
            <div id="consRbacConfig" class="d-none"
                 data-can-create="$cons_can_create"
                 data-can-update="$cons_can_update"
                 data-can-delete="$cons_can_delete">
            </div>

            <!-- SHELL INTEGRADO BAJO TIER 1 (#mainPatientHeader.two-tier-attached) -->
            <div class="exp-mt-shell">
                <!-- TIER 2: SUBTÍTULO CONTEXTUAL + ACCIONES -->
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon">
                            <i class="bi bi-file-earmark-check-fill"></i>
                        </span>
                        <h3 class="exp-mt-subtitle">Expediente Legal &amp; Consentimientos</h3>
                        <span class="exp-mt-norm-badge">NOM-004-SSA3 / NOM-006-SSA3</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <button type="button" class="exp-btn-tier-secondary" onclick="cargarConsentimientosHub()" title="Actualizar repositorio de consentimientos">
                            <i class="bi bi-arrow-clockwise"></i>
                            <span>Actualizar</span>
                        </button>
                        $btn_emitir_cons_html
                    </div>
                </div>

                <!-- TIER 3: PÍLDORAS INTERACTIVAS DE FILTRO + BUSCADOR -->
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="consFiltroPills" aria-label="Filtros de consentimientos">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="todos" onclick="seleccionarFiltroCons('todos', this)">
                            <span>Total de documentos</span>
                            <span class="exp-mt-pill-count" id="kpi-cons-total">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="firmados" onclick="seleccionarFiltroCons('firmados', this)">
                            <span>Firmados por paciente</span>
                            <span class="exp-mt-pill-count" id="kpi-cons-firmados">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="procedimientos" onclick="seleccionarFiltroCons('procedimientos', this)">
                            <span>Procedimientos m&eacute;dicos</span>
                            <span class="exp-mt-pill-count" id="kpi-cons-procedimientos">0</span>
                        </button>
                    </div>

                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="consBuscadorLocal" placeholder="Buscar folio, procedimiento o m&eacute;dico..." aria-label="Buscar consentimiento">
                    </div>
                </div>
            </div>

            <!-- TARJETA DATATABLE HOMOLOGADA + BARRA DE EXPORTACIÓN -->
            <div class="card card-mobile-flush exp-mt-table-card mb-4">
                <div class="card-body p-2.5 p-md-3">
                    <div class="exp-mt-export-bar">
                        <div id="consExportSlot" class="d-flex justify-content-center justify-content-md-start"></div>
                        <div class="d-flex align-items-center gap-2 ms-auto">
                            <span class="exp-mt-norm-badge" id="lblConsResumenTabla">0 documentos visibles</span>
                        </div>
                    </div>

                    <div class="table-responsive">
                        <table class="table table-hover align-middle w-100 exp-mt-table-diamond" id="tablaConsentimientosHub">
                            <thead>
                                <tr>
                                    <th>FOLIO</th>
                                    <th>FECHA / HORA</th>
                                    <th>&Aacute;MBITO</th>
                                    <th>TIPO DOCUMENTO</th>
                                    <th>PROCEDIMIENTO</th>
                                    <th>M&Eacute;DICO RESPONSABLE</th>
                                    <th>SEM&Aacute;FORO USO</th>
                                    <th class="text-end">ACCIONES</th>
                                </tr>
                            </thead>
                            <tbody id="tbodyConsentimientosHub">
                                <tr>
                                    <td colspan="8" class="text-center py-4 text-muted">
                                        <div class="spinner-border spinner-border-sm text-primary me-2" role="status"></div>
                                        Cargando repositorio de consentimientos...
                                    </td>
                                </tr>
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </section>

        <!-- 13: ARCHIVOS & BÓVEDA CLÍNICA DEL PACIENTE (MULTI-TIER + OTROS ARCHIVOS <=10MB) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab13">
            <div id="archRbacConfig" class="d-none"
                 data-id-paciente="$d->{id_paciente}"
                 data-can-upload="$arch_can_upload"
                 data-can-delete="$arch_can_delete">
            </div>

            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-folder2-open"></i></span>
                        <h3 class="exp-mt-subtitle">Archivos &amp; B&oacute;veda Cl&iacute;nica</h3>
                        <span class="exp-mt-norm-badge">NOM-004 &middot; Proxy Seguro</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <button type="button" class="exp-btn-tier-secondary" onclick="cargarArchivosBovedaTab()" title="Actualizar índice de archivos">
                            <i class="bi bi-arrow-clockwise"></i><span>Actualizar</span>
                        </button>
                        $btn_subir_archivos_html
                    </div>
                </div>

                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="archFiltroPills" aria-label="Filtros por tipo de archivo">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="ALL" onclick="seleccionarFiltroArchivos('ALL', this)">
                            <span>Todos</span><span class="exp-mt-pill-count" id="cntArchALL">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="OTROS" onclick="seleccionarFiltroArchivos('OTROS', this)">
                            <span>Otros archivos</span><span class="exp-mt-pill-count" id="cntArchOTROS">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="PACS" onclick="seleccionarFiltroArchivos('PACS', this)">
                            <span>PACS</span><span class="exp-mt-pill-count" id="cntArchPACS">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="LAB" onclick="seleccionarFiltroArchivos('LAB', this)">
                            <span>Labs</span><span class="exp-mt-pill-count" id="cntArchLAB">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="RECETA" onclick="seleccionarFiltroArchivos('RECETA', this)">
                            <span>Recetas</span><span class="exp-mt-pill-count" id="cntArchRECETA">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="ODONTO" onclick="seleccionarFiltroArchivos('ODONTO', this)">
                            <span>Odonto</span><span class="exp-mt-pill-count" id="cntArchODONTO">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="LEGAL" onclick="seleccionarFiltroArchivos('LEGAL', this)">
                            <span>Legal</span><span class="exp-mt-pill-count" id="cntArchLEGAL">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="SOAP" onclick="seleccionarFiltroArchivos('SOAP', this)">
                            <span>SOAP</span><span class="exp-mt-pill-count" id="cntArchSOAP">0</span>
                        </button>
                    </div>

                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="archBuscadorLocal" placeholder="Buscar archivo, folio o categor&iacute;a..." aria-label="Buscar archivo del paciente">
                    </div>
                </div>
            </div>

            <div class="card card-mobile-flush exp-mt-table-card mb-4">
                <div class="card-body p-2.5 p-md-3">
                    <div class="exp-mt-export-bar">
                        <div id="archExportSlot" class="d-flex justify-content-center justify-content-md-start"></div>
                        <div class="d-flex align-items-center gap-2 ms-auto">
                            <span class="exp-mt-norm-badge" id="lblArchResumenTabla">0 archivos visibles</span>
                        </div>
                    </div>

                    <div class="table-responsive">
                        <table class="table table-hover align-middle w-100 exp-mt-table-diamond" id="tablaArchivosBoveda">
                            <thead>
                                <tr>
                                    <th>TIPO</th>
                                    <th>DOCUMENTO / T&Iacute;TULO</th>
                                    <th>FECHA</th>
                                    <th>RESPONSABLE / DETALLE</th>
                                    <th class="text-end">ACCIONES</th>
                                </tr>
                            </thead>
                            <tbody id="tbodyArchivosBoveda">
                                <tr>
                                    <td colspan="5" class="text-center py-4 text-muted">
                                        <div class="spinner-border spinner-border-sm text-primary me-2" role="status"></div>
                                        Cargando b&oacute;veda de archivos del paciente...
                                    </td>
                                </tr>
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </section>

        <!-- 12: HISTORIAL QUIRÚRGICO Y QUIRÓFANO (NOM-004-SSA3 / NOM-006-SSA3) -->
        <section class="sdm-tab-sec d-none" id="tab12">
            <div class="d-flex justify-content-between align-items-center mb-4 flex-wrap gap-3">
                <div>
                    <h3 class="fw-black m-0 text-navy d-flex align-items-center gap-2">
                        <i class="bi bi-heart-pulse-fill text-danger"></i>
                        Procedimientos Quirúrgicos & Quirófano
                    </h3>
                    <p class="text-muted small fw-bold mb-0">EXPEDIENTE DE CIRUGÍAS, NOTAS QUIRÚRGICAS NOM-004 Y PROTOCOLOS OMS</p>
                </div>
                <div class="d-flex gap-2 flex-wrap">
                    <button type="button" class="btn btn-sm btn-outline-secondary rounded-pill px-3 shadow-xs d-flex align-items-center" onclick="cargarCirugiasExpediente()">
                        <i class="bi bi-arrow-clockwise me-1.5"></i> Actualizar
                    </button>
                    <a href="quirofano_kanban.pl" class="btn btn-sm btn-primary rounded-pill px-3.5 shadow-sm fw-bold d-flex align-items-center">
                        <i class="bi bi-kanban me-1.5"></i> Tablero Quirófano Kanban
                    </a>
                </div>
            </div>

            <!-- KPIs Quirúrgicos del Paciente -->
            <div class="row g-3 mb-4">
                <div class="col-12 col-sm-4">
                    <div class="card border-0 shadow-xs rounded-4 p-3 bg-white h-100" style="border-left: 4px solid #0A2A66 !important;">
                        <span class="text-muted small fw-bold d-block mb-1">Total de Cirugías</span>
                        <h4 class="fw-bold mb-0 text-dark" id="kpi-qx-total">0</h4>
                    </div>
                </div>
                <div class="col-12 col-sm-4">
                    <div class="card border-0 shadow-xs rounded-4 p-3 bg-white h-100" style="border-left: 4px solid #10b981 !important;">
                        <span class="text-muted small fw-bold d-block mb-1">Cirugías Realizadas / Alta</span>
                        <h4 class="fw-bold mb-0 text-success" id="kpi-qx-concluidas">0</h4>
                    </div>
                </div>
                <div class="col-12 col-sm-4">
                    <div class="card border-0 shadow-xs rounded-4 p-3 bg-white h-100" style="border-left: 4px solid #f59e0b !important;">
                        <span class="text-muted small fw-bold d-block mb-1">En Programación / Activas</span>
                        <h4 class="fw-bold mb-0 text-warning" id="kpi-qx-activas">0</h4>
                    </div>
                </div>
            </div>

            <!-- Tabla de Historial Quirúrgico -->
            <div class="card border-0 shadow-sm rounded-4 bg-white p-3 p-md-4">
                <div class="table-responsive">
                    <table class="table table-hover align-middle w-100" id="tablaCirugiasExpediente">
                        <thead class="table-light">
                            <tr class="text-secondary small fw-bold">
                                <th>FOLIO QX</th>
                                <th>FECHA Y HORA</th>
                                <th>PROCEDIMIENTO QUIRÚRGICO</th>
                                <th>SALA</th>
                                <th>CIRUJANO TITULAR</th>
                                <th>ANESTESIÓLOGO</th>
                                <th>ESTADO</th>
                                <th class="text-end">ACCIONES</th>
                            </tr>
                        </thead>
                        <tbody id="tbodyCirugiasExpediente">
                            <tr>
                                <td colspan="8" class="text-center py-4 text-muted">
                                    <div class="spinner-border spinner-border-sm text-primary me-2" role="status"></div>
                                    Cargando historial quirúrgico...
                                </td>
                            </tr>
                        </tbody>
                    </table>
                </div>
            </div>
        </section>

        <!-- 7: RADIOGRAFÍAS / HUB DE ESTUDIOS -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab7">
            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-camera-video-fill"></i></span>
                        <h3 class="exp-mt-subtitle">Hub de Im&aacute;genes y Estudios PACS</h3>
                        <span class="exp-mt-norm-badge">DICOM / NOM-004</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <a href="render_visor_medico.pl?id=$paciente->{id_paciente}" target="_blank" class="exp-btn-tier-primary">
                            <i class="bi bi-display"></i><span>Lanzar Visor OSpulso</span>
                        </a>
                    </div>
                </div>
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="rxFiltroPills" aria-label="Filtros por modalidad PACS">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="todos" onclick="filtrarRxTab('todos', this)">
                            <span>Todos</span>
                            <span class="exp-mt-pill-count" id="cntRxTodos">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="XR" onclick="filtrarRxTab('XR', this)">
                            <span>XR</span>
                            <span class="exp-mt-pill-count" id="cntRxXR">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="CT" onclick="filtrarRxTab('CT', this)">
                            <span>CT</span>
                            <span class="exp-mt-pill-count" id="cntRxCT">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="MR" onclick="filtrarRxTab('MR', this)">
                            <span>MR</span>
                            <span class="exp-mt-pill-count" id="cntRxMR">0</span>
                        </button>
                    </div>
                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="rxBuscadorLocal" placeholder="Buscar estudio, fecha o modalidad..." aria-label="Buscar estudio PACS">
                    </div>
                </div>
            </div>

            <!-- Bento Grid para el Hub de Estudios -->
            <div class="row g-4">
                <!-- Historial Reciente de Estudios (Dinámico) -->
                <div class="col-lg-8">
                    <div class="card card-mobile-flush exp-mt-table-card h-100">
                        <div class="card-body p-2.5 p-md-3">
                            <div class="exp-mt-export-bar">
                                <div id="rxExportSlot" class="d-flex justify-content-center justify-content-md-start"></div>
                                <div class="d-flex align-items-center gap-2 ms-auto">
                                    <span class="exp-mt-norm-badge"><i class="bi bi-clock-history me-1"></i>Estudios PACS</span>
                                </div>
                            </div>
                            <div class="table-responsive">
                                <table class="table table-hover align-middle w-100 exp-mt-table-diamond" id="tablaEstudiosRX">
                                    <thead>
                                        <tr>
                                            <th>FECHA</th>
                                            <th>MODALIDAD</th>
                                            <th>DESCRIPCI&Oacute;N</th>
                                            <th class="text-end">ACCIONES</th>
                                        </tr>
                                    </thead>
                                    <tbody>
HTML
    my $ESTUDIOS_FILE_PATH = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'estudios.dat');
    my $todos_estudios = leer_tabla($ESTUDIOS_FILE_PATH, '\|');
    my @estudios_pac = grep { $_->[1] eq $d->{id_paciente} } @$todos_estudios;
    @estudios_pac = reverse @estudios_pac;
    
    if (@estudios_pac) {
        foreach my $est (@estudios_pac) {
            my $id_estudio = $est->[0];
            my $fecha = $est->[2];
            my $modalidad = $est->[3];
            my $desc = $est->[4];
            
            my $mod_badge = 'exp-pill-slate';
            if ($modalidad eq 'CT') { $mod_badge = 'exp-pill-navy'; }
            elsif ($modalidad eq 'XR') { $mod_badge = 'exp-pill-cyan'; }
            elsif ($modalidad eq 'MR') { $mod_badge = 'exp-pill-amber'; }
            
            my $safe_desc = $desc;
            $safe_desc =~ s/'/\\'/g;

            my $btn_rx_edit = $cons_can_update
                ? qq{<button type="button" class="exp-action-pill is-edit" onclick="editarEstudio($id_estudio, '$safe_desc')" title="Editar Descripción"><i class="bi bi-pencil"></i><span>Editar</span></button>}
                : '';
            my $btn_rx_del = $cons_can_delete
                ? qq{<button type="button" class="exp-action-pill is-delete" onclick="eliminarEstudio($id_estudio)" title="Eliminar Estudio"><i class="bi bi-trash3"></i><span>Eliminar</span></button>}
                : '';

            print <<HTML;
                                <tr>
                                    <td class="fw-semibold">$fecha</td>
                                    <td><span class="exp-pill-badge $mod_badge">$modalidad</span></td>
                                    <td class="exp-rx-desc fw-semibold">$desc</td>
                                    <td class="text-end">
                                        <div class="exp-action-group">
                                            <a href="render_visor_medico.pl?id=$d->{id_paciente}&estudio_id=$id_estudio" target="_blank" class="exp-action-pill is-view" title="Abrir Visor"><i class="bi bi-box-arrow-up-right"></i><span>Visor</span></a>
                                            $btn_rx_edit
                                            $btn_rx_del
                                        </div>
                                    </td>
                                </tr>
HTML
        }
    } else {
        # Dejamos el tbody vacio para que DataTables muestre su propio mensaje de "sin datos"
    }
    
    print <<HTML;
                                    </tbody>
                                </table>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- Axios para acciones de estudio -->
                <script src="https://cdn.jsdelivr.net/npm/axios/dist/axios.min.js"></script>
HTML

    print <<'JS';
                <script>
                    document.addEventListener('DOMContentLoaded', function() {
                        if (!document.getElementById('tablaEstudiosRX') || !window.jQuery || !$.fn.DataTable) return;
                        const tbl = $('#tablaEstudiosRX').DataTable({
                            deferRender: true,
                            language: { url: 'https://cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
                            pageLength: 10,
                            dom: 'Brt<"exp-dt-footer d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
                            columnDefs: [{ orderable: false, searchable: false, targets: 3 }],
                            buttons: {
                                dom: {
                                    container: { className: 'dt-buttons exp-export-toolbar' },
                                    button: { className: 'exp-btn-export' }
                                },
                                buttons: [
                                    { extend: 'copy', text: '<i class="bi bi-clipboard"></i><span class="d-none d-md-inline">Copiar</span>', titleAttr: 'Copiar', exportOptions: { columns: [0, 1, 2] } },
                                    { extend: 'excel', text: '<i class="bi bi-file-earmark-excel"></i><span class="d-none d-md-inline">Excel</span>', titleAttr: 'Excel', exportOptions: { columns: [0, 1, 2] } },
                                    { extend: 'pdf', text: '<i class="bi bi-file-earmark-pdf"></i><span class="d-none d-md-inline">PDF</span>', titleAttr: 'PDF', exportOptions: { columns: [0, 1, 2] } },
                                    { extend: 'print', text: '<i class="bi bi-printer"></i><span class="d-none d-md-inline">Imprimir</span>', titleAttr: 'Imprimir', exportOptions: { columns: [0, 1, 2] } }
                                ]
                            }
                        });
                        tbl.buttons().container().appendTo('#rxExportSlot');

                        const modCols = tbl.column(1).data().toArray().map(v => String(v || '').replace(/<[^>]*>/g, '').trim().toUpperCase());
                        const setR = (id, n) => { const el = document.getElementById(id); if (el) el.textContent = String(n); };
                        setR('cntRxTodos', modCols.length);
                        setR('cntRxXR', modCols.filter(x => x === 'XR').length);
                        setR('cntRxCT', modCols.filter(x => x === 'CT').length);
                        setR('cntRxMR', modCols.filter(x => x === 'MR').length);

                        const inpRx = document.getElementById('rxBuscadorLocal');
                        if (inpRx) {
                            inpRx.addEventListener('input', function() { tbl.search(this.value).draw(); });
                        }
                        window.filtrarRxTab = function(mod, btn) {
                            document.querySelectorAll('#rxFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
                            if (btn) btn.classList.add('active');
                            tbl.column(1).search(mod === 'todos' ? '' : ('^' + mod + '$'), true, false).draw();
                        };
                    });

                    function eliminarEstudio(id) {
                        Swal.fire({
                            title: '¿Eliminar Estudio?',
                            text: 'Esta acción no se puede deshacer.',
                            icon: 'warning',
                            showCancelButton: true,
                            confirmButtonColor: '#dc3545',
                            confirmButtonText: 'Sí, eliminar',
                            cancelButtonText: 'Cancelar'
                        }).then((result) => {
                            if (result.isConfirmed) {
                                axios.post('../api/delete_estudio_api.pl', new URLSearchParams({id_estudio: id}))
                                .then(res => {
                                    if(res.data.ok) {
                                        Swal.fire('Eliminado', 'El estudio ha sido borrado.', 'success').then(() => {
                                            let dt = $('#tablaEstudiosRX').DataTable();
                                            let row = $('button[onclick*="eliminarEstudio("]').filter(function() {
                                                return $(this).attr('onclick').indexOf(String(id)) !== -1;
                                            }).closest('tr');
                                            if (row.length) dt.row(row).remove().draw();
                                        });
                                    } else {
                                        Swal.fire('Error', res.data.msg, 'error');
                                    }
                                });
                            }
                        });
                    }

                    function editarEstudio(id, descActual) {
                        Swal.fire({
                            title: 'Editar Descripción',
                            input: 'text',
                            inputValue: descActual,
                            showCancelButton: true,
                            confirmButtonText: 'Guardar',
                            cancelButtonText: 'Cancelar',
                            inputValidator: (value) => {
                                if (!value) return 'La descripción no puede estar vacía';
                            }
                        }).then((result) => {
                            if (result.isConfirmed) {
                                axios.post('../api/update_estudio_api.pl', new URLSearchParams({
                                    id_estudio: id, 
                                    descripcion: result.value
                                }))
                                .then(res => {
                                    if(res.data.ok) {
                                        Swal.fire('Actualizado', 'La descripción ha sido cambiada.', 'success').then(() => {
                                            let td = $('button[onclick*="editarEstudio("]').filter(function() {
                                                return $(this).attr('onclick').indexOf(String(id)) !== -1;
                                            }).closest('tr').find('td.exp-rx-desc');
                                            if(td.length) td.text(result.value);
                                        });
                                    } else {
                                        Swal.fire('Error', res.data.msg, 'error');
                                    }
                                });
                            }
                        });
                    }
                </script>
JS

    print <<HTML;


                <!-- Resumen de Almacenamiento -->
                <div class="col-lg-4">
                    <div class="card-medentia-aura p-4 border-0 h-100">
                        <h6 class="fw-black mb-4 uppercase" style="color: var(--md-blue-deep); font-size: 0.8rem; letter-spacing: 1px;">Almacenamiento PACS</h6>
                        
                        <div class="d-flex align-items-center justify-content-between mb-2">
                            <h3 class="fw-black m-0" style="color: var(--md-blue-deep);">2.4 <span class="fs-6 text-muted">GB</span></h3>
                            <i class="bi bi-hdd-network fs-3" style="color: var(--md-teal-clinical);"></i>
                        </div>
                        <p class="small text-muted fw-bold mb-4">Espacio utilizado por el paciente</p>

                        <div class="progress mb-3" style="height: 8px; border-radius: 10px;">
                            <div class="progress-bar bg-primary" role="progressbar" style="width: 45%" aria-valuenow="45" aria-valuemin="0" aria-valuemax="100"></div>
                        </div>
                        
                        <ul class="list-group list-group-flush small">
                            <li class="list-group-item px-0 d-flex justify-content-between align-items-center border-0 py-1">
                                <span><i class="bi bi-circle-fill text-primary me-2" style="font-size: 0.5rem;"></i>Tomograf&iacute;as (CT)</span>
                                <span class="fw-bold text-dark">1.8 GB</span>
                            </li>
                            <li class="list-group-item px-0 d-flex justify-content-between align-items-center border-0 py-1">
                                <span><i class="bi bi-circle-fill text-info me-2" style="font-size: 0.5rem;"></i>Radiograf&iacute;as (XR)</span>
                                <span class="fw-bold text-dark">450 MB</span>
                            </li>
                            <li class="list-group-item px-0 d-flex justify-content-between align-items-center border-0 py-1">
                                <span><i class="bi bi-circle-fill text-secondary me-2" style="font-size: 0.5rem;"></i>Fotograf&iacute;as</span>
                                <span class="fw-bold text-dark">150 MB</span>
                            </li>
                        </ul>
                    </div>
                </div>
            </div>
        </section>

        <!-- 1: FINANZAS (MULTI-TIER HOMOLOGADO CON #tab11) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab1">
            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-wallet2"></i></span>
                        <h3 class="exp-mt-subtitle">Estado de Cuenta del Paciente</h3>
                        <span class="exp-mt-norm-badge is-danger" id="ecSaldoCard">Saldo: <span id="ecSaldo">\$0.00</span></span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <button type="button" class="exp-btn-tier-secondary" onclick="imprimirEstadoCuenta()" title="Imprimir Estado de Cuenta">
                            <i class="bi bi-printer"></i><span>Imprimir</span>
                        </button>
                        $btns_finanzas_html
                    </div>
                </div>
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="finFiltroPills" aria-label="Filtros de estado de cuenta">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="todos" onclick="filtrarFinanzasTab('todos', this)">
                            <span>Todos los Movimientos</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="cargos" onclick="filtrarFinanzasTab('cargos', this)">
                            <span>Cargos</span>
                            <span class="exp-mt-pill-count" id="ecCargos">\$0.00</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="abonos" onclick="filtrarFinanzasTab('abonos', this)">
                            <span>Abonos</span>
                            <span class="exp-mt-pill-count" id="ecAbonos">\$0.00</span>
                        </button>
                    </div>
                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="finBuscadorLocal" placeholder="Buscar folio, fecha o concepto..." aria-label="Buscar movimiento financiero">
                    </div>
                </div>
            </div>

            <div class="card card-mobile-flush exp-mt-table-card mb-4">
                <div class="card-body p-2.5 p-md-3">
                    <div class="exp-mt-export-bar">
                        <div class="exp-export-toolbar">
                            <button type="button" class="exp-btn-export" onclick="imprimirEstadoCuenta()" title="Imprimir movimientos">
                                <i class="bi bi-printer"></i><span class="d-none d-md-inline">Imprimir Estado</span>
                            </button>
                        </div>
                        <div class="d-flex align-items-center gap-2 ms-auto">
                            <span class="exp-mt-norm-badge is-navy">Movimientos de Cuenta</span>
                        </div>
                    </div>
                    <div class="table-responsive">
                        <table class="table table-hover align-middle w-100 exp-mt-table-diamond" id="tablaMovimientosExp">
                            <thead>
                                <tr>
                                    <th>FOLIO</th>
                                    <th>FECHA</th>
                                    <th>CONCEPTO</th>
                                    <th class="text-end">CARGO</th>
                                    <th class="text-end">ABONO</th>
                                </tr>
                            </thead>
                            <tbody id="tbEdoCuenta">
                                <tr><td colspan="5" class="text-center py-4 text-muted">Iniciando motor financiero...</td></tr>
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </section>

        <!-- 2: DASHBOARD CLÍNICO (RESUMEN CLÍNICO EJECUTIVO REFACTORIZADO) -->
        <section class="sdm-tab-sec exp-mt-sec" id="tab2">
            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-grid-1x2"></i></span>
                        <h3 class="exp-mt-subtitle">Resumen Cl&iacute;nico Ejecutivo</h3>
                        <span class="exp-mt-norm-badge">NOM-004-SSA3-2012</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <button type="button" class="exp-btn-tier-secondary" onclick="swTab('tab3')">
                            <i class="bi bi-person-vcard"></i><span>Ver Ficha</span>
                        </button>
                        <button type="button" class="exp-btn-tier-primary" onclick="swTab('tab10')">
                            <i class="bi bi-activity"></i><span>Ir a Consultas</span>
                        </button>
                    </div>
                </div>
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" aria-label="Indicadores globales del expediente">
                        <button type="button" class="exp-mt-filter-pill active" onclick="swTab('tab10')">
                            <i class="bi bi-journal-check"></i>
                            <span>Atenciones</span>
                            <span class="exp-mt-pill-count">$count_consultas</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" onclick="swTab('tab10')">
                            <i class="bi bi-calendar-check"></i>
                            <span>Adherencia</span>
                            <span class="exp-mt-pill-count">${pct_asistencia}%</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" onclick="swTab('tab3')">
                            <i class="bi bi-droplet-fill"></i>
                            <span>Sangre</span>
                            <span class="exp-mt-pill-count">@{[ $d->{tipo_sangre} || 'N/R' ]}</span>
                        </button>
                    </div>
                    <div class="d-flex align-items-center gap-2 flex-wrap">
                        <span class="exp-pill-badge @{[ $tiene_alergias ? 'exp-pill-rose' : 'exp-pill-emerald' ]}">
                            <i class="bi @{[ $tiene_alergias ? 'bi-exclamation-triangle-fill' : 'bi-shield-check' ]}"></i>
                            Alergias: $alergias_txt
                        </span>
                    </div>
                </div>
            </div>

            <!-- NIVEL 1: SIGNOS VITALES Y SOMATOMETRÍA (9 KPIS SINCRONIZADOS CON CONSULTA_DETALLES.PL) -->
            <div class="exp-resumen-card mb-3">
                <div class="exp-resumen-card-head">
                    <h4 class="exp-resumen-title">
                        <span class="exp-resumen-title-icon"><i class="bi bi-heart-pulse-fill"></i></span>
                        <span>Signos Vitales y Somatometr&iacute;a</span>
                    </h4>
                    <div class="d-flex align-items-center gap-2 flex-wrap">
                        $badge_fecha_signos
                        @{[ $id_cons_ult ne '' ? qq{<a href="consulta_detalles.pl?id_consulta=$id_cons_ult&return_url=..%2Fviews%2Frender_expediente_clinico.pl%3Fid%3D$d->{id_paciente}%23tab2" class="exp-action-pill is-view"><i class="bi bi-file-earmark-medical-fill"></i><span>Nota M&eacute;dica</span></a>} : '' ]}
                    </div>
                </div>

                <div class="exp-vitals-grid-9">
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-rose"><i class="bi bi-heart-pulse-fill"></i></span>
                        <div class="exp-vital-kpi-val @{[$ta_val eq '--' ? 'is-muted' : '']}">$ta_val</div>
                        <div class="exp-vital-kpi-lbl">T. Arterial (mmHg)</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-blue"><i class="bi bi-activity"></i></span>
                        <div class="exp-vital-kpi-val @{[$fc_val eq '--' ? 'is-muted' : '']}">$fc_val</div>
                        <div class="exp-vital-kpi-lbl">F. Card&iacute;aca (lpm)</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-cyan"><i class="bi bi-wind"></i></span>
                        <div class="exp-vital-kpi-val @{[$fr_val eq '--' ? 'is-muted' : '']}">$fr_val</div>
                        <div class="exp-vital-kpi-lbl">F. Resp (rpm)</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-amber"><i class="bi bi-thermometer-half"></i></span>
                        <div class="exp-vital-kpi-val @{[$temp_val eq '--' ? 'is-muted' : '']}">$temp_val</div>
                        <div class="exp-vital-kpi-lbl">Temperatura</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-emerald"><i class="bi bi-lungs-fill"></i></span>
                        <div class="exp-vital-kpi-val @{[$spo2_val eq '--' ? 'is-muted' : '']}">$spo2_val</div>
                        <div class="exp-vital-kpi-lbl">SpO2</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-violet"><i class="bi bi-droplet-fill"></i></span>
                        <div class="exp-vital-kpi-val @{[$glucosa_val eq '--' ? 'is-muted' : '']}">$glucosa_val</div>
                        <div class="exp-vital-kpi-lbl">Glucosa (mg/dL)</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-indigo"><i class="bi bi-speedometer2"></i></span>
                        <div class="exp-vital-kpi-val @{[$peso_disp eq '--' ? 'is-muted' : '']}">$peso_disp</div>
                        <div class="exp-vital-kpi-lbl">Peso</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-slate"><i class="bi bi-rulers"></i></span>
                        <div class="exp-vital-kpi-val @{[$talla_disp eq '--' ? 'is-muted' : '']}">$talla_disp</div>
                        <div class="exp-vital-kpi-lbl">Estatura</div>
                    </div>
                    <div class="exp-vital-kpi">
                        <span class="exp-vital-kpi-icon is-teal"><i class="bi bi-person-standing"></i></span>
                        <div class="exp-vital-kpi-val $imc_cls">$imc_val</div>
                        <div class="exp-vital-kpi-lbl">IMC (@{[$imc_val eq '--' ? 'Sin dato' : $imc_status]})</div>
                    </div>
                </div>
            </div>

            <!-- NIVEL 2: BALANCE VISUAL 6/6 SIN REDUNDANCIAS CON EL ENCABEZADO -->
            <div class="row g-3 align-items-stretch mb-4">
                <!-- Columna Izquierda: Contexto Clínico de la Última Consulta -->
                <div class="col-lg-6 d-flex">
                    <div class="exp-resumen-card w-100 d-flex flex-column">
                        <div class="exp-resumen-card-head">
                            <h4 class="exp-resumen-title">
                                <span class="exp-resumen-title-icon is-navy"><i class="bi bi-clipboard2-pulse-fill"></i></span>
                                <span>Contexto Cl&iacute;nico de &Uacute;ltima Consulta</span>
                            </h4>
                            @{[ $cie10_activo ne '' ? qq{<span class="exp-pill-badge exp-pill-navy"><i class="bi bi-tag-fill"></i>CIE-10: $cie10_activo</span>} : '' ]}
                        </div>

                        @{[ $tiene_alergias ? qq{
                        <div class="d-flex align-items-center gap-2 p-2.5 mb-2.5 rounded-3" style="background:#fff1f2;border:1px solid #fecdd3;color:#9f1239;font-size:0.8rem;">
                            <i class="bi bi-exclamation-octagon-fill fs-5 flex-shrink-0"></i>
                            <div><strong>Alerta de Alergia:</strong> $alergias_txt &middot; Verificar antes de prescribir.</div>
                        </div>
                        } : '' ]}

                        <div class="exp-resumen-kv-list flex-grow-1">
                            <div class="exp-resumen-kv-row">
                                <span class="exp-resumen-kv-label"><i class="bi bi-chat-square-text text-primary"></i>Motivo</span>
                                <span class="exp-resumen-kv-val">$motivo_ult</span>
                            </div>
                            <div class="exp-resumen-kv-row">
                                <span class="exp-resumen-kv-label"><i class="bi bi-person-badge text-info"></i>M&eacute;dico Tratante</span>
                                <span class="exp-resumen-kv-val">$medico_ult_nom</span>
                            </div>
                            <div class="exp-resumen-kv-row">
                                <span class="exp-resumen-kv-label"><i class="bi bi-virus text-danger"></i>Diagn&oacute;stico Principal</span>
                                <span class="exp-resumen-kv-val">$diag_activo</span>
                            </div>
                            @{[ $eva_ult ne '' ? qq{
                            <div class="exp-resumen-kv-row">
                                <span class="exp-resumen-kv-label"><i class="bi bi-thermometer-sun text-warning"></i>Escala EVA (Dolor)</span>
                                <span class="exp-resumen-kv-val">$eva_ult</span>
                            </div>
                            } : '' ]}
                            <div class="exp-resumen-kv-row">
                                <span class="exp-resumen-kv-label"><i class="bi bi-journal-medical text-success"></i>Plan / Indicaciones</span>
                                <span class="exp-resumen-kv-val">$plan_ult</span>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- Columna Derecha: Medicación Reciente, Agenda y Contacto -->
                <div class="col-lg-6 d-flex">
                    <div class="exp-resumen-card w-100 d-flex flex-column">
                        <div class="exp-resumen-card-head">
                            <h4 class="exp-resumen-title">
                                <span class="exp-resumen-title-icon is-indigo"><i class="bi bi-capsule-pill"></i></span>
                                <span>Tratamiento Reciente, Agenda y Contacto</span>
                            </h4>
                            <span class="exp-pill-badge exp-pill-slate"><i class="bi bi-calendar2-week"></i>$citas_atendidas / $count_c citas</span>
                        </div>

                        <div class="exp-resumen-kv-list">
                            <div class="exp-resumen-kv-row flex-column align-items-stretch gap-1">
                                <span class="exp-resumen-kv-label"><i class="bi bi-prescription2 text-success"></i>F&aacute;rmacos de &Uacute;ltima Consulta</span>
                                @{[ @$meds_ult_ref ? '<div class="exp-resumen-meds-list">' . join('', map { qq{<span class="exp-pill-badge exp-pill-teal"><i class="bi bi-capsule"></i>$_</span>} } @$meds_ult_ref) . '</div>' : '<span class="small text-muted">Sin medicaci&oacute;n prescrita en la &uacute;ltima atenci&oacute;n.</span>' ]}
                            </div>
                            <div class="exp-resumen-kv-row">
                                <span class="exp-resumen-kv-label"><i class="bi bi-calendar-event text-primary"></i>Pr&oacute;xima Cita</span>
                                <span class="exp-resumen-kv-val">$prox_cita_str</span>
                            </div>
                        </div>

                        <div class="exp-resumen-contact-grid mt-auto pt-2">
                            <div class="exp-resumen-contact-tile">
                                <i class="bi bi-telephone-fill"></i>
                                <div class="exp-resumen-contact-meta">
                                    <div class="exp-resumen-contact-lbl">Tel&eacute;fono</div>
                                    <div class="exp-resumen-contact-val" title="$d->{tel}">@{[ $d->{tel} || 'Sin registro' ]}</div>
                                </div>
                            </div>
                            <div class="exp-resumen-contact-tile">
                                <i class="bi bi-envelope-fill"></i>
                                <div class="exp-resumen-contact-meta">
                                    <div class="exp-resumen-contact-lbl">Correo</div>
                                    <div class="exp-resumen-contact-val" title="$d->{email}">@{[ $d->{email} || 'Sin registro' ]}</div>
                                </div>
                            </div>
                            <div class="exp-resumen-contact-tile">
                                <i class="bi bi-briefcase-fill"></i>
                                <div class="exp-resumen-contact-meta">
                                    <div class="exp-resumen-contact-lbl">Ocupaci&oacute;n</div>
                                    <div class="exp-resumen-contact-val" title="$d->{ocupacion}">@{[ $d->{ocupacion} || 'Sin registro' ]}</div>
                                </div>
                            </div>
                            <div class="exp-resumen-contact-tile">
                                <i class="bi bi-people-fill"></i>
                                <div class="exp-resumen-contact-meta">
                                    <div class="exp-resumen-contact-lbl">Estado Civil</div>
                                    <div class="exp-resumen-contact-val" title="$d->{e_civil}">@{[ $d->{e_civil} || 'Sin registro' ]}</div>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
        </section>

        <!-- 3: FICHA DE IDENTIFICACIÓN (SOLO LECTURA) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab3">
            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-person-vcard-fill"></i></span>
                        <h3 class="exp-mt-subtitle">Ficha de Identificaci&oacute;n</h3>
                        <span class="exp-mt-norm-badge">Expediente Maestro (Lectura)</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <button type="button" class="exp-btn-tier-secondary" onclick="swTab('tab2')">
                            <i class="bi bi-grid-1x2"></i><span>Resumen</span>
                        </button>
                        $btn_editar_ficha_html
                    </div>
                </div>
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="fichaFiltroPills" aria-label="Secciones de la ficha">
                        <button type="button" class="exp-mt-filter-pill active" onclick="filtrarSeccionesFicha('todas', this)">
                            <span>Todas las secciones</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" onclick="filtrarSeccionesFicha('identidad', this)">
                            <span>Identidad y Cl&iacute;nicos</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" onclick="filtrarSeccionesFicha('domicilio', this)">
                            <span>Domicilio</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" onclick="filtrarSeccionesFicha('antecedentes', this)">
                            <span>Antecedentes</span>
                        </button>
                    </div>
                    <span class="exp-pill-badge exp-pill-navy"><i class="bi bi-person-check"></i>$edad a&ntilde;os &bull; $sexo</span>
                </div>
            </div>

            <div class="row g-4" data-ficha-sec="identidad">
                <div class="col-lg-8">
                    <div class="card-medentia-aura p-5 h-100">
                        <h5 class="fw-black mb-4" style="color: var(--md-blue-deep);"><i class="bi bi-person-lines-fill me-2" style="color: var(--md-teal-clinical);"></i>Informaci&oacute;n de Identidad</h5>
                        <div class="row g-3">
                            <div class="col-md-12"><div class="form-floating diamond-input-armor"><input class="form-control" value="$paciente->{nombre}" readonly disabled><label>Nombre Completo</label></div></div>
                            <div class="col-md-6"><div class="form-floating diamond-input-armor"><input class="form-control" value="$paciente->{rfc}" readonly disabled><label>RFC</label></div></div>
                            <div class="col-md-6"><div class="form-floating diamond-input-armor"><input class="form-control" value="$paciente->{curp}" readonly disabled><label>CURP</label></div></div>
                            <div class="col-md-6"><div class="form-floating diamond-input-armor"><input class="form-control" value="$paciente->{email}" readonly disabled><label>Correo Electr&oacute;nico</label></div></div>
                            <div class="col-md-6"><div class="form-floating diamond-input-armor"><input class="form-control" value="$paciente->{tel}" readonly disabled><label>Tel&eacute;fono de Contacto</label></div></div>
                            <div class="col-md-4">
                                <div class="form-floating diamond-input-armor">
                                    <input class="form-control" value="$paciente->{sexo}" readonly disabled>
                                    <label>G&eacute;nero</label>
                                </div>
                            </div>
                            <div class="col-md-4">
                                <div class="form-floating diamond-input-armor">
                                    <input class="form-control" value="$paciente->{f_nac}" readonly disabled>
                                    <label>Fecha de Nacimiento @{[ $edad ne '' ? "<span class='badge " . ($edad < 18 ? "bg-success-subtle text-success border border-success-subtle" : "bg-primary text-white") . " ms-1'>$edad a&ntilde;os" . ($edad < 18 ? " (Menor de edad)" : "") . "</span>" : "" ]}</label>
                                </div>
                            </div>
                            <div class="col-md-4"><div class="form-floating diamond-input-armor"><input class="form-control" value="$paciente->{nacionalidad}" readonly disabled><label>Nacionalidad</label></div></div>
                            @{[ ($edad ne '' && $edad < 18) || $paciente->{tutor} ? qq{
                                <div class="col-md-12 mt-3">
                                    <div class="form-floating diamond-input-armor">
                                        <input type="text" class="form-control fw-bold border-success-subtle" value="$paciente->{tutor}" readonly disabled>
                                        <label class="text-success fw-bold"><i class="bi bi-shield-person-fill me-1" style="color: var(--md-teal-clinical);"></i>Responsable / Tutor Legal *</label>
                                    </div>
                                </div>
                            } : '' ]}
                        </div>
                    </div>
                </div>
                <div class="col-lg-4">
                    <div class="card-medentia-aura p-5 h-100">
                        <h5 class="fw-black mb-4" style="color: var(--md-blue-deep);"><i class="bi bi-heart-pulse-fill me-2" style="color: var(--md-teal-clinical);"></i>Datos Cl&iacute;nicos</h5>
                        <div class="mb-4 diamond-input-armor">
                            <label class="small fw-bold text-muted mb-2 ps-1">Grupo Sangu&iacute;neo</label>
                            <input class="form-control py-3 fw-bold" value="$paciente->{tipo_sangre}" readonly disabled>
                        </div>
                        <div class="mb-4 diamond-input-armor">
                            <label class="small fw-bold text-muted mb-2 ps-1">Estado Civil</label>
                            <input class="form-control py-3 fw-bold" value="$paciente->{e_civil}" readonly disabled>
                        </div>
                        <div class="mb-4 diamond-input-armor">
                            <label class="small fw-bold text-muted mb-2 ps-1">Ocupaci&oacute;n</label>
                            <div class="input-group">
                                <span class="input-group-text border-0 bg-transparent ps-3"><i class="bi bi-briefcase" style="color: var(--md-teal-clinical);"></i></span>
                                <input class="form-control py-3 fw-bold" value="$paciente->{ocupacion}" readonly disabled>
                            </div>
                        </div>
                    </div>
                </div>
            </div>

            <!-- CARD DOMICILIO (SOLO LECTURA) -->
            @{[ do {
                my $ant = $paciente->{antecedentes} // {};
                my $dom = $paciente->{domicilio} || $ant->{domicilio} || {};
                my $cp = $dom->{cp} || 'No registrado';
                my $ent = $dom->{entidad} || 'No registrada';
                my $mun = $dom->{municipio} || 'No registrado';
                my $col = $dom->{colonia} || 'No registrada';
                my $calle = $dom->{calle} || 'No registrada';
                my $n_ext = $dom->{num_ext} || '--';
                my $n_int = $dom->{num_int} ? " Int. $dom->{num_int}" : '';

                qq{
                    <div class="card-medentia-aura p-5 border-0 shadow-sm mt-4 mb-4" data-ficha-sec="domicilio" style="border-radius: 1.5rem; background: #ffffff;">
                        <div class="d-flex justify-content-between align-items-center mb-4 flex-wrap gap-2">
                            <h5 class="fw-black m-0" style="color: var(--md-blue-deep);"><i class="bi bi-geo-alt-fill me-2" style="color: var(--md-teal-clinical);"></i>Domicilio</h5>
                            <span class="badge bg-light text-muted border px-3 py-1 rounded-pill small fw-bold"><i class="bi bi-patch-check-fill text-info me-1"></i>Cat&aacute;logo Oficial SEPOMEX / INEGI</span>
                        </div>
                        <div class="row g-3">
                            <div class="col-md-3"><div class="form-floating diamond-input-armor"><input class="form-control" value="$cp" readonly disabled><label>C&oacute;digo Postal (CP)</label></div></div>
                            <div class="col-md-4"><div class="form-floating diamond-input-armor"><input class="form-control" value="$ent" readonly disabled><label>Entidad Federativa</label></div></div>
                            <div class="col-md-5"><div class="form-floating diamond-input-armor"><input class="form-control" value="$mun" readonly disabled><label>Municipio / Alcald&iacute;a</label></div></div>
                            <div class="col-md-5"><div class="form-floating diamond-input-armor"><input class="form-control" value="$col" readonly disabled><label>Colonia / Asentamiento</label></div></div>
                            <div class="col-md-7"><div class="form-floating diamond-input-armor"><input class="form-control" value="$calle" readonly disabled><label>Calle / Avenida</label></div></div>
                            <div class="col-md-6"><div class="form-floating diamond-input-armor"><input class="form-control" value="$n_ext" readonly disabled><label>N&uacute;mero Exterior</label></div></div>
                            <div class="col-md-6"><div class="form-floating diamond-input-armor"><input class="form-control" value="$n_int" readonly disabled><label>N&uacute;mero Interior</label></div></div>
                        </div>
                    </div>
                };
            } ]}

            <!-- M&Oacute;DULO COMPLETO DE ANTECEDENTES DEL EXPEDIENTE (SOLO RESUMEN ESTRUCTURADO) -->
            @{[ do {
                my $ant = $paciente->{antecedentes} // {};
                my $hf  = $ant->{heredofamiliares} // {};
                my $pp  = $ant->{personales_patologicos} // {};
                my $pnp = $ant->{personales_no_patologicos} // {};

                my $fmt_badge = sub {
                    my ($label, $val, $spec) = @_;
                    my $is_si = ($val && $val =~ /S[ií]/i);
                    my $badge_cls = $is_si ? 'bg-danger-subtle text-danger border border-danger-subtle' : 'bg-light text-muted border';
                    my $icon = $is_si ? '<i class="bi bi-exclamation-triangle-fill me-1"></i>' : '<i class="bi bi-check-circle me-1"></i>';
                    my $txt = "$icon<strong>$label:</strong> " . ($val || 'No');
                    if ($is_si && $spec) {
                        $txt .= " <em>($spec)</em>";
                    }
                    return qq{<span class="badge $badge_cls p-2 fw-medium text-wrap text-start me-1 mb-1">$txt</span>};
                };

                my $hf_html = '';
                $hf_html .= $fmt_badge->("Hipertensión", $hf->{hipertension});
                $hf_html .= $fmt_badge->("Diabetes", $hf->{diabetes});
                $hf_html .= $fmt_badge->("Cardiopatías", $hf->{cardiopatias});
                $hf_html .= $fmt_badge->("Cáncer", $hf->{cancer}, $hf->{cancer_tipo});
                $hf_html .= $fmt_badge->("Hereditarias", $hf->{enfermedades}, $hf->{enfermedades_especificar});
                $hf_html .= $fmt_badge->("Alergias Fam.", $hf->{alergias}, $hf->{alergias_especificar});

                my $pp_html = '';
                $pp_html .= $fmt_badge->("Crónicas", $pp->{cronicas}, $pp->{cronicas_especificar});
                $pp_html .= $fmt_badge->("Cirugías", $pp->{cirugias}, $pp->{cirugias_especificar});
                $pp_html .= $fmt_badge->("Hospitalizaciones", $pp->{hospitalizaciones}, $pp->{hospitalizaciones_especificar});
                $pp_html .= $fmt_badge->("Alergias", $pp->{alergias}, $pp->{alergias_especificar});
                $pp_html .= $fmt_badge->("Tratamientos", $pp->{tratamientos}, $pp->{tratamientos_especificar});

                my $pnp_html = '';
                $pnp_html .= $fmt_badge->("Tabaquismo", $pnp->{tabaquismo}, $pnp->{tabaquismo_cantidad} ? "$pnp->{tabaquismo_cantidad} cig/día" : '');
                $pnp_html .= $fmt_badge->("Alcoholismo", $pnp->{alcohol}, $pnp->{alcohol_frecuencia});
                $pnp_html .= $fmt_badge->("Drogas", $pnp->{drogas}, $pnp->{drogas_tipo});
                $pnp_html .= $fmt_badge->("Act. Física", $pnp->{actividad_fisica}, $pnp->{actividad_fisica_tipo});
                my $alim_txt = $pnp->{alimentacion} || 'Balanceada';
                if ($alim_txt eq 'Otro' && $pnp->{alimentacion_otro}) {
                    $alim_txt .= " ($pnp->{alimentacion_otro})";
                }
                $pnp_html .= qq{<span class="badge bg-light text-dark border p-2 fw-medium me-1 mb-1"><i class="bi bi-egg-fried me-1 text-info"></i><strong>Alimentación:</strong> $alim_txt</span>};

                qq{
                    <div class="card-medentia-aura p-5 border-0 shadow-sm mt-4" data-ficha-sec="antecedentes" style="border-radius: 1.5rem; background: #ffffff;">
                        <h5 class="fw-black mb-4" style="color: var(--md-blue-deep);"><i class="bi bi-journal-medical me-2" style="color: var(--md-teal-clinical);"></i>Antecedentes</h5>
                        <div class="row g-3">
                            <div class="col-md-4">
                                <div class="p-3 bg-white rounded-3 border h-100 shadow-sm">
                                    <div class="fw-bold small mb-2 border-bottom pb-1" style="color: var(--md-blue-deep);"><i class="bi bi-people-fill me-1" style="color: var(--md-teal-clinical);"></i>Heredofamiliares</div>
                                    <div class="d-flex flex-wrap">$hf_html</div>
                                </div>
                            </div>
                            <div class="col-md-4">
                                <div class="p-3 bg-white rounded-3 border h-100 shadow-sm">
                                    <div class="fw-bold small mb-2 border-bottom pb-1" style="color: var(--md-blue-deep);"><i class="bi bi-file-earmark-medical-fill me-1" style="color: var(--md-teal-clinical);"></i>Personales Patol&oacute;gicos</div>
                                    <div class="d-flex flex-wrap">$pp_html</div>
                                </div>
                            </div>
                            <div class="col-md-4">
                                <div class="p-3 bg-white rounded-3 border h-100 shadow-sm">
                                    <div class="fw-bold small mb-2 border-bottom pb-1" style="color: var(--md-blue-deep);"><i class="bi bi-heart-pulse me-1" style="color: var(--md-teal-clinical);"></i>Personales No Patol&oacute;gicos</div>
                                    <div class="d-flex flex-wrap">$pnp_html</div>
                                </div>
                            </div>
                        </div>
                    </div>
                };
            } ]}
        </section>

        <!-- 8: FHIR (INTEROPERABILIDAD) -->
        <section class="sdm-tab-sec d-none" id="tab8">
            <div class="d-flex justify-content-between align-items-center mb-5">
                <div>
                    <h3 class="fw-black m-0" style="color: var(--md-blue-deep);">Nodo HL7-FHIR R4</h3>
                    <p class="text-muted small fw-bold">EST&Aacute;NDAR INTERNACIONAL DE SALUD</p>
                </div>
                <button class="btn btn-medentia rounded-pill px-4 shadow-sm" onclick="exportFHIR()">
                    <i class="bi bi-filetype-json me-2" style="color: var(--md-cyan-ia);"></i>Exportar Recurso JSON
                </button>
            </div>

            <div class="row g-4">
                <div class="col-lg-6">
                    <div class="card-medentia-aura p-4 border-0 h-100">
                        <h6 class="fw-black mb-3" style="color: var(--md-teal-clinical);">Recurso: Patient</h6>
                        <pre class="bg-light p-3 rounded-4 small" style="color: #0369a1; font-family: 'Courier New';">
{
  "resourceType": "Patient",
  "id": "$paciente->{id_paciente}",
  "active": true,
  "name": [{ "text": "$paciente->{nombre}" }],
  "gender": "@{[lc $paciente->{sexo}]}",
  "birthDate": "$paciente->{f_nac}",
  "telecom": [{ "system": "phone", "value": "$paciente->{tel}" }]
}</pre>
                    </div>
                </div>
                <div class="col-lg-6">
                    <div class="card-medentia-aura p-4 border-0 h-100">
                        <h6 class="fw-black mb-3" style="color: var(--md-teal-clinical);">Endpoints Activos</h6>
                        <div class="list-group list-group-flush small">
                            <div class="list-group-item d-flex justify-content-between align-items-center px-0">
                                <span>SMART on FHIR API</span>
                                <span class="badge bg-success-subtle text-success">ONLINE</span>
                            </div>
                            <div class="list-group-item d-flex justify-content-between align-items-center px-0">
                                <span>HL7 V2 Gateway</span>
                                <span class="badge bg-success-subtle text-success">ONLINE</span>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
        </section>

        <!-- 9: HL7 GATEWAY -->
        <section class="sdm-tab-sec d-none" id="tab9">
            <h3 class="fw-black mb-5" style="color: var(--md-blue-deep);">Monitor de Mensajería HL7 v2.5</h3>
            <div class="card-medentia-aura p-4 border-0" style="background: var(--md-blue-deep); color: white; font-family: 'Courier New'; font-size: 0.85rem; line-height: 1.6;">
                <div class="mb-3">
                    <span class="text-success fw-bold">[SENT]</span> MSH|^~\\&|SDM|CENTRO_DENTAL|LAB|HOSPITAL|202604261945||ADT^A01|101|P|2.5
                </div>
                <div class="mb-3">
                    <span class="text-success fw-bold">[SENT]</span> PID|1||$paciente->{id_paciente}||$paciente->{nombre}||19850520|M|||AV REFORMA 100^^CDMX
                </div>
                <div class="mb-3 text-info">
                    <span class="fw-bold">[ACK]</span> MSA|AA|101|Message received successfully
                </div>
            </div>
            <div class="mt-4 p-4 card-medentia-aura border-0">
                <h6 class="fw-bold"><i class="bi bi-broadcast me-2" style="color: var(--md-teal-clinical);"></i>Conectividad Activa</h6>
                <p class="small text-muted mb-0">El sistema est&aacute; escuchando peticiones en el puerto 5001 para la recepci&oacute;n de resultados de laboratorio e im&aacute;genes DICOM.</p>
            </div>
        </section>

        <!-- 5: MENSAJES (COMUNICACIONES / INBOX MULTI-TIER) -->
        <section class="sdm-tab-sec exp-mt-sec d-none" id="tab5">
            <div class="exp-mt-shell">
                <div class="exp-mt-tier2">
                    <div class="exp-mt-subtitle-wrap">
                        <span class="exp-mt-subtitle-icon"><i class="bi bi-inbox-fill"></i></span>
                        <h3 class="exp-mt-subtitle">Comunicaciones Enviadas (Inbox)</h3>
                        <span class="exp-mt-norm-badge">$count_m mensajes</span>
                    </div>
                    <div class="exp-mt-tier2-actions">
                        <button type="button" class="exp-btn-tier-secondary" onclick="swTab('tab2')">
                            <i class="bi bi-grid-1x2"></i><span>Resumen</span>
                        </button>
                    </div>
                </div>
                <div class="exp-mt-tier3">
                    <div class="exp-mt-pills" role="group" id="inboxFiltroPills" aria-label="Filtros de inbox">
                        <button type="button" class="exp-mt-filter-pill active" data-filtro="todos" onclick="filtrarInboxTab('todos', this)">
                            <span>Todos</span>
                            <span class="exp-mt-pill-count" id="cntInboxTodos">$count_m</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="adjunto" onclick="filtrarInboxTab('adjunto', this)">
                            <span>Con Adjunto</span>
                            <span class="exp-mt-pill-count" id="cntInboxAdj">0</span>
                        </button>
                        <button type="button" class="exp-mt-filter-pill" data-filtro="sin_adjunto" onclick="filtrarInboxTab('sin_adjunto', this)">
                            <span>Solo Texto</span>
                            <span class="exp-mt-pill-count" id="cntInboxTexto">0</span>
                        </button>
                    </div>
                    <div class="exp-mt-search-pill">
                        <i class="bi bi-search"></i>
                        <input type="search" id="inboxBuscadorLocal" placeholder="Buscar asunto, categor&iacute;a o mensaje..." aria-label="Buscar en inbox">
                    </div>
                </div>
            </div>

            <div class="row g-3" id="inboxListaContenedor">
HTML
    if (@$correos_ref) {
        foreach my $corr (@$correos_ref) {
            my $id_msg = $corr->{id_correo} // '';
            my $cat    = $corr->{categoria} || 'General';
            my $adj    = $corr->{adjunto}   || 'Ninguno';
            my $fecha_m = $corr->{fecha}    || '';
            my $has_adj = ($adj ne '' && $adj !~ /^Ninguno$/i) ? '1' : '0';

            my $esc_attr_local = sub {
                my ($v) = @_;
                $v //= '';
                $v =~ s/&/&amp;/g;
                $v =~ s/"/&quot;/g;
                $v =~ s/</&lt;/g;
                $v =~ s/>/&gt;/g;
                return $v;
            };
            my $id_attr     = $esc_attr_local->($id_msg);
            my $asunto_attr = $esc_attr_local->($corr->{asunto});
            my $fecha_attr  = $esc_attr_local->($fecha_m);
            my $cuerpo_attr = $esc_attr_local->($corr->{cuerpo});
            my $cat_attr    = $esc_attr_local->($cat);
            my $adj_attr    = $esc_attr_local->($adj);
            my $badge_adj   = ($has_adj eq '1')
                ? qq{<span class="exp-pill-badge exp-pill-teal"><i class="bi bi-paperclip"></i>Adjunto</span>}
                : '';

            print qq{
                <div class="col-12 exp-inbox-item" data-has-adjunto="$has_adj" data-msg-id="$id_attr" data-msg-asunto="$asunto_attr" data-msg-fecha="$fecha_attr" data-msg-cuerpo="$cuerpo_attr" data-msg-cat="$cat_attr" data-msg-adj="$adj_attr">
                    <div class="card card-mobile-flush exp-mt-table-card p-3 d-flex flex-column flex-md-row gap-3 align-items-start align-items-md-center">
                        <div class="exp-mt-subtitle-icon"><i class="bi bi-envelope-check-fill"></i></div>
                        <div class="flex-grow-1 overflow-hidden w-100">
                            <div class="d-flex align-items-center justify-content-between gap-2 flex-wrap mb-1">
                                <span class="exp-proc-title text-truncate">$corr->{asunto}</span>
                                <span class="exp-pill-badge exp-pill-slate"><i class="bi bi-calendar3"></i>$fecha_m</span>
                            </div>
                            <div class="d-flex align-items-center gap-2 flex-wrap">
                                <span class="exp-pill-badge exp-pill-navy">$cat</span>
                                $badge_adj
                                <span class="exp-proc-sub">$corr->{cuerpo}</span>
                            </div>
                        </div>
                        <div class="exp-action-group ms-md-auto">
                            <button type="button" class="exp-action-pill is-view" onclick="abrirMensajeDesdeCard(this)">
                                <i class="bi bi-eye-fill"></i><span>Ver detalle</span>
                            </button>
                        </div>
                    </div>
                </div>
            };
        }
    } else {
        print qq{<div class="col-12"><div class="card card-mobile-flush exp-mt-table-card text-center py-4 text-muted"><i class="bi bi-chat-left-dots fs-1 opacity-50 d-block mb-2"></i><div class="fw-semibold text-dark">Sin comunicaciones registradas</div><div class="small">No hay mensajes enviados en la bit&aacute;cora del paciente.</div></div></div>};
    }
    print <<HTML;
            </div>
        </section>
HTML
    utils::sub_sidebar::render_sidebar_footer();

print <<HTML;
<div id="expJsConfig" class="d-none" data-id-paciente="$d->{id_paciente}" data-id-medico="$id_medico_actual"></div>
<script src="https://cdn.jsdelivr.net/npm/sweetalert2\@11"></script>
<script src="../js/estado_cuenta_spa.js?v=$^T"></script>
<script src="../js/odontograma.js?v=$^T"></script>
<script src="../js/odontograma_spa.js?v=$^T"></script>
<script src="../js/dictado_voz.js?v=$^T"></script>
HTML

print <<'JS';
<script>
    function _getExpJsCfg() {
        const el = document.getElementById('expJsConfig');
        return {
            idPaciente: el ? (el.dataset.idPaciente || '') : '',
            idMedico:   el ? (el.dataset.idMedico || '') : ''
        };
    }

    document.addEventListener('DOMContentLoaded', () => {
        const c = _getExpJsCfg();
        initModuloFinanciero(c.idPaciente, 'bento', c.idMedico);
    });
    function notificarInicioConsultaAgenda(idCita, idPaciente) {
        try {
            if (typeof BroadcastChannel !== 'undefined') {
                const ch = new BroadcastChannel('ospulso_agenda_sync');
                ch.postMessage({ action: 'iniciar_consulta', id_cita: idCita, id_paciente: idPaciente, timestamp: Date.now() });
            }
            localStorage.setItem('ospulso_agenda_sync_ping', Date.now().toString());
        } catch(e) {
            console.warn("[Agenda Live Sync] No se pudo emitir broadcast:", e);
        }
    }

    function intentarConsultaExpress(ev) {
        const cfg = _getExpJsCfg();
        const cont = document.getElementById('contenedorCitasPendientes');
        const activas = cont ? Array.from(cont.querySelectorAll('[data-consulta-activa="1"]')) : [];
        const activaMismoMedico = activas.find(el => {
            const medCard = (el.dataset.idMedico || '').trim();
            return !cfg.idMedico || !medCard || medCard === cfg.idMedico;
        }) || null;

        if (activaMismoMedico) {
            if (ev && ev.preventDefault) ev.preventDefault();
            const idCitaAct = activaMismoMedico.dataset.idCita || '';
            const fechaAct  = activaMismoMedico.dataset.fecha || '';
            const horaAct   = activaMismoMedico.dataset.hora || '';
            const motivoAct = activaMismoMedico.dataset.motivo || 'Consulta en curso';
            const esc = s => String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');

            if (typeof Swal !== 'undefined') {
                Swal.fire({
                    icon: 'warning',
                    title: 'Consulta Activa en Proceso',
                    html: `Ya existe una consulta en proceso para este paciente (<strong>${esc(fechaAct)} ${esc(horaAct)}</strong> &mdash; ${esc(motivoAct)}).<br><br>No pueden coexistir 2 consultas simult&aacute;neas para el mismo m&eacute;dico y paciente. Debes <strong>concluir la consulta activa</strong> o <strong>cancelarla primero</strong> con el bot&oacute;n de bote de basura <i class="bi bi-trash3-fill text-danger"></i> en el <strong>Hub de Consultas &amp; Trazabilidad</strong>.`,
                    showDenyButton: true,
                    showCancelButton: true,
                    confirmButtonText: '<i class="bi bi-arrow-right-circle me-1"></i> Continuar Consulta Activa',
                    denyButtonText: '<i class="bi bi-trash3-fill me-1"></i> Ubicar Bote en el Hub',
                    cancelButtonText: 'Cerrar',
                    confirmButtonColor: '#0A2A66',
                    denyButtonColor: '#dc3545'
                }).then((res) => {
                    if (res.isConfirmed && idCitaAct) {
                        notificarInicioConsultaAgenda(idCitaAct, cfg.idPaciente);
                        window.location.href = 'render_consultas_privado.pl?id=' + encodeURIComponent(cfg.idPaciente) + '&id_cita=' + encodeURIComponent(idCitaAct);
                    } else if (res.isDenied) {
                        if (typeof swTab === 'function') swTab('tab10');
                        activaMismoMedico.scrollIntoView({ behavior: 'smooth', block: 'center' });
                        const trashBtn = activaMismoMedico.querySelector('.bi-trash3-fill') ? activaMismoMedico.querySelector('.bi-trash3-fill').closest('button') : null;
                        const targetCard = activaMismoMedico.querySelector('.card') || activaMismoMedico;
                        targetCard.style.boxShadow = '0 0 0 4px rgba(220, 53, 69, 0.35)';
                        if (trashBtn) trashBtn.focus();
                        setTimeout(() => { targetCard.style.boxShadow = ''; }, 3000);
                    }
                });
            }
            return false;
        }

        notificarInicioConsultaAgenda('', cfg.idPaciente);
        return true;
    }

    async function confirmarCancelarConsultaActiva(idCita, idPaciente, btnEl) {
        if (typeof Swal === 'undefined') return;

        const res = await Swal.fire({
            title: '¿Cancelar Consulta Activa?',
            html: `Esta acción marcará la cita como <strong>Cancelada</strong>, eliminará el borrador temporal y purgará los documentos que se hayan vinculado o creado durante la atención.<br><br><span class="text-danger small"><i class="bi bi-exclamation-triangle me-1"></i>Esta acción es irreversible y actualizará la agenda en tiempo real.</span>`,
            icon: 'warning',
            showCancelButton: true,
            confirmButtonColor: '#dc3545',
            cancelButtonColor: '#64748b',
            confirmButtonText: '<i class="bi bi-trash3-fill me-1"></i> Sí, Cancelar Consulta',
            cancelButtonText: 'Regresar',
            reverseButtons: true
        });

        if (!res.isConfirmed) return;

        Swal.fire({
            title: 'Cancelando consulta...',
            text: 'Purgando borrador y sincronizando agenda en tiempo real',
            allowOutsideClick: false,
            didOpen: () => { Swal.showLoading(); }
        });

        try {
            const params = new URLSearchParams();
            params.append('id_cita', idCita);
            params.append('id_paciente', idPaciente);

            const resp = await fetch('../api/cancelar_consulta_activa.pl', {
                method: 'POST',
                headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                body: params.toString()
            });
            const json = await resp.json();

            if (json.ok) {
                // 1. Emitir sincronización en tiempo real a todas las ventanas abiertas de agenda_main.pl
                notificarInicioConsultaAgenda(idCita, idPaciente);

                // 2. Remover la tarjeta visualmente con animación
                const cardCol = btnEl ? (btnEl.closest('.col-12.col-xl-6') || document.getElementById('card-cita-' + idCita)) : document.getElementById('card-cita-' + idCita);
                if (cardCol) {
                    cardCol.style.transition = 'all 0.35s ease';
                    cardCol.style.opacity = '0';
                    cardCol.style.transform = 'scale(0.92)';
                    setTimeout(() => {
                        cardCol.remove();
                        const container = document.getElementById('contenedorCitasPendientes');
                        if (container && container.querySelectorAll('.col-12.col-xl-6').length === 0) {
                            const emptyEl = document.getElementById('citasVaciasMsg');
                            if (emptyEl) emptyEl.classList.remove('d-none');
                        }
                    }, 350);
                }

                Swal.fire({
                    icon: 'success',
                    title: 'Consulta Cancelada',
                    text: json.msg || 'La consulta activa fue cancelada y el borrador ha sido purgado.',
                    timer: 2200,
                    showConfirmButton: false
                });
            } else {
                Swal.fire('Error', json.msg || 'No se pudo cancelar la consulta activa.', 'error');
            }
        } catch(err) {
            console.error("Error al cancelar consulta activa:", err);
            Swal.fire('Error de Conexión', 'No se pudo conectar con el servidor para cancelar la consulta.', 'error');
        }
    }

    function abrirModalCarrito() { 
        windowActiveOS = null; // Reiniciar contexto de OS
        const modalEl = document.getElementById('modalCargo');
        if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
        const m = bootstrap.Modal.getOrCreateInstance(modalEl);
        carritoApp = []; 
        refrescarGUICarrito(); 
        m.show(); 
    }
    
    function abrirModalCargoConOS(id_os) {
        windowActiveOS = id_os;
        const modalEl = document.getElementById('modalCargo');
        if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
        carritoApp = [];
        refrescarGUICarrito();
        bootstrap.Modal.getOrCreateInstance(modalEl).show();
    }
    
    function abrirModalAbono() { 
        const modalEl = document.getElementById('modalAbono');
        if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
        const m = bootstrap.Modal.getOrCreateInstance(modalEl);
        document.getElementById('montoAbono').value = ''; 
        m.show(); 
    }

    function verDetalleMensaje(id, asunto, fecha, cuerpo, cat, adjunto) {
        console.log("DEBUG: verDetalleMensaje triggered", {id, asunto, fecha, cuerpo, cat, adjunto});
        
        const modalEl = document.getElementById('modalMensaje');
        if (modalEl && modalEl.parentElement !== document.body) {
            console.log("DEBUG: Teleporting modalMensaje to body...");
            document.body.appendChild(modalEl);
        }

        document.getElementById('msgDetailID').innerText = id;
        document.getElementById('msgDetailAsunto').innerText = asunto;
        document.getElementById('msgDetailFecha').innerText = fecha;
        document.getElementById('msgDetailCuerpo').innerText = cuerpo;
        document.getElementById('msgDetailCat').innerText = cat;
        
        const adjContainer = document.getElementById('msgDetailAdjunto');
        const adjSpan = adjContainer.querySelector('span');
        adjSpan.innerText = adjunto;
        
        if(adjunto !== 'Sin adjuntos' && adjunto !== 'Ninguno') {
            adjContainer.style.cursor = 'pointer';
            adjContainer.onclick = () => abrirAdjunto(adjunto);
            adjSpan.classList.add('text-primary');
        } else {
            adjContainer.style.cursor = 'default';
            adjContainer.onclick = null;
            adjSpan.classList.remove('text-primary');
        }
        
        const m = bootstrap.Modal.getOrCreateInstance(modalEl);
        
        modalEl.addEventListener('shown.bs.modal', function () {
            console.log("DEBUG: Modal shown. Checking Z-Index...");
            const backdrop = document.querySelector('.modal-backdrop');
            console.log("Modal Z-Index:", window.getComputedStyle(modalEl).zIndex);
            if(backdrop) console.log("Backdrop Z-Index:", window.getComputedStyle(backdrop).zIndex);
            
            // Comprobar ancestros para Stacking Context
            let parent = modalEl.parentElement;
            while (parent && parent !== document.body) {
                const s = window.getComputedStyle(parent);
                if (s.transform !== 'none' || s.opacity < 1 || s.filter !== 'none') {
                    console.warn("DEBUG WARNING: Parent has Stacking Context property!", parent, {
                        transform: s.transform,
                        opacity: s.opacity,
                        filter: s.filter
                    });
                }
                parent = parent.parentElement;
            }
        }, { once: true });

        m.show();
    }

    function abrirAdjunto(file) {
        console.log("DEBUG: abrirAdjunto", file);
        const modalEl = document.getElementById('modalPreview');
        if (modalEl && modalEl.parentElement !== document.body) {
            console.log("DEBUG: Teleporting modalPreview to body...");
            document.body.appendChild(modalEl);
        }

        const pid = _getExpJsCfg().idPaciente;
        let url = '../uploads/crm/' + encodeURIComponent(pid) + '/' + file;
        const previewBody = document.getElementById('previewBody');
        previewBody.innerHTML = '';
        
        const ext = file.split('.').pop().toLowerCase();
        if(['jpg','jpeg','png','webp','gif'].includes(ext)) {
            const box = document.createElement('div');
            box.className = 'preview-container';
            const img = document.createElement('img');
            img.src = url;
            img.className = 'animate__animated animate__zoomIn';
            img.onerror = function() {
                if (!this.dataset.retried) {
                    this.dataset.retried = '1';
                    this.src = '../dat/adjuntos_crm/' + encodeURIComponent(pid) + '/' + file;
                }
            };
            box.appendChild(img);
            previewBody.appendChild(box);
        } else if(ext === 'pdf') {
            const box = document.createElement('div');
            box.className = 'preview-container';
            const ifr = document.createElement('iframe');
            ifr.src = url;
            box.appendChild(ifr);
            previewBody.appendChild(box);
        } else {
            console.log("DEBUG: Non-previewable file, opening in new tab", url);
            window.open(url, '_blank');
            return;
        }
        
        document.getElementById('previewTitle').innerText = file;
        const m = bootstrap.Modal.getOrCreateInstance(modalEl);
        m.show();
    }

    function verXRay(url, titulo) {
        Swal.fire({
            title: titulo,
            imageAlt: 'Radiografía del Paciente',
            imageUrl: 'https://images.unsplash.com/photo-1582719508461-905c673771fd?auto=format&fit=crop&q=80&w=800',
            imageWidth: 800,
            background: '#000',
            color: '#fff',
            confirmButtonText: 'Cerrar Visor',
            confirmButtonColor: 'var(--sdm-blue)'
        });
    }

    function exportFHIR() {
        const pid = _getExpJsCfg().idPaciente;
        Swal.fire({
            title: 'Exportando Recurso FHIR',
            html: 'Generando bundle de interoperabilidad...',
            timer: 1500,
            didOpen: () => { Swal.showLoading(); }
        }).then(() => {
            Swal.fire('Éxito', 'Recurso Patient/' + pid + ' exportado correctamente a JSON R4', 'success');
        });
    }
    
    async function guardarFichaMaster() {
        const form = document.getElementById('formFichaCRUD');
        const formData = new FormData(form);
        
        // Mapeo dinámico al estándar de pacientes_crud_api.pl
        const payload = {
            accion: 'actualizar',
            id: formData.get('id_paciente'),
            nombre: formData.get('nombre'),
            rfc: formData.get('rfc'),
            curp: formData.get('curp'),
            correo: formData.get('email'),
            fecha_nac: formData.get('f_nac'),
            genero: formData.get('sexo'),
            ocupacion: formData.get('ocupacion'),
            estado_civil: formData.get('e_civil'),
            nacionalidad: formData.get('nacionalidad'),
            tipo_sangre: formData.get('sangre'),
            telefono: formData.get('telefono')
        };

        Swal.fire({ 
            title: 'Sincronizando con Nodo Central', 
            html: 'Validando integridad del expediente...',
            allowOutsideClick: false,
            didOpen: () => { Swal.showLoading(); } 
        });
        
        try {
            const res = await fetch('../api/pacientes_crud_api.pl', { 
                method: 'POST', 
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload) 
            });
            const data = await res.json();
            
            if (data.ok) { 
                Swal.fire({
                    icon: 'success',
                    title: '¡Sincronizaci&oacute;n Exitosa!',
                    text: data.msg,
                    confirmButtonColor: 'var(--sdm-blue)'
                }); 
            } else {
                Swal.fire("Inconsistencia", data.msg || "Error en el servidor central", "warning");
            }
        } catch(e) { 
            Swal.fire("Error Cr&iacute;tico", "No se pudo establecer conexi&oacute;n con el Nodo de Datos.", "error"); 
        }
    }

    function verDetalleConsulta(id_consulta, fecha, medico) {
        const rawJson = document.getElementById('data_cons_' + id_consulta).value;
        let data = {};
        try { data = JSON.parse(rawJson); } catch(e) { console.error("JSON Error", e); }
        
        document.getElementById('detConsID').innerText = id_consulta;
        document.getElementById('detConsFecha').innerText = fecha;
        document.getElementById('detConsMed').innerText = medico;
        
        document.getElementById('detConsMotivo').innerText = data.motivo || 'N/A';
        document.getElementById('detConsPeso').innerText = data.peso ? data.peso + ' kg' : '--';
        document.getElementById('detConsFC').innerText = data.fc ? data.fc + ' bpm' : '--';
        document.getElementById('detConsTA').innerText = data.ta || '--';
        document.getElementById('detConsTemp').innerText = data.temperatura ? data.temperatura + ' °C' : '--';
        
        document.getElementById('detConsExploracion').innerText = data.exploracion || 'Sin registro';
        document.getElementById('detConsDiagnostico').innerText = data.diagnostico || 'Sin registro';
        document.getElementById('detConsTratamiento').innerText = data.tratamiento || 'Sin registro';
        
        const tbReceta = document.getElementById('detConsReceta');
        tbReceta.innerHTML = '';
        if (data.medicamentos && data.medicamentos.length > 0) {
            data.medicamentos.forEach(m => {
                tbReceta.innerHTML += "<tr>" +
                    "<td>" + (m.nombre || '') + "</td>" +
                    "<td>" + (m.cantidad || '') + "</td>" +
                    "<td>" + (m.indicaciones || '') + "</td>" +
                "</tr>";
            });
            document.getElementById('detConsRecetaCont').classList.remove('d-none');
        } else {
            document.getElementById('detConsRecetaCont').classList.add('d-none');
        }
        
        // Links para impresión y receta oficial COFEPRIS
        const btnRecetaModal = document.getElementById('btnImprimirRecetaModal');
        if (data.medicamentos && data.medicamentos.length > 0) {
            if (btnRecetaModal) {
                btnRecetaModal.classList.remove('d-none');
                btnRecetaModal.onclick = function() {
                    const retUrl = encodeURIComponent('../views/render_expediente_clinico.pl' + window.location.search + (window.location.hash || '#tab10'));
                    window.open('../api/imprimir_receta_api.pl?id_consulta=' + encodeURIComponent(id_consulta) + '&return_url=' + retUrl, '_blank');
                };
            }
        } else if (btnRecetaModal) {
            btnRecetaModal.classList.add('d-none');
        }

        document.getElementById('btnImprimirNota').onclick = function() {
            window.open('consulta_detalles.pl?id_consulta=' + id_consulta, '_blank');
        };
        
        const modalEl = document.getElementById('modalDetalleConsulta');
        if (modalEl && modalEl.parentElement !== document.body) document.body.appendChild(modalEl);
        bootstrap.Modal.getOrCreateInstance(modalEl).show();
    }
</script>
JS

print <<HTML;
<!-- MODALES PREMIUM CRYSTAL (FUERA DE CONTENEDORES PARA EVITAR PROBLEMAS DE CAPAS) -->
<div class="modal fade" id="modalCargo" tabindex="-1">
    <div class="modal-dialog modal-xl modal-dialog-centered">
        <div class="modal-content rounded-5 border-0 shadow-2xl overflow-hidden" style="background: rgba(255,255,255,0.98); backdrop-filter: blur(20px);">
            <div class="modal-header bg-dark text-white p-4 px-5 border-0">
                <h3 class="fw-black m-0 plus-jakarta"><i class="bi bi-cart-plus me-3 text-info"></i>Cat&aacute;logo de Servicios</h3>
                <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal"></button>
            </div>
            <div class="modal-body p-5">
                <div class="row g-4">
                    <div class="col-lg-7">
                        <div class="input-group input-group-lg mb-4">
                            <span class="input-group-text bg-white border-end-0 rounded-start-4"><i class="bi bi-search"></i></span>
                            <input id="buscadorCatalogo" class="form-control border-start-0 rounded-end-4 shadow-sm" placeholder="Buscar tratamiento..." onkeyup="filtrarCatalogo()">
                        </div>
                        <div id="divCatalogo" class="row g-2 overflow-auto" style="max-height: 450px; padding-right: 10px;"></div>
                    </div>
                    <div class="col-lg-5">
                        <div class="bg-light rounded-5 p-4 shadow-inner d-flex flex-column h-100">
                             <h5 class="fw-black mb-3 text-primary uppercase small tracking-widest">Resumen de Cargo</h5>
                             <div id="listaCarrito" class="flex-grow-1 overflow-auto mb-4" style="max-height: 350px;"></div>
                             <div class="pt-3 border-top">
                                <div class="form-check form-switch mb-3">
                                    <input class="form-check-input" type="checkbox" id="checkFactura" onchange="refrescarGUICarrito()">
                                    <label class="form-check-label small fw-bold text-muted" for="checkFactura">Aplica IVA (Factura)</label>
                                </div>
                                <div class="d-flex justify-content-between align-items-center mb-4">
                                    <span class="fw-bold text-muted">TOTAL A CARGAR</span>
                                    <span class="h2 fw-black text-dark m-0" id="carritoTotal">\$0.00</span>
                                </div>
                                <button id="btnProcesarCargo" class="btn btn-primary w-100 py-3 fw-bold rounded-4 shadow-lg" onclick="procesarCarrito()">CONFIRMAR CARGO</button>
                             </div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </div>
</div>

<div class="modal fade" id="modalAbono" tabindex="-1">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content rounded-5 border-0 shadow-2xl p-2" style="background: rgba(255,255,255,0.98); backdrop-filter: blur(20px);">
            <div class="modal-header border-0 p-4 pb-0">
                <h3 class="fw-black plus-jakarta" id="modalAbonoTitle">Registrar Pago</h3>
                <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
            </div>
            <div class="modal-body p-4 pt-0 text-center">
                <div class="p-4 bg-success-subtle rounded-4 mb-4 mt-3">
                    <span class="kpi-label text-success">Monto a Recibir</span>
                    <input id="montoAbono" class="bg-transparent border-0 w-100 text-center fw-black display-4 text-success" placeholder="\$0.00">
                </div>
                <div class="mb-4 text-start">
                    <label class="kpi-label">M&eacute;todo de Pago</label>
                    <select id="metodoAbono" class="form-select py-3 rounded-4 border-0 bg-light fw-bold">
                        <option>Efectivo</option>
                        <option>Tarjeta</option>
                        <option>Transferencia</option>
                    </select>
                </div>
                <input type="hidden" id="notasAbono" value="">
                <button class="btn btn-success btn-lg w-100 py-3 rounded-4 fw-black shadow-lg" onclick="procesarAbono()">CONFIRMAR ABONO</button>
            </div>
        </div>
    </div>
</div>

<div class="modal fade" id="modalDetalleConsulta" tabindex="-1">
    <div class="modal-dialog modal-lg modal-dialog-centered">
        <div class="modal-content rounded-5 border-0 shadow-2xl p-2" style="background: rgba(255,255,255,0.98); backdrop-filter: blur(20px);">
            <div class="modal-header border-0 p-4 pb-0">
                <div class="d-flex align-items-center gap-3">
                    <div class="bg-primary text-white p-2 rounded-3 shadow-sm"><i class="bi bi-file-earmark-medical-fill fs-5"></i></div>
                    <h4 class="fw-black m-0 plus-jakarta">Expediente Cl&iacute;nico</h4>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
            </div>
            <div class="modal-body p-4">
                <div class="bg-light rounded-4 p-3 mb-4 d-flex justify-content-between align-items-center border">
                    <div>
                        <span class="badge bg-secondary-subtle text-secondary mb-1" id="detConsID"></span>
                        <div class="small fw-bold text-dark"><i class="bi bi-calendar-event me-1 text-primary"></i> <span id="detConsFecha"></span></div>
                    </div>
                    <div class="text-end">
                        <div class="small text-muted fw-bold">M&eacute;dico Tratante</div>
                        <div class="fw-black text-dark" id="detConsMed"></div>
                    </div>
                </div>

                <div class="row g-4 mb-4">
                    <div class="col-md-6">
                        <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Motivo de Consulta</label>
                        <div class="p-3 bg-white border rounded-4 shadow-sm" id="detConsMotivo" style="min-height: 60px;"></div>
                    </div>
                    <div class="col-md-6">
                        <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Signos Vitales</label>
                        <div class="d-flex gap-2 flex-wrap">
                            <span class="badge bg-light text-dark border p-2"><i class="bi bi-person-standing text-primary me-1"></i> <span id="detConsPeso"></span></span>
                            <span class="badge bg-light text-dark border p-2"><i class="bi bi-heart-pulse text-danger me-1"></i> <span id="detConsFC"></span></span>
                            <span class="badge bg-light text-dark border p-2"><i class="bi bi-activity text-warning me-1"></i> <span id="detConsTA"></span></span>
                            <span class="badge bg-light text-dark border p-2"><i class="bi bi-thermometer text-info me-1"></i> <span id="detConsTemp"></span></span>
                        </div>
                    </div>
                </div>

                <div class="mb-4">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Exploraci&oacute;n F&iacute;sica</label>
                    <div class="p-3 bg-light border rounded-4 text-dark" id="detConsExploracion"></div>
                </div>

                <div class="mb-4">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Diagn&oacute;stico</label>
                    <div class="p-3 bg-danger-subtle border border-danger-subtle rounded-4 text-danger-emphasis fw-bold" id="detConsDiagnostico"></div>
                </div>

                <div class="mb-4">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Plan / Tratamiento</label>
                    <div class="p-3 bg-success-subtle border border-success-subtle rounded-4 text-success-emphasis" id="detConsTratamiento"></div>
                </div>

                <div id="detConsRecetaCont" class="mb-2 d-none">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-2 d-block"><i class="bi bi-prescription2 text-primary me-1"></i> Receta Emitida</label>
                    <div class="table-responsive bg-white rounded-4 border shadow-sm">
                        <table class="table table-sm table-hover mb-0">
                            <thead class="bg-light"><tr><th class="ps-3">F&aacute;rmaco</th><th>Cant.</th><th>Indicaciones</th></tr></thead>
                            <tbody id="detConsReceta" class="small"></tbody>
                        </table>
                    </div>
                </div>
            </div>
            <div class="modal-footer border-0 p-4 pt-0 d-flex justify-content-between">
                <div class="small text-muted fw-bold"><i class="bi bi-shield-lock-fill text-success me-1"></i> Registro Hist&oacute;rico (Solo Lectura)</div>
                <div class="d-flex gap-2">
                    <button type="button" class="btn btn-light rounded-pill px-4 fw-bold" data-bs-dismiss="modal">Cerrar</button>
                    <button type="button" class="btn rounded-pill px-3 fw-bold d-none" id="btnImprimirRecetaModal" style="border: 1px solid #00C0B5; color: #00847D; background: #F0FDFA;"><i class="bi bi-prescription2 me-1"></i>Imprimir Receta</button>
                    <button type="button" class="btn btn-primary rounded-pill px-4 fw-bold shadow-sm" id="btnImprimirNota"><i class="bi bi-printer-fill me-2"></i>Imprimir Nota</button>
                </div>
            </div>
        </div>
    </div>
</div>

<div class="modal fade" id="modalMensaje" tabindex="-1">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content rounded-5 border-0 shadow-2xl p-2" style="background: rgba(255,255,255,0.98); backdrop-filter: blur(20px);">
            <div class="modal-header border-0 p-4 pb-0">
                <div class="d-flex align-items-center gap-3">
                    <div class="bg-primary-subtle text-primary p-2 rounded-3"><i class="bi bi-envelope-open-fill"></i></div>
                    <h4 class="fw-black m-0 plus-jakarta">Detalle del Mensaje</h4>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
            </div>
            <div class="modal-body p-4 pt-4">
                <div class="mb-4">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Asunto del Mensaje</label>
                    <h5 id="msgDetailAsunto" class="fw-bold text-dark"></h5>
                </div>
                <div class="row g-3 mb-4">
                    <div class="col-6">
                        <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">ID Registro</label>
                        <div id="msgDetailID" class="fw-bold text-dark small"></div>
                    </div>
                    <div class="col-6">
                        <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Categor&iacute;a</label>
                        <span id="msgDetailCat" class="badge bg-primary-subtle text-primary border-0 rounded-pill px-3 py-1"></span>
                    </div>
                </div>
                <div class="mb-4">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Fecha de Env&iacute;o</label>
                    <div id="msgDetailFecha" class="small fw-bold text-primary"></div>
                </div>
                <div class="mb-4">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-1 d-block">Archivo Adjunto</label>
                    <div id="msgDetailAdjunto" class="small fw-bold text-dark"><i class="bi bi-paperclip me-1"></i> <span></span></div>
                </div>
                <hr class="my-4 opacity-10">
                <div class="bg-light p-4 rounded-4 border">
                    <label class="small fw-bold text-muted uppercase tracking-widest mb-2 d-block">Contenido / Cuerpo</label>
                    <p id="msgDetailCuerpo" class="m-0 text-dark" style="white-space: pre-wrap; line-height: 1.6;"></p>
                </div>
            </div>
            <div class="modal-footer border-0 p-4 pt-0">
                <button class="btn btn-navy w-100 py-3 rounded-4 fw-bold text-white shadow-lg" style="background: var(--sdm-navy);" data-bs-dismiss="modal">CERRAR LECTURA</button>
            </div>
        </div>
    </div>
</div>

<div class="modal fade" id="modalPreview" tabindex="-1">
    <div class="modal-dialog modal-lg modal-dialog-centered">
        <div class="modal-content rounded-5 border-0 shadow-2xl p-2" style="background: rgba(255,255,255,0.98); backdrop-filter: blur(20px);">
            <div class="modal-header border-0 p-4 pb-0">
                <div class="d-flex align-items-center gap-3">
                    <div class="bg-dark text-white p-2 rounded-3"><i class="bi bi-eye-fill"></i></div>
                    <h4 class="fw-black m-0 plus-jakarta" id="previewTitle">Vista Previa</h4>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
            </div>
            <div class="modal-body p-4" id="previewBody">
            </div>
        </div>
    </div>
</div>

<!-- MODAL 1: DETALLE CLÍNICO ANATÓMICO (ACTIVADO POR EL OJO 👁️) -->
<div class="modal fade" id="modalDetalleOdonto" tabindex="-1" aria-labelledby="modalDetalleOdontoLabel" aria-hidden="true" style="z-index: 105150 !important;">
    <div class="modal-dialog modal-xl modal-dialog-centered">
        <div class="modal-content rounded-4 border-0 shadow-lg" style="background: rgba(255,255,255,0.98); backdrop-filter: blur(15px);">
            <div class="modal-header border-0 pb-0 pt-4 px-4 d-flex justify-content-between align-items-center">
                <div class="d-flex align-items-center gap-3">
                    <div class="p-3 rounded-circle text-white shadow-sm" style="background: linear-gradient(135deg, var(--md-teal-clinical, #19B7A5), #0d9488);">
                        <i class="bi bi-eye-fill fs-4"></i>
                    </div>
                    <div>
                        <div class="d-flex align-items-center gap-2 mb-1">
                            <span class="badge bg-teal text-white rounded-pill px-3 py-1 fw-bold" style="background-color: var(--md-teal-clinical, #19B7A5) !important;">FDI / ISO 3950</span>
                            <span class="badge bg-light text-muted border px-2 py-1" id="detalleOdontoFecha"></span>
                            <span id="detalleOdontoEstado"></span>
                        </div>
                        <h4 class="fw-black text-dark m-0" id="detalleOdontoAlias">Detalle del Odontograma</h4>
                        <p class="text-muted small fw-bold mb-0">HALLAZGOS CL&Iacute;NICOS Y TRATAMIENTOS ASIGNADOS POR PIEZA DENTAL</p>
                    </div>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body p-4">
                <!-- Metadatos superiores del modal -->
                <div class="row g-3 mb-3">
                    <div class="col-md-6">
                        <div class="card bg-light border-0 p-3 rounded-3 d-flex flex-row align-items-center justify-content-between">
                            <div>
                                <span class="small fw-bold text-muted text-uppercase d-block">Piezas Afectadas</span>
                                <h5 class="fw-black text-dark m-0" id="detalleOdontoPiezas">0 Piezas</h5>
                            </div>
                            <i class="bi bi-diagram-3-fill fs-3 text-teal" style="color: var(--md-teal-clinical, #19B7A5);"></i>
                        </div>
                    </div>
                    <div class="col-md-6">
                        <div class="card bg-light border-0 p-3 rounded-3 d-flex flex-row align-items-center justify-content-between">
                            <div>
                                <span class="small fw-bold text-muted text-uppercase d-block">Presupuesto Estimado</span>
                                <h5 class="fw-black text-danger m-0" id="detalleOdontoImporte">$0.00 MXN</h5>
                            </div>
                            <i class="bi bi-wallet2 fs-3 text-danger"></i>
                        </div>
                    </div>
                </div>

                <div id="detalleOdontoNotas"></div>

                <!-- Tabla de Hallazgos Anatómicos (6 Columnas) -->
                <div class="table-responsive">
                    <table class="table table-hover align-middle mb-0" id="tablaDetalleHallazgos" style="width:100%">
                        <thead class="table-light">
                            <tr>
                                <th class="ps-3 border-0 rounded-start-3" style="width: 100px;">Pieza FDI</th>
                                <th class="border-0">Diente y Familia Anat&oacute;mica</th>
                                <th class="border-0" style="width: 140px;">Cara / Zona</th>
                                <th class="border-0">Diagn&oacute;stico / Condici&oacute;n</th>
                                <th class="border-0 text-center" style="width: 130px;">Estado Cl&iacute;nico</th>
                                <th class="border-0 text-end pe-3 rounded-end-3" style="width: 150px;">Importe Sugerido</th>
                            </tr>
                        </thead>
                        <tbody class="small">
                        </tbody>
                    </table>
                </div>
            </div>
            <div class="modal-footer border-0 p-4 pt-0 d-flex justify-content-between">
                <a id="btnVisorDesdeModal" href="#" target="_blank" class="btn btn-medentia rounded-pill px-4 fw-bold shadow-sm d-flex align-items-center gap-2">
                    <i class="bi bi-display" style="color: var(--md-cyan-ia);"></i>
                    <span>Abrir en OSOdontograma Viewer Pro</span>
                </a>
                <button type="button" class="btn btn-light rounded-pill px-4 fw-bold border" data-bs-dismiss="modal">Cerrar</button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL 2: CREAR NUEVO ODONTOGRAMA -->
<div class="modal fade" id="modalNuevoOdonto" tabindex="-1" aria-labelledby="modalNuevoOdontoLabel" aria-hidden="true" style="z-index: 105150 !important;">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content rounded-4 border-0 shadow-lg">
            <div class="modal-header border-0 pb-0 pt-4 px-4">
                <div class="d-flex align-items-center gap-2">
                    <div class="p-2 rounded-circle bg-primary-subtle text-primary">
                        <i class="bi bi-plus-circle-fill fs-5"></i>
                    </div>
                    <h5 class="fw-bold m-0 text-dark">Nuevo Odontograma</h5>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body p-4">
                <form id="formNuevoOdonto" onsubmit="event.preventDefault(); guardarNuevoOdonto();">
                    <div class="mb-3">
                        <label class="form-label small fw-bold text-muted text-uppercase">Nombre / Alias del Odontograma <span class="text-danger">*</span></label>
                        <input type="text" id="nuevo_alias" class="form-control rounded-3" placeholder="Ej. Diagnóstico Inicial 2026, Plan Ortodoncia" required>
                    </div>
                    <div class="mb-3">
                        <label class="form-label small fw-bold text-muted text-uppercase">Estado del Estudio</label>
                        <select id="nuevo_estado" class="form-select rounded-3">
                            <option value="En Proceso" selected>En Proceso / Activo</option>
                            <option value="Planificado">Planificado / Presupuesto</option>
                            <option value="Finalizado">Finalizado / Completado</option>
                        </select>
                    </div>
                    <div class="mb-3">
                        <label class="form-label small fw-bold text-muted text-uppercase">Observaciones Cl&iacute;nicas Iniciales</label>
                        <textarea id="nuevo_notas" class="form-control rounded-3" rows="3" placeholder="Notas, motivos de consulta dental o especificaciones..."></textarea>
                    </div>
                    <div class="d-flex justify-content-end gap-2 mt-4">
                        <button type="button" class="btn btn-light rounded-pill px-4 fw-bold border" data-bs-dismiss="modal">Cancelar</button>
                        <button type="submit" class="btn btn-medentia rounded-pill px-4 fw-bold shadow-sm">
                            <i class="bi bi-arrow-right-circle me-1"></i>Crear y Abrir Visor
                        </button>
                    </div>
                </form>
            </div>
        </div>
    </div>
</div>

<!-- MODAL 3: RENOMBRAR / EDITAR METADATOS -->
<div class="modal fade" id="modalRenombrarOdonto" tabindex="-1" aria-labelledby="modalRenombrarOdontoLabel" aria-hidden="true" style="z-index: 105150 !important;">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content rounded-4 border-0 shadow-lg">
            <div class="modal-header border-0 pb-0 pt-4 px-4">
                <div class="d-flex align-items-center gap-2">
                    <div class="p-2 rounded-circle bg-secondary-subtle text-secondary">
                        <i class="bi bi-tag-fill fs-5"></i>
                    </div>
                    <h5 class="fw-bold m-0 text-dark">Editar Metadatos del Odontograma</h5>
                </div>
                <button type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body p-4">
                <form id="formRenombrarOdonto" onsubmit="event.preventDefault(); guardarRenombrarOdonto();">
                    <input type="hidden" id="edit_id_odonto">
                    <div class="mb-3">
                        <label class="form-label small fw-bold text-muted text-uppercase">Nombre / Alias <span class="text-danger">*</span></label>
                        <input type="text" id="edit_alias" class="form-control rounded-3" required>
                    </div>
                    <div class="mb-3">
                        <label class="form-label small fw-bold text-muted text-uppercase">Estado del Estudio</label>
                        <select id="edit_estado" class="form-select rounded-3">
                            <option value="En Proceso">En Proceso / Activo</option>
                            <option value="Planificado">Planificado / Presupuesto</option>
                            <option value="Finalizado">Finalizado / Completado</option>
                        </select>
                    </div>
                    <div class="mb-3">
                        <label class="form-label small fw-bold text-muted text-uppercase">Observaciones Cl&iacute;nicas</label>
                        <textarea id="edit_notas" class="form-control rounded-3" rows="3"></textarea>
                    </div>
                    <div class="d-flex justify-content-end gap-2 mt-4">
                        <button type="button" class="btn btn-light rounded-pill px-4 fw-bold border" data-bs-dismiss="modal">Cancelar</button>
                        <button type="submit" class="btn btn-primary rounded-pill px-4 fw-bold shadow-sm">
                            <i class="bi bi-check2-circle me-1"></i>Guardar Cambios
                        </button>
                    </div>
                </form>
            </div>
        </div>
    </div>
</div>
<!-- MODAL: EMITIR NUEVO CONSENTIMIENTO INFORMADO (HUB EXPEDIENTE) -->
<!-- MODAL: EMITIR NUEVO CONSENTIMIENTO INFORMADO (HUB EXPEDIENTE COMPACTO) -->
<div class="modal fade" id="modalNuevoConsentimientoExp" tabindex="-1" aria-hidden="true" style="z-index: 105150 !important;">
    <div class="modal-dialog modal-dialog-centered" style="max-width: 640px;">
        <div class="modal-content rounded-4 border-0 shadow-lg overflow-hidden">
            <div class="modal-header px-4 py-2.5" style="background: #0A2A66; color: #ffffff;">
                <div class="d-flex align-items-center gap-2">
                    <i class="bi bi-file-earmark-medical text-warning fs-5"></i>
                    <div>
                        <h6 class="modal-title fw-bold text-white mb-0">Emitir Consentimiento Informado</h6>
                        <small class="text-white-50" style="font-size: 0.72rem;">Normativa Oficial NOM-004-SSA3 / NOM-006-SSA3</small>
                    </div>
                </div>
                <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Close"></button>
            </div>
            <div class="modal-body p-3 p-md-4 bg-light">
                <form id="formNuevoConsentimientoExp" onsubmit="guardarNuevoConsentimientoExp(event)">
                    <input type="hidden" name="id_paciente" value="$d->{id_paciente}">
                    <input type="hidden" name="id_medico" value="$id_medico_actual">
                    <input type="hidden" id="modal_exp_firma_paciente" name="firma_paciente_data" value="">
                    <input type="hidden" id="modal_exp_firma_medico" name="firma_medico_data" value="">

                    <div class="row g-2.5">
                        <!-- Semáforo de Ámbito de Destino -->
                        <div class="col-12 mb-1">
                            <label class="cons-modal-label d-block mb-1">Destino de Uso (Semáforo Operativo) <span class="text-danger">*</span></label>
                            <div class="d-flex gap-2">
                                <div class="form-check form-check-inline cons-ambito-card shadow-xs m-0 flex-fill d-flex align-items-center gap-2">
                                    <input class="form-check-input mt-0" type="radio" name="ambito_uso" id="modal_exp_ambito_consulta" value="USO_CONSULTA" checked onchange="ajustarTipoSegunAmbito('USO_CONSULTA')">
                                    <label class="form-check-label small fw-semibold text-primary mb-0" for="modal_exp_ambito_consulta">
                                        <i class="bi bi-hospital me-1"></i> Uso en Consulta
                                    </label>
                                </div>
                                <div class="form-check form-check-inline cons-ambito-card shadow-xs m-0 flex-fill d-flex align-items-center gap-2">
                                    <input class="form-check-input mt-0" type="radio" name="ambito_uso" id="modal_exp_ambito_quirofano" value="USO_QUIROFANO" onchange="ajustarTipoSegunAmbito('USO_QUIROFANO')">
                                    <label class="form-check-label small fw-semibold mb-0" for="modal_exp_ambito_quirofano" style="color: #6366f1;">
                                        <i class="bi bi-heart-pulse me-1"></i> Uso en Quirófano
                                    </label>
                                </div>
                            </div>
                        </div>

                        <div class="col-12 col-md-5">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label for="modal_exp_tipo" class="cons-modal-label">Tipo de Documento <span class="text-danger">*</span></label>
                            </div>
                            <select class="form-select cons-modal-input" name="tipo_consentimiento" id="modal_exp_tipo" required>
                                <option value="CONSULTA_PROCEDIMIENTO">Procedimiento Menor / Consultorio</option>
                                <option value="CIRUGIA_MAYOR">Cirugía Mayor / Quirófano</option>
                                <option value="ANESTESIA">Procedimiento Anestésico / Sedación</option>
                                <option value="HEMODERIVADOS">Transfusión de Hemoderivados</option>
                            </select>
                        </div>
                        <div class="col-12 col-md-7">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label for="modal_exp_proc" class="cons-modal-label">Procedimiento / Tratamiento <span class="text-danger">*</span></label>
                                <div class="d-flex gap-1">
                                    <button type="button" class="btn btn-sm btn-dictado-voz rounded-pill px-2 py-0" onclick="toggleDictadoVoz('#modal_exp_proc', this)" title="Dictar procedimiento por voz"><i class="bi bi-mic-fill"></i></button>
                                    <button type="button" class="btn btn-sm btn-limpiar-campo rounded-pill px-2 py-0" onclick="limpiarCampoTexto('#modal_exp_proc')" title="Limpiar procedimiento"><i class="bi bi-eraser-fill"></i></button>
                                </div>
                            </div>
                            <input type="text" class="form-control cons-modal-input" name="procedimiento_descripcion" id="modal_exp_proc" required>
                        </div>
                        <div class="col-12 col-md-6">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label for="modal_exp_obj" class="cons-modal-label">Objetivo del Procedimiento</label>
                                <div class="d-flex gap-1">
                                    <button type="button" class="btn btn-sm btn-dictado-voz rounded-pill px-2 py-0" onclick="toggleDictadoVoz('#modal_exp_obj', this)" title="Dictar objetivo por voz"><i class="bi bi-mic-fill"></i></button>
                                    <button type="button" class="btn btn-sm btn-limpiar-campo rounded-pill px-2 py-0" onclick="limpiarCampoTexto('#modal_exp_obj')" title="Limpiar objetivo"><i class="bi bi-eraser-fill"></i></button>
                                </div>
                            </div>
                            <input type="text" class="form-control cons-modal-input" name="procedimiento_objetivo" id="modal_exp_obj">
                        </div>
                        <div class="col-12 col-md-6">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label for="modal_exp_ben" class="cons-modal-label">Beneficios Esperados</label>
                                <div class="d-flex gap-1">
                                    <button type="button" class="btn btn-sm btn-dictado-voz rounded-pill px-2 py-0" onclick="toggleDictadoVoz('#modal_exp_ben', this)" title="Dictar beneficios por voz"><i class="bi bi-mic-fill"></i></button>
                                    <button type="button" class="btn btn-sm btn-limpiar-campo rounded-pill px-2 py-0" onclick="limpiarCampoTexto('#modal_exp_ben')" title="Limpiar beneficios"><i class="bi bi-eraser-fill"></i></button>
                                </div>
                            </div>
                            <input type="text" class="form-control cons-modal-input" name="procedimiento_beneficios" id="modal_exp_ben">
                        </div>
                        <div class="col-12 col-md-6">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label for="modal_exp_ries" class="cons-modal-label">Riesgos y Complicaciones</label>
                                <div class="d-flex gap-1">
                                    <button type="button" class="btn btn-sm btn-dictado-voz rounded-pill px-2 py-0" onclick="toggleDictadoVoz('#modal_exp_ries', this)" title="Dictar riesgos por voz"><i class="bi bi-mic-fill"></i></button>
                                    <button type="button" class="btn btn-sm btn-limpiar-campo rounded-pill px-2 py-0" onclick="limpiarCampoTexto('#modal_exp_ries')" title="Limpiar riesgos"><i class="bi bi-eraser-fill"></i></button>
                                </div>
                            </div>
                            <textarea class="form-control cons-modal-input" name="procedimiento_riesgos" id="modal_exp_ries" rows="3"></textarea>
                        </div>
                        <div class="col-12 col-md-6">
                            <div class="d-flex justify-content-between align-items-center mb-1">
                                <label for="modal_exp_alt" class="cons-modal-label">Alternativas Terapéuticas</label>
                                <div class="d-flex gap-1">
                                    <button type="button" class="btn btn-sm btn-dictado-voz rounded-pill px-2 py-0" onclick="toggleDictadoVoz('#modal_exp_alt', this)" title="Dictar alternativas por voz"><i class="bi bi-mic-fill"></i></button>
                                    <button type="button" class="btn btn-sm btn-limpiar-campo rounded-pill px-2 py-0" onclick="limpiarCampoTexto('#modal_exp_alt')" title="Limpiar alternativas"><i class="bi bi-eraser-fill"></i></button>
                                </div>
                            </div>
                            <textarea class="form-control cons-modal-input" name="procedimiento_alternativas" id="modal_exp_alt" rows="3"></textarea>
                        </div>

                        <!-- Pads de Firma Digital Compactos (Homologados) -->
                        <div class="col-12 col-md-6 text-center mt-2">
                            <label class="form-label small fw-semibold text-dark d-block mb-1">Firma Digital del Paciente</label>
                            <div class="border rounded-3 p-1.5 bg-white shadow-xs">
                                <canvas id="canvas-modal-paciente" width="260" height="85" style="border:1px dashed #94a3b8; background:#ffffff; cursor:crosshair; touch-action:none; border-radius: 6px;"></canvas>
                                <div class="mt-1">
                                    <button type="button" class="btn btn-xs btn-outline-secondary rounded-pill px-2 py-0.5" style="font-size: 0.72rem;" onclick="limpiarCanvasModal('paciente')">Limpiar Firma</button>
                                </div>
                            </div>
                        </div>

                        <div class="col-12 col-md-6 text-center mt-2">
                            <label class="form-label small fw-semibold text-dark d-block mb-1">Firma Digital del Médico</label>
                            <div class="border rounded-3 p-1.5 bg-white shadow-xs">
                                <canvas id="canvas-modal-medico" width="260" height="85" style="border:1px dashed #94a3b8; background:#ffffff; cursor:crosshair; touch-action:none; border-radius: 6px;"></canvas>
                                <div class="mt-1">
                                    <button type="button" class="btn btn-xs btn-outline-secondary rounded-pill px-2 py-0.5" style="font-size: 0.72rem;" onclick="limpiarCanvasModal('medico')">Limpiar Firma</button>
                                </div>
                            </div>
                        </div>
                    </div>

                    <div class="d-flex justify-content-end gap-2 mt-3 pt-2.5 border-top">
                        <button type="button" class="btn btn-sm btn-light rounded-pill px-3 fw-semibold border" data-bs-dismiss="modal">Cancelar</button>
                        <button type="submit" class="btn btn-sm btn-navy-cons rounded-pill px-4 fw-semibold shadow-sm">
                            <i class="bi bi-shield-check me-1"></i> Sellar y Guardar Documento
                        </button>
                    </div>
                </form>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: ENVIAR CONSULTA COMPLETA (PAQUETE MULTI-PDF EN 1 SOLO CORREO) -->
<div class="modal fade modal-diamond" id="modalEnviarPaqueteConsulta" tabindex="-1" aria-hidden="true" style="z-index: 105510 !important;">
    <div class="modal-dialog modal-dialog-centered">
        <div class="modal-content border-0 shadow-lg rounded-4 overflow-hidden">
            <div class="modal-header text-white py-2.5 px-3.5" style="background: #0A2A66; border-bottom: 2px solid #00C0B5;">
                <div class="d-flex align-items-center gap-2">
                    <i class="bi bi-send-check-fill fs-5" style="color:#5EEAD4;"></i>
                    <div>
                        <h6 class="modal-title fw-semibold text-white mb-0">Enviar Consulta Completa (PDFs Adjuntos)</h6>
                        <small class="text-white-50" id="pkgConsultaSubtitulo" style="font-size:0.72rem;">Resumen ejecutivo + documentos oficiales</small>
                    </div>
                </div>
                <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body p-3 p-md-4 bg-white">
                <div id="pkgConsultaAlert" class="alert d-none small mb-3"></div>
                <div class="mb-3">
                    <label for="inpPkgEmailDest" class="form-label small fw-semibold text-secondary mb-1">Correo del Destinatario (Paciente) <span class="text-danger">*</span></label>
                    <input type="email" id="inpPkgEmailDest" class="form-control form-control-sm" placeholder="paciente\@correo.com" required>
                </div>
                <div class="mb-3">
                    <label for="inpPkgAsunto" class="form-label small fw-semibold text-secondary mb-1">Asunto del Correo</label>
                    <input type="text" id="inpPkgAsunto" class="form-control form-control-sm">
                </div>
                <div class="mb-3">
                    <label for="inpPkgMensaje" class="form-label small fw-semibold text-secondary mb-1">Mensaje Adicional (Opcional)</label>
                    <textarea id="inpPkgMensaje" class="form-control form-control-sm" rows="2"></textarea>
                </div>
                <div class="mb-2">
                    <div class="small fw-semibold text-secondary mb-2">Documentos PDF a Adjuntar en un Solo Correo:</div>
                    <div class="d-flex flex-column gap-2" id="pkgDocsChecklist">
                        <label class="exp-pkg-doc-row" id="pkgRowNota">
                            <span class="d-flex align-items-center gap-2 small fw-semibold text-dark">
                                <input class="form-check-input mt-0" type="checkbox" id="chkPkgNota" checked>
                                <i class="bi bi-file-earmark-medical-fill text-primary"></i> Nota M&eacute;dica SOAP (PDF Carta)
                            </span>
                            <span class="exp-pill-badge exp-pill-navy" id="pkgBadgeNota">Disponible</span>
                        </label>
                        <label class="exp-pkg-doc-row" id="pkgRowReceta">
                            <span class="d-flex align-items-center gap-2 small fw-semibold text-dark">
                                <input class="form-check-input mt-0" type="checkbox" id="chkPkgReceta" checked>
                                <i class="bi bi-prescription2 text-success"></i> Receta M&eacute;dica Digital (PDF Carta)
                            </span>
                            <span class="exp-pill-badge exp-pill-teal" id="pkgBadgeReceta">Disponible</span>
                        </label>
                        <label class="exp-pkg-doc-row" id="pkgRowConsentimiento">
                            <span class="d-flex align-items-center gap-2 small fw-semibold text-dark">
                                <input class="form-check-input mt-0" type="checkbox" id="chkPkgConsentimiento" checked>
                                <i class="bi bi-file-earmark-check-fill text-primary"></i> Consentimiento Informado (PDF Carta)
                            </span>
                            <span class="exp-pill-badge exp-pill-navy" id="pkgBadgeConsentimiento">Disponible</span>
                        </label>
                        <label class="exp-pkg-doc-row" id="pkgRowRecibo">
                            <span class="d-flex align-items-center gap-2 small fw-semibold text-dark">
                                <input class="form-check-input mt-0" type="checkbox" id="chkPkgRecibo" checked>
                                <i class="bi bi-receipt text-warning"></i> Recibo de Pago (PDF Carta 1 p&aacute;g)
                            </span>
                            <span class="exp-pill-badge exp-pill-amber" id="pkgBadgeRecibo">Disponible</span>
                        </label>
                    </div>
                </div>
                <div id="pkgProgressWrap" class="d-none mt-3 p-2.5 rounded-3 bg-light border small text-primary d-flex align-items-center gap-2">
                    <span class="spinner-border spinner-border-sm"></span>
                    <span id="pkgProgressTxt">Preparando documentos PDF...</span>
                </div>
            </div>
            <div class="modal-footer bg-light px-3.5 py-2.5">
                <button type="button" class="btn btn-sm btn-light border rounded-pill px-3 fw-semibold" data-bs-dismiss="modal">Cancelar</button>
                <a id="btnPkgFallbackMailto" href="#" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-semibold d-none">
                    <i class="bi bi-box-arrow-up-right me-1"></i>Abrir Correo Local
                </a>
                <button type="button" id="btnConfirmarEnviarPaquete" class="btn btn-sm rounded-pill px-4 fw-semibold text-white" style="background:#0A2A66;" onclick="enviarPaqueteConsultaConfirmado()">
                    <i class="bi bi-send-fill me-1"></i>Enviar Consulta
                </button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: SUBIR MÚLTIPLES ARCHIVOS AL EXPEDIENTE (EXCLUSIVO ROL MÉDICO · MÁX 10 MB C/U) -->
<div class="modal fade modal-diamond" id="modalSubirArchivosExp" tabindex="-1" aria-hidden="true" style="z-index: 105520 !important;">
    <div class="modal-dialog modal-dialog-centered modal-lg">
        <div class="modal-content border-0 shadow-lg rounded-4 overflow-hidden">
            <div class="modal-header text-white py-2.5 px-3" style="background: var(--md-blue-deep, #0A2A66); border-bottom: 2px solid var(--md-teal-clinical, #19B7A5);">
                <div class="d-flex align-items-center gap-2">
                    <i class="bi bi-cloud-arrow-up-fill text-teal fs-5"></i>
                    <div>
                        <h6 class="modal-title fw-bold text-white mb-0">Subir Archivos al Expediente</h6>
                        <small class="text-white-50" style="font-size:0.72rem;">Carga m&uacute;ltiple &middot; M&aacute;ximo 10 MB por archivo &middot; PDF, JPG, PNG, WEBP, DOC, DOCX</small>
                    </div>
                </div>
                <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Cerrar"></button>
            </div>
            <div class="modal-body p-3 p-md-4 bg-white">
                <form id="formSubirArchivosExp" onsubmit="enviarArchivosMultiplesExp(event)">
                    <div class="row g-3 mb-3">
                        <div class="col-12 col-md-5">
                            <label for="selCategoriaArchivoExp" class="form-label small fw-bold text-dark mb-1">Categor&iacute;a en B&oacute;veda</label>
                            <select id="selCategoriaArchivoExp" name="categoria" class="form-select form-select-sm">
                                <option value="OTROS" selected>Otros archivos (PDF / Documentos / Im&aacute;genes)</option>
                                <option value="LAB">Laboratorio Cl&iacute;nico</option>
                                <option value="PACS">Imagenolog&iacute;a / PACS</option>
                                <option value="LEGAL">Legal / Documentaci&oacute;n</option>
                            </select>
                        </div>
                        <div class="col-12 col-md-7">
                            <label for="iptDescArchivoExp" class="form-label small fw-bold text-dark mb-1">Nota o Descripci&oacute;n breve (opcional)</label>
                            <input type="text" id="iptDescArchivoExp" name="descripcion" class="form-control form-control-sm" placeholder="Ej: Biometr&iacute;a hem&aacute;tica externa, interconsulta, reporte PDF...">
                        </div>
                    </div>

                    <div id="dropzoneArchivosExp" class="exp-upload-dropzone mb-3" onclick="document.getElementById('iptArchivosMultiExp').click()">
                        <i class="bi bi-file-earmark-arrow-up fs-1 text-teal d-block mb-1"></i>
                        <div class="fw-bold text-dark small">Arrastra uno o varios archivos aqu&iacute;, o haz clic para seleccionar</div>
                        <div class="text-muted" style="font-size:0.74rem;">Permitidos: PDF, JPG, PNG, WEBP, DOC, DOCX &middot; L&iacute;mite estricto: 10 MB por archivo</div>
                    </div>
                    <input type="file" id="iptArchivosMultiExp" class="d-none" multiple accept=".pdf,.jpg,.jpeg,.png,.webp,.doc,.docx">

                    <div id="colaArchivosExp" class="d-flex flex-column gap-2 mb-3"></div>

                    <div class="d-flex justify-content-end gap-2 pt-2 border-top">
                        <button type="button" class="btn btn-sm btn-light rounded-pill px-3 border fw-semibold" data-bs-dismiss="modal">Cancelar</button>
                        <button type="submit" id="btnConfirmarSubidaArch" class="btn btn-sm btn-primary rounded-pill px-4 fw-bold" style="background:#0f766e;border-color:#0f766e;" disabled>
                            <i class="bi bi-cloud-upload me-1"></i>Subir Seleccionados
                        </button>
                    </div>
                </form>
            </div>
        </div>
    </div>
</div>

<!-- MODAL LIGHTBOX: PREVISUALIZACIÓN SEGURA DE ARCHIVO (PROXY NOM-004) -->
<div class="modal fade" id="modalLightboxArchivoExp" tabindex="-1" aria-hidden="true" style="z-index: 105530 !important;">
    <div class="modal-dialog modal-dialog-centered modal-xl">
        <div class="modal-content border-0 shadow-lg rounded-4 overflow-hidden">
            <div class="modal-header text-white py-2.5 px-3" style="background: var(--md-blue-deep, #0A2A66); border-bottom: 2px solid var(--md-teal-clinical, #19B7A5);">
                <h6 class="modal-title fw-bold text-white mb-0 text-truncate" id="lightboxArchivoTitulo">Vista Previa de Archivo</h6>
                <div class="d-flex align-items-center gap-2 ms-auto">
                    <a id="lightboxArchivoDescarga" href="#" target="_blank" class="btn btn-xs btn-outline-light rounded-pill px-2.5 py-0.5 fw-semibold">
                        <i class="bi bi-download me-1"></i>Descargar
                    </a>
                    <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Cerrar"></button>
                </div>
            </div>
            <div class="modal-body p-3 bg-light text-center" id="lightboxArchivoBody"></div>
        </div>
    </div>
</div>
    </div>
HTML

    print <<'JS';
<script>
    let canvasModPac, ctxModPac, canvasModMed, ctxModMed;
    let isDrawModPac = false, isDrawModMed = false;

    function getPacienteIdConsentimientos() {
        const f = document.getElementById('formNuevoConsentimientoExp');
        return f ? (f.querySelector('input[name="id_paciente"]')?.value || '') : '';
    }

    function ajustarTipoSegunAmbito(ambito) {
        const sel = document.getElementById('modal_exp_tipo');
        if (!sel) return;
        if (ambito === 'USO_QUIROFANO') {
            sel.value = 'CIRUGIA_MAYOR';
        } else {
            sel.value = 'CONSULTA_PROCEDIMIENTO';
        }
    }

    let dtConsentimientosHub = null;
    let consItemsCache = [];
    let consFiltroActivo = 'todos';

    function getConsRbacFlags() {
        const el = document.getElementById('consRbacConfig');
        return {
            canCreate: el ? el.dataset.canCreate === '1' : false,
            canUpdate: el ? el.dataset.canUpdate === '1' : false,
            canDelete: el ? el.dataset.canDelete === '1' : false
        };
    }

    function escapeConsHtml(str) {
        return String(str ?? '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    function esConsentimientoFirmadoPaciente(c) {
        return Boolean(c && c.firmas && c.firmas.paciente && String(c.firmas.paciente).trim() !== '');
    }

    function esProcedimientoMedicoCons(c) {
        if (!c) return false;
        const t = String(c.tipo || '').toUpperCase();
        return ['CONSULTA_PROCEDIMIENTO', 'CIRUGIA_MAYOR', 'ANESTESIA', 'HEMODERIVADOS'].includes(t);
    }

    function seleccionarFiltroCons(filtro, btn) {
        consFiltroActivo = filtro || 'todos';
        document.querySelectorAll('#consFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
        if (btn) btn.classList.add('active');
        renderConsentimientosDataTable();
    }

    function renderConsentimientosDataTable() {
        const pacId = getPacienteIdConsentimientos();
        const rbac = getConsRbacFlags();

        let filtrados = consItemsCache.slice();
        if (consFiltroActivo === 'firmados') {
            filtrados = filtrados.filter(esConsentimientoFirmadoPaciente);
        } else if (consFiltroActivo === 'procedimientos') {
            filtrados = filtrados.filter(esProcedimientoMedicoCons);
        }

        const lblResumen = document.getElementById('lblConsResumenTabla');
        if (lblResumen) {
            lblResumen.textContent = `${filtrados.length} ${filtrados.length === 1 ? 'documento visible' : 'documentos visibles'}`;
        }

        if (window.jQuery && $.fn.DataTable && $.fn.DataTable.isDataTable('#tablaConsentimientosHub')) {
            $('#tablaConsentimientosHub').DataTable().destroy();
            dtConsentimientosHub = null;
        }

        const exportSlot = document.getElementById('consExportSlot');
        if (exportSlot) exportSlot.innerHTML = '';

        const tbody = document.getElementById('tbodyConsentimientosHub');
        if (!tbody) return;

        if (filtrados.length === 0) {
            const btnEmitir = rbac.canCreate
                ? `<button type="button" class="exp-btn-tier-primary mt-2" onclick="abrirModalNuevoConsentimientoExp()"><i class="bi bi-plus-circle-fill"></i><span>Emitir Consentimiento</span></button>`
                : '';
            const msgVacio = consItemsCache.length === 0
                ? 'Este paciente no cuenta con procedimientos invasivos ni documentos legales registrados.'
                : 'No hay documentos que coincidan con el filtro seleccionado.';
            tbody.innerHTML = `
                <tr>
                    <td colspan="8" class="text-center py-4 text-muted">
                        <i class="bi bi-file-earmark-check fs-2 text-muted opacity-50 d-block mb-2"></i>
                        <div class="fw-semibold text-dark mb-1">Sin Consentimientos Informados</div>
                        <div class="small text-muted mb-2">${msgVacio}</div>
                        ${btnEmitir}
                    </td>
                </tr>
            `;
            return;
        }

        const rowsHtml = filtrados.map(c => {
            const cid = String(c.id_consentimiento || '');
            const cidEsc = escapeConsHtml(cid);
            const cidUri = encodeURIComponent(cid);

            const esQuirofano = (c.ambito_uso === 'USO_QUIROFANO' || c.tipo === 'CIRUGIA_MAYOR' || c.tipo === 'ANESTESIA');
            const badgeAmbito = esQuirofano
                ? '<span class="exp-pill-badge exp-pill-indigo"><i class="bi bi-heart-pulse"></i>Quir&oacute;fano</span>'
                : '<span class="exp-pill-badge exp-pill-navy"><i class="bi bi-hospital"></i>Consulta</span>';

            let badgeTipo = '<span class="exp-pill-badge exp-pill-slate">General</span>';
            if (c.tipo === 'CIRUGIA_MAYOR') {
                badgeTipo = '<span class="exp-pill-badge exp-pill-rose"><i class="bi bi-heart-pulse"></i>Cirug&iacute;a Mayor</span>';
            } else if (c.tipo === 'ANESTESIA') {
                badgeTipo = '<span class="exp-pill-badge exp-pill-cyan"><i class="bi bi-lungs"></i>Anestesia</span>';
            } else if (c.tipo === 'HEMODERIVADOS') {
                badgeTipo = '<span class="exp-pill-badge exp-pill-amber"><i class="bi bi-droplet"></i>Hemoderivados</span>';
            } else if (c.tipo === 'CONSULTA_PROCEDIMIENTO') {
                badgeTipo = '<span class="exp-pill-badge exp-pill-teal"><i class="bi bi-file-medical"></i>Procedimiento</span>';
            }

            const esUtilizado = (Number(c.utilizado) === 1 || Boolean(c.id_consulta) || Boolean(c.id_cirugia));
            const semaforoUso = esUtilizado
                ? '<span class="exp-pill-badge exp-pill-emerald"><i class="bi bi-check-circle-fill"></i>Utilizado</span>'
                : '<span class="exp-pill-badge exp-pill-amber"><i class="bi bi-clock-history"></i>Disponible</span>';

            const nextFlag = esUtilizado ? 0 : 1;
            const toggleLabel = esUtilizado ? 'Liberar' : 'Marcar uso';
            const toggleIcon = esUtilizado ? 'bi-arrow-counterclockwise' : 'bi-check2-circle';

            const btnToggle = rbac.canUpdate
                ? `<button type="button" class="exp-action-pill is-toggle" data-cid="${cidEsc}" data-next-flag="${nextFlag}" onclick="toggleUsoConsentimiento(this)" title="${toggleLabel}"><i class="bi ${toggleIcon}"></i><span>${toggleLabel}</span></button>`
                : '';

            const btnRevocar = rbac.canDelete
                ? `<button type="button" class="exp-action-pill is-delete" data-cid="${cidEsc}" onclick="revocarConsentimiento(this)" title="Revocar consentimiento"><i class="bi bi-trash3"></i><span>Revocar</span></button>`
                : '';

            return `
                <tr>
                    <td><span class="exp-folio-code">${cidEsc}</span></td>
                    <td>
                        <div class="fw-semibold">${escapeConsHtml(c.fecha || '--')}</div>
                        <div class="text-muted small">${escapeConsHtml(c.hora || '')} hrs</div>
                    </td>
                    <td>${badgeAmbito}</td>
                    <td>${badgeTipo}</td>
                    <td>
                        <div class="exp-proc-title">${escapeConsHtml(c.procedimiento || 'Procedimiento')}</div>
                        <div class="exp-proc-sub" title="${escapeConsHtml(c.objetivo || '')}">${escapeConsHtml(c.objetivo || '')}</div>
                    </td>
                    <td>${escapeConsHtml(c.nombre_medico || 'Médico Asignado')}</td>
                    <td>${semaforoUso}</td>
                    <td class="text-end">
                        <div class="exp-action-group">
                            <a href="../api/imprimir_consentimiento_api.pl?id_consentimiento=${cidUri}&id_paciente=${encodeURIComponent(pacId)}" target="_blank" class="exp-action-pill is-view" title="Ver o imprimir PDF">
                                <i class="bi bi-file-pdf"></i><span>Ver / PDF</span>
                            </a>
                            ${btnToggle}
                            ${btnRevocar}
                        </div>
                    </td>
                </tr>
            `;
        }).join('');

        tbody.innerHTML = rowsHtml;

        if (window.jQuery && $.fn.DataTable) {
            dtConsentimientosHub = $('#tablaConsentimientosHub').DataTable({
                deferRender: true,
                pageLength: 10,
                order: [[1, 'desc']],
                language: { url: 'https://cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
                dom: 'Brt<"exp-dt-footer d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
                columnDefs: [
                    { orderable: false, searchable: false, targets: 7 }
                ],
                buttons: {
                    dom: {
                        container: { className: 'dt-buttons exp-export-toolbar' },
                        button: { className: 'exp-btn-export' }
                    },
                    buttons: [
                        {
                            extend: 'copy',
                            text: '<i class="bi bi-clipboard"></i><span class="d-none d-md-inline">Copiar</span>',
                            titleAttr: 'Copiar al portapapeles',
                            exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] }
                        },
                        {
                            extend: 'excel',
                            text: '<i class="bi bi-file-earmark-excel"></i><span class="d-none d-md-inline">Excel</span>',
                            titleAttr: 'Exportar a Excel',
                            title: 'Expediente Legal y Consentimientos',
                            exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] }
                        },
                        {
                            extend: 'pdf',
                            text: '<i class="bi bi-file-earmark-pdf"></i><span class="d-none d-md-inline">PDF</span>',
                            titleAttr: 'Exportar a PDF',
                            title: 'Expediente Legal y Consentimientos',
                            exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] }
                        },
                        {
                            extend: 'print',
                            text: '<i class="bi bi-printer"></i><span class="d-none d-md-inline">Imprimir</span>',
                            titleAttr: 'Imprimir listado',
                            title: 'Expediente Legal y Consentimientos',
                            exportOptions: { columns: [0, 1, 2, 3, 4, 5, 6] }
                        }
                    ]
                }
            });

            dtConsentimientosHub.buttons().container().appendTo('#consExportSlot');

            const inputBusq = document.getElementById('consBuscadorLocal');
            if (inputBusq && inputBusq.value) {
                dtConsentimientosHub.search(inputBusq.value).draw();
            }
        }
    }

    document.addEventListener('input', function (e) {
        if (e.target && e.target.id === 'consBuscadorLocal' && dtConsentimientosHub) {
            dtConsentimientosHub.search(e.target.value).draw();
        }
        if (e.target && e.target.id === 'consultasBuscadorLocal') {
            aplicarFiltrosConsultasTab();
        }
        if (e.target && e.target.id === 'finBuscadorLocal') {
            aplicarFiltrosFinanzasTab();
        }
        if (e.target && e.target.id === 'inboxBuscadorLocal') {
            aplicarFiltrosInboxTab();
        }
        if (e.target && e.target.id === 'archBuscadorLocal' && dtArchivosBoveda) {
            dtArchivosBoveda.search(e.target.value).draw();
        }
    });

    // --- CONTROLADOR DE ARCHIVOS & BÓVEDA CLÍNICA (#tab13 · CARGA MÚLTIPLE <=10MB · SOLO MÉDICO) ---
    const MAX_ARCHIVO_BYTES = 10 * 1024 * 1024;
    const EXT_PERMITIDAS_ARCH = ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'doc', 'docx'];
    let dtArchivosBoveda = null;
    let archBovedaCache = [];
    let archFiltroActivo = 'ALL';
    let colaArchivosSubida = [];

    function getArchConfig() {
        const el = document.getElementById('archRbacConfig');
        return {
            idPaciente: el ? (el.dataset.idPaciente || '') : '',
            canUpload:  el ? el.dataset.canUpload === '1' : false,
            canDelete:  el ? el.dataset.canDelete === '1' : false
        };
    }

    function fmtBytesArch(bytes) {
        const b = Number(bytes || 0);
        if (b >= 1048576) return (b / 1048576).toFixed(2) + ' MB';
        if (b >= 1024) return (b / 1024).toFixed(1) + ' KB';
        return b + ' B';
    }

    function badgeModuloArchivo(mod) {
        const m = String(mod || 'OTROS').toUpperCase();
        const map = {
            OTROS:  ['exp-pill-teal',    'bi-paperclip',           'Otros archivos'],
            PACS:   ['exp-pill-cyan',    'bi-camera-video',        'PACS'],
            LAB:    ['exp-pill-indigo',  'bi-eyedropper',          'Laboratorio'],
            RECETA: ['exp-pill-emerald', 'bi-prescription2',       'Receta'],
            ODONTO: ['exp-pill-navy',    'bi-diagram-3',           'Odontograma'],
            LEGAL:  ['exp-pill-amber',   'bi-file-earmark-check',  'Legal'],
            SOAP:   ['exp-pill-slate',   'bi-journal-medical',     'Nota SOAP']
        };
        const cfg = map[m] || map.OTROS;
        return `<span class="exp-pill-badge ${cfg[0]}"><i class="bi ${cfg[1]}"></i>${cfg[2]}</span>`;
    }

    function seleccionarFiltroArchivos(filtro, btn) {
        archFiltroActivo = filtro || 'ALL';
        document.querySelectorAll('#archFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
        if (btn) btn.classList.add('active');
        renderArchivosBovedaTable();
    }

    async function cargarArchivosBovedaTab() {
        const cfg = getArchConfig();
        const tbody = document.getElementById('tbodyArchivosBoveda');
        if (!cfg.idPaciente || !tbody) return;
        try {
            const res = await fetch(`../api/boveda_paciente_api.pl?accion=list&id_paciente=${encodeURIComponent(cfg.idPaciente)}`, { credentials: 'same-origin' });
            const data = await res.json();
            archBovedaCache = (data && data.ok && Array.isArray(data.documentos)) ? data.documentos : [];

            const counts = { ALL: archBovedaCache.length, OTROS: 0, PACS: 0, LAB: 0, RECETA: 0, ODONTO: 0, LEGAL: 0, SOAP: 0 };
            archBovedaCache.forEach(d => {
                const k = String(d.modulo_origen || 'OTROS').toUpperCase();
                if (Object.prototype.hasOwnProperty.call(counts, k)) counts[k]++;
            });
            Object.keys(counts).forEach(k => {
                const el = document.getElementById('cntArch' + k);
                if (el) el.textContent = String(counts[k]);
            });

            renderArchivosBovedaTable();
        } catch (err) {
            console.error('[OSpulso::Archivos] Error al cargar bóveda:', err);
            tbody.innerHTML = '<tr><td colspan="5" class="text-center text-danger py-4">Error al conectar con la bóveda de archivos.</td></tr>';
        }
    }

    function renderArchivosBovedaTable() {
        const cfg = getArchConfig();
        const filtrados = archFiltroActivo === 'ALL'
            ? archBovedaCache.slice()
            : archBovedaCache.filter(d => String(d.modulo_origen || '').toUpperCase() === archFiltroActivo);

        const lbl = document.getElementById('lblArchResumenTabla');
        if (lbl) lbl.textContent = `${filtrados.length} ${filtrados.length === 1 ? 'archivo visible' : 'archivos visibles'}`;

        if (window.jQuery && $.fn.DataTable && $.fn.DataTable.isDataTable('#tablaArchivosBoveda')) {
            $('#tablaArchivosBoveda').DataTable().destroy();
            dtArchivosBoveda = null;
        }
        const slot = document.getElementById('archExportSlot');
        if (slot) slot.innerHTML = '';

        const tbody = document.getElementById('tbodyArchivosBoveda');
        if (!tbody) return;

        if (filtrados.length === 0) {
            const btnUp = cfg.canUpload
                ? '<button type="button" class="exp-btn-tier-primary mt-2" onclick="abrirModalSubirArchivosExp()"><i class="bi bi-cloud-arrow-up-fill"></i><span>Subir Archivos</span></button>'
                : '';
            tbody.innerHTML = `<tr><td colspan="5" class="text-center py-4 text-muted"><i class="bi bi-folder2-open fs-2 opacity-50 d-block mb-2"></i><div class="fw-semibold text-dark mb-1">Sin archivos en esta categoría</div>${btnUp}</td></tr>`;
            return;
        }

        tbody.innerHTML = filtrados.map((d, idx) => {
            const urlVer = d.url_recurso || '';
            const urlDesc = d.url_descarga || urlVer;
            const mime = String(d.mime_type || '');
            const idDoc = escapeConsHtml(d.id_doc || d.folio_origen || '');
            const titEsc = escapeConsHtml(d.titulo || 'Documento');
            const resEsc = escapeConsHtml(d.resumen_clinico || '');
            const medEsc = escapeConsHtml(d.medico_responsable || '--');
            const fecEsc = escapeConsHtml(d.fecha_documento || '--');

            const esDescargable = Boolean(urlDesc && (urlDesc.includes('archivos_paciente_api.pl') || urlDesc.includes('imprimir_')));
            const esTabInterno = Boolean(urlVer && urlVer.includes('render_expediente_clinico.pl') && urlVer.includes('#tab10'));

            const btnVer = esTabInterno
                ? `<button type="button" class="exp-action-pill is-view" onclick="swTab('tab10')"><i class="bi bi-journal-medical"></i><span>Ir a Consultas</span></button>`
                : (urlVer
                    ? `<button type="button" class="exp-action-pill is-view" data-url="${escapeConsHtml(urlVer)}" data-desc="${escapeConsHtml(urlDesc)}" data-mime="${escapeConsHtml(mime)}" data-titulo="${titEsc}" onclick="abrirLightboxArchivoExp(this)"><i class="bi bi-eye-fill"></i><span>Ver</span></button>`
                    : `<span class="exp-pill-badge exp-pill-slate">&Iacute;ndice</span>`);
            const btnDesc = esDescargable
                ? `<a href="${escapeConsHtml(urlDesc)}" target="_blank" class="exp-action-pill is-toggle" title="Descargar"><i class="bi bi-download"></i><span>Descargar</span></a>`
                : '';
            const btnDel = (cfg.canDelete && Number(d.es_eliminable) === 1)
                ? `<button type="button" class="exp-action-pill is-delete" data-id-archivo="${idDoc}" data-titulo="${titEsc}" onclick="eliminarArchivoExpediente(this)" title="Eliminar archivo (Solo Médico)"><i class="bi bi-trash3"></i><span>Eliminar</span></button>`
                : '';

            return `
                <tr>
                    <td>${badgeModuloArchivo(d.modulo_origen)}</td>
                    <td>
                        <div class="exp-proc-title">${titEsc}</div>
                        <div class="exp-proc-sub" title="${resEsc}">${resEsc}</div>
                    </td>
                    <td>${fecEsc}</td>
                    <td><span class="small text-muted">${medEsc}</span></td>
                    <td class="text-end">
                        <div class="exp-action-group">
                            ${btnVer}
                            ${btnDesc}
                            ${btnDel}
                        </div>
                    </td>
                </tr>
            `;
        }).join('');

        if (window.jQuery && $.fn.DataTable) {
            dtArchivosBoveda = $('#tablaArchivosBoveda').DataTable({
                deferRender: true,
                pageLength: 10,
                order: [[2, 'desc']],
                language: { url: 'https://cdn.datatables.net/plug-ins/1.13.6/i18n/es-MX.json' },
                dom: 'Brt<"exp-dt-footer d-flex flex-column flex-md-row justify-content-between align-items-center gap-2"i p>',
                columnDefs: [{ orderable: false, searchable: false, targets: 4 }],
                buttons: {
                    dom: {
                        container: { className: 'dt-buttons exp-export-toolbar' },
                        button: { className: 'exp-btn-export' }
                    },
                    buttons: [
                        { extend: 'copy', text: '<i class="bi bi-clipboard"></i><span class="d-none d-md-inline">Copiar</span>', titleAttr: 'Copiar', exportOptions: { columns: [0, 1, 2, 3] } },
                        { extend: 'excel', text: '<i class="bi bi-file-earmark-excel"></i><span class="d-none d-md-inline">Excel</span>', titleAttr: 'Excel', exportOptions: { columns: [0, 1, 2, 3] } },
                        { extend: 'pdf', text: '<i class="bi bi-file-earmark-pdf"></i><span class="d-none d-md-inline">PDF</span>', titleAttr: 'PDF', exportOptions: { columns: [0, 1, 2, 3] } },
                        { extend: 'print', text: '<i class="bi bi-printer"></i><span class="d-none d-md-inline">Imprimir</span>', titleAttr: 'Imprimir', exportOptions: { columns: [0, 1, 2, 3] } }
                    ]
                }
            });
            dtArchivosBoveda.buttons().container().appendTo('#archExportSlot');
            const busq = document.getElementById('archBuscadorLocal');
            if (busq && busq.value) dtArchivosBoveda.search(busq.value).draw();
        }
    }

    function abrirModalSubirArchivosExp() {
        colaArchivosSubida = [];
        const f = document.getElementById('formSubirArchivosExp');
        if (f) f.reset();
        renderColaArchivosExp();
        const el = document.getElementById('modalSubirArchivosExp');
        if (el && el.parentNode !== document.body) document.body.appendChild(el);
        if (el && window.bootstrap) bootstrap.Modal.getOrCreateInstance(el).show();
    }

    function agregarArchivosAColaExp(fileList) {
        if (!fileList || !fileList.length) return;
        Array.from(fileList).forEach(file => {
            const parts = String(file.name || '').split('.');
            const ext = parts.length > 1 ? parts.pop().toLowerCase() : '';
            let error = '';
            if (!EXT_PERMITIDAS_ARCH.includes(ext)) {
                error = `Formato .${ext || '?'} no permitido`;
            } else if (file.size > MAX_ARCHIVO_BYTES) {
                error = `Excede 10 MB (${fmtBytesArch(file.size)})`;
            } else if (file.size === 0) {
                error = 'Archivo vacío';
            }
            colaArchivosSubida.push({ file: file, error: error });
        });
        renderColaArchivosExp();
    }

    function quitarArchivoColaExp(idx) {
        colaArchivosSubida.splice(idx, 1);
        renderColaArchivosExp();
    }

    function renderColaArchivosExp() {
        const cont = document.getElementById('colaArchivosExp');
        const btn = document.getElementById('btnConfirmarSubidaArch');
        if (!cont) return;
        const validos = colaArchivosSubida.filter(x => !x.error);
        if (btn) btn.disabled = validos.length === 0;
        if (colaArchivosSubida.length === 0) {
            cont.innerHTML = '';
            return;
        }
        cont.innerHTML = colaArchivosSubida.map((item, i) => `
            <div class="exp-upload-queue-item ${item.error ? 'is-invalid-file' : ''}">
                <div class="d-flex align-items-center gap-2 min-w-0">
                    <i class="bi ${item.error ? 'bi-exclamation-circle-fill text-danger' : 'bi-file-earmark-check text-teal'}"></i>
                    <span class="fw-semibold text-truncate">${escapeConsHtml(item.file.name)}</span>
                    <span class="text-muted">(${fmtBytesArch(item.file.size)})</span>
                    ${item.error ? `<span class="badge bg-danger-subtle text-danger">${escapeConsHtml(item.error)}</span>` : ''}
                </div>
                <button type="button" class="btn btn-xs btn-outline-secondary rounded-pill px-2 py-0" onclick="quitarArchivoColaExp(${i})">&times;</button>
            </div>
        `).join('');
    }

    async function enviarArchivosMultiplesExp(e) {
        e.preventDefault();
        const cfg = getArchConfig();
        const validos = colaArchivosSubida.filter(x => !x.error);
        if (!cfg.idPaciente || validos.length === 0) return;

        const fd = new FormData();
        fd.append('accion', 'upload');
        fd.append('id_paciente', cfg.idPaciente);
        fd.append('categoria', document.getElementById('selCategoriaArchivoExp')?.value || 'OTROS');
        fd.append('descripcion', document.getElementById('iptDescArchivoExp')?.value || '');
        validos.forEach(item => fd.append('archivos', item.file, item.file.name));

        const btn = document.getElementById('btnConfirmarSubidaArch');
        if (btn) btn.disabled = true;

        try {
            const res = await fetch('../api/archivos_paciente_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' });
            const data = await res.json();
            if (data.ok) {
                const modalEl = document.getElementById('modalSubirArchivosExp');
                if (modalEl && window.bootstrap) bootstrap.Modal.getOrCreateInstance(modalEl).hide();
                Swal.fire({ title: 'Archivos cargados', text: data.msg || 'Subida completada.', icon: 'success', timer: 2000, showConfirmButton: false });
                await cargarArchivosBovedaTab();
            } else {
                Swal.fire('No se pudo subir', data.error || data.msg || 'Verifica permisos o formato de archivo.', 'warning');
            }
        } catch (err) {
            console.error('[OSpulso::Archivos] Error en subida múltiple:', err);
            Swal.fire('Error de conexión', 'No se pudo completar la carga de archivos.', 'error');
        } finally {
            if (btn) btn.disabled = false;
        }
    }

    function abrirLightboxArchivoExp(btn) {
        const url  = btn?.dataset?.url || '';
        const desc = btn?.dataset?.desc || url;
        const mime = String(btn?.dataset?.mime || '');
        const tit  = btn?.dataset?.titulo || 'Vista Previa';
        if (!url) return;

        const elTit = document.getElementById('lightboxArchivoTitulo');
        const elDesc = document.getElementById('lightboxArchivoDescarga');
        const elBody = document.getElementById('lightboxArchivoBody');
        const esVisorExterno = url.includes('render_visor_');
        if (elTit) elTit.textContent = tit;
        if (elDesc) {
            elDesc.href = desc;
            elDesc.innerHTML = esVisorExterno
                ? '<i class="bi bi-box-arrow-up-right me-1"></i>Abrir en pestaña'
                : '<i class="bi bi-download me-1"></i>Descargar';
        }
        if (elBody) {
            if (mime.startsWith('image/')) {
                elBody.innerHTML = `<img src="${escapeConsHtml(url)}" alt="${escapeConsHtml(tit)}" class="exp-lightbox-img">`;
            } else if (mime === 'application/pdf' || url.includes('imprimir_') || esVisorExterno) {
                elBody.innerHTML = `<iframe src="${escapeConsHtml(url)}" class="exp-lightbox-frame" title="${escapeConsHtml(tit)}"></iframe>`;
            } else {
                elBody.innerHTML = `<div class="py-5"><i class="bi bi-file-earmark-word fs-1 text-primary d-block mb-2"></i><p class="small text-muted mb-3">Este formato de documento se abre mejor descargándolo en tu equipo.</p><a href="${escapeConsHtml(desc)}" target="_blank" class="btn btn-primary rounded-pill px-4"><i class="bi bi-download me-1"></i>Descargar ${escapeConsHtml(tit)}</a></div>`;
            }
        }
        const modalEl = document.getElementById('modalLightboxArchivoExp');
        if (modalEl && modalEl.parentNode !== document.body) document.body.appendChild(modalEl);
        if (modalEl && !modalEl.dataset.cleanupBound) {
            modalEl.dataset.cleanupBound = '1';
            modalEl.addEventListener('hidden.bs.modal', function () {
                const b = document.getElementById('lightboxArchivoBody');
                if (b) b.innerHTML = '';
            });
        }
        if (modalEl && window.bootstrap) bootstrap.Modal.getOrCreateInstance(modalEl).show();
    }

    async function eliminarArchivoExpediente(btn) {
        const cfg = getArchConfig();
        const idArch = btn?.dataset?.idArchivo || '';
        const tit = btn?.dataset?.titulo || idArch;
        if (!cfg.idPaciente || !idArch) return;

        const conf = await Swal.fire({
            title: '¿Eliminar archivo del expediente?',
            text: `Se eliminará "${tit}" de forma permanente (acción exclusiva de Médico).`,
            icon: 'warning',
            showCancelButton: true,
            confirmButtonText: 'Sí, eliminar',
            cancelButtonText: 'Cancelar',
            confirmButtonColor: '#be123c'
        });
        if (!conf.isConfirmed) return;

        const fd = new FormData();
        fd.append('accion', 'delete');
        fd.append('id_paciente', cfg.idPaciente);
        fd.append('id_archivo', idArch);

        try {
            const res = await fetch('../api/archivos_paciente_api.pl', { method: 'POST', body: fd, credentials: 'same-origin' });
            const data = await res.json();
            if (data.ok) {
                Swal.fire({ title: 'Eliminado', text: data.msg || 'Archivo eliminado.', icon: 'success', timer: 1800, showConfirmButton: false });
                await cargarArchivosBovedaTab();
            } else {
                Swal.fire('Acceso denegado', data.error || 'No se pudo eliminar el archivo.', 'warning');
            }
        } catch (err) {
            console.error('[OSpulso::Archivos] Error al eliminar:', err);
            Swal.fire('Error', 'Error de conexión al eliminar el archivo.', 'error');
        }
    }

    document.addEventListener('DOMContentLoaded', function () {
        const iptFiles = document.getElementById('iptArchivosMultiExp');
        if (iptFiles) {
            iptFiles.addEventListener('change', function () {
                agregarArchivosAColaExp(this.files);
                this.value = '';
            });
        }
        const dz = document.getElementById('dropzoneArchivosExp');
        if (dz) {
            ['dragenter', 'dragover'].forEach(ev => dz.addEventListener(ev, e => { e.preventDefault(); dz.classList.add('is-dragover'); }));
            ['dragleave', 'drop'].forEach(ev => dz.addEventListener(ev, e => { e.preventDefault(); dz.classList.remove('is-dragover'); }));
            dz.addEventListener('drop', e => {
                if (e.dataTransfer && e.dataTransfer.files) agregarArchivosAColaExp(e.dataTransfer.files);
            });
        }
    });

    // --- CONTROLADORES MULTI-TIER GLOBALES (#tab3, #tab10, #tab1, #tab5) ---
    function filtrarSeccionesFicha(sec, btn) {
        document.querySelectorAll('#fichaFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
        if (btn) btn.classList.add('active');
        document.querySelectorAll('#tab3 [data-ficha-sec]').forEach(el => {
            const match = (sec === 'todas' || el.dataset.fichaSec === sec);
            el.classList.toggle('d-none', !match);
        });
    }

    let filtroConsultasEstado = 'todas';
    function filtrarConsultasTab(filtro, btn) {
        filtroConsultasEstado = filtro || 'todas';
        document.querySelectorAll('#consultasFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
        if (btn) btn.classList.add('active');
        aplicarFiltrosConsultasTab();
    }

    function aplicarFiltrosConsultasTab() {
        const q = (document.getElementById('consultasBuscadorLocal')?.value || '').trim().toLowerCase();
        document.querySelectorAll('#tab10 .exp-consulta-item').forEach(item => {
            const okFiltro =
                filtroConsultasEstado === 'todas' ||
                (filtroConsultasEstado === 'cita' && item.dataset.conCita === '1') ||
                (filtroConsultasEstado === 'receta' && item.dataset.conReceta === '1');
            const okTexto = !q || (item.textContent || '').toLowerCase().includes(q);
            item.classList.toggle('d-none', !(okFiltro && okTexto));
        });
    }

    let filtroFinanzasEstado = 'todos';
    function filtrarFinanzasTab(filtro, btn) {
        filtroFinanzasEstado = filtro || 'todos';
        document.querySelectorAll('#finFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
        if (btn) btn.classList.add('active');
        aplicarFiltrosFinanzasTab();
    }

    function aplicarFiltrosFinanzasTab() {
        const q = (document.getElementById('finBuscadorLocal')?.value || '').trim().toLowerCase();
        document.querySelectorAll('#tbEdoCuenta tr').forEach(tr => {
            const tds = tr.querySelectorAll('td');
            if (tds.length < 5) return;
            const cargoTxt = (tds[3].textContent || '').replace(/[^\d.]/g, '');
            const abonoTxt = (tds[4].textContent || '').replace(/[^\d.]/g, '');
            const esCargo = parseFloat(cargoTxt) > 0;
            const esAbono = parseFloat(abonoTxt) > 0;
            const okFiltro =
                filtroFinanzasEstado === 'todos' ||
                (filtroFinanzasEstado === 'cargos' && esCargo) ||
                (filtroFinanzasEstado === 'abonos' && esAbono);
            const okTexto = !q || (tr.textContent || '').toLowerCase().includes(q);
            tr.classList.toggle('d-none', !(okFiltro && okTexto));
        });
    }

    let filtroInboxEstado = 'todos';
    function filtrarInboxTab(filtro, btn) {
        filtroInboxEstado = filtro || 'todos';
        document.querySelectorAll('#inboxFiltroPills .exp-mt-filter-pill').forEach(p => p.classList.remove('active'));
        if (btn) btn.classList.add('active');
        aplicarFiltrosInboxTab();
    }

    function aplicarFiltrosInboxTab() {
        const q = (document.getElementById('inboxBuscadorLocal')?.value || '').trim().toLowerCase();
        document.querySelectorAll('#tab5 .exp-inbox-item').forEach(item => {
            const hasAdj = item.dataset.hasAdjunto === '1';
            const okFiltro =
                filtroInboxEstado === 'todos' ||
                (filtroInboxEstado === 'adjunto' && hasAdj) ||
                (filtroInboxEstado === 'sin_adjunto' && !hasAdj);
            const okTexto = !q || (item.textContent || '').toLowerCase().includes(q);
            item.classList.toggle('d-none', !(okFiltro && okTexto));
        });
    }

    function abrirMensajeDesdeCard(btn) {
        const card = btn ? btn.closest('.exp-inbox-item') : null;
        if (!card || typeof verDetalleMensaje !== 'function') return;
        const ds = card.dataset;
        verDetalleMensaje(ds.msgId || '', ds.msgAsunto || '', ds.msgFecha || '', ds.msgCuerpo || '', ds.msgCat || 'General', ds.msgAdj || 'Ninguno');
    }

    document.addEventListener('DOMContentLoaded', function () {
        // Contadores iniciales de Consultas (#tab10)
        const cItems = Array.from(document.querySelectorAll('#tab10 .exp-consulta-item'));
        const elCita = document.getElementById('cntConsConCita');
        const elRec = document.getElementById('cntConsConReceta');
        if (elCita) elCita.textContent = String(cItems.filter(i => i.dataset.conCita === '1').length);
        if (elRec) elRec.textContent = String(cItems.filter(i => i.dataset.conReceta === '1').length);

        // Contadores iniciales de Inbox (#tab5)
        const iItems = Array.from(document.querySelectorAll('#tab5 .exp-inbox-item'));
        const adjCnt = iItems.filter(i => i.dataset.hasAdjunto === '1').length;
        const elAdj = document.getElementById('cntInboxAdj');
        const elTxt = document.getElementById('cntInboxTexto');
        if (elAdj) elAdj.textContent = String(adjCnt);
        if (elTxt) elTxt.textContent = String(iItems.length - adjCnt);

        // Sincronizar Tier 1 según el tab activo inicial (hash o tab2)
        const activeSec = document.querySelector('.sdm-tab-sec:not(.d-none)');
        if (activeSec && typeof syncMultiTierHeader === 'function') {
            syncMultiTierHeader(activeSec.id);
        }
    });

    async function toggleUsoConsentimiento(btn) {
        const pacId = getPacienteIdConsentimientos();
        const cid = btn?.dataset?.cid || '';
        const nextFlag = btn?.dataset?.nextFlag ?? '1';
        if (!pacId || !cid) return;

        const formData = new FormData();
        formData.append('accion', 'marcar_uso');
        formData.append('id_paciente', pacId);
        formData.append('id_consentimiento', cid);
        formData.append('utilizado', nextFlag);

        try {
            const res = await fetch('../api/consentimientos_api.pl', { method: 'POST', body: formData });
            const data = await res.json();
            if (data.ok) {
                await cargarConsentimientosHub();
            } else {
                Swal.fire('Sin permiso o error', data.error || 'No se pudo actualizar el estado.', 'warning');
            }
        } catch (err) {
            console.error('Error al actualizar uso de consentimiento', err);
            Swal.fire('Error', 'No se pudo conectar con el servidor.', 'error');
        }
    }

    async function revocarConsentimiento(btn) {
        const pacId = getPacienteIdConsentimientos();
        const cid = btn?.dataset?.cid || '';
        if (!pacId || !cid) return;

        const conf = await Swal.fire({
            title: '¿Revocar consentimiento?',
            text: `Se revocará y eliminará el folio ${cid} del repositorio del paciente.`,
            icon: 'warning',
            showCancelButton: true,
            confirmButtonText: 'Sí, revocar',
            cancelButtonText: 'Cancelar',
            confirmButtonColor: '#be123c'
        });
        if (!conf.isConfirmed) return;

        const formData = new FormData();
        formData.append('accion', 'delete');
        formData.append('id_paciente', pacId);
        formData.append('id_consentimiento', cid);

        try {
            const res = await fetch('../api/consentimientos_api.pl', { method: 'POST', body: formData });
            const data = await res.json();
            if (data.ok) {
                Swal.fire({ title: 'Revocado', text: data.msg || 'Consentimiento revocado.', icon: 'success', timer: 1800, showConfirmButton: false });
                await cargarConsentimientosHub();
            } else {
                Swal.fire('Acceso denegado', data.error || 'No fue posible revocar el documento.', 'warning');
            }
        } catch (err) {
            console.error('Error al revocar consentimiento', err);
            Swal.fire('Error', 'No se pudo conectar con el servidor.', 'error');
        }
    }

    async function cargarConsentimientosHub() {
        const tbody = document.getElementById('tbodyConsentimientosHub');
        if (!tbody) return;
        const pacId = getPacienteIdConsentimientos();
        if (!pacId) return;

        try {
            const res = await fetch(`../api/consentimientos_api.pl?accion=list&id_paciente=${encodeURIComponent(pacId)}`);
            const data = await res.json();

            consItemsCache = (data.ok && Array.isArray(data.consentimientos)) ? data.consentimientos : [];

            const firmadosCount = consItemsCache.filter(esConsentimientoFirmadoPaciente).length;
            const procCount = consItemsCache.filter(esProcedimientoMedicoCons).length;

            const kTotal = document.getElementById('kpi-cons-total');
            const kFirm = document.getElementById('kpi-cons-firmados');
            const kProc = document.getElementById('kpi-cons-procedimientos');
            if (kTotal) kTotal.textContent = String(consItemsCache.length);
            if (kFirm) kFirm.textContent = String(firmadosCount);
            if (kProc) kProc.textContent = String(procCount);

            renderConsentimientosDataTable();
        } catch (e) {
            console.error("Error al cargar consentimientos", e);
            tbody.innerHTML = `<tr><td colspan="8" class="text-center text-danger py-4">Error al conectar con el repositorio de consentimientos.</td></tr>`;
        }
    }

    function abrirModalNuevoConsentimientoExp() {
        const form = document.getElementById('formNuevoConsentimientoExp');
        if (form) {
            form.reset();
            const radConsulta = document.getElementById('modal_exp_ambito_consulta');
            if (radConsulta) radConsulta.checked = true;
            ajustarTipoSegunAmbito('USO_CONSULTA');
        }
        hasDrawModPac = false;
        hasDrawModMed = false;
        limpiarCanvasModal('paciente');
        limpiarCanvasModal('medico');

        const modalEl = document.getElementById('modalNuevoConsentimientoExp');
        const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
        modal.show();

        setTimeout(initCanvasModalFirmas, 250);
    }

    function initCanvasModalFirmas() {
        canvasModPac = document.getElementById('canvas-modal-paciente');
        if (canvasModPac) {
            ctxModPac = canvasModPac.getContext('2d');
            bindCanvasModalEvents(canvasModPac, ctxModPac, 'paciente');
        }
        canvasModMed = document.getElementById('canvas-modal-medico');
        if (canvasModMed) {
            ctxModMed = canvasModMed.getContext('2d');
            bindCanvasModalEvents(canvasModMed, ctxModMed, 'medico');
        }
    }

    let hasDrawModPac = false, hasDrawModMed = false;

    function bindCanvasModalEvents(canvas, ctx, tipo) {
        ctx.lineWidth = 2;
        ctx.strokeStyle = '#0A2A66';
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';

        if (canvas.dataset.sigBound === '1') return;
        canvas.dataset.sigBound = '1';

        const getPos = (e) => {
            const rect = canvas.getBoundingClientRect();
            const src = (e.touches && e.touches.length) ? e.touches[0]
                      : (e.changedTouches && e.changedTouches.length) ? e.changedTouches[0]
                      : e;
            const scaleX = rect.width > 0 ? (canvas.width / rect.width) : 1;
            const scaleY = rect.height > 0 ? (canvas.height / rect.height) : 1;
            return {
                x: (src.clientX - rect.left) * scaleX,
                y: (src.clientY - rect.top) * scaleY
            };
        };

        const syncHidden = () => {
            if (tipo === 'paciente') {
                const hp = document.getElementById('modal_exp_firma_paciente');
                if (hp && hasDrawModPac) hp.value = canvas.toDataURL('image/png');
            } else {
                const hm = document.getElementById('modal_exp_firma_medico');
                if (hm && hasDrawModMed) hm.value = canvas.toDataURL('image/png');
            }
        };

        const start = (e) => {
            e.preventDefault();
            const pos = getPos(e);
            ctx.beginPath();
            ctx.moveTo(pos.x, pos.y);
            ctx.lineTo(pos.x + 0.1, pos.y + 0.1);
            ctx.stroke();
            if (tipo === 'paciente') {
                isDrawModPac = true;
                hasDrawModPac = true;
            } else {
                isDrawModMed = true;
                hasDrawModMed = true;
            }
            syncHidden();
        };

        const move = (e) => {
            const drawing = (tipo === 'paciente') ? isDrawModPac : isDrawModMed;
            if (!drawing) return;
            e.preventDefault();
            const pos = getPos(e);
            ctx.lineTo(pos.x, pos.y);
            ctx.stroke();
        };

        const stop = () => {
            const drawing = (tipo === 'paciente') ? isDrawModPac : isDrawModMed;
            if (!drawing) return;
            if (tipo === 'paciente') {
                isDrawModPac = false;
            } else {
                isDrawModMed = false;
            }
            syncHidden();
        };

        canvas.addEventListener('mousedown', start);
        canvas.addEventListener('mousemove', move);
        canvas.addEventListener('mouseup', stop);
        window.addEventListener('mouseup', stop);

        canvas.addEventListener('touchstart', start, { passive: false });
        canvas.addEventListener('touchmove', move, { passive: false });
        canvas.addEventListener('touchend', stop);
        window.addEventListener('touchend', stop);
    }

    function limpiarCanvasModal(tipo) {
        if (tipo === 'paciente' && canvasModPac) {
            ctxModPac.clearRect(0, 0, canvasModPac.width, canvasModPac.height);
            hasDrawModPac = false;
            isDrawModPac = false;
            document.getElementById('modal_exp_firma_paciente').value = '';
        } else if (tipo === 'medico' && canvasModMed) {
            ctxModMed.clearRect(0, 0, canvasModMed.width, canvasModMed.height);
            hasDrawModMed = false;
            isDrawModMed = false;
            document.getElementById('modal_exp_firma_medico').value = '';
        }
    }

    async function guardarNuevoConsentimientoExp(e) {
        e.preventDefault();
        if (hasDrawModPac && canvasModPac) {
            const hp = document.getElementById('modal_exp_firma_paciente');
            if (hp) hp.value = canvasModPac.toDataURL('image/png');
        }
        if (hasDrawModMed && canvasModMed) {
            const hm = document.getElementById('modal_exp_firma_medico');
            if (hm) hm.value = canvasModMed.toDataURL('image/png');
        }
        const form = document.getElementById('formNuevoConsentimientoExp');
        const formData = new FormData(form);
        formData.append('accion', 'save');
        const searchParams = new URLSearchParams(formData);

        if (window.Swal) {
            Swal.fire({
                title: 'Sellando Consentimiento',
                text: 'Registrando firmas y asegurando integridad legal NOM-004...',
                allowOutsideClick: false,
                didOpen: () => Swal.showLoading()
            });
        }

        try {
            const res = await fetch('../api/consentimientos_api.pl', {
                method: 'POST',
                headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                body: searchParams
            });
            const data = await res.json();

            if (data.ok) {
                const modalEl = document.getElementById('modalNuevoConsentimientoExp');
                const modal = bootstrap.Modal.getInstance(modalEl);
                if (modal) modal.hide();

                if (window.Swal) {
                    Swal.fire({
                        icon: 'success',
                        title: '¡Consentimiento Sellado!',
                        text: 'El documento ha sido archivado exitosamente en el expediente legal del paciente.',
                        confirmButtonColor: 'var(--sdm-blue)'
                    });
                }
                cargarConsentimientosHub();
            } else {
                if (window.Swal) Swal.fire('Error', data.error || 'No se pudo guardar el consentimiento', 'warning');
                else alert(data.error || 'Error al guardar');
            }
        } catch (err) {
            console.error(err);
            if (window.Swal) Swal.fire('Error', 'Falla de red al conectar con el servidor', 'error');
        }
    }

    async function cargarCirugiasExpediente() {
        const tbody = document.getElementById('tbodyCirugiasExpediente');
        if (!tbody) return;
        const pacId = getPacienteIdConsentimientos();
        if (!pacId) return;

        try {
            const res = await fetch(`../api/quirofano_crud.pl?action=read&id_paciente=${encodeURIComponent(pacId)}`);
            const items = await res.json();

            if (!Array.isArray(items) || items.length === 0) {
                tbody.innerHTML = `
                    <tr>
                        <td colspan="8" class="text-center py-5 text-muted">
                            <i class="bi bi-heart-pulse fs-1 text-muted opacity-40 d-block mb-2"></i>
                            <h6 class="fw-bold text-dark mb-1">Sin Procedimientos Quirúrgicos Registrados</h6>
                            <p class="small text-muted mb-3" style="max-width: 480px; margin: 0 auto;">El paciente no tiene intervenciones en quirófano programadas ni concluidas.</p>
                            <a href="quirofano_kanban.pl" class="btn btn-sm btn-outline-primary rounded-pill px-3 fw-semibold">
                                <i class="bi bi-kanban me-1"></i> Abrir Tablero Quirófano
                            </a>
                        </td>
                    </tr>
                `;
                const kTot = document.getElementById('kpi-qx-total');
                const kFin = document.getElementById('kpi-qx-concluidas');
                const kAct = document.getElementById('kpi-qx-activas');
                if (kTot) kTot.innerText = '0';
                if (kFin) kFin.innerText = '0';
                if (kAct) kAct.innerText = '0';
                return;
            }

            let rowsHtml = '';
            let concluidasCount = 0;
            let activasCount = 0;

            items.forEach(c => {
                if (c.estado === 'Alta' || c.estado === 'Concluida') concluidasCount++;
                else activasCount++;

                let badgeEstado = '<span class="badge bg-secondary-subtle text-secondary border px-2.5 py-1 rounded-pill">Programada</span>';
                if (c.estado === 'Pre-Operatorio') badgeEstado = '<span class="badge bg-warning-subtle text-warning-emphasis border border-warning-subtle px-2.5 py-1 rounded-pill fw-bold"><i class="bi bi-hourglass-split me-1"></i>Pre-Op</span>';
                else if (c.estado === 'En Quirófano') badgeEstado = '<span class="badge bg-danger-subtle text-danger border border-danger-subtle px-2.5 py-1 rounded-pill fw-bold"><i class="bi bi-heart-pulse-fill me-1"></i>En Sala Qx</span>';
                else if (c.estado === 'Recuperación') badgeEstado = '<span class="badge bg-primary-subtle text-primary border border-primary-subtle px-2.5 py-1 rounded-pill fw-bold"><i class="bi bi-bandaid me-1"></i>En UCPA</span>';
                else if (c.estado === 'Alta' || c.estado === 'Concluida') badgeEstado = '<span class="badge bg-success-subtle text-success border border-success-subtle px-2.5 py-1 rounded-pill fw-bold"><i class="bi bi-check-circle-fill me-1"></i>Concluida</span>';

                rowsHtml += `
                    <tr>
                        <td class="fw-bold font-monospace text-dark small">#${c.id_cirugia}</td>
                        <td class="small">
                            <div class="fw-semibold text-dark">${c.fecha || '--'}</div>
                            <div class="text-muted fs-8">${c.hora || ''} hrs</div>
                        </td>
                        <td>
                            <div class="fw-bold text-dark small">${c.procedimiento || 'Procedimiento Quirúrgico'}</div>
                            ${c.notas ? `<div class="text-muted fs-8 fst-italic">${c.notas}</div>` : ''}
                        </td>
                        <td><span class="badge bg-light text-dark border px-2 py-1 font-monospace small">${c.sala || 'Sala 1'}</span></td>
                        <td class="small fw-semibold text-dark">${c.nombre_medico || 'Por asignar'}</td>
                        <td class="small text-muted">${c.nombre_anestesio || 'Por asignar'}</td>
                        <td>${badgeEstado}</td>
                        <td class="text-end">
                            <div class="d-flex align-items-center justify-content-end gap-1">
                                <a href="imprimir_nota_quirurgica.pl?id_cirugia=${encodeURIComponent(c.id_cirugia)}" target="_blank" class="btn btn-sm btn-outline-dark rounded-circle shadow-xs" style="width: 32px; height: 32px; padding: 0; display: inline-flex; align-items: center; justify-content: center;" title="Imprimir Nota Quirúrgica NOM-004">
                                    <i class="bi bi-printer"></i>
                                </a>
                                <a href="quirofano_kanban.pl" target="_blank" class="btn btn-sm btn-outline-primary rounded-circle shadow-xs" style="width: 32px; height: 32px; padding: 0; display: inline-flex; align-items: center; justify-content: center;" title="Ver en Tablero Quirófano Kanban">
                                    <i class="bi bi-kanban"></i>
                                </a>
                            </div>
                        </td>
                    </tr>
                `;
            });

            tbody.innerHTML = rowsHtml;
            const kTot = document.getElementById('kpi-qx-total');
            const kFin = document.getElementById('kpi-qx-concluidas');
            const kAct = document.getElementById('kpi-qx-activas');
            if (kTot) kTot.innerText = items.length;
            if (kFin) kFin.innerText = concluidasCount;
            if (kAct) kAct.innerText = activasCount;

        } catch(e) {
            console.error('Error al cargar cirugías del paciente', e);
            tbody.innerHTML = '<tr><td colspan="8" class="text-center py-4 text-danger small">Falla al comunicar con el servidor para cargar el historial quirúrgico.</td></tr>';
        }
    }

    // =========================================================================
    // ENVIAR CONSULTA COMPLETA (PAQUETE MULTI-PDF WYSIWYG EN 1 SOLO CORREO)
    // =========================================================================
    let pkgConsultaCtx = null;

    function configurarFilaPkg(rowId, chkId, badgeId, url) {
        const row = document.getElementById(rowId);
        const chk = document.getElementById(chkId);
        const badge = document.getElementById(badgeId);
        const disponible = !!(url && url.trim() !== '');
        if (row) row.classList.toggle('is-disabled', !disponible);
        if (chk) {
            chk.disabled = !disponible;
            chk.checked = disponible;
        }
        if (badge) {
            badge.textContent = disponible ? 'Disponible' : 'No emitido';
        }
    }

    function abrirModalEnviarConsulta(btnEl) {
        if (!btnEl) return;
        const ds = btnEl.dataset || {};
        pkgConsultaCtx = {
            idConsulta: ds.idConsulta || '',
            idPaciente: ds.idPaciente || '',
            fecha: ds.fecha || '',
            motivo: ds.motivo || 'Consulta Médica',
            medico: ds.medico || '',
            dx: ds.dx || '',
            pacEmail: ds.pacEmail || '',
            urlNota: ds.urlNota || '',
            urlReceta: ds.urlReceta || '',
            urlConsentimiento: ds.urlConsentimiento || '',
            urlRecibo: ds.urlRecibo || ''
        };

        const sub = document.getElementById('pkgConsultaSubtitulo');
        if (sub) sub.textContent = 'Folio ' + pkgConsultaCtx.idConsulta + ' · ' + pkgConsultaCtx.fecha;

        const inpEmail = document.getElementById('inpPkgEmailDest');
        if (inpEmail) inpEmail.value = pkgConsultaCtx.pacEmail;

        const inpAsunto = document.getElementById('inpPkgAsunto');
        if (inpAsunto) inpAsunto.value = 'Resumen y Documentos de tu Consulta (' + pkgConsultaCtx.fecha + ')';

        const inpMsg = document.getElementById('inpPkgMensaje');
        if (inpMsg) inpMsg.value = '';

        const alertEl = document.getElementById('pkgConsultaAlert');
        if (alertEl) { alertEl.className = 'alert d-none small mb-3'; alertEl.textContent = ''; }

        const fbBtn = document.getElementById('btnPkgFallbackMailto');
        if (fbBtn) fbBtn.classList.add('d-none');

        const prog = document.getElementById('pkgProgressWrap');
        if (prog) prog.classList.add('d-none');

        configurarFilaPkg('pkgRowNota', 'chkPkgNota', 'pkgBadgeNota', pkgConsultaCtx.urlNota);
        configurarFilaPkg('pkgRowReceta', 'chkPkgReceta', 'pkgBadgeReceta', pkgConsultaCtx.urlReceta);
        configurarFilaPkg('pkgRowConsentimiento', 'chkPkgConsentimiento', 'pkgBadgeConsentimiento', pkgConsultaCtx.urlConsentimiento);
        configurarFilaPkg('pkgRowRecibo', 'chkPkgRecibo', 'pkgBadgeRecibo', pkgConsultaCtx.urlRecibo);

        const modalEl = document.getElementById('modalEnviarPaqueteConsulta');
        if (modalEl && modalEl.parentElement !== document.body) {
            document.body.appendChild(modalEl);
        }
        if (modalEl && window.bootstrap) {
            bootstrap.Modal.getOrCreateInstance(modalEl).show();
        }
    }

    function capturarPdfDesdeIframe(url, fnName) {
        return new Promise((resolve) => {
            const iframe = document.createElement('iframe');
            iframe.style.cssText = 'position:fixed;left:-12000px;top:0;width:1100px;height:1400px;border:0;opacity:0;pointer-events:none;';
            let finished = false;
            const cleanup = (val) => {
                if (finished) return;
                finished = true;
                setTimeout(() => { try { iframe.remove(); } catch (_e) {} }, 150);
                resolve(val);
            };
            const hardTimeout = setTimeout(() => cleanup(null), 16000);

            iframe.onload = () => {
                const startWait = Date.now();
                const poll = async () => {
                    if (finished) return;
                    try {
                        const win = iframe.contentWindow;
                        if (win && typeof win[fnName] === 'function' && win.OSpulsoWysiwygPdf && win.html2canvas && (win.jspdf || win.jsPDF)) {
                            const res = await win[fnName]();
                            clearTimeout(hardTimeout);
                            cleanup(res && res.base64 ? res : null);
                            return;
                        }
                    } catch (err) {
                        console.warn('[OSpulso::EnviarConsulta] Error generando PDF en iframe:', fnName, err);
                        clearTimeout(hardTimeout);
                        cleanup(null);
                        return;
                    }
                    if (Date.now() - startWait > 9000) {
                        clearTimeout(hardTimeout);
                        cleanup(null);
                    } else {
                        setTimeout(poll, 220);
                    }
                };
                setTimeout(poll, 250);
            };
            iframe.onerror = () => { clearTimeout(hardTimeout); cleanup(null); };
            iframe.src = url;
            document.body.appendChild(iframe);
        });
    }

    async function enviarPaqueteConsultaConfirmado() {
        if (!pkgConsultaCtx) return;
        const inpEmail = document.getElementById('inpPkgEmailDest');
        const inpAsunto = document.getElementById('inpPkgAsunto');
        const inpMsg = document.getElementById('inpPkgMensaje');
        const alertEl = document.getElementById('pkgConsultaAlert');
        const progWrap = document.getElementById('pkgProgressWrap');
        const progTxt = document.getElementById('pkgProgressTxt');
        const btn = document.getElementById('btnConfirmarEnviarPaquete');
        const fbBtn = document.getElementById('btnPkgFallbackMailto');

        const para = inpEmail ? inpEmail.value.trim() : '';
        if (!para || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(para)) {
            if (alertEl) {
                alertEl.className = 'alert alert-warning small mb-3';
                alertEl.textContent = 'Ingrese un correo electrónico válido para el destinatario.';
            }
            if (inpEmail) inpEmail.focus();
            return;
        }

        const targets = [];
        const addIfChecked = (chkId, url, fnName, label) => {
            const chk = document.getElementById(chkId);
            if (chk && !chk.disabled && chk.checked && url) {
                targets.push({ url, fnName, label });
            }
        };
        addIfChecked('chkPkgNota', pkgConsultaCtx.urlNota, 'generarPdfWysiwygNota', 'Nota Médica SOAP');
        addIfChecked('chkPkgReceta', pkgConsultaCtx.urlReceta, 'generarPdfWysiwygReceta', 'Receta Médica Digital');
        addIfChecked('chkPkgConsentimiento', pkgConsultaCtx.urlConsentimiento, 'generarPdfConsentimiento', 'Consentimiento Informado');
        addIfChecked('chkPkgRecibo', pkgConsultaCtx.urlRecibo, 'generarPdfWysiwygRecibo', 'Recibo de Pago');

        const origBtnHtml = btn ? btn.innerHTML : '';
        if (btn) { btn.disabled = true; btn.innerHTML = '<span class="spinner-border spinner-border-sm me-1"></span>Procesando...'; }
        if (alertEl) alertEl.className = 'alert d-none small mb-3';
        if (fbBtn) fbBtn.classList.add('d-none');
        if (progWrap) progWrap.classList.remove('d-none');

        const adjuntos = [];
        const blobsDescarga = [];
        try {
            for (let i = 0; i < targets.length; i++) {
                const t = targets[i];
                if (progTxt) progTxt.textContent = 'Generando PDF ' + (i + 1) + ' de ' + targets.length + ': ' + t.label + '...';
                const pdfRes = await capturarPdfDesdeIframe(t.url, t.fnName);
                if (pdfRes && pdfRes.base64) {
                    adjuntos.push({
                        label: t.label,
                        filename: pdfRes.filename,
                        pdf_base64: pdfRes.base64
                    });
                    if (pdfRes.blob) blobsDescarga.push({ blob: pdfRes.blob, filename: pdfRes.filename });
                }
            }

            if (progTxt) progTxt.textContent = 'Enviando correo con ' + adjuntos.length + ' PDF(s) adjunto(s) a ' + para + '...';

            const fd = new FormData();
            fd.append('id_consulta', pkgConsultaCtx.idConsulta);
            fd.append('id_paciente', pkgConsultaCtx.idPaciente);
            fd.append('para', para);
            fd.append('asunto', inpAsunto ? inpAsunto.value.trim() : '');
            fd.append('mensaje', inpMsg ? inpMsg.value.trim() : '');
            fd.append('adjuntos_json', JSON.stringify(adjuntos));

            const res = await fetch('../api/enviar_consulta_paquete_api.pl', {
                method: 'POST',
                body: fd,
                credentials: 'same-origin'
            });
            const data = await res.json();

            if (data && data.ok) {
                if (alertEl) {
                    alertEl.className = 'alert alert-success small mb-3';
                    alertEl.innerHTML = '<i class="bi bi-check-circle-fill me-1"></i>' + (data.msg || ('Consulta enviada correctamente a ' + para));
                }
            } else {
                if (data && (data.local_fallback || data.smtp_unavailable)) {
                    blobsDescarga.forEach((b) => {
                        const u = URL.createObjectURL(b.blob);
                        const a = document.createElement('a');
                        a.href = u; a.download = b.filename;
                        document.body.appendChild(a); a.click(); document.body.removeChild(a);
                        setTimeout(() => URL.revokeObjectURL(u), 3000);
                    });
                    if (fbBtn && data.mailto_url) {
                        fbBtn.href = data.mailto_url;
                        fbBtn.classList.remove('d-none');
                    }
                }
                if (alertEl) {
                    alertEl.className = 'alert alert-warning small mb-3';
                    alertEl.innerHTML = '<i class="bi bi-exclamation-triangle-fill me-1"></i>' + ((data && data.msg) ? data.msg : 'No fue posible despachar el correo.');
                }
            }
        } catch (err) {
            console.error('[OSpulso::EnviarConsulta] Error:', err);
            if (alertEl) {
                alertEl.className = 'alert alert-danger small mb-3';
                alertEl.textContent = 'Error de conexión al enviar el paquete de consulta.';
            }
        } finally {
            if (progWrap) progWrap.classList.add('d-none');
            if (btn) { btn.disabled = false; btn.innerHTML = origBtnHtml; }
        }
    }

    window.abrirModalEnviarConsulta = abrirModalEnviarConsulta;
    window.enviarPaqueteConsultaConfirmado = enviarPaqueteConsultaConfirmado;
</script>
JS
    utils::sub_sidebar::render_sidebar_footer();
}

sub calcular_edad {
    my ($fecha_nac) = @_;
    return 'N/A' unless $fecha_nac && $fecha_nac =~ /^(\d{4})-(\d{2})-(\d{2})$/;
    my ($ano, $mes, $dia) = ($1, $2, $3);
    my (undef, undef, undef, $mday, $mon, $year) = localtime();
    $year += 1900;
    $mon += 1;
    my $edad = $year - $ano;
    if ($mon < $mes || ($mon == $mes && $mday < $dia)) {
        $edad--;
    }
    return $edad >= 0 ? $edad : 0;
}

sub cargar_datos_paciente {
    my ($id) = @_; my $res = leer_tabla(File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes.dat'), '\|');
    foreach my $c (@$res) { if ($c->[0] eq $id) { 
        my $n = $c->[2]//'';
        my $pac_data = { 
            id_paciente  => $c->[0], 
            id_medico    => $c->[1], 
            nombre       => $n, 
            iniciales    => uc(substr($n,0,1)||'P'), 
            rfc          => $c->[3], 
            curp         => $c->[4], 
            email        => $c->[5], 
            f_nac        => $c->[6], 
            sexo         => $c->[7], 
            ocupacion    => $c->[8], 
            e_civil      => $c->[9], 
            nacionalidad => $c->[10],
            tipo_sangre  => $c->[11], 
            tel          => $c->[12],
            tenant       => $c->[13] // '',
            tutor        => '',
            antecedentes => {}
        }; 

        my $ant_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes_antecedentes.dat');
        if (-e $ant_file && open(my $fha, '<:encoding(UTF-8)', $ant_file)) {
            while (my $aline = <$fha>) {
                chomp $aline;
                next if $aline =~ /^\s*$/;
                my @av = split /\|/, $aline, -1;
                if (@av >= 3 && $av[0] eq $id) {
                    $pac_data->{tutor} = $av[1] || '';
                        eval {
                            $pac_data->{antecedentes} = JSON::PP->new->decode($av[2]);
                        } || eval {
                            $pac_data->{antecedentes} = JSON::PP->new->utf8(1)->decode($av[2]);
                        };
                    last;
                }
            }
            close $fha;
        }

        my $dom_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'pacientes_domicilio.dat');
        $pac_data->{domicilio} = {
            cp => '', entidad => '', municipio => '', colonia => '', calle => '', num_ext => '', num_int => ''
        };
        if (-e $dom_file && open(my $fhd, '<:encoding(UTF-8)', $dom_file)) {
            while (my $dline = <$fhd>) {
                chomp $dline;
                next if $dline =~ /^\s*$/ || $dline =~ /^ID_PACIENTE/i;
                my @dv = split /\|/, $dline, -1;
                if (@dv >= 8 && $dv[0] eq $id) {
                    $pac_data->{domicilio} = {
                        cp        => $dv[1] // '',
                        entidad   => $dv[2] // '',
                        municipio => $dv[3] // '',
                        colonia   => $dv[4] // '',
                        calle     => $dv[5] // '',
                        num_ext   => $dv[6] // '',
                        num_int   => $dv[7] // ''
                    };
                    last;
                }
            }
            close $fhd;
        }

        return $pac_data;
    } }
    return undef;
}

sub cargar_citas_paciente {
    my ($id) = @_; my @h; my $res = leer_tabla(File::Spec->catfile($FindBin::Bin, '..', 'dat', 'citas.dat'), '\|');
    foreach my $c (@$res) {
        if ($c->[2] eq $id) {
            my $estado = $c->[8] // 'Programada';
            my $notas  = $c->[7] // '';
            # Si el estado comienza con [Atencion: y hay una columna posterior con el estado real
            if ($estado =~ /^\[Atencion:/ && defined $c->[9] && $c->[9] ne '') {
                $notas .= " - $estado";
                $estado = $c->[9];
            }
            push @h, { id_cita=>$c->[0], id_medico=>$c->[1]||'N/A', fecha=>$c->[3], hora=>$c->[4], motivo=>$c->[6], notas=>$notas, estado=>$estado };
        }
    }
    return sort { ($b->{fecha} cmp $a->{fecha}) || (($b->{hora} // '') cmp ($a->{hora} // '')) } @h;
}

sub cargar_historial_consultas {
    my ($id) = @_; my @h; 
    my $path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consultas_clinicas.dat');
    open(my $fh, "<:encoding(UTF-8)", $path) or return \@h;
    my $cabecera = <$fh>;

    # Mapeo de citas para asociar fecha y hora exactas
    my $citas_path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'citas.dat');
    my %citas_map;
    if (-e $citas_path && open(my $fhc, "<:encoding(UTF-8)", $citas_path)) {
        <$fhc>;
        while(my $lc = <$fhc>) {
            chomp $lc;
            next if $lc =~ /^\s*$/;
            my @fc = split /\|/, $lc, -1;
            $citas_map{$fc[0]} = { fecha => ($fc[3] // ''), hora => ($fc[4] // '') };
        }
        close $fhc;
    }

    # Mapeo de recibos en folios_recibos_privados.dat para asociar folio directo de impresión
    my $recibos_path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'folios_recibos_privados.dat');
    my %recibos_map;
    if (-e $recibos_path && open(my $fhr, "<:encoding(UTF-8)", $recibos_path)) {
        <$fhr>;
        while(my $lr = <$fhr>) {
            chomp $lr;
            next if $lr =~ /^\s*$/;
            my @fr = split /\|/, $lr, -1;
            my $r_id    = $fr[0] // '';
            my $r_folio = $fr[1] // '';
            my $r_cons  = $fr[4] // '';
            my $r_pac   = $fr[5] // '';
            my $r_fec   = $fr[6] // '';
            
            my $r_info = {
                id_recibo => $r_id,
                folio     => $r_folio || $r_id,
                total     => $fr[8] || 0
            };
            if ($r_cons ne '') {
                $recibos_map{$r_cons} = $r_info;
            }
            if ($r_id ne '') {
                $recibos_map{$r_id} //= $r_info;
            }
            if ($r_folio ne '') {
                $recibos_map{$r_folio} //= $r_info;
            }
            if ($r_pac ne '' && $r_fec ne '') {
                $recibos_map{"PAC_${r_pac}_${r_fec}"} //= $r_info;
            }
        }
        close $fhr;
    }

    # Helper UTF-8 seguro para decodificar JSON (evita fallos silenciosos con tildes/ñ)
    my $dec_json_safe = sub {
        my ($raw) = @_;
        return undef unless defined $raw && $raw =~ /\S/;
        my $clean = $raw;
        $clean =~ s/\\n/\n/g;
        my $res = eval { JSON::PP->new->utf8(0)->decode($clean) };
        $res = eval { JSON::PP->new->utf8(1)->decode(encode_utf8($clean)) } unless $res;
        return $res;
    };

    # Mapeo de recetas en recetas.dat (incluye conteo y nombres reales de fármacos)
    my $recetas_path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'recetas.dat');
    my %recetas_map;
    my %recetas_items_map;
    if (-e $recetas_path && open(my $fhref, "<:encoding(UTF-8)", $recetas_path)) {
        <$fhref>;
        while(my $lr = <$fhref>) {
            chomp $lr;
            next if $lr =~ /^\s*$/;
            my @fr = split /\|/, $lr, -1;
            my $c_id = $fr[1] // '';
            next if $c_id eq '';
            $recetas_map{$c_id} = 1;
            my $arr = $dec_json_safe->($fr[7] // '');
            if (ref($arr) eq 'ARRAY' && @$arr) {
                $recetas_items_map{$c_id} = $arr;
            }
        }
        close $fhref;
    }

    # Mapeo de consentimientos en consentimientos.dat
    my $consent_path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consentimientos.dat');
    my %consent_map;
    if (-e $consent_path && open(my $fhcs, "<:encoding(UTF-8)", $consent_path)) {
        <$fhcs>;
        while(my $lc = <$fhcs>) {
            chomp $lc;
            next if $lc =~ /^\s*$/;
            my @fc = split /\|/, $lc, -1;
            my $c_id = $fc[1] // '';
            $consent_map{$c_id} = 1 if $c_id ne '';
        }
        close $fhcs;
    }

    while(<$fh>){
        chomp;
        my @c = split /\|/, $_, -1;
        if($c[1] eq $id){
            my $data = $dec_json_safe->($c[5] // '{}') || {};
            
            my ($f_orden, $h_orden);
            if ($c[2] && exists $citas_map{$c[2]} && $citas_map{$c[2]}->{fecha}) {
                $f_orden = $citas_map{$c[2]}->{fecha};
                $h_orden = $citas_map{$c[2]}->{hora} || '00:00';
            } else {
                my ($sec,$min,$hour,$mday,$mon,$year) = localtime($c[4] || time());
                $f_orden = sprintf("%04d-%02d-%02d", $year+1900, $mon+1, $mday);
                $h_orden = sprintf("%02d:%02d", $hour, $min);
            }
            my $fecha_str = "$f_orden $h_orden";
            
            # Resolver folio de recibo directo con coincidencia estricta
            my $folio_recibo = '';
            if (exists $recibos_map{$c[0]}) {
                $folio_recibo = $recibos_map{$c[0]}->{folio};
            } elsif ($c[2] && exists $recibos_map{$c[2]}) {
                $folio_recibo = $recibos_map{$c[2]}->{folio};
            }

            my $id_cons = $c[0];
            my $meds_arr = [];
            if (ref($data->{medicamentos}) eq 'ARRAY' && @{$data->{medicamentos}}) {
                $meds_arr = $data->{medicamentos};
            } elsif ($data->{receta_json}) {
                my $rj = ref($data->{receta_json}) eq 'ARRAY' ? $data->{receta_json} : $dec_json_safe->($data->{receta_json});
                $meds_arr = $rj if ref($rj) eq 'ARRAY' && @$rj;
            } elsif ($data->{medicamentos_json}) {
                my $mj = $dec_json_safe->($data->{medicamentos_json});
                $meds_arr = $mj if ref($mj) eq 'ARRAY' && @$mj;
            }
            if (!@$meds_arr && exists $recetas_items_map{$id_cons}) {
                $meds_arr = $recetas_items_map{$id_cons};
            }
            my @meds_resumen;
            for my $m (@$meds_arr) {
                next unless ref($m) eq 'HASH';
                my $g = $m->{generico} || $m->{farmaco} || $m->{nombre} || '';
                my $c_d = $m->{concentracion} || $m->{dosis} || '';
                $g =~ s/^\s+|\s+$//g;
                next if $g eq '';
                push @meds_resumen, ($c_d ne '' && $g !~ /\Q$c_d\E/i) ? "$g $c_d" : $g;
            }
            my $meds_count = scalar @meds_resumen;
            my $tiene_receta = (exists $recetas_map{$id_cons} || ($data->{requiere_receta} && $data->{requiere_receta} eq '1' && $meds_count > 0) || $meds_count > 0) ? 1 : 0;
            my $tiene_consentimiento = (exists $consent_map{$id_cons} || ($data->{requiere_consentimiento} && $data->{requiere_consentimiento} eq '1') || ($data->{id_consentimiento_vinculado} // '') ne '') ? 1 : 0;
            
            push @h, { 
                id_consulta          => $c[0], 
                id_cita              => $c[2],
                id_medico            => $c[3],
                timestamp            => $c[4] || 0,
                fecha_orden          => $f_orden,
                hora_orden           => $h_orden,
                fecha                => $fecha_str,
                folio_recibo         => $folio_recibo,
                tiene_receta         => $tiene_receta,
                tiene_consentimiento => $tiene_consentimiento,
                meds_count           => $meds_count,
                medicamentos_resumen => \@meds_resumen,
                data                 => $data
            }; 
        } 
    }
    close $fh;
    my @sorted = sort { 
        ($b->{fecha_orden} cmp $a->{fecha_orden}) || 
        ($b->{hora_orden} cmp $a->{hora_orden}) || 
        ($b->{timestamp} <=> $a->{timestamp}) 
    } @h;
    return \@sorted;
}

sub cargar_historial_correos {
    my ($id) = @_; my @h; 
    my $path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'historial_correos.dat');
    open(my $fh, "<:encoding(UTF-8)", $path) or return @h;
    while(<$fh>){ 
        chomp; 
        my @c = split /\|/; 
        if($c[1] eq $id){ 
            push @h, { 
                id_correo => $c[0], 
                fecha     => $c[2], 
                asunto    => $c[3], 
                cuerpo    => $c[4] || 'Sin contenido',
                categoria => $c[4] || 'General',
                adjunto   => $c[5] || 'Sin adjuntos'
            }; 
        } 
    }
    close $fh; return @h;
}
my %cache_nombres_medicos;

sub limpiar_titulo_medico {
    my ($nombre) = @_;
    return '' unless defined $nombre;
    $nombre =~ s/^\s*(?:Dr\(a\)\.?|Dra?\.?|Doctor(?:a)?|Lic\.?|Licenciado(?:a)?|Mtro\.?|Mtra\.?|Ing\.?|MEDICO\.?)\s+//i;
    $nombre =~ s/\s+/ /g;
    $nombre =~ s/^\s+|\s+$//g;
    return $nombre;
}

sub obtener_nombre_medico {
    my ($id) = @_;
    $id = '' unless defined $id;
    $id =~ s/^\s+|\s+$//g;

    return 'Médico Tratante' if ($id eq '' || $id eq 'N/A' || $id eq '0');

    # Si ya se encuentra en caché, devolver inmediatamente
    return $cache_nombres_medicos{$id} if exists $cache_nombres_medicos{$id};

    # Si el valor ya contiene letras y no es un ID numérico ni un código DOC-xxx
    if ($id !~ /^\d+$/ && $id !~ /^DOC-\d+$/i && $id =~ /[a-zA-ZáéíóúÁÉÍÓÚñÑ]{3,}/) {
        my $limpio = limpiar_titulo_medico($id);
        $cache_nombres_medicos{$id} = $limpio;
        return $limpio;
    }

    # 1. Comparar con la sesión activa si coincide el id_medico o uid
    if (defined $session_data && ref($session_data) eq 'HASH' && $session_data->{usuario}) {
        if (($session_data->{id_medico} && $session_data->{id_medico} eq $id) ||
            ($session_data->{uid} && $session_data->{uid} eq $id)) {
            my $nom_ses = limpiar_titulo_medico($session_data->{usuario});
            $cache_nombres_medicos{$id} = $nom_ses;
            return $nom_ses;
        }
    }

    # 2. Buscar en dat/usuarios.dat
    my $usr_path = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $usr_path) {
        my $res = leer_tabla($usr_path, '!');
        if ($res && ref($res) eq 'ARRAY') {
            foreach my $row (@$res) {
                my $uid = $row->[0] // '';
                $uid =~ s/^\s+|\s+$//g;
                my $doc_formatted = "DOC-" . sprintf("%03d", ($uid =~ /^\d+$/ ? $uid : 0));
                my $doc_direct    = "DOC-" . $uid;
                if ($uid eq $id || $doc_formatted eq $id || $doc_direct eq $id) {
                    my $nom = limpiar_titulo_medico($row->[1]);
                    if ($nom ne '') {
                        $cache_nombres_medicos{$id} = $nom;
                        return $nom;
                    }
                }
            }
        }
    }

    # 3. Buscar en catálogos CLUE o medicos_*.dat
    my $clues_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat', 'catalogos_CLUE');
    if (-d $clues_dir && opendir(my $dh, $clues_dir)) {
        my @subdirs = readdir($dh);
        closedir($dh);
        foreach my $sd (@subdirs) {
            next if $sd =~ /^\./;
            my $med_clue_file = File::Spec->catfile($clues_dir, $sd, "medicos_$sd.dat");
            if (-e $med_clue_file && open(my $fh, "<:encoding(UTF-8)", $med_clue_file)) {
                <$fh>; # cabecera
                while (my $line = <$fh>) {
                    chomp $line;
                    my @parts = split /\|/, $line;
                    my $mid = $parts[0] // '';
                    $mid =~ s/^\s+|\s+$//g;
                    if ($mid eq $id) {
                        close $fh;
                        my $nom = limpiar_titulo_medico($parts[2] // '');
                        if ($nom ne '') {
                            $cache_nombres_medicos{$id} = $nom;
                            return $nom;
                        }
                    }
                }
                close $fh;
            }
        }
    }

    # 4. Fallback a sesión activa si el usuario logueado es médico
    if (defined $session_data && ref($session_data) eq 'HASH' && $session_data->{role} && $session_data->{role} =~ /Medico/i && $session_data->{usuario}) {
        my $nom_ses = limpiar_titulo_medico($session_data->{usuario});
        $cache_nombres_medicos{$id} = $nom_ses;
        return $nom_ses;
    }

    # 5. Si es solo número que no se pudo resolver, nunca exponer el ID crudo
    if ($id =~ /^\d+$/) {
        my $fallback = 'Médico Tratante';
        $cache_nombres_medicos{$id} = $fallback;
        return $fallback;
    }

    my $final = limpiar_titulo_medico($id);
    $cache_nombres_medicos{$id} = $final;
    return $final;
}
1;

