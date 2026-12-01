import Foundation

enum Failed: Error { case assertion(String) }
var assertions = 0
func expect(_ ok: Bool, _ label: String) throws {
    guard ok else { throw Failed.assertion(label) }
    assertions += 1
}
let seed = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let years = try JSONDecoder().decode([String:YearSheet].self, from: seed)
var state = WorkState(years: years)
try state.validate()
state.prefs.wakeEnabled = true
func day(_ key: String) -> Date { WorkTime.date(key)! }
func shift(_ key: String, _ state: WorkState) -> Shift { Roster(state).info(day(key)).shift }
let roster = Roster(state)
try expect(shift("2026-08-10", state) == .day && shift("2026-07-27", state) == .day, "anchor parity before and after")
try expect(WorkTime.date("2027-02-29") == nil && WorkTime.minutes("09:60") == nil, "invalid date/time")
try expect(WorkTime.key(Date(timeIntervalSince1970: 1798729200)) == "2027-01-01", "Seoul midnight UTC boundary")
try expect(roster.hours(.night) == "15:35 ~ 다음 날 00:20", "overnight end")
let cases: [(String,Shift)] = [
    ("01-01",.off),("01-04",.night),("01-11",.day),("02-05",.off),("02-06",.off),("02-09",.off),
    ("02-10",.off),("02-11",.day),("03-01",.off),("04-05",.day),("05-03",.off),("05-05",.off),
    ("05-13",.off),("05-25",.night),("06-07",.night),("07-19",.off),("08-02",.off),("08-06",.off),
    ("08-16",.off),("09-13",.off),("09-14",.off),("09-17",.off),("10-04",.off),("10-11",.off),
    ("10-25",.off),("12-27",.off),("12-31",.day)]
