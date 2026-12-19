import Foundation

struct ShaderPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let source: String
}

enum ShaderPresets {
    static let header = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float time;
        float2 resolution;
        float2 touch;
        float3 accel;
        float4 params;
    };

    struct VSOut {
        float4 pos [[position]];
        float2 uv;
    };

    vertex VSOut fullscreen_vs(uint vid [[vertex_id]]) {
        float2 pos[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        VSOut out;
        out.pos = float4(pos[vid], 0.0, 1.0);
        out.uv = pos[vid] * 0.5 + 0.5;
        return out;
    }
    """

    static let all: [ShaderPreset] = [
        ShaderPreset(
            id: "raymarch",
            name: "Raymarched Metaballs",
            summary: "Smooth-union SDF spheres with Fresnel rim & touch light.",
            source: header + """

    float smin(float a, float b, float k) {
        float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
        return mix(b, a, h) - k * h * (1.0 - h);
    }

    float mapScene(float3 p, constant Uniforms& u) {
        float t = u.time * (0.5 + u.params.x * 1.5);
        float d = length(p - float3(sin(t) * 0.7, cos(t * 0.8) * 0.5, 0.0)) - 0.55;
        d = smin(d, length(p - float3(cos(t * 1.1) * 0.8, sin(t * 0.9) * 0.4, sin(t) * 0.3)) - 0.45, 0.45);
        float3 tp = float3((u.touch.x - 0.5) * 2.2, (0.5 - u.touch.y) * 2.2, 0.1);
        d = smin(d, length(p - tp) - (0.3 + u.params.y * 0.35), 0.5);
        return d;
    }

    fragment float4 main_fs(VSOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
        float2 p = (in.uv - 0.5) * float2(u.resolution.x / max(u.resolution.y, 1.0), 1.0) * 2.0;
        float3 ro = float3(0.0, 0.0, 2.8);
        float3 rd = normalize(float3(p, -1.6));
        float dist = 0.0;
        bool hit = false;
        for (int i = 0; i < 64; i++) {
            float d = mapScene(ro + rd * dist, u);
            if (d < 0.002) { hit = true; break; }
            dist += d;
            if (dist > 8.0) break;
        }
        float3 bg = mix(float3(0.03, 0.05, 0.11), float3(0.09, 0.14, 0.24), in.uv.y);
        if (!hit) return float4(bg, 1.0);
        float3 pos = ro + rd * dist;
        float2 e = float2(0.002, 0.0);
        float3 n = normalize(float3(
            mapScene(pos + e.xyy, u) - mapScene(pos - e.xyy, u),
            mapScene(pos + e.yxy, u) - mapScene(pos - e.yxy, u),
            mapScene(pos + e.yyx, u) - mapScene(pos - e.yyx, u)
        ));
        float3 l = normalize(float3(0.6 + u.accel.x, 0.8 + u.accel.y, 0.9));
        float diff = max(dot(n, l), 0.0);
        float fres = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
        float3 col = mix(float3(0.15, 0.45, 0.95), float3(0.95, 0.35, 0.65), u.params.z);
        return float4(col * (0.2 + diff * 0.85) + fres * float3(0.7, 0.9, 1.0), 1.0);
    }
    """
        ),
        ShaderPreset(
            id: "julia",
            name: "Interactive Julia Fractal",
            summary: "Touch sets complex constant c; sliders control zoom & palette.",
            source: header + """

    fragment float4 main_fs(VSOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
        float aspect = u.resolution.x / max(u.resolution.y, 1.0);
        float zoom = mix(0.6, 2.8, u.params.x);
        float2 z = (in.uv - 0.5) * float2(aspect, 1.0) * 3.0 / zoom;
        float2 c = (u.touch - 0.5) * 1.6 + 0.12 * float2(cos(u.time * 0.5), sin(u.time * 0.4));
        int iter = 0;
        const int maxIter = 96;
        for (; iter < maxIter; iter++) {
            z = float2(z.x * z.x - z.y * z.y, 2.0 * z.x * z.y) + c;
            if (dot(z, z) > 4.0) break;
        }
        float t = float(iter) / float(maxIter);
        float3 col = iter == maxIter ? float3(0.02, 0.03, 0.06) :
            0.5 + 0.5 * cos(6.28318 * (t * (1.5 + u.params.y * 2.5) + float3(0.0, 0.33, 0.67) + u.params.z));
        return float4(col, 1.0);
    }
    """
        ),
        ShaderPreset(
            id: "aurora",
            name: "Tilt Aurora Plasma",
            summary: "Domain-warped FBM ribbons reactive to iPhone tilt & touch.",
            source: header + """

    float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
    float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
                   mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
    }
    float fbm(float2 p) {
        float v = 0.0, a = 0.5;
        for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.05; a *= 0.5; }
        return v;
    }

    fragment float4 main_fs(VSOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
        float2 uv = in.uv * (2.0 + u.params.x * 3.0) + u.accel.xy * 0.8;
        float t = u.time * 0.35;
        float q = fbm(uv + float2(t, -t * 0.6));
        float r = fbm(uv + 2.5 * q + (u.touch - 0.5) * 2.0);
        float3 col = mix(float3(0.04, 0.12, 0.25), float3(0.1, 0.88, 0.68), smoothstep(0.2, 0.8, r));
        col = mix(col, float3(0.65, 0.25, 0.95), smoothstep(0.45, 0.95, q) * (0.4 + u.params.y * 0.6));
        return float4(col, 1.0);
    }
    """
        ),
    ]
}
