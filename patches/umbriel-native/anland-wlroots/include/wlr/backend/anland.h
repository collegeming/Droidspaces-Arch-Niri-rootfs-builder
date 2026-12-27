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

#endif
