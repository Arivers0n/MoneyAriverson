import UIKit
import XCTest

/// Installed only in a freshly-created simulator, against isolated data.
final class VdvoemAuditUITests: XCTestCase {
    @MainActor private func open(_ route: String, scheme: String = "dark") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", route, "-scheme", scheme, "-layout", "nearby", "-theme", "lagoon",
                               "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12), route)
        return app
    }

    @MainActor private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func named(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    @MainActor private func identified(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func expect(_ el: XCUIElement, _ match: NSPredicate) {
        let condition = XCTNSPredicateExpectation(predicate: match, object: el)
        XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: 6), .completed)
    }

    @MainActor private func reveal(_ el: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<4 {
            if el.exists && el.isHittable { return true }
            app.swipeUp()
        }
        return el.exists && el.isHittable
    }

    @MainActor func testScreens() {
        let device = XCUIDevice.shared
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let rotations: [UIDeviceOrientation] = isPad ? [.portrait, .landscapeLeft] : [.portrait]
        defer { device.orientation = .portrait }
        let screens = [("today-root", "Сегодня"), ("tasks", "Задачи"), ("calendar", "Календарь"),
                       ("wishes", "Хотелки"), ("more", "Ещё"), ("appearance", "Оформление"),
                       ("chat", "Записать голосовое сообщение"), ("status", "Мой статус")]
        for rotation in rotations {
            device.orientation = rotation
            for (route, marker) in screens {
                for scheme in route == "today-root" ? ["light", "dark"] : ["dark"] {
                    let app = open(route, scheme: scheme)
                    XCTAssertTrue(named(marker, in: app).waitForExistence(timeout: 8), route)
                    let frame = app.windows.firstMatch.frame
                    XCTAssertGreaterThan(frame.width, 0)
                    XCTAssertEqual(frame.width > frame.height, rotation == .landscapeLeft, route)
                    if route == "today-root" {
                        XCTAssertTrue(named("Оформление", in: app).exists)
                        for id in ["nearby.myStatus", "nearby.chat", "nearby.hug"] {
                            XCTAssertTrue(identified(id, in: app).exists, id)
                        }
                    }
                    capture("\(route)-\(scheme)-\(rotation.isLandscape ? "landscape" : "portrait")")
                    app.terminate()
                }
            }
        }
    }

    @MainActor func testCalendarSelection() {
        let app = open("calendar")
        defer { app.terminate() }
        let day = app.buttons["calendar.day.12"]
        XCTAssertTrue(day.waitForExistence(timeout: 8))
        guard day.isHittable else { XCTFail("Calendar day hidden"); return }
        XCTAssertGreaterThanOrEqual(day.frame.height, 43.5)
        XCTAssertGreaterThanOrEqual(day.frame.width, 43.5)
        let before = day.label
        XCTAssertTrue(before.contains("12") && before.count > 6, "VoiceOver date")
        day.tap()
        expect(day, NSPredicate(format: "isSelected == true"))
        app.buttons["calendar.next"].tap()
        expect(day, NSPredicate(format: "isSelected == true AND label != %@", before))
        app.buttons["calendar.previous"].tap()
        expect(day, NSPredicate(format: "isSelected == true AND label == %@", before))
        capture("calendar-round-trip")
    }

    @MainActor func testCompletedRemainRecoverable() {
        let app = open("tasks")
        defer { app.terminate() }
        let toggle = identified("tasks.completed", in: app)
        let finished = app.buttons["Вернуть задачу в активные"]
        guard reveal(toggle, in: app) else { XCTFail("Completion disclosure missing"); return }
        XCTAssertFalse(finished.exists)
        toggle.tap()
        XCTAssertTrue(finished.waitForExistence(timeout: 5))
        toggle.tap()
        expect(finished, NSPredicate(format: "exists == false"))
        toggle.tap()
        guard reveal(finished, in: app) else { XCTFail("Completed task unavailable"); return }
        capture("tasks-expanded")
        finished.tap()
        expect(toggle, NSPredicate(format: "exists == false"))
        XCTAssertTrue(named("Позвонить маме", in: app).waitForExistence(timeout: 5))
    }

    @MainActor func testWishReservationVisibility() {
        let app = open("wishes")
        defer { app.terminate() }
        let scope = app.buttons["pair.scope"]
        let notice = named("Вы забронировали этот подарок", in: app)
        XCTAssertTrue(scope.waitForExistence(timeout: 8))
        XCTAssertEqual(scope.label, "Мы")
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertTrue(named("Лампа с тёплым светом", in: app).exists)
        XCTAssertTrue(named("Бумажная карта", in: app).exists)
        scope.tap()
        expect(scope, NSPredicate(format: "label == %@", "Тест А"))
        expect(notice, NSPredicate(format: "exists == false"))
        XCTAssertTrue(named("Бумажная карта", in: app).exists)
        XCTAssertFalse(named("Лампа с тёплым светом", in: app).exists)
        capture("wishes-own")
        scope.tap()
        expect(scope, NSPredicate(format: "label == %@", "Тест Б"))
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertTrue(named("Лампа с тёплым светом", in: app).exists)
        XCTAssertFalse(named("Бумажная карта", in: app).exists)
        capture("wishes-partner")
    }

    @MainActor func testAccessibility() throws {
        for screen in ["today-root", "calendar", "tasks", "wishes", "chat", "more", "appearance", "status"] {
            let app = open(screen)
            defer { app.terminate() }
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 8))
            try app.performAccessibilityAudit()
        }
    }
}
