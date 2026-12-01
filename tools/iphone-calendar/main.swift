import Foundation

// Run from the repository root. See iphone/README.md for the export command.
func calendarText(_ value: String) -> String {
    value.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: ";", with: "\\;")
        .replacingOccurrences(of: ",", with: "\\,")
}

// RFC 5545 counts UTF-8 octets, including the space on a continuation line.
func fold(_ line: String) -> String {
    var result = ""
    var count = 0
    for scalar in line.unicodeScalars {
        let length = scalar.utf8.count
        if count + length > 75 {
            result += "\r\n "
            count = 1
        }
        result.unicodeScalars.append(scalar)
        count += length
    }
    return result
}

func exportCalendar() throws {
    let args = CommandLine.arguments
    guard args.count == 4, let start = WorkTime.date(args[1]),
          let end = WorkTime.date(args[2]), start <= end else {
        throw AppIssue("Usage: export-calendar YYYY-MM-DD YYYY-MM-DD output.ics")
    }

    let data = try Data(contentsOf: URL(fileURLWithPath: "ios/Core/calendar.json"))
    let years = try JSONDecoder().decode([String: YearSheet].self, from: data)
    let state = WorkState(years: years)
    try state.validate()
    let roster = Roster(state)
    let stamp = DateFormatter()
    stamp.locale = Locale(identifier: "en_US_POSIX")
    stamp.timeZone = TimeZone(secondsFromGMT: 0)
    stamp.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    let published = stamp.string(from: Date())
    var lines = [
        "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//ShiftMate//A Team Roster//KO",
        "CALSCALE:GREGORIAN", "X-WR-CALNAME:ShiftMate A조", "X-WR-TIMEZONE:Asia/Seoul",
    ]
    var day = start
    while day <= end {
        let info = roster.info(day)
        guard info.verified else { throw AppIssue("회사 달력 미확인: " + WorkTime.key(day)) }
        let tomorrow = WorkTime.add(1, to: day)
        let key = WorkTime.key(day).replacingOccurrences(of: "-", with: "")
        let nextKey = WorkTime.key(tomorrow).replacingOccurrences(of: "-", with: "")
        var notes = [roster.hours(info.shift)]
        if info.shift == .day { notes.append("기상 " + state.prefs.wake) }
        notes.append(contentsOf: info.rules.map(\.name))
        lines += [
            "BEGIN:VEVENT", "UID:shiftmate-a-\(key)@poccir50.github.io",
            "DTSTAMP:\(published)", "DTSTART;VALUE=DATE:\(key)", "DTEND;VALUE=DATE:\(nextKey)",
            "SUMMARY:A조 " + info.shift.rawValue,
            "DESCRIPTION:" + calendarText(notes.joined(separator: "\n")),
            "TRANSP:TRANSPARENT", "END:VEVENT",
        ]
        day = tomorrow
    }
    lines.append("END:VCALENDAR")
    let contents = lines.map(fold).joined(separator: "\r\n") + "\r\n"
    try Data(contents.utf8).write(to: URL(fileURLWithPath: args[3]), options: .atomic)
}

do {
    try exportCalendar()
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
