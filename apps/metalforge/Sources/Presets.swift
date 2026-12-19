import Foundation

struct ShaderPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let source: String
}

enum ShaderPresets {
    static let all: [ShaderPreset] = [
        ShaderPreset(
            id: "raymarch",
            name: "3D Raymarch",
            subtitle: "Signed-distance torus + morphing sphere with specular lighting",
            source: """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 resolution;
    float2 touch;
    float time;
    float paramA;
    float paramB;
    float touchActive;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    VertexOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = pos[vid] * 0.5 + 0.5;
    return out;
}

float sdTorus(float3 p, float2 t) {
    float2 q = float2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float mapScene(float3 p, Uniforms u) {
    float ang = u.time * (0.4 + u.paramA * 1.4);
    float c = cos(ang), s = sin(ang);
    float3 q = float3(c * p.x - s * p.z, p.y, s * p.x + c * p.z);
    float torus = sdTorus(q, float2(0.85, 0.24 + u.paramB * 0.14));
    float3 orbPos = float3(sin(u.time * 1.3) * 0.75, cos(u.time * 1.1) * 0.4, 0.0);
    if (u.touchActive > 0.5) {
        orbPos.xy = (u.touch * 2.0 - 1.0) * float2(1.1, 1.1);
    }
    float sphere = length(p - orbPos) - 0.36;
    return smin(torus, sphere, 0.35);
}

float3 calcNormal(float3 p, Uniforms u) {
    float2 e = float2(0.0015, 0.0);
    return normalize(float3(
        mapScene(p + e.xyy, u) - mapScene(p - e.xyy, u),
        mapScene(p + e.yxy, u) - mapScene(p - e.yxy, u),
        mapScene(p + e.yyx, u) - mapScene(p - e.yyx, u)
    ));
}

fragment float4 fragment_main(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 uv = (in.uv * 2.0 - 1.0);
    uv.x *= u.resolution.x / max(u.resolution.y, 1.0);

    float3 ro = float3(0.0, 0.25, 2.75);
    float3 rd = normalize(float3(uv, -1.65));

    float t = 0.0;
    bool hit = false;
    for (int i = 0; i < 72; i++) {
        float d = mapScene(ro + rd * t, u);
        if (d < 0.0015) { hit = true; break; }
        t += d;
        if (t > 12.0) break;
    }

    float3 bg = mix(float3(0.04, 0.06, 0.11), float3(0.11, 0.15, 0.24), in.uv.y);
    if (!hit) return float4(bg, 1.0);

    float3 p = ro + rd * t;
    float3 n = calcNormal(p, u);
    float3 lightDir = normalize(float3(0.6, 0.85, 0.7));
    float diff = max(dot(n, lightDir), 0.0);
    float spec = pow(max(dot(reflect(-lightDir, n), -rd), 0.0), 32.0);
    float fresnel = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);

    float3 baseCol = 0.5 + 0.5 * cos(u.time * 0.4 + n.xyx + float3(0.0, 2.0, 4.0));
    float3 col = baseCol * (0.2 + 0.85 * diff) + float3(0.95) * spec * 0.7 + float3(0.35, 0.65, 1.0) * fresnel * 0.45;
    return float4(col, 1.0);
}
"""
        ),
        ShaderPreset(
            id: "julia",
            name: "Julia Fractal",
            subtitle: "Touch-steered complex plane explorer with smooth coloring",
            source: """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 resolution;
    float2 touch;
    float time;
    float paramA;
    float paramB;
    float touchActive;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    VertexOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = pos[vid] * 0.5 + 0.5;
    return out;
}

fragment float4 fragment_main(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 z = (in.uv * 2.0 - 1.0) * (1.7 - u.paramA * 1.15);
    z.x *= u.resolution.x / max(u.resolution.y, 1.0);

    float2 c = u.touchActive > 0.5
        ? (u.touch * 2.0 - 1.0) * 0.85
        : float2(0.355 + 0.14 * cos(u.time * 0.45), 0.355 + 0.14 * sin(u.time * 0.37));

    float iter = 0.0;
    const float maxIter = 96.0;
    for (int i = 0; i < 96; i++) {
        z = float2(z.x * z.x - z.y * z.y, 2.0 * z.x * z.y) + c;
        if (dot(z, z) > 16.0) break;
        iter += 1.0;
    }

    if (iter >= maxIter) return float4(0.03, 0.04, 0.07, 1.0);
    float smoothIter = iter - log2(log2(max(dot(z, z), 1.0001))) + 4.0;
    float t = smoothIter / maxIter;
    float3 col = 0.5 + 0.5 * cos(6.28318 * (t * (1.5 + u.paramB * 3.0) + float3(0.0, 0.33, 0.67)));
    return float4(col, 1.0);
}
"""
        ),
        ShaderPreset(
            id: "plasma",
            name: "Domain Warp",
            subtitle: "Layered fBM turbulence with interactive gravity ripple",
            source: """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 resolution;
    float2 touch;
    float time;
    float paramA;
    float paramB;
    float touchActive;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    VertexOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = pos[vid] * 0.5 + 0.5;
    return out;
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 5; i++) {
        v += a * noise(p);
        p = p * 2.02 + float2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

fragment float4 fragment_main(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 uv = in.uv * (2.5 + u.paramA * 3.0);
    uv.x *= u.resolution.x / max(u.resolution.y, 1.0);

    float2 q = float2(fbm(uv + u.time * 0.15), fbm(uv + float2(5.2, 1.3) - u.time * 0.12));
    float2 r = float2(
        fbm(uv + 3.2 * q + float2(1.7, 9.2) + 0.18 * u.time),
        fbm(uv + 3.2 * q + float2(8.3, 2.8) - 0.15 * u.time)
    );
    float f = fbm(uv + (2.0 + u.paramB * 3.5) * r);
    if (u.touchActive > 0.5) {
        float d = length(in.uv - u.touch);
        f += 0.25 * sin(d * 28.0 - u.time * 6.0) * exp(-d * 4.0);
    }

    float3 col = mix(float3(0.06, 0.11, 0.20), float3(0.18, 0.52, 0.78), clamp(f * 1.4, 0.0, 1.0));
    col = mix(col, float3(0.95, 0.78, 0.45), clamp(length(r) - 0.45, 0.0, 1.0));
    return float4(col, 1.0);
}
"""
        )
    ]
}
