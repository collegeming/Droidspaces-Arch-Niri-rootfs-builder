/* Minimal stand-in for the Android display consumer.
 *
 * It performs the consumer handshake, publishes one SDR RGBA8888 screen
 * mode, and deposits a single memfd-backed "framebuffer". This is enough to
 * verify that libdisplay_daemon + the wlroots Anland backend complete
 * negotiation and announce an output on a headless CI runner. It does not
 * exercise GPU import or presentation.
 */

#define _GNU_SOURCE
#include "display_consumer.h"

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/mman.h>

int main(int argc, char **argv) {
	if (argc < 2) {
		fprintf(stderr, "usage: %s SOCKET [SLEEP_MS]\n", argv[0]);
		return 2;
	}

	display_ctx *ctx = NULL;
	if (connect_to_deamon(&ctx, argv[1]) != 0) {
		fprintf(stderr, "consumer: connect failed\n");
		return 3;
	}
	if (set_screen_info(ctx, 1280, 800, 1, 60) != 0) {
		fprintf(stderr, "consumer: set_screen_info failed\n");
		disconnect(ctx);
		return 4;
	}
	int fb = memfd_create("anland-smoke-fb", MFD_CLOEXEC);
	if (fb < 0 || ftruncate(fb, 1280 * 800 * 4) != 0) {
		fprintf(stderr, "consumer: cannot allocate fake framebuffer\n");
		if (fb >= 0)
			close(fb);
		disconnect(ctx);
		return 5;
	}
	struct buf_info info = {
		.stride = 1280 * 4,
		.width = 1280,
		.height = 800,
		.format = 1,
		.modifier = 0,
		.offset = 0,
	};
	if (push_dmabufs(ctx, &fb, &info, 1) != 0) {
		fprintf(stderr, "consumer: push_dmabufs failed\n");
		close(fb);
		disconnect(ctx);
		return 6;
	}
	if (select_dmabuf(ctx, 0) != 0) {
		fprintf(stderr, "consumer: select_dmabuf failed\n");
		close(fb);
		disconnect(ctx);
		return 7;
	}
	printf("consumer: deposited memfd framebuffer 1280x800\n");
	fflush(stdout);
	printf("consumer: screen 1280x800 fmt=1 refresh=60\n");
	fflush(stdout);

	unsigned int sleep_ms = argc > 2 ? (unsigned int)strtoul(argv[2], NULL, 10) : 15000;
	/* The real Android consumer polls select_dmabuf from its render thread.
	 * select_dmabuf() is also what observes CTRL_MSG_FDS_READY and exits
	 * fallback (and pushes the stored dmabufs) in the consumer library. */
	for (unsigned int elapsed = 0; elapsed < sleep_ms; elapsed += 25) {
		select_dmabuf(ctx, 0);
		usleep(25 * 1000u);
	}
	close(fb);
	disconnect(ctx);
	return 0;
}
