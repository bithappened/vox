// swift-format-ignore-file

// MARK: - Moving, lighting and drawing a furry figure
//
// Metal source. FurRenderer.swift runs these functions in every frame:
//
//   poseFur    moves every point of every hair with the bones it belongs to
//   shadeFur   lights every point of every hair
//   the rest   draws skin, eyes, nose and hair as the viewer sees them

// swiftlint:disable:next type_body_length
enum FurShader {
  /// The whole source of a figure. `shape` has its body and its colors, `groom` how its hair
  /// grows, and `face` its eyes, nose and tongue and how it makes a face.
  static func source(shape: String, groom: String, face: String) -> String {
    FurTools.source + shape + groom + FurGrowth.source + steps + face
  }

  private static let steps = """
  // Mirrors what ShihTzuPose.bytes writes, field by field.
  struct Uniforms {
    float2 resolution;    // pixels
    float  time;          // seconds
    float  presence;      // 0 gone, 1 full size
    float4 camera;        // yaw, pitch, distance, half the height of the picture
    float4 target;        // xyz of the point it looks at; how high she is off the ground
    float4 bones[45];     // 15 bones, three rows each: a turn, and a move in w
    float4 trailing[45];  // the same bones a moment ago; the tips of the hairs follow these
    float4 gaze;          // x, y; pupil; how wet the eyes are
    float4 face;          // brows up, brows sad, smile, sniffing
    float4 tongue;        // length, bend, to the side, width
    float4 mouth;         // open, breath, wind in x, wind in z
    float4 light;         // strength of the lamp, of the rim light; 0; 0
  };

  // ---- What a figure's face does ------------------------------------------

  // What it does beyond turning: brows, cheeks, nose, and the chest that breathes.
  static float3 expressed(float3 p, uint pair, constant Uniforms &u);
  // A point of the tongue, whose rest is a strip along z.
  static float3 tongueAt(float3 g, constant Uniforms &u, thread float3 &normal);
  // A point of the mouth, which opens.
  static float3 mouthAt(float3 p, constant Uniforms &u);
  // Below 0 inside of a paw's pads. The right side.
  static float padShape(float2 p, bool isHind);

  // ---- Moving -------------------------------------------------------------

  static float3 moved(float3 p, constant float4 *bones, uint bone) {
    constant float4 *m = bones + bone * 3;
    return float3(dot(m[0].xyz, p) + m[0].w, dot(m[1].xyz, p) + m[1].w, dot(m[2].xyz, p) + m[2].w);
  }
  static float3 turned(float3 n, constant float4 *bones, uint bone) {
    constant float4 *m = bones + bone * 3;
    return float3(dot(m[0].xyz, n), dot(m[1].xyz, n), dot(m[2].xyz, n));
  }
  static float3 placed(float3 p, constant float4 *bones, uint pair, float weight) {
    float3 a = moved(p, bones, pair & 255);
    return weight > 0.001 ? mix(a, moved(p, bones, pair >> 8), weight) : a;
  }

  struct Posed { packed_float3 at; packed_half4 color; };
  // FurRenderer.Stride has the same numbers.
  static_assert(sizeof(Strand) == 64 && sizeof(Posed) == 20 && sizeof(Skin) == 64, "sizes differ from FurRenderer");

  kernel void poseFur(device const Strand *strands [[buffer(0)]], device const packed_float3 *points [[buffer(1)]],
                      device Posed *posed [[buffer(2)]], constant Batch &batch [[buffer(3)]],
                      constant Uniforms &u [[buffer(4)]], uint id [[thread_position_in_grid]]) {
    Strand s = strands[id];
    uint first = batch.firstPoint + id * batch.points;
    float3 shift = expressed(float3(points[first]), s.bones, u) - float3(points[first]);
    for (uint j = 0; j < batch.points; j++) {
      float t = float(j) / float(batch.points - 1);
      float3 p = float3(points[first + j]) + shift;
      float weight = mix(s.weight.x, s.weight.y, t);
      float3 now = placed(p, u.bones, s.bones, weight);
      float loose = s.flex * t * t;
      if (loose > 0.0) {
        float3 before = placed(p, u.trailing, s.bones, weight);
        float sway = sin(u.time * 1.7 + s.chance * 1.5 + now.x * 3.0) * 0.5 + sin(u.time * 2.9 + now.y * 4.0) * 0.3;
        now = mix(now, before, loose) + float3(u.mouth.z, 0.0, u.mouth.w) * loose * (1.0 + sway)
            + float3(sway * 0.006, 0.0, sway * 0.004) * loose;
      }
      now.y = max(now.y, u.target.w * 0.0 + 0.004);
      posed[first + j].at = packed_float3(now * u.presence);
    }
  }

  // ---- Light --------------------------------------------------------------

  // The lamp hangs in front of her, up on the left. Two lights behind her draw her outline.
  constant float3 toLamp = float3(-0.4417, 0.6426, 0.6260);
  constant float3 lampColor = float3(1.00, 0.955, 0.885);
  constant float3 toFill = float3(0.7682, 0.1707, 0.6171), fillColor = float3(0.86, 0.90, 1.00);
  constant float3 toRimL = float3(-0.7593, 0.3614, -0.5411), toRimR = float3(0.7736, 0.4157, -0.4783);
  constant float3 rimColor = float3(1.00, 0.98, 0.95);

  static float3 ambient(float3 n) {
    return mix(float3(0.46, 0.38, 0.31), float3(0.68, 0.68, 0.70), n.y * 0.5 + 0.5) * (1.0 + 0.25 * n.z);
  }

  // The lamp's view: x and y across, z the depth, all from 0 to 1.
  static float3 lampView(float3 p) {
    float3 side = normalize(cross(float3(0, 1, 0), toLamp)), up = cross(toLamp, side);
    p -= float3(-0.05, 1.0, 0.0);
    return float3(dot(p, side) / 1.55, dot(p, up) / 1.55, 0.5 - dot(p, toLamp) / 4.0);
  }
  constant float2 dots[8] = { float2(0.35, 0.10), float2(-0.18, 0.42), float2(-0.45, -0.22), float2(0.12, -0.55),
                              float2(0.80, -0.40), float2(0.42, 0.78), float2(-0.75, 0.55), float2(-0.62, -0.74) };
  constexpr sampler nearestShadow(address::clamp_to_edge, filter::nearest);

  // How much of the lamp gets through. Hair lets some light pass, so it gets darker with
  // the depth below the first hair that the light meets.
  static float lampAt(float3 p, float spread, float density, depth2d<float> shadow) {
    float3 q = lampView(p);
    float2 uv = float2(q.x, -q.y) * 0.5 + 0.5;
    float sum = 0.0;
    for (int i = 0; i < 8; i++) {
      float depth = shadow.sample(nearestShadow, uv + dots[i] * spread);
      sum += exp(-density * max(q.z - depth - 0.0022, 0.0));
    }
    return sum / 8.0;
  }

  kernel void shadeFur(device const Strand *strands [[buffer(0)]], device Posed *posed [[buffer(2)]],
                       constant Batch &batch [[buffer(3)]], constant Uniforms &u [[buffer(4)]],
                       constant float4 &eye [[buffer(5)]], depth2d<float> shadow [[texture(0)]],
                       uint id [[thread_position_in_grid]]) {
    Strand s = strands[id];
    uint first = batch.firstPoint + id * batch.points;
    float3 n = mix(turned(float3(s.normal), u.bones, s.bones & 255), turned(float3(s.normal), u.bones, s.bones >> 8), s.weight.x);
    n = normalize(n);
    float3 before = float3(posed[first].at), here = before;
    // Locks that are seen from their inner side, like the far ear's, are lit on that side.
    float3 toViewer = normalize(eye.xyz - here);
    n = normalize(n - toViewer * min(dot(n, toViewer), 0.0) * 1.5);
    for (uint j = 0; j < batch.points; j++) {
      float t = float(j) / float(batch.points - 1);
      float3 next = float3(posed[first + min(j + 1, batch.points - 1)].at);
      float3 line = next - before;
      line /= max(length(line), 1e-5);
      float3 toEye = normalize(eye.xyz - here);
      // A hair is lit like the coat it lies in, and a little like the thin thread it is.
      float3 round = normalize(n * 1.0 + normalize(toEye - line * dot(toEye, line)) * 0.30 + line * 0.25 * t);
      // Light goes around between white hairs, so a white coat stays bright inside.
      float pale = dot(float3(s.root), float3(0.33));
      float deep = mix(mix(0.28, 0.66, pale), 1.0, slope(0.0, 0.70, t)) * mix(s.occlusion, 1.0, 0.25 * t);
      float3 color = mix(float3(s.root), float3(s.tip), slope(0.05, 0.85, t));

      float lamp = lampAt(here, 0.014, mix(52.0, 17.0, pale), shadow);
      float facing = saturate((dot(round, toLamp) + wrap) / (1.0 + wrap));
      float lean = sqrt(max(0.0, 1.0 - dot(line, toLamp) * dot(line, toLamp)));
      float3 lit = lampColor * (facing * mix(0.75, 1.0, lean) * lamp * 1.34 * u.light.x);
      lit += fillColor * saturate((dot(round, toFill) + 0.35) / 1.35) * mix(0.62, 0.26, saturate(pale * 2.2)) * deep;  // stronger on dark hairs, or shade turns them black
      lit += ambient(round) * mix(0.80, 0.36, saturate(pale * 2.2)) * mix(deep, 1.0, 0.35);
      // Light that has gone through several hairs takes on more of their color.
      float3 soft = color * mix(color, float3(1.0), 0.72 + 0.28 * lamp);
      float3 sum = soft * lit * mix(0.62, 1.0, deep);

      // Two highlights along the hair: one from its surface, one from inside it.
      float3 half_ = normalize(toLamp + toEye);
      float along = dot(normalize(line - n * 0.10), half_), inner = dot(normalize(line + n * 0.16), half_);
      float shine = pow(max(0.0, 1.0 - along * along), 45.0), glow = pow(max(0.0, 1.0 - inner * inner), 9.0);
      sum += lampColor * lamp * facing * deep * (0.10 * shine + 0.22 * glow * color) * hairShine;

      // From behind, light comes through the tips.
      float edge = pow(1.0 - saturate(dot(n, toEye)), 2.0) * t * s.occlusion;
      sum += rimColor * color * edge * u.light.y
        * (1.7 * saturate(dot(n, toRimL) + 0.35) + 1.4 * saturate(dot(n, toRimR) + 0.35));
      posed[first + j].color = packed_half4(half4(half3(sum), 1.0h));
      before = here;
      here = next;
    }
  }

  // ---- Drawing ------------------------------------------------------------

  // Mirrors FurRenderer.View.
  struct View {
    float4 eye;           // where the viewer is; w is the share of all hairs that is drawn
    float4 right, up, back;
    float4 lens;          // 1 / half width and 1 / half height at distance 1; the size of a dot; 0
  };

  static float4 onScreen(float3 p, constant View &v) {
    float3 q = p - v.eye.xyz;
    float far = -dot(q, v.back.xyz);
    return float4(dot(q, v.right.xyz) * v.lens.x, dot(q, v.up.xyz) * v.lens.y, (far - 3.0) / 9.0 * far, far);
  }

  // `centroid`: a hair is often thinner than a dot and misses its middle. Colors read there
  // would lie outside of the hair, and sparkle.
  struct HairPoint {
    float4 position [[position]];
    half3 color [[centroid_perspective]];
    half across [[centroid_perspective]];
  };

  vertex HairPoint hairVertex(uint id [[vertex_id]], uint strand [[instance_id]],
                              device const Strand *strands [[buffer(0)]], device const Posed *posed [[buffer(2)]],
                              constant Batch &batch [[buffer(3)]], constant View &v [[buffer(4)]]) {
    uint first = batch.firstPoint + strand * batch.points, j = id / 2, last = batch.points - 1;
    float3 p = float3(posed[first + j].at);
    float3 a = float3(posed[first + (j > 0 ? j - 1 : 0)].at), b = float3(posed[first + min(j + 1, last)].at);
    float t = float(j) / float(last);
    float3 across = cross(b - a, v.eye.xyz - p);
    across /= max(length(across), 1e-6);
    float shape = mix(0.85, 1.0, slope(0.0, 0.3, t)) * (1.0 - 0.82 * pow(t, 2.5));
    float distance_ = dot(v.eye.xyz - p, v.back.xyz);
    // Fewer hairs are thicker. None is thinner than what the picture can show.
    float width = max(strands[strand].width * shape * v.eye.w, v.lens.z * distance_ * 0.85) * step(1e-5, strands[strand].width);
    float side = (id & 1) ? 1.0 : -1.0;
    HairPoint out;
    out.position = onScreen(p + across * side * width * 0.5, v);
    out.color = half3(half4(posed[first + j].color).rgb);
    out.across = half(side);
    return out;
  }
  fragment half4 hairFragment(HairPoint in [[stage_in]]) {
    return half4(in.color * (1.0h + 0.3h * half(hairRelief) - half(hairRelief) * in.across * in.across), 1.0h);
  }

  vertex float4 hairShadowVertex(uint id [[vertex_id]], uint strand [[instance_id]],
                                 device const Strand *strands [[buffer(0)]], device const Posed *posed [[buffer(2)]],
                                 constant Batch &batch [[buffer(3)]]) {
    // Every other hair is enough for a shadow, if it is twice as wide.
    strand *= 2;
    uint first = batch.firstPoint + strand * batch.points, j = id / 2, last = batch.points - 1;
    float3 p = float3(posed[first + j].at);
    float3 a = float3(posed[first + (j > 0 ? j - 1 : 0)].at), b = float3(posed[first + min(j + 1, last)].at);
    float3 across = cross(b - a, toLamp);
    across /= max(length(across), 1e-6);
    float width = max(strands[strand].width * 2.0, 0.0034) * step(1e-5, strands[strand].width);
    return float4(lampView(p + across * ((id & 1) ? 0.5 : -0.5) * width), 1.0);
  }

  // ---- Skin, eyes, nose, mouth --------------------------------------------

  struct SkinPoint {
    float4 position [[position]];
    float3 at [[centroid_perspective]], rest [[centroid_perspective]];
    float3 normal [[centroid_perspective]], color [[centroid_perspective]];
    float2 grid [[centroid_perspective]];
    float occlusion [[centroid_perspective]];
    uint part [[flat]];
    uint side [[flat]];
  };

  static float3 skinPlace(Skin s, constant Uniforms &u, thread float3 &normal) {
    float3 p = float3(s.at);
    normal = float3(s.normal);
    if (s.part == uint(tonguePart)) {
      p = tongueAt(p, u, normal);
      normal = turned(normal, u.bones, headBone);
      return moved(p, u.bones, headBone) * u.presence;
    }
    if (s.part == uint(mouthPart)) p = mouthAt(p, u);
    if (s.part != uint(eyePart)) p = expressed(p, s.bones, u);
    normal = normalize(mix(turned(normal, u.bones, s.bones & 255), turned(normal, u.bones, s.bones >> 8), s.weight));
    return placed(p, u.bones, s.bones, s.weight) * u.presence;
  }

  vertex SkinPoint skinVertex(uint id [[vertex_id]], device const Skin *skins [[buffer(0)]],
                              constant Uniforms &u [[buffer(1)]], constant View &v [[buffer(4)]]) {
    Skin s = skins[id];
    SkinPoint out;
    out.at = skinPlace(s, u, out.normal);
    out.position = onScreen(out.at, v);
    out.rest = float3(s.at);
    out.color = float3(s.color);
    out.grid = s.grid;
    out.occlusion = s.occlusion;
    out.part = s.part;
    out.side = s.side;
    return out;
  }
  vertex float4 skinShadowVertex(uint id [[vertex_id]], device const Skin *skins [[buffer(0)]],
                                 constant Uniforms &u [[buffer(1)]]) {
    float3 n;
    return float4(lampView(skinPlace(skins[id], u, n)), 1.0);
  }

  // What the wet parts of her reflect: a window on the side of the lamp, a smaller light
  // on the other side, and the floor.
  static float window(float3 r, float3 at, float2 size, float soft) {
    float3 side = normalize(cross(float3(0, 1, 0), at)), up = cross(at, side);
    float2 q = float2(dot(r, side), dot(r, up)) / max(dot(r, at), 1e-3);
    float2 d = abs(q) - size + 0.05;
    float edge = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - 0.05;
    return (1.0 - slope(-soft, soft, edge)) * step(0.0, dot(r, at));
  }
  static float3 room(float3 r, float soft) {
    float3 c = mix(float3(0.10, 0.075, 0.055), float3(0.20, 0.23, 0.28), slope(-0.25, 0.5, r.y));
    c += float3(1.0, 0.97, 0.92) * 9.0 * window(r, normalize(float3(-0.46, 0.60, 0.66)), float2(0.27, 0.33), soft);
    c += float3(0.85, 0.93, 1.0) * 2.2 * window(r, normalize(float3(0.75, 0.30, 0.58)), float2(0.13, 0.30), soft);
    return c + float3(0.95, 0.80, 0.62) * 0.30 * slope(-0.35, -0.85, r.y);
  }

  static float3 eyeColor(SkinPoint in, float3 toEye, constant Uniforms &u);
  static float3 noseColor(SkinPoint in, float3 toEye, float lamp, constant Uniforms &u);

  fragment float4 skinFragment(SkinPoint in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                               constant View &v [[buffer(4)]], depth2d<float> shadow [[texture(0)]]) {
    float3 toEye = normalize(v.eye.xyz - in.at), n = normalize(in.normal);
    in.normal = n;
    if (in.part == uint(eyePart)) return float4(eyeColor(in, toEye, u), 1.0);
    float lamp = lampAt(in.at, 0.012, in.part < uint(eyePart) ? 14.0 : 60.0, shadow);
    if (in.part == uint(nosePart)) return float4(noseColor(in, toEye, lamp, u), 1.0);
    if (in.part == uint(tonguePart)) {
      float3 pink = mix(float3(0.50, 0.105, 0.115), float3(0.68, 0.190, 0.200), slope(0.1, 1.0, in.grid.y));
      pink *= 0.70 + 0.30 * slope(0.0, 0.22, abs(cos(in.grid.x * 6.2831853)));
      pink *= slope(-0.05, 0.40, in.grid.y);
      float facing = saturate(dot(n, toLamp) * 0.65 + 0.35);
      float3 half_ = normalize(toLamp + toEye);
      return float4(pink * (lampColor * facing * 1.9 * (0.35 + 0.65 * lamp) + ambient(n) * 0.75)
                    + 0.30 * pow(saturate(dot(n, half_)), 34.0) * (0.3 + 0.7 * lamp), 1.0);
    }
    if (in.part == uint(mouthPart)) {
      float inside = slope(0.0, 0.7, u.mouth.x);
      float3 color = mix(float3(0.014, 0.010, 0.009), float3(0.055, 0.012, 0.012), inside);
      float3 half_ = normalize(toLamp + toEye);
      return float4(color * 1.4 + 0.05 * pow(saturate(dot(n, half_)), 20.0) * (1.0 - inside), 1.0);
    }
    // Skin below hair: only seen where the coat is thin.
    float3 color = in.color * 0.80;
    float3 lit = lampColor * saturate(dot(n, toLamp) * 0.8 + 0.2) * lamp * 1.5 + ambient(n) * 0.5;
    if (in.rest.y < 0.09 && in.part >= uint(legPart) && in.part <= uint(hindPart)) {
      // The pads: one large cushion and four small ones, black and dry.
      float3 q = float3(abs(in.rest.x), in.rest.yz);
      bool isHind = in.part == uint(hindPart);
      float pad = padShape(q.xz, isHind);
      float black = (1.0 - slope(-0.12, 0.10, pad)) * slope(0.050, 0.036, in.rest.y);
      color = mix(color, float3(0.030, 0.024, 0.023), black);
      lit += black * 0.8 * pow(saturate(dot(n, normalize(toLamp + toEye))), 8.0);
    }
    if (in.part == uint(lidPart) || in.part == uint(underPart)) {
      // Dark and moist at the rim.
      float rim = slope(0.84, 0.93, in.grid.y) * slope(-0.01, 0.01, in.rest.z - eyeAt.z);
      color = mix(color * 0.8, float3(0.012, 0.009, 0.008), rim);
      float3 half_ = normalize(toLamp + toEye);
      return float4(color * lit + rim * 0.10 * pow(saturate(dot(n, half_)), 30.0), 1.0);
    }
    return float4(color * lit * mix(0.45, 1.0, in.occlusion), 1.0);
  }

  // ---- The floor ----------------------------------------------------------

  struct FloorPoint { float4 position [[position]]; float2 page; };

  vertex FloorPoint floorVertex(uint id [[vertex_id]]) {
    float2 corner = float2((id << 1) & 2, id & 2) * 2.0 - 1.0;
    return { float4(corner, 0.9999, 1.0), corner };
  }
  // Her shadow on the desk: what the lamp doesn't reach, and the dark where she touches it.
  fragment float4 floorFragment(FloorPoint in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                                constant View &v [[buffer(4)]], depth2d<float> shadow [[texture(0)]]) {
    float3 ray = normalize(v.right.xyz * in.page.x / v.lens.x + v.up.xyz * in.page.y / v.lens.y - v.back.xyz);
    if (ray.y > -0.001) discard_fragment();
    float3 g = v.eye.xyz - ray * (v.eye.y / ray.y);
    float3 q = g / max(u.presence, 0.05);
    float reach = length((q.xz - float2(-0.12, -0.10)) * float2(0.92, 1.0));
    if (reach > 1.5) discard_fragment();
    float blocked = 0.0;
    float3 l = lampView(g);
    float2 uv = float2(l.x, -l.y) * 0.5 + 0.5;
    float turn = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715)))) * 6.2831853;
    float2x2 spin = float2x2(cos(turn), sin(turn), -sin(turn), cos(turn));
    for (int i = 0; i < 8; i++) for (int k = 1; k <= 2; k++) {
      float depth = shadow.sample(nearestShadow, uv + spin * dots[i] * 0.045 * float(k));
      blocked += depth < l.z - 0.004 ? 1.0 / 16.0 : 0.0;
    }
    float height = u.target.w;
    float open = 1.0 - 0.34 * blocked * slope(1.45, 0.75, reach);
    float2 under = (q.xz - float2(0.0, 0.02)) / float2(0.62, 0.50);
    open *= 1.0 - 0.50 * exp(-pow(dot(under, under), 1.4)) / (1.0 + 4.0 * height);
    float2 tail = (q.xz - tailRest) / float2(0.30, 0.34);
    open *= 1.0 - 0.34 * exp(-dot(tail, tail)) / (1.0 + 4.0 * height);
    float dark = (1.0 - open) * slope(1.5, 1.0, reach);
    return float4(float3(0.028, 0.016, 0.010) * dark, dark);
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
    float2 size = float2(scene.get_width(), scene.get_height());
    float detail = size.x / u.resolution.x;
    int n = clamp(int(ceil(detail - 0.05)), 1, 3);
    float4 sum = float4(0.0);
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
      float2 step = ((float2(x, y) + 0.5) / float(n) - 0.5) * detail / size;
      float4 c = scene.sample(smooth, in.uv + step);
      sum += float4(film(c.rgb / max(c.a, 1e-4)) * c.a, c.a);
    }
    sum /= float(n * n);
    // The screen mixes a half covered dot with the page after encoding, so her color is
    // encoded first. The other way around every fine hair would glow.
    float3 c = encode(saturate(sum.rgb / max(sum.a, 1e-4))) * sum.a;
    return dithered(c, sum.a, in.position.xy);
  }
  """
}
