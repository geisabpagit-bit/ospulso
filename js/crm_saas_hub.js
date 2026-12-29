/* ============================================================================
   OSpulso CRM SaaS — Fase 0 Wireframe Funcional Interactivo (js/crm_saas_hub.js)
   Aislado de Perl CGI (sin interpolación HEREDOC, datos vía JSON/data-*)
   ============================================================================ */
(function () {
    'use strict';

    function escapeHtml(val) {
        return String(val == null ? '' : val)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    function initRepoToggle() {
        var btn = document.getElementById('btnToggleRepoTable');
        var card = document.getElementById('crmRepoInspectorCard');
        if (!btn || !card) return;
        btn.addEventListener('click', function () {
            var isHidden = card.classList.toggle('d-none');
            btn.innerHTML = isHidden
                ? '<i class="bi bi-database-check me-1"></i>Ver Tablas /dat/crm/'
                : '<i class="bi bi-eye-slash me-1"></i>Ocultar Tablas /dat/crm/';
        });
    }

    function initClientesWireframe() {
        var tbody = document.getElementById('wfClientesBody');
        var jsonEl = document.getElementById('crm_hub_orgs_data');
        if (!tbody || !jsonEl) return;

        var orgs = [];
        try {
            orgs = JSON.parse(jsonEl.textContent || '[]');
        } catch (e) {
            orgs = [];
        }

        var currentFilter = 'ALL';
        var currentQuery = '';

        function renderRows() {
            var filtered = orgs.filter(function (o) {
                if (currentFilter !== 'ALL' && String(o.activo) !== currentFilter) return false;
                if (currentQuery) {
                    var hay = (o.nombre + ' ' + o.rfc + ' ' + o.correo + ' ' + o.id_org).toLowerCase();
                    if (hay.indexOf(currentQuery) === -1) return false;
                }
                return true;
            });

            if (!filtered.length) {
                tbody.innerHTML = '<tr><td colspan="6" class="text-center py-4 text-muted fw-semibold">Sin registros que coincidan con el filtro actual.</td></tr>';
                return;
            }

            tbody.innerHTML = filtered.map(function (o) {
                var isAct = String(o.activo) === '1';
                var badge = isAct
                    ? '<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-check-circle-fill"></i>Activo</span>'
                    : '<span class="crm-sem-badge crm-sem-rojo"><i class="bi bi-x-octagon-fill"></i>Suspendido</span>';

                return '<tr>'
                    + '<td data-label="ID"><span class="fw-bold text-navy">#' + escapeHtml(o.id_org) + '</span></td>'
                    + '<td data-label="CLIENTE / ORGANIZACIÓN">'
                    + '  <div class="crm-identity-cell">'
                    + '    <span class="crm-row-icon ' + (isAct ? 'crm-row-icon-org' : 'crm-row-icon-inactive') + '"><i class="bi bi-building"></i></span>'
                    + '    <div class="crm-row-stack">'
                    + '      <span class="crm-row-title">' + escapeHtml(o.nombre) + '</span>'
                    + '      <span class="crm-row-sub">RFC: ' + escapeHtml(o.rfc) + ' &bull; ' + escapeHtml(o.clues) + '</span>'
                    + '    </div>'
                    + '  </div>'
                    + '</td>'
                    + '<td data-label="CORREO / TELÉFONO">'
                    + '  <div class="small fw-semibold text-dark">' + escapeHtml(o.correo) + '</div>'
                    + '  <div class="small text-muted">' + escapeHtml(o.telefono) + '</div>'
                    + '</td>'
                    + '<td data-label="ESTADO">' + badge + '</td>'
                    + '<td data-label="VENCIMIENTO ACTUAL"><span class="crm-meta-val">' + escapeHtml(o.fecha_fin) + '</span></td>'
                    + '<td data-label="ACCIONES" class="text-end">'
                    + '  <div class="crm-actions-wrap">'
                    + '    <button type="button" class="crm-act-btn crm-act-teal js-open-drawer" data-org-id="' + escapeHtml(o.id_org) + '" title="Inspeccionar en Drawer Lateral">'
                    + '      <i class="bi bi-layout-sidebar-inset-reverse"></i>'
                    + '    </button>'
                    + '    <a href="crm_ventas.pl" class="crm-act-btn crm-act-edit text-decoration-none" title="Administrar tenant en CRM Ventas Blindado">'
                    + '      <i class="bi bi-box-arrow-up-right"></i>'
                    + '    </a>'
                    + '  </div>'
                    + '</td>'
                    + '</tr>';
            }).join('');
        }

        function openDrawerForOrg(orgId) {
            var org = orgs.find(function (item) { return String(item.id_org) === String(orgId); });
            if (!org) return;

            var titleEl = document.getElementById('crmQuickDrawerTitle');
            var subEl = document.getElementById('crmQuickDrawerSub');
            var bodyEl = document.getElementById('crmQuickDrawerBody');
            if (titleEl) titleEl.textContent = org.nombre || 'Cliente SaaS';
            if (subEl) subEl.textContent = 'Tenant ID #' + org.id_org + ' • Solo lectura de negocios.dat';

            var isAct = String(org.activo) === '1';
            var statusHtml = isAct
                ? '<span class="crm-sem-badge crm-sem-verde"><i class="bi bi-check-circle-fill"></i>Tenant Activo</span>'
                : '<span class="crm-sem-badge crm-sem-rojo"><i class="bi bi-x-octagon-fill"></i>Tenant Suspendido</span>';

            if (bodyEl) {
                bodyEl.innerHTML = ''
                    + '<div class="bg-white border rounded-3 p-3">'
                    + '  <div class="d-flex justify-content-between align-items-center mb-2">'
                    + '    <span class="small fw-bold text-uppercase text-muted">Resumen Operativo</span>'
                    +      statusHtml
                    + '  </div>'
                    + '  <div class="small mb-1"><strong>Raz&oacute;n Social:</strong> ' + escapeHtml(org.razon_social) + '</div>'
                    + '  <div class="small mb-1"><strong>RFC:</strong> ' + escapeHtml(org.rfc) + '</div>'
                    + '  <div class="small mb-1"><strong>Correo:</strong> ' + escapeHtml(org.correo) + '</div>'
                    + '  <div class="small mb-1"><strong>Tel&eacute;fono:</strong> ' + escapeHtml(org.telefono) + '</div>'
                    + '  <div class="small mb-0"><strong>Vigencia Legacy:</strong> ' + escapeHtml(org.fecha_inicio) + ' a ' + escapeHtml(org.fecha_fin) + '</div>'
                    + '</div>'
                    + '<div class="bg-white border rounded-3 p-3">'
                    + '  <div class="small fw-bold text-navy mb-2"><i class="bi bi-lightning-charge-fill text-teal me-1"></i>Acciones Habilitadas en Fases 1-3</div>'
                    + '  <div class="d-grid gap-2">'
                    + '    <a href="crm_saas_hub.pl?mod=suscripciones" class="btn btn-sm btn-outline-primary rounded-pill fw-bold crm-mobile-touch-btn"><i class="bi bi-arrow-repeat me-1"></i>Suscripciones (Fase 2)</a>'
                    + '    <a href="crm_saas_hub.pl?mod=cobranza" class="btn btn-sm btn-outline-secondary rounded-pill fw-bold crm-mobile-touch-btn"><i class="bi bi-cash-coin me-1"></i>Estado de Cuenta SaaS (Fase 3)</a>'
                    + '    <a href="crm_ventas.pl" class="btn btn-sm btn-blue-deep rounded-pill fw-bold crm-mobile-touch-btn"><i class="bi bi-shield-check me-1"></i>Ir al Configurador Tenant (Blindado)</a>'
                    + '  </div>'
                    + '</div>';
            }

            var drawerEl = document.getElementById('crmQuickDrawer');
            if (drawerEl && window.bootstrap && window.bootstrap.Offcanvas) {
                var instance = window.bootstrap.Offcanvas.getOrCreateInstance(drawerEl);
                instance.show();
            }
        }

        document.querySelectorAll('#wfClientStatusPills .btn-crm-filter-pill').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('#wfClientStatusPills .btn-crm-filter-pill').forEach(function (b) {
                    b.classList.remove('active');
                });
                btn.classList.add('active');
                currentFilter = btn.getAttribute('data-wf-filter') || 'ALL';
                renderRows();
            });
        });

        var searchInput = document.getElementById('wfClientSearch');
        if (searchInput) {
            searchInput.addEventListener('input', function () {
                currentQuery = (this.value || '').trim().toLowerCase();
                renderRows();
            });
        }

        tbody.addEventListener('click', function (ev) {
            var btn = ev.target.closest('.js-open-drawer');
            if (!btn) return;
            openDrawerForOrg(btn.getAttribute('data-org-id'));
        });

        renderRows();
    }

    document.addEventListener('DOMContentLoaded', function () {
        initRepoToggle();
        initClientesWireframe();
    });
})();
