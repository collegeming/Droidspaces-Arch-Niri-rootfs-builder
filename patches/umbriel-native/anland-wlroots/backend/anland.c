#include "internal.h"
#include "frame-pacing.h"

#include <anland_audio.h>
#include <wlr/backend/anland.h>
#include <unistd.h>

static void remove_sources(struct anland_backend *backend) {
	if (backend->scene_source != NULL) {
		wl_event_source_remove(backend->scene_source);
		backend->scene_source = NULL;
	}
	if (backend->pump_timer != NULL) {
		wl_event_source_remove(backend->pump_timer);
		backend->pump_timer = NULL;
	}
	if (backend->ready_source != NULL) {
		wl_event_source_remove(backend->ready_source);
		backend->ready_source = NULL;
	}
}

static void drop_session(struct anland_backend *backend) {
	remove_sources(backend);
	backend->session_lost = true;
	if (backend->announced && !backend->destroying) {
		anland_pause_output_frames(&backend->output.base);
	}
	anland_audio_set_fd(-1);
	anland_de_backend_drop_session(backend->de);
	// Teardown publishes drop/release events. Drain them before retiring the
	// imported buffers so wlroots sees the outcome and no release is lost.
	anland_dispatch_scene(backend);
	if (backend->output.active_commit != 0) {
		uint32_t seq = backend->output.active_seq;
		backend->output.active_commit = 0;
		anland_send_frame_result(&backend->output, seq, false);
	}
	anland_drop_buffers(backend);
}

void anland_arm_frame(struct anland_backend *backend) {
	if (!backend->destroying && !backend->session_lost &&
			backend->frame_timer != NULL) {
		wl_event_source_timer_update(backend->frame_timer, 1);
	}
}

void anland_mark_session_lost(struct anland_backend *backend) {
	backend->session_lost = true;
	if (backend->announced && !backend->destroying) {
		anland_pause_output_frames(&backend->output.base);
	}
	if (!backend->destroying && backend->reconnect_source != NULL) {
		wl_event_source_timer_update(backend->reconnect_source,
			ANLAND_RECONNECT_MS);
	}
}

static int frame_tick(void *data) {
	struct anland_backend *backend = data;
	struct anland_output *output = &backend->output;
	anland_de_target_t target;
	if (backend->destroying || backend->session_lost ||
			!backend->announced ||
			output->buffer_count == 0 ||
			anland_de_backend_get_writable_target(backend->de, &target) != 0 ||
			target.generation != output->generation ||
			target.count != output->buffer_count ||
			target.index >= output->buffer_count ||
			output->active_commit != 0 ||
			output->buffers[target.index]->submitted) {
		return 0;
	}
	anland_send_writable_frame(&output->base);
	return 0;
}

static int pump_tick(void *data) {
	struct anland_backend *backend = data;
	anland_handle_ready(-1, WL_EVENT_READABLE, backend);
	return 0;
}

static void request_output_mode(struct anland_backend *backend);

static void announce_output(struct anland_backend *backend) {
	if (backend->announced) {
		return;
	}
	backend->announced = true;
	wl_signal_emit_mutable(&backend->base.events.new_output,
		&backend->output.base);
}

void anland_announce_if_ready(struct anland_backend *backend) {
	if (backend->announced || backend->destroying ||
			backend->session_lost || backend->output.buffer_count == 0) {
		return;
	}
	wlr_log(WLR_INFO,
		"anland: announce_if_ready enter: buffered=%d fbcount=%d buffer_count=%u",
		anland_device_is_connected(backend->device),
		anland_device_fb_count(backend->device), backend->output.buffer_count);
	request_output_mode(backend);
	wlr_log(WLR_INFO,
		"anland: after request_output_mode: buffered=%d fbcount=%d buffer_count=%u",
		anland_device_is_connected(backend->device),
		anland_device_fb_count(backend->device), backend->output.buffer_count);
	announce_output(backend);
}

