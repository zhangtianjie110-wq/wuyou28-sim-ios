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

    @MainActor func testSimulationEditRejectsCompletedRounds() {
        let app = launch("simedit")
        let save = app.buttons["保存"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let custom = app.buttons.matching(identifier: "其他")
        XCTAssertEqual(custom.count, 2)
        custom.element(boundBy: 1).tap()
        let rounds = app.textFields["输入轮数"]
        XCTAssertTrue(rounds.waitForExistence(timeout: 3))
        rounds.tap()
        rounds.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "12")
        XCTAssertEqual(rounds.value as? String, "12")
        save.tap()
        XCTAssertTrue(app.staticTexts["轮数要大于 12，最多 1000"].waitForExistence(timeout: 3))
        XCTAssertTrue(save.exists)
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
        for (scene, option) in [("period", "50"), ("count", "0")] {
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
}
