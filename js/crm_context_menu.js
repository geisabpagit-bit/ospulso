/* ============================================================================
   OSpulso CRM SaaS — Menú Contextual Portal en document.body (js/crm_context_menu.js)
   Indestructible contra overflow:hidden, table-responsive y recorte de filas.
   ============================================================================ */
(function (global) {
    'use strict';

    var activeMenu = null;
    var activeTrigger = null;

    function closeMenu() {
        if (activeMenu && activeMenu.parentNode) {
            activeMenu.parentNode.removeChild(activeMenu);
        }
        activeMenu = null;
        if (activeTrigger) {
            activeTrigger.setAttribute('aria-expanded', 'false');
            activeTrigger = null;
        }
    }

    function esc(v) {
        return String(v == null ? '' : v)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#39;');
    }

    /**
     * Abre un menú contextual flotante montado directamente en document.body.
     * @param {HTMLElement} triggerBtn - Botón disparador
     * @param {Array<Object>} items - Lista de opciones:
     *   { divider: true }
     *   { label: '...', icon: 'bi-...', cls: 'text-danger', href: '...' }
     *   { label: '...', icon: 'bi-...', cls: 'text-success', onClick: fn }
     */
    function openPortalMenu(triggerBtn, items) {
        if (!triggerBtn || !Array.isArray(items) || !items.length) return;

        // Toggle si se hace clic en el mismo botón
        if (activeTrigger === triggerBtn && activeMenu) {
            closeMenu();
            return;
        }

        closeMenu();

        var menu = document.createElement('div');
        menu.className = 'crm-portal-menu shadow-lg';
        menu.setAttribute('role', 'menu');

        items.forEach(function (it) {
            if (!it) return;
            if (it.divider) {
                var hr = document.createElement('div');
                hr.className = 'crm-portal-divider';
                menu.appendChild(hr);
                return;
            }

            var el;
            if (it.href) {
                el = document.createElement('a');
                el.href = it.href;
                el.className = 'crm-portal-item text-decoration-none ' + (it.cls || '');
                el.addEventListener('click', function () { closeMenu(); });
            } else {
                el = document.createElement('button');
                el.type = 'button';
                el.className = 'crm-portal-item ' + (it.cls || '');
                el.addEventListener('click', function (ev) {
                    ev.preventDefault();
                    ev.stopPropagation();
                    var cb = it.onClick;
                    closeMenu();
                    if (typeof cb === 'function') cb();
                });
            }

            el.setAttribute('role', 'menuitem');
            el.innerHTML = (it.icon ? '<i class="bi ' + esc(it.icon) + '"></i>' : '')
                + '<span>' + esc(it.label || '') + '</span>';
            menu.appendChild(el);
        });

        // Montar invisible primero para medir dimensiones reales
        menu.style.visibility = 'hidden';
        menu.style.top = '0px';
        menu.style.left = '0px';
        document.body.appendChild(menu);

        var rect = triggerBtn.getBoundingClientRect();
        var mRect = menu.getBoundingClientRect();
        var vw = window.innerWidth;
        var vh = window.innerHeight;
        var pad = 8;

        // Posición horizontal: alineado al borde derecho del botón, dentro del viewport
        var left = rect.right - mRect.width;
        if (left < pad) left = Math.max(pad, rect.left);
        if (left + mRect.width > vw - pad) left = Math.max(pad, vw - mRect.width - pad);

        // Posición vertical: abajo si cabe; si no cabe abajo y hay espacio arriba, voltea hacia arriba
        var top = rect.bottom + 6;
        if (top + mRect.height > vh - pad) {
            var topUp = rect.top - mRect.height - 6;
            if (topUp >= pad) {
                top = topUp;
            } else {
                top = Math.max(pad, vh - mRect.height - pad);
            }
        }

        menu.style.left = Math.round(left) + 'px';
        menu.style.top = Math.round(top) + 'px';
        menu.style.visibility = 'visible';

        activeMenu = menu;
        activeTrigger = triggerBtn;
        triggerBtn.setAttribute('aria-expanded', 'true');
    }

    document.addEventListener('click', function (ev) {
        if (!activeMenu) return;
        if (activeMenu.contains(ev.target)) return;
        if (activeTrigger && activeTrigger.contains(ev.target)) return;
        closeMenu();
    }, true);

    document.addEventListener('keydown', function (ev) {
        if (ev.key === 'Escape') closeMenu();
    });

    window.addEventListener('resize', closeMenu);
    window.addEventListener('scroll', closeMenu, true);

    global.CrmContextMenu = {
        open: openPortalMenu,
        close: closeMenu
    };
})(window);
