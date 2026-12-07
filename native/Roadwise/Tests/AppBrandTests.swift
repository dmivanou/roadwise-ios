import XCTest
@testable import RoadwiseCore

final class AppBrandTests: XCTestCase {
    func testDisplayBrandingPreservesCanonicalTranslationKeysAcrossSevenLanguages() {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        let catalog = TranslationCatalog(directory: directory)
        let source = "Открыть Roadwise"
        for language in AppLanguage.allCases {
            let canonical = catalog.render(source, language: language)
            let visible = AppBrand.display(canonical)
            XCTAssertTrue(visible.contains(AppBrand.name), language.rawValue)
            XCTAssertFalse(visible.contains("Roadwise"), language.rawValue)
            XCTAssertFalse(visible.contains(".’"), language.rawValue)
            XCTAssertEqual(catalog.render(source, language: language), canonical)
        }
        XCTAssertEqual(AppBrand.display("com.anonymous.roadwise-app"), "com.anonymous.roadwise-app")
    }

    func testDisplayKeepsBrandPunctuationAndKazakhGrammar() {
        XCTAssertEqual(AppBrand.display("Roadwise. Снимок: "), "RoadWit. Снимок: ")
        XCTAssertEqual(AppBrand.display("Roadwise-ты ашу"), "RoadWit. қолданбасын ашу")
        XCTAssertEqual(AppBrand.display("Roadwise-тың сабақтары"), "RoadWit. қолданбасының сабақтары")
        XCTAssertEqual(AppBrand.display("Roadwise’ni ochish"), "RoadWit. ilovasini ochish")
        XCTAssertEqual(AppBrand.display(AppBrand.name), AppBrand.name)
    }
}
