#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Stateless SwiftUI shaders for PATCHBAY surfaces. Time-driven ones take
// `time` from a TimelineView; nothing here keeps state between frames.

static float hash21m(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float roundedRectDistance(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

// MARK: - Rim light

/// Arc-length position (0 ..< perimeter) of the outline point nearest `p`.
/// Same parametrisation as `RoundedRectPath` in Swift: clockwise, y down,
/// starting at the top of the right edge.
static float roundedRectArc(float2 p, float2 h, float r, thread float &perimeter) {
    float2 inner = h - r;
    float corner = M_PI_F * 0.5 * r;
    float sBR = 2.0 * inner.y;
    float sB = sBR + corner;
    float sBL = sB + 2.0 * inner.x;
    float sL = sBL + corner;
    float sTL = sL + 2.0 * inner.y;
    float sT = sTL + corner;
    float sTR = sT + 2.0 * inner.x;
    perimeter = sTR + corner;

    float2 a = abs(p);
    if (a.x > inner.x && a.y > inner.y) {
        float2 c = float2(p.x > 0.0 ? inner.x : -inner.x, p.y > 0.0 ? inner.y : -inner.y);
        float ang = atan2(p.y - c.y, p.x - c.x);
        if (p.x > 0.0 && p.y > 0.0) return sBR + ang * r;
        if (p.x <= 0.0 && p.y > 0.0) return sBL + (ang - M_PI_F * 0.5) * r;
        if (p.x <= 0.0) return sTL + (ang + M_PI_F) * r;
        return sTR + (ang + M_PI_F * 0.5) * r;
    }
    bool vertical = a.x > inner.x ? true
                  : (a.y > inner.y ? false : (h.x - a.x) < (h.y - a.y));
    if (vertical) return p.x > 0.0 ? p.y + inner.y : sL + (inner.y - p.y);
    return p.y > 0.0 ? sB + (inner.x - p.x) : sT + (p.x + inner.x);
}

/// Light travelling along the edge of a rounded rectangle like a comet.
/// `head` is its position as a fraction of the perimeter (wraps, so a
/// steadily increasing value loops seamlessly at constant speed). `spread`
/// is the tail length as a fraction of the perimeter; `>= 1` lights the
/// whole ring. Applied to a rectangle larger than the card so the halo has
/// room.
[[ stitchable ]] half4 pbRimLight(float2 position, half4 color,
                                   float2 size, float2 cardSize, float radius,
                                   half4 light, float head, float spread, float width) {
    float2 p = position - size * 0.5;
    float2 h = cardSize * 0.5;
    float r = clamp(radius, 0.0, min(h.x, h.y));
    float d = roundedRectDistance(p, h, r);

    float arc = 1.0;
    if (spread < 1.0) {
        float perimeter;
        float s = roundedRectArc(p, h, r, perimeter);
        // Signed distance along the outline from the head, in -P/2 ..< P/2.
        float ds = s - fract(head) * perimeter;
        ds -= perimeter * floor(ds / perimeter + 0.5);
        // Short fade ahead of the head, long tail behind it.
        float reach = max(spread * perimeter, 1.0) * (ds > 0.0 ? 0.18 : 1.0);
        float k = saturate(1.0 - abs(ds) / reach);
        arc = k * k * (3.0 - 2.0 * k);
    }

    float line = exp(-abs(d) / max(width, 0.1));
    float halo = d > 0.0 ? exp(-d / max(width * 7.0, 0.1)) * 0.55 : 0.0;
    // Fade the halo out before the edge of the room it has, so it never
    // ends in a hard, boxy cut whatever haloRoom the caller chose.
    float room = max(min(size.x - cardSize.x, size.y - cardSize.y) * 0.5, 0.001);
    halo *= 1.0 - smoothstep(room * 0.35, room, d);
    float k = saturate((line + halo) * arc) * float(light.a);
    return half4(light.rgb * half(k), half(k));
}

// MARK: - Dither patterns (mosaic segments)

static float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21m(i);
    float b = hash21m(i + float2(1.0, 0.0));
    float c = hash21m(i + float2(0.0, 1.0));
    float d = hash21m(i + float2(1.0, 1.0));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float flowNoise(float2 p) {
    return valueNoise(p) * 0.65 + valueNoise(p * 2.03 + 17.13) * 0.35;
}

/// Living dot textures for the transfer mosaic and fills.
///
/// `pattern`: 0 dots, 1 diagonal, 2 checker, 3 cross, 4 noise (error).
/// Nothing here is uniform on purpose: dot sizes breathe in slow waves of
/// noise, each dot arrives at its own moment, the fill front ripples and
/// glows hotter than the settled dots behind it, and a few dots glint.
[[ stitchable ]] half4 pbDither(float2 position, half4 color,
                                 float2 size, half4 tint, float cell,
                                 float pattern, float fill, float time, float emphasis) {
    float2 c = floor(position / cell);
    float2 f = fract(position / cell) - 0.5;
    float seed = hash21m(c);

    // Category identity: which cells carry a dot, and the dot's shape.
    float member = 1.0;
    float shape = length(f);
    if (pattern > 0.5 && pattern < 1.5) {
        member = step(fract((c.x + c.y) / 3.0), 0.34);
    } else if (pattern > 1.5 && pattern < 2.5) {
        member = step(0.5, fract((c.x + c.y) * 0.5));
        shape = max(abs(f.x), abs(f.y)) * 1.08;
    } else if (pattern > 2.5 && pattern < 3.5) {
        float2 a = abs(f);
        shape = min(max(a.x * 3.2, a.y), max(a.x, a.y * 3.2));
    } else if (pattern > 3.5) {
        member = step(0.45, hash21m(c + floor(time * (10.0 + seed * 8.0))));
    }

    // Slow flowing field: dots swell and shrink in drifting waves.
    float breathe = flowNoise(c * 0.21 + float2(time * 0.33, -time * 0.19));

    // Fill front: ripples along its height, and every dot crosses it at a
    // slightly different moment, so the edge is ragged and alive.
    bool moving = fill > 0.001 && fill < 0.999;
    float wobble = moving ? (valueNoise(float2(c.y * 0.5, time * 1.6)) - 0.5) * 3.2 : 0.0;
    float behind = (fill * size.x - position.x) / cell + wobble + (seed - 0.5) * 2.4;
    float filled = fill >= 0.999 ? 1.0 : (fill <= 0.001 ? 0.0 : smoothstep(-0.6, 1.8, behind));
    float hot = moving ? exp(-abs(behind - 0.9) * 1.15) : 0.0;

    // Rare glints among the settled dots.
    float glint = step(0.988, hash21m(c + floor(time * 5.0 + seed * 9.0))) * filled;

    float radius = mix(0.11, 0.34, filled) * mix(0.72, 1.12, breathe) + hot * 0.07;
    float disc = 1.0 - smoothstep(radius - 0.05, radius + 0.05, shape);
    float alpha = disc * member * mix(0.13, 1.0, filled) * mix(0.75, 1.0, breathe);
    alpha = saturate(max(alpha, disc * member * hot) * emphasis * float(tint.a));

    half3 rgb = mix(tint.rgb, half3(1.0), half(saturate(hot * 0.45 + glint * 0.7)));
    return half4(rgb * half(alpha), half(alpha));
}

// MARK: - Holographic sweep

/// A diagonal band that crosses the layer with chromatic split and a
/// rainbow halftone. `progress` 0 → 1 moves it from before the top-left
/// corner to past the bottom-right one.
[[ stitchable ]] half4 pbHoloSweep(float2 position, SwiftUI::Layer layer,
                                    float2 size, float progress, float cell) {
    half4 base = layer.sample(position);
    float diagonal = (position.x + position.y * 0.6) / (size.x + size.y * 0.6);
    float center = progress * 1.5 - 0.25;
    float band = smoothstep(0.2, 0.0, abs(diagonal - center));
    if (band < 0.001) return base;

    float offset = 5.0 * band;
    half4 right = layer.sample(position + float2(offset, 0.0));
    half4 left = layer.sample(position - float2(offset, 0.0));
    half3 split = half3(right.r, base.g, left.b);

    float2 f = fract(position / cell) - 0.5;
    float dotMask = 1.0 - smoothstep(0.18, 0.42, length(f) * (1.35 - band));
    float3 rainbow = 0.5 + 0.5 * cos(6.2831853 * (diagonal * 2.0 + progress + float3(0.0, 0.33, 0.67)));
    half mixAmount = half(band * dotMask * 0.85);
    half3 rgb = mix(split, half3(rainbow) * base.a, mixAmount);
    return half4(rgb, base.a);
}

// MARK: - Ripple

/// Radial ripple from `origin`, travelling at `speed` pt/s, for impacts.
[[ stitchable ]] float2 pbRipple(float2 position, float2 origin, float time,
                                  float amplitude, float frequency, float decay, float speed) {
    float distanceFromOrigin = distance(position, origin);
    float t = max(time - distanceFromOrigin / speed, 0.0);
    float amount = amplitude * sin(frequency * t) * exp(-decay * t);
    float2 direction = (position - origin) / max(distanceFromOrigin, 0.001);
    return position + amount * direction;
}
