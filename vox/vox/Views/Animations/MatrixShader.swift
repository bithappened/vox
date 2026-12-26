import Foundation
import Metal

enum MatrixShader {
  /// Typeset once. All the letters in the rain come from this fixed alphabet.
  static func alphabet(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
    let rows = [
      "アイウエオカキク", "ケコサシスセソタ", "チツテトナニヌネ", "ノハヒフヘホマミ",
      "ムメモヤユヨラリ", "ルレロワヲンヌシ", "01234567", "89+=<>:#"
    ]
    return Print.texture(device, queue, size: CGSize(width: 8, height: 8), pixels: 512) { sheet in
      for (row, letters) in rows.enumerated() {
        for (column, letter) in letters.enumerated() {
          let center = CGPoint(x: CGFloat(column) - 3.5, y: 3.5 - CGFloat(row))
          sheet.text(String(letter), font: row < 6 ? "HiraginoSans-W6" : "Menlo-Bold",
                     size: row < 6 ? 0.88 : 1.02, at: center, .black)
        }
      }
    }
  }

  static let source = """
  struct Uniforms {
    float2 resolution;
    float opacity, scale;
    float2 angle;
    float lift, rain;
    float light, voice, turn, flash;
    float listening, working, done, fault;
    float fillsDisplay, motion, entrance, crest;
    float levels[8];
  };

  struct Scene {
    float4 color [[color(0)]];
    float4 glow [[color(1)]];
  };

  static float hash(float2 p) {
    float3 v = fract(p.xyx * float3(0.1031, 0.1030, 0.0973));
    v += dot(v, v.yzx + 33.33);
    return fract((v.x + v.y) * v.z);
  }

  static float sq(float x) { return x * x; }
  static float soft(float x, float w) { return exp2(-sq(x / w)); }

  constexpr sampler letters(filter::linear, mip_filter::linear, address::clamp_to_edge);

  // Each column writes a new character as its bright tip passes. The previous
  // one fades in place. Each layer has its own spacing, speed and depth of field.
  static float3 stream(float2 p, float layer, float time, float lod, float3 ink,
                       texture2d<float> atlas) {
    float2 cell = p * float2(8.5, 6.5) * (1.0 + 0.24 * layer);
    float column = floor(cell.x + 0.5);
    float seed = hash(float2(column, 17.0 * layer + 2.0));
    float period = 13.0 + 14.0 * hash(float2(seed, 73.0));
    float fall = (5.0 + 8.0 * seed) * time;
    cell += float2(0.5, seed * 43.0 - fall * 0.13);
    float2 id = floor(cell);
    float lap = (0.87 * fall - id.y + 0.34) / period;
    float age = fract(lap) * period;
    float random = hash(id + float2(7.0 * layer, floor(lap) * 13.0));
    float glyph = floor(64.0 * random);
    float2 tile = float2(fmod(glyph, 8.0), floor(glyph / 8.0));
    float coverage = atlas.sample(letters, (tile + fract(cell)) * 0.125, level(lod + layer * 0.67)).r;
    float lead = soft(age - 0.60, 0.49);
    float trail = exp2(-0.44 * age) * (0.48 + 1.85 * hash(id.yx + 1.9));
    float edge = smoothstep(0.0, 0.33, age) * (1.0 - smoothstep(0.72, 0.99, age / period));
    float3 hot = mix(ink, float3(0.83, 1.0, 0.88), 0.66 * lead);
    float brightness = (0.48 + 0.85 * seed) * (trail + 4.5 * lead);
    float core = soft(fract(cell.x) - 0.5, 0.31);
    // The trail crosses cell boundaries, so give it a continuous age.
    float behind = period * fract((fall - cell.y + 0.84) / period);
    float streak = core * exp2(-behind * 0.5) * smoothstep(0.0, 0.55, behind);
    return hot * coverage * brightness * edge + ink * streak * 0.071;
  }

  """ + MatrixRain.source + """

  // A band just inside the glass runs around the edge of each face. Two
  // highlights chase each other during transcription, then the band settles.
  static float bandLight(float2 q, constant Uniforms &u) {
    float angle = atan2(q.y, q.x);
    float chase = pow(saturate(0.5 + 0.5 * cos(2.0 * (angle - u.turn))), 6.0);
    float pulse = soft(q.y + 1.28 - 2.56 * u.crest, 0.30) * u.flash * u.motion;
    float broken = smoothstep(-0.2, 0.3, cos(angle * 5.0));
    return 0.08 + 0.24 * u.voice + 2.8 * u.working * chase + 0.6 * u.done
      + 3.0 * pulse + 0.38 * u.fault * broken;
  }

  // Long soft boxes above the cube and a cooler strip behind it. On the bevel
  // reflection changes direction fast enough to turn a panel into a hairline.
  static float3 studio(float3 r) {
    float3 sky = mix(float3(0.008, 0.009, 0.022), float3(0.16, 0.22, 0.29), smoothstep(0.05, 0.93, r.y));
    float window = soft(r.y - 0.66 + 0.19 * r.x, 0.18) * smoothstep(-0.2, 0.85, -r.x);
    float rim = soft(r.z + 0.62, 0.16) * smoothstep(-0.22, 0.40, r.y + 0.2);
    float strip = soft(r.x - 0.75 + 0.18 * r.y, 0.075) * smoothstep(-0.6, 0.55, r.y);
    float bounce = soft(r.y + 0.83, 0.09) * soft(r.x + 0.32, 0.55);
    return sky + float3(0.88, 1, 1) * (5.0 * window + 2.0 * strip)
      + float3(0.54, 0.94, 1.0) * (3.7 * rim + 1.4 * bounce);
  }

  // The ray starts at the box containing the rounded glass. Only the last
  // fraction near an edge needs distance steps.
  static float hitGlass(float3 eye, float3 ray, thread float3 &p, thread float3 &n) {
    float3 near = (1.0 - eye) / ray;
    float3 far = (-1.0 - eye) / ray;
    float3 entry = min(near, far), exit = max(near, far);
    float t = max(entry.x, max(entry.y, entry.z));
    float end = min(exit.x, min(exit.y, exit.z));
    if (t >= end) return 0.0;
    for (int i = 0; i < 10; i++) {
      p = eye + ray * t;
      float3 delta = p - clamp(p, -0.904, 0.904);
      float d = length(delta) - 0.096;
      if (d < 0.00003) {
        n = normalize(delta);
        return 1.0;
      }
      // Step to the tangent plane. A distance step alone leaves holes
      // where a ray grazes the long, nearly horizontal edges.
      float approach = dot(-ray, normalize(delta));
      if (approach <= 0.0) break;
      t += d / approach;
      if (t >= end) break;
    }
    return 0.0;
  }

  // In local coordinates z points into the glass, y down the face.
  static float3 face(float3 p, float3 n) {
    if (n.y > max(n.z, n.x)) return float3(p.x, p.z, -p.y);
    if (n.x > n.z) return float3(-p.z, -p.y, -p.x);
    return float3(p.x, -p.y, -p.z);
  }

  static Scene glass(float3 p, float3 n, float3 ray, constant Uniforms &u, float lod,
                     texture2d<float> atlas) {
    float3 q = face(p, n);
    float3 refraction = face(refract(ray, n, 0.68), n);
    float2 slope = refraction.xy / max(0.1, refraction.z);
    float top = smoothstep(0.6, 0.95, n.y);
    float side = smoothstep(0.6, 0.95, n.x);
    float front = smoothstep(0.6, 0.95, n.z);
    float border = 1.0 - max(abs(q.x), abs(q.y));
    float3 ink = mix(float3(0.012, 1.0, 0.145), float3(0.008, 0.94, 0.55), u.working);
    ink = mix(ink, float3(1.0, 0.078, 0.012), u.fault);
    float power = u.light * (0.57 + 0.24 * u.voice + 0.26 * u.working + 0.60 * u.flash);
    float2 plate = q.xy + 0.054 * slope;
    float3 code = 0.0;
    for (int i = 0; i < 5; i++) {
      float depth = 0.10 + 0.19 * float(i);
      float2 at = q.xy + depth * slope;
      float inside = 1.0 - smoothstep(0.86, 0.955, max(abs(at.x), abs(at.y)));
      float2 offset = float2(3.25 * side + 7.0 * top, 0.0);
      float3 layer = stream(at + offset, float(i), u.rain, lod, ink, atlas);
      code += layer * inside * exp2(-2.20 * float(i));
    }
    // Each syllable brightens the streams in turn, from the center out.
    int column = min(7, int(round(abs(plate.x) * 8.5)));
    float word = u.levels[column] * u.listening;
    float mask = 1.0 + (0.4 + 1.05 * u.motion) * word;
    float inset = smoothstep(0.092, 0.148, border);
    float3 light = code * (0.0015 + power) * mask * (1.0 - 0.51 * side - 0.83 * top) * inset;
    float crest = soft(q.y + 1.3 - 2.6 * u.crest, 0.35) * u.flash * u.motion;
    light += light.g * float3(0.76, 1.0, 0.83) * crest * 1.36;

    float3 body = float3(0.0008, 0.001, 0.003) + ink * (0.0006 + 0.001 * power);
    body += ink * (0.001 + power * 0.008) * soft(q.y - 0.7, 0.32);
    float bevel = 1.0 - smoothstep(0.06, 0.105, border);
    float fresnel = 0.046 + 0.95 * pow(1.0 - saturate(dot(n, -ray)), 5.0);
    float3 reflection = studio(reflect(ray, n));
    float shine = q.x + 0.43 * q.y + 0.47 + 2.6 * (u.angle.x - 0.43);
    float pane = 0.044 * soft(shine, 0.39) + 0.09 * soft(shine + 0.45, 0.014);
    pane *= smoothstep(-0.42, 0.96, -q.y) * (1.0 - bevel);
    // The inside of the bevel picks up a second, narrower reflection.
    float band = soft(border - 0.066, 0.006) + 0.22 * soft(border - 0.054, 0.002);
    float catchLight = soft(shine + 0.14, 0.32) + soft(shine - 1.5, 0.24);
    body += float3(0.44, 0.86, 0.95) * band * (0.051 + 0.49 * catchLight);
    reflection += float3(0.70, 1.0, 0.96) * pane * (2.0 + 21.0 * top);
    body += reflection * fresnel * (0.35 - 0.22 * top + 2.6 * bevel);
    float rim = soft(border - 0.105, 0.008) + 0.45 * soft(border - 0.078, 0.004);
    float edge = 0.12 + 0.88 * sq(sin(4.0 * q.x + 2.7 * q.y + 0.7));
    float flare = soft(q.x + 0.8, 0.18) * soft(q.y + 0.92, 0.049);
    body += float3(0.63, 0.91, 1.0) * flare * (1.3 + 2.0 * u.flash) * front;
    light += ink * (0.10 + power) * edge * (0.40 * rim + 0.040 * bevel);
    light += ink * power * soft(q.y - 0.88, 0.025) * soft(q.x, 0.76) * (0.8 - 0.75 * top);
    float track = soft(border - 0.099, 0.008) + 0.16 * soft(border - 0.096, 0.027);
    light += (ink + 0.2 * u.done) * track * bandLight(q.xy, u) * u.light;
    Scene result;
    result.color = float4(body + light * (1.0 - fresnel * 0.72), 1.0);
    result.glow = float4(light + max(body - 0.5, 0.0), 1.0);
    return result;
  }

  fragment Scene sceneFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                               texture2d<float> atlas [[texture(0)]]) {
    if (u.fillsDisplay > 0.5) return digitalRain(in.uv, u, atlas);
    float2 screen = (in.uv - 0.5) * float2(3.69, -3.44);
    float2 view = (screen - float2(0.0, 0.095 + u.lift)) / u.scale;
    float2 s = sin(u.angle), c = cos(u.angle);
    float3 toward = float3(s.x * c.y, s.y, c.x * c.y);
    float3 right = float3(c.x, 0, -s.x);
    float3 up = cross(toward, right);
    float3 eye = toward * 8.8;
    float3 ray = normalize(view.x * right + view.y * up - eye);
    float3 p, n;
    if (hitGlass(eye, ray, p, n) > 0.0) {
      float lod = max(0.0, log2(64.0 * 8.5 * 3.44 / u.resolution.y) - 0.72);
      return glass(p, n, ray, u, lod, atlas);
    }

    float shadow = soft(screen.x, 0.78) * soft(screen.y + 1.397, 0.096);
    float pool = soft(screen.x + 0.05, 0.66) * soft(screen.y + 1.389, 0.055);
    float focus = screen.x - 0.84 * (c.x - s.x);
    pool *= 0.62 + soft(focus, 0.28) + 1.5 * soft(focus, 0.096);
    float3 tint = mix(float3(0.01, 1.0, 0.25), float3(1.0, 0.18, 0.02), u.fault);
    float3 spill = tint * (0.035 + 0.027 * u.voice + 0.06 * u.flash) * pool * u.light;
    Scene floor;
    floor.color = float4(spill, shadow * 0.51);
    floor.glow = float4(spill, 1.0);
    return floor;
  }

  fragment float4 finishFragment(Quad in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    float factor = float(scene.get_width()) / u.resolution.x;
    int taps = clamp(int(ceil(factor - 0.05)), 1, 3);
    float4 sum = 0.0;
    for (int y = 0; y < taps; y++) for (int x = 0; x < taps; x++) {
      float2 offset = ((float2(x, y) + 0.5) / float(taps) - 0.5) / u.resolution;
      float4 pixel = scene.sample(smooth, in.uv + offset);
      sum += float4(1.0 - exp(-pixel.rgb), pixel.a);
    }
    sum /= float(taps * taps);
    float edge = 1.0 - smoothstep(0.438, 0.49, max(abs(in.uv.x - 0.5), abs(in.uv.y - 0.5)));
    if (u.fillsDisplay > 0.5) edge = 1.0;
    float3 glow = bloom.sample(smooth, in.uv).rgb * (u.fillsDisplay > 0.5 ? 0.072 : 0.043);
    float3 color = encode(saturate(1.0 - (1.0 - sum.rgb) * exp(-glow)));
    float alpha = max(sum.a, max(color.r, max(color.g, color.b)));
    return dithered(color, alpha, in.position.xy) * edge * u.opacity;
  }
  """
}
