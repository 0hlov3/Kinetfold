import Foundation
import SwiftUI

// Localized names and formatted values for the workout screens.
//
// Values are formatted with `FormatStyle`, which follows the user's locale (decimal
// separator, unit abbreviations, word order). Units stay metric, as stored: distances in
// meters or kilometers, pace per kilometer, weights in kilograms.

extension ActivityKind: Identifiable {
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .running: "Running"
        case .cycling: "Cycling"
        case .strength: "Strength"
        case .custom: "Custom Activity"
        }
    }

    /// The title of the editor that creates a workout of this kind.
    var newWorkoutTitle: LocalizedStringResource {
        switch self {
        case .running: "New Run"
        case .cycling: "New Ride"
        case .strength: "New Strength Workout"
        case .custom: "New Custom Activity"
        }
    }
}

extension StepPhase {
    var title: LocalizedStringResource {
        switch self {
        case .warmUp: "Warm-Up"
        case .active: "Active"
        case .recovery: "Recovery"
        case .rest: "Rest"
        case .coolDown: "Cool-Down"
        }
    }
}

extension StepForm.GoalKind {
    var title: LocalizedStringResource {
        switch self {
        case .time: "Time"
        case .distance: "Distance"
        case .open: "Open"
        }
    }
}

extension StepForm.TargetKind {
    var title: LocalizedStringResource {
        switch self {
        case .none: "None"
        case .heartRateZone: "Heart Rate Zone"
        case .pace: "Pace"
        case .power: "Power"
        }
    }
}

extension ContentKind {
    /// The name of a custom activity's content type.
    var customTitle: LocalizedStringResource {
        switch self {
        case .general, .endurance: "Unstructured"
        case .strength: "Exercises"
        }
    }
}

extension WorkoutSnapshot {
    /// The activity as shown to the user: the custom activity's own name, if it has one.
    var activityName: String {
        if activity == .custom, let name = customActivityName,
            !name.trimmingCharacters(in: .whitespaces).isEmpty
        {
            return name
        }
        return String(localized: activity.title)
    }
}

// MARK: - Values

nonisolated enum WorkoutFormat {
    /// "45 min", "1 hr, 30 min", "2 min, 30 sec"; `.wide` spells units out for VoiceOver.
    static func duration(
        _ seconds: Double, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        Duration.seconds(seconds.rounded()).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: width).locale(locale))
    }

    /// "400 m", "1 km", "1.5 km": kilometers from 1000 meters on. Always metric.
    static func distance(
        _ meters: Double, width: Measurement<UnitLength>.FormatStyle.UnitWidth = .abbreviated,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let measurement =
            meters >= 1000
            ? Measurement(value: meters / 1000, unit: UnitLength.kilometers)
            : Measurement(value: meters, unit: UnitLength.meters)
        return measurement.formatted(
            .measurement(
                width: width, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0...2))
            ).locale(locale))
    }

    /// "62.5 kg". Always kilograms.
    static func weight(
        _ kilograms: Double, width: Measurement<UnitMass>.FormatStyle.UnitWidth = .abbreviated,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        Measurement(value: kilograms, unit: UnitMass.kilograms).formatted(
            .measurement(
                width: width, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0...2))
            ).locale(locale))
    }

    /// "4:05", minutes and seconds of a pace per kilometer.
    static func paceTime(_ secondsPerKilometer: Double, locale: Locale = .autoupdatingCurrent)
        -> String
    {
        Duration.seconds(secondsPerKilometer.rounded()).formatted(
            .time(pattern: .minuteSecond).locale(locale))
    }
}

extension StepGoal {
    var text: String {
        switch self {
        case .time(let seconds): WorkoutFormat.duration(seconds)
        case .distance(let meters): WorkoutFormat.distance(meters)
        case .open: String(localized: "Open")
        }
    }

    var accessibilityText: String {
        switch self {
        case .time(let seconds): WorkoutFormat.duration(seconds, width: .wide)
        case .distance(let meters): WorkoutFormat.distance(meters, width: .wide)
        case .open: String(localized: "Open, until you move on")
        }
    }
}

extension IntensityTarget {
    var text: String {
        switch self {
        case .heartRateZone(let zone):
            String(localized: "Zone \(zone)")
        case .pace(let fastest, let slowest):
            String(
                localized:
                    "\(WorkoutFormat.paceTime(fastest))–\(WorkoutFormat.paceTime(slowest)) /km")
        case .power(let low, let high):
            String(localized: "\(low)–\(high) W")
        }
    }

    var accessibilityText: String {
        switch self {
        case .heartRateZone(let zone):
            String(localized: "Heart rate zone \(zone)")
        case .pace(let fastest, let slowest):
            String(
                localized:
                    "Pace \(WorkoutFormat.duration(fastest, width: .wide)) to \(WorkoutFormat.duration(slowest, width: .wide)) per kilometer"
            )
        case .power(let low, let high):
            String(localized: "Power \(low) to \(high) watts")
        }
    }
}

extension WorkoutStep {
    /// "10 min · Zone 1".
    var detailText: String {
        ([goal.text] + [target?.text].compactMap { $0 }).joined(separator: " · ")
    }

    var accessibilityText: String {
        ([String(localized: phase.title), goal.accessibilityText]
            + [target?.accessibilityText, notes.isEmpty ? nil : notes].compactMap { $0 })
            .joined(separator: ", ")
    }
}

extension PlannedExercise {
    /// "4 × 8 · 80 kg · Rest 2 min".
    var detailText: String {
        var parts = [String(localized: "\(sets) × \(repetitions)")]
        if let weightKilograms { parts.append(WorkoutFormat.weight(weightKilograms)) }
        if let restSeconds {
            parts.append(String(localized: "Rest \(WorkoutFormat.duration(restSeconds))"))
        }
        return parts.joined(separator: " · ")
    }

