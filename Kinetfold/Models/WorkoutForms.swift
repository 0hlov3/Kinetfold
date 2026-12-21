import Foundation

// The editors' input state.
//
// Number fields hold the text the user typed, not a number. The value is parsed from the
// text when the form is turned into a workout, so text that is not a valid number is
// reported as a problem instead of being dropped in favor of the last valid value. A
// form also keeps the input of every goal and target kind, so switching kinds back and
// forth does not lose what was typed.

/// Why a field's input cannot be used.
nonisolated enum InputProblem: Error, Hashable, Sendable {
    /// The field is required but empty.
    case missing
    /// The text is not a number in the expected format.
    case notANumber
    /// Seconds of a duration must be 0 to 59.
    case secondsOutOfRange
}

/// The fields of a form whose input cannot be used.
nonisolated struct InputErrors<Field: Hashable & Sendable>: Error, Hashable, Sendable {
    var fields: [Field: InputProblem]
}

/// The result of parsing a number field.
nonisolated enum ParsedNumber<Value: Hashable & Sendable>: Hashable, Sendable {
    case empty
    case invalid
    case value(Value)
}

/// Parses and formats numbers typed by the user.
nonisolated enum NumberInput {
    /// Parses a decimal number written with `locale`'s decimal separator, such as "12,5"
    /// in German or "12.5" in English.
    ///
    /// Only digits, one decimal separator, and a leading minus sign are accepted. Grouping
    /// separators are rejected rather than guessed: "1.000" in German could mean one
    /// thousand, but in English it means one. A negative number is returned as such, so
    /// validation can explain why it is not allowed.
    static func decimal(_ text: String, locale: Locale) -> ParsedNumber<Double> {
        var text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .empty }
        let isNegative = text.hasPrefix("-") || text.hasPrefix("\u{2212}")
        if isNegative { text.removeFirst() }
        let separator: Character =
            locale.decimalSeparator.flatMap { $0.count == 1 ? Character($0) : nil } ?? "."
        let parts = text.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.allSatisfy(\.isASCIIDigits),
            parts.contains(where: { !$0.isEmpty })
        else { return .invalid }
        let integer = parts[0].isEmpty ? "0" : String(parts[0])
        let fraction = parts.count == 2 && !parts[1].isEmpty ? String(parts[1]) : "0"
        guard let value = Double("\(integer).\(fraction)"), value.isFinite else { return .invalid }
        return .value(isNegative ? -value : value)
    }

    /// Parses a whole number of ASCII digits with an optional leading minus sign.
    static func integer(_ text: String) -> ParsedNumber<Int> {
        var text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .empty }
        let isNegative = text.hasPrefix("-") || text.hasPrefix("\u{2212}")
        if isNegative { text.removeFirst() }
        guard text.isASCIIDigits, let value = Int(text) else { return .invalid }
        return .value(isNegative ? -value : value)
    }

    /// Formats a value for a decimal field: up to two fraction digits, no grouping, so
    /// the text parses back with `decimal(_:locale:)`.
    static func format(_ value: Double, locale: Locale) -> String {
        value.formatted(
            .number.locale(locale).grouping(.never).precision(.fractionLength(0...2)))
    }
}

nonisolated extension StringProtocol {
    fileprivate var isASCIIDigits: Bool {
        allSatisfy { $0.isASCII && $0.isNumber }
    }
}

/// A duration typed as minutes and seconds, like "4:30" as "4" and "30". Also used for
/// pace (time per kilometer).
nonisolated struct DurationInput: Hashable, Sendable {
    var minutes: String
    var seconds: String

    init(minutes: String = "", seconds: String = "") {
        self.minutes = minutes
        self.seconds = seconds
    }

    /// The input for `totalSeconds`, rounded to whole seconds; empty for `nil`.
    init(totalSeconds: Double?) {
        guard let totalSeconds, totalSeconds.isFinite, totalSeconds >= 0 else {
            self.init()
            return
        }
        let rounded = Int(totalSeconds.rounded())
        self.init(minutes: String(rounded / 60), seconds: String(format: "%02d", rounded % 60))
    }

    /// The duration in seconds. An empty part counts as zero, but both parts empty is
    /// `.empty`. Seconds must be 0 to 59.
    func parse() -> Result<Double?, InputProblem> {
        let minuteValue = NumberInput.integer(minutes)
        let secondValue = NumberInput.integer(seconds)
        switch (minuteValue, secondValue) {
        case (.empty, .empty):
            return .success(nil)
        case (.invalid, _), (_, .invalid):
            return .failure(.notANumber)
        default:
            let minutes = minuteValue.valueOrZero
            let seconds = secondValue.valueOrZero
            guard minutes >= 0 else { return .failure(.notANumber) }
            guard (0...59).contains(seconds) else { return .failure(.secondsOutOfRange) }
            return .success(Double(minutes * 60 + seconds))
        }
    }

    /// The duration in seconds, or the problem with it; a required field reports
    /// `.missing` when empty.
    func parseRequired() -> Result<Double, InputProblem> {
        parse().flatMap { value in value.map(Result.success) ?? .failure(.missing) }
    }
}

