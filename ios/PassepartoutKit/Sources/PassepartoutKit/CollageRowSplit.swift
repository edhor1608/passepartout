import Foundation

/// What the rows are cut from: the cell aspects in the document's order and the room inside the
/// border. A row is the photos `start..<end`.
struct RowProblem {
  let aspects: [Double]
  let inner: PixelSize
  let spacing: Int
  private let prefixSums: [Double]

  init(_ document: CollageDocument) {
    let canvas = document.settings.arrangement.size
    let spacing = document.spacing.px
    let aspects = document.photos.map(\.cellAspect.value)
    var running = 0.0
    prefixSums =
      [0]
      + aspects.map { aspect in
        running += aspect
        return running
      }
    self.aspects = aspects
    self.spacing = spacing
    inner = PixelSize(width: canvas.width - 2 * spacing, height: canvas.height - 2 * spacing)
  }

  var count: Int { aspects.count }

  func sum(_ row: Range<Int>) -> Double { sum(row.lowerBound, row.upperBound) }

  func sum(_ start: Int, _ end: Int) -> Double { prefixSums[end] - prefixSums[start] }

  func narrowest(_ start: Int, _ end: Int) -> Double {
    var narrowest = aspects[start]
    var index = start + 1
    while index < end {
      narrowest = min(narrowest, aspects[index])
      index += 1
    }
    return narrowest
  }

  /// The split a scan over every `cuts` from 0 up keeps when each later split that `beats` its
  /// choice replaces it. `nil` when no split fits.
  func bestSplit() -> RowSplit? { search().best }

  /// `evaluated` counts the splits the search scored, so a test can see that it skips.
  func search() -> (best: RowSplit?, evaluated: Int) {
    var search = RowSearch(self)
    search.cutRows(before: count, cuts: 0, depth: 0)
    return (search.best, search.evaluated)
  }
}

/// One way to cut the ordered photos into consecutive rows, at the widest block that fits.
/// Bit `i` of `cuts` ends a row after photo `i`. Evaluating one allocates nothing and loops over
/// plain integers, which stay fast in debug builds too.
struct RowSplit {
  let cuts: Int
  let rowCount: Int
  let blockWidth: Double
  /// The log of the product of all photo heights, which ranks splits like the geometric mean of
  /// photo areas does.
  let score: Double

  /// `nil` when a row would be too low or a photo too narrow to keep one pixel after rounding.
  init?(cuts: Int, in problem: RowProblem) {
    let count = problem.count
    let spacing = problem.spacing
    func rowEnd(from start: Int) -> Int {
      var end = start + 1
      while end < count, cuts & (1 << (end - 1)) == 0 { end += 1 }
      return end
    }

    // Row r is (W - gaps_r) / sum_r high at block width W, so the block height is linear in W.
    var rowCount = 0
    var inverseSums = 0.0
    var gapOffset = 0.0
    var start = 0
    while start < count {
      let end = rowEnd(from: start)
      let sum = problem.sum(start, end)
      rowCount += 1
      inverseSums += 1 / sum
      gapOffset += Double((end - start - 1) * spacing) / sum
      start = end
    }
    let heightBound =
      (Double(problem.inner.height - (rowCount - 1) * spacing) + gapOffset) / inverseSums
    let blockWidth = min(Double(problem.inner.width), heightBound)

    var score = 0.0
    start = 0
    while start < count {
      let end = rowEnd(from: start)
      let height = (blockWidth - Double((end - start - 1) * spacing)) / problem.sum(start, end)
      guard Self.keepsOnePixel(height: height, narrowest: problem.narrowest(start, end)) else {
        return nil
      }
      score += Double(end - start) * log(height)
      start = end
    }
    self.cuts = cuts
    self.rowCount = rowCount
    self.blockWidth = blockWidth
    self.score = score
  }

  static func keepsOnePixel(height: Double, narrowest: Double) -> Bool {
    height >= AspectRatio.limit + 1 && narrowest * height >= 2
  }

  /// A higher score wins. Equal scores go to fewer rows, then to the split whose first
  /// different row is the shorter one.
  func beats(_ other: RowSplit) -> Bool {
    // The same rows in another order score equal up to rounding noise.
    if abs(score - other.score) > 1e-9 { return score > other.score }
    if rowCount != other.rowCount { return rowCount < other.rowCount }
    // Below the lowest cut only one of them has, the rows are the same, and that cut ends the
    // first different row earlier.
    let different = cuts ^ other.cuts
    return cuts & different & -different != 0
  }

  func rows(photoCount: Int) -> [Range<Int>] {
    var rows: [Range<Int>] = []
    var start = 0
    for end in 1...photoCount where end == photoCount || cuts & (1 << (end - 1)) != 0 {
      rows.append(start..<end)
      start = end
    }
    return rows
  }
}