    var accessibilityText: String {
        var parts = [name, String(localized: "\(sets) sets of \(repetitions) repetitions")]
        if let weightKilograms {
            parts.append(WorkoutFormat.weight(weightKilograms, width: .wide))
        }
        if let restSeconds {
            parts.append(
                String(localized: "Rest \(WorkoutFormat.duration(restSeconds, width: .wide))"))
        }
        if !notes.isEmpty { parts.append(notes) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Summaries

extension EnduranceSummary {
    /// One line for the library. It never presents part of the workout as its total:
    /// "30 min", "10 km", "about 45 min", or the parts, "40 min + 5 km + 1 open step".
    var compactText: String {
        if let totalDurationSeconds { return WorkoutFormat.duration(totalDurationSeconds) }
        if let totalDistanceMeters { return WorkoutFormat.distance(totalDistanceMeters) }
        if let estimatedDurationSeconds {
            return String(localized: "about \(WorkoutFormat.duration(estimatedDurationSeconds))")
        }
        var parts: [String] = []
        if timedStepCount > 0 { parts.append(WorkoutFormat.duration(timedSeconds)) }
        if distanceStepCount > 0 { parts.append(WorkoutFormat.distance(distanceMeters)) }
        if openStepCount > 0 { parts.append(String(localized: "\(openStepCount) open steps")) }
        return parts.isEmpty ? String(localized: "No steps") : parts.joined(separator: " + ")
    }
}

extension WorkoutSnapshot {
    /// The content summary shown under the name in the library.
    var summaryText: String {
        switch content {
        case .endurance(let workout):
            EnduranceSummary(workout).compactText
        case .strength(let workout):
            StrengthSummary(workout).text
        case .general(let workout):
            workout.plannedDurationSeconds.map { WorkoutFormat.duration($0) }
                ?? String(localized: "No planned duration")
        }
    }
}

extension StrengthSummary {
    /// "5 exercises · 17 sets".
    var text: String {
        String(localized: "\(exerciseCount) exercises · \(setCount) sets")
    }
}

// MARK: - Problems

extension InputProblem {
    func message(locale: Locale) -> String {
        switch self {
        case .missing: String(localized: "Enter a value.")
        case .notANumber:
            String(
                localized: "Enter a number, such as \(NumberInput.format(12.5, locale: locale)).")
        case .secondsOutOfRange: String(localized: "Seconds must be between 0 and 59.")
        }
    }
}

extension ValidationIssue {
    /// What is wrong, for the editor. `kind` tells an empty workout without steps from
    /// one without exercises.
    func message(contentKind: ContentKind) -> LocalizedStringResource {
        switch code {
        case .emptyTitle: "Enter a name for the workout."
        case .missingCustomActivityName: "Enter the name of the activity."
        case .contentDoesNotMatchActivity: "The content does not fit the activity."
        case .emptyWorkout:
            contentKind == .strength ? "Add at least one exercise." : "Add at least one step."
        case .emptyRepeatBlock: "A repeat block needs at least one step."
        case .repeatCountOutOfRange: "A block can repeat 1 to 100 times."
        case .tooManyExpandedSteps: "The workout has more than 1,000 steps with all repeats."
        case .nonFiniteValue: "A value is not a valid number."
        case .notPositive: "Values must be greater than zero."
        case .negative: "Values cannot be negative."
        case .valueTooLarge: "A value is too large."
        case .heartRateZoneOutOfRange: "Heart rate zones go from 1 to 5."
        case .invertedRange: "The start of a range must not be above its end."
        case .paceRequiresRunning: "Pace targets are only available for running."
        case .powerRequiresCycling: "Power targets are only available for cycling."
        case .emptyExerciseName: "Enter a name for the exercise."
        case .setCountOutOfRange: "Plan 1 to 50 sets."
        case .duplicateIdentifier:
            "Two elements have the same identity. Delete one and add it again."
        }
    }
}

/// A user-facing explanation of an error from loading or saving.
enum WorkoutErrorText {
    static func message(for error: any Error) -> LocalizedStringResource {
        switch error {
        case PayloadError.unsupportedFormatVersion:
            "This workout was saved by a newer version of Kinetfold. Update the app to open it."
        case is PayloadError:
            "This workout's data is damaged and cannot be read. Kinetfold has not changed it."
        case is ValidationError:
            "The workout has problems that need to be fixed first."
        case let error as SchedulingError:
            ScheduleErrorText.message(for: error)
        default:
            "The change could not be saved. Nothing was changed. Try again."
        }
    }
}

/// A user-facing explanation of a refused scheduling operation.
enum ScheduleErrorText {
    static func message(for error: SchedulingError) -> LocalizedStringResource {
        switch error {
        case .notPlanned(.skipped):
            "This workout is skipped. Undo the skip first."
        case .notPlanned(.cancelled):
            "This workout is cancelled and can no longer be changed."
        case .notPlanned(.planned):
            "This workout can no longer be changed."
        case .alreadyStarted:
            "This workout has been started, so its plan can no longer change."
        case .notAWorkout:
            "This is a rest day, not a workout."
        case .invalidStoredValue:
            "This entry was saved by a newer version of Kinetfold and cannot be changed. Kinetfold has not changed it."
        case .invalidPlan, .invalidDraft:
            "The plan has problems that need to be fixed first."
        case .invalidLastDay:
            "Choose a last day between yesterday and the plan’s current end."
        case .planInProgress:
            "End the plan before you archive it."
        case .planArchived:
            "Restore the plan before you end it."
        }
    }
}
