// swift-format-ignore-file

// MARK: - Inside the jar

extension FirefliesShader {
  /// Moss, grass and fireflies. Blades and insects have soft edges and lie before and
  /// behind each other, so every ray collects them as layers, sorted by distance.
  static let inside = """
  // ---- Inside the jar -----------------------------------------------------

  struct Layer { float t; float4 color; };
  struct Stack { Layer layers[5]; int count; };

  static void put(thread Stack &s, float t, float4 color) {
    int i = s.count;
    if (i == 5) { if (t >= s.layers[4].t) return; i = 4; } else s.count++;
    for (; i > 0 && s.layers[i - 1].t > t; i--) s.layers[i] = s.layers[i - 1];
    s.layers[i] = { t, color };
  }
  static float open(thread const Stack &s, float t) {
    float through = 1.0;
    for (int i = 0; i < s.count && s.layers[i].t < t; i++) through *= 1.0 - s.layers[i].color.a;
    return through;
  }

  // How high the moss is, and how deep a point lies between its cushions.
  static float mossTop(float2 x, texture2d<float> grain, float lod) {
    float cushions = grain.sample(grainy, x * 0.42 + 0.5, level(lod)).g;
    float sprigs = grain.sample(grainy, x * 1.55 + 0.2, level(lod + 1.9)).g;
    return 0.290 + 0.15 * (1.0 - dot(x, x) / 0.75) + 0.05 * x.x - 0.04 * x.y + 0.125 * cushions + 0.022 * sprigs;
  }

  static float3 mossColor(float3 p, float top, float3 dir, constant Uniforms &u, texture2d<float> grain, float lod) {
    float4 g = grain.sample(grainy, p.xz * 0.42 + 0.5, level(lod));
    float4 h = grain.sample(grainy, p.xz * 1.55 + 0.2, level(lod + 1.9));
    float below = top - p.y;
    float e = 0.008;
    float3 n = normalize(float3(mossTop(p.xz - float2(e, 0), grain, lod) - mossTop(p.xz + float2(e, 0), grain, lod), 2.0 * e,
                                mossTop(p.xz - float2(0, e), grain, lod) - mossTop(p.xz + float2(0, e), grain, lod)));
    float side = smoothstep(0.02, 0.06, below);
    if (side > 0.0) n = normalize(mix(n, normalize(float3(p.x, 0.25, p.z)), side));
    float deep = smoothstep(0.25, 0.95, g.g), sprig = smoothstep(0.15, 0.95, h.g);
    float3 green = mix(float3(0.008, 0.026, 0.008), float3(0.085, 0.190, 0.026), deep * (0.45 + 0.55 * sprig));
    green = mix(green, float3(0.240, 0.290, 0.050), smoothstep(0.50, 0.75, g.r) * sprig * deep * 0.75);
    float angle = atan2(p.z, p.x);
    float4 s = grain.sample(grainy, float2(angle * 0.55, p.y * 1.3 + length(p.xz)), level(lod));
    float3 soil = mix(float3(0.030, 0.016, 0.009), float3(0.105, 0.060, 0.034), s.b * s.b * 1.6);
    float ragged = 0.075 + 0.07 * s.r;
    float3 albedo = mix(green, soil, smoothstep(ragged, ragged + 0.02, below));
    float shade = mix((0.30 + 0.80 * deep) * (0.60 + 0.50 * sprig), 0.55, side);
    // Fuzz catches light at its edge.
    float rim = pow(1.0 - saturate(dot(n, -dir)), 2.0) * (1.0 - side);
    float3 light = float3(0.86, 0.93, 1.0) * 0.65 * saturate(dot(n, keyDir) * 0.8 + 0.2) * shade;
    light += mix(float3(0.10, 0.12, 0.14), float3(0.34, 0.46, 0.60), 0.5 + 0.5 * n.y) * 0.45 * shade;
    light += flyLight(p + n * 0.02, n, 0.35, u) * (0.40 + 0.75 * shade);
    return albedo * light * (1.0 + 1.3 * rim);
  }

  static void blade(int i, float3 o, float3 d, float3 across, float3 upward, float len, float footprint,
                    constant Uniforms &u, thread Stack &stack) {
    float4 root = u.blades[i * 3], bend = u.blades[i * 3 + 1], tip = u.blades[i * 3 + 2];
    float2 a = float2(dot(root.xyz - o, across), dot(root.xyz - o, upward));
    float2 b = float2(dot(bend.xyz - o, across), dot(bend.xyz - o, upward));
    float2 c = float2(dot(tip.xyz - o, across), dot(tip.xyz - o, upward));
    float margin = root.w + footprint;
    if (min(a.x, min(b.x, c.x)) > margin || max(a.x, max(b.x, c.x)) < -margin || max(a.y, max(b.y, c.y)) < -margin || a.y > margin) return;
    float2 v1 = 2.0 * (b - a), v2 = a - 2.0 * b + c;
    float t = saturate(-a.y / max(c.y - a.y, 0.01));
    for (int k = 0; k < 3; k++) {
      float2 at = a + t * (v1 + t * v2), slope = v1 + 2.0 * t * v2;
      t = saturate(t - dot(at, slope) / max(dot(slope, slope), 1e-5));
    }
    float2 at = a + t * (v1 + t * v2), slope = normalize(v1 + 2.0 * t * v2);
    float s = at.x * slope.y - at.y * slope.x;
    float dist = length(at);
    float width = root.w * min(1.0, (1.0 - t) * 1.6) * (0.55 + 0.45 * smoothstep(0.0, 0.3, t));
    float cover = saturate((width - dist) / footprint + 0.5) * saturate(width / footprint * 1.6);
    if (cover <= 0.0) return;
    float3 p = root.xyz + t * (2.0 * (bend.xyz - root.xyz) + t * (root.xyz - 2.0 * bend.xyz + tip.xyz));
    float depth = dot(p - o, d);
    if (depth < 0.0 || depth > len) return;

    float3 along = normalize(bend.xyz - root.xyz + t * (root.xyz - 2.0 * bend.xyz + tip.xyz));
    float3 side = normalize(cross(along, d));
    float3 n = normalize(cross(side, along));
    if (dot(n, d) > 0.0) n = -n;
    float x = clamp(s / max(width, 1e-4), -1.0, 1.0);
    n = normalize(n + side * (x * 0.55 + 0.35 * sign(x) * smoothstep(0.0, 0.25, abs(x))));
    float3 young = mix(float3(0.13, 0.36, 0.035), float3(0.34, 0.46, 0.06), bend.w);
    float3 albedo = mix(young * 0.28, young, smoothstep(0.0, 0.75, t));
    albedo *= 1.0 - 0.28 * exp(-x * x * 60.0);
    float shade = mix(0.12, 1.0, smoothstep(0.12, 0.60, t));
    float nl = dot(n, keyDir);
    float3 light = float3(0.90, 0.95, 1.0) * (0.65 * saturate(nl) + 0.30 * saturate(-nl)) * shade;
    light += float3(0.34, 0.46, 0.60) * 0.42 * shade;
    float3 near = 0.5 * (flyLight(p, n, 0.2, u) + 0.8 * flyLight(p, -n, 0.2, u));
    float3 color = albedo * (light + near * 1.6);
    float3 h = normalize(keyDir - d);
    color += float3(1.0, 0.95, 0.88) * 0.22 * pow(saturate(dot(n, h)), 28.0) * shade;
    put(stack, depth, paint(color, cover));
  }

  static float ellipsoid(float3 p, float3 r) {
    float k0 = length(p / r), k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-3);
  }

  // Where a point lies on the wing case on its side. The cases lie on the back and swing
  // up and out for flight.
  static float3 caseSpace(float3 p, float open) {
    float3 w = float3(abs(p.x), p.yz) - float3(0.060, 0.120, 0.090);
    float lift = open * 1.05, swing = open * 0.75;
    w = float3(w.x, w.y * cos(lift) + w.z * sin(lift), w.z * cos(lift) - w.y * sin(lift));
    return float3(w.x * cos(swing) + w.z * sin(swing), w.y, w.z * cos(swing) - w.x * sin(swing));
  }

  // A firefly one unit long, its head toward +z: 1 shell, 2 shield, 3 eye, 4 lantern, 5 wing cases
  static float2 flyMap(float3 p, float open) {
    float3 m = float3(abs(p.x), p.yz);
    float lantern = ellipsoid(p - float3(0.0, -0.030, -0.215), float3(0.215, 0.200, 0.300));
    float chest = ellipsoid(p - float3(0.0, 0.010, 0.130), float3(0.140, 0.130, 0.170));
    float head = length(p - float3(0.0, -0.010, 0.325)) - 0.125;
    float eye = length(m - float3(0.083, 0.030, 0.372)) - 0.074;
    float shield = ellipsoid(p - float3(0.0, 0.070, 0.180), float3(0.175, 0.090, 0.130));
    float3 w = caseSpace(p, open);
    float cases = ellipsoid(w - float3(0.045, 0.035 * (1.0 - open), -0.200), float3(0.105, 0.042, 0.225));
    float2 d = nearer(float2(smin(chest, head, 0.04), 1.0), float2(cases, 5.0));
    d = nearer(d, float2(shield, 2.0));
    d = nearer(d, float2(eye, 3.0));
    d = nearer(d, float2(lantern, p.z < -0.075 ? 4.0 : 1.0));
    return d;
  }

  static void firefly(int i, float3 o, float3 d, float len, float footprint, constant Uniforms &u,
                      thread Stack &stack, thread float4 &lamp) {
    float4 at = u.flies[i * 3], ahead = u.flies[i * 3 + 1], top = u.flies[i * 3 + 2];
    float size = top.w;
    float3 v = o - at.xyz;
    float along = -dot(v, d);
    float off2 = dot(v, v) - along * along;
    float reach = 0.80 * size;
    if (off2 > reach * reach || along < 0.0) return;
    float3 right = cross(top.xyz, ahead.xyz);
    float3 lo = float3(dot(v, right), dot(v, top.xyz), dot(v, ahead.xyz)) / size;
    float3 ld = float3(dot(d, right), dot(d, top.xyz), dot(d, ahead.xyz));
    float fp = footprint / size;
    float t = along / size - 0.72, end = along / size + 0.72, best = t;
    float closest = fp; float2 hit = float2(0.0); float cover = 0.0;
    if (off2 < 0.40 * size * size) for (int k = 0; k < 22; k++) {
      float2 h = flyMap(lo + ld * t, ahead.w);
      if (h.x < closest) { closest = h.x; hit = h; best = t; }
      if (h.x < 0.002 + fp * 0.1) { cover = 1.0; break; }
      t += h.x * 0.95;
      if (t > end) break;
    }
    cover = max(cover, 1.0 - closest / fp);

    // Wings beat too fast to see. What stays is the fan they sweep through, thicker where
    // they turn around.
    if (ahead.w > 0.05) {
      float half_ = sqrt(max(reach * reach - off2, 0.0)) / size, near = along / size - half_, step_ = half_ / 5.0;
      float fog = 0.0, depth = 0.0;
      for (int k = 0; k < 10; k++) {
        float at_ = near + (float(k) + 0.5) * step_;
        float3 w = lo + ld * at_;
        float2 q = float2(abs(w.x) - 0.04, w.y - 0.12);
        float reach_ = length(q), beat = atan2(q.y, q.x);
        float chord = 0.20 * sqrt(saturate(reach_ * 1.65)) * sqrt(saturate(1.0 - pow(reach_ / 0.66, 6.0)));
        float shape = smoothstep(chord, chord * 0.45, abs(w.z - 0.02 + 0.22 * reach_)) * smoothstep(0.02, 0.14, reach_);
        float turn = (beat - 0.55) / 0.72;
        shape *= smoothstep(1.12, 0.92, abs(turn)) * (0.45 + 1.1 * turn * turn * turn * turn) / (reach_ + 0.10);
        fog += shape * step_; depth += shape * step_ * at_;
      }
      if (fog > 0.001) {
        float3 c = float3(0.78, 0.88, 0.98) * 0.95 + u.light.rgb * at.w * 0.5;
        put(stack, depth / fog * size, paint(c, (1.0 - exp(-fog * 1.5)) * ahead.w));
      }
    }
    if (cover <= 0.0 || best * size > len) return;

    float3 p = lo + ld * best;
    const float2 k = float2(1, -1);
    float e = 0.004 + fp * 0.3;
    float3 n = normalize(k.xyy * flyMap(p + k.xyy * e, ahead.w).x + k.yyx * flyMap(p + k.yyx * e, ahead.w).x
                       + k.yxy * flyMap(p + k.yxy * e, ahead.w).x + k.xxx * flyMap(p + k.xxx * e, ahead.w).x);
    float3 wn = right * n.x + top.xyz * n.y + ahead.xyz * n.z;
    float nv = saturate(dot(wn, -d));
    int part = int(hit.y + 0.5);
    float3 albedo = float3(0.050, 0.026, 0.018);
    float coat = 1.0;
    if (part == 2) {
      float spot = length(p.xz - float2(0.0, 0.17));
      albedo = mix(float3(0.06, 0.02, 0.015), float3(0.66, 0.15, 0.035), smoothstep(0.040, 0.070, spot));
    }
    if (part == 3) { albedo = float3(0.008); coat = 1.8; }
    if (part == 5) {
      // Brown with a pale edge, like the real ones.
      float edge = smoothstep(0.055, 0.085, abs(caseSpace(p, ahead.w).x - 0.045));
      albedo = mix(float3(0.120, 0.052, 0.024), float3(0.62, 0.42, 0.14), edge);
    }
    float3 light = float3(1.0, 0.95, 0.88) * 1.1 * saturate(dot(wn, keyDir) * 0.85 + 0.15);
    light += float3(0.40, 0.50, 0.62) * 0.5 * (0.6 + 0.4 * wn.y);
    float3 glow = float3(0.0);
    if (part == 4) {
      // Rings show that the lantern is a part of an insect.
      float rings = smoothstep(0.0, 0.030, abs(fract((p.z + 0.075) / 0.125 + 0.5) - 0.5) * 0.125);
      float core = nv * nv;
      albedo = mix(float3(0.26, 0.24, 0.11), float3(0.46, 0.44, 0.20), saturate(at.w * 2.0));
      albedo *= mix(float3(1.0), u.light.rgb, 0.65 * saturate(at.w * 6.0));
      float3 deep = u.light.rgb * u.light.rgb;
      // The brighter it is, the whiter its middle.
      glow = at.w * (mix(deep * 1.3, u.light.rgb * 4.5, core) + float3(3.4, 3.1, 2.2) * core * core * core * saturate(at.w * 1.6 - 0.2)) * mix(0.72, 1.0, rings);
      coat = 0.5;
    } else {
      // The lantern shines on the insect that carries it.
      float3 to = float3(0.0, -0.03, -0.25) - p;
      light += u.light.rgb * at.w * 1.1 * saturate(dot(n, normalize(to)) * 0.7 + 0.3) / (dot(to, to) * 6.0 + 0.25);
    }
    float fresnel = 0.05 + 0.75 * pow(1.0 - nv, 5.0);
    float3 color = albedo * light + room(reflect(d, wn), 0.16) * coat * fresnel;
    put(stack, best * size, paint(color + glow, cover));
    lamp += float4(glow, 1.0) * cover * open(stack, best * size - 0.001);
  }

  struct Picture { float4 solid; float3 light; float3 glow; float lid; };

  static float3 inside(float3 o, float3 d, float len, float footprint, float3 through,
                       constant Uniforms &u, texture2d<float> grain, thread Picture &out) {
    Stack stack; stack.count = 0;
    float lod = max(0.0, log2(footprint * 215.0));

    // Moss
    float top = mossTop(o.xz, grain, lod);
    float t = 0.0; bool found = o.y < top;
    if (!found && d.y < -0.001) {
      t = max(0.0, (0.60 - o.y) / d.y);
      for (int i = 0; i < 26 && t < len; i++) {
        float3 p = o + d * t;
        float gap = p.y - mossTop(p.xz, grain, lod);
        // Out of steps this close to a ridge means that the ray grazes it.
        if (gap < 0.0012 || (i == 25 && gap < 0.03)) { found = true; break; }
        t += max(gap * 0.62, 0.002);
      }
    }
    if (found && t < len) {
      float3 p = o + d * t;
      top = mossTop(p.xz, grain, lod);
      put(stack, t, paint(mossColor(p, top, d, u, grain, lod), 1.0));
      len = t;
    }

    float3 across = normalize(cross(d, float3(0, 1, 0))), upward = cross(across, d);
    if (min(o.y, o.y + d.y * len) < 1.5) for (int i = 0; i < 12; i++) blade(i, o, d, across, upward, len, footprint, u, stack);

    float4 lamp = float4(0.0);
    for (int i = 0; i < 12; i++) firefly(i, o, d, len, footprint, u, stack, lamp);

    // Light in the air
    float air = 0.0, streak = 0.0;
    for (int i = 0; i < 12; i++) {
      float4 f = u.flies[i * 3];
      float3 lantern = f.xyz - u.flies[i * 3 + 1].xyz * u.flies[i * 3 + 2].w * 0.24;
      float3 v = lantern - o;
      float along = dot(v, d), h2 = max(dot(v, v) - along * along, 0.0);
      float seen = open(stack, along - 0.04) * smoothstep(-0.10, 0.05, along) * smoothstep(-0.10, 0.05, len - along);
      air += f.w * seen * (0.75 * exp(-h2 * 150.0) + 0.24 * exp(-h2 * 32.0));

      if (u.trails[i * 6].w < 0.004) continue;
      float3 h = u.trails[i * 6].xyz - o;
      float3 a = float3(dot(h, across), dot(h, upward), dot(h, d));
      float la = u.trails[i * 6].w, best = 0.0;
      for (int k = 1; k < 6; k++) {
        float4 next = u.trails[i * 6 + k];
        h = next.xyz - o;
        float3 b = float3(dot(h, across), dot(h, upward), dot(h, d));
        float2 ba = b.xy - a.xy;
        float s = saturate(-dot(a.xy, ba) / max(dot(ba, ba), 1e-6));
        float2 off = a.xy + ba * s;
        float age = (float(k) - 1.0 + s) / 5.0;
        float w = mix(0.036, 0.008, sqrt(age));
        float glow = mix(la, next.w, s) * exp(-dot(off, off) / (w * w)) * open(stack, mix(a.z, b.z, s));
        best = max(best, glow);
        a = b; la = next.w;
      }
      streak += best;
    }

    float3 night = mix(float3(0.006, 0.046, 0.062), float3(0.010, 0.030, 0.085), smoothstep(0.4, 1.6, o.y + d.y * len * 0.5));
    float fog = 1.0 - exp(-u.dusk * len);
    // Front to back
    float clear = 1.0;
    float4 sum = float4(0.0);
    for (int i = 0; i < stack.count; i++) {
      Layer l = stack.layers[i];
      float haze = 1.0 - exp(-u.dusk * l.t);
      sum += clear * float4(mix(l.color.rgb, night * l.color.a, haze * 0.5), l.color.a);
      clear *= 1.0 - l.color.a;
    }
    sum += clear * fog * float4(night, 1.0);
    clear *= 1.0 - fog;
    out.solid += float4(sum.rgb * through, sum.a * dot(through, float3(1.0 / 3.0)));
    float3 streaks = u.light.rgb * streak * 2.2;
    out.light += through * (u.light.rgb * air + streaks);
    out.glow += through * (lamp.rgb + streaks);
    return through * clear;
  }


  """
}