/// Makes the choice of the scan over every `cuts` without evaluating most of them.
///
/// Rising `cuts` is a walk from the last row backwards: the start of the last row from 0 up,
/// below it the start of the row before, and so on. The search walks in that order and skips
/// the splits that share some last rows only when none of them can score within `margin` of the
/// best so far. A skipped split would not have replaced the best, so the best changes exactly
/// as in the scan.
///
/// A split that fits has no row higher than at the full inner width, and its heights with one
/// gap each fit the inner height plus one gap. So for every `m >= 0` its score, the sum of
/// `photos * ln(height)` over its rows, is at most `m * (innerHeight + spacing)` plus the sum
/// of `photos * ln(height) - m * (height + spacing)`. Each term is at most its largest value up
/// to the row's height at full width, which belongs to the row alone. The most the photos
/// before the fixed last rows can add is therefore one table over prefixes. Three `m` give
/// three such bounds.
private struct RowSearch {
  /// Times photo count over inner height plus one gap, where `m` gives the lowest bound when
  /// every row ends up lower than at full width.
  private static let multipliers = [0.25, 0.5, 1]
  /// A million times the 1e-9 within which `beats` asks the tie rules, and far above the
  /// rounding of the bound's own sums.
  private static let margin = 1e-6

  private(set) var best: RowSplit?
  private(set) var evaluated = 0
  private var floor = -Double.infinity
  private let problem: RowProblem
  private let stride: Int
  private let trackCount: Int
  /// By row and multiplier: the most the row adds, `-infinity` when no split holds it.
  private let rowBounds: [Double]
  /// By row and multiplier: the most the row and any rows before it add, with the multiplier's
  /// constant.
  private let splitBounds: [Double]
  /// By depth and multiplier: what the rows fixed so far add.
  private var suffixBounds: [Double]

  init(_ problem: RowProblem) {
    self.problem = problem
    let count = problem.count
    let stride = count + 1
    let spacing = Double(problem.spacing)
    let width = Double(problem.inner.width)
    let height = Double(problem.inner.height) + spacing
    let multipliers = Self.multipliers.map { $0 * Double(count) / height }
    let trackCount = multipliers.count

    var rowBounds = [Double](repeating: -.infinity, count: stride * stride * trackCount)
    for start in 0..<count {
      var narrowest = Double.infinity
      for end in (start + 1)...count {
        narrowest = min(narrowest, problem.aspects[end - 1])
        let photos = Double(end - start)
        // The same expression as in `RowSplit`, so a row that fails here fails in every split.
        let fullHeight =
          (width - Double((end - start - 1) * problem.spacing)) / problem.sum(start, end)
        guard RowSplit.keepsOnePixel(height: fullHeight, narrowest: narrowest) else { continue }
        let logFullHeight = log(fullHeight)
        for (track, multiplier) in multipliers.enumerated() {
          // The largest value is at height `photos / multiplier`, or at the full height before.
          rowBounds[(start * stride + end) * trackCount + track] =
            fullHeight * multiplier <= photos
            ? photos * logFullHeight - multiplier * (fullHeight + spacing)
            : photos * (log(photos / multiplier) - 1) - multiplier * spacing
        }
      }
    }

    var splitBounds = rowBounds
    for (track, multiplier) in multipliers.enumerated() {
      // The most the rows before each end add.
      var prefixBounds = [Double](repeating: -.infinity, count: stride)
      prefixBounds[0] = multiplier * height
      for end in 1...count {
        for start in 0..<end {
          let row = (start * stride + end) * trackCount + track
          splitBounds[row] += prefixBounds[start]
          prefixBounds[end] = max(prefixBounds[end], splitBounds[row])
        }
      }
    }

    self.stride = stride
    self.trackCount = trackCount
    self.rowBounds = rowBounds
    self.splitBounds = splitBounds
    suffixBounds = [Double](repeating: 0, count: stride * trackCount)
  }

  /// Tries every start of the row that ends before `end`, from 0 up. `cuts` holds the rows
  /// from `end` on, `depth` is their number.
  mutating func cutRows(before end: Int, cuts: Int, depth: Int) {
    var start = 0
    while start < end {
      let row = (start * stride + end) * trackCount
      if canBeatBest(row: row, depth: depth) {
        if start == 0 {
          consider(cuts)
        } else {
          var track = 0
          while track < trackCount {
            suffixBounds[(depth + 1) * trackCount + track] =
              suffixBounds[depth * trackCount + track] + rowBounds[row + track]
            track += 1
          }
          cutRows(before: start, cuts: cuts | 1 << (start - 1), depth: depth + 1)
        }
      }
      start += 1
    }
  }

  /// Whether a split with the fixed rows, this row and any rows before it can come within
  /// `margin` of the best so far.
  private func canBeatBest(row: Int, depth: Int) -> Bool {
    var track = 0
    while track < trackCount {
      guard suffixBounds[depth * trackCount + track] + splitBounds[row + track] > floor else {
        return false
      }
      track += 1
    }
    return true
  }

  private mutating func consider(_ cuts: Int) {
    evaluated += 1
    guard let split = RowSplit(cuts: cuts, in: problem) else { return }
    if let best, !split.beats(best) { return }
    best = split
    floor = split.score - Self.margin
  }
}
