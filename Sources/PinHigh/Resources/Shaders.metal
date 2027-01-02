#include <metal_stdlib>
using namespace metal;

struct U {
    float4x4 vp, shA, shB;                  // the camera, the whole hole's shadows, the shadows round the ball
    float4 cam, right, up, fwd;             // w: time, tanX, tanY, theme
    float4 sun, sunCol, zenith, horizon;    // sunCol.w: exposure
    float4 map;                             // corner of the ground, 1 / its size
    float4 pin;                             // w: how strongly the putting grid shows
    float4 wind;                            // x, z, water height, trees sway
    float4 grid;                            // nodes across, blades: centre x, z, 1 when the water is the sea
    float4 cup, cupCol;                     // the ball in the cup: middle and size (-1: none), colour
};
struct Vert { packed_float3 p, n; packed_float2 uv; uchar4 c; float m; };
struct Inst { float4 at, look; };           // place and size; turn, tint, kind, seed
struct V2F { float4 clip [[position]]; float3 w, n, l; float2 uv; float4 col; float m [[flat]]; float tint [[flat]]; };

constexpr sampler rep(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
constexpr sampler lin(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));

static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float ign(float2 p) { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }

// ---------- Light

static float3 sky(float3 d, constant U &u) {
    float h = max(d.y, 0.0), s = max(dot(d, u.sun.xyz), 0.0);
    float3 c = mix(u.horizon.rgb, u.zenith.rgb, pow(smoothstep(-0.02, 0.60, h), 0.56));
    return c + u.sunCol.rgb * (0.030 * pow(s, 5.0) + 0.10 * pow(s, 60.0));
}
static float3 haze(float3 c, float3 w, constant U &u) {
    float3 v = w - u.cam.xyz; float d = length(v); v /= d; float k = (1 - exp(-d * (u.fwd.w == 1 ? 0.00036 : 0.00042) * exp(-max(w.y, 0.0) * 0.004))) * (1 - u.horizon.w);      // clear air for the view from above
    return mix(c, sky(normalize(float3(v.x, max(v.y, 0.02), v.z)), u) * 0.92, k);
}
static float3 around(float3 n, constant U &u) {
    float3 dirt = u.fwd.w == 1 ? float3(0.34, 0.20, 0.12) : u.fwd.w == 2 ? float3(0.22, 0.24, 0.16) : float3(0.10, 0.13, 0.05);
    return mix(dirt * u.sunCol.rgb * 0.13, mix(u.horizon.rgb, u.zenith.rgb, 0.55) * 1.05, smoothstep(-0.9, 0.7, n.y));
}
static float shadeA(depth2d<float> m, float4x4 S, float3 p, float bias, float r, float2 px, int n) {
    constexpr sampler cmp(filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float4 q = S * float4(p, 1); float2 uv = q.xy * float2(0.5, -0.5) + 0.5; if (any(uv < 0.002) || any(uv > 0.998) || q.z > 1) return 1;
    float s = 0, a = ign(px) * 6.283; for (int i = 0; i < n; i++) { float k = sqrt((i + 0.5) / n) * r, t = a + i * 2.3999632; s += m.sample_compare(cmp, uv + k * float2(cos(t), sin(t)), q.z - bias); } return s / n;
}

// ---------- Sky

struct Full { float4 clip [[position]]; float2 uv; };
vertex Full fullV(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); return { float4(p * 2 - 1, 0, 1), float2(p.x, 1 - p.y) }; }
fragment float4 skyF(Full i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> noise [[texture(0)]]) {
    float2 q = i.uv * float2(2, -2) + float2(-1, 1); float3 d = normalize(u.fwd.xyz + u.right.xyz * q.x * u.right.w + u.up.xyz * q.y * u.up.w), c = sky(d, u);
    float s = max(dot(d, u.sun.xyz), 0.0);
    if (d.y > 0.004) {      // high wisps, then piled-up clouds lit from the sun's side
        float2 h = d.xz / (d.y + 0.10) * 0.030 + float2(u.cam.w * 0.0002, 0.7); float wisp = noise.sample(rep, float2(h.x + h.y * 0.5, (h.y - h.x * 0.4) * 1.8) * 1.3).r * 0.62 + noise.sample(rep, float2(h.x * 2.6 + h.y * 1.2, h.y * 4.4 - h.x)).g * 0.38; c += u.sunCol.rgb * 0.022 * smoothstep(0.52, 0.92, wisp) * smoothstep(0.02, 0.25, d.y);
        float2 p = d.xz / (d.y + 0.20) * (u.fwd.w == 1 ? 0.085 : 0.115) + float2(u.cam.w * 0.0006, 0.31), to = normalize(u.sun.xz + 1e-4) * 0.010;
        #define PUFF(q) (noise.sample(rep, q).r * 0.52 + noise.sample(rep, (q) * 2.3 + 0.21).r * 0.25 + noise.sample(rep, (q) * 5.1 + 0.4).r * 0.13 + noise.sample(rep, (q) * 4.3 + 0.13).g * 0.07 + noise.sample(rep, (q) * 9.7).g * 0.03)
        float low = u.fwd.w == 1 ? 0.58 : 0.50, a = PUFF(p); if (a > low) {
            float k = smoothstep(low, low + 0.075, a) * smoothstep(0.004, 0.09, d.y), in = max(PUFF(p + to) - low, 0.0) + max(PUFF(p + to * 2.6) - low, 0.0) * 1.3, lit = exp(-in * 7.5), thick = saturate((a - low) * 3.6), rim = pow(s, 6.0) * (1 - thick);
            c = mix(c, mix(u.zenith.rgb * 0.34 + u.horizon.rgb * 0.42, u.sunCol.rgb * 0.235 + 0.10, lit * (1 - 0.25 * thick)) + u.sunCol.rgb * 0.12 * rim, k * 0.95); }
    }
    c += u.sunCol.rgb * 6.0 * smoothstep(0.99955, 0.99985, s); return float4(c, 1);
}

// ---------- Ground

