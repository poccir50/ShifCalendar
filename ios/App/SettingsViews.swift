import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: ShiftStore
    @State private var exporting = false
    @State private var importing = false
    @State private var audio = false
    @State private var document: BackupDocument?
    @State private var backup: Backup?
    @State private var confirmRestore = false
    var body: some View {
        List {
            Section("근무") {
                NavigationLink("근무조·교대 기준·시간") { PreferenceEditor(original: store.data.prefs) }
                NavigationLink("연도별 회사 달력") { YearsView() }
            }
            Section("시스템 알람") {
                Picker("알람음", selection: Binding(get: { store.data.prefs.playCustom }, set: { val in store.edit { $0.prefs.playCustom = val } })) {
                    Text("시스템 기본음").tag(false)
                    if store.data.prefs.customSound != nil { Text(store.data.prefs.soundLabel ?? "가져온 음원").tag(true) }
                }
                Button("파일에서 알람음 가져오기") { audio = true; importing = true }
                Text("아이폰이 읽을 수 있는 음원의 처음 29초를 알람음으로 저장합니다. 가져온 뒤 알람 탭에서 15초 테스트로 들어보세요.").font(.footnote).foregroundStyle(.secondary)
                Picker("다시 알림 간격",selection:Binding(get:{store.data.prefs.snooze},set:{ n in store.edit { $0.prefs.snooze = n } })) {
                    ForEach([0,5,9,10],id:\.self) { Text($0 == 0 ? "사용 안 함" : "\($0)분").tag($0) }
                }
            }
            Section("데이터") {
                Button("백업 내보내기") { do { document = try store.exportBackup(); exporting = true } catch { store.notice = error.localizedDescription } }
                Button("백업 복원 · 기존 웹앱에서 이전") { audio = false; importing = true }
                Text("근무표, 개인 일정, 설정 및 선택한 음원을 JSON 파일에 보관합니다. 백업 파일에는 일정 메모도 포함됩니다.").font(.footnote).foregroundStyle(.secondary)
            }
            if let failure = store.loadFailure { Text(failure).foregroundStyle(.red) }
            if !store.issues.isEmpty { Text(store.issues).font(.footnote).foregroundStyle(.orange) }
        }.navigationTitle("설정")
        .fileImporter(isPresented:$importing,allowedContentTypes:audio ? [.audio] : [.json]) { result in
            do {
                let url = try result.get()
                if audio { try store.importSound(url); store.notice = "음원을 가져왔습니다. 시스템 예약에 적용합니다." }
                else { backup = try store.inspectBackup(url); confirmRestore = true }
            } catch { if (error as NSError).code != NSUserCancelledError { store.notice = error.localizedDescription } }
        }
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"ShiftMate-\(WorkTime.key(Date()))") { result in
            if case .failure(let error) = result { store.notice = error.localizedDescription }
        }
        .confirmationDialog("현재 데이터를 선택한 백업으로 교체할까요?",isPresented:$confirmRestore,titleVisibility:.visible) {
            Button("백업으로 교체",role:.destructive) {
                do { if let backup { try store.restore(backup); store.notice = "복원했습니다. 알람 탭에서 권한과 예약 범위를 확인해 주세요." } }
                catch { store.notice = error.localizedDescription }
                backup = nil
            }
            Button("취소",role:.cancel) { backup = nil }
        } message: { Text("개인 일정 \(backup?.data.events.count ?? 0)개 · 회사 달력 \(backup?.data.years.count ?? 0)개 연도. 이 기기에서 기존에 연결했던 일정도 복원한 목록과 동기화합니다.") }
    }
}
struct PreferenceEditor: View {
    @EnvironmentObject private var store: ShiftStore
    @Environment(\.dismiss) private var dismiss
    @State private var p: Preferences
    init(original: Preferences) { _p = State(initialValue: original) }
    var body: some View {
        Form {
            Section("근무조") {
                Picker("나의 근무조",selection:$p.team) { ForEach(Team.allCases,id:\.self) { Text($0.rawValue).tag($0) } }
                DayField(label:"교대 기준일",key:$p.base)
                Picker("기준일이 속한 주의 A조",selection:$p.baseForA) { Text("주간").tag(Shift.day); Text("야간").tag(Shift.night) }
                Toggle("일반직·영업직 휴무 적용",isOn:$p.includeOfficeDays)
            }
            Section("주간근무") { TimeField(label:"시작",time:$p.ds); TimeField(label:"종료",time:$p.de); TimeField(label:"기상",time:$p.wake) }
            Section("야간근무") { TimeField(label:"시작",time:$p.ns); TimeField(label:"종료",time:$p.ne) }
            Text("월요일마다 교대하며 B조는 A조와 반대로 계산합니다. 2직은 그날 야간근무를 맡는 조에 적용합니다.").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("근무 설정")
        .toolbar { Button("저장") {
            if store.edit({ state in
                state.prefs.team = p.team; state.prefs.base = p.base; state.prefs.baseForA = p.baseForA
                state.prefs.ds = p.ds; state.prefs.de = p.de; state.prefs.ns = p.ns; state.prefs.ne = p.ne
                state.prefs.wake = p.wake; state.prefs.includeOfficeDays = p.includeOfficeDays
            }) { dismiss() }
        } }
    }
}
struct YearsView: View {
    @EnvironmentObject private var store: ShiftStore
    @State private var year = ""
    var body: some View {
        List {
            Section("등록된 달력") {
                ForEach(store.data.years.keys.sorted(),id:\.self) { y in
                    NavigationLink { YearEditor(year: y) } label: {
                        VStack(alignment:.leading) { Text("\(y)년"); Text(store.data.years[y]?.through.map { "\($0)까지 확인" } ?? "확인 전").font(.caption).foregroundStyle(.secondary) }
                    }.accessibilityIdentifier("sheet.\(y)")
                }
            }
            Section("새 연도") {
                TextField("예: 2029",text:$year).keyboardType(.numberPad)
                Button("연도 추가") {
                    if store.edit({ $0.years[year] = YearSheet(through:nil,rules:[]) }) { year = "" }
                }.disabled(year.count != 4 || WorkTime.date(year + "-01-01") == nil || store.data.years[year] != nil)
            }
        }.navigationTitle("회사 달력")
    }
}
struct YearEditor: View {
    @EnvironmentObject private var store: ShiftStore
    let year: String
    @State private var editing: Rule?
    @State private var through = ""
    @State private var confirm = false
    var body: some View {
        let sheet = store.data.years[year] ?? YearSheet(through:nil,rules:[])
        List {
            Section("확인한 범위") {
                Text(sheet.through.map { "1월 1일 ~ \($0)" } ?? "회사표 확인 전")
                DayField(label:"확인 종료일",key:$through)
                Button("이 날짜까지 확인 완료") { confirm = true }.disabled(!through.hasPrefix(year + "-"))
                if sheet.through != nil { Button("미확인으로 변경") { store.edit { $0.years[year]?.through = nil } } }
                Text("회사표의 휴무·특근을 먼저 입력하세요. 확인한 기간의 주간근무일에 자동 알람을 예약합니다.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("회사 일정") {
                Button { editing = Rule(start:year+"-01-01",end:year+"-01-01",name:"",effect:.closed) } label: { Label("회사 일정 추가", systemImage:"plus") }
                ForEach(sheet.rules.sorted { ($0.start, $0.name) < ($1.start, $1.name) }) { r in
                    Button { editing = r } label: {
                        VStack(alignment:.leading,spacing:4) { Text(r.name).foregroundStyle(.primary); Text("\(r.start) ~ \(r.end) · \(r.effect.label)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }.navigationTitle("\(year)년 회사 달력")
        .onAppear { through = sheet.through ?? year+"-12-31" }
        .sheet(item:$editing) { r in NavigationStack { RuleEditor(year:year,rule:r) } }
        .confirmationDialog("회사표와 대조한 기간을 저장할까요?",isPresented:$confirm,titleVisibility:.visible) {
            Button("\(through)까지 확인") { store.edit { $0.years[year]?.through = through } }
        }
    }
}
struct RuleEditor: View {
    @EnvironmentObject private var store: ShiftStore
    @Environment(\.dismiss) private var dismiss
    let year: String
    @State private var r: Rule
    @State private var remove = false
    init(year: String, rule: Rule) { self.year = year; _r = State(initialValue: rule) }
    var body: some View {
        Form {
            TextField("회사 일정명",text:$r.name)
            DayField(label:"시작일",key:$r.start).onChange(of:r.start) { _, start in if r.end < start { r.end = start } }
            DayField(label:"종료일",key:$r.end)
            Picker("적용 방식",selection:$r.effect) { ForEach(Effect.allCases,id:\.self) { Text($0.label).tag($0) } }
            if store.data.years[year]?.rules.contains(where: { $0.id == r.id }) == true {
                Button("회사 일정 삭제",role:.destructive) { remove = true }
            }
        }.navigationTitle("회사 일정")
        .toolbar {
            ToolbarItem(placement:.cancellationAction) { Button("취소") { dismiss() } }
            ToolbarItem(placement:.confirmationAction) { Button("저장") {
                if store.edit({ $0.years[year]?.rules.removeAll { $0.id == r.id }; $0.years[year]?.rules.append(r) }) { dismiss() }
            }.disabled(r.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || r.start > r.end || !r.start.hasPrefix(year+"-") || !r.end.hasPrefix(year+"-")) }
        }
        .confirmationDialog("이 회사 일정을 삭제할까요?",isPresented:$remove,titleVisibility:.visible) {
            Button("삭제",role:.destructive) { if store.edit({ $0.years[year]?.rules.removeAll { $0.id == r.id } }) { dismiss() } }
        }
    }
}