static bool attach_sources(struct anland_backend *backend) {
	int ready_fd = anland_device_buffer_ready_fd(backend->device);
	int flags = fcntl(ready_fd, F_GETFL);
	if (flags < 0 || fcntl(ready_fd, F_SETFL, flags | O_NONBLOCK) < 0) {
		return false;
	}
	backend->ready_source = wl_event_loop_add_fd(backend->loop, ready_fd,
		WL_EVENT_READABLE, anland_handle_ready, backend);
	backend->scene_source = wl_event_loop_add_fd(backend->loop,
		anland_scene_event_fd(anland_de_backend_scene(backend->de)),
		WL_EVENT_READABLE, anland_handle_scene, backend);
	backend->pump_timer = wl_event_loop_add_timer(backend->loop, pump_tick,
		backend);
	return backend->ready_source != NULL && backend->scene_source != NULL &&
		backend->pump_timer != NULL;
}

// anland_device_output_t.format is the consumer HAL pixel layout, not a DRM
// fourcc. The backend publishes primary formats to wlroots before the first
// buffer import, so convert it here; anland_import_buffers() later replaces
// this with the authoritative fourcc from the actual imported framebuffer.
static uint32_t anland_hal_format_to_drm(uint32_t format) {
	switch (format) {
	case 1:
		return DRM_FORMAT_ABGR8888;
	case 2:
		return DRM_FORMAT_XBGR8888;
	case 5:
		return DRM_FORMAT_ARGB8888;
	case 43:
		return DRM_FORMAT_ABGR2101010;
	default:
		return 0;
	}
}

static void request_output_mode(struct anland_backend *backend) {
	struct wlr_output_state state;
	wlr_output_state_init(&state);
	wlr_output_state_set_custom_mode(&state, backend->width, backend->height,
		backend->refresh_mhz);
	if (backend->announced) {
		wlr_output_send_request_state(&backend->output.base, &state);
	} else {
		// No mode existed at wlr_output_init() time (deferred connector), so
		// mode and enable must be applied atomically.
		wlr_output_state_set_enabled(&state, true);
		wlr_output_commit_state(&backend->output.base, &state);
	}
	wlr_output_state_finish(&state);
}

static bool begin_connected_session(struct anland_backend *backend) {
	if (!attach_sources(backend)) {
		return false;
	}
	backend->session_lost = false;
	// The consumer may not have selected its first target yet. Do not fail
	// just because no target is writable now: the ready event source will
	// pump the scene and import buffers when the first target is published.
	int pump_rc = anland_de_backend_pump(backend->de, 0);
	wlr_log(WLR_INFO,
		"anland: session pump rc=%d connected=%d fbcount=%d buffers=%u",
		pump_rc, anland_device_is_connected(backend->device),
		anland_device_fb_count(backend->device),
		backend->output.buffer_count);
	anland_dispatch_scene(backend);
	if (anland_device_is_connected(backend->device)) {
		int audio_fd = anland_device_audio_fd(backend->device);
		wlr_log(WLR_INFO, "anland: audio fd=%d", audio_fd);
		anland_audio_set_fd(audio_fd);
	} else {
		anland_audio_set_fd(-1);
	}
	wlr_log(WLR_INFO,
		"anland: session after dispatch connected=%d fbcount=%d buffers=%u lost=%d",
		anland_device_is_connected(backend->device),
		anland_device_fb_count(backend->device),
		backend->output.buffer_count, backend->session_lost);
	anland_announce_if_ready(backend);
	if (!anland_device_is_connected(backend->device)) {
		wlr_log(WLR_INFO, "anland: session lost after pump");
		anland_mark_session_lost(backend);
	} else if (!backend->announced) {
		if (backend->pump_timer != NULL) {
			wl_event_source_timer_update(backend->pump_timer, 1);
		}
	} else if (pump_rc != 0 && backend->pump_timer != NULL) {
		wl_event_source_timer_update(backend->pump_timer, 1);
	}
	return true;
}

