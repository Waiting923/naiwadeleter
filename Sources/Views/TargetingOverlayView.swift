import AppKit
import SwiftUI

struct TargetingOverlayView: View {
  @Bindable var store: MonsterDeleterStore

  private let frameProvider: SpriteSheetFrameProviding
  private let targetIcon: NSImage

  init(
    store: MonsterDeleterStore,
    frameProvider: SpriteSheetFrameProviding = SpriteSheetFrameCache()
  ) {
    self.store = store
    self.frameProvider = frameProvider
    self.targetIcon = NSWorkspace.shared.icon(forFile: store.target.url.path)
  }

  var body: some View {
    GeometryReader { proxy in
      ZStack(alignment: .topLeading) {
        Color.black.opacity(0.005)
          .allowsHitTesting(false)

        poopDropLayer
        monsterLayer
        swallowedFileLayer

        if store.showsConfirmation {
          confirmationLayer
        }

        if store.phase == .failed {
          failureLayer
        }
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .background(Color.clear)
    .task {
      await frameProvider.prepare([.pointFile, .idle, .eat, .squat, .laugh])
    }
  }

  @ViewBuilder
  private var monsterLayer: some View {
    if let animation = store.monsterAnimation {
      SpriteSheetView(
        animation: animation,
        displayHeight: store.monsterSize.height,
        frameProvider: frameProvider,
        position: {
          let origin = store.monsterPosition
          let size = store.monsterSize
          return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        }
      )
      .task {
        do {
          try await Task.sleep(for: .milliseconds(100))
        } catch {
          return
        }

        guard !Task.isCancelled else { return }
        store.monsterDidAppear()
      }
    }
  }

  @ViewBuilder
  private var swallowedFileLayer: some View {
    if store.phase == .eating, let animation = store.monsterAnimation {
      TimelineView(.animation) { timeline in
        let elapsed = timeline.date.timeIntervalSince(animation.startedAt)
        let travelDuration = MonsterDeleterStore.swallowDelay - MonsterDeleterStore.mouthOpensAfter
        let progress = min(1, max(0, (elapsed - MonsterDeleterStore.mouthOpensAfter) / travelDuration))
        let travel = progress * progress
        let origin = store.swallowedFileOrigin
        let mouth = store.mouthPoint

        Image(nsImage: targetIcon)
          .resizable()
          .scaledToFit()
          .frame(width: 54, height: 54)
          .scaleEffect(1 - travel * 0.94)
          .opacity(min(1, (1 - progress) * 8))
          .position(
            x: origin.x + (mouth.x - origin.x) * travel,
            y: origin.y + (mouth.y - origin.y) * travel
          )
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  @ViewBuilder
  private var poopDropLayer: some View {
    if store.phase == .squatting, let animation = store.monsterAnimation {
      TimelineView(.animation) { timeline in
        let elapsed = timeline.date.timeIntervalSince(animation.startedAt)
        let dropTime = elapsed - MonsterDeleterStore.poopDropDelay

        if dropTime >= 0 {
          let progress = min(dropTime / MonsterDeleterStore.poopFallDuration, 1)
          let fall = progress * progress
          let size = store.monsterSize
          let x = store.monsterPosition.x + size.width * (0.28 - 0.06 * progress)
          let y = store.monsterPosition.y + size.height * (0.78 + 0.15 * fall)

          Text("💩")
            .font(.system(size: 25))
            .scaleEffect(0.65 + 0.35 * progress)
            .opacity(min(1, max(0, (animation.duration - elapsed) / 0.15)))
            .position(x: x, y: y)
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  private var confirmationLayer: some View {
    VStack(spacing: 14) {
      VStack(spacing: 4) {
        Text(store.target.urls.count == 1 ? "奶蛙要吃掉这个目标吗？" : "奶蛙要吃掉这 \(store.target.urls.count) 个目标吗？")
          .font(.system(size: 20, weight: .bold, design: .rounded))
        Text(store.target.confirmationName)
          .font(.system(size: 15, weight: .semibold))
          .lineLimit(1)
          .truncationMode(.middle)
      }
      .foregroundStyle(.black)
      .frame(maxWidth: 280)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .shadow(color: .black.opacity(0.25), radius: 14, y: 6)

      HStack(spacing: 12) {
        Button("算了") {
          store.cancel()
        }
        .keyboardShortcut(.cancelAction)

        Button("吃掉它") {
          store.confirmDestruction()
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
        .keyboardShortcut(.defaultAction)
      }
      .controlSize(.large)
    }
    .frame(height: MonsterDeleterStore.confirmationHeight, alignment: .top)
    .position(
      x: confirmationX,
      y: confirmationY
    )
  }

  private var failureLayer: some View {
    VStack(spacing: 16) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 34))
        .foregroundStyle(.yellow)
      Text("奶蛙没能把目标移入废纸篓")
        .font(.title2.bold())
      Text(store.errorMessage ?? "发生未知错误。")
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
      Button("返回") {
        store.cancel()
      }
      .buttonStyle(.borderedProminent)
      .keyboardShortcut(.defaultAction)
    }
    .padding(28)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    .shadow(radius: 24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var confirmationX: CGFloat {
    let desired = store.monsterPosition.x + store.monsterSize.width / 2
    let inset = min(170, store.canvasSize.width / 2)
    return min(max(inset, desired), store.canvasSize.width - inset)
  }

  private var confirmationY: CGFloat {
    let height = MonsterDeleterStore.confirmationHeight
    let gap = MonsterDeleterStore.confirmationGap
    let below = store.monsterPosition.y + store.monsterSize.height + gap + height / 2
    let bottom = store.canvasSize.height - MonsterDeleterStore.confirmationBottomInset
    if below + height / 2 <= bottom { return below }
    return max(height / 2, store.monsterPosition.y - gap - height / 2)
  }

}
