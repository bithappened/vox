/// The Full Screen scene uses the cube's alphabet, voice history and clock.
/// It has no glass, shadow or transparent margin.
enum MatrixRain {
  static let source = """

  // Rain in several planes. Each stream writes its own symbols into fixed
  // cells. Only the leading light runs down the column at full speed.
  static float3 cascade(float2 uv, float rows, float depth, float lod,
                        constant Uniforms &u, texture2d<float> atlas) {
    float2 cell = (uv - 0.5) * float2(1.48 * u.resolution.x / u.resolution.y, 1) * rows;
    float column = floor(cell.x);
    float2 key = float2(column + 91.0, 36.0 + depth * 21.0);
    float seed = hash(key);
    float length = 12.0 + 24.0 * hash(key.yx - 8.0);
    float spacing = length + 9.0 + 23.0 * hash(key + 5.0);
    float speed = 8.0 + 14.0 * seed;
    float fall = u.rain * speed;
    cell.y += 64.0 * hash(key - 12.0) - fall * (0.032 + 0.06 * seed);
    float2 id = floor(cell);
    float lap = ((0.968 - 0.06 * seed) * fall - id.y) / spacing;
    float age = fract(lap) * spacing;
    float random = hash(id + float2(depth * 17.0, 11.0 * floor(lap)));
    float glyph = floor(64.0 * random);
    float2 tile = float2(fmod(glyph, 8.0), floor(glyph / 8.0));
    float2 local = fract(cell);
    float ink = atlas.sample(letters, (tile + local) * 0.125, level(lod)).r;
    float head = soft(age - 0.70, 0.59);
    float tail = pow(saturate(1.0 - age / length), 2.5);
    float write = smoothstep(0.0, 0.38, age);
    float bright = sq(hash(key + 0.7)) * 0.89 + 0.11;
    float variation = 0.22 + 1.3 * sq(hash(id.yx + depth));
    float3 green = mix(float3(0.003, 0.86, 0.048), float3(0.028, 1.0, 0.32), seed * seed);
    float3 tip = mix(green, float3(0.64, 1.0, 0.78), 0.88 * head);
    float3 c = tip * ink * write * (tail * variation + 3.65 * head);
    float behind = spacing * fract(lap + (0.5 - local.y) / spacing);
    c += green * soft(local.x - 0.5, 0.32) * 0.037 * smoothstep(0.0, 0.5, behind) * exp2(-0.30 * behind);

    // A word passes through neighboring streams as a change in their light.
    float delay = 7.0 * abs(sin(column * 0.13 + depth * 3.0));
    float voice = mix(u.levels[int(delay)], u.levels[min(7, int(delay) + 1)], fract(delay));
    float gain = 0.79 + 1.35 * voice * u.listening * (0.26 + 0.74 * u.motion);
    float curtain = smoothstep(-0.4, 0.0, u.entrance * 1.5 - uv.y - seed * 0.45);
    gain *= mix(1.0, curtain, u.motion);
    // There are only a few large streams close to the viewer.
    if (depth < 0.0) bright *= smoothstep(0.74, 0.96, hash(key + 6.0));
    return c * bright * gain;
  }

  static Scene digitalRain(float2 uv, constant Uniforms &u, texture2d<float> atlas) {
    float rows = clamp(u.resolution.y / 40.0, 22.0, 45.0);
    float lod = max(0.0, log2(64.0 * rows / u.resolution.y));
    float3 rain = cascade(uv, rows * 2.10, 2.0, lod + 1.82, u, atlas) * 0.041;
    rain += cascade(uv, rows * 1.42, 1.0, lod + 0.85, u, atlas) * 0.14;
    rain += cascade(uv, rows, 0.0, lod, u, atlas);
    rain += cascade(uv, rows * 0.61, -1.0, lod + 1.38, u, atlas) * 0.97;

    // During transcription, a wave of light travels against the falling code.
    float front = fract(uv.y + u.turn * 0.128 + 0.024 * sin(uv.x * 6.28));
    float scan = soft(front - 0.5, 0.056) * u.working;
    float pulse = soft(uv.y + 0.12 - u.crest * 1.24, 0.17) * u.flash;
    float3 color = mix(rain, rain.g * float3(0.012, 0.91, 0.40), 0.74 * u.working);
    color += rain.g * (float3(0.13, 1.30, 0.72) * scan + float3(0.53, 1.1, 0.6) * pulse) * u.motion;
    color = mix(color, rain.g * float3(0.85, 0.19, 0.017), u.fault);
    color *= (0.035 + 0.965 * u.light) * (1.0 - 0.49 * dot(uv - 0.5, uv - 0.5));
    Scene result;
    result.color = float4(color + float3(0.00035, 0.00120, 0.00074), 1.0);
    result.glow = float4(color, 1.0);
    return result;
  }

  """
}
