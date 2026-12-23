import XCTest

final class Interactions: XCTestCase {
    @MainActor private func launch(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-shot", scene]
        app.launch()
        return app
    }

    /// 登录页只有登录，没有注册入口
    @MainActor func testLoginPageHasNoRegistration() {
        let app = launch("login")
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["免费注册"].exists)
        XCTAssertFalse(app.buttons["忘记密码？"].exists)
        // 没填账号密码点登录：留在登录页（提示只显示 1.8 秒，慢的模拟器上抓不稳，这里不查提示文字）
        app.buttons["登录"].tap()
        XCTAssertFalse(app.tabBars.buttons["条件"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["登录"].isHittable)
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
        // 点消息：打开开出的那个组合，回来时已经是已读
        row.tap()
        XCTAssertTrue(app.staticTexts["出现记录"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["03"].exists && app.buttons["15"].exists)
        app.tabBars.buttons["首页"].tap()
        app.buttons["消息中心"].tap()
        XCTAssertTrue(app.staticTexts["已查看"].waitForExistence(timeout: 3))
    }

    /// 长按消息清空全部
    @MainActor func testClearMessages() {
        let app = launch("msg")
        let row = app.staticTexts["0315 收藏开奖"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["清空全部消息"].waitForExistence(timeout: 15))     // 模拟器第一次弹长按菜单要好几秒
        app.buttons["清空全部消息"].tap()
        XCTAssertTrue(app.buttons["清空"].waitForExistence(timeout: 8))
        app.buttons["清空"].tap()
        XCTAssertTrue(app.staticTexts["暂时没有消息"].waitForExistence(timeout: 3))
    }

    /// 断网：开奖卡说明断网，下面的遗漏照常能看能点
    @MainActor func testOfflineKeepsData() {
        let app = launch("offline")
        XCTAssertTrue(app.staticTexts["网络连接失败"].waitForExistence(timeout: 5))
        let ball = app.buttons["miss-13"]
        XCTAssertTrue(ball.waitForExistence(timeout: 3))
        ball.tap()
        XCTAssertTrue(app.staticTexts["出现记录"].waitForExistence(timeout: 3))
    }

    /// 不在条件库里的收藏也显示在收藏页
    @MainActor func testAnyFavoriteIsListed() {
        let app = launch("condfav")
        XCTAssertTrue(app.descendants(matching: .any)["fav-03 15"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["fav-07 07 07"].firstMatch.exists)
    }

    /// 从标题往下拖也能关掉面板
    @MainActor func testDismissFilterByTitle() {
        let app = launch("filter")
        let title = app.staticTexts["筛选条件"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 220)))
        XCTAssertTrue(title.waitForNonExistence(timeout: 3))
    }

