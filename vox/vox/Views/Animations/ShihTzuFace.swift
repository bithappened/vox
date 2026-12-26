// swift-format-ignore-file

// MARK: - Totti's face
//
// Metal source, after FurShader's steps. Her expressions, her tongue, and what her eyes
// and her nose look like.

enum ShihTzuFace {
  static let source = """
  static float3 expressed(float3 p, uint pair, constant Uniforms &u) {
    if ((pair & 255) == uint(headBone)) {
      float3 q = mirrored(p);
      float side = p.x < 0.0 ? -1.0 : 1.0;
      float inner = spot(q, float3(0.085, 1.830, 0.34), float3(0.075, 0.075, 0.16));
      float outer = spot(q, float3(0.235, 1.840, 0.28), float3(0.085, 0.070, 0.16));
      p.y += inner * (0.030 * u.face.x + 0.050 * u.face.y) + outer * (0.030 * u.face.x - 0.026 * u.face.y);
      p.x -= side * inner * 0.018 * u.face.y;
      float cheek = spot(q, float3(0.225, 1.545, 0.28), float3(0.110, 0.095, 0.18));
      p += cheek * u.face.z * float3(side * 0.022, 0.034, 0.012);
      float muzzle = spot(q, float3(0.055, 1.585, 0.50), float3(0.095, 0.075, 0.12));
      p.y += muzzle * u.face.w * 0.016;
    } else if (pair == uint(bodyBone | bodyBone << 8)) {
      float chest = spot(p, float3(0.0, 0.86, 0.10), float3(0.42, 0.36, 0.42));
      p += chest * u.mouth.y * float3(p.x * 0.10, 0.012, 0.032);
    }
    return p;
  }

  // Her tongue is a strip that bends more toward its tip.
  static float3 tongueAt(float3 g, constant Uniforms &u, thread float3 &normal) {
    float reach = 0.02 + u.tongue.x, s = g.z;
    float3 p = float3(0.0, 1.422, 0.400);
    float angle = 0.0;
    for (int i = 0; i < 12; i++) {
      float part = s / 12.0;
      angle = u.tongue.y * pow((float(i) + 0.5) * part, 1.4);
      p += float3(u.tongue.z * part * 0.10, sin(angle) * part * reach, cos(angle) * part * reach);
    }
    float wide = u.tongue.w * sqrt(max(0.0, 1.0 - pow(max(0.0, (s - 0.62) / 0.38), 2.4))) * mix(0.80, 1.0, slope(0.0, 0.5, s));
    float3 over = float3(0.0, cos(angle), -sin(angle));
    float groove = 0.010 * (1.0 - g.x * g.x);
    normal = normalize(over * g.y + float3(g.x * 0.6, 0.0, 0.0));
    return p + float3(g.x * wide, 0.0, 0.0) + over * (g.y * 0.012 - groove * step(0.0, g.y));
  }
  static float3 mouthAt(float3 p, constant Uniforms &u) { return p; }

  // One large cushion and four small ones, black and dry.
  static float padShape(float2 p, bool isHind) {
    float2 c = p - (isHind ? float2(0.470, 0.130) : float2(0.292, 0.315));
    float heel = length(c / float2(0.066, 0.052)) - 1.0 - 0.18 * cos(atan2(c.x, -c.y) * 3.0);
    float pad = heel;
    for (int i = 0; i < 4; i++) {
      float s = float(i) - 1.5;
      float2 toe = isHind ? float2(0.480 + s * 0.048, 0.262 - s * s * 0.014) : float2(0.292 + s * 0.056, 0.432 - s * s * 0.016);
      pad = min(pad, length((p - toe) / float2(0.021, 0.029)) - 1.0);
    }
    return pad;
  }

  static float3 eyeColor(SkinPoint in, float3 toEye, constant Uniforms &u) {
    float side = in.side ? 1.0 : -1.0;
    float3 n = normalize(in.rest - eyeAt * float3(side, 1.0, 1.0));
    // She looks slightly outward with each eye, as dogs with round eyes do.
    float3 look = normalize(float3(u.gaze.x * 0.55 + side * 0.10, u.gaze.y * 0.45 + 0.03, 1.0));
    float angle = acos(clamp(dot(n, look), -1.0, 1.0));
    float3 across = normalize(cross(float3(0, 1, 0), look)), up = cross(look, across);
    float2 q = float2(dot(n, across), dot(n, up));
    float turn = atan2(q.y, q.x);
    float iris = 1.0 - slope(1.18, 1.34, angle);
    float pupil = 1.0 - slope(u.gaze.z - 0.05, u.gaze.z + 0.05, angle);
    float rays = 0.75 + 0.25 * noise(float3(cos(turn) * 9.0, sin(turn) * 9.0, angle * 5.0));
    // The lamp shines through the eye and lights the iris on the far side.
    float2 lampSide = normalize(float2(-0.55, 0.80));
    float through = slope(-0.1, 1.0, -dot(q, lampSide) / 0.85) * slope(0.45, 0.95, angle);
    float3 brown = mix(float3(0.012, 0.006, 0.004), float3(0.115, 0.050, 0.020), through) * rays;
    brown *= 1.0 - 0.80 * slope(1.00, 1.24, angle);
    float3 ball = mix(float3(0.40, 0.33, 0.29), float3(0.10, 0.05, 0.035), slope(1.35, 0.95, angle) * 0.4);
    float3 color = mix(ball, mix(brown, float3(0.003), pupil), iris);
    float lamp = saturate(dot(in.normal, toLamp) * 0.6 + 0.4);
    color *= 0.55 + 1.3 * lamp;
    // The lids shade the upper edge.
    color *= 0.35 + 0.65 * slope(1.35, 0.75, acos(clamp(dot(n, normalize(float3(0.0, -0.18, 1.0))), -1.0, 1.0)));
    float3 r = reflect(-toEye, in.normal);
    float fresnel = 0.030 + 0.97 * pow(1.0 - saturate(dot(in.normal, toEye)), 5.0);
    return color + room(r, 0.02) * (fresnel + 0.045) * (0.95 + 0.5 * u.gaze.w);
  }

  static float3 noseColor(SkinPoint in, float3 toEye, float lamp, constant Uniforms &u) {
    float3 p = in.rest;
    // The skin of a nose is made of tiny cushions.
    float3 q = p * 130.0, cell = floor(q);
    float nearest = 9.0, second = 9.0;
    for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      int3 c = int3(cell) + int3(x, y, z);
      float d = distance(float3(c) + 0.5 + 0.90 * (cellPoint(c) - 0.5), q);
      if (d < nearest) { second = nearest; nearest = d; } else second = min(second, d);
    }
    float seam = slope(0.0, 0.28, second - nearest);
    float3 n = partNormal(nosePart, p, 0.002);
    n = normalize(n + 0.06 * (1.0 - seam) * normalize(float3(q - cell - 0.5) + 1e-3));
    float3 world = turned(n, u.bones, headBone);
    float3 side = float3(abs(p.x - noseAt.x), p.y - noseAt.y, p.z - noseAt.z);
    float hole = 1.0 - slope(0.55, 1.25, length((side.xy - float2(0.041, -0.014)) / float2(0.019, 0.015)));
    hole *= step(0.0, side.z);
    // Nothing shines at the edge of a nostril.
    float dull = slope(1.1, 1.9, length((side.xy - float2(0.041, -0.014)) / float2(0.019, 0.015)));
    float3 color = float3(0.020, 0.017, 0.016) * (0.8 + 0.2 * seam);
    float facing = saturate(dot(world, toLamp) * 0.7 + 0.3) * lamp;
    float3 sum = color * (lampColor * facing * 2.6 + ambient(world) * 0.9);
    float3 r = reflect(-toEye, world);
    float fresnel = 0.035 + 0.6 * pow(1.0 - saturate(dot(world, toEye)), 5.0);
    float3 half_ = normalize(toLamp + toEye);
    sum += lampColor * lamp * (0.15 * pow(saturate(dot(world, half_)), 30.0) + 0.022 * pow(saturate(dot(world, half_)), 5.0));
    sum += room(r, 0.18) * fresnel * 0.60 * (0.6 + 0.4 * seam) * dull;
    return sum * (1.0 - 0.95 * hole) + rimColor * 0.05 * pow(1.0 - saturate(dot(world, toEye)), 3.0);
  }

  """
}
