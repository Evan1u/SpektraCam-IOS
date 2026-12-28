//  Canvas.metal — the editor canvas's shaders (`CanvasRenderer`). Built by Xcode into the app's own metallib, apart
//  from the engine's kernels (`build-engine.sh`, safe math).

#include <metal_stdlib>
using namespace metal;

struct CanvasVertexOut {
    float4 position [[position]];
    float2 ndc;          // the fragment's place in normalised device coordinates, y up
};

/// One triangle twice the view's size, clipped to it: no vertex buffer.
vertex CanvasVertexOut canvasVertex(uint id [[vertex_id]]) {
    const float2 corners[3] = {float2(-1, -1), float2(3, -1), float2(-1, 3)};
    CanvasVertexOut out;
    out.position = float4(corners[id], 0, 1);
    out.ndc = corners[id];
    return out;
}

/// The sRGB curve (Display P3 shares it), decode and encode.
static float toLinear(float v) {
    v = max(v, 0.0f);
    return v <= 0.04045f ? v / 12.92f : pow((v + 0.055f) / 1.055f, 2.4f);
}
static float toEncoded(float v) {
    v = max(v, 0.0f);
    return v <= 0.0031308f ? v * 12.92f : 1.055f * pow(v, 1.0f / 2.4f) - 0.055f;
}
static float3 toLinear(float3 c) { return float3(toLinear(c.r), toLinear(c.g), toLinear(c.b)); }
static float3 toEncoded(float3 c) { return float3(toEncoded(c.r), toEncoded(c.g), toEncoded(c.b)); }

/// Enable HDR (upstream `HDRRendition`'s kernels, `HDRGrainGain.log2Gain`): the session's tables and the
/// screen's share of them. `mode` 0 draws the SDR picture, clamped; 1 the curve; 2 a slide's gain texture.
struct CanvasHDR {
    float lo, hi, top, kappa;
    float rhoMax, tau, weight, mode;
};

/// log2 of a pixel's linear luminance (Rec. 709 / sRGB primaries: the preview session's space).
kernel void canvasLog2Y(texture2d<float, access::read> source [[texture(0)]],
                        texture2d<float, access::write> out [[texture(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= out.get_width() || gid.y >= out.get_height()) return;
    float y = dot(toLinear(source.read(gid).rgb), float3(0.2126, 0.7152, 0.0722));
    out.write(float4(log2(max(y, 1e-30)), 0, 0, 0), gid);
}

/// A table of 256 over [lo, hi], read linearly (the kernels' own reading).
static float tableAt(constant float* t, float x, float lo, float hi) {
    float u = clamp((x - lo) / (hi - lo), 0.0f, 1.0f) * 255.0f;
    int i0 = min(int(floor(u)), 254);
    return mix(t[i0], t[i0 + 1], u - float(i0));
}

/// `rect` = the picture's left, right, bottom, top in normalised device coordinates; outside it, the clear colour.
/// `part` = the left, top, right, bottom on the picture of `detail`, its zoomed part from the full-size photo, read
/// there instead: `taps` × `taps` places over the screen's pixel, which covers more than one of its pixels.
fragment float4 canvasFragment(CanvasVertexOut in [[stage_in]],
                               texture2d<float> picture [[texture(0)]],
                               texture2d<float> second [[texture(1)]],
                               texture2d<float> detail [[texture(2)]],
                               constant float4& rect [[buffer(0)]],
                               constant CanvasHDR& hdr [[buffer(1)]],
                               constant float* tables [[buffer(2)]],
                               constant float4& part [[buffer(3)]],
                               constant uint& taps [[buffer(4)]]) {
    float2 p = in.ndc;
    if (p.x < rect.x || p.x > rect.y || p.y < rect.z || p.y > rect.w) discard_fragment();
    float2 uv = float2((p.x - rect.x) / (rect.y - rect.x), (rect.w - p.y) / (rect.w - rect.z));
    float2 across = float2(dfdx(uv.x), dfdy(uv.y));
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    float3 rgb;
    if (all(uv >= part.xy) && all(uv < part.zw)) {
        float3 sum = 0;
        for (uint j = 0; j < taps; j++) for (uint i = 0; i < taps; i++) {
            float2 at = uv + across * ((float2(i, j) + 0.5f) / float(taps) - 0.5f);
            sum += detail.sample(smooth, (at - part.xy) / (part.zw - part.xy), level(0)).rgb;
        }
        rgb = sum / float(taps * taps);
    } else {
        rgb = picture.sample(smooth, uv, level(0)).rgb;
    }
    if (hdr.mode < 0.5) return float4(clamp(rgb, 0.0, 1.0), 1);

    float3 lin = toLinear(rgb);
    float gain;
    if (hdr.mode > 1.5) {
        // A slide: the gain is the ratio of its two renditions, in `second`.
        gain = clamp(second.sample(smooth, uv, level(0)).r, 0.0f, hdr.top);
    } else {
        // log2 gain = Ks(L') + κ·clamp(ρ(L'), 0, ρmax)·(log2 Y − L'), L' the local tone (`second`) held within τ.
        float l2y = log2(max(dot(lin, float3(0.2126, 0.7152, 0.0722)), 1e-30));
        float L = l2y - clamp(l2y - second.sample(smooth, uv, level(0)).r, -hdr.tau, hdr.tau);
        float rho = clamp(tableAt(tables + 256, L, hdr.lo, hdr.hi), 0.0f, hdr.rhoMax);
        gain = clamp(tableAt(tables, L, hdr.lo, hdr.hi) + hdr.kappa * rho * (l2y - L), 0.0f, hdr.top);
    }
    return float4(toEncoded(lin * exp2(hdr.weight * gain)), 1);
}

/// The zoom's plate (`ZoomPlate`) read at one `step`th of its size: each pixel the mean of `step` × `step` of the plate's.
/// `first`: where the plate's row 0 would be in the buffer, which begins at a page of the file near the rows read.
struct PlatePart {
    int first;
    uint row, x, y, step, width;
};

/// Linear RGB half floats, as floats for the engine.
kernel void plateFrame(device const half* plate [[buffer(0)]], device packed_float3* out [[buffer(1)]],
                       constant PlatePart& p [[buffer(2)]], uint2 gid [[thread_position_in_grid]]) {
    float3 sum = 0;
    for (uint j = 0; j < p.step; j++) {
        device const half* row = plate + (p.first + int(((p.y + gid.y) * p.step + j) * p.row + (p.x + gid.x) * p.step * 3u));
        for (uint i = 0; i < p.step; i++) sum += float3(row[i * 3u], row[i * 3u + 1u], row[i * 3u + 2u]);
    }
    out[gid.y * p.width + gid.x] = packed_float3(sum / float(p.step * p.step));
}

/// A finished picture, RGBA 16 bits a channel.
kernel void platePicture(device const ushort* plate [[buffer(0)]], device ushort4* out [[buffer(1)]],
                         constant PlatePart& p [[buffer(2)]], uint2 gid [[thread_position_in_grid]]) {
    float3 sum = 0;
    for (uint j = 0; j < p.step; j++) {
        device const ushort* row = plate + (p.first + int(((p.y + gid.y) * p.step + j) * p.row + (p.x + gid.x) * p.step * 4u));
        for (uint i = 0; i < p.step; i++) sum += float3(row[i * 4u], row[i * 4u + 1u], row[i * 4u + 2u]);
    }
    out[gid.y * p.width + gid.x] = ushort4(ushort3(sum / float(p.step * p.step) + 0.5f), 65535);
}
