import Foundation
import Testing

@testable import Kinetfold

/// Number input is parsed from what the user sees, in their locale, and text that cannot
/// be used is reported instead of falling back to an earlier value.
struct WorkoutFormsTests {
    private let german = Locale(identifier: "de_DE")
    private let english = Locale(identifier: "en_US")

    // MARK: Numbers

    @Test func decimalsUseTheLocaleSeparator() {
        #expect(NumberInput.decimal("12,5", locale: german) == .value(12.5))
        #expect(NumberInput.decimal("12.5", locale: english) == .value(12.5))
        #expect(NumberInput.decimal(" 80 ", locale: german) == .value(80))
        #expect(NumberInput.decimal(",5", locale: german) == .value(0.5))
        #expect(NumberInput.decimal("12,", locale: german) == .value(12))
    }

    /// "12.5" in German and "1,000" in English are not guessed at.
    @Test func otherSeparatorsAreRejected() {
        #expect(NumberInput.decimal("12.5", locale: german) == .invalid)
        #expect(NumberInput.decimal("1.000", locale: german) == .invalid)
        #expect(NumberInput.decimal("1,000", locale: english) == .invalid)
        #expect(NumberInput.decimal("1,2,3", locale: german) == .invalid)
    }

    @Test func emptyAndInvalidText() {
        #expect(NumberInput.decimal("", locale: german) == .empty)
        #expect(NumberInput.decimal("   ", locale: german) == .empty)
        #expect(NumberInput.decimal(",", locale: german) == .invalid)
        #expect(NumberInput.decimal("abc", locale: german) == .invalid)
        #expect(NumberInput.decimal("12 kg", locale: german) == .invalid)
        #expect(NumberInput.decimal("1e3", locale: english) == .invalid)
        #expect(NumberInput.decimal("٣", locale: english) == .invalid)
        #expect(NumberInput.integer("") == .empty)
        #expect(NumberInput.integer("2.5") == .invalid)
        #expect(NumberInput.integer("99999999999999999999") == .invalid)
    }

    /// Negative numbers are parsed, so validation can say why they are not allowed.
    @Test func negativeNumbersAreKept() {
        #expect(NumberInput.decimal("-2,5", locale: german) == .value(-2.5))
        #expect(NumberInput.integer("-3") == .value(-3))
        #expect(NumberInput.integer("-") == .invalid)
    }

