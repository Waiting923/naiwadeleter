import Foundation
import Testing
@testable import MonsterDeleter

struct BatchTargetTests {
  @Test func preservesFirstLocationAndDeduplicatesValidatedURLs() throws {
    let first = URL(fileURLWithPath: "/tmp/first")
    let second = URL(fileURLWithPath: "/tmp/second")
    let target = try BatchValidationStub().validate([first, second, first])
    #expect(target.url == first)
    #expect(target.urls == [first, second])
    #expect(target.confirmationName.contains("2"))
  }

  @Test func parentFolderCoversSelectedChildren() {
    let parent = URL(fileURLWithPath: "/tmp/batch-folder")
    let child = parent.appendingPathComponent("child")
    let unrelated = URL(fileURLWithPath: "/tmp/batch-folder-other")
    let target = DestructionTarget(url: child, displayName: "child", additionalURLs: [parent, unrelated])
    #expect(target.url == child)
    #expect(target.trashURLs == [parent, unrelated])
  }

  @Test func parsesAllFinderPathsInOrder() throws {
    let urls = ["/tmp/第一 个", "/tmp/第二个"].map { URL(fileURLWithPath: $0) }
    var command = URLComponents()
    command.scheme = "monsterdeleter"
    command.host = "trash"
    command.queryItems = urls.map { URLQueryItem(name: "path", value: $0.path) }
    #expect(AppRoute(url: try #require(command.url)) == .trashBatch(urls, screenPoint: nil))
  }
}

private struct BatchValidationStub: TargetValidationServiceProtocol {
  func validate(_ url: URL) throws -> DestructionTarget {
    DestructionTarget(url: url.standardizedFileURL, displayName: url.lastPathComponent)
  }
}
