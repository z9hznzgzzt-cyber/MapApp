import XCTest
final class MapTests: XCTestCase {
    func testSettingsAndHistory() {
        let app = XCUIApplication()
        app.launch()
        let settings = app.buttons["Configurações"]
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        XCTAssertTrue(app.switches["Guia de voz"].waitForExistence(timeout: 10))
        app.buttons["Concluir"].tap()
        app.textFields["Buscar no mapa"].tap()
        XCTAssertTrue(app.staticTexts["Histórico"].waitForExistence(timeout: 10))
    }
}