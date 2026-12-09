import Foundation
import Testing

@testable import PassepartoutKit

struct CollageSettingsTests {
  @Test func aNewCollageStartsOnThreeToFourWithTheFrameBorderAndOriginalShapes() {
    let settings = CollageSettings()

    #expect(settings.format == .instagram(.portrait3x4))
    #expect(settings.freeShape == .portrait3x4)
    #expect(settings.spacing.px == 57)
    #expect(settings.margin == nil)
    #expect(settings.shape == .original)
  }

  @Test(arguments: [
    (CollageCanvas.portrait3x4, 1440, 1920), (.square, 1440, 1440), (.landscape3x2, 2160, 1440),
  ])
  func everyCanvasHasItsInstagramSize(canvas: CollageCanvas, width: Int, height: Int) {
    #expect(canvas.size == PixelSize(width: width, height: height))
  }

  @Test(arguments: [(-5, 0), (0, 0), (57, 57), (150, 150), (999, 150)])
  func spacingIsClampedToItsRange(requested: Int, px: Int) {
    #expect(CollageSpacing(clamping: requested).px == px)
  }

  @Test(arguments: [(-5, 0), (0, 0), (57, 57), (300, 300), (999, 300)])
  func marginIsClampedToItsRange(requested: Int, px: Int) {
    #expect(CollageMargin(clamping: requested).px == px)
  }

  @Test func theMarginFollowsTheSpacingUntilItIsSet() {
    var settings = CollageSettings()
    #expect(settings.effectiveMargin.px == 57)

    settings.spacing = CollageSpacing(clamping: 150)
    #expect(settings.effectiveMargin.px == 150)

    settings.margin = CollageMargin(clamping: 200)
    settings.spacing = CollageSpacing(clamping: 10)
    #expect(settings.effectiveMargin.px == 200)
  }

  @Test func aFreeCollageIsArrangedOnItsOwnShape() {
    var settings = CollageSettings()
    settings.format = .instagram(.square)
    settings.freeShape = .landscape3x2
    #expect(settings.arrangement == .square)

    settings.format = .free
    #expect(settings.arrangement == .landscape3x2)
  }
}

final class CollageSettingsStoreTests {
  let suiteName = "PassepartoutKitTests.\(UUID().uuidString)"
  let defaults: UserDefaults

  init() throws {
    defaults = try #require(UserDefaults(suiteName: suiteName))
  }

  deinit {
    defaults.removePersistentDomain(forName: suiteName)
  }

  var store: CollageSettingsStore { .userDefaults(suiteName: suiteName) }

  @Test func nothingStoredGivesTheDefaults() {
    #expect(store.load() == CollageSettings())
  }

  @Test(arguments: CollageFormat.allCases, CollageShape.allCases)
  func everyValueRoundTrips(format: CollageFormat, shape: CollageShape) {
    var settings = CollageSettings()
    settings.format = format
    settings.spacing = CollageSpacing(clamping: 12)
    settings.shape = shape

    store.save(settings)

    #expect(store.load() == settings)
  }

  /// The free shape is kept while an Instagram canvas is chosen too.
  @Test(arguments: CollageFormat.allCases, CollageCanvas.allCases)
  func theFreeShapeAndASetMarginRoundTrip(format: CollageFormat, freeShape: CollageCanvas) {
    var settings = CollageSettings()
    settings.format = format
    settings.freeShape = freeShape
    settings.margin = CollageMargin(clamping: 200)

    store.save(settings)

    #expect(store.load() == settings)
  }

  @Test func aMarginThatFollowsTheSpacingAgainIsNotLeftInTheStore() {
    var settings = CollageSettings()
    settings.margin = CollageMargin(clamping: 200)
    store.save(settings)

    settings.margin = nil
    store.save(settings)

    #expect(store.load().margin == nil)
  }

  @Test(arguments: [
    ("3:4", CollageFormat.instagram(.portrait3x4)), ("1:1", .instagram(.square)),
    ("3:2", .instagram(.landscape3x2)), ("free", .free),
  ])
  func readsTheStoredFormatNames(stored: String, format: CollageFormat) {
    defaults.set(stored, forKey: "collage.canvas")

    #expect(store.load().format == format)
  }

  @Test(arguments: [
    ("3:4", CollageCanvas.portrait3x4), ("1:1", .square), ("3:2", .landscape3x2),
  ])
  func readsTheStoredFreeShapeNames(stored: String, freeShape: CollageCanvas) {
    defaults.set(stored, forKey: "collage.freeShape")

    #expect(store.load().freeShape == freeShape)
  }

  @Test func whatWasStoredBeforeTheFreeFormatLoadsUnchanged() {
    defaults.set("3:2", forKey: "collage.canvas")
    defaults.set(20, forKey: "collage.spacing")
    defaults.set("square", forKey: "collage.shape")

    var expected = CollageSettings()
    expected.format = .instagram(.landscape3x2)
    expected.spacing = CollageSpacing(clamping: 20)
    expected.shape = .square
    #expect(store.load() == expected)
  }

  @Test func aBrokenValueFallsBackForItsFieldOnly() {
    defaults.set("4:5", forKey: "collage.canvas")
    defaults.set("free", forKey: "collage.freeShape")
    defaults.set("abc", forKey: "collage.spacing")
    defaults.set("abc", forKey: "collage.margin")
    defaults.set("square", forKey: "collage.shape")

    let settings = store.load()

    #expect(settings.format == .instagram(.portrait3x4))
    #expect(settings.freeShape == .portrait3x4)
    #expect(settings.spacing.px == 57)
    #expect(settings.margin == nil)
    #expect(settings.shape == .square)
  }

  @Test(arguments: [(999, 150), (-3, 0), (20, 20)])
  func aStoredSpacingIsClamped(stored: Int, px: Int) {
    defaults.set(stored, forKey: "collage.spacing")

    #expect(store.load().spacing.px == px)
  }

  @Test(arguments: [(999, 300), (-3, 0), (20, 20)])
  func aStoredMarginIsClamped(stored: Int, px: Int) {
    defaults.set(stored, forKey: "collage.margin")

    #expect(store.load().margin?.px == px)
  }
}
