// swift-format-ignore-file

// MARK: - Mycelium shader

/// The block of forest floor as a picture. Metal source, compiled once at launch, after
/// `ShaderPainter.common` and `MyceliumEarth.source`.
///
/// It is drawn the way Rover is: `map` says how far any point in space is from the
/// nearest surface, and a ray from the camera walks that far, again and again, until it
/// arrives. MyceliumShapes.swift holds the shapes and MyceliumSurfaces.swift what they
/// are made of. What is fine and never moves comes from textures (MyceliumEarth.swift).
///
/// Units: the block is 1.9 wide and about 1 high. It stands on y = 0, and the camera sees
/// its faces +z (on the left) and +x (on the right).
enum MyceliumShader {
  static let source = base + shapes + light + surfaces + picture

  private static let base = """
  struct Mushroom {
    float4 bound;          // a ball around it: xyz, radius
    float4 base;           // xyz where it leaves the ground; height of the stem
    float4 stem;           // bend in x and z, thickness; 1 with a skirt
    float4 toCap[3];       // rows of the turn into the cap's space; w is the offset
    float4 cap;            // radius, height, how far the rim curls up, 0 closed and 1 open
    float4 light;          // light in the cap, in the stem; where a pulse climbs; how golden
    float4 spots;          // turn of the pattern
  };

  // Mirrors MyceliumUniforms in MyceliumScene.swift, field by field.
  struct Uniforms {
    float2 resolution;     // pixels
    float  time;           // seconds
    float  presence;       // 0 gone, 1 full size

    float4 camera;         // yaw, pitch, distance, half the height of the picture
    float4 target;         // xyz of the point it looks at; stretch of everything
    float4 accent;         // rgb, brightness of the threads
    float4 network;        // which one, 1 or -1 for mirrored, growth, 1 for calm
    float4 reach;          // how far from the heart there is light, ember, voice, nothing
    float4 gold;           // how far the gold has run, how much of it, its crest, how gloomy the light is
    float4 pulses[6];      // where it is, strength, 1 outward or -1 homeward, length
    uint4  ways[3];        // the shoots each pulse runs through: two pulses in each
    Mushroom mushrooms[5];
    float4 spores[52];     // xyz, brightness; its size and color follow from its number
  };

  struct Ground {
    texture3d<float> grain;
    texture2d<float> earth;
    texture2d<float> moss;
    texture2d_array<float> threads;
    texture2d_array<float> glow;
    float footprint;       // the size of a pixel
    float jitter;          // 0 to 1, another one in each pixel
  };

  constexpr sampler tiles(address::repeat, filter::linear, mip_filter::linear);
  constexpr sampler fine(address::clamp_to_edge, filter::linear, mip_filter::linear);

  constant float3 goldLight = float3(1.0, 0.47, 0.045);

  """

