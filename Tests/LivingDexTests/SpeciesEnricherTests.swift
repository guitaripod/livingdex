import XCTest
@testable import LivingDex

final class SpeciesEnricherTests: XCTestCase {
    func testParsesGbifKeyFromSpeciesId() {
        XCTAssertEqual(SpeciesEnricher.gbifKey(from: "gbif:5231190"), "5231190")
    }

    func testRejectsNonGbifSpeciesId() {
        XCTAssertNil(SpeciesEnricher.gbifKey(from: "col:abc"))
        XCTAssertNil(SpeciesEnricher.gbifKey(from: "5231190"))
    }

    func testCoordinatesAreRoundedToAboutElevenKilometres() {
        XCTAssertEqual(SpeciesEnricher.coarsened(60.16952), 60.2, accuracy: 0.0001)
        XCTAssertEqual(SpeciesEnricher.coarsened(24.93841), 24.9, accuracy: 0.0001)
        XCTAssertEqual(SpeciesEnricher.coarsened(-33.8688), -33.9, accuracy: 0.0001)
    }

    private func fox(local: String?, scientificName: String = "Vulpes vulpes") -> SpeciesEnrichment {
        SpeciesEnrichment(rarity: .common, scientificName: scientificName, commonName: "Red Fox", localName: local)
    }

    func testEveryInterfaceLanguageButEnglishAsksForLocalNames() {
        XCTAssertNil(SpeciesEnricher.factLanguage(for: "en"))
        XCTAssertNil(SpeciesEnricher.factLanguage(for: "en-GB"))
        XCTAssertNil(SpeciesEnricher.factLanguage(for: "Base"))
        XCTAssertEqual(SpeciesEnricher.factLanguage(for: "ja"), "ja")
        XCTAssertEqual(SpeciesEnricher.factLanguage(for: "zh-Hant"), "zh-Hant")
    }

    func testLocalNameWinsOverEveryOther() {
        XCTAssertEqual(fox(local: "Rotfuchs").adoptedCommonName(current: "Fuchs", scientificName: "vulpes vulpes", language: "de"), "Rotfuchs")
    }

    func testWithoutALocalNameTheVisionModelsNameStaysInAnotherLanguage() {
        XCTAssertEqual(fox(local: nil).adoptedCommonName(current: "Rotfuchs", scientificName: "Vulpes vulpes", language: "de"), "Rotfuchs")
        XCTAssertEqual(fox(local: "").adoptedCommonName(current: "Rotfuchs", scientificName: "Vulpes vulpes", language: "de"), "Rotfuchs")
    }

    func testACardTitledWithTheScientificNameTakesTheEnglishOneRatherThanNone() {
        XCTAssertEqual(fox(local: nil).adoptedCommonName(current: "Vulpes vulpes", scientificName: "Vulpes vulpes", language: "de"), "Red Fox")
    }

    func testEnglishInterfaceTakesTheConfirmedEnglishName() {
        XCTAssertEqual(fox(local: nil).adoptedCommonName(current: "Fox", scientificName: "Vulpes vulpes", language: nil), "Red Fox")
    }

    func testAnotherSpeciesNeverRenamesTheCard() {
        XCTAssertEqual(
            fox(local: "Rotfuchs", scientificName: "Vulpes lagopus").adoptedCommonName(current: "Fuchs", scientificName: "Vulpes vulpes", language: "de"), "Fuchs")
    }
}
