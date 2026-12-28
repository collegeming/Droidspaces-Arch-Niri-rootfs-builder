#ifndef WLR_ANLAND_INTERNAL_H
#define WLR_ANLAND_INTERNAL_H

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <anland_de_backend.h>
#include <anland_device.h>
#include <anland_scene.h>

#include <drm_fourcc.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>
#include <wayland-server-core.h>
#include <wlr/backend/interface.h>
#include <wlr/backend/anland.h>
#include <wlr/interfaces/wlr_buffer.h>
#include <wlr/interfaces/wlr_output.h>
#include <wlr/render/drm_format_set.h>
#include <wlr/render/swapchain.h>
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_pointer.h>
#include <wlr/types/wlr_touch.h>
#include <wlr/util/log.h>

#define ANLAND_RECONNECT_MS 200
#define ANLAND_INPUT_POLL_MS 5

struct anland_backend;

struct anland_buffer {
	struct wlr_buffer base;
	struct wlr_dmabuf_attributes attrs;
	// True while a commit using this buffer has not been released by the
	// consumer. wlr_buffer_lock is held for exactly this interval.
	bool submitted;
};

struct anland_output {
	struct wlr_output base;
	struct anland_backend *backend;
	struct anland_buffer *buffers[ANLAND_DEVICE_MAX_BUFS];
	uint32_t buffer_count;
	uint64_t generation;
	uint64_t active_commit;
	uint32_t active_seq;
};

struct anland_backend {
	struct wlr_backend base;
	struct wl_event_loop *loop;
	char *socket_path;
	anland_de_backend *de; // owned
	anland_device *device; // borrowed from de
	uint64_t output_layer;
	int drm_fd;

	struct anland_output output;
	bool output_initialized;
	bool announced;
	bool session_lost;
	bool destroying;
	bool audio_started;

	uint32_t width, height;
	uint32_t format;
	uint32_t refresh_mhz;
	uint64_t modifier;

	struct wl_event_source *reconnect_source;
	struct wl_event_source *frame_timer;
	struct wl_event_source *pump_timer;
	struct wl_event_source *ready_source;
	struct wl_event_source *scene_source;
	struct wl_event_source *input_timer;

	struct wlr_keyboard keyboard;
	struct wlr_pointer pointer;
	struct wlr_touch touch;
	bool input_initialized;
	bool input_announced;

	wlr_anland_text_callback_t text_callback;
	void *text_callback_data;

	struct wlr_drm_format_set primary_formats;
	bool primary_formats_ready;
};

bool anland_import_buffers(struct anland_backend *backend);
void anland_drop_buffers(struct anland_backend *backend);
size_t anland_select_slot(void *data);

extern const struct wlr_output_impl anland_output_impl;

void anland_dispatch_scene(struct anland_backend *backend);
void anland_arm_frame(struct anland_backend *backend);
void anland_mark_session_lost(struct anland_backend *backend);
void anland_announce_if_ready(struct anland_backend *backend);
int anland_handle_scene(int fd, uint32_t mask, void *data);
int anland_handle_ready(int fd, uint32_t mask, void *data);
void anland_input_init(struct anland_backend *backend);
void anland_input_announce(struct anland_backend *backend);
void anland_input_finish(struct anland_backend *backend);
int anland_input_tick(void *data);

void anland_send_frame_result(struct anland_output *output, uint32_t seq,
	bool presented);

#endif