struct Soil { float3 a; float rough, sand, grass, tall; };
/// What is on the ground at a place. `px` is how wide a pixel is there.
static Soil soil(float3 p, float px, constant U &u, texture2d<float> A, texture2d<float> B, texture2d<float> noise) {
    float2 uv = (p.xz - u.map.xy) * u.map.zw; float4 e = A.sample(lin, uv, level(0)), b = B.sample(lin, uv, level(0)); int th = int(u.fwd.w);
    float4 big = noise.sample(rep, p.xz * 0.013, level(0)), mid = noise.sample(rep, p.xz * 0.09, level(max(log2(px * 23), 0.0))), fine = 0.5 * noise.sample(rep, float2(p.x * 0.55 + p.z * 0.61, p.z * 0.55 - p.x * 0.61), level(max(log2(px * 210), 0.0))) + 0.5 * noise.sample(rep, float2(p.x * 0.74 - p.z * 0.31, p.x * 0.31 + p.z * 0.74) * 0.61, level(max(log2(px * 125), 0.0)));
    float edge = (fine.g - 0.5) * 0.30, w = max(px, 0.05); float3 rough, deep, fairA, fairB, grn, sand;
    if (th == 0) { rough = float3(0.062, 0.112, 0.030); deep = float3(0.066, 0.096, 0.030); fairA = float3(0.100, 0.186, 0.050); fairB = float3(0.077, 0.150, 0.041); grn = float3(0.114, 0.214, 0.068); sand = float3(0.72, 0.63, 0.46); }
    else if (th == 1) { rough = float3(0.120, 0.140, 0.050); deep = float3(0.42, 0.205, 0.105); fairA = float3(0.098, 0.180, 0.056); fairB = float3(0.076, 0.146, 0.046); grn = float3(0.108, 0.208, 0.074); sand = float3(0.80, 0.62, 0.42); }
    else if (th == 3) { rough = float3(0.112, 0.128, 0.044); deep = float3(0.275, 0.205, 0.088); fairA = float3(0.114, 0.178, 0.056); fairB = float3(0.093, 0.152, 0.048); grn = float3(0.116, 0.206, 0.072); sand = float3(0.80, 0.72, 0.55); }
    else { rough = float3(0.068, 0.132, 0.036); deep = float3(0.070, 0.116, 0.036); fairA = float3(0.094, 0.194, 0.056); fairB = float3(0.073, 0.158, 0.047); grn = float3(0.104, 0.222, 0.076); sand = float3(0.83, 0.74, 0.57); }
    float play = min(min(e.x, e.y), e.w); Soil o; o.sand = 0; o.rough = 0.9;
    // Rough, getting wilder away from the fairway.
    float wild = th == 1 ? smoothstep(5.2, 7.2, play + (mid.r - 0.5) * 5) : smoothstep(6, 13, play + (mid.r - 0.5) * 8);
    float3 c = mix(rough, deep, wild); c *= 0.72 + 0.56 * mid.r; c *= 0.82 + 0.36 * big.r; c *= 0.80 + 0.40 * fine.g; if (th != 1) c = mix(c, c * float3(1.5, 1.22, 0.9), smoothstep(0.56, 0.86, big.g + mid.b * 0.4) * 0.45);
    if (th == 1) { c = mix(c, c * float3(0.70, 0.62, 0.58), wild * smoothstep(0.60, 0.72, fine.r * 0.6 + mid.r * 0.4)); c = mix(c, c * float3(1.18, 1.22, 1.24), wild * smoothstep(0.5, 0.8, big.r)); }
    o.tall = mix(0.055, th == 3 ? 0.21 : 0.125, wild) * (0.7 + 0.6 * mid.r); o.grass = th == 1 ? 1 - wild : 1;
    // Mown one way, then the other.
    float along = p.x * 0.42 + p.z * 0.907, across = p.x * 0.907 - p.z * 0.42, k = max(px * 0.8, 0.10); float st = smoothstep(-k, k, sin(across * 0.52) / 0.52 * 1.0), st2 = smoothstep(-k, k, sin(along * 0.52) / 0.52);
    float check = mix(st, abs(st - st2), 0.42);
    float f = 1 - smoothstep(-w, w, e.x + edge); float3 fc = mix(fairB, fairA, check) * (0.86 + 0.28 * fine.g) * (0.90 + 0.20 * big.r) * (0.93 + 0.14 * mid.g); c = mix(c, fc, f); o.tall = mix(o.tall, 0.016, f); o.grass = mix(o.grass, 1.0, f);
    float tee = 1 - smoothstep(-w, w, e.w); float3 tc = mix(fairA, grn, 0.5) * (0.94 + 0.12 * step(0.5, fract(p.x * 0.5))) * (0.90 + 0.2 * fine.g); c = mix(c, tc, tee); o.tall = mix(o.tall, 0.008, tee);
    float fr = 1 - smoothstep(-w, w, e.y - 1.6 + edge); c = mix(c, mix(fairB, grn, 0.45) * (0.90 + 0.20 * fine.g), fr); o.tall = mix(o.tall, 0.010, fr);
    float g = 1 - smoothstep(-w, w, e.y); float gx = smoothstep(-k, k, sin(across * 1.75) / 1.75), gy = smoothstep(-k, k, sin(along * 1.75) / 1.75); float3 gc = grn * (0.95 + 0.075 * gx + 0.05 * gy) * (0.94 + 0.12 * fine.g) * (0.95 + 0.1 * mid.r); c = mix(c, gc, g); o.tall = mix(o.tall, 0, g); o.rough = mix(o.rough, 0.75, g);
    // Sand, raked, with a dark cut edge under a lip of grass.
    float bk = 1 - smoothstep(-w, w, e.z + edge * 0.8); float3 sc = sand * (0.86 + 0.18 * fine.g) * (0.93 + 0.12 * mid.r); float lip = smoothstep(0.75, 0.05, e.z) * (1 - bk); c *= 1 + 0.16 * lip - 0.50 * smoothstep(0.16, 0.0, e.z + edge * 0.8) * (1 - bk); o.tall = max(o.tall, 0.075 * lip * (0.6 + 0.8 * fine.g)); sc *= mix(0.34, 1.0, smoothstep(0.03, -0.20, e.z + edge * 0.6)) * mix(0.74, 1.0, smoothstep(0.0, -1.3, e.z)); c = mix(c, sc, bk); o.sand = bk; o.tall *= 1 - bk; o.grass *= 1 - bk;
    // Shore.
    bool sea = u.grid.w > 0.5; float up = p.y - u.wind.z; if (up < 1.4) { float sh = sea ? 1 - smoothstep(0.62, 0.98, up + (mid.r - 0.5) * 0.5) : 1 - smoothstep(0.10, 0.32, up + (mid.r - 0.5) * 0.2); sh *= 1 - max(max(f, g), max(tee, bk)); float3 mud = !sea ? float3(0.10, 0.085, 0.05) : sand; c = mix(c, mud * (0.85 + 0.25 * fine.g) * mix(0.50, 1.0, smoothstep(0.05, 0.40, up)), sh); o.sand = max(o.sand, sh * (!sea ? 0.3 : 1.0)); o.tall *= 1 - sh; o.grass *= 1 - sh; }
    o.a = c * b.z; return o;
}
static float3 lightGround(float3 a, float3 n, float3 p, float rough, float sheen, float ao, float2 px, int taps, constant U &u, depth2d<float> sA, depth2d<float> sB) {
    float3 V = normalize(u.cam.xyz - p), L = u.sun.xyz, H = normalize(V + L); float sh = min(shadeA(sA, u.shA, p + n * 0.10, 0.0012, 0.0010, px, taps), shadeA(sB, u.shB, p + n * 0.004, 0.0010, 0.0040, px, taps));
    float nl = saturate(dot(n, L)), nh = saturate(dot(n, H)), r2 = rough * rough, d = nh * nh * (r2 * r2 - 1) + 1, sp = r2 * r2 / (3.14 * d * d) * 0.012 * (1 - rough * 0.6);
    float back = pow(saturate(dot(V, -L)), 4.0) * 0.35 * sheen;      // grass glows a little with the sun behind it
    return a * (u.sunCol.rgb * sh * (nl * 0.318 + back * 0.12) + around(n, u) * 0.40 * ao) + u.sunCol.rgb * sp * nl * sh;
}
static float3 intoCup(float3 p, float3 d, constant U &u) {
    const float R = 0.068, H = 0.105; float2 q = p.xz * min(1.0, 0.999 * R / max(length(p.xz), 1e-5)); float A = max(dot(d.xz, d.xz), 1e-6), B = dot(q, d.xz), t = (-B + sqrt(max(B * B - A * (dot(q, q) - R * R), 0.0))) / A, tf = (-H - p.y) / min(d.y, -1e-4); bool floor_ = tf < t; t = min(t, tf);
    float3 o = float3(q.x, p.y, q.y), n, a; float3 ball = u.cup.xyz - u.pin.xyz; bool hit = false; if (u.cup.w > 0) { float3 e = o - ball; float b = dot(e, d), k = b * b - dot(e, e) + u.cup.w * u.cup.w; if (k > 0) { float s = -b - sqrt(k); if (s < t && s > -0.05) { t = s; hit = true; } } }
    float3 w = o + d * t; if (hit) { n = normalize(w - ball); a = u.cupCol.rgb * 0.86; } else if (floor_) { n = float3(0, 1, 0); a = float3(0.30); } else { n = float3(-w.x, 0, -w.z) / R; a = w.y > -0.018 ? float3(0.085, 0.060, 0.032) : float3(0.74); }
    if (!hit && u.cup.w > 0) a *= smoothstep(0.7, 1.9, length(w - ball) / u.cup.w) * 0.6 + 0.4;
    float2 up = w.xz + u.sun.xz / max(u.sun.y, 0.05) * max(-w.y, 0.0); float lit = w.y > 0 ? 1.0 : 1 - smoothstep(R * 0.94, R * 1.02, length(up)); float deep = saturate(-w.y / H);
    return a * (u.sunCol.rgb * lit * saturate(dot(n, u.sun.xyz)) * 0.318 + around(normalize(n + float3(0, 0.6, 0)), u) * 0.42 * mix(0.85, 0.34, deep));
}
struct GV { float4 clip [[position]]; float3 w; };
vertex GV groundV(uint i [[vertex_id]], const device float *H [[buffer(0)]], constant U &u [[buffer(2)]]) { uint n = uint(u.grid.x); float3 p = float3(u.map.x + float(i % n), H[i], u.map.y + float(i / n)); return { u.vp * float4(p, 1), p }; }
fragment float4 groundF(GV i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> noise [[texture(0)]], texture2d<float> A [[texture(1)]], texture2d<float> B [[texture(2)]], depth2d<float> sA [[texture(3)]], depth2d<float> sB [[texture(4)]], texture2d<float> turf [[texture(6)]]) {
    float px = max(length(dfdx(i.w.xz)), length(dfdy(i.w.xz))), dist = distance(i.w, u.cam.xyz); Soil s = soil(i.w, px, u, A, B, noise); float2 uv = (i.w.xz - u.map.xy) * u.map.zw; float4 b = B.sample(lin, uv); float3 n = normalize(float3(-b.x, 1, -b.y));
    // Grass and sand close by: every stalk and grain, at two sizes so that it never looks tiled.
    if (px < 0.22) { constexpr sampler fineS(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4)); float2 g = i.w.xz; float2x2 T = float2x2(0.83, 0.56, -0.56, 0.83); float cut = smoothstep(0.045, 0.012, s.tall), tee = 1 - smoothstep(0.004, 0.012, s.tall);
        float4 t1 = turf.sample(fineS, g * mix(0.80, 1.5, cut)), t2 = turf.sample(fineS, T * g * mix(0.33, 0.62, cut) + 0.37); float blade = mix(t1.r * 0.62 + t2.r * 0.38, t1.g * 0.62 + t2.g * 0.38, cut) * 2, grain = t1.b + t2.b;
        float keep = mix(1.0, 0.70, cut) * (1 - 0.45 * tee) * smoothstep(0.22, 0.12, px); grain = mix(1.0, grain, smoothstep(0.22, 0.12, px)); float3 tip = mix(s.a, s.a * float3(1.30, 1.14, 0.80), 0.55 * saturate(blade - 1)); float3 gr = tip * max(1 + (blade - 1) * keep, 0.12); gr = mix(gr, float3(0.30, 0.24, 0.115) * (0.5 + 0.9 * dot(s.a, float3(3))), t2.a * 0.45 * smoothstep(0.22, 0.12, px) * (1 - cut) * s.grass);
        s.a = mix(mix(s.a * (1 + (grain - 1) * 0.45), gr, s.grass), s.a * (1 + (grain - 1) * 0.55), s.sand); }
    // Little lumps, and rake lines in the sand.
    float near = saturate(1.2 - dist / 38), e = 0.06; float2 q = i.w.xz; const float2x2 R = float2x2(0.55, 0.23, -0.23, 0.55), R2 = float2x2(0.34, -0.71, 0.71, 0.34);
    #define LUMP(q) (noise.sample(rep, R * (q)).g * 0.5 + noise.sample(rep, R2 * (q)).g * 0.5)
    if (near > 0) { float h0 = LUMP(q), hx = LUMP(q + float2(e, 0)), hz = LUMP(q + float2(0, e)); float lump = mix(clamp(s.tall * 5, 0.05, 0.5), 0.35, s.sand) * near;
    n = normalize(n - float3(hx - h0, 0, hz - h0) * lump * 1.6); }
    if (s.sand > 0.3) { float r = cos((q.x * 0.8 + q.y * 0.6 + noise.sample(rep, q * 0.05).r * 6) * 26) * saturate(1.5 - px * 24); n = normalize(n + float3(0.8, 0, 0.6) * r * 0.24 * s.sand); }
    float3 c = lightGround(s.a, n, i.w, s.rough, s.grass, b.z, i.clip.xy, dist < 30 ? 12 : dist < 90 ? 7 : 4, u, sA, sB);
    // The cup: the eye looks down into it, at the liner, the bottom and the ball.
    float2 o = i.w.xz - u.pin.xz; float r = length(o); if (r < 0.12) { float in = 1 - smoothstep(0.068 - px, 0.068 + px, r); if (in > 0) c = mix(c, intoCup(float3(o.x, min(i.w.y - u.pin.y, 0.0), o.y), normalize(i.w - u.cam.xyz), u), in); c *= 1 - 0.35 * (1 - in) * smoothstep(0.078, 0.068, r); }
    // How the green leans: little arrows run downhill, longer, brighter and faster where it is steeper.
    if (u.pin.w > 0.01) {
        float edge = A.sample(lin, uv).y, in = smoothstep(0.15, -0.5, edge) * u.pin.w * saturate(1.7 - dist / 17); if (in > 0.01) {
            float3 cool = float3(0.36, 0.86, 1.0), warm = float3(1.0, 0.80, 0.22), hot = float3(1.0, 0.27, 0.12); float here = length(b.xy); float3 wash = mix(cool, mix(warm, hot, smoothstep(0.022, 0.042, here)), smoothstep(0.006, 0.022, here));
            c = mix(c, c * 0.80 + wash * 0.10, 0.75 * in * smoothstep(0.003, 0.014, here));
            const float S = 0.72; float row = floor(q.y / S); float2 cell = float2(floor(q.x / S + 0.5 * fract(row * 0.5) * 2.0), row), mid = (cell + 0.5 - float2(0.5 * fract(row * 0.5) * 2.0, 0)) * S;
            float2 g = B.sample(lin, (mid - u.map.xy) * u.map.zw, level(0)).xy; float st = length(g), k = smoothstep(0.004, 0.034, st), aa = max(px * 1.1, 0.004); float2 dir = st > 1e-5 ? -g / st : float2(0, 1), l = q - mid; float al = dot(l, dir), ac = abs(dot(l, float2(-dir.y, dir.x)));
            float ph = fract(u.cam.w * (0.22 + 0.85 * k) + hash(cell + 3.7)), at = mix(-0.22, 0.24, ph), wide = mix(0.050, 0.115, k), w = mix(0.011, 0.021, k), show = sin(ph * 3.14159) * smoothstep(0.0025, 0.007, st) * saturate(1.5 - px * 22);
            float d = abs(al - at + ac * 0.85), arrow = (1 - smoothstep(w, w + aa, d)) * (1 - smoothstep(wide, wide + aa, ac)), dark = (1 - smoothstep(w, w * 3.2 + aa, d)) * (1 - smoothstep(wide, wide * 1.35 + aa, ac)), tail = (1 - smoothstep(w * 0.7, w * 0.7 + aa, ac)) * smoothstep(at - 0.04 - 0.22 * k, at, al) * step(al, at) * k;
            float3 col = mix(cool, mix(warm, hot, smoothstep(0.022, 0.042, st)), smoothstep(0.006, 0.022, st)); c *= 1 - 0.42 * dark * show * in; c = mix(c, col * 1.7, max(arrow, tail * 0.55) * show * in);
            float still = (1 - smoothstep(0.014, 0.014 + aa, length(l))) * smoothstep(0.007, 0.0025, st); c = mix(c, float3(1.1), still * 0.6 * in);
        }
    }
    return float4(haze(c, i.w, u), 1);
}

