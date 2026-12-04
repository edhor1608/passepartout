import Foundation
import Testing

@testable import PassepartoutKit

@MainActor
struct OriginalTransferTests {
  /// A transfer given up while its watcher sleeps must not report the progress its source makes
  /// afterwards, or a stale fraction can overwrite the photo's next attempt.
  @Test(.timeLimit(.minutes(1)))
  func anAbandonedTransferReportsNoMoreProgress() async throws {
    let source = StalledSource()
    var reported: [Double?] = []
    let transfer = OriginalTransfer(source, stallTimeout: .milliseconds(400)) {
      reported.append($0)
    }
    let loading = Task { try await transfer.file() }
    try await waitUntil { source.loads == 1 }

    transfer.abandon()
    source.progress.completedUnitCount = 50
    #expect(try await loading.value == nil)
    try await Task.sleep(for: .milliseconds(300))

    #expect(reported.isEmpty, "\(reported)")
  }
}
