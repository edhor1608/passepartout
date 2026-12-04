import PassepartoutKit
import PhotosUI
import SwiftUI

/// One screen without scrolling: the stage takes the height the bar and the inspector leave.
struct CollageEditor: View {
  enum Status {
    case editing(CollageNotice?)
    case saving
    case saved
    case pickingMore
    case loadingMore(CollageLoad)
  }

  let session: CollageSession
  let document: CollageDocument
  let status: Status
  @State private var selection: CollagePhoto.ID?
  @State private var pickedMore: [PhotosPickerItem] = []

  /// Nothing changes the collage while it saves or more photos are on their way.
  private var isLocked: Bool {
    switch status {
    case .editing, .saved: false
    case .saving, .pickingMore, .loadingMore: true
    }
  }

  private var adding: CollageLoad? {
    if case .loadingMore(let load) = status { load } else { nil }
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        if case .editing(let notice?) = status {
          CollageNoticeBanner(notice: notice)
            .fixedSize(horizontal: false, vertical: true)
            .padding([.horizontal, .bottom], 12)
        }
        CollageStage(session: session, document: document, selection: $selection)
          .disabled(isLocked)
        CollageInspector(session: session, document: document, selection: $selection)
          .disabled(isLocked)
          .accessibilityHidden(adding != nil)
          // Over the controls, which are locked anyway, so the collage above does not move.
          .overlay {
            if let adding { AddingPhotos(load: adding, cancel: session.close) }
          }
      }
      // The screen cannot scroll, so text stops growing where the stage would get too small.
      .dynamicTypeSize(...DynamicTypeSize.accessibility1)
      .background(Color(.systemGroupedBackground))
      .navigationTitle("Collage")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .principal) { title }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Fotos hinzufügen", systemImage: "plus") { session.openPickerForMore() }
            .disabled(isLocked || document.freePlaces == 0)
        }
        if case .saved = status {
          ToolbarItem(placement: .confirmationAction) {
            Button("Fertig") { session.close() }
          }
        } else {
          ToolbarItem(placement: .cancellationAction) {
            Button("Abbrechen") { session.close() }
              .disabled(isLocked)
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Sichern") { session.save() }
              .disabled(isLocked)
          }
        }
      }
    }
    // Inside the cover, because the start screen below cannot present over it.
    .photosPicker(
      isPresented: Binding(
        get: { if case .pickingMore = status { true } else { false } },
        set: { isPresented in if !isPresented { session.pick([]) } }),
      selection: $pickedMore,
      // A full collage never opens the picker, and a limit of zero would mean no limit.
      maxSelectionCount: max(document.freePlaces, 1),
      selectionBehavior: .ordered,
      matching: .images,
      preferredItemEncoding: .current,
      photoLibrary: .shared()
    )
    .onChange(of: pickedMore) { _, items in
      guard !items.isEmpty else { return }
      session.pick(LibraryPhoto.preferred(items))
      pickedMore = []
    }
  }

  @ViewBuilder private var title: some View {
    switch status {
    case .editing, .pickingMore, .loadingMore:
      Text("Collage")
        .font(.headline)
    case .saving:
      HStack(spacing: 8) {
        ProgressView()
        Text("Sichert …")
      }
      .font(.headline)
    case .saved:
      Label("Gesichert", systemImage: "checkmark.circle.fill")
        .labelStyle(.titleAndIcon)
        .font(.headline)
        .foregroundStyle(.green)
    }
  }
}

/// Takes the inspector's place while more photos load.
private struct AddingPhotos: View {
  let load: CollageLoad
  let cancel: () -> Void

  var body: some View {
    VStack(spacing: 4) {
      ProgressView(value: Double(load.finished), total: Double(load.total)) {
        Text("Lädt \(min(load.finished + 1, load.total)) von \(load.total) …")
          .monospacedDigit()
      }
      Button("Hinzufügen abbrechen", action: cancel)
        .frame(minHeight: 44)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .font(.subheadline)
    .inspectorPanel()
  }
}

private struct CollageNoticeBanner: View {
  let notice: CollageNotice

  var body: some View {
    switch notice {
    case .libraryBlocked(let blocker): LibraryBlockerBanner(blocker: blocker)
    case .photosDropped(let count):
      banner(
        count == 1
          ? "1 Foto ließ sich nicht laden und fehlt in der Collage."
          : "\(count) Fotos ließen sich nicht laden und fehlen in der Collage.")
    case .notSaved(let failure): banner(failure.collageMessage)
    }
  }

  private func banner(_ text: String) -> some View {
    Text(text)
      .font(.subheadline)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding()
      .background(.yellow.opacity(0.15), in: .rect(cornerRadius: 12))
  }
}

extension PhotoFailure {
  fileprivate var collageMessage: String {
    switch self {
    case .notSaved: "Die Mediathek hat die Collage nicht angenommen."
    case .storageFull: "Der iPhone-Speicher ist voll."
    case .unreadable: "Ein Original ist nicht mehr lesbar. Wähle die Fotos neu aus."
    case .renderFailed, .notLoaded, .tooSmall:
      "Die Collage ließ sich nicht erstellen. Versuche es noch einmal."
    }
  }
}
