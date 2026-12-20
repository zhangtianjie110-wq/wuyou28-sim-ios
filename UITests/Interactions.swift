import XCTest

final class Interactions: XCTestCase {
    @MainActor private func launch(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-shot", scene]
        app.launch()
        return app
    }

    @MainActor func testRegistrationRoundTrip() {
        let app = launch("login")
        let register = app.buttons["免费注册"]
        XCTAssertTrue(register.waitForExistence(timeout: 5))
        register.tap()
        let back = app.buttons["去登录"]
        XCTAssertTrue(back.waitForExistence(timeout: 3))
        back.tap()
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 3))
    }

    @MainActor func testForgotPasswordKeepsLoginAvailable() {
        let app = launch("login")
        let forgot = app.buttons["忘记密码？"]
        XCTAssertTrue(forgot.waitForExistence(timeout: 5))
        forgot.tap()
        XCTAssertTrue(app.staticTexts["离线版无法找回密码，请勿卸载以免丢失数据"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["登录"].isHittable)
    }

    @MainActor func testEmptyRegistrationStaysOnForm() {
        let app = launch("reg")
        let submit = app.buttons["注册"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        submit.tap()
        XCTAssertTrue(app.staticTexts["请设置账号"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["去登录"].exists)
    }

    @MainActor func testReadAllClosesSwipeWithoutDeleting() {
        let app = launch("msg")
        let row = app.staticTexts["0315 收藏开奖"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let remove = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "删除")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        app.buttons["全部已读"].tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 3))
        app.buttons["全部已读"].tap()
        XCTAssertEqual(app.staticTexts.matching(identifier: "已查看").count, 2)
        XCTAssertTrue(row.exists)
        XCTAssertTrue(app.staticTexts["消息中心已支持分类查看"].exists)
    }

    @MainActor func testMessageCategoryResetsSwipe() {
        let app = launch("msg")
        let row = app.staticTexts["0315 收藏开奖"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let remove = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "删除")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        app.buttons["系统消息"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        app.buttons["全部"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertFalse(remove.exists)
        row.tap()
        XCTAssertTrue(app.staticTexts["已查看"].waitForExistence(timeout: 3))
    }

    @MainActor func testHomeStatusScreens() {
        for (scene, title) in [("offline", "网络连接失败"), ("maint", "系统维护中"), ("late", "开奖结果延迟")] {
            let app = launch(scene)
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), scene)
            app.terminate()
        }
    }

    @MainActor func testHomeMissOpensAnalysis() {
        let app = launch("home")
        let ball = app.buttons["miss-13"]
        XCTAssertTrue(ball.waitForExistence(timeout: 8))
        ball.tap()
        XCTAssertTrue(app.staticTexts["分析"].firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor func testMessageDeleteAndRead() {
        let app = launch("msg")
        let row = app.staticTexts["0315 收藏开奖"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let remove = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "删除")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        remove.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        XCTAssertTrue(remove.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["消息中心已支持分类查看"].exists)
        app.buttons["收藏开奖"].tap()
        XCTAssertTrue(app.staticTexts["暂时没有消息"].waitForExistence(timeout: 3))
        app.buttons["全部"].tap()
        XCTAssertFalse(row.exists)
        app.buttons["全部已读"].tap()
        XCTAssertTrue(app.staticTexts["已查看"].waitForExistence(timeout: 3))
    }

    @MainActor func testFavoriteToggleAndRecordPanel() {
        let app = launch("ana")
        let title = app.staticTexts["分析"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let star = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: app.frame.width - 41, dy: title.frame.midY - app.frame.minY))
        star.tap()
        XCTAssertTrue(app.staticTexts["已取消收藏"].waitForExistence(timeout: 2))
        star.tap()
        XCTAssertTrue(app.staticTexts["已收藏组合 07 07 07"].waitForExistence(timeout: 2))
        let record = app.descendants(matching: .any)["record-current"].firstMatch
        for _ in 0..<4 where !record.isHittable { app.swipeUp() }
        record.tap()
        XCTAssertTrue(app.staticTexts["下一期内容"].waitForExistence(timeout: 3))
    }

    @MainActor func testSinglePageConditions() {
        let app = launch("cond")
        let first = app.descendants(matching: .any)["first-0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        app.buttons["二串"].tap()
        first.tap()
        XCTAssertTrue(first.isSelected)
        first.tap()
        XCTAssertFalse(first.isSelected)
        app.buttons["三串"].tap()
        app.buttons["搜索"].tap()
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("0315")
        XCTAssertTrue(app.staticTexts["0315"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["全部条件"].exists)
    }

    @MainActor func testTailConditionOpensAnalysis() {
        let app = launch("condtail")
        let cell = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tail-'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        cell.tap()
        XCTAssertTrue(app.staticTexts["分析"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["尾数"].exists)
    }

    @MainActor func testCounterPanels() {
        for (scene, option) in [("records", "50"), ("count", "0")] {
            let app = launch(scene)
            let tile = app.buttons["counter-" + option]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            tile.tap()
            XCTAssertTrue(tile.isSelected)
            app.buttons["完成"].tap()
            XCTAssertTrue(tile.waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }

    @MainActor func testDismissKeypadByGrip() {
        let app = launch("keypad")
        let grip = app.descendants(matching: .any)["panel-grip"].firstMatch
        XCTAssertTrue(grip.waitForExistence(timeout: 5))
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 150)))
        XCTAssertTrue(app.staticTexts["选择号码"].waitForNonExistence(timeout: 3))
    }

    @MainActor private func toast(_ app: XCUIApplication, _ text: String) -> Bool {
        app.staticTexts[text].waitForExistence(timeout: 3)
    }

    @MainActor private func type(_ field: XCUIElement, _ text: String) {
        field.tap()
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(text)
    }

    /// 注册 → 各种错误提示 → 注册成功 → 输错密码 → 登录进首页
    @MainActor func testRegisterAndLogin() {
        let app = launch("login")
        let name = "t" + String(Int(Date().timeIntervalSince1970) % 1_000_000)
        XCTAssertTrue(app.buttons["免费注册"].waitForExistence(timeout: 5))
        app.buttons["免费注册"].tap()
        let newName = app.textFields["请设置账号"]
        XCTAssertTrue(newName.waitForExistence(timeout: 3))
        type(newName, name)
        type(app.secureTextFields["请设置密码"], "123")
        type(app.secureTextFields["请再次输入密码"], "123")
        app.buttons["注册"].tap()
        XCTAssertTrue(toast(app, "密码至少 6 位"))
        type(app.secureTextFields["请设置密码"], "123456")
        type(app.secureTextFields["请再次输入密码"], "654321")
        app.buttons["注册"].tap()
        XCTAssertTrue(toast(app, "两次输入的密码不一致"))
        type(app.secureTextFields["请再次输入密码"], "123456")
        app.buttons["注册"].tap()
        XCTAssertTrue(app.staticTexts["注册成功，请登录"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 3))
        type(app.textFields["请输入账号"], name)
        type(app.secureTextFields["请输入密码"], "000000")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.staticTexts["账号或密码不对"].waitForExistence(timeout: 8))
        type(app.secureTextFields["请输入密码"], "123456")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.tabBars.buttons["条件"].waitForExistence(timeout: 8))
    }

    /// 底栏切换三页，首页铃铛进消息中心，返回按钮回首页
    @MainActor func testTabsAndMessageCenter() {
        let app = launch("home")
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["条件"].tap()
        XCTAssertTrue(app.buttons["筛选"].waitForExistence(timeout: 3))
        tabs.buttons["分析"].tap()
        XCTAssertTrue(app.staticTexts["出现记录"].waitForExistence(timeout: 3))
        tabs.buttons["首页"].tap()
        let bell = app.buttons["消息中心"]
        XCTAssertTrue(bell.waitForExistence(timeout: 3))
        bell.tap()
        XCTAssertTrue(app.buttons["全部已读"].waitForExistence(timeout: 3))
        app.buttons["返回"].tap()
        XCTAssertTrue(app.buttons["miss-13"].waitForExistence(timeout: 3))
    }

    /// 首页白天黑夜切换（切两次恢复原样）
    @MainActor func testThemeToggle() {
        let app = launch("home")
        let toDark = app.buttons["切换到黑夜"], toLight = app.buttons["切换到白天"]
        XCTAssertTrue(toDark.waitForExistence(timeout: 5) || toLight.exists)
        let startDark = toLight.exists
        (startDark ? toLight : toDark).tap()
        XCTAssertTrue((startDark ? toDark : toLight).waitForExistence(timeout: 3))
        (startDark ? toDark : toLight).tap()
        XCTAssertTrue((startDark ? toLight : toDark).waitForExistence(timeout: 3))
    }

    /// 点首页最新一期和值，到分析页看这个和值（一串）
    @MainActor func testHomeSumOpensAnalysis() {
        let app = launch("home")
        let latest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "最新一期和值")).firstMatch
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        latest.tap()
        XCTAssertTrue(app.staticTexts["出现记录"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["一串"].isSelected || app.buttons["一串"].exists)
    }

    /// 条件页：排序、筛选面板（切页签、重置、确认）、点条件去分析、长按菜单收藏
    @MainActor func testConditionSortFilterAndMenu() {
        let app = launch("cond")
        let sort = app.buttons["排序"]
        XCTAssertTrue(sort.waitForExistence(timeout: 8))
        sort.tap()
        XCTAssertTrue(toast(app, "遗漏倍数从低到高"))
        sort.tap()
        XCTAssertTrue(toast(app, "遗漏倍数从高到低"))
        app.buttons["筛选"].tap()
        XCTAssertTrue(app.staticTexts["筛选条件"].waitForExistence(timeout: 3))
        app.buttons["出现占比"].tap()
        app.buttons["重置"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "查看")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["筛选条件"].waitForNonExistence(timeout: 3))
        let cell = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'cond-'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        cell.press(forDuration: 1.2)
        let star = app.buttons["收藏"].exists ? app.buttons["收藏"] : app.buttons["取消收藏"]
        XCTAssertTrue(star.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["看分析"].exists && app.buttons["复制号码"].exists)
        app.buttons["看分析"].tap()
        XCTAssertTrue(app.staticTexts["出现记录"].waitForExistence(timeout: 3))
        app.tabBars.buttons["条件"].tap()
        XCTAssertTrue(cell.waitForExistence(timeout: 3))
        cell.tap()
        XCTAssertTrue(app.staticTexts["出现记录"].waitForExistence(timeout: 3))
    }

    /// 分析页：切二串，用号码键盘换号码，统计组合后号码球跟着变
    @MainActor func testAnalysisKeypadChangesNumbers() {
        let app = launch("ana")
        XCTAssertTrue(app.buttons["二串"].waitForExistence(timeout: 5))
        app.buttons["二串"].tap()
        let ball = app.buttons["07"].firstMatch
        XCTAssertTrue(ball.waitForExistence(timeout: 3))
        ball.tap()
        XCTAssertTrue(app.staticTexts["选择号码"].waitForExistence(timeout: 3))
        app.buttons["13"].firstMatch.tap()
        app.buttons["21"].firstMatch.tap()
        app.buttons["统计组合"].tap()
        XCTAssertTrue(app.staticTexts["选择号码"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["13"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["21"].exists)
        XCTAssertFalse(app.buttons["07"].exists)
    }

    /// 看尾数条件时点号码球，回到条件页的尾数网格
    @MainActor func testTailBallReturnsToTailGrid() {
        let app = launch("anatail")
        let ball = app.buttons["尾3"]
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        ball.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tail-37"].waitForExistence(timeout: 3))
    }
}
