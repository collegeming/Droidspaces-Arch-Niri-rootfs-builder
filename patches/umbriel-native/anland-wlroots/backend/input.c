#include "internal.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <wlr/interfaces/wlr_keyboard.h>
#include <wlr/interfaces/wlr_pointer.h>
#include <wlr/interfaces/wlr_touch.h>

static const struct wlr_keyboard_impl anland_keyboard_impl = {
	.name = "anland-keyboard",
};

static const struct wlr_pointer_impl anland_pointer_impl = {
	.name = "anland-pointer",
};

static const struct wlr_touch_impl anland_touch_impl = {
	.name = "anland-touch",
};

static uint32_t input_now_msec(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint32_t)(ts.tv_sec * 1000ull + (unsigned long long)ts.tv_nsec / 1000000ull);
}

static double normalized_coordinate(double value, uint32_t extent) {
	if (extent == 0) {
		return 0.0;
	}
	double normalized = value / (double)extent;
	if (normalized < 0.0) {
		return 0.0;
	}
	if (normalized > 1.0) {
		return 1.0;
	}
	return normalized;
}

void anland_input_init(struct anland_backend *backend) {
	wlr_keyboard_init(&backend->keyboard, &anland_keyboard_impl, "anland-keyboard");
	wlr_pointer_init(&backend->pointer, &anland_pointer_impl, "anland-pointer");
	wlr_touch_init(&backend->touch, &anland_touch_impl, "anland-touch");
	backend->input_initialized = true;
}

void anland_input_announce(struct anland_backend *backend) {
	if (!backend->input_initialized || backend->input_announced) {
		return;
	}
	wlr_log(WLR_INFO, "anland: announcing keyboard, pointer and touch input devices");
	wl_signal_emit_mutable(&backend->base.events.new_input, &backend->keyboard.base);
	wl_signal_emit_mutable(&backend->base.events.new_input, &backend->pointer.base);
	wl_signal_emit_mutable(&backend->base.events.new_input, &backend->touch.base);
	backend->input_announced = true;
}

void anland_input_finish(struct anland_backend *backend) {
	if (!backend->input_initialized) {
		return;
	}
	backend->input_initialized = false;
	backend->input_announced = false;
	wlr_touch_finish(&backend->touch);
	wlr_pointer_finish(&backend->pointer);
	wlr_keyboard_finish(&backend->keyboard);
}

static void handle_key(struct anland_backend *backend,
		const anland_device_input_t *event) {
	if (event->key.action != ANLAND_DEVICE_ACTION_DOWN &&
			event->key.action != ANLAND_DEVICE_ACTION_UP) {
		return;
	}
	if (event->key.keycode < 0) {
		return;
	}
	struct wlr_keyboard_key_event key = {
		.time_msec = input_now_msec(),
		.keycode = (uint32_t)event->key.keycode,
		.update_state = true,
		.state = event->key.action == ANLAND_DEVICE_ACTION_DOWN
			? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED,
	};
	wlr_keyboard_notify_key(&backend->keyboard, &key);
}

static void handle_pointer_motion(struct anland_backend *backend,
		const anland_device_input_t *event) {
	static bool logged_motion;
	if (!logged_motion && (event->pointer_motion.dx != 0.0 ||
			event->pointer_motion.dy != 0.0)) {
		wlr_log(WLR_INFO, "anland: first pointer motion dx=%.2f dy=%.2f",
			event->pointer_motion.dx, event->pointer_motion.dy);
		logged_motion = true;
	}
	struct wlr_pointer_motion_event motion = {
		.pointer = &backend->pointer,
		.time_msec = input_now_msec(),
		.delta_x = event->pointer_motion.dx,
		.delta_y = event->pointer_motion.dy,
		.unaccel_dx = event->pointer_motion.dx,
		.unaccel_dy = event->pointer_motion.dy,
	};
	wl_signal_emit_mutable(&backend->pointer.events.motion, &motion);
	wl_signal_emit_mutable(&backend->pointer.events.frame, &backend->pointer);
}

static void handle_pointer_button(struct anland_backend *backend,
		const anland_device_input_t *event) {
	wlr_log(WLR_INFO, "anland: pointer button=%u pressed=%d",
		event->pointer_button.button, event->pointer_button.pressed);
	struct wlr_pointer_button_event button = {
		.pointer = &backend->pointer,
		.time_msec = input_now_msec(),
		.button = event->pointer_button.button,
		.state = event->pointer_button.pressed
			? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED,
	};
	wlr_pointer_notify_button(&backend->pointer, &button);
	wl_signal_emit_mutable(&backend->pointer.events.frame, &backend->pointer);
}

static void handle_pointer_axis(struct anland_backend *backend,
		const anland_device_input_t *event) {
	wlr_log(WLR_INFO, "anland: pointer axis=%u value=%.2f discrete=%.2f",
		event->pointer_axis.axis, event->pointer_axis.value,
		event->pointer_axis.discrete);
	struct wlr_pointer_axis_event axis = {
		.pointer = &backend->pointer,
		.time_msec = input_now_msec(),
		.source = WL_POINTER_AXIS_SOURCE_FINGER,
		.orientation = event->pointer_axis.axis == 0
			? WL_POINTER_AXIS_VERTICAL_SCROLL : WL_POINTER_AXIS_HORIZONTAL_SCROLL,
		.relative_direction = WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL,
		.delta = event->pointer_axis.value,
		.delta_discrete = event->pointer_axis.discrete,
	};
	wl_signal_emit_mutable(&backend->pointer.events.axis, &axis);
	wl_signal_emit_mutable(&backend->pointer.events.frame, &backend->pointer);
}

