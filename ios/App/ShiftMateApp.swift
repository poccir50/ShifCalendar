import SwiftUI
import EventKit
import UIKit
import UserNotifications

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

@main
struct ShiftMateApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    @StateObject private var store = ShiftStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "ko_KR"))
                .environment(\.calendar, WorkTime.calendar)
                .environment(\.timeZone, WorkTime.zone)
                .task { await store.observe() }
                .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in store.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in store.refresh() }
        }
        .onChange(of: phase) { _, next in
            if next == .active { store.refresh() }
            if next == .background { Task { await store.prepareBackground() } }
        }
        .backgroundTask(.appRefresh(ShiftStore.refreshID)) {
            await store.refresh().value
            await store.prepareBackground()
        }
    }
}
