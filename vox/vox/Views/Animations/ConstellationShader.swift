// swift-format-ignore-file

// MARK: - Constellation shader
//
// Metal source, compiled once at launch, after `ShaderPainter.common`.

// swiftlint:disable:next type_body_length
enum ConstellationShader {
  static let source = """
  // Mirrors ConstellationUniforms in ConstellationScene.swift, field by field. The
  // lists follow behind it.
  struct Uniforms {
    float2 resolution;     // pixels
    float  time;           // seconds
    float  presence;       // 0 gone, 1 full size

    float4 camera;         // pitch, distance, half the height of the picture, height of the point it looks at
    float4 mood;           // how far the sky is up, voice, gold, error
    float4 toSky[3];       // rows of the turn from the ball's space into the sky's
    float4 toFigure[3];    // into the plane of the figure; w is the offset
    float4 comet;          // xyz, light
    float4 ring;           // xyz of its center, radius
    float4 signature;      // light of the ring, of the drawing; how much is drawn; light of the figure
    float4 name;           // number of the figure, light of its name, how much is written, its width in letter heights

    float4 stars[10];      // xyz, size
    float4 lights[10];     // glow, flash, gold; 1 if there is such a star
    float4 lines[10];      // numbers of its two stars; where the drawn part begins and ends
    float4 trails[10];     // light; how far the comet has come since it entered from either end; length
    float4 meteors[6];     // head and tail of each: xyz, light
    float4 voices[4];      // the voice of the last moments, newest first
  };

  // ---- Chance and noise ---------------------------------------------------

  // Whole numbers mix the same way on every GPU, which fract(sin(x)) does not.
  static uint3 shuffled(uint3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return v;
  }
  static float3 random3(int3 cell) { return float3(shuffled(uint3(cell + 4096)) >> 8u) / 16777216.0; }

  static float noise(float3 p) {
    int3 cell = int3(floor(p));
    float3 f = fract(p), w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float c[8];
    for (int i = 0; i < 8; i++) {
      int3 corner = int3(i & 1, (i >> 1) & 1, i >> 2);
      c[i] = dot(random3(cell + corner) * 2.0 - 1.0, f - float3(corner));
    }
    float4 x = mix(float4(c[0], c[2], c[4], c[6]), float4(c[1], c[3], c[5], c[7]), w.x);
    float2 y = mix(x.xz, x.yw, w.y);
    return mix(y.x, y.y, w.z);
  }
  static float cloud(float3 p, int octaves) {
    float sum = 0.0, size = 1.0;
    for (int i = 0; i < octaves; i++) {
      sum += size * noise(p);
      p = p * 2.03 + float3(17.3, 5.1, 9.7);
      size *= 0.52;
    }
    return sum;
  }
  static float ridges(float3 p, int octaves) {
    float sum = 0.0, size = 0.5, last = 1.0;
    for (int i = 0; i < octaves; i++) {
      float n = 1.0 - abs(noise(p)) * 2.2;
      n = max(n, 0.0); n *= n;
      sum += size * n * last;
      last = saturate(n * 1.6);
      p = p * 2.07 + float3(3.7, 11.9, 7.3);
      size *= 0.55;
    }
    return sum;
  }

  // ---- The nebula, made once ----------------------------------------------

  // Red: how dense the gas is. Green: how much of it is dark dust. Blue, alpha: which
  // of its colors it has.
  kernel void makeGas(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 p = (float3(id) + 0.5) / float(out.get_width()) * 2.0 - 1.0;
    float3 warp = float3(cloud(p * 1.4 + 11.0, 4), cloud(p * 1.4 + 37.0, 4), cloud(p * 1.4 + 71.0, 4));
    float3 q = p + 0.60 * warp;
    float height = q.z + 0.10 * cloud(p * 2.1 + 5.0, 2);
    float band = exp(-height * height / 0.075);
    float body = cloud(q * 1.8 + 3.0, 7);
    float threads = ridges(q * 2.2 + 9.0 + 0.30 * body, 6);
    // Banks of gas with an edge to them, threads that fray out of it, and a thin haze.
    float bank = smoothstep(0.04, 0.26, body + 0.22 * threads - 0.05);
    float density = band * (0.80 * bank * (0.55 + 0.75 * threads) + 0.45 * threads * threads + 0.04);
    float dust = band * smoothstep(0.02, 0.30, cloud(q * 2.6 + 53.0, 6) + 0.10 * threads) * smoothstep(-0.30, 0.10, body);
    float hue = saturate(0.5 + 1.4 * cloud(p * 1.2 + 23.0, 3));
    float hot = saturate(0.5 + 1.5 * cloud(p * 1.8 + 67.0, 3));
    float edge = 1.0 - smoothstep(0.84, 1.02, length(p));
    out.write(float4(saturate(density) * edge, saturate(dust) * edge, hue, hot), id);
  }

  constexpr sampler solid(address::clamp_to_edge, filter::linear);

  // Young stars inside the gas light it, and the gas casts shadows on itself.
  kernel void lightGas(texture3d<float, access::write> out [[texture(0)]], texture3d<float> matter [[texture(1)]],
                       uint3 id [[thread_position_in_grid]]) {
    const float3 suns[5] = { float3(0.45, 0.05, 0.10), float3(-0.30, 0.40, 0.12), float3(-0.20, -0.48, 0.10), float3(0.10, 0.70, 0.12), float3(0.62, -0.50, 0.10) };
    const float3 colors[5] = { float3(0.70, 0.95, 1.30), float3(1.05, 0.70, 1.10), float3(0.60, 0.95, 1.30), float3(0.90, 0.75, 1.20), float3(0.80, 0.80, 1.20) };
    float3 p = (float3(id) + 0.5) / float(out.get_width()) * 2.0 - 1.0;
    float4 here = matter.sample(solid, p * 0.5 + 0.5);
    float3 light = float3(0.035, 0.050, 0.13);
    for (int k = 0; k < 5; k++) {
      float3 way = suns[k] - p;
      float blocked = 0.0;
      for (int i = 0; i < 24; i++) {
        float4 m = matter.sample(solid, (p + way * (float(i) + 0.5) / 24.0) * 0.5 + 0.5);
        blocked += (m.r + m.g * 1.8) * length(way) / 24.0;
      }
      light += colors[k] * (exp(-blocked * 13.0) + 0.09 * exp(-blocked * 3.5)) * 0.14 / (dot(way, way) + 0.045);
    }
    float3 tint = mix(float3(0.05, 0.27, 1.00), float3(0.33, 0.11, 1.00), smoothstep(0.30, 0.72, here.b));
    tint = mix(tint, float3(0.85, 0.17, 0.72), smoothstep(0.55, 1.0, here.a) * 0.55);
    float3 c = here.r * (1.0 - 0.80 * here.g) * light * tint * 1.7;
    // Square roots keep the steps between dark values small.
    out.write(float4(sqrt(saturate(c)), saturate(here.r * 0.40 + here.g * 0.85)), id);
  }

  // ---- The drawings, made once --------------------------------------------

  // Mirrors ConstellationDrawing.Piece.
  struct Piece { float4 ends; float4 timesAndWidths; };
  constant float drawingReach = 0.96;    // what half a drawing's picture covers
  constant float strokeRange = 0.05;     // the largest distance it holds

  // Red: how close the next stroke is, 1 on it. Green: when the light gets there.
  kernel void drawFigures(texture2d_array<float, access::write> out [[texture(0)]], constant Piece *pieces [[buffer(0)]],
                          constant uint2 *ranges [[buffer(1)]], uint3 id [[thread_position_in_grid]]) {
    if (id.z >= out.get_array_size()) return;
    float2 p = ((float2(id.xy) + 0.5) / float(out.get_width()) * 2.0 - 1.0) * drawingReach;
    float nearest = 1.0, when = 1.0;
    uint2 range = ranges[id.z];
    for (uint i = range.x; i < range.x + range.y; i++) {
      Piece piece = pieces[i];
      float2 a = p - piece.ends.xy, ab = piece.ends.zw - piece.ends.xy;
      float h = saturate(dot(a, ab) / max(dot(ab, ab), 1e-8));
      float d = length(a - ab * h) - 0.0034 * mix(piece.timesAndWidths.z, piece.timesAndWidths.w, h);
      if (d < nearest) { nearest = d; when = mix(piece.timesAndWidths.x, piece.timesAndWidths.y, h); }
    }
    out.write(float4(1.0 - saturate(nearest / strokeRange), when, 0.0, 0.0), id.xy, id.z);
  }

  // ---- Studio -------------------------------------------------------------

  constant float3 keyDir = float3(-0.4685, 0.6950, 0.5455);

  static float rect2(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
  }
  static float panelLight(float3 d, float3 axis, float2 size, float round_, float soft) {
    float3 right = normalize(cross(float3(0, 1, 0), axis));
    float3 up = cross(axis, right);
    float z = dot(d, axis);
    if (z <= 0.02) return 0.0;
    float2 q = float2(dot(d, right), dot(d, up)) / z;
    return 1.0 - smoothstep(-soft, soft, rect2(q, size, round_));
  }
  // A strip of light that fades toward both ends.
  static float stripLight(float3 d, float3 axis, float2 size, float soft) {
    float3 right = normalize(cross(float3(0, 1, 0), axis));
    float3 up = cross(axis, right);
    float z = dot(d, axis);
    if (z <= 0.02) return 0.0;
    float2 q = float2(dot(d, right), dot(d, up)) / z / size;
    float along = saturate(1.0 - q.y * q.y);
    return along * along * (1.0 - smoothstep(1.0 - soft, 1.0 + soft, abs(q.x)));
  }
  static float3 studio(float3 d) {
    float3 c = mix(float3(0.08, 0.07, 0.08), float3(0.30, 0.34, 0.44), smoothstep(-0.6, 0.9, d.y));
    c += float3(0.74, 0.88, 1.00) * 7.0 * stripLight(d, normalize(float3(0.70, 0.10, -0.70)), float2(0.075, 0.95), 0.5);
    c += float3(1.00, 0.84, 0.70) * 2.5 * stripLight(d, normalize(float3(-0.62, -0.22, -0.75)), float2(0.06, 0.60), 0.5);
    return c;
  }
  // The large lamp as the front of the glass mirrors it: a window of light that follows
  // the edge and fades toward its lower end. x runs along the edge, y toward it.
  static float lampAt(float2 n, float soft) {
    float r = length(n);
    float2 q = float2((2.36 - atan2(n.y, n.x)) * 0.84, r - 0.835);
    // It is widest in its middle, as a flat lamp looks in a round mirror.
    float half_ = 0.064 - 0.16 * q.x * q.x;
    float d = min(rect2(q + float2(0.310, 0.0), float2(0.085, half_), 0.022),
                  rect2(q - float2(0.100, 0.0), float2(0.305, half_), 0.022));
    float shape = 1.0 - smoothstep(-soft, soft, d);
    float along = smoothstep(-0.46, 0.02, q.x);
    return shape * mix(0.10, 1.0, along) * mix(0.55, 1.0, smoothstep(-0.07, 0.03, q.y));
  }

  // ---- Inside the ball ----------------------------------------------------

  constant float glass = 1.21;      // how strongly it bends light
  constant float skySize = 0.80;    // the sky within the ball; the glass shows it 1.21 times as large

  static float3 toSky(float3 q, constant Uniforms &u) {
    return float3(dot(u.toSky[0].xyz, q), dot(u.toSky[1].xyz, q), dot(u.toSky[2].xyz, q));
  }

  // Stars as fine as dust, spread through all of the sky. The ray goes from cell to
  // cell of a grid, and each cell may hold one star.
  static float3 starDust(float3 o, float3 d, float half_, float cells, float share, float size, float time) {
    float3 p = (o - d * half_) * cells;
    float3 cell = floor(p), way = sign(d), inverse = 1.0 / max(abs(d), 1e-4);
    float3 next = (way * (cell - p) + 0.5 * way + 0.5) * inverse;
    float end = 2.0 * half_ * cells;
    float3 sum = float3(0.0);
    float s = size * cells;
    for (int i = 0; i < 64; i++) {
      float3 r = random3(int3(cell));
      float3 r2 = random3(int3(cell) + 977);
      float3 at = cell + 0.22 + 0.56 * r2;
      float3 q = at / cells;
      float inBand = exp(-q.z * q.z / 0.06);
      if (r.x < share * (0.18 + 1.6 * inBand) && dot(q, q) < 0.93) {
        float3 a = at - p;
        float3 off = a - d * dot(a, d);
        float bright = r.y * r.y; bright = 0.12 + bright * bright * 1.6;
        float twinkle = 0.75 + 0.25 * sin(time * (1.0 + 2.5 * r.z) + 40.0 * r2.x);
        float3 tint = mix(float3(0.62, 0.78, 1.25), float3(1.20, 0.92, 0.72), smoothstep(0.55, 1.0, r.z));
        float far2 = dot(off, off) / (s * s);
        sum += tint * bright * twinkle * (exp(-far2) + 0.05 * bright / (1.0 + far2 * 0.25));
      }
      float t = min(next.x, min(next.y, next.z));
      if (t > end) break;
      float3 pick = step(next, float3(t));
      cell += way * pick;
      next += pick * inverse;
    }
    return sum;
  }

  // The voice as it was a moment ago: it runs outward through the gas in waves.
  static float voiceAt(float far, constant Uniforms &u) {
    float i = min(far * 13.0, 14.999);
    int k = int(i);
    return mix(u.voices[k / 4][k % 4], u.voices[(k + 1) / 4][(k + 1) % 4], i - float(k));
  }

  struct Inside { float3 light; float3 glow; };

  static Inside insideAt(float3 o, float3 d, float half_, float footprint, float grain, constant Uniforms &u,
                         texture3d<float> gas, texture2d_array<float> drawings) {
    Inside out = { float3(0.0), float3(0.0) };
    float dawn = u.mood.x, voice = u.mood.y, gold = u.mood.z, error = u.mood.w;
    float3 so = toSky(o, u), sd = toSky(d, u);

    // The light of the figure's stars, for the gas around them.
    const float3 white = float3(0.62, 0.80, 1.25), golden = float3(1.35, 0.78, 0.26), ember = float3(1.1, 0.16, 0.05);
    float3 shine[10];
    for (int i = 0; i < 10; i++) {
      float4 l = u.lights[i];
      float3 tint = mix(mix(white, golden, l.z), ember, error);
      shine[i] = tint * (l.x * (0.45 + 1.1 * voice) + 2.2 * l.y * (1.0 - 0.8 * l.z)) * u.stars[i].w * u.signature.w * 0.030;
    }

    const int steps = 56;
    float dt = 2.0 * half_ / float(steps), through = 1.0, toFigure = 1.0;
    float3 sum = float3(0.0);
    for (int i = 0; i < steps; i++) {
      float t = -half_ + (float(i) + grain) * dt;
      float3 q = o + d * t;
      float4 m = gas.sample(solid, (so + sd * t) * 0.5 + 0.5);
      float front = smoothstep(0.55, -0.25, q.z);
      float density = m.a * mix(0.10, 1.0, front);
      float3 near = float3(0.0);
      for (int k = 0; k < 10; k++) {
        float3 r = u.stars[k].xyz - q;
        near += shine[k] / (dot(r, r) + 0.014);
      }
      float3 c = m.rgb * m.rgb * mix(0.15, 1.0, front) * 23.0 * (0.62 + 0.90 * voiceAt(length(q), u));
      c += near * (0.018 * (1.0 - 0.8 * gold) + 2.6 * density);
      sum += through * c * dt;
      through *= exp(-density * dt * 20.0);
      if (q.z > u.stars[0].z) toFigure = through;
    }

    // Behind everything: space, never quite black.
    float3 deep = mix(float3(0.004, 0.012, 0.052), float3(0.016, 0.006, 0.054), smoothstep(-0.7, 0.8, sd.x + 0.4 * so.y));
    sum += through * deep;
    // A star that is finer than a pixel covers all of it instead, and is dimmer for that.
    float large = max(0.0046, footprint * 0.8), small = max(0.0026, footprint * 0.7);
    float3 dust = starDust(so, sd, half_, 7.0, 0.16, large, u.time) * 2.4 * min(1.0, pow(0.0055 / large, 1.7))
                + starDust(so, sd, half_, 15.0, 0.20, small, u.time) * 1.1 * min(1.0, pow(0.0048 / small, 1.7));
    sum += dust * mix(through, 1.0, 0.25);

    // Where gas piles up it may get bright, but not brighter than the figure.
    float most = max(sum.r, max(sum.g, sum.b));
    sum /= 1.0 + 0.22 * most;

    float awake = mix(0.10, 1.0, dawn);
    out.light = sum * awake;
    out.light = mix(out.light, dot(out.light, float3(0.3, 0.4, 0.3)) * float3(0.78, 0.034, 0.018), error * 0.97);

    // The figure. The sky is a little darker around its lines, so that they stand out.
    float3 fig = float3(0.0);
    float shade = 0.0;
    for (int i = 0; i < 10; i++) {
      float4 line = u.lines[i], trail = u.trails[i];
      if (line.w <= line.z) continue;
      float3 a = u.stars[int(line.x)].xyz - o, b = u.stars[int(line.y)].xyz - o;
      a -= d * dot(a, d); b -= d * dot(b, d);
      float3 ab = b - a;
      float h = clamp(-dot(a, ab) / max(dot(ab, ab), 1e-6), line.z, line.w);
      float r = length(a + ab * h);
      shade = max(shade, trail.x * exp(-r * r / 0.0040));
      float w = max(0.0050, footprint * 0.62);
      float thin = 0.0050 / w;
      float core = exp(-r * r / (w * w)) * thin;
      float soft = 0.085 / (1.0 + r * r / 0.0004);
      float goldHere = mix(u.lights[int(line.x)].z, u.lights[int(line.y)].z, h);
      float3 tint = mix(mix(float3(0.45, 0.68, 1.25), float3(1.35, 0.74, 0.22), goldHere), float3(1.0, 0.14, 0.05), error);
      float ends = 0.55 + 0.45 * pow(abs(2.0 * h - 1.0), 2.0);
      fig += tint * (core * 1.7 + soft) * ends * trail.x * (0.75 + 0.8 * voice);
      // The comet's tail
      float behind = min(trail.y - h * trail.w, 1e3), behindB = trail.z - (1.0 - h) * trail.w;
      float tail = (behind >= 0.0 ? exp(-behind / 0.16) : 0.0) + (behindB >= 0.0 ? exp(-behindB / 0.16) : 0.0);
      fig += float3(0.75, 0.92, 1.25) * tail * u.comet.w * (exp(-r * r / (w * w * 2.2)) * 3.0 + soft * 6.0);
    }
    out.light *= 1.0 - 0.42 * shade * u.signature.w;
    for (int i = 0; i < 10; i++) {
      float4 l = u.lights[i];
      if (l.w < 0.5) continue;
      float3 a = u.stars[i].xyz - o;
      float3 off = a - d * dot(a, d);
      float r2 = dot(off, off), size = u.stars[i].w;
      float3 tint = mix(mix(float3(0.60, 0.80, 1.25), float3(1.40, 0.80, 0.26), l.z), float3(1.2, 0.22, 0.07), error);
      float twinkle = 0.92 + 0.08 * sin(u.time * 2.3 + float(i) * 2.1);
      float lit = l.x * (0.85 + 0.45 * voice) * twinkle;
      float s = max(0.0165 * size, footprint * 0.9);
      float core = exp(-r2 / (s * s));
      float halo = 1.0 / (1.0 + r2 / (0.0010 * size * size));
      fig += (mix(float3(4.0), tint * 1.5, error) + tint * 2.0) * core * (lit + 2.0 * l.y);
      float faint = max(0.0060, footprint * 0.8);
      fig += mix(float3(0.80, 0.90, 1.15), float3(0.9, 0.25, 0.12), error) * 0.75 * exp(-r2 / (faint * faint)) * (1.0 - l.x);
      fig += tint * halo * sqrt(halo) * (0.55 * lit + 2.6 * l.y);
      // Diffraction spikes, as in photographs of bright stars.
      float reach = size * (0.055 + 0.05 * voice * lit) * lit + 0.26 * l.y;
      float2 q = abs(off.xy);
      float w = max(0.0022, footprint * 0.5);
      float spikes = exp(-q.x / max(reach, 1e-3) * 2.2) * w * w / (w * w + q.y * q.y) + exp(-q.y / max(reach, 1e-3) * 2.2) * w * w / (w * w + q.x * q.x);
      fig += mix(tint, float3(1.0), 0.4) * spikes * (0.8 * lit + 2.6 * l.y);
    }
    if (u.comet.w > 0.005) {
      float3 a = u.comet.xyz - o;
      float3 off = a - d * dot(a, d);
      float r2 = dot(off, off), s = max(0.013, footprint * 0.9);
      fig += u.comet.w * (float3(6.0) * exp(-r2 / (s * s)) + float3(0.55, 0.85, 1.3) * 1.4 / pow(1.0 + r2 / 0.0011, 1.5));
    }
    for (int i = 0; i < 3; i++) {
      float4 head = u.meteors[i * 2], tail = u.meteors[i * 2 + 1];
      if (head.w <= 0.001) continue;
      float3 a = head.xyz - o, b = tail.xyz - o;
      a -= d * dot(a, d); b -= d * dot(b, d);
      float3 ab = b - a;
      float h = saturate(-dot(a, ab) / max(dot(ab, ab), 1e-6));
      float r = length(a + ab * h), w = max(0.0100 * (1.0 - h), footprint * 0.6);
      float fade = (1.0 - h) * sqrt(1.0 - h);
      fig += head.w * fade * (float3(4.2, 4.6, 5.4) * exp(-r * r / (w * w)) + float3(0.4, 0.7, 1.2) * 0.8 / (1.0 + r * r / 0.0007));
      fig += head.w * float3(3.0, 3.6, 4.6) / (1.0 + dot(a, a) / 0.00022) * 0.6;
    }
    // The drawing: light runs along its strokes and leaves a fine line behind.
    if (u.signature.y > 0.002) {
      float3 po = float3(dot(u.toFigure[0], float4(o, 1.0)), dot(u.toFigure[1], float4(o, 1.0)), dot(u.toFigure[2], float4(o, 1.0)));
      float3 pd = float3(dot(u.toFigure[0].xyz, d), dot(u.toFigure[1].xyz, d), dot(u.toFigure[2].xyz, d));
      float2 q = (po - pd * (po.z / pd.z)).xy;
      if (max(abs(q.x), abs(q.y)) < drawingReach) {
        float2 m = drawings.sample(solid, q / drawingReach * 0.5 + 0.5, uint(u.name.x)).rg;
        float r = (1.0 - m.r) * strokeRange, ahead = m.g - u.signature.z * 1.06;
        float w = max(footprint * 0.9, 0.0016);
        float line = (1.0 - smoothstep(0.0, w, r)) * min(1.0, 0.0030 / footprint + 0.45);
        float drawn = 1.0 - smoothstep(-0.02, 0.0, ahead);
        float tip = drawn * exp(ahead * 16.0) * (1.0 - smoothstep(0.96, 1.0, u.signature.z));
        float soft = exp(-r * r / 0.00016);
        fig += u.signature.y * (float3(1.30, 0.76, 0.30) * (line * 0.80 + soft * 0.05) * drawn + float3(1.5, 1.15, 0.7) * tip * (line * 2.0 + soft * 0.5));
      }
    }
    fig *= u.signature.w * mix(toFigure, 1.0, 0.5) * dawn;

    // The ring of a success: a bubble of light, brightest where the ray grazes it.
    if (u.signature.x > 0.001) {
      float3 a = u.ring.xyz - o;
      float along = dot(a, d);
      float miss2 = dot(a, a) - along * along, r = u.ring.w, w = 0.035;
      float x = max(r * r - miss2, 0.0);
      float shell = miss2 < r * r ? w * r / (sqrt(x) + w * 0.8) : exp(-(sqrt(miss2) - r) / (w * 0.5));
      fig += u.signature.x * float3(1.4, 0.82, 0.32) * shell * 1.6;
    }
    out.light += fig;
    out.glow = fig + dust * awake * 0.5;
    return out;
  }

  // ---- Stand --------------------------------------------------------------

  constant float ballHeight = 1.17;

  static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
  }
  // The stand is turned on a lathe, so its shape depends on the distance from the axis
  // and the height only.
  static float standMap(float3 p) {
    float2 q = float2(length(p.xz), p.y);
    float ring = length(q - float2(0.53, 0.2635)) - 0.050;
    float neck = rect2(q - float2(0.36, 0.165), float2(0.105, 0.09), 0.02);
    neck = max(neck, 0.075 - length(q - float2(0.535, 0.160)));
    float foot = rect2(q - float2(0.28, 0.034), float2(0.345, 0.034), 0.026);
    float rise = rect2(q - float2(0.26, 0.082), float2(0.285, 0.024), 0.018);
    return min(min(ring, smin(neck, rise, 0.03)), smin(foot, rise, 0.02));
  }
  static float3 standNormal(float3 p) {
    const float2 k = float2(1, -1) * 0.0008;
    return normalize(k.xyy * standMap(p + k.xyy) + k.yyx * standMap(p + k.yyx) + k.yxy * standMap(p + k.yxy) + k.xxx * standMap(p + k.xxx));
  }

  static float3 standLight(float3 p, float3 dir, float3 glowColor) {
    float3 n = standNormal(p);
    float3 toBall = float3(0.0, ballHeight, 0.0) - p;
    float far = length(toBall);
    float3 up = toBall / far;
    // How much of the light the ball and the ring above take away.
    float ball = 1.0 - saturate(dot(n, up) * 0.75 + 0.25) * 0.80 / (far * far);
    float ao = 1.0, w = 1.0;
    for (int i = 1; i <= 4; i++) { float h = 0.022 * float(i); ao -= (h - standMap(p + n * h)) * 7.0 * w; w *= 0.7; }
    ao = saturate(ao) * saturate(ball);
    float3 r = reflect(dir, n);
    float nv = saturate(dot(n, -dir));
    float3 brass = mix(float3(1.00, 0.70, 0.30), float3(1.0, 0.95, 0.85), pow(1.0 - nv, 5.0));
    // Polished metal shows what is around it: a light ceiling, a dark horizon, the desk.
    float side = dot(normalize(r.xz + 1e-4), normalize(keyDir.xz));
    float3 seen = float3(1.0, 0.98, 0.95) * mix(0.05, 1.5, pow(smoothstep(0.02, 0.95, r.y), 1.3)) * (0.40 + 0.75 * smoothstep(-0.4, 1.0, side));
    seen += float3(0.50, 0.40, 0.34) * 0.55 * smoothstep(-0.04, -0.55, r.y) * (0.5 + 0.5 * smoothstep(-0.6, 0.8, side));
    seen += float3(1.0, 0.97, 0.92) * 4.5 * panelLight(r, normalize(float3(-0.60, 0.34, 0.72)), float2(0.16, 0.55), 0.08, 0.10);
    seen += float3(0.80, 0.90, 1.0) * 3.0 * panelLight(r, normalize(float3(0.88, 0.26, 0.40)), float2(0.07, 0.70), 0.05, 0.07);
    float b = dot(-toBall, r), c = dot(toBall, toBall) - 1.0, h = b * b - c;
    if (h > 0.0 && b < 0.0) seen = mix(seen, float3(0.015, 0.02, 0.06) + glowColor * 0.55, smoothstep(0.0, 0.15, h));
    // In a corner light bounces between golden walls and gets deeper in color.
    float3 color = seen * mix(brass * brass * 0.30, brass, ao);
    color += brass * glowColor * 0.22 * saturate(dot(n, up)) / (far * far) * ao;
    return color;
  }

  // ---- Picture ------------------------------------------------------------

  // The name follows the lower edge of the ball, as on an old star globe.
  static float nameAt(float2 n, float edge, constant Uniforms &u, texture2d<float> names) {
    constexpr sampler letters(address::clamp_to_zero, filter::linear, mip_filter::linear);
    const float letter = 0.076, base = 0.835;
    float r = length(n);
    float2 q = float2(atan2(n.x, -n.y) * (base - letter * 0.5), base - r) / letter;
    if (q.y < -0.25 || q.y > 1.25 || abs(q.x) > u.name.w * 0.5 + 0.2) return 0.0;
    // Mirrors ConstellationName: letters 40 points high in rows of 1280 by 64, 12 above the bottom.
    float2 uv = float2(0.5 + q.x * 40.0 / 1280.0, (u.name.x + 1.0 - (12.0 + q.y * 40.0) / 64.0) / 8.0);
    float blur = log2(max(edge / letter * 40.0 * 0.8, 1.0));
    float ink = names.sample(letters, uv, metal::level(blur)).r;
    float at = (q.x / u.name.w + 0.5) - u.name.z * 1.15;
    return ink * (1.0 - smoothstep(-0.15, 0.0, at));
  }

  struct Scene { float4 color [[color(0)]]; float4 glow [[color(1)]]; };

  static float4 over(float4 front, float4 back) { return front + back * (1.0 - front.a); }

  fragment Scene sceneFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                               texture3d<float> gas [[texture(0)]], texture2d_array<float> drawings [[texture(1)]],
                               texture2d<float> names [[texture(2)]]) {
    float2 pixel = (in.uv - 0.5) * u.resolution;
    pixel.y = -pixel.y;
    float zoom = u.camera.z / (0.5 * u.resolution.y);
    float2 s = pixel * zoom;
    float cp = cos(u.camera.x), sp = sin(u.camera.x);
    float3 back = float3(0.0, sp, cp), right = float3(1.0, 0.0, 0.0), up = float3(0.0, cp, -sp);
    float3 eye = float3(0.0, u.camera.w, 0.0) + back * u.camera.y;
    float3 dir = normalize(right * s.x + up * s.y - back * u.camera.y);
    // Everything grows out of the place on the desk where it stands.
    eye /= u.presence;
    float footprint = zoom / u.presence;

    float dawn = u.mood.x, voice = u.mood.y, gold = u.mood.z, error = u.mood.w;
    float3 glowColor = mix(float3(0.20, 0.26, 1.10), float3(1.15, 0.70, 0.24), gold * 0.9);
    glowColor = mix(glowColor, float3(0.50, 0.022, 0.012), error) * mix(0.08, 0.75 + 0.6 * voice + 0.4 * gold, dawn);

    Scene out = { float4(0.0), float4(0.0, 0.0, 0.0, 1.0) };

    // The desk
    if (dir.y < -0.001) {
      float3 g = eye + dir * (-eye.y / dir.y);
      float reach = length(g.xz);
      if (reach < 1.9) {
        float2 a = g.xz / 0.60;
        float dark = 0.78 * exp(-pow(max(length(a) - 0.92, 0.0), 1.2) * 5.5);
        float2 b = (g.xz - float2(0.14, -0.14)) / float2(0.84, 0.80);
        dark = 1.0 - (1.0 - dark) * (1.0 - 0.34 * exp(-dot(b, b) * 1.25));
        float2 c = (g.xz - float2(0.04, 0.10)) / float2(0.80, 0.90);
        float light = 0.42 * exp(-dot(c, c) * 1.6);
        float fade = 1.0 - smoothstep(0.70, 1.32, abs(g.x));
        fade *= 1.0 - smoothstep(1.2, 1.9, reach);
        float3 pool = glowColor * light * 0.7;
        float cover = 1.0 - (1.0 - dark) * (1.0 - saturate(light * 0.75 * dot(glowColor, float3(0.5))));
        out.color = float4(pool + float3(0.004, 0.004, 0.010) * dark, cover) * fade;
      }
    }

    // The stand
    float standAt = 1e6, standCover = 0.0;
    float3 low = float3(0.0, 0.17, 0.0);
    float along = dot(low - eye, dir);
    if (length(eye + dir * along - low) < 0.75) {
      float t = along - 0.75, closest = footprint, best = t;
      for (int i = 0; i < 56; i++) {
        float d = standMap(eye + dir * t);
        if (d < closest) { closest = d; best = t; }
        if (d < 0.0004) { standCover = 1.0; break; }
        t += d * 0.95;
        if (t > along + 0.75) break;
      }
      standCover = max(standCover, 1.0 - max(closest, 0.0) / footprint);
      standAt = best;
    }
    float4 stand = float4(0.0);
    if (standCover > 0.0) stand = float4(standLight(eye + dir * standAt, dir, glowColor), 1.0) * standCover;

    // The ball
    float3 oc = eye - float3(0.0, ballHeight, 0.0);
    float mid = -dot(oc, dir);
    float miss2 = dot(oc, oc) - mid * mid, miss = sqrt(max(miss2, 0.0));
    float ballCover = saturate(0.5 + (1.0 - miss) / footprint);
    float4 ball = float4(0.0);
    float3 ballGlow = float3(0.0);
    float ballAt = mid - sqrt(max(1.0 - miss2, 0.0));
    if (ballCover > 0.0) {
      float3 world = normalize(oc + dir * ballAt);
      float3 n = float3(dot(world, right), dot(world, up), dot(world, back));
      float3 v = float3(dot(dir, right), dot(dir, up), dot(dir, back));
      float b = min(miss, 1.0);
      float facing = clamp(-dot(v, n), 0.02, 1.0);
      float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 5.0);

      float3 d = refract(v, n, 1.0 / glass);
      float3 m = (n - d * dot(n, d)) / skySize;
      float inner2 = 1.0 - dot(m, m);
      float grain = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
      float edge = 0.986;    // where the sky seems to end
      float isSky = saturate(0.5 + (edge - b) / footprint);
      float3 light = float3(0.0);
      if (inner2 > 0.0) {
        Inside inside = insideAt(m, d, sqrt(inner2), footprint / (glass * skySize), grain, u, gas, drawings);
        light = inside.light;
        ballGlow = inside.glow;
      }
      float2 round_ = n.xy / max(length(n.xy), 1e-3);
      float lampSide = saturate(dot(round_, normalize(float2(-0.60, 0.72))));
      float farSide = saturate(dot(round_, normalize(float2(0.62, -0.72))));
      // Toward the edge the glass gathers light: a soft glow all around, and across from
      // the lamp a bright crescent where it is focused.
      float3 airy = glowColor * mix(float3(0.55, 0.9, 1.0), float3(0.90, 0.88, 0.60), gold);
      light += airy * (pow(b, 9.0) * 0.10 + pow(b, 26.0) * (0.12 + 0.40 * lampSide + 0.50 * farSide * farSide));
      float crescent = exp(-pow((b - 0.925) / 0.035, 2.0)) * pow(farSide, 7.0);
      light += (airy * 1.4 + mix(float3(0.30), float3(0.36, 0.23, 0.08), gold) * dawn + 0.05) * crescent * 0.9;
      light *= isSky;
      // Clear glass around it
      float3 clear = mix(float3(0.05, 0.08, 0.17), glowColor * 0.5, 0.4);
      float wall = 0.62;
      float alpha = mix(wall, 1.0, isSky);
      light += clear * wall * (1.0 - isSky) * (1.0 + 3.0 * lampSide * lampSide + 5.0 * pow(farSide, 3.0));

      float3 r = reflect(dir, world);
      light += studio(r) * fresnel * mix(1.0, 0.45, smoothstep(0.94, 1.0, b));
      light += float3(1.0, 0.985, 0.96) * 2.6 * lampAt(n.xy, 0.010 + footprint * 0.5);
      // The ring it rests on: the glass mirrors the metal, and little light gets in there.
      float2 toRing = float2(length(world.xz) - 0.53, world.y + ballHeight - 0.2635);
      float gap = max(length(toRing) - 0.05, 0.0);
      light *= 1.0 - 0.65 * exp(-gap * 14.0);
      light += float3(1.0, 0.62, 0.24) * 0.40 * exp(-pow((gap - 0.045) / 0.022, 2.0)) * smoothstep(0.0, 0.5, n.z);
      // Too few pixels for a letter: then rather no name.
      float named = u.name.y * smoothstep(6.0, 8.0, 0.076 / footprint);
      if (named > 0.002) {
        // The sky is darker behind the letters.
        float beside = abs(atan2(n.x, -n.y)) * 0.797 - 0.038 * u.name.w;
        light *= 1.0 - 0.55 * named * smoothstep(0.09, 0.0, abs(length(n.xy) - 0.797)) * smoothstep(0.12, 0.0, beside);
        float ink = nameAt(n.xy, footprint, u, names) * named;
        light = mix(light, mix(float3(0.95, 1.15, 1.6), float3(1.75, 1.05, 0.42), gold) * 1.5, saturate(ink));
      }
      ball = float4(light, alpha) * ballCover;
      ballGlow *= ballCover * isSky;
    }

    if (standAt < ballAt || ballCover <= 0.0) {
      out.color = over(stand, over(ball, out.color));
      ballGlow *= 1.0 - standCover;
    } else {
      out.color = over(ball, over(stand, out.color));
    }
    out.glow = float4(min(ballGlow, 6.0), 1.0);
    return out;
  }

  // ---- Final color --------------------------------------------------------

  static float3 film(float3 c) { return 1.0 - exp(-c * 1.15); }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    // Average the finer picture down to one pixel, after the film curve and in the
    // values of the screen, or one bright sample would leave a jagged edge.
    float2 size = float2(scene.get_width(), scene.get_height());
    float detail = size.x / u.resolution.x;
    int n = clamp(int(ceil(detail - 0.05)), 1, 3);
    float4 halo = float4(1.0 - exp(-bloom.sample(smooth, in.uv).rgb * 0.10), 0.0);
    halo *= 1.0 - smoothstep(0.70, 1.0, max(abs(in.uv.x - 0.5), abs(in.uv.y - 0.5)) * 2.0);
    float4 sum = float4(0.0);
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
      float2 step = ((float2(x, y) + 0.5) / float(n) - 0.5) * detail / size;
      float4 c = scene.sample(smooth, in.uv + step);
      float3 color = film(c.rgb / max(c.a, 1e-4));
      color = 1.0 - (1.0 - color) * (1.0 - halo.rgb);
      sum += float4(encode(saturate(color)) * c.a, c.a);
    }
    sum /= float(n * n);
    // Outside the ball the glow is paint: added light would vanish on a white page.
    float3 air = halo.rgb * 0.35;
    float paint = max(air.r, max(air.g, air.b));
    float cover = saturate(paint * 1.4) * (1.0 - sum.a);
    float3 c = sum.rgb + encode(saturate(air / max(paint, 1e-4))) * cover;
    return dithered(c, sum.a + cover, in.position.xy);
  }
  """
}
