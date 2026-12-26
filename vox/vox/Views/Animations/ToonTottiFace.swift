// swift-format-ignore-file

// MARK: - Toon Totti's face
//
// Metal source, after FurShader's steps. Her expressions are larger than the real Totti's,
// and her eyes are brown enough to see into.

enum ToonTottiFace {
  static let source = """
  static float3 expressed(float3 p, uint pair, constant Uniforms &u) {
    if ((pair & 255) == uint(headBone)) {
      float3 q = mirrored(p);
      float side = p.x < 0.0 ? -1.0 : 1.0;
      float inner = spot(q, float3(0.130, 1.605, 0.42), float3(0.110, 0.095, 0.22));
      float outer = spot(q, float3(0.350, 1.620, 0.32), float3(0.125, 0.090, 0.22));
      p.y += inner * (0.040 * u.face.x + 0.085 * u.face.y) + outer * (0.045 * u.face.x - 0.045 * u.face.y);
      p.x -= side * inner * 0.030 * u.face.y;
      float cheek = spot(q, float3(0.325, 1.215, 0.32), float3(0.150, 0.120, 0.24));
      p += cheek * u.face.z * float3(side * 0.034, 0.052, 0.018);
      float muzzle = spot(q, float3(0.080, 1.285, 0.60), float3(0.130, 0.100, 0.16));
      p.y += muzzle * u.face.w * 0.022;
    } else if (pair == uint(bodyBone | bodyBone << 8)) {
      float chest = spot(p, float3(0.0, 0.62, 0.10), float3(0.42, 0.34, 0.42));
      p += chest * u.mouth.y * float3(p.x * 0.12, 0.014, 0.036);
    }
    return p;
  }

  // Her tongue is a strip that bends more toward its tip.
  static float3 tongueAt(float3 g, constant Uniforms &u, thread float3 &normal) {
    float reach = 0.02 + u.tongue.x * 1.05, s = g.z;
    // In her mouth it can't be seen.
    float hidden = 0.06 * slope(0.06, 0.0, u.tongue.x);
    float3 p = float3(0.0, 1.070, 0.520 - hidden);
    float angle = 0.0;
    for (int i = 0; i < 12; i++) {
      float part = s / 12.0;
      angle = u.tongue.y * pow((float(i) + 0.5) * part, 1.4);
      p += float3(u.tongue.z * part * 0.12, sin(angle) * part * reach, cos(angle) * part * reach);
    }
    float wide = u.tongue.w * 1.30 * sqrt(max(0.0, 1.0 - pow(max(0.0, (s - 0.55) / 0.45), 2.2))) * mix(0.85, 1.0, slope(0.0, 0.5, s));
    float3 over = float3(0.0, cos(angle), -sin(angle));
    float groove = 0.012 * (1.0 - g.x * g.x);
    normal = normalize(over * g.y + float3(g.x * 0.7, 0.0, 0.0));
    return p + float3(g.x * wide, 0.0, 0.0) + over * (g.y * 0.018 - groove * step(0.0, g.y));
  }

  // Shut it is a short line. Joy lifts its corners. Its lower half goes down with the jaw.
  static float3 mouthAt(float3 p, constant Uniforms &u) {
    float3 q = p - lipsAt;
    float x = abs(q.x);
    float open = u.mouth.x * max(0.0, 1.0 - pow(x / 0.125, 2.0));
    q.y *= mix(0.34, 1.0, u.mouth.x);
    q.y += (4.0 * u.face.z - 1.1) * x * x;
    q.y -= open * (q.y < 0.0 ? 0.085 : 0.0);
    q.z += 0.012 - 1.2 * x * x;
    return lipsAt + q;
  }

  // One large cushion and three small ones, black and soft.
  static float padShape(float2 p, bool isHind) {
    float2 c = p - (isHind ? float2(0.430, 0.130) : float2(0.230, 0.285));
    float pad = length(c / float2(0.070, 0.054)) - 1.0 - 0.15 * cos(atan2(c.x, -c.y) * 3.0);
    for (int i = -1; i <= 1; i++) {
      float s = float(i);
      float2 toe = isHind ? float2(0.436 + s * 0.062, 0.280 - s * s * 0.024) : float2(0.230 + s * 0.076, 0.412 - s * s * 0.028);
      pad = min(pad, length((p - toe) / float2(0.028, 0.034)) - 1.0);
    }
    return pad;
  }

  static float3 eyeColor(SkinPoint in, float3 toEye, constant Uniforms &u) {
    float side = in.side ? 1.0 : -1.0;
    float3 n = normalize(in.rest - eyeAt * float3(side, 1.0, 1.0));
    float3 look = normalize(float3(u.gaze.x * 0.50 + side * 0.03, u.gaze.y * 0.40 + 0.02, 1.0));
    float angle = acos(clamp(dot(n, look), -1.0, 1.0));
    float3 across = normalize(cross(float3(0, 1, 0), look)), up = cross(look, across);
    float2 q = float2(dot(n, across), dot(n, up));
    float iris = 1.0 - slope(1.10, 1.20, angle);
    float open = u.gaze.z + 0.14;
    float pupil = 1.0 - slope(open - 0.05, open + 0.05, angle);
    // Light falls in from above and gathers in the lower half of the iris.
    float low = slope(0.35, -0.80, q.y);
    float rays = 0.88 + 0.12 * noise(float3(q * 9.0 / max(length(q), 0.05), angle * 3.0));
    float3 brown = mix(float3(0.016, 0.007, 0.004), float3(0.190, 0.074, 0.026), low * low) * rays;
    brown *= 1.0 - 0.90 * slope(0.86, 1.10, angle);
    float3 ball = float3(0.60, 0.53, 0.49);
    float3 color = mix(ball, mix(brown, float3(0.004, 0.003, 0.003), pupil), iris);
    color *= 0.45 + 1.1 * saturate(dot(in.normal, toLamp) * 0.5 + 0.5);
    // The lids shade the upper edge.
    color *= 0.30 + 0.70 * slope(1.25, 0.60, acos(clamp(dot(n, normalize(float3(0.0, -0.22, 1.0))), -1.0, 1.0)));
    // Two clear lights: a large one toward the lamp and a small one across from it. They
    // stay where they are when she looks around.
    float3 r = reflect(-toEye, in.normal);
    float3 v = normalize(in.normal);
    float big = 1.0 - slope(0.150, 0.175, length((float2(v.x, v.y) - float2(-0.30, 0.40)) / float2(1.0, 1.15)));
    float small = 1.0 - slope(0.055, 0.075, length(float2(v.x, v.y) - float2(0.30, -0.32)));
    float fresnel = 0.025 + 0.80 * pow(1.0 - saturate(dot(in.normal, toEye)), 5.0);
    color += min(room(r, 0.20), 2.0) * fresnel * 0.8;
    color = mix(color, float3(3.2, 3.1, 3.0), big * 0.96);
    // When she is sad, water gathers at the lower lid.
    float brim = slope(-0.62, -0.72, v.y) * u.gaze.w;
    return mix(color, float3(1.5, 1.35, 1.2), max(small * 0.60, brim * 0.45));
  }

  static float3 noseColor(SkinPoint in, float3 toEye, float lamp, constant Uniforms &u) {
    float3 p = in.rest, world = turned(partNormal(nosePart, p, 0.004), u.bones, headBone);
    float3 side = float3(abs(p.x - noseAt.x), p.y - noseAt.y, p.z - noseAt.z);
    float hole = (1.0 - slope(0.60, 1.30, length((side.xy - float2(0.053, -0.021)) / float2(0.023, 0.017)))) * step(0.0, side.z);
    float3 sum = float3(0.022, 0.018, 0.017) * (lampColor * saturate(dot(world, toLamp) * 0.6 + 0.4) * 2.2 + ambient(world));
    // A broad, soft light on top, as on a wet button.
    float3 half_ = normalize(toLamp + toEye);
    sum += lampColor * (0.42 * pow(saturate(dot(world, half_)), 42.0) + 0.045 * pow(saturate(dot(world, half_)), 6.0)) * mix(0.5, 1.0, lamp);
    sum += rimColor * 0.10 * pow(1.0 - saturate(dot(world, toEye)), 3.0);
    return sum * (1.0 - 0.92 * hole);
  }

  """
}
