import Foundation
import Observation

public enum CollagePhase: Sendable {
  case start
  case picking
  case loading(CollageLoad)
  /// Every picked photo failed to load.
  case nothingLoaded(CollageLoad)
  case editing(CollageDocument, notice: CollageNotice?)
  /// Edits wait until the library answered.
  case saving(CollageDocument)
  /// Exactly this document is in the library. An edit that changes it returns to `editing`.
  case saved(CollageDocument)
  /// The picker for more photos is open above the editor.
  case pickingMore(CollageDocument)
  /// More photos load for this document, which stays as it is until they are in.
  case loadingMore(CollageDocument, CollageLoad)
}

/// A pick on its way into a document. The queue lives here, so the phase is the whole state and a
/// load that waited for the app continues from it.
public struct CollageLoad: Sendable {
  public var total: Int { sources.count }
  /// Loaded or dropped so far.
  public internal(set) var finished = 0
  let sources: [any PhotoSource]
  var loaded: [LoadedOriginal] = []
  /// Set while the next photo needs the app on screen and it is not.
  var waitsForApp = false
}

public enum CollageNotice: Equatable, Sendable {
  /// Some picked photos did not load and are not in the collage.
  case photosDropped(Int)
  case notSaved(PhotoFailure)
  case libraryBlocked(LibraryBlocker)
}

/// Picked photos in, one collage in the library out.
///
/// Every call outside its state does nothing, so each is safe to repeat. A load or save that
/// finishes after the user moved on never changes the phase.
@MainActor
@Observable
public final class CollageSession {
  public private(set) var phase = CollagePhase.start

  /// The load or save in flight, for tests to await.
  private(set) var worker: Task<Void, Never>?
  private let library: PhotoLibrary
  private let settings: CollageSettingsStore
  private let stallTimeout: Duration
  /// Counts entered phases. A load remembers the count it started under and drops its result
  /// once the count moved on.
  private var run = 0
  private var transfer: OriginalTransfer?
  private var isInBackground = false

  /// `stallTimeout` is how long a transfer may report no progress before its photo is dropped.
  public init(
    library: PhotoLibrary = .system, settings: CollageSettingsStore = .userDefaults(),
    stallTimeout: Duration = .seconds(60)
  ) {
    self.library = library
    self.settings = settings
    self.stallTimeout = stallTimeout
  }

  public func openPicker() {
    guard case .start = phase else { return }
    enter(.picking)
  }

  /// Opens the picker for more photos, unless the collage is full.
  public func openPickerForMore() {
    switch phase {
    case .editing(let document, _), .saved(let document):
      if document.freePlaces > 0 { enter(.pickingMore(document)) }
    default: return
    }
  }

  /// The picker's result: a new collage of at most `CollageDocument.maxPhotoCount` photos, or
  /// more photos for the open one, as many as it has free places. Taking a pick in `start` and
  /// in the editor too makes the order in which SwiftUI reports the dismissal and the selection
  /// irrelevant.
  public func pick(_ sources: [any PhotoSource]) {
    switch phase {
    case .start, .picking:
      guard !sources.isEmpty else {
        if case .picking = phase { enter(.start) }
        return
      }
      let pick = sources.prefix(CollageDocument.maxPhotoCount)
      startLoading(.loading(CollageLoad(sources: Array(pick))))
    case .pickingMore(let document), .editing(let document, _), .saved(let document):
      guard !sources.isEmpty, document.freePlaces > 0 else {
        if case .pickingMore = phase { enter(.editing(document, notice: nil)) }
        return
      }
      let pick = sources.prefix(document.freePlaces)
      startLoading(.loadingMore(document, CollageLoad(sources: Array(pick))))
    case .loading, .nothingLoaded, .saving, .loadingMore: return
    }
  }

  /// Loads the same pick again.
  public func retryLoading() {
    guard case .nothingLoaded(let failed) = phase else { return }
    startLoading(.loading(CollageLoad(sources: failed.sources)))
  }

  /// Changes the document while it is in the editor or saved. A change clears the notice, ends
  /// `saved` unless the image stays the same, and stores settings that changed for the next
  /// collage.
  public func edit(_ change: (inout CollageDocument) -> Void) {
    let document: CollageDocument
    switch phase {
    case .editing(let current, _), .saved(let current): document = current
    default: return
    }
    var edited = document
    change(&edited)
    guard edited != document else { return }
    if edited.settings != document.settings { settings.save(edited.settings) }
    if case .saved = phase, edited.rendersSame(as: document) {
      enter(.saved(edited))
      return
    }
    enter(.editing(edited, notice: nil))
  }

