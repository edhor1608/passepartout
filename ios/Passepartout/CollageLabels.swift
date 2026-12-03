import PassepartoutKit

extension CollageCanvas {
  var label: String {
    switch self {
    case .portrait3x4: "3:4"
    case .square: "1:1"
    case .landscape3x2: "3:2"
    }
  }

  var spokenName: String {
    switch self {
    case .portrait3x4: "Hochformat 3 zu 4"
    case .square: "Quadrat 1 zu 1"
    case .landscape3x2: "Querformat 3 zu 2"
    }
  }

  /// How "Frei" names arranging the photos on this canvas.
  var arrangementLabel: String {
    switch self {
    case .portrait3x4: "Hoch"
    case .square: "Quadratisch"
    case .landscape3x2: "Quer"
    }
  }

  var arrangementSymbol: String {
    switch self {
    case .portrait3x4: "rectangle.portrait"
    case .square: "square"
    case .landscape3x2: "rectangle"
    }
  }
}

extension CollageFormat {
  var label: String {
    switch self {
    case .instagram(let canvas): canvas.label
    case .free: "Frei"
    }
  }

  var spokenName: String {
    switch self {
    case .instagram(let canvas): canvas.spokenName
    case .free: "Freies Format"
    }
  }
}

extension CollageShape {
  var label: String {
    switch self {
    case .original: "Original"
    case .square: "Quadrat"
    }
  }
}
