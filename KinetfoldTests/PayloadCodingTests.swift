import Foundation
import Testing

@testable import Kinetfold

/// Stored JSON is a contract with every earlier app version. These fixtures are written
/// by hand and must keep decoding forever; never update one to make a test pass.
struct PayloadCodingTests {
    // MARK: Fixtures, format version 1

    static let intervalsV1 = """
        {"formatVersion":1,"payload":{"activity":"running","content":{"endurance":{"blocks":[\
        {"step":{"goal":{"seconds":600,"type":"time"},"id":"00000000-0000-0000-0000-000000000001",\
        "notes":"","phase":"warmUp"},"type":"step"},\
        {"repeat":{"count":5,"id":"00000000-0000-0000-0000-000000000002","steps":[\
        {"goal":{"meters":1000,"type":"distance"},"id":"00000000-0000-0000-0000-000000000003",\
        "notes":"","phase":"active","target":{"type":"heartRateZone","zone":4}},\
        {"goal":{"seconds":120,"type":"time"},"id":"00000000-0000-0000-0000-000000000004",\
        "notes":"","phase":"recovery"}]},"type":"repeat"},\
        {"step":{"goal":{"seconds":600,"type":"time"},"id":"00000000-0000-0000-0000-000000000005",\
        "notes":"","phase":"coolDown"},"type":"step"}]},"type":"endurance"},\
        "notes":"","title":"Intervals"}}
        """

    static let strengthV1 = """
        {"formatVersion":1,"payload":{"activity":"strength","content":{"strength":{"exercises":[\
        {"exerciseDefinitionID":"00000000-0000-0000-0000-000000000100",\
        "id":"00000000-0000-0000-0000-000000000011","name":"Bench Press","notes":"",\
        "repetitions":8,"restSeconds":90,"sets":3,"weightKilograms":60},\
        {"id":"00000000-0000-0000-0000-000000000012","name":"Pull-up","notes":"",\
        "repetitions":6,"sets":3},\
        {"id":"00000000-0000-0000-0000-000000000013","name":"Overhead Press","notes":"",\
        "repetitions":10,"sets":2,"weightKilograms":30}]},"type":"strength"},\
        "notes":"","title":"Upper Body"}}
        """

    static let bodyPumpV1 = """
        {"formatVersion":1,"payload":{"activity":"custom","content":{"general":\
        {"plannedDurationSeconds":3600},"type":"general"},"customActivityName":"BodyPump",\
        "notes":"","title":"Thursday Class"}}
        """

    static let targetsV1 = """
        {"formatVersion":1,"payload":{"endurance":{"blocks":[\
        {"step":{"goal":{"type":"open"},"id":"00000000-0000-0000-0000-000000000021","notes":"",\
        "phase":"active","target":{"fastestSecondsPerKilometer":270,\
        "slowestSecondsPerKilometer":285.5,"type":"pace"}},"type":"step"},\
        {"step":{"goal":{"type":"open"},"id":"00000000-0000-0000-0000-000000000022","notes":"",\
        "phase":"active","target":{"highWatts":250,"lowWatts":220,"type":"power"}},\
        "type":"step"}]},"type":"endurance"}}
        """

    static let sessionLogV1 = """
        {"formatVersion":1,"payload":{"elapsedSeconds":1800,"exercises":[\
        {"deferredAt":800000000,"notes":"","plannedExerciseID":"00000000-0000-0000-0000-000000000011",\
        "sets":[{"actualRepetitions":0,"actualWeightKilograms":60,"completedAt":800000100,\
        "id":"00000000-0000-0000-0000-000000000031","plannedRepetitions":8,\
        "plannedWeightKilograms":60}],"state":"deferred"}],"notes":""}}
        """

    private static func data(_ json: String) -> Data { Data(json.utf8) }

    // MARK: Backward compatibility

