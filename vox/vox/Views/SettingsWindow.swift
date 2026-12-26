import AppKit
import SwiftUI

/// The Settings window: one page per toolbar button, like the Mac's own apps.
@MainActor
final class SettingsWindowController {
  private let makeModel: () -> SettingsModel
  private var model: SettingsModel?
  private(set) var window: NSWindow?
  private let tabs = NSTabViewController()

  /// The model is made when the window first opens, because reading the API key can
  /// make macOS ask the user for permission.
  init(model: @escaping @autoclosure () -> SettingsModel) { makeModel = model }

  func show(_ pane: SettingsPane? = nil) {
    let window = window ?? build()
    model?.reload()
    if let pane, let index = SettingsPane.allCases.firstIndex(of: pane) {
      tabs.selectedTabViewItemIndex = index
    }
    if !window.isVisible { window.center() }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func build() -> NSWindow {
    let model = makeModel()
    tabs.tabStyle = .toolbar
    for pane in SettingsPane.allCases {
      let host = NSHostingController(rootView: pane.view(model))
      // The window takes each page's own height.
      host.sizingOptions = [.preferredContentSize]
      host.title = pane.title
      let item = NSTabViewItem(viewController: host)
      item.label = pane.title
      item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
      tabs.addTabViewItem(item)
    }
    let window = NSWindow(contentViewController: tabs)
    window.styleMask = [.titled, .closable]
    window.toolbarStyle = .preference
    window.isReleasedWhenClosed = false
    self.model = model
    self.window = window
    return window
  }
}
