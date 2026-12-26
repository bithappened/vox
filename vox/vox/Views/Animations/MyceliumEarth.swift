// swift-format-ignore-file

import Metal
import simd

// MARK: - Textures
//
// Everything about the block that never changes is worked out once by the GPU, when the
// style is first used: the grain of moss and earth, the stones and roots in the cut
// faces, and the networks. The picture then reads it back.

enum MyceliumEarth {
  /// The textures in the order in which the shader's `sceneFragment` takes them.
  static func textures(_ device: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue) -> [MTLTexture?] {
    guard let buffer = queue.makeCommandBuffer() else { return [nil] }
    let networks = MyceliumNetwork.all
    let grain = volume(device, side: 64)
    let earth = flat(device, .rgba16Unorm, 1536, 408, mipmapped: true)
    let moss = flat(device, .rg16Unorm, 256, 256)
    let threads = flat(device, .rgba16Unorm, 1024, 272, slices: networks.count)
    let glow = flat(device, .rgba16Unorm, 256, 68, slices: networks.count)

    run("makeGrain", library, buffer, into: [grain])
    run("makeEarth", library, buffer, into: [earth])
    run("makeMoss", library, buffer, into: [moss])
    for (slice, network) in networks.enumerated() {
      run("makeThreads", library, buffer, into: [threads, glow], pieces: network.pieces, slice: slice)
    }
    if let blit = buffer.makeBlitCommandEncoder() {
      for texture in [grain, earth] { texture.map(blit.generateMipmaps(for:)) }
      blit.endEncoding()
    }
    buffer.commit()
    return [grain, earth, moss, threads, glow]
  }

  private static func flat(
    _ device: MTLDevice, _ format: MTLPixelFormat, _ width: Int, _ height: Int, slices: Int = 0,
    mipmapped: Bool = false
  ) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: format, width: width, height: height, mipmapped: mipmapped)
    if slices > 0 { (descriptor.textureType, descriptor.arrayLength) = (.type2DArray, slices) }
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    return device.makeTexture(descriptor: descriptor)
  }

  private static func volume(_ device: MTLDevice, side: Int) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor()
    descriptor.textureType = .type3D
    descriptor.pixelFormat = .rgba8Unorm
    (descriptor.width, descriptor.height, descriptor.depth) = (side, side, side)
    descriptor.mipmapLevelCount = 5
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    return device.makeTexture(descriptor: descriptor)
  }

  private static func run(
    _ name: String, _ library: MTLLibrary, _ buffer: MTLCommandBuffer, into targets: [MTLTexture?],
    pieces: [MyceliumNetwork.Piece] = [], slice: Int = 0
  ) {
    guard let target = targets.first ?? nil, let function = library.makeFunction(name: name),
      let pipeline = try? library.device.makeComputePipelineState(function: function),
      let compute = buffer.makeComputeCommandEncoder()
    else { return }
    compute.setComputePipelineState(pipeline)
    for (index, texture) in targets.enumerated() { compute.setTexture(texture, index: index) }
    if !pieces.isEmpty {
      var counts = SIMD2<UInt32>(UInt32(pieces.count), UInt32(slice))
      let list = library.device.makeBuffer(
        bytes: pieces, length: pieces.count * MemoryLayout<MyceliumNetwork.Piece>.stride)
      compute.setBuffer(list, offset: 0, index: 0)
      compute.setBytes(&counts, length: MemoryLayout.size(ofValue: counts), index: 1)
    }
    let width = pipeline.threadExecutionWidth
    let group = target.depth > 1 ? MTLSize(width: 4, height: 4, depth: 4)
      : MTLSize(width: width, height: pipeline.maxTotalThreadsPerThreadgroup / width, depth: 1)
    compute.dispatchThreads(
      MTLSize(width: target.width, height: target.height, depth: target.depth), threadsPerThreadgroup: group)
    compute.endEncoding()
  }
}

// MARK: - Kernels

