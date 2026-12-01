import XCTest

final class ShiftMateUITests: XCTestCase {
    private let app = XCUIApplication()
    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
    }

    func testCalendarNavigationAndPersistentPersonalEvent() throws {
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
        XCTAssertTrue(app.buttons.containing(.staticText, identifier: "2027년").firstMatch.waitForExistence(timeout: 5))
    }

    func testAlarmPermissionAndRealSystemReservations() throws {
        app.tabBars.buttons["알람"].tap()
        let toggle = app.switches["wake.enabled"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        toggle.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let dialog = springboard.alerts.firstMatch
        if dialog.waitForExistence(timeout: 4) {
            let allow = dialog.buttons.matching(NSPredicate(format: "label IN %@", ["허용", "Allow", "OK", "확인"])).firstMatch
            XCTAssertTrue(allow.exists, "AlarmKit permission dialog: \(dialog.debugDescription)")
            allow.tap()
        }
        // Assert an OS-backed booking is visible. Test installs can run after the published year.
        if !app.staticTexts["허용됨"].waitForExistence(timeout: 10) {
            throw XCTSkip("이 시뮬레이터에서 AlarmKit 권한을 획득할 수 없습니다. 기기 시험이 필요합니다.")
        }
        let test = app.buttons["alarm.test"]
        let ready = NSPredicate(format:"enabled == true")
        expectation(for: ready, evaluatedWith: test)
        waitForExpectations(timeout: 35)
        test.tap()
        let result = app.alerts["ShiftMate"]
        XCTAssertTrue(result.waitForExistence(timeout: 12))
        XCTAssertTrue(result.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "15초 테스트를 예약했습니다")).firstMatch.exists,
                      "AlarmKit scheduling response: \(result.debugDescription)")
        result.buttons["확인"].tap()
    }
}