// Blades of grass round the player.
struct BV { float4 clip [[position]]; float3 w, a; float t; float gl; };
struct Blade { packed_float3 p; float tall; packed_float3 a; float r1, r2, r3; };
/// Picks the tufts that can be seen and works out the ground under each one once. They are then drawn by `bladeV`.
kernel void bladeK(uint2 k [[thread_position_in_grid]], const device float *H [[buffer(0)]], device Blade *out [[buffer(1)]], constant U &u [[buffer(2)]], device atomic_uint *args [[buffer(3)]], constant uint &room [[buffer(4)]], texture2d<float> noise [[texture(0)]], texture2d<float> A [[texture(1)]], texture2d<float> B [[texture(2)]]) {
    const int N = 250; const float gap = 0.074; int2 c = int2(k) - N / 2 + int2(floor(u.grid.yz / gap)); float2 id = float2(c);
    float r1 = hash(id + 0.37), r2 = hash(id + 7.7), r3 = hash(id + 3.1); float2 q = (id + float2(r1, r2)) * gap; float out_ = length(q - u.grid.yz); if (out_ > 9.2 || length(q - u.pin.xz) < 0.09) return;
    float2 g = clamp(q - u.map.xy, 0.0, 1.0 / u.map.zw - 1.001); uint n = uint(u.grid.x), i = uint(g.y) * n + uint(g.x); float2 f = fract(g);
    float h = f.x > f.y ? H[i] + (H[i + 1] - H[i]) * f.x + (H[i + n + 1] - H[i + 1]) * f.y : H[i] + (H[i + n] - H[i]) * f.y + (H[i + n + 1] - H[i + n]) * f.x;
    float3 p = float3(q.x, h, q.y); float4 s4 = u.vp * float4(p + float3(0, 0.05, 0), 1); if (s4.w < 0.05 || abs(s4.x) > s4.w + 0.3 || abs(s4.y) > s4.w + 0.3 || distance(p, u.cam.xyz) < 0.35) return;
    Soil s = soil(p, 0.03, u, A, B, noise); float tall = s.tall * (0.55 + 0.75 * r3) * s.grass * smoothstep(9.2, 6.0, out_); if (tall < 0.0105) return;
    uint at = atomic_fetch_add_explicit(&args[1], 1, memory_order_relaxed); if (at >= room) return; out[at] = { p, tall, s.a, r1, r2, r3 };
}
vertex BV bladeV(uint v [[vertex_id]], uint k [[instance_id]], const device Blade *I [[buffer(0)]], constant U &u [[buffer(2)]]) {
    BV o; Blade q = I[k]; float3 p = q.p, sa = q.a; float tall = q.tall, r2 = q.r2, dist = distance(p, u.cam.xyz);
    // Each stalk is a bent strip that comes to a point. Three stand together.
    uint b = v / 5, w = v % 5; float a = q.r1 * 6.28 + b * 2.1 + q.r3, bend = (0.35 + 0.5 * r2) * tall; float2 d = float2(cos(a), sin(a)), sd = float2(-d.y, d.x); const float T[5] = { 0, 0, 0.55, 0.55, 1 }, S[5] = { -1, 1, -1, 1, 0 };
    float t = T[w], wide = max(0.0022, dist * 0.00055) * (1 - t * 0.55) * (tall > 0.03 ? 1.5 : 1.15); float2 sway = u.wind.xy * 0.012 * tall * 8 * sin(u.cam.w * 2.1 + p.x * 0.8 + p.z * 0.6) * t * t; p.xz += d * (0.02 * (float(b) + r2)) + d * bend * t * t + sd * S[w] * wide + sway; p.y += tall * t * (1 - 0.18 * t);
    o.w = p; o.clip = u.vp * float4(p, 1); o.a = mix(sa, sa * float3(1.25, 1.10, 0.80), t * r2) * mix(0.42, 1.34, t) * (0.80 + 0.4 * fract(q.r1 * 7.3 + float(b) * 0.37)); o.t = t; o.gl = q.r3; return o;
}
fragment float4 bladeF(BV i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> B [[texture(2)]], depth2d<float> sA [[texture(3)]], depth2d<float> sB [[texture(4)]]) {
    float4 b = B.sample(lin, (i.w.xz - u.map.xy) * u.map.zw); float3 n = normalize(float3(-b.x, 1, -b.y)); return float4(haze(lightGround(i.a, n, i.w, 0.7, 1.6, b.z * (0.45 + 0.55 * i.t), i.clip.xy, 3, u, sA, sB), i.w, u), 1);
}

