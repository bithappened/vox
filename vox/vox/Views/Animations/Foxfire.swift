// swift-format-ignore-file
// swiftlint:disable identifier_name
// This engine reads as geometry, not prose: compact math notation (u, p0, W, H…) and
// dense one-line statements are deliberate. Formatters stand down for this file.

import CoreGraphics
import Foundation

// MARK: - Foxfire engine — a living mycelium of propagating light
//
// Ported (and sped up + voice-driven) from the user's reference
// `living_mycelium_universe.html`. The network is a faint dormant scaffold; the
// experience is the LIGHT — "sparks" that travel along strands, branch at
// junctions, leave glowing comet-trails, and awaken strands as they pass
// (activation then decays, so the web remembers). The backing buffer is NOT
// cleared each frame: it fades slowly, so trails and awakening linger.
//
// Stateful + additive, so it lives in a CGContext accumulation buffer rather
// than a per-frame SwiftUI Canvas. `image` is the current frame for display.

private struct SeededRNG: RandomNumberGenerator {
  private var state: UInt64
  init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
  mutating func next() -> UInt64 {
    state = state &+ 0x9E3779B97F4A7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    return z ^ (z >> 31)
  }
}

final class FoxfireEngine {

  // MARK: Model

  private struct Strand {
    var p0, p1, p2, p3: CGPoint
    var width: CGFloat
    var phase: CGFloat
    var generation: Int
    var parent: Int
    var children: [Int]
    var activation: CGFloat
    var length: CGFloat
  }
  private struct Junction {
    var x, y: CGFloat
    var strand: Int
    var strength: CGFloat
    var phase: CGFloat
    var activation: CGFloat
  }
  private struct Spark {
    var strand: Int
    var u: CGFloat
    var dir: CGFloat
    var speed: CGFloat
    var radius: CGFloat
    var power: CGFloat
    var phase: CGFloat
    var trail: [CGPoint]
    var split: CGFloat
    var warm: Bool
    var age: Int
  }
  private struct Dust { var x, y, vx, vy, r, a, phase: CGFloat }

  // MARK: State

  let width: Int
  let height: Int
  private let ctx: CGContext
  private var rng: SeededRNG
  private var strands: [Strand] = []
  private var junctions: [Junction] = []
  private var sparks: [Spark] = []
  private var dust: [Dust] = []
  private var awakened: Set<Int> = []
  private var frame = 0
  private var smoothedLevel: CGFloat = 0

  /// Propagation pace multiplier — the whole point of the port vs. the slow
  /// reference. The base is several× the HTML; voice scales it further.
  var speedScale: CGFloat = 6.0

  /// When true the buffer stays transparent (light glows over whatever is
  /// behind it) and persistence fades alpha toward clear rather than toward an
  /// opaque near-black field. Used for the desktop overlay; the opaque mode is
  /// for self-contained renders (e.g. GIF previews).
  private let transparent: Bool

