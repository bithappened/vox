// swift-format-ignore-file

// MARK: - Rover shader
//
// Metal source, compiled once at launch, after `ShaderPainter.common`.
//
// Rover is not made of polygons. `map` says how far any point in space is from his
// surface, and a ray from the camera walks that far, again and again, until it
// arrives. The same function gives the shadows, the dark creases and the reflections,
// and shapes can melt into each other, which is what makes him look molded.
//
// Units: he is about 2.8 tall and stands on y = 0, facing +z.

// swiftlint:disable:next type_body_length
enum RoverShader {
  static let source = """
  // Mirrors RoverUniforms in RoverScene.swift, field by field.
  struct Uniforms {
    float2 resolution;     // pixels
    float  time;           // seconds
    float  presence;       // 0 gone, 1 full size

    float4 camera;         // yaw, pitch, distance, half the height of the picture
    float4 target;         // xyz of the point it looks at; how high he is off the ground

    float4 toRoot[3];      // rows of the turn into the body's space; w is the offset
    float4 toHead[3];      // from the body's space into the head's

    float4 stretch;        // body, head
    float4 neck;           // xyz of the neck's upper end
    float4 gaze;           // x, y; how far the index finger points: left, right
    float4 eyes;           // half width, half height, happy, sad
    float4 lids;           // how far open: left, right
    float4 mouth;          // smile, half width, open, light
    float4 antenna;        // bend in x and z, light
    float4 elbowL, elbowR; // xyz, thumbs up
    float4 toHandL[3];     // hand space: x to the thumb, y to the fingertips, z out of the back
    float4 toHandR[3];
    float4 wristL, wristR; // xyz, curl of the fingers
    float4 wheel;          // angle
    float4 accent;         // rgb, brightness
    float4 ears;           // light
    float4 bars[2];        // five levels on the chest
    float4 signs;          // which sign the chest shows: bars, dots, check mark, exclamation mark
    float4 confetti[18];   // x, y, angle, age; no piece where the age is negative
  };

  // ---- Shapes -------------------------------------------------------------

  static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
  }
  static float smax(float a, float b, float k) { return -smin(-a, -b, k); }

  // An egg between a ball (n = 2) and a box (large n). Its curvature has no jumps,
  // so reflections flow over it.
  static float egg(float3 p, float3 r, float n) {
    float3 q = abs(p) / r;
    float3 a = pow(q, float3(n - 1.0));
    float f = pow(dot(a, q), 1.0 / n);
    float slope = length(a / r) * pow(max(f, 1e-3), 1.0 - n);
    return (f - 1.0) / max(slope, 1e-3);
  }
  static float rect2(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
  }
  static float disc(float3 p, float radius, float half_, float round_) {   // axis x
    float2 c = float2(length(p.yz) - radius, abs(p.x) - half_) + round_;
    return length(max(c, 0.0)) + min(max(c.x, c.y), 0.0) - round_;
  }
  static float capsule(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 pa = p - a, ba = b - a;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    return length(pa - ba * h) - mix(ra, rb, h);
  }

  // ---- Rover --------------------------------------------------------------

  enum Part { shellPart = 1, creamPart, rubberPart, glassPart, metalPart, bulbPart, ledPart, tirePart, chestPart, hosePart };

  static float2 nearer(float2 a, float2 b) { return a.x < b.x ? a : b; }

  static float3 rootSpace(float3 p, constant Uniforms &u) {
    p /= u.presence;
    float4 q = float4(p, 1.0);
    p = float3(dot(u.toRoot[0], q), dot(u.toRoot[1], q), dot(u.toRoot[2], q));
    float s = u.stretch.x;
    return float3(p.x * sqrt(s), p.y / s, p.z * sqrt(s));
  }
  static float3 headSpace(float3 b, constant Uniforms &u) {
    float4 q = float4(b, 1.0);
    float3 h = float3(dot(u.toHead[0], q), dot(u.toHead[1], q), dot(u.toHead[2], q));
    float s = u.stretch.y;
    return float3(h.x * sqrt(s), h.y / s, h.z * sqrt(s));
  }

  constant float3 headSize = float3(0.80, 0.615, 0.63);

  static float faceWindow(float2 q) { return rect2(q - float2(0.0, -0.035), float2(0.615, 0.375), 0.30); }

  static float2 headMap(float3 q, constant Uniforms &u) {
    float bound = length(q - float3(0.0, 0.12, 0.0)) - 1.25;
    if (bound > 0.25) return float2(bound, 0.0);

    float shell = egg(q, headSize, 2.75);
    float window = q.z > 0.0 ? faceWindow(q.xy) : 1.0;

    float glass = smax(shell + 0.022, window + 0.012, 0.03);
    float gasket = length(float2(shell + 0.004, window)) - 0.030;
    float body = smax(shell, -window, 0.02);
    // The seam where the front and back half of the shell meet.
    body = smax(body, 0.011 - length(float2(shell, q.z + 0.10)), 0.012);

    float2 d = float2(body, shellPart);
    d = nearer(d, float2(gasket, rubberPart));
    d = nearer(d, float2(glass, glassPart));

    // Ears
    float3 e = float3(abs(q.x) - 0.80, q.y + 0.02, q.z + 0.06);
    float pod = disc(e - float3(0.02, 0, 0), 0.235, 0.075, 0.03);
    float cap = disc(e - float3(0.085, 0, 0), 0.165, 0.055, 0.045);
    float led = disc(e - float3(0.088, 0, 0), 0.205, 0.022, 0.012);
    d = nearer(d, float2(pod, creamPart));
    d = nearer(d, float2(cap, shellPart));
    d = nearer(d, float2(led, ledPart));

    // Antenna
    float3 a = q - float3(0.0, 0.575, -0.05);
    float boot = smax(length(a * float3(1, 1.25, 1)) - 0.095, -a.y - 0.05, 0.03);
    float t = saturate(a.y / 0.36);
    float2 line = u.antenna.xy * t * t;
    float rod = (length(float3(a.x - line.x, a.y - t * 0.36, a.z - line.y)) - 0.0185) * 0.8;
    float3 tip = float3(u.antenna.x, 0.42 - 0.35 * dot(u.antenna.xy, u.antenna.xy), u.antenna.y);
    float bulb = length(a - tip) - 0.088;
    float collar = length(a - tip + float3(u.antenna.x * 0.12, 0.072, u.antenna.y * 0.12)) - 0.042;
    d = nearer(d, float2(boot, rubberPart));
    d = nearer(d, float2(min(rod, collar), metalPart));
    d = nearer(d, float2(bulb, bulbPart));

    d.x *= min(u.stretch.y, 1.0 / sqrt(u.stretch.y));
    return d;
  }

  static float finger(float3 f, float curl) {
    float3 knuckle = float3(0.0, 0.150, 0.0);
    float3 middle = knuckle + 0.058 * float3(0.0, cos(curl * 0.6), -sin(curl * 0.6));
    float3 tip = middle + 0.050 * float3(0.0, cos(curl * 1.5), -sin(curl * 1.5));
    return min(capsule(f, knuckle, middle, 0.039, 0.037), capsule(f, middle, tip, 0.037, 0.034));
  }

  constant float handSize = 1.20;

  static float2 handMap(float3 q, float curl, float up, float pointing) {
    q /= handSize;
    float3 flat_ = float3(q.x, q.y, q.z * 1.22);
    float palm = capsule(flat_, float3(0.0, 0.055, 0.0), float3(0.0, 0.100, 0.0), 0.078, 0.092) * 0.86;
    // Two fingers, drawn once and folded over, and the one that can point.
    float side = q.x < -0.030 ? -0.060 : 0.0;
    float fingers = min(finger(float3(q.x - side, q.y, q.z), curl), finger(float3(q.x - 0.060, q.y, q.z), curl * (1.0 - pointing)));
    float3 t0 = float3(0.060, 0.070, -0.010), t1 = t0 + mix(float3(0.072, 0.062, -0.030 - 0.03 * curl), float3(0.112, 0.0, 0.0), up);
    float thumb = capsule(q, t0, t1, 0.040, 0.036);
    float hand = smin(smin(palm, fingers, 0.020), thumb, 0.030);
    float2 cuff = float2(length(q.xz) - 0.066, abs(q.y - 0.004) - 0.026) + 0.020;
    float ring = length(max(cuff, 0.0)) + min(max(cuff.x, cuff.y), 0.0) - 0.020;
    float2 d = nearer(float2(hand, creamPart), float2(ring, shellPart));
    return float2(d.x * handSize, d.y);
  }

  static float2 armMap(float3 b, float3 shoulder, float4 elbowUp, float4 wrist, float pointing, constant float4 *toHand) {
    float3 elbow = elbowUp.xyz;
    float bound = length(b - shoulder) - 1.15;
    if (bound > 0.3) return float2(bound, 0.0);
    float upper = capsule(b, shoulder, elbow, 0.058, 0.052), lower = capsule(b, elbow, wrist.xyz, 0.052, 0.050);
    float hose = smin(upper, lower, 0.08);
    // Ribs, like a shower hose.
    float3 ba = elbow - shoulder, ca = wrist.xyz - elbow;
    float h1 = saturate(dot(b - shoulder, ba) / dot(ba, ba)), h2 = saturate(dot(b - elbow, ca) / dot(ca, ca));
    float run = upper < lower ? h1 * length(ba) : length(ba) + h2 * length(ca);
    hose += 0.0055 * cos(run * 150.0);
    float2 d = float2(hose * 0.82, hosePart);
    d = nearer(d, float2(length(b - shoulder) - 0.098, shellPart));
    float4 q = float4(b, 1.0);
    d = nearer(d, handMap(float3(dot(toHand[0], q), dot(toHand[1], q), dot(toHand[2], q)), wrist.w, elbowUp.w, pointing));
    return d;
  }

  static float chestWindow(float2 q) { return rect2(q - float2(0.0, 0.055), float2(0.185, 0.078), 0.074); }

  static float3 bellyPoint(float3 b) {
    float3 q = b - float3(0.0, 0.66, 0.0);
    q.xz *= 1.0 + 0.20 * smoothstep(0.25, -0.40, q.y);
    return q;
  }

  static float2 bodyMap(float3 b, constant Uniforms &u) {
    float3 q = bellyPoint(b);
    float shell = egg(q, float3(0.455, 0.385, 0.40), 2.55) * 0.92;
    float front = q.z > 0.0 ? 0.0 : 1.0;
    float slot = chestWindow(q.xy) + front;
    float panel = rect2(q.xy - float2(0.0, -0.01), float2(0.285, 0.235), 0.17) + front;
    float body = smax(shell, 0.010 - length(float2(shell, panel)), 0.012);
    body = smax(body, -slot, 0.018);
    float glass = smax(shell + 0.018, slot + 0.006, 0.02);

    float2 d = float2(body, shellPart);
    d = nearer(d, float2(glass, chestPart));

    // Neck
    float3 n0 = float3(0.0, 0.98, 0.0), n1 = u.neck.xyz;
    float3 pa = b - n0, ba = n1 - n0;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    float neck = length(pa - ba * h) - 0.175 - 0.016 * cos(h * 19.0);
    d = nearer(d, float2(neck * 0.8, rubberPart));

    // Wheels, a little splayed
    float3 w = float3(abs(b.x) - 0.435, b.y - 0.27, b.z);
    w.xy = float2(w.x * 0.985 + w.y * 0.174, w.y * 0.985 - w.x * 0.174);
    float tire = disc(w, 0.272, 0.125, 0.085);
    if (tire < 0.06) {
      float turn = atan2(w.z, w.y) + u.wheel.x;
      float block = cos(turn * 15.0 + 1.6 * sign(w.x) * 0.5);
      tire += 0.011 * smoothstep(-0.2, 0.55, block) * smoothstep(0.17, 0.24, length(w.yz))
            * smoothstep(0.012, 0.030, abs(w.x));
    }
    float hub = disc(w - float3(0.062, 0, 0), 0.150, 0.072, 0.03);
    float nut = length(w - float3(0.128, 0, 0)) - 0.040;
    float axle = disc(float3(b.x, b.y - 0.27, b.z), 0.048, 0.42, 0.02);
    axle = smin(axle, egg(b - float3(0.0, 0.325, 0.0), float3(0.27, 0.115, 0.24), 2.6), 0.05);
    d = nearer(d, float2(tire * 0.9, tirePart));
    d = nearer(d, float2(hub, shellPart));
    d = nearer(d, float2(nut, metalPart));
    d = nearer(d, float2(axle, rubberPart));
    return d;
  }

  static __attribute__((noinline)) float2 map(float3 world, constant Uniforms &u) {
    float3 b = rootSpace(world, u);
    float2 d = bodyMap(b, u);
    d = nearer(d, headMap(headSpace(b, u), u));
    d = nearer(d, armMap(b, float3(-0.420, 0.84, 0.02), u.elbowL, u.wristL, u.gaze.z, u.toHandL));
    d = nearer(d, armMap(b, float3(0.420, 0.84, 0.02), u.elbowR, u.wristR, u.gaze.w, u.toHandR));
    d.x *= min(u.stretch.x, 1.0 / sqrt(u.stretch.x)) * u.presence;
    return d;
  }

  // ---- Light --------------------------------------------------------------

  constant float3 keyDir = float3(-0.4685, 0.6950, 0.5455);

  static float panelLight(float3 d, float3 axis, float2 size, float round_, float soft) {
    float3 right = normalize(cross(float3(0, 1, 0), axis));
    float3 up = cross(axis, right);
    float z = dot(d, axis);
    if (z <= 0.02) return 0.0;
    float2 q = float2(dot(d, right), dot(d, up)) / z;
    float2 across = clamp(q / size, -1.0, 1.0);
    return (1.0 - smoothstep(-soft, soft, rect2(q, size, round_))) * (0.72 + 0.34 * across.y - 0.14 * across.x);
  }

  // The photo studio around Rover, seen in direction d.
  static float3 studio(float3 d, float rough) {
    float soft = 0.02 + rough * 0.9;
    float3 c = mix(float3(0.30, 0.25, 0.22), float3(0.42, 0.44, 0.50), smoothstep(-0.7, 0.1, d.y));
    c = mix(c, float3(0.62, 0.68, 0.80), smoothstep(0.0, 1.0, d.y));
    c *= 0.55;
    float energy = 1.0 / (1.0 + 5.0 * rough * rough);
    c += float3(1.00, 0.95, 0.88) * 9.0 * energy * panelLight(d, keyDir, float2(0.46, 0.34), 0.10, soft);
    c += float3(0.72, 0.86, 1.00) * 6.0 * energy * panelLight(d, normalize(float3(0.92, 0.28, -0.12)), float2(0.16, 0.80), 0.10, soft);
    c += float3(1.00, 0.80, 0.62) * 2.2 * energy * panelLight(d, normalize(float3(-0.90, 0.10, -0.42)), float2(0.20, 0.60), 0.10, soft);
    return c;
  }

  static float softShadow(float3 p, float3 dir, float k, float far, constant Uniforms &u) {
    float result = 1.0, t = 0.03;
    for (int i = 0; i < 28; i++) {
      float d = map(p + dir * t, u).x;
      result = min(result, k * d / t);
      t += clamp(d, 0.025, 0.22);
      if (result < 0.002 || t > far) break;
    }
    result = saturate(result);
    return result * result * (3.0 - 2.0 * result);
  }

  static float occlusion(float3 p, float3 n, constant Uniforms &u) {
    float o = 0.0, w = 1.0;
    for (int i = 0; i < 6; i++) {
      float h = 0.015 + 0.075 * float(i);
      o += (h - map(p + n * h, u).x) * w;
      w *= 0.80;
    }
    return saturate(1.0 - 1.15 * o);
  }

  // Light that bounces between colored walls takes on their color, so creases in
  // orange paint go deep orange and not grey.
  static float3 tinted(float ao, float3 albedo) {
    float3 a = 2.0404 * albedo - 0.3324, b = -4.7951 * albedo + 0.6417, c = 2.7552 * albedo + 0.6903;
    return max(float3(ao), ((ao * a + b) * ao + c) * ao);
  }

  // ---- Eyes and other lights behind glass ---------------------------------

  static float ellipse2(float2 p, float2 r) {
    float k0 = length(p / r), k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-3);
  }

  // A circle with a second one cut out of it, so that the rest bulges up.
  static float crescent(float2 q, float radius, float cut, float below) {
    float2 p = float2(abs(q.x), q.y);
    float y = (cut * cut - radius * radius - below * below) / (2.0 * below);
    float x = sqrt(max(radius * radius - y * y, 0.0));
    if (y * p.x - x * p.y > below * max(x - p.x, 0.0)) return length(p - float2(x, y));
    return max(length(p) - radius, cut - length(p + float2(0.0, below)));
  }

  static float eyeShape(float2 q, float side, constant Uniforms &u) {
    float open = side < 0.0 ? u.lids.x : u.lids.y;
    float2 r = u.eyes.xy * float2(1.0 + 0.10 * (1.0 - open), max(open, 0.07));
    // A closed lid hangs in a shallow curve.
    float2 l = float2(q.x, q.y - (1.0 - saturate(open)) * 1.5 * (q.x * q.x - 0.006));
    float n = 2.5;
    float2 a = abs(l) / r;
    float f = pow(pow(a.x, n) + pow(a.y, n), 1.0 / n);
    float2 g = pow(a, float2(n - 1.0)) / r;
    float d = (f - 1.0) / max(length(g) * pow(max(f, 1e-3), 1.0 - n), 1e-3);
    // That distance is too short beside a narrow slit, which would glow across the
    // whole face.
    d = mix(rect2(l, r, min(r.x, r.y)), d, smoothstep(0.35, 0.90, r.y / r.x));
    float happy = u.eyes.z;
    if (happy > 0.001) d = mix(d, crescent(q + float2(0.0, 0.035), 0.128, 0.126, 0.062) - 0.010, happy);
    // Sad lids fall toward the outside.
    float sad = u.eyes.w;
    if (sad > 0.001) {
      float2 normal = normalize(float2(side * 0.42 * sad, 1.0));
      d = smax(d, dot(q, normal) - r.y * mix(1.2, 0.10, sad), 0.03);
    }
    return d;
  }

  static float3 screenLight(float2 q, float footprint, constant Uniforms &u) {
    float3 accent = u.accent.rgb;
    float3 deep = accent * accent * 0.75;
    float3 light = float3(0.0);
    float2 look = u.gaze.xy * float2(0.085, 0.065);
    // The picture is made of fine rows, which show only from close up.
    float rows = mix(1.0, 0.86 + 0.14 * cos(q.y * 420.0), saturate(1.4 - footprint * 420.0 * 0.9));
    for (float side = -1.0; side <= 1.0; side += 2.0) {
      float2 e = q - float2(side * 0.252, -0.022) - look;
      float d = eyeShape(e, side, u);
      float inside = 1.0 - smoothstep(-0.004 - footprint, 0.004 + footprint, d);
      float2 r = u.eyes.xy;
      float up = saturate(0.5 + 0.5 * e.y / r.y);
      float depth = smoothstep(0.0, 0.060, -d);
      float3 body = mix(mix(deep, accent, 0.55), accent * 1.12, depth);
      body = mix(body, mix(accent, float3(1.0), 0.42) * 1.25, depth * smoothstep(0.35, 1.0, up) * 0.8);
      light += inside * body * rows * 0.98;
      light += (accent * 0.20 * exp(-max(d, 0.0) * 22.0) + accent * 0.045 * exp(-max(d, 0.0) * 6.5)) * (1.0 - inside);
      // The sparkle that makes an eye look alive.
      float open = side < 0.0 ? u.lids.x : u.lids.y;
      float awake = smoothstep(0.55, 0.9, open) * (1.0 - smoothstep(0.0, 0.4, u.eyes.z)) * (1.0 - smoothstep(0.0, 0.5, u.eyes.w));
      float2 s1 = e - float2(-0.044, 0.078) + u.gaze.xy * 0.014;
      float2 s2 = e - float2(0.046, -0.082) + u.gaze.xy * 0.014;
      float spark = (1.0 - smoothstep(-0.003 - footprint, 0.003 + footprint, length(s1 * float2(1.0, 0.84)) - 0.037))
                  + 0.75 * (1.0 - smoothstep(-0.003 - footprint, 0.003 + footprint, length(s2) - 0.017));
      light = mix(light, float3(3.2), saturate(spark) * awake * inside);
    }
    // Cheeks
    if (u.eyes.z > 0.01) {
      float2 c = float2(abs(q.x) - 0.405, q.y + 0.165) / float2(0.070, 0.040);
      light += float3(1.0, 0.22, 0.30) * 0.34 * u.eyes.z * exp(-dot(c, c) * 1.3);
    }
    // Mouth: a stroke along a shallow curve, as thick at its ends as in the middle.
    if (u.mouth.w > 0.001) {
      float2 m = q - float2(0.0, -0.225) - look * 0.8;
      float w = u.mouth.y, bend = u.mouth.x * 0.62 / w;
      float x = clamp(m.x, -w, w);
      for (int i = 0; i < 3; i++) {   // nearest point on y = bend * x^2 - rise
        float y = bend * x * x - bend * w * w * 0.5, slope = 2.0 * bend * x;
        x = clamp(x - ((x - m.x) + (y - m.y) * slope) / (1.0 + slope * slope), -w, w);
      }
      float2 on = float2(x, bend * x * x - bend * w * w * 0.5);
      float d = length(m - on) - 0.0135;
      if (u.mouth.z > 0.01) d = smin(d, ellipse2(m, float2(w * 0.7, 0.05 * u.mouth.z)), 0.02);
      light += accent * u.mouth.w * (0.95 * (1.0 - smoothstep(-0.003 - footprint, 0.003 + footprint, d)) + 0.10 * exp(-max(d, 0.0) * 26.0));
    }
    return light * u.accent.w;
  }

  static float stroke(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    return length(pa - ba * saturate(dot(pa, ba) / dot(ba, ba)));
  }
  static float3 chestLight(float2 q, float footprint, constant Uniforms &u) {
    q -= float2(0.0, 0.055);
    float edge = 0.003 + footprint, light = 0.0;
    for (int i = 0; i < 5; i++) {
      float level = i < 4 ? u.bars[0][i] : u.bars[1][0];
      float2 c = q - float2((float(i) - 2.0) * 0.058, 0.0);
      float d = rect2(c, float2(0.0150, 0.0150 + 0.034 * saturate(level)), 0.0150);
      light += u.signs.x * (1.05 * (1.0 - smoothstep(-edge, edge, d)) + 0.14 * exp(-max(d, 0.0) * 40.0));
    }
    if (u.signs.y > 0.01) for (int i = 0; i < 3; i++) {
      float wave = 0.5 + 0.5 * sin(u.time * 9.0 - float(i) * 1.1);
      float d = length(q - float2((float(i) - 1.0) * 0.072, 0.0)) - (0.016 + 0.007 * wave);
      light += u.signs.y * (0.30 + 0.80 * wave) * ((1.0 - smoothstep(-edge, edge, d)) + 0.14 * exp(-max(d, 0.0) * 40.0));
    }
    if (u.signs.z > 0.01) {
      float d = min(stroke(q, float2(-0.050, 0.002), float2(-0.016, -0.034)), stroke(q, float2(-0.016, -0.034), float2(0.054, 0.040))) - 0.0145;
      light += u.signs.z * (1.15 * (1.0 - smoothstep(-edge, edge, d)) + 0.20 * exp(-max(d, 0.0) * 34.0));
    }
    if (u.signs.w > 0.01) {
      float d = min(stroke(q, float2(0.0, 0.040), float2(0.0, -0.004)) - 0.0145, length(q - float2(0.0, -0.042)) - 0.0155);
      light += u.signs.w * (1.10 * (1.0 - smoothstep(-edge, edge, d)) + 0.18 * exp(-max(d, 0.0) * 34.0));
    }
    return u.accent.rgb * light * u.accent.w;
  }

  // ---- Surfaces -----------------------------------------------------------

  struct Surface { float3 albedo; float rough; float coat; float metal; float3 glow; float wrap; };

  static Surface surfaceAt(float3 world, int part, constant Uniforms &u) {
    const float3 orange = float3(0.90, 0.200, 0.014);
    const float3 cream = float3(0.90, 0.80, 0.665);
    Surface s = { orange, 0.42, 1.0, 0.0, float3(0.0), 1.0 };
    float3 b = rootSpace(world, u);
    float3 h = headSpace(b, u);
    switch (part) {
      case shellPart: {
        // A cream stripe over the head, and a cream belly.
        if (h.y > -0.2 && length(h) < 1.0 && b.y > 1.05) {
          float stripe = 1.0 - smoothstep(-0.002, 0.002, abs(h.x) - 0.125);
          s.albedo = mix(s.albedo, cream, h.y > 0.0 ? stripe : 0.0);
        } else {
          float3 q = bellyPoint(b);
          if (q.z > 0.0 && abs(b.x) < 0.33) {
            float panel = rect2(q.xy - float2(0.0, -0.01), float2(0.285, 0.235), 0.17);
            s.albedo = mix(s.albedo, cream, 1.0 - smoothstep(-0.002, 0.002, panel));
          }
        }
        break;
      }
      case creamPart: s.albedo = cream; s.rough = 0.45; s.coat = 0.8; break;
      case rubberPart: s.albedo = float3(0.035, 0.033, 0.036); s.rough = 0.55; s.coat = 0.12; s.wrap = 0.0; break;
      case hosePart: s.albedo = float3(0.045, 0.042, 0.045); s.rough = 0.5; s.coat = 0.15; s.wrap = 0.0; break;
      case tirePart: s.albedo = float3(0.030, 0.028, 0.030); s.rough = 0.65; s.coat = 0.08; s.wrap = 0.0; break;
      case metalPart: s.albedo = float3(0.80, 0.78, 0.75); s.rough = 0.22; s.coat = 0.0; s.metal = 1.0; break;
      case glassPart:
      case chestPart: s.albedo = float3(0.006, 0.007, 0.010); s.rough = 0.3; s.coat = 1.25; s.wrap = 0.0; break;
      case bulbPart: {
        s.albedo = u.accent.rgb * 0.5; s.coat = 1.0;
        s.glow = float3(u.antenna.z);   // finished in shade(), which knows the angle
        break;
      }
      case ledPart: s.albedo = float3(0.02); s.coat = 0.6; s.glow = u.accent.rgb * (0.16 + 1.25 * u.ears.x); break;
      default: break;
    }
    return s;
  }

  static float3 normalAt(float3 p, float e, constant Uniforms &u) {
    const float2 k = float2(1, -1);
    return normalize(k.xyy * map(p + k.xyy * e, u).x + k.yyx * map(p + k.yyx * e, u).x
                   + k.yxy * map(p + k.yxy * e, u).x + k.xxx * map(p + k.xxx * e, u).x);
  }

  static float3 shade(float3 p, float3 dir, float2 hit, float footprint, constant Uniforms &u, thread float3 &glow) {
    int part = int(hit.y + 0.5);
    float3 n = normalAt(p, max(0.0012, footprint * 0.6), u);
    Surface s = surfaceAt(p, part, u);
    float3 v = -dir;
    // Seen edge-on, a pixel would mirror nothing but lamp and sparkle.
    float nv = clamp(dot(n, v), 0.07, 1.0);

    float3 start = p + n * 0.006;
    float key = softShadow(start, keyDir, 7.0, 3.0, u);
    float ao = occlusion(p, n, u);
    float3 open = tinted(ao, s.albedo);

    // Soft light reaches around curves, red the furthest, as it does in skin, wax and
    // good plastic.
    float nl = dot(n, keyDir);
    float3 reach = s.wrap * float3(0.24, 0.12, 0.07);
    float3 lit = saturate((nl + reach) / (1.0 + reach));
    lit *= lit * 0.35 + 0.65;
    float3 shadow = mix(float3(key), pow(float3(key), float3(0.72, 0.95, 1.05)), s.wrap);

    float3 sky = mix(float3(0.36, 0.27, 0.20), float3(0.62, 0.68, 0.80), 0.5 + 0.5 * n.y);
    float3 light = float3(1.0, 0.93, 0.84) * 1.28 * lit * shadow;
    light += sky * 0.44 * open;
    // Light from the desk below, colored by what stands on it.
    light += float3(0.95, 0.55, 0.30) * 0.24 * saturate(-n.y * 0.7 + 0.3) * open;
    // Two lights from behind draw the outline.
    light += float3(0.70, 0.86, 1.0) * 1.15 * saturate(dot(n, normalize(float3(0.86, 0.35, -0.38)))) * ao;
    light += float3(1.0, 0.78, 0.58) * 0.55 * saturate(dot(n, normalize(float3(-0.80, 0.15, -0.58)))) * ao;

    // The bulb and the eyes light what is near them.
    float3 b = rootSpace(p, u);
    float3 h = headSpace(b, u);
    float3 tip = float3(u.antenna.x, 0.995 - 0.35 * dot(u.antenna.xy, u.antenna.xy), u.antenna.y - 0.05);
    float3 toBulb = tip - h;
    float near2 = dot(toBulb, toBulb);
    if (part != bulbPart && b.y > 1.0) {
      float3 hn = normalize(headSpace(rootSpace(p + n * 0.01, u), u) - h);
      light += u.accent.rgb * u.antenna.z * 0.20 * saturate(dot(hn, normalize(toBulb)) * 0.8 + 0.2) / (near2 + 0.06);
    }

    float3 color = s.albedo * light * (1.0 - s.metal);

    // Reflections: a sharp one from the clear coat, a dull one from the paint below.
    float3 r = reflect(dir, n);
    float clear = softShadow(start, r, 14.0, 1.6, u);
    float3 blocked = float3(0.10, 0.045, 0.02);
    float fresnel = pow(1.0 - nv, 5.0);
    float3 sharp = mix(blocked, studio(r, 0.02), clear);
    float3 dull = mix(blocked, studio(r, s.rough), mix(clear, 1.0, 0.3)) * ao;
    color += sharp * s.coat * (0.045 + 0.75 * fresnel);
    if (s.metal > 0.0) color += mix(blocked, studio(r, s.rough), clear) * s.albedo * mix(0.9, 1.2, fresnel);
    else color += dull * 0.03 * (1.0 - s.coat * 0.5);

    if (part == glassPart || part == chestPart) {
      // The picture lies a little behind the glass, so it shifts as Rover turns.
      float3 q0 = part == glassPart ? h : bellyPoint(b);
      float3 b1 = rootSpace(p + dir * 0.05, u);
      float3 inward = (part == glassPart ? headSpace(b1, u) : bellyPoint(b1)) - q0;
      float2 q = q0.xy + inward.xy / max(-inward.z, 0.012) * 0.030;
      glow += part == glassPart ? screenLight(q, footprint, u) : chestLight(q, footprint, u);
    }
    if (part == bulbPart) {
      float core = nv * nv;
      s.glow = s.glow.x * (u.accent.rgb * (0.42 + 0.75 * core) + float3(1.0) * 0.55 * pow(core, 3.0));
    }
    glow += s.glow;
    return color + glow;
  }

  // ---- Picture ------------------------------------------------------------

  // The shadow on the desk: a dark spot where each wheel touches, and a wide soft one
  // on the side away from the lamp. They spread and fade as he leaves the ground.
  static float deskShadow(float3 g, constant Uniforms &u) {
    float3 q = g / u.presence;
    // Where he stands, back from the offsets of his turn.
    float3 at = -(u.toRoot[0].xyz * u.toRoot[0].w + u.toRoot[1].xyz * u.toRoot[1].w + u.toRoot[2].xyz * u.toRoot[2].w);
    float height = max(at.y, 0.0);
    float2 p = q.xz - at.xz;
    float2 sideways = normalize(float2(u.toRoot[0].x, u.toRoot[0].z));
    float2 local = float2(dot(p, sideways), dot(p, float2(-sideways.y, sideways.x)));
    float spread = 1.0 + 1.6 * height;
    float open = 1.0;
    for (float side = -1.0; side <= 1.0; side += 2.0) {
      float2 w = (local - float2(side * 0.475, 0.0)) / (float2(0.150, 0.170) * spread);
      open *= 1.0 - 0.80 * exp(-dot(w, w) * 1.1) / (1.0 + 14.0 * height * height);
    }
    float2 under = (local - float2(0.05, -0.02)) / (float2(0.62, 0.36) * spread);
    open *= 1.0 - 0.42 * exp(-dot(under, under)) / (1.0 + 3.0 * height);
    float2 far = (p - float2(0.24, -0.16) - float2(0.30, -0.25) * height) / (float2(0.88, 0.60) * (1.0 + 0.5 * height));
    open *= 1.0 - 0.22 * exp(-dot(far, far)) / (1.0 + height);
    return 1.0 - open;
  }

  struct Scene { float4 color [[color(0)]]; float4 glow [[color(1)]]; };

  // Slips of paper that turn as they fall. Every other one falls behind him.
  static float4 confettiAt(float2 p, int first, float footprint, constant Uniforms &u) {
    const float3 colors[5] = { float3(0.95, 0.24, 0.02), float3(0.02, 0.62, 0.72), float3(1.0, 0.62, 0.05),
                               float3(0.10, 0.60, 0.22), float3(0.90, 0.20, 0.30) };
    float4 sum = float4(0.0);
    for (int i = first; i < 18; i += 2) {
      float4 piece = u.confetti[i];
      if (piece.w < 0.0) continue;
      float2 c = p - piece.xy;
      if (dot(c, c) > 0.01) continue;
      float cs = cos(piece.z), sn = sin(piece.z);
      c = float2(cs * c.x + sn * c.y, cs * c.y - sn * c.x);
      float facing = cos(piece.w * (7.0 + float(i % 4)) + float(i));
      float d = rect2(c, float2(0.042, 0.027 * max(abs(facing), 0.12)), 0.006);
      float cover = (1.0 - smoothstep(-footprint, footprint, d)) * (1.0 - smoothstep(0.95, 1.35, piece.w));
      sum += (1.0 - sum.a) * float4(colors[i % 5] * (facing > 0.0 ? 1.15 : 0.62), 1.0) * cover;
    }
    return sum;
  }

  fragment Scene sceneFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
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

    // Skip the empty air in front of him.
    float3 middle = float3(0.0, 1.40 + u.target.w, 0.10);
    float along = dot(middle - eye, dir);
    float off = length(eye + dir * along - middle);
    float t = along - 1.9, end = along + 1.9;
    // How much of the pixel he covers. A ray that passes him by less than a pixel still
    // gets a part of his color, which keeps his outline smooth.
    float cover = 0.0, closest = footprint;
    float2 hit = float2(0.0);
    if (off < 1.85) {
      float at = t;
      for (int i = 0; i < 90; i++) {
        float2 here = map(eye + dir * t, u);
        if (here.x < closest) { closest = here.x; hit = here; at = t; }
        if (here.x < 0.0006 + footprint * 0.12) { cover = 1.0; break; }
        t += here.x * 0.92;
        if (t > end) break;
      }
      cover = max(cover, 1.0 - closest / footprint);
      t = at;
    }

    Scene out = { float4(0.0), float4(0.0, 0.0, 0.0, 1.0) };
    float2 page = s + float2(0.0, u.target.y);
    if (cover < 1.0) {
      // His shadow on the desk, and the paper that falls behind him.
      if (dir.y < -0.001) {
        float3 g = eye + dir * (-eye.y / dir.y);
        float reach = length(g.xz * float2(1.0, 1.15));
        if (reach < 1.6) {
          float dark = deskShadow(g, u) * (1.0 - smoothstep(0.95, 1.6, reach));
          out.color = float4(float3(0.030, 0.012, 0.004) * dark, dark);
        }
      }
      float4 behind = confettiAt(page, 1, footprint, u);
      out.color = behind + out.color * (1.0 - behind.a);
    }
    float4 before = confettiAt(page, 0, footprint, u);
    if (cover > 0.0) {
      float3 glow = float3(0.0);
      float4 him = float4(shade(eye + dir * t, dir, hit, footprint, u, glow), 1.0) * cover;
      out.color = him + out.color * (1.0 - cover);
      out.glow = float4(min(glow, 4.0) * cover * (1.0 - before.a), 1.0);
    }
    out.color = before + out.color * (1.0 - before.a);
    return out;
  }

  // ---- Final color --------------------------------------------------------

  // The curve film studios use, in Stephen Hill's fit: bright colors keep their hue
  // and roll off to white.
  static float3 film(float3 c) {
    const float3x3 into = float3x3(float3(0.59719, 0.07600, 0.02840), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777));
    const float3x3 out_ = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602));
    c = into * c;
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    return saturate(out_ * c);
  }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    // Average the finer picture down to one pixel, after the film curve, or one bright
    // sample would leave a jagged edge.
    float2 size = float2(scene.get_width(), scene.get_height());
    float detail = size.x / u.resolution.x;
    int n = clamp(int(ceil(detail - 0.05)), 1, 3);
    float4 sum = float4(0.0);
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
      float2 step = ((float2(x, y) + 0.5) / float(n) - 0.5) * detail / size;
      float4 c = scene.sample(smooth, in.uv + step);
      sum += float4(film(c.rgb / max(c.a, 1e-4) * 1.12) * c.a, c.a);
    }
    sum /= float(n * n);
    float3 halo = bloom.sample(smooth, in.uv).rgb * 0.13;
    float edge = 1.0 - smoothstep(0.70, 1.0, max(abs(in.uv.x - 0.5), abs(in.uv.y - 0.5)) * 2.0);
    halo = (1.0 - exp(-halo)) * edge;
    float3 c = 1.0 - (1.0 - sum.rgb) * (1.0 - halo);
    c = encode(saturate(c));
    float paint = max(halo.r, max(halo.g, halo.b));
    float alpha = 1.0 - (1.0 - sum.a) * (1.0 - saturate(paint * 1.4));
    return dithered(c, alpha, in.position.xy);
  }
  """
}