// ---------- Things

static float3 bend(float3 p, float3 l, float seed, float leafy, constant U &u) { float t = u.cam.w, k = u.wind.w * saturate(l.y / 9) ; p.xz += (u.wind.xy + 0.001) * 0.012 * k * l.y * (0.6 + 0.4 * sin(t * 1.1 + seed)) ; p += leafy * u.wind.w * 0.035 * float3(sin(t * 2.3 + l.y * 2 + seed), sin(t * 3.1 + l.x * 3), cos(t * 2.7 + l.z * 2 + seed)); return p; }
vertex V2F plantV(uint i [[vertex_id]], uint k [[instance_id]], const device Vert *v [[buffer(0)]], const device Inst *I [[buffer(1)]], constant U &u [[buffer(2)]]) {
    V2F o; float3 l = v[i].p, n = v[i].n; Inst q = I[k]; float c = cos(q.look.x), s = sin(q.look.x); float3 p = float3(c * l.x + s * l.z, l.y, c * l.z - s * l.x) * q.at.w + q.at.xyz; o.m = v[i].m; p = bend(p, l, q.look.w, o.m >= 2 && o.m <= 4 ? 1.0 : 0.0, u);
    o.w = p; o.l = l; o.n = float3(c * n.x + s * n.z, n.y, c * n.z - s * n.x); o.uv = v[i].uv; o.col = float4(v[i].c) / 255; o.tint = q.look.y; o.clip = u.vp * float4(p, 1); return o;
}
vertex V2F thingV(uint i [[vertex_id]], const device Vert *v [[buffer(0)]], constant float4x4 &M [[buffer(1)]], constant U &u [[buffer(2)]]) {
    V2F o; float3 l = v[i].p, n = v[i].n; o.m = v[i].m; o.uv = v[i].uv; if (o.m == 8) { float t = l.x / 0.62, a = sin(t * 7 - u.cam.w * 7.5) * 0.05 * t + sin(t * 4 - u.cam.w * 4.3 + l.y * 5) * 0.03 * t; l.z += a; l.y -= t * t * 0.06; n = normalize(float3(-0.35 * cos(t * 7 - u.cam.w * 7.5) * t, 0, 1)); }
    o.w = (M * float4(l, 1)).xyz; o.l = l; o.n = normalize((M * float4(n, 0)).xyz); o.col = float4(v[i].c) / 255; o.tint = 0; o.clip = u.vp * float4(o.w, 1); return o;
}
struct SV { float4 clip [[position]]; float2 uv; float m [[flat]]; };
vertex SV plantShadowV(uint i [[vertex_id]], uint k [[instance_id]], const device Vert *v [[buffer(0)]], const device Inst *I [[buffer(1)]], constant float4x4 &S [[buffer(2)]]) { float3 l = v[i].p; Inst q = I[k]; float c = cos(q.look.x), s = sin(q.look.x); return { S * float4(float3(c * l.x + s * l.z, l.y, c * l.z - s * l.x) * q.at.w + q.at.xyz, 1), v[i].uv, v[i].m }; }
vertex SV thingShadowV(uint i [[vertex_id]], const device Vert *v [[buffer(0)]], constant float4x4 &M [[buffer(1)]], constant float4x4 &S [[buffer(2)]]) { return { S * (M * float4(v[i].p, 1)), v[i].uv, v[i].m }; }
static float2 cellUV(float m, float2 uv) { float k = m == 2 ? 0 : m == 3 ? 1 : m == 4 ? 2 : 3; return float2((k + clamp(uv.x, 0.004, 0.996)) / 4, uv.y); }
fragment void shadowF(SV i [[stage_in]], texture2d<float> leaf [[texture(0)]]) { bool card = (i.m >= 2 && i.m <= 4) || i.m == 12; if (card && leaf.sample(lin, cellUV(i.m, i.uv)).a < 0.45) discard_fragment(); }

