#include <metal_stdlib>
using namespace metal;

// DotField: every PATCHBAY particle effect is "dots that know where home is".
// Behaviours (assemble, dissolve, flow, burst) are weights of the same
// forces, so switching between them is continuous instead of a cut.
//
// Coordinates are view points with the origin at the view's centre, y down.
// Layouts must match DotFieldTypes.swift exactly.

struct Particle {
    float2 position;
    float2 velocity;
    float2 home;
    float seed;
    float visibility;
    float targetVisibility;
    float _pad;
};

struct DotUniforms {
    float4 timing;  // dt (s), time (s), point size (px), content scale
    float4 forces;  // assemble weight, noise weight, drag, burst impulse (pt/s)
    float4 spring;  // stiffness, damping, flow weight, grid cell (pt, 0 = off)
    float4 flow;    // flow target xy (pt), view size xy (pt)
    float4 extra;   // fade distance (pt, 0 = off), wind xy (pt/s²), noise scale
    float4 color;   // rgb, alpha
};

// MARK: - Noise

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float2 gradient(float2 cell) {
    float angle = hash21(cell) * 6.2831853;
    return float2(cos(angle), sin(angle));
}

static float gradientNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = dot(gradient(i), f);
    float b = dot(gradient(i + float2(1, 0)), f - float2(1, 0));
    float c = dot(gradient(i + float2(0, 1)), f - float2(0, 1));
    float d = dot(gradient(i + float2(1, 1)), f - float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/// Divergence-free field: particles swirl instead of clumping.
static float2 curlNoise(float2 p) {
    const float e = 0.01;
    float n1 = gradientNoise(p + float2(0, e));
    float n2 = gradientNoise(p - float2(0, e));
    float n3 = gradientNoise(p + float2(e, 0));
    float n4 = gradientNoise(p - float2(e, 0));
    return float2(n1 - n2, -(n3 - n4)) / (2.0 * e);
}

// MARK: - Simulation

kernel void dotfield_simulate(device Particle *particles [[buffer(0)]],
                              constant DotUniforms &u [[buffer(1)]],
                              constant uint &count [[buffer(2)]],
                              uint id [[thread_position_in_grid]]) {
    if (id >= count) return;
    Particle p = particles[id];

    float dt = u.timing.x;
    float time = u.timing.y;
    float2 force = float2(0);

    // Spring toward home (same physics as PBMotion presets, mass = 1).
    float2 toHome = p.home - p.position;
    force += u.forces.x * (u.spring.x * toHome - u.spring.y * p.velocity);

    // Swirling noise plus wind.
    float2 swirl = curlNoise(p.position * u.extra.w + float2(time * 0.15, p.seed * 7.0));
    force += u.forces.y * (swirl * 900.0 + u.extra.yz);

    // Flow: stream toward a target, then loop back home.
    if (u.spring.z > 0.0) {
        float2 delta = u.flow.xy - p.position;
        float dist = length(delta);
        force += u.spring.z * ((delta / max(dist, 1.0)) * 2400.0 + swirl * 400.0);
        if (dist < 12.0) {
            p.position = p.home;
            p.velocity = float2(0);
        }
    }

    // One-frame radial impulse from the centre.
    if (u.forces.w > 0.0) {
        float2 outward = p.position + float2(0.001, 0.0);
        float strength = 0.6 + 0.8 * fract(p.seed * 13.1);
        p.velocity += normalize(outward) * u.forces.w * strength;
    }

    p.velocity += force * dt;
    p.velocity *= exp(-u.forces.z * dt);
    p.position += p.velocity * dt;
    p.visibility = mix(p.visibility, p.targetVisibility, 1.0 - exp(-dt * 10.0));

    particles[id] = p;
}

// MARK: - Rendering

struct DotVertex {
    float4 position [[position]];
    float size [[point_size]];
    float alpha;
    float speed;
};

vertex DotVertex dotfield_vertex(const device Particle *particles [[buffer(0)]],
                                 constant DotUniforms &u [[buffer(1)]],
                                 uint vid [[vertex_id]]) {
    Particle p = particles[vid];
    float2 position = p.position;

    // Dot-matrix look: resting dots lock to a grid, moving dots float free.
    float cell = u.spring.w;
    if (cell > 0.0) {
        float2 snapped = round(position / cell) * cell;
        float settled = saturate(1.0 - length(p.velocity) / 120.0);
        position = mix(position, snapped, settled);
    }

    float2 halfSize = max(u.flow.zw * 0.5, float2(1.0));
    float fade = 1.0;
    if (u.extra.x > 0.0) {
        fade = saturate(1.0 - length(p.position - p.home) / u.extra.x);
    }

    DotVertex out;
    out.position = float4(position.x / halfSize.x, -position.y / halfSize.y, 0.0, 1.0);
    out.size = u.timing.z;
    out.alpha = fade * p.visibility;
    out.speed = length(p.velocity);
    return out;
}

fragment float4 dotfield_fragment(DotVertex in [[stage_in]],
                                  float2 pointCoord [[point_coord]],
                                  constant DotUniforms &u [[buffer(0)]]) {
    float d = length(pointCoord - 0.5) * 2.0;
    float mask = 1.0 - smoothstep(0.65, 1.0, d);
    float glow = saturate(in.speed / 900.0);
    float3 rgb = mix(u.color.rgb, float3(1.0), glow * 0.55);
    float alpha = mask * in.alpha * u.color.a;
    if (alpha < 0.003) discard_fragment();
    return float4(rgb * alpha, alpha);  // premultiplied
}