nonisolated extension ParsedNumber where Value == Int {
    fileprivate var valueOrZero: Int {
        if case .value(let value) = self { value } else { 0 }
    }
}

/// Collects the problems of several fields while a form is being converted.
nonisolated private struct ProblemCollector<Field: Hashable & Sendable> {
    var fields: [Field: InputProblem] = [:]

    mutating func required<Value>(
        _ result: Result<Value, InputProblem>, _ field: Field
    ) -> Value? {
        switch result {
        case .success(let value): return value
        case .failure(let problem):
            fields[field] = problem
            return nil
        }
    }

    mutating func requiredDecimal(_ text: String, locale: Locale, _ field: Field) -> Double? {
        required(Self.required(NumberInput.decimal(text, locale: locale)), field)
    }

    mutating func requiredInteger(_ text: String, _ field: Field) -> Int? {
        required(Self.required(NumberInput.integer(text)), field)
    }

    private static func required<Value>(
        _ parsed: ParsedNumber<Value>
    ) -> Result<Value, InputProblem> {
        switch parsed {
        case .empty: .failure(.missing)
        case .invalid: .failure(.notANumber)
        case .value(let value): .success(value)
        }
    }
}

// MARK: - Step

/// The input of the step editor.
nonisolated struct StepForm: Hashable, Sendable {
    enum GoalKind: String, CaseIterable, Hashable, Sendable {
        case time, distance, open
    }

    enum TargetKind: String, CaseIterable, Hashable, Sendable {
        case none, heartRateZone, pace, power
    }

    enum Field: Hashable, Sendable {
        case duration, distance, fastestPace, slowestPace, lowWatts, highWatts
    }

    let id: UUID
    var phase: StepPhase
    var goalKind: GoalKind
    var duration: DurationInput
    /// Kilometers, in the locale's number format.
    var distanceKilometers: String
    var targetKind: TargetKind
    var heartRateZone: Int
    var fastestPace: DurationInput
    var slowestPace: DurationInput
    var lowWatts: String
    var highWatts: String
    var notes: String

    /// The form for an existing step. Fields of the goal and target kinds the step does
    /// not use get typical values, so switching kinds starts from something sensible.
    init(_ step: WorkoutStep, locale: Locale) {
        id = step.id
        phase = step.phase
        notes = step.notes
        goalKind = .time
        duration = DurationInput(totalSeconds: 10 * 60)
        distanceKilometers = NumberInput.format(1, locale: locale)
        switch step.goal {
        case .time(let seconds):
            goalKind = .time
            duration = DurationInput(totalSeconds: seconds)
        case .distance(let meters):
            goalKind = .distance
            distanceKilometers = NumberInput.format(meters / 1000, locale: locale)
        case .open:
            goalKind = .open
        }
        targetKind = .none
        heartRateZone = 2
        fastestPace = DurationInput(totalSeconds: 5 * 60)
        slowestPace = DurationInput(totalSeconds: 5 * 60 + 30)
        lowWatts = "150"
        highWatts = "200"
        switch step.target {
        case nil:
            break
        case .heartRateZone(let zone):
            targetKind = .heartRateZone
            heartRateZone = zone
        case .pace(let fastest, let slowest):
            targetKind = .pace
            fastestPace = DurationInput(totalSeconds: fastest)
            slowestPace = DurationInput(totalSeconds: slowest)
        case .power(let low, let high):
            targetKind = .power
            lowWatts = String(low)
            highWatts = String(high)
        }
    }

    /// The target kinds that make sense for `activity`: pace for running, power for
    /// cycling.
    static func targetKinds(for activity: ActivityKind) -> [TargetKind] {
        switch activity {
        case .running: [.none, .heartRateZone, .pace]
        case .cycling: [.none, .heartRateZone, .power]
        case .strength, .custom: [.none, .heartRateZone]
        }
    }

    /// The step described by the form, or the fields whose input cannot be used. Only
    /// the fields of the selected goal and target kinds are read.
    func makeStep(locale: Locale) -> Result<WorkoutStep, InputErrors<Field>> {
        var problems = ProblemCollector<Field>()
        var goal: StepGoal?
        switch goalKind {
        case .time:
            goal = problems.required(duration.parseRequired(), .duration).map {
                .time(seconds: $0)
            }
        case .distance:
            goal = problems.requiredDecimal(distanceKilometers, locale: locale, .distance).map {
                .distance(meters: $0 * 1000)
            }
        case .open:
            goal = .open
        }

        var target: IntensityTarget?
        switch targetKind {
        case .none:
            target = nil
        case .heartRateZone:
            target = .heartRateZone(heartRateZone)
        case .pace:
            let fastest = problems.required(fastestPace.parseRequired(), .fastestPace)
            let slowest = problems.required(slowestPace.parseRequired(), .slowestPace)
            if let fastest, let slowest {
                target = .pace(
                    fastestSecondsPerKilometer: fastest, slowestSecondsPerKilometer: slowest)
            }
        case .power:
            let low = problems.requiredInteger(lowWatts, .lowWatts)
            let high = problems.requiredInteger(highWatts, .highWatts)
            if let low, let high { target = .power(lowWatts: low, highWatts: high) }
        }

        guard problems.fields.isEmpty, let goal else {
            return .failure(InputErrors(fields: problems.fields))
        }
        return .success(
            WorkoutStep(id: id, phase: phase, goal: goal, target: target, notes: notes))
    }
}

