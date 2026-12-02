@preconcurrency import AppKit
import FinderSync

@MainActor
final class FinderSync: FIFinderSync {
  override init() {
    super.init()
    // Finder Sync 只会为受监控目录提供菜单；根目录覆盖本机和已挂载卷。
    FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
  }

  override func menu(for menuKind: FIMenuKind) -> NSMenu? {
    guard menuKind == .contextualMenuForItems,
          !(FIFinderSyncController.default().selectedItemURLs() ?? []).isEmpty
    else {
      return nil
    }

    let menu = NSMenu(title: "奶蛙吃文件")
    let item = NSMenuItem(
      title: "让奶蛙吃掉它",
      action: #selector(summonMonster(_:)),
      keyEquivalent: ""
    )
    item.representedObject = NSValue(point: NSEvent.mouseLocation)
    item.target = self
    menu.addItem(item)
    return menu
  }

  @objc
  private func summonMonster(_ sender: NSMenuItem) {
    guard let targets = FIFinderSyncController.default().selectedItemURLs(), !targets.isEmpty else { return }
    let invocationLocation = (sender.representedObject as? NSValue)?.pointValue
      ?? NSEvent.mouseLocation

    var components = URLComponents()
    components.scheme = "monsterdeleter"
    components.host = "trash"
    components.queryItems = targets.map { URLQueryItem(name: "path", value: $0.path) } + [
      URLQueryItem(name: "x", value: String(Double(invocationLocation.x))),
      URLQueryItem(name: "y", value: String(Double(invocationLocation.y))),
    ]
    guard let commandURL = components.url else { return }

    NSWorkspace.shared.open(commandURL)
  }
}
