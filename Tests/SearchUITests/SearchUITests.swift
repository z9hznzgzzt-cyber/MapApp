import XCTest

final class SearchUITests: XCTestCase {
    func testSearchSheetResizesAndKeepsHistoryAccessible() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hasCompletedIntroduction", "YES", "-AppleLanguages", "(pt-BR)",
                               "-AppleLocale", "pt_BR"]
        app.launch()

        let open = app.buttons["open-map-search"]
        XCTAssertTrue(open.waitForExistence(timeout: 35))
        open.tap()

        let field = app.textFields["map-search-field"]
        let keyboard = app.keyboards.firstMatch
        let list = app.collectionViews.firstMatch
        let close = app.buttons["Fechar busca"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        XCTAssertTrue(keyboard.waitForExistence(timeout: 15))
        let keyboardTip = app.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "Continuar"])).firstMatch
        if keyboardTip.waitForExistence(timeout: 6) { keyboardTip.tap() }
        let letter = keyboard.keys.matching(NSPredicate(format: "label IN %@", ["A", "a"])).firstMatch
        XCTAssertTrue(letter.waitForExistence(timeout: 15))
        XCTAssertTrue(close.isHittable)
        XCTAssertTrue(app.staticTexts["Recentes"].exists)
        let firstRow = app.staticTexts["Café da Praça"].firstMatch
        XCTAssertTrue(firstRow.isHittable)
        XCTAssertLessThan(firstRow.frame.maxY, keyboard.frame.minY)
        for title in ["Café · Centro · Fortaleza", "Café · Centro · Sobral", "Destino 2"] {
            let row = app.staticTexts[title]
            XCTAssertTrue(row.isHittable, title)
            XCTAssertLessThan(row.frame.maxY, keyboard.frame.minY, title)
        }
        let firstRowY = firstRow.frame.minY
        capture("busca-teclado-aberto")

        // SwiftUI's collection frame includes the area occluded by the keyboard.
        // Start the gesture at a point that is visible in the list.
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let x = app.frame.width / 2
        let visibleBottom = keyboard.frame.minY - app.frame.minY - 55
        let visibleTop = field.frame.maxY - app.frame.minY + 24
        origin.withOffset(CGVector(dx: x, dy: visibleBottom))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: visibleTop)))
        XCTAssertTrue(keyboard.exists)
        XCTAssertTrue(!firstRow.isHittable || firstRow.frame.minY < firstRowY - 10)

        let dismissKeyboard = app.buttons["dismiss-search-keyboard"]
        XCTAssertTrue(dismissKeyboard.isHittable)
        dismissKeyboard.tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 15), .completed)
        XCTAssertTrue(field.isHittable)
        XCTAssertTrue(close.isHittable)
        for _ in 0..<3 {
            if app.staticTexts["Café · Centro · Fortaleza"].isHittable { break }
            list.swipeDown()
        }
        let containsMoreVisibleRows = (2...8).contains { index in
            let row = app.staticTexts["Destino \(index)"]
            return row.isHittable && row.frame.midY > visibleBottom + app.frame.minY
        }
        XCTAssertTrue(containsMoreVisibleRows)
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

    func testPlaceDetailPanelCompactAndExpanded() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hasCompletedIntroduction", "YES", "-AppleLanguages", "(pt-BR)",
                               "-AppleLocale", "pt_BR"]
        app.launch()

        let open = app.buttons["open-map-search"]
        XCTAssertTrue(open.waitForExistence(timeout: 35))

        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.28))
        target.press(forDuration: 1.0)

        let goButton = app.buttons["place-go-button"]
        let closeButton = app.buttons["place-close-button"]
        let moreInfo = app.buttons["place-more-info-button"]
        XCTAssertTrue(goButton.waitForExistence(timeout: 15))
        XCTAssertTrue(goButton.isHittable)
        XCTAssertTrue(closeButton.isHittable)
        XCTAssertTrue(moreInfo.waitForExistence(timeout: 5))
        XCTAssertTrue(moreInfo.isHittable)
        capture("poi-compacto")

        moreInfo.tap()
        let lessInfo = app.buttons["place-less-info-button"]
        let copyAddress = app.buttons["place-copy-address-button"]
        XCTAssertTrue(lessInfo.waitForExistence(timeout: 5))
        XCTAssertTrue(lessInfo.isHittable)
        XCTAssertTrue(copyAddress.waitForExistence(timeout: 5))
        capture("poi-expandido")

        lessInfo.tap()
        XCTAssertTrue(moreInfo.waitForExistence(timeout: 5))

        closeButton.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    func testTappingRecentOpensPlaceDetailWithoutNavigating() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hasCompletedIntroduction", "YES", "-AppleLanguages", "(pt-BR)",
                               "-AppleLocale", "pt_BR"]
        app.launch()

        let open = app.buttons["open-map-search"]
        XCTAssertTrue(open.waitForExistence(timeout: 35))
        open.tap()

        let field = app.textFields["map-search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        let keyboardTip = app.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "Continuar"])).firstMatch
        if keyboardTip.waitForExistence(timeout: 6) { keyboardTip.tap() }

        let firstRecent = app.staticTexts["Café da Praça"].firstMatch
        XCTAssertTrue(firstRecent.waitForExistence(timeout: 10))
        XCTAssertTrue(firstRecent.isHittable)
        firstRecent.tap()

        let goButton = app.buttons["place-go-button"]
        let closeButton = app.buttons["place-close-button"]
        XCTAssertTrue(goButton.waitForExistence(timeout: 15))
        XCTAssertTrue(goButton.isHittable)
        XCTAssertFalse(app.buttons["Encerrar navegação"].exists)

        let perspective = app.buttons["Modo de visualização do mapa"]
        XCTAssertTrue(perspective.waitForExistence(timeout: 5))
        XCTAssertTrue(perspective.isHittable)
        let initialMode = perspective.value as? String
        XCTAssertNotNil(initialMode)
        perspective.tap()
        let toggledExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", initialMode ?? ""),
            object: perspective
        )
        XCTAssertEqual(XCTWaiter.wait(for: [toggledExpectation], timeout: 5), .completed)

        closeButton.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

