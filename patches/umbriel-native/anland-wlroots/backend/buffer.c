#include "internal.h"

static void buffer_destroy(struct wlr_buffer *base) {
	struct anland_buffer *buffer = wl_container_of(base, buffer, base);
	if (buffer->attrs.fd[0] >= 0) {
		close(buffer->attrs.fd[0]);
	}
	// Announce destruction so observers drop per-buffer state. In particular,
	// the scene damage ring keys its records by wlr_buffer pointer. Without
	// this notification old records survive; a later reconnect can reuse the
	// same allocation address and inherit stale partial damage, leaving static
	// layers (the Noctalia wallpaper) black on freshly imported Anland buffers.
	wlr_buffer_finish(base);
	free(buffer);
}

static bool buffer_get_dmabuf(struct wlr_buffer *base,
		struct wlr_dmabuf_attributes *attrs) {
	struct anland_buffer *buffer = wl_container_of(base, buffer, base);
	*attrs = buffer->attrs;
	return true;
}

static const struct wlr_buffer_impl buffer_impl = {
	.destroy = buffer_destroy,
	.get_dmabuf = buffer_get_dmabuf,
};

size_t anland_select_slot(void *data) {
	struct anland_backend *backend = data;
	struct anland_output *output = &backend->output;
	anland_de_target_t target;
	if (anland_de_backend_get_writable_target(backend->de, &target) != 0) {
		anland_de_target_t diag = {0};
		int diag_rc = anland_de_backend_get_target(backend->de, &diag);
		wlr_log(WLR_ERROR,
			"anland: swapchain slot unavailable: no writable target (generation=%llu buffers=%u get_target_rc=%d diag_gen=%llu diag_idx=%u diag_count=%u current=%d fbcount=%d)",
			(unsigned long long)output->generation, output->buffer_count,
			diag_rc, (unsigned long long)diag.generation, diag.index, diag.count,
			anland_device_current_fb_raw(backend->device),
			anland_device_fb_count(backend->device));
		// With no framebuffers left the consumer has torn down its session
		// (for example while another Android app is in front). Stop the
		// render/swapchain retry loop and let reconnect() drop the stale
		// buffers and re-handshake instead of spinning on this slot error.
		if (!backend->session_lost &&
				anland_device_fb_count(backend->device) == 0) {
			anland_mark_session_lost(backend);
		}
		return SIZE_MAX;
	}
	if (target.generation != output->generation ||
			target.count != output->buffer_count ||
			target.index >= output->buffer_count) {
		wlr_log(WLR_ERROR,
			"anland: swapchain target mismatch (gen %llu/%llu count %u/%u index %u)",
			(unsigned long long)target.generation,
			(unsigned long long)output->generation,
			target.count, output->buffer_count, target.index);
		return SIZE_MAX;
	}
	struct anland_buffer *buffer = output->buffers[target.index];
	if (buffer == NULL || buffer->submitted) {
		wlr_log(WLR_ERROR,
			"anland: swapchain target %u unavailable (buffer=%p submitted=%d)",
			target.index, (void *)buffer,
			buffer != NULL ? buffer->submitted : -1);
		return SIZE_MAX;
	}
	return target.index;
}

void anland_drop_buffers(struct anland_backend *backend) {
	struct anland_output *output = &backend->output;
	// The swapchain holds producer references to the old Anland target buffers.
	// A reconnect with the same size/format would otherwise reuse these stale
	// buffers because wlr_output_configure_primary_swapchain() only compares
	// dimensions and format.
	if (output->base.swapchain != NULL) {
		wlr_swapchain_destroy(output->base.swapchain);
		output->base.swapchain = NULL;
	}
	for (uint32_t i = 0; i < output->buffer_count; i++) {
		struct anland_buffer *buffer = output->buffers[i];
		if (buffer != NULL) {
			if (buffer->submitted) {
				buffer->submitted = false;
				wlr_buffer_unlock(&buffer->base);
			}
			wlr_buffer_drop(&buffer->base);
		}
	}
	memset(output->buffers, 0, sizeof(output->buffers));
	output->buffer_count = 0;
	output->generation = 0;
}

bool anland_import_buffers(struct anland_backend *backend) {
	struct anland_output *output = &backend->output;
	anland_de_target_t target;
	if (anland_de_backend_get_writable_target(backend->de, &target) != 0 ||
			target.count == 0 || target.count > ANLAND_DEVICE_MAX_BUFS ||
			target.count > WLR_SWAPCHAIN_CAP) {
		return false;
	}

	const uint32_t count = target.count;
	struct wlr_drm_format_set formats = {0};
	uint32_t format_code = 0;
	bool ok = false;

	for (uint32_t i = 0; i < count; i++) {
		anland_device_fb_t fb = {.fd = -1};
		if (anland_device_get_drm_fb(backend->device, (int)i, &fb) < 0) {
			goto out;
		}
		// The Anland consumer is SDR 8-bit in the current product profile.
		// 10-bit/PQ needs an output color transform this prototype lacks.
		if (fb.format == DRM_FORMAT_ABGR2101010) {
			wlr_log(WLR_ERROR, "anland: rejecting HDR10 consumer; select 8-bit SDR");
			close(fb.fd);
			goto out;
		}
		if (i == 0) {
			format_code = fb.format;
			backend->format = fb.format;
			backend->modifier = fb.modifier;
		}
		if (fb.width != backend->width || fb.height != backend->height ||
				fb.stride == 0 || fb.format != format_code ||
				fb.modifier != backend->modifier) {
			close(fb.fd);
			goto out;
		}
		struct anland_buffer *buffer = calloc(1, sizeof(*buffer));
		if (buffer == NULL) {
			close(fb.fd);
			goto out;
		}
		buffer->attrs = (struct wlr_dmabuf_attributes){
			.width = fb.width,
			.height = fb.height,
			.format = fb.format,
			.modifier = fb.modifier,
			.n_planes = 1,
			.offset = {fb.offset},
			.stride = {fb.stride},
			.fd = {fb.fd},
		};
		wlr_buffer_init(&buffer->base, &buffer_impl, fb.width, fb.height);
		output->buffers[i] = buffer;
		if (!wlr_drm_format_set_add(&formats, fb.format, fb.modifier)) {
			goto out;
		}
	}

	{
		const struct wlr_drm_format *format =
			wlr_drm_format_set_get(&formats, format_code);
		if (format == NULL) {
			goto out;
		}
	}

	output->buffer_count = count;
	output->generation = target.generation;
	backend->primary_formats_ready = false;
	ok = true;
	wlr_log(WLR_INFO,
		"anland: imported %u buffers drm_format=0x%08x modifier=0x%llx",
		count, backend->format, (unsigned long long)backend->modifier);

out:
	wlr_drm_format_set_finish(&formats);
	if (!ok) {
		for (uint32_t i = 0; i < count; i++) {
			struct anland_buffer *buffer = output->buffers[i];
			if (buffer != NULL) {
				output->buffers[i] = NULL;
				wlr_buffer_drop(&buffer->base);
			}
		}
		output->buffer_count = 0;
	}
	return ok;
}
