import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

@main
struct AlarmWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<ShiftMateAlarmMetadata>.self) { context in
            HStack {
                Image(systemName: "alarm.fill").foregroundStyle(.blue)
                VStack(alignment: .leading) {
                    Text(context.attributes.metadata?.title ?? "ShiftMate")
                    Text("다시 알림").font(.caption)
                }
                Spacer()
                countdown(context.state)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "alarm.fill") }
                DynamicIslandExpandedRegion(.center) { Text(context.attributes.metadata?.title ?? "ShiftMate") }
                DynamicIslandExpandedRegion(.trailing) { countdown(context.state) }
            } compactLeading: {
                Image(systemName: "alarm")
            } compactTrailing: {
                countdown(context.state).frame(maxWidth: 54)
            } minimal: {
                Image(systemName: "alarm.fill")
            }
        }
    }

    @ViewBuilder private func countdown(_ state: AlarmPresentationState) -> some View {
        if case .countdown(let timer) = state.mode {
            Text(timerInterval: timer.startDate...max(timer.startDate, timer.fireDate), countsDown: true).monospacedDigit()
        } else {
            Text("알람").font(.caption)
        }
    }
}
