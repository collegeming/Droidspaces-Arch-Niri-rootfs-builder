#include "internal.h"

void anland_send_frame_result(struct anland_output *output, uint32_t seq,
		bool presented) {
	struct wlr_output_event_present event = {
		.commit_seq = seq,
		.presented = presented,
	};
	if (presented) {
		clock_gettime(CLOCK_MONOTONIC, &event.when);
	}
	wlr_output_send_present(&output->base, &event);
}

static bool release_native_buffer(struct anland_backend *backend,
		uint64_t id, int fence) {
	struct anland_output *output = &backend->output;
	struct anland_buffer *buffer = id && id <= output->buffer_count
		? output->buffers[id - 1] : NULL;
	bool ok = true;
	if (fence >= 0) {
		if (buffer != NULL && buffer->submitted && !backend->session_lost) {
			struct dma_buf_import_sync_file sync = {
				.flags = DMA_BUF_SYNC_WRITE,
				.fd = fence,
			};
			ok = ioctl(buffer->attrs.fd[0], DMA_BUF_IOCTL_IMPORT_SYNC_FILE,
				&sync) == 0;
		}
		close(fence);
	}
	if (ok && buffer != NULL && buffer->submitted) {
		buffer->submitted = false;
		wlr_buffer_unlock(&buffer->base);
	}
	return ok;
}

void anland_dispatch_scene(struct anland_backend *backend) {
	struct anland_output *output = &backend->output;
	bool frame = false, failed_release = false, target_ready = false;
	uint64_t ready_generation = 0;
	uint32_t ready_count = 0, ready_index = 0;
	anland_scene_event_t events[32];
	size_t count;
	do {
		count = 0;
		if (anland_de_backend_dispatch(backend->de, events,
				sizeof(events) / sizeof(events[0]), &count) != 0) {
			break;
		}
		for (size_t i = 0; i < count; i++) {
			anland_scene_event_t *event = &events[i];
			switch (event->type) {
			case ANLAND_SCENE_EVENT_PRESENTED:
			case ANLAND_SCENE_EVENT_COMMIT_DROPPED:
				if (event->commit_id == output->active_commit &&
						output->active_commit != 0) {
					uint32_t seq = output->active_seq;
					output->active_commit = 0;
					anland_send_frame_result(output, seq,
						event->type == ANLAND_SCENE_EVENT_PRESENTED);
				}
				break;
			case ANLAND_SCENE_EVENT_BUFFER_RELEASED:
				failed_release |= !release_native_buffer(backend,
					event->u.released.buffer_id,
					event->u.released.release_fence_fd);
				break;
			case ANLAND_SCENE_EVENT_RENDER_TARGET_READY:
				target_ready = true;
				ready_generation = event->u.target_ready.generation;
				ready_count = event->u.target_ready.count;
				ready_index = event->u.target_ready.index;
				break;
			case ANLAND_SCENE_EVENT_OUTPUT_CHANGED:
				// Size changes require a new buffer import; handled by
				// reconnect on the next consumer session.
				break;
			}
		}
	} while (count != 0);

	if (failed_release && !backend->session_lost) {
		// A failed release-fence import means the buffer is still in use;
		// dropping the session is the only safe forward.
		anland_drop_buffers(backend);
		anland_mark_session_lost(backend);
		return;
	}
	if (target_ready && !backend->session_lost) {
		if (output->buffer_count == 0 ||
				output->generation != ready_generation) {
			anland_drop_buffers(backend);
			if (!anland_import_buffers(backend)) {
				anland_drop_buffers(backend);
				anland_mark_session_lost(backend);
				return;
			}
		}
		if (ready_generation == output->generation &&
				ready_count == output->buffer_count &&
				ready_index < output->buffer_count) {
			frame = true;
		}
		wlr_log(WLR_INFO,
			"anland: after import: connected=%d fbcount=%d buffer_count=%u",
			anland_device_is_connected(backend->device),
			anland_device_fb_count(backend->device), output->buffer_count);
	}
	if (frame && !backend->session_lost) {
		anland_arm_frame(backend);
	}
}

int anland_handle_scene(int fd, uint32_t mask, void *data) {
	(void)fd;
	struct anland_backend *backend = data;
	if (backend->destroying || backend->session_lost) {
		return 0;
	}
	if (mask & (WL_EVENT_ERROR | WL_EVENT_HANGUP)) {
		anland_mark_session_lost(backend);
		return 0;
	}
	anland_dispatch_scene(backend);
	anland_announce_if_ready(backend);
	return 0;
}

