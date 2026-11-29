// SovEmu's display filters in Metal: SovEmu's docs/display-filters.glsl (the reference, GLSL ES
// 1.00, which SovEmu.Web and SovEmu.Android compile as it is) translated line for line, the same
// constants and the same structure. docs/DISPLAY_FILTERS.md is the contract: change it, the
// reference and every client together.
//
// One pipeline per filter: `FILTER` is a function constant, so each pipeline is compiled with
// only its own filter's code and no pixel branches on which filter it is (the reference's
// `#define FILTER n`). `THREE_PLANES` picks how the frame arrives: a software decoder's I420
// (Y, U and V planes, three r8 textures) or a hardware decoder's NV12 (Y, and CbCr interleaved).
// `MetalVideoView` draws one full-screen triangle a frame with it: one pass, straight from the
// decoded planes to the screen.
#include <metal_stdlib>
using namespace metal;

constant int FILTER [[function_constant(0)]];
constant bool THREE_PLANES [[function_constant(1)]];

#define SHARP 0
#define SMOOTH 1
#define SCANLINES 2
#define CRT 3
#define LCD 4
#define COMPOSITE 5

/// What the reference's uniforms are, and how to read the frame. `MetalVideoView.Uniforms` is
/// the same layout (96 bytes).
struct Uniforms {
    float2 sourceSize;  // the frame in pixels (256×224 for a SNES)
    float2 outputSize;  // the picture on screen in device pixels (the drawable)
    float2 uvOrigin;    // where the frame starts in its textures, for a decoder's cropped buffer
    float2 uvScale;     // how much of the textures it covers
    float3x3 yuvToRgb;  // BT.601, limited or full range as the buffer says
    float3 yuvOffset;   // the black level and the chroma's zero, taken off first
};

struct Varyings {
    float4 position [[position]];
    float2 uv;  // the frame's own space: (0,0) its top left, (1,1) its bottom right
};

/// One triangle over the whole screen (no vertex buffer): its corners at (-1,-1), (3,-1) and
/// (-1,3), so the screen is the part of it inside (-1..1). `scale` grows it about the centre: a
/// preview draws the picture as big as the game's on screen, and shows its middle (1 elsewhere).
vertex Varyings filterVertex(uint id [[vertex_id]], constant float2 &scale [[buffer(0)]]) {
    float2 corner = float2(float((id << 1) & 2), float(id & 2));
    Varyings out;
    out.position = float4((corner * 2.0 - 1.0) * scale, 0.0, 1.0);
    out.uv = float2(corner.x, 1.0 - corner.y);
    return out;
}

/// What the reference reads as globals: the uniforms, `uv`, `gl_FragCoord`, and `frame()`'s
/// textures and sampler.
struct Context {
    Uniforms u;
    float2 uv;
    float4 fragCoord;
    texture2d<float> luma;
    texture2d<float> chromaU;  // NV12: CbCr; I420: U
    texture2d<float> chromaV;  // I420 only: V
    sampler linear;
};

/// The decoded frame as RGB at `uv`, (0,0) the frame's top left: each plane sampled with LINEAR
/// filtering, clamped to the edge (bilinear before the conversion is bilinear after it: the
/// conversion is affine).
static float3 frame(thread const Context &c, float2 uv) {
    float2 at = c.u.uvOrigin + uv * c.u.uvScale;
    float y = c.luma.sample(c.linear, at).r;
    float2 cbcr;
    if (THREE_PLANES) {
        cbcr = float2(c.chromaU.sample(c.linear, at).r, c.chromaV.sample(c.linear, at).r);
    } else {
        cbcr = c.chromaU.sample(c.linear, at).rg;
    }
    return saturate(c.u.yuvToRgb * (float3(y, cbcr) - c.u.yuvOffset));
}

// "Sharp bilinear": the centre of each frame pixel inside it, and a blend only in the last
// screen pixel before an edge, so every console pixel is a solid block of the same width at any
// scale (nearest neighbour at 5.6× makes some a screen pixel wider: shimmer when it scrolls).
static float2 sharp(float2 p, float2 size, float2 scale) {
    float2 texel = p * size;
    float2 base = floor(texel);
    float2 d = texel - base - 0.5;
    float2 s = max(scale, float2(1.0));
    float2 inside = 0.5 - 0.5 / s;
    return (base + (d - clamp(d, -inside, inside)) * s + 0.5) / size;
}

// The frame's scan lines: its rows, or half of them for a frame drawn at twice the lines (480i,
// a 3D core rendering at 2×): about 240 for NTSC, 288 for PAL.
static float scanLines(thread const Context &c) {
    return c.u.sourceSize.y / max(1.0, floor(c.u.sourceSize.y / 240.0 + 0.5));
}

// How much of an effect drawn on a grid shows: none until each cell is `from` screen pixels, all
// of it from `to`. Below that the grid would alias into moiré, so the picture is left sharp.
static float strength(float pixelsPerCell, float from, float to) {
    return clamp((pixelsPerCell - from) / (to - from), 0.0, 1.0);
}

