/* ============================================================================
   OSpulso CRM SaaS — Clientes & Prospectos + Configurador SaaS Full-Page
   (js/crm_clientes.js) — Homologado 1:1 con views/crm_ventas.pl
   ============================================================================ */
(function () {
    'use strict';

    var root = document.getElementById('crmClientesApp');
    if (!root) return;

    var API_URL     = root.dataset.apiUrl || '../api/crm_clientes_api.pl';
    var CAN_UPDATE  = root.dataset.canUpdate === '1';
    var CAN_DELETE  = root.dataset.canDelete === '1';
    var IS_GLOBAL   = root.dataset.isGlobal === '1';
    var EDITAR_INIT = root.dataset.editarInit || '';

    var dtClientes     = null;
    var estadoFiltro   = root.dataset.estadoInit || 'ALL';
    var selectedIds    = new Set();
    var pageRowsCache  = [];
    var ejecutivosList = [];
    var editContext    = { tieneClavePrevia: false, idOrgPrevio: '' };

    var subespeCatalog = {};
    try {
        subespeCatalog = JSON.parse(document.getElementById('crm_subespe_data')?.textContent || '{}');
    } catch (e) {
        subespeCatalog = {};
    }

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function money(v) {
        var n = parseFloat(v || 0);
        return '$' + n.toLocaleString('es-MX', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    function badgeHtml(badgeObj, fallback) {
        var b = badgeObj || { clase: 'crm-sem-gris', icono: 'bi-dash-circle-fill', texto: fallback || 'N/A' };
        return '<span class="crm-sem-badge ' + esc(b.clase) + '"><i class="bi ' + esc(b.icono) + '"></i>' + esc(b.texto) + '</span>';
    }

    function updateBulkBar() {
        var wrap = document.getElementById('wrapBulkActionsCli');
        var lbl  = document.getElementById('lblBulkCount');
        if (lbl) lbl.textContent = selectedIds.size;
        if (wrap) wrap.classList.toggle('d-none', selectedIds.size === 0 || !CAN_UPDATE);
    }

    function populateEjecutivosSelect(selectedId) {
        var sel = document.getElementById('cli_ejecutivo');
        if (!sel || !IS_GLOBAL) return;
        sel.innerHTML = ejecutivosList.map(function (e) {
            return '<option value="' + esc(e.id) + '">' + esc(e.nombre) + ' (' + esc(e.rol) + ')</option>';
        }).join('');
        if (selectedId) sel.value = selectedId;
    }

    // ------------------------------------------------------------------------
    // Lógica de Configurador SaaS Full-Page (Espejo 1:1 de views/crm_ventas.pl)
    // ------------------------------------------------------------------------
    function updateSubespeOptions(idEspe, selectedSub) {
        var selectSub = document.getElementById('select_subespe_admin');
        if (!selectSub) return;
        selectSub.innerHTML = '<option value="0">General / Ninguna</option>';
        var list = subespeCatalog[idEspe] || [];
        list.forEach(function (s) {
            var opt = document.createElement('option');
            opt.value = s.id;
            opt.textContent = s.id + ' - ' + s.nombre;
            if (selectedSub && String(selectedSub) === String(s.id)) opt.selected = true;
            selectSub.appendChild(opt);
        });
    }

    function syncTipoOrganizacionRules() {
        var sel = document.getElementById('saas_tipo_organizacion');
        if (!sel) return;
        var val = sel.value;
        var chkHosp  = document.getElementById('saas_maneja_hospitalizacion');
        var chkRenta = document.getElementById('cap14');
        var bMed     = document.getElementById('bloqueMedicoConsultorio');

        if (val === 'Consultorio Individual') {
            if (chkHosp)  { chkHosp.checked = false; chkHosp.disabled = true; }
            if (chkRenta) { chkRenta.checked = false; chkRenta.disabled = true; }
            if (bMed)     bMed.classList.remove('d-none');
        } else if (val === 'Consultorio Compartido') {
            if (chkHosp)  { chkHosp.checked = false; chkHosp.disabled = true; }
            if (chkRenta) chkRenta.disabled = false;
            if (bMed)     bMed.classList.add('d-none');
        } else {
            if (chkHosp)  chkHosp.disabled = false;
            if (chkRenta) chkRenta.disabled = false;
            if (bMed)     bMed.classList.add('d-none');
        }
    }

    // Regla de Contraseña Inicial: opcional en Prospecto, obligatoria al activar si no tiene hash ni tenant previo
    function syncClaveRequirement() {
        var est   = document.getElementById('cli_estado')?.value || 'Prospecto';
        var orgId = (document.getElementById('cli_org_saas')?.value || '').trim();
        var inp   = document.getElementById('input_clave_admin');
        var lbl   = document.getElementById('lbl_clave_admin');
        var hint  = document.getElementById('hint_clave_admin');
        if (!inp) return;

        var requiere = (est === 'Activo' && !editContext.tieneClavePrevia && !orgId && !editContext.idOrgPrevio);
        inp.required = requiere;
        if (lbl) {
            lbl.innerHTML = requiere
                ? 'Contrase&ntilde;a Inicial <span class="text-danger">*</span>'
                : 'Contrase&ntilde;a Inicial';
        }
        if (hint) {
            if (requiere) {
                hint.className = 'text-danger fw-semibold d-block mt-1';
                hint.textContent = 'Obligatoria al activar cliente SaaS (mínimo 6 caracteres; se guarda solo hash SHA-256).';
            } else if (editContext.tieneClavePrevia || orgId || editContext.idOrgPrevio) {
                hint.className = 'text-muted d-block mt-1';
                hint.textContent = 'Dejar en blanco para mantener la contraseña actual.';
            } else {
                hint.className = 'text-muted d-block mt-1';
                hint.textContent = 'Opcional en etapa Prospecto; será obligatoria al cambiar a Activo.';
            }
        }
    }

    function resolveSaaSLocation(cp, targetColonia, targetClues, isEditing) {
        if (!cp || cp.length !== 5) return;
        $('#saas_entidad_org').val('Buscando...');
        $('#saas_municipio_org').val('Buscando...');
        $('#saas_colonia_org').html('<option value="">Cargando colonias...</option>');
        $('#saas_clues_org').html('<option value="">Cargando establecimientos...</option>');

        $.ajax({
            type: 'GET',
            url: '../api/get_location.pl',
            data: { cp: cp },
            dataType: 'json',
            cache: false,
            success: function (r) {
                if (r.success) {
                    $('#saas_entidad_org').val(r.entidad || '');
                    $('#saas_municipio_org').val(r.municipio || '');

                    var options = '<option value="">Seleccione colonia...</option>';
                    if (r.localidades && r.localidades.length > 0) {
                        r.localidades.forEach(function (loc) {
                            var sel = (loc === targetColonia) ? 'selected' : '';
                            options += '<option value="' + esc(loc) + '" ' + sel + '>' + esc(loc) + '</option>';
                        });
                    }
                    $('#saas_colonia_org').html(options);

                    var cluesOptions = '<option value="">Ninguno (Opcional)</option>';
                    if (r.establecimientos && r.establecimientos.length > 0) {
                        r.establecimientos.forEach(function (est) {
                            var sel = (est.id === targetClues) ? 'selected' : '';
                            cluesOptions += '<option value="' + esc(est.id) + '" ' + sel + '>' + esc(est.nombre) + ' (' + esc(est.id) + ')</option>';
                        });
                    }
                    $('#saas_clues_org').html(cluesOptions);
                } else {
                    $('#saas_entidad_org').val('');
                    $('#saas_municipio_org').val('');
                    $('#saas_colonia_org').html('<option value="">' + esc(r.message || 'C.P. no encontrado') + '</option>');
                    $('#saas_clues_org').html('<option value="">Ninguno (Opcional)</option>');
                }
            },
            error: function () {
                $('#saas_entidad_org').val('');
                $('#saas_municipio_org').val('');
                $('#saas_colonia_org').html('<option value="">Error de conexión</option>');
                $('#saas_clues_org').html('<option value="">Ninguno (Opcional)</option>');
            }
        });
    }

    function mostrarFormularioNuevo() {
        var form = document.getElementById('form-alta-organizacion');
        form.reset();
        document.getElementById('cli_id').value = '';
        document.getElementById('tituloSaaS').textContent = 'Configurador SaaS — Nuevo Cliente / Organización';
        document.getElementById('txt-submit-org').textContent = 'Guardar Cliente y Perfil SaaS';
        editContext = { tieneClavePrevia: false, idOrgPrevio: '' };

        document.getElementById('saas_colonia_org').innerHTML = '<option value="">Ingrese C.P. para cargar colonias...</option>';
        document.getElementById('saas_clues_org').innerHTML = '<option value="">Ninguno (Opcional)</option>';
        document.getElementById('cajaInstituciones').classList.add('d-none');
        document.getElementById('saas_portal_paciente').checked = true;

        var selEspe = document.getElementById('select_espe_admin');
        if (selEspe) { selEspe.value = '100'; updateSubespeOptions('100', '0'); }
        populateEjecutivosSelect();
        syncTipoOrganizacionRules();
        syncClaveRequirement();

        document.getElementById('contenedorTablaClientes').classList.add('d-none');
        document.getElementById('crmCliTier2Controls')?.classList.add('d-none');
        document.getElementById('contenedorFormularioSaaS').classList.remove('d-none');
        window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    function ocultarFormularioSaaS() {
        document.getElementById('contenedorFormularioSaaS').classList.add('d-none');
        document.getElementById('contenedorTablaClientes').classList.remove('d-none');
        document.getElementById('crmCliTier2Controls')?.classList.remove('d-none');
    }

    function editarClienteFullPage(idCliente) {
        Swal.fire({ title: 'Cargando Configurador SaaS...', allowOutsideClick: false, didOpen: function () { Swal.showLoading(); } });

        fetch(API_URL + '?action=get&id_cliente=' + encodeURIComponent(idCliente), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                Swal.close();
                if (res.status !== 'success') {
                    Swal.fire('Error', res.message || 'No se pudo cargar el cliente.', 'error');
                    return;
                }
                var c = res.cliente || {};
                var p = res.perfil  || {};
                if (Array.isArray(res.ejecutivos)) {
                    ejecutivosList = res.ejecutivos;
                }

                var form = document.getElementById('form-alta-organizacion');
                form.reset();
                document.getElementById('cli_id').value = c.ID_CLIENTE || '';
                document.getElementById('tituloSaaS').textContent = 'Editar Cliente / Perfil SaaS — ' + (c.ID_CLIENTE || '');
                document.getElementById('txt-submit-org').textContent = 'Guardar Cambios';
                editContext = {
                    tieneClavePrevia: !!p.tiene_clave_admin,
                    idOrgPrevio:      c.ID_ORG_SAAS || ''
                };

                // Clasificación CRM
                document.getElementById('cli_estado').value   = c.ESTADO_COMERCIAL || 'Prospecto';
                document.getElementById('cli_tipo').value     = c.TIPO_CLIENTE || p.tipo_organizacion || 'Clínica';
                document.getElementById('cli_origen').value   = c.ORIGEN || 'Prospección Directa';
                document.getElementById('cli_org_saas').value = c.ID_ORG_SAAS || '';
                document.getElementById('cli_notas').value    = c.NOTAS || '';
                populateEjecutivosSelect(c.ID_EJECUTIVO);

                // Sección A: Ubicación y CLUES
                document.getElementById('saas_cp_org').value        = p.cp_org || '';
                document.getElementById('saas_entidad_org').value   = p.entidad_org || '';
                document.getElementById('saas_municipio_org').value = p.municipio_org || '';
                document.getElementById('saas_razon_org').value     = c.RAZON_SOCIAL || '';
                document.getElementById('saas_dir_org').value       = p.dir_org || '';
                document.getElementById('saas_tel_org').value       = c.TELEFONO || '';
                document.getElementById('saas_ext_org').value       = p.ext_org || '0';

                if (p.cp_org && p.cp_org.length === 5) {
                    resolveSaaSLocation(p.cp_org, p.colonia_org, p.clues_org, true);
                } else {
                    document.getElementById('saas_colonia_org').innerHTML = p.colonia_org
                        ? '<option value="' + esc(p.colonia_org) + '" selected>' + esc(p.colonia_org) + '</option>'
                        : '<option value="">Ingrese C.P. para cargar colonias...</option>';
                    document.getElementById('saas_clues_org').innerHTML = p.clues_org
                        ? '<option value="' + esc(p.clues_org) + '" selected>' + esc(p.clues_org) + '</option>'
                        : '<option value="">Ninguno (Opcional)</option>';
                }

                // Sección B: Entidad y Administrador
                document.getElementById('saas_nombre_org').value          = c.NOMBRE_COMERCIAL || '';
                document.getElementById('saas_naturaleza_juridica').value = p.naturaleza_juridica || 'Privado';
                document.getElementById('saas_rfc_org').value             = c.RFC || '';
                document.getElementById('saas_nombre_admin').value        = c.CONTACTO_PRINCIPAL || '';
                document.getElementById('saas_correo_admin').value        = c.CORREO || '';
                document.getElementById('input_clave_admin').value        = '';

                var selEspe = document.getElementById('select_espe_admin');
                if (selEspe && p.id_espe_admin && p.id_espe_admin !== '0') {
                    selEspe.value = p.id_espe_admin;
                    updateSubespeOptions(p.id_espe_admin, p.id_subespe_admin || '0');
                } else if (selEspe) {
                    selEspe.value = '100';
                    updateSubespeOptions('100', '0');
                }
                document.getElementById('input_cedula_admin').value = p.cedula_admin || '';

                // Sección C: Operación y Reportes
                document.getElementById('saas_tipo_organizacion').value   = p.tipo_organizacion || c.TIPO_CLIENTE || 'Clínica';
                document.getElementById('selectReportaInstitucion').value = p.reporta_institucion || 'No';
                document.getElementById('cajaInstituciones').classList.toggle('d-none', (p.reporta_institucion || 'No') !== 'Sí');
                document.querySelectorAll('input[name="institucion[]"]').forEach(function (chk) {
                    chk.checked = (p.instituciones || []).includes(chk.value);
                });

                // Sección D: Capacidades SaaS
                document.getElementById('saas_pacientes_estado').checked       = String(p.pacientes_estado) === '1';
                document.getElementById('saas_portal_paciente').checked        = String(p.portal_paciente) !== '0';
                document.getElementById('saas_maneja_hospitalizacion').checked = String(p.maneja_hospitalizacion) === '1';
                document.querySelectorAll('input[name="capacidades[]"]').forEach(function (chk) {
                    chk.checked = (p.capacidades || []).includes(chk.value);
                });

                syncTipoOrganizacionRules();
                syncClaveRequirement();

                document.getElementById('contenedorTablaClientes').classList.add('d-none');
                document.getElementById('crmCliTier2Controls')?.classList.add('d-none');
                document.getElementById('contenedorFormularioSaaS').classList.remove('d-none');
                window.scrollTo({ top: 0, behavior: 'smooth' });
            })
            .catch(function () {
                Swal.close();
                Swal.fire('Error', 'Falla de red al cargar el cliente.', 'error');
            });
    }

    // ------------------------------------------------------------------------
    // DataTable Server-Side (Patrón Diamond Finanzas-Compact v1.0 — 6 columnas)
    // ------------------------------------------------------------------------
    function compactBadgeCli(b, fallback) {
        var obj = b || { clase: 'crm-sem-gris', texto: fallback || 'N/A' };
        var cls = String(obj.clase || '');
        var tone = 'neu';
        if (cls.indexOf('verde') !== -1) tone = 'ok';
        else if (cls.indexOf('azul') !== -1) tone = 'info';
        else if (cls.indexOf('amarillo') !== -1 || cls.indexOf('naranja') !== -1) tone = 'warn';
        else if (cls.indexOf('rojo') !== -1) tone = 'err';
        return '<span class="crm-rep-badge crm-rep-badge-' + tone + '">' + esc(obj.texto) + '</span>';
    }

    function stackCli(primary, secondary, align) {
        var cls = align === 'right' ? ' align-end' : (align === 'center' ? ' align-center' : '');
        var sub = secondary ? ('<span class="crm-rep-secondary">' + secondary + '</span>') : '';
        return '<div class="crm-rep-stack' + cls + '"><span class="crm-rep-primary">' + primary + '</span>' + sub + '</div>';
    }

    function initDataTable() {
        var expOpts = { columns: [1, 2, 3, 4], orthogonal: 'export' };
        dtClientes = $('#tablaCrmClientes').DataTable({
            processing: true,
            serverSide: true,
            deferRender: true,
            autoWidth: false,
            pageLength: 10,
            order: [[1, 'desc']],
            language: { url: '//cdn.datatables.net/plug-ins/1.13.7/i18n/es-ES.json' },
            dom: 'Brt<"d-flex justify-content-between align-items-center flex-wrap gap-2 mt-2 px-1"ip>',
            buttons: [
                { extend: 'copy',  exportOptions: expOpts },
                { extend: 'excel', title: 'OSpulso CRM - Clientes y Prospectos', exportOptions: expOpts },
                { extend: 'csv',   title: 'OSpulso_CRM_Clientes', exportOptions: expOpts },
                { extend: 'pdf',   title: 'OSpulso CRM - Clientes y Prospectos', orientation: 'landscape', exportOptions: expOpts },
                { extend: 'print', title: 'OSpulso CRM - Clientes y Prospectos', exportOptions: expOpts }
            ],
            initComplete: function () {
                var slot = document.getElementById('cliExportSlot');
                if (slot) this.api().buttons().container().appendTo(slot);
            },
            ajax: {
                url: API_URL,
                type: 'GET',
                data: function (d) {
                    d.action      = 'list';
                    d.estado      = estadoFiltro;
                    d.fecha_desde = document.getElementById('cliFechaDesde')?.value || '';
                    d.fecha_hasta = document.getElementById('cliFechaHasta')?.value || '';
                },
                dataSrc: function (json) {
                    if (json.counters) {
                        document.getElementById('cntCliAll').textContent   = json.counters.all || 0;
                        document.getElementById('cntCliPros').textContent  = json.counters.prospectos || 0;
                        document.getElementById('cntCliAct').textContent   = json.counters.activos || 0;
                        document.getElementById('cntCliIna').textContent   = json.counters.inactivos || 0;
                        var elElim = document.getElementById('cntCliElim');
                        if (elElim) elElim.textContent = json.counters.eliminados || 0;
                        document.getElementById('kpiCliTotal').textContent = json.counters.all || 0;
                        document.getElementById('kpiCliPros').textContent  = json.counters.prospectos || 0;
                        document.getElementById('kpiCliAct').textContent   = json.counters.activos || 0;
                    }
                    if (Array.isArray(json.ejecutivos)) {
                        ejecutivosList = json.ejecutivos;
                        populateEjecutivosSelect();
                    }
                    pageRowsCache = json.data || [];
                    var sumSld = 0;
                    pageRowsCache.forEach(function (r) { sumSld += parseFloat(r.SALDO_PENDIENTE || 0); });
                    var tfRes = document.getElementById('tfootCliResumen');
                    var tfSld = document.getElementById('tfootCliSaldo');
                    if (tfRes) tfRes.textContent = 'Total en vista: ' + pageRowsCache.length + ' cliente(s)';
                    if (tfSld) tfSld.textContent = money(sumSld);
                    return pageRowsCache;
                }
            },
            columns: [
                {
                    data: 'ID_CLIENTE',
                    orderable: false,
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Selección'); },
                    render: function (id, type) {
                        if (type !== 'display') return '';
                        var chk = selectedIds.has(id) ? 'checked' : '';
                        return '<input type="checkbox" class="form-check-input js-row-chk" value="' + esc(id) + '" ' + chk + ' aria-label="Seleccionar ' + esc(id) + '">';
                    }
                },
                {
                    data: 'NOMBRE_COMERCIAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'Cliente / Organización'); },
                    render: function (nom, type, row) {
                        var rfc = row.RFC ? ('RFC: ' + row.RFC) : (row.TIPO_CLIENTE || 'Cliente');
                        var tnt = row.ID_ORG_SAAS ? (' • Tenant #' + row.ID_ORG_SAAS) : '';
                        if (type !== 'display') return (nom || '') + ' (' + (row.ID_CLIENTE || '') + ' - ' + rfc + tnt + ')';
                        var sat = row.ES_SATELITE_PROTEGIDO
                            ? ' <span class="crm-rep-badge crm-rep-badge-info ms-1" title="Tenant Productivo Blindado (Modo Satélite)">Sat&eacute;lite</span>'
                            : '';
                        var lnk = '<a href="crm_expediente.pl?id=' + encodeURIComponent(row.ID_CLIENTE) + '" class="crm-rep-primary text-decoration-none">' + esc(nom) + '</a>' + sat;
                        return stackCli(lnk, esc(row.ID_CLIENTE) + ' &bull; ' + esc(rfc) + esc(tnt));
                    }
                },
                {
                    data: 'CONTACTO_PRINCIPAL',
                    createdCell: function (td) { td.setAttribute('data-label', 'Contacto y Canales'); },
                    render: function (d, type, row) {
                        var tel = row.TELEFONO ? (' • ' + row.TELEFONO) : '';
                        if (type !== 'display') return (d || '') + ' (' + (row.CORREO || '') + tel + ')';
                        return stackCli(esc(d), esc(row.CORREO) + (row.TELEFONO ? (' &bull; ' + esc(row.TELEFONO)) : ''));
                    }
                },
                {
                    data: 'SUSCRIPCIONES_TOTAL',
                    className: 'text-center crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Suscripciones / Venc.'); },
                    render: function (d, type, row) {
                        var act = row.SUSCRIPCIONES_ACTIVAS || 0;
                        var venc = row.PROXIMO_VENCIMIENTO || 'Sin vencimiento';
                        if (type !== 'display') return act + '/' + (d || 0) + ' (Próx: ' + venc + ')';
                        var bdg = '<span class="crm-rep-badge ' + (act > 0 ? 'crm-rep-badge-ok' : 'crm-rep-badge-neu') + '">' + esc(act) + ' / ' + esc(d || 0) + '</span>';
                        return stackCli(bdg, 'Pr&oacute;x: ' + esc(venc), 'center');
                    }
                },
                {
                    data: 'SALDO_PENDIENTE',
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Saldo / Estado'); },
                    render: function (d, type, row) {
                        var n = parseFloat(d || 0);
                        var estTxt = (row.BADGE && row.BADGE.texto) ? row.BADGE.texto : (row.ESTADO_COMERCIAL || '');
                        if (type !== 'display') return money(n) + ' (' + estTxt + ')';
                        var amtCls = n > 0 ? 'crm-rep-amount crm-rep-amount-danger' : 'crm-rep-amount crm-rep-amount-teal';
                        return stackCli('<span class="' + amtCls + '">' + money(n) + '</span>', compactBadgeCli(row.BADGE, row.ESTADO_COMERCIAL), 'right');
                    }
                },
                {
                    data: null,
                    orderable: false,
                    className: 'text-end crm-rep-nowrap',
                    createdCell: function (td) { td.setAttribute('data-label', 'Acciones'); },
                    render: function (d, type, row) {
                        if (type !== 'display') return '';
                        var cid = esc(row.ID_CLIENTE);
                        return '<div class="crm-rep-row-actions">'
                            + '<button type="button" class="crm-rep-row-btn is-teal js-open-drawer" data-id="' + cid + '" title="Consulta r&aacute;pida (Drawer)"><i class="bi bi-layout-sidebar-inset-reverse"></i></button>'
                            + '<button type="button" class="crm-rep-row-btn js-cli-menu" data-id="' + cid + '" aria-expanded="false" title="Men&uacute; contextual"><i class="bi bi-three-dots-vertical"></i></button>'
                            + '</div>';
                    }
                }
            ]
        });
    }

    function openClienteContextMenu(btn, cli) {
        if (!window.CrmContextMenu || !cli) return;
        var urlExp   = 'crm_expediente.pl?id=' + encodeURIComponent(cli.ID_CLIENTE);
        var esElim   = (cli.ESTADO_COMERCIAL === 'Eliminado');
        var esSat    = !!cli.ES_SATELITE_PROTEGIDO;
        var items    = [
            { label: 'Ver expediente 360°', icon: 'bi-person-vcard text-primary', href: urlExp }
        ];
        if (CAN_UPDATE && !esElim) {
            items.push({ label: 'Editar en Configurador SaaS', icon: 'bi-pencil-fill text-teal', onClick: function () { editarClienteFullPage(cli.ID_CLIENTE); } });
        }
        if (!esElim) {
            items.push({ divider: true });
            items.push({ label: 'Ver suscripciones', icon: 'bi-arrow-repeat text-success', href: urlExp + '#tab-suscripciones' });
            items.push({ label: 'Nueva suscripción', icon: 'bi-plus-circle text-success', href: 'crm_suscripciones.pl?cliente=' + encodeURIComponent(cli.ID_CLIENTE) + '&nuevo=1' });
            items.push({ label: 'Estado de cuenta', icon: 'bi-wallet2 text-warning', href: urlExp + '#tab-cobranza' });
            items.push({ label: 'Registrar pago', icon: 'bi-cash-coin text-warning', href: 'crm_cobranza.pl?cliente=' + encodeURIComponent(cli.ID_CLIENTE) });
            items.push({ divider: true });
            items.push({ label: 'Enviar correo', icon: 'bi-envelope-fill text-teal', href: 'crm_comunicaciones.pl?cliente=' + encodeURIComponent(cli.ID_CLIENTE) + '&nuevo=1' });
            items.push({ label: 'Historial / Actividad', icon: 'bi-clock-history text-secondary', href: urlExp + '#tab-actividad' });
            items.push({ label: 'Crear ticket', icon: 'bi-life-preserver text-primary', href: 'crm_tickets.pl?cliente=' + encodeURIComponent(cli.ID_CLIENTE) + '&nuevo=1' });
        }
        if (CAN_DELETE || (esElim && CAN_UPDATE)) {
            items.push({ divider: true });
            if (esElim && CAN_UPDATE) {
                items.push({ label: 'Restaurar cliente', icon: 'bi-arrow-counterclockwise text-success', cls: 'text-success', onClick: function () { restaurarCliente(cli); } });
            } else if (!esElim && CAN_DELETE) {
                items.push({ label: 'Archivar / Eliminar (Soft)', icon: 'bi-archive text-warning', onClick: function () { openSoftDeleteModal(cli); } });
            }
            if (IS_GLOBAL && CAN_DELETE) {
                if (esSat) {
                    items.push({ label: 'Hard Delete bloqueado (Satélite)', icon: 'bi-shield-lock-fill text-muted', onClick: function () {
                        Swal.fire('Tenant de Producción Blindado', 'El Tenant #' + cli.ID_ORG_SAAS + ' opera en Modo Satélite Protegido. El borrado Hard está permanentemente deshabilitado para proteger su operación productiva.', 'info');
                    } });
                } else {
                    items.push({ label: 'Eliminar definitivamente (Hard)', icon: 'bi-trash3-fill text-danger', cls: 'text-danger', onClick: function () { openHardDeleteModal(cli); } });
                }
            }
        }
        window.CrmContextMenu.open(btn, items);
    }

    function openSoftDeleteModal(cli) {
        var form = document.getElementById('formSoftDeleteCli');
        if (!form || !cli) return;
        form.reset();
        document.getElementById('sd_id_cliente').value = cli.ID_CLIENTE;
        document.getElementById('sd_subtitle').textContent = cli.NOMBRE_COMERCIAL + ' (' + cli.ID_CLIENTE + ')';
        var esSat = !!cli.ES_SATELITE_PROTEGIDO;
        document.getElementById('sd_satelite_aviso').classList.toggle('d-none', !esSat);
        document.getElementById('sd_wrap_canc_subs').classList.toggle('d-none', esSat);
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalSoftDeleteCli')).show();
    }

    function restaurarCliente(cli) {
        Swal.fire({
            title: 'Restaurar cliente',
            text: 'Seleccione el estado comercial al que regresará ' + cli.NOMBRE_COMERCIAL + ':',
            input: 'select',
            inputOptions: { Prospecto: 'Prospecto', Activo: 'Activo', Inactivo: 'Inactivo' },
            inputValue: 'Prospecto',
            showCancelButton: true,
            confirmButtonColor: '#0A2A66',
            confirmButtonText: 'Restaurar',
            cancelButtonText: 'Cancelar'
        }).then(function (r) {
            if (!r.isConfirmed) return;
            var fd = new FormData();
            fd.append('action', 'restore');
            fd.append('id_cliente', cli.ID_CLIENTE);
            fd.append('estado_destino', r.value || 'Prospecto');
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (res) { return res.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1400, showConfirmButton: false });
                        if (dtClientes) dtClientes.ajax.reload(null, false);
                    } else {
                        Swal.fire('Error', d.message, 'error');
                    }
                });
        });
    }

    function openHardDeleteModal(cli) {
        var form = document.getElementById('formHardDeleteCli');
        if (!form || !cli) return;
        form.reset();
        document.getElementById('hd_id_cliente').value = cli.ID_CLIENTE;
        document.getElementById('hd_subtitle').textContent = cli.NOMBRE_COMERCIAL + ' (' + cli.ID_CLIENTE + ')';
        document.getElementById('hd_folio_expected').textContent = cli.ID_CLIENTE;
        document.getElementById('hd_confirm_folio').setAttribute('placeholder', cli.ID_CLIENTE);
        document.getElementById('hd_controls_wrap').classList.add('d-none');
        document.getElementById('btnConfirmHardDelete').disabled = true;
        var box = document.getElementById('hd_impact_box');
        box.innerHTML = '<div class="text-center py-3"><div class="spinner-border spinner-border-sm text-danger me-2"></div>Inspeccionando &aacute;rbol de directorios y tablas vinculadas...</div>';
        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalHardDeleteCli')).show();

        fetch(API_URL + '?action=delete_preview&id_cliente=' + encodeURIComponent(cli.ID_CLIENTE), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    box.innerHTML = '<div class="alert alert-danger mb-0">' + esc(res.message || 'No se pudo analizar el impacto.') + '</div>';
                    return;
                }
                var imp = res.impacto;
                if (imp.es_satelite_protegido) {
                    box.innerHTML = '<div class="alert alert-info border-0 rounded-3 mb-0">'
                        + '<i class="bi bi-shield-lock-fill me-2"></i><strong>BLOQUEO DE PRODUCCI&Oacute;N ACTIVO:</strong> El Tenant <code>#' + esc(imp.id_org_saas) + '</code> est&aacute; protegido en Modo Sat&eacute;lite (#723800 / #965257). El borrado Hard est&aacute; permanentemente deshabilitado. Utilice &uacute;nicamente Borrado Soft si desea archivar su ficha en el CRM.'
                        + '</div>';
                    return;
                }

                var crm = imp.crm || {};
                var org = imp.organizacion || {};
                var html = '<div class="alert alert-danger border-0 rounded-3 mb-2">'
                    + '<i class="bi bi-exclamation-octagon-fill me-2"></i>Esta operaci&oacute;n es <strong>irreversible</strong>. Se eliminar&aacute;n los siguientes elementos:</div>';
                html += '<div class="row g-2">';
                html += '<div class="col-md-6"><div class="border rounded-3 p-2 bg-light h-100">'
                    + '<div class="small text-navy mb-1"><strong>1. B&oacute;veda CRM (<code>dat/crm/</code>)</strong></div>'
                    + '<ul class="mb-0 ps-3 small">'
                    + '<li>Ficha comercial y perfil t&eacute;cnico SaaS</li>'
                    + '<li>Contactos: ' + esc(crm.contactos || 0) + ' &bull; Suscripciones: ' + esc(crm.suscripciones || 0) + '</li>'
                    + '<li>Cargos: ' + esc(crm.cargos || 0) + ' &bull; Pagos: ' + esc(crm.pagos || 0) + ' &bull; Comprobantes: ' + esc(crm.comprobantes || 0) + '</li>'
                    + '<li>Tickets: ' + esc(crm.tickets || 0) + ' &bull; Correos log: ' + esc(crm.comunicaciones || 0) + '</li>'
                    + '</ul></div></div>';

                if (imp.id_org_saas && org.existe) {
                    html += '<div class="col-md-6"><div class="border border-danger-subtle rounded-3 p-2 bg-light h-100">'
                        + '<div class="small text-danger mb-1"><strong>2. Organizaci&oacute;n SaaS #' + esc(imp.id_org_saas) + '</strong></div>'
                        + '<ul class="mb-0 ps-3 small">'
                        + '<li>B&oacute;vedas: ' + esc((org.bovedas || []).join(', ') || 'Sin directorio') + ' (' + esc(org.tablas_boveda || 0) + ' tablas .dat: citas, consultas, recetas, odontogramas, correos...)</li>'
                        + '<li>Sucursales hijas: ' + esc((org.sucursales || []).length) + ' &bull; Usuarios: ' + esc(org.usuarios || 0) + ' &bull; Pacientes: ' + esc(org.pacientes || 0) + '</li>'
                        + '<li>Carpetas f&iacute;sicas: estudiosRX (' + esc(org.estudios_rx_dirs || 0) + '), archivos (' + esc(org.archivos_pac_dirs || 0) + '), odontogramas JSON (' + esc(org.odontogramas_json || 0) + '), consentimientos JSON (' + esc(org.consentimientos_json || 0) + ')</li>'
                        + '<li>Cat&aacute;logos locales per-org: ' + esc((org.archivos_org || []).length) + ((org.clues_exclusivo || []).length ? ' &bull; CLUE exclusivo: ' + esc(org.clues_exclusivo.join(', ')) : '') + '</li>'
                        + '</ul></div></div>';
                    document.getElementById('hd_wrap_purgar_tenant').classList.remove('d-none');
                    document.getElementById('hd_wrap_respaldo').classList.remove('d-none');
                    document.getElementById('hd_purgar_tenant').checked = true;
                } else {
                    html += '<div class="col-md-6"><div class="border rounded-3 p-2 bg-light h-100">'
                        + '<div class="small text-navy mb-1"><strong>2. Organizaci&oacute;n SaaS</strong></div>'
                        + '<div class="small text-muted">Este cliente no tiene un Tenant activo en <code>dat/negocios.dat</code>. Solo se purgar&aacute;n sus registros en <code>dat/crm/</code>.</div>'
                        + '</div></div>';
                    document.getElementById('hd_wrap_purgar_tenant').classList.add('d-none');
                    document.getElementById('hd_wrap_respaldo').classList.add('d-none');
                    document.getElementById('hd_purgar_tenant').checked = false;
                }
                html += '</div>';
                box.innerHTML = html;
                document.getElementById('hd_controls_wrap').classList.remove('d-none');
                document.getElementById('btnConfirmHardDelete').disabled = false;
            });
    }

    function openDrawer(idCliente) {
        var drawerEl = document.getElementById('crmClienteDrawer');
        var bodyEl   = document.getElementById('crmDrawerCliBody');
        var titleEl  = document.getElementById('crmDrawerCliTitle');
        var subEl    = document.getElementById('crmDrawerCliSub');

        if (titleEl) titleEl.textContent = 'Cargando ' + idCliente + '...';
        if (subEl)   subEl.textContent   = 'Consultando expediente 360°';
        if (bodyEl)  bodyEl.innerHTML    = '<div class="text-center py-5 text-muted"><div class="spinner-border text-primary"></div></div>';
        bootstrap.Offcanvas.getOrCreateInstance(drawerEl).show();

        fetch(API_URL + '?action=get&id_cliente=' + encodeURIComponent(idCliente), { credentials: 'same-origin' })
            .then(function (r) { return r.json(); })
            .then(function (res) {
                if (res.status !== 'success') {
                    bodyEl.innerHTML = '<div class="alert alert-danger small">' + esc(res.message || 'Error al cargar cliente') + '</div>';
                    return;
                }
                var c = res.cliente;
                var p = res.perfil || {};
                var esElim = (c.ESTADO_COMERCIAL === 'Eliminado');
                var esSat  = !!c.ES_SATELITE_PROTEGIDO;
                titleEl.textContent = c.NOMBRE_COMERCIAL;
                subEl.textContent   = c.ID_CLIENTE + ' • ' + (p.tipo_organizacion || c.TIPO_CLIENTE) + (c.ID_ORG_SAAS ? (' • Tenant #' + c.ID_ORG_SAAS) : '');

                var capsHtml = (p.capacidades && p.capacidades.length)
                    ? p.capacidades.map(function (cap) { return '<span class="badge bg-info-subtle text-navy rounded-pill fw-normal">' + esc(cap) + '</span>'; }).join(' ')
                    : '<span class="small text-muted">Sin capacidades seleccionadas</span>';

                var satBadge = esSat
                    ? '<span class="crm-sem-badge crm-sem-azul"><i class="bi bi-shield-lock-fill"></i>Sat&eacute;lite Blindado</span>'
                    : '';

                // Bloque único de botones estandarizados todos juntos (antes del historial auditable)
                var btnsHtml = ''
                    + '<a href="crm_expediente.pl?id=' + encodeURIComponent(c.ID_CLIENTE) + '" class="crm-drw-btn crm-drw-btn-primary crm-drw-btn-full"><i class="bi bi-person-vcard"></i><span>Abrir Expediente 360&deg;</span></a>';
                if (CAN_UPDATE && !esElim) {
                    btnsHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-neutral js-drawer-edit" data-id="' + esc(c.ID_CLIENTE) + '"><i class="bi bi-pencil"></i><span>Configurador SaaS</span></button>';
                }
                if (!esElim) {
                    btnsHtml += '<a href="crm_suscripciones.pl?cliente=' + encodeURIComponent(c.ID_CLIENTE) + '&nuevo=1" class="crm-drw-btn crm-drw-btn-neutral"><i class="bi bi-arrow-repeat"></i><span>Suscripciones</span></a>';
                    btnsHtml += '<a href="crm_cobranza.pl?cliente=' + encodeURIComponent(c.ID_CLIENTE) + '" class="crm-drw-btn crm-drw-btn-neutral"><i class="bi bi-cash-coin"></i><span>Cobranza</span></a>';
                }
                if (esElim && CAN_UPDATE) {
                    btnsHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-primary js-drawer-restore" data-id="' + esc(c.ID_CLIENTE) + '"><i class="bi bi-arrow-counterclockwise"></i><span>Restaurar Cliente</span></button>';
                } else if (!esElim && CAN_DELETE) {
                    btnsHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-danger js-drawer-softdel" data-id="' + esc(c.ID_CLIENTE) + '"><i class="bi bi-archive"></i><span>Archivar (Soft)</span></button>';
                }
                if (IS_GLOBAL && CAN_DELETE && !esSat) {
                    btnsHtml += '<button type="button" class="crm-drw-btn crm-drw-btn-danger crm-drw-btn-full js-drawer-harddel" data-id="' + esc(c.ID_CLIENTE) + '"><i class="bi bi-trash3"></i><span>Eliminar Definitivamente (Hard)</span></button>';
                }

                // Historial Auditable siempre al final
                var audHtml = (res.auditoria && res.auditoria.length)
                    ? '<div class="crm-timeline">' + res.auditoria.slice(0, 8).map(function (a) {
                        return '<div class="crm-timeline-item">'
                            + '<div class="d-flex justify-content-between align-items-baseline gap-2 small">'
                            + '  <span class="text-navy fw-medium">' + esc(a.ACCION) + '</span>'
                            + '  <span class="text-muted font-monospace">' + esc(a.FECHA_HORA) + '</span>'
                            + '</div>'
                            + '<div class="small text-secondary mt-1">' + esc(a.MOTIVO || 'Movimiento registrado') + '</div>'
                            + '<div class="small text-muted mt-1">' + esc(a.USUARIO) + '</div></div>';
                    }).join('') + '</div>'
                    : '<div class="small text-muted">Sin movimientos registrados.</div>';

                bodyEl.innerHTML = ''
                    + '<div class="crm-drawer-card">'
                    + '  <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">'
                    +      badgeHtml(c.BADGE, c.ESTADO_COMERCIAL)
                    +      satBadge
                    + '  </div>'
                    + '  <div class="crm-drawer-kv-list">'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Admin / Contacto</span><span class="crm-drawer-kv-val">' + esc(c.CONTACTO_PRINCIPAL) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Correo</span><span class="crm-drawer-kv-val">' + esc(c.CORREO) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Tel&eacute;fono</span><span class="crm-drawer-kv-val">' + esc(c.TELEFONO || '—') + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Naturaleza / Tipo</span><span class="crm-drawer-kv-val">' + esc(p.naturaleza_juridica || 'Privado') + ' &bull; ' + esc(p.tipo_organizacion || c.TIPO_CLIENTE) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">CLUES / C.P.</span><span class="crm-drawer-kv-val">' + esc(p.clues_org || 'Sin CLUES') + ' &bull; C.P. ' + esc(p.cp_org || '—') + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Suscripciones</span><span class="crm-drawer-kv-val">' + esc(c.SUSCRIPCIONES_ACTIVAS) + ' activa(s) de ' + esc(c.SUSCRIPCIONES_TOTAL) + '</span></div>'
                    + '    <div class="crm-drawer-kv"><span class="crm-drawer-kv-label">Saldo pendiente</span><span class="crm-drawer-kv-val ' + (parseFloat(c.SALDO_PENDIENTE) > 0 ? 'text-danger' : 'text-success') + '">' + money(c.SALDO_PENDIENTE) + '</span></div>'
                    + '  </div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-box-seam text-teal"></i><span>Capacidades SaaS</span></div>'
                    + '  <div class="d-flex flex-wrap gap-1">' + capsHtml + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-sliders text-teal"></i><span>Acciones del Cliente</span></div>'
                    + '  <div class="crm-drawer-actions-grid">' + btnsHtml + '</div>'
                    + '</div>'
                    + '<div class="crm-drawer-card">'
                    + '  <div class="crm-drawer-section-title"><i class="bi bi-clock-history text-teal"></i><span>Historial Auditable</span></div>'
                    +    audHtml
                    + '</div>';
            });
    }

    function bindEvents() {
        if (estadoFiltro !== 'ALL') {
            document.querySelectorAll('#clientesEstadoPills .btn-crm-filter-pill').forEach(function (b) {
                b.classList.toggle('active', b.getAttribute('data-estado') === estadoFiltro);
            });
        }

        document.getElementById('btnNuevoCliente')?.addEventListener('click', mostrarFormularioNuevo);
        document.getElementById('btnVolverListadoCli')?.addEventListener('click', ocultarFormularioSaaS);
        document.getElementById('btnCancelarFormSaaS')?.addEventListener('click', ocultarFormularioSaaS);
        document.getElementById('btnRecargarClientes')?.addEventListener('click', function () {
            if (dtClientes) dtClientes.ajax.reload(null, false);
        });

        // Sincronizar tipo_cliente <-> tipo_organizacion para fluidez sin perder ambos campos
        document.getElementById('saas_tipo_organizacion')?.addEventListener('change', function () {
            syncTipoOrganizacionRules();
            var cliTipo = document.getElementById('cli_tipo');
            if (cliTipo && Array.from(cliTipo.options).some(function (o) { return o.value === selVal(); })) {
                cliTipo.value = selVal();
            }
            function selVal() { return document.getElementById('saas_tipo_organizacion').value; }
        });

        document.getElementById('cli_tipo')?.addEventListener('change', function () {
            var saasTipo = document.getElementById('saas_tipo_organizacion');
            var v = this.value;
            if (saasTipo && Array.from(saasTipo.options).some(function (o) { return o.value === v; })) {
                saasTipo.value = v;
                syncTipoOrganizacionRules();
            }
        });

        document.getElementById('cli_estado')?.addEventListener('change', syncClaveRequirement);
        document.getElementById('cli_org_saas')?.addEventListener('input', syncClaveRequirement);

        document.getElementById('selectReportaInstitucion')?.addEventListener('change', function () {
            document.getElementById('cajaInstituciones').classList.toggle('d-none', this.value !== 'Sí');
        });

        document.getElementById('select_espe_admin')?.addEventListener('change', function () {
            updateSubespeOptions(this.value, '0');
        });

        // SEPOMEX y CLUES (idéntico a crm_ventas.pl)
        $(document).on('input', '#saas_cp_org', function () {
            var cp = $(this).val().replace(/\D/g, '');
            $(this).val(cp);
            if (cp.length === 5) resolveSaaSLocation(cp, '', '', false);
        });
        $(document).on('click', '#btn_search_saas_cp', function () {
            var cp = $('#saas_cp_org').val().replace(/\D/g, '');
            if (cp.length === 5) resolveSaaSLocation(cp, '', '', false);
        });
        $(document).on('change', '#saas_clues_org', function () {
            var clues_id = $(this).val();
            if (!clues_id) return;
            $.ajax({
                type: 'GET',
                url: '../api/get_clues_details.pl',
                data: { clues: clues_id },
                dataType: 'json',
                cache: false,
                success: function (r) {
                    if (r.success) {
                        if (r.nombre) $('#saas_nombre_org').val(r.nombre);
                        if (r.comercial || r.nombre) $('#saas_razon_org').val(r.comercial || r.nombre);
                        if (typeof r.rfc_clues !== 'undefined') $('#saas_rfc_org').val(r.rfc_clues);
                        if (typeof r.telefono !== 'undefined') $('#saas_tel_org').val(r.telefono);
                        $('#saas_ext_org').val((r.extension && r.extension !== '0' && r.extension.trim() !== '') ? r.extension : '0');
                        var dirParts = [];
                        if (r.vialidad) dirParts.push(r.vialidad);
                        if (r.num_ext && r.num_ext !== '0') dirParts.push('No. ' + r.num_ext);
                        if (r.asentamiento) dirParts.push(r.asentamiento);
                        if (dirParts.length > 0) $('#saas_dir_org').val(dirParts.join(', '));
                    }
                }
            });
        });

        document.getElementById('btnSyncNegocios')?.addEventListener('click', function () {
            Swal.fire({
                title: '¿Sincronizar organizaciones existentes?',
                text: 'Se leerán dat/negocios.dat y dat/negocios_config.dat en modo SOLO LECTURA para importar clientes y sus perfiles técnicos hacia dat/crm/.',
                icon: 'info',
                showCancelButton: true,
                confirmButtonColor: '#19B7A5',
                confirmButtonText: 'Sí, sincronizar',
                cancelButtonText: 'Cancelar'
            }).then(function (r) {
                if (!r.isConfirmed) return;
                var fd = new FormData();
                fd.append('action', 'sync_from_negocios');
                fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                    .then(function (res) { return res.json(); })
                    .then(function (d) {
                        if (d.status === 'success') {
                            Swal.fire('Sincronización completada', d.message, 'success');
                            if (dtClientes) dtClientes.ajax.reload();
                        } else {
                            Swal.fire('Error', d.message, 'error');
                        }
                    });
            });
        });

        document.querySelectorAll('#clientesEstadoPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#clientesEstadoPills .btn-crm-filter-pill').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                estadoFiltro = btn.getAttribute('data-estado') || 'ALL';
                if (dtClientes) dtClientes.ajax.reload();
            });
        });

        document.getElementById('cliFechaDesde')?.addEventListener('change', function () { if (dtClientes) dtClientes.ajax.reload(); });
        document.getElementById('cliFechaHasta')?.addEventListener('change', function () { if (dtClientes) dtClientes.ajax.reload(); });

        var sTimer = null;
        document.getElementById('cliSearchInput')?.addEventListener('input', function () {
            var q = this.value || '';
            clearTimeout(sTimer);
            sTimer = setTimeout(function () { if (dtClientes) dtClientes.search(q).draw(); }, 250);
        });

        document.querySelectorAll('.js-cli-export').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var idx = parseInt(btn.getAttribute('data-idx'), 10);
                if (dtClientes && !isNaN(idx)) dtClientes.button(idx).trigger();
            });
        });

        document.getElementById('chkAllClientes')?.addEventListener('change', function () {
            var checked = this.checked;
            document.querySelectorAll('#tablaCrmClientes .js-row-chk').forEach(function (cb) {
                cb.checked = checked;
                if (checked) selectedIds.add(cb.value);
                else selectedIds.delete(cb.value);
            });
            updateBulkBar();
        });

        document.getElementById('tablaCrmClientes')?.addEventListener('change', function (ev) {
            var cb = ev.target.closest('.js-row-chk');
            if (!cb) return;
            if (cb.checked) selectedIds.add(cb.value);
            else selectedIds.delete(cb.value);
            updateBulkBar();
        });

        document.getElementById('tablaCrmClientes')?.addEventListener('click', function (ev) {
            var drwBtn = ev.target.closest('.js-open-drawer');
            if (drwBtn) {
                openDrawer(drwBtn.getAttribute('data-id'));
                return;
            }
            var menuBtn = ev.target.closest('.js-cli-menu');
            if (menuBtn) {
                ev.stopPropagation();
                var row = pageRowsCache.find(function (x) { return x.ID_CLIENTE === menuBtn.getAttribute('data-id'); });
                if (row) openClienteContextMenu(menuBtn, row);
            }
        });

        document.getElementById('crmDrawerCliBody')?.addEventListener('click', function (ev) {
            var edBtn = ev.target.closest('.js-drawer-edit');
            if (edBtn) {
                var id = edBtn.getAttribute('data-id');
                bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmClienteDrawer')).hide();
                editarClienteFullPage(id);
                return;
            }
            var sdBtn = ev.target.closest('.js-drawer-softdel');
            if (sdBtn) {
                var rowSd = pageRowsCache.find(function (x) { return x.ID_CLIENTE === sdBtn.getAttribute('data-id'); });
                bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmClienteDrawer')).hide();
                if (rowSd) openSoftDeleteModal(rowSd);
                return;
            }
            var rsBtn = ev.target.closest('.js-drawer-restore');
            if (rsBtn) {
                var rowRs = pageRowsCache.find(function (x) { return x.ID_CLIENTE === rsBtn.getAttribute('data-id'); });
                bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmClienteDrawer')).hide();
                if (rowRs) restaurarCliente(rowRs);
                return;
            }
            var hdBtn = ev.target.closest('.js-drawer-harddel');
            if (hdBtn) {
                var rowHd = pageRowsCache.find(function (x) { return x.ID_CLIENTE === hdBtn.getAttribute('data-id'); });
                bootstrap.Offcanvas.getOrCreateInstance(document.getElementById('crmClienteDrawer')).hide();
                if (rowHd) openHardDeleteModal(rowHd);
            }
        });

        document.getElementById('formSoftDeleteCli')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalSoftDeleteCli')).hide();
                        Swal.fire('Archivado (Soft Delete)', d.message, 'success');
                        if (dtClientes) dtClientes.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message || 'No se pudo archivar.', 'warning');
                    }
                });
        });

        document.getElementById('formHardDeleteCli')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var btn = document.getElementById('btnConfirmHardDelete');
            var prev = btn.innerHTML;
            btn.disabled = true;
            btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Purgando...';
            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    btn.disabled = false;
                    btn.innerHTML = prev;
                    if (d.status === 'success') {
                        bootstrap.Modal.getOrCreateInstance(document.getElementById('modalHardDeleteCli')).hide();
                        Swal.fire('Borrado Hard Completado', d.message, 'success');
                        if (dtClientes) dtClientes.ajax.reload(null, false);
                    } else {
                        Swal.fire('Operación detenida', d.message || 'No se pudo completar el borrado Hard.', 'error');
                    }
                })
                .catch(function () {
                    btn.disabled = false;
                    btn.innerHTML = prev;
                    Swal.fire('Error', 'Falla de red durante el borrado Hard.', 'error');
                });
        });

        document.querySelectorAll('.js-bulk-status').forEach(function (btn) {
            btn.addEventListener('click', function () {
                var targetStatus = btn.getAttribute('data-status');
                if (!selectedIds.size) return;
                Swal.fire({
                    title: 'Cambiar estado a ' + targetStatus,
                    input: 'text',
                    inputLabel: 'Motivo auditable (se guardará en crm_auditoria.dat)',
                    inputValue: 'Actualización masiva de cartera',
                    showCancelButton: true,
                    confirmButtonColor: '#0A2A66',
                    confirmButtonText: 'Aplicar a ' + selectedIds.size + ' cliente(s)',
                    cancelButtonText: 'Cancelar'
                }).then(function (r) {
                    if (!r.isConfirmed) return;
                    var fd = new FormData();
                    fd.append('action', 'bulk_status');
                    fd.append('ids', Array.from(selectedIds).join(','));
                    fd.append('estado_comercial', targetStatus);
                    fd.append('motivo', r.value || 'Actualización masiva');
                    fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                        .then(function (res) { return res.json(); })
                        .then(function (d) {
                            if (d.status === 'success') {
                                selectedIds.clear();
                                document.getElementById('chkAllClientes').checked = false;
                                updateBulkBar();
                                Swal.fire('Actualizado', d.message, 'success');
                                if (dtClientes) dtClientes.ajax.reload(null, false);
                            } else if (d.code === 'CLAVE_REQUERIDA_ACTIVO') {
                                var falt = Array.isArray(d.faltantes) ? d.faltantes : [];
                                Swal.fire({
                                    icon: 'warning',
                                    title: 'Contraseña inicial requerida',
                                    text: d.message,
                                    showCancelButton: falt.length === 1,
                                    confirmButtonColor: '#0A2A66',
                                    confirmButtonText: falt.length === 1 ? 'Abrir en Configurador SaaS' : 'Entendido',
                                    cancelButtonText: 'Cerrar'
                                }).then(function (resSwal) {
                                    if (resSwal.isConfirmed && falt.length === 1) {
                                        editarClienteFullPage(falt[0]);
                                    }
                                });
                            } else {
                                Swal.fire('Error', d.message, 'error');
                            }
                        });
                });
            });
        });

        document.getElementById('form-alta-organizacion')?.addEventListener('submit', function (ev) {
            ev.preventDefault();
            var btn = document.getElementById('btn-submit-org');
            var prevHtml = btn.innerHTML;
            btn.disabled = true;
            btn.innerHTML = '<span class="spinner-border spinner-border-sm me-2"></span>Guardando...';

            var fd = new FormData(this);
            fetch(API_URL, { method: 'POST', body: fd, credentials: 'same-origin' })
                .then(function (r) { return r.json(); })
                .then(function (d) {
                    btn.disabled = false;
                    btn.innerHTML = prevHtml;
                    if (d.status === 'success') {
                        Swal.fire({ icon: 'success', title: d.message, timer: 1500, showConfirmButton: false });
                        ocultarFormularioSaaS();
                        if (dtClientes) dtClientes.ajax.reload(null, false);
                    } else {
                        Swal.fire('Aviso', d.message || 'No se pudo guardar el cliente.', 'warning');
                        if (d.code === 'CLAVE_REQUERIDA_ACTIVO') {
                            document.getElementById('input_clave_admin')?.focus();
                        }
                    }
                })
                .catch(function () {
                    btn.disabled = false;
                    btn.innerHTML = prevHtml;
                    Swal.fire('Error', 'Falla de red al guardar el cliente.', 'error');
                });
        });
    }

    document.addEventListener('DOMContentLoaded', function () {
        bindEvents();
        initDataTable();
        if (EDITAR_INIT && CAN_UPDATE) {
            editarClienteFullPage(EDITAR_INIT);
        }
    });
})();
