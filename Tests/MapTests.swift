import XCTest

final class MapTests: XCTestCase {
    func testCameraDuringSimulatedDrive() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-motion-probe")
        app.launch()
        XCTAssertTrue(app.buttons["Encerrar navegação"].waitForExistence(timeout: 45))
        for checkpoint in 1...7 {
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            XCTAssertTrue(app.buttons["Encerrar navegação"].exists)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "drive-\(checkpoint)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
