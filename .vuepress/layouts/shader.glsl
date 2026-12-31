#version 300 es
precision highp float;
precision highp int;

uniform vec2 iResolution;
uniform vec2 iMouse;
uniform float iTime;
uniform float iPixelScale;
uniform bool iPureNoise;
uniform float iNoiseDensity;
uniform vec2 iNoiseViewport;

in vec2 vTexCoord;
out vec4 fragColor;

const float MOUSE_DISK_DISTURB_RADIUS = .55;
const float MOUSE_DISK_SWIRL_STRENGTH = .34;
const float MOUSE_DISK_RIPPLE_STRENGTH = .075;
// Fit exactly 16 stellar generations in the renderer's 40 pi second loop.
const float ORBIT_LIFETIME = 40.0 * 3.141592654 / 16.0;
const float INNER_RADIUS = .54;
const float NOISE_LIFETIME = .5 * ORBIT_LIFETIME;

float keplerOmega(float radius)
{
    const float GM = .026;
    float r = max(radius, INNER_RADIUS);
    return sqrt(GM / (r * r * r));
}

vec2 orbitSource(vec2 position, float angle)
{
    float cs = cos(angle), sn = sin(angle);
    return mat2(cs, sn, -sn, cs) * position;
}

float cellRandom(ivec2 cell, uint salt)
{
    uvec2 p = uvec2(cell);
    uint h = (p.x * 0x9e3779b9u) ^ (p.y * 0x85ebca6bu) ^ salt;
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    h ^= h >> 16u;
    return float(h >> 8u) * (1.0 / 16777216.0);
}

float pixelFootprint(vec2 p)
{
    return max(length(dFdx(p)), length(dFdy(p))) * iPixelScale;
}

float valueNoise(vec2 p)
{
    float detail = 1.0 - smoothstep(.35, .85, pixelFootprint(p));
    if (detail <= 0.0) return .5;
    ivec2 i = ivec2(floor(p));
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float a = cellRandom(i, 0u);
    float b = cellRandom(i + ivec2(1, 0), 0u);
    float c = cellRandom(i + ivec2(0, 1), 0u);
    float d = cellRandom(i + ivec2(1, 1), 0u);

    return mix(.5, mix(mix(a, b, f.x), mix(c, d, f.x), f.y), detail);
}

float dustNoise(vec2 p)
{
    // The reference homepage's three noise layers, sampled at a resolvable scale.
    float noise = valueNoise(p);
    noise += .75 * valueNoise(p * 2.1 + vec2(19.17, 73.41));
    noise += .35 * valueNoise(p * 4.3 - vec2(73.41, 19.17));
    return noise / 2.1;
}

float pixelGrain(vec2 p)
{
    ivec2 cell = ivec2(floor(p));
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = cellRandom(cell, 0x84a14e0du);
    float b = cellRandom(cell + ivec2(1, 0), 0x84a14e0du);
    float c = cellRandom(cell + ivec2(0, 1), 0x84a14e0du);
    float d = cellRandom(cell + ivec2(1, 1), 0x84a14e0du);
    float noise = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    // Preserve grain contrast when the drawing buffer is scaled to the display.
    vec2 variance = f * f + (1.0 - f) * (1.0 - f);
    return clamp(.5 + (noise - .5) * inversesqrt(variance.x * variance.y), 0.0, 1.0);
}

// Limit the shear of pixel-sized grains. Each layer is replaced only when
// its weight reaches zero, with 32 complete lifetimes per animation loop.
float orbitingGrain(vec2 pixel, float omega, float clock, float layer)
{
    float age = (fract(clock) - .5) * NOISE_LIFETIME;
    float generation = 2.0 * mod(floor(clock), 32.0) + layer;
    vec2 grid = orbitSource(pixel, omega * age) + vec2(31.47, 13.79) * generation;
    return mix(dustNoise(grid * .25), pixelGrain(grid), .8);
}

vec4 pureNoise(vec2 F)
{
    vec3 sky = vec3(.008, .012, .018);
    float density = clamp(iNoiseDensity, 0.0, 1.0);
    if (density <= 0.0) return vec4(sky, 1.0);

    vec2 resolution = max(iResolution, vec2(1.0));
    vec2 pixel = F - .5 * resolution;
    if (all(greaterThan(iNoiseViewport, vec2(0.0)))) {
        pixel.x *= (iNoiseViewport.x / iNoiseViewport.y) / (resolution.x / resolution.y);
    }
    // Use the same height-based orbital units as the disk, independent of DPR.
    float omega = keplerOmega(length(pixel) / (.35 * resolution.y));
    pixel *= .68 / max(iPixelScale, 1.0);
    float clock = iTime / NOISE_LIFETIME;
    vec2 layers = vec2(orbitingGrain(pixel, omega, clock + .5, 0.0),
                       orbitingGrain(pixel, omega, clock, 1.0));
    float blend = .5 - .5 * cos(6.283185307 * clock);
    // Keep grain contrast stable when both independent layers contribute.
    float noise = .5 + dot(layers - .5, normalize(vec2(1.0 - blend, blend)));
    float threshold = mix(.70, .43, density);
    float grain = smoothstep(threshold, threshold + .16, noise) * smoothstep(0.0, .05, density);
    sky += grain * vec3(.82, .90, 1.0);
    return vec4(sky, 1.0);
}

