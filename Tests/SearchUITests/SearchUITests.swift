import XCTest

final class SearchUITests: XCTestCase {
    func testSearchSheetResizesAndKeepsHistoryAccessible() {
        let app = XCUIApplication()
        app.launchArguments = ["-hasCompletedIntroduction", "YES", "-AppleLanguages", "(pt-BR)",
                               "-AppleLocale", "pt_BR"]
        app.launch()

        let open = app.buttons["open-map-search"]
        XCTAssertTrue(open.waitForExistence(timeout: 35))
        open.tap()

        let field = app.textFields["map-search-field"]
        let keyboard = app.keyboards.firstMatch
        let list = app.descendants(matching: .any)["map-search-list"].firstMatch
        let close = app.buttons["Fechar busca"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        XCTAssertTrue(close.isHittable)
        XCTAssertTrue(app.staticTexts["Recentes"].exists)
        XCTAssertTrue(app.staticTexts["Café da Praça"].exists)
        XCTAssertLessThanOrEqual(list.frame.maxY, keyboard.frame.minY + 2)
        let openHeight = list.frame.height
        capture("busca-teclado-aberto")

        field.typeText("\n")
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 8), .completed)
        XCTAssertTrue(field.isHittable)
        XCTAssertTrue(close.isHittable)
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            list.frame.height > openHeight
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed)
        capture("busca-teclado-recolhido")

        XCTAssertTrue(app.staticTexts["Café · Centro · Fortaleza"].exists)
        XCTAssertTrue(app.staticTexts["Café · Centro · Sobral"].exists)
        for _ in 0..<8 {
            if app.staticTexts["Destino legado"].isHittable { break }
            list.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["Anteriores"].exists)
        XCTAssertTrue(app.staticTexts["Destino legado"].isHittable)
        XCTAssertFalse(app.staticTexts["Fora do limite"].exists)
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