    @Test func formattingRoundTrips() {
        #expect(NumberInput.format(12.5, locale: german) == "12,5")
        #expect(NumberInput.format(12.5, locale: english) == "12.5")
        #expect(NumberInput.format(1000, locale: german) == "1000")
        #expect(NumberInput.format(0.4, locale: german) == "0,4")
        for value in [0.4, 1, 12.5, 62.25, 1000] {
            for locale in [german, english] {
                #expect(
                    NumberInput.decimal(NumberInput.format(value, locale: locale), locale: locale)
                        == .value(value))
            }
        }
    }

    // MARK: Durations

    @Test func durationsAreMinutesAndSeconds() {
        #expect(DurationInput(minutes: "4", seconds: "30").parse() == .success(270))
        #expect(DurationInput(minutes: "90", seconds: "").parse() == .success(5400))
        #expect(DurationInput(minutes: "", seconds: "45").parse() == .success(45))
        #expect(DurationInput().parse() == .success(nil))
        #expect(DurationInput().parseRequired() == .failure(.missing))
        #expect(DurationInput(minutes: "4", seconds: "60").parse() == .failure(.secondsOutOfRange))
        #expect(DurationInput(minutes: "4", seconds: "-1").parse() == .failure(.secondsOutOfRange))
        #expect(DurationInput(minutes: "-4", seconds: "0").parse() == .failure(.notANumber))
        #expect(DurationInput(minutes: "4,5", seconds: "").parse() == .failure(.notANumber))
    }

    @Test func durationsFormatAsMinutesAndPaddedSeconds() {
        #expect(DurationInput(totalSeconds: 270) == DurationInput(minutes: "4", seconds: "30"))
        #expect(DurationInput(totalSeconds: 3600) == DurationInput(minutes: "60", seconds: "00"))
        #expect(DurationInput(totalSeconds: 59.6) == DurationInput(minutes: "1", seconds: "00"))
        #expect(DurationInput(totalSeconds: nil) == DurationInput())
        #expect(DurationInput(totalSeconds: .nan) == DurationInput())
    }

    // MARK: Steps

    private func stepForm(_ step: WorkoutStep) -> StepForm { StepForm(step, locale: german) }

    @Test func stepFormRoundTripsEveryGoalAndTarget() throws {
        let steps = [
            WorkoutStep(phase: .warmUp, goal: .time(seconds: 630), target: .heartRateZone(1)),
            WorkoutStep(
                phase: .active, goal: .distance(meters: 400),
                target: .pace(fastestSecondsPerKilometer: 225, slowestSecondsPerKilometer: 235)),
            WorkoutStep(
                phase: .active, goal: .open, target: .power(lowWatts: 250, highWatts: 280),
                notes: "hard"),
            WorkoutStep(phase: .rest, goal: .time(seconds: 60)),
        ]
        for step in steps {
            #expect(try stepForm(step).makeStep(locale: german).get() == step)
        }
        #expect(stepForm(steps[1]).distanceKilometers == "0,4")
    }

    @Test func switchingGoalAndTargetKindsKeepsInput() throws {
        var form = stepForm(WorkoutStep(phase: .active, goal: .time(seconds: 300)))
        form.goalKind = .distance
        form.distanceKilometers = "1,5"
        form.goalKind = .time
        #expect(try form.makeStep(locale: german).get().goal == .time(seconds: 300))
        form.goalKind = .distance
        #expect(try form.makeStep(locale: german).get().goal == .distance(meters: 1500))

        form.targetKind = .pace
        form.fastestPace = DurationInput(minutes: "4", seconds: "10")
        form.targetKind = .heartRateZone
        form.heartRateZone = 3
        #expect(try form.makeStep(locale: german).get().target == .heartRateZone(3))
        form.targetKind = .pace
        #expect(
            try form.makeStep(locale: german).get().target
                == .pace(fastestSecondsPerKilometer: 250, slowestSecondsPerKilometer: 330))
        form.targetKind = .none
        #expect(try form.makeStep(locale: german).get().target == nil)
    }

    /// The fields of the kinds that are not selected do not matter.
    @Test func invalidInputOfUnselectedKindsIsIgnored() throws {
        var form = stepForm(WorkoutStep(phase: .active, goal: .open))
        form.distanceKilometers = "x"
        form.lowWatts = ""
        #expect(try form.makeStep(locale: german).get().goal == .open)
    }

    /// Invalid visible text is an error, never the previous valid value.
    @Test func invalidStepInputIsReported() {
        var form = stepForm(WorkoutStep(phase: .active, goal: .distance(meters: 1000)))
        form.distanceKilometers = "1.5"  // English separator in a German form
        #expect(
            form.makeStep(locale: german)
                == .failure(InputErrors(fields: [.distance: .notANumber])))
        form.distanceKilometers = ""
        #expect(
            form.makeStep(locale: german) == .failure(InputErrors(fields: [.distance: .missing])))

        form.goalKind = .time
        form.duration = DurationInput(minutes: "5", seconds: "75")
        form.targetKind = .power
        form.lowWatts = "abc"
        form.highWatts = ""
        #expect(
            form.makeStep(locale: german)
                == .failure(
                    InputErrors(fields: [
                        .duration: .secondsOutOfRange, .lowWatts: .notANumber, .highWatts: .missing,
                    ])))
    }

    /// Values that parse but are not allowed are left to the domain validation.
    @Test func unreasonableValuesAreCaughtByValidation() throws {
        var form = stepForm(WorkoutStep(phase: .active, goal: .distance(meters: 1000)))
        form.distanceKilometers = "-1"
        let negative = try form.makeStep(locale: german).get()
        #expect(negative.validate(for: .running).map(\.code) == [.notPositive])
        form.distanceKilometers = "5000"
        let tooFar = try form.makeStep(locale: german).get()
        #expect(tooFar.validate(for: .running).map(\.code) == [.valueTooLarge])
        form.goalKind = .time
        form.duration = DurationInput(minutes: "0", seconds: "0")
        let zero = try form.makeStep(locale: german).get()
        #expect(zero.validate(for: .running).map(\.code) == [.notPositive])
    }

    @Test func targetKindsDependOnTheActivity() {
        #expect(StepForm.targetKinds(for: .running) == [.none, .heartRateZone, .pace])
        #expect(StepForm.targetKinds(for: .cycling) == [.none, .heartRateZone, .power])
    }

    // MARK: Exercises

    @Test func exerciseFormParsesGermanWeights() throws {
        var form = ExerciseForm.new(locale: german)
        form.name = "  Lunge "
        form.hasWeight = true
        form.weightKilograms = "12,5"
        let exercise = try form.makeExercise(locale: german).get()
        #expect(exercise.name == "Lunge")
        #expect(exercise.weightKilograms == 12.5)
        #expect(exercise.restSeconds == 90)
        #expect(exercise.sets == 3 && exercise.repetitions == 10)
        #expect(exercise.id == form.id)
    }

    @Test func exerciseFormKeepsIdentity() throws {
        let original = Fixture.strength.content.strength!.exercises[0]
        let form = ExerciseForm(original, locale: german)
        #expect(form.weightKilograms == "60")
        #expect(try form.makeExercise(locale: german).get() == original)
    }

    @Test func exerciseFormReportsInvalidInputAndIgnoresDisabledFields() throws {
        var form = ExerciseForm.new(locale: german)
        form.name = "Squat"
        form.hasWeight = true
        form.weightKilograms = "12.5"
        form.rest = DurationInput()
        #expect(
            form.makeExercise(locale: german)
                == .failure(InputErrors(fields: [.weight: .notANumber, .rest: .missing])))
        form.hasWeight = false
        form.hasRest = false
        let exercise = try form.makeExercise(locale: german).get()
        #expect(exercise.weightKilograms == nil && exercise.restSeconds == nil)
    }

    @Test func negativeWeightIsAValidationError() throws {
        var form = ExerciseForm.new(locale: german)
        form.name = "Squat"
        form.hasWeight = true
        form.weightKilograms = "-5"
        let exercise = try form.makeExercise(locale: german).get()
        #expect(exercise.validate().map(\.code) == [.negative])
    }

    // MARK: Workout draft

    @Test func draftOfAnUnchangedWorkoutReproducesIt() throws {
        for workout in [Fixture.intervals, Fixture.strength, Fixture.bodyPump] + SampleWorkouts.all
        {
            let draft = WorkoutDraft(workout)
            #expect(try draft.makeSnapshot().get() == workout)
            #expect(draft == WorkoutDraft(workout))
        }
    }

    @Test func draftDetectsChanges() {
        let original = WorkoutDraft(Fixture.bodyPump)
        var draft = original
        draft.plannedDuration.minutes = "61"
        #expect(draft != original)
        draft.plannedDuration.minutes = "60"
        #expect(draft == original)
    }

    @Test func draftTrimsNamesAndReportsDurationInput() throws {
        var draft = WorkoutDraft(Fixture.bodyPump)
        draft.title = "  Class \n"
        draft.customActivityName = " BodyPump "
        let snapshot = try draft.makeSnapshot().get()
        #expect(snapshot.title == "Class")
        #expect(snapshot.customActivityName == "BodyPump")

        draft.plannedDuration = DurationInput(minutes: "abc")
        #expect(
            draft.makeSnapshot() == .failure(InputErrors(fields: [.plannedDuration: .notANumber])))
        draft.hasPlannedDuration = false
        #expect(try draft.makeSnapshot().get().content == .general(GeneralWorkout()))
    }

    @Test func customActivityNameIsOnlyKeptForCustomActivities() throws {
        var draft = WorkoutDraft(Fixture.strength)
        draft.customActivityName = "ignored"
        #expect(try draft.makeSnapshot().get().customActivityName == nil)
    }
}
