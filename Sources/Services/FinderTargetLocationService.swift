@preconcurrency import AppKit
@preconcurrency import ApplicationServices
import Foundation

enum FinderTargetLocationError: LocalizedError, Equatable {
  case accessibilityPermissionRequired
  case iconNotFound

  var errorDescription: String? {
    switch self {
    case .accessibilityPermissionRequired:
      "自动读取 Finder 文件图标位置需要辅助功能权限。请在系统设置的隐私与安全性中允许 NaiwaDeleter，然后重试。"
    case .iconNotFound:
      "已在 Finder 中显示目标，但仍未能读取它的图标位置。请确认 Finder 已完成加载，然后重试。"
    }
  }
}

@MainActor
protocol FinderTargetLocating {
  func locate(_ target: URL, near preferredPoint: CGPoint?) async throws -> CGPoint
}

@MainActor
final class FinderTargetLocationService: FinderTargetLocating {
  private var requestedPermission = false

  func locate(_ target: URL, near preferredPoint: CGPoint?) async throws -> CGPoint {
    let existing = location(of: target, near: preferredPoint)
    guard AXIsProcessTrusted() else {
      throw FinderTargetLocationError.accessibilityPermissionRequired
    }
    if let existing { return existing }

    NSWorkspace.shared.activateFileViewerSelecting([target])
    let deadline = ProcessInfo.processInfo.systemUptime + 5
    repeat {
      try await Task.sleep(for: .milliseconds(200))
      if let point = location(of: target, near: preferredPoint) { return point }
    } while ProcessInfo.processInfo.systemUptime < deadline
    throw FinderTargetLocationError.iconNotFound
  }

  func location(of target: URL, near preferredPoint: CGPoint?) -> CGPoint? {
    guard AXIsProcessTrusted() else {
      if !requestedPermission {
        requestedPermission = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
      }
      return nil
    }
    guard let finder = NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.apple.finder"
    ).first, let primaryScreen = NSScreen.screens.first else { return nil }

    let application = AXUIElementCreateApplication(finder.processIdentifier)
    AXUIElementSetMessagingTimeout(application, 0.1)
    let windows = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    var pending = Array(windows.reversed())
    var visited = Set<AXUIElement>()
    var candidates: [CGPoint] = []
    let deadline = ProcessInfo.processInfo.systemUptime + 1.5

    while let element = pending.popLast(), visited.count < 4_000,
          ProcessInfo.processInfo.systemUptime < deadline {
      guard visited.insert(element).inserted else { continue }
      guard attribute(element, kAXMinimizedAttribute) as? Bool != true,
            attribute(element, "AXHidden") as? Bool != true else { continue }

      // Finder exposes file-reference URLs, which must be resolved before path comparison.
      if let url = attribute(element, kAXURLAttribute) as? URL,
         Self.matches(url, target: target),
         let rect = iconBounds(for: element), isVisible(rect, in: element) {
        let point = Self.screenCenter(of: rect, primaryScreenHeight: primaryScreen.frame.maxY)
        if NSScreen.screens.contains(where: { $0.frame.contains(point) }) {
          candidates.append(point)
        }
      }

      let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
      pending.append(contentsOf: children.reversed())
      let selected = attribute(element, kAXSelectedChildrenAttribute) as? [AXUIElement] ?? []
      pending.append(contentsOf: selected.reversed())
    }

    guard let preferredPoint else { return candidates.first }
    return candidates.min { lhs, rhs in
      hypot(lhs.x - preferredPoint.x, lhs.y - preferredPoint.y)
        < hypot(rhs.x - preferredPoint.x, rhs.y - preferredPoint.y)
    }
  }

  nonisolated static func matches(_ candidate: URL, target: URL) -> Bool {
    guard candidate.isFileURL, let pathURL = (candidate as NSURL).filePathURL else { return false }
    guard let targetPathURL = (target as NSURL).filePathURL else { return false }
    return pathURL.standardizedFileURL == targetPathURL.standardizedFileURL
  }

  nonisolated static func screenCenter(of rect: CGRect, primaryScreenHeight: CGFloat) -> CGPoint {
    // Accessibility uses a top-left origin, AppKit uses the primary display's bottom-left.
    CGPoint(x: rect.midX, y: primaryScreenHeight - rect.midY)
  }

  private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
      return nil
    }
    return value
  }

  private func iconBounds(for element: AXUIElement) -> CGRect? {
    if attribute(element, kAXRoleAttribute) as? String == kAXImageRole {
      return bounds(of: element)
    }
    // List/column views attach the URL to the filename and expose the icon as its sibling.
    guard let value = attribute(element, kAXParentAttribute),
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    let parent = value as! AXUIElement
    let role = attribute(parent, kAXRoleAttribute) as? String
    guard role == kAXCellRole || role == kAXGroupRole else { return nil }
    let children = attribute(parent, kAXChildrenAttribute) as? [AXUIElement] ?? []
    let images = children.filter { attribute($0, kAXRoleAttribute) as? String == kAXImageRole }
    guard images.count == 1 else { return nil }
    return bounds(of: images[0])
  }

  private func isVisible(_ rect: CGRect, in element: AXUIElement) -> Bool {
    let center = CGPoint(x: rect.midX, y: rect.midY)
    var current = element
    for _ in 0..<30 {
      if attribute(current, kAXRoleAttribute) as? String == kAXScrollAreaRole,
         let viewport = bounds(of: current), !viewport.contains(center) {
        return false
      }
      guard let parent = attribute(current, kAXParentAttribute),
            CFGetTypeID(parent) == AXUIElementGetTypeID() else { return true }
      current = parent as! AXUIElement
    }
    return false
  }

  private func bounds(of element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute),
          let size = attribute(element, kAXSizeAttribute),
          CFGetTypeID(position) == AXValueGetTypeID(),
          CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero
    var dimensions = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
          AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
          dimensions.width > 0, dimensions.height > 0 else { return nil }
    return CGRect(origin: point, size: dimensions)
  }
}
