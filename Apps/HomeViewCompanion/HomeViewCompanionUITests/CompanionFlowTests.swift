import XCTest

final class CompanionFlowTests: XCTestCase {
    private var app: XCUIApplication!
    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        let preservesRooms = ["testBathroomLightsAndPersistence", "testHomeTitleCollapsesAndExpands", "testHomeDashboardBottomEdgeAndPills", "testExpandedMenuScrollDismissalAndContrast", "testToolbarRepeatedOpenDismissAndRoomNavigation", "testHomeSettingsAndMenuAppearance", "testImportedWallpaperBlurPreviewAndPersistence", "testWallpaperSelectionCancelAndPersistence"].contains { name.contains($0) }
        app.launchArguments = preservesRooms ? ["--ui-test-seed-bedrooms", "--ui-test-seed-bathroom"] : ["--reset-ui-test-data", "--ui-test-use-sample-photo"]
        app.launch()
    }
    private func openDemoMapping() {
        app.buttons["toolbar-add-room"].tap()
        let next = app.buttons["continue-to-mapping"]
        for _ in 0..<4 { if next.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(app.buttons["accessory-0"].waitForExistence(timeout: 8))
    }
    func testDragMapPartialSaveAndPersistence() {
        openDemoMapping()
        let light = app.buttons["accessory-0"]
        light.tap()
        XCTAssertTrue(app.staticTexts["mapping-feedback"].label.contains("Simulated blink"))
        print("Drag source frame: \(light.frame); destination: \(app.buttons["fixture-pin-0"].frame)")
        light.press(forDuration: 0.8, thenDragTo: app.buttons["fixture-pin-0"])
        print("After drag: \(app.staticTexts["mapping-feedback"].label)")
        XCTAssertTrue(app.staticTexts["1/4 linked"].waitForExistence(timeout: 6))
        app.buttons["accessory-1"].tap()
        app.buttons["fixture-pin-1"].tap()
        XCTAssertTrue(app.staticTexts["2/4 linked"].waitForExistence(timeout: 4))
        app.buttons["finish-mapping"].tap()
        XCTAssertTrue(app.buttons["save-room"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.switches["automatic-homeview"].value as? String, "1")
        let field = app.textFields["room-name"]
        field.tap()
        let existing = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) + "Prototype bedroom")
        app.buttons["save-room"].tap()
        let card = app.buttons["saved-room-Prototype bedroom"]
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        let savedBulb = app.buttons["dashboard-toggle-saved-room-Prototype bedroom"]
        savedBulb.tap()
        XCTAssertEqual(savedBulb.value as? String, "Off")
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertEqual(savedBulb.value as? String, "Off")
        card.tap()
        XCTAssertTrue(app.buttons["edit-room-mapping"].waitForExistence(timeout: 5))
        app.buttons["edit-room-mapping"].tap()
        XCTAssertTrue(app.staticTexts["2/4 linked"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Saved room with partial hardware mapping"; screenshot.lifetime = .keepAlways
        add(screenshot)
    }
    func testHomeSettingsAndMenuAppearance() {
        XCTAssertTrue(app.buttons["Rooms and Home Settings"].waitForExistence(timeout: 8))
        app.buttons["Rooms and Home Settings"].tap()
        XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 4))
        let menu = XCTAttachment(screenshot: app.screenshot())
        menu.name = "Neutral Home menu"; menu.lifetime = .keepAlways; add(menu)
        app.buttons["Home Settings"].tap()
        XCTAssertTrue(app.navigationBars["Home Settings"].waitForExistence(timeout: 4))
        let settings = XCTAttachment(screenshot: app.screenshot())
        settings.name = "System appearance Home Settings"; settings.lifetime = .keepAlways; add(settings)
        app.buttons["Close Home Settings"].tap()
        XCTAssertTrue(app.buttons["Rooms and Home Settings"].waitForExistence(timeout: 4))
    }

    func testHomeRoomControlsAndTabs() {
        XCTAssertTrue(app.staticTexts["home-title"].waitForExistence(timeout: 8))
        let dashboardBulb = app.buttons["dashboard-toggle-open-demo-room"]
        XCTAssertEqual(dashboardBulb.value as? String, "On")
        dashboardBulb.tap()
        XCTAssertEqual(dashboardBulb.value as? String, "Off")
        XCTAssertTrue(app.staticTexts["home-title"].exists)
        dashboardBulb.tap()
        XCTAssertEqual(dashboardBulb.value as? String, "On")
        app.buttons["open-demo-room"].tap()
        let light = app.buttons["room-light-0"]
        for _ in 0..<3 { if light.isHittable { break }; app.swipeUp() }
        XCTAssertEqual(light.value as? String, "On")
        light.tap()
        XCTAssertEqual(light.value as? String, "Off")
        light.tap()
        XCTAssertEqual(light.value as? String, "On")
        let all = app.buttons["room-toggle-lights"]
        XCTAssertTrue(all.isHittable)
        all.tap()
        XCTAssertEqual(light.value as? String, "Off")
        all.tap()
        XCTAssertEqual(light.value as? String, "On")
        XCTAssertEqual(app.tabBars.count, 0)

    }

    func testWallpaperSelectionCancelAndPersistence() {
        func openSettings() {
            app.buttons["Rooms and Home Settings"].tap()
            app.buttons["Home Settings"].tap()
            XCTAssertTrue(app.buttons["choose-wallpaper"].waitForExistence(timeout: 5))
        }
        openSettings()
        app.buttons["choose-wallpaper"].tap()
        app.buttons["wallpaper-sky"].tap()
        XCTAssertTrue(app.buttons["set-wallpaper"].waitForExistence(timeout: 4))
        app.buttons["set-wallpaper"].tap()
        XCTAssertTrue(app.buttons["Preview current wallpaper"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Preview current wallpaper"].isHittable)
        XCTAssertEqual(app.buttons["Preview current wallpaper"].value as? String, "Sky")
        app.buttons["Close Home Settings"].tap()
        app.terminate(); app.launchArguments = []; app.launch()
        openSettings()
        XCTAssertEqual(app.buttons["Preview current wallpaper"].value as? String, "Sky")
        app.buttons["choose-wallpaper"].tap()
        app.buttons["wallpaper-meadow"].tap()
        app.buttons["Cancel wallpaper preview"].tap()
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertEqual(app.buttons["Preview current wallpaper"].value as? String, "Sky")
        app.buttons["choose-wallpaper"].tap()
        app.buttons["wallpaper-meadow"].tap()
        app.buttons["set-wallpaper"].tap()
    }

    func testHomeDashboardBottomEdgeAndPills() {
        let scroll = app.scrollViews["home-room-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 8))
        XCTAssertEqual(scroll.frame.maxY, app.frame.maxY, accuracy: 2)
        let lights = app.buttons["lights-category"]
        XCTAssertTrue(lights.exists)
        XCTAssertGreaterThanOrEqual(lights.frame.height, 54)
        XCTAssertLessThanOrEqual(lights.frame.height, 58)
        let initial = XCTAttachment(screenshot: app.screenshot()); initial.name = "Dashboard reaches bottom edge"; initial.lifetime = .keepAlways; add(initial)
        let bathroom = app.buttons["saved-room-Bathroom 1"]
        for _ in 0..<5 {
            if bathroom.frame.maxY < app.frame.maxY - 16 && bathroom.frame.minY > 90 { break }
            app.swipeUp()
        }
        XCTAssertTrue(bathroom.isHittable)
        print("Bottom scroll frame: \(scroll.frame); bathroom frame: \(bathroom.frame); screen: \(app.frame)")
        let bottom = XCTAttachment(screenshot: app.screenshot()); bottom.name = "Full bathroom card after scrolling"; bottom.lifetime = .keepAlways; add(bottom)
        XCTAssertLessThan(bathroom.frame.maxY, app.frame.maxY - 16)
    }

    func testHomeTitleCollapsesAndExpands() {
        let title = app.staticTexts["home-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.value as? String, "Expanded")
        let expandedY = title.frame.minY
        let pill = app.buttons["Rooms and Home Settings"]
        let initialPillX = pill.frame.midX
        XCTAssertGreaterThan(initialPillX, app.frame.width * 0.8)
        let before = XCTAttachment(screenshot: app.screenshot()); before.name = "Home title expanded"; before.lifetime = .keepAlways; add(before)
        app.swipeUp()
        let compact = NSPredicate(format: "value == %@", "Compact")
        expectation(for: compact, evaluatedWith: title)
        waitForExpectations(timeout: 5)
        XCTAssertLessThan(title.frame.minY, expandedY - 25)
        XCTAssertTrue(pill.exists)
        XCTAssertEqual(pill.frame.midX, initialPillX, accuracy: 2)
        let after = XCTAttachment(screenshot: app.screenshot()); after.name = "Home title compact"; after.lifetime = .keepAlways; add(after)
        for _ in 0..<5 {
            if title.value as? String == "Expanded" { break }
            app.swipeDown()
        }
        let expanded = NSPredicate(format: "value == %@", "Expanded")
        expectation(for: expanded, evaluatedWith: title)
        waitForExpectations(timeout: 5)
        XCTAssertGreaterThan(title.frame.minY, expandedY - 3)
    }

    func testBathroomLightsAndPersistence() {
        func openBathroom() {
            let bathroom = app.buttons["saved-room-Bathroom 1"]
            XCTAssertTrue(bathroom.waitForExistence(timeout: 8))
            for _ in 0..<5 {
                if bathroom.frame.midY < app.frame.height - 120 && bathroom.frame.minY > 120 { break }
                app.swipeUp()
            }
            XCTAssertTrue(bathroom.isHittable)
            bathroom.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45)).tap()
            XCTAssertTrue(app.buttons["room-light-0"].waitForExistence(timeout: 5))
        }
        openBathroom()
        let all = app.buttons["room-toggle-lights"]
        if all.value as? String != "3 of 3 on" {
            if all.value as? String != "0 of 3 on" { all.tap() }
            all.tap()
        }
        XCTAssertTrue(app.buttons["room-light-2"].exists)
        XCTAssertFalse(app.buttons["room-light-3"].exists)
        app.buttons["room-light-1"].tap()
        XCTAssertEqual(app.buttons["room-light-1"].value as? String, "Off")
        XCTAssertEqual(app.buttons["room-light-0"].value as? String, "On")
        XCTAssertEqual(app.buttons["room-light-2"].value as? String, "On")
        app.buttons["room-toggle-lights"].tap()
        XCTAssertEqual(app.buttons["room-light-0"].value as? String, "Off")
        app.terminate(); app.launchArguments = []; app.launch()
        openBathroom()
        XCTAssertEqual(app.buttons["room-light-0"].value as? String, "Off")
        XCTAssertEqual(app.buttons["room-light-1"].value as? String, "Off")
        app.buttons["room-toggle-lights"].tap()
        XCTAssertEqual(app.buttons["room-light-0"].value as? String, "On")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Bathroom 1 from HomeView"; shot.lifetime = .keepAlways; add(shot)
    }

    func testPillAppearanceAndMotionOnLightDarkWallpapers() {
        for tone in ["light", "dark"] {
            for blurred in [false, true] {
                app.terminate()
                app.launchArguments = ["--reset-ui-test-data", "--ui-test-seed-bedrooms", "--ui-test-wallpaper-tone=\(tone)"]
                if blurred { app.launchArguments.append("--ui-test-wallpaper-blurred") }
                app.launch()
                let trigger = app.buttons["Rooms and Home Settings"]
                XCTAssertTrue(trigger.waitForExistence(timeout: 8))
                let name = "\(tone)-\(blurred ? "blurred" : "sharp")"
                func capture(_ suffix: String) {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "Pill \(name) \(suffix)"; shot.lifetime = .keepAlways; add(shot)
                }
                capture("closed")
                for index in 0..<2 {
                    trigger.tap()
                    XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 5))
                    Thread.sleep(forTimeInterval: 0.35)
                    if index == 0 { capture("expanded") }
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)).tap()
                    XCTAssertTrue(trigger.waitForExistence(timeout: 5))
                    Thread.sleep(forTimeInterval: 0.35)
                }
                capture("dismissed")
            }
        }
    }

    func testExpandedMenuScrollDismissalAndContrast() {
        let trigger = app.buttons["home-toolbar-menu"]
        XCTAssertTrue(trigger.waitForExistence(timeout: 8))
        trigger.tap()
        XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 5))
        let top = XCTAttachment(screenshot: app.screenshot()); top.name = "Adaptive menu at top"; top.lifetime = .keepAlways; add(top)
        app.swipeUp()
        XCTAssertTrue(trigger.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Home Settings"].exists)
        app.swipeUp()
        let title = app.staticTexts["home-title"]
        expectation(for: NSPredicate(format: "value == %@", "Compact"), evaluatedWith: title)
        waitForExpectations(timeout: 5)
        for direction in ["up", "down"] {
            trigger.tap()
            XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 5))
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Adaptive menu over scrolled content before \(direction) swipe"; shot.lifetime = .keepAlways; add(shot)
            if direction == "up" { app.swipeUp() } else { app.swipeDown() }
            XCTAssertTrue(trigger.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Home Settings"].exists)
        }
        trigger.tap()
        XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 5))
        app.buttons["Home Settings"].tap()
        XCTAssertTrue(app.navigationBars["Home Settings"].waitForExistence(timeout: 5))
    }

    func testToolbarRepeatedOpenDismissAndRoomNavigation() {
        let trigger = app.buttons["Rooms and Home Settings"]
        XCTAssertTrue(trigger.waitForExistence(timeout: 8))
        let closed = XCTAttachment(screenshot: app.screenshot()); closed.name = "Restored capsule before opening"; closed.lifetime = .keepAlways; add(closed)
        for index in 0..<3 {
            XCTAssertTrue(trigger.waitForExistence(timeout: 5))
            trigger.tap()
            XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 5))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4)).tap()
            XCTAssertTrue(trigger.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Home Settings"].exists)
            if index == 0 {
                let closed = XCTAttachment(screenshot: app.screenshot()); closed.name = "Restored capsule after closing"; closed.lifetime = .keepAlways; add(closed)
            }
        }
        trigger.tap()
        XCTAssertTrue(app.buttons["Home Settings"].waitForExistence(timeout: 5))
        app.buttons["Bedroom 2"].tap()
        XCTAssertTrue(app.buttons["edit-room-mapping"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home-toolbar-menu"].isHittable)
    }

    func testImportedWallpaperBlurPreviewAndPersistence() {
        app.terminate()
        app.launchArguments += ["--ui-test-import-photo"]
        app.launch()
        func openSettings() {
            app.buttons["Rooms and Home Settings"].tap()
            app.buttons["Home Settings"].tap()
            XCTAssertTrue(app.buttons["choose-wallpaper"].waitForExistence(timeout: 5))
        }
        openSettings()
        app.buttons["choose-wallpaper"].tap()
        app.buttons["wallpaper-import"].tap()
        let blur = app.buttons["wallpaper-blur"]
        XCTAssertTrue(blur.waitForExistence(timeout: 5))
        XCTAssertEqual(blur.value as? String, "Off")
        let cancel = app.buttons["Cancel wallpaper preview"], confirm = app.buttons["set-wallpaper"]
        XCTAssertGreaterThan(cancel.frame.maxY, app.frame.maxY - 30)
        XCTAssertGreaterThan(confirm.frame.maxY, app.frame.maxY - 30)
        XCTAssertEqual(cancel.frame.midY, confirm.frame.midY, accuracy: 2)
        XCTAssertEqual(blur.frame.midY, confirm.frame.midY, accuracy: 2)
        let sharp = XCTAttachment(screenshot: app.screenshot()); sharp.name = "Imported wallpaper sharp"; sharp.lifetime = .keepAlways; add(sharp)
        blur.tap()
        XCTAssertEqual(blur.value as? String, "On")
        let blurred = XCTAttachment(screenshot: app.screenshot()); blurred.name = "Imported wallpaper blurred"; blurred.lifetime = .keepAlways; add(blurred)
        app.buttons["set-wallpaper"].tap()
        XCTAssertTrue(app.buttons["Preview current wallpaper"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Preview current wallpaper"].isHittable)
        XCTAssertEqual(app.buttons["Preview current wallpaper"].value as? String, "Custom photo, blurred")
        let current = XCTAttachment(screenshot: app.screenshot()); current.name = "Wallpaper confirmed in Home Settings"; current.lifetime = .keepAlways; add(current)
        app.terminate(); app.launchArguments = []; app.launch()
        openSettings()
        XCTAssertEqual(app.buttons["Preview current wallpaper"].value as? String, "Custom photo, blurred")
        app.buttons["Preview current wallpaper"].tap()
        XCTAssertTrue(blur.waitForExistence(timeout: 5))
        XCTAssertEqual(blur.value as? String, "On")
        blur.tap()
        app.buttons["Cancel wallpaper preview"].tap()
        XCTAssertEqual(app.buttons["Preview current wallpaper"].value as? String, "Custom photo, blurred")
    }

    func testBothBedroomSamplesAndIndependentLights() {
        app.terminate()
        app.launchArguments += ["--ui-test-seed-bedrooms"]
        app.launch()
        let first = app.buttons["saved-room-Bedroom 1"]
        let second = app.buttons["saved-room-Bedroom 2"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(second.exists)
        XCTAssertLessThan(first.frame.minY, second.frame.minY)
        first.tap()
        XCTAssertTrue(app.buttons["room-light-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["room-light-1"].exists)
        XCTAssertFalse(app.buttons["room-light-2"].exists)
        let bulb = app.buttons["room-toggle-lights"]
        bulb.tap()
        XCTAssertEqual(app.buttons["room-light-0"].value as? String, "Off")
        XCTAssertEqual(app.buttons["room-light-1"].value as? String, "Off")
        bulb.tap()
        XCTAssertEqual(app.buttons["room-light-0"].value as? String, "On")
    }

    func testMarkCircleUndoAndCameraEntry() {
        app.buttons["toolbar-add-room"].tap()
        let canvas = app.otherElements["room-photo-canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.6)).tap()
        XCTAssertTrue(app.staticTexts["5 lights marked"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.segmentedControls["marking-tool"].exists)
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.65))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.82))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["6 lights marked"].waitForExistence(timeout: 4))
        app.buttons["Undo mark"].tap()
        XCTAssertTrue(app.staticTexts["5 lights marked"].exists)
    }
}
