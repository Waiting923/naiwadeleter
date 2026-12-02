import Foundation
import Testing
@testable import MonsterDeleter

@MainActor
struct OverlayCoordinatorTests {
  @Test
  func failedAutomaticLocationCanBeRetriedWithoutOpeningAnOverlay() async {
    let coordinator = OverlayCoordinator(
      validationService: LocationTestValidation(),
      finderTargetLocationService: UnavailableIconLocator()
    )
    var finished = false
    for _ in 0..<2 {
      do {
        try await coordinator.present(url: URL(fileURLWithPath: "/tmp/location-test")) {
          finished = true
        }
        Issue.record("Missing icon location must fail before opening the animation")
      } catch {
        #expect(error as? FinderTargetLocationError == .iconNotFound)
      }
      #expect(!coordinator.isPresenting)
      #expect(!finished)
    }
  }
}

private struct LocationTestValidation: TargetValidationServiceProtocol {
  func validate(_ url: URL) throws -> DestructionTarget {
    DestructionTarget(url: url, displayName: url.lastPathComponent)
  }
}

@MainActor
private struct UnavailableIconLocator: FinderTargetLocating {
  func locate(_ target: URL, near preferredPoint: CGPoint?) async throws -> CGPoint {
    throw FinderTargetLocationError.iconNotFound
  }
}

@MainActor
private final class FirstBatchIconLocator: FinderTargetLocating {
  var requested: [URL] = []
  func locate(_ target: URL, near preferredPoint: CGPoint?) async throws -> CGPoint {
    requested.append(target)
    throw FinderTargetLocationError.iconNotFound
  }
}

extension OverlayCoordinatorTests {
  @Test func batchLocatesOnlyFirstSelectedFile() async {
    let locator = FirstBatchIconLocator()
    let coordinator = OverlayCoordinator(validationService: LocationTestValidation(), finderTargetLocationService: locator)
    let urls = ["/tmp/first", "/tmp/second"].map { URL(fileURLWithPath: $0) }
    do {
      try await coordinator.present(urls: urls) {}
      Issue.record("Expected unavailable icon to stop presentation")
    } catch {
      #expect(locator.requested == [urls[0]])
      #expect(!coordinator.isPresenting)
    }
  }
}