fragment float4 thingF(V2F i [[stage_in]], bool front [[front_facing]], constant U &u [[buffer(2)]], texture2d<float> noise [[texture(0)]], texture2d<float> leaf [[texture(1)]], depth2d<float> sA [[texture(3)]], depth2d<float> sB [[texture(4)]], texture2d<float> flag [[texture(5)]]) {
    float3 V = u.cam.xyz - i.w; float dist = length(V); V /= dist; float3 n = normalize(i.n), a = pow(i.col.rgb, 2.2), L = u.sun.xyz; int m = int(i.m + 0.5); float rough = 0.8, metal = 0, thru = 0, cover = 1, ao = 1; float2 px = i.clip.xy;
    if (m == 9) return float4(a * 1.6, 1) * i.col.a;      // lines and sparks, already the right colour
    bool card = (m >= 2 && m <= 4) || m == 12;
    if (card) {
        float2 uv = cellUV(i.m, i.uv); float4 t = leaf.sample(lin, uv); float fw = max(fwidth(t.a), 0.02); cover = saturate((t.a - mix(0.44, 0.30, saturate(dist / 160))) / fw + 0.5) * smoothstep(0.9, 2.6, dist); if (cover < 0.02) discard_fragment();
        float3 tone = m == 2 ? mix(float3(0.56, 0.64, 0.44), float3(1.02, 0.80, 0.40), smoothstep(0.62, 1.0, i.tint) * 0.6) : m == 3 ? mix(float3(0.92, 0.94, 0.66), float3(1.25, 1.12, 0.66), i.tint) : m == 4 ? float3(0.80, 0.82, 0.50) : u.fwd.w == 1 ? mix(float3(0.92, 0.90, 0.66), float3(0.72, 0.84, 0.54), i.tint) : u.fwd.w == 3 ? mix(float3(0.50, 0.58, 0.34), float3(1.35, 1.05, 0.22), smoothstep(0.45, 0.9, i.tint) * 0.75) : float3(0.58, 0.66, 0.42);
        a = t.rgb * a * tone * (0.82 + 0.36 * i.tint); thru = 0.55; rough = 0.62; if (dot(n, V) < 0) n = normalize(n - V * dot(n, V) * 1.2);
ao = m == 4 ? 0.85 : i.col.a; a *= mix(0.62, 1.0, ao);      // shade deep in the crown, worked out when the tree was made
    } else {
        if (dot(n, V) < 0 && m != 7 && m != 13) n = -n;
        if (m == 1) { float2 q = float2(i.uv.x * 2, i.l.y * 0.16); float k = noise.sample(rep, q).g; a *= 0.40 + 1.15 * k; rough = 0.95; ao = i.col.a * (0.45 + 0.55 * smoothstep(0.0, 1.6, i.l.y)); }
        else if (m == 5) { metal = 1; rough = 0.24 + 0.12 * noise.sample(rep, i.l.xz * 9 + i.l.y).a; }
        else if (m == 6) { rough = 0.16; }
        else if (m == 14) {      // a club face: milled steel with grooves
            metal = 1; bool wood = i.col.a < 0.75; float w = max(fwidth(i.l.y), 1e-5), step = wood ? 0.0056 : 0.0036, g = abs(fract(i.l.y / step) - 0.5) * step, x = abs(i.l.x + (wood ? -0.002 : 0.002)), soft = max(fwidth(i.l.x), 1e-5);
            float zone = wood ? smoothstep(0.012 - soft, 0.012 + soft, x) * smoothstep(0.034 + soft, 0.034 - soft, x) : smoothstep(0.0265 + soft, 0.0265 - soft, x) * smoothstep(0.041, 0.040, i.l.y); float line = smoothstep(0.00034 + w, 0.00034 - w * 0.3, g) * zone * smoothstep(0.0060, 0.0068, i.l.y) * saturate(1.5 - w / 0.0014);
            float grain = noise.sample(rep, float2(i.l.x * 2.5, i.l.y * 85)).a; rough = mix(0.40, 0.50, wood ? 0.0 : zone) + 0.12 * grain; a *= (0.86 + 0.24 * grain) * mix(1.0, 0.82, wood ? 0.0 : zone) * (1 - 0.86 * line); rough = mix(rough, 0.9, line); }
        else if (m == 15) {      // woven carbon under lacquer
            float2 q = i.l.xz / 0.0036 + i.l.y * 60; float w = max(fwidth(q.x), fwidth(q.y)); float2 c = floor(q); bool over = fmod(abs(c.x + c.y), 2.0) < 1; float2 f = fract(q) - 0.5; float bow = 1 - 1.6 * (over ? f.x * f.x : f.y * f.y), k = (over ? 1.35 : 0.62) * bow; a *= mix(k * 1.25, 1.0, saturate(w * 1.3 - 0.35)); rough = 0.13; }
        else if (m == 16) {      // rubber, cut in small diamonds
            float2 q = float2(i.uv.x * 18, i.l.y * 150); float d = max(abs(fract(q.x + q.y) - 0.5), abs(fract(q.x - q.y) - 0.5)), w = max(fwidth(q.x), fwidth(q.y)); a *= mix(mix(1.5, 0.45, smoothstep(0.34, 0.46, d)), 1.0, saturate(w * 1.5 - 0.3)); rough = 0.72; }
        else if (m == 7) {       // dimples: a spiral of small dents
            rough = 0.28; float3 d = normalize(i.l); float N = 330, y = d.y, id = round((1 - y) * 0.5 * N), best = 9; float3 at = d; for (int k = -21; k <= 21; k++) { float j = clamp(id + k, 0.0, N); float yy = 1 - 2 * j / N, rr = sqrt(max(1 - yy * yy, 0.0)), an = j * 2.3999632; float3 q = float3(rr * cos(an), yy, rr * sin(an)); float e = distance(q, d); if (e < best) { best = e; at = q; } }
            float dent = smoothstep(0.098, 0.060, best) * saturate(1.6 - dist / 7); n = normalize(n + normalize(d - at + 1e-5) * smoothstep(0.0, 0.085, best) * -0.42 * dent); a = mix(float3(0.86), a, 0.0) ; ao = 1 - 0.15 * dent; }
        else if (m == 8) { a = flag.sample(lin, float2(clamp(i.uv.x, 0.004, 0.996), clamp(i.uv.y, 0.004, 0.996))).rgb; thru = 0.6; }
        else if (m == 10) { float k = noise.sample(rep, i.w.xz * 0.21 + i.w.y * 0.3).r, b = noise.sample(rep, float2(0.3, i.w.y * 0.5)).r; a *= (0.6 + 0.6 * k) * (0.75 + 0.5 * b); rough = 0.92; ao = saturate(0.55 + i.l.y); }
        else if (m == 11) { a *= 0.75 + 0.4 * noise.sample(rep, float2(i.uv.x * 6, i.l.y * 0.4)).g; rough = 0.7; ao = saturate(0.6 + i.l.y * 0.4); }
        else if (m == 13) {     // the country beyond the course
            float3 p = i.w; float4 big = noise.sample(rep, p.xz * 0.0031), mid = noise.sample(rep, p.xz * 0.021) * 0.5 + noise.sample(rep, float2(p.x * 0.8 - p.z * 0.6, p.x * 0.6 + p.z * 0.8) * 0.0083) * 0.5, fine = noise.sample(rep, float2(p.x * 0.7 + p.z * 0.71, p.z * 0.7 - p.x * 0.71) * 0.13) * 0.5 + noise.sample(rep, float2(p.x * 0.3 - p.z * 0.95, p.x * 0.95 + p.z * 0.3) * 0.047) * 0.5; rough = 1; float3 g = n;
            if (u.fwd.w != 1) { a = mix(u.fwd.w == 3 ? float3(0.095, 0.105, 0.036) : float3(0.030, 0.062, 0.018), u.fwd.w == 3 ? float3(0.225, 0.175, 0.075) : float3(0.066, 0.108, 0.030), mid.r); if (u.grid.w > 0.5) a = mix(float3(0.62, 0.54, 0.40), a, smoothstep(0.5, 1.8, p.y - u.wind.z + mid.r)); a = a * (0.45 + 1.1 * fine.g) * (0.75 + 0.5 * big.r); n = normalize(n + float3(fine.r - 0.5, 0, fine.g - 0.5) * 1.3); }
            else { float steep = 1 - smoothstep(0.72, 0.92, g.y), y = p.y * 0.055 + mid.r * 0.16, band = noise.sample(rep, float2(0.31, y)).r, thin = noise.sample(rep, float2(0.77, y * 4.2)).r; float3 rock = mix(float3(0.36, 0.125, 0.060), float3(0.62, 0.32, 0.185), smoothstep(0.35, 0.65, band)) * (0.68 + 0.6 * thin) * (0.8 + 0.4 * noise.sample(rep, float2(p.x + p.z, p.y * 0.3) * 0.07).g); float4 b0 = noise.sample(rep, p.xz * 0.013), m0 = noise.sample(rep, p.xz * 0.09), f0 = noise.sample(rep, p.xz * 0.9); float3 flat = float3(0.42, 0.205, 0.105) * (0.72 + 0.56 * m0.r) * (0.82 + 0.36 * b0.r) * (0.72 + 0.56 * f0.g); flat = mix(flat, flat * float3(0.70, 0.62, 0.58), smoothstep(0.60, 0.72, f0.r * 0.6 + m0.r * 0.4)); flat = mix(flat, flat * float3(1.18, 1.22, 1.24), smoothstep(0.5, 0.8, b0.r)); a = mix(flat, rock, steep); }
        }
    }
    float sh = m == 13 ? 1.0 : shadeA(sA, u.shA, i.w + n * (card ? 0.25 : 0.05), 0.0014, 0.0011, px, 3); if ((m >= 5 && m <= 8) || m >= 14) sh = min(sh, shadeA(sB, u.shB, i.w + n * 0.006, 0.0014, 0.0030, px, 3));
    float3 H = normalize(V + L); float nl = dot(n, L), l = saturate(nl), nv = max(dot(n, V), 1e-3), nh = saturate(dot(n, H)), r2 = rough * rough, al = r2 * r2, d = nh * nh * (al - 1) + 1, D = al / (3.14159 * d * d), vis = 0.25 / max(mix(l * nv, 1.0, r2 * 0.5), 0.02); float3 f0 = mix(float3(0.04), a, metal), F = f0 + (1 - f0) * pow(1 - saturate(dot(V, H)), 5.0);
    float3 c = u.sunCol.rgb * sh * (l * (a * (1 - metal) * 0.318 + min(D * vis, 12.0) * F * (card ? 0.35 : 1.0)) + a * thru * float3(1.15, 1.1, 0.6) * 0.22 * (card ? ao : 1.0) * (saturate(-nl) + pow(saturate(dot(V, -L)), 3.0) * 1.1)); c += a * (1 - metal) * around(n, u) * 0.42 * ao;
    float3 R = reflect(-V, n); float3 env = R.y > 0 ? sky(R, u) : around(R, u); if (!card) c += env * mix(around(n, u) / max(env, 0.01) , float3(1), 1 - rough) * (f0 + (1 - f0) * pow(1 - nv, 5.0) * (1 - rough)) * (metal > 0 ? 0.8 : (1 - rough)) * ao;
    if (card) { if (m == 12) cover *= 1; }
    return float4(haze(c, i.w, u), card ? cover : 1);
}