static int reconnect(void *data) {
	struct anland_backend *backend = data;
	if (backend->destroying) {
		return 0;
	}
	if (!backend->session_lost &&
			anland_device_is_connected(backend->device)) {
		return 0;
	}

	/*
	 * Keep an in-progress handshake across retries. anland_device_connect()
	 * returns EAGAIN until the consumer has deposited its screen info and
	 * buffer fds; dropping the session here restarts pickup every tick and
	 * the handshake never completes. Only retire a live session or one
	 * whose buffers/swapchain were already imported.
	 */
	if (!backend->session_lost || backend->output.buffer_count > 0 ||
			backend->output.base.swapchain != NULL) {
		drop_session(backend);
	}

	if (!anland_device_is_daemon_alive(backend->device) &&
			anland_de_backend_reopen(backend->de, backend->socket_path) != 0) {
		wlr_log(WLR_INFO, "anland: reconnect reopen failed errno=%d", errno);
		goto retry;
	}
	int reconnect_rc = anland_de_backend_reconnect(backend->de);
	if (reconnect_rc != 0) {
		if (anland_device_fb_count(backend->device) > 0) {
			wlr_log(WLR_INFO,
				"anland: reconnect pending rc=%d connected=%d fbcount=%d errno=%d",
				reconnect_rc, anland_device_is_connected(backend->device),
				anland_device_fb_count(backend->device), errno);
		}
		goto retry;
	}

	anland_device_output_t info;
	// Read the device directly. Dispatching here would consume the first
	// RENDER_TARGET_READY while session_lost is still true, and reconnect() has
	// already pumped any pending buffer-ready signal.
	int output_count = anland_device_get_outputs(backend->device, &info, 1);
	if (output_count != 1 ||
			!info.connected || info.width == 0 || info.height == 0 ||
			info.format == 0) {
		wlr_log(WLR_INFO,
			"anland: reconnect outputs unusable count=%d connected=%d %ux%u format=%u",
			output_count, info.connected, info.width, info.height, info.format);
		goto unusable;
	}
	backend->width = info.width;
	backend->height = info.height;
	backend->format = anland_hal_format_to_drm(info.format);
	if (backend->format == 0) {
		goto unusable;
	}
	backend->refresh_mhz = info.refresh_mhz;
	backend->primary_formats_ready = false;

	if (!begin_connected_session(backend)) {
		wlr_log(WLR_INFO, "anland: reconnect begin session failed");
		goto unusable;
	}
	wlr_log(WLR_INFO,
		"anland: reconnect established %ux%u format=0x%08x buffers=%u",
		backend->width, backend->height, backend->format,
		backend->output.buffer_count);
	return 0;

unusable:
	drop_session(backend);
retry:
	if (backend->reconnect_source != NULL) {
		wl_event_source_timer_update(backend->reconnect_source,
			ANLAND_RECONNECT_MS);
	}
	return 0;
}

static bool backend_start(struct wlr_backend *base) {
	struct anland_backend *backend = wl_container_of(base, backend, base);
	if (backend->reconnect_source == NULL) {
		backend->reconnect_source =
			wl_event_loop_add_timer(backend->loop, reconnect, backend);
	}
	if (backend->frame_timer == NULL) {
		backend->frame_timer =
			wl_event_loop_add_timer(backend->loop, frame_tick, backend);
	}
	if (backend->reconnect_source == NULL || backend->frame_timer == NULL) {
		return false;
	}
	if (!backend->input_initialized) {
		anland_input_init(backend);
	}
	if (!backend->input_announced) {
		anland_input_announce(backend);
	}
	if (backend->input_timer == NULL) {
		backend->input_timer =
			wl_event_loop_add_timer(backend->loop, anland_input_tick, backend);
	}
	if (backend->input_timer == NULL) {
		return false;
	}
	wl_event_source_timer_update(backend->input_timer, ANLAND_INPUT_POLL_MS);
	if (!backend->audio_started) {
		if (anland_audio_start() != 0) {
			wlr_log(WLR_ERROR, "anland: failed to start audio engine");
		} else {
			backend->audio_started = true;
			wlr_log(WLR_INFO, "anland: audio engine started");
		}
	}
	if (!backend->session_lost &&
			anland_device_is_connected(backend->device)) {
		if (!backend->announced && !begin_connected_session(backend)) {
			return false;
		}
	} else {
		reconnect(backend);
	}
	return true;
}

