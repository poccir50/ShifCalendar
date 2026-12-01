import AlarmKit
import BackgroundTasks
import SwiftUI
import UniformTypeIdentifiers

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: bytes) }
}

@MainActor final class ShiftStore: ObservableObject {
    @Published private(set) var data: WorkState
    @Published private(set) var alarms: [AlarmItem] = []
    @Published private(set) var firstMissing: AlarmItem?
    @Published private(set) var permission = "확인 중"
    @Published private(set) var issues = ""
    @Published private(set) var working = false
    @Published private(set) var loadFailure: String?
    @Published var notice: String?
    private let location: URL
    private let seeds: [String: YearSheet]
    let system = SystemAlarms()
    let links = CalendarLinks()
    private let queue: AlarmQueue
    private var worker: Task<Void, Never>?
    private var dirty = false
    private var test: AlarmItem?
    private let legacyIDs: Set<UUID>
    static let refreshID = "com.poccir50.shiftmatealarm.refresh"

    init() {
        let defaults = UserDefaults.standard
        location = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("shiftmate-v1.json")
        let decoder = JSONDecoder()
        let ledger = defaults.data(forKey: "shiftmate.2027.alarmLedger").flatMap { try? decoder.decode([UUID:AlarmItem].self, from: $0) } ?? [:]
        queue = AlarmQueue(ledger: ledger) { updated in
            if let bytes = try? JSONEncoder().encode(updated) { defaults.set(bytes, forKey: "shiftmate.2027.alarmLedger") }
        }
        let previousIDs = Set((defaults.stringArray(forKey: "shiftmate.alarmIDs") ?? []).compactMap(UUID.init(uuidString:)))
        legacyIDs = previousIDs
        let seedURL = Bundle.main.url(forResource: "calendar", withExtension: "json")
        seeds = seedURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? decoder.decode([String:YearSheet].self, from: $0) } ?? [:]
        var initial = WorkState(years: seeds)
        var failure: String?
        if FileManager.default.fileExists(atPath: location.path) {
            do { initial = try decoder.decode(WorkState.self, from: Data(contentsOf: location)); try initial.validate() }
            catch { failure = "저장 데이터를 읽지 못했습니다. 설정에서 백업을 복원해 주세요. \(error.localizedDescription)"; initial = WorkState(years: seeds) }
        } else if seeds.isEmpty {
            failure = "기본 회사 달력을 읽지 못했습니다. 앱 업데이트 또는 백업 복원이 필요합니다."
        } else {
            if let hour = defaults.object(forKey:"shiftmate.wakeHour") as? Int, let minute = defaults.object(forKey:"shiftmate.wakeMinute") as? Int,
               (0..<24).contains(hour), (0..<60).contains(minute) { initial.prefs.wake = String(format: "%02d:%02d", hour, minute) }
            if let old = defaults.string(forKey: "shiftmate.customSound"), let url = try? SoundFiles.url(old),
               FileManager.default.fileExists(atPath: url.path) {
                initial.prefs.customSound = old; initial.prefs.soundLabel = old; initial.prefs.playCustom = defaults.bool(forKey: "shiftmate.useCustomSound")
            }
            if !previousIDs.isEmpty, let prior = try? AlarmManager.shared.alarms {
                initial.prefs.wakeEnabled = prior.contains { alarm in
                    guard previousIDs.contains(alarm.id), case .fixed(let date)? = alarm.schedule else { return false }
                    return WorkTime.clock(date) == initial.prefs.wake && Roster(initial).info(date).shift == .day
                }
            }
        }
        data = initial
        loadFailure = failure
        if failure == nil && !FileManager.default.fileExists(atPath: location.path) {
            do { try replace(initial) }
            catch { loadFailure = "초기 데이터를 저장하지 못했습니다. " + error.localizedDescription }
        }
    }
    func replace(_ next: WorkState, recovering: Bool = false) throws {
        if let loadFailure, !recovering { throw AppIssue(loadFailure) }
        try next.validate()
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: location, options: .atomic)
        data = next
        if recovering { loadFailure = nil }
    }
    @discardableResult func edit(_ body: (inout WorkState) -> Void) -> Bool {
        do { var next = data; body(&next); try replace(next); refresh(); return true }
        catch { notice = error.localizedDescription; return false }
    }
    func authorizeAlarm() async throws {
        guard try await system.manager.requestAuthorization() == .authorized else { throw AppIssue("설정 → 앱 → ShiftMate → 알람에서 허용해 주세요.") }
    }
    func setEnabled(_ on: Bool) async {
        do { if on { try await authorizeAlarm() }; edit { $0.prefs.wakeEnabled = on } }
        catch { notice = error.localizedDescription; refresh() }
    }
    func testAlarm() async {
        do {
            try await authorizeAlarm()
            test = data.makeItem(id: AlarmItem.testID, date: Date().addingTimeInterval(15), title: "ShiftMate 테스트", kind: .test)
            await refresh().value
            if alarms.contains(where: { $0.id == AlarmItem.testID && $0.date > Date() }) { notice = "15초 테스트를 예약했습니다. 이제 화면을 잠가 주세요." }
            else { notice = issues.isEmpty ? "테스트 예약을 확인할 수 없습니다. 알람 목록을 확인해 주세요." : issues }
        } catch { notice = error.localizedDescription; refresh() }
    }
    @discardableResult func refresh() -> Task<Void, Never> {
        dirty = true
        if let worker { return worker }
        let task = Task { @MainActor in
            self.working = true
            while self.dirty {
                self.dirty = false
                await self.syncOnce()
            }
            self.working = false
            self.worker = nil
        }
        worker = task
        return task
    }
    private func syncOnce() async {
        guard loadFailure == nil else { issues = loadFailure ?? ""; return }
        var messages: [String] = []
        let linked = links.reconcile(data.events)
        if let message = linked.message { messages.append(message) }
        if linked.events != data.events {
            do { var next = data; next.events = linked.events; try replace(next) }
            catch { messages.append(error.localizedDescription) }
        }
        let now = Date(), snapshot = data
        let plan = snapshot.plan(after: now)
        switch system.manager.authorizationState {
        case .authorized:
            permission = "허용됨"
            do {
                let live = try system.live()
                var work = plan
                if let pending = test, pending.date > now { work.insert(pending, at: 0) }
                else if let old = queue.ledger[AlarmItem.testID], old.date > now, live[old.id] != nil { work.insert(old, at: 0) }
                let result = try await queue.reconcile(work, backend: system, legacy: legacyIDs, now: now) { item in
                    switch item.kind {
                    case .test: return true
                    case .wake:
                        let info = Roster(snapshot).info(item.date)
                        return snapshot.prefs.wakeEnabled && info.verified && info.shift == .day
                    case .personal: return snapshot.events.contains { $0.id == item.id && $0.mode == .alarm && $0.fire == item.date }
                    }
                }
                if let t = test, result.scheduled.contains(t) || t.date <= Date() { test = nil }
                alarms = result.scheduled; firstMissing = result.firstMissing
                if let error = result.issue { messages.append(error) }
            } catch { alarms = []; firstMissing = plan.first; messages.append("시스템 예약 조회 또는 변경 실패 · \(error.localizedDescription)") }
        case .denied: permission = "거부됨"; alarms = []; firstMissing = plan.first
        case .notDetermined: permission = "요청 전"; alarms = []; firstMissing = plan.first
        @unknown default: permission = "상태 확인 필요"; alarms = []; firstMissing = plan.first
        }
        if permission != "허용됨" && !plan.isEmpty { messages.append("시스템 알람 권한을 허용해 주세요.") }
        do { if let msg = try await LocalAlerts.reconcile(snapshot.events, now: now) { messages.append(msg) } }
        catch { messages.append("일반 알림 예약 실패 · \(error.localizedDescription)") }
        issues = messages.joined(separator: "\n")
    }
    func observe() async {
        refresh()
        for await _ in system.manager.alarmUpdates {
            guard !Task.isCancelled else { break }
            if !working { refresh() }
        }
    }
    func prepareBackground() async {
        guard data.prefs.wakeEnabled || data.events.contains(where: { $0.mode != .none }) else { return }
        let scheduler = BGTaskScheduler.shared
        let pending = await scheduler.pendingTaskRequests()
        guard !pending.contains(where: { $0.identifier == Self.refreshID }) else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date().addingTimeInterval(12 * 3600)
        try? scheduler.submit(request)
    }
    func saveEvent(_ event: PersonalEvent) async -> Bool {
        var pending: [String] = []
        if event.calendarLink { do { try await links.authorize() } catch { pending.append(error.localizedDescription) } }
        do {
            if event.mode == .notification { try await LocalAlerts.authorize() }
            if event.mode == .alarm { try await authorizeAlarm() }
        } catch { pending.append(error.localizedDescription) }
        let ok = edit {
            if let i = $0.events.firstIndex(where: { $0.id == event.id }) { $0.events[i] = event }
            else { $0.events.append(event) }
        }
        if ok && !pending.isEmpty { notice = "일정을 저장했습니다. 연결·알림 대기\n" + pending.joined(separator: "\n") }
        return ok
    }
    func importSound(_ source: URL) throws {
        let name = try SoundFiles.importFile(source)
        var next = data; next.prefs.customSound = name; next.prefs.soundLabel = source.lastPathComponent; next.prefs.playCustom = true
        do { try replace(next) } catch { try? FileManager.default.removeItem(at: SoundFiles.url(name)); throw error }
        refresh()
    }
    func exportBackup() throws -> BackupDocument {
        if let loadFailure { throw AppIssue(loadFailure) }
        let audio = try data.prefs.customSound.map { try Data(contentsOf: SoundFiles.url($0)) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try BackupDocument(encoder.encode(Backup(data: data, sound: audio)))
    }
    func inspectBackup(_ url: URL) throws -> Backup {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 32_000_000 else { throw AppIssue("32 MB 이하의 ShiftMate 백업을 선택해 주세요.") }
        return try Backup.read(Data(contentsOf: url), seeds: seeds)
    }
    func restore(_ backup: Backup) throws {
        var next = backup.data
        if let audio = backup.sound, let name = next.prefs.customSound { next.prefs.customSound = try SoundFiles.restore(audio, name: name) }
        try replace(next, recovering: true)
        refresh()
    }
}
