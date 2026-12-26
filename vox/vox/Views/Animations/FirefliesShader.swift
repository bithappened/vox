// swift-format-ignore-file

// MARK: - Fireflies shader

/// The jar of fireflies as a picture. For every pixel a ray flies into the scene and
/// through the real shape of the glass: it bends where it enters and leaves, mirrors a
/// room with a tall window, and loses a little light on the way. The thick edges, the
/// bright lines along them and the bent view through the foot all come from that. What
/// the ray meets inside, FirefliesShaderInside.swift draws.
///
/// The page behind the window can't be bent, because the window doesn't know what is
/// there. Where the glass bends a ray a lot it therefore shows the room, and where the
/// ray goes nearly straight on the page shines through.
enum FirefliesShader {
  static let source = base + inside + glass

  /// The numbers from FirefliesScene.swift, the shapes and the light.
  private static let base = """
  struct Uniforms {
    float2 resolution;     // pixels
    float  dusk;           // how dark the air in the jar is
    float  presence;       // 0 gone, 1 full size

    float4 camera;         // yaw, pitch, distance, half the height of the picture
    float4 target;         // xyz of the point it looks at
    float4 toJar[3];       // rows of the turn into the jar's space; w is the offset
    float4 toLid[3];       // from the jar's space into the lid's
    float4 light;          // rgb of the fireflies' light

    float4 flies[36];      // each: xyz and light; where the head points and how open the wings are; up and size
    float4 trails[72];     // each: six places it came through, newest first, with their light
    float4 blades[36];     // each: root and width; bend and hue; tip
    float4 sparks[16];     // each: xy, the direction it came from, light
  };

  // ---- Grain --------------------------------------------------------------

  // Chance from whole numbers, so every GPU gets the same picture.
  static float3 chance(uint2 cell, uint seed) {
    uint3 v = uint3(cell, seed) * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return float3(v >> 8u) / 16777215.0;
  }
  static float clouds(float2 uv, uint period, int octaves, uint seed) {
    float sum = 0.0, weight = 0.5, total = 0.0;
    for (int i = 0; i < octaves; i++) {
      float2 p = uv * float(period);
      uint2 a = uint2(floor(p)); float2 f = p - floor(p);
      f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
      a = a % period; uint2 b = (a + 1u) % period;
      float n00 = chance(a, seed).x, n10 = chance(uint2(b.x, a.y), seed).x;
      float n01 = chance(uint2(a.x, b.y), seed).x, n11 = chance(b, seed).x;
      sum += weight * mix(mix(n00, n10, f.x), mix(n01, n11, f.x), f.y);
      total += weight; weight *= 0.55; period *= 2u; seed += 7u;
    }
    return sum / total;
  }
  // Distance to the nearest of many scattered points, in cells.
  static float scatter(float2 uv, uint2 period, uint seed) {
    float2 p = uv * float2(period), base = floor(p);
    float nearest = 4.0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      float2 cell = base + float2(x, y);
      uint2 id = uint2(int2(cell) + int2(period)) % period;
      float3 c = chance(id, seed);
      nearest = min(nearest, length(cell + 0.15 + 0.7 * c.xy - p));
    }
    return nearest;
  }
  kernel void makeGrain(texture2d<float, access::write> out [[texture(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height());
    float broad = clouds(uv, 5, 4, 1);
    float large = scatter(uv + 0.03 * float2(clouds(uv, 8, 2, 40), clouds(uv, 8, 2, 50)), uint2(13), 60);
    float small = scatter(uv + 0.01 * float2(clouds(uv, 16, 2, 41), clouds(uv, 16, 2, 51)), uint2(31), 70);
    float tufts = saturate(1.0 - 0.80 * large * large - 0.42 * small * small);
    float fine = clouds(uv, 48, 3, 80);
    float specks = scatter(uv, uint2(22, 44), 90);
    out.write(float4(broad, tufts, fine, specks), id);
  }
  constexpr sampler grainy(address::repeat, filter::linear, mip_filter::linear);

  // ---- Shapes -------------------------------------------------------------

  static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
  }
  static float smax(float a, float b, float k) { return -smin(-a, -b, k); }
  static float2 nearer(float2 a, float2 b) { return a.x < b.x ? a : b; }

  // A circle on its way to a square. Its curvature has no jumps, so reflections flow
  // over it.
  static float squircle(float2 p, float2 r) {
    float2 q = p / r, q2 = q * q;
    float s = sqrt(dot(q2, q2)), f = sqrt(s);
    float slope = length(q2 * q / r) / max(s * f, 1e-4);
    return (f - 1.0) / max(slope, 0.3);
  }

  // The jar is round, so its shape is a line in two dimensions: x is the distance from
  // the axis, y the height.
  static float outside(float2 q) {
    float body = squircle(q - float2(0.0, 0.86), float2(0.98, 0.98));
    body = smax(body, -q.y, 0.22);
    float neck = max(q.x - 0.60, abs(q.y - 1.68) - 0.26);
    float lip = length((q - float2(0.622, 1.925)) * float2(1.0, 1.08)) - 0.080;
    return smin(smin(body, neck, 0.24), lip, 0.05);
  }
  static float hollow(float2 q) {
    float body = squircle(q - float2(0.0, 0.865), float2(0.875, 0.875));
    body = smax(body, 0.15 - q.y, 0.18);
    float neck = max((q.x - (0.497 + 0.16 * (q.y - 1.68))) * 0.987, 1.45 - q.y);
    return smin(body, neck, 0.22);
  }
  static float glassMap(float2 q) { return smax(outside(q), -hollow(q), 0.030); }

  static float3 lidSpace(float3 p, constant Uniforms &u) {
    float4 q = float4(p, 1.0);
    return float3(dot(u.toLid[0], q), dot(u.toLid[1], q), dot(u.toLid[2], q));
  }
  // The cork stands on y = 0 in its own space.
  static float corkMap(float3 c) {
    float2 q = float2(length(c.xz), c.y);
    float side = (q.x - (0.485 + 0.16 * q.y)) * 0.987;
    float2 e = float2(side, abs(q.y - 0.30) - 0.30) + 0.045;
    return length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - 0.045;
  }
  static float twineMap(float3 p, float2 q) {
    float h = q.y < 1.838 ? 1.812 : 1.862;
    return length(q - float2(q.y < 1.838 ? 0.668 : 0.652, h)) - 0.029;
  }

  enum Part { nothing, glassPart, corkPart, twinePart };

  static float2 airMap(float3 p, constant Uniforms &u) {
    float2 q = float2(length(p.xz), p.y);
    float2 d = float2(glassMap(q), glassPart);
    d = nearer(d, float2(corkMap(lidSpace(p, u)), corkPart));
    d = nearer(d, float2(twineMap(p, q), twinePart));
    return d;
  }
  static float3 around(float3 p, float2 slope) {
    float r = max(length(p.xz), 1e-4);
    return normalize(float3(slope.x * p.x / r, slope.y, slope.x * p.z / r));
  }
  static float3 glassNormal(float3 p) {
    float2 q = float2(length(p.xz), p.y);
    const float e = 0.0025;
    return around(p, float2(glassMap(q + float2(e, 0)) - glassMap(q - float2(e, 0)),
                            glassMap(q + float2(0, e)) - glassMap(q - float2(0, e))));
  }

  // ---- Light --------------------------------------------------------------

  static float rect2(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
  }
  static float panel(float3 d, float3 axis, float2 size, float round_, float soft) {
    float3 right = normalize(cross(float3(0, 1, 0), axis)), up = cross(axis, right);
    float z = dot(d, axis);
    if (z <= 0.02) return 0.0;
    return 1.0 - smoothstep(-soft, soft, rect2(float2(dot(d, right), dot(d, up)) / z, size, round_));
  }
  constant float3 keyDir = float3(-0.4685, 0.6950, 0.5455);

  // The room around the jar, seen in direction d: a tall window at the left, a strip of
  // cool light at the right and a warm one at the left. Two more stand behind the jar.
  // The thick glass at its sides bends them into bright lines, and the dark walls next to
  // them into dark ones, so the outline shows on every page.
  static float3 room(float3 d, float rough) {
    float soft = 0.025 + rough * 0.9;
    float3 c = mix(float3(0.022, 0.020, 0.018), float3(0.030, 0.038, 0.050), smoothstep(-0.6, 0.1, d.y));
    c = mix(c, float3(0.13, 0.17, 0.24), smoothstep(0.0, 1.0, d.y));
    float energy = 1.0 / (1.0 + 5.0 * rough * rough);
    float3 axis = normalize(float3(-0.70, 0.46, 0.56));
    float3 right = normalize(cross(float3(0, 1, 0), axis)), up = cross(axis, right);
    float z = dot(d, axis);
    if (z > 0.02) {
      float2 q = float2(dot(d, right), dot(d, up)) / z;
      float w = 1.0 - smoothstep(-soft, soft, rect2(q, float2(0.36, 0.62), 0.05));
      float bars = min(abs(q.x), abs(q.y - 0.05));
      w *= mix(1.0, smoothstep(0.016, 0.034, bars), 1.0 / (1.0 + 30.0 * rough));
      c += float3(1.0, 0.97, 0.92) * 7.5 * energy * w * (0.75 + 0.60 * q.y);
    }
    c += float3(0.72, 0.86, 1.00) * 7.0 * energy * panel(d, normalize(float3(0.90, 0.22, 0.05)), float2(0.10, 0.75), 0.08, soft);
    c += float3(1.00, 0.80, 0.62) * 3.0 * energy * panel(d, normalize(float3(-0.92, 0.10, -0.40)), float2(0.12, 0.60), 0.08, soft);
    c += float3(0.86, 0.94, 1.00) * 3.2 * energy * (d.z < 0.0 ? smoothstep(0.07, 0.03, abs(abs(d.x) - 0.46)) : 0.0) * smoothstep(-0.55, -0.1, d.y);
    return c;
  }

  // The curve film studios use, in Stephen Hill's fit.
  static float3 film(float3 c) {
    const float3x3 into = float3x3(float3(0.59719, 0.07600, 0.02840), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777));
    const float3x3 out_ = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602));
    c = into * c;
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    return saturate(out_ * c);
  }
  static float4 paint(float3 c, float cover) { return float4(film(c * 1.12), 1.0) * cover; }

  // Puts light over a picture. Where the picture is solid the light adds to it, as in
  // nature. Where the page shows through nothing can be added, so the light is paint
  // there, as opaque as it is bright. In: linear, out: as the screen shows it.
  static float4 lightOver(float4 solid, float3 light) {
    float3 l = 1.0 - exp(-light);
    float3 on = encode(1.0 - (1.0 - saturate(solid.rgb / max(solid.a, 1e-4))) * (1.0 - l));
    float3 off = encode(l);
    return float4(on * solid.a + off * (1.0 - solid.a), solid.a + (1.0 - solid.a) * max(off.r, max(off.g, off.b)));
  }

  // Light of all fireflies on a surface.
  static float3 flyLight(float3 p, float3 n, float wrap, constant Uniforms &u) {
    float sum = 0.0;
    for (int i = 0; i < 12; i++) {
      float4 f = u.flies[i * 3];
      float3 v = f.xyz - p;
      float d2 = dot(v, v);
      sum += f.w * saturate((dot(n, v) / sqrt(d2) + wrap) / (1.0 + wrap)) / (d2 + 0.030);
    }
    return u.light.rgb * sum * 0.060;
  }


  """
}

