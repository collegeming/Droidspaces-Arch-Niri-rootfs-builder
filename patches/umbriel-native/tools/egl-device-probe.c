/*
 * Read-only probe for the kopper/MaliBridge EGL device list.
 *
 * It prints each device returned by eglQueryDevicesEXT, whether it exposes
 * EGL_EXT_device_drm and the DRM device file name reported for it. It also
 * prints how libdrm describes /dev/dri/card0. Run it with the same
 * LD_LIBRARY_PATH and __EGL_VENDOR_LIBRARY_FILENAMES as the compositor.
 */
#define _GNU_SOURCE

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <xf86drm.h>

static int has_ext(const char *exts, const char *ext) {
	if (exts == NULL) {
		return 0;
	}
	size_t len = strlen(ext);
	const char *p = exts;
	while (*p != '\0') {
		while (*p == ' ') {
			p++;
		}
		size_t n = strcspn(p, " ");
		if (n == len && strncmp(p, ext, len) == 0) {
			return 1;
		}
		p += n;
	}
	return 0;
}

static void print_drm_devices(void) {
	int fd = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
	if (fd < 0) {
		perror("open /dev/dri/card0");
		return;
	}
	drmDevice *dev = NULL;
	int ret = drmGetDevice(fd, &dev);
	if (ret < 0) {
		fprintf(stderr, "drmGetDevice failed: %d (%s)\n", ret,
			strerror(-ret));
		close(fd);
		return;
	}
	printf("drm card0: bustype=%u available_nodes=0x%x\n",
		dev->bustype, dev->available_nodes);
	for (int i = 0; i < DRM_NODE_MAX; i++) {
		if (dev->nodes[i] != NULL) {
			printf("  node[%d]=%s\n", i, dev->nodes[i]);
		}
	}
	drmFreeDevice(&dev);
	close(fd);
}

int main(void) {
	printf("client exts: %s\n", eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS));

	PFNEGLQUERYDEVICESEXTPROC query_devices =
		(PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
	PFNEGLQUERYDEVICESTRINGEXTPROC query_device_string =
		(PFNEGLQUERYDEVICESTRINGEXTPROC)eglGetProcAddress("eglQueryDeviceStringEXT");
	if (query_devices == NULL || query_device_string == NULL) {
		fprintf(stderr, "EGL device enumeration is unavailable\n");
		return 2;
	}

	EGLint count = 0;
	if (!query_devices(0, NULL, &count)) {
		fprintf(stderr, "eglQueryDevicesEXT(count) failed: 0x%x\n",
			eglGetError());
		return 2;
	}
	printf("EGL device count: %d\n", count);

	EGLDeviceEXT *devices = count > 0 ? calloc((size_t)count, sizeof(*devices)) : NULL;
	if (devices == NULL && count > 0) {
		fprintf(stderr, "allocation failed\n");
		return 2;
	}
	if (count > 0 && !query_devices(count, devices, &count)) {
		fprintf(stderr, "eglQueryDevicesEXT(list) failed: 0x%x\n",
			eglGetError());
		free(devices);
		return 2;
	}

	for (EGLint i = 0; i < count; i++) {
		const char *exts = query_device_string(devices[i], EGL_EXTENSIONS);
		const char *drm_name = NULL;
		if (has_ext(exts, "EGL_EXT_device_drm")) {
			drm_name = query_device_string(devices[i], EGL_DRM_DEVICE_FILE_EXT);
		}
		printf("EGL device %d: drm=%s software=%s\n", i,
			drm_name != NULL ? drm_name : "<none>",
			has_ext(exts, "EGL_MESA_device_software") ? "yes" : "no");
		printf("  exts: %s\n", exts != NULL ? exts : "<null>");
	}
	free(devices);

	print_drm_devices();
	return 0;
}
