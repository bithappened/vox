// swift-format-ignore-file

// MARK: - VU Deck shader
//
// Metal source, compiled once at launch, after `ShaderPainter.common`.
//
// Units: one unit is 50 points at scale 1. The case is 3.44 wide and stands on y = 0.
// Its front lies in the plane z = 0 and faces +z.

// swiftlint:disable:next type_body_length
enum VUMeterShader {
  static let source = """
  // Mirrors VUMeterUniforms in VUMeterScene.swift, field by field.
  struct Uniforms {
    float2 resolution;   // pixels
    float  size;         // of the meter, 1 is full
    float  opacity;      // 0 gone, 1 solid

    float4 camera;       // yaw, pitch, distance, half the height of the picture
    float4 target;       // xyz of the point the camera looks at
    float4 needle;       // sine and cosine of its angle; a light on the glass: place, strength
    float4 bulbs;        // rgb of the light on the dial, brightness
    float4 state;        // rgb of the state lamp, brightness
    float4 peak;         // rgb of the peak lamp, brightness
  };

  // ---- Measures -----------------------------------------------------------

  constant float3 caseHalf = float3(1.72, 1.03, 0.475);
  constant float3 caseMiddle = float3(0.0, 1.10, -0.475);
  constant float  caseCorner = 0.30;
  constant float2 plateHalf = float2(1.59, 0.90);
  constant float  plateCorner = 0.17;
  constant float  plateZ = -0.055;
  constant float2 windowMiddle = float2(0.0, 1.225);
  constant float2 windowHalf = float2(1.43, 0.645);
  constant float  windowCorner = 0.21;
  constant float  glassZ = -0.062;
  constant float  paperZ = -0.27;
  constant float  needleZ = -0.170;
  constant float2 pivot = float2(0.0, \(VUScale.pivotY));   // from the middle of the window
  constant float2 coverMiddle = float2(0.0, -1.844);
  constant float  coverRadius = 1.409;
  constant float  scaleRadius = \(VUScale.radius);
  constant float  needleLength = scaleRadius + 0.050;
  constant float2 lampAt = float2(1.235, 0.350);
  constant float  lensRadius = 0.092;
  constant float2 bulbAt = float2(1.02, -0.70);
  constant float2 dialSize = float2(3.0, 1.5);
  constant float2 letterSize = float2(3.2, 0.4);

  // ---- Noise --------------------------------------------------------------

  static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
  }

  // Value noise that repeats every `period` cells, so the pattern has no seam.
  static float tiledNoise(float2 p, float2 period, float seed) {
    float2 cell = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float2 a = fmod(cell, period), b = fmod(cell + 1.0, period);
    float s = seed * 17.13;
    float n00 = hash21(a + s), n10 = hash21(float2(b.x, a.y) + s);
    float n01 = hash21(float2(a.x, b.y) + s), n11 = hash21(b + s);
    return mix(mix(n00, n10, f.x), mix(n01, n11, f.x), f.y);
  }

  // Red: the tone of the wood. Green: its pores. Blue: brush marks. Alpha: paper.
  kernel void makeMaterials(texture2d<float, access::write> out [[texture(0)]],
                            uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height());

    // Year rings, seen as long lines that wander a little.
    float wander = 2.4 * (tiledNoise(uv * float2(3, 2), float2(3, 2), 1.0) - 0.5)
                 + 0.9 * (tiledNoise(uv * float2(8, 6), float2(8, 6), 2.0) - 0.5)
                 + 0.16 * (tiledNoise(uv * float2(30, 30), float2(30, 30), 3.0) - 0.5);
    float ring = fract(uv.y * 26.0 + wander + 8.0);
    // Each ring starts light, gets darker and ends with a sharp edge.
    float year = smoothstep(0.0, 0.16, ring) * (1.0 - 0.9 * pow(ring, 1.8));
    float band = tiledNoise(uv * float2(2, 7) + 1.0, float2(2, 7), 4.0);
    float fibre = tiledNoise(uv * float2(14, 500), float2(14, 500), 5.0) * 0.55
                + tiledNoise(uv * float2(30, 250), float2(30, 250), 6.0) * 0.45;
    float tone = 0.34 * year + 0.38 * band + 0.28 * fibre;

    // Pores are fine dark strokes along the grain.
    float dash = tiledNoise(uv * float2(110, 512), float2(110, 512), 7.0);
    float where = tiledNoise(uv * float2(16, 60), float2(16, 60), 8.0);
    float pore = smoothstep(0.70, 0.95, dash + 0.30 * (where - 0.5));

    float brush = 0.5 * tiledNoise(uv * float2(5, 512), float2(5, 512), 9.0)
                + 0.3 * tiledNoise(uv * float2(11, 256), float2(11, 256), 10.0)
                + 0.2 * tiledNoise(uv * float2(3, 128), float2(3, 128), 11.0);

    float paper = 0.5 * tiledNoise(uv * float2(1024, 512), float2(1024, 512), 12.0)
                + 0.5 * tiledNoise(uv * float2(384, 192), float2(384, 192), 13.0);
    out.write(float4(tone, pore, brush, paper), id);
  }

  constexpr sampler tiled(address::repeat, filter::linear, mip_filter::linear);
  constexpr sampler grained(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(8));
  constexpr sampler printed(address::clamp_to_edge, filter::linear, mip_filter::linear);

  // ---- Shapes -------------------------------------------------------------

  static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
  }
  static float smax(float a, float b, float k) { return -smin(-a, -b, k); }

  static float rect2(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
  }
  // A plate with the outline `side`, from -half_ to half_, with rounded edges.
  static float slab(float side, float z, float half_, float round_) {
    float2 c = float2(side, abs(z) - half_) + round_;
    return length(max(c, 0.0)) + min(max(c.x, c.y), 0.0) - round_;
  }

  enum Part { woodPart = 1, platePart, bezelPart, trimPart, wallPart, paperPart, coverPart, collarPart, lensPart, screwPart, footPart };

  static float2 nearer(float2 a, float2 b) { return a.x < b.x ? a : b; }

  static __attribute__((noinline)) float2 map(float3 p) {
    float2 q = p.xy - caseMiddle.xy;
    float outline = rect2(q, caseHalf.xy, caseCorner);
    float front = rect2(q, plateHalf, plateCorner);
    float wood = slab(outline, p.z - caseMiddle.z, caseHalf.z, 0.095);
    wood = smax(wood, -max(front, -0.36 - p.z), 0.035);
    float2 d = float2(wood, woodPart);

    float3 f = float3(abs(p.x) - 1.22, p.y - 0.045, abs(p.z - caseMiddle.z) - 0.27);
    float foot = slab(rect2(f.xz, float2(0.15, 0.085), 0.08), f.y, 0.045, 0.02);
    d = nearer(d, float2(foot, footPart));

    float2 w = p.xy - windowMiddle;
    float window = rect2(w, windowHalf, windowCorner);
    float recess = max(window, paperZ - p.z);
    float plate = max(slab(front + 0.010, p.z - (plateZ - 0.15), 0.15, 0.016), -recess);
    d = nearer(d, float2(plate, platePart));
    if (window < 0.0) {
      if (p.z < plateZ - 0.016) d.y = p.z < paperZ + 0.004 ? paperPart : wallPart;
      // A shallow dome over the needle's bearing, wide enough that the needle comes out
      // from under it at rest too.
      float3 h = float3(w - coverMiddle, p.z - paperZ);
      float dome = smax(length(h + float3(0, 0, 2.223)) - 2.700, length(h.xy) - coverRadius, 0.110);
      d = nearer(d, float2(dome, coverPart));
    }
    if (p.z < plateZ - 0.016) return d;

    // The bezel is a ring around the window that slopes toward the glass, with a bead of
    // bright metal at its inner edge.
    float2 b = float2(window - 0.038, p.z - plateZ - 0.022);
    float ring = rect2(b, float2(0.032, 0.054), 0.024);
    ring = smax(ring, dot(b, float2(-0.66, 0.751)) - 0.024, 0.016);
    d = nearer(d, float2(ring, bezelPart));
    d = nearer(d, float2(length(float2(window + 0.004, p.z - plateZ - 0.006)) - 0.0140, trimPart));

    float3 a = float3(abs(p.x) - lampAt.x, p.y - lampAt.y, p.z - plateZ);
    float r = length(a.xy);
    float collar = rect2(float2(r - 0.103, a.z - 0.006), float2(0.015, 0.030), 0.012);
    float lens = max(length(a + float3(0, 0, 0.060)) - 0.112, r - lensRadius);
    d = nearer(d, float2(collar, collarPart));
    d = nearer(d, float2(lens, lensPart));

    float3 s = float3(abs(p.x) - 1.487, abs(q.y) - 0.787, p.z - plateZ);
    float head = smax(length(s + float3(0, 0, 0.120)) - 0.141, length(s.xy) - 0.047, 0.008);
    if (head < 0.03) {
      // Each screw is turned to a different angle.
      float turn = p.x > 0.0 ? (q.y > 0.0 ? 0.62 : 2.20) : (q.y > 0.0 ? 1.25 : -0.42);
      float slot = abs(s.y * sign(q.y) * cos(turn) - s.x * sign(p.x) * sin(turn)) - 0.0085;
      head = smax(head, -max(slot, 0.003 - s.z), 0.004);
    }
    d = nearer(d, float2(head, screwPart));
    return d;
  }

  // The surface's normal, and in w how sharply it bends: 1 / radius for a rod, and
  // negative in a groove.
  static float4 normalAt(float3 p, float e) {
    const float2 k = float2(1, -1);
    float a = map(p + k.xyy * e).x, b = map(p + k.yyx * e).x;
    float c = map(p + k.yxy * e).x, d = map(p + k.xxx * e).x;
    float bend = (a + b + c + d - 4.0 * map(p).x) / (2.0 * e * e);
    return float4(normalize(k.xyy * a + k.yyx * b + k.yxy * c + k.xxx * d), bend);
  }

  // ---- Light --------------------------------------------------------------

  constant float3 keyDir = float3(-0.4685, 0.6950, 0.5455);

  static float band(float x, float size, float soft) {
    return smoothstep(-size - soft, -size + soft, x) - smoothstep(size - soft, size + soft, x);
  }

  // A lamp with a flat front, `size` wide and high at a distance of 1. `soft` blurs it.
  static float panelLight(float3 d, float3 axis, float2 size, float2 soft) {
    float3 right = normalize(cross(float3(0, 1, 0), axis));
    float3 up = cross(axis, right);
    float z = dot(d, axis);
    if (z <= 0.02) return 0.0;
    float2 q = float2(dot(d, right), dot(d, up)) / z;
    float2 across = clamp(q / size, -1.0, 1.0);
    return band(q.x, size.x, soft.x) * band(q.y, size.y, soft.y) * (0.72 + 0.34 * across.y - 0.14 * across.x);
  }

  // Where a direction meets a wall behind the camera, on axes that lean to the right.
  static float2 leaning(float3 d) {
    float2 q = d.xy / max(d.z, 0.05) - float2(-0.150, -0.17);
    return float2(0.930 * q.x - 0.367 * q.y, 0.930 * q.y + 0.367 * q.x);
  }

  // Two white cards beside the camera, a little tilted. Glass and metal that face the
  // camera need something to mirror, or they look like paint.
  static float cardLight(float3 d, float2 soft) {
    if (d.z <= 0.05) return 0.0;
    float2 q = leaning(d);
    float cards = band(q.x, 0.082, soft.x) + band(q.x - 0.112, 0.011, soft.x);
    return cards * smoothstep(-0.22 - soft.y, 0.24 + soft.y, q.y);
  }

  // The photo studio around the meter, seen in direction d. `rough` blurs it, sideways
  // and upward. `spread` is how much of the studio one pixel shows. On a thin edge
  // that is a lot, and a sharp picture of the lamps would break up into dots.
  static float3 studio(float3 d, float2 rough, float spread) {
    float2 soft = 0.004 + rough + spread;
    float3 c = mix(float3(0.30, 0.25, 0.22), float3(0.42, 0.44, 0.50), smoothstep(-0.7, 0.1, d.y));
    c = mix(c, float3(0.62, 0.68, 0.80), smoothstep(0.0, 1.0, d.y));
    c *= 0.40;
    float energy = 1.0 / ((1.0 + 2.2 * rough.x) * (1.0 + 2.2 * rough.y));
    c += energy * float3(1.00, 0.95, 0.88) * 9.0 * panelLight(d, keyDir, float2(0.46, 0.34), soft);
    c += energy * float3(1.00, 0.97, 0.93) * 5.0 * panelLight(d, normalize(float3(0.10, 0.82, 0.57)), float2(1.50, 0.13), soft);
    c += energy * float3(0.72, 0.86, 1.00) * 6.0 * panelLight(d, normalize(float3(0.92, 0.28, -0.12)), float2(0.16, 0.80), soft);
    c += energy * float3(1.00, 0.80, 0.62) * 2.2 * panelLight(d, normalize(float3(-0.90, 0.10, -0.42)), float2(0.20, 0.60), soft);
    c += energy * float3(1.00, 0.97, 0.92) * 1.7 * cardLight(d, soft);
    return c;
  }

  static float softShadow(float3 p, float3 dir, float k, float far, int steps) {
    float result = 1.0, t = 0.012;
    for (int i = 0; i < steps; i++) {
      float d = map(p + dir * t).x;
      result = min(result, k * d / t);
      t += clamp(d, 0.012, 0.12);
      if (result < 0.002 || t > far) break;
    }
    result = saturate(result);
    return result * result * (3.0 - 2.0 * result);
  }

  static float occlusion(float3 p, float3 n) {
    float o = 0.0, w = 1.0;
    for (int i = 0; i < 5; i++) {
      float h = 0.010 + 0.035 * float(i);
      o += (h - map(p + n * h).x) * w;
      w *= 0.78;
    }
    return saturate(1.0 - 2.4 * o);
  }

  // ---- Wood ---------------------------------------------------------------

  // The case is wrapped in one sheet of veneer. Its grain runs around the case, and
  // over the front edge.
  static float2 veneer(float3 p) {
    float2 q = p.xy - caseMiddle.xy;
    float2 straight = caseHalf.xy - caseCorner;
    float arc = caseCorner * 1.5707963;
    float2 c = abs(q) - straight;
    float s = c.x > 0.0 && c.y > 0.0 ? straight.x + atan2(c.x, c.y) * caseCorner
            : c.y > c.x ? min(abs(q.x), straight.x) : straight.x + arc + straight.y - min(abs(q.y), straight.y);
    float quarter = straight.x + arc + straight.y;
    if (q.y < 0.0) s = 2.0 * quarter - s;
    if (q.x < 0.0) s = -s;
    float across = p.z - min(rect2(q, caseHalf.xy, caseCorner), 0.0);
    return float2(s / (4.0 * quarter) * 3.0, across / 1.2);
  }

  // `across` and `down` are the steps on the wood that lead to the next pixels. The top of
  // the case is seen at a flat angle, where a pixel covers a long piece of it.
  static float3 walnut(float3 p, float3 across, float3 down, texture2d<float> stuff, thread float &pore) {
    float2 uv = veneer(p), dx = veneer(p + across) - uv, dy = veneer(p + down) - uv;
    dx -= round(dx);
    dy -= round(dy);
    float4 t = stuff.sample(grained, uv + float2(0.13, 0.31), gradient2d(dx, dy));
    float3 c = mix(float3(0.034, 0.013, 0.007), float3(0.165, 0.068, 0.031), smoothstep(0.20, 0.52, t.r));
    c = mix(c, float3(0.300, 0.142, 0.066), smoothstep(0.50, 0.84, t.r));
    pore = t.g;
    return c * (1.0 - 0.45 * t.g);
  }

  // ---- The dial -----------------------------------------------------------

  // How far a point is from the edge of a needle that runs from one point to another.
  static float needleEdge(float2 w, float2 from, float2 to, float base, float tip) {
    float2 pa = w - from, ba = to - from;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    return length(pa - ba * h) - mix(base, tip, h);
  }

  // The light that arrives at a point of the paper. `halo` is the part next to the bulbs,
  // which is bright enough to glow.
  static float3 paperLight(float2 w, constant Uniforms &u, thread float3 &halo) {
    float2 tip = pivot + u.needle.xy * needleLength;
    float lift = needleZ - paperZ;

    // The studio's lamp, through the window and past the needle.
    float2 slant = -keyDir.xy / keyDir.z * 0.60;
    float key = 1.0 - smoothstep(-0.17, 0.10, rect2(w - slant * (0.01 - paperZ), windowHalf, windowCorner));
    float shade = 1.0 - smoothstep(-0.016, 0.034, needleEdge(w - slant * lift, pivot, tip, 0.016, 0.009));
    float edge = rect2(w, windowHalf, windowCorner);
    float open = 0.35 + 0.65 * smoothstep(0.0, -0.35, edge);
    float3 light = float3(1.0, 0.95, 0.88) * 0.21 * key * (1.0 - 0.85 * shade);
    light += float3(0.40, 0.44, 0.52) * 0.21 * open * (1.0 - 0.40 * shade);

    // Two bulbs behind the lower edge.
    float glow = 0.0, hot = 0.0;
    for (float side = -1.0; side <= 1.0; side += 2.0) {
      float2 b = bulbAt * float2(side, 1.0);
      float d2 = dot(w - b, w - b);
      float shine = 1.0 / (1.0 + d2 * 3.0);
      float spot = 1.0 / (1.0 + d2 * 26.0);
      // The needle's shadow falls away from the bulb.
      float grow = 0.18 / (0.18 - lift);
      float2 p0 = b + (pivot - b) * grow, p1 = b + (tip - b) * grow;
      float dark = 1.0 - smoothstep(-0.030, 0.060, needleEdge(w, p0, p1, 0.018, 0.010));
      glow += shine * (1.0 - 0.40 * dark);
      hot += spot;
    }
    glow *= (1.0 - 0.55 * shade) * mix(0.72, 1.0, open);
    float3 near = u.bulbs.w * mix(u.bulbs.rgb, float3(1.0), 0.35) * hot * 4.0;
    halo = near * 0.08;
    // When the wires are only dark red, their light doesn't reach far.
    return light + u.bulbs.w * saturate(0.2 + u.bulbs.w) * u.bulbs.rgb * glow * 2.3 + near;
  }

  static float3 paperColor(float2 w, float footprint, texture2d<float> dial, texture2d<float> stuff) {
    float2 uv = float2(w.x / dialSize.x + 0.5, 0.5 - w.y / dialSize.y);
    float2 ink = dial.sample(printed, uv, level(max(0.0, log2(footprint * 683.0) - 0.35))).rg;
    // Strokes that are thinner than a pixel would turn gray, so they get more ink.
    ink = 1.0 - pow(1.0 - ink, float2(1.0 + 0.8 * smoothstep(0.0015, 0.0060, footprint)));
    float grain = stuff.sample(tiled, w * float2(0.55, 1.1), level(max(0.0, log2(footprint * 1126.0)))).a;
    float3 c = float3(0.92, 0.84, 0.68) * (0.95 + 0.10 * grain);
    c = mix(c, float3(0.009, 0.007, 0.006), ink.r);
    return mix(c, float3(0.42, 0.040, 0.022), ink.g);
  }

  // ---- Surfaces -----------------------------------------------------------

  // A lens of glass with a bulb under it. `a` is the point on the glass, from the middle
  // of the lens.
  static float3 lensLight(float3 a, float3 dir, float footprint, float4 lamp, thread float3 &glow) {
    // Follow the ray through the glass to the reflector below.
    float3 n = normalize(a + float3(0, 0, 0.060));
    float3 in_ = refract(dir, n, 1.0 / 1.5);
    float2 foot = a.xy + in_.xy / max(-in_.z, 0.2) * (a.z + 0.045);
    float r = length(foot) / lensRadius;
    float rings = 1.0 - 0.12 * smoothstep(0.0045, 0.0015, footprint) * (1.0 - cos(r * 34.0));
    float cup = rings * smoothstep(1.25, 0.55, r);
    float core = exp(-r * r * 7.0);
    float3 light = lamp.w * (lamp.rgb * (0.95 * cup + 0.9 * core) + mix(lamp.rgb, float3(1.0), 0.30) * 1.2 * core * core);
    glow += light;
    // When the lamp is off, the studio's light still shines through the colored glass.
    float through = 0.25 + 0.75 * smoothstep(-0.2, 0.9, dot(normalize(a.xy + 1e-4), float2(0.56, -0.83)) * r);
    return lamp.rgb * 0.26 * through * cup + light;
  }

  struct Surface { float3 albedo; float2 rough; float coat; float metal; float3 light; };

  static Surface surfaceAt(float3 p, float3 dir, int part, float footprint, constant Uniforms &u,
                           texture2d<float> letters, texture2d<float> stuff, thread float3 &n, thread float3 &glow) {
    const float3 nickel = float3(0.70, 0.64, 0.55);
    Surface s = { float3(0.012), float2(0.35), 0.0, 0.0, float3(0.0) };
    switch (part) {
      case woodPart: {
        float pore = 0.0;
        float3 across = float3(footprint, 0.0, 0.0), down = float3(0.0, footprint, 0.0);
        float facing = min(dot(n, dir), -0.05);
        s.albedo = walnut(p, across - dir * (n.x * footprint / facing), down - dir * (n.y * footprint / facing), stuff, pore);
        s.coat = 0.95 * (1.0 - 0.6 * pore);
        s.rough = float2(0.09);
        break;
      }
      case platePart: {
        float brush = stuff.sample(tiled, float2(p.x * 0.19, p.y * 0.83), level(max(0.0, log2(footprint * 853.0)))).b;
        n = normalize(n + float3(0.0, (brush - 0.5) * 0.24, 0.0));
        s.albedo = float3(1.02, 0.86, 0.63) * (0.90 + 0.20 * brush);
        s.metal = 1.0;
        s.rough = float2(0.11, 0.74);
        float2 uv = float2(p.x / letterSize.x + 0.5, 0.5 - (p.y - lampAt.y) / letterSize.y);
        if (uv.y > 0.0) {
          float lod = max(0.0, log2(footprint * 640.0) - 0.35);
          float ink = letters.sample(printed, uv, level(lod)).r;
          // Cut into the metal: the lower edge of each stroke faces the lamp and shines.
          float above = letters.sample(printed, uv + float2(-0.0022, -0.0220), level(lod)).r;
          s.albedo = mix(s.albedo * (1.0 + 0.55 * saturate(above - ink)), float3(0.012, 0.010, 0.009), ink);
          s.metal = 1.0 - ink;
        }
        break;
      }
      case bezelPart: s.coat = 0.9; s.rough = float2(0.07); break;
      case trimPart: s.albedo = nickel * 1.15; s.metal = 1.0; s.rough = float2(0.06); break;
      case wallPart: s.albedo = float3(0.42, 0.37, 0.30); break;
      case coverPart: s.albedo = float3(0.014); s.coat = 0.85; s.rough = float2(0.10); break;
      case collarPart: s.albedo = nickel; s.metal = 1.0; s.rough = float2(0.07); break;
      case screwPart: s.albedo = nickel; s.metal = 1.0; s.rough = float2(0.12); break;
      case footPart: s.coat = 0.05; break;
      case lensPart: {
        float3 a = p - float3(sign(p.x) * lampAt.x, lampAt.y, plateZ);
        s.light = lensLight(a, dir, footprint, p.x < 0.0 ? u.state : u.peak, glow);
        s.albedo = float3(0.0); s.coat = 1.1; s.rough = float2(0.02);
        break;
      }
      default: break;
    }
    return s;
  }

  static float3 shade(float3 p, float3 dir, int part, float footprint, constant Uniforms &u,
                      texture2d<float> dial, texture2d<float> letters, texture2d<float> stuff, thread float3 &glow) {
    float2 w = p.xy - windowMiddle;
    if (part == paperPart) return paperColor(w, footprint, dial, stuff) * paperLight(w, u, glow);

    float4 shape = normalAt(p, max(0.0008, footprint * 0.5));
    float3 n = shape.xyz, flat_ = n;
    float spread = min(abs(shape.w) * footprint * 0.8, 1.0);
    float groove = saturate(-shape.w * footprint);
    Surface s = surfaceAt(p, dir, part, footprint, u, letters, stuff, n, glow);
    // Next to the outline of a part this would go to 0, and the reflection to a full
    // mirror that sparkles.
    float nv = clamp(dot(n, -dir), 0.10, 1.0);

    float3 start = p + flat_ * 0.004;
    float key = softShadow(start, keyDir, 8.0, 0.9, 16);
    float ao = occlusion(p, flat_) * (1.0 - 0.9 * groove);
    // The lamp stands close, so the corner next to it gets more of its light.
    float3 lamp = caseMiddle + keyDir * 6.5 - p;
    key *= 42.0 / dot(lamp, lamp);
    float3 light = float3(1.0, 0.93, 0.84) * 1.70 * saturate(dot(n, keyDir)) * key;
    light += mix(float3(0.30, 0.24, 0.20), float3(0.62, 0.68, 0.80), 0.5 + 0.5 * n.y) * 0.40 * ao;
    light += float3(0.70, 0.86, 1.0) * 0.9 * saturate(dot(n, normalize(float3(0.86, 0.35, -0.38)))) * ao;
    light += float3(1.0, 0.78, 0.58) * 0.5 * saturate(dot(n, normalize(float3(-0.80, 0.15, -0.58)))) * ao;

    float3 r = reflect(dir, n);
    float clear = mix(ao, 1.0, 0.25 * (1.0 - groove));
    float fresnel = pow(1.0 - nv, 5.0);
    float3 mirror = studio(r, s.rough, spread) * clear;

    // The two lamps shine on what is around them. Brushed metal draws their light out
    // into a streak.
    for (float side = -1.0; side <= 1.0 && part != lensPart; side += 2.0) {
      float4 bulb = side < 0.0 ? u.state : u.peak;
      float3 to = float3(side * lampAt.x, lampAt.y, plateZ + 0.07) - p;
      float d2 = dot(to, to);
      light += bulb.rgb * bulb.w * 0.045 / (d2 + 0.012) * (0.3 + 0.7 * saturate(dot(n, to / sqrt(d2))));
      if (part == platePart) mirror += bulb.rgb * bulb.w * 2.4 * exp(-to.x * to.x * 90.0) / (1.0 + to.y * to.y * 60.0);
    }
    // The dial shines on the rim around it.
    if (part == bezelPart || part == wallPart || part == coverPart || part == trimPart) {
      float inside = part == wallPart ? 1.0 : saturate(dot(n.xy, -normalize(w)) * 0.9 + 0.25);
      float2 b = float2(abs(w.x) - bulbAt.x, w.y - bulbAt.y);
      float3 warm = u.bulbs.rgb * u.bulbs.w * inside * (0.35 + 1.1 / (1.0 + dot(b, b) * 6.0));
      // Below the cover the rim faces black plastic.
      if (part != coverPart) warm *= 1.0 - 0.88 * smoothstep(0.84, 0.62, abs(w.x)) * smoothstep(-0.45, -0.62, w.y);
      light += warm * (part == wallPart ? 1.5 : 1.0);
      mirror += warm * (part == trimPart ? 0.9 : 0.0);
      s.light += warm * (part == bezelPart ? 0.045 : 0.0);
    }

    float3 color = s.albedo * light * (1.0 - 0.85 * s.metal);
    color += mirror * s.albedo * mix(0.9, 1.25, fresnel) * s.metal;
    color += studio(r, s.rough, spread) * clear * s.coat * (0.045 + 0.70 * fresnel);
    return color + s.light;
  }

  // The needle, a thin rod of black paint. Returns its color and how much of the pixel
  // it covers.
  static float4 needleAt(float3 eye, float3 dir, float footprint, constant Uniforms &u) {
    float3 m = eye + dir * ((needleZ - eye.z) / dir.z);
    float2 rel = m.xy - windowMiddle - pivot, a = u.needle.xy;
    float along = dot(rel, a), across = dot(rel, float2(a.y, -a.x));
    float wide = mix(0.0190, 0.0095, saturate(along / needleLength));
    float cover = saturate(0.5 - (abs(across) - wide) / footprint) * saturate(0.5 - (along - needleLength) / footprint);
    float bend = clamp(across / wide, -1.0, 1.0) * 0.95;
    float3 n = float3(a.y * bend, -a.x * bend, sqrt(1.0 - bend * bend));
    float3 c = float3(0.008) + studio(reflect(dir, n), float2(0.22), 0.0) * 0.030;
    // The bulbs light its lower sides.
    c += u.bulbs.rgb * u.bulbs.w * 0.02 * abs(bend);
    return float4(c, cover);
  }

  // ---- Picture ------------------------------------------------------------

  static float deskShadow(float3 g) {
    float2 q = g.xz - caseMiddle.xz;
    float d = rect2(q, caseHalf.xz + float2(-0.05, 0.0), 0.12);
    float under = 1.0 - smoothstep(-0.12, 0.10, d);
    float near = exp(-max(d, 0.0) * 5.0);
    float2 far = (q - float2(0.10, 0.12)) / float2(1.75, 0.80);
    float wide = exp(-pow(dot(far, far), 1.5));
    return 1.0 - (1.0 - 0.55 * under) * (1.0 - 0.45 * near) * (1.0 - 0.35 * wide);
  }

  struct Scene { float4 color [[color(0)]]; float4 glow [[color(1)]]; };

  fragment Scene sceneFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                               texture2d<float> dial [[texture(0)]], texture2d<float> letters [[texture(1)]],
                               texture2d<float> stuff [[texture(2)]]) {
    float2 pixel = (in.uv - 0.5) * u.resolution;
    pixel.y = -pixel.y;
    float half_ = u.camera.w, distance_ = u.camera.z;
    float2 s = pixel / (0.5 * u.resolution.y) * half_;
    float cy = cos(u.camera.x), sy = sin(u.camera.x), cp = cos(u.camera.y), sp = sin(u.camera.y);
    float3 back = float3(sy * cp, sp, cy * cp);
    float3 right = float3(cy, 0.0, -sy);
    float3 up = cross(back, right);
    float3 dir = normalize(right * s.x + up * s.y - back * distance_);
    // A smaller case is the same as a camera that is further away.
    float3 eye = (u.target.xyz + back * distance_) / u.size;
    float footprint = half_ / (0.5 * u.resolution.y) / u.size;

    float3 low = float3(-1.74, 0.0, -0.96), high = float3(1.74, 2.14, 0.05);
    float3 t0 = (low - eye) / dir, t1 = (high - eye) / dir;
    float3 enter = min(t0, t1), leave = max(t0, t1);
    float t = max(enter.x, max(enter.y, enter.z)), end = min(leave.x, min(leave.y, leave.z));
    // How much of the pixel the meter covers. A ray that passes it by less than a pixel
    // still gets a part of its color, which keeps the outline smooth.
    float cover = 0.0, closest = footprint;
    float2 hit = float2(0.0);
    if (t < end) {
      float at = t;
      for (int i = 0; i < 160; i++) {
        float2 here = map(eye + dir * t);
        if (here.x < closest) { closest = here.x; hit = here; at = t; }
        if (here.x < 0.0004 + footprint * 0.10) { cover = 1.0; break; }
        t += here.x * 0.96;
        if (t > end) break;
      }
      cover = max(cover, 1.0 - closest / footprint);
      t = at;
    }

    Scene out = { float4(0.0), float4(0.0, 0.0, 0.0, 1.0) };
    if (cover < 1.0 && dir.y < -0.001) {
      float3 g = eye + dir * (-eye.y / dir.y);
      float dark = deskShadow(g) * (1.0 - smoothstep(1.45, 1.85, abs(g.x))) * (1.0 - smoothstep(0.6, 1.6, g.z));
      out.color = float4(float3(0.022, 0.010, 0.005) * dark, dark);
    }
    if (cover > 0.0) {
      float3 p = eye + dir * t;
      int part = int(hit.y + 0.5);
      float3 glow = float3(0.0);
      float3 color = shade(p, dir, part, footprint, u, dial, letters, stuff, glow);

      // Everything behind the glass.
      float2 g = (eye + dir * ((glassZ - eye.z) / dir.z)).xy - windowMiddle;
      if (p.z < glassZ && rect2(g, windowHalf, windowCorner) < 0.0) {
        if (p.z < needleZ && part != coverPart) {
          float4 rod = needleAt(eye, dir, footprint, u);
          color = mix(color, rod.rgb, rod.a);
        }
        // The glass bulges a little.
        float3 n = normalize(float3(g.x * 0.050, g.y * 0.085, 1.0));
        float fresnel = 0.040 + 0.96 * pow(1.0 - saturate(dot(n, -dir)), 5.0);
        float3 r = reflect(dir, n);
        float3 shine = studio(r, float2(0.003), 0.0);
        float2 q = leaning(r);
        float pass = band(q.x - u.needle.z, 0.026, 0.012) + 0.7 * band(q.x - u.needle.z + 0.052, 0.007, 0.007);
        shine += float3(1.0, 0.95, 0.86) * 6.5 * u.needle.w * pass;
        color = color * (1.0 - fresnel) + shine * fresnel;
      }
      out.color = float4(color, 1.0) * cover + out.color * (1.0 - cover);
      out.glow = float4(min(glow, 4.0) * cover, 1.0);
    }
    return out;
  }

  // ---- Final color --------------------------------------------------------

  // The curve film studios use, in Stephen Hill's fit: bright colors keep their hue
  // and roll off to white.
  static float3 film(float3 c) {
    const float3x3 into = float3x3(float3(0.59719, 0.07600, 0.02840), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777));
    const float3x3 out_ = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602));
    c = into * c;
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    return saturate(out_ * c);
  }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    // Average the finer picture down to one pixel, after the film curve, or one bright
    // sample would leave a jagged edge.
    float2 size = float2(scene.get_width(), scene.get_height());
    float detail = size.x / u.resolution.x;
    int n = clamp(int(ceil(detail - 0.05)), 1, 4);
    float4 sum = float4(0.0);
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
      float2 step = ((float2(x, y) + 0.5) / float(n) - 0.5) * detail / size;
      float4 c = scene.sample(smooth, in.uv + step);
      sum += float4(film(c.rgb / max(c.a, 1e-4) * 1.12) * c.a, c.a);
    }
    sum /= float(n * n);
    float3 halo = bloom.sample(smooth, in.uv).rgb * 0.13;
    float edge = 1.0 - smoothstep(0.70, 1.0, max(abs(in.uv.x - 0.5), abs(in.uv.y - 0.5)) * 2.0);
    halo = (1.0 - exp(-halo)) * edge;
    float3 c = 1.0 - (1.0 - sum.rgb) * (1.0 - halo);
    c = encode(saturate(c));
    float paint = max(halo.r, max(halo.g, halo.b));
    float alpha = 1.0 - (1.0 - sum.a) * (1.0 - saturate(paint * 1.4));
    return dithered(c, alpha, in.position.xy) * u.opacity;
  }
  """
}
