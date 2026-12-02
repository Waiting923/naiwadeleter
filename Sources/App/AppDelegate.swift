@preconcurrency import AppKit
import FinderSync
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private enum InvocationMode {
    case interactive
    case finderService
  }

  private var landingWindowController: LandingWindowController?
  private var statusItem: NSStatusItem?
  private var statusItemMenu: NSMenu?
  private let overlayCoordinator = OverlayCoordinator()
  private var presentationTask: Task<Void, Never>?
  private let finderInvocationLocationTracker = FinderInvocationLocationTracker()
  private lazy var destructionServiceProvider = DestructionServiceProvider(
    invocationLocationProvider: { [weak self] in
      self?.finderInvocationLocationTracker.preferredLocation(fallback: NSEvent.mouseLocation)
        ?? NSEvent.mouseLocation
    }
  ) { [weak self] url, point in
    self?.presentTargets(url, initialScreenPoint: point, mode: .finderService)
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    installMainMenu()
    installStatusItem()
    finderInvocationLocationTracker.start()
    registerFinderService()

    let arguments = commandLineTargetURLs()
    if !arguments.isEmpty { presentTargets(arguments) }
  }

  func applicationWillTerminate(_ notification: Notification) {
    presentationTask?.cancel()
    finderInvocationLocationTracker.stop()
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    if !urls.isEmpty, urls.allSatisfy(\.isFileURL) {
      presentTargets(urls)
      return
    }
    guard let route = urls.compactMap(AppRoute.init(url:)).first else { return }
    switch route {
    case let .trashBatch(urls, screenPoint):
      presentTargets(urls, initialScreenPoint: screenPoint, mode: .finderService)
    case let .trash(url, screenPoint):
      presentTarget(url, initialScreenPoint: screenPoint, mode: .finderService)
    }
  }

  func application(_ sender: NSApplication, openFile filename: String) -> Bool {
    presentTarget(URL(fileURLWithPath: filename))
    return true
  }

  func application(_ sender: NSApplication, openFiles filenames: [String]) {
    presentTargets(filenames.map { URL(fileURLWithPath: $0) })
    sender.reply(toOpenOrPrint: .success)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }

  func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows flag: Bool
  ) -> Bool {
    showLandingWindow()
    return true
  }

  private func showLandingWindow() {
    guard !overlayCoordinator.isPresenting else { return }

    if landingWindowController == nil {
      let store = LandingStore(
        onStart: { [weak self] url in
          self?.presentTargets(url)
        },
        onOpenExtensionSettings: {
          FIFinderSyncController.showExtensionManagementInterface()
        }
      )
      landingWindowController = LandingWindowController(store: store)
    }

    landingWindowController?.showWindow(nil)
    landingWindowController?.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func presentTarget(
    _ url: URL,
    initialScreenPoint: CGPoint? = nil,
    mode: InvocationMode = .interactive
  ) {
    presentTargets([url], initialScreenPoint: initialScreenPoint, mode: mode)
  }

  private func presentTargets(
    _ urls: [URL],
    initialScreenPoint: CGPoint? = nil,
    mode: InvocationMode = .interactive
  ) {
    guard presentationTask == nil, !overlayCoordinator.isPresenting else {
      NSSound.beep()
      return
    }

    presentationTask = Task { [weak self] in
      guard let self else { return }
      do {
        try await overlayCoordinator.present(
          urls: urls,
          initialScreenPoint: initialScreenPoint
        ) { [weak self] in
          self?.overlayDidFinish(mode: mode)
        }
        presentationTask = nil
        landingWindowController?.window?.orderOut(nil)
        NSApp.activate(ignoringOtherApps: true)
      } catch {
        guard !Task.isCancelled else {
          presentationTask = nil
          return
        }
        let needsPermission = (error as? FinderTargetLocationError) == .accessibilityPermissionRequired
        let alert = NSAlert()
        alert.messageText = "无法自动定位目标文件"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        if needsPermission { alert.addButton(withTitle: "打开辅助功能设置") }
        alert.addButton(withTitle: "重试")
        alert.addButton(withTitle: "取消")
        let response = alert.runModal()
        presentationTask = nil

        if needsPermission, response == .alertFirstButtonReturn {
          if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(settingsURL)
          }
          return
        }
        let retryResponse: NSApplication.ModalResponse = needsPermission
          ? .alertSecondButtonReturn : .alertFirstButtonReturn
        if response == retryResponse {
          presentTargets(urls, initialScreenPoint: initialScreenPoint, mode: mode)
        } else if mode == .interactive {
          showLandingWindow()
        }
      }
    }
  }

  private func overlayDidFinish(mode: InvocationMode) {
    switch mode {
    case .finderService:
      break
    case .interactive:
      showLandingWindow()
    }
  }

  @objc
  private func handleStatusItemClick(_ sender: NSStatusBarButton) {
    if NSApp.currentEvent?.type == .rightMouseUp {
      statusItemMenu?.popUp(
        positioning: nil,
        at: NSPoint(x: 0, y: sender.bounds.minY),
        in: sender
      )
    } else {
      showLandingWindow()
    }
  }

  @objc
  private func showLandingWindowFromMenu() {
    showLandingWindow()
  }

  private func commandLineTargetURLs() -> [URL] {
    ProcessInfo.processInfo.arguments
      .dropFirst()
      .map(URL.init(fileURLWithPath:))
      .filter { FileManager.default.fileExists(atPath: $0.path) }
  }

  private func installMainMenu() {
    let mainMenu = NSMenu()
    let appMenuItem = NSMenuItem()
    mainMenu.addItem(appMenuItem)

    let appMenu = NSMenu()
    appMenu.addItem(
      withTitle: "退出奶蛙吃文件",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"
    )
    appMenuItem.submenu = appMenu
    NSApp.mainMenu = mainMenu
  }

  private func installStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    guard let button = item.button else { return }

    if let iconURL = Bundle.main.url(forResource: "NaiwaStatus", withExtension: "png"),
       let icon = NSImage(contentsOf: iconURL) {
      let aspectRatio = icon.size.width / max(icon.size.height, 1)
      icon.size = NSSize(width: 18 * aspectRatio, height: 18)
      icon.isTemplate = false
      button.image = icon
      button.imageScaling = .scaleProportionallyDown
    } else {
      button.title = "🐸"
    }
    button.toolTip = "打开奶蛙吃文件"
    button.target = self
    button.action = #selector(handleStatusItemClick(_:))
    button.sendAction(on: [.leftMouseUp, .rightMouseUp])

    let menu = NSMenu()
    let openItem = NSMenuItem(
      title: "打开奶蛙吃文件",
      action: #selector(showLandingWindowFromMenu),
      keyEquivalent: ""
    )
    openItem.target = self
    menu.addItem(openItem)
    menu.addItem(.separator())

    let quitItem = NSMenuItem(
      title: "退出奶蛙吃文件",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"
    )
    quitItem.target = NSApp
    menu.addItem(quitItem)

    statusItemMenu = menu
    statusItem = item
  }

  private func registerFinderService() {
    NSApp.servicesProvider = destructionServiceProvider
    NSUpdateDynamicServices()
  }
}
