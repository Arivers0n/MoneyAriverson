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
                        // Compact and rail layouts expose tab.today. With AX
                        // sizes the same affordance becomes a section menu.
                        let tab = identified("tab.today", in: app)
                        let menu = identified("tab.accessibleMenu", in: app)
                        let current = tab.exists && tab.isHittable ? tab : menu
                        XCTAssertTrue(current.exists && current.isHittable, context + "navigation")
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
        for scheme in ["light", "dark"] { checkDock(scheme) }
    }

    @MainActor private func checkDock(_ scheme: String) {
        let app = open("today-root", scheme: scheme)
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
        capture("dock-tail-" + scheme)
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

    // The title alone is not proof: ModuleView supplies it even for a wrong or
    // blank child. Verify visible content and, where safe, the first transition.
    private enum Marker { case label(String), id(String) }
    private enum Step {
        case visible, disabled, additional(Marker), locked(String)
        case form(String, requiresText: Bool), tap(String)
    }

    @MainActor private func locate(_ marker: Marker, in app: XCUIApplication) -> XCUIElement {
        switch marker {
        case .label(let name): return named(name, in: app)
        case .id(let id): return identified(id, in: app)
        }
    }

    // Do not demand isHittable of a static label or of a deliberately disabled
    // control. Also handle lazy content that has not been materialized yet.
    @MainActor private func inFrame(_ el: XCUIElement, in app: XCUIApplication,
                                    forTap: Bool = false, back: Bool = false) -> Bool {
        let frame = app.windows.firstMatch.frame
        let visible = frame.insetBy(dx: 2, dy: 8)
        guard !visible.isEmpty else { return false }
        for attempt in 0...4 {
            if el.exists && !el.frame.isEmpty && visible.intersects(el.frame) && (!forTap || el.isHittable) { return true }
            if attempt == 4 { break }
            let towardsStart = (el.exists && !el.frame.isEmpty) ? el.frame.midY < visible.midY : back
            if towardsStart {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        return false
    }

    @MainActor private func module(_ route: String, _ marker: Marker, _ step: Step = .visible) {
        let app = open(route)
        defer { app.terminate() }
        let el = locate(marker, in: app)
        guard el.waitForExistence(timeout: 5) || inFrame(el, in: app) else {
            XCTFail("VDQA:module:marker"); return
        }
        guard inFrame(el, in: app) else { XCTFail("VDQA:module:frame"); return }
        capture("module-" + route)
        switch step {
        case .visible: break
        case .disabled:
            XCTAssertFalse(el.isEnabled, "VDQA:module:validation")
        case .additional(let second):
            XCTAssertTrue(inFrame(locate(second, in: app), in: app), "VDQA:module:destination")
        case .locked(let privateAction):
            // Never provide a passcode or automate biometric authentication.
            XCTAssertTrue(named("Разблокировать", in: app).exists, "VDQA:module:lock")
            XCTAssertFalse(named(privateAction, in: app).exists, "VDQA:module:protected-content")
        case .form(let title, let requiresText):
            guard el.isEnabled, reveal(el, in: app) else { XCTFail("VDQA:module:action"); return }
            el.tap()
            let bar = app.navigationBars[title]
            guard bar.waitForExistence(timeout: 5) else { XCTFail("VDQA:module:destination"); return }
            let save = app.buttons["Готово"]
            guard save.exists else { XCTFail("VDQA:module:validation"); return }
            if requiresText { XCTAssertFalse(save.isEnabled, "VDQA:module:validation") }
            let cancel = app.buttons["Отмена"]
            guard cancel.isHittable else { XCTFail("VDQA:module:cancel"); return }
            cancel.tap()
            // The page and the form may have the same title (e.g. «Голосование»).
            // Verify that the modal action disappears, not that every matching bar does.
            expect(cancel, NSPredicate(format: "exists == false"), "VDQA:module:cancel")
            XCTAssertTrue(el.waitForExistence(timeout: 3), "VDQA:module:cancel")
        case .tap(let destination):
            guard el.isEnabled, reveal(el, in: app) else { XCTFail("VDQA:module:action"); return }
            el.tap()
            let target = named(destination, in: app)
            XCTAssertTrue(target.waitForExistence(timeout: 5) && inFrame(target, in: app), "VDQA:module:destination")
        }
    }

    @MainActor func testModuleTasks() { module("tasks", .id("tasks.completed")) }
    @MainActor func testModuleCalendar() { module("calendar", .id("calendar.day.12"), .additional(.id("calendar.next"))) }
    @MainActor func testModuleWishes() { module("wishes", .label("Вы забронировали этот подарок")) }
    @MainActor func testModuleLists() { module("lists", .label("Создать список"), .form("Новый список", requiresText: true)) }
    @MainActor func testModuleChat() { module("chat", .label("Отправить сообщение"), .disabled) }
    @MainActor func testModulePlans() { module("plans", .label("Новый план"), .form("Новый план", requiresText: true)) }
    @MainActor func testModuleFiles() { module("files", .label("«Файлы» под защитой"), .locked("Добавить файл")) }
    @MainActor func testModuleCards() { module("cards", .label("«Карты» под защитой"), .locked("Сканировать карту")) }
    @MainActor func testModuleQuestion() { module("question", .id("question.reply.me"), .form("Ответ", requiresText: true)) }
    @MainActor func testModuleCompat() { module("compat", .label("Начать"), .tap("Идеальный вечер пятницы")) }
    @MainActor func testModuleGames() { module("games", .id("games.new.ttt"), .additional(.id("games.new.four"))) }
    @MainActor func testModuleCapsule() { module("capsule", .label("Написать письмо"), .form("Письмо в будущее", requiresText: true)) }
    @MainActor func testModuleVote() { module("vote", .label("Создать голосование"), .form("Голосование", requiresText: true)) }
    @MainActor func testModuleRadar() { module("radar", .label("Добавить идею"), .form("Идея подарка", requiresText: true)) }
    @MainActor func testModuleNotes() { module("notes", .label("Новая заметка"), .form("Заметка", requiresText: false)) }
    @MainActor func testModuleDays() { module("days", .label("дней вместе"), .additional(.label("Ближайшие рубежи"))) }
    @MainActor func testModuleMood() { module("mood", .id("mood.jar"), .additional(.id("mood.note"))) }
    @MainActor func testModuleDates() { module("dates", .label("Крутить"), .tap("В задачи")) }
    @MainActor func testModuleToday() { module("today", .id("nearby.myStatus"), .additional(.id("nearby.chat"))) }
    @MainActor func testModuleMemories() { module("memories", .label("Ваши воспоминания"), .additional(.label("Добавить фото"))) }
    @MainActor func testModulePlaces() { module("places", .label("Нажмите на карту, чтобы поставить общую метку")) }
    @MainActor func testModuleSignal() { module("signal", .label("Демо · без отправки"), .additional(.label("Скучаю по тебе"))) }
    @MainActor func testModulePet() { module("pet", .label("Вылупить"), .tap("Малыш")) }
    @MainActor func testModuleMovies() { module("movies", .label("Общий список пуст"), .additional(.label("Вместе"))) }

    @MainActor func testGameCatalog() {
        print("[VDPLAY:catalog:launch]")
        let app = open("games")
        defer { app.terminate() }
        let kinds = ["ttt", "four", "reversi", "checkers", "dots", "battleship", "durak", "memory", "rps", "hangman"]
        let pairedOnly: Set<String> = ["battleship", "durak", "rps", "hangman"]
        for (index, kind) in kinds.enumerated() {
            print("[VDPLAY:catalog:tile-\(index)]")
            let tile = app.buttons["games.new." + kind]
            guard inFrame(tile, in: app) else { XCTFail("VDQA:game:catalog"); return }
            XCTAssertEqual(tile.isEnabled, !pairedOnly.contains(kind), "VDQA:game:pair")
        }
    }

    @MainActor func testGameRoundAndRematch() {
        print("[VDPLAY:round:launch]")
        let app = open("games")
        defer { app.terminate() }
        let start = app.buttons["games.new.ttt"]
        guard start.waitForExistence(timeout: 6), reveal(start, in: app) else { XCTFail("VDQA:game:start"); return }
        print("[VDPLAY:round:start]")
        start.tap()
        let turn = identified("games.turn", in: app)
        guard turn.waitForExistence(timeout: 6) else { XCTFail("VDQA:game:turn"); return }
        for (i, index) in [0, 3, 1, 4, 2].enumerated() {
            print("[VDPLAY:round:move-\(i)]")
            let cross = i.isMultiple(of: 2)
            let player = cross ? "Тест А" : "Тест Б"
            expect(turn, NSPredicate(format: "label == %@", "Ход: " + player), "VDQA:game:turn")
            let cell = app.buttons["games.ttt.\(index)"]
            guard reveal(cell, in: app), cell.isEnabled else { XCTFail("VDQA:game:cell"); return }
            XCTAssertEqual(cell.value as? String, "Пусто", "VDQA:game:cell")
            cell.tap()
            expect(cell, NSPredicate(format: "value == %@", cross ? "Крестик" : "Нолик"), "VDQA:game:move")
        }
        print("[VDPLAY:round:winner]")
        expect(turn, NSPredicate(format: "label == %@", "Победа: Тест А"), "VDQA:game:winner")
        capture("game-victory")
        let again = app.buttons["games.rematch"]
        guard reveal(again, in: app) else { XCTFail("VDQA:game:rematch"); return }
        print("[VDPLAY:round:rematch]")
        again.tap()
        let active = app.buttons["games.playing.ttt"]
        let finished = app.buttons["games.finished.ttt"]
        guard inFrame(active, in: app, forTap: true), inFrame(finished, in: app) else { XCTFail("VDQA:game:history"); return }
        XCTAssertTrue(finished.label.contains("Победа: Тест А"), "VDQA:game:history")
        guard inFrame(active, in: app, forTap: true, back: true) else { XCTFail("VDQA:game:restart"); return }
        print("[VDPLAY:round:restart]")
        active.tap()
        expect(turn, NSPredicate(format: "label == %@", "Ход: Тест Б"), "VDQA:game:restart")
        XCTAssertEqual(app.buttons["games.ttt.0"].value as? String, "Пусто", "VDQA:game:restart")
        XCTAssertFalse(again.exists, "VDQA:game:restart")
    }

    @MainActor func testGameCheckers() {
        let app = open("game-checkers")
        defer { app.terminate() }
        let turn = identified("games.turn", in: app)
        guard turn.waitForExistence(timeout: 6) else { XCTFail("VDQA:game:turn"); return }
        XCTAssertEqual(turn.label, "Ход: Тест А", "VDQA:game:turn")
        for i in [33, 26] {
            let square = identified("games.checkers.\(i)", in: app)
            guard inFrame(square, in: app, forTap: true), square.isEnabled else { XCTFail("VDQA:game:cell"); return }
            square.tap()
        }
        expect(turn, NSPredicate(format: "label == %@", "Ход: Тест Б"), "VDQA:game:move")
    }

    @MainActor func testGameFleet() {
        // Two deterministic synthetic fleets, not a server session.
        let app = open("game-battleship")
        defer { app.terminate() }
        let turn = identified("games.turn", in: app)
        guard turn.waitForExistence(timeout: 6) else { XCTFail("VDQA:game:turn"); return }
        let hit = app.buttons["games.battleship.14"]
        guard hit.exists else { XCTFail("VDQA:game:cell"); return }
        XCTAssertEqual(hit.value as? String, "Попадание", "VDQA:game:cell")
        XCTAssertFalse(hit.isEnabled, "VDQA:game:cell")
        // A ship and a water square must be indistinguishable beforehand.
        let hidden = app.buttons["games.battleship.31"]
        let water = app.buttons["games.battleship.30"]
        guard inFrame(hidden, in: app, forTap: true), water.exists else { XCTFail("VDQA:game:cell"); return }
        XCTAssertEqual(hidden.value as? String, "Не проверено", "VDQA:game:cell")
        XCTAssertEqual(water.value as? String, "Не проверено", "VDQA:game:cell")
        hidden.tap()
        expect(hidden, NSPredicate(format: "value == %@", "Попадание"), "VDQA:game:move")
        XCTAssertFalse(hidden.isEnabled, "VDQA:game:move")
        XCTAssertTrue(inFrame(named("Ваш флот", in: app), in: app), "VDQA:game:cell")
        XCTAssertFalse(named("Нужна пара", in: app).exists, "VDQA:game:pair")
    }

    @MainActor func testJarAddsMood() {
        let app = open("mood-empty")
        defer { app.terminate() }
        let jar = identified("mood.jar", in: app)
        guard jar.waitForExistence(timeout: 6) else { XCTFail("VDQA:jar:initial"); return }
        XCTAssertEqual(jar.value as? String, "0", "VDQA:jar:initial")
        for (step, index) in [0, 1].enumerated() {
            let choice = identified("mood.pick.\(index)", in: app)
            guard inFrame(choice, in: app, forTap: true) else { XCTFail("VDQA:jar:choice"); return }
            choice.tap()
            expect(choice, NSPredicate(format: "isSelected == true"), "VDQA:jar:selected")
            let add = identified("mood.add", in: app)
            guard inFrame(add, in: app, forTap: true), add.isEnabled else { XCTFail("VDQA:jar:add"); return }
            add.tap()
            for _ in 0..<4 {
                if jar.exists && jar.frame.minY >= 0 { break }
                app.swipeDown()
            }
            expect(jar, NSPredicate(format: "value == %@", String(step + 1)), "VDQA:jar:count")
        }
        capture("jar-after-two")
    }

    @MainActor func testJarHistory() {
        let app = open("mood-filled")
        defer { app.terminate() }
        let jar = identified("mood.jar", in: app)
        expect(jar, NSPredicate(format: "value == %@", "12"), "VDQA:jar:initial")
        let today = identified("mood.day.today", in: app)
        guard inFrame(today, in: app, forTap: true) else { XCTFail("VDQA:jar:day"); return }
        today.tap()
        expect(today, NSPredicate(format: "isSelected == true"), "VDQA:jar:day")
        let more = identified("mood.history.more", in: app)
        guard inFrame(more, in: app, forTap: true) else { XCTFail("VDQA:jar:history"); return }
        more.tap()
        expect(more, NSPredicate(format: "exists == false"), "VDQA:jar:history")
        let clear = identified("mood.history.clear", in: app)
        guard inFrame(clear, in: app, forTap: true, back: true) else { XCTFail("VDQA:jar:clear"); return }
        clear.tap()
        expect(clear, NSPredicate(format: "exists == false"), "VDQA:jar:clear")
        XCTAssertTrue(named("История", in: app).waitForExistence(timeout: 4), "VDQA:jar:clear")
    }

    // Diagnostic only. Do not query another hierarchy during the audit, print
    // element text, or pass through an identifier. A container with page + tab
    // descendants is different from an empty overlay with the same frame.
    @MainActor private func probeContainer(_ node: any XCUIElementSnapshot) {
        let role: String
        switch node.elementType {
        case .application: role = "app"
        case .window: role = "window"
        case .group: role = "group"
        case .scrollView: role = "scroll"
        case .navigationBar: role = "navigation"
        case .tabBar: role = "tabs"
        case .toolbar: role = "toolbar"
        case .statusBar: role = "statusbar"
        case .other: role = "other"
        default: role = "unmapped"
        }
        var pending = Array(node.children.prefix(96))
        var count = 0
        var tabs = false, page = false, button = false
        while let child = pending.popLast() {
            count += 1
            if child.identifier.hasPrefix("tab.") { tabs = true }
            if child.identifier.hasPrefix("nearby.") { page = true }
            if child.elementType == .button { button = true }
            if tabs && page { break }
            let available = 96 - count - pending.count
            if available > 0 { pending.append(contentsOf: child.children.prefix(available)) }
        }
        let tree: String
        if tabs && page { tree = "workspace" }
        else if tabs { tree = "tabs" }
        else if page { tree = "page" }
        else if button { tree = "controls" }
        else { tree = count == 0 ? "leaf" : "nested" }
        let probe = "[VDPROBE:today-root:label:\(role):\(tree)]"
        XCTContext.runActivity(named: probe) { _ in print(probe) }
    }

    // Some Apple contrast findings have no associated accessibility element.
    // Classify only the framework's broad wording, never emit the description.
    @MainActor private func probeMissingContrast(_ issue: XCUIAccessibilityAuditIssue, screen: String) {
        guard screen == "tasks" || screen == "today-root" || screen == "status" else { return }
        let detail = String(issue.detailedDescription.prefix(2048)).lowercased()
        let subject: String
        if detail.contains("icon") || detail.contains("symbol") || detail.contains("значок") { subject = "symbol" }
        else if detail.contains("image") || detail.contains("graphic") || detail.contains("изображ") { subject = "graphic" }
        else if detail.contains("text") || detail.contains("текст") { subject = "text" }
        else { subject = "unspecified" }
        let probe = "[VDPROBE:\(screen):contrast:missing:\(subject)]"
        XCTContext.runActivity(named: probe) { _ in print(probe) }
    }

    // Never log a label, value, description, arbitrary identifier or screenshot.
    // Map stable fixture controls to a closed vocabulary and locate the rest by
    // role and rounded frame in screen points. A missing element is legitimate.
    @MainActor private func auditMarker(_ issue: XCUIAccessibilityAuditIssue, screen: String) -> String {
        let kind = auditKind(issue)
        let prefix = "[VDAX:\(screen):\(kind):"
        guard let element = issue.element else {
            if kind == "contrast" { probeMissingContrast(issue, screen: screen) }
            return prefix + "none]"
        }
        guard let node = try? element.snapshot() else { return prefix + "unresolved]" }
        if screen == "today-root" && kind == "label" { probeContainer(node) }
        let role: String
        switch node.elementType {
        case .button: role = "button"
        case .staticText: role = "text"
        case .image: role = "image"
        case .textField, .textView, .searchField: role = "field"
        case .cell: role = "cell"
        case .switch: role = "switch"
        case .slider: role = "slider"
        case .navigationBar: role = "navigation"
        default: role = "other"
        }
        let part: String
        switch node.identifier {
        case "pair.scope": part = "pair"
        case "tasks.completed": part = "completed"
        case "calendar.next", "calendar.previous": part = "month"
        case "appearance.scope", "appearance.revertTheme": part = "styles"
        case "nearby.myStatus", "nearby.partner": part = "status"
        case "nearby.chat", "nearby.hug": part = "action"
        case "nearby.meeting", "nearby.sleep": part = "summary"
        case let id where id.hasPrefix("tab."): part = "dock"
        case let id where id.hasPrefix("more."): part = "tile"
        case let id where id.hasPrefix("calendar.day."): part = "day"
        case let id where id.hasPrefix("appearance.palette."): part = "palette"
        default: part = "unknown"
        }
        let f = node.frame
        let coords = [f.origin.x, f.origin.y, f.size.width, f.size.height]
        let frame = coords.allSatisfy { $0.isFinite && abs($0) <= 8192 }
            ? coords.map { String(Int($0.rounded())) }.joined(separator: ",") : "na"
        return prefix + "\(role):\(part):\(frame)]"
    }

    @MainActor private func auditKind(_ issue: XCUIAccessibilityAuditIssue) -> String {
        switch issue.auditType {
        case .contrast: return "contrast"
        case .textClipped: return "clipped"
        case .dynamicType: return "dynamic-type"
        case .hitRegion: return "hit-region"
        case .sufficientElementDescription: return "label"
        case .trait: return "traits"
        case .elementDetection: return "detection"
        default: return "other"
        }
    }

    @MainActor private func auditEntry(_ marker: String) {
        print(marker)
        XCTContext.runActivity(named: marker) { _ in }
    }

    @MainActor private func audit(_ screen: String) throws {
        continueAfterFailure = true // Report every issue; each still fails this XCTest.
        let app = open(screen)
        defer { app.terminate() }
        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 8))
        auditEntry("[VDAXENTRY:\(screen):audit-start]")
        var callbacks = 0
        do {
            try app.performAccessibilityAudit(for: .all) { issue in
                callbacks = min(2, callbacks + 1)
                let kind = self.auditKind(issue)
                let presence = issue.element == nil ? "missing" : "present"
                self.auditEntry("[VDAXENTRY:\(screen):\(kind):\(presence)]")
                let marker = self.auditMarker(issue, screen: screen)
                XCTContext.runActivity(named: marker) { _ in print(marker) }
                return false // Never consume an Apple finding: XCTest still records the failure.
            }
            auditEntry("[VDAXENTRY:\(screen):audit-completed-\(callbacks)]")
        } catch {
            auditEntry("[VDAXENTRY:\(screen):audit-thrown-\(callbacks)]")
            throw error
        }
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
