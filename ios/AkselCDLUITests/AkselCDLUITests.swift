import XCTest

final class AkselCDLUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func tapWhenReachable(_ element: XCUIElement,
                                  in app: XCUIApplication,
                                  timeout: TimeInterval = 8,
                                  file: StaticString = #filePath,
                                  line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        var settledFrame: CGRect? = nil
        while Date() < deadline {
            if element.exists {
                if element.isHittable {
                    let frame = element.frame
                    if settledFrame == frame {
                        element.tap()
                        return
                    }
                    settledFrame = frame
                } else {
                    settledFrame = nil
                    app.swipeUp()
                }
            } else {
                settledFrame = nil
                app.swipeUp()
            }
            usleep(300_000)
        }
        XCTFail("Control did not become reachable: \(element.identifier)", file: file, line: line)
    }

    private func labelExists(_ needle: String, in app: XCUIApplication,
                             timeout: TimeInterval = 4) -> Bool {
        let pred = NSPredicate(format: "label CONTAINS %@", needle)
        return app.staticTexts.containing(pred).firstMatch.waitForExistence(timeout: timeout)
    }

    func testMockExamNavigationReviewAndSubmit() throws {
        let app = XCUIApplication()
        app.launch()

        let start = app.buttons["setup_start"]
        if start.waitForExistence(timeout: 6) {
            tapWhenReachable(start, in: app)
        }
        let skip = app.buttons["skip_diagnostic"]
        if skip.waitForExistence(timeout: 3) {
            skip.tap()
        }

        tapWhenReachable(app.buttons["home_full_mock"], in: app, timeout: 8)
        if !app.buttons["exam_grid"].waitForExistence(timeout: 8) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways
            add(shot)
            let texts = app.staticTexts.allElementsBoundByIndex.prefix(24).map { $0.label }.joined(separator: " | ")
            let buttons = app.buttons.allElementsBoundByIndex.prefix(24).map {
                $0.identifier.isEmpty ? $0.label : $0.identifier
            }.joined(separator: " | ")
            let home = app.buttons["home_full_mock"]
            XCTFail("exam_grid missing after Full mock tap. homeFrame=\(home.frame) homeHittable=\(home.isHittable) window=\(app.windows.firstMatch.frame) texts=[\(texts)] buttons=[\(buttons)]")
        }
        XCTAssertTrue(app.buttons["exam_flag"].exists)
        XCTAssertTrue(app.buttons["exam_back"].exists)
        XCTAssertTrue(app.buttons["exam_review"].exists)
        XCTAssertTrue(app.buttons["exam_next"].exists)

        app.buttons["exam_flag"].tap()
        tapWhenReachable(app.buttons["option_0"], in: app, timeout: 5)
        XCTAssertTrue(labelExists("· 1 answered", in: app))

        tapWhenReachable(app.buttons["exam_next"], in: app, timeout: 5)
        XCTAssertTrue(labelExists("Question 2 of 50", in: app))
        tapWhenReachable(app.buttons["exam_back"], in: app, timeout: 5)
        XCTAssertTrue(labelExists("Question 1 of 50", in: app))

        tapWhenReachable(app.buttons["exam_grid"], in: app, timeout: 5)
        tapWhenReachable(app.buttons["grid_question_50"], in: app, timeout: 8)
        XCTAssertTrue(labelExists("Question 50 of 50", in: app))

        tapWhenReachable(app.buttons["exam_review"], in: app, timeout: 5)
        XCTAssertTrue(app.staticTexts["Review before submitting"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["exam_submit"].waitForExistence(timeout: 5))
        tapWhenReachable(app.buttons["exam_submit"], in: app, timeout: 8)
        XCTAssertTrue(app.staticTexts["Exam Report"].waitForExistence(timeout: 8))
    }
}
