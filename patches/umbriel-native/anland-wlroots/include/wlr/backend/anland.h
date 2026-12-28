/*
 * Native Anland output backend for wlroots 0.20.x.
 *
 * Provides one wlr_output backed by Anland consumer dmabufs. The compositor
 * renders into the consumer's buffers through an externally-managed swapchain
 * (wlr_swapchain_create_external), so no DRM render node and no outer
 * compositor are required for the output path.
 */
#ifndef WLR_BACKEND_ANLAND_H
#define WLR_BACKEND_ANLAND_H

#include <stdbool.h>
#include <stdint.h>
#include <wayland-server-core.h>
#include <wlr/backend.h>

/**
 * Create an Anland backend. The backend is not started until
 * wlr_backend_start() is called.
 *
 * socket_path may be NULL to use the Anland daemon's discovery rules.
 */
struct wlr_backend *wlr_anland_backend_create(struct wl_event_loop *loop,
	const char *socket_path);

enum wlr_anland_text_event_type {
	WLR_ANLAND_TEXT_CLIPBOARD = 1,
	WLR_ANLAND_TEXT_INPUT = 2,
};

/*
 * Called on the compositor event loop with a borrowed UTF-8 payload that is
 * only valid for the duration of the call. Registering a callback replaces
 * what the input watchdog does with clipboard/text-input payloads: the
 * payload is delivered here instead of being drained silently.
 */
typedef void (*wlr_anland_text_callback_t)(void *data,
	enum wlr_anland_text_event_type type, const char *text, uint32_t size);

bool wlr_anland_backend_is_anland(struct wlr_backend *backend);

void wlr_anland_backend_set_text_callback(struct wlr_backend *backend,
	wlr_anland_text_callback_t callback, void *data);

/*
 * Send clipboard text (raw UTF-8) to the Android consumer. Must be called from
 * the backend's event loop thread. The producer lib bounds the blocking write
 * to a short deadline and falls back cleanly when the consumer is gone.
 * Returns 0 when accepted, -1 when the backend is not Anland or is offline.
 */
int wlr_anland_backend_send_clipboard(struct wlr_backend *backend,
	const char *text, uint32_t size);

#endif
