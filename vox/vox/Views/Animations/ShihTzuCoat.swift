// swift-format-ignore-file

// MARK: - Totti's shape and colors
//
// Metal source. Says where her body is before any hair grows on it, and which color the
// coat has at each place. ShihTzuGroom.swift says how the hair grows on it.
//
// Units: she sits on y = 0, faces +z and is about 2.2 tall. Left and right are the
// viewer's.

enum ShihTzuCoat {
  static let source = """
  // The right eye. The left one is its mirror image.
  constant float3 eyeAt = float3(0.203, 1.690, 0.338);
  constant float eyeSize = 0.088;
  constant float3 noseAt = float3(0.0, 1.610, 0.515);
  constant float3 lipsAt = float3(0.0, 1.432, 0.405);

  // ---- Shapes -------------------------------------------------------------

  static float headShape(float3 p) {
    float3 q = mirrored(p);
    float d = egg(q, float3(0.0, 1.725, 0.03), float3(0.378, 0.325, 0.325));
    d = blend(d, egg(q, float3(0.212, 1.450, 0.125), float3(0.232, 0.225, 0.230)), 0.14);
    d = blend(d, egg(q, float3(0.072, 1.515, 0.370), float3(0.120, 0.095, 0.110)), 0.10);
    d = blend(d, egg(q, float3(0.165, 1.810, 0.250), float3(0.135, 0.062, 0.085)), 0.09);
    d = blend(d, egg(q, float3(0.0, 1.640, 0.420), float3(0.062, 0.045, 0.070)), 0.07);
    return -blend(-d, length(q - eyeAt) - eyeSize - 0.010, 0.035);
  }
  static float jawShape(float3 p) { return egg(p, float3(0.0, 1.335, 0.280), float3(0.175, 0.100, 0.150)); }
  static float bodyShape(float3 p) {
    float d = egg(p, float3(0.0, 0.76, -0.06), float3(0.425, 0.470, 0.370));
    d = blend(d, egg(p, float3(0.0, 0.90, 0.06), float3(0.365, 0.330, 0.290)), 0.15);
    d = blend(d, egg(p, float3(0.0, 0.40, -0.28), float3(0.450, 0.390, 0.400)), 0.18);
    return blend(d, egg(p, float3(0.0, 1.18, 0.0), float3(0.300, 0.300, 0.260)), 0.15);
  }
  // Front leg and hind leg of the right side.
  static float legShape(float3 p) {
    float d = rod(p, float3(0.235, 0.80, 0.06), float3(0.285, 0.15, 0.275), 0.150, 0.092);
    d = blend(d, egg(p, float3(0.292, 0.078, 0.330), float3(0.118, 0.078, 0.140)), 0.06);
    for (int i = 0; i < 4; i++) {
      float s = float(i) - 1.5;
      d = blend(d, length(p - float3(0.292 + s * 0.056, 0.052, 0.440 - s * s * 0.016)) - 0.044, 0.022);
    }
    return d;
  }
  static float hindShape(float3 p) {
    float d = egg(p, float3(0.350, 0.300, -0.120), float3(0.200, 0.270, 0.290));
    d = blend(d, egg(p, float3(0.470, 0.072, 0.110), float3(0.100, 0.072, 0.190)), 0.10);
    for (int i = 0; i < 4; i++) {
      float s = float(i) - 1.5;
      d = blend(d, length(p - float3(0.480 + s * 0.048, 0.048, 0.268 - s * s * 0.014)) - 0.040, 0.020);
    }
    return d;
  }
  // An ear hangs down and outward. It shows its face to the front as much as to the side.
  constant float3 earFace = float3(0.643, 0.0, 0.766), earSide = float3(0.766, 0.0, -0.643);
  static float earShape(float3 p) {
    float3 q = p - float3(0.420 + 0.20 * (1.66 - p.y), 1.660, 0.000);
    return egg(float3(dot(q, earFace), q.y, dot(q, earSide)), float3(0.0), float3(0.045, 0.215, 0.180));
  }
  static float noseShape(float3 p) {
    float3 q = p - noseAt;
    // Broad and flat on top, narrower toward the lip.
    q.x /= 1.0 + 0.22 * clamp(q.y / 0.06, -1.0, 1.0);
    float d = egg(q, float3(0.0), float3(0.084, 0.060, 0.056));
    float3 side = float3(abs(q.x), q.yz);
    d = blend(d, egg(side, float3(0.052, -0.012, 0.008), float3(0.036, 0.036, 0.036)), 0.03);
    float hole = egg(side, float3(0.041, -0.014, 0.052), float3(0.019, 0.016, 0.034));
    hole = min(hole, rod(side, float3(0.046, -0.020, 0.044), float3(0.078, -0.012, 0.022), 0.008, 0.003));
    d = -blend(-d, hole, 0.012);
    return -blend(-d, rod(q, float3(0.0, -0.066, 0.040), float3(0.0, -0.012, 0.062), 0.006, 0.003), 0.010);
  }

  // Where the tail darkens the desk.
  constant float2 tailRest = float2(-0.72, -0.24);

  // The tail lies around her right hip: its middle line, from root to tip.
  static float3 tailLine(float s) {
    float3 a = float3(-0.16, 0.20, -0.52), b = float3(-0.62, 0.10, -0.62), c = float3(-0.78, 0.33, -0.06);
    return mix(mix(a, b, s), mix(b, c, s), s);
  }

  // Her lips: a line that goes up in the middle and down at the corners.
  static float lipsShape(float3 p) {
    p.y += 1.3 * p.x * p.x;
    return egg(p, lipsAt, float3(0.125, 0.020, 0.100));
  }

  static float3 partCenter(int part) {
    switch (part) {
      case bodyPart: return float3(0.0, 0.64, -0.14);
      case headPart: return float3(0.0, 1.66, 0.08);
      case jawPart: return float3(0.0, 1.335, 0.280);
      case earPart: return float3(0.420, 1.660, 0.000);
      case legPart: return float3(0.268, 0.36, 0.215);
      case hindPart: return float3(0.385, 0.26, -0.08);
      case footPart: return float3(0.292, 0.080, 0.310);
      case hindFootPart: return float3(0.465, 0.074, 0.100);
      case nosePart: return noseAt - float3(0.0, 0.0, 0.01);
      case mouthPart: return lipsAt;
      default: return eyeAt;
    }
  }
  static float partShape(int part, float3 p) {
    switch (part) {
      case bodyPart: return bodyShape(p);
      case headPart: return headShape(p);
      case jawPart: return jawShape(p);
      case earPart: return earShape(p);
      case legPart: case footPart: return legShape(p);
      case hindPart: case hindFootPart: return hindShape(p);
      case nosePart: return noseShape(p);
      case mouthPart: return lipsShape(p);
      default: return length(p - eyeAt) - eyeSize;
    }
  }
  static float wholeShape(float3 p) {
    float3 q = mirrored(p);
    float d = min(min(headShape(p), jawShape(p)), bodyShape(p));
    return min(d, min(min(earShape(q), legShape(q)), hindShape(q)));
  }

  // ---- Colors -------------------------------------------------------------

  // Measured in the photos, then turned to linear light.
  constant float3 cream = float3(0.86, 0.80, 0.70), white = float3(0.90, 0.865, 0.79),
                  sand = float3(0.66, 0.53, 0.37), blond = float3(0.52, 0.385, 0.240),
                  gold = float3(0.52, 0.315, 0.150), silver = float3(0.62, 0.60, 0.555),
                  umber = float3(0.150, 0.108, 0.072), soot = float3(0.040, 0.031, 0.025),
                  ash = float3(0.135, 0.112, 0.090);

  // `lock` is the same for all hairs of a lock, `dice` differs from hair to hair.
  static Coat coat(int part, float3 p, float lock, thread Dice &dice) {
    float3 q = mirrored(p);
    float3 w = p + 0.022 * float3(noise(p * 9.0), noise(p * 9.0 + 7.0), noise(p * 9.0 + 15.0));
    float3 m = mirrored(w);
    float chance = dice.roll(), tint = dice.roll();
    float3 root, tip;
    if (part == headPart || part == jawPart || part == lidPart || part == underPart) {
      float3 color = mix(cream, sand, 0.30 + 0.25 * lock);
      // Darker hairs among the light ones, as streaks along the way the coat lies.
      color = mix(color, umber * 1.6, 0.55 * step(0.80, chance) * slope(0.10, 0.22, m.x));
      // The crown is sand at the sides, and the blaze runs up its middle.
      float side = slope(0.10, 0.30, m.x) * slope(1.70, 1.90, w.y);
      color = mix(color, sand, side * (0.55 + 0.45 * lock));
      float rise = saturate((w.y - 1.77) / 0.26);
      float width = mix(0.022, 0.150, rise * rise * 0.6 + rise * 0.4);
      color = mix(color, white, (1.0 - slope(width * 0.65, width * 1.5, m.x)) * slope(1.74, 1.80, w.y));
      // The mask: dark between the eyes and over their inner corners.
      float mask = 1.15 * spot(m, float3(0.105, 1.795, 0.36), float3(0.085, 0.070, 0.30));
      mask += 0.62 * spot(m, float3(0.215, 1.825, 0.32), float3(0.090, 0.045, 0.30));
      mask += 1.35 * spot(m, float3(0.030, 1.722, 0.44), float3(0.095, 0.042, 0.30));
      mask += 0.95 * spot(m, float3(0.115, 1.650, 0.42), float3(0.045, 0.060, 0.30));
      mask *= 1.0 - 0.85 * (1.0 - slope(0.015, 0.050, m.x)) * slope(1.78, 1.82, w.y);
      color = mix(color, umber, saturate(mask) * 0.93);
      color = mix(color, soot, saturate(mask - 0.65) * 1.2);
      // Silver over charcoal around the mouth. Which of both a hair gets is chance.
      float muzzle = 1.2 * spot(m, float3(0.130, 1.530, 0.42), float3(0.135, 0.105, 0.30));
      float dark = step(chance, 0.56);
      color = mix(color, mix(silver * 1.10, ash, dark), saturate(1.25 * muzzle) * 0.94);
      // The jowls.
      float jowl = 1.60 * spot(m, float3(0.255, 1.370, 0.22), float3(0.105, 0.105, 0.30));
      jowl += 0.55 * spot(m, float3(0.175, 1.480, 0.36), float3(0.050, 0.070, 0.20));
      color = mix(color, mix(ash * 0.72, silver * 0.8, step(0.82, chance)), saturate(jowl) * 0.92);
      // The chin is white, and so is the little tuft above the nose.
      color = mix(color, cream, (1.0 - slope(0.08, 0.17, m.x)) * (1.0 - slope(1.36, 1.42, w.y)) * 0.95);
      float tuft = spot(q, float3(0.0, 1.668, 0.47), float3(0.055, 0.016, 0.10));
      color = mix(color, white * 1.05, saturate(1.5 * tuft));
      // Dark skin at the rim of the eye, and dark lips.
      float rim = 1.0 - slope(0.012, 0.040, length(q - eyeAt) - eyeSize);
      color = mix(color, soot, rim * 0.9);
      float lips = spot(p, lipsAt + float3(0.0, -1.3 * p.x * p.x, 0.05), float3(0.100, 0.030, 0.10));
      color = mix(color, soot, saturate(1.4 * lips));
      if (part >= lidPart) color = mix(mix(ash, umber, 0.5) * 1.15, soot * 0.5, slope(0.22, 0.08, abs(p.y - eyeAt.y) / eyeSize) * slope(-0.01, 0.01, p.z - eyeAt.z));
      root = color * 0.82;
      tip = color * 1.06;
      // Where the coat falls over the ears it turns into their blond.
      float temple = slope(0.28, 0.36, q.x) * slope(1.66, 1.78, q.y) * slope(2.02, 1.90, q.y);
      tip = mix(tip, mix(blond, sand, 0.3 + 0.5 * lock), 0.85 * temple);
    } else if (part == earPart) {
      // Blond on top, with dark locks that come out toward the lower end.
      float low = 1.0 - slope(1.52, 1.78, p.y);
      float3 color = mix(blond, sand, 0.35 + 0.65 * lock);
      float inner = step(0.55, fract(lock * 7.3)) * (0.25 + 0.75 * low);
      color = mix(color, ash, inner * 0.80);
      root = mix(color, sand, 0.60 * (1.0 - low));
      tip = mix(color, ash * 0.9, 0.42 + 0.46 * step(0.36, fract(lock * 3.7)));
    } else if (part == tailPart) {
      root = mix(cream, sand, 0.45 * step(chance, 0.4));
      tip = white;
    } else {
      // White in front, gold from the shoulders back, apricot at the paws.
      float back = slope(-0.02, -0.26, w.z - 0.10 * slope(0.30, 0.42, m.x));
      back *= slope(0.42, 0.62, w.y);
      if (part == legPart || part == hindPart) back *= 0.25;
      float3 color = mix(white, gold, back * (0.75 + 0.25 * lock));
      float paw = (1.0 - slope(0.03, 0.17, p.y)) * (part == bodyPart ? 0.0 : 1.0);
      color = mix(color, float3(0.80, 0.62, 0.43), paw * 0.50);
      root = color * float3(0.96, 0.92, 0.86);
      tip = color;
    }
    float shift = (0.86 + 0.20 * tint) * (0.93 + 0.12 * lock);
    return { root * shift, tip * shift };
  }

  """
}
