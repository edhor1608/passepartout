import PassepartoutKit
import SwiftUI

/// The spacing, the margin of a free collage, and the shape of what is selected: one photo, or
/// all photos while none is.
struct CollageInspector: View {
  let session: CollageSession
  let document: CollageDocument
  @Binding var selection: CollagePhoto.ID?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var selected: (number: Int, photo: CollagePhoto)? {
    guard let index = document.photos.firstIndex(where: { $0.id == selection }) else { return nil }
    return (index + 1, document.photos[index])
  }

  var body: some View {
    VStack(spacing: 4) {
      let isFree = document.format == .free
      pixelRow(
        "Abstand", px: document.spacing.px, range: CollageSpacing.range,
        spokenTitle: isFree && document.isMarginLinked ? "Abstand und Rand" : nil,
        showsLink: isFree
      ) { px in
        session.edit { $0.spacing = CollageSpacing(clamping: px) }
      }
      if isFree && !document.isMarginLinked {
        pixelRow(
          "Rand", px: document.settings.effectiveMargin.px, range: CollageMargin.range,
          reservesLink: true
        ) { px in
          session.edit { $0.setMargin(CollageMargin(clamping: px)) }
        }
      }
      shapeRow
    }
    .font(.subheadline)
    .inspectorPanel()
  }

  /// A slider over whole pixels. `set` takes any value and clamps it.
  private func pixelRow(
    _ title: String, px: Int, range: ClosedRange<Int>, spokenTitle: String? = nil,
    showsLink: Bool = false, reservesLink: Bool = false, set: @escaping (Int) -> Void
  ) -> some View {
    HStack(spacing: 12) {
      // As wide as the longer of the two titles, so both sliders start at the same x.
      Text("Abstand")
        .hidden()
        .overlay(alignment: .leading) { Text(title) }
        .accessibilityHidden(true)
      // No `step`: iOS 26 draws a tick for every step, and the binding rounds to whole pixels.
      Slider(
        value: Binding(get: { Double(px) }, set: { set(Int($0.rounded())) }),
        in: Double(range.lowerBound)...Double(range.upperBound)
      ) {
        Text(spokenTitle ?? title)
      }
      .accessibilityValue("\(px) Pixel")
      // Without a `step` VoiceOver would move the slider by a tenth of its range.
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: set(px + 1)
        case .decrement: set(px - 1)
        @unknown default: break
        }
      }
      Text("\(range.upperBound) px")
        .hidden()
        .overlay(alignment: .trailing) { Text("\(px) px") }
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      if showsLink {
        linkButton
      } else if reservesLink {
        // Keeps this slider as wide as the one above it.
        linkButton.hidden().accessibilityHidden(true)
      }
    }
    .frame(minHeight: 44)
  }

  /// Links the margin of a free collage to the spacing, or gives it a slider of its own.
  private var linkButton: some View {
    let isLinked = document.isMarginLinked
    return Button(
      isLinked ? "Rand vom Abstand lösen" : "Rand an den Abstand koppeln", systemImage: "link"
    ) {
      withAnimation(reduceMotion ? nil : .snappy) {
        session.edit { $0.setMarginLinked(!isLinked) }
      }
    }
    .labelStyle(.iconOnly)
    .buttonStyle(.bordered)
    .tint(isLinked ? .accentColor : .secondary)
    .accessibilityValue(isLinked ? "gekoppelt" : "getrennt")
  }

  private var shapeRow: some View {
    HStack(spacing: 12) {
      scope
      Picker(
        selected.map { "Form von Foto \($0.number)" } ?? "Form aller Fotos",
        selection: Binding(
          get: { document.shape(of: selected?.photo.id) },
          set: { shape in
            guard let shape else { return }
            let id = selected?.photo.id
            withAnimation(.snappy) { session.edit { $0.setShape(shape, of: id) } }
          })
      ) {
        ForEach(CollageShape.allCases, id: \.self) { Text($0.label).tag(CollageShape?.some($0)) }
      }
      .pickerStyle(.segmented)
      if let selected {
        Button("Foto \(selected.number) entfernen", systemImage: "trash", role: .destructive) {
          selection = nil
          withAnimation(.snappy) { session.edit { $0.remove(selected.photo.id) } }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .disabled(!document.canRemove)
      }
    }
    .frame(minHeight: 44)
  }

  @ViewBuilder private var scope: some View {
    if let selected {
      Button {
        selection = nil
      } label: {
        HStack(spacing: 4) {
          Text("Foto \(selected.number)")
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .foregroundStyle(.tint)
      .accessibilityLabel("Foto \(selected.number), zurück zu allen Fotos")
    } else {
      VStack(alignment: .leading, spacing: 0) {
        Text("Alle Fotos")
        if document.uniformShape == nil {
          Text("Gemischt")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .fixedSize()
    }
  }
}

extension View {
  /// The rounded panel below the collage.
  func inspectorPanel() -> some View {
    padding(.horizontal, 16)
      .padding(.vertical, 8)
      .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
      .padding([.horizontal, .bottom], 12)
  }
}
