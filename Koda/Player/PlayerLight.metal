#include <metal_stdlib>
using namespace metal;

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
