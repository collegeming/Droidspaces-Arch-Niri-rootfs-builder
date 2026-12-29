#ifndef ANLAND_FRAME_PACING_H
#define ANLAND_FRAME_PACING_H

#include <wlr/interfaces/wlr_output.h>
#include <wlr/types/wlr_output.h>

// wlroots 0.20.3 checks frame_pending both when queuing and when dispatching
// idle frames. While disconnected the backend owes one future frame. Keep
// damage pending, without an idle callback loop or a fake presentation.
static inline void anland_pause_output_frames(struct wlr_output *output) {
	output->frame_pending = true;
}

// Called only by frame_tick after verifying generation, count and writability.
// wlr_output_send_frame clears frame_pending before notifying the compositor.
static inline void anland_send_writable_frame(struct wlr_output *output) {
	wlr_output_update_needs_frame(output);
	wlr_output_send_frame(output);
}

#endif
