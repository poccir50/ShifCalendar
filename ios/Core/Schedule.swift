import Foundation

enum WorkTime {
    static let zone = TimeZone(identifier: "Asia/Seoul")!
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        c.locale = Locale(identifier: "ko_KR")
        c.firstWeekday = 1
        return c
    }()
    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()
    static func key(_ d: Date) -> String { keyFormatter.string(from: d) }
    static func date(_ key: String) -> Date? {
        guard key.utf8.count == 10, let d = keyFormatter.date(from: key), self.key(d) == key else { return nil }
        return d
    }
    static func add(_ n: Int, to date: Date) -> Date { calendar.date(byAdding: .day, value: n, to: date)! }
    static func monday(_ d: Date) -> Date {
        add(-((calendar.component(.weekday, from: d) + 5) % 7), to: calendar.startOfDay(for: d))
    }
    static func minutes(_ text: String) -> Int? {
        let pieces = text.split(separator: ":")
        guard text.utf8.count == 5, pieces.count == 2, pieces.allSatisfy({ $0.count == 2 }),
              let h = Int(pieces[0]), let m = Int(pieces[1]), (0..<24).contains(h), (0..<60).contains(m),
              String(format: "%02d:%02d", h, m) == text else { return nil }
        return h * 60 + m
    }
    static func at(_ day: Date, _ time: String) -> Date? {
        guard let m = minutes(time) else { return nil }
        return calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day)
    }
    static func clock(_ d: Date) -> String {
        String(format: "%02d:%02d", calendar.component(.hour, from: d), calendar.component(.minute, from: d))
    }
    static func label(_ d: Date, _ pattern: String = "M월 d일 (E) HH:mm") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.calendar = calendar
        f.timeZone = zone
        f.dateFormat = pattern
        return f.string(from: d)
    }
}

