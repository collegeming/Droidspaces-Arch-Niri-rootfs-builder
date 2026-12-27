/* Minimal stand-in for the Android display consumer.
 *
 * It only performs the consumer handshake and publishes one SDR RGBA8888
 * screen mode. It does not supply framebuffer fds: this is enough to verify
 * that libdisplay_daemon + the wlroots Anland backend complete negotiation
 * and announce an output on a headless CI runner.
 */

#include "display_consumer.h"

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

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
	printf("consumer: screen 1280x800 fmt=1 refresh=60\n");
	fflush(stdout);

	unsigned int sleep_ms = argc > 2 ? (unsigned int)strtoul(argv[2], NULL, 10) : 15000;
	usleep(sleep_ms * 1000u);
	disconnect(ctx);
	return 0;
}