  /// Renders the document and adds it to the library. Nothing leaves `saving` but its result, so
  /// a double tap adds one photo.
  public func save() {
    guard case .editing(let document, _) = phase else { return }
    enter(.saving(document))
    worker = Task { enter(await store(document)) }
  }

  /// Cancel and "Fertig". While more photos are picked or load, it gives up only those and
  /// keeps the collage. Ignored while saving.
  public func close() {
    switch phase {
    case .start, .saving: return
    case .pickingMore(let document), .loadingMore(let document, _):
      enter(.editing(document, notice: nil))
    case .picking, .loading, .nothingLoaded, .editing, .saved: enter(.start)
    }
  }

  /// Continues a load that waited for the app.
  public func appBecameActive() {
    isInBackground = false
    guard var load = phase.load, load.waitsForApp else { return }
    load.waitsForApp = false
    var resumed = phase
    resumed.load = load
    startLoading(resumed)
  }

  /// Gives up a handover that cannot run in the background, since iOS kills an app whose picker
  /// handover outlives its background time. Its photo loads again once the app is back.
  public func appMovedToBackground() {
    isInBackground = true
    if let transfer, !transfer.loadsInBackground { transfer.abandon() }
  }

  /// The one place a new phase begins. Whatever was in flight is stale from here on.
  @discardableResult
  private func enter(_ next: CollagePhase) -> Int {
    run += 1
    transfer?.abandon()
    transfer = nil
    phase = next
    return run
  }

  /// `loading` is `.loading` or `.loadingMore`.
  private func startLoading(_ loading: CollagePhase) {
    let started = enter(loading)
    worker = Task { await drain(started) }
  }

  private func drain(_ started: Int) async {
    while started == run, var load = phase.load {
      guard load.finished < load.total else {
        finishLoading(load)
        return
      }
      let source = load.sources[load.finished]
      guard !isInBackground || source.loadsInBackground else {
        load.waitsForApp = true
        phase.load = load
        return
      }
      let outcome = await read(source)
      guard started == run else { return }
      switch outcome {
      // The loop parks it while the app is away, or retries it once the app is back.
      case .abandoned: continue
      case .loaded(let original): load.loaded.append(original)
      case .dropped: break
      }
      load.finished += 1
      phase.load = load
    }
  }

  private enum ReadOutcome {
    case loaded(LoadedOriginal)
    case dropped
    case abandoned
  }

  private func read(_ source: any PhotoSource) async -> ReadOutcome {
    let transfer = OriginalTransfer(source, stallTimeout: stallTimeout)
    self.transfer = transfer
    do throws(PhotoFailure) {
      guard let file = try await transfer.file() else { return .abandoned }
      return .loaded(try await readOriginal(file))
    } catch {
      return .dropped
    }
  }

  private func finishLoading(_ load: CollageLoad) {
    let document: CollageDocument
    if case .loadingMore(var open, _) = phase {
      open.append(load.loaded)
      document = open
    } else if let new = CollageDocument(originals: load.loaded, settings: settings.load()) {
      document = new
    } else {
      enter(.nothingLoaded(load))
      return
    }
    let dropped = load.total - load.loaded.count
    enter(.editing(document, notice: dropped > 0 ? .photosDropped(dropped) : nil))
  }

  private func store(_ document: CollageDocument) async -> CollagePhase {
    if let blocker = await library.requestAddAccess() {
      return .editing(document, notice: .libraryBlocked(blocker))
    }
    do throws(PhotoFailure) {
      let jpeg = try await renderCollage(document)
      do {
        try await library.add(jpeg, "Collage-passepartout.jpg")
      } catch {
        throw .notSaved
      }
    } catch {
      return .editing(document, notice: .notSaved(error))
    }
    return .saved(document)
  }
}

extension CollagePhase {
  /// The load in flight, for a new collage or for more photos. Setting it outside those two
  /// phases does nothing.
  fileprivate var load: CollageLoad? {
    get {
      switch self {
      case .loading(let load), .loadingMore(_, let load): load
      case .start, .picking, .nothingLoaded, .editing, .saving, .saved, .pickingMore: nil
      }
    }
    set {
      guard let newValue else { return }
      switch self {
      case .loading: self = .loading(newValue)
      case .loadingMore(let document, _): self = .loadingMore(document, newValue)
      case .start, .picking, .nothingLoaded, .editing, .saving, .saved, .pickingMore: break
      }
    }
  }
}
