//
//  JARVISTests.swift
//  JARVISTests
//
//  Created by Arnav Verma on 17/12/26.
//

import Testing
@testable import JARVIS

struct JARVISTests {

    @Test func explicitScreenRequestsCaptureAFrame() async throws {
        #expect(ScreenCaptureManager.requestNeedsScreenshot(
            "Inspect my current screen and list visible apps."
        ))
        #expect(ScreenCaptureManager.requestNeedsScreenshot(
            "Tell me what applications are visible."
        ))
        #expect(!ScreenCaptureManager.requestNeedsScreenshot(
            "Open Notes and create a new note."
        ))
    }

}