extension MyceliumEarth {
  static let source = """
  // ---- Chance -------------------------------------------------------------

  // Whole numbers only. A sine of a large number comes out different on every GPU.
  static uint scramble(uint x) {
    x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
    return x;
  }
  static float3 chance3(int3 cell, uint seed) {
    uint h = scramble(uint(cell.x) + scramble(uint(cell.y) + scramble(uint(cell.z) + seed * 7919u)));
    uint i = scramble(h + 1u), j = scramble(h + 2u);
    return float3(h >> 8, i >> 8, j >> 8) / 16777216.0;
  }
  static int3 around(int3 cell, int period) { return ((cell % period) + period) % period; }

  // Smooth noise that repeats after `period` cells.
  static float cloud(float3 p, int period, uint seed) {
    int3 cell = int3(floor(p));
    float3 f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float sum = 0.0;
    for (int i = 0; i < 8; i++) {
      int3 corner = int3(i & 1, (i >> 1) & 1, i >> 2);
      float3 w = mix(1.0 - f, f, float3(corner));
      sum += w.x * w.y * w.z * chance3(around(cell + corner, period), seed).x;
    }
    return sum;
  }
  static float clouds(float3 p, int period, uint seed, int octaves) {
    float sum = 0.0, weight = 0.5, total = 0.0;
    for (int i = 0; i < octaves; i++) {
      sum += weight * cloud(p, period, seed + uint(i));
      total += weight; weight *= 0.55; p *= 2.0; period *= 2;
    }
    return sum / total;
  }

  // Round little cushions, packed: 1 in the middle of one, 0 in the creases.
  static float cushions(float3 p, int period, uint seed) {
    int3 cell = int3(floor(p));
    float nearest = 9.0;
    for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      int3 c = cell + int3(x, y, z);
      float3 seedAt = chance3(around(c, period), seed) * 0.86 + 0.07;
      float3 way = float3(c) + seedAt - p;
      nearest = min(nearest, dot(way, way));
    }
    return saturate(1.0 - nearest * 1.15);
  }

  kernel void makeGrain(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 p = (float3(id) + 0.5) / float(out.get_width());
    out.write(float4(cushions(p * 8.0, 8, 1), clouds(p * 4.0, 4, 20, 4), cushions(p * 16.0, 16, 2), cloud(p * 32.0, 32, 40)), id);
  }

  // The top of the moss: a hill behind the middle, and soft cushions all over it.
  kernel void makeMoss(texture2d<float, access::write> out [[texture(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 p = (float2(id) + 0.5) / float(out.get_width()) * 2.4 - 1.2;
    float3 q = float3(p, 0.35);
    float bend = clouds(q * 1.3 + 9.0, 64, 70, 2) - 0.5;
    float big = cushions(q * 2.1 + 20.0 + 0.5 * bend, 64, 71), small_ = cushions(q * 4.4 + 40.0 + 0.6 * bend, 64, 72);
    float hill = exp(-dot(p - float2(-0.12, -0.16), p - float2(-0.12, -0.16)) / 0.42);
    float edge = smoothstep(1.02, 0.70, max(abs(p.x), abs(p.y)));
    float height = (0.46 * hill + 0.40 * big + 0.20 * small_) * mix(0.35, 1.0, edge);
    out.write(float4(saturate(height), clouds(q * 2.4 + 5.0, 64, 80, 3), 0.0, 1.0), id);
  }

  // ---- The cut faces ------------------------------------------------------

  static float along(float2 p, float2 a, float2 b, thread float &h) {
    float2 pa = p - a, ba = b - a;
    h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-9));
    return length(pa - ba * h);
  }

  // A root as a bent tube that lies half in the earth: x is its distance, y its
  // thickness there, z how far along it is.
  static float3 root(float2 p, float2 a, float2 b, float2 c, float thick, float thin) {
    float3 best = float3(9.0, 0.0, 0.0);
    float2 last = a;
    for (int i = 1; i <= 20; i++) {
      float t = float(i) / 20.0;
      float2 at = mix(mix(a, b, t), mix(b, c, t), t);
      at += 0.016 * float2(sin(t * 19.0 + a.x * 7.0), sin(t * 14.0 + a.x * 3.0)) * t;
      float h, d = along(p, last, at, h);
      if (d < best.x) best = float3(d, mix(thick, thin, t - (1.0 - h) / 20.0), t);
      last = at;
    }
    return best;
  }

  // red: how far the ground stands out. green: stone. blue: root. alpha: its shade.
  kernel void makeEarth(texture2d<float, access::write> out [[texture(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height());
    float2 p = float2((uv.x - 0.5) * 3.8, (1.0 - uv.y) * 1.0);
    float3 q = float3(p + 8.0, 1.7);

    float lumps = clouds(q * 3.2, 512, 3, 3);
    float2 pushed = p + 0.030 * float2(clouds(q * 9.0, 512, 6, 2) - 0.5, clouds(q * 9.0 + 4.0, 512, 7, 2) - 0.5);
    float3 r = float3(pushed + 8.0, 1.7);
    float crumbs = 0.55 * cushions(r * 12.0, 512, 11) + 0.30 * cushions(r * 25.0, 512, 12) + 0.15 * cushions(r * 52.0, 512, 13);
    // Crumbs lie in patches. Between them a spade has smoothed the earth.
    float rough = smoothstep(0.38, 0.62, clouds(q * 4.0 + 11.0, 512, 14, 2));
    float height = 0.16 + 0.30 * (lumps - 0.5) + mix(0.10, 0.30, rough) * crumbs;
    float shade = clouds(q * 6.0 + 3.0, 512, 15, 3);

    float stone = 0.0;
    const float size = 0.235;
    int2 cell = int2(floor((p + 8.0) / size));
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      int2 c = cell + int2(x, y);
      float3 a = chance3(int3(c, 5), 30), b = chance3(int3(c, 6), 31);
      float2 at = (float2(c) + 0.2 + 0.6 * a.xy) * size - 8.0;
      // More stones further down, as in a real cut through the ground.
      if (a.z > mix(0.62, 0.20, saturate(at.y / 0.8)) || at.y > 0.74 || at.y < 0.05) continue;
      if (abs(at.x) < 0.16) continue;
      float radius = mix(0.026, 0.074, b.x * b.x);
      float turn = b.y * 6.283;
      float2 d = p - at;
      d = float2(cos(turn) * d.x + sin(turn) * d.y, cos(turn) * d.y - sin(turn) * d.x) / (radius * float2(1.25, 0.84));
      float f = pow(pow(abs(d.x), 2.5) + pow(abs(d.y), 2.5), 1.0 / 2.5) + 0.16 * (clouds(q * 11.0, 512, 33, 2) - 0.5);
      if (f < 1.0) {
        height = max(height * 0.6, 0.10 + sqrt(1.0 - f * f) * radius * 11.5);
        stone = max(stone, smoothstep(1.0, 0.93, f));
        shade = b.z;
      } else {
        height -= 0.12 * exp(-(f - 1.0) * radius / 0.012);   // the gap around it
      }
    }

    float wood = 0.0;
    float3 roots[4] = {
      root(p, float2(-1.42, 0.92), float2(-1.36, 0.52), float2(-0.86, 0.30), 0.036, 0.007),
      root(p, float2(-1.30, 0.60), float2(-1.52, 0.42), float2(-1.62, 0.20), 0.017, 0.005),
      root(p, float2(1.10, 0.94), float2(1.02, 0.60), float2(1.42, 0.40), 0.030, 0.006),
      root(p, float2(1.13, 0.62), float2(0.92, 0.46), float2(0.88, 0.24), 0.014, 0.004)
    };
    for (int i = 0; i < 4; i++) {
      float f = roots[i].x / max(roots[i].y, 1e-3);
      if (f < 1.0) {
        height = max(height, 0.12 + sqrt(1.0 - f * f) * roots[i].y * 13.0 + 0.02 * sin(roots[i].z * 120.0));
        wood = smoothstep(1.0, 0.85, f); stone *= 1.0 - wood;
        shade = 0.4 + 0.3 * sin(roots[i].z * 60.0) * cloud(q * 40.0, 512, 44);
      } else {
        height -= 0.08 * exp(-(roots[i].x - roots[i].y) / 0.012);
      }
    }
    out.write(float4(saturate(height), stone, wood, saturate(shade)), id);
  }

  // ---- Networks -----------------------------------------------------------

  // Mirrors MyceliumNetwork.Piece.
  struct Piece { float2 from, to, radius, run, birth; };

  // For every place on the cut faces, `threads` holds the distance to the nearest
  // thread, when that thread arrives there, its way to the heart and its thickness. The
  // picture draws the threads from that at any size. The much smaller `glow` holds
  // the light that all threads together throw on the earth: how much, when it comes on
  // average, over what span, and from how far along the threads.
  kernel void makeThreads(texture2d_array<float, access::write> threads [[texture(0)]],
                          texture2d_array<float, access::write> glow [[texture(1)]],
                          constant Piece *pieces [[buffer(0)]], constant uint2 &counts [[buffer(1)]],
                          uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(threads.get_width(), threads.get_height());
    float2 p = float2((uv.x - 0.5) * 3.8, 1.0 - uv.y);
    float4 best = float4(9.0, 0.0, 0.0, 0.0);
    for (uint i = 0; i < counts.x; i++) {
      Piece piece = pieces[i];
      float h, d = along(p, piece.from, piece.to, h);
      float radius = mix(piece.radius.x, piece.radius.y, h);
      if (d - radius < best.x) {
        best = float4(d - radius, mix(piece.birth.x, piece.birth.y, h), mix(piece.run.x, piece.run.y, h), radius);
      }
    }
    threads.write(float4((best.x + 0.03) * 2.0, best.y / 64.0, best.z / 4.0, best.w * 16.0), id, counts.y);

    if (id.x >= glow.get_width() || id.y >= glow.get_height()) return;
    uv = (float2(id) + 0.5) / float2(glow.get_width(), glow.get_height());
    p = float2((uv.x - 0.5) * 3.8, 1.0 - uv.y);
    float amount = 0.0, birth = 0.0, square = 0.0, run = 0.0;
    for (uint i = 0; i < counts.x; i++) {
      Piece piece = pieces[i];
      float h, d = along(p, piece.from, piece.to, h);
      float light = distance(piece.from, piece.to) * (0.4 + 60.0 * mix(piece.radius.x, piece.radius.y, h))
                  * (exp(-d * d / 0.0030) + 0.22 * exp(-d * d / 0.018));
      float when = mix(piece.birth.x, piece.birth.y, h);
      amount += light; birth += light * when; square += light * when * when;
      run += light * mix(piece.run.x, piece.run.y, h);
    }
    amount = max(amount, 1e-5);
    birth /= amount;
    glow.write(float4(amount * 2.2, birth / 64.0, sqrt(max(square / amount - birth * birth, 0.0)) / 32.0, run / amount / 4.0), id, counts.y);
  }

  """
}
