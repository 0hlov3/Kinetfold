import Foundation
import Testing

@testable import Kinetfold

/// The String Catalog is complete for German, and values are formatted for the locale.
struct LocalizationTests {
    /// The catalog in the source tree. The simulator can read the host's file system, so
    /// the test checks the file that is committed, not a compiled copy.
    private static let catalogURL = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Kinetfold/Resources/Localizable.xcstrings")

    @Test func everyStringHasAGermanTranslation() throws {
        let data = try Data(contentsOf: Self.catalogURL)
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        #expect(!strings.isEmpty)
        for (key, entry) in strings where entry["shouldTranslate"] as? Bool != false {
            let localizations = entry["localizations"] as? [String: Any]
            let german = localizations?["de"] as? [String: Any]
            let unit = german?["stringUnit"] as? [String: Any]
            let isTranslated =
                unit?["state"] as? String == "translated" || german?["variations"] != nil
            #expect(isTranslated, "Missing German translation: \(key)")
        }
    }

    @Test func valuesFollowTheLocale() {
        let german = Locale(identifier: "de_DE")
        #expect(NumberInput.format(62.5, locale: german) == "62,5")
        #expect(
            Measurement(value: 62.5, unit: UnitMass.kilograms)
                .formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(german))
                == "62,5 kg")
    }

    @Test func durationsDistancesAndPaces() {
        let english = Locale(identifier: "en_US")
        let german = Locale(identifier: "de_DE")
        #expect(WorkoutFormat.duration(30 * 60, locale: english) == "30 min")
        #expect(WorkoutFormat.duration(90 * 60, locale: english) == "1 hr, 30 min")
        #expect(WorkoutFormat.duration(150, locale: english) == "2 min, 30 sec")
        #expect(WorkoutFormat.distance(400, locale: english) == "400 m")
        #expect(WorkoutFormat.distance(1500, locale: english) == "1.5 km")
        #expect(WorkoutFormat.distance(1500, locale: german) == "1,5 km")
        // Metric even where the region uses miles.
        #expect(WorkoutFormat.distance(10_000, locale: english) == "10 km")
        #expect(WorkoutFormat.weight(12.5, locale: german) == "12,5 kg")
        #expect(WorkoutFormat.paceTime(245, locale: english) == "4:05")
        #expect(WorkoutFormat.paceTime(245, locale: german) == "4:05")
        // German abbreviations come from the system.
        #expect(WorkoutFormat.duration(30 * 60, locale: german).hasPrefix("30"))
    }
}