int anland_handle_ready(int fd, uint32_t mask, void *data) {
	(void)fd;
	struct anland_backend *backend = data;
	if (backend->destroying || backend->session_lost) {
		return 0;
	}
	if (mask & (WL_EVENT_ERROR | WL_EVENT_HANGUP)) {
		anland_mark_session_lost(backend);
		return 0;
	}
	int rc = anland_de_backend_pump(backend->de, 0);
	anland_dispatch_scene(backend);
	anland_announce_if_ready(backend);
	if (!anland_device_is_connected(backend->device)) {
		anland_mark_session_lost(backend);
	} else if (rc != 0 && backend->pump_timer != NULL) {
		wl_event_source_timer_update(backend->pump_timer, 1);
	}
	return 0;
}

static bool is_own_buffer(struct anland_output *output,
		struct wlr_buffer *buffer) {
	for (uint32_t i = 0; i < output->buffer_count; i++) {
		if (output->buffers[i] != NULL && &output->buffers[i]->base == buffer) {
			return true;
		}
	}
	return false;
}

static const uint32_t output_states = WLR_OUTPUT_STATE_BACKEND_OPTIONAL |
	WLR_OUTPUT_STATE_BUFFER | WLR_OUTPUT_STATE_ENABLED |
	WLR_OUTPUT_STATE_MODE | WLR_OUTPUT_STATE_SCALE |
	WLR_OUTPUT_STATE_TRANSFORM | WLR_OUTPUT_STATE_ADAPTIVE_SYNC_ENABLED |
	WLR_OUTPUT_STATE_RENDER_FORMAT | WLR_OUTPUT_STATE_COLOR_TRANSFORM;

static bool output_test(struct wlr_output *base,
		const struct wlr_output_state *state) {
	struct anland_output *output = wl_container_of(base, output, base);
	struct anland_backend *backend = output->backend;
	if (state->committed & ~output_states) {
		wlr_log(WLR_ERROR,
			"anland: test rejected unsupported state bits 0x%x (committed=0x%x)",
			state->committed & ~output_states, state->committed);
		return false;
	}
	if ((state->committed & WLR_OUTPUT_STATE_MODE) &&
			(state->mode_type != WLR_OUTPUT_STATE_MODE_CUSTOM ||
			state->custom_mode.width != (int32_t)backend->width ||
			state->custom_mode.height != (int32_t)backend->height ||
			state->custom_mode.refresh != (int32_t)backend->refresh_mhz)) {
		wlr_log(WLR_ERROR, "anland: test rejected mode");
		return false;
	}
	// Umbriel always stages an SDR render format; only the imported Anland
	// fourcc is renderable, so reject any other requested format instead of
	// silently rendering into a mismatched buffer.
	if ((state->committed & WLR_OUTPUT_STATE_RENDER_FORMAT) &&
			state->render_format != backend->format) {
		wlr_log(WLR_ERROR,
			"anland: test rejected render_format 0x%08x (backend 0x%08x)",
			state->render_format, backend->format);
		return false;
	}
	if ((state->committed & WLR_OUTPUT_STATE_COLOR_TRANSFORM) &&
			state->color_transform != NULL) {
		wlr_log(WLR_ERROR, "anland: test rejected non-NULL color transform");
		return false;
	}
	if ((state->committed & WLR_OUTPUT_STATE_ADAPTIVE_SYNC_ENABLED) &&
			state->adaptive_sync_enabled) {
		wlr_log(WLR_ERROR, "anland: test rejected adaptive sync enabled");
		return false;
	}
	if ((state->committed & WLR_OUTPUT_STATE_TRANSFORM) &&
			state->transform != WL_OUTPUT_TRANSFORM_NORMAL) {
		wlr_log(WLR_ERROR, "anland: test rejected non-normal transform");
		return false;
	}
	if ((state->committed & WLR_OUTPUT_STATE_SCALE) && state->scale <= 0.0f) {
		wlr_log(WLR_ERROR, "anland: test rejected non-positive scale");
		return false;
	}
	if (state->committed & WLR_OUTPUT_STATE_BUFFER) {
		if (state->buffer == NULL || !is_own_buffer(output, state->buffer)) {
			wlr_log(WLR_ERROR,
				"anland: test rejected foreign buffer %p (own buffers=%u)",
				(void *)state->buffer, output->buffer_count);
			return false;
		}
	}
	return true;
}

