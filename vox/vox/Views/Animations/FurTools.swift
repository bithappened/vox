// swift-format-ignore-file

// MARK: - Tools for furry figures
//
// Metal source, the first part of every figure with hair. `FurShader.source` puts the parts
// together: these tools, then what makes the figure (its shape, colors, groom and face),
// and around them the steps that are the same for all (FurGrowth.swift, FurShader.swift).

enum FurTools {
  static let source = """
  // Mirrors ShihTzuPart in ShihTzuPose.swift.
  constant int bodyPart = 0, headPart = 1, jawPart = 2, earPart = 3, legPart = 5, hindPart = 7, tailPart = 9,
               lidPart = 10, underPart = 12, eyePart = 14, nosePart = 16, mouthPart = 17, tonguePart = 18,
               footPart = 19, hindFootPart = 20;

  constant int bodyBone = 0, headBone = 1, jawBone = 2, earBone = 3, pawBone = 5, tailBone = 7, lidBone = 8,
               underBone = 10, groundBone = 12, armBone = 13;


  // `smoothstep` that may also fall: from 0 at `a` to 1 at `b`, whichever is larger.
  static float slope(float a, float b, float x) {
    float t = saturate((x - a) / (b - a));
    return t * t * (3.0 - 2.0 * t);
  }

  // ---- Chance -------------------------------------------------------------

  static uint scramble(uint x) {
    x ^= x >> 16; x *= 0x7feb352dU; x ^= x >> 15; x *= 0x846ca68bU; return x ^ (x >> 16);
  }
  struct Dice {
    uint state;
    float roll() { state = scramble(state + 0x9e3779b9U); return float(state >> 8) / 16777216.0; }
    float spread() { return roll() * 2.0 - 1.0; }
    float3 direction() {
      float z = spread(), a = roll() * 6.2831853, r = sqrt(max(0.0, 1.0 - z * z));
      return float3(r * cos(a), r * sin(a), z);
    }
  };
  static float3 cellPoint(int3 c) {
    Dice d = { scramble(uint(c.x) * 73856093U ^ uint(c.y) * 19349663U ^ uint(c.z) * 83492791U) };
    float x = d.roll(), y = d.roll(), z = d.roll();
    return float3(x, y, z);
  }
  static float noise(float3 p) {
    float3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float sum = 0.0;
    for (int k = 0; k < 8; k++) {
      int3 o = int3(k & 1, (k >> 1) & 1, k >> 2);
      float3 w = mix(1.0 - f, f, float3(o));
      sum += cellPoint(int3(i) + o).x * w.x * w.y * w.z;
    }
    return sum * 2.0 - 1.0;
  }

  // ---- Building shapes ----------------------------------------------------

  static float blend(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
  }
  static float egg(float3 p, float3 at, float3 r) {
    float3 q = (p - at) / r;
    float k = length(q);
    return k * (k - 1.0) / max(length(q / r), 1e-4);
  }
  static float rod(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 q = p - a, d = b - a;
    float h = saturate(dot(q, d) / dot(d, d));
    return length(q - d * h) - mix(ra, rb, h);
  }
  static float3 mirrored(float3 p) { return float3(abs(p.x), p.y, p.z); }
  static float spot(float3 p, float3 at, float3 r) { float3 q = (p - at) / r; return exp(-dot(q, q)); }
  static float3 onSkin(float3 v, float3 n) {
    v -= n * dot(v, n);
    return v / max(length(v), 1e-4);
  }

  // The colors of a hair at both ends.
  struct Coat { float3 root; float3 tip; };

  // How the hair of a place grows. Lengths are in the figure's own units.
  struct Style {
    float length, lift, weight, curl, waves, lock, lockSize, width, flex;
  };

  // ---- What a figure says about itself ------------------------------------

  static float partShape(int part, float3 p);
  static float3 partCenter(int part);
  // How far the nearest part of her is, whichever it is.
  static float wholeShape(float3 p);
  static float3 partNormal(int part, float3 p, float e) {
    float2 k = float2(1.0, -1.0);
    return normalize(k.xyy * partShape(part, p + k.xyy * e) + k.yyx * partShape(part, p + k.yyx * e)
                     + k.yxy * partShape(part, p + k.yxy * e) + k.xxx * partShape(part, p + k.xxx * e));
  }

  """
}
