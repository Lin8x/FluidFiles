import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var shell: ShellIntegration?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    shell = ShellIntegration(controller: flutterViewController)

    super.awakeFromNib()
  }
}

/// Native menus, sharing and the apps that open a file, for the file manager. Answers the
/// "fluidtransfer/shell" channel.
class ShellIntegration: NSObject {
  private let view: NSView
  private var picked: String?

  init(controller: FlutterViewController) {
    view = controller.view
    super.init()
    let channel = FlutterMethodChannel(
      name: "fluidtransfer/shell", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "menu":
        // From a clean run loop turn: a menu runs its own loop until it closes.
        DispatchQueue.main.async { result(self.showMenu(args)) }
      case "share":
        self.share(args)
        result(true)
      case "defaultApp":
        result(self.defaultApp(args["path"] as? String ?? ""))
      case "apps":
        result(self.apps(args["path"] as? String ?? ""))
      case "openWith":
        self.openWith(
          args["path"] as? String ?? "", app: args["app"] as? String ?? "", result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func point(_ args: [String: Any]) -> NSPoint {
    let x = args["x"] as? Double ?? 0
    let y = args["y"] as? Double ?? 0
    return NSPoint(x: x, y: view.isFlipped ? y : Double(view.bounds.height) - y)
  }

  private func showMenu(_ args: [String: Any]) -> String? {
    picked = nil
    let menu = build(args["items"] as? [[String: Any]] ?? [])
    menu.popUp(positioning: nil, at: point(args), in: view)
    return picked
  }

  private func build(_ items: [[String: Any]]) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for item in items {
      let id = item["id"] as? String ?? ""
      if id == "-" {
        menu.addItem(NSMenuItem.separator())
        continue
      }
      let entry = NSMenuItem(
        title: item["title"] as? String ?? "", action: #selector(pick(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = id
      entry.isEnabled = item["enabled"] as? Bool ?? true
      let sub = item["sub"] as? [[String: Any]] ?? []
      if !sub.isEmpty {
        entry.action = nil
        entry.submenu = build(sub)
      }
      menu.addItem(entry)
    }
    return menu
  }

  @objc private func pick(_ sender: NSMenuItem) {
    picked = sender.representedObject as? String
  }

  private func share(_ args: [String: Any]) {
    let urls = (args["paths"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
    guard !urls.isEmpty else { return }
    let at = point(args)
    DispatchQueue.main.async {
      let picker = NSSharingServicePicker(items: urls)
      picker.show(
        relativeTo: NSRect(x: at.x, y: at.y, width: 1, height: 1), of: self.view,
        preferredEdge: .minY)
    }
  }

  private func entry(_ url: URL) -> [String: String] {
    let name = FileManager.default.displayName(atPath: url.path)
    return [
      "id": url.path,
      "name": name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
    ]
  }

  private func defaultApp(_ path: String) -> [[String: String]] {
    guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(fileURLWithPath: path))
    else { return [] }
    return [entry(app)]
  }

  /// The apps that open this file, or every installed app when there's no file.
  private func apps(_ path: String) -> [[String: String]] {
    if !path.isEmpty {
      return NSWorkspace.shared.urlsForApplications(toOpen: URL(fileURLWithPath: path)).map(entry)
    }
    var out: [[String: String]] = []
    for folder in ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"] {
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
      for name in names where name.hasSuffix(".app") {
        out.append(entry(URL(fileURLWithPath: folder + "/" + name)))
      }
    }
    return out.sorted { ($0["name"] ?? "").lowercased() < ($1["name"] ?? "").lowercased() }
  }

  private func openWith(_ path: String, app: String, result: @escaping FlutterResult) {
    NSWorkspace.shared.open(
      [URL(fileURLWithPath: path)], withApplicationAt: URL(fileURLWithPath: app),
      configuration: NSWorkspace.OpenConfiguration()
    ) { _, error in
      DispatchQueue.main.async { result(error == nil) }
    }
  }
}
