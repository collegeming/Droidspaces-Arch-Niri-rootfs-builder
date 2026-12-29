// CPU-only wlroots event-loop regression, not a GPU or Android test.
#define WLR_USE_UNSTABLE
#include <assert.h>
#include <stdio.h>
#include <wayland-server-core.h>
#include "../anland-wlroots/backend/frame-pacing.h"

static int frames;

static void on_frame(struct wl_listener *listener, void *data) {
	(void)listener;
	struct wlr_output *output = data;
	assert(!output->frame_pending);
	frames++;
}

int main(void) {
	struct wl_event_loop *loop = wl_event_loop_create();
	assert(loop);
	struct wlr_output output = {0};
	output.event_loop = loop;
	output.enabled = true;
	wl_signal_init(&output.events.needs_frame);
	wl_signal_init(&output.events.frame);
	struct wl_listener listener = {.notify = on_frame};
	wl_signal_add(&output.events.frame, &listener);
	for (int i = 0; i < 1000; i++) {
		wlr_output_schedule_frame(&output);
		wl_event_loop_dispatch_idle(loop);
	}
	assert(frames == 1000);
	frames = 0;
	for (int cycle = 0; cycle < 30; cycle++) {
		output.needs_frame = false;
		wlr_output_schedule_frame(&output);
		assert(output.idle_frame);
		anland_pause_output_frames(&output);
		wl_event_loop_dispatch_idle(loop);
		assert(!output.idle_frame && output.needs_frame);
		for (int i = 0; i < 1000; i++) {
			wlr_output_schedule_frame(&output);
			wl_event_loop_dispatch_idle(loop);
		}
		assert(frames == 2 * cycle && output.frame_pending);
		anland_send_writable_frame(&output);
		assert(!output.frame_pending && frames == 2 * cycle + 1);
		wlr_output_schedule_frame(&output);
		wl_event_loop_dispatch_idle(loop);
		assert(frames == 2 * cycle + 2);
	}
	printf("PASS: 30 cycles, 30000 offline requests and 30 queued idles suppressed; %d online frames\n", frames);
	wl_list_remove(&listener.link);
	wl_event_loop_destroy(loop);
	return 0;
}