// ---------- Water

struct WV { float4 clip [[position]]; float3 w; };
vertex WV waterV(uint i [[vertex_id]], constant float4 *q [[buffer(0)]], constant U &u [[buffer(2)]]) { float3 p = float3(q[i].x, u.wind.z, q[i].y); return { u.vp * float4(p, 1), p }; }
fragment float4 waterF(WV i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> noise [[texture(0)]], texture2d<float> G [[texture(1)]], depth2d<float> sA [[texture(3)]]) {
    float2 q = i.w.xz, uv = (q - u.map.xy) * u.map.zw; float t = u.cam.w; float3 V = u.cam.xyz - i.w; float dist = length(V); V /= dist; bool sea = u.grid.w > 0.5; float k = sea ? 1 : 0.42;
    float2 a = noise.sample(rep, q * 0.055 + float2(t * 0.012, t * 0.007)).rg * 0.55 + noise.sample(rep, float2(q.x * 0.8 - q.y * 0.6, q.x * 0.6 + q.y * 0.8) * 0.0173 + t * 0.003).rg * 0.45, b = noise.sample(rep, float2(q.x * 0.5 + q.y * 0.87, q.y * 0.5 - q.x * 0.87) * 0.13 - float2(t * 0.021, -t * 0.013)).rg, c = noise.sample(rep, q * 0.51 + float2(-t * 0.05, t * 0.04)).rg; float calm = 1 / (1 + dist * 0.010); a = mix(float2(0.5), a, 1 / (1 + dist * 0.0022)); b = mix(float2(0.5), b, calm);
    float3 n = normalize(float3((a.x + b.y * 0.8 + c.x * 0.5 * calm - 1.15) * 0.30 * k, 1, (a.y + b.x * 0.8 + c.y * 0.5 * calm - 1.15) * 0.30 * k) ); n = normalize(mix(float3(0, 1, 0), n, 0.35 + 0.65 * calm));
    bool in = all(uv > 0) && all(uv < 1); float deep = in ? u.wind.z - G.sample(lin, uv).r : 6; if (sea) { float2 o = abs(uv - 0.5) * 2; deep = mix(deep, 6.0, smoothstep(0.86, 0.99, max(o.x, o.y))); }
    float3 R = reflect(-V, n); R.y = abs(R.y); float3 sk = sky(R, u); if (!sea && u.fwd.w != 3) sk = mix(float3(0.030, 0.050, 0.018) * u.sunCol.rgb * 0.18, sk, smoothstep(0.10, 0.30, R.y + (a.x - 0.5) * 0.10));      // trees stand round the ponds
    float fr = 0.02 + 0.98 * pow(1 - saturate(dot(n, V)), 5.0), sh = shadeA(sA, u.shA, i.w, 0.0012, 0.0014, i.clip.xy, 3);
    float3 light = u.sunCol.rgb * saturate(u.sun.y) * 0.318 * mix(0.35, 1.0, sh) + u.zenith.rgb * 0.35; float3 shallow = sea ? float3(0.20, 0.62, 0.56) : float3(0.10, 0.14, 0.07), dark = sea ? float3(0.004, 0.085, 0.16) : float3(0.012, 0.030, 0.022);
    float3 body = mix(shallow, dark, 1 - exp(-max(deep, 0.0) * (sea ? 0.55 : 1.4))) * light; float cover = saturate(1 - exp(-max(deep, 0.0) * (sea ? 1.5 : 3.2))); float3 H = normalize(V + u.sun.xyz); float gl = pow(saturate(dot(n, H)), 420.0) * 9 * sh;
    float3 col = mix(body, sk, fr); float al = max(cover, fr); if (sea) { float w = sin(deep * 3.4 + t * 1.1 + a.x * 7) * 0.5 + 0.5, foam = smoothstep(0.75, 0.0, deep) * smoothstep(0.35, 0.8, w * 0.6 + c.x * 0.6) + smoothstep(0.16, 0.02, deep); foam = saturate(foam) * step(0, deep); col = mix(col, light * 0.95, foam * 0.8); al = max(al, foam * 0.8); }
    return float4(haze(col + u.sunCol.rgb * gl * 0.25, i.w, u), al);
}

