#include <metal_stdlib>
using namespace metal;

// The two objects that show time: an hourglass (a task) and a candle (free time). Both are ray-marched in one pass.
// Ported from design/maquette-calendrier.html. Output is premultiplied.

namespace timeobjects {

// Works with a > b too (the built-in one does not promise it).
static float soft(float a, float b, float x) {
    float k = clamp((x - a) / (b - a), 0.0, 1.0);
    return k * k * (3.0 - 2.0 * k);
}
static float3 soft3(float3 a, float3 b, float k) { return a + (b - a) * k; }

static float window(float3 d) {
    float a = soft(-.86, -.8, d.x) * soft(-.5, -.56, d.x) * soft(-.75, -.6, d.y) * soft(.8, .6, d.y);
    float b = soft(.72, .76, d.x) * soft(.9, .86, d.x) * soft(-.4, -.2, d.y) * soft(.7, .5, d.y) * .6;
    return a + b;
}

// MARK: Hourglass

struct Glass {
    float t, top, bottom, flow, dark;
    float3 tint, up;
};

static float radius(float y) {
    float a = abs(y);
    return .058 + .57 * soft(0., .6, a) * (1. - .2 * soft(.62, 1.04, a));
}
static float shell(float3 p) { return max((length(p.xz) - radius(p.y)) * .55, abs(p.y) - 1.02); }
static float caps(float3 p) {
    p.y = abs(p.y) - 1.07;
    float2 d = float2(length(p.xz) - .6, abs(p.y) - .03);
    return min(max(d.x, d.y), 0.) + length(max(d, float2(0.))) - .04;
}
static float sand(float3 p, thread const Glass &w) {
    float q = length(p.xz);
    float b = max((q - radius(p.y) + .05) * .55, abs(p.y) - 1.);
    float a = max(max(b, (dot(p - float3(0., .5, 0.), w.up) - w.top + w.flow * .13 * exp(-q * q * 16.)) * .8), -p.y);
    float d = max(max(b, (dot(p + float3(0., .5, 0.), w.up) - w.bottom - w.flow * (.12 - .42 * q)) * .8), p.y);
    float s = w.flow > .5 ? max(q - .015 - .004 * sin(p.y * 60. + w.t * 26.), max(p.y - .12, -1. - p.y)) : 1.;
    return min(min(a, d), s);
}
static float grain(float3 p) { return fract(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }

constant float2 e = float2(.004, -.004);

static float3 sandNormal(float3 p, thread const Glass &w) {
    return normalize(e.xyy * sand(p + e.xyy, w) + e.yyx * sand(p + e.yyx, w) + e.yxy * sand(p + e.yxy, w)
                     + e.xxx * sand(p + e.xxx, w));
}
static float3 shellNormal(float3 p) {
    return normalize(e.xyy * shell(p + e.xyy) + e.yyx * shell(p + e.yyx) + e.yxy * shell(p + e.yxy)
                     + e.xxx * shell(p + e.xxx));
}
static float3 capsNormal(float3 p) {
    return normalize(e.xyy * caps(p + e.xyy) + e.yyx * caps(p + e.yyx) + e.yxy * caps(p + e.yxy)
                     + e.xxx * caps(p + e.xxx));
}
static float3 capColour(float3 p, float3 l, float3 v, thread const Glass &w) {
    float3 n = capsNormal(p);
    float d = max(0., dot(n, l)), f = pow(1. - max(0., -dot(n, v)), 4.);
    float3 b = soft3(float3(1.), w.tint, .1) * mix(.8, 1.05, d) * mix(1., .9, w.dark);
    b = soft3(b, w.tint * .75, .16 * (1. - d));
    float s = pow(max(0., dot(reflect(v, n), l)), 38.);
    return b + s * .35 + f * .12;
}

// MARK: Candle

static float tube(float3 p, float r, float a, float b, float k) {
    float2 d = float2(length(p.xz) - r + k, abs(p.y - (a + b) * .5) - (b - a) * .5 + k);
    return min(max(d.x, d.y), 0.) + length(max(d, float2(0.))) - k;
}
static float wax(float3 p, float level) {
    float q = length(p.xz);
    return max(tube(p, .7, -.99, 1.4, .07), (p.y - level - .055 * soft(.42, .7, q) + .035 * soft(.34, 0., q)) * .9);
}
static float wick(float3 p, float level) {
    float y = clamp(p.y, level - .05, level + .16);
    return length(p - float3(.03 * sin((y - level) * 9.), y, 0.)) - .02;
}
static float jar(float3 p) {
    return max(max(tube(p, .79, -1.12, 1.6, .1), -tube(p, .715, -1., 1.8, .08)), p.y - .86);
}
static float3 waxNormal(float3 p, float level) {
    return normalize(e.xyy * wax(p + e.xyy, level) + e.yyx * wax(p + e.yyx, level) + e.yxy * wax(p + e.yxy, level)
                     + e.xxx * wax(p + e.xxx, level));
}
static float3 jarNormal(float3 p) {
    return normalize(e.xyy * jar(p + e.xyy) + e.yyx * jar(p + e.yyx) + e.yxy * jar(p + e.yxy)
                     + e.xxx * jar(p + e.xxx));
}

} // namespace timeobjects

using namespace timeobjects;

/// roll and pitch in radians; top and bottom = levels of the sand; flow = 1 while the sand runs.
[[ stitchable ]] half4 hourglass(float2 position, half4 color, float2 size, float roll, float pitch, float time,
                                 float top, float bottom, float flow, float dark, float3 tint) {
    float2 u = (2. * position - size) / size.y;
    u.y = -u.y;
    float ca = cos(roll), sa = sin(roll), cx = cos(pitch), sx = sin(pitch);
    float3x3 M = float3x3(float3(ca, cx * sa, sx * sa), float3(-sa, cx * ca, sx * ca), float3(0., -sx, cx));
    Glass w;
    w.t = time; w.top = top; w.bottom = bottom; w.flow = flow; w.dark = dark; w.tint = tint;
    w.up = float3(0., 1., 0.) * M;
    float3 o = float3(0., 0., 5.2) * M;
    float3 v = normalize(float3(u, -3.3)) * M;
    float3 l = normalize(float3(-.55, .75, .6)) * M;
    float b = dot(o, v), q = b * b - dot(o, o) + 1.7;
    if (q < 0.) return half4(0.);
    q = sqrt(q);
    float s = -b - q, end = -b + q;
    int hit = 0;
    float3 p = o;
    for (int i = 0; i < 64; i++) {
        p = o + v * s;
        float a = shell(p), d = caps(p);
        if (d < .0015) { hit = 2; break; }
        if (a < .0015) { hit = 1; break; }
        s += min(a, d);
        if (s > end) break;
    }
    if (hit == 0) return half4(0.);
    if (hit == 2) return half4(half3(min(capColour(p, l, v, w), float3(1.))), 1.h);
    float3 n = shellNormal(p);
    float rim = pow(1. - max(0., -dot(n, v)), 3.);
    float3 r = M * reflect(v, n);
    float shine = window(r) + soft(.86, .95, r.y) * .6;
    float4 inside = float4(0.);
    float k = s;
    for (int i = 0; i < 64; i++) {
        k += .004;
        float3 x = o + v * k;
        float a = sand(x, w), d = caps(x);
        if (a < .002) {
            float3 m = sandNormal(x, w);
            float light = max(0., dot(m, l)), g = grain(floor(x * 62.)), h = grain(floor(x * 95.) + 3.);
            float3 c = soft3(tint * .8, soft3(tint, float3(1.), .34), .2 + .8 * light);
            c *= .9 + .2 * g;
            c += step(.985, h) * (.25 + .35 * sin(time * 3. + g * 40.)) * light;
            c = soft3(c, soft3(tint, float3(1.), .4), .12);
            inside = float4(c, 1.);
            break;
        }
        if (d < .002) { inside = float4(capColour(x, l, v, w) * .94, 1.); break; }
        k += max(.003, min(a, d));
        if (k > end) break;
    }
    float A = mix(.13, .62, rim);
    float3 T = dark > .5 ? soft3(tint, float3(1.), .45) : soft3(soft3(tint, float3(1.), .72), float3(1.), rim * .5);
    float alpha = inside.a + (1. - inside.a) * A * .75;
    float3 c = inside.a > .5 ? inside.rgb * (1. - A * .34) + T * A * .34 : T * A * .75;
    c += shine * .48 + rim * rim * .16;
    alpha = min(1., alpha + shine * .48 + rim * .15);
    return half4(half3(min(min(c, float3(1.)), float3(alpha))), half(alpha));
}

/// level = top of the wax; bend = where the flame leans; flame = its strength; smoke = after it is blown out.
[[ stitchable ]] half4 candle(float2 position, half4 color, float2 size, float time, float level, float bend,
                              float flame, float smoke, float dark, float3 tint) {
    float2 u = (2. * position - size) / size.y;
    u.y = -u.y;
    float c0 = cos(.22), s0 = sin(.22);
    float3x3 M = float3x3(float3(1., 0., 0.), float3(0., c0, -s0), float3(0., s0, c0));
    float3 o = M * float3(0., .02, 5.2), v = M * normalize(float3(u, -3.5));
    float3 l = normalize(float3(-.55, .8, .6)), fp = float3(bend * .1, level + .42, 0.), W = float3(1., .72, .38);
    float3 col = float3(0.);
    float al = 0., s = 3.2;
    bool inJar = false;
    // The jar fits in this column: the rest of the picture only has the halo.
    if (abs(u.x) < .72) for (int i = 0; i < 110; i++) {
        float3 p = o + v * s;
        float a = wax(p, level), k = wick(p, level), g = jar(p);
        if (k < .002) {
            float3 z = soft3(float3(.16, .11, .1), float3(1., .45, .12),
                             soft(level + .1, level + .17, p.y) * max(flame, smoke * .7));
            col += (1. - al) * z;
            al = 1.;
            break;
        }
        if (a < .002) {
            float3 n = waxNormal(p, level);
            float d = max(0., dot(n, l)), q = length(p.xz), up = soft(.5, .9, n.y), pool = up * soft(.5, .36, q);
            float3 w = soft3(tint, float3(1.), .42), z = w * mix(.7 + .38 * d, .3 + .26 * d, dark);
            float gw = flame * exp(-max(0., level - p.y) * 2.4);
            z += w * W * gw * mix(.34, .95, dark) * (.55 + .45 * up);
            z = soft3(z, soft3(tint, float3(1.), .2) * mix(.86, .5, dark) + W * flame * .38, pool * .6);
            float3 R = reflect(v, n), tf = normalize(fp - p);
            z += pool * flame * pow(max(0., dot(R, tf)), 26.) * float3(1., .85, .55) * .9;
            z += pool * pow(max(0., dot(R, l)), 40.) * .4;
            z *= 1. - .22 * soft(.62, .7, q) * up;
            col += (1. - al) * min(z, float3(1.));
            al = 1.;
            break;
        }
        if (g < .002) {
            if (!inJar) {
                float3 n = jarNormal(p);
                float f = pow(1. - abs(dot(n, v)), 2.6), shine = window(reflect(v, n)), rim = soft(.8, .86, p.y);
                float A = min(1., mix(.05, .5, f) + rim * .34 + soft(-1., -1.1, p.y) * .2);
                float3 T = soft3(soft3(tint, float3(1.), mix(.72, .5, dark)), float3(1.), min(1., f * .5 + rim * .4))
                    + W * flame * .12 * exp(-abs(p.y - fp.y) * 2.);
                col += (1. - al) * (T * A + shine * .42);
                al += (1. - al) * min(1., A + shine * .42);
                inJar = true;
            }
            s += .02;
        } else {
            if (g > .012) inJar = false;
            s += max(.004, min(min(a, k), g) * .92);
        }
        if (s > 7.4) break;
    }
    float b = -dot(o - fp, v), dn = 0., hc = 0., bl = 0.;
    for (int i = 0; i < 30; i++) {
        float3 p = o + v * (b - .3 + .02 * float(i));
        float y = (p.y - level - .1) / .62;
        if (y < 0. || y > 1.) continue;
        float x = p.x - bend * y * y * .55 - .03 * sin(time * 5. + y * 5.) * y - .012 * sin(time * 13. + y * 9.) * y;
        float w = .36 * sqrt(y) * pow(1. - y, .95) * (.85 + .15 * flame);
        float q = length(float2(x, p.z)) / max(w, .001);
        dn += soft(1., .35, q);
        hc += soft(.75, 0., q) * soft(.75, .2, y);
        bl += soft(1., .5, q) * soft(.2, .02, y);
    }
    float a = (1. - exp(-dn * .42)) * soft(0., .35, flame);
    float3 F = soft3(float3(1., .55, .13), float3(1., .9, .56), clamp(1. - exp(-dn * .16), 0., 1.));
    F = soft3(F, float3(1., .985, .88), clamp(hc * .15, 0., 1.));
    F = soft3(F, float3(.35, .5, 1.), clamp(bl * .1, 0., .5));
    float3 q = o + v * b;
    float D = length((q - fp) * float3(1., .8, 1.));
    float ha = flame * (.5 * exp(-D * D * 9.) + .2 * exp(-D * D * 1.9)) * mix(.8, 1., dark) * (.95 + .05 * sin(time * 11.));
    float hk = ha * mix(1., .8, dark);
    col = col * (1. - ha * .5) + float3(1., .74, .42) * hk;
    al = al + (1. - al) * hk;
    col = col * (1. - a) + F * a;
    al = al * (1. - a) + a;
    if (smoke > .01) {
        float3 z = o + v * (-dot(o, v));
        float y = z.y - level - .17, x = z.x - .13 * y * sin(y * 5. - time * 2.2);
        float spread = x / (.018 + .07 * max(y, 0.));
        float m = exp(-spread * spread) * soft(0., .05, y) * soft(1.1, .2, y) * smoke * .6;
        col = col * (1. - m) + soft3(float3(.5, .46, .47), float3(.8), dark) * m;
        al = al * (1. - m) + m;
    }
    float ratio = size.x / size.y;
    float edge = soft(1., .86, abs(u.y)) * soft(ratio, ratio - .14, abs(u.x));
    al = min(al, 1.);
    return half4(half3(min(min(col, float3(1.)), float3(al)) * edge), half(al * edge));
}
