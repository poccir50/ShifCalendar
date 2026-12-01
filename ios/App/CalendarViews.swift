import SwiftUI

extension Shift {
    var tint: Color { switch self { case .day: return .blue; case .night: return .purple; case .off: return .secondary } }
    var symbol: String { switch self { case .day: return "sun.max.fill"; case .night: return "moon.fill"; case .off: return "bed.double.fill" } }
}
struct RootView: View {
    @EnvironmentObject private var store: ShiftStore
    var body: some View {
        TabView {
            NavigationStack { MonthView() }.tabItem { Label("캘린더", systemImage: "calendar") }
            NavigationStack { AlarmsView() }.tabItem { Label("알람", systemImage: "alarm") }
            NavigationStack { EventsView() }.tabItem { Label("일정", systemImage: "list.bullet.rectangle") }
            NavigationStack { SettingsView() }.tabItem { Label("설정", systemImage: "gearshape") }
        }
        .alert("ShiftMate", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("확인") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }
}
struct DaySelection: Identifiable { let id: Date }
struct MonthView: View {
    @EnvironmentObject private var store: ShiftStore
    @State private var month = WorkTime.calendar.dateInterval(of: .month, for: Date())!.start
    @State private var selection: DaySelection?
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)
    private let weekdays = ["일","월","화","수","목","금","토"]
    var body: some View {
        TimelineView(.everyMinute) { clock in
            let now = clock.date, roster = Roster(store.data), today = roster.info(now)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let failure = store.loadFailure { Text(failure).font(.footnote).foregroundStyle(.red) }
                    VStack(alignment: .leading, spacing: 9) {
                        Text("\(store.data.prefs.team.rawValue) · \(WorkTime.label(now, "M월 d일 EEEE"))").font(.subheadline).foregroundStyle(.secondary)
                        Label("오늘 \(today.shift.rawValue)", systemImage: today.shift.symbol).font(.title.bold())
                            .foregroundStyle(today.companyOff ? .red : today.shift.tint)
                        Text(roster.hours(today.shift)).font(.headline.monospacedDigit())
                        if !today.rules.isEmpty { Text(today.rules.map(\.name).joined(separator: " · ")).font(.footnote) }
                        Divider()
                        if let (start, info) = roster.nextWork(after: now) {
                            LabeledContent("다음 출근", value: "\(WorkTime.label(start)) · \(info.shift.rawValue)\(info.verified ? "" : " (예상)")")
                                .font(.subheadline)
                            if info.shift == .day { LabeledContent("해당일 기상", value: store.data.prefs.wake).font(.subheadline) }
                            else { LabeledContent("해당일 기상 알람", value: "없음").font(.subheadline) }
                        }
                        if let wake = store.alarms.first(where: { $0.kind == .wake && $0.date > now }) {
                            LabeledContent("다음 기상 알람", value: WorkTime.label(wake.date)).font(.subheadline)
                        }
                    }.padding().background(.blue.opacity(0.075), in: RoundedRectangle(cornerRadius: 18))
                    HStack {
                        Text(WorkTime.label(month, "yyyy년 M월")).font(.title2.bold())
                        Spacer()
                        Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 30, height: 44) }.accessibilityLabel("이전 달")
                        Button("오늘") { month = WorkTime.calendar.dateInterval(of: .month, for: now)!.start }
                        Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 30, height: 44) }.accessibilityLabel("다음 달")
                    }
                    let monthStart = WorkTime.calendar.dateInterval(of: .month, for: month)!.start
                    let pad = WorkTime.calendar.component(.weekday, from: monthStart) - 1
                    let days = WorkTime.calendar.range(of: .day, in: .month, for: monthStart)!.count
                    let eventKeys = Set(store.data.events.map(\.day))
                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(weekdays, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                        ForEach(0..<(days + pad), id: \.self) { index in
                            if index < pad { Color.clear.frame(height: 1) }
                            else {
                                let day = WorkTime.add(index-pad, to: monthStart), info = roster.info(day)
                                let color: Color = info.companyOff ? .red : info.shift.tint
                                let isToday = WorkTime.calendar.isDate(day, inSameDayAs: now)
                                Button { selection = DaySelection(id: day) } label: {
                                    VStack(spacing: 3) {
                                        Text("\(index-pad+1)").font(.body.weight(isToday ? .bold : .medium)).foregroundStyle(.primary)
                                        Text(info.shift.rawValue).font(.caption2).foregroundStyle(color)
                                        Circle().fill(eventKeys.contains(WorkTime.key(day)) ? Color.teal : .clear).frame(width: 5, height: 5)
                                    }.frame(maxWidth: .infinity, minHeight: 51)
                                    .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                                    .overlay { if isToday { RoundedRectangle(cornerRadius: 9).strokeBorder(.primary, lineWidth: 2) } }
                                }.buttonStyle(.plain)
                                .accessibilityIdentifier("calendar.day.\(WorkTime.key(day))")
                                .accessibilityLabel("\(WorkTime.label(day, "M월 d일")), \(info.shift.rawValue), \(info.rules.map(\.name).joined(separator: ", "))")
                            }
                        }
                    }
                    HStack(spacing: 12) {
                        legend("주간", .blue); legend("야간", .purple); legend("휴무", .gray); legend("회사휴무", .red); legend("일정", .teal)
                    }
                    if !roster.info(WorkTime.add(days - 1, to: monthStart)).verified {
                        Text("회사 달력 미확인 기간에는 교대 예상표를 표시합니다. 직접 확정한 주간근무일만 자동 알람에 포함됩니다.").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding()
            }
        }
        .navigationTitle("근무 캘린더").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selection) { d in NavigationStack { DayView(date: d.id) } }
    }
    private func move(_ n: Int) { month = WorkTime.calendar.date(byAdding: .month, value: n, to: month)! }
    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 3) { Circle().fill(color).frame(width: 6,height: 6); Text(title).font(.caption2) }
    }
}
struct DayView: View {
    @EnvironmentObject private var store: ShiftStore
    @Environment(\.dismiss) private var dismiss
    let date: Date
    @State private var editing: PersonalEvent?
    var body: some View {
        let key = WorkTime.key(date), roster = Roster(store.data), info = roster.info(date)
        List {
            Section("근무") {
                Label(info.shift.rawValue, systemImage: info.shift.symbol).foregroundStyle(info.companyOff ? .red : info.shift.tint)
                Text(roster.hours(info.shift))
                if info.rules.contains(where: { $0.effect == .secondShort }) && info.shift == .night {
                    Text("표시 시간은 기본 근무시간입니다. 이 날은 후반 4시간 유급휴무입니다.").font(.footnote)
                }
                ForEach(info.rules) { Text($0.name).font(.subheadline) }
                if !info.verified { Text("연도 달력 미확인 · 예상 근무").foregroundStyle(.secondary) }
                Picker("날짜별 변경", selection: Binding<Shift?>(get: { store.data.overrides[key] }, set: { value in store.edit { $0.overrides[key] = value } })) {
                    Text("회사표·자동 계산").tag(nil as Shift?)
                    ForEach(Shift.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
            }
            Section("개인 일정") {
                ForEach(store.data.events.filter { $0.day == key }.sorted { ($0.time ?? "") < ($1.time ?? "") }) { e in
                    Button { editing = e } label: { EventRow(event: e) }
                }
                Button { editing = PersonalEvent(day: key, time: "09:00") } label: { Label("일정 추가",systemImage:"plus") }
            }
        }
        .navigationTitle(WorkTime.label(date, "M월 d일 (E)"))
        .toolbar { ToolbarItem(placement:.confirmationAction) { Button("닫기") { dismiss() } } }
        .sheet(item: $editing) { e in NavigationStack { EventEditor(event: e) } }
    }
}
struct AlarmsView: View {
    @EnvironmentObject private var store: ShiftStore
    @Environment(\.openURL) private var openURL
    var body: some View {
        List {
            Section {
                Text(store.data.prefs.wake).font(.system(size: 53, weight: .light, design: .rounded)).monospacedDigit()
                Toggle("주간근무 기상 알람", isOn: Binding(get: { store.data.prefs.wakeEnabled }, set: { on in Task { await store.setEnabled(on) } }))
                .accessibilityIdentifier("wake.enabled")
                LabeledContent("시스템 알람 권한") { Text(store.permission).accessibilityIdentifier("alarm.permission") }
                if store.permission == "거부됨" { Button("아이폰 설정 열기") { if let u = URL(string:UIApplication.openSettingsURLString) { openURL(u) } } }
                Button { Task { await store.testAlarm() } } label: { Label("15초 뒤 테스트 알람", systemImage:"speaker.wave.2.fill") }
                    .accessibilityIdentifier("alarm.test")
                    .disabled(store.working || store.loadFailure != nil)
                Button("예약 상태 새로고침") { store.refresh() }
            } footer: { Text("근무일과 알람 시각은 한국 시간 기준입니다.") }
            Section("예약 범위") {
                if let last = store.alarms.last(where: { $0.kind == .wake }) {
                    LabeledContent("마지막 예약 기상일", value: WorkTime.label(last.date, "yyyy.MM.dd"))
                } else { Text("예약된 기상 알람이 없습니다.").foregroundStyle(.secondary) }
                if let missing = store.firstMissing { Text("예약 대기 · \(WorkTime.label(missing.date)) \(missing.title)").foregroundStyle(.orange) }
                Text("앱을 열면 다음 근무일을 보충합니다. 장기간 열지 않을 때는 마지막 예약일을 확인해 주세요.").font(.footnote).foregroundStyle(.secondary)
                if !store.issues.isEmpty { Text(store.issues).font(.footnote).foregroundStyle(.orange) }
            }
            Section("시스템 예약 목록 · \(store.alarms.count)개") {
                ForEach(store.alarms) { item in
                    VStack(alignment: .leading, spacing: 4) { Text(item.title); Text(WorkTime.label(item.date)).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }.navigationTitle("알람")
    }
}
