import Foundation

/// Where each photo goes on the paper, in output pixels.
///
/// For every document:
/// - cells keep the document's order, left to right, top to bottom;
/// - cells in a row share one height and are exactly `spacing` apart, and so are the rows;
/// - every row starts and ends at the same x;
/// - on an Instagram canvas the block of rows is centred at least `spacing` from each edge;
/// - a free collage has the block of its shape canvas, and its paper is that block with exactly
///   the margin on all four sides;
/// - every cell is at least 1 pixel wide and high.
///
/// Of all ways to cut the ordered photos into consecutive rows, the layout takes the one with the
/// largest geometric mean of photo areas at the largest block that fits. Equal means go to fewer
/// rows, then to fewer photos in the first rows.
public struct CollageLayout: Sendable {
  public struct Cell: Identifiable, Sendable {
    public let photo: CollagePhoto
    public let rect: PixelRect

    public var id: CollagePhoto.ID { photo.id }
  }

  /// The size of the paper.
  public let canvas: PixelSize
  public let cells: [Cell]

  init(_ document: CollageDocument) {
    let problem = RowProblem(document)
    // The bounds of the canvas, the spacing, the photo count and `AspectRatio` leave a split
    // that fits, and `CollageLayoutTests` sweeps them.
    guard let split = problem.bestSplit() else {
      preconditionFailure("no row split fits \(problem.aspects) in \(problem.inner)")
    }
    self.init(document, rows: problem, split: split)
  }

  /// The cells of one split of `problem`, which must be the document's.
  init(_ document: CollageDocument, rows problem: RowProblem, split: RowSplit) {
    let spacing = problem.spacing
    let rows = split.rows(photoCount: problem.count)
    let rowGaps = (rows.count - 1) * spacing
    func rowHeights(blockWidth: Int) -> [Int] {
      rows.map { row in
        let height = Double(blockWidth - (row.count - 1) * spacing) / problem.sum(row)
        return Int(height.rounded(.down))
      }
    }
    var blockWidth = Int(split.blockWidth.rounded(.down))
    var heights = rowHeights(blockWidth: blockWidth)
    // Floating-point rounding can push a floored row height over by one pixel.
    while heights.reduce(0, +) + rowGaps > problem.inner.height {
      blockWidth -= 1
      heights = rowHeights(blockWidth: blockWidth)
    }

    let blockHeight = heights.reduce(0, +) + rowGaps
    let canvas: PixelSize
    let left: Int
    var y: Int
    switch document.format {
    case .instagram(let chosen):
      canvas = chosen.size
      left = (canvas.width - blockWidth) / 2
      y = (canvas.height - blockHeight) / 2
    case .free:
      let margin = document.settings.effectiveMargin.px
      canvas = PixelSize(width: blockWidth + 2 * margin, height: blockHeight + 2 * margin)
      left = margin
      y = margin
    }
    var cells: [Cell] = []
    for (row, height) in zip(rows, heights) {
      let widths = apportion(
        blockWidth - (row.count - 1) * spacing, weights: Array(problem.aspects[row]))
      var x = left
      for (index, width) in zip(row, widths) {
        cells.append(
          Cell(
            photo: document.photos[index],
            rect: PixelRect(x: x, y: y, width: width, height: height)))
        x += width + spacing
      }
      y += height + spacing
    }
    self.canvas = canvas
    self.cells = cells
  }
}

extension CollageLayout {
  /// The place in the order a photo dropped at this point of the canvas takes: the cell that
  /// contains the point, else the nearest one, and of equally near cells the earlier one. A cell
  /// contains its left and top edge but not its right and bottom one, so an edge two cells share
  /// belongs to the cell that starts there. `nil` beside the canvas, where letting go calls the
  /// drag off.
  public func dropIndex(x: Double, y: Double) -> Int? {
    guard (0..<Double(canvas.width)).contains(x), (0..<Double(canvas.height)).contains(y) else {
      return nil
    }
    func contains(_ rect: PixelRect) -> Bool {
      (Double(rect.x)..<Double(rect.x + rect.width)).contains(x)
        && (Double(rect.y)..<Double(rect.y + rect.height)).contains(y)
    }
    func squaredDistance(to rect: PixelRect) -> Double {
      let dx = max(Double(rect.x) - x, 0, x - Double(rect.x + rect.width))
      let dy = max(Double(rect.y) - y, 0, y - Double(rect.y + rect.height))
      return dx * dx + dy * dy
    }
    return cells.firstIndex { contains($0.rect) }
      ?? cells.indices.min { first, second in
        squaredDistance(to: cells[first].rect) < squaredDistance(to: cells[second].rect)
      }
  }
}

/// Splits `total` into integers proportional to `weights` that add up to exactly `total`: floors
/// first, then one more each to the largest remainders, earlier entries first on a tie.
private func apportion(_ total: Int, weights: [Double]) -> [Int] {
  let sum = weights.reduce(0, +)
  let exact = weights.map { Double(total) * $0 / sum }
  var shares = exact.map { Int($0.rounded(.down)) }
  let remainders = zip(exact, shares).map { $0 - Double($1) }
  let byRemainder = shares.indices.sorted { first, second in
    remainders[first] != remainders[second]
      ? remainders[first] > remainders[second] : first < second
  }
  for index in byRemainder.prefix(total - shares.reduce(0, +)) { shares[index] += 1 }
  return shares
}
