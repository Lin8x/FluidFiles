import Cocoa
import DiskArbitration
import FlutterMacOS
import NetFS
import Security
import UniformTypeIdentifiers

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
  private var channel: FlutterMethodChannel?
  private var picked: String?

  /// What was opened before the app was ready to show it.
  private static var waiting: [String] = []
  private static weak var ready: FlutterMethodChannel?

  static func open(_ paths: [String]) {
    if let channel = ready {
      channel.invokeMethod("open", arguments: paths)
    } else {
      waiting += paths
    }
  }

  private var disks: DASession?

  init(controller: FlutterViewController) {
    view = controller.view
    super.init()
    let channel = FlutterMethodChannel(
      name: "fluidtransfer/shell", binaryMessenger: controller.engine.binaryMessenger)
    self.channel = channel
    watchDisks(channel)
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
      case "opened":
        result(ShellIntegration.waiting)
        ShellIntegration.waiting = []
        ShellIntegration.ready = self.channel
      case "clipWrite":
        let board = NSPasteboard.general
        board.clearContents()
        let urls = (args["paths"] as? [String] ?? []).map { NSURL(fileURLWithPath: $0) }
        result(board.writeObjects(urls))
      case "clipRead":
        let found = NSPasteboard.general.readObjects(
          forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        result((found as? [URL] ?? []).map { $0.path })
      case "netMount":
        self.netMount(args, result: result)
      case "keySave":
        result(self.keySave(args))
      case "keyFind":
        result(self.keyFind(args))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Tells the app when a volume appears, goes, or is mounted, also ones Finder doesn't mount.
  private func watchDisks(_ channel: FlutterMethodChannel) {
    guard let session = DASessionCreate(kCFAllocatorDefault) else { return }
    disks = session
    let context = Unmanaged.passUnretained(channel).toOpaque()
    let changed: DADiskAppearedCallback = { _, context in
      guard let context = context else { return }
      Unmanaged<FlutterMethodChannel>.fromOpaque(context).takeUnretainedValue()
        .invokeMethod("devicesChanged", arguments: nil)
    }
    let described: DADiskDescriptionChangedCallback = { _, _, context in
      guard let context = context else { return }
      Unmanaged<FlutterMethodChannel>.fromOpaque(context).takeUnretainedValue()
        .invokeMethod("devicesChanged", arguments: nil)
    }
    DARegisterDiskAppearedCallback(session, nil, changed, context)
    DARegisterDiskDisappearedCallback(session, nil, changed, context)
    DARegisterDiskDescriptionChangedCallback(
      session, nil, kDADiskDescriptionWatchVolumePath.takeUnretainedValue(), described, context)
    DASessionSetDispatchQueue(session, DispatchQueue.main)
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
    let url = URL(fileURLWithPath: path)
    if let app = NSWorkspace.shared.urlForApplication(toOpen: url) { return [entry(app)] }
    // No such file (Settings asks about a file type): go by its ending.
    if #available(macOS 12.0, *), let type = UTType(filenameExtension: url.pathExtension),
      let app = NSWorkspace.shared.urlForApplication(toOpen: type)
    {
      return [entry(app)]
    }
    return []
  }

  /// Connects to a server's shared folder, like Finder's "Connect to Server".
  private func netMount(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let text = args["url"] as? String, let url = URL(string: text) else {
      result(nil)
      return
    }
    let user = args["user"] as? String
    let password = args["password"] as? String
    let open = NSMutableDictionary()
    // Never a window of the system's own: ours asks for the name and password.
    open[kNAUIOptionKey] = kNAUIOptionNoUI
    if user == nil { open[kNetFSUseGuestKey] = true }
    DispatchQueue.global().async {
      var mounted: Unmanaged<CFArray>?
      let code = NetFSMountURLSync(
        url as CFURL, nil, user as CFString?, password as CFString?, open as CFMutableDictionary,
        nil, &mounted)
      let at = (mounted?.takeRetainedValue() as? [String])?.first
      DispatchQueue.main.async {
        if code == 0, let at = at {
          result(at)
        } else {
          result(FlutterError(code: "failed", message: "code \(code)", details: nil))
        }
      }
    }
  }

  private func keyQuery(_ args: [String: Any]) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "FluidFiles: " + (args["url"] as? String ?? ""),
      kSecAttrAccount as String: args["user"] as? String ?? "",
    ]
  }

  private func keySave(_ args: [String: Any]) -> Bool {
    let query = keyQuery(args)
    let data = (args["password"] as? String ?? "").data(using: .utf8) ?? Data()
    let change = [kSecValueData as String: data] as CFDictionary
    let status = SecItemUpdate(query as CFDictionary, change)
    if status == errSecSuccess { return true }
    var item = query
    item[kSecValueData as String] = data
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
  }

  private func keyFind(_ args: [String: Any]) -> String? {
    var query = keyQuery(args)
    query[kSecReturnData as String] = true
    var found: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
      let data = found as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }

  /// The apps that open this file, or every installed app when there's no file.
  private func apps(_ path: String) -> [[String: String]] {
    if !path.isEmpty {
      let url = URL(fileURLWithPath: path)
      let found = NSWorkspace.shared.urlsForApplications(toOpen: url)
      if found.isEmpty, let type = UTType(filenameExtension: url.pathExtension) {
        return NSWorkspace.shared.urlsForApplications(toOpen: type).map(entry)
      }
      return found.map(entry)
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
