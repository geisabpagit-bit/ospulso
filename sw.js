/**
 * ==========================================================================
 * OSPulso - Progressive Web App (PWA) Service Worker v1.0
 * Soporte Offline, Caché de Shell y Experiencia Nativa de Aplicación
 * ==========================================================================
 */

const CACHE_NAME = 'ospulso-pwa-v1.2';

// Recursos críticos para arranque instantáneo (App Shell)
const STATIC_ASSETS = [
    './',
    './index.html',
    './manifest.json',
    './css/ospulso_master.css',
    './css/sdm_mobile_standards.css',
    './favicon/favicon.svg',
    './favicon/apple-touch-icon.png',
    './favicon/icon-192x192.png',
    './favicon/icon-512x512.png',
    './favicon/favicon.ico'
];

// 1. Instalación del Service Worker y precaché de recursos estáticos
self.addEventListener('install', (event) => {
    event.waitUntil(
        caches.open(CACHE_NAME).then((cache) => {
            console.log('[PWA] Precaching Shell de OsPulso...');
            return cache.addAll(STATIC_ASSETS).catch((err) => {
                console.warn('[PWA] Advertencia en precaché inicial (algunos recursos pueden no estar disponibles offline):', err);
            });
        }).then(() => self.skipWaiting())
    );
});

// 2. Activación y purga de cachés obsoletas
self.addEventListener('activate', (event) => {
    event.waitUntil(
        caches.keys().then((cacheNames) => {
            return Promise.all(
                cacheNames.map((name) => {
                    if (name !== CACHE_NAME) {
                        console.log('[PWA] Eliminando caché obsoleta:', name);
                        return caches.delete(name);
                    }
                })
            );
        }).then(() => self.clients.claim())
    );
});

// 3. Estrategia de peticiones (Network First con Fallback a Caché para contenido fresco)
self.addEventListener('fetch', (event) => {
    // Excluir esquemas no soportados (ej. chrome-extension://) y métodos no-GET
    if (!event.request.url.startsWith('http')) {
        return;
    }
    if (event.request.method !== 'GET') {
        return;
    }

    const url = new URL(event.request.url);

    // Omitir orígenes externos (CDN/Google Fonts) y endpoints Perl dinámicos para evitar stale data y fallos de Response
    if (url.origin !== self.location.origin) {
        return;
    }
    if (url.pathname.includes('/api/') || url.pathname.includes('/auth/') || url.pathname.endsWith('.pl')) {
        return;
    }

    // Para navegación principal HTML (Network First -> Caché)
    if (event.request.mode === 'navigate') {
        event.respondWith(
            fetch(event.request)
                .then((response) => {
                    if (response && response.status === 200) {
                        const copy = response.clone();
                        caches.open(CACHE_NAME).then((cache) => cache.put(event.request, copy));
                    }
                    return response;
                })
                .catch(() => {
                    return caches.match(event.request).then((cached) => {
                        return cached || caches.match('./index.html').then((fallback) => {
                            return fallback || new Response('Sin conexión disponible.', {
                                status: 503,
                                statusText: 'Service Unavailable',
                                headers: { 'Content-Type': 'text/plain; charset=UTF-8' }
                            });
                        });
                    });
                })
        );
        return;
    }

    // Para recursos estáticos del mismo origen (CSS, JS, Img): Stale-While-Revalidate seguro
    event.respondWith(
        caches.match(event.request).then((cachedResponse) => {
            const fetchPromise = fetch(event.request)
                .then((networkResponse) => {
                    if (networkResponse && networkResponse.status === 200) {
                        const responseToCache = networkResponse.clone();
                        caches.open(CACHE_NAME).then((cache) => {
                            cache.put(event.request, responseToCache);
                        });
                    }
                    return networkResponse;
                })
                .catch(() => {
                    return cachedResponse || new Response('', {
                        status: 503,
                        statusText: 'Service Unavailable'
                    });
                });

            return cachedResponse || fetchPromise;
        })
    );
});
