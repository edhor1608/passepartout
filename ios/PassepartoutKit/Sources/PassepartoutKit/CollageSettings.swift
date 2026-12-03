import Foundation

/// An Instagram size: the paper of a collage, or what a free collage arranges its photos on. Both
/// sides are at least 1440 pixels, which `CollageLayout` relies on.
public enum CollageCanvas: CaseIterable, Sendable {
  case portrait3x4
  case square
  case landscape3x2

  public var size: PixelSize {
    switch self {
    case .portrait3x4: PixelSize(width: 1440, height: 1920)
    case .square: PixelSize(width: 1440, height: 1440)
    case .landscape3x2: PixelSize(width: 2160, height: 1440)
    }
  }
}

/// The paper of a finished collage.
public enum CollageFormat: Hashable, CaseIterable, Sendable {
  case instagram(CollageCanvas)
  /// The paper is cut to the photos plus a margin. It carries no canvas, because
  /// `CollageSettings.freeShape` has to outlive a visit to an Instagram canvas.
  case free

  public static let allCases = CollageCanvas.allCases.map(instagram) + [free]
}

/// The white gap in output pixels between photos, and around them on an Instagram canvas. Always
/// inside `range`.
public struct CollageSpacing: Equatable, Sendable {
  public static let range = 0...150
  public let px: Int

  public init(clamping px: Int) {
    self.px = min(max(px, Self.range.lowerBound), Self.range.upperBound)
  }
}

/// The white around the photos of a free collage, in output pixels. Always inside `range`.
public struct CollageMargin: Equatable, Sendable {
  public static let range = 0...300
  public let px: Int

  public init(clamping px: Int) {
    self.px = min(max(px, Self.range.lowerBound), Self.range.upperBound)
  }
}

public enum CollageShape: CaseIterable, Sendable {
  case original
  case square
}

/// What a new collage starts with, and all that outlives one collage.
public struct CollageSettings: Equatable, Sendable {
  public var format = CollageFormat.instagram(.portrait3x4)
  /// The canvas a free collage arranges its photos on before the paper is cut.
  public var freeShape = CollageCanvas.portrait3x4
  public var spacing = CollageSpacing(clamping: defaultBorderPx)
  /// `nil` until the user sets it, and the margin follows the spacing until then.
  public var margin: CollageMargin?
  /// The shape last given to all photos at once.
  public var shape = CollageShape.original

  public init() {}

  /// The canvas the rows are arranged on.
  var arrangement: CollageCanvas {
    switch format {
    case .instagram(let canvas): canvas
    case .free: freeShape
    }
  }

  /// The margin a free collage gets.
  public var effectiveMargin: CollageMargin { margin ?? CollageMargin(clamping: spacing.px) }
}

/// Where the settings outlive the app, as two closures so tests can replace it.
public struct CollageSettingsStore: Sendable {
  var load: @Sendable () -> CollageSettings
  var save: @Sendable (CollageSettings) -> Void

  /// Each field is read on its own: a missing, mistyped or unknown value gives that field's
  /// default, and a spacing or margin out of range is clamped. `nil` is the app's standard
  /// defaults.
  public static func userDefaults(suiteName: String? = nil) -> CollageSettingsStore {
    // `UserDefaults` is not `Sendable`, so each closure opens the suite by name.
    @Sendable func defaults() -> UserDefaults { UserDefaults(suiteName: suiteName) ?? .standard }
    return CollageSettingsStore(
      load: {
        let defaults = defaults()
        var settings = CollageSettings()
        let formatName = defaults.object(forKey: formatKey) as? String
        if let format = CollageFormat.allCases.first(where: { $0.storedName == formatName }) {
          settings.format = format
        }
        let freeShapeName = defaults.object(forKey: freeShapeKey) as? String
        if let freeShape = CollageCanvas.allCases.first(where: { $0.storedName == freeShapeName }) {
          settings.freeShape = freeShape
        }
        if let spacing = defaults.object(forKey: spacingKey) as? Int {
          settings.spacing = CollageSpacing(clamping: spacing)
        }
        if let margin = defaults.object(forKey: marginKey) as? Int {
          settings.margin = CollageMargin(clamping: margin)
        }
        let shapeName = defaults.object(forKey: shapeKey) as? String
        if let shape = CollageShape.allCases.first(where: { $0.storedName == shapeName }) {
          settings.shape = shape
        }
        return settings
      },
      save: { settings in
        let defaults = defaults()
        defaults.set(settings.format.storedName, forKey: formatKey)
        defaults.set(settings.freeShape.storedName, forKey: freeShapeKey)
        defaults.set(settings.spacing.px, forKey: spacingKey)
        // Setting `nil` removes the key, so a margin that follows the spacing leaves none.
        defaults.set(settings.margin?.px, forKey: marginKey)
        defaults.set(settings.shape.storedName, forKey: shapeKey)
      }
    )
  }
}

/// Named for the canvas it held before "Frei", and kept so those values still load.
private let formatKey = "collage.canvas"
private let freeShapeKey = "collage.freeShape"
private let spacingKey = "collage.spacing"
private let marginKey = "collage.margin"
private let shapeKey = "collage.shape"

extension CollageFormat {
  fileprivate var storedName: String {
    switch self {
    case .instagram(let canvas): canvas.storedName
    case .free: "free"
    }
  }
}

extension CollageCanvas {
  fileprivate var storedName: String {
    switch self {
    case .portrait3x4: "3:4"
    case .square: "1:1"
    case .landscape3x2: "3:2"
    }
  }
}

extension CollageShape {
  fileprivate var storedName: String {
    switch self {
    case .original: "original"
    case .square: "square"
    }
  }
}
