// swift-format-ignore-file

// MARK: - Toon Totti's groom
//
// Metal source, after ToonTottiCoat. An animated film doesn't show every hair. Here the
// fluff is part of her shape, and what grows on it is a short, even pile like on a plush
// toy. Only her ears, her tail and her moustache have long hair. Hairs are not drawn
// together into pointed locks: on a coat this simple those look like feathers.

enum ToonTottiGroom {
  static let source = """
  // Her front legs swing from the shoulder and bend at the wrist.
  constant bool hasShoulders = true;
  constant float wristHeight = 0.27;

  static float weightOf(int part, float3 p, float along) {
    switch (part) {
      case earPart: return slope(1.68, 1.15, p.y);
      case legPart: return p.y >= wristHeight ? slope(0.60, 0.50, p.y) : slope(wristHeight, 0.13, p.y);
      case hindPart: return slope(0.12, 0.50, p.y);
      case tailPart: return slope(0.0, 0.7, along);
      default: return 0.0;
    }
  }

  // ---- Roots --------------------------------------------------------------

  static float3 partStretch(int part) {
    switch (part) {
      case bodyPart: return float3(0.40, 0.50, 0.38);
      case headPart: return float3(0.60, 0.50, 0.54);
      case earPart: return float3(0.22, 0.32, 0.22);
      case legPart: return float3(0.14, 0.32, 0.18);
      case hindPart: return float3(0.20, 0.23, 0.28);
      case footPart: return float3(0.14, 0.09, 0.17);
      case hindFootPart: return float3(0.12, 0.08, 0.20);
      case jawPart: return float3(0.18, 0.095, 0.165);
      case mouthPart: return float3(0.120, 0.030, 0.080);
      default: return float3(1.0);
    }
  }

  // How many hairs grow at a place, compared to others. Nobody sees her back.
  static float density(int part, float3 p, float3 n, bool isLong) {
    float seen = mix(0.10, 1.0, slope(-0.70, -0.25, n.z));
    float3 q = mirrored(p);
    switch (part) {
      case headPart: {
        float eye = length(q - eyeAt) - eyeSize;
        if (eye < 0.003 || noseShape(p) < 0.003 || earShape(q) < 0.035) return 0.0;
        if (isLong) {
          // The moustache: from both sides of the nose, along the upper lip.
          float pad = spot(q, float3(0.110, 1.215, 0.58), float3(0.075, 0.060, 0.12));
          pad += 0.60 * spot(q, float3(0.230, 1.200, 0.48), float3(0.090, 0.060, 0.14));
          return pad < 0.12 ? 0.0 : pad * step(0.0, n.z);
        }
        float lips = saturate(-lipsShape(p) * 90.0 + 0.6);
        return seen * (1.0 + 0.8 * slope(0.10, 0.60, n.z)) * (1.0 - lips) * (1.0 + 2.2 * slope(0.12, 0.0, eye));
      }
      case bodyPart: return headShape(p) < -0.04 || legShape(q) < -0.04 || hindShape(q) < -0.04 ? 0.0 : seen;
      case legPart: return bodyShape(p) < -0.12 || p.y < 0.17 ? 0.0 : seen;
      case footPart: return p.y > 0.21 || n.y < -0.75 ? 0.0 : seen;
      case hindPart: return bodyShape(p) < -0.05 || p.y < 0.13 ? 0.0 : seen;
      case hindFootPart: return p.y > 0.17 || n.y < -0.75 || bodyShape(p) < -0.05 ? 0.0 : seen;
      case earPart: return headShape(p) < 0.075 ? 0.0 : mix(0.22, 1.0, slope(-0.3, 0.4, dot(n, earFace))) * mix(0.7, 1.0, slope(1.18, 1.50, p.y));
      case jawPart: return n.y > 0.95 || lipsShape(p) < 0.0 ? 0.0 : seen;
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
        f = normalize(q - float3(0.0, 1.425, 0.53)) + float3(0.0, 0.0, -0.15);
        f += float3(0.15, -1.10, 0.0) * slope(1.48, 1.16, q.y);
        f += float3(2.0 * q.x, -0.10, -0.55) * slope(1.66, 1.90, q.y);
        f += float3(0.3, -1.6, 0.0) * slope(0.39, 0.52, q.x) * slope(1.38, 1.55, q.y);
        float pad = saturate(1.4 * spot(q, float3(0.130, 1.190, 0.56), float3(0.125, 0.095, 0.17)));
        f = mix(f, float3(4.5 * q.x, -1.0, 0.15), pad);
        float tuft = saturate(1.6 * spot(q, float3(0.0, 1.400, 0.57), float3(0.090, 0.036, 0.14)));
        f = mix(f, float3(5.0 * q.x, 1.0, 0.35), tuft);
        if (part != headPart) { f = float3(1.5 * (q.x - eyeAt.x), part == lidPart ? -1.0 : 0.4, 0.0); break; }
        float3 away = q - eyeAt;
        float rim = length(away) - eyeSize;
        // Around the eye the hair lies along the lid, so that no skin shows between them.
        float3 around = float3(away.x < 0.0 ? -0.35 : 1.0, away.y > 0.0 ? 0.10 : -0.5, 0.0);
        f = mix(f, normalize(away) * 0.45 + around, slope(0.110, 0.012, rim) * 0.85);
        break;
      }
      case jawPart: f = float3(1.2 * q.x, -1.0, 0.15); break;
      case earPart: return normalize(float3(0.16, -1.0, 0.04) + earSide * 0.35 * (dot(q - partCenter(earPart), earSide) - 0.26 * (1.42 - q.y) * earSide.x));
      case legPart: case hindPart: {
        float paw = slope(0.22, 0.09, p.y);
        f = mix(float3(0.0, -1.0, 0.10), float3(0.25 * (p.x - 0.23), -0.45, 1.0), paw);
        break;
      }
      default: f = float3(0.45 * q.x, -1.0, 0.10);
    }
    if (p.x < 0.0) f.x = -f.x;
    if (part != earPart) {
      float3 whirl = float3(noise(p * 3.2 + 31.0), noise(p * 3.2 + 47.0), noise(p * 3.2 + 63.0));
      f = normalize(f) + whirl * (part == headPart || part == jawPart ? 0.20 : 0.55);
    }
    return onSkin(f, n);
  }

  static Style styled(int part, float3 p, float3 n, float along, bool isLong) {
    float3 q = mirrored(p);
    Style s;
    if (part == headPart || part == jawPart) {
      float eye = length(q - eyeAt) - eyeSize;
      float crown = slope(1.60, 1.86, q.y), jowl = slope(1.30, 1.10, q.y) * slope(0.16, 0.34, q.x);
      float face = min(slope(0.000, 0.16, eye), slope(0.000, 0.14, noseShape(p)));
      s = { 0.078 + 0.050 * crown + 0.044 * jowl, 0.58 + 0.25 * crown, 0.10 + 0.15 * jowl, 0.004, 0.6, 0.12, 0.040, 0.0052, 0.30 };
      s.length *= mix(0.55, 1.0, face);
      s.width *= mix(0.80, 1.0, face);
      // Longer at the temples, where it falls over the ears.
      float temple = slope(0.42, 0.52, q.x) * slope(1.38, 1.55, q.y) * slope(1.90, 1.76, q.y);
      s.length += 0.20 * temple;
      s.weight += 0.40 * temple;
      s.lock += 0.12 * temple;
      if (part == jawPart) s = { 0.105, 0.50, 0.30, 0.004, 0.6, 0.20, 0.040, 0.0052, 0.35 };
      if (isLong) s = { mix(0.100, 0.215, slope(0.06, 0.17, q.x)), 0.50, 0.90, 0.012, 0.7, 0.30, 0.045, 0.0054, 0.50 };
    } else if (part == lidPart || part == underPart) {
      // Lashes at the rim.
      float rim = slope(0.24, 0.10, abs(p.y - eyeAt.y) / eyeSize) * slope(-0.01, 0.01, p.z - eyeAt.z);
      s = { mix(0.026, part == lidPart ? 0.052 : 0.022, rim), mix(0.08, 0.95, rim), 0.0, 0.0, 0.0, mix(0.1, 0.7, rim), 0.040, mix(0.0120, 0.0050, rim), 0.0 };
    } else if (part == earPart) {
      // Long and silky, cut straight a little below the jaw.
      float cut = 0.900 + 0.030 * noise(float3(q.z * 6.0, 0.0, 3.0)) - 0.08 * q.z;
      s = { max(0.16, (q.y - cut) * 1.02), 0.06, 0.30, 0.022, 1.1, 0.30, 0.065, 0.0060, 0.80 };
    } else if (part == tailPart) {
      s = { mix(0.22, 0.38, along), 0.70, 0.06, 0.020, 0.7, 0.25, 0.090, 0.0058, 0.8 };
    } else {
      s = { 0.105, 0.58, 0.16, 0.006, 0.8, 0.18, 0.050, 0.0052, 0.35 };
      // Longer at her chest.
      if (part == bodyPart) s.length += 0.045 * slope(0.55, 0.75, p.y) * slope(0.10, 0.25, p.z);
      if (part == legPart || part == hindPart) {
        float paw = slope(0.24, 0.10, p.y);
        s.length = mix(0.072, 0.046, paw);
        s.curl = 0.003;
      }
    }
    return s;
  }

  // ---- Character of the coat ----------------------------------------------

  // Hairs of a lock differ this much in their direction.
  constant float looseness = 0.30;
  // Hairs that stand out from the coat, compared to a real one.
  constant float strays = 0.0;
  // Whether the hair at the side of the head falls over the ears or ends below them.
  constant bool coversEars = true;
  // How much darker a hair is at its sides than in its middle, and how much it shines.
  constant float hairRelief = 0.03, hairShine = 0.45;
  // How far around her the light reaches. Skin and hair scatter it.
  constant float wrap = 0.45;

  static float ownLength(int part, float roll) { return part == earPart ? 0.90 + 0.12 * roll : 0.74 + 0.34 * roll; }
  static float bulgeOf(int part) { return part == earPart ? 0.80 : part == tailPart ? 0.20 : 0.0; }
  static bool isFace(float3 p) { return true; }
  static Coat moustache(float lock, thread Dice &dice) {
    float roll = dice.roll();
    float3 whisker = roll < 0.50 ? white : roll < 0.80 ? silver : ash;
    return { whisker * 0.85, whisker };
  }

  """
}