static void backend_destroy(struct wlr_backend *base) {
	struct anland_backend *backend = wl_container_of(base, backend, base);
	backend->destroying = true;
	if (backend->reconnect_source != NULL) {
		wl_event_source_remove(backend->reconnect_source);
		backend->reconnect_source = NULL;
	}
	if (backend->frame_timer != NULL) {
		wl_event_source_remove(backend->frame_timer);
		backend->frame_timer = NULL;
	}
	if (backend->input_timer != NULL) {
		wl_event_source_remove(backend->input_timer);
		backend->input_timer = NULL;
	}
	anland_input_finish(backend);
	remove_sources(backend);
	backend->session_lost = true;
	anland_audio_set_fd(-1);
	if (backend->audio_started) {
		anland_audio_stop();
		backend->audio_started = false;
	}
	anland_drop_buffers(backend);
	anland_de_backend_drop_session(backend->de);
	if (backend->output_initialized) {
		wlr_output_destroy(&backend->output.base);
		backend->output_initialized = false;
	}
	anland_de_backend_destroy(backend->de);
	backend->de = NULL;
	backend->device = NULL;
	if (backend->drm_fd >= 0) {
		close(backend->drm_fd);
	}
	wlr_drm_format_set_finish(&backend->primary_formats);
	wlr_backend_finish(base);
	free(backend->socket_path);
	free(backend);
}

static int backend_get_drm_fd(struct wlr_backend *base) {
	struct anland_backend *backend = wl_container_of(base, backend, base);
	return backend->drm_fd;
}

static const struct wlr_backend_impl backend_impl = {
	.start = backend_start,
	.destroy = backend_destroy,
	.get_drm_fd = backend_get_drm_fd,
};

// Keep standalone probes short. The desktop unit explicitly opts into a
// longer pickup window so a missing consumer doesn't exhaust StartLimitBurst.
static unsigned initial_connect_attempts(void) {
	const char *s = getenv("ANLAND_INITIAL_CONNECT_WAIT_MS");
	if (s == NULL || *s == '\0') {
		return 20;
	}
	char *end;
	errno = 0;
	long ms = strtol(s, &end, 10);
	if (errno != 0 || *end != '\0' || ms < 100 || ms > 600000) {
		wlr_log(WLR_ERROR, "anland: invalid ANLAND_INITIAL_CONNECT_WAIT_MS; using 2000");
		return 20;
	}
	return (unsigned)(ms + 99) / 100;
}

