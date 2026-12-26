// swift-format-ignore-file

// MARK: - Surfaces

extension MyceliumShader {
  /// The light in the threads, and what each part of the block is made of.
  static let surfaces = """
  // ---- Threads ------------------------------------------------------------

  struct Glow { float3 light; float3 spill; float body; };

  static float pulseAt(float run, uint shoot, constant Uniforms &u) {
    float sum = 0.0;
    for (int i = 0; i < 6; i++) {
      float4 pulse = u.pulses[i];
      if (pulse.y < 0.004) continue;
      uint2 way = i % 2 == 0 ? u.ways[i / 2].xy : u.ways[i / 2].zw;
      uint bit = shoot < 32u ? (way.x >> shoot) & 1u : (way.y >> (shoot - 32u)) & 1u;
      if (bit == 0u) continue;
      float behind = (pulse.x - run) * pulse.z;
      sum += pulse.y * (behind > 0.0 ? exp(-behind / pulse.w) : exp(-behind * behind / 0.0012));
    }
    return sum;
  }

  static float3 threadColor(float run, constant Uniforms &u) {
    float golden = u.gold.y * (1.0 - smoothstep(u.gold.x - 0.22, u.gold.x, run));
    return mix(u.accent.rgb, goldLight, golden) + 0.6 * golden * (1.0 - golden);
  }
  static float threadPower(float run, constant Uniforms &u) {
    float lit = 1.0 - smoothstep(u.reach.x - 0.22, u.reach.x + 0.02, run);
    float ember = u.reach.y * exp(-run / 0.24);
    float crest = u.gold.z * exp(-pow((run - u.gold.x + 0.10) / 0.13, 2.0));
    return lit * u.accent.w + ember + crest * 2.6;
  }

  static Glow threadsAt(float2 s, constant Uniforms &u, thread const Ground &g) {
    Glow out = { float3(0.0), float3(0.0), 0.0 };
    float2 uv = stripUV(float2(s.x * u.network.y, s.y));
    uint slice = uint(u.network.x);
    float4 near = g.threads.sample(smooth, uv, slice);
    // When and where from belong to one thread. A mix of two would be a third one.
    uint2 texel = uint2(saturate(uv) * float2(1023.99, 271.99));
    float4 exact = g.threads.read(texel, slice);
    float d = near.x * 0.5 - 0.03, radius = max(near.w / 16.0, 0.003);
    float birth = exact.y * 64.0, run = exact.z * 4.0;
    uint shoot = uint(birth);

    float grown = u.network.z - birth;
    float shown = mix(smoothstep(0.0, 0.10, grown), saturate(u.network.z - floor(birth)), u.network.w);
    float3 color = threadColor(run, u);
    float fresh = exp(-max(grown, 0.0) * 1.4) * (1.0 - u.network.w);
    float pulse = pulseAt(run, shoot, u);
    float power = threadPower(run, u);
    float bright = shown * power * (0.62 + 0.55 * u.reach.z + 0.8 * fresh) + shown * pulse * 3.0;

    float wide = radius * 0.15 + 0.0008, soft = max(g.footprint * 0.75, 0.0012);
    float inside = 1.0 - smoothstep(-soft, soft, d - wide);
    float core = saturate(-(d - wide) / (radius + wide));
    float halo = exp(-max(d, 0.0) / 0.012) * 0.36;
    float3 hot = mix(color, float3(1.0), saturate(0.30 * core + 0.40 * min(pulse + fresh * 0.5, 1.2)));
    // Thin threads carry less light.
    bright *= mix(0.55, 1.15, smoothstep(0.004, 0.014, radius)) * (0.88 + 0.12 * sin(run * 95.0));
    out.light = bright * (inside * hot * (0.65 + 0.75 * core) + halo * (1.0 - inside) * color);
    out.body = inside * shown;

    // The knot they all come from.
    float2 knot = s - float2(0.0, 0.665);
    float heart = exp(-dot(knot, knot) / 0.0011), lit = threadPower(0.0, u) * saturate(u.network.z * 2.0);
    out.light += lit * heart * mix(threadColor(0.0, u), float3(1.0), 0.45 * heart) * (0.8 + 0.7 * u.reach.z);

    float4 far = g.glow.sample(smooth, uv, slice);
    float when = far.y * 64.0, span = far.z * 32.0 * 1.7 + 0.25, from = far.w * 4.0;
    out.spill = threadColor(from, u) * far.x * smoothstep(when - span, when + span, u.network.z)
              * threadPower(from, u) * (0.6 + 0.8 * u.reach.z);
    return out;
  }

  // ---- Surfaces -----------------------------------------------------------

  struct Surface { float3 albedo; float rough; float coat; float wrap; float sheen; float3 glow; float3 warmth; };

  static Surface surfaceAt(float3 p, float3 n, float nv, float3 dir, int part, int index, constant Uniforms &u, thread const Ground &g) {
    Surface s = { float3(0.5), 0.6, 0.0, 0.0, 0.0, float3(0.0), float3(0.0) };
    float lod = max(log2(g.footprint * 100.0), 0.0);
    switch (part) {
      case earthPart: {
        float2 at = strip(p);
        float4 cut = g.earth.sample(fine, stripUV(at), level(max(log2(g.footprint * 404.0), 0.0)));
        float speck = g.grain.sample(tiles, p / 0.23, level(max(log2(g.footprint * 280.0), 0.0))).a;
        float deep = 1.0 - saturate(at.y / 0.85);
        float3 soil = mix(float3(0.060, 0.030, 0.016), float3(0.150, 0.074, 0.036), smoothstep(0.25, 0.75, cut.a));
        soil = mix(soil, float3(0.165, 0.092, 0.050), 0.55 * deep * deep);
        soil *= 0.55 + 0.75 * smoothstep(0.05, 0.50, cut.r) + 0.30 * (speck - 0.5);
        const float3 warm = float3(0.40, 0.31, 0.23), grey = float3(0.25, 0.26, 0.29), red = float3(0.33, 0.19, 0.14);
        float3 stone = mix(mix(grey, warm, smoothstep(0.25, 0.55, cut.a)), red, smoothstep(0.72, 0.92, cut.a));
        float3 bark = mix(float3(0.20, 0.110, 0.055), float3(0.36, 0.215, 0.115), cut.a);
        s.albedo = mix(mix(soil, stone * (0.86 + 0.28 * speck), cut.g), bark, cut.b);
        s.rough = 0.75; s.coat = 0.30 * cut.g; s.wrap = 0.25;

        // The threads lie a little below the surface, so they shift as the camera moves.
        float3 face = p.x > p.z ? float3(1, 0, 0) : float3(0, 0, 1);
        float3 q = p + dir * 0.014 / max(-dot(dir, face), 0.35);
        Glow near = threadsAt(strip(q - face * dot(q - p, face)), u, g);
        float hidden = max(cut.g, cut.b * 0.85);
        s.albedo = mix(s.albedo, float3(0.34, 0.27, 0.21), near.body * (1.0 - hidden) * 0.45);
        s.glow = near.light * (1.0 - hidden);
        s.warmth = near.spill * (0.45 + 0.95 * cut.r) + near.light * hidden * 0.12;
        break;
      }
      case mossPart: {
        float2 field = g.moss.sample(smooth, p.xz / 2.4 + 0.5).rg;
        float speck = g.grain.sample(tiles, p / 0.21, level(lod + 1.5)).a;
        float tip = saturate(mossGrain(p, g) / 0.034 + 0.28 * (speck - 0.5) + 0.25 * (field.r - 0.45));
        const float3 low = float3(0.010, 0.034, 0.008), mid = float3(0.040, 0.120, 0.016), high = float3(0.150, 0.285, 0.040);
        s.albedo = mix(mix(low, mid, smoothstep(0.15, 0.55, tip)), high, smoothstep(0.50, 1.0, tip));
        s.albedo *= mix(float3(0.70, 0.94, 1.25), float3(1.25, 1.03, 0.72), smoothstep(0.34, 0.68, field.g));
        s.rough = 0.9; s.wrap = 0.6; s.sheen = 1.0;
        // Light from below reaches the fringe of the moss.
        float2 at = strip(p);
        if (p.y < 1.05) s.warmth = threadsAt(float2(at.x, min(at.y, 0.86)), u, g).spill * smoothstep(1.05, 0.84, p.y);
        break;
      }
      case grassPart: {
        float h = saturate((p.y - 1.08) / 0.40);
        s.albedo = mix(float3(0.040, 0.120, 0.014), float3(0.26, 0.42, 0.055), h);
        s.rough = 0.5; s.coat = 0.35; s.wrap = 0.8;
        break;
      }
      default: {
        constant Mushroom &m = u.mushrooms[index];
        float3 lamp = lampColor(m, u);
        float power = m.light.x;
        float3 q = capSpace(p, m);
        float across = length(q.xz) / m.cap.x;
        if (part == stemPart) {
          float h = saturate((p.y - m.base.y) / m.base.w);
          float2 off = p.xz - m.base.xz - m.stem.xy * h * h;
          float fibre = 0.5 + 0.5 * sin(atan2(off.y, off.x) * 13.0);
          s.albedo = mix(float3(0.62, 0.53, 0.42), float3(0.84, 0.77, 0.66), h) * (0.92 + 0.08 * fibre);
          s.rough = 0.55; s.coat = 0.25; s.wrap = 1.0;
          // Flesh lets light through, from the cap above and from a pulse on its way up.
          float down = exp(-(1.0 - h) * m.base.w / 0.26);
          float climb = m.light.y * exp(-pow((h - m.light.z) / 0.20, 2.0));
          s.glow = mix(lamp, float3(1.0), 0.12) * (0.55 * power * down + 1.1 * climb) * (0.55 + 0.45 * nv);
        } else {
          float curl = m.cap.z * m.cap.x * min(across * across, 1.32);
          float3 up = normalize(float3(q.x / m.cap.x, max(q.y - curl, 0.0) / m.cap.y, q.z / m.cap.x));
          float stripes = ribs(q, m.cap.x);
          // Unlit the flesh is pale and a little tinted. The lamp inside makes it glow:
          // palest where it is thin, at the rim, and deepest at the crown.
          if (part == gillPart) {
            s.albedo = float3(0.78, 0.70, 0.60) * (0.74 + 0.26 * stripes);
            s.glow = mix(lamp, float3(1.0), 0.30) * power * (0.62 + 0.38 * stripes) * mix(1.1, 0.75, across);
            s.wrap = 1.0;
          } else {
            float dots = spotted(up, m.spots.x, 0.045);
            float thin = smoothstep(0.30, 1.0, across);
            float awake = saturate(power * 3.6);
            float3 skin = mix(float3(0.215, 0.090, 0.115), lamp * 0.22 + 0.015, awake);
            s.albedo = mix(skin, float3(0.80, 0.72, 0.62), dots * mix(1.0, 0.55, awake));
            float veins = 1.0 - 0.13 * thin * (0.5 - 0.5 * stripes);
            // A lamp hangs low in the cap, and the flesh around it is milky. So the light is
            // palest where one looks straight at the lamp. On the longer way through the
            // crown and the sides the flesh swallows the other colors.
            float3 view = float3(dot(m.toCap[0].xyz, dir), dot(m.toCap[1].xyz, dir), dot(m.toCap[2].xyz, dir));
            float3 way = q - float3(0.0, 0.10 * m.cap.x + 0.4 * curl, 0.0);
            float off = length(cross(way, view)) / m.cap.x;
            float inner = exp(-off * off / 0.26);
            float3 pure = lamp * lamp;
            float3 deep = pure * 0.16 + lamp * 0.07;
            s.glow = deep + lamp * (0.62 * inner + 0.30 * thin * thin) + float3(1.0) * 0.20 * inner * inner;
            s.glow = mix(s.glow, mix(lamp, float3(1.0), 0.42) * (0.42 + 0.62 * inner + 0.22 * thin), dots * 0.70);
            s.glow *= power * veins * (0.72 + 0.34 * nv);
            s.rough = 0.35; s.coat = 1.0; s.wrap = 1.0;
          }
        }
        break;
      }
    }
    return s;
  }

  static float3 shade(float3 world, float3 dir, float2 hit, constant Uniforms &u, thread const Ground &g, thread float3 &glow) {
    int code = int(hit.y + 0.5), part = code % 10, index = code / 10;
    float3 n = normalAt(world, max(0.0016, g.footprint * 0.7), u, g);
    float nv = clamp(-dot(n, dir), 0.07, 1.0);
    float3 p = rootSpace(world, u);
    Surface s = surfaceAt(p, n, nv, dir, part, index, u, g);

    float key = softShadow(world + n * 0.008, keyDir, 7.0, 2.2, part >= stemPart, u, g);
    float ao = occlusion(world, n, u, g);
    // The desk takes light away from the foot of the block.
    if (part == earthPart) ao *= mix(0.45, 1.0, smoothstep(0.0, 0.34, p.y));
    float3 open = tinted(ao, s.albedo);

    float nl = dot(n, keyDir);
    float3 reach = s.wrap * float3(0.30, 0.24, 0.14);
    float3 lit = saturate((nl + reach) / (1.0 + reach));
    float3 sky = mix(float3(0.24, 0.17, 0.13), float3(0.46, 0.55, 0.72), 0.5 + 0.5 * n.y);
    float3 light = float3(1.0, 0.90, 0.76) * 1.55 * lit * key * (1.0 - 0.42 * u.gold.w);
    light += sky * 0.60 * open * (1.0 - 0.22 * u.gold.w);
    light += float3(0.60, 0.78, 1.0) * 1.05 * saturate(dot(n, normalize(float3(0.80, 0.30, -0.42)))) * ao;
    light += float3(1.0, 0.76, 0.54) * 0.50 * saturate(dot(n, normalize(float3(-0.80, 0.25, -0.20)))) * ao;

    float3 lamps = lampLight(p, n, part >= stemPart ? index : -1, u) * mix(ao, 1.0, 0.25);
    // Dark ground swallows colored light. A bit of it has to come back, or the glow
    // would look pasted on.
    float3 takes = mix(s.albedo, float3(dot(s.albedo, float3(0.33))), 0.55) + 0.012;
    float3 color = s.albedo * light + takes * (lamps * 3.0 + s.warmth * 4.2);
    color += s.sheen * pow(1.0 - nv, 3.0) * float3(0.10, 0.16, 0.05) * (light * 0.55 + lamps * 0.8) * ao;

    float3 r = reflect(dir, n);
    float fresnel = pow(1.0 - nv, 5.0);
    if (s.coat > 0.0) color += studio(r, part == capPart ? 0.16 : 0.05) * s.coat * (0.040 + 0.55 * fresnel) * mix(ao, 1.0, 0.3) * mix(key, 1.0, 0.35);
    glow += s.glow;
    return color + s.glow;
  }

  """
}
