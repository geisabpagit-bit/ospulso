use strict;
use warnings;
use utf8;
use utils::tenant_vault ();

sub render_step_caja_privado {
    my ($paciente, $id_cita) = @_;
    $id_cita //= '';
    my $id_espe = $paciente->{id_espe_medico} // '0';
    my $espe_nombre = $paciente->{espe_nombre_medico} // 'Medicina General';
    my $is_odontologia = ($id_espe eq '100' || $espe_nombre =~ /Odontolog/i) ? 1 : 0;
    
    # Obtener todas las cotizaciones del paciente para pasarlas a JSON
    my $id_p = $paciente->{id_paciente} || '';
    my $cot_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'cotizaciones.dat');
    my $items_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'cotizaciones_items.dat');
    
    my %cot_data = ();
    
    # 1. Leer cotizaciones
    if (-e $cot_file && open(my $fh, '<:encoding(UTF-8)', $cot_file)) {
        my $header = <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            next unless @c >= 6;
            my $id_cot = $c[0];
            my $cot_pac = $c[1] // '';
            my $estado = $c[6] // 'Pendiente';
            if ($cot_pac eq $id_p && $estado ne 'Convertida') {
                $cot_data{$id_cot} = {
                    nombre => $c[2],
                    total  => $c[3] + 0,
                    fecha  => $c[4],
                    items  => []
                };
            }
        }
        close($fh);
    }
    
    # 2. Leer conceptos de cotizaciones
    if (-e $items_file && open(my $fh, '<:encoding(UTF-8)', $items_file)) {
        my $header = <$fh>;
        while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            next unless @c >= 5;
            my $id_cot = $c[0];
            if (exists $cot_data{$id_cot}) {
                push @{$cot_data{$id_cot}{items}}, {
                    concepto => $c[1],
                    precio   => $c[2] + 0,
                    cantidad => $c[3] + 0,
                    subtotal => $c[4] + 0
                };
            }
        }
        close($fh);
    }
    
    use JSON::PP;
    my $json_cots = JSON::PP->new->ascii(1)->encode(\%cot_data);
    
    # 3. Buscar si tiene tratamiento abierto
    my ($org_p_caja) = split(/:/, $paciente->{tenant} || '');
    my $trat_file = utils::tenant_vault::resolver_tabla_por_paciente($id_p, $org_p_caja, 'tratamientos.dat');
    my $tiene_tratamiento = 0;
    my $id_tratamiento_activo = '';
    my $id_cotizacion_activa = '';
    
    if (-e $trat_file && open(my $fh_t, '<:encoding(UTF-8)', $trat_file)) {
        my $header = <$fh_t>;
        while (my $line = <$fh_t>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            next unless @c >= 4;
            if ($c[1] eq $id_p && $c[3] eq 'Abierto') {
                $tiene_tratamiento = 1;
                $id_tratamiento_activo = $c[0];
                $id_cotizacion_activa = $c[2];
                last;
            }
        }
        close($fh_t);
    }
    
    # 4. Cargar cargos y abonos del paciente / tratamiento activo (incluyendo recepción)
    my @cargos = ();
    my @abonos = ();
    my $total_cargos = 0;
    my $total_abonos = 0;
    
    my $total_cargos_global = 0;
    my $total_abonos_global = 0;
    
    my %os_de_esta_cita = ();
    my $fin_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'estado_cuenta.dat');
    if (-e $fin_file && open(my $fh_f, '<:encoding(UTF-8)', $fin_file)) {
        my $header = <$fh_f>;
        my @todas_lineas = ();
        while (my $line = <$fh_f>) {
            chomp $line;
            next if $line =~ /^\s*$/;
            my @c = split /\|/, $line, -1;
            next unless @c >= 8;
            push @todas_lineas, \@c;
            
            my $id_os_row = $c[0] // '';
            my $id_pac_row = $c[2] // '';
            my $notas_row = $c[10] // '';
            
            if ($id_pac_row eq $id_p) {
                my $tipo = $c[3] // '';
                my $monto = $c[7] // 0;
                if ($tipo eq 'Cargo') {
                    $total_cargos_global += $monto;
                } elsif ($tipo eq 'Abono') {
                    $total_abonos_global += $monto;
                }
                
                if ($id_cita ne '' && ($notas_row =~ /Cita #\s*\Q$id_cita\E\b/i || $line =~ /Cita #\s*\Q$id_cita\E\b/i)) {
                    $os_de_esta_cita{$id_os_row} = 1 if $id_os_row ne '';
                }
            }
        }
        close($fh_f);
        
        foreach my $c (@todas_lineas) {
            my $id_os_row  = $c->[0] // '';
            my $id_pac_row = $c->[2] // '';
            my $notas_row  = $c->[10] // '';
            
            my $pertenece_a_cita = 0;
            if ($id_cita ne '') {
                if (($id_os_row ne '' && exists $os_de_esta_cita{$id_os_row}) || $notas_row =~ /Cita #\s*\Q$id_cita\E\b/i || ($tiene_tratamiento && $id_os_row eq $id_tratamiento_activo)) {
                    $pertenece_a_cita = 1;
                }
            } else {
                if ($tiene_tratamiento && $id_os_row eq $id_tratamiento_activo) {
                    $pertenece_a_cita = 1;
                }
            }
            
            if ($id_pac_row eq $id_p && $pertenece_a_cita) {
                my $tipo = $c->[3];
                my $total = $c->[7] // 0;
                if ($tipo eq 'Cargo') {
                    push @cargos, {
                        concepto => $c->[4],
                        total    => $total + 0
                    };
                    $total_cargos += $total;
                } elsif ($tipo eq 'Abono') {
                    push @abonos, {
                        concepto => $c->[4],
                        total    => $total + 0,
                        fecha    => $c->[8]
                    };
                    $total_abonos += $total;
                }
            }
        }
    }
    
    my $saldo_pendiente = $total_cargos - $total_abonos;
    my $saldo_global_paciente = $total_cargos_global - $total_abonos_global;
    $saldo_global_paciente = 0 if $saldo_global_paciente < 0.005; # No mostrar saldos negativos o residuales como cobro
    $saldo_pendiente = 0 if $saldo_pendiente < 0.005;

    # Detección de Antecedentes de Consultas Previas y Citas Atendidas
    my $consultas_previas_count = 0;
    my $cons_file = utils::tenant_vault::resolver_tabla_por_paciente($id_p, $org_p_caja, 'consultas_clinicas.dat');
    if (-e $cons_file && open(my $fh_cp, '<:encoding(UTF-8)', $cons_file)) {
        <$fh_cp>;
        while (my $l = <$fh_cp>) {
            chomp $l;
            next if $l =~ /^\s*$/;
            my @c = split /\|/, $l, -1;
            if ($c[1] eq $id_p) {
                $consultas_previas_count++;
            }
        }
        close($fh_cp);
    }

    my $citas_previas_count = 0;
    my $citas_file = utils::tenant_vault::resolver_tabla_por_paciente($id_p, $org_p_caja, 'citas.dat');
    if (-e $citas_file && open(my $fh_cit, '<:encoding(UTF-8)', $citas_file)) {
        <$fh_cit>;
        while (my $l = <$fh_cit>) {
            chomp $l;
            next if $l =~ /^\s*$/;
            my @c = split /\|/, $l, -1;
            my $cp = $c[2] // '';
            my $ce = $c[8] // '';
            my $cid = $c[0] // '';
            if ($cp eq $id_p && ($cid ne $id_cita) && $ce =~ /Atendida|Realizada/i) {
                $citas_previas_count++;
            }
        }
        close($fh_cit);
    }

    my $motivo_actual = $paciente->{motivo_precargado} // '';
    my $es_motivo_continuacion = ($motivo_actual =~ /continuaci[oó]n|seguimiento|control|revisi[oó]n|revaloraci[oó]n/i) ? 1 : 0;
    my $es_consulta_continuacion = ($es_motivo_continuacion || ($tiene_tratamiento && $saldo_pendiente > 0)) ? 1 : 0;
    if (!$tiene_tratamiento && $saldo_global_paciente <= 0.005) {
        $es_consulta_continuacion = 0;
    }

    my $json_historial = JSON::PP->new->ascii(1)->encode({
        tiene_tratamiento        => $tiene_tratamiento,
        id_tratamiento           => $id_tratamiento_activo,
        cargos                   => \@cargos,
        abonos                   => \@abonos,
        total_cargos             => $total_cargos,
        total_abonos             => $total_abonos,
        saldo_pendiente          => $saldo_pendiente,
        saldo_global_paciente    => $saldo_global_paciente + 0,
        consultas_previas_count  => $consultas_previas_count + 0,
        citas_previas_count      => $citas_previas_count + 0,
        es_consulta_continuacion => $es_consulta_continuacion ? 1 : 0,
        motivo_actual            => $motivo_actual
    });
    
    my $banner_odonto_caja_html = '';
    if ($is_odontologia) {
        $banner_odonto_caja_html = qq{
            <!-- Banner Módulo Dental: Odontograma y Procedimientos Presupuestados -->
            <div id="caja-odonto-banner" class="card border-0 rounded-4 p-3 mb-4 shadow-sm" style="display: none; background: linear-gradient(135deg, rgba(25, 183, 165, 0.08), rgba(10, 42, 102, 0.03)); border: 1px solid rgba(25, 183, 165, 0.3) !important;">
                <div class="d-flex align-items-center justify-content-between flex-wrap gap-3">
                    <div class="d-flex align-items-center gap-3">
                        <div class="p-3 rounded-circle bg-white shadow-xs d-flex align-items-center justify-content-center" style="width: 48px; height: 48px; color: var(--md-teal-clinical, #19B7A5); flex-shrink: 0;">
                            <i class="bi bi-journal-medical fs-4"></i>
                        </div>
                        <div>
                            <div class="d-flex align-items-center gap-2 mb-1">
                                <span class="badge bg-teal text-white rounded-pill px-2 py-0 small fw-bold" style="background-color: var(--md-teal-clinical, #19B7A5) !important;">Especialidad Odontolog&iacute;a</span>
                                <h6 class="fw-black text-navy mb-0">Tratamientos Presupuestados del Odontograma</h6>
                            </div>
                            <p class="text-muted small mb-0" id="odonto-caja-status-text">
                                Verificando odontograma asignado en el Paso 3...
                            </p>
                        </div>
                    </div>
                    <div class="d-flex align-items-center gap-2">
                        <button type="button" class="btn btn-sm rounded-pill px-3 fw-bold shadow-xs" id="btn-cargar-odonto-caja" onclick="cargarTratamientosOdontoACaja()" style="border: 1px solid var(--md-teal-clinical, #19B7A5); color: var(--md-teal-clinical, #19B7A5); display: none;">
                            <i class="bi bi-cart-plus me-1"></i> Cargar Tratamientos a Cobrar
                        </button>
                    </div>
                </div>
            </div>
        };
    }

    return qq{
        <div class="wizard-panel" id="step-panel-5" data-step-index="5">
            <input type="hidden" name="caja_items_json" id="f_caja_items_json" value="[]">
            <input type="hidden" name="odonto_alias_seleccionado" id="f_odonto_alias_seleccionado" value="">
            
            <div class="d-flex justify-content-between align-items-center border-bottom pb-2.5 mb-3 flex-wrap gap-2">
                <div>
                    <h5 class="fw-semibold text-navy mb-0">
                        <i class="bi bi-wallet2 me-2" style="color: var(--md-teal-clinical, #19B7A5);"></i>Paso 6: Caja, Liquidación de Conceptos 3NF y Próxima Cita
                    </h5>
                    <p class="text-muted small mb-0">Cobro directo en consultorio, recibo oficial y programación de cita de seguimiento en Agenda.</p>
                </div>
                <span class="badge bg-success text-white fw-semibold">Paso 6 de 6</span>
            </div>
            
            $banner_odonto_caja_html
            
            <div id="caja-no-cotizacion" class="text-center py-5 border rounded-4 bg-light mb-4">
                <i class="bi bi-info-circle text-muted fs-1 mb-3 d-block"></i>
                <h5 class="fw-semibold text-muted font-secondary">No se seleccionó ninguna cotización</h5>
                <p class="text-muted small">Puede continuar al cierre o registrar conceptos/servicios directamente para esta consulta.</p>
                <button type="button" class="btn btn-navy-outline rounded-pill px-4 mt-2 fw-semibold" onclick="abrirModalCargoConsultas()">
                    <i class="bi bi-cart-plus me-2"></i>Registrar Conceptos / Orden de Servicio
                </button>
            </div>
            
            <div id="caja-workflow-container" style="display: none;">
                <!-- Conceptos de la Cotización -->
                <div class="card border-0 shadow-sm rounded-4 p-4 mb-4" style="border: 1px solid rgba(25, 183, 165, 0.2) !important;">
                    <div class="d-flex justify-content-between align-items-center mb-3">
                        <h5 class="fw-semibold text-navy mb-0"><i class="bi bi-cart3 me-2" style="color: var(--md-teal-clinical);"></i>Conceptos a Cobrar</h5>
                        <button type="button" class="btn btn-outline-secondary btn-sm rounded-pill px-3 fw-semibold" onclick="abrirModalCargoConsultas()">
                            <i class="bi bi-plus-lg me-1"></i>Agregar Concepto Adicional
                        </button>
                    </div>
                    <div class="table-responsive">
                        <table class="table table-hover align-middle">
                            <thead>
                                <tr class="text-muted small text-uppercase">
                                    <th>Concepto</th>
                                    <th class="text-end">Precio</th>
                                    <th class="text-center">Cant.</th>
                                    <th class="text-end">Subtotal</th>
                                </tr>
                            </thead>
                            <tbody id="caja-tbody-items"></tbody>
                        </table>
                    </div>
                </div>
                
                <!-- Opciones Financieras y Cita -->
                <div class="row g-4">
                    <div class="col-md-6" id="panel-gestion-caja">
                        <div class="card border-0 shadow-sm rounded-4 p-4 h-100" style="border: 1px solid rgba(25, 183, 165, 0.2) !important;">
                            <h5 class="fw-semibold text-navy mb-3"><i class="bi bi-cash-coin me-2" style="color: var(--md-teal-clinical);"></i>Gestión de Caja</h5>
                            
                            <div class="form-floating mb-3">
                                <select name="caja_tipo_pago" id="f_caja_tipo_pago" class="form-select wizard-input" onchange="actualizarMontoPago()">
                                    <option value="Liquidar">Liquidar (Totalidad)</option>
                                    <option value="Abonar">Abonar (Pago Parcial)</option>
                                </select>
                                <label for="f_caja_tipo_pago" class="wizard-label">Tipo de Pago</label>
                            </div>
                            
                            <div class="form-floating mb-3">
                                <input type="number" step="0.01" min="0" name="caja_monto_abono" id="f_caja_monto_abono" class="form-control wizard-input fw-semibold" placeholder="0.00" readonly>
                                <label for="f_caja_monto_abono" class="wizard-label">Monto a Pagar (\$)</label>
                            </div>
                            
                            <div class="form-floating mb-3">
                                <select name="caja_metodo_pago" id="f_caja_metodo_pago" class="form-select wizard-input">
                                    <option value="Efectivo">Efectivo</option>
                                    <option value="Tarjeta">Tarjeta de Cr&eacute;dito/D&eacute;bito</option>
                                    <option value="Transferencia">Transferencia Bancaria</option>
                                </select>
                                <label for="f_caja_metodo_pago" class="wizard-label">M&eacute;todo de Pago</label>
                            </div>
                            
                            <div class="form-floating mb-3">
                                <select name="caja_estado_tratamiento" id="f_caja_estado_tratamiento" class="form-select wizard-input" onchange="actualizarMontoPago(); toggleCitaWorkflow();">
                                    <option value="Abierto">Dejar tratamiento abierto (Requiere pr&oacute;xima cita)</option>
                                    <option value="Cerrado">Finalizar y Cerrar tratamiento (Alta m&eacute;dica)</option>
                                    <option value="Cobro por recepción">Cobro por recepci&oacute;n (Pendiente por Recepcionista)</option>
                                </select>
                                <label for="f_caja_estado_tratamiento" class="wizard-label">Destino del Tratamiento</label>
                            </div>
                        </div>
                    </div>
                    
                    <div class="col-md-6" id="panel-programacion-cita">
                        <div class="card border-0 shadow-sm rounded-4 p-4 h-100" style="border: 1px solid rgba(25, 183, 165, 0.2) !important;">
                            <h5 class="fw-semibold text-navy mb-3"><i class="bi bi-calendar-week me-2" style="color: var(--md-teal-clinical);"></i>Programaci&oacute;n de Cita</h5>
                            
                            <div id="cita-no-requerida" class="text-center py-5 opacity-75">
                                <i class="bi bi-check-circle text-success fs-1 mb-2 d-block"></i>
                                <h6 class="fw-semibold">El tratamiento ser&aacute; finalizado</h6>
                                <p class="text-muted small m-0">No se requiere cita de seguimiento para este tratamiento.</p>
                            </div>
                            
                            <div id="cita-requerida-workflow" style="display: none;">
                                <div class="alert alert-warning border-0 rounded-3 small mb-3">
                                    <i class="bi bi-exclamation-triangle-fill me-2"></i> El tratamiento se quedar&aacute; abierto. Es obligatorio agendar una cita de seguimiento antes de cerrar la consulta.
                                </div>
                                <div id="cita-status-card" class="p-3 border rounded-3 text-center bg-light">
                                    <i class="bi bi-calendar-event fs-2 mb-2 text-muted" id="cita-status-icon"></i>
                                    <h6 class="fw-semibold text-navy m-0" id="cita-status-text">Sin Cita Agendada</h6>
                                    <p class="text-muted small m-0 mt-1" id="cita-status-detail">Haga clic en el bot&oacute;n inferior para seleccionar fecha y hora en la agenda.</p>
                                    
                                    <input type="hidden" name="proxima_cita_id" id="f_proxima_cita_id" value="">
                                    
                                    <button type="button" class="btn btn-navy-outline rounded-pill px-4 mt-3 fw-semibold" onclick="abrirModalCitaConsulta()">
                                        <i class="bi bi-calendar-plus me-2"></i>Agendar Cita en Calendario
                                    </button>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
            
            <div class="wizard-footer-nav justify-content-between">
                <button type="button" class="wizard-btn-prev" onclick="WizardController.prevStep()">
                    <i class="bi bi-arrow-left me-1"></i> Paso 5: Firma NOM-151
                </button>
                <div class="d-flex gap-2 flex-wrap">
                    <button type="button" class="btn btn-sm btn-navy-outline rounded-pill px-3 fw-semibold" onclick="verReciboPrevio()">
                        <i class="bi bi-receipt me-1"></i>Ver Recibo Previo
                    </button>
                    <button type="button" class="wizard-btn-next" style="background: linear-gradient(135deg, #059669 0%, #10b981 100%);" onclick="finalizarConsulta()">
                        <i class="bi bi-check2-circle me-1"></i>Confirmar Cobro, Emitir Recibo y Finalizar Consulta
                    </button>
                </div>
            </div>
        </div>

        <!-- MODAL ORDEN DE SERVICIO / NUEVO CARGO CONSULTAS -->
        <div class="modal fade modal-diamond" id="modalCargoConsultas" tabindex="-1" aria-labelledby="modalCargoConsultasTitle" aria-hidden="true" style="z-index: 106000 !important;">
            <div class="modal-dialog modal-xl modal-dialog-centered">
                <div class="modal-content">
                    <div class="modal-header" style="background: linear-gradient(135deg, var(--md-blue-deep, #0A2A66) 0%, #f59e0b 100%) !important;">
                        <h5 class="modal-title font-secondary fw-semibold text-white" id="modalCargoConsultasTitle">
                            <i class="bi bi-cart-plus me-2"></i>Registrar Conceptos / Orden de Servicio
                        </h5>
                        <button type="button" class="btn-close btn-close-white shadow-none" data-bs-dismiss="modal"></button>
                    </div>
                    <div class="modal-body" style="background: var(--md-white-clinical, #F8FBFF);">
                        <div class="row g-3">
                            <!-- Columna Izquierda: Catálogo -->
                            <div class="col-lg-7">
                                <!-- Entrada manual -->
                                <div class="card border-0 shadow-sm p-3 mb-2 rounded-3" style="background: white;">
                                    <label class="wizard-label mb-2"><i class="bi bi-pencil-square me-1 text-primary"></i>Entrada Manual</label>
                                    <div class="input-group input-group-sm">
                                        <input type="text" id="manual_nombre_consultas" class="form-control animate__animated" placeholder="Concepto (ej. Consulta Especialista)" style="border-radius: 8px 0 0 8px;">
                                        <span class="input-group-text fw-semibold">\$</span>
                                        <input type="number" id="manual_precio_consultas" class="form-control" style="max-width: 90px;" placeholder="0.00" step="0.01" min="0">
                                        <button type="button" onclick="agregarCargoManualConsultas()" class="btn btn-navy px-3 fw-semibold" style="border-radius: 0 8px 8px 0;">
                                            <i class="bi bi-plus-lg"></i>
                                        </button>
                                    </div>
                                </div>

                                <!-- Buscador catálogo -->
                                <div class="position-relative mb-2">
                                    <i class="bi bi-search position-absolute top-50 start-0 translate-middle-y ms-3 small text-muted"></i>
                                    <input type="text" id="buscadorCatalogoConsultas" class="form-control form-control-sm ps-5 py-2 rounded-pill border shadow-sm" placeholder="Buscar en catálogo de servicios y productos..." oninput="filtrarCatalogoConsultas()">
                                </div>

                                <!-- Tabla catálogo -->
                                <div class="table-responsive shadow-sm" style="max-height: 220px; overflow-y: auto; border-radius: 10px; border: 1px solid #dee2e6; background: white;">
                                    <table class="table table-hover table-sm align-middle mb-0">
                                        <thead class="table-light" style="position: sticky; top: 0; z-index: 1;">
                                            <tr>
                                                <th class="ps-3 py-2 small fw-bold text-muted text-uppercase">Concepto</th>
                                                <th class="text-end py-2 small fw-bold text-muted text-uppercase">Precio</th>
                                                <th style="width: 60px;"></th>
                                            </tr>
                                        </thead>
                                        <tbody id="tablaCatalogoConsultas"></tbody>
                                    </table>
                                </div>
                            </div>

                            <!-- Columna Derecha: Carrito -->
                            <div class="col-lg-5">
                                <div class="card border-0 shadow-sm p-3 h-100 d-flex flex-column rounded-3" style="background: white;">
                                    <h6 class="fw-bold mb-2 text-navy small text-uppercase">
                                        <i class="bi bi-cart3 me-1 text-primary"></i>Resumen de la Orden
                                    </h6>
                                    <div id="listaCarritoConsultas" class="flex-grow-1 overflow-auto mb-3" style="max-height: 250px;"></div>
                                    <div class="p-3 rounded-3 mt-auto bg-light border">
                                        <div class="d-flex justify-content-between align-items-center mb-2">
                                            <span class="small fw-bold text-muted">TOTAL CARGOS</span>
                                            <span class="fw-bold fs-4 text-navy" id="carritoTotalConsultas">\$0.00</span>
                                        </div>
                                        <button type="button" class="btn btn-warning w-100 py-2 fw-bold text-white shadow-sm" onclick="confirmarCargosConsultas()">
                                            <i class="bi bi-check-circle me-1"></i>CONFIRMAR CONCEPTOS
                                        </button>
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
        
        <script>
        const cotizacionesData = $json_cots;
        const historialTratamiento = $json_historial;

        // Función de saneamiento y normalización estricta UTF-8
        function fixUTF8(str) {
            if (!str || typeof str !== 'string') return '';
            try {
                if (str.indexOf('Ã') !== -1 || str.indexOf('Â') !== -1) {
                    return decodeURIComponent(escape(str));
                }
            } catch(e) {}
            return str;
        }
        
        // Carrito de conceptos directos de la consulta activa
        var carritoConsulta = carritoConsulta || [];
        var catalogoMasterConsultas = [];
        var carritoLocalConsultas = [];
        
        async function abrirModalCargoConsultas() {
            const el = document.getElementById('modalCargoConsultas');
            if (!el) return console.error("Modal Cargo Consultas no encontrado");
            
            if (el.parentElement !== document.body) {
                document.body.appendChild(el);
            }
            
            carritoLocalConsultas = JSON.parse(JSON.stringify(carritoConsulta || [])); // Clonar
            refrescarGUICarritoConsultas();
            
            const m = bootstrap.Modal.getOrCreateInstance(el);
            m.show();
            
            // Cargar catálogo si no está cargado
            if (catalogoMasterConsultas.length === 0) {
                try {
                    const res = await fetch('../api/estado_cuenta_api.pl', { 
                        method: 'POST', 
                        body: new URLSearchParams({accion: 'get_catalogo'}), 
                        credentials: 'same-origin' 
                    });
                    const data = await res.json();
                    catalogoMasterConsultas = [];
                    if (data.is_universal && data.catalogo) {
                        (data.catalogo.items || []).forEach(function(c) {
                            var pObj = (c.precios || []).find(p => p.tipo_tarifa === 'ESTANDAR') || (c.precios || [])[0];
                            var precio = pObj ? parseFloat(pObj.precio_publico || 0) : 0;
                            catalogoMasterConsultas.push({ id: c.id_item, nombre: fixUTF8(c.concepto || c.nombre), precio: precio, is_producto: false });
                        });
                        (data.catalogo.productos || []).forEach(function(p) {
                            catalogoMasterConsultas.push({
                                id: 'P-' + p.id_prod,
                                id_prod: String(p.id_prod),
                                nombre: fixUTF8(p.nombre),
                                precio: parseFloat(p.precio) || 0,
                                cantidad: parseInt(p.cantidad !== undefined ? p.cantidad : 0, 10),
                                stock_minimo: parseInt(p.stock_minimo !== undefined ? p.stock_minimo : 5, 10),
                                is_producto: true
                            });
                        });
                    } else {
                        (data.servicios || []).forEach(function(s) {
                            catalogoMasterConsultas.push({ id: s.id, nombre: fixUTF8(s.nombre), precio: parseFloat(s.precio) || 0, is_producto: false });
                        });
                        (data.productos || []).forEach(function(p) {
                            catalogoMasterConsultas.push({
                                id: p.id || ('P-' + p.id_prod),
                                id_prod: String(p.id_prod || String(p.id || '').replace(/^P-/, '')),
                                nombre: fixUTF8(p.nombre),
                                precio: parseFloat(p.precio) || 0,
                                cantidad: parseInt(p.cantidad !== undefined ? p.cantidad : 0, 10),
                                stock_minimo: parseInt(p.stock_minimo !== undefined ? p.stock_minimo : 5, 10),
                                is_producto: true
                            });
                        });
                    }
                } catch(e) {
                    console.error("Fallo al cargar catálogo:", e);
                }
            }
            renderCatalogoGUIConsultas();
        }
        
        function renderCatalogoGUIConsultas(f = '') {
            const tbody = document.getElementById('tablaCatalogoConsultas'); if(!tbody) return;
            tbody.innerHTML = '';
            const filtered = catalogoMasterConsultas.filter(i => (i.nombre||'').toLowerCase().includes(f.toLowerCase()));
            
            filtered.forEach(it => {
                const nombreSano = fixUTF8(it.nombre);
                let badgeStock = '';
                let isAgotado = false;
                if (it.is_producto) {
                    const stockAct = parseInt(it.cantidad !== undefined ? it.cantidad : 0, 10);
                    const stockMin = parseInt(it.stock_minimo !== undefined ? it.stock_minimo : 5, 10);
                    if (stockAct <= 0) {
                        isAgotado = true;
                        badgeStock = '<span class="badge bg-danger bg-opacity-10 text-danger border border-danger ms-2" style="font-size:0.65rem;">Agotado (0)</span>';
                    } else if (stockAct <= stockMin) {
                        badgeStock = `<span class="badge bg-warning bg-opacity-10 text-warning border border-warning ms-2" style="font-size:0.65rem;">Bajo Stock: \${stockAct} u.</span>`;
                    } else {
                        badgeStock = `<span class="badge bg-info bg-opacity-10 text-info border border-info ms-2" style="font-size:0.65rem;">Stock: \${stockAct} u.</span>`;
                    }
                }
                const rowStyle = isAgotado ? 'cursor:not-allowed; opacity:0.6;' : 'cursor:pointer;';
                const rowClick = isAgotado
                    ? `Swal.fire("Producto Agotado", "Este producto no cuenta con existencias disponibles (Stock: 0).", "error")`
                    : `agregarAlCarritoConsultas('\${it.id}')`;
                tbody.innerHTML += `
                    <tr style="\${rowStyle}" onclick="\${rowClick}">
                        <td class="fw-bold text-dark small" style="max-width:250px;"><span class="text-truncate d-inline-block align-middle" style="max-width:170px;">\${nombreSano}</span>\${badgeStock}</td>
                        <td class="text-primary fw-bold text-end small">\$\${it.precio.toFixed(2)}</td>
                        <td class="text-center" style="width: 40px;">
                            <div class="btn btn-sm \${isAgotado ? 'btn-secondary' : 'btn-primary'} rounded-circle shadow-sm d-flex align-items-center justify-content-center" style="width:24px; height:24px; padding:0; border:none;"><i class="bi \${isAgotado ? 'bi-slash-circle' : 'bi-plus'}" style="font-size:1rem;"></i></div>
                        </td>
                    </tr>`;
            });
        }
        
        function filtrarCatalogoConsultas() {
            renderCatalogoGUIConsultas(document.getElementById('buscadorCatalogoConsultas').value);
        }
        
        function agregarCargoManualConsultas() {
            const n = document.getElementById('manual_nombre_consultas'), p = document.getElementById('manual_precio_consultas');
            if(!n.value || !p.value) {
                Swal.fire("Aviso", "Indique descripción y precio", "warning");
                return;
            }
            const id = 'MAN-'+Date.now();
            carritoLocalConsultas.push({ id, nombre: n.value, precio: parseFloat(p.value), cantidad: 1 });
            n.value = ''; p.value = ''; 
            refrescarGUICarritoConsultas();
        }
        
        function agregarAlCarritoConsultas(id) {
            const it = catalogoMasterConsultas.find(x => x.id === id); if(!it) return;
            const isProd = !!it.is_producto;
            const stockMax = isProd ? parseInt(it.cantidad !== undefined ? it.cantidad : 0, 10) : null;
            if (isProd && stockMax !== null && stockMax <= 0) {
                Swal.fire("Producto Agotado", `El producto "\${it.nombre}" se encuentra agotado (Stock: 0).`, "error");
                return;
            }
            let ex = carritoLocalConsultas.find(x => x.id === id);
            if(ex) {
                if (isProd && stockMax !== null && (ex.cantidad + 1) > stockMax) {
                    Swal.fire("Stock Insuficiente", `Solo hay \${stockMax} unidad(es) disponible(s) de "\${it.nombre}".`, "warning");
                    return;
                }
                ex.cantidad++;
            } else {
                carritoLocalConsultas.push({
                    id: it.id,
                    id_prod: it.id_prod || '',
                    is_producto: isProd ? 1 : 0,
                    stock_max: stockMax,
                    nombre: it.nombre,
                    precio: parseFloat(it.precio),
                    cantidad: 1
                });
            }
            refrescarGUICarritoConsultas();
        }
        
        function refrescarGUICarritoConsultas() {
            const uli = document.getElementById('listaCarritoConsultas'); if(!uli) return;
            uli.innerHTML = carritoLocalConsultas.length === 0 ? '<div class="text-center py-4 text-muted fw-bold small">El carrito está vacío.</div>' : '';
            let total = 0;
            carritoLocalConsultas.forEach((c, i) => {
                const st = c.precio * c.cantidad; total += st;
                const nombreSano = fixUTF8(c.nombre);
                uli.innerHTML += `
                    <div class="bg-light p-2 rounded-3 border mb-2 d-flex justify-content-between align-items-center">
                        <div class="lh-sm" style="max-width:60%;">
                            <span class="fw-bold text-dark text-truncate d-block small">\${nombreSano}</span>
                            <small class="text-muted">\$\${c.precio.toFixed(2)} c/u</small>
                        </div>
                        <div class="d-flex align-items-center gap-2">
                            <div class="d-flex align-items-center gap-1 bg-white rounded-pill px-2 py-0 border shadow-sm">
                                <button type="button" class="btn btn-sm btn-light rounded-circle p-1 d-flex align-items-center justify-content-center" style="width: 20px; height: 20px;" onclick="updateLocalCartQty(\${i}, -1)"><i class="bi bi-dash"></i></button>
                                <span class="fw-bold px-1" style="font-size:0.85rem;">\${c.cantidad}</span>
                                <button type="button" class="btn btn-sm btn-light rounded-circle p-1 d-flex align-items-center justify-content-center" style="width: 20px; height: 20px;" onclick="updateLocalCartQty(\${i}, 1)"><i class="bi bi-plus"></i></button>
                            </div>
                            <span class="fw-bold text-navy small" style="min-width: 60px; text-align:right;">\$\${st.toFixed(2)}</span>
                            <button type="button" class="btn btn-sm btn-outline-danger border-0 p-1" onclick="removeLocalCartItem(\${i})"><i class="bi bi-trash"></i></button>
                        </div>
                    </div>`;
            });
            const tv = document.getElementById('carritoTotalConsultas');
            if (tv) tv.innerText = '\$' + total.toFixed(2);
        }
        
        function updateLocalCartQty(idx, delta) {
            const item = carritoLocalConsultas[idx];
            if (!item) return;
            if (delta > 0 && item.is_producto && item.stock_max !== null && item.stock_max !== undefined) {
                if ((item.cantidad + delta) > item.stock_max) {
                    Swal.fire("Stock Insuficiente", `Solo hay \${item.stock_max} unidad(es) disponible(s) de "\${item.nombre}".`, "warning");
                    return;
                }
            }
            if (item.cantidad + delta <= 0) {
                carritoLocalConsultas.splice(idx, 1);
            } else {
                item.cantidad += delta;
            }
            refrescarGUICarritoConsultas();
        }
        
        function removeLocalCartItem(idx) {
            carritoLocalConsultas.splice(idx, 1);
            refrescarGUICarritoConsultas();
        }
        
        function confirmarCargosConsultas() {
            carritoConsulta = JSON.parse(JSON.stringify(carritoLocalConsultas)); // Guardar
            cargarCajaDesdeRegistro();
            
            const modalEl = document.getElementById('modalCargoConsultas');
            if (modalEl) {
                const m = bootstrap.Modal.getInstance(modalEl);
                if (m) m.hide();
            }
        }
        
        function removerCargoDirecto(idx) {
            carritoConsulta.splice(idx, 1);
            cargarCajaDesdeRegistro();
        }
        
        function cargarCajaDesdeRegistro() {
            const cotSelect = document.getElementById('f_id_cotizacion');
            const convertirCheck = document.getElementById('f_convertir_tratamiento');
            
            const noCotCard = document.getElementById('caja-no-cotizacion');
            const workflowCont = document.getElementById('caja-workflow-container');
            
            const isTratamientoActivo = historialTratamiento && historialTratamiento.tiene_tratamiento;
            const tieneCotizacion = cotSelect && cotSelect.value && cotSelect.value !== 'ninguna' && cotSelect.value !== '';
            const isNuevaConversion = !isTratamientoActivo && tieneCotizacion && (!convertirCheck || convertirCheck.checked);
            
            // Banner de Detección de Cobro Anticipado en Recepción
            const tienePrePagoRecepcion = (historialTratamiento && (
                (historialTratamiento.abonos && historialTratamiento.abonos.some(a => (a.concepto||'').includes('Recepción') || (a.concepto||'').includes('Recepcion'))) ||
                (historialTratamiento.cargos && historialTratamiento.cargos.some(c => (c.concepto||'').includes('Recepción') || (c.concepto||'').includes('Recepcion')))
            ));
            let alertPrePago = document.getElementById('caja-prepago-alert');
            if (tienePrePagoRecepcion) {
                if (!alertPrePago) {
                    alertPrePago = document.createElement('div');
                    alertPrePago.id = 'caja-prepago-alert';
                    alertPrePago.className = 'alert alert-success border-0 rounded-4 shadow-sm mb-4 p-3 d-flex align-items-center';
                    alertPrePago.innerHTML = `<i class="bi bi-check-circle-fill fs-3 text-success me-3"></i><div><h6 class="fw-bold mb-0" style="color: #065f46;"><i class="bi bi-shield-check me-1"></i>Consulta Pagada en Recepción</h6><p class="small mb-0 text-success-emphasis">El pago por concepto de consulta ya fue cobrado e ingresado en Recepción. Saldo pendiente \\\$0.00.</p></div>`;
                    if (workflowCont) workflowCont.insertBefore(alertPrePago, workflowCont.firstChild);
                }
            } else if (alertPrePago) {
                alertPrePago.remove();
            }

            // Banner de Consulta Subsecuente / Continuación de Tratamiento
            const esContinuacion = historialTratamiento && historialTratamiento.es_consulta_continuacion;
            const saldoPrevioVal = (historialTratamiento && historialTratamiento.saldo_global_paciente) ? parseFloat(historialTratamiento.saldo_global_paciente) : 0;
            let alertContinuacion = document.getElementById('caja-continuacion-alert');
            if (esContinuacion && !tienePrePagoRecepcion && !tieneCotizacion && !isNuevaConversion) {
                if (!alertContinuacion) {
                    alertContinuacion = document.createElement('div');
                    alertContinuacion.id = 'caja-continuacion-alert';
                    alertContinuacion.className = 'alert alert-info border-0 rounded-4 shadow-sm mb-4 p-3 d-flex align-items-center';
                    const txtSaldo = saldoPrevioVal > 0 
                        ? `Saldo pendiente de atención anterior: <strong class="text-danger">\\\$\${saldoPrevioVal.toFixed(2)}</strong>. La consulta de seguimiento aplica tarifa \\\$0.00.`
                        : `Sin saldo pendiente de consultas previas. La consulta de seguimiento aplica tarifa \\\$0.00 (Recibo en \\\$0.00).`;
                    alertContinuacion.innerHTML = `<i class="bi bi-clock-history fs-3 text-info me-3"></i><div><h6 class="fw-bold mb-0 text-navy"><i class="bi bi-person-check-fill me-1"></i>Consulta de Continuación / Seguimiento</h6><p class="small mb-0 text-muted">\${txtSaldo}</p></div>`;
                    if (workflowCont) workflowCont.insertBefore(alertContinuacion, workflowCont.firstChild);
                }
            } else if (alertContinuacion) {
                alertContinuacion.remove();
            }

            // Si la cotización en Step Registro es ninguna/vacía, por default seleccionar 'Cerrado' (Alta médica)
            if (!cotSelect || !cotSelect.value || cotSelect.value === 'ninguna' || cotSelect.value === '') {
                const estadoTratSelect = document.getElementById('f_caja_estado_tratamiento');
                if (estadoTratSelect && (!estadoTratSelect.dataset.userChanged)) {
                    estadoTratSelect.value = 'Cerrado';
                }
            }

            // Precargar concepto de Consulta Médica o Continuación según antecedente clínico
            if (tienePrePagoRecepcion) {
                if (carritoConsulta && carritoConsulta.length > 0) {
                    carritoConsulta = carritoConsulta.filter(c => c.id !== 'CONS-BASE' && c.id !== 'CONS-SEGUIMIENTO');
                }
            } else if (!isTratamientoActivo && !isNuevaConversion && (!carritoConsulta || carritoConsulta.length === 0)) {
                if (esContinuacion) {
                    carritoConsulta = [];
                    if (saldoPrevioVal > 0) {
                        carritoConsulta.push({
                            id: 'SALDO-PREVIO',
                            nombre: 'Saldo Pendiente (Consulta Previa)',
                            precio: saldoPrevioVal,
                            cantidad: 1
                        });
                    }
                    carritoConsulta.push({
                        id: 'CONS-SEGUIMIENTO',
                        nombre: 'Consulta de Seguimiento / Continuación de Tratamiento',
                        precio: 0.00,
                        cantidad: 1
                    });
                } else {
                    const espeInput = document.querySelector('[name="especialidad"]');
                    const espeNombre = (espeInput && espeInput.value) ? fixUTF8(espeInput.value) : 'General';
                    carritoConsulta = [{ id: 'CONS-BASE', nombre: 'Consulta Médica (' + espeNombre + ')', precio: 500.00, cantidad: 1 }];
                }
            }

            const tieneCargosDirectos = carritoConsulta && carritoConsulta.length > 0;
            const tieneHistorialCaja = historialTratamiento && ((historialTratamiento.cargos && historialTratamiento.cargos.length > 0) || (historialTratamiento.abonos && historialTratamiento.abonos.length > 0));
            
            if (isTratamientoActivo || isNuevaConversion || tieneCargosDirectos || tienePrePagoRecepcion || tieneHistorialCaja) {
                noCotCard.style.display = 'none';
                workflowCont.style.display = 'block';
                
                const tbody = document.getElementById('caja-tbody-items');
                tbody.innerHTML = '';
                
                let totalCargosGenerales = 0;
                
                // 1. Mostrar Cargos del tratamiento activo / Cobros de Recepción
                if (isTratamientoActivo || tieneHistorialCaja) {
                    historialTratamiento.cargos.forEach(it => {
                        totalCargosGenerales += it.total;
                        const conceptoSano = fixUTF8(it.concepto);
                        tbody.innerHTML += `
                            <tr>
                                <td><span class="fw-bold text-dark text-uppercase small" style="letter-spacing:0.3px;">\${conceptoSano}</span></td>
                                <td class="text-end fw-semibold">\$\${it.total.toFixed(2)}</td>
                                <td class="text-center fw-bold text-muted">1</td>
                                <td class="text-end fw-black text-navy">\$\${it.total.toFixed(2)}</td>
                            </tr>
                        `;
                    });
                }
                
                // 2. Mostrar Cargos de nueva cotización
                if (isNuevaConversion) {
                    const idCot = cotSelect.value;
                    const cot = cotizacionesData[idCot];
                    if (cot) {
                        cot.items.forEach(it => {
                            totalCargosGenerales += it.subtotal;
                            const conceptoSano = fixUTF8(it.concepto);
                            tbody.innerHTML += `
                                <tr>
                                    <td><span class="fw-bold text-dark text-uppercase small" style="letter-spacing:0.3px;">\${conceptoSano}</span></td>
                                    <td class="text-end fw-semibold">\$\${it.precio.toFixed(2)}</td>
                                    <td class="text-center fw-bold text-muted">\${it.cantidad}</td>
                                    <td class="text-end fw-black text-navy">\$\${it.subtotal.toFixed(2)}</td>
                                </tr>
                            `;
                        });
                    }
                }
                
                // 3. Mostrar Cargos Directos (Carrito de Consulta)
                if (tieneCargosDirectos) {
                    tbody.innerHTML += `
                        <tr class="table-secondary">
                            <td colspan="4" class="fw-bold text-navy py-2"><i class="bi bi-plus-circle-fill me-2 text-primary"></i>Conceptos Adicionales / Directos</td>
                        </tr>
                    `;
                    
                    carritoConsulta.forEach((c, idx) => {
                        const itemSub = c.precio * c.cantidad;
                        totalCargosGenerales += itemSub;
                        const nombreSano = fixUTF8(c.nombre);
                        tbody.innerHTML += `
                            <tr>
                                <td>
                                    <span class="fw-bold text-dark text-uppercase small" style="letter-spacing:0.3px;">\${nombreSano}</span>
                                    <button type="button" class="btn btn-link text-danger p-0 ms-2" onclick="removerCargoDirecto(\${idx})" title="Eliminar cargo"><i class="bi bi-trash small"></i></button>
                                </td>
                                <td class="text-end fw-semibold">\$\${c.precio.toFixed(2)}</td>
                                <td class="text-center fw-bold text-muted">\${c.cantidad}</td>
                                <td class="text-end fw-black text-navy">\$\${itemSub.toFixed(2)}</td>
                            </tr>
                        `;
                    });
                }
                
                // 4. Mostrar Total Cargos y Abonos
                if (isTratamientoActivo || tieneHistorialCaja) {
                    tbody.innerHTML += `
                        <tr class="table-light">
                            <td colspan="3" class="text-end fw-bold text-uppercase small text-success">Total Cargos del Tratamiento</td>
                            <td class="text-end fw-bold text-success">\$\${totalCargosGenerales.toFixed(2)}</td>
                        </tr>
                    `;
                    
                    if (historialTratamiento.abonos.length > 0) {
                        historialTratamiento.abonos.forEach(ab => {
                            const abonoSano = fixUTF8(ab.concepto);
                            tbody.innerHTML += `
                                <tr class="text-success small">
                                    <td><i class="bi bi-arrow-return-right me-2"></i>\${abonoSano} (Fecha: \${ab.fecha})</td>
                                    <td colspan="2"></td>
                                    <td class="text-end fw-bold text-success">-\$\${ab.total.toFixed(2)}</td>
                                </tr>
                            `;
                        });
                    }
                }
                
                const totalAbonosHistoricos = (historialTratamiento && historialTratamiento.total_abonos) ? historialTratamiento.total_abonos : 0;
                let subtotalAcumulado = totalCargosGenerales - totalAbonosHistoricos;
                
                // 5. Agregar fila de total acumulado
                let labelTotal = "Total a Cobrar";
                if (isTratamientoActivo || tieneHistorialCaja) {
                    labelTotal = "Saldo Restante + Conceptos Adicionales";
                } else if (isNuevaConversion) {
                    labelTotal = "Total (Cotización + Adicionales)";
                }
                
                tbody.innerHTML += `
                    <tr class="table-warning border-top-2">
                        <td colspan="3" class="text-end fw-black text-uppercase small">\${labelTotal}</td>
                        <td class="text-end fw-black text-danger fs-6">\$\${subtotalAcumulado.toFixed(2)}</td>
                    </tr>
                `;
                
                    // Guardar JSON en input oculto
                document.getElementById('f_caja_items_json').value = JSON.stringify(carritoConsulta);
                
                // Actualizar inputs de caja
                actualizarMontoPago();
                if (typeof SOAPReactiveEngine !== 'undefined' && SOAPReactiveEngine.syncAll) {
                    SOAPReactiveEngine.syncAll();
                }
            } else {
                noCotCard.style.display = 'block';
                workflowCont.style.display = 'none';
                document.getElementById('f_caja_items_json').value = '[]';
            }
            
            // Lógica de ocultar "Gestión de Caja" y "Programación de Cita" si ya se pagó en recepción y no hay cargos extras (Supuesto A)
            const panelCaja = document.getElementById('panel-gestion-caja');
            const panelCita = document.getElementById('panel-programacion-cita');
            if (tienePrePagoRecepcion && (!carritoConsulta || carritoConsulta.length === 0)) {
                if (panelCaja) panelCaja.style.display = 'none';
                if (panelCita) panelCita.style.display = 'none';
                const estadoTratSelect = document.getElementById('f_caja_estado_tratamiento');
                if (estadoTratSelect) estadoTratSelect.value = 'Cerrado';
            } else {
                if (panelCaja) panelCaja.style.display = 'block';
                if (panelCita) panelCita.style.display = 'block';
            }
            
            toggleCitaWorkflow();
            verificarOdontoParaCaja();
        }
        
        function actualizarMontoPago() {
            const cotSelect = document.getElementById('f_id_cotizacion');
            const tipoPago = document.getElementById('f_caja_tipo_pago').value;
            const montoInput = document.getElementById('f_caja_monto_abono');
            
            const isTratamientoActivo = historialTratamiento && historialTratamiento.tiene_tratamiento;
            const isNuevaConversion = cotSelect && cotSelect.value;
            const tieneHistorialCaja = historialTratamiento && ((historialTratamiento.cargos && historialTratamiento.cargos.length > 0) || (historialTratamiento.abonos && historialTratamiento.abonos.length > 0));
            
            let totalAcumulado = 0;
            if (isTratamientoActivo || tieneHistorialCaja) {
                totalAcumulado = historialTratamiento.saldo_pendiente;
            } else if (isNuevaConversion) {
                const idCot = cotSelect.value;
                const cot = cotizacionesData[idCot];
                if (cot) totalAcumulado = cot.total;
            }
            
            // Sumar carritoConsulta
            if (carritoConsulta && carritoConsulta.length > 0) {
                carritoConsulta.forEach(c => {
                    totalAcumulado += c.precio * c.cantidad;
                });
            }
            
            const estadoTrat = document.getElementById('f_caja_estado_tratamiento') ? document.getElementById('f_caja_estado_tratamiento').value : '';
            
            if (estadoTrat === 'Cobro por recepción') {
                montoInput.value = '0.00';
                montoInput.readOnly = true;
            } else if (tipoPago === 'Liquidar') {
                montoInput.value = totalAcumulado.toFixed(2);
                montoInput.readOnly = true;
            } else {
                montoInput.value = '';
                montoInput.readOnly = false;
                montoInput.placeholder = "Ingrese abono parcial...";
                montoInput.focus();
            }
        }
        
        function toggleCitaWorkflow() {
            const estadoTrat = document.getElementById('f_caja_estado_tratamiento').value;
            const noReqCard = document.getElementById('cita-no-requerida');
            const reqCard = document.getElementById('cita-requerida-workflow');
            
            if (estadoTrat === 'Abierto') {
                noReqCard.style.display = 'none';
                reqCard.style.display = 'block';
            } else {
                noReqCard.style.display = 'block';
                reqCard.style.display = 'none';
            }
        }

        function verificarOdontoParaCaja() {
            const banner = document.getElementById('caja-odonto-banner');
            if (!banner) return;
            const statusTxt = document.getElementById('odonto-caja-status-text');
            const btnCargar = document.getElementById('btn-cargar-odonto-caja');
            
            const chk = document.querySelector('.odonto-chk:checked');
            if (chk) {
                banner.style.display = 'block';
                const alias = chk.getAttribute('data-alias') || 'Odontograma';
                const importe = parseFloat(chk.getAttribute('data-importe') || '0');
                const piezas = chk.getAttribute('data-piezas') || '0';
                
                const inputAlias = document.getElementById('f_odonto_alias_seleccionado');
                if (inputAlias) inputAlias.value = alias;
                
                if (statusTxt) {
                    statusTxt.innerHTML = `Odontograma asignado: <b>\${alias}</b> (\${piezas} piezas) &bull; Presupuesto pendiente: <b class="text-danger">\\\$\${importe.toFixed(2)} MXN</b>.`;
                }
                
                const yaCargados = carritoConsulta && carritoConsulta.some(c => c.id && c.id.startsWith('OD-T-'));
                if (btnCargar) {
                    btnCargar.style.display = 'inline-block';
                    if (yaCargados) {
                        btnCargar.className = 'btn btn-success btn-sm rounded-pill px-3 fw-bold';
                        btnCargar.innerHTML = '<i class="bi bi-check-circle me-1"></i> Tratamientos en Cuenta';
                        btnCargar.disabled = true;
                    } else if (importe > 0) {
                        btnCargar.className = 'btn btn-sm rounded-pill px-3 fw-bold shadow-xs';
                        btnCargar.style.border = '1px solid var(--md-teal-clinical, #19B7A5)';
                        btnCargar.style.color = 'var(--md-teal-clinical, #19B7A5)';
                        btnCargar.innerHTML = '<i class="bi bi-cart-plus me-1"></i> Cargar a Conceptos a Cobrar';
                        btnCargar.disabled = false;
                    } else {
                        btnCargar.style.display = 'none';
                    }
                }
            } else {
                banner.style.display = 'none';
                const inputAlias = document.getElementById('f_odonto_alias_seleccionado');
                if (inputAlias) inputAlias.value = '';
                if (statusTxt) {
                    statusTxt.innerHTML = '';
                }
                if (btnCargar) btnCargar.style.display = 'none';
            }
        }

        async function cargarTratamientosOdontoACaja() {
            const chk = document.querySelector('.odonto-chk:checked');
            if (!chk) {
                if (typeof Swal !== 'undefined') Swal.fire('Aviso', 'No hay ningún odontograma seleccionado en el Paso 3.', 'info');
                return;
            }
            const idOdonto = chk.value;
            const aliasOdonto = chk.getAttribute('data-alias') || '';
            const pacId = '$id_p';
            
            const inputAlias = document.getElementById('f_odonto_alias_seleccionado');
            if (inputAlias && aliasOdonto) inputAlias.value = aliasOdonto;

            if (typeof Swal !== 'undefined') {
                Swal.fire({
                    title: 'Cargando tratamientos dentales...',
                    didOpen: () => { Swal.showLoading(); }
                });
            }

            try {
                const res = await fetch('../api/odontograma_api.pl', {
                    method: 'POST',
                    body: new URLSearchParams({ accion: 'get_treatments', id_paciente: pacId, id_odonto: idOdonto }),
                    credentials: 'same-origin'
                });
                const data = await res.json();
                if (typeof Swal !== 'undefined') Swal.close();

                if (data.ok && data.items && data.items.length > 0) {
                    // Remover consulta base general si se cargan tratamientos dentales específicos
                    carritoConsulta = carritoConsulta.filter(c => c.id !== 'CONS-BASE');

                    let agregados = 0;
                    data.items.forEach(it => {
                        const existe = carritoConsulta.find(c => c.id === it.id);
                        if (!existe) {
                            carritoConsulta.push({
                                id: it.id,
                                nombre: fixUTF8(it.nombre),
                                precio: parseFloat(it.precio),
                                cantidad: parseInt(it.cantidad) || 1
                            });
                            agregados++;
                        }
                    });

                    if (inputAlias && (data.alias || aliasOdonto)) {
                        inputAlias.value = data.alias || aliasOdonto;
                    }

                    cargarCajaDesdeRegistro();
                    verificarOdontoParaCaja();

                    if (typeof Swal !== 'undefined') {
                        Swal.fire({
                            icon: 'success',
                            title: '¡Tratamientos Agregados a Caja!',
                            text: `Se cargaron \${agregados} tratamientos del odontograma (\${data.alias || aliasOdonto}) a los conceptos a cobrar.`,
                            timer: 2200,
                            showConfirmButton: false
                        });
                    }
                } else {
                    if (typeof Swal !== 'undefined') {
                        Swal.fire('Información', 'Este odontograma no contiene tratamientos presupuestados pendientes.', 'info');
                    }
                }
            } catch(e) {
                if (typeof Swal !== 'undefined') {
                    Swal.fire('Error', 'No se pudieron consultar los tratamientos: ' + e.message, 'error');
                }
            }
        }
        
        function abrirModalCitaConsulta() {
            const modalEl = document.getElementById('modalCita');
            if (modalEl) {
                if (modalEl.parentElement !== document.body) {
                    document.body.appendChild(modalEl);
                }
                
                const pNombre = "$paciente->{nombre}";
                const pId = "$paciente->{id_paciente}";
                
                const fPacienteInput = document.getElementById('f_paciente');
                const fIdPacienteInput = document.getElementById('f_id_paciente');
                
                if (fPacienteInput) fPacienteInput.value = pNombre;
                if (fIdPacienteInput) fIdPacienteInput.value = pId;
                
                const fFecha = document.getElementById('f_fecha');
                if (fFecha && !fFecha.value) {
                    const tmr = new Date();
                    tmr.setDate(tmr.getDate() + 1);
                    const tzoffset = tmr.getTimezoneOffset() * 60000;
                    fFecha.value = (new Date(tmr.getTime() - tzoffset)).toISOString().split('T')[0];
                }
                
                const myModal = bootstrap.Modal.getOrCreateInstance(modalEl);
                myModal.show();
                
                if (typeof renderSlots === 'function' && fFecha) {
                    renderSlots(fFecha.value);
                }
            }
        }
        
        window.onCitaAgendadaExito = function(idCita, fecha, hora) {
            const citaIdInput = document.getElementById('f_proxima_cita_id');
            const statusCard = document.getElementById('cita-status-card');
            const statusIcon = document.getElementById('cita-status-icon');
            const statusText = document.getElementById('cita-status-text');
            const statusDetail = document.getElementById('cita-status-detail');
            
            if (citaIdInput) {
                citaIdInput.value = idCita;
                
                statusCard.classList.remove('bg-light');
                statusCard.classList.add('bg-success-subtle', 'border-success');
                statusIcon.className = 'bi bi-calendar-check-fill fs-2 text-success';
                statusText.innerText = "¡Cita Programada!";
                statusDetail.innerHTML = `Fecha: <strong>\${fecha}</strong><br>Hora: <strong>\${hora}</strong><br><small class="text-muted">(ID Cita: \${idCita})</small>`;
                
                const modalEl = document.getElementById('modalCita');
                if (modalEl) {
                    const m = bootstrap.Modal.getInstance(modalEl);
                    if (m) m.hide();
                }
                
                Swal.fire({
                    icon: 'success',
                    title: 'Cita Agendada',
                    text: `La próxima cita se programó para el \${fecha} a las \${hora}.`,
                    timer: 2500,
                    showConfirmButton: false
                });
            }
        };
        
        function validarPasoCajaYContinuar() {
            const cotSelect = document.getElementById('f_id_cotizacion');
            const convertirCheck = document.getElementById('f_convertir_tratamiento');
            const tienePrePagoRecepcion = (historialTratamiento && (
                (historialTratamiento.abonos && historialTratamiento.abonos.some(a => (a.concepto||'').includes('Recepción') || (a.concepto||'').includes('Recepcion'))) ||
                (historialTratamiento.cargos && historialTratamiento.cargos.some(c => (c.concepto||'').includes('Recepción') || (c.concepto||'').includes('Recepcion')))
            ));
            
            // Supuesto A: Si es prepago en recepción y sin items adicionales, continuar directo al cierre
            if (tienePrePagoRecepcion && (!carritoConsulta || carritoConsulta.length === 0)) {
                WizardController.nextStep();
                if (typeof verificarYProcederReciboPrevio === 'function') {
                    verificarYProcederReciboPrevio();
                }
                return;
            }
            
            const isTratamientoActivo = historialTratamiento && historialTratamiento.tiene_tratamiento;
            const isNuevaConversion = cotSelect && cotSelect.value && convertirCheck && convertirCheck.checked;
            const tieneCargosDirectos = carritoConsulta && carritoConsulta.length > 0;
            const estadoTratSelect = document.getElementById('f_caja_estado_tratamiento');
            const estadoTrat = estadoTratSelect ? estadoTratSelect.value : '';
            
            if (isTratamientoActivo || isNuevaConversion || tieneCargosDirectos) {
                const montoInput = document.getElementById('f_caja_monto_abono');
                const montoVal = parseFloat(montoInput ? montoInput.value : 0) || 0;
                
                let maxMonto = 0;
                if (isTratamientoActivo) {
                    maxMonto = historialTratamiento.saldo_pendiente;
                } else if (isNuevaConversion) {
                    const idCot = cotSelect.value;
                    const cot = cotizacionesData[idCot];
                    if (cot) maxMonto = cot.total;
                }
                
                if (carritoConsulta && carritoConsulta.length > 0) {
                    carritoConsulta.forEach(c => {
                        maxMonto += c.precio * c.cantidad;
                    });
                }
                
                if (montoVal < 0) {
                    Swal.fire('Atención', 'Por favor, ingrese un monto de abono válido.', 'warning');
                    return;
                }
                
                // Supuesto C: Si el cobro se enviará a Recepción, el abono del médico es 0.00, omitir la validación de exceso
                if (estadoTrat !== 'Cobro por recepción' && montoVal > maxMonto) {
                    Swal.fire('Atención', `El monto a pagar (\$\${montoVal.toFixed(2)}) no puede ser mayor al saldo pendiente (\$\${maxMonto.toFixed(2)}).`, 'warning');
                    return;
                }
                
                const citaId = document.getElementById('f_proxima_cita_id') ? document.getElementById('f_proxima_cita_id').value : '';
                
                if (estadoTrat === 'Abierto' && !citaId) {
                    // Make it optional - just inform the user
                    console.log("Tratamiento abierto sin cita programada.");
                }
            }
            
            WizardController.nextStep();
            if (typeof verificarYProcederReciboPrevio === 'function') {
                verificarYProcederReciboPrevio();
            }
        }
        </script>
    };
}
1;
