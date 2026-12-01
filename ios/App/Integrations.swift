import AVFoundation
import EventKit
import Foundation
import UserNotifications

enum SoundFiles {
    static var folder: URL { FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds", isDirectory: true) }
    static func url(_ name: String) throws -> URL {
        guard WorkState.validSoundName(name) else { throw AppIssue("지원하지 않는 알람음 파일입니다.") }
        return folder.appendingPathComponent(name)
    }
    static func importFile(_ source: URL) throws -> String {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let audio = try AVAudioFile(forReading: source)
        let format = audio.processingFormat
        guard (1...2).contains(format.channelCount), (8000...96000).contains(format.sampleRate), audio.length > 0 else {
            throw AppIssue("8~96 kHz 모노 또는 스테레오 음원을 선택해 주세요.")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "shiftmate-\(UUID().uuidString).caf"
        let target = try url(name)
        let limit = AVAudioFrameCount(min(audio.length, AVAudioFramePosition(format.sampleRate * 29)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: limit) else { throw AppIssue("음원을 열 수 없습니다.") }
        do {
            try audio.read(into: buffer, frameCount: limit)
            guard buffer.frameLength > 0 else { throw AppIssue("비어 있는 음원입니다.") }
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: Int(format.channelCount), AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
            let output = try AVAudioFile(forWriting: target, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            try output.write(from: buffer)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        return name
    }
    static func restore(_ data: Data, name: String) throws -> String {
        guard data.count <= 16_000_000, WorkState.validSoundName(name) else { throw AppIssue("백업 음원 크기 또는 형식을 확인해 주세요.") }
        let ext = (name as NSString).pathExtension
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        defer { try? FileManager.default.removeItem(at: temp) }
        try data.write(to: temp, options: .atomic)
        return try importFile(temp)
    }
}

@MainActor final class CalendarLinks {
    let store = EKEventStore()
    private struct Link: Codable {
        let externalID: String
        let last: PersonalEvent
    }
    private let key = "shiftmate.2027.calendarLinks"
    private var links: [UUID: Link] {
        didSet { if let b = try? JSONEncoder().encode(links) { UserDefaults.standard.set(b, forKey: key) } }
    }
    init() { links = UserDefaults.standard.data(forKey: "shiftmate.2027.calendarLinks").flatMap { try? JSONDecoder().decode([UUID:Link].self, from: $0) } ?? [:] }
    func authorize() async throws {
        guard try await store.requestFullAccessToEvents() else { throw AppIssue("설정에서 캘린더 전체 접근을 허용해 주세요.") }
    }
    private func marker(_ id: UUID) -> URL { URL(string: "shiftmate://event/" + id.uuidString)! }
    private func find(_ e: PersonalEvent, link: Link?) -> EKEvent? {
        if let id = link?.externalID, let event = store.event(withIdentifier: id), event.url == marker(e.id) { return event }
        for date in Set([e.start, link?.last.start].compactMap { $0 }) {
            let query = store.predicateForEvents(withStart: WorkTime.add(-2, to: date), end: WorkTime.add(2, to: date), calendars: nil)
            if let found = store.events(matching: query).first(where: { $0.url == marker(e.id) }) { return found }
        }
        return nil
    }
    func reconcile(_ input: [PersonalEvent]) -> (events: [PersonalEvent], message: String?) {
        var events = input, issue: String?
        let wanted = Set(events.filter(\.calendarLink).map(\.id))
        guard !wanted.isEmpty || !links.isEmpty else { return (events, nil) }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            return (events, "캘린더 연결 대기 · 설정에서 캘린더 전체 접근을 허용해 주세요.")
        }
        for (id, link) in links where !wanted.contains(id) {
            do {
                if let external = find(link.last, link: link) { try store.remove(external, span: .thisEvent) }
                links.removeValue(forKey: id)
            } catch { issue = error.localizedDescription }
        }
        for i in events.indices where events[i].calendarLink {
            var e = events[i]
            let link = links[e.id], existing = find(e, link: links[e.id])
            if existing == nil && link != nil {
                // A previously linked event was removed in Apple Calendar.
                events[i].calendarLink = false; links.removeValue(forKey: e.id)
                issue = "기본 캘린더에서 삭제된 일정의 연결을 해제했습니다. 앱의 일정은 보관했습니다."
                continue
            }
            if let existing, let link, sameFields(e, link.last) {
                e.title = existing.title ?? e.title; e.memo = existing.notes ?? ""
                if let start = existing.startDate {
                    e.day = WorkTime.key(start); e.time = existing.isAllDay ? nil : WorkTime.clock(start)
                    if existing.isAllDay { e.mode = .none }
                }
                events[i] = e
                if link.last != e || link.externalID != existing.eventIdentifier {
                    links[e.id] = Link(externalID: existing.eventIdentifier, last: e)
                }
                continue
            }
            do {
                let external = existing ?? EKEvent(eventStore: store)
                if existing == nil {
                    guard let target = store.defaultCalendarForNewEvents else { throw AppIssue("기본 캘린더에 쓸 수 있는 캘린더가 없습니다.") }
                    external.calendar = target
                }
                guard external.calendar.allowsContentModifications, let start = e.start else { throw AppIssue("연결된 캘린더에 변경 권한이 없습니다.") }
                external.title = e.title; external.notes = e.memo; external.url = marker(e.id)
                external.isAllDay = e.time == nil; external.timeZone = WorkTime.zone
                external.startDate = start
                external.endDate = e.time == nil ? WorkTime.add(1, to: start) : start.addingTimeInterval(3600)
                try store.save(external, span: .thisEvent)
                links[e.id] = Link(externalID: external.eventIdentifier, last: e)
            } catch { issue = "캘린더 동기화 대기 · \(error.localizedDescription)" }
        }
        return (events, issue)
    }
    private func sameFields(_ a: PersonalEvent, _ b: PersonalEvent) -> Bool {
        a.title == b.title && a.day == b.day && a.time == b.time && a.memo == b.memo
    }
}

enum LocalAlerts {
    static let center = UNUserNotificationCenter.current()
    static let prefix = "shiftmate.event."
    static func authorize() async throws {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { throw AppIssue("설정에서 일반 알림을 허용해 주세요.") }
    }
    static func reconcile(_ events: [PersonalEvent], now: Date) async throws -> String? {
        let entries = events.filter { $0.mode == .notification && ($0.fire ?? .distantPast) > now }.sorted { $0.fire! < $1.fire! }
        let selected = entries.prefix(60)
        let keep = Set(selected.map { prefix + $0.id.uuidString })
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        let stale = pending.map(\.identifier).filter { !keep.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        guard !selected.isEmpty else { return nil }
        let permission = await center.notificationSettings().authorizationStatus
        guard permission == .authorized || permission == .provisional || permission == .ephemeral else {
            return "개인 일정 일반 알림 대기 · 알림 권한을 확인해 주세요."
        }
        for e in selected {
            let id = prefix + e.id.uuidString
            let signature = "\(e.fire!.timeIntervalSince1970)|\(e.title.utf8.count):\(e.title)\(e.memo)"
            if pending.contains(where: { $0.identifier == id && $0.content.userInfo["sig"] as? String == signature }) { continue }
            let content = UNMutableNotificationContent()
            content.title = e.title; content.body = e.memo; content.sound = .default; content.userInfo = ["sig": signature]
            var c = WorkTime.calendar.dateComponents([.year,.month,.day,.hour,.minute,.second], from: e.fire!)
            c.timeZone = WorkTime.zone
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: false)))
        }
        return entries.count > selected.count ? "일반 알림은 가까운 60개를 우선 예약합니다. 앱을 열면 다음 일정을 보충합니다." : nil
    }
}
