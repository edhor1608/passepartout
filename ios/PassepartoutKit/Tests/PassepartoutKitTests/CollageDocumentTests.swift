import CoreGraphics
import Foundation
import Testing

@testable import PassepartoutKit

struct CollageDocumentTests {
  @Test func startsWithTheGivenSettingsAndThePhotosInPickOrder() throws {
    var settings = CollageSettings()
    settings.format = .instagram(.square)
    settings.spacing = CollageSpacing(clamping: 20)
    settings.shape = .square

    let document = try #require(
      CollageDocument(originals: try stubOriginals(3), settings: settings))

    #expect(document.settings == settings)
    #expect(document.photos.map(\.id) == [0, 1, 2])
    #expect(document.photos.allSatisfy { $0.shape == .square })
    #expect(document.uniformShape == .square)
  }

  @Test(arguments: [0, 17])
  func refusesAnythingButOneToSixteenPhotos(count: Int) throws {
    #expect(
      CollageDocument(originals: try stubOriginals(count), settings: CollageSettings()) == nil)
  }

  @Test(arguments: [1, 16])
  func acceptsOneToSixteenPhotos(count: Int) throws {
    let document = CollageDocument(originals: try stubOriginals(count), settings: CollageSettings())
    #expect(document?.photos.count == count)
  }

  @Test func movingChangesOnlyTheOrder() throws {
    var document = try collage(Array(repeating: (600, 400), count: 4))
    document.setShape(.square, of: 2)

    document.move(0, to: 2)
    #expect(document.photos.map(\.id) == [1, 2, 0, 3])
    document.move(3, to: -4)
    #expect(document.photos.map(\.id) == [3, 1, 2, 0])
    document.move(1, to: 99)
    #expect(document.photos.map(\.id) == [3, 2, 0, 1])

    #expect(document.photos.map(\.shape) == [.original, .square, .original, .original])
  }

  @Test func theLastPhotoCannotBeRemoved() throws {
    var document = try collage([(600, 400), (400, 600)])
    #expect(document.canRemove)

    document.remove(0)
    #expect(document.photos.map(\.id) == [1])
    #expect(!document.canRemove)

    document.remove(1)
    #expect(document.photos.map(\.id) == [1])
  }

  @Test func settingAllShapesOverridesSinglePhotosAndIsRemembered() throws {
    var document = try collage([(600, 400), (400, 600), (500, 500)])
    document.setShape(.square, of: 1)

    document.setShape(.square, of: nil)
    #expect(document.photos.allSatisfy { $0.shape == .square })
    #expect(document.settings.shape == .square)
    #expect(document.uniformShape == .square)

    document.setShape(.original, of: 0)
    document.setShape(.original, of: nil)
    #expect(document.photos.allSatisfy { $0.shape == .original })
    #expect(document.settings.shape == .original)
    #expect(document.uniformShape == .original)
  }

  @Test func aSinglePhotoShapeIsNotRemembered() throws {
    var document = try collage([(600, 400), (400, 600), (500, 500)])

    document.setShape(.square, of: 1)

    #expect(document.photos.map(\.shape) == [.original, .square, .original])
    #expect(document.settings.shape == .original)
    #expect(document.uniformShape == nil)
    let cell = try #require(document.layout.cells.first { $0.id == 1 })
    #expect(abs(cell.rect.width - cell.rect.height) <= 1, "\(cell.rect)")
  }

  @Test func theShapeOfNoPhotoIsTheOneAllPhotosShare() throws {
    var document = try collage([(600, 400), (400, 600), (500, 500)])
    #expect(document.shape(of: nil) == .original)

    document.setShape(.square, of: 1)

    #expect(document.shape(of: 1) == .square)
    #expect(document.shape(of: 0) == .original)
    #expect(document.shape(of: nil) == nil)
    #expect(document.shape(of: 7) == nil)
  }

  @Test func appendedPhotosGoToTheEndWithNewIdsAndTheAllPhotosShape() throws {
    var document = try collage([(600, 400), (400, 600), (500, 500)], shape: .square)
    document.setShape(.original, of: 1)
    document.move(2, to: 0)
    let settings = document.settings

    document.append([
      try stubOriginal(width: 900, height: 300), try stubOriginal(width: 300, height: 900),
    ])

    #expect(document.photos.map(\.id) == [2, 0, 1, 3, 4])
    #expect(document.photos.map(\.shape) == [.square, .square, .original, .square, .square])
    #expect(
      document.photos.suffix(2).map(\.original.pixelSize) == [
        PixelSize(width: 900, height: 300), PixelSize(width: 300, height: 900),
      ])
    #expect(document.settings == settings)
  }

  @Test func appendingStopsAtSixteenPhotos() throws {
    var document = try collage(Array(repeating: (600, 400), count: 14))
    #expect(document.freePlaces == 2)

    document.append(try stubOriginals(5))

    #expect(document.photos.map(\.id) == Array(0..<16))
    #expect(document.freePlaces == 0)

    let full = document
    document.append(try stubOriginals(1))
    #expect(document == full)
  }

  @Test func anIdIsNeverGivenOutTwice() throws {
    var document = try collage([(600, 400), (400, 600), (500, 500)])

    document.remove(2)
    document.append(try stubOriginals(1))
    document.remove(0)
    document.append(try stubOriginals(2))

    #expect(document.photos.map(\.id) == [1, 3, 4, 5])
  }

  @Test func unknownIdsChangeNothing() throws {
    let document = try collage([(600, 400), (400, 600)])
    var edited = document

    edited.move(7, to: 0)
    edited.setShape(.square, of: 7)
    edited.remove(7)
    #expect(edited == document)

    edited.move(1, to: 0)
    #expect(edited != document)
  }
}