// MARK: - Exercise

/// The input of the exercise editor.
nonisolated struct ExerciseForm: Hashable, Sendable {
    enum Field: Hashable, Sendable {
        case weight, rest
    }

    let id: UUID
    let exerciseDefinitionID: UUID?
    var name: String
    var sets: Int
    var repetitions: Int
    var hasWeight: Bool
    /// Kilograms, in the locale's number format.
    var weightKilograms: String
    var hasRest: Bool
    var rest: DurationInput
    var notes: String

    init(_ exercise: PlannedExercise, locale: Locale) {
        id = exercise.id
        exerciseDefinitionID = exercise.exerciseDefinitionID
        name = exercise.name
        sets = exercise.sets
        repetitions = exercise.repetitions
        hasWeight = exercise.weightKilograms != nil
        weightKilograms =
            exercise.weightKilograms.map { NumberInput.format($0, locale: locale) }
            ?? ""
        hasRest = exercise.restSeconds != nil
        rest = DurationInput(totalSeconds: exercise.restSeconds ?? 90)
        notes = exercise.notes
    }

    /// A new exercise: 3 sets of 10, no weight, 90 seconds of rest.
    static func new(locale: Locale) -> ExerciseForm {
        var form = ExerciseForm(
            PlannedExercise(name: "", sets: 3, repetitions: 10, restSeconds: 90), locale: locale)
        form.hasRest = true
        return form
    }

    /// The exercise described by the form, or the fields whose input cannot be used.
    /// The name is trimmed; an empty name is left to validation.
    func makeExercise(locale: Locale) -> Result<PlannedExercise, InputErrors<Field>> {
        var problems = ProblemCollector<Field>()
        let weight =
            hasWeight
            ? problems.requiredDecimal(weightKilograms, locale: locale, .weight) : nil
        let restSeconds = hasRest ? problems.required(rest.parseRequired(), .rest) : nil
        guard problems.fields.isEmpty else {
            return .failure(InputErrors(fields: problems.fields))
        }
        return .success(
            PlannedExercise(
                id: id, exerciseDefinitionID: exerciseDefinitionID,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines), sets: sets,
                repetitions: repetitions, weightKilograms: weight, restSeconds: restSeconds,
                notes: notes))
    }
}

// MARK: - Workout

/// The input of the workout editor: the details typed into its fields, plus the
/// structured content, which the step and exercise editors change.
///
/// Two drafts are equal exactly when the editor shows the same thing, so comparing the
/// draft with one made from the original tells whether there are unsaved changes.
nonisolated struct WorkoutDraft: Hashable, Sendable {
    enum Field: Hashable, Sendable {
        case plannedDuration
    }

    var title: String
    /// Fixed when the workout is created.
    let activity: ActivityKind
    var customActivityName: String
    var notes: String
    /// For `.general` content, the planned duration comes from the two fields below
    /// instead.
    var content: WorkoutContent
    var hasPlannedDuration: Bool
    var plannedDuration: DurationInput

    init(_ snapshot: WorkoutSnapshot) {
        title = snapshot.title
        activity = snapshot.activity
        customActivityName = snapshot.customActivityName ?? ""
        notes = snapshot.notes
        content = snapshot.content
        let seconds = snapshot.content.general?.plannedDurationSeconds
        hasPlannedDuration = seconds != nil
        plannedDuration = DurationInput(totalSeconds: seconds ?? 60 * 60)
        if case .general = content { content = .general(GeneralWorkout()) }
    }

    /// Switches a custom activity between unstructured and exercise-based content. The
    /// old content is discarded; ask first if `content.losesInformation(switchingTo:)`.
    mutating func switchContent(to kind: ContentKind) {
        guard kind != content.kind else { return }
        content = .empty(kind)
        if kind == .general { hasPlannedDuration = false }
    }

    /// The workout described by the draft, with names trimmed, or the fields whose input
    /// cannot be used. Validity of the workout itself is checked by
    /// `WorkoutSnapshot.validate()`.
    func makeSnapshot() -> Result<WorkoutSnapshot, InputErrors<Field>> {
        var content = content
        if case .general = content {
            if hasPlannedDuration {
                switch plannedDuration.parseRequired() {
                case .success(let seconds):
                    content = .general(GeneralWorkout(plannedDurationSeconds: seconds))
                case .failure(let problem):
                    return .failure(InputErrors(fields: [.plannedDuration: problem]))
                }
            } else {
                content = .general(GeneralWorkout())
            }
        }
        return .success(
            WorkoutSnapshot(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines), activity: activity,
                customActivityName: activity == .custom
                    ? customActivityName.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                notes: notes, content: content))
    }
}
