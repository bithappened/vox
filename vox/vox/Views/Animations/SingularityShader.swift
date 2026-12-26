enum SingularityShader {
  static let steps = 112
  static let junctions = 72
  static let sparksPerFiber = 5
  static let fibers = 1_152

  static let source = """
  struct Uniforms {
    float2 resolution;
    float opacity, scale;
    float light, motion, voice, growth;
    float orbit, current, focus, working;
    float done, flare, wave, error;
    float echo[16];
  };

  constant uint fiberCount = \(fibers);
  constant uint nodeCount = \(junctions);

  static float random(uint n) {
    n ^= n >> 16u; n *= 0x7feb352du;
    n ^= n >> 15u; n *= 0x846ca68bu;
    n ^= n >> 16u;
    return float(n >> 8u) / 16777216.0;
  }

  static float sq(float x) { return x * x; }
  static float soft(float x, float w) { return exp2(-sq(x / w)); }
  static float2 rotate(float2 v, float a) {
    return float2(v.x*cos(a) - v.y*sin(a), v.y*cos(a) + v.x*sin(a));
  }

  // Twelve bundles point to different parts of a sphere. All the fibers in
  // one bundle start together, fan out, and meet again at the far bend.
  static float3 path(uint id, float t, constant Uniforms &u) {
    uint group = id % 12;
    float angle = float(group) * 2.3999632;
    float z = (float(group) - 5.5) / 6.15;
    float3 axis = float3(cos(angle), sin(angle), 0.0);
    float3 radial = axis * sqrt(1.0 - z*z) + float3(0, 0, z);
    float3 across = float3(-axis.y, axis.x, 0);
    float3 normal = cross(radial, across);
    float phase = (t - 0.5) * M_PI_F;
    float wind = 0.77 * angle + 0.24 * sin(0.69 * u.orbit + angle);
    float3 tangent = across * cos(wind) + normal * sin(wind);
    float3 side = cross(radial, tangent);
    float twist = phase * (1.39 + 0.33 * cos(angle + 0.3 * u.orbit));
    float fan = sin(2.0 * phase) * (0.27 + 0.09 * sin(angle + phase + u.orbit * 0.49));
    float offset = 6.283185 * random(id + 49);
    float width = sqrt(random(id + 83));
    float radius = (0.69 + 0.08 * sin(phase * 2.0 + angle + u.orbit * 0.73)) * cos(phase);
    radius *= 1.0 + 0.1 * (random(id + 312) - 0.5) + 0.064 * sin(phase * 4.0 + offset);
    float slip = (2.0 * random(id + 581) - 1.0) * 0.072;
    float braid = offset + phase * 2.4 + 0.56 * u.orbit;
    twist += slip + width * fan * cos(braid);
    float3 v = radial * cos(twist) + tangent * sin(twist) + side * (width * fan * sin(braid) + slip);
    float3 p = v * radius;
    p.yz = rotate(p.yz, 0.24 + 0.35 * sin(0.39 * u.orbit));
    p.xz = rotate(p.xz, 0.24 * u.orbit);
    p.xy = rotate(p.xy, -0.12 * u.orbit + 0.93 * u.focus);
    // As the answer arrives, even the outermost loop falls into the core.
    float reach = 1.0 - u.focus * (0.52 + 0.22 * cos(angle + 0.52 * u.orbit));
    p *= mix(reach, 0.07, smoothstep(0.69, 0.99, u.focus));
    p.y -= u.error * u.motion * (0.08 + 0.19 * sin(phase * 2.0 + angle));
    return p * u.scale;
  }

  static float2 project(float3 p, constant Uniforms &u) {
    return p.xy * (3.55 / (3.55 - p.z)) * float2(u.resolution.y / u.resolution.x, 1.0);
  }

  // A light seen farther back loses both sharpness and energy. An echo of
  // each syllable takes just under two thirds of a second to reach the tips.
  static float3 radiance(uint id, float t, float3 p, constant Uniforms &u) {
    float age = min(14.999, 30.0 * min(t, 1.0 - t));
    int slot = int(age);
    float echo = mix(u.echo[slot], u.echo[slot+1], fract(age));
    float phase = random(71 + id % 12);
    float3 cyan = float3(0.008, 0.51, 1.0);
    float3 violet = float3(0.28, 0.014, 1.0);
    float cool = saturate(phase + 0.32 * sin(t * 7.0 + phase * 12.0 + u.orbit * 0.40));
    float3 hue = mix(violet, cyan, smoothstep(0.15, 0.85, cool));
    float gold = smoothstep(0.76, 1.04, 1.0 - cool);
    hue = mix(hue, float3(1.0, 0.24, 0.06), gold);
    hue = mix(hue, float3(1.0, 0.43, 0.046), (0.60 + 0.29 * cool) * u.done);
    hue = mix(hue, float3(1.0, 0.058, 0.014), u.error * (0.50 + 0.50 * cool));
    float connection = smoothstep(random(id + 313) - 0.09, random(id + 313) + 0.09,
                                  0.31 + 0.60 * u.growth + 0.5 * (u.working + u.done));
    float depth = exp2(p.z * 3.6);
    float inbound = soft(fract(2.0 * min(t, 1.0 - t) + u.current * 0.61 + phase) - 0.5, 0.073);
    float ignition = u.flare * soft(2.0 * min(t, 1.0 - t) - u.wave, 0.16);
    float intensity = (0.21 + 0.80 * u.light) * (0.12 + 0.88 * connection);
    intensity *= 0.50 + echo * 1.36 + 2.1 * u.working * inbound + 2.7 * ignition;
    intensity *= 0.18 + 1.62 * pow(random(id + 196), 3.0);
    return hue * depth * intensity * (1.0 - 0.56 * u.focus);
  }

  struct Strand {
    float4 position [[position]];
    float3 color;
    float edge;
  };

  // Each junction sits on an actual strand. The camera can turn past it
  // without moving its links off the strand. A link grows bright when two
  // junctions get close in three dimensions, even behind the nucleus.
  static float3 junction(uint index, constant Uniforms &u) {
    uint id = (index * 37) % fiberCount;
    float t = 0.16 + 0.69 * ((float(index / 12) + random(index + 13)) / float(nodeCount / 12));
    return path(id, t, u);
  }

  static float3 linkColor(uint id, float3 p, constant Uniforms &u) {
    float echo = u.echo[id % 16];
    float3 blue = mix(float3(0.14, 0.39, 1), float3(0.34, 0.94, 1), random(id + 619));
    float3 hue = mix(blue, float3(1, 0.60, 0.26), u.done);
    hue = mix(hue, float3(1, 0.16, 0.055), u.error);
    float firing = soft(fract(0.32 * u.current + random(id + 71)) - 0.5, 0.055);
    float awake = 0.18 + 0.65 * u.growth + 0.75 * firing + 1.45 * echo;
    return hue * (0.034 + awake * u.light) * exp2(3.8 * p.z) * (1.0 - 0.81 * u.focus);
  }

  static Strand link(uint id, uint index, constant Uniforms &u, float height) {
    uint a = id % nodeCount, b = (a + id / nodeCount + 1) % nodeCount;
    float3 p = junction(a, u), q = junction(b, u);
    float dist = length(p - q) / max(u.scale * (1.0 - 0.62 * u.focus), 0.1);
    float gate = 1.0 - smoothstep(0.18, 0.34 + 0.085 * u.growth, dist);
    float2 start = project(p, u), end = project(q, u);
    float2 dir = end - start;
    float2 side = normalize(float2(-dir.y, dir.x) + 1e-8);
    float edge = index % 2 == 0 ? -1.0 : 1.0;
    float width = max(1.5 / height, 0.00145);
    bool first = index < 2;
    float2 at = first ? start : end;
    float3 light = first ? linkColor(a, p, u) : linkColor(b, q, u);
    return {float4(at + edge * side * width, 0, 1), light * (gate * 0.00069 / width), edge};
  }

  vertex Strand strandVertex(uint id [[instance_id]], uint index [[vertex_id]],
                             constant Uniforms &u [[buffer(0)]], constant float &height [[buffer(1)]]) {
    if (id >= fiberCount) return link(id - fiberCount, index, u, height);
    float t = float(index / 2) / \(steps).0;
    float3 p = path(id, t, u);
    float2 at = project(p, u);
    float2 direction = project(path(id, t + 0.001, u), u) - at;
    float2 side = normalize(float2(-direction.y, direction.x) + 1e-8);
    float edge = index % 2 == 0 ? -1.0 : 1.0;
    float width = max(1.6 / height, 0.00165 + 0.0036 * max(0.0, -p.z));
    float3 light = radiance(id, t, p, u) * (0.00023 / width);
    return {float4(at + edge * side * width, 0, 1), light, edge};
  }

  fragment float4 strandFragment(Strand v [[stage_in]]) {
    return float4(v.color * soft(v.edge, 0.46), 1.0);
  }

  struct Spark {
    float4 position [[position]];
    float size [[point_size]];
    float3 color;
  };

  vertex Spark sparkVertex(uint index [[vertex_id]], constant Uniforms &u [[buffer(0)]],
                           constant float &height [[buffer(1)]]) {
    if (index < nodeCount) {
      float3 at = junction(index, u);
      float3 light = linkColor(index, at, u);
      float radius = (0.020 + 0.021 * random(index + 87)) * (1.0 + at.z * 0.51);
      return {float4(project(at, u), 0, 1), radius * height, (light + 0.14 * light.g) * 1.55};
    }
    index -= nodeCount;
    uint id = index / \(sparksPerFiber);
    float t = fract(random(index + 217) + u.current * (0.074 + 0.126 * random(id + 537)));
    float3 p = path(id, t, u);
    float3 light = radiance(id, t, p, u);
    float size = 0.006 + 0.028 * pow(random(index + 10), 5.0);
    float energy = 0.84 + 4.6 * pow(random(index + 831), 3.0);
    float blur = 1.0 + 3.5 * max(0.0, -p.z);
    float pixels = max(2.0, height * size * 0.5 * blur);
    return {float4(project(p, u), 0, 1), pixels, (light + 0.05 * light.b) * energy / sq(blur)};
  }

  fragment float4 sparkFragment(Spark s [[stage_in]], float2 uv [[point_coord]]) {
    float2 p = 2.0 * uv - 1.0;
    float d = dot(p,p);
    return float4(s.color * (exp2(-d * 14.0) + 0.083 * exp2(-d * 4.8)), 1.0);
  }

  // Light falls on a dark haze close to the fibers, so the network is
  // visible against a white document as well as a dark editor.
  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    int taps = clamp(int(ceil(float(scene.get_width()) / u.resolution.x - 0.05)), 1, 3);
    float3 light = 0.0;
    for (int y = 0; y < taps; y++) for (int x = 0; x < taps; x++) {
      float2 offset = ((float2(x, y) + 0.5) / float(taps) - 0.5) / u.resolution;
      light += scene.sample(smooth, in.uv + offset).rgb;
    }
    light /= float(taps * taps);
    float3 air = bloom.sample(smooth, in.uv).rgb;
    float2 p = (in.uv * 2.0 - 1.0) * float2(u.resolution.x / u.resolution.y, 1.0);
    float r = length(p);
    float depth = max(air.r, max(air.g, air.b));
    float opacity = 1.0 - exp(-depth * 8.0 - max(light.r, max(light.g, light.b)) * 4.0);
    float3 seed = mix(float3(0.45, 0.72, 1), float3(1, 0.67, 0.25), u.done);
    seed = mix(seed, float3(1.0, 0.054, 0.015), u.error);
    float white = (1.0 + 1.7 * u.voice + 3.0 * u.flare) * u.light * (1.0 - u.error);
    float core = soft(r, 0.023) * 3.7 + 0.19 * soft(r, 0.11);
    float spike = soft(p.y, 0.004) * soft(p.x, 0.30);
    light += 0.14 * air + seed * white * (core + 0.22 * spike);
    float3 c = encode(1.0 - exp(-light));
    float alpha = max(opacity, max(c.r, max(c.g, c.b)));
    float edge = 1.0 - smoothstep(0.83, 0.995, r);
    return dithered(c, alpha, in.position.xy) * edge * u.opacity;
  }
  """
}
