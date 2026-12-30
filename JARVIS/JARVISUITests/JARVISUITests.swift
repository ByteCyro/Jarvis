//
//  JARVISUITests.swift
//  JARVISUITests
//
//  Created by Arnav Verma on 17/12/26.
//

import Testing
import XCUIAutomation

@MainActor
struct JARVISUITests {
    let app = XCUIApplication()

    init() {
        // UI tests must launch the application that they test.
        app.launchArguments.append("-ui-testing")
        app.launch()
    }

    @Test func dashboardCanSwitchOperatingModes() {
        app.activate()
        let dashboardWindow = app.windows.firstMatch
        if !dashboardWindow.waitForExistence(timeout: 2) {
            app.menuBars.menuBarItems["File"].menus.menuItems["New Window"].click()
        }
        #expect(dashboardWindow.waitForExistence(timeout: 10))
        #expect(dashboardWindow.staticTexts["jarvis-brand"].exists)
        #expect(dashboardWindow.buttons["mode-assistant"].exists)

        let developerMode = dashboardWindow.buttons["mode-developer"]
        #expect(developerMode.waitForExistence(timeout: 5))
        developerMode.click()

        #expect(dashboardWindow.staticTexts["DEVELOPER MODE"].waitForExistence(timeout: 5))
    }

    @Test func screenShareControlAppearsInChat() {
        app.activate()
        let dashboardWindow = app.windows.firstMatch
        if !dashboardWindow.waitForExistence(timeout: 2) {
            app.menuBars.menuBarItems["File"].menus.menuItems["New Window"].click()
        }
        #expect(dashboardWindow.waitForExistence(timeout: 10))
        let openChat = dashboardWindow.buttons["open-jarvis-chat"]
        #expect(openChat.waitForExistence(timeout: 5))
        openChat.click()

        let shareScreen = dashboardWindow.buttons["share-screen"]
        #expect(shareScreen.waitForExistence(timeout: 5))
    }

}
