#include <metal_stdlib>
using namespace metal;

// DotField: every PATCHBAY particle effect is "dots that know where home is".
// Behaviours (assemble, dissolve, flow, burst) are weights of the same
// forces, so switching between them is continuous instead of a cut.
//
// Frame: simulate (compute) → dots into an HDR scene texture (optionally
// faded, not cleared, for trails) → bloom (MPS, half resolution) →
// composite into the drawable.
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
    float4 timing;  // dt (s), time (s), point size (pt), content scale
    float4 forces;  // assemble weight, noise weight, drag, burst impulse (pt/s)
    float4 spring;  // stiffness, damping, flow weight, grid cell (pt, 0 = off)
    float4 flow;    // flow target xy (pt), view size xy (pt)
    float4 extra;   // fade distance (pt, 0 = off), wind xy (pt/s²), noise scale
    float4 color;   // rgb, alpha (mono palette)
    float4 look;    // palette (0 mono, 1 spectrum, 2 holographic), streak, twinkle, intensity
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

// MARK: - Colour

/// Smooth spectral ramp (cosine palette).
static float3 spectrum(float t) {
    return 0.5 + 0.5 * cos(6.2831853 * (t + float3(0.0, 0.33, 0.67)));
}

static float3 particleColor(Particle p, constant DotUniforms &u) {
    float mode = u.look.x;
    if (mode < 0.5) {
        return u.color.rgb;
    }
    if (mode < 1.5) {
        // Hue sweeps across the shape and drifts slowly over time.
        float t = p.home.x / max(u.flow.z, 1.0) * 0.9 + u.timing.y * 0.06 + p.seed * 0.08;
        return spectrum(t);
    }
    // Holographic: lavender, ice and white flecks.
    float pick = fract(p.seed * 7.13);
    if (pick < 0.45) return float3(0.80, 0.70, 1.00);
    if (pick < 0.75) return float3(0.62, 0.93, 1.00);
    return float3(1.0);
}

// MARK: - Dots (velocity-stretched capsules)

struct DotVertex {
    float4 position [[position]];
    float2 local;      // position inside the capsule, in points
    float2 halfExtent; // half length, half width, in points
    float3 color;
    float alpha;
    float speed;
};

vertex DotVertex dotfield_vertex(const device Particle *particles [[buffer(0)]],
                                 constant DotUniforms &u [[buffer(1)]],
                                 uint vid [[vertex_id]],
                                 uint iid [[instance_id]]) {
    Particle p = particles[iid];
    float2 center = p.position;
    float speed = length(p.velocity);

    // Dot-matrix look: resting dots lock to a grid, moving dots float free.
    float cell = u.spring.w;
    if (cell > 0.0) {
        float2 snapped = round(center / cell) * cell;
        float settled = saturate(1.0 - speed / 120.0);
        center = mix(center, snapped, settled);
    }

    // Motion blur: stretch along velocity by the distance covered in a
    // fraction of a frame-ish window.
    float halfWidth = u.timing.z * 0.5;
    float stretch = u.look.y * speed * 0.035;
    float halfLength = halfWidth + stretch * 0.5;
    float2 axis = speed > 1.0 ? p.velocity / speed : float2(1, 0);
    float2 normal = float2(-axis.y, axis.x);

    float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    float2 local = corner * float2(halfLength, halfWidth);
    float2 world = center + axis * local.x + normal * local.y;

    float2 halfSize = max(u.flow.zw * 0.5, float2(1.0));
    float fade = 1.0;
    if (u.extra.x > 0.0) {
        fade = saturate(1.0 - length(p.position - p.home) / u.extra.x);
    }
    // Energy roughly conserved: a long streak is dimmer than a dot.
    float energy = halfWidth / halfLength;

    float twinkle = 1.0 + u.look.z * 0.9 * sin(u.timing.y * (5.0 + p.seed * 9.0) + p.seed * 40.0);

    DotVertex out;
    out.position = float4(world.x / halfSize.x, -world.y / halfSize.y, 0.0, 1.0);
    out.local = local;
    out.halfExtent = float2(halfLength, halfWidth);
    out.color = particleColor(p, u) * u.look.w * max(twinkle, 0.15);
    out.alpha = fade * p.visibility * mix(1.0, energy, 0.6) * u.color.a;
    out.speed = speed;
    return out;
}

fragment float4 dotfield_fragment(DotVertex in [[stage_in]]) {
    // Capsule distance, normalised by the half width.
    float2 q = abs(in.local) - float2(in.halfExtent.x - in.halfExtent.y, 0.0);
    float d = length(max(q, 0.0)) / max(in.halfExtent.y, 0.001);
    float mask = 1.0 - smoothstep(0.55, 1.0, d);
    float glow = saturate(in.speed / 900.0);
    float3 rgb = mix(in.color, float3(1.6), glow * 0.45);
    float alpha = mask * in.alpha;
    if (alpha < 0.002) discard_fragment();
    return float4(rgb * alpha, alpha);  // premultiplied
}

// MARK: - Full-screen passes

struct ScreenVertex {
    float4 position [[position]];
    float2 uv;
};

vertex ScreenVertex fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    ScreenVertex out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

/// Trails: blended with (zero, one − src α) this scales what is already in
/// the scene by (1 − amount) instead of clearing it.
fragment float4 dotfield_fade_fragment(constant float &amount [[buffer(0)]]) {
    return float4(0.0, 0.0, 0.0, amount);
}

fragment float4 dotfield_composite_fragment(ScreenVertex in [[stage_in]],
                                            texture2d<float> scene [[texture(0)]],
                                            texture2d<float> bloom [[texture(1)]],
                                            constant float &bloomIntensity [[buffer(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float4 color = scene.sample(linearSampler, in.uv);
    if (bloomIntensity > 0.0) {
        color += bloom.sample(linearSampler, in.uv) * bloomIntensity;
    }
    // Keep it valid premultiplied alpha after HDR addition.
    float alpha = saturate(max(color.a, max(color.r, max(color.g, color.b))));
    float3 rgb = min(color.rgb, float3(alpha));
    return float4(rgb, alpha);
}
