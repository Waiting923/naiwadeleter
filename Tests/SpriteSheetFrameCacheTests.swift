import Testing
@testable import MonsterDeleter

@MainActor
struct SpriteSheetFrameCacheTests {
  @Test
  func cropsWalkSheetIntoDiscreteFrames() throws {
    let cache = SpriteSheetFrameCache()

    let frames = cache.frames(for: .walk)

    #expect(frames.count == 8)
    let firstFrame = try #require(frames.first)
    #expect(firstFrame.width == 384)
    #expect(firstFrame.height == 416)
  }

  @Test
  func cropsCompleteOriginalLaughterSequence() {
    let frames = SpriteSheetFrameCache().frames(for: .laugh)
    #expect(frames.count == 25)
    #expect(frames.allSatisfy { $0.width == 384 && $0.height == 416 })
  }

  @Test
  func reusesPreviouslyCroppedFrames() throws {
    let cache = SpriteSheetFrameCache()

    let firstLoad = cache.frames(for: .walk)
    let secondLoad = cache.frames(for: .walk)

    let firstFrame = try #require(firstLoad.first)
    let cachedFirstFrame = try #require(secondLoad.first)
    #expect(firstFrame === cachedFirstFrame)
  }
}
