import CoreGraphics
import Foundation

enum AppRoute: Equatable, Sendable {
  case trash(URL, screenPoint: CGPoint?)
  case trashBatch([URL], screenPoint: CGPoint?)

  init?(url: URL) {
    guard url.scheme?.lowercased() == "monsterdeleter",
          url.host?.lowercased() == "trash",
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let path = components.queryItems?.first(where: { $0.name == "path" })?.value,
          !path.isEmpty
    else {
      return nil
    }

    let x = components.queryItems?.first(where: { $0.name == "x" })?.value.flatMap(Double.init)
    let y = components.queryItems?.first(where: { $0.name == "y" })?.value.flatMap(Double.init)
    let screenPoint: CGPoint? = if let x, let y {
      CGPoint(x: x, y: y)
    } else {
      nil
    }

    let paths = components.queryItems?.filter { $0.name == "path" }.compactMap(\.value) ?? [path]
    guard paths.allSatisfy({ !$0.isEmpty }) else { return nil }
    let urls = paths.map { URL(fileURLWithPath: $0) }
    self = urls.count == 1 ? .trash(urls[0], screenPoint: screenPoint)
      : .trashBatch(urls, screenPoint: screenPoint)
  }
}