  init(width: Int, height: Int, seed: UInt64 = 0xF0F1_2E55, transparent: Bool = false) {
    self.width = width
    self.height = height
    self.transparent = transparent
    self.rng = SeededRNG(seed: seed)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if transparent {
      ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
    } else {
      ctx.setFillColor(CGColor(red: 0.004, green: 0.012, blue: 0.008, alpha: 1))
      ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    build()
  }

  var image: CGImage? { ctx.makeImage() }

  // MARK: RNG helpers

  private func rand(_ a: CGFloat, _ b: CGFloat) -> CGFloat { .random(in: a...b, using: &rng) }
  private func chance(_ p: CGFloat) -> Bool { rand(0, 1) < p }

  // MARK: Geometry

  private func pointAt(_ s: Strand, _ u: CGFloat) -> CGPoint {
    let q = 1 - u
    return CGPoint(
      x: q*q*q*s.p0.x + 3*q*q*u*s.p1.x + 3*q*u*u*s.p2.x + u*u*u*s.p3.x,
      y: q*q*q*s.p0.y + 3*q*q*u*s.p1.y + 3*q*u*u*s.p2.y + u*u*u*s.p3.y)
  }
  private func tangentAt(_ s: Strand, _ u: CGFloat) -> CGPoint {
    let q = 1 - u
    return CGPoint(
      x: 3*q*q*(s.p1.x-s.p0.x) + 6*q*u*(s.p2.x-s.p1.x) + 3*u*u*(s.p3.x-s.p2.x),
      y: 3*q*q*(s.p1.y-s.p0.y) + 6*q*u*(s.p2.y-s.p1.y) + 3*u*u*(s.p3.y-s.p2.y))
  }
  private func approxLength(_ s: Strand) -> CGFloat {
    var len: CGFloat = 0
    var last = pointAt(s, 0)
    for i in 1...24 {
      let p = pointAt(s, CGFloat(i) / 24)
      len += hypot(p.x - last.x, p.y - last.y); last = p
    }
    return len
  }

  // MARK: Build the network

  @discardableResult
  private func makeStrand(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat, _ length: CGFloat, _ generation: Int, _ parent: Int, _ scale: CGFloat) -> Int {
    let W = CGFloat(width), H = CGFloat(height)
    let curl = rand(-0.85, 0.85), bend = rand(-0.55, 0.55)
    let p0 = CGPoint(x: x, y: y)
    let p3 = CGPoint(x: min(W + 200, max(-200, x + cos(angle + bend * 0.2) * length)),
                     y: min(H + 200, max(-200, y + sin(angle + bend * 0.2) * length)))
    let p1 = CGPoint(x: x + cos(angle + curl) * length * rand(0.22, 0.42),
                     y: y + sin(angle + curl) * length * rand(0.22, 0.42))
    let p2 = CGPoint(x: x + cos(angle - curl * 0.72) * length * rand(0.58, 0.86),
                     y: y + sin(angle - curl * 0.72) * length * rand(0.58, 0.86))
    var s = Strand(p0: p0, p1: p1, p2: p2, p3: p3,
                   width: max(0.16, rand(0.28, 1.18) * pow(0.82, CGFloat(generation)) * scale),
                   phase: rand(0, .pi * 2), generation: generation, parent: parent, children: [],
                   activation: 0, length: 0)
    s.length = approxLength(s)
    let idx = strands.count
    strands.append(s)
    junctions.append(Junction(x: p0.x, y: p0.y, strand: idx, strength: rand(0.05, 0.34), phase: rand(0, .pi * 2), activation: 0))
    if chance(0.8) {
      junctions.append(Junction(x: p3.x, y: p3.y, strand: idx, strength: rand(0.06, 0.42), phase: rand(0, .pi * 2), activation: 0))
    }
    return idx
  }

  private func branchFrom(_ idx: Int, _ depth: Int, _ minSeg: CGFloat, _ maxSeg: CGFloat, _ scale: CGFloat) {
    if depth <= 0 { return }
    let branches = chance(0.45) ? 2 : 1
    for _ in 0..<branches {
      let parent = strands[idx]
      if chance(0.16) && parent.generation > 1 { continue }
      let u = rand(0.24, 0.95)
      let p = pointAt(parent, u)
      let tan = tangentAt(parent, u)
      let baseAngle = atan2(tan.y, tan.x)
      let angle = baseAngle + (chance(0.5) ? -1 : 1) * rand(0.26, 1.02) + rand(-0.22, 0.22)
      let length = rand(minSeg, maxSeg) * pow(0.84, CGFloat(parent.generation))
      let child = makeStrand(p.x, p.y, angle, length, parent.generation + 1, idx, scale)
      strands[idx].children.append(child)
      branchFrom(child, depth - 1, minSeg, maxSeg, scale)
    }
  }

  private func build() {
    let W = CGFloat(width), H = CGFloat(height)
    let centers = [
      CGPoint(x: W * 0.26, y: H * 0.46), CGPoint(x: W * 0.44, y: H * 0.62),
      CGPoint(x: W * 0.60, y: H * 0.42), CGPoint(x: W * 0.76, y: H * 0.58),
      CGPoint(x: W * 0.50, y: H * 0.28)
    ]
    let rootScale = max(0.7, min(1.3, (W / 1000)))
    for _ in 0..<54 {
      let c = centers[Int(rand(0, CGFloat(centers.count))) % centers.count]
      let spread = rand(40, 180)
      let root = makeStrand(c.x + rand(-spread, spread), c.y + rand(-spread, spread),
                            rand(0, .pi * 2), rand(70, 180) * rootScale, 0, -1, 1.0)
      branchFrom(root, 4, 38, 130 * rootScale, 1.0)
    }
    for _ in 0..<22 {
      let root = makeStrand(rand(W * 0.06, W * 0.94), rand(H * 0.08, H * 0.92),
                            rand(-0.5, 0.5) + (chance(0.5) ? 0 : .pi), rand(160, 360) * rootScale, 0, -1, 0.92)
      branchFrom(root, 2, 70, 150 * rootScale, 0.92)
    }
    for _ in 0..<220 {
      dust.append(Dust(x: rand(0, W), y: rand(0, H), vx: rand(-0.012, 0.012), vy: rand(-0.01, 0.01),
                       r: rand(0.08, 0.5), a: rand(0.01, 0.06), phase: rand(0, .pi * 2)))
    }
    for _ in 0..<10 { spawnSpark(seed: true) }
  }

  // MARK: Sparks (the propagation)

  private func markAwake(_ idx: Int, _ amount: CGFloat) {
    guard idx >= 0, idx < strands.count else { return }
    strands[idx].activation = min(1, strands[idx].activation + amount)
    awakened.insert(idx)
    let parent = strands[idx].parent
    if parent >= 0 && chance(0.18) { strands[parent].activation = min(1, strands[parent].activation + amount * 0.24) }
  }

  private func spawnSpark(from: Int? = nil, atU: CGFloat? = nil, seed: Bool = false) {
    guard !strands.isEmpty else { return }
    var idx = from ?? -1
    if idx < 0 {
      if !awakened.isEmpty && chance(0.72) {
        idx = awakened.randomElement(using: &rng)!
      } else {
        idx = Int(rand(0, CGFloat(strands.count))) % strands.count
      }
    }
    let strand = strands[idx]
    let dir: CGFloat = chance(0.5) ? 1 : -1
    let u = atU ?? (seed ? rand(0.25, 0.75) : (dir == 1 ? rand(0, 0.15) : rand(0.85, 1)))
    // FASTER than the reference: base ~6× + длиннее strands a touch quicker.
    let baseSpeed = rand(0.0016, 0.0052) * (strand.length > 180 ? 1.1 : 0.92)
    sparks.append(Spark(strand: idx, u: u, dir: dir,
                        speed: baseSpeed, radius: seed ? rand(0.7, 1.5) : rand(1.0, 2.2),
                        power: seed ? rand(0.34, 0.6) : rand(0.46, 0.95), phase: rand(0, .pi * 2),
                        trail: [], split: seed ? rand(0.10, 0.22) : rand(0.16, 0.42),
                        warm: chance(0.62), age: 0))
    markAwake(idx, seed ? 0.015 : 0.04)
  }

  private func maybeBranchSpark(_ sp: Spark) {
    let s = strands[sp.strand]
    let chanceVal = sp.split * smoothstep(90, 340, CGFloat(sp.age))
    guard chance(chanceVal) else { return }
    var candidates: [(Int, CGFloat)] = s.children.map { ($0, 0) }
    if s.parent >= 0 && chance(0.22) { candidates.append((s.parent, rand(0.2, 0.8))) }
    guard let next = candidates.randomElement(using: &rng) else { return }
    spawnSpark(from: next.0, atU: next.1, seed: false)
    let i = sparks.count - 1
    sparks[i].power = sp.power * rand(0.42, 0.74)
    sparks[i].radius *= rand(0.56, 0.86)
    sparks[i].speed *= rand(0.85, 1.12)
  }

  private func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t)
  }

  // MARK: Tick

  func tick(level: CGFloat, phase: IndicatorPhase) {
    frame += 1
    smoothedLevel = smoothedLevel * 0.7 + max(0, min(1, level)) * 0.3
    let lv = smoothedLevel

    let maxSparks: Int
    let spawnRate: CGFloat
    let speedBoost: CGFloat
    switch phase {
    case .listening:    maxSparks = 80;  spawnRate = 0.04 + lv * 0.28; speedBoost = 0.8 + lv * 1.6
    case .transcribing: maxSparks = 110; spawnRate = 0.34;             speedBoost = 1.9
    case .success:      maxSparks = 130; spawnRate = 0.30;             speedBoost = 1.6
    case .error:        maxSparks = 60;  spawnRate = 0.10;             speedBoost = 1.1
    }

    if sparks.count < maxSparks && chance(spawnRate) { spawnSpark() }
    // Coordination waves — bursts of life. More likely when louder / transcribing.
    let burstChance: CGFloat = phase == .transcribing ? 0.05 : (0.006 + lv * 0.04)
    if chance(burstChance) { for _ in 0..<(phase == .listening ? 3 : 5) { spawnSpark() } }
    if phase == .success && frame % 8 == 0 { for _ in 0..<6 { spawnSpark(seed: false) } }

    for i in strands.indices { strands[i].activation *= 0.992 }
    for i in junctions.indices { junctions[i].activation *= 0.996 }

    render(phase: phase, speedBoost: speedBoost)
  }

  // MARK: Render

  private func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: max(0, min(1, a)))
  }

  private func render(phase: IndicatorPhase, speedBoost: CGFloat) {
    let W = CGFloat(width), H = CGFloat(height)

    // Persistence: fade the buffer slightly each frame so trails and awakening
    // linger instead of snapping off. Opaque mode blends toward near-black;
    // transparent mode multiplies alpha down (destinationIn) so the light fades
    // toward clear and the desktop shows through — same dynamics, no black-out.
    if transparent {
      ctx.setBlendMode(.destinationIn)
      ctx.setFillColor(CGColor(gray: 0, alpha: 0.945))
      ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    } else {
      ctx.setBlendMode(.normal)
      ctx.setFillColor(col(0.004, 0.012, 0.008, 0.055))
      ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    }

    ctx.setBlendMode(.plusLighter)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    drawDust()
    drawStrands()
    drawJunctions()
    drawSparks(phase: phase, speedBoost: speedBoost)
  }

  private func drawDust() {
    for i in dust.indices {
      dust[i].x += dust[i].vx + sin(CGFloat(frame) * 0.003 + dust[i].phase) * 0.01
      dust[i].y += dust[i].vy + cos(CGFloat(frame) * 0.003 + dust[i].phase) * 0.01
      let W = CGFloat(width), H = CGFloat(height)
      if dust[i].x < -10 { dust[i].x = W + 10 }; if dust[i].x > W + 10 { dust[i].x = -10 }
      if dust[i].y < -10 { dust[i].y = H + 10 }; if dust[i].y > H + 10 { dust[i].y = -10 }
      ctx.setFillColor(col(0.76, 0.81, 0.67, dust[i].a))
      ctx.fillEllipse(in: CGRect(x: dust[i].x - dust[i].r, y: dust[i].y - dust[i].r, width: dust[i].r * 2, height: dust[i].r * 2))
    }
  }

  private func strokeStrand(_ s: Strand, _ w: CGFloat, _ c: CGColor) {
    ctx.setLineWidth(w)
    ctx.setStrokeColor(c)
    ctx.beginPath()
    ctx.move(to: s.p0)
    ctx.addCurve(to: s.p3, control1: s.p1, control2: s.p2)
    ctx.strokePath()
  }

  private func drawStrands() {
    let organism = 0.92 + sin(CGFloat(frame) * 0.012) * 0.08
    for s in strands {
      let local = pow(s.activation, 0.74)
      let breathe = 0.82 + 0.18 * sin(CGFloat(frame) * 0.012 + s.phase)
      let tunnel = (0.013 + local * 0.04 * breathe) * organism
      let fiber = (0.017 + local * 0.06 * breathe) * organism
      strokeStrand(s, s.width * 7.0, col(0.30, 0.47, 0.35, tunnel * 0.54))
      strokeStrand(s, s.width * 3.0, col(0.52, 0.60, 0.45, tunnel * 0.50))
      strokeStrand(s, max(0.16, s.width * 0.62), col(0.80, 0.83, 0.68, fiber))
      if local > 0.02 {
        strokeStrand(s, max(0.15, s.width * 0.22), col(0.40, 0.89, 0.59, fiber * 0.85))
      }
    }
  }

  private func radial(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ inner: CGColor, _ mid: CGColor, _ midLoc: CGFloat, _ outer: CGColor) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let g = CGGradient(colorsSpace: cs, colors: [inner, mid, outer] as CFArray, locations: [0, midLoc, 1]) else { return }
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                           endCenter: CGPoint(x: cx, y: cy), endRadius: max(0.5, r), options: [])
  }

  private func drawJunctions() {
    for i in junctions.indices {
      let j = junctions[i]
      let local = (j.strand < strands.count) ? strands[j.strand].activation : 0
      junctions[i].activation = max(j.activation, local * 0.45) * 0.996
      let act = junctions[i].activation
      let pulse = pow((1 + sin(CGFloat(frame) * 0.013 + j.phase)) / 2, 10)
      let alpha = (0.015 + act * (0.035 + pulse * 0.06) * j.strength)
      if alpha < 0.002 { continue }
      let r = 1.0 + j.strength * 1.8 + pulse * 2.4
      radial(j.x, j.y, r * 4.2, col(0.89, 0.91, 0.74, alpha), col(0.39, 0.87, 0.59, alpha * 0.32), 0.38, col(0.39, 0.87, 0.59, 0))
      ctx.setFillColor(col(0.92, 0.93, 0.79, alpha * 1.6))
      let cr = max(0.22, r * 0.16)
      ctx.fillEllipse(in: CGRect(x: j.x - cr, y: j.y - cr, width: cr * 2, height: cr * 2))
    }
  }

  private func drawSparks(phase: IndicatorPhase, speedBoost: CGFloat) {
    // Work on copies: branching appends to `self.sparks`, so we must not hold an
    // inout into the array we're iterating.
    let current = sparks
    sparks = []
    var survivors: [Spark] = []
    survivors.reserveCapacity(current.count)
    for var sp in current {
      // A `where` clause can't take the inout call.
      // swiftlint:disable:next for_where
      if drawSpark(&sp, speedBoost: speedBoost) { survivors.append(sp) }
    }
    sparks = survivors + sparks
  }

  private func drawSpark(_ sp: inout Spark, speedBoost: CGFloat) -> Bool {
    let s = strands[sp.strand]
    sp.age += 1
    markAwake(sp.strand, 0.012 * sp.power)

    let pos = pointAt(s, sp.u)
    sp.trail.append(pos)
    if sp.trail.count > 26 { sp.trail.removeFirst() }

    let flicker = 0.72 + 0.28 * sin(CGFloat(frame) * 0.08 + sp.phase)
    let shimmer = pow((1 + sin(CGFloat(frame) * 0.024 + sp.phase)) / 2, 12)

    // Inner lumen — brighten the strand locally as the signal passes.
    let pA = pointAt(s, max(0, sp.u - 0.012))
    let pB = pointAt(s, min(1, sp.u + 0.012))
    ctx.setLineWidth(max(0.42, s.width * 1.7 + sp.radius * 0.16))
    ctx.setStrokeColor(sp.warm ? col(1.0, 0.86, 0.53, 0.085 * sp.power) : col(0.50, 1.0, 0.69, 0.082 * sp.power))
    ctx.beginPath(); ctx.move(to: pA); ctx.addLine(to: pos); ctx.addLine(to: pB); ctx.strokePath()
    ctx.setLineWidth(max(0.18, s.width * 0.42))
    ctx.setStrokeColor(sp.warm ? col(1.0, 0.97, 0.82, 0.42 * sp.power) : col(0.87, 1.0, 0.89, 0.38 * sp.power))
    ctx.beginPath(); ctx.move(to: pA); ctx.addLine(to: pos); ctx.addLine(to: pB); ctx.strokePath()

    // Comet trail.
    if sp.trail.count >= 2 {
     for t in 1..<sp.trail.count {
      let a = sp.trail[t - 1], b = sp.trail[t]
      let k = CGFloat(t) / CGFloat(sp.trail.count)
      ctx.setLineWidth(max(0.14, sp.radius * 0.24 * k))
      ctx.setStrokeColor(sp.warm ? col(1.0, 0.78, 0.40, 0.033 * k * sp.power) : col(0.47, 0.96, 0.67, 0.030 * k * sp.power))
      ctx.beginPath(); ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
     }
    }

    // Signal glint — small but bright, with a wide soft aura.
    let auraR = sp.radius * (5.0 + shimmer * 4.5)
    if sp.warm {
      radial(pos.x, pos.y, auraR, col(1.0, 0.99, 0.88, 0.95 * sp.power * flicker), col(1.0, 0.78, 0.40, 0.30 * sp.power), 0.26, col(1.0, 0.78, 0.40, 0))
    } else {
      radial(pos.x, pos.y, auraR, col(0.93, 1.0, 0.91, 0.92 * sp.power * flicker), col(0.42, 1.0, 0.62, 0.30 * sp.power), 0.26, col(0.42, 1.0, 0.62, 0))
    }
    ctx.setFillColor(col(1.0, 1.0, 0.94, min(1, 0.9 * sp.power)))
    let cr = max(0.4, sp.radius * 0.5)
    ctx.fillEllipse(in: CGRect(x: pos.x - cr, y: pos.y - cr, width: cr * 2, height: cr * 2))

    if chance(0.004) && sp.age > 60 { maybeBranchSpark(sp) }

    sp.u += sp.speed * speedScale * speedBoost * sp.dir
    if sp.u <= 0 || sp.u >= 1 { maybeBranchSpark(sp); return false }
    if sp.age > 1400 && chance(0.003) { return false }
    return true
  }
}
