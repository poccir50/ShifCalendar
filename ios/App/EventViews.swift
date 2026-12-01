import SwiftUI

struct EventRow: View {
    let event: PersonalEvent
    var body: some View {
        HStack {
            Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.teal)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).foregroundStyle(.primary)
                Text("\(event.day) · \(event.time ?? "종일")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if event.mode != .none { Image(systemName: event.mode == .alarm ? "alarm" : "bell").foregroundStyle(.secondary) }
        }
    }
}
struct EventsView: View {
    @EnvironmentObject private var store: ShiftStore
    @State private var editing: PersonalEvent?
    var body: some View {
        List {
            if store.data.events.isEmpty { ContentUnavailableView("등록한 일정이 없습니다", systemImage: "calendar.badge.plus", description: Text("오른쪽 위 +를 눌러 일정을 추가하세요.")) }
            ForEach(store.data.events.sorted { ($0.day, $0.time ?? "", $0.title) < ($1.day, $1.time ?? "", $1.title) }) { e in
                Button { editing = e } label: { EventRow(event: e) }
            }
        }.navigationTitle("개인 일정")
        .toolbar { Button { editing = PersonalEvent(day: WorkTime.key(Date()), time: "09:00") } label: { Label("일정 추가",systemImage:"plus") }.accessibilityIdentifier("event.add") }
        .sheet(item: $editing) { e in NavigationStack { EventEditor(event: e) } }
    }
}

struct DayField: View {
    let label: String
    @Binding var key: String
    var body: some View { DatePicker(label, selection: Binding(get: { WorkTime.date(key) ?? Date() }, set: { key = WorkTime.key($0) }), displayedComponents: .date) }
}
struct TimeField: View {
    let label: String
    @Binding var time: String
    var body: some View { DatePicker(label, selection: Binding(get: { WorkTime.at(Date(), time) ?? Date() }, set: { time = WorkTime.clock($0) }), displayedComponents: .hourAndMinute) }
}
struct EventEditor: View {
    @EnvironmentObject private var store: ShiftStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PersonalEvent
    @State private var confirming = false
    @State private var saving = false
    init(event: PersonalEvent) { _draft = State(initialValue: event) }
    var body: some View {
        Form {
            Section {
                TextField("일정명", text: $draft.title).accessibilityIdentifier("event.title")
                DayField(label: "날짜", key: $draft.day)
                Toggle("종일", isOn: Binding(get: { draft.time == nil }, set: { on in
                    draft.time = on ? nil : "09:00"; if on { draft.mode = .none }
                }))
                if draft.time != nil { TimeField(label: "시간", time: Binding(get: { draft.time ?? "09:00" }, set: {draft.time = $0})) }
                TextField("메모",text:$draft.memo,axis:.vertical).lineLimit(2...6)
            }
            Section("알림") {
                Picker("방식",selection:$draft.mode) { ForEach(ReminderMode.allCases,id:\.self) { Text($0.rawValue).tag($0) } }.disabled(draft.time == nil)
                if draft.mode != .none {
                    Picker("미리 알림",selection:$draft.lead) {
                        ForEach(Array(Set([0,5,10,15,30,60,1440,draft.lead])).sorted(),id:\.self) { n in Text(n == 0 ? "정시" : "\(n)분 전").tag(n) }
                    }
                    if (draft.fire ?? .distantPast) <= Date() { Text("이미 지난 알림 시각입니다. 일정만 저장됩니다.").font(.footnote).foregroundStyle(.orange) }
                }
            }
            Section { Toggle("아이폰 캘린더와 연결",isOn:$draft.calendarLink) }
            footer: { Text("연결한 일정은 양쪽에서 수정할 수 있습니다. 연결을 끄면 아이폰 캘린더에서 이 일정의 사본을 삭제합니다.") }
            if store.data.events.contains(where: { $0.id == draft.id }) {
                Button("일정 삭제",role:.destructive) { confirming = true }
            }
        }.navigationTitle("개인 일정")
        .toolbar {
            ToolbarItem(placement:.cancellationAction) { Button("취소") { dismiss() } }
            ToolbarItem(placement:.confirmationAction) { Button("저장") {
                saving = true
                Task { if await store.saveEvent(draft) { dismiss() }; saving = false }
            }.accessibilityIdentifier("event.save").disabled(saving || draft.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
        }
        .confirmationDialog("연결된 캘린더 일정과 알림도 삭제할까요?",isPresented:$confirming,titleVisibility:.visible) {
            Button("일정 삭제",role:.destructive) { if store.edit({ $0.events.removeAll { $0.id == draft.id } }) { dismiss() } }
        }
    }
}
