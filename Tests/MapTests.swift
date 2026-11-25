import CoreLocation
import XCTest

final class MapTests: XCTestCase {
    private let fixture = CLLocation(latitude: 37.3317, longitude: -122.0301)

    private struct Camera {
        let center: CLLocation
        let fix: CLLocation
        let screenOffset: Double
        let nativeMode: Double

        init?(_ text: String) {
            let parts = text.split(separator: "|").compactMap { Double($0) }
            guard parts.count == 7 else { return nil }
            center = CLLocation(latitude: parts[0], longitude: parts[1])
            fix = CLLocation(latitude: parts[2], longitude: parts[3])
            screenOffset = hypot(parts[4], parts[5])
            nativeMode = parts[6]
        }
    }

    func testLocationAtLaunchAfterPanAndAtTripStart() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-camera-probe")
        app.launch()
        let probe = app.staticTexts["camera-probe"]
        XCTAssertTrue(probe.waitForExistence(timeout: 60))
        try assertCentered(probe, step: "app launch")

        let recenter = app.buttons["Seguir minha localização"]
        dragMap(app)
        XCTAssertTrue(recenter.waitForExistence(timeout: 3))
        recenter.tap()
        try assertCentered(probe, step: "manual recenter after drag")

        dragMap(app)
        XCTAssertTrue(recenter.waitForExistence(timeout: 3))
        try assertCentered(probe, step: "automatic recenter after drag", timeout: 14)

        let search = app.textFields["Buscar no mapa"]
        search.tap()
        search.typeText("Apple Park Cupertino")
        let result = app.buttons.matching(identifier: "search-result").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40))
        result.tap()
        let go = app.buttons["Ir"]
        XCTAssertTrue(go.waitForExistence(timeout: 10))
        let away = NSPredicate { _, _ in
            guard let camera = Camera(probe.label) else { return false }
            return camera.center.distance(from: self.fixture) > 500
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: away, object: nil)], timeout: 8), .completed)
        go.tap()
        XCTAssertTrue(app.buttons["Encerrar navegação"].waitForExistence(timeout: 45))
        try assertCentered(probe, step: "start navigation from a distant POI")
    }

    private func dragMap(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.44))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.44))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func assertCentered(_ probe: XCUIElement, step: String, timeout: TimeInterval = 10) throws {
        let centered = NSPredicate { _, _ in
            guard let camera = Camera(probe.label) else { return false }
            return camera.fix.distance(from: self.fixture) <= 10 &&
                camera.center.distance(from: camera.fix) <= 15 && camera.nativeMode == 1
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: centered, object: nil)],
                                      timeout: timeout), .completed, "\(step) probe: \(probe.label)")
        RunLoop.current.run(until: Date().addingTimeInterval(1.4))
        let camera = try XCTUnwrap(Camera(probe.label), "\(step) probe: \(probe.label)")
        XCTAssertLessThanOrEqual(camera.center.distance(from: camera.fix), 15, "\(step) after settling")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "camera-" + step.replacingOccurrences(of: " ", with: "-")
        shot.lifetime = .keepAlways
        add(shot)
        print("CAMERA_CHECK \(step): center distance \(camera.center.distance(from: camera.fix)) m, screen offset \(camera.screenOffset) pt")
    }
}