for (key, expected) in cases { try expect(shift("2027-"+key,state) == expected, key) }
var counts: [Shift:Int] = [:]; var months = Array(repeating:0,count:12)
for n in 0..<365 {
    let d = WorkTime.add(n, to:day("2027-01-01")), info = roster.info(d)
    counts[info.shift,default:0] += 1
    if info.shift == .day { months[WorkTime.calendar.component(.month,from:d)-1] += 1 }
    try expect(info.verified, "2027 full calendar \(n)")
}
try expect(counts == [.day:123,.night:113,.off:129], "365 days by shift")
try expect(months == [10,7,10,10,9,12,12,10,10,9,12,12], "12 independent monthly totals")
let planned = state.plan(after:day("2027-01-01"), days:364)
try expect(planned.count == 123 && Set(planned.map(\.id)).count == 123, "annual unique alarms")
try expect(planned.allSatisfy { WorkTime.clock($0.date) == "04:50" && roster.info($0.date).shift == .day }, "wake time and exclusions")
try expect(WorkTime.key(planned.first!.date) == "2027-01-11" && WorkTime.key(planned.last!.date) == "2027-12-31", "first and last")
try expect(state.plan(after:planned[0].date,days:1).allSatisfy { $0.date > planned[0].date }, "past alarm excluded")
var b = state; b.prefs.team = .b
for k in ["02-05","09-13"] { try expect(shift("2027-"+k,b) == .day, "second shift is not B team") }
try expect(shift("2027-12-31",b) == .night, "partial paid leave is working")
b.prefs.includeOfficeDays = true
try expect(shift("2027-05-25",b) == .off, "office-only option")
b.overrides["2027-05-25"] = .day
try expect(shift("2027-05-25",b) == .day, "explicit date override")
try expect(!roster.info(day("2028-01-03")).verified && roster.info(day("2028-01-02")).verified, "partial next year")
try expect(state.plan(after:day("2028-01-01"),days:365).isEmpty, "no unreviewed wake alarms")
b.overrides["2028-01-08"] = .day
try expect(b.plan(after:day("2028-01-01"),days:10).count == 1, "manual confirmation for a Saturday")
b.years["2028"]?.rules.append(Rule(start:"2028-01-09",end:"2028-01-09",name:"특근",effect:.working))
try expect(shift("2028-01-09",b) != .off, "normal work on weekend")
let person = PersonalEvent(title:"약속",day:"2027-01-11",time:"00:10",memo:"준비물",mode:.alarm,lead:30)
try expect(WorkTime.key(person.fire!) == "2027-01-10" && WorkTime.clock(person.fire!) == "23:40", "event reminder crosses date")
b.prefs.wakeEnabled = false; b.events = [person]
try expect(b.plan(after:day("2027-01-01")).map(\.id) == [person.id], "personal alarm independent of wake toggle")
let encoded = try JSONEncoder().encode(Backup(data:b,sound:nil))
try expect(try Backup.read(encoded,seeds:years).data == b,"native backup round trip")
let web = #"""
{"S":{"team":"B조","ds":"06:45","de":"15:30","ns":"15:35","ne":"00:20","wake":"05:10","base":"2026-08-10","baseShift":"야간"},"H":{"2027":[{"start":"2027-04-05","end":"2027-04-06","name":"예외"}]},"E":{"2027-01-11":[{"id":"23","title":"시간 없는 일정","time":"","rem":"none","memo":"메모"},{"id":"24","title":"회의","time":"12:00","rem":"30","memo":""}]}}
"""#
let migrated = try Backup.read(Data(web.utf8),seeds:years).data
try expect(migrated.prefs.baseForA == .day && migrated.prefs.wake == "05:10", "web team settings")
try expect(migrated.events.count == 2 && migrated.events[0].time == nil && migrated.events[1].mode == .notification, "web events")
try expect(shift("2027-04-05",migrated) == .night && shift("2027-04-06",migrated) == .off, "official exception protected in import")
var invalid = state; invalid.prefs.customSound = "../invalid.caf"
do { try invalid.validate(); throw Failed.assertion("sound path validation") } catch is AppIssue { assertions += 1 }
try expect(state == (try JSONDecoder().decode(WorkState.self,from:JSONEncoder().encode(state))),"durable state")

@MainActor final class FakeBackend: AlarmBackend {
    var items: [UUID:Bool] = [:]
    var adds = 0, cancels = 0, limit = 2
    var failRemoval: UUID?, failInstall: UUID?
    var rejectTitle: String?
    func live() throws -> [UUID:Bool] { items }
    func remove(_ id: UUID) throws {
        if failRemoval == id { throw AppIssue("cancel failed") }
        cancels += 1; items.removeValue(forKey:id)
    }
    func install(_ item: AlarmItem) async throws {
        if failInstall == item.id || item.title == rejectTitle { throw AppIssue("install failed") }
        guard items.count < limit else { throw QueueError.full }
        items[item.id] = false; adds += 1
    }
}
@MainActor func queueTests(_ list: [AlarmItem]) async throws {
    let fake = FakeBackend()
    var saved: [UUID:AlarmItem] = [:]
    let queue = AlarmQueue(ledger:[:]) { saved = $0 }
    func sync(_ items: [AlarmItem], preserve: Bool = true) async throws -> QueueResult {
        try await queue.reconcile(items,backend:fake,legacy:[],keepActive:{ _ in preserve })
    }
    let a = list[0], b = list[1], c = list[2]
    let first = try await sync([b,c])
    try expect(first.scheduled.count == 2, "initial install")
    _ = try await sync([b,c])
    try expect(fake.adds == 2 && fake.cancels == 0, "idempotent sync")
    let near = try await sync([a,b,c])
    try expect(near.scheduled.map(\.id) == [a.id,b.id] && near.firstMissing?.id == c.id, "limit prioritizes nearest")
    let due = try await queue.reconcile([b,c],backend:fake,legacy:[],now:a.date.addingTimeInterval(1),keepActive:{ _ in true })
    try expect(due.scheduled.contains(a), "foreground refresh at the firing boundary preserves the due alarm")
    fake.items[a.id] = true
    _ = try await sync([b,c])
    try expect(fake.items[a.id] == true,"snooze preserved")
    _ = try await sync([b,c],preserve:false)
    try expect(fake.items[a.id] == nil && fake.items[c.id] != nil,"explicit disable cancels active")
    fake.failRemoval = b.id
    let failed = try await sync([c])
    try expect(failed.issue != nil && saved[b.id] != nil, "failed cancellation tracked")
    fake.failRemoval = nil; fake.failInstall = a.id
    let retry = try await sync([a,c])
    try expect(retry.issue != nil && retry.firstMissing?.id == a.id && fake.items[c.id] != nil, "partial failure preserves unrelated alarm")
    fake.failInstall = nil
    let afterRestart = AlarmQueue(ledger:saved) { saved = $0 }
    let result = try await afterRestart.reconcile([a,c],backend:fake,legacy:[],keepActive:{ _ in true })
    try expect(result.firstMissing == nil && result.scheduled.count == 2, "restart and retry")
    let changed = AlarmItem(id:a.id,date:a.date,title:"changed",kind:a.kind,sound:"new.caf",snooze:10)
    fake.rejectTitle = "changed"
    let rollback = try await afterRestart.reconcile([changed,c],backend:fake,legacy:[],keepActive:{ _ in true })
    try expect(rollback.scheduled.contains(a) && rollback.firstMissing == changed && rollback.issue != nil, "failed edit restores prior valid firing time")
}
try await queueTests(planned)
print("PASS \(assertions) assertions · A조 2027: 주간 123, 야간 113, 휴무 129 · calendar, backup and alarm queue")
