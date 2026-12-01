import Foundation

enum QueueError: Error { case full }
@MainActor protocol AlarmBackend {
    // true means alerting, snoozed, or paused. A foreground refresh must preserve these.
    func live() throws -> [UUID: Bool]
    func remove(_ id: UUID) throws
    func install(_ item: AlarmItem) async throws
}
struct QueueResult {
    var scheduled: [AlarmItem]
    var firstMissing: AlarmItem?
    var issue: String?
}
@MainActor final class AlarmQueue {
    private(set) var ledger: [UUID: AlarmItem]
    private let persist: ([UUID: AlarmItem]) -> Void
    init(ledger: [UUID: AlarmItem], persist: @escaping ([UUID: AlarmItem]) -> Void) {
        self.ledger = ledger
        self.persist = persist
    }
    func reconcile(_ proposed: [AlarmItem], backend: AlarmBackend, legacy: Set<UUID>, now: Date = Date(),
                   keepActive: (AlarmItem) -> Bool) async throws -> QueueResult {
        let desired = Dictionary(uniqueKeysWithValues: proposed.map { ($0.id, $0) })
        var live = try backend.live()
        var errors: [String] = []
        for (id, active) in live {
            guard desired[id] == nil, let old = ledger[id] else {
                if desired[id] == nil && legacy.contains(id) {
                    do { try backend.remove(id); live.removeValue(forKey: id) }
                    catch { errors.append(error.localizedDescription) }
                }
                continue
            }
            // At the firing boundary AlarmKit can still report "scheduled" briefly.
            let justDue = (0...90).contains(now.timeIntervalSince(old.date))
            if (active || justDue) && keepActive(old) { continue }
            do { try backend.remove(id); live.removeValue(forKey: id) }
            catch { errors.append(error.localizedDescription) }
        }
        for item in proposed {
            if Task.isCancelled { throw CancellationError() }
            let id = item.id
            if live[id] == true && keepActive(item) { continue }
            if live[id] != nil && ledger[id] == item { continue }
            var fallback: AlarmItem?
            do {
                if live[id] != nil {
                    let old = ledger[id]
                    try backend.remove(id)
                    live.removeValue(forKey: id)
                    if old?.date == item.date { fallback = old }
                }
                // Journal before the async call. An interrupted write can be recovered from the OS list.
                ledger[id] = item
                persist(ledger)
                do { try await backend.install(item) }
                catch QueueError.full {
                    let later = live.compactMap { pair -> AlarmItem? in
                        guard !pair.value, let other = desired[pair.key], other.kind != .test,
                              item.kind == .test || other.date > item.date else { return nil }
                        return other
                    }.max(by: { $0.date < $1.date })
                    guard let later else { break }
                    try backend.remove(later.id)
                    live.removeValue(forKey: later.id)
                    fallback = later
                    try await backend.install(item)
                }
                live[id] = false
            } catch {
                errors.append("\(item.title) · \(error.localizedDescription)")
                // Preserve an already valid firing time if a sound change or capacity swap fails.
                if let fallback {
                    do {
                        ledger[fallback.id] = fallback
                        persist(ledger)
                        try await backend.install(fallback)
                        live[fallback.id] = false
                    } catch { errors.append(error.localizedDescription) }
                }
                break
            }
        }
        let final = try backend.live()
        ledger = ledger.filter { final[$0.key] != nil }
        persist(ledger)
        let scheduled = ledger.values.sorted { $0.date < $1.date }
        let missing = proposed.first { final[$0.id] == nil || (final[$0.id] != true && ledger[$0.id] != $0) }
        return QueueResult(scheduled: scheduled, firstMissing: missing, issue: errors.first)
    }
}
