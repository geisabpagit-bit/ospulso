// Helper de seguridad HTML
function escapeHtml(str) {
    if (!str) return '';
    return String(str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#39;');
}

// Helpers globales para toggles de detalle en Antecedentes
window.toggleDetalle = function(selectEl, containerId) {
    const cont = document.getElementById(containerId);
    if (!cont) return;
    if (selectEl.value === 'Sí' || selectEl.value === 'Si') {
        cont.classList.remove('d-none');
    } else {
        cont.classList.add('d-none');
        const input = cont.querySelector('input');
        if (input) input.value = '';
    }
};

window.toggleAlimentacionOtro = function(selectEl) {
    const cont = document.getElementById('pnp_alimentacion_otro_cont');
    if (!cont) return;
    if (selectEl.value === 'Otro') {
        cont.classList.remove('d-none');
    } else {
        cont.classList.add('d-none');
        const input = cont.querySelector('input');
        if (input) input.value = '';
    }
};

// --- CONTROL DE IMPORTACIÓN DE RAMA FAMILIAR (MUNICIPIO / ESTADO) ---
let debounceTimerBusquedaEmp = null;

function getCrudMunicipioConfig() {
    const cfgEl = document.getElementById('crudPacienteConfig');
    const ds = cfgEl ? cfgEl.dataset : {};
    return {
        hasEstado: (ds.hasPacientesEstado === '1' || window.HAS_PACIENTES_ESTADO === 1),
        clues: ds.orgClues || window.ORG_CLUES || ''
    };
}

function actualizarAvanceModalCrud(av) {
    if (!av) return;
    const pctEmp = Number(av.pct_empleados || 0).toFixed(2);
    const pctReg = Number(av.pct_registros || 0).toFixed(2);
    const empImp = Number(av.empleados_importados || 0).toLocaleString('es-MX');
    const empTot = Number(av.empleados_totales || 0).toLocaleString('es-MX');
    const empPen = Number(av.empleados_pendientes || 0).toLocaleString('es-MX');
    const regImp = Number(av.registros_importados || 0).toLocaleString('es-MX');
    const regTot = Number(av.registros_totales || 0).toLocaleString('es-MX');
    const regPen = Number(av.registros_pendientes || 0).toLocaleString('es-MX');

    const setTxt = (id, txt) => { const e = document.getElementById(id); if (e) e.textContent = txt; };
    const setWid = (id, w)   => { const e = document.getElementById(id); if (e) e.style.width = Math.min(100, Math.max(0, Number(w || 0))) + '%'; };

    setTxt('crudModPctEmpleados', pctEmp + '%');
    setWid('crudModBarEmpleados', pctEmp);
    setTxt('crudModCntEmpleados', empImp + ' / ' + empTot + ' empleados (ramas completas)');
    setTxt('crudModPendEmpleados', empPen + ' por importar');

    setTxt('crudModPctRegistros', pctReg + '%');
    setWid('crudModBarRegistros', pctReg);
    setTxt('crudModCntRegistros', regImp + ' / ' + regTot + ' registros totales');
    setTxt('crudModPendRegistros', regPen + ' por importar');
}

window.cargarAvanceModalCrud = function() {
    const cfg = getCrudMunicipioConfig();
    if (!cfg.hasEstado) return;
    $.ajax({
        url: '../api/importar_rama_familiar_api.pl',
        type: 'POST',
        data: { accion: 'resumen_avance', clues: cfg.clues },
        dataType: 'json',
        success: function(res) {
            if (res && res.ok && res.avance) actualizarAvanceModalCrud(res.avance);
        }
    });
};

window.debounceBuscarEmpleadoModal = function(val) {
    clearTimeout(debounceTimerBusquedaEmp);
    if (!val || val.trim().length < 2) return;
    debounceTimerBusquedaEmp = setTimeout(() => {
        window.ejecutarBusquedaEmpleadoModal(false);
    }, 350);
};

window.abrirModalImportarEmpleado = function() {
    const el = document.getElementById('modalImportarEmpleado');
    if (!el) return;
    window.cargarAvanceModalCrud();
    if (window.bootstrap && bootstrap.Modal) {
        const modal = bootstrap.Modal.getOrCreateInstance(el);
        modal.show();
    } else {
        $(el).modal('show');
    }
    setTimeout(() => {
        const inp = document.getElementById('iptBuscarEmpleadoModal');
        if (inp) {
            inp.focus();
            inp.select();
        }
    }, 350);
};

window.ejecutarBusquedaEmpleadoModal = function(mostrarPendientes) {
    const inp = document.getElementById('iptBuscarEmpleadoModal');
    const cont = document.getElementById('resultadosEmpleadoModalCont');
    if (!cont) return;
    const qStr = inp ? inp.value.trim() : '';
    if (!mostrarPendientes && qStr.length < 2) {
        cont.innerHTML = `<div class="alert alert-warning py-2 px-3 small m-2"><i class="bi bi-exclamation-circle me-1"></i>Ingresa al menos 2 caracteres o dígitos para buscar, o pulsa <b>Ver Pendientes</b>.</div>`;
        return;
    }

    cont.innerHTML = `
        <div class="text-center py-5 text-muted">
            <div class="spinner-border text-primary spinner-border-sm me-2" role="status"></div>
            <span class="small fw-semibold">Buscando ramas familiares pendientes...</span>
        </div>`;

    const cfg = getCrudMunicipioConfig();
    $.ajax({
        url: '../api/importar_rama_familiar_api.pl',
        type: 'POST',
        data: {
            accion: 'buscar_ramas',
            q: mostrarPendientes ? '' : qStr,
            mostrar_pendientes: mostrarPendientes ? '1' : '0',
            clues: cfg.clues
        },
        dataType: 'json',
        success: function(res) {
            if (!res || !res.ok) {
                cont.innerHTML = `<div class="alert alert-danger py-2 px-3 small m-2">${escapeHtml((res && res.msg) || 'No se pudo consultar el padrón.')}</div>`;
                return;
            }
            if (res.avance) actualizarAvanceModalCrud(res.avance);
            const ramas = res.ramas || [];
            if (ramas.length === 0) {
                cont.innerHTML = `
                    <div class="text-center py-4 text-muted">
                        <i class="bi bi-check2-circle fs-1 text-success opacity-75 d-block mb-2"></i>
                        <span class="fw-bold small text-dark">Sin ramas pendientes para este criterio</span>
                        <p class="text-muted small m-0" style="font-size:0.75rem;">La rama ya fue importada por completo o no existe activa en el padrón vigente.</p>
                    </div>`;
                return;
            }

            let html = '<div class="d-flex flex-column gap-2.5">';
            ramas.forEach((rama) => {
                const numEmp = escapeHtml(rama.num_empleado);
                const depHtml = rama.dependencia
                    ? `<span class="badge bg-light text-secondary border rounded-pill px-2 py-0.5 text-truncate" style="max-width:260px; font-size:0.68rem;"><i class="bi bi-building me-1"></i>${escapeHtml(rama.dependencia)}</span>`
                    : '';
                const badgeAct = rama.es_actualizacion
                    ? `<span class="badge bg-warning-subtle text-warning-emphasis border border-warning-subtle rounded-pill px-2 py-0.5" style="font-size:0.67rem;"><i class="bi bi-stars me-1"></i>+${rama.pendientes_count} pendiente(s)</span>`
                    : `<span class="badge rounded-pill px-2 py-0.5" style="background: rgba(25, 183, 165, 0.14); color: #0f766e; font-size:0.67rem;">${rama.total_miembros} integrante(s)</span>`;

                let miembrosHtml = '';
                (rama.miembros || []).forEach((m) => {
                    const isTit = !!m.es_titular;
                    const yaImp = !!m.ya_importado;
                    const relBadge = isTit
                        ? `<span class="badge rounded-pill px-2 py-0.5 text-white" style="background: var(--md-blue-deep, #0A2A66); font-size:0.62rem;">Titular</span>`
                        : `<span class="badge bg-info-subtle text-info-emphasis rounded-pill px-2 py-0.5" style="font-size:0.62rem;">${escapeHtml(m.relacion || 'Beneficiario')}</span>`;

                    const empObj = {
                        num_empleado: rama.num_empleado,
                        nombre: m.nombre,
                        relacion: m.relacion,
                        dependencia: m.dependencia || rama.dependencia || '',
                        telefono: m.telefono || '',
                        correo: m.correo || ''
                    };
                    const empJson = JSON.stringify(empObj).replace(/'/g, "&apos;");
                    const accionMiembro = yaImp
                        ? `<span class="badge bg-secondary-subtle text-secondary rounded-pill px-2 py-0.5" style="font-size:0.62rem;"><i class="bi bi-check-lg me-1"></i>Ya importado</span>`
                        : `<button type="button" class="btn btn-outline-secondary btn-sm rounded-pill py-0 px-2" style="font-size:0.66rem;" title="Volcar solo este integrante al formulario" onclick='window.seleccionarEmpleadoParaImportar(${empJson})'>Volcar a ficha</button>`;

                    miembrosHtml += `
                        <div class="d-flex align-items-center justify-content-between gap-2 py-1 px-2 rounded-2 ${yaImp ? 'opacity-50 bg-light' : 'bg-white border-bottom border-light'}">
                            <div class="d-flex align-items-center gap-2 overflow-hidden flex-grow-1 min-w-0">
                                <i class="bi ${isTit ? 'bi-person-fill-check text-primary' : 'bi-person text-secondary'} flex-shrink-0"></i>
                                <span class="small fw-semibold text-truncate ${yaImp ? 'text-decoration-line-through text-muted' : 'text-dark'}" style="font-size:0.78rem;">${escapeHtml(m.nombre)}</span>
                                ${relBadge}
                            </div>
                            <div class="flex-shrink-0">${accionMiembro}</div>
                        </div>`;
                });

                const btnTexto = rama.es_actualizacion
                    ? `Importar Pendientes (${rama.pendientes_count})`
                    : `Importar Rama (${rama.pendientes_count})`;

                html += `
                    <div class="card border shadow-xs rounded-3 overflow-hidden" id="crudRamaCard_${numEmp}" style="border-color: rgba(25, 183, 165, 0.45) !important;">
                        <div class="card-header bg-light py-2 px-3 d-flex flex-column flex-sm-row justify-content-between align-items-sm-center gap-2 border-bottom">
                            <div class="overflow-hidden flex-grow-1 min-w-0">
                                <div class="d-flex align-items-center gap-1.5 flex-wrap">
                                    <span class="badge rounded-pill text-white fw-bold px-2.5" style="background: var(--md-blue-deep, #0A2A66); font-size:0.7rem;">No. #${numEmp}</span>
                                    <span class="fw-bold text-dark small text-truncate" style="font-size:0.84rem;">${escapeHtml(rama.titular_nombre)}</span>
                                    ${badgeAct}
                                </div>
                                <div class="mt-1">${depHtml}</div>
                            </div>
                            <button type="button" class="btn btn-sm rounded-pill text-white px-3 py-1.5 fw-bold flex-shrink-0 shadow-xs" style="background: var(--md-teal-clinical, #19B7A5); font-size:0.75rem;" onclick="window.importarRamaDesdeCrud('${numEmp}', this)">
                                <i class="bi bi-cloud-arrow-down-fill me-1"></i>${btnTexto}
                            </button>
                        </div>
                        <div class="card-body p-2 bg-white d-flex flex-column gap-1">
                            ${miembrosHtml}
                        </div>
                    </div>`;
            });
            html += '</div>';
            cont.innerHTML = html;
        },
        error: function(xhr, status, err) {
            console.error("Error al buscar ramas:", err);
            cont.innerHTML = `<div class="alert alert-danger py-2 px-3 small m-2">Error de comunicación con el servidor al consultar el padrón.</div>`;
        }
    });
};

window.importarRamaDesdeCrud = function(numEmp, btnEl) {
    if (!numEmp) return;
    const origHtml = btnEl ? btnEl.innerHTML : '';
    if (btnEl) {
        btnEl.disabled = true;
        btnEl.innerHTML = '<span class="spinner-border spinner-border-sm me-1"></span>Importando...';
    }
    const cfg = getCrudMunicipioConfig();
    $.ajax({
        url: '../api/importar_rama_familiar_api.pl',
        type: 'POST',
        data: { accion: 'importar_rama', num_empleado: numEmp, clues: cfg.clues },
        dataType: 'json',
        success: function(res) {
            if (res && res.avance) actualizarAvanceModalCrud(res.avance);
            if (res && res.ok) {
                const card = document.getElementById('crudRamaCard_' + numEmp);
                if (card) card.remove();
                if (window.Swal) {
                    Swal.fire({
                        icon: 'success',
                        title: 'Rama Familiar Importada',
                        text: res.msg || 'Expedientes creados correctamente.',
                        showCancelButton: true,
                        confirmButtonColor: '#0A2A66',
                        cancelButtonColor: '#19B7A5',
                        confirmButtonText: 'Ir al Directorio',
                        cancelButtonText: 'Seguir importando'
                    }).then((r) => {
                        if (r.isConfirmed) {
                            window.location.href = 'pacientes.pl';
                        }
                    });
                }
            } else {
                if (btnEl) {
                    btnEl.disabled = false;
                    btnEl.innerHTML = origHtml;
                }
                if (window.Swal) {
                    Swal.fire('Atención', (res && res.msg) || 'No se pudo importar la rama.', 'warning');
                }
            }
        },
        error: function() {
            if (btnEl) {
                btnEl.disabled = false;
                btnEl.innerHTML = origHtml;
            }
            if (window.Swal) Swal.fire('Error', 'Error de conexión con el servidor.', 'error');
        }
    });
};

function setDependenciaValue(depNom, idDep) {
    const el = document.getElementById("dependencia");
    if (!el) return;
    const targetNom = String(depNom || '').trim();
    const targetId  = String(idDep || '').trim();
    if (el.tagName === 'SELECT') {
        let matched = false;
        const opts = Array.from(el.options || []);
        if (targetId) {
            const byId = opts.find(o => (o.dataset && o.dataset.idDep === targetId));
            if (byId) {
                el.value = byId.value;
                matched = true;
            }
        }
        if (!matched && targetNom) {
            const normTarget = targetNom.toLowerCase();
            const byName = opts.find(o => String(o.value || '').trim().toLowerCase() === normTarget);
            if (byName) {
                el.value = byName.value;
                matched = true;
            } else {
                const dynOpt = document.createElement('option');
                dynOpt.value = targetNom;
                dynOpt.textContent = targetNom;
                if (targetId) dynOpt.dataset.idDep = targetId;
                el.appendChild(dynOpt);
                el.value = targetNom;
                matched = true;
            }
        }
        if (!matched) el.value = '';
    } else {
        el.value = targetNom;
    }
}

function getSelectedDependenciaId() {
    const el = document.getElementById("dependencia");
    if (!el || el.tagName !== 'SELECT') return '';
    const opt = el.options && el.selectedIndex >= 0 ? el.options[el.selectedIndex] : null;
    return (opt && opt.dataset && opt.dataset.idDep) ? String(opt.dataset.idDep).trim() : '';
}

function setRelacionMunicipioValue(relVal, hasNumEmp) {
    const el = document.getElementById("relacion_municipio");
    if (!el) return;
    const r = String(relVal || '').trim();
    if (el.tagName === 'SELECT') {
        if (!r) {
            el.value = hasNumEmp ? 'Empleado' : '';
            return;
        }
        if (/^empleado$/i.test(r)) {
            el.value = 'Empleado';
        } else if (/^beneficiario$/i.test(r)) {
            el.value = 'Beneficiario';
        } else {
            const exists = Array.from(el.options || []).some(o => o.value === r);
            if (!exists) {
                const opt = document.createElement('option');
                opt.value = r;
                opt.textContent = r;
                el.appendChild(opt);
            }
            el.value = r;
        }
    } else {
        el.value = r;
    }
}

window.volcarEmpleadoAPaciente = function(emp) {
    if (!emp) return;
    const inputNom = document.getElementById("nombreCompleto");
    const inputTel = document.getElementById("telefono");
    const inputCor = document.getElementById("correo");
    const inputNum = document.getElementById("num_empleado_estado");
    const inputOcu = document.getElementById("ocupacion");
    const badgeOrig = document.getElementById("badgeOrigenEmpleado");

    if (inputNom && emp.nombre) {
        let normNom = String(emp.nombre).replace(/[^a-zA-ZáéíóúÁÉÍÓÚñÑüÜ\s]/g, '').replace(/\s+/g, ' ').trim().toUpperCase();
        inputNom.value = normNom;
    }
    if (inputTel && emp.telefono) {
        let cleanTel = String(emp.telefono).replace(/[^0-9\+]/g, '');
        if (cleanTel.length >= 7) inputTel.value = cleanTel;
    }
    if (inputCor && emp.correo) {
        inputCor.value = String(emp.correo).trim();
    }
    let depNom = emp.dependencia || (emp.id_dependencia ? 'Dependencia #' + emp.id_dependencia : '');
    setDependenciaValue(depNom, emp.id_dependencia || '');
    setRelacionMunicipioValue(emp.relacion || 'Empleado', !!emp.num_empleado);
    if (inputNum && emp.num_empleado) {
        inputNum.value = emp.num_empleado;
    }
    if (inputOcu && !inputOcu.value.trim()) {
        let ocuText = (emp.relacion && emp.relacion.toLowerCase() !== 'empleado') 
            ? 'Beneficiario (' + emp.relacion + ')' 
            : 'Servidor Público Municipal';
        if (emp.dependencia) ocuText += ' - ' + emp.dependencia;
        inputOcu.value = ocuText;
    }
    if (badgeOrig) {
        let relText = emp.relacion || 'Empleado';
        let numText = emp.num_empleado ? ` (#${emp.num_empleado})` : '';
        badgeOrig.innerHTML = `<i class="bi bi-building-check me-1"></i>Padrón Municipal: ${escapeHtml(relText)}${numText}`;
        badgeOrig.classList.remove('d-none');
    }

    if (inputNom) inputNom.dispatchEvent(new Event('input'));
};

window.seleccionarEmpleadoParaImportar = function(emp) {
    if (!emp) return;
    window.volcarEmpleadoAPaciente(emp);

    const el = document.getElementById('modalImportarEmpleado');
    if (el) {
        if (window.bootstrap && bootstrap.Modal) {
            const modal = bootstrap.Modal.getInstance(el);
            if (modal) modal.hide();
        } else {
            $(el).modal('hide');
        }
    }

    if (window.Swal) {
        Swal.fire({
            icon: 'success',
            title: 'Datos Importados',
            text: `Se cargó la ficha de ${emp.nombre} (${emp.relacion || 'Empleado'})`,
            timer: 2500,
            showConfirmButton: false,
            toast: true,
            position: 'top-end'
        });
    }
};

document.addEventListener("DOMContentLoaded", () => {
    const initBtn = document.getElementById("btnGuardarPaciente");
    const inputNombre = document.getElementById("nombreCompleto");
    const errorNombre = document.getElementById("errorNombre");
    const inputRfc = document.getElementById("rfc");
    const inputCurp = document.getElementById("curp");
    const inputTelefono = document.getElementById("telefono");
    const inputFechaNac = document.getElementById("fechaNac");

    // LÓGICA DE CÁLCULO DE EDAD Y MOSTRAR TUTOR SI MENOR DE 18 AÑOS
    function calcularEdadJS(fechaNacStr) {
        if (!fechaNacStr) return null;
        const nac = new Date(fechaNacStr + 'T00:00:00');
        if (isNaN(nac.getTime())) return null;
        const hoy = new Date();
        let edad = hoy.getFullYear() - nac.getFullYear();
        const m = hoy.getMonth() - nac.getMonth();
        if (m < 0 || (m === 0 && hoy.getDate() < nac.getDate())) {
            edad--;
        }
        return edad;
    }

    function evaluarEdadYTutor() {
        const fechaVal = inputFechaNac ? inputFechaNac.value : '';
        const edad = calcularEdadJS(fechaVal);
        const lblEdad = document.getElementById("lblEdadCalculada");
        const contTutor = document.getElementById("containerTutor");
        const inputTutor = document.getElementById("responsableTutor");

        if (edad !== null && !isNaN(edad)) {
            if (lblEdad) {
                lblEdad.innerText = `${edad} años` + (edad < 18 ? ' (Menor de edad)' : '');
                lblEdad.className = `badge ${edad < 18 ? 'bg-success-subtle text-success border border-success-subtle' : 'bg-primary text-white'} ms-2`;
                lblEdad.classList.remove('d-none');
            }
            if (edad < 18) {
                if (contTutor) contTutor.classList.remove('d-none');
                if (inputTutor) inputTutor.setAttribute('required', 'required');
            } else {
                if (contTutor) contTutor.classList.add('d-none');
                if (inputTutor) inputTutor.removeAttribute('required');
            }
        } else {
            if (lblEdad) lblEdad.classList.add('d-none');
            if (contTutor) contTutor.classList.add('d-none');
            if (inputTutor) inputTutor.removeAttribute('required');
        }
    }

    if (inputFechaNac) {
        inputFechaNac.addEventListener("change", evaluarEdadYTutor);
        inputFechaNac.addEventListener("input", evaluarEdadYTutor);
    }
    
    // --- VALIDACIÓN DE CORREO EXISTENTE AJAX ---
    const inputCorreo = document.getElementById("correo");
    if (inputCorreo) {
        inputCorreo.addEventListener("blur", function() {
            const val = this.value.trim();
            if (val && val.includes("@")) {
                $.ajax({
                    url: '../api/validar_correo_paciente_api.pl',
                    type: 'POST',
                    data: { correo: val },
                    dataType: 'json',
                    success: function(res) {
                        if(res.existe) {
                            Swal.fire({
                                title: 'Correo ya registrado',
                                text: 'Este correo ya pertenece a una cuenta de Paciente en el sistema. Puedes agregarlo pero compartirá el mismo acceso de usuario.',
                                icon: 'info',
                                toast: true,
                                position: 'top-end',
                                showConfirmButton: false,
                                timer: 5000
                            });
                        }
                    }
                });
            }
        });
    }

    // Helper para poblar select y su campo dependiente
    function setSelectAndToggle(selectId, val, containerId, inputId, inputVal) {
        const sel = document.getElementById(selectId);
        if (!sel) return;
        if (val) sel.value = val;
        if (containerId && inputId) {
            window.toggleDetalle(sel, containerId);
            if (inputVal && document.getElementById(inputId)) {
                document.getElementById(inputId).value = inputVal;
            }
        }
    }

    // LÓGICA DE ACTUALIZACIÓN HÍBRIDA (C vs U)
    const urlParams = new URLSearchParams(window.location.search);
    const editIdValEl = document.getElementById('editIdVal');
    const editId = urlParams.get('edit_id') || urlParams.get('id') || (editIdValEl ? editIdValEl.value : '');
    const accion = (editId && editId !== '') ? 'U' : (urlParams.get('accion') || 'C');

    // Mapeo Dinámico de Interfaz
    const elBreadcrumbInfo  = document.getElementById('breadcrumb-title');
    const elHeroTitle       = document.getElementById('page-hero-title');
    const elHeroSub         = document.getElementById('page-subtitle');
    const btnTextoGuardar   = document.getElementById('btn-text-guardar');

    if (accion === 'U' && editId) {
        // Modo Actualizar
        if (elHeroTitle) elHeroTitle.innerText = "Editar Expediente";
        if (elHeroSub) elHeroSub.innerText = "Modifica los datos que necesites corregir o complementar.";
        if (elBreadcrumbInfo) elBreadcrumbInfo.innerText = "Editando Paciente";
        if (btnTextoGuardar) btnTextoGuardar.innerText = "Actualizar Expediente";
        
        fetch('../api/pacientes_api.pl?accion=get_perfil&id=' + editId)
            .then(res => res.json())
            .then(data => {
                if (data.ok) {
                    if (elBreadcrumbInfo) elBreadcrumbInfo.innerText = "Editando Expediente de " + data.perfil.nombre;

                    inputNombre.value = data.perfil.nombre;
                    inputRfc.value = data.perfil.rfc || '';
                    inputCurp.value = data.perfil.curp || '';
                    if (inputFechaNac) inputFechaNac.value = data.perfil.fecha_nac || '';
                    
                    let dpGen = document.getElementById("genero");
                    if (dpGen && data.perfil.sexo) dpGen.value = data.perfil.sexo;
                    
                    let dpSangre = document.getElementById("tipoSangre");
                    if (dpSangre && data.perfil.tipo_sangre) dpSangre.value = data.perfil.tipo_sangre;

                    let dpECivil = document.getElementById("estadoCivil");
                    if (dpECivil && data.perfil.estado_civil) dpECivil.value = data.perfil.estado_civil;
                    
                    inputTelefono.value = data.perfil.telefono || '';
                    if (document.getElementById("correo")) document.getElementById("correo").value = data.perfil.correo !== 'No registrado' ? data.perfil.correo : '';
                    if (document.getElementById("ocupacion")) document.getElementById("ocupacion").value = data.perfil.ocupacion || '';
                    const depLoaded = data.perfil.dependencia || (data.perfil.antecedentes && data.perfil.antecedentes.dependencia) || '';
                    const idDepLoaded = data.perfil.id_dependencia || (data.perfil.antecedentes && data.perfil.antecedentes.id_dependencia) || '';
                    if (depLoaded || idDepLoaded) {
                        setDependenciaValue(depLoaded, idDepLoaded);
                    }
                    const numEmpLoaded = data.perfil.num_empleado_estado || data.perfil.num_empleado || '';
                    const relLoaded = data.perfil.relacion_municipio || (data.perfil.antecedentes && data.perfil.antecedentes.relacion_municipio) || '';
                    if (numEmpLoaded || relLoaded) {
                        setRelacionMunicipioValue(relLoaded, !!numEmpLoaded);
                    }
                    if (document.getElementById("num_empleado_estado") && numEmpLoaded) {
                        document.getElementById("num_empleado_estado").value = numEmpLoaded;
                        const badgeEl = document.getElementById("badgeOrigenEmpleado");
                        if (badgeEl) {
                            const relTxt = relLoaded ? `${escapeHtml(relLoaded)} ` : '';
                            badgeEl.innerHTML = `<i class="bi bi-building-check me-1"></i>Padr&oacute;n Municipal: ${relTxt}(#${escapeHtml(numEmpLoaded)})`;
                            badgeEl.classList.remove('d-none');
                        }
                    }
                    if (document.getElementById("idMedicoAsignado") && data.perfil.id_medico !== undefined) {
                        document.getElementById("idMedicoAsignado").value = data.perfil.id_medico;
                    }

                    if (data.perfil.tutor && document.getElementById("responsableTutor")) {
                        document.getElementById("responsableTutor").value = data.perfil.tutor;
                    }
                    evaluarEdadYTutor();

                    // Cargar Antecedentes si existen
                    if (data.perfil.antecedentes) {
                        const ant = data.perfil.antecedentes;
                        if (ant.heredofamiliares) {
                            const hf = ant.heredofamiliares;
                            setSelectAndToggle("hf_hipertension", hf.hipertension);
                            setSelectAndToggle("hf_diabetes", hf.diabetes);
                            setSelectAndToggle("hf_cardiopatias", hf.cardiopatias);
                            setSelectAndToggle("hf_cancer", hf.cancer, "hf_cancer_tipo_cont", "hf_cancer_tipo", hf.cancer_tipo);
                            setSelectAndToggle("hf_enfermedades", hf.enfermedades, "hf_enfermedades_esp_cont", "hf_enfermedades_especificar", hf.enfermedades_especificar);
                            setSelectAndToggle("hf_alergias", hf.alergias, "hf_alergias_esp_cont", "hf_alergias_especificar", hf.alergias_especificar);
                        }
                        if (ant.personales_patologicos) {
                            const pp = ant.personales_patologicos;
                            setSelectAndToggle("pp_cronicas", pp.cronicas, "pp_cronicas_esp_cont", "pp_cronicas_especificar", pp.cronicas_especificar);
                            setSelectAndToggle("pp_cirugias", pp.cirugias, "pp_cirugias_esp_cont", "pp_cirugias_especificar", pp.cirugias_especificar);
                            setSelectAndToggle("pp_hospitalizaciones", pp.hospitalizaciones, "pp_hosp_esp_cont", "pp_hospitalizaciones_especificar", pp.hospitalizaciones_especificar);
                            setSelectAndToggle("pp_alergias", pp.alergias, "pp_alergias_esp_cont", "pp_alergias_especificar", pp.alergias_especificar);
                            setSelectAndToggle("pp_tratamientos", pp.tratamientos, "pp_trat_esp_cont", "pp_tratamientos_especificar", pp.tratamientos_especificar);
                        }
                        if (ant.personales_no_patologicos) {
                            const pnp = ant.personales_no_patologicos;
                            setSelectAndToggle("pnp_tabaquismo", pnp.tabaquismo, "pnp_tab_cant_cont", "pnp_tabaquismo_cantidad", pnp.tabaquismo_cantidad);
                            setSelectAndToggle("pnp_alcohol", pnp.alcohol, "pnp_alc_frec_cont", "pnp_alcohol_frecuencia", pnp.alcohol_frecuencia);
                            setSelectAndToggle("pnp_drogas", pnp.drogas, "pnp_drogas_tipo_cont", "pnp_drogas_tipo", pnp.drogas_tipo);
                            setSelectAndToggle("pnp_actividad_fisica", pnp.actividad_fisica, "pnp_act_fisica_cont", "pnp_actividad_fisica_tipo", pnp.actividad_fisica_tipo);
                            if (pnp.alimentacion && document.getElementById("pnp_alimentacion")) {
                                document.getElementById("pnp_alimentacion").value = pnp.alimentacion;
                                window.toggleAlimentacionOtro(document.getElementById("pnp_alimentacion"));
                                if (pnp.alimentacion === 'Otro' && document.getElementById("pnp_alimentacion_otro")) {
                                    document.getElementById("pnp_alimentacion_otro").value = pnp.alimentacion_otro || '';
                                }
                            }
                        }
                        if (ant.domicilio) {
                            const dom = ant.domicilio;
                            if (dom.cp && document.getElementById("cp_paciente")) {
                                document.getElementById("cp_paciente").value = dom.cp;
                                if (window.buscarDomicilioPorCP) {
                                    window.buscarDomicilioPorCP(dom.cp, () => {
                                        if (dom.colonia && document.getElementById("colonia_paciente")) {
                                            document.getElementById("colonia_paciente").value = dom.colonia;
                                        }
                                    });
                                }
                            }
                            if (dom.entidad && document.getElementById("entidad_paciente")) document.getElementById("entidad_paciente").value = dom.entidad;
                            if (dom.municipio && document.getElementById("municipio_paciente")) document.getElementById("municipio_paciente").value = dom.municipio;
                            if (dom.calle && document.getElementById("calle_paciente")) document.getElementById("calle_paciente").value = dom.calle;
                            if (dom.num_ext && document.getElementById("num_ext_paciente")) document.getElementById("num_ext_paciente").value = dom.num_ext;
                            if (dom.num_int && document.getElementById("num_int_paciente")) document.getElementById("num_int_paciente").value = dom.num_int;
                        }
                    }
                }
            });
    } else {
        // Modo Registro Nuevo: Revisar si existe importación pendiente desde sessionStorage
        const pendingEmp = sessionStorage.getItem('sdm_import_empleado');
        if (pendingEmp) {
            try {
                const empObj = JSON.parse(pendingEmp);
                sessionStorage.removeItem('sdm_import_empleado');
                window.volcarEmpleadoAPaciente(empObj);
                if (window.Swal) {
                    Swal.fire({
                        toast: true,
                        position: 'top-end',
                        icon: 'success',
                        title: 'Empleado municipal importado',
                        text: 'Datos volcados a Información de Identidad.',
                        showConfirmButton: false,
                        timer: 3500
                    });
                }
            } catch (err) {
                console.error("Error al procesar empleado pendiente:", err);
            }
        } else {
            // Prefill automático desde Caja Rápida (?num_empleado=XXXX)
            const empParam = urlParams.get('num_empleado') || urlParams.get('emp') || '';
            if (empParam && empParam.trim() !== '') {
                const numClean = empParam.trim();
                const inputNumEl = document.getElementById("num_empleado_estado");
                if (inputNumEl) inputNumEl.value = numClean;
                setRelacionMunicipioValue('Empleado', true);
                const badgeEl = document.getElementById("badgeOrigenEmpleado");
                if (badgeEl) {
                    badgeEl.innerHTML = `<i class="bi bi-building-check me-1"></i>Padr&oacute;n Municipal (#${escapeHtml(numClean)})`;
                    badgeEl.classList.remove('d-none');
                }
            }
        }
    }

    // BUSCADOR SEPOMEX POR CP
    window.buscarDomicilioPorCP = function(cp, callback) {
        if (!cp) return;
        const cpClean = cp.replace(/\D/g, '');
        const statusEl = document.getElementById('cpStatus');
        const selectColonia = document.getElementById('colonia_paciente');
        const inputEntidad = document.getElementById('entidad_paciente');
        const inputMunicipio = document.getElementById('municipio_paciente');

        if (cpClean.length !== 5) {
            if (statusEl) statusEl.classList.add('d-none');
            return;
        }

        if (statusEl) {
            statusEl.innerHTML = '<span class="spinner-border spinner-border-sm me-1 text-primary"></span> Consultando SEPOMEX...';
            statusEl.className = 'small mt-1 fw-bold text-muted';
            statusEl.classList.remove('d-none');
        }

        fetch('../api/get_location.pl?cp=' + cpClean)
            .then(res => res.json())
            .then(data => {
                if (data && data.success) {
                    if (inputEntidad && data.entidad) inputEntidad.value = data.entidad;
                    if (inputMunicipio && data.municipio) inputMunicipio.value = data.municipio;
                    
                    if (selectColonia) {
                        const currentVal = selectColonia.value;
                        selectColonia.innerHTML = '<option value="">Seleccione Colonia / Asentamiento...</option>';
                        if (data.localidades && data.localidades.length > 0) {
                            data.localidades.forEach(loc => {
                                const opt = document.createElement('option');
                                opt.value = loc;
                                opt.textContent = loc;
                                selectColonia.appendChild(opt);
                            });
                            if (currentVal) {
                                selectColonia.value = currentVal;
                            } else if (data.localidades.length === 1) {
                                selectColonia.selectedIndex = 1;
                            }
                        }
                    }

                    if (statusEl) {
                        statusEl.innerHTML = '<span class="text-success"><i class="bi bi-check-circle-fill me-1"></i>CP Válido (' + (data.localidades ? data.localidades.length : 0) + ' asentamientos)</span>';
                    }
                } else {
                    if (statusEl) {
                        statusEl.innerHTML = '<span class="text-danger"><i class="bi bi-exclamation-triangle-fill me-1"></i>' + (data.message || 'Código Postal no localizado') + '</span>';
                    }
                }
                if (typeof callback === 'function') callback();
            })
            .catch(err => {
                console.error("Error buscando CP:", err);
                if (statusEl) {
                    statusEl.innerHTML = '<span class="text-danger"><i class="bi bi-exclamation-triangle-fill me-1"></i>Error de conexión al catálogo</span>';
                }
                if (typeof callback === 'function') callback();
            });
    };

    // 1. VALIDACIÓN EN TIEMPO REAL: Nombre Exclusivamente Alfabético, Acentos y Ñ
    const alphaRegex = /^[a-zA-ZáéíóúÁÉÍÓÚñÑ\s]*$/;
    if (inputNombre) {
        inputNombre.addEventListener("input", function(e) {
            if (!alphaRegex.test(this.value)) {
                this.value = this.value.replace(/[^a-zA-ZáéíóúÁÉÍÓÚñÑ\s]/g, '');
                if (errorNombre) errorNombre.classList.remove("hidden");
            } else {
                if (errorNombre) errorNombre.classList.add("hidden");
            }
        });
    }

    if (inputRfc) {
        inputRfc.addEventListener("input", function() {
            this.value = this.value.toUpperCase().replace(/[^A-Z0-9]/g, '');
        });
    }

    if (inputCurp) {
        inputCurp.addEventListener("input", function() {
            this.value = this.value.toUpperCase().replace(/[^A-Z0-9]/g, '');
        });
    }

    if (inputTelefono) {
        inputTelefono.addEventListener("input", function() {
            this.value = this.value.replace(/[^0-9\+]/g, '');
        });
    }

    // --- MANEJO DEL SUBMIT (FETCH / JSON / PURE UTF-8) ---
    if (initBtn) {
        initBtn.addEventListener("click", async (e) => {
            e.preventDefault();

            if (!inputNombre.value.trim() || !inputTelefono.value.trim()) {
                Swal.fire({
                    icon: "warning",
                    title: "Campos Incompletos",
                    text: "Por favor provee al menos el Nombre y Teléfono del paciente para crear el Expediente."
                });
                return;
            }

            const edadCalc = calcularEdadJS(inputFechaNac ? inputFechaNac.value : '');
            const inputTutor = document.getElementById("responsableTutor");
            if (edadCalc !== null && edadCalc < 18 && inputTutor && !inputTutor.value.trim()) {
                Swal.fire({
                    icon: "warning",
                    title: "Responsable / Tutor Requerido",
                    text: "Para pacientes menores de 18 años, es obligatorio especificar el nombre del Responsable o Tutor."
                });
                return;
            }

            if (inputRfc && inputRfc.value && inputRfc.value.length !== 13) {
                Swal.fire("RFC Irregular", "Si decides capturar el RFC, debe contener exactamente 13 caracteres alfanuméricos.", "error");
                return;
            }
            if (inputCurp && inputCurp.value && inputCurp.value.length !== 18) {
                Swal.fire("CURP Irregular", "Si decides capturar la CURP, debe contener exactamente 18 caracteres alfanuméricos.", "error");
                return;
            }

            const btnOriginalText = initBtn.innerHTML;
            initBtn.innerHTML = `<span class="spinner-border spinner-border-sm me-2" role="status"></span> Procesando...`;
            initBtn.disabled = true;

            const antecedentesPayload = {
                heredofamiliares: {
                    hipertension: document.getElementById("hf_hipertension") ? document.getElementById("hf_hipertension").value : "No",
                    diabetes: document.getElementById("hf_diabetes") ? document.getElementById("hf_diabetes").value : "No",
                    cardiopatias: document.getElementById("hf_cardiopatias") ? document.getElementById("hf_cardiopatias").value : "No",
                    cancer: document.getElementById("hf_cancer") ? document.getElementById("hf_cancer").value : "No",
                    cancer_tipo: document.getElementById("hf_cancer_tipo") ? document.getElementById("hf_cancer_tipo").value.trim() : "",
                    enfermedades: document.getElementById("hf_enfermedades") ? document.getElementById("hf_enfermedades").value : "No",
                    enfermedades_especificar: document.getElementById("hf_enfermedades_especificar") ? document.getElementById("hf_enfermedades_especificar").value.trim() : "",
                    alergias: document.getElementById("hf_alergias") ? document.getElementById("hf_alergias").value : "No",
                    alergias_especificar: document.getElementById("hf_alergias_especificar") ? document.getElementById("hf_alergias_especificar").value.trim() : ""
                },
                personales_patologicos: {
                    cronicas: document.getElementById("pp_cronicas") ? document.getElementById("pp_cronicas").value : "No",
                    cronicas_especificar: document.getElementById("pp_cronicas_especificar") ? document.getElementById("pp_cronicas_especificar").value.trim() : "",
                    cirugias: document.getElementById("pp_cirugias") ? document.getElementById("pp_cirugias").value : "No",
                    cirugias_especificar: document.getElementById("pp_cirugias_especificar") ? document.getElementById("pp_cirugias_especificar").value.trim() : "",
                    hospitalizaciones: document.getElementById("pp_hospitalizaciones") ? document.getElementById("pp_hospitalizaciones").value : "No",
                    hospitalizaciones_especificar: document.getElementById("pp_hospitalizaciones_especificar") ? document.getElementById("pp_hospitalizaciones_especificar").value.trim() : "",
                    alergias: document.getElementById("pp_alergias") ? document.getElementById("pp_alergias").value : "No",
                    alergias_especificar: document.getElementById("pp_alergias_especificar") ? document.getElementById("pp_alergias_especificar").value.trim() : "",
                    tratamientos: document.getElementById("pp_tratamientos") ? document.getElementById("pp_tratamientos").value : "No",
                    tratamientos_especificar: document.getElementById("pp_tratamientos_especificar") ? document.getElementById("pp_tratamientos_especificar").value.trim() : ""
                },
                personales_no_patologicos: {
                    tabaquismo: document.getElementById("pnp_tabaquismo") ? document.getElementById("pnp_tabaquismo").value : "No",
                    tabaquismo_cantidad: document.getElementById("pnp_tabaquismo_cantidad") ? document.getElementById("pnp_tabaquismo_cantidad").value.trim() : "",
                    alcohol: document.getElementById("pnp_alcohol") ? document.getElementById("pnp_alcohol").value : "No",
                    alcohol_frecuencia: document.getElementById("pnp_alcohol_frecuencia") ? document.getElementById("pnp_alcohol_frecuencia").value.trim() : "",
                    drogas: document.getElementById("pnp_drogas") ? document.getElementById("pnp_drogas").value : "No",
                    drogas_tipo: document.getElementById("pnp_drogas_tipo") ? document.getElementById("pnp_drogas_tipo").value.trim() : "",
                    actividad_fisica: document.getElementById("pnp_actividad_fisica") ? document.getElementById("pnp_actividad_fisica").value : "No",
                    actividad_fisica_tipo: document.getElementById("pnp_actividad_fisica_tipo") ? document.getElementById("pnp_actividad_fisica_tipo").value.trim() : "",
                    alimentacion: document.getElementById("pnp_alimentacion") ? document.getElementById("pnp_alimentacion").value : "Balanceada",
                    alimentacion_otro: document.getElementById("pnp_alimentacion_otro") ? document.getElementById("pnp_alimentacion_otro").value.trim() : ""
                },
                domicilio: {
                    cp: document.getElementById("cp_paciente") ? document.getElementById("cp_paciente").value.trim() : "",
                    entidad: document.getElementById("entidad_paciente") ? document.getElementById("entidad_paciente").value.trim() : "",
                    municipio: document.getElementById("municipio_paciente") ? document.getElementById("municipio_paciente").value.trim() : "",
                    colonia: document.getElementById("colonia_paciente") ? document.getElementById("colonia_paciente").value : "",
                    calle: document.getElementById("calle_paciente") ? document.getElementById("calle_paciente").value.trim() : "",
                    num_ext: document.getElementById("num_ext_paciente") ? document.getElementById("num_ext_paciente").value.trim() : "",
                    num_int: document.getElementById("num_int_paciente") ? document.getElementById("num_int_paciente").value.trim() : ""
                }
            };

            const payload = {
                accion: (accion === 'U' && editId) ? "actualizar" : "crear",
                id: editId || "",
                nombre: inputNombre.value.trim(),
                rfc: inputRfc ? inputRfc.value.trim() : "",
                curp: inputCurp ? inputCurp.value.trim() : "",
                fecha_nac: inputFechaNac ? inputFechaNac.value : "",
                genero: document.getElementById("genero") ? document.getElementById("genero").value : "",
                estado_civil: document.getElementById("estadoCivil") ? document.getElementById("estadoCivil").value : "",
                telefono: inputTelefono.value.trim(),
                correo: document.getElementById("correo") ? document.getElementById("correo").value.trim() : "",
                nacionalidad: document.getElementById("nacionalidad") ? document.getElementById("nacionalidad").value.trim() : "",
                ocupacion: document.getElementById("ocupacion") ? document.getElementById("ocupacion").value.trim() : "",
                dependencia: document.getElementById("dependencia") ? document.getElementById("dependencia").value.trim() : "",
                id_dependencia: getSelectedDependenciaId(),
                num_empleado_estado: document.getElementById("num_empleado_estado") ? document.getElementById("num_empleado_estado").value.trim() : "",
                relacion_municipio: document.getElementById("relacion_municipio") ? document.getElementById("relacion_municipio").value.trim() : "",
                tipo_sangre: document.getElementById("tipoSangre") ? document.getElementById("tipoSangre").value : "",
                tutor: inputTutor ? inputTutor.value.trim() : "",
                id_medico: document.getElementById("idMedicoAsignado") ? document.getElementById("idMedicoAsignado").value : "",
                antecedentes: antecedentesPayload
            };

            try {
                const response = await fetch('../api/pacientes_crud_api.pl', {
                    method: 'POST',
                    headers: {
                        'Content-Type': 'application/json; charset=UTF-8'
                    },
                    body: JSON.stringify(payload)
                });

                const data = await response.json();

                if (data.ok) {
                    Swal.fire({
                        icon: "success",
                        title: "¡Expediente Guardado!",
                        text: data.msg,
                        timer: 2000,
                        showConfirmButton: false
                    }).then(() => {
                        const fromParam = urlParams.get('from');
                        const returnId = editId || (data.data && data.data.id_paciente) || data.id_paciente || urlParams.get('id');
                        if (fromParam === 'expediente' && returnId) {
                            window.location.href = "render_expediente_clinico.pl?id=" + returnId + "#tab3";
                        } else {
                            window.location.href = "pacientes.pl";
                        }
                    });
                } else {
                    Swal.fire("El registro fue rechazado", data.msg || "Ocurrió un error inesperado en la validación.", "error");
                    initBtn.disabled = false;
                    initBtn.innerHTML = btnOriginalText;
                }
            } catch (error) {
                console.error("Error Fetch API:", error);
                Swal.fire("Falla de Conectividad", "No fue posible comunicarse con el túnel Back-End.", "error");
                initBtn.disabled = false;
                initBtn.innerHTML = btnOriginalText;
            }
        });
    }
});
