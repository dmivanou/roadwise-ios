import XCTest
@testable import RoadwiseCore
final class DiscoveryExpansionTests:XCTestCase {
    func testOldNotebookMigratesWithoutLosingRecordsAndCalendarRoundTrips()throws {
        let id=UUID()
        let old="""
        {"notes":[{"id":"\(id)","date":800000000,"minutes":45,"text":"Parking practice","question":"Mirror check","answered":false}],"skills":{"Парковка":1},"favorites":["DE-stop"]}
        """
        var value=try JSONDecoder().decode(DrivingNotebook.self,from:Data(old.utf8))
        XCTAssertTrue(value.valid);XCTAssertEqual(value.notes.first?.id,id);XCTAssertTrue(value.appointments.isEmpty)
        value.appointments=[DrivingAppointment()]
        XCTAssertEqual(try JSONDecoder().decode(DrivingNotebook.self,from:JSONEncoder().encode(value)),value)
        value.appointments.append(value.appointments[0]);XCTAssertFalse(value.valid)
    }
    func testCalendarIsAccountAndCountryIsolatedAndDeletedWithAccount()throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store=DrivingNotebookStore(directory:dir);var value=DrivingNotebook();value.appointments=[DrivingAppointment()]
        try store.save(value,owner:"a",country:"DE")
        XCTAssertEqual(try store.load(owner:"a",country:"DE"),value)
        XCTAssertTrue(try store.load(owner:"b",country:"DE").appointments.isEmpty)
        XCTAssertTrue(try store.load(owner:"a",country:"PL").appointments.isEmpty)
        try store.remove(owner:"a");XCTAssertTrue(try store.load(owner:"a",country:"DE").appointments.isEmpty)
    }
    func testHazardCatalogIsBoundToExactExistingQuestionRevision()throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        let scenes=try JSONDecoder().decode([HazardScenario].self,from:Data(contentsOf:root.appendingPathComponent("hazard-scenes.json")))
        XCTAssertEqual(Set(scenes.map(\.country)),Set(LearningPreferences.countries))
        XCTAssertEqual(scenes.count,19);XCTAssertEqual(Set(scenes.map(\.id)).count,scenes.count)
        let names=["DE":"germany-b-authored","BY":"belarus-b","KZ":"kazakhstan-b-authored","PL":"poland-b-authored","GB":"britain-b-authored","RU":"russia-b-authored","UZ":"uzbekistan-b-authored"]
        for scene in scenes {
            let bank=try JSONDecoder().decode(AuthoredBank.self,from:Data(contentsOf:root.appendingPathComponent(names[scene.country]!+".json")))
            XCTAssertNotNil(scene.question(in:bank.questions));XCTAssertNil(scene.question(in:[]))
            for index in 1..<5 { let challenge=JourneyChallenge.questions(bank:bank,stop:index);XCTAssertFalse(challenge.isEmpty);XCTAssertLessThanOrEqual(challenge.count,10) }
        }
    }
}
