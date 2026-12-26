enum EmergenceShader {
  static let columns = 84
  static let rows = 48
  static let nodes = columns * rows * 3
  static let grains = 20

  static let source = """
  struct Uniforms {
    float2 resolution;
    float opacity, fillsDisplay;
    float light, motion, voice, breath;
    float drift, flow, order, working;
    float done, release, wave, fault;
    float echo[16];
  };

  constant uint columns = \(columns);
  constant uint rows = \(rows);
  constant uint grains = \(grains);

  static float hash(uint n) {
    n ^= n >> 16u; n *= 0x7feb352du;
    n ^= n >> 15u; n *= 0x846ca68bu;
    n ^= n >> 16u;
    return float(n >> 8u) / 16777216.0;
  }
  static float sq(float x) { return x * x; }
  static float soft(float x, float w) { return exp2(-sq(x / w)); }
  static float2 rotate(float2 v, float a) {
    return float2(cos(a) * v.x - sin(a) * v.y, sin(a) * v.x + cos(a) * v.y);
  }

  struct Node {
    float3 p;
    float3 color;
    float intensity;
    float distance;
  };

  // The knots share a coordinate system with the light between them. Change
  // the arrangement of the knots and every connection moves with its ends.
  static Node node(uint2 ij, uint layer, constant Uniforms &u) {
    bool wide = u.fillsDisplay > 0.5;
    if (!wide) ij.x %= columns;
    uint id = ij.x + 101 * ij.y + 5101 * layer;
    float depth = float(layer);
    float order = saturate(0.49 * u.order + 0.78 * u.working + u.done);
    float2 jitter = float2(hash(id + 1381), hash(id + 8013)) - 0.5;
    float2 st = (float2(ij) + jitter * (0.83 - 0.70 * order * u.motion)) / float2(columns, rows);
    float t = u.drift;
    float phase = 2.39996 * depth;
    float3 p;
    float signal;
    float field;
    if (wide) {
      // Folds in three vast sheets come into focus at different distances.
      // The camera sees a small portion of each sheet at a time.
      float2 box = u.resolution / min(u.resolution.x, u.resolution.y);
      float2 uv = (st - 0.5) * box * float2(3.22, 3.26);
      uv = rotate(uv, 0.19 - 0.22 * depth);
      float x = uv.x + 0.09 * sin(0.13 * t + phase);
      float y = uv.y;
      float sweep = 0.46 * sin(1.57 * x + 0.14 * t + phase) + 0.21 * cos(2.48 * x - phase - 0.18 * t);
      float twist = y * 4.18 + x * 0.94 + phase + 0.25 * sin(x * 2.1 + 0.19 * t);
      float wave = 0.38 * cos(twist - t * 0.091);
      p.x = x + 0.15 * cos(3.2 * y + 0.08 * t) + 0.037 * sin(8.0 * y + phase);
      p.y = y + sweep + wave + 0.064 * sin(x * 3.9 + y * 4.2 + phase + t * 0.24);
      p.z = 0.56 * sin(twist - t * 0.091) + 0.29 * cos(2.2 * x - 1.1 * y + phase - t * 0.15);
      p.z -= depth * 0.30;
      p.z += u.breath * 0.042 * sin(x * 2.2 + y * 3.4);
      signal = 0.5 + 0.49 * sin(2.82 * x + 2.37 * y + phase + t * 0.19);
      field = 0.5 + 0.5 * sin(x * 2.68 - twist + 0.31 * t);
    } else {
      // An almost spherical surface with slow, traveling folds. Longitudes
      // join up at the back, so turning it never reveals a cut.
      float a = st.x * 2.0 * M_PI_F;
      float b = (st.y - 0.5) * M_PI_F;
      float fold = sin(3.0 * a + 3.0 * b + phase + t * 0.34) * cos(b);
      float bend = cos(2.0 * a - 4.0 * b + phase - t * 0.19) * cos(b);
      float phi = b + 0.25 * fold + 0.17 * bend;
      float theta = a + 0.52 * sin(3.0 * b + 0.23 * t + phase) + 0.22 * fold;
      float r = 0.665 - 0.108 * depth + (0.106 * fold + 0.086 * bend) * (1.0 - 0.26 * order * u.motion);
      r += u.breath * 0.025 + 0.05 * sin(4.0 * b + 0.21 * t);
      p = r * float3(cos(theta) * cos(phi), sin(phi), sin(theta) * cos(phi));
      p.yz = rotate(p.yz, 0.63 + 0.18 * sin(0.23 * t) + phase);
      p.xz = rotate(p.xz, 0.15 * t + depth);
      p.xy = rotate(p.xy, -0.34 + 0.14 * sin(0.16 * t));
      p.y -= 0.11 * u.fault * u.motion;
      signal = 0.5 + 0.49 * fold;
      field = 0.5 + 0.5 * bend;
    }
    float age = signal * 15.0;
    int slot = int(age);
    float voice = mix(u.echo[slot], u.echo[slot+1], fract(age));
    float pulse = soft(fract(signal + u.flow * 0.19 + depth * 0.31) - 0.5, 0.108);
    float crest = u.release * mix(0.18, soft(signal - u.wave, 0.18), u.motion);
    float brightness = 0.25 + 0.52 * field + 0.53 * pulse + voice * 0.98 + 2.2 * crest;
    brightness *= 0.14 + 0.86 * u.light;
    brightness *= 1.0 - u.fault * (0.40 + 0.46 * signal);
    float warm = smoothstep(0.34, 0.74, 0.29 * signal + 0.5 * field + 0.31 * hash(layer + 49) + depth * 0.079);
    float3 ice = float3(0.16, 0.53, 1.0);
    float3 gold = float3(1.0, 0.46, 0.12);
    float3 color = mix(ice, gold, mix(warm, 0.91, u.done));
    color = mix(color, float3(0.98, 0.85, 0.64), 0.56 * crest + 0.18 * u.working);
    float focus = abs(p.z - 0.39);
    float light = exp2(2.75 * p.z) * brightness;
    return {p, color, light, focus};
  }

  static float2 project(float3 p, constant Uniforms &u) {
    float span = min(u.resolution.x, u.resolution.y);
    float2 aspect = span / u.resolution;
    float2 q = p.xy * (3.8 / (3.8 - p.z));
    if (u.fillsDisplay < 0.5) {
      // The curved boundary compresses the last few degrees of the view.
      float radius = length(q);
      float outer = max(0.0, radius - 0.605);
      float image = min(0.605, radius) + 0.178 * tanh(outer / 0.178);
      q *= image / max(0.00001, radius);
      q *= 1 + u.motion * (0.026 * u.release - 0.11 * (1 - u.opacity));
      q.y += 0.04;
    }
    return q * aspect;
  }

  struct ThreadOfLight {
    float4 position [[position]];
    float3 light;
    float edge;
  };

  vertex ThreadOfLight threadOfLightVertex(uint index [[vertex_id]], uint instance [[instance_id]],
                                          constant Uniforms &u [[buffer(0)]], constant float &height [[buffer(1)]]) {
    uint k = instance / 3;
    uint2 grid = uint2(k % columns, k / columns % rows);
    uint axis = instance % 3;
    uint layer = k / (columns * rows);
    Node a = node(grid, layer, u);
    Node b = node(grid + uint2(axis != 1, axis != 0), layer, u);
    float2 start = project(a.p, u), end = project(b.p, u);
    float2 d = (end - start) * u.resolution;
    float2 side = normalize(float2(-d.y, d.x) + 1e-8);
    float edge = index % 2 == 0 ? -1.0 : 1.0;
    bool first = index < 2;
    Node n = first ? a : b;
    float span = height * min(1.0, u.resolution.x / u.resolution.y);
    float width = max(1.55, span * (0.00083 + 0.00132 * sq(n.distance)));
    float2 shift = side * edge * width * (u.resolution.y / u.resolution);
    float2 pos = (first ? start : end) + shift / height;
    float rank = hash(instance + 887);
    float strength = smoothstep(rank - 0.15, rank + 0.15, 0.38 + u.order * 0.41 + 0.37 * (u.working + u.done));
    strength *= axis == 2 ? 0.19 : 1.0;
    float power = (0.018 + 0.96 * strength) * (0.07 + 0.93 * hash(instance * 17));
    float3 c = n.color * n.intensity * power * (span * mix(0.000187, 0.000215, u.fillsDisplay) / width);
    return {float4(pos, 0, 1), c, edge};
  }

  fragment float4 threadOfLightFragment(ThreadOfLight v [[stage_in]]) {
    return float4(v.light * soft(v.edge, 0.49), 1);
  }

  struct Grain {
    float4 position [[position]];
    float size [[point_size]];
    float3 light;
  };

  vertex Grain grainVertex(uint index [[vertex_id]], constant Uniforms &u [[buffer(0)]],
                           constant float &height [[buffer(1)]]) {
    uint k = index / grains;
    uint kind = index % grains;
    uint2 grid = uint2(k % columns, k / columns % rows);
    Node n = node(grid, k / (columns * rows), u);
    float pick = hash(index + 733);
    float rank = hash(index + 3013);
    float3 v = float3(hash(index+31), hash(index+81), hash(index+19)) - 0.5;
    float3 p = n.p;
    float size = 0.00135 + 0.0031 * sq(rank);
    float energy = (0.09 + 0.42 * sq(pick)) * mix(0.38, 1.36, u.fillsDisplay);
    if (kind == 0) {
      float star = pow(rank, 19.0);
      size = 0.0028 + 0.0109 * star;
      energy = (0.32 + 6.0 * star) * mix(0.61, 1.00, u.fillsDisplay);
    } else if (kind == 1 && pick > 0.59) {
      // A few pulses follow the connections exactly. They dim at the ends
      // so they can start the next crossing without a jump.
      uint2 offset = rank < 0.5 ? uint2(1, 0) : uint2(0, 1);
      Node other = node(grid + offset, k / (columns * rows), u);
      float along = fract(pick * 15.0 + u.flow * (0.28 + 0.27 * rank));
      p = mix(p, other.p, along);
      energy = (0.22 + 2.83 * u.working + 0.78 * u.voice) * sq(sin(along * M_PI_F));
      size = 0.0059;
    } else {
      float spread = 0.045 + 0.58 * pow(pick, 5.0);
      spread *= (1.0 - 0.54 * u.working * u.motion + 0.32 * u.fault * u.motion);
      v.xz = rotate(v.xz, u.drift * (0.12 + 0.22 * rank));
      p += v * spread;
    }
    float blur = 1.0 + 1.68 * min(1.42, sq(n.distance));
    float span = height * min(1.0, u.resolution.x / u.resolution.y);
    float pixels = max(2.2, span * size * blur);
    energy *= sq(span * size / pixels);
    float3 light = mix(n.color, float3(1.0, 0.92, 0.77), 0.36 * sq(rank));
    light *= n.intensity * energy * (0.27 + 0.73 * hash(k + 137));
    return {float4(project(p, u), 0, 1), pixels, light};
  }

  fragment float4 grainFragment(Grain s [[stage_in]], float2 uv [[point_coord]]) {
    float2 q = 2.0 * uv - 1.0;
    float r = dot(q, q);
    return float4(s.light * (exp2(-r * 13.0) + 0.044 * exp2(-r * 4.6)), 1);
  }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    int taps = clamp(int(ceil(float(scene.get_width()) / u.resolution.x - 0.05)), 1, 3);
    float3 sum = 0;
    for (int y = 0; y < taps; y++) for (int x = 0; x < taps; x++) {
      float2 offset = ((float2(x, y) + 0.5) / float(taps) - 0.5) / u.resolution;
      sum += scene.sample(smooth, in.uv + offset).rgb;
    }
    sum /= float(taps * taps);
    float3 air = bloom.sample(smooth, in.uv).rgb;
    float2 p = (in.uv * 2.0 - 1.0) * u.resolution / min(u.resolution.x, u.resolution.y);
    p.y += 0.04;
    float r = length(p);
    bool wide = u.fillsDisplay > 0.5;
    float3 night = float3(0.00067, 0.002, 0.0058);
    float3 light = sum + air * 0.157;
    float alpha = 1.0;
    float edge = 1.0;
    if (wide) {
      light = (light + night) * (1 - 0.52 * smoothstep(0.73, 2.35, r));
    } else {
      float radius = 0.805 + 0.007 * u.breath;
      float limb = r - radius;
      float mist = 1 - smoothstep(-0.009, 0.006, limb);
      float2 axis = p / max(r, 0.0001);
      float a = dot(axis, float2(0.54, 0.842));
      float blue = soft(a + 0.97, 0.14) + 0.39 * soft(a - 0.93, 0.095);
      float gold = soft(a - 0.42, 0.17) * smoothstep(-0.04, 0.45, axis.x);
      float3 sheen = float3(0.21, 0.64, 1) * blue + float3(1, 0.61, 0.24) * gold;
      float edgeLight = 0.84 * soft(limb, 0.0034) + 0.034 * soft(limb + 0.005, 0.019)
        + 0.094 * soft(limb + 0.017, 0.0024);
      float arc = soft(limb + 0.043, 0.028) * soft(axis.x + 0.48, 0.29) * smoothstep(0.05, 0.7, -axis.y);
      float glint = soft(limb + 0.026, 0.005) * soft(axis.x + 0.51, 0.11) * step(p.y, 0.0);
      light = light * (0.12 + 0.88 * mist) + night * mist;
      light += float3(0.55, 0.76, 1) * (0.054 * arc + 0.66 * glint);
      light += sheen * edgeLight * (0.91 + 0.41 * u.voice);
      light += sheen * (0.021 * soft(limb + 0.04, 0.084)) * mist;
      alpha = max(mist, 1 - exp(-max(air.r, max(air.g, air.b)) * 4.6));
      edge = 1.0 - smoothstep(0.82, 0.94, r);
    }
    float3 color = encode(saturate(1.0 - exp(-light)));
    alpha = max(alpha, max(color.r, max(color.g, color.b)));
    return dithered(color, alpha, in.position.xy) * edge * u.opacity;
  }
  """
}