  private static let light = """
  // ---- Light --------------------------------------------------------------

  constant float3 keyDir = float3(-0.1500, 0.7600, 0.6320);

  static float panelLight(float3 d, float3 axis, float2 size, float soft) {
    float3 right = normalize(cross(float3(0, 1, 0), axis));
    float3 up = cross(axis, right);
    float z = dot(d, axis);
    if (z <= 0.02) return 0.0;
    float2 q = abs(float2(dot(d, right), dot(d, up)) / z) - size + 0.10;
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.10;
    return 1.0 - smoothstep(-soft, soft, edge);
  }

  // The studio around the block, seen in direction d. The same lamps as Rover's.
  static float3 studio(float3 d, float rough) {
    float soft = 0.02 + rough * 0.9;
    float3 c = mix(float3(0.16, 0.13, 0.11), float3(0.34, 0.38, 0.46), smoothstep(-0.7, 1.0, d.y));
    float energy = 1.0 / (1.0 + 5.0 * rough * rough);
    c += float3(1.00, 0.95, 0.88) * 8.0 * energy * panelLight(d, keyDir, float2(0.42, 0.30), soft);
    c += float3(0.72, 0.86, 1.00) * 5.0 * energy * panelLight(d, normalize(float3(0.75, 0.30, -0.60)), float2(0.16, 0.80), soft);
    return c;
  }

  // A number from 0 to 1 that differs from pixel to pixel. Whole numbers only, so that
  // it is the same on each GPU.
  static float jitterAt(uint2 at) {
    uint h = at.x * 1973u + at.y * 9277u + 26699u;
    h = (h ^ (h >> 15)) * 2246822519u;
    h ^= h >> 13;
    return float(h & 1023u) / 1023.0;
  }

  // Moss and earth hide the small mistakes of long steps. A smooth stem would show them
  // as rings, like the grain of wood. So mushrooms get shorter steps, and each pixel
  // starts a little elsewhere, which turns what is left into a fine even grain.
  static float softShadow(float3 p, float3 dir, float k, float far, bool isSmooth, constant Uniforms &u, thread const Ground &g) {
    float result = 1.0, t = isSmooth ? 0.020 + 0.022 * g.jitter : 0.025;
    int steps = isSmooth ? 56 : 24;
    float share = isSmooth ? 0.24 + 0.14 * g.jitter : 1.0, least = isSmooth ? 0.012 : 0.025;
    for (int i = 0; i < steps; i++) {
      float d = map(p + dir * t, u, g).x;
      result = min(result, k * d / t);
      t += clamp(d * share, least, 0.20);
      if (result < 0.004 || t > far) break;
    }
    result = saturate(result);
    return result * result * (3.0 - 2.0 * result);
  }
  static float occlusion(float3 p, float3 n, constant Uniforms &u, thread const Ground &g) {
    float o = 0.0, w = 1.0;
    for (int i = 0; i < 5; i++) {
      float h = 0.015 + 0.075 * float(i);
      o += (h - map(p + n * h, u, g).x) * w;
      w *= 0.78;
    }
    return saturate(1.0 - 1.05 * o);
  }

  static float3 tinted(float ao, float3 albedo) {
    float3 a = 2.0404 * albedo - 0.3324, b = -4.7951 * albedo + 0.6417, c = 2.7552 * albedo + 0.6903;
    return max(float3(ao), ((ao * a + b) * ao + c) * ao);
  }

  static float3 normalAt(float3 p, float e, constant Uniforms &u, thread const Ground &g) {
    const float2 k = float2(1, -1);
    return normalize(k.xyy * map(p + k.xyy * e, u, g).x + k.yyx * map(p + k.yyx * e, u, g).x
                   + k.yxy * map(p + k.yxy * e, u, g).x + k.xxx * map(p + k.xxx * e, u, g).x);
  }

  // The color of a mushroom's light: the phase's, or gold once the wave has reached it.
  static float3 lampColor(constant Mushroom &m, constant Uniforms &u) {
    // Blue turns to gold by way of white. Straight across it would go grey.
    float gold = m.light.w;
    return mix(u.accent.rgb, goldLight, gold) + float3(0.9, 0.8, 0.6) * gold * (1.0 - gold);
  }

  // What the caps throw on their surroundings.
  static float3 lampLight(float3 p, float3 n, int self, constant Uniforms &u) {
    float3 sum = float3(0.0);
    for (int i = 0; i < 5; i++) {
      constant Mushroom &m = u.mushrooms[i];
      if (i == self || m.light.x < 0.002) continue;
      float3 middle = -(m.toCap[0].xyz * m.toCap[0].w + m.toCap[1].xyz * m.toCap[1].w + m.toCap[2].xyz * m.toCap[2].w);
      float3 way = middle - p;
      float far = dot(way, way), size = m.cap.x * m.cap.x;
      float facing = saturate(dot(n, way) / sqrt(far + 1e-4) * 0.75 + 0.25);
      // Most of it leaves through the gills. Up through the cap goes less.
      float down = smoothstep(-0.30, 0.45, dot(way, m.toCap[1].xyz) / sqrt(far + 1e-4));
      sum += lampColor(m, u) * m.light.x * facing * mix(0.35, 1.0, down) * size / (far + 0.55 * size);
    }
    return sum;
  }

  """