    @Test func decodesVersion1Fixtures() throws {
        #expect(
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(Self.intervalsV1))
                == Fixture.intervals)
        #expect(
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(Self.strengthV1))
                == Fixture.strength)
        #expect(
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(Self.bodyPumpV1))
                == Fixture.bodyPump)
    }

    @Test func decodesPaceAndPowerTargets() throws {
        let content = try PayloadCoding.decode(WorkoutContent.self, from: Self.data(Self.targetsV1))
        guard case .endurance(let workout) = content else {
            Issue.record("Expected endurance content")
            return
        }
        #expect(
            workout.blocks == [
                .step(
                    WorkoutStep(
                        id: Fixture.id(21), phase: .active, goal: .open,
                        target: .pace(
                            fastestSecondsPerKilometer: 270, slowestSecondsPerKilometer: 285.5)
                    )),
                .step(
                    WorkoutStep(
                        id: Fixture.id(22), phase: .active, goal: .open,
                        target: .power(lowWatts: 220, highWatts: 250))),
            ])
    }

    @Test func decodesSessionLogFixture() throws {
        let log = try PayloadCoding.decode(SessionLog.self, from: Self.data(Self.sessionLogV1))
        let exercise = try #require(log.exercise(Fixture.id(11)))
        #expect(log.elapsedSeconds == 1800)
        #expect(log.distanceMeters == nil)
        #expect(exercise.state == .deferred)
        #expect(exercise.deferredAt == Date(timeIntervalSinceReferenceDate: 800_000_000))
        #expect(exercise.exerciseDefinitionID == nil)
        #expect(exercise.sets.first?.actualRepetitions == 0)
        #expect(
            exercise.sets.first?.completedAt == Date(timeIntervalSinceReferenceDate: 800_000_100))
    }

    // MARK: Stable output

    /// Encoding produces exactly the documented structure, so a renamed Swift case or
    /// property cannot silently change the stored format.
    @Test(arguments: [
        (Fixture.intervals, intervalsV1), (Fixture.strength, strengthV1),
        (Fixture.bodyPump, bodyPumpV1),
    ])
    func encodingMatchesFixture(snapshot: WorkoutSnapshot, fixture: String) throws {
        let encoded = try PayloadCoding.encode(snapshot)
        let actual = try JSONSerialization.jsonObject(with: encoded) as? NSDictionary
        let expected = try JSONSerialization.jsonObject(with: Self.data(fixture)) as? NSDictionary
        #expect(actual != nil)
        #expect(actual == expected)
    }

    @Test func encodingIsDeterministic() throws {
        #expect(
            try PayloadCoding.encode(Fixture.strength) == PayloadCoding.encode(Fixture.strength))
    }

    @Test func roundTripsEveryContentKind() throws {
        for snapshot in [Fixture.intervals, Fixture.strength, Fixture.bodyPump] {
            let data = try PayloadCoding.encode(snapshot)
            #expect(try PayloadCoding.decode(WorkoutSnapshot.self, from: data) == snapshot)
        }
    }

    // MARK: Unreadable payloads

    @Test func missingPayloadIsAnError() {
        #expect(throws: PayloadError.missing) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: nil)
        }
        #expect(throws: PayloadError.missing) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Data())
        }
    }

    @Test func newerFormatVersionIsRejectedNotMisread() {
        let future = Self.intervalsV1.replacingOccurrences(
            of: #""formatVersion":1"#, with: #""formatVersion":2"#)
        #expect(throws: PayloadError.unsupportedFormatVersion(2)) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(future))
        }
        #expect(throws: PayloadError.unsupportedFormatVersion(0)) {
            try PayloadCoding.decode(
                WorkoutSnapshot.self, from: Self.data(#"{"formatVersion":0,"payload":{}}"#))
        }
    }

    @Test func unknownDiscriminatorIsRejected() {
        let unknown = Self.intervalsV1.replacingOccurrences(
            of: #""type":"heartRateZone""#, with: #""type":"heartRateReserve""#)
        let error = #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(unknown))
        }
        guard case .corrupt(let message) = error else {
            Issue.record("Expected a corrupt payload, got \(String(describing: error))")
            return
        }
        #expect(message.contains("heartRateReserve"))
    }

    /// Unknown raw values of plain enums are errors too, in every payload type.
    @Test func unknownRawValuesAreRejected() {
        let phase = Self.intervalsV1.replacingOccurrences(
            of: #""phase":"warmUp""#, with: #""phase":"strides""#)
        #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(phase))
        }
        let state = Self.sessionLogV1.replacingOccurrences(
            of: #""state":"deferred""#, with: #""state":"paused""#)
        #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(SessionLog.self, from: Self.data(state))
        }
        let goal = Self.intervalsV1.replacingOccurrences(
            of: #""type":"distance""#, with: #""type":"calories""#)
        #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(goal))
        }
    }

    /// A payload of one type is not accepted as another.
    @Test func wrongPayloadTypeIsRejected() {
        #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(SessionLog.self, from: Self.data(Self.intervalsV1))
        }
    }

    @Test func unknownActivityIsRejected() {
        let unknown = Self.bodyPumpV1.replacingOccurrences(
            of: #""activity":"custom""#, with: #""activity":"swimming""#)
        #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(unknown))
        }
    }

    @Test(arguments: [
        "not json", "{}", #"{"formatVersion":"1"}"#, #"{"formatVersion":1}"#,
        #"{"formatVersion":1,"payload":{"title":"x"}}"#,
    ])
    func corruptPayloadIsRejected(json: String) {
        let error = #expect(throws: PayloadError.self) {
            try PayloadCoding.decode(WorkoutSnapshot.self, from: Self.data(json))
        }
        if case .corrupt = error {
        } else {
            Issue.record("Expected a corrupt payload, got \(String(describing: error))")
        }
    }
}
