import AppKit
import Foundation
import Testing
@testable import MonsterDeleter

struct FinderTargetLocationServiceTests {
  @Test
  func resolvesFinderFileReferenceURLs() throws {
    let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data().write(to: target)
    defer { try? FileManager.default.removeItem(at: target) }
    let reference = try #require((target as NSURL).fileReferenceURL())
    #expect(FinderTargetLocationService.matches(reference, target: target))
    #expect(!FinderTargetLocationService.matches(reference, target: target.appendingPathExtension("other")))
  }

  @Test
  func convertsAccessibilityCoordinatesAcrossDisplays() {
    let rect = CGRect(x: -900, y: 250, width: 64, height: 64)
    #expect(FinderTargetLocationService.screenCenter(of: rect, primaryScreenHeight: 900)
      == CGPoint(x: -868, y: 618))
  }
}