// The reference's `#if FILTER == …` chain: `FILTER` is a function constant, so the compiler keeps
// only the one branch the pipeline was made for.
static float3 filtered(thread const Context &c) {
    float2 sourceSize = c.u.sourceSize;
    float2 outputSize = c.u.outputSize;
    float2 uv = c.uv;
    float2 scale = outputSize / sourceSize;

    if (FILTER == SMOOTH) {
        return frame(c, uv);

    } else if (FILTER == SCANLINES) {
        // Each line lit flat across most of its height, with a dark gap between lines.
        float lines = scanLines(c);
        float3 color = frame(c, sharp(uv, sourceSize, scale));
        float y = fract(uv.y * lines);
        float gap = smoothstep(0.30, 0.50, abs(y - 0.5));
        float k = strength(outputSize.y / lines, 1.5, 3.0);
        return color * (1.0 + 0.15 * k) * (1.0 - 0.65 * k * gap);

    } else if (FILTER == CRT) {
        // Two neighbouring lines, each a beam whose height grows with its brightness (bright lines
        // bloom into the gap, dark ones leave it black), softer across than down, through an
        // aperture grille: each column of screen pixels favours one of red, green and blue.
        float lines = scanLines(c);
        float k = strength(outputSize.y / lines, 1.5, 3.0);
        float y = uv.y * lines - 0.5;
        float row = floor(y);
        float f = y - row;
        float x = sharp(uv, sourceSize, scale * 0.5).x;
        float3 a = frame(c, float2(x, (row + 0.5) / lines));
        float3 b = frame(c, float2(x, (row + 1.5) / lines));
        float3 sa = mix(float3(0.20), float3(0.34), a);
        float3 sb = mix(float3(0.20), float3(0.34), b);
        float3 beams = a * exp(-f * f / (2.0 * sa * sa)) + b * exp(-(1.0 - f) * (1.0 - f) / (2.0 * sb * sb));
        // gl_FragCoord.x: the fragment's [[position]].x (a pixel centre, as GL's), always positive.
        float column = fmod(floor(c.fragCoord.x), 3.0);
        float3 mask = float3(0.75);
        if (column < 1.0) mask.r = 1.0; else if (column < 2.0) mask.g = 1.0; else mask.b = 1.0;
        float3 crt = beams * mix(float3(1.0), mask, k) * 1.7;
        return mix(frame(c, sharp(uv, sourceSize, scale)), crt, k);

    } else if (FILTER == LCD) {
        // A handheld's panel: each pixel a cell, with a thin darker line (the pixel's own colour,
        // dimmed) about one screen pixel wide around it.
        float2 cell = fract(uv * sourceSize);
        float2 edge = 1.0 / max(scale, float2(1.0));
        float2 lit = smoothstep(float2(0.0), edge, cell) * smoothstep(float2(0.0), edge, 1.0 - cell);
        float k = strength(min(scale.x, scale.y), 2.0, 3.0);
        float3 color = frame(c, (floor(uv * sourceSize) + 0.5) / sourceSize);
        return color * (1.0 + 0.12 * k) * mix(1.0, mix(0.6, 1.0, min(lit.x, lit.y)), k);

    } else if (FILTER == COMPOSITE) {
        // A composite signal's narrow bandwidth, along each line only: brightness blurred over a
        // pixel either side (so a dithered checkerboard blends, as the games drew it to), colour
        // over two. The matrices are the reference's `mat3`s, which GLSL fills column by column:
        // here each column is written out as one.
        float2 at = float2(uv.x, sharp(uv, sourceSize, scale).y);
        float px = 1.0 / sourceSize.x;
        const float3x3 toYiq = float3x3(float3(0.299, 0.596, 0.211), float3(0.587, -0.274, -0.523),
                                        float3(0.114, -0.322, 0.312));
        const float3x3 toRgb = float3x3(float3(1.0, 1.0, 1.0), float3(0.956, -0.272, -1.106),
                                        float3(0.621, -0.647, 1.703));
        float3 l2 = toYiq * frame(c, at - float2(2.0 * px, 0.0));
        float3 l1 = toYiq * frame(c, at - float2(px, 0.0));
        float3 c0 = toYiq * frame(c, at);
        float3 r1 = toYiq * frame(c, at + float2(px, 0.0));
        float3 r2 = toYiq * frame(c, at + float2(2.0 * px, 0.0));
        float luma = 0.25 * l1.x + 0.5 * c0.x + 0.25 * r1.x;
        float2 chroma = 0.1 * (l2.yz + r2.yz) + 0.2 * (l1.yz + r1.yz) + 0.4 * c0.yz;
        return toRgb * float3(luma, chroma);

    } else {
        return frame(c, sharp(uv, sourceSize, scale));
    }
}

fragment float4 filterFragment(
    Varyings in [[stage_in]],
    constant Uniforms &u [[buffer(0)]],
    texture2d<float> luma [[texture(0)]],
    texture2d<float> chromaU [[texture(1)]],
    texture2d<float> chromaV [[texture(2), function_constant(THREE_PLANES)]],
    sampler linear [[sampler(0)]]
) {
    // NV12 binds no third texture; its context's is the second, never read (`THREE_PLANES`).
    texture2d<float> v = THREE_PLANES ? chromaV : chromaU;
    Context c = { u, in.uv, in.position, luma, chromaU, v, linear };
    return float4(filtered(c), 1.0);
}
