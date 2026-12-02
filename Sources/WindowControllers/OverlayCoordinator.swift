@preconcurrency import AppKit
import Foundation

@MainActor
final class OverlayCoordinator {
  private let validationService: TargetValidationServiceProtocol
  private let finderTargetLocationService: any FinderTargetLocating
  private var windowController: OverlayWindowController?
  private var isLocating = false

  init(
    validationService: TargetValidationServiceProtocol = TargetValidationService(),
    finderTargetLocationService: any FinderTargetLocating = FinderTargetLocationService()
  ) {
    self.validationService = validationService
    self.finderTargetLocationService = finderTargetLocationService
  }

  var isPresenting: Bool {
    windowController != nil || isLocating
  }

  func present(
    url: URL,
    initialScreenPoint: CGPoint? = nil,
    onFinished: @escaping @MainActor () -> Void
  ) async throws {
    try await present(urls: [url], initialScreenPoint: initialScreenPoint, onFinished: onFinished)
  }

  func present(
    urls: [URL],
    initialScreenPoint: CGPoint? = nil,
    onFinished: @escaping @MainActor () -> Void
  ) async throws {
    guard !isPresenting else { return }
    isLocating = true
    defer { isLocating = false }

    let target = try validationService.validate(urls)
    let iconScreenPoint = try await finderTargetLocationService.locate(target.url, near: initialScreenPoint)
    try Task.checkCancellation()
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(iconScreenPoint) }) else {
      throw FinderTargetLocationError.iconNotFound
    }
    let controller = OverlayWindowController(
      target: target,
      screen: screen,
      initialScreenPoint: iconScreenPoint
    ) { [weak self] in
      guard let self else { return }
      windowController?.close()
      windowController = nil
      onFinished()
    }
    windowController = controller
    controller.showWindow(nil)
  }

  func cancel() {
    windowController?.close()
    windowController = nil
  }
}
