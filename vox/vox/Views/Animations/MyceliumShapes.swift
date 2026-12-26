// swift-format-ignore-file

// MARK: - Shapes

extension MyceliumShader {
  /// How far a point is from the block, the grass and the mushrooms. Each part has a
  /// simple shape around it. Far away its distance is enough, so most steps are cheap.
  static let shapes = """
  // ---- Shapes -------------------------------------------------------------

  static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
  }
  static float smax(float a, float b, float k) { return -smin(-a, -b, k); }
  static float brick(float3 p, float3 b, float r) {
    float3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
  }
  static float2 nearer(float2 a, float2 b) { return a.x < b.x ? a : b; }

  enum Part { earthPart = 1, mossPart, grassPart, stemPart, capPart, gillPart };

  // ---- The block ----------------------------------------------------------

  // The two visible faces as one strip: x from the far end of the left face over the
  // corner to the far end of the right one, y the height.
  static float2 strip(float3 p) { return float2(p.x - p.z, p.y); }
  static float2 stripUV(float2 s) { return float2(s.x / 3.8 + 0.5, 1.0 - s.y); }

  static float mossEdge(float x) {
    return 0.880 + 0.026 * sin(x * 4.1 + 0.8) + 0.020 * sin(x * 9.7 + 2.0) + 0.011 * sin(x * 21.0);
  }

  // Tufts, and the fine leaves they are made of.
  static float mossGrain(float3 p, thread const Ground &g) {
    float lod = max(log2(g.footprint * 64.0 / 0.46), 0.0);
    float4 tuft = g.grain.sample(tiles, p / 0.46, level(lod));
    float leaves = g.grain.sample(tiles, p.zxy / 0.17 + 0.3, level(lod + 1.4)).r;
    return 0.020 * tuft.r + 0.008 * tuft.b + 0.009 * leaves;
  }

  static float2 blockMap(float3 p, thread const Ground &g) {
    float bound = brick(p - float3(0.0, 0.62, 0.0), float3(1.07, 0.64, 1.07), 0.12);
    if (bound > 0.10) return float2(bound, 0.0);

    float earth = brick(p - float3(0.0, 0.50, 0.0), float3(0.95, 0.50, 0.95), 0.085);
    if (earth < 0.09) {
      float lod = max(log2(g.footprint * 404.0), 0.0);
      earth -= g.earth.sample(fine, stripUV(strip(p)), level(lod)).r * 0.075 - 0.022;
    }

    // The cushions raise the top and leave the sides as they are.
    float raise = g.moss.sample(smooth, p.xz / 2.4 + 0.5).r * 0.19;
    float3 m = p;
    m.y = p.y < 0.96 ? p.y : 0.96 + (p.y - 0.96) * 0.11 / (0.11 + raise);
    float moss = brick(m - float3(0.0, 0.87, 0.0), float3(0.99, 0.20, 0.99), 0.12);
    moss = smax(moss, mossEdge(p.x - p.z) - p.y, 0.09);
    if (moss < 0.07) {
      moss -= mossGrain(p, g) - 0.014;
    } else {
      // Room for the leaves, so that a step never jumps over one.
      moss -= 0.024;
    }
    return nearer(float2(earth * 0.80, earthPart), float2(moss * 0.72, mossPart));
  }

  // ---- Grass --------------------------------------------------------------

  constant float4 blades[10] = {   // x, z, height, thickness
    float4(-0.72, -0.36, 0.60, 0.034), float4(-0.77, -0.43, 0.46, 0.032), float4(-0.65, -0.41, 0.40, 0.030),
    float4(-0.79, -0.31, 0.32, 0.028),
    float4(-0.06, -0.76, 0.50, 0.032), float4(-0.01, -0.71, 0.38, 0.030), float4(-0.12, -0.72, 0.32, 0.028),
    float4(0.86, -0.26, 0.31, 0.028), float4(0.81, -0.33, 0.24, 0.026), float4(0.88, -0.17, 0.20, 0.024)
  };
  constant float2 leans[10] = {
    float2(-0.13, 0.08), float2(-0.23, 0.17), float2(0.14, -0.06), float2(-0.20, 0.25),
    float2(0.15, -0.12), float2(0.24, -0.14), float2(-0.09, 0.02), float2(0.10, -0.06), float2(0.13, -0.19), float2(0.13, 0.05)
  };
  constant float4 tufts[4] = {    // xyz and radius of a ball around each tuft
    float4(-0.76, 1.30, -0.32, 0.46), float4(0.02, 1.24, -0.78, 0.42), float4(0.90, 1.14, -0.28, 0.32),
    float4(-0.18, 1.24, 0.80, 0.26)
  };
  constant int tuftEnds[4] = { 0, 4, 7, 10 };

  // A young fern that is still rolled up. `q` starts at its foot: x to the viewer's
  // right, y up, z toward the viewer.
  static float fern(float3 q) {
    const float tall = 0.32, wide = 0.074;
    float2 middle = float2(-0.030, tall);
    float h = saturate(q.y / tall);
    float stalk = length(float3(q.x - (middle.x + wide) + 0.05 * (1.0 - h) * (1.0 - h), max(q.y - tall, 0.0), q.z)) - mix(0.026, 0.021, h);
    // The roll is a spiral that gets thinner on its way in.
    float2 c = q.xy - middle;
    float far = max(length(c), 1e-3), turn = atan2(c.y, c.x);
    turn += turn < 0.0 ? 6.2832 : 0.0;
    float way = clamp(turn + 6.2832 * round((-log(far / wide) / 0.135 - turn) / 6.2832), 0.0, 13.5);
    float arm = wide * exp(-0.135 * way);
    float roll = length(float3(c - arm * float2(cos(way), sin(way)), q.z)) - 0.021 * exp(-0.055 * way);
    return min(stalk, roll);
  }

  static float2 grassMap(float3 p, constant Uniforms &u) {
    float2 d = float2(9.0, 0.0);
    float calm = 1.0 - u.network.w;
    for (int t = 0; t < 4; t++) {
      float bound = length(p - tufts[t].xyz) - tufts[t].w;
      if (bound > 0.06) { d = nearer(d, float2(bound, 0.0)); continue; }
      if (t == 3) {
        float3 q = p - float3(-0.18, 1.03, 0.80);
        q = float3(0.765 * q.x - 0.644 * q.z, q.y, 0.644 * q.x + 0.765 * q.z);
        q.x -= 0.012 * sin(u.time * 1.1) * calm * saturate(q.y * 3.0);
        d = nearer(d, float2(fern(q) * 0.75, grassPart));
        continue;
      }
      for (int i = tuftEnds[t]; i < tuftEnds[t + 1]; i++) {
        float3 q = p - float3(blades[i].x, 1.02, blades[i].y);
        float h = saturate(q.y / blades[i].z);
        float sway = 0.014 * sin(u.time * 1.3 + float(i) * 1.7) * calm;
        float2 off = q.xz - (leans[i] * 1.25 + sway) * h * h;
        // Flat, and turned so that the viewer sees the wide side.
        float across = 0.765 * off.x - 0.644 * off.y, through = 0.644 * off.x + 0.765 * off.y;
        float width = blades[i].w * (1.0 - h * h) * (0.55 + 0.45 * smoothstep(0.0, 0.3, h));
        float blade = length(float3(across, through * 2.0 + 0.7 * abs(across), max(q.y - blades[i].z, 0.0))) - width;
        d = nearer(d, float2(blade * 0.42, grassPart));
      }
    }
    return d;
  }

  // ---- Mushrooms ----------------------------------------------------------

  static float3 capSpace(float3 p, constant Mushroom &m) {
    float4 q = float4(p, 1.0);
    return float3(dot(m.toCap[0], q), dot(m.toCap[1], q), dot(m.toCap[2], q));
  }

  constant float3 spots[9] = {
    float3(0.10, 0.99, 0.08), float3(0.55, 0.80, 0.24), float3(-0.05, 0.78, 0.62), float3(-0.58, 0.76, 0.29),
    float3(-0.34, 0.80, -0.50), float3(0.36, 0.76, -0.54), float3(0.62, 0.42, 0.66), float3(-0.44, 0.40, 0.80),
    float3(-0.90, 0.40, -0.18)
  };
  constant float spotSizes[9] = { 0.200, 0.150, 0.185, 0.140, 0.160, 0.170, 0.140, 0.150, 0.150 };

  // How much of a spot there is where a line from the cap's middle comes out.
  static float spotted(float3 n, float turn, float edge) {
    float c = cos(turn), s = sin(turn);
    n.xz = float2(c * n.x + s * n.z, c * n.z - s * n.x);
    float most = 0.0;
    for (int i = 0; i < 9; i++) {
      float d = length(n - normalize(spots[i])) - spotSizes[i];
      most = max(most, 1.0 - smoothstep(-edge, edge, d));
    }
    return most;
  }

  static float ribs(float3 q, float radius) {
    float count = round(26.0 + 26.0 * radius);
    return cos(atan2(q.z, q.x) * count);
  }

  static float2 mushroomMap(float3 p, constant Mushroom &m, float index) {
    float bound = length(p - m.bound.xyz) - m.bound.w;
    if (bound > 0.08) return float2(bound, 0.0);

    float3 b = p - m.base.xyz;
    float height = m.base.w;
    float h = saturate(b.y / height);
    float2 off = b.xz - m.stem.xy * h * h;
    float around = length(off);
    // Stout at the foot, slim below the cap.
    float thick = m.stem.z * (0.74 + 0.62 * exp(-max(b.y, 0.0) / (0.30 * height + 0.02)) + 0.10 * h * h);
    // It ends inside the cap, also when that turns up.
    float stem = max(around - thick, b.y - height - 0.15 * m.cap.x);
    if (m.stem.w > 0.5) {
      float2 q = float2(around - thick, b.y - height * 0.70);
      float wave = 0.010 * sin(atan2(off.y, off.x) * 7.0);
      float2 to = float2(0.42, -0.46) * m.stem.z + float2(0.012, wave * m.stem.z * 6.0);
      float s = saturate(dot(q, to) / dot(to, to));
      stem = smin(stem, length(q - to * s) - 0.013, 0.035);
    }
    float2 d = float2(stem * 0.78, stemPart);

    float3 q = capSpace(p, m);
    float radius = m.cap.x, tall = m.cap.y;
    float r = length(q.xz), across = r / radius;
    // The rim curls down like a bell or up like an old umbrella.
    float curl = m.cap.z;
    float slope = 2.0 * curl * min(across, 1.15);
    float y = q.y - curl * radius * min(across * across, 1.32);
    float2 a = float2(across, y / tall);
    float n = 2.25;
    float2 k = pow(abs(a), float2(n - 1.0));
    float f = pow(dot(k, abs(a)), 1.0 / n);
    float dome = (f - 1.0) / max(length(k / float2(radius, tall)) * pow(max(f, 1e-3), 1.0 - n), 1e-3);
    float under = 0.16 * radius * (1.0 - across * across) - y;
    float cap = smax(dome, under, mix(0.60, 0.17, m.cap.w) * radius);
    if (cap < 0.05) {
      float below = smoothstep(-0.02, 0.05, under - dome) * smoothstep(0.98, 0.80, across);
      if (below > 0.0) {
        cap += below * 0.020 * radius * ribs(q, radius) * smoothstep(0.12, 0.4, across);
      } else {
        cap -= 0.040 * radius * spotted(normalize(float3(q.x / radius, max(y, 0.0) / tall, q.z / radius)), m.spots.x, 0.045);
      }
      d = nearer(d, float2(cap * 0.80 / sqrt(1.0 + slope * slope), below > 0.5 ? gillPart : capPart));
    } else {
      d = nearer(d, float2(cap * 0.80 / sqrt(1.0 + slope * slope), capPart));
    }
    return float2(d.x, d.y + index * 10.0);
  }

  // ---- Everything ---------------------------------------------------------

  static float3 rootSpace(float3 p, constant Uniforms &u) {
    p /= u.presence;
    float s = u.target.w;
    return float3(p.x * sqrt(s), p.y / s, p.z * sqrt(s));
  }

  static __attribute__((noinline)) float2 map(float3 world, constant Uniforms &u, thread const Ground &g) {
    float3 p = rootSpace(world, u);
    float2 d = blockMap(p, g);
    if (p.y > 0.7) {
      d = nearer(d, grassMap(p, u));
      for (int i = 0; i < 5; i++) d = nearer(d, mushroomMap(p, u.mushrooms[i], float(i)));
    } else {
      d.x = min(d.x, max(0.9 - p.y, 0.1) + 0.1);
    }
    d.x *= min(u.target.w, 1.0 / sqrt(u.target.w)) * u.presence;
    return d;
  }

  """
}
