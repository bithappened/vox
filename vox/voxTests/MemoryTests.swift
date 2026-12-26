import AppKit
import XCTest

@testable import vox

/// vox stays open for weeks, so a dictation must not leave anything behind.
@MainActor
final class MemoryTests: XCTestCase {
  /// Plays VOX_SOAK short dictations in the real window, behind the wallpaper, and
  /// measures how much stays on the heap. The memory that Activity Monitor shows is
  /// printed too, but not checked: graphics memory goes up and down by a few megabytes.
  ///
  ///   VOX_SOAK=60 VOX_STYLES=tiny_robot swift test --filter testADictationLeavesNothingBehind
  func testADictationLeavesNothingBehind() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let count = environment["VOX_SOAK"].flatMap(Int.init), count >= 12 else {
      throw XCTSkip("set VOX_SOAK to the number of dictations to play, 12 or more")
    }
    let styles = environment["VOX_STYLES"]?.split(separator: ",")
      .compactMap { RecordingAnimationStyle(rawValue: String($0)) } ?? RecordingAnimationStyle.allCases
    let sandbox = Sandbox()
    defer { sandbox.remove() }
    let settings = SettingsManager(defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore())
    settings.saveAnimationStyle(try XCTUnwrap(styles.first))

    NSApplication.shared.setActivationPolicy(.accessory)
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    let figure = StatusWindowController(settings: settings)
    let light = AuroraWindowController(windowLevel: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1))
    figure.prepare()
    for window in NSApp.windows where !before.contains(ObjectIdentifier(window)) {
      window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    }

    var heap: [Double] = [], total: [Double] = []
    let part = count / 6
    for index in 0..<part * 6 {
      autoreleasepool {
        let style = styles[index % styles.count]
        settings.saveAnimationStyle(style)
        if style.isAmbient { Self.play(on: light) } else { Self.play(on: figure) }
      }
      if (index + 1).isMultiple(of: part) {
        // The panel is hidden before SwiftUI releases the Metal view. At 0.6 s
        // the last frame can still account for 20 MB of temporary allocations.
        waitUntil("indicator to finish closing") { figure.viewModel.state == .hidden }
        autoreleasepool { wait(0.8) }
        heap.append(Self.heapInUse())
        total.append(Self.memoryInUse())
      }
    }
    print("KB on the heap after every \(part) dictations:", heap.map { String(format: "%.0f", $0) })
    print("MB in Activity Monitor:", total.map { String(format: "%.0f", $0) })
    // The first third fills caches.
    XCTAssertLessThan((heap[5] - heap[1]) / Double(part * 4), 4, "KB per dictation")
  }

  private static func play(on window: StatusWindowController) {
    window.showWaking()
    wait(0.05)
    window.showRecording(startTime: Date())
    for _ in 0..<5 {
      window.appendSample(.random(in: 0...1))
      wait(0.03)
    }
    window.showTranscribing()
    wait(0.08)
    window.showSuccess("Copied", detail: nil)
    wait(0.05)
    window.hide()
    wait(0.15)
  }

  private static func play(on light: AuroraWindowController) {
    light.show(phase: .listening)
    for _ in 0..<5 {
      light.update(level: .random(in: 0...1))
      wait(0.03)
    }
    light.show(phase: .transcribing)
    wait(0.1)
    light.show(phase: .success)
    wait(0.05)
    light.hide()
    wait(0.15)
  }

  private static func wait(_ duration: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(duration))
  }
  private func wait(_ duration: TimeInterval) { Self.wait(duration) }

  private static func heapInUse() -> Double {
    var statistics = malloc_statistics_t()
    malloc_zone_statistics(nil, &statistics)
    return Double(statistics.size_in_use) / 1024
  }

  private static func memoryInUse() -> Double {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size)
      }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
  }
}