vec2 spiralCoord(vec2 c, float angle)
{
    return c * mat2(cos(angle + vec4(0, 33, 11, 0))) / .2;
}

vec2 mouseOffset(vec2 mouseDelta)
{
    float mouseDistance = length(mouseDelta);
    float mouseActive = smoothstep(.015, .06, length(iMouse));
    float mouseFalloff = exp(-(mouseDistance * mouseDistance) / (MOUSE_DISK_DISTURB_RADIUS * MOUSE_DISK_DISTURB_RADIUS));
    vec2 mouseDir = normalize(mouseDelta + vec2(.001));
    vec2 mouseTangent = vec2(-mouseDir.y, mouseDir.x);
    float mouseRipple = sin(mouseDistance * 24.0 - iTime * 6.0) * MOUSE_DISK_RIPPLE_STRENGTH;

    return (mouseTangent * MOUSE_DISK_SWIRL_STRENGTH + mouseDir * mouseRipple) * mouseFalloff * mouseActive;
}

float starMagnitude(ivec2 cell, float coverage, uint salt)
{
    float seed = cellRandom(cell, salt);
    return smoothstep(1.0 - max(coverage, .0001), 1.0, seed);
}

vec2 starCenter(ivec2 cell, uint salt)
{
    vec2 jitter = vec2(cellRandom(cell, salt ^ 0x84a14e0du),
                       cellRandom(cell, salt ^ 0x9cb47ad1u));
    return mix(vec2(.235), vec2(.765), jitter);
}

float starNoise(vec2 grid, float coverage, uint salt, float footprint)
{
    ivec2 cell = ivec2(floor(grid));
    float magnitude = starMagnitude(cell, coverage, salt);
    if (magnitude <= 0.0 || footprint >= .85) return 0.0;

    vec2 offset = fract(grid) - starCenter(cell, salt);
    float dist2 = dot(offset, offset);
    float size = mix(.003, .010, magnitude * magnitude);
    float variance = size + .09 * footprint * footprint;
    float point = exp(-.5 * dist2 / variance) * (size / variance);
    float halo = .10 * exp(-dist2 * 17.0);
    float filterWeight = 1.0 - smoothstep(.42, .85, footprint);
    return magnitude * (point + halo) * filterWeight * (1.0 - smoothstep(.027, .055, dist2));
}

// Find the same bright knots along a short arc in the disk's rotating frame.
// Walk cells along its chord, then measure distance to the actual circular orbit.
float stellarArc(vec2 grid, float coverage, uint salt, float omega, float age)
{
    float radius = length(grid);
    float reach = min(4.0, radius * omega * min(age, .57));
    if (reach < .01) return 0.0;

    vec2 radial = grid / radius;
    vec2 clockwise = vec2(radial.y, -radial.x);
    vec2 chord = normalize(clockwise - radial * (.5 * reach / radius));
    vec2 stride = 1.0 / max(abs(chord), vec2(.00001));
    vec2 edge = mix(fract(grid), 1.0 - fract(grid), step(vec2(0), chord)) * stride;
    ivec2 cell = ivec2(floor(grid));
    ivec2 direction = ivec2(sign(chord));
    float light = 0.0;
    // A chord up to four cells long intersects at most eight cells.
    for (int i = 0; i < 8; ++i) {
        float magnitude = starMagnitude(cell, coverage, salt);
        if (magnitude > .76) {
            vec2 center = starCenter(cell, salt);
            vec2 head = vec2(cell) + center;
            float behind = dot(head - grid, clockwise);
            float span = reach * (.56 + .57 * center.x);
            float u = clamp(behind / span, 0.0, 1.0);
            float across = abs(length(head) - radius);
            float profile = 1.0 - smoothstep(0.0, .20 - .04 * u, across);
            float fade = smoothstep(-.06, .12, behind) * (1.0 - smoothstep(0.0, 1.0, u));
            light = max(light, smoothstep(.76, 1.0, magnitude) * profile * fade);
        }
        if (min(edge.x, edge.y) > reach) break;
        if (edge.x < edge.y) {
            edge.x += stride.x;
            cell.x += direction.x;
        } else {
            edge.y += stride.y;
            cell.y += direction.y;
        }
    }
    return light;
}

struct Orbit {
    vec2 grid;
    uint salt;
    float age;
    float footprint;
    float gas;
};

// Two overlapping generations keep the age of every sheared patch bounded.
Orbit orbitingMatter(vec2 plane, float omega, float clock, float scale, uint salt)
{
    float phase = fract(clock);
    float age = ORBIT_LIFETIME * phase;
    vec2 source = orbitSource(plane, omega * age);
    uint generation = uint(floor(clock)) % 16u;
    vec2 grid = source * scale;
    float gas = dustNoise(grid * .21 + vec2(float(generation), float(salt & 255u)));
    // Evaluate derivatives before branching on the visible disk surface.
    return Orbit(grid, salt ^ generation, age, pixelFootprint(grid), gas);
}

