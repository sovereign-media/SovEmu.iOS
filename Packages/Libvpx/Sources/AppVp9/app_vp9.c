// A port of SovEmu.Android's common/stream/src/main/cpp/app_vp9.c, without JNI: see app_vp9.h.
#include "app_vp9.h"

#include <stdlib.h>
#include <string.h>

#include "vpx/vp8dx.h"
#include "vpx/vpx_decoder.h"

struct app_vp9 {
  vpx_codec_ctx_t codec;
  vpx_image_t *image;  // the last frame decoded, valid until the next decode
};

app_vp9 *app_vp9_open(int threads) {
  app_vp9 *d = calloc(1, sizeof(app_vp9));
  if (!d) return NULL;
  vpx_codec_dec_cfg_t cfg = {.threads = threads > 0 ? (unsigned)threads : 1};
  if (vpx_codec_dec_init(&d->codec, vpx_codec_vp9_dx(), &cfg, 0) != VPX_CODEC_OK) {
    free(d);
    return NULL;
  }
  if (threads > 1) {
    // Rows decoded in parallel within each tile, and the loop filter across threads: a 640-wide
    // frame has only two tile columns, so tiles alone would keep two cores busy at most.
    vpx_codec_control(&d->codec, VP9D_SET_ROW_MT, 1);
    vpx_codec_control(&d->codec, VP9D_SET_LOOP_FILTER_OPT, 1);
  }
  return d;
}

void app_vp9_close(app_vp9 *d) {
  if (!d) return;
  vpx_codec_destroy(&d->codec);
  free(d);
}

static int full_colour(const vpx_image_t *img) {
  return img->x_chroma_shift == 0 && img->y_chroma_shift == 0;
}

static int doubled(const vpx_image_t *img) {
  return full_colour(img) && img->d_w * 2 <= APP_VP9_DOUBLE_MAX_W &&
         img->d_h * 2 <= APP_VP9_DOUBLE_MAX_H;
}

int app_vp9_decode(app_vp9 *d, const uint8_t *data, size_t size, app_vp9_frame *out) {
  if (!d || !data || !out) return -1;
  d->image = NULL;
  if (vpx_codec_decode(&d->codec, data, (unsigned)size, NULL, 0) != VPX_CODEC_OK) return -1;
  vpx_codec_iter_t iter = NULL;
  vpx_image_t *img = vpx_codec_get_frame(&d->codec, &iter);
  if (!img) return 0;
  if (img->fmt != VPX_IMG_FMT_I444 && img->fmt != VPX_IMG_FMT_I420) return -1;
  d->image = img;
  const int scale = doubled(img) ? 2 : 1;
  out->width = (int)img->d_w * scale;
  out->height = (int)img->d_h * scale;
  out->full_colour = full_colour(img);
  return 1;
}

int app_vp9_copy(const app_vp9 *d, uint8_t *oy, int y_stride, uint8_t *ou, int u_stride,
                 uint8_t *ov, int v_stride) {
  if (!d || !d->image || !oy || !ou || !ov) return 0;
  const vpx_image_t *img = d->image;
  const int w = (int)img->d_w, h = (int)img->d_h;
  const uint8_t *sy = img->planes[0], *su = img->planes[1], *sv = img->planes[2];
  const int sys = img->stride[0], sus = img->stride[1], svs = img->stride[2];
  const int full = full_colour(img);

  if (doubled(img)) {
    // Luma doubled into 2×2 blocks; chroma, already one sample per output 2×2 block, copied.
    for (int r = 0; r < h; r++) {
      const uint8_t *src = sy + r * sys;
      uint8_t *a = oy + (2 * r) * y_stride, *b = a + y_stride;
      for (int x = 0; x < w; x++) a[2 * x] = a[2 * x + 1] = src[x];
      memcpy(b, a, (size_t)(2 * w));
      memcpy(ou + r * u_stride, su + r * sus, (size_t)w);
      memcpy(ov + r * v_stride, sv + r * svs, (size_t)w);
    }
    return 1;
  }
  for (int r = 0; r < h; r++) memcpy(oy + r * y_stride, sy + r * sys, (size_t)w);
  const int cw = (w + 1) / 2, ch = (h + 1) / 2;
  if (!full) {
    for (int r = 0; r < ch; r++) {
      memcpy(ou + r * u_stride, su + r * sus, (size_t)cw);
      memcpy(ov + r * v_stride, sv + r * svs, (size_t)cw);
    }
    return 1;
  }
  // Too large to double: 4:4:4 averaged down to 4:2:0, as the encoder would have.
  for (int r = 0; r < ch; r++) {
    const int r0 = 2 * r, r1 = r0 + 1 < h ? r0 + 1 : r0;
    for (int x = 0; x < cw; x++) {
      const int x0 = 2 * x, x1 = x0 + 1 < w ? x0 + 1 : x0;
      ou[r * u_stride + x] = (uint8_t)((su[r0 * sus + x0] + su[r0 * sus + x1] +
                                        su[r1 * sus + x0] + su[r1 * sus + x1] + 2) >> 2);
      ov[r * v_stride + x] = (uint8_t)((sv[r0 * svs + x0] + sv[r0 * svs + x1] +
                                        sv[r1 * svs + x0] + sv[r1 * svs + x1] + 2) >> 2);
    }
  }
  return 1;
}