struct wlr_backend *wlr_anland_backend_create(struct wl_event_loop *loop,
		const char *socket_path) {
	struct anland_backend *backend = calloc(1, sizeof(*backend));
	if (backend == NULL) {
		return NULL;
	}
	backend->loop = loop;
	backend->drm_fd = -1;
	backend->socket_path = strdup(socket_path != NULL ? socket_path : "");
	if (backend->socket_path == NULL) {
		free(backend);
		return NULL;
	}

	const char *drm_path = getenv("ANLAND_DRM_DEVICE");
	if (drm_path == NULL || *drm_path == '\0') {
		drm_path = getenv("WLR_RENDER_DRM_DEVICE");
	}
	if (drm_path != NULL && *drm_path != '\0') {
		backend->drm_fd = open(drm_path, O_RDWR | O_CLOEXEC);
		if (backend->drm_fd < 0) {
			wlr_log_errno(WLR_ERROR, "anland: cannot open DRM device %s",
				drm_path);
			goto fail;
		}
	}

	const anland_de_backend_config_t config = {
		.present = {
			.endpoint = socket_path,
			.defer_connector = true,
		},
		.name = "umbriel",
	};
	backend->de = anland_de_backend_create(&config);
	if (backend->de == NULL) {
		wlr_log_errno(WLR_ERROR,
			"anland: shared device handshake failed at %s",
			backend->socket_path);
		goto fail;
	}
	backend->device = anland_de_backend_device(backend->de);
	bool connected = false;
	unsigned attempts = initial_connect_attempts();
	for (unsigned attempt = 0; attempt < attempts; attempt++) {
		if (anland_de_backend_reconnect(backend->de) == 0) {
			connected = true;
			break;
		}
		if (!anland_device_is_daemon_alive(backend->device)) {
			wlr_log(WLR_ERROR, "anland: daemon lost during initial connection");
			break;
		}
		if (attempt == 0) {
			wlr_log(WLR_INFO, "anland: waiting for consumer (up to %u attempts)", attempts);
		}
		usleep(100 * 1000);
	}
	if (!connected) {
		wlr_log(WLR_ERROR, "anland: initial connect failed at %s",
			backend->socket_path);
		goto fail;
	}

	anland_device_output_t info = {0};
	bool have_output = false;
	for (int attempt = 0; attempt < 20; attempt++) {
		if (anland_device_get_outputs(backend->device, &info, 1) == 1 &&
				info.width != 0 && info.height != 0 && info.format != 0) {
			have_output = true;
			break;
		}
		if (anland_de_backend_pump(backend->de, 100) < 0 &&
				!anland_device_is_connected(backend->device)) {
			break;
		}
	}
	if (!have_output) {
		wlr_log(WLR_ERROR, "anland: no usable output description at %s",
			backend->socket_path);
		goto fail;
	}
	backend->width = info.width;
	backend->height = info.height;
	backend->format = anland_hal_format_to_drm(info.format);
	backend->refresh_mhz = info.refresh_mhz;
	wlr_log(WLR_INFO,
		"anland: native output %ux%u refresh_mhz=%u hal_format=%u drm_format=0x%08x",
		backend->width, backend->height, backend->refresh_mhz,
		info.format, (unsigned)backend->format);

	const anland_layer_desc_t layer = {
		.kind = ANLAND_LAYER_NORMAL,
		.name = "Umbriel desktop",
		.opacity = 1,
		.visible = true,
	};
	if (anland_de_backend_add_window_desc(backend->de, 1, &layer,
			&backend->output_layer) != 0) {
		goto fail;
	}

	wlr_backend_init(&backend->base, &backend_impl);
	backend->base.buffer_caps = WLR_BUFFER_CAP_DMABUF;

	struct wlr_output_state state;
	wlr_output_state_init(&state);
	if (backend->width != 0 && backend->height != 0) {
		wlr_output_state_set_custom_mode(&state, backend->width,
			backend->height, backend->refresh_mhz);
	}
	if (backend->format != 0) {
		wlr_output_state_set_render_format(&state, backend->format);
	}
	backend->output.backend = backend;
	wlr_output_init(&backend->output.base, &backend->base,
		&anland_output_impl, loop, &state);
	backend->output_initialized = true;
	wlr_output_state_finish(&state);

	wlr_output_set_name(&backend->output.base, "ANLAND-1");
	wlr_output_set_description(&backend->output.base,
		"Anland native output");

	backend->reconnect_source =
		wl_event_loop_add_timer(loop, reconnect, backend);
	backend->frame_timer =
		wl_event_loop_add_timer(loop, frame_tick, backend);
	if (backend->reconnect_source == NULL || backend->frame_timer == NULL) {
		goto fail_initialized;
	}
	// Connected and output created synchronously; backend_start() attaches
	// event sources and announces the output.
	backend->session_lost = false;
	return &backend->base;

fail_initialized:
	backend->destroying = true;
	if (backend->reconnect_source != NULL) {
		wl_event_source_remove(backend->reconnect_source);
		backend->reconnect_source = NULL;
	}
	if (backend->frame_timer != NULL) {
		wl_event_source_remove(backend->frame_timer);
		backend->frame_timer = NULL;
	}
	wlr_output_destroy(&backend->output.base);
	backend->output_initialized = false;
fail:
	if (backend->de != NULL) {
		anland_de_backend_destroy(backend->de);
	}
	if (backend->drm_fd >= 0) {
		close(backend->drm_fd);
	}
	free(backend->socket_path);
	free(backend);
	return NULL;
}

bool wlr_anland_backend_is_anland(struct wlr_backend *backend) {
	return backend != NULL && backend->impl == &backend_impl;
}

void wlr_anland_backend_set_text_callback(struct wlr_backend *backend,
		wlr_anland_text_callback_t callback, void *data) {
	if (!wlr_anland_backend_is_anland(backend)) {
		return;
	}
	struct anland_backend *anland = wl_container_of(backend, anland, base);
	anland->text_callback = callback;
	anland->text_callback_data = data;
}

int wlr_anland_backend_send_clipboard(struct wlr_backend *backend,
		const char *text, uint32_t size) {
	if (!wlr_anland_backend_is_anland(backend) || text == NULL ||
			size == 0 || size > ANLAND_DEVICE_MAX_PAYLOAD_SIZE) {
		return -1;
	}
	struct anland_backend *anland = wl_container_of(backend, anland, base);
	if (anland->destroying || anland->session_lost || anland->device == NULL) {
		return -1;
	}
	return anland_device_set_clipboard(anland->device, text, size) == 0 ? 0 : -1;
}