float orbitLight(Orbit orbit, float omega, float coverage)
{
    float point = starNoise(orbit.grid, coverage, orbit.salt, orbit.footprint);
    float arc = stellarArc(orbit.grid, coverage, orbit.salt, omega, orbit.age);
    return point + .46 * arc * (1.0 - smoothstep(.42, .85, orbit.footprint));
}

void mainImage(out vec4 O, vec2 F)
{
    if (iPureNoise) {
        O = pureNoise(F);
        return;
    }

    vec2 r = iResolution.xy;
    vec2 p = (F + F - r) / r.y / .7;
    vec2 d = vec2(-1, 1);
    vec2 b = p - .2 * d;
    vec2 c = p * mat2(1, 1, d / (.01 + .2 / dot(b, b)));
    float a = max(dot(c, c), .000001);
    float angle = .5 * log(a);
    float distanceToCore = length(p);
    vec2 mouseDelta = p - vec2(iMouse.x * r.x / r.y, iMouse.y) / .7;
    vec2 disturbance = mouseOffset(mouseDelta);
    float exposure = smoothstep(0.0, .25, iNoiseDensity) * smoothstep(.48, .64, distanceToCore);
    Orbit first, second;
    float gas = .5;
    float omega = 0.0;
    float blend = 0.0;
    float sky = 0.0;
    float doppler = 1.0;
    if (iNoiseDensity > 0.0) {
        // Keplerian flow on the tilted disk, in normalized scene units.
        vec2 plane = p + .105 * (p - p.yx);
        plane += .09 * disturbance * smoothstep(0.0, .08, length(mouseDelta));
        float orbitRadius = max(length(plane), INNER_RADIUS);
        omega = keplerOmega(orbitRadius);
        float scale = min(72.0, .052 * r.y / iPixelScale);
        float clock = iTime / ORBIT_LIFETIME;
        blend = .5 - .5 * cos(6.283185307 * clock);
        first = orbitingMatter(plane, omega, clock, scale, 0x7f4a7c15u);
        second = orbitingMatter(plane, omega, clock + .5, scale, 0x91e10da5u);
        gas = mix(second.gas, first.gas, blend);

        // Approximate line-of-sight beaming on the approaching side.
        float beta = orbitRadius * omega;
        float toward = .6 * (plane.x + plane.y) / orbitRadius;
        doppler = sqrt(1.0 - beta * beta) / (1.0 - beta * toward);
        vec2 background = p * scale * .96;
        sky = starNoise(background, .095 * iNoiseDensity, 0x84a14e0du, pixelFootprint(background))
              * smoothstep(.66, 1.1, distanceToCore) * exposure;
    }

    float turbulence = (gas - .5) * exposure;
    vec2 v = spiralCoord(c, angle + iTime * .2) + disturbance;
    vec2 w = vec2(0);
    for (int layer = 1; layer <= 9; layer++) {
        float frequency = float(layer) + .2;
        vec2 phase = v.yx * frequency + iTime;
        vec2 bend = sin(phase);
        float amplitude = .7 + .08 * turbulence * smoothstep(4.0, 9.0, frequency);
        v += amplitude * bend / frequency + .5;
        w += 1.0 + sin(v);
    }
    float radius = length(sin(v / .3) * .4 + c * (3.0 + d));
    float band = 2.0 + radius * radius / 4.0 - radius;
    float center = .5 + 1.0 / a;
    float rim = .03 + abs(distanceToCore - .7);
    float wave = clamp(1.0 - (w.x + w.y) / 36.0, 0.0, 1.0);
    float visibility = 1.0 - exp(-wave * (2.0 / 9.0) / band / center / rim);
    float surface = smoothstep(.05, .39, visibility) * smoothstep(.02, .42, 1.0 / band);

    float heat = 0.0;
    if (exposure > 0.0 && surface > 0.0) {
        float coverage = sqrt(iNoiseDensity);
        float knots = mix(orbitLight(second, omega, coverage), orbitLight(first, omega, coverage), blend);
        // q+ = rho * nu * (r dOmega/dr)^2, plus intermittent flares.
        float shear = 1.5 * omega;
        float density = exposure * (1.5 * knots + .06 * gas);
        float viscosity = .5 + 4.0 * gas;
        float field = smoothstep(.64, .92, gas);
        heat = density * viscosity * shear * shear + .24 * exposure * field * field;
    }

    // Apply the same exposure and shadow to the hot matter and the disk.
    vec3 light = exp(c.x * sin(iTime / 4.0) * vec3(.6, -.4, -1.0)) / w.xyy;
    vec3 tint = mix(vec3(1.0, .80, .56), vec3(.64, .84, 1.0), smoothstep(.84, 1.16, doppler));
    light += tint * heat * surface * doppler * doppler * doppler;
    vec3 stars = vec3(.58, .69, .88) * sky * (1.0 - surface);
    O = vec4(1.0 - exp(-light / band / center / rim - stars), 1.0);
}

void main()
{
    mainImage(fragColor, vTexCoord * iResolution);
}
