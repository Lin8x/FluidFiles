import Carbon.HIToolbox
import Cocoa
import DiskArbitration
import FlutterMacOS
import NetFS
import PDFKit
import Security
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow {
  private var shell: ShellIntegration?
  private var drag: FileDrag?
  private var bar: WindowFrame?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    windowFrame.size = NSSize(width: 1180, height: 760)
    if let screen = (self.screen ?? NSScreen.main)?.visibleFrame {
      windowFrame.size.width = min(windowFrame.width, screen.width)
      windowFrame.size.height = min(windowFrame.height, screen.height)
      windowFrame.origin = NSPoint(
        x: screen.midX - windowFrame.width / 2, y: screen.midY - windowFrame.height / 2)
    }
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    shell = ShellIntegration(controller: flutterViewController)
    drag = FileDrag(controller: flutterViewController)
    bar = WindowFrame(window: self, controller: flutterViewController)

    super.awakeFromNib()
  }

  /// The last press of the mouse button: macOS moves the window from it.
  var press: NSEvent?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { press = event }
    if event.type == .leftMouseUp { press = nil }
    super.sendEvent(event)
  }
}

/// The window without a title bar of its own: macOS's round buttons sit in the app's bars.
/// Answers the "fluidtransfer/window" channel (the same one as on Linux and Windows).
class WindowFrame: NSObject {
  private weak var window: MainFlutterWindow?
  private weak var controller: FlutterViewController?
  private let channel: FlutterMethodChannel

  /// In full screen the buttons are in the menu bar, and the app needs no room for them.
  private var fullScreen = false

  /// How far the middle of the buttons is from the window's top and left edge.
  private let middle: CGFloat = 32
  private let left: CGFloat = 23

  init(window: MainFlutterWindow, controller: FlutterViewController) {
    self.window = window
    self.controller = controller
    channel = FlutterMethodChannel(
      name: "fluidtransfer/window", binaryMessenger: controller.engine.binaryMessenger)
    super.init()
    window.styleMask.insert(.fullSizeContentView)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.minSize = NSSize(width: 320, height: 240)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }

