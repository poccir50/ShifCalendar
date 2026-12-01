import SwiftUI
import EventKit
import UIKit

@main
struct ShiftMateApp: App {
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