static void handle_touch(struct anland_backend *backend,
		const anland_device_input_t *event) {
	uint32_t time_msec = input_now_msec();
	int32_t touch_id = event->touch.pointer_id;
	double x = normalized_coordinate(event->touch.x, backend->width);
	double y = normalized_coordinate(event->touch.y, backend->height);
	wlr_log(WLR_INFO,
		"anland: touch action=%d id=%d raw=(%.1f,%.1f) norm=(%.4f,%.4f)",
		event->touch.action, touch_id, (double)event->touch.x,
		(double)event->touch.y, x, y);

	switch (event->touch.action) {
	case ANLAND_DEVICE_ACTION_DOWN: {
		struct wlr_touch_down_event down = {
			.touch = &backend->touch,
			.time_msec = time_msec,
			.touch_id = touch_id,
			.x = x,
			.y = y,
		};
		wl_signal_emit_mutable(&backend->touch.events.down, &down);
		break;
	}
	case ANLAND_DEVICE_ACTION_UP: {
		struct wlr_touch_up_event up = {
			.touch = &backend->touch,
			.time_msec = time_msec,
			.touch_id = touch_id,
		};
		wl_signal_emit_mutable(&backend->touch.events.up, &up);
		break;
	}
	case ANLAND_DEVICE_ACTION_MOVE: {
		struct wlr_touch_motion_event motion = {
			.touch = &backend->touch,
			.time_msec = time_msec,
			.touch_id = touch_id,
			.x = x,
			.y = y,
		};
		wl_signal_emit_mutable(&backend->touch.events.motion, &motion);
		break;
	}
	default:
		return;
	}
	wl_signal_emit_mutable(&backend->touch.events.frame, NULL);
}

static bool consume_payload(struct anland_backend *backend,
		enum wlr_anland_text_event_type type, uint32_t size) {
	if (size > ANLAND_DEVICE_MAX_PAYLOAD_SIZE) {
		return false;
	}
	if (size == 0) {
		return true;
	}
	void *payload = malloc(size);
	if (payload == NULL) {
		return false;
	}
	int rc = anland_device_read_input(backend->device, payload, size, 100);
	if (rc == 1 && backend->text_callback != NULL) {
		backend->text_callback(backend->text_callback_data, type,
			(const char *)payload, size);
	}
	free(payload);
	return rc == 1;
}

static bool consume_resource_fds(struct anland_backend *backend) {
	int fds[16];
	int fd_count = 0;
	int rc = anland_device_read_fds(backend->device, fds,
		(int)(sizeof(fds) / sizeof(fds[0])), &fd_count, 100);
	if (rc != 1) {
		return rc == 0;
	}
	for (int i = 0; i < fd_count; i++) {
		if (fds[i] >= 0) {
			close(fds[i]);
		}
	}
	return true;
}

static bool handle_input_event(struct anland_backend *backend,
		const anland_device_input_t *event) {
	switch (event->type) {
	case ANLAND_DEVICE_IN_KEY:
		handle_key(backend, event);
		break;
	case ANLAND_DEVICE_IN_PTR_MOTION:
		handle_pointer_motion(backend, event);
		break;
	case ANLAND_DEVICE_IN_PTR_BUTTON:
		handle_pointer_button(backend, event);
		break;
	case ANLAND_DEVICE_IN_PTR_AXIS:
		handle_pointer_axis(backend, event);
		break;
	case ANLAND_DEVICE_IN_TOUCH:
		handle_touch(backend, event);
		break;
	case ANLAND_DEVICE_IN_TOUCH_FRAME:
		wl_signal_emit_mutable(&backend->touch.events.frame, NULL);
		break;
	case ANLAND_DEVICE_IN_CLIPBOARD:
		if (!consume_payload(backend, WLR_ANLAND_TEXT_CLIPBOARD,
				event->clipboard.size)) {
			wlr_log(WLR_ERROR, "anland: failed to drain clipboard payload");
			return false;
		}
		break;
	case ANLAND_DEVICE_IN_TEXT_INPUT:
		if (!consume_payload(backend, WLR_ANLAND_TEXT_INPUT,
				event->text_input.size)) {
			wlr_log(WLR_ERROR, "anland: failed to drain text input payload");
			return false;
		}
		break;
	case ANLAND_DEVICE_IN_RESOURCE:
	case ANLAND_DEVICE_IN_RESOURCE_INVALID:
		if (!consume_resource_fds(backend)) {
			wlr_log(WLR_ERROR, "anland: failed to drain resource fds");
			return false;
		}
		break;
	case ANLAND_DEVICE_IN_DISPLAY_REFRESH:
		if (event->display.refresh_mhz > 0) {
			backend->refresh_mhz = event->display.refresh_mhz;
		}
		break;
	default:
		break;
	}
	return true;
}

int anland_input_tick(void *data) {
	struct anland_backend *backend = data;
	if (backend->destroying) {
		return 0;
	}
	if (!backend->session_lost) {
		for (int i = 0; i < 64; i++) {
			anland_device_input_t event;
			int rc = anland_device_poll_input(backend->device, &event, 0);
			if (rc == 0) {
				break;
			}
			if (rc < 0) {
				anland_mark_session_lost(backend);
				break;
			}
			if (!handle_input_event(backend, &event)) {
				anland_mark_session_lost(backend);
				break;
			}
		}
	}
	if (backend->input_timer != NULL && !backend->destroying) {
		wl_event_source_timer_update(backend->input_timer, ANLAND_INPUT_POLL_MS);
	}
	return 0;
}
