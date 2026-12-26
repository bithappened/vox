// swift-format-ignore-file

// MARK: - Toon Totti's shape and colors
//
// Metal source. Totti as an animated film would draw her: a head as large as her body, big
// round eyes and short legs. The face and its markings are the real Totti's.
//
// Units: she sits on y = 0, faces +z and is about 2.1 tall. Left and right are the
// viewer's.

enum ToonTottiCoat {
  static let source = """
  // The right eye. The left one is its mirror image.
  constant float3 eyeAt = float3(0.285, 1.425, 0.405);
  constant float eyeSize = 0.142;
  constant float3 noseAt = float3(0.0, 1.318, 0.632);
  constant float3 lipsAt = float3(0.0, 1.098, 0.530);

  // Where a place of her face is on the real Totti's face. The cartoon has the same one,
  // drawn larger, so the markings below use the same numbers as ShihTzuCoat.
  static float3 onRealFace(float3 p) { return (p - float3(0.0, 1.425, 0.385)) / 1.45 + float3(0.0, 1.690, 0.338); }

  // ---- Shapes -------------------------------------------------------------

  // Soft folds, as if the coat were combed in broad strokes. `size` is how deep they are.
  static float folds(float3 p, float size) {
    float3 q = p + 0.05 * float3(noise(p * 3.0 + 3.0), 0.0, noise(p * 3.0 + 9.0));
    return size * (noise(q * float3(8.5, 2.6, 8.5) + 21.0) + 0.45 * noise(q * float3(15.0, 5.0, 15.0) + 5.0));
  }

  static float headShape(float3 p) {
    float3 q = mirrored(p);
    float d = egg(q, float3(0.0, 1.475, -0.010), float3(0.560, 0.470, 0.460));
    d = blend(d, egg(q, float3(0.285, 1.150, 0.110), float3(0.345, 0.265, 0.330)), 0.20);
    d = blend(d, egg(q, float3(0.104, 1.185, 0.440), float3(0.180, 0.130, 0.150)), 0.12);
    // The brows, and the moustache: two soft lobes that hang from both sides of the nose.
    d = blend(d, egg(q, float3(0.215, 1.625, 0.265), float3(0.180, 0.080, 0.110)), 0.14);
    d = blend(d, rod(q, float3(0.085, 1.225, 0.520), float3(0.255, 1.060, 0.400), 0.080, 0.062), 0.06);
    d = blend(d, egg(q, float3(0.0, 1.355, 0.510), float3(0.090, 0.062, 0.100)), 0.09);
    // Fluffy where it isn't face: the cheeks and the crown.
    d += folds(p, 0.016 * slope(0.05, 0.25, length(q - eyeAt) - eyeSize) * slope(0.10, 0.30, length(p - noseAt)));
    return -blend(-d, length(q - eyeAt) - eyeSize - 0.004, 0.055);
  }
  static float jawShape(float3 p) { return blend(egg(p, float3(0.0, 1.010, 0.375), float3(0.185, 0.100, 0.170)), egg(p, float3(0.0, 0.955, 0.395), float3(0.140, 0.080, 0.105)), 0.10); }
  static float bodyShape(float3 p) {
    float d = egg(p, float3(0.0, 0.440, -0.10), float3(0.385, 0.420, 0.350));
    d = blend(d, egg(p, float3(0.0, 0.640, 0.04), float3(0.330, 0.300, 0.270)), 0.16);
    d = blend(d, egg(p, float3(0.0, 0.880, 0.0), float3(0.290, 0.260, 0.240)), 0.16);
    // The fluff on her chest.
    d = blend(d, egg(p, float3(0.0, 0.700, 0.200), float3(0.215, 0.190, 0.130)), 0.10);
    return d + folds(p, 0.030);
  }
  // Front leg and hind leg of the right side.
  static float legShape(float3 p) {
    float d = rod(p, float3(0.200, 0.540, 0.08), float3(0.225, 0.150, 0.250), 0.130, 0.108);
    d = blend(d, egg(p, float3(0.230, 0.090, 0.300), float3(0.140, 0.090, 0.160)), 0.07);
    for (int i = -1; i <= 1; i++) {
      float s = float(i);
      d = blend(d, length(p - float3(0.230 + s * 0.078, 0.064, 0.420 - s * s * 0.026)) - 0.058, 0.030);
    }
    return d;
  }
  static float hindShape(float3 p) {
    float d = egg(p, float3(0.320, 0.250, -0.110), float3(0.200, 0.230, 0.260));
    d = blend(d, egg(p, float3(0.430, 0.082, 0.120), float3(0.115, 0.082, 0.190)), 0.10);
    for (int i = -1; i <= 1; i++) {
      float s = float(i);
      d = blend(d, length(p - float3(0.436 + s * 0.064, 0.058, 0.278 - s * s * 0.022)) - 0.050, 0.026);
    }
    return d;
  }
  // An ear hangs down and outward. It shows its face to the front as much as to the side.
  constant float3 earFace = float3(0.643, 0.0, 0.766), earSide = float3(0.766, 0.0, -0.643);
  static float earShape(float3 p) {
    float3 q = p - float3(0.620 + 0.26 * (1.42 - p.y), 1.420, -0.030);
    return egg(float3(dot(q, earFace), q.y, dot(q, earSide)), float3(0.0), float3(0.075, 0.290, 0.180));
  }
  static float noseShape(float3 p) {
    // Broad and flat on top, narrower toward the lip, with round wings.
    float3 q = (p - noseAt) / 1.28;
    q.x /= 1.0 + 0.24 * clamp(q.y / 0.06, -1.0, 1.0);
    float d = egg(q, float3(0.0), float3(0.084, 0.060, 0.056));
    float3 side = float3(abs(q.x), q.yz);
    d = blend(d, egg(side, float3(0.052, -0.012, 0.008), float3(0.036, 0.036, 0.036)), 0.03);
    float hole = egg(side, float3(0.041, -0.016, 0.052), float3(0.018, 0.014, 0.030));
    return -blend(-d, hole, 0.012) * 1.28;
  }

  // Where the tail darkens the desk.
  constant float2 tailRest = float2(-0.62, -0.36);

  // The tail stands up beside her, like a plume: its middle line, from root to tip.
  static float3 tailLine(float s) {
    float3 a = float3(-0.14, 0.22, -0.40), b = float3(-0.70, 0.12, -0.56), c = float3(-0.76, 0.66, -0.30);
    return mix(mix(a, b, s), mix(b, c, s), s);
  }

  // Her lips: a short line that goes up in the middle and down at the corners.
  static float lipsShape(float3 p) {
    p.y += 1.1 * p.x * p.x;
    return egg(p, lipsAt, float3(0.135, 0.022, 0.120));
  }

  static float3 partCenter(int part) {
    switch (part) {
      case bodyPart: return float3(0.0, 0.52, -0.06);
      case headPart: return float3(0.0, 1.40, 0.08);
      case jawPart: return float3(0.0, 1.010, 0.375);
      case earPart: return float3(0.620, 1.420, -0.030);
      case legPart: return float3(0.214, 0.32, 0.180);
      case hindPart: return float3(0.340, 0.23, -0.08);
      case footPart: return float3(0.230, 0.088, 0.300);
      case hindFootPart: return float3(0.430, 0.082, 0.120);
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
      case mouthPart: return egg(p, lipsAt, float3(0.125, 0.030, 0.085));
      default: return length(p - eyeAt) - eyeSize;
    }
  }
  static float wholeShape(float3 p) {
    float3 q = mirrored(p);
    float d = min(min(headShape(p), jawShape(p)), bodyShape(p));
    return min(d, min(min(earShape(q), legShape(q)), hindShape(q)));
  }

  // ---- Colors -------------------------------------------------------------

  // The real Totti's colors, a little clearer.
  constant float3 cream = float3(0.88, 0.80, 0.68), white = float3(0.93, 0.89, 0.82),
                  sand = float3(0.69, 0.53, 0.35), blond = float3(0.56, 0.390, 0.225),
                  gold = float3(0.62, 0.360, 0.150), silver = float3(0.62, 0.595, 0.55),
                  umber = float3(0.120, 0.080, 0.052), soot = float3(0.038, 0.028, 0.022),
                  ash = float3(0.125, 0.100, 0.080);

  // `lock` is the same for all hairs of a lock, `dice` differs from hair to hair.
  static Coat coat(int part, float3 p, float lock, thread Dice &dice) {
    float3 q = mirrored(p);
    float3 w = p + 0.030 * float3(noise(p * 5.0), noise(p * 5.0 + 7.0), noise(p * 5.0 + 15.0));
    float3 m = mirrored(w);
    float chance = dice.roll(), tint = dice.roll(), name = lock;
    // Without locks, the shade changes softly from place to place.
    lock = 0.5 + 0.5 * noise(p * 4.0 + 40.0) + 0.10 * dice.spread();
    float3 root, tip;
    if (part == headPart || part == jawPart || part == lidPart || part == underPart) {
      float3 r = onRealFace(w);
      r.x = abs(r.x);
      float3 color = mix(cream, sand, 0.20 + 0.25 * lock);
      // Sand at the sides of the crown, and the blaze up its middle.
      float side = slope(0.10, 0.30, r.x) * slope(1.70, 1.90, r.y);
      color = mix(color, sand, side * (0.55 + 0.35 * lock));
      float rise = saturate((r.y - 1.77) / 0.26);
      float width = mix(0.022, 0.150, rise * rise * 0.6 + rise * 0.4);
      color = mix(color, white, (1.0 - slope(width * 0.65, width * 1.4, r.x)) * slope(1.74, 1.80, r.y));
      // The mask: dark between the eyes and over their inner corners.
      float mask = 1.25 * spot(r, float3(0.092, 1.800, 0.36), float3(0.070, 0.080, 0.30));
      mask += 0.55 * spot(r, float3(0.200, 1.806, 0.32), float3(0.085, 0.032, 0.30));
      mask += 1.35 * spot(r, float3(0.030, 1.728, 0.44), float3(0.095, 0.040, 0.30));
      mask += 0.95 * spot(r, float3(0.115, 1.650, 0.42), float3(0.045, 0.060, 0.30));
      mask *= 1.0 - 0.85 * (1.0 - slope(0.015, 0.050, r.x)) * slope(1.78, 1.82, r.y);
      color = mix(color, umber, slope(0.08, 0.95, mask) * 0.94);
      color = mix(color, soot, saturate(mask - 0.80) * 0.9);
      // Silver over charcoal around the mouth. Which of both a hair gets is chance.
      float muzzle = 1.2 * spot(r, float3(0.130, 1.530, 0.42), float3(0.135, 0.100, 0.30));
      color = mix(color, mix(silver, ash, 0.15 + 0.75 * step(chance, 0.58)), saturate(1.35 * muzzle) * 0.94);
      // The jowls.
      float jowl = 1.70 * spot(r, float3(0.245, 1.420, 0.22), float3(0.125, 0.100, 0.30));
      color = mix(color, mix(ash * 0.85, silver * 0.8, 0.12 * lock + 0.45 * step(0.84, chance)), saturate(jowl) * 0.92);
      // The chin is white, and so is the little tuft above the nose.
      color = mix(color, white, (1.0 - slope(0.11, 0.20, m.x)) * (1.0 - slope(1.035, 1.085, w.y)) * 0.95);
      float tuft = spot(q, float3(0.0, 1.400, 0.57), float3(0.085, 0.024, 0.14));
      color = mix(color, white, saturate(1.5 * tuft));
      // Dark skin at the rim of the eye and of the nose, and the line from the nose to the lips.
      float rim = 1.0 - slope(0.004, 0.034, length(q - eyeAt) - eyeSize);
      rim = max(rim, 1.0 - slope(0.004, 0.022, noseShape(p)));
      rim = max(rim, (1.0 - slope(0.006, 0.020, q.x)) * slope(1.08, 1.11, p.y) * slope(1.31, 1.28, p.y) * step(0.4, p.z));
      if (part < lidPart) color = mix(color, soot, rim * 0.92);
      if (part >= lidPart) {
        // Only the lower part of a lid shows while her eyes are open, and it is dark. Shut,
        // the lid gets lighter toward the coat above it.
        float up = abs(p.y - eyeAt.y) / eyeSize;
        color = mix(mix(color, sand, 0.5), umber * 1.1, mix(0.26, 0.93, slope(0.88, 0.42, up)));
        color = mix(color, soot * 0.5, slope(0.20, 0.08, up) * slope(-0.01, 0.01, p.z - eyeAt.z));
      }
      root = color * (part >= lidPart ? 0.95 : 0.78);
      tip = color * (part >= lidPart ? 1.0 : 1.05);
      // Where the coat falls over the ears it turns into their blond.
      float temple = slope(0.42, 0.52, q.x) * slope(1.38, 1.55, q.y) * slope(1.90, 1.76, q.y);
      tip = mix(tip, mix(blond, sand, 0.3 + 0.5 * name), 0.85 * temple);
    } else if (part == earPart) {
      // Blond on top, with dark strands that come out toward the lower end.
      float low = 1.0 - slope(1.22, 1.58, p.y), strand = fract(name * 7.3);
      float3 color = mix(blond, sand, 0.30 + 0.60 * name);
      color = mix(color, ash, slope(0.50, 0.62, strand) * 0.75 * low);
      root = mix(color, sand, 0.50 * (1.0 - low));
      tip = mix(color, ash * 0.9, 0.55 + 0.38 * slope(0.30, 0.45, fract(name * 3.7)));
    } else if (part == tailPart) {
      root = mix(cream, sand, 0.35);
      tip = white * 1.03;
    } else {
      // White, gold from the shoulders back, apricot at the paws.
      float back = slope(-0.02, -0.26, w.z - 0.10 * slope(0.26, 0.38, m.x)) * slope(0.36, 0.56, w.y);
      if (part == legPart || part == hindPart) back *= 0.25;
      float3 color = mix(white, gold, back * (0.75 + 0.25 * lock));
      float paw = (1.0 - slope(0.03, 0.17, p.y)) * (part == bodyPart ? 0.0 : 1.0);
      color = mix(color, float3(0.86, 0.66, 0.45), paw * 0.42);
      root = color * float3(0.92, 0.87, 0.80);
      tip = color * 1.03;
    }
    float shift = 0.95 + 0.10 * tint;
    return { root * shift, tip * shift };
  }

  """
}