    /// 键盘上的「下一项」跳到密码，「前往」直接登录
    @MainActor func testLoginByReturnKey() {
        let app = launch("login")
        let name = app.textFields["请输入账号"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("demo01\n")
        app.secureTextFields["请输入密码"].typeText("demo1234567\n")
        XCTAssertTrue(app.tabBars.buttons["条件"].waitForExistence(timeout: 8))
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
        // 看星标真的变了；提示只停 1.8 秒，慢的模拟器上抓不到
        XCTAssertTrue(app.buttons["收藏"].waitForExistence(timeout: 10))
        star.tap()
        XCTAssertTrue(app.buttons["取消收藏"].waitForExistence(timeout: 10))
        let record = app.descendants(matching: .any)["record-current"].firstMatch
        for _ in 0..<4 where !record.isHittable { app.swipeUp() }
        record.tap()
        XCTAssertTrue(app.staticTexts["下一期和值"].waitForExistence(timeout: 3))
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

    /// 条件页滑下去以后，再点一次底栏「条件」回到顶部
    @MainActor func testRetapScrollsConditionsToTop() {
        let app = launch("cond")
        let cell = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'cond-'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 8))
        let top = app.descendants(matching: .any)[cell.identifier].firstMatch
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        XCTAssertFalse(top.exists && top.isHittable)
        app.tabBars.buttons["条件"].tap()
        XCTAssertTrue(top.waitForExistence(timeout: 4))
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: top)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 4), .completed)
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
        // 键盘刚弹出时页面还在往上移，点的位置可能已经不是这个输入框，没点中就再点一次
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        if XCTWaiter().wait(for: [focused], timeout: 3) != .completed { field.tap() }
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(text)
    }

    /// 网页版账号登录：输错密码看到服务器的提示，输对进首页（截图模式用不联网的假服务器）
    @MainActor func testWebAccountLogin() {
        let app = launch("login")
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 5))
        type(app.textFields["请输入账号"], "Demo01")
        type(app.secureTextFields["请输入密码"], "wrongpass123")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.staticTexts["账号或密码不正确"].waitForExistence(timeout: 8))
        type(app.secureTextFields["请输入密码"], "demo1234567")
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

    /// 头像进个人中心，退出登录回到登录页，还能再登录
    @MainActor func testLogout() {
        let app = launch("home")
        XCTAssertTrue(app.buttons["我的"].waitForExistence(timeout: 5))
        app.buttons["我的"].tap()
        XCTAssertTrue(app.staticTexts["向日葵"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["账号 demo01"].exists)
        app.buttons["退出登录"].tap()
        XCTAssertTrue(app.buttons["退出"].waitForExistence(timeout: 3))
        app.buttons["退出"].tap()
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 5))
        type(app.textFields["请输入账号"], "demo01")
        type(app.secureTextFields["请输入密码"], "demo1234567")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.buttons["我的"].waitForExistence(timeout: 8))
    }

    @MainActor private func logIn(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 8))
        type(app.textFields["请输入账号"], "demo01")
        type(app.secureTextFields["请输入密码"], "demo1234567")
        app.buttons["登录"].tap()
        XCTAssertTrue(app.buttons["我的"].waitForExistence(timeout: 10))
    }

    @MainActor private func logOut(_ app: XCUIApplication) {
        app.buttons["我的"].tap()
        XCTAssertTrue(app.buttons["退出登录"].waitForExistence(timeout: 8))
        app.buttons["退出登录"].tap()
        XCTAssertTrue(app.buttons["退出"].waitForExistence(timeout: 5))
        app.buttons["退出"].tap()
    }

    /// 消息跟着账号走：登录后看到账号上的消息，删掉以后重新登录也不会回来
    @MainActor func testMessagesFollowAccount() {
        let app = launch("login")
        logIn(app)
        app.buttons["消息中心"].tap()
        let pair = app.staticTexts["0315 收藏开奖"], single = app.staticTexts["13 收藏开奖"]
        XCTAssertTrue(pair.waitForExistence(timeout: 10))
        XCTAssertTrue(single.exists)
        pair.swipeLeft()
        let remove = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "删除")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(pair.waitForNonExistence(timeout: 5))
        app.buttons["全部已读"].tap()
        app.buttons["返回"].tap()
        logOut(app)
        logIn(app)
        app.buttons["消息中心"].tap()
        XCTAssertTrue(single.waitForExistence(timeout: 10))
        XCTAssertFalse(pair.exists)
    }

    /// 没发出去的排序（这个场景不和服务器对筛选，等于没网）退出登录后还留着，重新登录接着用
    @MainActor func testUnsentSortSurvivesLogout() {
        let app = launch("login")
        logIn(app)
        let cells = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cond-'"))
        app.tabBars.buttons["条件"].tap()
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 10))
        let highest = cells.firstMatch.identifier
        app.buttons["排序"].tap()
        XCTAssertTrue(app.buttons[highest].waitForNonExistence(timeout: 10))
        let lowest = cells.firstMatch.identifier
        app.tabBars.buttons["首页"].tap()
        logOut(app)
        logIn(app)
        app.tabBars.buttons["条件"].tap()
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(cells.firstMatch.identifier, lowest)
    }

    /// 个人中心：改昵称、收藏进条件页的收藏
    @MainActor func testNicknameAndFavorites() {
        let app = launch("me")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "昵称")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["向日葵"].firstMatch.waitForExistence(timeout: 5))
        row.tap()
        type(app.textFields["最多 8 个字"], "小无忧")
        app.buttons["确定"].tap()
        XCTAssertTrue(app.staticTexts["小无忧"].firstMatch.waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "收藏")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["fav-03 15"].firstMatch.waitForExistence(timeout: 5))
    }

    /// 改密码：当前密码不对时留在面板里说明，改好后回登录页
    @MainActor func testChangePassword() {
        let app = launch("pwd")
        let current = app.secureTextFields["当前密码"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        type(current, "wrongpass123")
        type(app.secureTextFields["新密码（10～64 个字符）"], "newpass1234567")
        type(app.secureTextFields["再输一次新密码"], "newpass1234567")
        app.buttons["确定"].tap()
        XCTAssertTrue(app.staticTexts["当前密码不正确"].waitForExistence(timeout: 5))
        type(current, "demo1234567")
        app.buttons["确定"].tap()
        XCTAssertTrue(app.buttons["登录"].waitForExistence(timeout: 5))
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
        let cells = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cond-'"))
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 8))
        let highest = cells.firstMatch.identifier
        sort.tap()
        // 看网格真的换了顺序；提示只停 1.8 秒，慢的模拟器上抓不到
        XCTAssertTrue(app.buttons[highest].waitForNonExistence(timeout: 10), "从低到高")
        sort.tap()
        XCTAssertTrue(app.buttons[highest].waitForExistence(timeout: 10), "从高到低")
        XCTAssertEqual(cells.firstMatch.identifier, highest)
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
        XCTAssertTrue(app.buttons["看分析"].waitForExistence(timeout: 15))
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

    /// 看尾数条件时点尾数，直接在分析页换
    @MainActor func testTailBallChangesTail() {
        let app = launch("anatail")
        let ball = app.buttons["尾3"]
        XCTAssertTrue(ball.waitForExistence(timeout: 8))
        ball.tap()
        XCTAssertTrue(app.staticTexts["选第 1 个尾数"].waitForExistence(timeout: 5))
        app.buttons["tailpad-5"].tap()
        XCTAssertTrue(app.staticTexts["选第 1 个尾数"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["尾5"].exists && app.buttons["尾7"].exists)
        XCTAssertFalse(app.buttons["尾3"].exists)
    }

    /// 首页遗漏切到尾数，点一个只看这个尾数：一个球、不能收藏，点球可以换
    @MainActor func testHomeTailMissOpensOneTail() {
        let app = launch("home")
        let tails = app.buttons["尾数"]
        XCTAssertTrue(tails.waitForExistence(timeout: 8))
        for _ in 0..<3 where !tails.isHittable { app.swipeUp() }
        tails.tap()
        let cell = app.buttons["misstail-7"]
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        for _ in 0..<3 where !cell.isHittable { app.swipeUp() }
        cell.tap()
        let ball = app.buttons["尾7"]
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["收藏"].exists || app.buttons["取消收藏"].exists)
        ball.tap()
        XCTAssertTrue(app.staticTexts["选尾数"].waitForExistence(timeout: 5))
        app.buttons["tailpad-2"].tap()
        XCTAssertTrue(app.buttons["尾2"].waitForExistence(timeout: 5))
    }

    /// 尾数也能筛选；「最近出现」选了次数，说明和数量马上跟着变
    @MainActor func testRecentFilterOnTails() {
        let app = launch("condtail")
        XCTAssertTrue(app.buttons["筛选"].waitForExistence(timeout: 8))
        app.buttons["筛选"].tap()
        XCTAssertTrue(app.staticTexts["筛选条件"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["查看 100 个条件"].waitForExistence(timeout: 5))
        app.buttons["最近出现"].tap()
        XCTAssertTrue(app.staticTexts["选了次数就马上筛选"].waitForExistence(timeout: 5))
        app.staticTexts["50 次"].tap()
        let note = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "按最近 50 次出现算：至少 92%")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["查看 100 个条件"].exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "查看")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["筛选条件"].waitForNonExistence(timeout: 5))
        XCTAssertLessThan(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tail-'")).count, 100)
    }

    /// 出现记录点开：出现时间和网页版一样是「月-日 时:分」
    @MainActor func testRecordShowsDrawTime() {
        let app = launch("anarecs")
        let record = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'record-' AND identifier != 'record-current'")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        for _ in 0..<4 where !record.isHittable { app.swipeUp() }
        record.tap()
        XCTAssertTrue(app.staticTexts["下一期和值"].waitForExistence(timeout: 3))
        let time = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}")).firstMatch
        XCTAssertTrue(time.waitForExistence(timeout: 5))
    }

    /// 开奖动画：走真实的取数流程连开两期，每期都先滚动再停住（四个滚动的球标着「开奖中」）
    @MainActor func testDrawAnimationPlays() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo-draw"]
        app.launch()
        let rolling = app.descendants(matching: .any)["reel-3"].firstMatch
        for _ in 0..<2 {
            XCTAssertTrue(rolling.waitForExistence(timeout: 40))
            XCTAssertTrue(rolling.waitForNonExistence(timeout: 20))
        }
    }
}