    let center = NotificationCenter.default
    func on(_ name: NSNotification.Name, _ run: @escaping () -> Void) {
      center.addObserver(forName: name, object: window, queue: .main) { _ in run() }
    }
    on(NSWindow.didResizeNotification) { [weak self] in
      self?.place()
      self?.tell()
    }
    on(NSWindow.didBecomeKeyNotification) { [weak self] in
      self?.place()
      self?.tell()
    }
    on(NSWindow.didResignKeyNotification) { [weak self] in
      self?.place()
      self?.tell()
    }
    on(NSWindow.willEnterFullScreenNotification) { [weak self] in
      self?.fullScreen = true
      self?.tell()
    }
    on(NSWindow.didExitFullScreenNotification) { [weak self] in
      self?.fullScreen = false
      self?.place()
      self?.tell()
    }
    place()
  }

  /// Puts the round buttons where the app's bars have room for them. macOS puts them back
  /// whenever it lays the window out again.
  private func place() {
    guard !fullScreen, let window = window,
      let close = window.standardWindowButton(.closeButton),
      let mini = window.standardWindowButton(.miniaturizeButton),
      let zoom = window.standardWindowButton(.zoomButton),
      let bar = close.superview?.superview
    else { return }
    let height = middle * 2
    var frame = bar.frame
    frame.size.height = height
    frame.origin.y = window.frame.height - height
    bar.frame = frame
    let step = mini.frame.minX - close.frame.minX
    for (i, button) in [close, mini, zoom].enumerated() {
      button.setFrameOrigin(
        NSPoint(x: left + CGFloat(i) * step, y: (height - button.frame.height) / 2))
    }
  }

  private var hotKey: EventHotKeyRef?
  private var hotKeyHandler: EventHandlerRef?

  /// Takes Option+Space from every program, or gives it back.
  private func setHotKey(_ on: Bool) -> Bool {
    if let key = hotKey { UnregisterEventHotKey(key) }
    hotKey = nil
    if !on { return true }
    if hotKeyHandler == nil {
      var kind = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, _, me in
          guard let me = me else { return noErr }
          Unmanaged<WindowFrame>.fromOpaque(me).takeUnretainedValue().pressed()
          return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
    }
    let id = EventHotKeyID(signature: OSType(0x464C_5146), id: 1)
    return RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &hotKey) == noErr
  }

  private func pressed() {
    if window?.isMiniaturized == true { window?.deminiaturize(nil) }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    channel.invokeMethod("hotkey", arguments: nil)
  }

  private func describe() -> [String: Any] {
    [
      "frame": fullScreen ? "system" : "mac", "maximized": window?.isZoomed ?? false,
      "active": window?.isKeyWindow ?? true, "seeThrough": false,
    ]
  }

  private func tell() { channel.invokeMethod("state", arguments: describe()) }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let window = window else { return result(nil) }
    switch call.method {
    case "hello":
      place()
      result(describe())
    case "frame":
      result(false)
    case "hotkey":
      result(setHotKey((call.arguments as? [String: Any])?["on"] as? Bool ?? false))
    case "move":
      result(nil)
      guard let press = window.press else { return }
      window.press = nil
      window.performDrag(with: press)
      // macOS keeps the button's release to itself, so the app gets one here.
      if let up = NSEvent.mouseEvent(
        with: .leftMouseUp, location: press.locationInWindow, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: press.eventNumber, clickCount: 1, pressure: 0)
      {
        controller?.mouseUp(with: up)
      }
    case "minimize":
      window.miniaturize(nil)
      result(nil)
    case "maximize":
      // A double click does what's chosen in System Settings.
      switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
      case "Minimize": window.miniaturize(nil)
      case "None": break
      default: window.zoom(nil)
      }
      result(nil)
    case "close":
      window.performClose(nil)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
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

  /// One page of a PDF as a PNG.
  private static func pdfPage(_ path: String, _ number: Int, _ width: Int) -> Data? {
    guard let page = PDFDocument(url: URL(fileURLWithPath: path))?.page(at: number) else {
      return nil
    }
    let bounds = page.bounds(for: .cropBox)
    let turned = page.rotation % 180 != 0
    let size = turned ? NSSize(width: bounds.height, height: bounds.width) : bounds.size
    guard size.width > 0, size.height > 0 else { return nil }
    let scale = CGFloat(width) / size.width
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: max(1, Int(size.height * scale)),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: rep)?.cgContext
    else { return nil }
    context.setFillColor(CGColor.white)
    context.fill(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
    context.scaleBy(x: scale, y: scale)
    page.draw(with: .cropBox, to: context)
    return rep.representation(using: .png, properties: [:])
  }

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
      case "pdfPages":
        let path = args["path"] as? String ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let pdf = PDFDocument(url: URL(fileURLWithPath: path))
          let count = pdf == nil || pdf!.isLocked ? 0 : pdf!.pageCount
          DispatchQueue.main.async { result(count) }
        }
      case "pdfPage":
        let path = args["path"] as? String ?? ""
        let page = args["page"] as? Int ?? 0
        let width = args["width"] as? Int ?? 1000
        DispatchQueue.global(qos: .userInitiated).async {
          let png = ShellIntegration.pdfPage(path, page, width)
          DispatchQueue.main.async { result(png.map { FlutterStandardTypedData(bytes: $0) }) }
        }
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

/// Dragging files between FluidFiles and other apps, both ways, over the "fluidtransfer/drag"
/// channel (the same one as on Linux and Windows). Lies over Flutter's view to take the drops;
/// clicks go through to Flutter.
class FileDrag: NSView, NSDraggingSource {
  private let controller: FlutterViewController
  private let channel: FlutterMethodChannel

  /// The last press or drag of the mouse: a drag starts from it.
  private var press: NSEvent?
  private var monitor: Any?
  private var started: FlutterResult?

  /// What Dart said a drop here would do: "move", "copy" or "none".
  private var answer = "none"
  private let promises = OperationQueue()