// MARK: - The jar and the picture

extension FirefliesShader {
  /// The desk, the cork, the way of a ray through the glass, and the whole picture.
  private static let glass = """
  // ---- The desk -----------------------------------------------------------

  static float3 deskLight(float3 g, constant Uniforms &u) {
    float sum = 0.0;
    for (int i = 0; i < 12; i++) {
      float3 v = u.flies[i * 3].xyz - g;
      float d2 = dot(v, v);
      sum += u.flies[i * 3].w * v.y / (d2 * sqrt(d2) + 0.1);
    }
    return u.light.rgb * sum * 0.022;
  }
  static float deskShadow(float3 g) {
    float r = length(g.xz);
    float contact = 0.62 * exp(-pow(max(r - 0.80, 0.0) / 0.085, 2.0));
    float2 q = (g.xz - float2(0.30, -0.20)) / float2(1.20, 0.85);
    float broad = 0.34 * exp(-dot(q, q) * 1.6);
    float2 c = (g.xz - float2(0.98, -0.16)) / float2(0.24, 0.30);
    broad *= 1.0 - 0.6 * exp(-dot(c, c));
    return 1.0 - (1.0 - contact) * (1.0 - broad);
  }

  // ---- Solid things outside: cork and twine -------------------------------

  static float3 corkColor(float3 p, float footprint, constant Uniforms &u, texture2d<float> grain) {
    float3 c = lidSpace(p, u);
    const float2 k = float2(1, -1); const float e = 0.004;
    float3 cn = normalize(k.xyy * corkMap(c + k.xyy * e) + k.yyx * corkMap(c + k.yyx * e)
                        + k.yxy * corkMap(c + k.yxy * e) + k.xxx * corkMap(c + k.xxx * e));
    float3 n = normalize(u.toLid[0].xyz * cn.x + u.toLid[1].xyz * cn.y + u.toLid[2].xyz * cn.z);
    float lod = max(0.0, log2(footprint * 400.0));
    float2 uv = cn.y > 0.7 ? c.xz * 0.8 : float2(atan2(c.z, c.x) * 0.36, c.y * 0.8);
    float4 g = grain.sample(grainy, uv, level(lod));
    float4 g2 = grain.sample(grainy, uv + float2(0.004, 0.004), level(lod));
    float pits = smoothstep(0.16, 0.05, g.a * mix(1.6, 0.55, g.r)) ;
    float3 albedo = mix(float3(0.40, 0.205, 0.085), float3(0.66, 0.40, 0.19), saturate(g.r * 1.5 - 0.25));
    albedo *= 0.82 + 0.36 * g.b;
    albedo = mix(albedo, float3(0.20, 0.090, 0.036), pits * 0.7);
    n = normalize(n + (g.b - g2.b) * 0.8 + (g2.a - g.a) * 0.5);
    float low = smoothstep(0.20, 0.42, p.y - 1.70);
    float3 light = float3(1.0, 0.93, 0.84) * 1.45 * saturate(dot(n, keyDir) * 0.85 + 0.15) * mix(0.35, 1.0, low);
    light += mix(float3(0.34, 0.25, 0.19), float3(0.60, 0.66, 0.78), 0.5 + 0.5 * n.y) * 0.45 * mix(0.45, 1.0, low);
    light += float3(0.70, 0.86, 1.0) * 0.55 * saturate(dot(n, normalize(float3(0.86, 0.35, -0.38))));
    light += flyLight(p, normalize(float3(n.x, -0.8, n.z)), 0.4, u) * mix(2.2, 0.5, low);
    return albedo * light;
  }
  static float3 twineColor(float3 p, constant Uniforms &u) {
    float2 q = float2(length(p.xz), p.y);
    const float e = 0.004;
    float3 n = around(p, float2(twineMap(p, q + float2(e, 0)) - twineMap(p, q - float2(e, 0)), twineMap(p, q + float2(0, e)) - twineMap(p, q - float2(0, e))));
    float a = atan2(p.z, p.x), v = fract((q.y - 1.787) / 0.050);
    float strand = sin(a * 70.0 + v * 6.2831853);
    float3 albedo = mix(float3(0.34, 0.20, 0.09), float3(0.72, 0.52, 0.28), 0.5 + 0.5 * strand);
    n = normalize(n + float3(-p.z, 0.0, p.x) / q.x * cos(a * 70.0 + v * 6.2831853) * 0.35);
    float ao = 0.45 + 0.55 * saturate(dot(n, normalize(float3(p.x, 0.0, p.z))));
    float3 light = float3(1.0, 0.93, 0.84) * 1.35 * saturate(dot(n, keyDir) * 0.85 + 0.15) * ao;
    light += float3(0.50, 0.55, 0.64) * 0.45 * ao;
    light += flyLight(p, n, 0.6, u) * 1.2;
    return albedo * light;
  }

  // ---- Through the glass --------------------------------------------------

  static float fresnel(float c) { return 0.04 + 0.96 * pow(1.0 - saturate(c), 5.0); }

  static float3 toWorld(float3 d, constant Uniforms &u) {
    return u.toJar[0].xyz * d.x + u.toJar[1].xyz * d.y + u.toJar[2].xyz * d.z;
  }

  // Mirror images of the fireflies in the glass.
  static float3 glints(float3 p, float3 r, constant Uniforms &u) {
    float sum = 0.0;
    for (int i = 0; i < 12; i++) {
      float4 f = u.flies[i * 3];
      float3 v = f.xyz - p;
      float along = dot(v, r);
      if (along < 0.0) continue;
      float h2 = dot(v, v) - along * along;
      sum += f.w * (exp(-h2 * 420.0) + 0.05 * exp(-h2 * 30.0));
    }
    return u.light.rgb * sum * 5.0;
  }

  // Follows one ray into the jar and out again. `o` lies on the way, `t` before the jar.
  static bool trace(float3 o, float3 d, float footprint, constant Uniforms &u, texture2d<float> grain,
                    thread Picture &out, thread float3 &through, thread float &cover) {
    float3 first = d;
    bool inGlass = false, touched = false;
    cover = 1.0;
    for (int event = 0; event < 8; event++) {
      float t = 0.0, closest = footprint, best = 0.0; float2 hit = float2(0.0); bool found = false;
      if (inGlass) {
        float last = 0.0, before = 1e-3;
        for (int i = 0; i < 40; i++) {
          float3 p = o + d * t;
          float gap = -glassMap(float2(length(p.xz), p.y));
          if (gap < 0.0) { t = mix(last, t, before / (before - gap)); break; }
          last = t; before = gap;
          t += gap * 0.95 + 0.0012;
        }
        float3 p = o + d * t, n = glassNormal(p);
        through *= exp(-float3(0.24, 0.09, 0.11) * t);
        // Light that is caught in the glass comes out where the way through it is long.
        out.light += through * flyLight(p - n * 0.05, -n, 1.0, u) * clamp(t - 0.16, 0.0, 0.4) * 0.35;
        float3 next = refract(d, -n, 1.5);
        if (dot(next, next) < 0.5) {
          float4 own = paint(room(toWorld(reflect(d, n), u), 0.45) * float3(0.50, 0.62, 0.62) + float3(0.050, 0.095, 0.100)
                             + flyLight(p, -n, 1.0, u) * float3(0.20, 0.22, 0.18), 0.24);
          out.solid += float4(own.rgb * through, own.a * dot(through, float3(1.0 / 3.0)));
          through *= 1.0 - own.a;
          d = reflect(d, n); o = p - n * 0.002; continue;
        }
        float f = fresnel(dot(next, n));
        out.light += through * f * room(toWorld(reflect(first, n), u), 0.10) * 0.5;
        through *= 1.0 - f;
        d = next; o = p + n * 0.002; inGlass = false;
        continue;
      }
      float2 q0 = float2(length(o.xz), o.y);
      bool cavity = event > 0 && hollow(q0) < 0.01 && o.y < 1.9;
      for (int i = 0; i < 48; i++) {
        float3 p = o + d * t;
        float2 h = airMap(p, u);
        if (h.x < closest) { closest = h.x; best = t; hit = h; }
        if (h.x < 0.0008) { found = true; hit = h; break; }
        t += h.x * 0.95;
        if (t > 4.0 || (!cavity && dot(p.xz, d.xz) > 0.0 && length(p.xz) > 1.05)) break;
      }
      if (event == 0 && !found) {
        cover = 1.0 - closest / footprint;
        if (cover <= 0.0) return false;
        t = best;
        found = true;
      }
      if (cavity) {
        through = inside(o, d, found ? t : 2.0, footprint, through, u, grain, out);
        if (max(through.x, max(through.y, through.z)) < 0.01) { through = float3(0.0); return true; }
      }
      if (!found) break;
      touched = true;
      float3 p = o + d * t;
      int part = int(hit.y + 0.5);
      if (part == corkPart || part == twinePart) {
        float3 c = part == corkPart ? corkColor(p, footprint, u, grain) : twineColor(p, u);
        float4 s = paint(c, 1.0);
        out.solid += float4(s.rgb * through, dot(through, float3(1.0 / 3.0)));
        through = float3(0.0);
        if (part == corkPart) out.lid = 1.0;
        return true;
      }
      float3 n = glassNormal(p);
      if (dot(n, d) > 0.0) n = normalize(n - d * (dot(n, d) + 0.02));
      float f = fresnel(-dot(d, n));
      float3 r = reflect(d, n);
      out.light += through * f * (room(toWorld(r, u), 0.02) + (cavity ? glints(p, r, u) : float3(0.0)));
      through *= 1.0 - f;
      d = refract(d, n, 1.0 / 1.5);
      o = p - n * 0.002;
      inGlass = true;
    }
    // A ray that was bent a lot no longer sees the page but the room around it.
    float bent = 1.0 - dot(d, first);
    float lost = smoothstep(0.03, 0.16, bent) * 0.88;
    float4 seen = paint(room(toWorld(d, u), 0.02) * float3(0.86, 0.98, 0.97), lost);
    out.solid += float4(seen.rgb * through, seen.a * dot(through, float3(1.0 / 3.0)));
    through *= 1.0 - lost;
    return true;
  }

  // ---- Picture ------------------------------------------------------------

  struct Scene { float4 color [[color(0)]]; float4 glow [[color(1)]]; };

  // Golden sparks from the open jar: short strokes along the way they came.
  static float sparksAt(float2 p, constant Uniforms &u) {
    float sum = 0.0;
    for (int i = 0; i < 16; i++) {
      float4 k = u.sparks[i];
      if (k.w <= 0.0) continue;
      float2 q = p - k.xy;
      if (dot(q, q) > 0.03) continue;
      // Round in front, thin and faint at the end.
      float2 way = float2(cos(k.z), sin(k.z)) * 0.10;
      float back = saturate(dot(q, way) / dot(way, way));
      float2 off = q - way * back;
      sum += k.w * (1.0 - 0.75 * back) * exp(-dot(off, off) / mix(0.00016, 0.00002, back));
    }
    return sum;
  }

  fragment Scene sceneFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]], texture2d<float> grain [[texture(0)]]) {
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
    float footprint = half_ / (0.5 * u.resolution.y);

    // Into the jar's space
    float3 o = eye / u.presence;
    o = float3(dot(u.toJar[0], float4(o, 1.0)), dot(u.toJar[1], float4(o, 1.0)), dot(u.toJar[2], float4(o, 1.0)));
    float3 d = normalize(float3(dot(u.toJar[0].xyz, dir), dot(u.toJar[1].xyz, dir), dot(u.toJar[2].xyz, dir)));
    float fp = footprint / u.presence;

    Picture out = { float4(0.0), float3(0.0), float3(0.0), 0.0 };
    float3 through = float3(1.0);
    float cover = 0.0;
    float3 flat_ = float3(d.x, 0.0, d.z);
    float flat2 = dot(flat_, flat_);
    float middle = -dot(o, flat_) / flat2;
    float off = length(o.xz + d.xz * middle);
    bool hit = false;
    if (off < 1.0 + fp) {
      float half2 = sqrt(max(1.0 - off * off, 0.0) / flat2);
      float t = middle - half2;
      float high = o.y + d.y * (middle - half2), low = o.y + d.y * (middle + half2);
      if (low < 2.9 && high > -0.05) hit = trace(o + d * t, d, fp, u, grain, out, through, cover);
    }
    if (!hit) cover = 0.0;

    // What lies around the jar fades out before the window ends.
    float2 rest = smoothstep(0.0, 0.065, min(in.uv, 1.0 - in.uv));
    float edge = rest.x * rest.y;

    // The desk
    float4 below = float4(0.0); float3 pool = float3(0.0);
    {
      float3 g = eye + dir * (-eye.y / min(dir.y, -0.001));
      g /= u.presence;
      // Shorter toward the viewer, where the caption is.
      float reach = length(g.xz * float2(0.80, g.z > 0.0 ? 1.45 : 1.0));
      if (reach < 2.2) {
        float fade = (1.0 - smoothstep(0.9, 1.6, reach)) * edge;
        below = float4(float3(0.012, 0.014, 0.020), 1.0) * deskShadow(g) * fade;
        pool = deskLight(g, u) * exp(-reach * reach * 1.25) * 1.5 * fade;
      }
    }
    float4 solid = below * (1.0 - cover);
    float3 light = pool * (1.0 - cover);
    if (hit) {
      float3 t = through;
      float least = min(t.x, min(t.y, t.z));
      float4 jar = out.solid + float4((t - least) * 0.9, 0.0);
      jar = float4(jar.rgb + t * below.rgb, 1.0 - least * (1.0 - below.a));
      jar.rgb = min(jar.rgb, jar.a);
      solid += jar * cover;
      light += (out.light + t * pool) * cover;
    }
    // They come out of the neck, so the cork hides them at first.
    float3 sparks = u.light.rgb * sparksAt(s + float2(0.0, u.target.y), u) * 4.0 * (1.0 - out.lid * cover) * edge;
    light += sparks;
    Scene result;
    result.color = lightOver(solid, light);
    result.glow = float4(min(out.glow, 6.0) * cover + sparks, 1.0);
    return result;
  }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    float2 size = float2(scene.get_width(), scene.get_height());
    float detail = size.x / u.resolution.x;
    int n = clamp(int(ceil(detail - 0.05)), 1, 3);
    float4 sum = float4(0.0);
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
      float2 step = ((float2(x, y) + 0.5) / float(n) - 0.5) * detail / size;
      sum += scene.sample(smooth, in.uv + step);
    }
    sum /= float(n * n);
    float3 halo = bloom.sample(smooth, in.uv).rgb * 0.12;
    halo *= 1.0 - smoothstep(0.70, 1.0, max(abs(in.uv.x - 0.5), abs(in.uv.y - 0.5)) * 2.0);
    float3 shown = sum.rgb / max(sum.a, 1e-4);
    sum = lightOver(float4(select(pow((shown + 0.055) / 1.055, float3(2.4)), shown / 12.92, shown <= 0.04045) * sum.a, sum.a), halo);
    return dithered(sum.rgb, sum.a, in.position.xy);
  }
  """
}
