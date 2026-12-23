#include <metal_stdlib>
using namespace metal;

// A bright head and two softer, delayed wakes. Dot products keep the orbit
// continuous across the angle seam, including when two streams overlap.
static float plume(float2 dir, float phase, float d, float ripple) {
    float head = dot(dir, float2(cos(phase), sin(phase)));
    float wake = dot(dir, float2(cos(phase - 0.56), sin(phase - 0.56)));
    float tail = dot(dir, float2(cos(phase - 1.13), sin(phase - 1.13)));
    float core = smoothstep(0.69, 1.0, head);
    float pool = smoothstep(0.18, 1.0, wake);
    float trail = smoothstep(0.4, 1.0, tail);
    float width = 0.065 + pool * (0.11 + ripple * 0.03) + core * 0.05;
    return core * 0.38 * exp(-d * 19.0)
         + (0.58 * pool + 0.23 * trail) * exp(-d / width);
}

[[ stitchable ]] half4 coverCurrent(float2 position, half4 source, float4 bounds,
                                    float t, float corner, half4 a, half4 b, half4 c) {
    // The canvas is 1.6 times the cover size; work in units of one cover.
    float2 p = ((position - bounds.xy) / bounds.zw - 0.5) * 1.6;
    float2 q = abs(p) - (0.5 - corner);
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
    if (edge < -0.04 || edge > 0.30) return half4(0);
    float2 dir = normalize(p);
    float d = max(edge, 0.0);
    float wave = sin(dir.x * 5.0 + t * 1.9) * cos(dir.y * 7.0 - t * 1.4);
    float phase = t + 0.22 * sin(1.25 * t) + wave * (0.06 + d);
    float3 weights = float3(plume(dir, phase, d, wave),
                            plume(dir, 2.15 + 0.81 * phase + 0.45 * sin(t), d, -wave),
                            plume(dir, 4.35 + 1.14 * phase, d, wave));
    float total = weights.x + weights.y + weights.z;
    float3 rgb = (float3(a.rgb) * weights.x + float3(b.rgb) * weights.y
                + float3(c.rgb) * weights.z) / max(total, 0.001);
    // Soften the lower spill before it reaches the artist and scrubber.
    float foot = smoothstep(0.50, 0.68, p.y);
    float alpha = min(total, 1.0) * (1.0 - smoothstep(0.12, 0.30, d)) * (1.0 - 0.86 * foot);
    return half4(half3(rgb) * half(alpha), half(alpha)) * source.a;
}

[[ stitchable ]] half4 lyricFront(float2 position, half4 source, float4 bounds, float progress) {
    float2 uv = (position - bounds.xy) / bounds.zw;
    float front = progress * 1.34 - 0.17 + 0.048 * sin(uv.y * 5.0 + progress * 7.0);
    return source * half(1.0 - smoothstep(front - 0.11, front + 0.11, uv.x));
}

// The isosurface joins the three drops as they draw together.
[[ stitchable ]] half4 interludeDrops(float2 position, half4 source, float4 bounds, float t,
                                      float progress) {
    float2 p = position - bounds.xy - bounds.zw * 0.5;
    float field = 0.0;
    for (int i = 0; i < 3; ++i) {
        float x = float(i - 1) * (14.0 + 5.5 * cos(t * 2.65 + float(i) * 0.8));
        float2 delta = p - float2(x, 1.7 * sin(t * 3.0 + float(i)));
        field += 26.0 / (dot(delta, delta) + 1.0);
    }
    float lit = smoothstep(-5.0, 5.0, progress * 66.0 - 33.0 - p.x);
    float alpha = smoothstep(0.84, 1.15, field) * (0.55 + 0.45 * lit);
    return source * half(alpha);
}

// Applied to a mask, never to the AVPlayerLayer. The entire outer edge
// stays transparent even at the maximum displacement of either wave.
[[ stitchable ]] half4 sideDissolve(float2 position, half4 source, float4 bounds, float t) {
    float2 uv = (position - bounds.xy) / bounds.zw;
    float wave = 0.045 * sin(uv.y * 6.0 + t) + 0.022 * cos(uv.y * 11.0 - t * 0.65);
    float fade = smoothstep(0.49 + wave, 1.0, uv.x);
    return source * half(1.0 - fade);
}
