// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import simd

// MARK: - Figure

/// One constellation as it shines right now, star by star and line by line. Places are
/// in the space of the sky: its edge is at 1, y is up and z comes toward the viewer.
struct StarFigure {
  struct Star {
    let place: SIMD3<Float>
    /// 1 for the brightest stars of the figure, less for the others.
    let size: Float
    var isLit = false
    /// A success has reached it.
    var isGolden = false
    /// 0 as faint as its neighbors, 1 burning.
    private(set) var glow: Float = 0
    private(set) var flash: Float = 0
    private(set) var gold: Float = 0
    private var flare: Float = 0
    private var flareTime: Float = 0

    init(place: SIMD3<Float>, size: Float) {
      self.place = place
      self.size = size
    }

    /// Lets it flash.
    mutating func spark(_ power: Float = 1) {
      flare = max(power, flash)
      flareTime = 0.05
    }

    mutating func shine(_ goal: Float, gold isGolden: Float, isCalm: Bool, _ step: Float) {
      glow.approach(goal, in: isCalm ? 0.35 : goal > glow ? 0.04 : 0.16, step)
      gold.approach(isGolden, in: isCalm ? 0.35 : isGolden > gold ? 0.06 : 0.12, step)
      flareTime -= step
      let isRising = flareTime > 0 && !isCalm
      flash.approach(isRising ? flare : 0, in: isRising ? 0.014 : 0.26, step)
    }
  }

  struct Line {
    let a: Int, b: Int
    let length: Float
    /// When it was lit, counted in lines. Nil as long as it is dark.
    var order: Int?
    /// It grows from `b` to `a`.
    var isBackward = false
    /// How much of it is drawn.
    private(set) var drawn: Float = 0
    private(set) var light: Float = 0
    private var progress: Float = 0
    private var duration: Float = 0.3

    init(a: Int, b: Int, length: Float) {
      self.a = a
      self.b = b
      self.length = length
    }

    mutating func start(from star: Int, order: Int, taking duration: Float) {
      self.order = order
      self.duration = duration
      isBackward = star == b
    }

    mutating func grow(isOut: Bool, isCalm: Bool, _ step: Float) {
      guard order != nil else { return }
      progress = isCalm ? 1 : min(1, progress + step / duration)
      drawn = StarFigure.eased(progress)
      light.approach(isOut ? 0 : 1, in: isCalm ? 0.35 : isOut ? 0.07 : 0.05, step)
    }
  }

  let chart: StarChart
  /// Its place in the catalog, which is also that of its drawing and its name.
  let number: Int
  let center: SIMD3<Float>
  private(set) var latest: Int
  var stars: [Star]
  var lines: [Line]

  init(_ chart: StarChart) {
    self.chart = chart
    number = ConstellationCatalog.charts.firstIndex { $0.name == chart.name } ?? 0
    let layout = StarFigure.layout(of: chart, reach: ConstellationDrawing.all[number].reach)
    let places = StarFigure.places(of: chart, layout)
    center = StarFigure.middle
    latest = chart.igniteOrder.first ?? 0
    stars = zip(chart.stars, places).map { star, place in Star(place: place, size: [1, 0.72, 0.52][star.tier]) }
    lines = chart.edges.map { Line(a: $0.a, b: $0.b, length: distance(places[$0.a], places[$0.b])) }
  }

  var isComplete: Bool { stars.allSatisfy(\.isLit) }

  // MARK: Lighting

  /// Lights a star. Lines run to it from the lit stars it belongs to.
  mutating func light(_ star: Int, within duration: Float = 0.34) {
    guard stars.indices.contains(star), !stars[star].isLit else { return }
    stars[star].isLit = true
    stars[star].spark()
    latest = star
    for index in lines.indices where lines[index].order == nil {
      let other = lines[index].a == star ? lines[index].b : lines[index].b == star ? lines[index].a : nil
      if let other, stars[other].isLit { drawLine(index, from: other, taking: duration) }
    }
  }

  mutating func drawLine(_ index: Int, from star: Int, taking duration: Float) {
    guard lines[index].order == nil else { return }
    lines[index].start(from: star, order: lines.filter { $0.order != nil }.count, taking: duration)
  }

  /// Light that runs along a line starts fast and arrives softly.
  static func eased(_ part: Float) -> Float { part * (2 - part) * 0.55 + ramp(part, 0, 1) * 0.45 }

  // MARK: Layout

  static let middle = SIMD3<Float>(0, 0.07, 0.10)

  /// Turns places on a chart into places on the plane of the figure.
  struct Layout {
    let center: SIMD2<Float>
    let scale: Float
    func place(_ point: SIMD2<Float>) -> SIMD2<Float> { (point - center) * scale }
  }

  /// The charts were drawn for a canvas of 248 by 172, which is wider than it is high.
  static func spread(_ star: ChartStar) -> SIMD2<Float> { SIMD2(Float(star.x) * 248 / 172, Float(star.y)) }

  static func layout(of chart: StarChart, reach: Float) -> Layout {
    let flat = chart.stars.map(spread)
    // The smallest circle around all stars, found by walking toward the farthest one in
    // ever smaller steps.
    var center = flat.reduce(.zero, +) / Float(max(flat.count, 1))
    for round in 1...400 {
      guard let far = flat.max(by: { distance($0, center) < distance($1, center) }) else { break }
      center += (far - center) / Float(round + 1)
    }
    let radius = flat.map { distance($0, center) }.max() ?? 1
    return Layout(center: center, scale: reach / max(radius, 1e-3))
  }