// ---------- Finish

fragment float4 smallF(Full i [[stage_in]], texture2d<float> s [[texture(0)]]) { constexpr sampler l(filter::linear, address::clamp_to_edge); float2 p = 1.0 / float2(s.get_width(), s.get_height()); float3 c = 0; for (int k = 0; k < 4; k++) c += min(s.sample(l, i.uv + p * (float2(k & 1, k >> 1) * 2 - 1)).rgb, 12.0); return float4(c / 4, 1); }
/// Ambient occlusion: how much of the open sky each spot is cut off from by what stands near it. Worked out from the depth of the picture.
static float deepAt(depth2d<float> z, float2 uv) { constexpr sampler p(filter::nearest, address::clamp_to_edge); return 0.12 / max(z.sample(p, uv), 1e-5); }
static float3 eyeAt(depth2d<float> z, float2 uv, constant U &u) { float2 n = float2(z.get_width(), z.get_height()); uv = (floor(uv * n + 0.001) + 0.5) / n; float d = deepAt(z, uv); return float3((uv.x * 2 - 1) * u.right.w, (1 - uv.y * 2) * u.up.w, -1) * d; }
fragment float4 aoF(Full i [[stage_in]], constant U &u [[buffer(2)]], depth2d<float> z [[texture(0)]]) {
    float2 t = 1.0 / float2(z.get_width(), z.get_height()); float3 P = eyeAt(z, i.uv, u); float d = -P.z; if (d > 420) return float4(1, saturate(d / 500), 0, 1);
    // The way the surface faces, from the nearer neighbour on each side so edges stay clean.
    float3 r = eyeAt(z, i.uv + float2(t.x, 0), u) - P, l = P - eyeAt(z, i.uv - float2(t.x, 0), u), a = eyeAt(z, i.uv - float2(0, t.y), u) - P, b = P - eyeAt(z, i.uv + float2(0, t.y), u);
    float3 n = normalize(cross(abs(r.z) < abs(l.z) ? r : l, abs(a.z) < abs(b.z) ? a : b)); float turn = ign(i.clip.xy) * 6.283, sum = 0;
    for (int ring = 0; ring < 2; ring++) {      // close contact first, then the wide soft shade under trees and banks
        float R = ring == 0 ? clamp(d * 0.030, 0.025, 0.8) : clamp(d * 0.17, 0.22, 6.0), sr = min(R / (d * u.up.w * 2), 0.16), got = 0; const int N = 7; float bias = 0.02 * R + d * 0.0012;
        for (int k = 0; k < N; k++) { float q = (k + 0.5) / N, an = turn + k * 2.3999632 + ring * 1.3; float2 o = float2(cos(an) * u.up.w / u.right.w, sin(an)) * sr * sqrt(q); float3 v = eyeAt(z, i.uv + o, u) - P; float vv = dot(v, v), vn = dot(v, n) - bias, f = max(1 - vv / (R * R * 1.6), 0.0); got += f * f * max(vn, 0.0) / sqrt(vv + 1e-6); }
        sum += got / N * (ring == 0 ? 2.1 : 2.7);
    }
    float ao = mix(0.10, 1.0, exp(-sum * 1.55)); return float4(mix(ao, 1.0, smoothstep(160.0, 420.0, d)), saturate(d / 500), 0, 1);
}
fragment float4 aoSoftF(Full i [[stage_in]], texture2d<float> s [[texture(0)]]) {
    constexpr sampler p(filter::nearest, address::clamp_to_edge); float2 t = 1.0 / float2(s.get_width(), s.get_height()), c = s.sample(p, i.uv).rg; float sum = c.r, w = 1;
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) { if (x == 0 && y == 0) continue; float2 q = s.sample(p, i.uv + float2(x, y) * t).rg; float k = exp(-float(x * x + y * y) * 0.16) * saturate(1 - abs(q.g - c.g) / (c.g * 0.06 + 0.00012)); sum += q.r * k; w += k; } return float4(sum / w, c.g, 0, 1);
}
fragment float4 finishF(Full i [[stage_in]], constant U &u [[buffer(2)]], texture2d<float> s [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float> ao [[texture(2)]], depth2d<float> z [[texture(3)]]) {
    constexpr sampler l(filter::linear, address::clamp_to_edge), p(filter::nearest, address::clamp_to_edge); float3 c = s.sample(l, i.uv).rgb;
    // The shade was worked out at half size: take it from the neighbours that are as far away as this spot.
    float d = saturate(deepAt(z, i.uv) / 500), sum = 0, w = 1e-4; float2 t = 1.0 / float2(ao.get_width(), ao.get_height()); for (int k = 0; k < 4; k++) { float2 q = ao.sample(p, i.uv + (float2(k & 1, k >> 1) - 0.5) * t).rg; float g = 1 / (0.0003 + abs(q.g - d)); sum += q.r * g; w += g; }
    float shade = d < 0.99 ? saturate(sum / w) : 1, bright = saturate(dot(c, float3(0.3, 0.6, 0.1)) * u.sunCol.w * 1.1); shade = mix(shade, 1.0, bright * 0.22); c *= mix(float3(shade), float3(1), (1 - shade) * float3(0.10, 0.16, 0.06));
    c = mix(c, b.sample(l, i.uv).rgb, 0.075);
    // Sun rays between the trees, when the sun is ahead.
    float4 sp = u.vp * float4(u.sun.xyz, 0); if (sp.w > 0.05) { float2 su = sp.xy / sp.w * float2(0.5, -0.5) + 0.5, step = (su - i.uv) / 14; float3 ray = 0; float2 q = i.uv + step * ign(i.clip.xy); float f = 1; for (int k = 0; k < 12; k++) { if (all(q > 0) && all(q < 1)) ray += max(b.sample(l, q).rgb - 0.55, 0.0) * f; f *= 0.92; q += step; } c += ray / 12 * u.sunCol.rgb * 0.05 * smoothstep(1.3, 0.1, length(su - i.uv)) * smoothstep(0.05, 0.4, sp.w); }
    float2 q = i.uv - 0.5; c *= 1 - dot(q, q) * 0.42; c *= u.sunCol.w;
    c = saturate((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14)); float g = dot(c, float3(0.2126, 0.7152, 0.0722)); { float leafy = saturate((c.g - max(c.r, c.b)) * 2.6); c = saturate(mix(float3(g), c, 1.06 - 0.36 * leafy)); c.r += 0.035 * leafy * c.g; }
    c = pow(c, 1 / 2.2); c = mix(c, c * c * (3 - 2 * c), 0.20); g = dot(c, float3(0.3, 0.6, 0.1)); c = saturate(c + mix(float3(-0.008, 0.000, 0.014), float3(0.014, 0.004, -0.012), smoothstep(0.1, 0.8, g))); return float4(c + (ign(i.clip.xy) - 0.5) / 255, 1);
}