  init(controller: FlutterViewController) {
    self.controller = controller
    channel = FlutterMethodChannel(
      name: "fluidtransfer/drag", binaryMessenger: controller.engine.binaryMessenger)
    super.init(frame: controller.view.bounds)
    autoresizingMask = [.width, .height]
    registerForDraggedTypes(
      [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    controller.view.addSubview(self)
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged]) {
      [weak self] event in
      self?.press = event
      return event
    }
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "hello": result(true)
      case "start":
        let args = call.arguments as? [String: Any]
        self?.start(args?["paths"] as? [String] ?? [], result: result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  deinit {
    if let monitor = monitor { NSEvent.removeMonitor(monitor) }
  }

  // MARK: files going out

  private func start(_ paths: [String], result: @escaping FlutterResult) {
    // The button may be up again by the time this call arrives: then there's nothing to drag.
    guard started == nil, !paths.isEmpty, let press = press, press.window == window,
      NSEvent.pressedMouseButtons & 1 == 1
    else {
      result(false)
      return
    }
    let at = convert(press.locationInWindow, from: nil)
    let items = paths.enumerated().map { index, path -> NSDraggingItem in
      let item = NSDraggingItem(pasteboardWriter: NSURL(fileURLWithPath: path))
      // A small pile: only the first few need a picture.
      let shift = CGFloat(min(index, 4)) * 3
      item.setDraggingFrame(
        NSRect(x: at.x - 8 + shift, y: at.y - 24 - shift, width: 32, height: 32),
        contents: index < 5 ? NSWorkspace.shared.icon(forFile: path) : nil)
      return item
    }
    started = result
    // macOS keeps the button's release for itself from here on, so Flutter gets its own.
    if let up = NSEvent.mouseEvent(
      with: .leftMouseUp, location: press.locationInWindow, modifierFlags: press.modifierFlags,
      timestamp: press.timestamp, windowNumber: press.windowNumber, context: nil, eventNumber: 0,
      clickCount: 1, pressure: 0)
    {
      controller.mouseUp(with: up)
    }
    beginDraggingSession(with: items, event: press, source: self)
  }

  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    [.copy, .move, .link, .generic]
  }

  /// Finder moves the files itself when they're dropped there, so nothing is deleted here.
  func draggingSession(
    _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
  ) {
    started?(true)
    started = nil
  }

  // MARK: files coming in

  private func describe(_ info: NSDraggingInfo) -> [String: Any] {
    let at = convert(info.draggingLocation, from: nil)
    let keys = NSEvent.modifierFlags
    return [
      "x": Double(at.x), "y": Double(bounds.height - at.y), "own": isOwn(info),
      // Option copies in Finder, Command copies everywhere else in the app.
      "ctrl": keys.contains(.option) || keys.contains(.command) || keys.contains(.control),
      "shift": keys.contains(.shift),
    ]
  }

  private func isOwn(_ info: NSDraggingInfo) -> Bool {
    (info.draggingSource as? NSView) === self
  }

  /// Never "move" to another app: it might delete its files, and FluidFiles copied them.
  private func operation(_ info: NSDraggingInfo) -> NSDragOperation {
    let allowed = info.draggingSourceOperationMask
    let wanted: [NSDragOperation]
    switch answer {
    case "move": wanted = isOwn(info) ? [.move, .generic, .copy, .link] : [.copy, .generic]
    case "copy": wanted = [.copy, .generic, .link]
    default: return []
    }
    return wanted.first { allowed.contains($0) } ?? []
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    answer = "none"
    return draggingUpdated(sender)
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    // Dart answers a moment later. macOS asks again all the time, so the pointer follows.
    channel.invokeMethod("motion", arguments: describe(sender)) { [weak self] value in
      self?.answer = value as? String ?? "none"
    }
    return operation(sender)
  }

  override func draggingExited(_ sender: NSDraggingInfo?) {
    channel.invokeMethod("leave", arguments: nil)
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    var args = describe(sender)
    let pasteboard = sender.draggingPasteboard
    let urls =
      pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      as? [URL] ?? []
    if !urls.isEmpty {
      args["paths"] = urls.map { $0.path }
      channel.invokeMethod("drop", arguments: args)
      return true
    }
    // Mail, Photos and browsers write the files once they're told where.
    let receivers =
      pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
      as? [NSFilePromiseReceiver] ?? []
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("Drops/\(UUID().uuidString)", isDirectory: true)
    guard !receivers.isEmpty,
      (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true))
        != nil
    else {
      channel.invokeMethod("leave", arguments: nil)
      return false
    }
    let group = DispatchGroup()
    var paths: [String] = []
    for receiver in receivers {
      for _ in receiver.fileTypes { group.enter() }
      receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promises) {
        url, error in
        DispatchQueue.main.async {
          if error == nil { paths.append(url.path) }
          group.leave()
        }
      }
    }
    group.notify(queue: .main) {
      args["paths"] = paths
      self.channel.invokeMethod("drop", arguments: args)
    }
    return true
  }
}
