import ActivityKit
import AlarmKit
import SwiftUI

@MainActor final class SystemAlarms: AlarmBackend {
    let manager = AlarmManager.shared
    func live() throws -> [UUID: Bool] {
        Dictionary(uniqueKeysWithValues: try manager.alarms.map { ($0.id, $0.state != .scheduled) })
    }
    func remove(_ id: UUID) throws { try manager.cancel(id: id) }
    func install(_ item: AlarmItem) async throws {
        let label: LocalizedStringResource = "\(item.title)"
        let snooze: AlarmButton? = item.snooze == 0 ? nil : AlarmButton(text: "다시 알림", textColor: .white, systemImageName: "zzz")
        let behavior: AlarmPresentation.Alert.SecondaryButtonBehavior? = snooze == nil ? nil : .countdown
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: label, secondaryButton: snooze, secondaryButtonBehavior: behavior)
        } else {
            let stop = AlarmButton(text: "종료", textColor: .white, systemImageName: "stop.fill")
            alert = AlarmPresentation.Alert(title: label, stopButton: stop, secondaryButton: snooze, secondaryButtonBehavior: behavior)
        }
        let countdown: AlarmPresentation.Countdown? = snooze == nil ? nil : .init(title: "다시 알림")
        let presentation = AlarmPresentation(alert: alert, countdown: countdown)
        let attributes = AlarmAttributes(presentation: presentation, metadata: ShiftMateAlarmMetadata(title: item.title), tintColor: Color.blue)
        let duration: Alarm.CountdownDuration? = snooze == nil ? nil : .init(preAlert: nil, postAlert: Double(item.snooze * 60))
        let sound: AlertConfiguration.AlertSound
        if let name = item.sound { sound = .named(name) } else { sound = .default }
        let config = AlarmManager.AlarmConfiguration(countdownDuration: duration, schedule: .fixed(item.date), attributes: attributes, sound: sound)
        do { _ = try await manager.schedule(id: item.id, configuration: config) }
        catch AlarmManager.AlarmError.maximumLimitReached { throw QueueError.full }
    }
}
