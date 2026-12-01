import XCTest

final class ShiftMateUITests: XCTestCase {
    private let app = XCUIApplication()
    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
    }

    func test01CalendarNavigationAndPersistentPersonalEvent() throws {
        XCTAssertTrue(app.navigationBars["근무 캘린더"].waitForExistence(timeout: 15))
        app.buttons["다음 달"].tap()
        app.buttons["이전 달"].tap()
        let date = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'calendar.day.'")).firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        date.tap()
        XCTAssertTrue(app.buttons["닫기"].waitForExistence(timeout: 5))
        app.buttons["닫기"].tap()
        app.tabBars.buttons["일정"].tap()
        app.buttons["event.add"].tap()
        let title = "ShiftMateCI" + String(UUID().uuidString.prefix(5))
        let field = app.textFields["event.title"]
        field.tap()
        field.typeText(title)
        app.buttons["event.save"].tap()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        app.tabBars.buttons["일정"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        XCTAssertEqual(app.textFields["event.title"].value as? String, title)
        app.buttons["취소"].tap()
        app.tabBars.buttons["설정"].tap()
        app.buttons["연도별 회사 달력"].tap()
        XCTAssertTrue(app.buttons["sheet.2027"].waitForExistence(timeout: 5))
    }

    func test02AlarmPermissionAndRealSystemReservations() throws {
        app.tabBars.buttons["알람"].tap()
        let button = app.buttons["alarm.test"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        let ready = NSPredicate(format: "enabled == true")
        expectation(for: ready, evaluatedWith: button)
        waitForExpectations(timeout: 35)
        button.tap()

        // Depending on the runtime, the system permission sheet is exposed through
        // SpringBoard or the foreground app. Grant only the normal OS prompt.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let accept = NSPredicate(format: "label IN %@", ["허용", "알람 허용", "Allow", "Allow Alarms", "Allow Notifications"])
        let until = Date().addingTimeInterval(22)
        var response: XCUIElement?
        repeat {
            let result = app.alerts["ShiftMate"]
            if result.exists { response = result; break }
            for owner in [springboard, app] {
                let allow = owner.buttons.matching(accept).firstMatch
                if allow.exists && allow.isHittable { allow.tap(); break }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < until

        guard let response else {
            XCTFail("Alarm result missing. App: \(app.debugDescription) SpringBoard: \(springboard.debugDescription)")
            return
        }
        let message = response.staticTexts.allElementsBoundByIndex.map { $0.label }.joined(separator: " ")
        print("ALARMKIT DEVICE RESPONSE: " + message)
        if message.contains("설정에서") || message.contains("허용해 주세요") {
            throw XCTSkip("시뮬레이터의 AlarmKit 권한 응답: " + message)
        }
        XCTAssertTrue(message.contains("15초 테스트를 예약했습니다"), "System scheduling response: " + message)
        response.buttons["확인"].tap()
    }
}
