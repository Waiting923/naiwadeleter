import Foundation

protocol TargetValidationServiceProtocol {
  func validate(_ url: URL) throws -> DestructionTarget
}

struct TargetValidationService: TargetValidationServiceProtocol {
  private let fileManager: FileManager

  init(fileManager: FileManager = .default) {
    self.fileManager = fileManager
  }

  func validate(_ url: URL) throws -> DestructionTarget {
    guard url.isFileURL else {
      throw TargetValidationError.notAFileURL
    }

    let standardizedURL = url.standardizedFileURL
    guard fileManager.fileExists(atPath: standardizedURL.path) else {
      throw TargetValidationError.doesNotExist
    }

    guard !protectedURLs.contains(standardizedURL) else {
      throw TargetValidationError.protectedLocation
    }

    let displayName = fileManager.displayName(atPath: standardizedURL.path)
    return DestructionTarget(url: standardizedURL, displayName: displayName)
  }

  private var protectedURLs: Set<URL> {
    let paths = [
      "/",
      "/System",
      "/Library",
      "/Applications",
      "/Users",
      "/Volumes",
      fileManager.homeDirectoryForCurrentUser.path,
      fileManager.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path,
    ]
    return Set(paths.map { URL(fileURLWithPath: $0).standardizedFileURL })
  }
}

// Validate the whole request before resolving a location or opening an overlay.
extension TargetValidationServiceProtocol {
  func validate(_ urls: [URL]) throws -> DestructionTarget {
    guard !urls.isEmpty else { throw TargetValidationError.doesNotExist }
    var seen = Set<URL>()
    let validated = try urls.map { try validate($0) }
      .filter { seen.insert($0.url).inserted }
    var target = validated[0]
    target.additionalURLs = validated.dropFirst().map(\.url)
    return target
  }
}
