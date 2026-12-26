// swift-format-ignore-file

// MARK: - Black Hole shader
//
// Metal source, compiled once at launch, after `ShaderPainter.common`.
//
// Units: distances are multiples of the hole's mass M, as in the papers this
// follows. The horizon is at 2, the photon sphere at 3, the innermost stable
// orbit at 6, and light that passes closer than 5.196 is swallowed.

enum BlackHoleShader {
  static let source = """
  // Mirrors BlackHoleUniforms in BlackHoleLight.swift, field by field.
  struct Uniforms {
    float2 resolution;     // pixels
    float  pixelsPerM;
    float  time;           // seconds

    float  diskTime;       // how far the disk has turned, in units of M
    float  tilt;           // 0 looks down on the disk, pi/2 is edge-on
    float  roll;
    float  presence;       // 0 no hole, 1 full size

    float  innerEdge;
    float  outerEdge;
    float  ignition;       // 0 dark disk, 1 burning all the way out
    float  heat;

    float  voice;          // level right now, smoothed
    float  voiceGain;      // how strongly the voice shows on the disk
    float  churn;          // transcribing: hot clumps orbiting
    float  error;

    float  flare;          // success: 0...1 progress of the shock ring
    float  flarePower;
    float  shade;          // darkness of the space around the hole
    float  bloom;

    float2 shift;          // moves the whole picture, in M
    float  space;          // how far that darkness reaches: 0 hugs the hole, 1 holds the disk
    float  unused;

    float4 levels[16];     // the voice of the last seconds, newest first
  };

  constant float horizonB = 5.196152;   // 3 * sqrt(3)
  constant float tableMaxB = 30.0;
  constant float tableMaxAngle = 9.42477796;  // 3 * pi

  // ---- Noise ------------------------------------------------------------

  static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
  }

  // Value noise that repeats every `period` cells, so the disk has no seam.
  static float tiledNoise(float2 p, float2 period, float seed) {
    float2 cell = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float2 a = fmod(cell, period), b = fmod(cell + 1.0, period);
    float s = seed * 17.13;
    float n00 = hash21(a + s), n10 = hash21(float2(b.x, a.y) + s);
    float n01 = hash21(float2(a.x, b.y) + s), n11 = hash21(b + s);
    return mix(mix(n00, n10, f.x), mix(n01, n11, f.x), f.y);
  }

  // x runs around the disk, y outward. Gas in orbit is drawn out into long arcs,
  // so the pattern is much finer outward than around.
  kernel void makeGas(texture2d<float, access::write> out [[texture(0)]],
                      uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height());
    // A gentle wander keeps the arcs from being perfect circles.
    float warp = 0.0, wa = 1.0;
    float2 wf = float2(3.0, 4.0);
    for (int i = 0; i < 3; i++) {
      warp += wa * (tiledNoise(uv * wf, wf, 40.0 + float(i)) - 0.5);
      wf *= 2.0; wa *= 0.5;
    }
    float2 q = float2(uv.x, fract(uv.y + warp * 0.05 + 1.0));

    float streaks = 0.0, amp = 0.5, norm = 0.0;
    float2 freq = float2(3.0, 12.0);
    for (int i = 0; i < 6; i++) {
      streaks += amp * tiledNoise(q * freq, freq, float(i));
      norm += amp; amp *= 0.62; freq *= 2.0;
    }
    streaks /= norm;

    float clouds = 0.0; amp = 0.5; norm = 0.0; freq = float2(5.0, 5.0);
    for (int i = 0; i < 5; i++) {
      clouds += amp * tiledNoise(q * freq, freq, 10.0 + float(i));
      norm += amp; amp *= 0.55; freq *= 2.0;
    }
    clouds /= norm;

    // Thin bright filaments: where a noise field crosses its middle value.
    float threads = 0.0; amp = 0.6; freq = float2(4.0, 26.0);
    for (int i = 0; i < 3; i++) {
      float n = tiledNoise(q * freq, freq, 20.0 + float(i));
      threads += amp * pow(1.0 - abs(2.0 * n - 1.0), 7.0);
      amp *= 0.55; freq *= 2.0;
    }
    out.write(float4(streaks, clouds, saturate(threads), 1.0), id);
  }

  // ---- Light paths ------------------------------------------------------

  // 1/r of a light ray that would miss the center by b, after it has turned by
  // `angle` around the hole. Above 0.5 it has fallen in; below 0 it has left.
  // The table has two halves, for rays that fall in and rays that escape, both
  // finest next to the border between them.
  static float rayDepth(texture2d<float> table, float b, float angle) {
    float halfWidth = float(table.get_width()) * 0.5;
    float inside = 1.0 - sqrt(saturate((horizonB - b) / horizonB));
    float outside = sqrt(saturate((b - horizonB) / (tableMaxB - horizonB)));
    float x = b < horizonB ? inside * (halfWidth - 1.0) : halfWidth + outside * (halfWidth - 1.0);
    float y = clamp(angle / tableMaxAngle, 0.0, 1.0) * float(table.get_height() - 1);
    float edge = b < horizonB ? halfWidth - 1.0 : float(table.get_width() - 1);
    uint x0 = uint(x), x1 = uint(min(float(x0) + 1.0, edge));
    uint y0 = uint(y), y1 = min(y0 + 1, table.get_height() - 1);
    float fx = x - float(x0), fy = y - float(y0);
    return mix(mix(table.read(uint2(x0, y0)).r, table.read(uint2(x1, y0)).r, fx),
               mix(table.read(uint2(x0, y1)).r, table.read(uint2(x1, y1)).r, fx), fy);
  }

  // ---- The disk ---------------------------------------------------------

  // The color of hot gas, from ember through gold to blue-white.
  static float3 glow(float heat) {
    float3 c = mix(float3(0.22, 0.012, 0.002), float3(0.90, 0.13, 0.012), smoothstep(0.05, 0.40, heat));
    c = mix(c, float3(1.0, 0.33, 0.045), smoothstep(0.34, 0.66, heat));
    c = mix(c, float3(1.0, 0.60, 0.19), smoothstep(0.62, 0.98, heat));
    c = mix(c, float3(1.0, 0.88, 0.66), smoothstep(0.95, 1.4, heat));
    return mix(c, float3(0.82, 0.93, 1.15), smoothstep(1.4, 2.1, heat));
  }

  // The voice as it was `age` (0...1) of the way back through the buffer.
  static float voiceAt(constant Uniforms &u, float age) {
    float position = saturate(age) * 62.0;
    int i = int(position);
    float a = u.levels[i / 4][i % 4], b = u.levels[(i + 1) / 4][(i + 1) % 4];
    return mix(a, b, position - float(i));
  }

  struct Gas { float3 light; float alpha; };

  // Light from the disk where a ray meets it, at radius r and azimuth phi.
  // `stepX` and `stepY` say how far (azimuth, log radius) moves from one pixel to
  // the next.
  static Gas gasAt(constant Uniforms &u, texture2d<float> gasTexture, float r, float phi,
                   float2 stepX, float2 stepY, float x, float order) {
    constexpr sampler gasSampler(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(8));
    Gas none = { float3(0.0), 0.0 };
    float outer = u.outerEdge;
    if (r < u.innerEdge * 0.9 || r > outer * 1.35) return none;
    float across = saturate((r - u.innerEdge) / (outer - u.innerEdge));

    // Gas closer in orbits faster and would wind any pattern into a smear. Two
    // copies of the pattern take turns, each starting over while it is invisible.
    float spin = pow(r, -1.5);
    float radial = log(r / u.innerEdge) * 0.62;
    const float cycle = 78.0;
    float3 gas = float3(0.0);
    float total = 0.0;
    for (int k = 0; k < 2; k++) {
      float turn = u.diskTime / cycle + 0.5 * float(k);
      float part = fract(turn), n = floor(turn) + 31.0 * float(k);
      float weight = 1.0 - abs(2.0 * part - 1.0);
      float wound = spin * part * cycle;
      float2 where = float2((phi - wound) / 6.2831853 + hash21(float2(n, 3.7)),
                            radial + hash21(float2(n, 9.1)));
      float2 dx = float2((stepX.x + 1.5 * wound * stepX.y) / 6.2831853, 0.62 * stepX.y);
      float2 dy = float2((stepY.x + 1.5 * wound * stepY.y) / 6.2831853, 0.62 * stepY.y);
      gas += weight * gasTexture.sample(gasSampler, where, gradient2d(dx, dy)).rgb;
      total += weight * weight;
    }
    // Averaging two copies washes the pattern out, most when both are half there.
    // This puts the contrast back. The filaments are added light and stay as is.
    float2 mixed = (gas.xy - 0.5) / sqrt(total) + 0.5;
    float density = smoothstep(0.30, 0.78, mixed.x * 0.72 + mixed.y * 0.40);
    float threads = gas.z;

    // The outer edge frays: thick gas reaches further out than thin gas.
    float reach = outer * (0.74 + 0.62 * saturate(mixed.y * 0.7 + mixed.x * 0.5 - 0.12));
    float body = smoothstep(u.innerEdge * 0.96, u.innerEdge * 1.08, r)
               * (1.0 - smoothstep(reach * 0.52, reach, r));
    // It catches fire at the inner edge and burns outward.
    float front = mix(-0.35, 1.45, u.ignition);
    float lit = 1.0 - smoothstep(front - 0.35, front, across);

    // Sound enters at the rim and takes a moment to fall to the center, so the
    // disk carries the last second of speech as rings.
    float heard = pow(voiceAt(u, (1.0 - across) * 0.62), 1.7) * u.voiceGain;

    // Orbiting toward us shifts light up and makes it brighter, away dims it.
    float g = sqrt(max(0.02, 1.0 - 3.0 / r)) / (1.0 + spin * x * sin(u.tilt));
    float beam = pow(g * 1.18, 2.35);

    float falloff = pow(u.innerEdge / r, 1.9);
    float rim = smoothstep(0.97, 1.05, r / u.innerEdge) * exp(-(r / u.innerEdge - 1.0) / 0.13)
              * mix(0.35, 1.35, density);
    float heat = (0.24 + 0.66 * falloff + 0.35 * rim) * mix(0.80, 1.18, saturate(g)) * u.heat
               + 0.50 * heard + 0.24 * (density - 0.5);
    float power = (0.05 + 0.95 * falloff + 3.0 * rim) * mix(0.10, 1.25, density * density) * u.heat;
    power += threads * (0.12 + 1.5 * falloff) * (0.55 + 1.5 * heard);
    power *= (0.60 + 3.2 * heard) * (1.0 + 0.55 * u.voice * u.voiceGain);

    if (u.churn > 0.001) {
      // Two clumps of gas circling fast, each trailing a wake.
      float lap = fract((u.time * 4.6 - phi - 2.4 * across) / 3.14159265);
      float wake = pow(lap, 3.2) * (1.0 - smoothstep(0.86, 1.0, lap));
      float lane = exp(-pow((across - 0.14) / 0.24, 2.0));
      power += u.churn * wake * lane * 2.4;
      heat += u.churn * wake * lane * 0.4;
    }
    if (u.flarePower > 0.001) {
      float ring = exp(-pow((across - u.flare * 1.15) / 0.13, 2.0));
      power += u.flarePower * ring * 3.2;
      heat += u.flarePower * ring * 0.7;
    }

    float3 color = glow(heat);
    if (u.error > 0.001) {
      float grey = dot(color, float3(0.4, 0.5, 0.1));
      color = mix(color, float3(1.15, 0.10, 0.05) * (0.35 + grey), u.error);
    }

    Gas out;
    out.light = color * power * beam * body * lit;
    out.alpha = body * lit * saturate(0.42 + 0.85 * density) * mix(1.0, 0.5, across);
    // Light that went around the hole first has lost some on the way.
    out.light *= order > 0.5 ? 0.62 : 1.0;
    return out;
  }

  // ---- The scene --------------------------------------------------------

  fragment float4 sceneFragment(Quad in [[stage_in]],
                                constant Uniforms &u [[buffer(0)]],
                                texture2d<float> table [[texture(0)]],
                                texture2d<float> gasTexture [[texture(1)]]) {
    float2 pixel = (in.uv - 0.5) * u.resolution;
    pixel.y = -pixel.y;
    float size = max(u.presence, 0.001);
    float2 p = pixel / (u.pixelsPerM * size) - u.shift;
    float cr = cos(u.roll), sr = sin(u.roll);
    p = float2(cr * p.x + sr * p.y, -sr * p.x + cr * p.y);
    float onePixel = 1.0 / (u.pixelsPerM * size);

    float b = max(length(p), 1e-4);
    float sinA = p.y / b, cosA = p.x / b;
    float st = sin(u.tilt), ct = cos(u.tilt);

    float3 light = float3(0.0);
    float through = 1.0;   // how much of what lies behind still shows

    // A ray can cross the disk's plane more than once: in front of the hole or
    // over its top, then again after passing around the back.
    float firstCrossing = atan2(ct, -sinA * st);
    for (int order = 0; order < 2; order++) {
      float angle = firstCrossing + 3.14159265 * float(order);
      float depth = rayDepth(table, b, angle);
      float r = 1.0 / clamp(depth, 0.03, 0.5);
      float2 hit = float2(sin(angle) * cosA, sin(angle) * sinA * ct - cos(angle) * st);
      // Taken from the direction itself. The azimuth jumps by a full turn on one
      // side of the disk, and a texture lookup would show that as a dashed line.
      float2 stepX = float2(hit.x * dfdx(hit.y) - hit.y * dfdx(hit.x), dfdx(r) / r);
      float2 stepY = float2(hit.x * dfdy(hit.y) - hit.y * dfdy(hit.x), dfdy(r) / r);
      if (depth <= 0.03 || depth >= 0.5) continue;

      // Next to the ring the second image is thinner than a pixel and would break
      // up into dashes. The ring below stands in for it.
      float solid = order == 0 ? 1.0 : smoothstep(horizonB * 1.015, horizonB * 1.05, b);
      Gas gas = gasAt(u, gasTexture, r, atan2(hit.y, hit.x), stepX, stepY, p.x, float(order));
      light += through * solid * gas.light;
      through *= 1.0 - solid * gas.alpha;
    }

    // Light that circled the hole before it got away, piled up into one line.
    float ringB = horizonB * 1.012;
    float ringWidth = max(0.042, onePixel * 0.7);
    float ringShape = exp(-pow((b - ringB) / ringWidth, 2.0));
    float ringBeam = pow(1.0 / (1.0 + 0.46 * cosA * st), 3.4) * 0.8;
    float awake = 0.16 + 0.84 * u.ignition;
    float3 ringColor = mix(glow(1.02 * u.heat + 0.25 * u.voice), float3(1.0, 0.16, 0.08), u.error);
    light += through * ringColor * ringShape * ringBeam * awake
           * (1.15 + 1.6 * u.voice * u.voiceGain + 5.0 * u.flarePower * (1.0 - u.flare));

    float shadow = 1.0 - smoothstep(horizonB - onePixel, horizonB + onePixel, b);

    // A pocket of dark space, so the light has something to glow against on a
    // bright desktop. It is as large as the fire: an unlit hole on a white page
    // would otherwise sit in a grey cloud.
    float2 q = float2(p.x * mix(1.0, 0.72, u.space), p.y - 1.2 * u.space);
    float reach = max(length(q) - horizonB * mix(0.9, 1.15, u.space), 0.0) / mix(1.5, 3.1, u.space);
    float pocket = u.shade * mix(0.5, 1.0, u.space) * exp(-reach * reach);
    // Between the hole and the disk hardly anything of the page may show. Text there
    // would make the whole thing look like a sticker.
    pocket = max(pocket, 0.94 * u.space * (1.0 - smoothstep(1.12, 1.62, length(q) / horizonB)));

    float alpha = 1.0 - through * (1.0 - shadow) * (1.0 - pocket);
    return float4(light, alpha) * smoothstep(0.0, 0.05, u.presence);
  }

  // ---- Final color ------------------------------------------------------

  fragment float4 finishFragment(Quad in [[stage_in]],
                                 constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]],
                                 texture2d<float> bloom [[texture(1)]]) {
    float4 s = scene.sample(smooth, in.uv);
    float3 halo = bloom.sample(smooth, in.uv).rgb * u.bloom;
    // A wide blur of white-hot light is grey. Real glow keeps the fire's color.
    halo *= float3(1.0, 0.80, 0.56);
    // Fade out before the edge of the window, in a round shape, or the edge shows.
    float edge = 1.0 - smoothstep(0.52, 0.98, length((in.uv - 0.5) * 2.0));
    // A lens would spill light over the hole too, but it has to stay black.
    float2 pixel = (in.uv - 0.5) * u.resolution * float2(1.0, -1.0);
    float2 fromCenter = pixel / (u.pixelsPerM * max(u.presence, 0.001)) - u.shift;
    float inside = length(fromCenter) / horizonB;
    halo *= mix(0.07, 1.0, smoothstep(0.94, 1.42, inside));
    float3 c = s.rgb + halo * edge;

    // Saturates like film: orange goes to gold to white instead of clipping.
    c = encode(1.0 - exp(-c));

    // Glow acts as paint, as opaque as it is bright. Added light would vanish on
    // a white page.
    float paint = max(max(c.r, c.g), c.b);
    float alpha = max(s.a, min(paint, 1.0));

    return dithered(c, alpha, in.position.xy);
  }
  """
}
