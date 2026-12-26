import AppKit

/// vox is a plain AppKit app. SwiftUI's `App` needs a scene, and the only one that
/// fits, Settings, then opens as an empty window when vox comes to the front.
@main
enum VoxApp {
  @MainActor
  static func main() {
    guard SingleInstance.claim() else {
      FileHandle.standardError.write(Data("vox is running already.\n".utf8))
      SingleInstance.showOther()
      return
    }
    let delegate = AppDelegate()
    let app = NSApplication.shared
    app.delegate = delegate
    app.mainMenu = mainMenu(for: delegate)
    // The app doesn't keep its delegate alive itself.
    withExtendedLifetime(delegate) { app.run() }
  }

  /// Nobody sees this menu, because vox has no Dock icon. It is what makes ⌘C, ⌘V, ⌘W
  /// and the like work in vox's windows.
  @MainActor
  static func mainMenu(for delegate: AppDelegate) -> NSMenu {
    let settings = item("Settings…", #selector(AppDelegate.openSettings), ",")
    let quit = item("Quit vox", #selector(AppDelegate.quitApp), "q")
    settings.target = delegate
    quit.target = delegate
    let redo = item("Redo", Selector(("redo:")), "z")
    redo.keyEquivalentModifierMask = [.command, .shift]

    let main = NSMenu()
    for (title, items) in [
      ("vox", [settings, item("Hide vox", #selector(NSApplication.hide(_:)), "h"), quit]),
      ("Edit", [
        item("Undo", Selector(("undo:")), "z"), redo,
        item("Cut", #selector(NSText.cut(_:)), "x"),
        item("Copy", #selector(NSText.copy(_:)), "c"),
        item("Paste", #selector(NSText.paste(_:)), "v"),
        item("Select All", #selector(NSText.selectAll(_:)), "a")
      ]),
      ("Window", [
        item("Close", #selector(NSWindow.performClose(_:)), "w"),
        item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
      ])
    ] {
      let menu = NSMenu(title: title)
      menu.items = items
      let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      holder.submenu = menu
      main.addItem(holder)
    }
    return main
  }

  /// Without a target an item goes to whatever has the focus.
  @MainActor
  private static func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
    NSMenuItem(title: title, action: action, keyEquivalent: key)
  }
}