  private static let picture = """
  // ---- Picture ------------------------------------------------------------

  static float deskShadow(float3 ground, constant Uniforms &u) {
    float2 p = ground.xz / u.presence;
    float2 q = abs(p) - 0.86;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.07;
    float2 w = abs(p - float2(0.10, -0.16)) - 0.72;
    float wide = max(length(max(w, 0.0)) + min(max(w.x, w.y), 0.0) - 0.10, 0.0);
    float open = 1.0 - 0.80 * exp(-max(d, 0.0) / 0.055);
    open *= 1.0 - 0.46 * exp(-wide * wide / 0.075);
    return 1.0 - open;
  }

  // Glowing dust. Its place is three numbers, so what stands in front hides it. Red,
  // green and blue are its light, alpha is how much it covers: on a white page light alone
  // would not show.
  static float4 sporesAt(float3 eye, float3 dir, float t, float footprint, constant Uniforms &u, thread float3 &glow) {
    float4 sum = float4(0.0);
    for (int i = 0; i < 52; i++) {
      float4 spore = u.spores[i];
      if (spore.w < 0.004) continue;
      float3 way = spore.xyz * u.presence - eye;
      float along = dot(way, dir);
      if (along > t) continue;
      float d2 = dot(way, way) - along * along;
      // Every size from a speck to a small ball of light.
      float size = (0.0085 + 0.0040 * float((i * 7) % 5)) * u.presence;
      if (d2 > size * size * 34.0) continue;
      float3 color = i < 12 ? u.accent.rgb : goldLight;
      float speck = 1.0 - smoothstep(size - footprint, size + footprint, sqrt(max(d2, 0.0)));
      float haze = 0.22 * exp(-d2 / (size * size * 5.5));
      float cover = spore.w * max(speck, haze);
      // Pale in the middle, and deeper in color toward the edge.
      float3 light = color * mix(0.80 * color + 0.10, float3(1.15), speck) + 0.45 * speck * exp(-d2 / (size * size * 0.30));
      sum += (1.0 - sum.a) * float4(light, 1.0) * cover;
      glow += spore.w * speck * color * (0.35 + 0.65 * color) * 1.6;
    }
    return sum;
  }

  struct Scene { float4 color [[color(0)]]; float4 glow [[color(1)]]; };

  fragment Scene sceneFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                               texture3d<float> grain [[texture(0)]], texture2d<float> earth [[texture(1)]],
                               texture2d<float> moss [[texture(2)]], texture2d_array<float> threads [[texture(3)]],
                               texture2d_array<float> light [[texture(4)]]) {
    float2 pixel = (in.uv - 0.5) * u.resolution;
    pixel.y = -pixel.y;
    float half_ = u.camera.w, distance_ = u.camera.z;
    float2 s = pixel / (0.5 * u.resolution.y) * half_;

    float cy = cos(u.camera.x), sy = sin(u.camera.x), cp = cos(u.camera.y), sp = sin(u.camera.y);
    float3 back = float3(sy * cp, sp, cy * cp);
    float3 right = float3(cy, 0.0, -sy);
    float3 up = cross(back, right);
    float3 eye = u.target.xyz + back * distance_;
    float3 dir = normalize(right * s.x + up * s.y - back * distance_);
    Ground g = { grain, earth, moss, threads, light, half_ / (0.5 * u.resolution.y), jitterAt(uint2(in.position.xy)) };
    float footprint = g.footprint;

    // Walk only through the box that holds everything.
    float3 low = float3(-1.10, -0.02, -1.10), high = float3(1.10, 2.95, 1.10);
    float3 t0 = (low * u.presence - eye) / dir, t1 = (high * u.presence - eye) / dir;
    float3 enter = min(t0, t1), leave = max(t0, t1);
    float t = max(max(enter.x, enter.y), enter.z), end = min(min(leave.x, leave.y), leave.z);

    float cover = 0.0, closest = footprint;
    float2 hit = float2(0.0);
    float depth = 1e6;
    if (t < end) {
      float at = t;
      for (int i = 0; i < 88; i++) {
        float2 here = map(eye + dir * t, u, g);
        if (here.x < closest && here.y > 0.5) { closest = here.x; hit = here; at = t; }
        // A ray that skims the moss makes many tiny steps. It may stop a little early, or it
        // would end in the air and leave a hole.
        if (here.x < 0.0008 + footprint * 0.15 + 0.00016 * float(max(i - 44, 0))) { cover = 1.0; at = t; hit = here; break; }
        t += here.x;
        if (t > end) break;
      }
      cover = max(cover, saturate(1.0 - closest / footprint));
      t = at;
      if (cover > 0.5) depth = t;
    }

    Scene out = { float4(0.0), float4(0.0, 0.0, 0.0, 1.0) };
    if (cover < 1.0 && dir.y < -0.001) {
      float3 ground = eye + dir * (-eye.y / dir.y);
      float reach = length(ground.xz);
      float dark = deskShadow(ground, u) * (1.0 - smoothstep(1.35, 1.85, reach));
      out.color = float4(float3(0.026, 0.014, 0.006) * dark, dark);
    }
    if (cover > 0.0) {
      float3 glow = float3(0.0);
      float4 block = float4(shade(eye + dir * t, dir, hit, u, g, glow), 1.0) * cover;
      out.color = block + out.color * (1.0 - cover);
      out.glow = float4(min(glow, 4.0) * cover, 1.0);
    }
    float3 glow = float3(0.0);
    float4 dust = sporesAt(eye, dir, depth, footprint, u, glow);
    out.color = dust + out.color * (1.0 - dust.a);
    out.glow.rgb = out.glow.rgb * (1.0 - dust.a) + min(glow, 3.0);
    return out;
  }

  // ---- Final color --------------------------------------------------------

  // The curve film studios use, in Stephen Hill's fit, as for Rover.
  static float3 film(float3 c) {
    const float3x3 into = float3x3(float3(0.59719, 0.07600, 0.02840), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777));
    const float3x3 out_ = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602));
    c = into * c;
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    return saturate(out_ * c);
  }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    float2 size = float2(scene.get_width(), scene.get_height());
    float detail = size.x / u.resolution.x;
    int n = clamp(int(ceil(detail - 0.05)), 1, 3);
    float4 sum = float4(0.0);
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
      float2 step = ((float2(x, y) + 0.5) / float(n) - 0.5) * detail / size;
      float4 c = scene.sample(smooth, in.uv + step);
      sum += float4(film(c.rgb / max(c.a, 1e-4) * 1.12) * c.a, c.a);
    }
    sum /= float(n * n);
    float3 halo = bloom.sample(smooth, in.uv).rgb * 0.16;
    float edge = 1.0 - smoothstep(0.62, 1.0, max(abs(in.uv.x - 0.5), abs(in.uv.y - 0.5)) * 2.0);
    halo = (1.0 - exp(-halo)) * edge;
    // The figure and the light around it are encoded one by one. Encoding their sum would
    // draw a pale line along each edge.
    float3 figure = sum.rgb / max(sum.a, 1e-4);
    figure = encode(saturate(1.0 - (1.0 - figure) * (1.0 - halo)));
    float3 air = encode(saturate(halo));
    // Light alone can't show on a white page: it needs some cover to tint it.
    float haze = 0.80 * max(air.r, max(air.g, air.b));
    float3 c = figure * sum.a + air * (1.0 - sum.a);
    float alpha = sum.a + haze * (1.0 - sum.a);
    return dithered(c, alpha, in.position.xy);
  }
  """
}