enum Shift: String, Codable, CaseIterable, Identifiable {
    case day = "주간", night = "야간", off = "휴무"
    var id: Self { self }
    var opposite: Self { self == .day ? .night : .day }
}
enum Team: String, Codable, CaseIterable { case a = "A조", b = "B조" }
enum Effect: String, Codable, CaseIterable {
    case closed, secondOff, secondShort, working, officeOff, note
    var label: String {
        switch self {
        case .closed: return "모두 휴무"
        case .secondOff: return "2직만 휴무"
        case .secondShort: return "2직 후반 4시간 유급휴무"
        case .working: return "정상조업"
        case .officeOff: return "일반직·영업직만 휴무"
        case .note: return "안내만 표시"
        }
    }
}
struct Rule: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var start: String
    var end: String
    var name: String
    var effect: Effect
}
struct YearSheet: Codable, Equatable {
    var through: String? // January 1 through this day has been reviewed.
    var rules: [Rule]
}
struct Preferences: Codable, Equatable {
    var team: Team = .a
    var base = "2026-08-10"
    var baseForA: Shift = .day
    var ds = "06:45", de = "15:30", ns = "15:35", ne = "00:20", wake = "04:50"
    var includeOfficeDays = false
    var wakeEnabled = false
    var snooze = 5
    var customSound: String?
    var soundLabel: String?
    var playCustom = false
}
enum ReminderMode: String, CaseIterable, Codable { case none = "없음", notification = "일반 알림", alarm = "시스템 알람" }
struct PersonalEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var day: String
    var time: String?
    var memo = ""
    var mode: ReminderMode = .none
    var lead = 0
    var calendarLink = false
    var start: Date? { WorkTime.date(day).flatMap { WorkTime.at($0, time ?? "00:00") } }
    var fire: Date? {
        guard time != nil, mode != .none else { return nil }
        return start?.addingTimeInterval(-Double(lead) * 60)
    }
}
struct WorkState: Codable, Equatable {
    var version = 1
    var prefs = Preferences()
    var years: [String: YearSheet]
    var overrides: [String: Shift] = [:]
    var events: [PersonalEvent] = []
}
struct AppIssue: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}
struct DayInfo {
    var shift: Shift
    var rules: [Rule]
    var companyOff: Bool
    var verified: Bool
    var changed: Bool
}
struct Roster {
    let state: WorkState
    private let anchor: Date
    init(_ state: WorkState) {
        self.state = state
        anchor = WorkTime.monday(WorkTime.date(state.prefs.base)!)
    }
    func info(_ d: Date) -> DayInfo {
        let key = WorkTime.key(d), prefs = state.prefs
        let sheet = state.years[String(key.prefix(4))]
        let rules = sheet?.rules.filter { $0.start <= key && key <= $0.end } ?? []
        let delta = WorkTime.calendar.dateComponents([.day], from: anchor, to: WorkTime.monday(d)).day!
        let aShift = (delta / 7).isMultiple(of: 2) ? prefs.baseForA : prefs.baseForA.opposite
        let rotation = prefs.team == .a ? aShift : aShift.opposite
        let effects = Set(rules.map(\.effect))
        let weekday = WorkTime.calendar.component(.weekday, from: d)
        let weekendOff = (weekday == 1 || weekday == 7) && !effects.contains(.working)
        let closed = effects.contains(.closed) || (effects.contains(.secondOff) && rotation == .night)
            || (effects.contains(.officeOff) && prefs.includeOfficeDays)
        let edit = state.overrides[key]
        let shift = edit ?? ((closed || weekendOff) ? .off : rotation)
        let verified = (sheet?.through.map { key <= $0 } ?? false) || edit != nil
        return DayInfo(shift: shift, rules: rules, companyOff: closed && shift == .off, verified: verified, changed: edit != nil)
    }
    func hours(_ shift: Shift) -> String {
        let p = state.prefs
        guard shift != .off else { return "출근 없음" }
        let start = shift == .day ? p.ds : p.ns
        let end = shift == .day ? p.de : p.ne
        return "\(start) ~ \(end <= start ? "다음 날 " : "")\(end)"
    }
    func nextWork(after now: Date) -> (Date, DayInfo)? {
        for offset in 0...370 {
            let d = WorkTime.add(offset, to: now)
            let item = info(d)
            if item.shift != .off, let start = WorkTime.at(d, item.shift == .day ? state.prefs.ds : state.prefs.ns), start > now {
                return (start, item)
            }
        }
        return nil
    }
}
enum AlarmKind: String, Codable { case wake, personal, test }
struct AlarmItem: Codable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let title: String
    let kind: AlarmKind
    let sound: String?
    let snooze: Int
    static let testID = UUID(uuidString: "F8BA7E57-5100-4A00-8000-000000000000")!
    static func wakeID(_ key: String) -> UUID {
        UUID(uuidString: "F8BA7E57-5100-4A00-8001-0000" + key.replacingOccurrences(of: "-", with: ""))!
    }
}
extension WorkState {
    func makeItem(id: UUID, date: Date, title: String, kind: AlarmKind) -> AlarmItem {
        AlarmItem(id: id, date: date, title: title, kind: kind, sound: prefs.playCustom ? prefs.customSound : nil, snooze: prefs.snooze)
    }
    func plan(after now: Date, days: Int = 150) -> [AlarmItem] {
        let roster = Roster(self)
        var entries = events.compactMap { e -> AlarmItem? in
            guard e.mode == .alarm, let fire = e.fire, fire > now else { return nil }
            return makeItem(id: e.id, date: fire, title: e.title, kind: .personal)
        }
        if prefs.wakeEnabled {
            for offset in 0...days {
                let d = WorkTime.add(offset, to: now), info = roster.info(d)
                guard info.verified, info.shift == .day, let fire = WorkTime.at(d, prefs.wake), fire > now else { continue }
                entries.append(makeItem(id: AlarmItem.wakeID(WorkTime.key(d)), date: fire, title: "\(prefs.team.rawValue) 주간근무 · 기상", kind: .wake))
            }
        }
        return entries.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
    }
    func validate() throws {
        let p = prefs
        guard version == 1, WorkTime.date(p.base) != nil, p.baseForA != .off, [0, 5, 9, 10].contains(p.snooze),
              [p.ds, p.de, p.ns, p.ne, p.wake].allSatisfy({ WorkTime.minutes($0) != nil }),
              p.ds != p.de, p.ns != p.ne else { throw AppIssue("근무 설정 또는 백업 버전을 확인해 주세요.") }
        if let name = p.customSound, !Self.validSoundName(name) { throw AppIssue("음원 파일 이름이 올바르지 않습니다.") }
        guard !p.playCustom || p.customSound != nil else { throw AppIssue("선택된 음원이 없습니다.") }
        for (year, sheet) in years {
            guard year.count == 4, WorkTime.date(year + "-01-01") != nil,
                  sheet.through.map({ $0.hasPrefix(year + "-") && WorkTime.date($0) != nil }) ?? true,
                  Set(sheet.rules.map(\.id)).count == sheet.rules.count else { throw AppIssue("연도별 달력 정보를 확인해 주세요.") }
            for r in sheet.rules {
                guard r.start.hasPrefix(year + "-"), r.end.hasPrefix(year + "-"),
                      WorkTime.date(r.start) != nil, WorkTime.date(r.end) != nil, r.start <= r.end,
                      !r.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AppIssue("회사 달력의 기간 또는 이름을 확인해 주세요.") }
            }
        }
        guard overrides.keys.allSatisfy({ WorkTime.date($0) != nil }),
              Set(events.map(\.id)).count == events.count else { throw AppIssue("중복된 일정 또는 잘못된 날짜입니다.") }
        for e in events {
            guard !e.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, WorkTime.date(e.day) != nil,
                  e.time.map({ WorkTime.minutes($0) != nil }) ?? true, e.time != nil || e.mode == .none,
                  (0...10080).contains(e.lead), e.id != AlarmItem.testID,
                  !e.id.uuidString.hasPrefix("F8BA7E57-5100-4A00-8001-") else { throw AppIssue("개인 일정의 이름·날짜·알림 시간을 확인해 주세요.") }
        }
    }
    static func validSoundName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && name == (name as NSString).lastPathComponent
            && !name.contains("\\") && ["caf", "wav", "aif", "aiff"].contains((name as NSString).pathExtension.lowercased())
    }
}
