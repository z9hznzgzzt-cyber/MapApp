import XCTest

final class MapTests: XCTestCase {
    func testCameraDuringSimulatedDrive() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-motion-probe")
        app.launch()
        let search = app.textFields["Buscar no mapa"]
        XCTAssertTrue(search.waitForExistence(timeout: 60))
        search.tap()
        search.typeText("Apple Park Cupertino")
        let result = app.buttons.matching(identifier: "search-result").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40))
        result.tap()
        let go = app.buttons["Ir"]
        XCTAssertTrue(go.waitForExistence(timeout: 10))
        go.tap()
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
