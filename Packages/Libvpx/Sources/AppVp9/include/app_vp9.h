// VP9 decoded by libvpx for the app's own VP9 decoder (SovEmu.iOS#68), a port of
// SovEmu.Android's common/stream/src/main/cpp/app_vp9.c: on several threads, with libvpx's row
// multithreading and multithreaded loop filter, and in 4:4:4 (profile 1). A 4:4:4 frame comes
// back as I420 at twice its size: luma doubled, each pixel a 2×2 block, and the full-resolution
// chroma kept as it is, which is exactly 4:2:0's chroma at that size. So WebRTC's I420 path and
// the renderer draw every pixel's own colour, as the server's 2× pre-scale sends it, from a
// stream a quarter that size. A frame too large to double, and a 4:2:0 one, come back at their
// own size, chroma averaged or copied.
#ifndef APP_VP9_H
#define APP_VP9_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One decoder. Not thread-safe: one caller at a time (WebRTC's decoder thread).
typedef struct app_vp9 app_vp9;

/// The largest frame doubled, width by height: the server's own pre-scale limit.
#define APP_VP9_DOUBLE_MAX_W 704
#define APP_VP9_DOUBLE_MAX_H 480

/// The frame a decode gave, at the size `app_vp9_copy` writes it: `full_colour` when it was
/// 4:4:4.
typedef struct {
  int width;
  int height;
  int full_colour;
} app_vp9_frame;

/// A decoder on `threads` threads (at least one); NULL if libvpx would not make one.
app_vp9 *app_vp9_open(int threads);

void app_vp9_close(app_vp9 *decoder);

/// Decodes `size` bytes of one VP9 frame. Returns 1 with `out` set when a frame came out, 0 when
/// none did, and -1 on an error (a corrupt frame, or a format other than 8-bit 4:2:0 and 4:4:4).
int app_vp9_decode(app_vp9 *decoder, const uint8_t *data, size_t size, app_vp9_frame *out);

/// Writes the last decoded frame into I420 planes of the size `app_vp9_decode` gave. Returns 0
/// when there is no frame to write.
int app_vp9_copy(const app_vp9 *decoder, uint8_t *y, int y_stride, uint8_t *u, int u_stride,
                 uint8_t *v, int v_stride);

#ifdef __cplusplus
}
#endif

#endif
