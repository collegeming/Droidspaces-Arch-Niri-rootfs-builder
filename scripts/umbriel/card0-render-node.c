/*
 * XRING-O3 Umbriel P0 compatibility shim.
 *
 * The device exposes only the primary DRM card (/dev/dri/card0); the vendor
 * driver has no renderD node. wlroots/umbrielfx accepts a render-capable fd
 * from WLR_RENDER_DRM_DEVICE, but rejects card0 unless this probe reports the
 * render-node type. Mesa is still directed to zink -> MaliBridge by the
 * wrapper environment. This shim is loaded only into the nested Umbriel
 * process through LD_PRELOAD and is NOT a general DRM policy change.
 */
#ifndef DRM_NODE_RENDER
#define DRM_NODE_RENDER 2
#endif

int drmGetNodeTypeFromFd(int fd)
{
    (void)fd;
    return DRM_NODE_RENDER;
}