static bool output_commit(struct wlr_output *base,
		const struct wlr_output_state *state) {
	struct anland_output *output = wl_container_of(base, output, base);
	if (!output_test(base, state)) {
		return false;
	}
	if (!(state->committed & WLR_OUTPUT_STATE_BUFFER)) {
		return true;
	}

	struct anland_backend *backend = output->backend;
	anland_de_target_t target;
	if (anland_de_backend_get_writable_target(backend->de, &target) != 0 ||
			target.generation != output->generation ||
			target.count != output->buffer_count ||
			target.index >= output->buffer_count ||
			output->active_commit != 0) {
		return false;
	}
	struct anland_buffer *buffer = output->buffers[target.index];
	if (buffer == NULL || buffer->submitted ||
			state->buffer != &buffer->base) {
		return false;
	}

	struct dma_buf_export_sync_file sync = {
		.flags = DMA_BUF_SYNC_WRITE,
		.fd = -1,
	};
	if (ioctl(buffer->attrs.fd[0], DMA_BUF_IOCTL_EXPORT_SYNC_FILE, &sync) < 0) {
		if (errno != ENOTTY && errno != EINVAL && errno != ENOSYS &&
				errno != EOPNOTSUPP) {
			anland_mark_session_lost(backend);
			return false;
		}
		sync.fd = -1;
	}

	anland_layer_state_t layer = {
		.layer_id = backend->output_layer,
		.buffer_id = (uint64_t)target.index + 1,
		.destination = {0, 0, backend->width, backend->height},
		.opacity = 1.0f,
		.visible = true,
		.acquire_fence_fd = sync.fd,
	};
	uint64_t commit = 0;
	int rc = anland_de_backend_commit(backend->de, &layer, 1, &commit);
	if (sync.fd >= 0) {
		close(sync.fd);
	}
	if (rc != 0) {
		return false;
	}

	output->active_commit = commit;
	output->active_seq = base->commit_seq + 1;
	buffer->submitted = true;
	wlr_buffer_lock(&buffer->base);
	if (anland_de_backend_present(backend->de) != 0) {
		output->active_commit = 0;
		anland_mark_session_lost(backend);
		return false;
	}
	return true;
}

static void output_destroy(struct wlr_output *base) {
	struct anland_output *output = wl_container_of(base, output, base);
	struct anland_backend *backend = output->backend;
	output->active_commit = 0;
	anland_drop_buffers(backend);
	wlr_output_finish(base);
}

static const struct wlr_drm_format_set *output_get_primary_formats(
		struct wlr_output *base, uint32_t buffer_caps) {
	struct anland_output *output = wl_container_of(base, output, base);
	struct anland_backend *backend = output->backend;
	(void)buffer_caps;
	if (backend->format == 0) {
		return NULL;
	}
	if (!backend->primary_formats_ready) {
		wlr_drm_format_set_finish(&backend->primary_formats);
		memset(&backend->primary_formats, 0,
			sizeof(backend->primary_formats));
		if (!wlr_drm_format_set_add(&backend->primary_formats,
				backend->format, backend->modifier)) {
			return NULL;
		}
		backend->primary_formats_ready = true;
	}
	return &backend->primary_formats;
}

static struct wlr_swapchain *output_create_external_swapchain(
		struct wlr_output *base, int width, int height,
		const struct wlr_drm_format *format) {
	struct anland_output *output = wl_container_of(base, output, base);
	struct anland_backend *backend = output->backend;
	if (output->buffer_count == 0 ||
			width != (int)backend->width || height != (int)backend->height ||
			format->format != backend->format) {
		return NULL;
	}

	struct wlr_buffer *buffers[ANLAND_DEVICE_MAX_BUFS];
	for (uint32_t i = 0; i < output->buffer_count; i++) {
		buffers[i] = &output->buffers[i]->base;
	}
	return wlr_swapchain_create_external(width, height, format, buffers,
		output->buffer_count, anland_select_slot, backend);
}

const struct wlr_output_impl anland_output_impl = {
	.destroy = output_destroy,
	.test = output_test,
	.commit = output_commit,
	.get_primary_formats = output_get_primary_formats,
	.create_external_swapchain = output_create_external_swapchain,
};
