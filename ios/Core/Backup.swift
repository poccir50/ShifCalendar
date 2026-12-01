import Foundation

struct Backup: Codable {
    let format: String
    var data: WorkState
    var sound: Data?
    init(data: WorkState, sound: Data?) { format = "ShiftMate-2027-v1"; self.data = data; self.sound = sound }
    static func read(_ bytes: Data, seeds: [String: YearSheet]) throws -> Backup {
        let decoder = JSONDecoder()
        if let obj = try? decoder.decode(Backup.self, from: bytes) {
            guard obj.format == "ShiftMate-2027-v1" else { throw AppIssue("지원하지 않는 백업 버전입니다.") }
            try obj.data.validate()
            guard (obj.data.prefs.customSound != nil) == (obj.sound != nil) else { throw AppIssue("백업 음원 데이터가 누락되었습니다.") }
            return obj
        }
        let legacy = try decoder.decode(WebBackup.self, from: bytes)
        let migrated = try legacy.migrate(seeds)
        try migrated.validate()
        return Backup(data: migrated, sound: nil)
    }
}

private struct WebBackup: Decodable {
    struct Settings: Decodable { let team, ds, de, ns, ne, wake, base, baseShift: String }
    struct Holiday: Decodable { let start, end, name: String }
    struct Event: Decodable { let title: String; let id, time, rem, memo: String? }
    let S: Settings
    let H: [String: [Holiday]]
    let E: [String: [Event]]
    func migrate(_ seeds: [String: YearSheet]) throws -> WorkState {
        guard let team = Team(rawValue: S.team), let shift = Shift(rawValue: S.baseShift), shift != .off else {
            throw AppIssue("기존 백업의 근무조와 기준 근무를 확인해 주세요. A조와 B조를 지원합니다.")
        }
        var result = WorkState(years: seeds)
        result.prefs.team = team
        result.prefs.baseForA = team == .a ? shift : shift.opposite
        result.prefs.base = S.base
        result.prefs.ds = S.ds; result.prefs.de = S.de
        result.prefs.ns = S.ns; result.prefs.ne = S.ne; result.prefs.wake = S.wake
        for (year, holidays) in H {
            var sheet = result.years[year] ?? YearSheet(through: nil, rules: [])
            // The earlier web calendar is the source for the legacy 2026 records.
            // Preserve its user's edits there and preserve photo-confirmed December entries.
            if year == "2026" { sheet.rules.removeAll { $0.effect == .closed && $0.start < "2026-12-01" } }
            for h in holidays {
                guard h.start.hasPrefix(year + "-"), h.end.hasPrefix(year + "-"),
                      let start = WorkTime.date(h.start), let end = WorkTime.date(h.end), start <= end else {
                    throw AppIssue("기존 백업에 잘못된 휴무 기간이 있습니다.")
                }
                // Split imported ranges around overlapping published exceptions.
                let published = (seeds[year]?.rules ?? []).filter { year != "2026" || $0.start >= "2026-12-01" }
                var d = start, first: String?, last = ""
                while d <= end {
                    let key = WorkTime.key(d)
                    if published.contains(where: { $0.start <= key && key <= $0.end }) {
                        if let first { sheet.rules.append(Rule(start: first, end: last, name: h.name, effect: .closed)) }
                        first = nil
                    } else { if first == nil { first = key }; last = key }
                    d = WorkTime.add(1, to: d)
                }
                if let first { sheet.rules.append(Rule(start: first, end: last, name: h.name, effect: .closed)) }
            }
            result.years[year] = sheet
        }
        for (day, events) in E {
            for e in events {
                let time = (e.time ?? "").isEmpty ? nil : e.time
                let lead = Int(e.rem ?? "")
                result.events.append(PersonalEvent(title: e.title, day: day, time: time, memo: e.memo ?? "",
                    mode: time != nil && lead != nil ? .notification : .none, lead: lead ?? 0))
            }
        }
        return result
    }
}