  /// Where the stars of a chart stand in the sky.
  static func places(of chart: StarChart, _ layout: Layout) -> [SIMD3<Float>] {
    chart.stars.enumerated().map { index, star in
      let place = layout.place(spread(star))
      // Stars of a constellation are never equally far away.
      return middle + SIMD3(place.x, place.y, 0.15 * sin(Float(index) * 2.4 + 0.6))
    }
  }
}

// MARK: - Comet

/// The point of light that goes from star to star while vox transcribes. Where it comes
/// to a line or a star that is still dark, it lights it.
struct Comet {
  var light: Float = 0

  /// The line it is on. Nil while it stands at `star`.
  private var line: Int?
  private var star = 0
  private var isBackward = false
  private var part: Float = 0
  /// How far it has come in all.
  private var travelled: Float = 0
  /// How far it had come when it last entered a line, from either end.
  private var entered: [SIMD2<Float>] = []
  private var visits: [Int] = []

  static let speed: Float = 1.35

  init() {}
  init(at star: Int) { self.star = star }

  func place(in figure: StarFigure) -> SIMD3<Float> {
    guard let line, figure.lines.indices.contains(line) else {
      return figure.stars.indices.contains(star) ? figure.stars[star].place : figure.center
    }
    let (from, to) = ends(of: figure.lines[line])
    return mix(figure.stars[from].place, figure.stars[to].place, t: StarFigure.eased(part))
  }

  private func ends(of line: StarFigure.Line) -> (Int, Int) { isBackward ? (line.b, line.a) : (line.a, line.b) }

  /// Moves on, and says which star it came to.
  mutating func move(in figure: inout StarFigure, _ step: Float, using chance: inout SeededRNG) -> Int? {
    if visits.count != figure.lines.count {
      visits = figure.lines.map { _ in 0 }
      entered = figure.lines.map { _ in SIMD2(repeating: -100) }
      line = nil
      if !figure.stars[star].isLit { figure.light(star) }
    }
    guard let current = line else {
      depart(in: &figure, avoiding: nil, using: &chance)
      return nil
    }
    let length = figure.lines[current].length
    let before = StarFigure.eased(part)
    part = min(1, part + step / Self.duration(length))
    travelled += (StarFigure.eased(part) - before) * length
    guard part >= 1 else { return nil }
    star = ends(of: figure.lines[current]).1
    line = nil
    if !figure.stars[star].isLit { figure.light(star) }
    depart(in: &figure, avoiding: current, using: &chance)
    return star
  }

  private static func duration(_ length: Float) -> Float { 0.10 + length / speed }

  /// Takes the line it knows least. It turns back only where there is no other way.
  private mutating func depart(
    in figure: inout StarFigure, avoiding last: Int?, using chance: inout SeededRNG
  ) {
    let open = figure.lines.indices.filter { figure.lines[$0].a == star || figure.lines[$0].b == star }
    let ways = open.count > 1 ? open.filter { $0 != last } : open
    let fewest = ways.map { visits[$0] }.min() ?? 0
    guard let next = ways.filter({ visits[$0] == fewest }).randomElement(using: &chance) else { return }
    line = next
    part = 0
    visits[next] += 1
    isBackward = figure.lines[next].b == star
    entered[next][isBackward ? 1 : 0] = travelled
    figure.drawLine(next, from: star, taking: Self.duration(figure.lines[next].length))
  }

  /// How far it has come since it entered a line, from `a` and from `b`.
  func passed(_ line: Int) -> SIMD2<Float> {
    entered.indices.contains(line) ? SIMD2(repeating: travelled) - entered[line] : SIMD2(repeating: 100)
  }
}

// MARK: - Ring

/// The ring of light that runs outward through the sky after a success.
struct Ring {
  var center = SIMD3<Float>.zero
  private var age: Float = 1

  static let duration: Float = 0.85

  init() {}
  init(center: SIMD3<Float>) {
    self.center = center
    age = 0
  }

  var isOver: Bool { age >= 1 }
  mutating func run(_ step: Float) { age = min(1, age + step / Self.duration) }

  /// It leaves the sky, which is 2 wide, before its time is over.
  var radius: Float { 2.3 * age * (1.5 - 0.5 * age) }
  var light: Float { isOver ? 0 : ramp(age, 0, 0.06) * (1 - age) * (1 - age) }
}

// MARK: - Meteor

struct Meteor {
  static let life: Float = 0.9
  var age: Float = 0
  private let from: SIMD3<Float>
  private let to: SIMD3<Float>

  init(using chance: inout SeededRNG) {
    let side: Float = Bool.random(using: &chance) ? 1 : -1
    from = [
      side * Float.random(in: 0.15...0.70, using: &chance), Float.random(in: 0.55...0.72, using: &chance),
      Float.random(in: 0.05...0.35, using: &chance)
    ]
    to = from + [
      -side * Float.random(in: 0.65...0.95, using: &chance), -Float.random(in: 0.35...0.65, using: &chance),
      Float.random(in: -0.15...0.15, using: &chance)
    ]
  }

  /// Head and tail, each with its light.
  var ends: [SIMD4<Float>] {
    let part = min(age / Self.life, 1)
    let head = part * (1.6 - 0.6 * part)
    let tail = max(0, head - 0.62 * ramp(part, 0, 0.4))
    let light = ramp(part, 0, 0.12) * (1 - ramp(part, 0.55, 1))
    return [SIMD4(mix(from, to, t: head), light), SIMD4(mix(from, to, t: tail), light)]
  }
}