extension CollageDocumentTests {
  @Test func aFreeCollageStartsWithItsMarginLinkedToTheSpacing() throws {
    var document = try collage([(600, 400)], spacing: 30)
    document.format = .free

    #expect(document.isMarginLinked)
    document.spacing = CollageSpacing(clamping: 80)
    #expect(document.settings.effectiveMargin.px == 80)
  }

  @Test func unlinkingStartsTheMarginAtTheSpacingAndLinkingFollowsItAgain() throws {
    var document = try collage([(600, 400)], spacing: 30)
    document.format = .free

    document.setMarginLinked(false)
    #expect(!document.isMarginLinked)
    #expect(document.margin?.px == 30)

    document.setMargin(CollageMargin(clamping: 200))
    document.spacing = CollageSpacing(clamping: 10)
    #expect(document.settings.effectiveMargin.px == 200)

    document.setMarginLinked(true)
    #expect(document.isMarginLinked)
    #expect(document.settings.effectiveMargin.px == 10)
  }

  /// While linked there is no "Rand" slider, so nothing may set a margin of its own.
  @Test func aLinkedMarginIgnoresAMarginOfItsOwn() throws {
    var document = try collage([(600, 400)], spacing: 30)
    document.format = .free
    let unchanged = document

    document.setMargin(CollageMargin(clamping: 200))

    #expect(document == unchanged)
    #expect(document.isMarginLinked)
  }

  @Test func linkingStateThatHoldsChangesNothing() throws {
    var document = try collage([(600, 400)], spacing: 30)
    document.format = .free
    let linked = document
    document.setMarginLinked(true)
    #expect(document == linked)

    document.setMarginLinked(false)
    document.setMargin(CollageMargin(clamping: 120))
    let unlinked = document
    document.setMarginLinked(false)
    #expect(document == unlinked)
  }
}

func stubOriginal(width: Int, height: Int) throws -> LoadedOriginal {
  LoadedOriginal(
    file: SourceFile(
      owning: try SourceFile.newSlot(pathExtension: "jpg"), originalName: "stub.jpg"),
    pixelSize: PixelSize(width: width, height: height),
    preview: try makeImage(width: 1, height: 1) { _ in })
}

func stubOriginals(_ count: Int) throws -> [LoadedOriginal] {
  try (0..<count).map { _ in try stubOriginal(width: 600, height: 400) }
}

func collage(
  _ sizes: [(Int, Int)], canvas: CollageCanvas = .portrait3x4, spacing: Int = 57,
  shape: CollageShape = .original
) throws -> CollageDocument {
  var settings = CollageSettings()
  settings.format = .instagram(canvas)
  settings.spacing = CollageSpacing(clamping: spacing)
  settings.shape = shape
  let originals = try sizes.map { try stubOriginal(width: $0.0, height: $0.1) }
  return try #require(CollageDocument(originals: originals, settings: settings))
}
