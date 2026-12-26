// swift-format-ignore-file

// MARK: - Totti's groom
//
// Metal source, after ShihTzuCoat. Where her hair grows, which way it is combed, and how
// long and curly it is. FurGrowth.swift grows it from this.

enum ShihTzuGroom {
  static let source = """
  static float weightOf(int part, float3 p, float along) {
    switch (part) {
      case earPart: return slope(1.86, 1.40, p.y);
      case legPart: return slope(0.82, 0.22, p.y);
      case hindPart: return slope(0.12, 0.55, p.y);
      case tailPart: return slope(0.0, 0.9, along);
      default: return 0.0;
    }
  }

  // Her front legs bend all along, under a long coat.
  constant bool hasShoulders = false;
  constant float wristHeight = 0.0;

  // ---- Roots --------------------------------------------------------------

  static float3 partStretch(int part) {
    switch (part) {
      case bodyPart: return float3(0.42, 0.52, 0.42);
      case earPart: return float3(0.17, 0.24, 0.17);
      case legPart: return float3(0.16, 0.42, 0.20);
      case hindPart: return float3(0.20, 0.24, 0.32);
      case footPart: return float3(0.13, 0.08, 0.17);
      case hindFootPart: return float3(0.11, 0.08, 0.20);
      case jawPart: return float3(0.16, 0.09, 0.14);
      case mouthPart: return float3(0.10, 0.04, 0.10);
      default: return float3(1.0);
    }
  }
  // How many hairs grow at a place, compared to others. Nobody sees her back.
  static float density(int part, float3 p, float3 n, bool isLong) {
    float seen = mix(0.12, 1.0, slope(-0.70, -0.25, n.z));
    float3 q = mirrored(p);
    switch (part) {
      case headPart: {
        float eye = length(q - eyeAt) - eyeSize;
        if (eye < 0.013 || noseShape(p) < 0.007 || egg(p, noseAt, float3(0.094, 0.068, 0.066)) < 0.0) return 0.0;
        if (isLong) {
          // The moustache: from both sides of the nose, along the upper lip.
          float pad = spot(q, float3(0.075, 1.520, 0.47), float3(0.050, 0.045, 0.08));
          pad += 0.55 * spot(q, float3(0.160, 1.530, 0.40), float3(0.070, 0.050, 0.10));
          return pad < 0.12 ? 0.0 : pad * step(0.0, n.z);
        }
        float lips = saturate(-lipsShape(p) * 90.0 + 0.55);
        float face = slope(0.10, 0.60, n.z);
        return seen * (1.0 + 1.3 * face) * (1.0 - lips) * (1.0 + 1.2 * slope(0.10, 0.0, eye));
      }
      case bodyPart: return headShape(p) < -0.03 || legShape(q) < -0.04 || hindShape(q) < -0.04 ? 0.0 : seen;
      case legPart: return bodyShape(p) < -0.05 || p.y < 0.17 ? 0.0 : seen;
      case footPart: return p.y > 0.21 || n.y < -0.75 ? 0.0 : seen;
      case hindPart: return bodyShape(p) < -0.05 || p.y < 0.13 ? 0.0 : seen;
      case hindFootPart: return p.y > 0.17 || n.y < -0.75 || bodyShape(p) < -0.05 ? 0.0 : seen;
      case earPart: return mix(0.22, 1.0, slope(-0.3, 0.4, dot(n, earFace))) * mix(0.7, 1.0, slope(1.5, 1.75, p.y)) * mix(0.15, 1.0, slope(1.86, 1.77, p.y));
      case jawPart: return n.y > 0.55 ? 0.0 : seen;
      default: return 1.0;
    }
  }

  // ---- Combing ------------------------------------------------------------

  // The direction in which the coat lies, along the skin. For the right side.
  static float3 combed(int part, float3 p, float3 n) {
    float3 q = mirrored(p), f;
    switch (part) {
      case headPart: case lidPart: case underPart: {
        // Everything parts from the point between her eyes.
        f = normalize(q - float3(0.0, 1.690, 0.44)) + float3(0.0, 0.0, -0.15);
        f += float3(0.10, -1.05, 0.0) * slope(1.74, 1.50, q.y);
        f += float3(2.6 * q.x, -0.10, -0.55) * slope(1.86, 2.04, q.y);
        f += float3(0.3, -1.6, 0.0) * slope(0.27, 0.36, q.x) * slope(1.66, 1.78, q.y);
        float pad = saturate(1.4 * spot(q, float3(0.090, 1.525, 0.45), float3(0.085, 0.070, 0.12)));
        f = mix(f, float3(6.5 * q.x, -1.0, 0.15), pad);
        float tuft = saturate(1.6 * spot(q, float3(0.0, 1.668, 0.47), float3(0.060, 0.024, 0.10)));
        f = mix(f, float3(7.0 * q.x, 1.0, 0.45), tuft);
        float3 away = q - eyeAt;
        float rim = length(away) - eyeSize;
        f = mix(f, normalize(away) + 0.4 * f, slope(0.075, 0.012, rim) * 0.8);
        break;
      }
      case jawPart: f = float3(1.4 * q.x, -1.0, 0.10); break;
      case earPart: return normalize(float3(0.16, -1.0, 0.04) + earSide * 1.1 * (dot(q - partCenter(earPart), earSide) - 0.20 * (1.66 - q.y) * earSide.x));
      case legPart: case hindPart: {
        float paw = slope(0.20, 0.08, p.y);
        f = mix(float3(0.0, -1.0, 0.10), float3(0.25 * (p.x - 0.29), -0.45, 1.0), paw);
        break;
      }
      default: f = float3(0.30 * q.x, -1.0, 0.10);
    }
    if (p.x < 0.0) f.x = -f.x;
    if (part != earPart) {
      float3 whirl = float3(noise(p * 4.5 + 31.0), noise(p * 4.5 + 47.0), noise(p * 4.5 + 63.0));
      f = normalize(f) + whirl * (part == headPart || part == jawPart ? 0.22 : 0.60);
    }
    return onSkin(f, n);
  }

  static Style styled(int part, float3 p, float3 n, float along, bool isLong) {
    float3 q = mirrored(p);
    Style s = { 0.10, 0.55, 0.20, 0.008, 1.0, 0.45, 0.050, 0.0042, 0.35 };
    if (part == headPart || part == jawPart) {
      float eye = length(q - eyeAt) - eyeSize;
      float crown = slope(1.80, 2.00, q.y);
      float jowl = slope(1.56, 1.40, q.y);
      s.length = 0.090 + 0.035 * crown + 0.045 * jowl;
      s.lift = 0.55 + 0.20 * crown + 0.10 * jowl;
      s.weight = 0.15 + 0.35 * jowl;
      // Short where her face is: around the eyes, the nose and the bridge.
      float face = min(slope(0.005, 0.13, eye), slope(0.005, 0.13, noseShape(p)));
      s.length *= mix(0.30, 1.0, face);
      s.width *= mix(0.72, 1.0, face);
      s.lock = mix(0.25, 0.50, face);
      s.lockSize = mix(0.030, 0.055, face);
      float temple = slope(0.27, 0.35, q.x) * slope(1.66, 1.78, q.y) * slope(2.02, 1.90, q.y);
      s.length += 0.19 * temple;
      s.weight += 0.30 * temple;
      s.lift += 0.10 * temple;
      if (part == jawPart) { s.length = 0.115; s.weight = 0.5; s.lift = 0.45; }
      if (isLong) s = { mix(0.080, 0.175, slope(0.04, 0.12, q.x)), 0.60, 0.95, 0.010, 0.7, 0.22, 0.030, 0.0038, 0.55 };
    } else if (part == lidPart || part == underPart) {
      // Lashes at the rim.
      float rim = slope(0.26, 0.10, abs(p.y - eyeAt.y) / eyeSize) * slope(-0.01, 0.01, p.z - eyeAt.z);
      s = { mix(0.022, part == lidPart ? 0.044 : 0.026, rim), mix(0.35, 0.95, rim), 0.0, 0.0, 0.0, 0.2, 0.02, mix(0.0032, 0.0034, rim), 0.0 };
    } else if (part == earPart) {
      // Cut straight, a little below the jaw.
      float cut = 1.175 + 0.030 * noise(float3(q.z * 9.0, 0.0, 3.0)) - 0.10 * q.z;
      s = { max(0.12, (q.y - cut) * 1.05), 0.04, 0.30, 0.020, 1.3, 0.42, 0.045, 0.0044, 0.85 };
    } else if (part == tailPart) {
      s = { mix(0.24, 0.46, along), 0.70, 0.36, 0.026, 1.1, 0.60, 0.085, 0.0050, 0.8 };
    } else {
      s = { 0.158, 0.62, 0.30, 0.022, 1.0, 0.36, 0.105, 0.0038, 0.45 };
      if (part == legPart || part == hindPart) {
        float paw = slope(0.22, 0.08, p.y);
        s.length = mix(0.112, 0.056, paw);
        s.curl = mix(0.021, 0.004, paw);
        s.lift = mix(0.70, 0.50, paw);
        s.lockSize = mix(0.065, 0.040, paw);
      }
    }
    return s;
  }

  // ---- Character of the coat ----------------------------------------------

  // Hairs of a lock differ this much in their direction.
  constant float looseness = 0.22;
  // Hairs that stand out from the coat, compared to a real one.
  constant float strays = 1.0;
  // Whether the hair at the side of the head falls over the ears or ends below them.
  constant bool coversEars = true;
  // How much darker a hair is at its sides than in its middle, and how much it shines.
  constant float hairRelief = 0.20, hairShine = 1.0;
  // How far around her the light reaches. Skin and hair scatter it.
  constant float wrap = 0.30;

  // Cut by hand: no two hairs are equally long.
  static float ownLength(int part, float roll) { return part == earPart ? 0.88 + 0.15 * roll : 0.72 + 0.42 * roll; }
  static float bulgeOf(int part) { return part == earPart ? 1.10 : part == tailPart ? 0.75 : part == headPart ? 0.30 : 0.42; }
  static bool isFace(float3 p) { return p.y > 1.60 && p.y < 1.90; }
  static Coat moustache(float lock, thread Dice &dice) {
    float3 whisker = dice.roll() < 0.50 ? white : dice.roll() < 0.7 ? silver : ash;
    return { whisker * 0.9, whisker };
  }

  """
}
