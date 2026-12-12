import Foundation

@MainActor
final class QuotaPolling {
    enum Mode { case disabled, collapsed, expanded }

    private let interval: Duration
    private let backgroundInterval: Duration
    private let refresh: () async -> Void
    private let clock = ContinuousClock()
    private let started = ContinuousClock.now
    private var lastCompleted: ContinuousClock.Instant?
    private var mode: Mode = .disabled
    private var refreshing = false
    private var task: Task<Void, Never>?

    init(interval: Duration = .seconds(60), backgroundInterval: Duration = .seconds(300),
         refresh: @escaping () async -> Void) {
        self.interval = interval
        self.backgroundInterval = backgroundInterval
        self.refresh = refresh
    }

    func setMode(_ mode: Mode) {
        guard self.mode != mode else { return }
        self.mode = mode
        guard !refreshing else { return }
        task?.cancel()
        task = nil
        schedule()
    }

    func stop() {
        setMode(.disabled)
        task?.cancel()
    }

    private func schedule() {
        let deadline: ContinuousClock.Instant
        switch mode {
        case .disabled: return
        case .collapsed: deadline = (lastCompleted ?? started).advanced(by: backgroundInterval)
        case .expanded: deadline = lastCompleted?.advanced(by: interval) ?? clock.now
        }
        task = Task { [weak self, clock] in
            if clock.now < deadline {
                do { try await clock.sleep(until: deadline) } catch { return }
            }
            guard let self, !Task.isCancelled else { return }
            refreshing = true
            await refresh()
            refreshing = false
            lastCompleted = clock.now
            task = nil
            schedule()
        }
    }
}
