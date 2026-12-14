import UIKit
import XCTest

/// Installed only in a freshly-created simulator, against isolated data.
final class VdvoemAuditUITests: XCTestCase {
    @MainActor private func open(_ route: String, scheme: String = "dark") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", route, "-scheme", scheme, "-layout", "nearby", "-theme", "lagoon",
                               "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12), "VDQA:launch:foreground")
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

    @MainActor private func expect(_ el: XCUIElement, _ match: NSPredicate, _ context: String) {
        let condition = XCTNSPredicateExpectation(predicate: match, object: el)
        XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: 6), .completed, context)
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
                       ("chat", "Отправить сообщение"), ("status", "Мой статус")]
        for rotation in rotations {
            device.orientation = rotation
            for (route, marker) in screens {
                for scheme in route == "today-root" ? ["light", "dark"] : ["dark"] {
                    let orientation = rotation.isLandscape ? "landscape" : "portrait"
                    let context = "VDQA:\(route):\(scheme):\(orientation):"
                    let app = open(route, scheme: scheme)
                    XCTAssertTrue(named(marker, in: app).waitForExistence(timeout: 8), context + "marker")
                    let frame = app.windows.firstMatch.frame
                    XCTAssertGreaterThan(frame.width, 0, context + "frame")
                    XCTAssertEqual(frame.width > frame.height, rotation == .landscapeLeft, context + "orientation")
                    if route == "today-root" {
                        XCTAssertTrue(named("Оформление", in: app).exists, context + "appearance")
                        for action in ["myStatus", "chat", "hug"] {
                            XCTAssertTrue(identified("nearby." + action, in: app).exists, context + action)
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
        XCTAssertTrue(day.waitForExistence(timeout: 8), "VDQA:calendar:start")
        guard day.isHittable else { XCTFail("VDQA:calendar:start hidden"); return }
        XCTAssertGreaterThanOrEqual(day.frame.height, 43.5)
        XCTAssertGreaterThanOrEqual(day.frame.width, 43.5)
        let before = day.label
        XCTAssertTrue(before.contains("12") && before.count > 6, "VoiceOver date")
        day.tap()
        expect(day, NSPredicate(format: "isSelected == true"), "VDQA:calendar:select")
        app.buttons["calendar.next"].tap()
        expect(day, NSPredicate(format: "isSelected == true AND label != %@", before), "VDQA:calendar:next")
        app.buttons["calendar.previous"].tap()
        expect(day, NSPredicate(format: "isSelected == true AND label == %@", before), "VDQA:calendar:previous")
        capture("calendar-round-trip")
    }

    @MainActor func testCompletedRemainRecoverable() {
        let app = open("tasks")
        defer { app.terminate() }
        let toggle = app.buttons["tasks.completed"]
        let finished = app.buttons["Вернуть задачу в активные"]
        guard reveal(toggle, in: app) else { XCTFail("VDQA:task:start missing"); return }
        XCTAssertFalse(finished.exists)
        toggle.tap()
        XCTAssertTrue(finished.waitForExistence(timeout: 5), "VDQA:task:expand")
        toggle.tap()
        expect(finished, NSPredicate(format: "exists == false"), "VDQA:task:collapse")
        guard reveal(toggle, in: app) else { XCTFail("VDQA:task:collapsed button hidden"); return }
        toggle.tap()
        guard reveal(finished, in: app) else { XCTFail("VDQA:task:restore hidden"); return }
        capture("tasks-expanded")
        finished.tap()
        expect(toggle, NSPredicate(format: "exists == false"), "VDQA:task:reopen")
        XCTAssertTrue(named("Позвонить маме", in: app).waitForExistence(timeout: 5))
    }

    @MainActor func testDockKeepsLastCardReachable() {
        let app = open("today-root")
        defer { app.terminate() }
        let sleep = identified("nearby.sleep", in: app)
        let tab = identified("tab.today", in: app)
        let expand = app.buttons["tab.expand"]
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        func visibleAboveDock() -> Bool {
            guard sleep.exists && sleep.isHittable else { return false }
            guard isPhone else { return true }
            let bar = expand.exists && expand.isHittable ? expand : tab
            return bar.exists && bar.isHittable && sleep.frame.maxY <= bar.frame.minY + 1
        }
        for _ in 0..<4 {
            if visibleAboveDock() { break }
            app.swipeUp()
        }
        guard sleep.exists && sleep.isHittable else { XCTFail("VDQA:dock:last-card-hidden"); return }
        XCTAssertTrue(visibleAboveDock(), "VDQA:dock:overlap")
        sleep.tap()
        XCTAssertTrue(app.navigationBars["Сон"].waitForExistence(timeout: 5), "VDQA:dock:destination")
    }

    @MainActor func testWishReservationVisibility() {
        let app = open("wishes")
        defer { app.terminate() }
        let scope = app.buttons["pair.scope"]
        let notice = named("Вы забронировали этот подарок", in: app)
        XCTAssertTrue(scope.waitForExistence(timeout: 8), "VDQA:wish:start")
        XCTAssertEqual(scope.label, "Мы")
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertTrue(named("Лампа с тёплым светом", in: app).exists)
        XCTAssertTrue(named("Бумажная карта", in: app).exists)
        scope.tap()
        expect(scope, NSPredicate(format: "label == %@", "Тест А"), "VDQA:wish:me")
        expect(notice, NSPredicate(format: "exists == false"), "VDQA:wish:me")
        XCTAssertTrue(named("Бумажная карта", in: app).exists)
        XCTAssertFalse(named("Лампа с тёплым светом", in: app).exists)
        capture("wishes-own")
        scope.tap()
        expect(scope, NSPredicate(format: "label == %@", "Тест Б"), "VDQA:wish:partner")
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertTrue(named("Лампа с тёплым светом", in: app).exists)
        XCTAssertFalse(named("Бумажная карта", in: app).exists)
        capture("wishes-partner")
    }

    @MainActor func testPaletteSwitchAndUndo() {
        let app = open("appearance")
        defer { app.terminate() }
        let lagoon = app.buttons["appearance.palette.lagoon"]
        let malachite = app.buttons["appearance.palette.malachite"]
        guard reveal(malachite, in: app) else { XCTFail("VDQA:palette:missing"); return }
        XCTAssertTrue(lagoon.isSelected, "VDQA:palette:initial")
        malachite.tap()
        expect(malachite, NSPredicate(format: "isSelected == true"), "VDQA:palette:changed")
        XCTAssertFalse(lagoon.isSelected)
        let undo = app.buttons["appearance.revertTheme"]
        guard reveal(undo, in: app) else { XCTFail("VDQA:palette:undo-hidden"); return }
        undo.tap()
        for _ in 0..<4 {
            if lagoon.exists && lagoon.isHittable { break }
            app.swipeDown()
        }
        expect(lagoon, NSPredicate(format: "isSelected == true"), "VDQA:palette:restored")
    }

    @MainActor private func audit(_ screen: String) throws {
        let app = open(screen)
        defer { app.terminate() }
        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 8))
        try app.performAccessibilityAudit()
    }

    // One result per screen; an audit failure cannot skip the rest.
    @MainActor func testAccessibilityToday() throws { try audit("today-root") }
    @MainActor func testAccessibilityCalendar() throws { try audit("calendar") }
    @MainActor func testAccessibilityTasks() throws { try audit("tasks") }
    @MainActor func testAccessibilityWishes() throws { try audit("wishes") }
    @MainActor func testAccessibilityChat() throws { try audit("chat") }
    @MainActor func testAccessibilityMore() throws { try audit("more") }
    @MainActor func testAccessibilityAppearance() throws { try audit("appearance") }
    @MainActor func testAccessibilityStatus() throws { try audit("status") }
}
