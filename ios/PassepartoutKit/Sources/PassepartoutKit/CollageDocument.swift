import CoreGraphics

/// Width over height of a cell, always within 1:5...5:1. `CollageLayout` needs the bound to
/// guarantee a layout, so a wider panorama is centre-cropped to it.
struct AspectRatio: Equatable, Sendable {
  static let limit = 5.0
  static let square = AspectRatio(clamping: PixelSize(width: 1, height: 1))

  let value: Double

  init(clamping size: PixelSize) {
    value = min(max(Double(size.width) / Double(size.height), 1 / Self.limit), Self.limit)
  }
}

/// Holding `file` keeps the copy of the original on disk.
struct LoadedOriginal: Sendable {
  let file: SourceFile
  /// After the EXIF orientation.
  let pixelSize: PixelSize
  let preview: CGImage
}

public struct CollagePhoto: Identifiable, Equatable, Sendable {
  /// Given out once per collage: stable whatever the order becomes, and not reused after a
  /// photo is removed.
  public let id: Int
  public internal(set) var shape: CollageShape
  let original: LoadedOriginal

  public var preview: CGImage { original.preview }

  var cellAspect: AspectRatio {
    shape == .square ? .square : AspectRatio(clamping: original.pixelSize)
  }

  public static func == (lhs: CollagePhoto, rhs: CollagePhoto) -> Bool {
    lhs.id == rhs.id && lhs.shape == rhs.shape && lhs.original.file === rhs.original.file
  }
}

/// One collage: 1...16 photos with unique ids, their order and shapes, and the settings. No
/// method can break that. The last copy going away deletes the copies of the originals.
public struct CollageDocument: Equatable, Sendable {
  public static let maxPhotoCount = 16

  /// In the user's order: left to right, top to bottom.
  public private(set) var photos: [CollagePhoto]
  public private(set) var settings: CollageSettings
  private var nextID = 0

  public var format: CollageFormat {
    get { settings.format }
    set { settings.format = newValue }
  }

  public var freeShape: CollageCanvas {
    get { settings.freeShape }
    set { settings.freeShape = newValue }
  }

  public var spacing: CollageSpacing {
    get { settings.spacing }
    set { settings.spacing = newValue }
  }

  public var margin: CollageMargin? {
    get { settings.margin }
    set { settings.margin = newValue }
  }

  /// Linked, the margin of a free collage is the spacing and one slider sets both.
  public var isMarginLinked: Bool { settings.margin == nil }

  /// Unlinking starts the margin at the spacing, so the paper does not change.
  public mutating func setMarginLinked(_ linked: Bool) {
    guard linked != isMarginLinked else { return }
    settings.margin = linked ? nil : settings.effectiveMargin
  }

  /// Sets the margin of an unlinked free collage. While linked there is none to set.
  public mutating func setMargin(_ margin: CollageMargin) {
    guard !isMarginLinked else { return }
    settings.margin = margin
  }

  /// Whether both give the same image: the same photos, order and shapes on the same paper.
  /// Settings the image does not show, such as whether the margin is linked, do not count.
  func rendersSame(as other: CollageDocument) -> Bool {
    guard photos == other.photos, settings.format == other.settings.format,
      settings.spacing == other.settings.spacing
    else { return false }
    guard settings.format == .free else { return true }
    return settings.freeShape == other.settings.freeShape
      && settings.effectiveMargin == other.settings.effectiveMargin
  }

  /// The shape all photos share, `nil` when they differ.
  public var uniformShape: CollageShape? {
    let shape = photos.first?.shape
    return photos.allSatisfy { $0.shape == shape } ? shape : nil
  }

  public var canRemove: Bool { photos.count > 1 }

  public var freePlaces: Int { Self.maxPhotoCount - photos.count }

  public var layout: CollageLayout { CollageLayout(self) }

  /// `nil` unless there are 1...16 originals. Every photo starts with `settings.shape`.
  init?(originals: [LoadedOriginal], settings: CollageSettings) {
    guard (1...Self.maxPhotoCount).contains(originals.count) else { return nil }
    photos = []
    self.settings = settings
    append(originals)
  }

  /// Adds photos at the end, as many as there are free places, each with a new id and
  /// `settings.shape`.
  mutating func append(_ originals: [LoadedOriginal]) {
    for original in originals.prefix(freePlaces) {
      photos.append(CollagePhoto(id: nextID, shape: settings.shape, original: original))
      nextID += 1
    }
  }

  /// Puts the photo at `index` in the order, clamped to the valid range. An unknown id does
  /// nothing, here and below.
  public mutating func move(_ id: CollagePhoto.ID, to index: Int) {
    guard let from = photos.firstIndex(where: { $0.id == id }) else { return }
    let photo = photos.remove(at: from)
    photos.insert(photo, at: min(max(index, 0), photos.count))
  }

  /// The shape of one photo, or of all photos for `nil`, which is `uniformShape`.
  public func shape(of id: CollagePhoto.ID?) -> CollageShape? {
    guard let id else { return uniformShape }
    return photos.first { $0.id == id }?.shape
  }

  /// Sets the shape of one photo, or of all photos for `nil`. Only `nil` also sets
  /// `settings.shape`, which a new collage starts with.
  public mutating func setShape(_ shape: CollageShape, of id: CollagePhoto.ID?) {
    guard let id else {
      for index in photos.indices { photos[index].shape = shape }
      settings.shape = shape
      return
    }
    guard let index = photos.firstIndex(where: { $0.id == id }) else { return }
    photos[index].shape = shape
  }

  /// Does nothing for the last photo.
  public mutating func remove(_ id: CollagePhoto.ID) {
    guard canRemove else { return }
    photos.removeAll { $0.id == id }
  }
}
