@preconcurrency import AppKit
import SwiftUI

struct SpriteSheetView: View {
  let animation: SpriteAnimation
  let displayHeight: CGFloat

  private let position: (() -> CGPoint)?

  private let frames: [CGImage]

  init(
    animation: SpriteAnimation,
    displayHeight: CGFloat,
    frameProvider: SpriteSheetFrameProviding,
    position: (() -> CGPoint)? = nil
  ) {
    self.animation = animation
    self.displayHeight = displayHeight
    self.position = position
    frames = frameProvider.frames(for: animation.asset)
  }

  var body: some View {
    TimelineView(.animation(paused: animation.frameIndices.count <= 1)) { timeline in
      Canvas { context, size in
        guard let index = animation.frameIndex(at: timeline.date),
              frames.indices.contains(index) else { return }
        let image = Image(decorative: frames[index], scale: 1)
          .resizable()
          .interpolation(.high)
        context.draw(image, in: CGRect(origin: .zero, size: size))
      }
      .frame(width: frameSize.width, height: frameSize.height)
      .modifier(SpritePosition(center: position?()))
      .transaction { $0.disablesAnimations = true }
    }
    .accessibilityHidden(true)
  }

  private var frameSize: CGSize {
    animation.asset.displaySize(height: displayHeight)
  }
}


private struct SpritePosition: ViewModifier {
  let center: CGPoint?

  func body(content: Content) -> some View {
    if let center {
      content.position(center)
    } else {
      content
    }
  }
}
