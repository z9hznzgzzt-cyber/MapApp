import XCTest
final class MapTests: XCTestCase {
    func testSearchAndHistorySelections() {
        let app = XCUIApplication()
        app.launch()
        let search = app.textFields["Buscar no mapa"]
        XCTAssertTrue(search.waitForExistence(timeout: 50))
        search.tap()
        search.typeText("Apple Park Cupertino")
        let result = app.buttons.matching(identifier: "search-result").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40))
        result.tap()
        let go = app.buttons["Ir"]
        XCTAssertTrue(go.waitForExistence(timeout: 10))
        go.tap()
        let stop = app.buttons["Encerrar navegação"]
        XCTAssertTrue(stop.waitForExistence(timeout: 45))
        stop.tap()
        app.buttons["Fechar local selecionado"].tap()
        search.tap()
        let recent = app.buttons.matching(identifier: "recent-destination").firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 10))
        recent.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 45))
    }
}