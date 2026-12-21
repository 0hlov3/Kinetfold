import Foundation

/// A value stored as a versioned JSON document inside a SwiftData `Data` attribute.
///
/// The format version is the contract between app versions. Bump
/// `currentFormatVersion` whenever an older app could not read a new document *without
/// losing information*, for example a new enum case or a new field that matters. An
/// older app then refuses the document with `PayloadError.unsupportedFormatVersion`
/// instead of misreading it, or dropping the new field when it saves.
nonisolated protocol VersionedPayload: Codable, Sendable {
    static var currentFormatVersion: Int { get }
}

/// Why a stored payload could not be read.
nonisolated enum PayloadError: Error, Hashable, Sendable {
    /// There is no payload at all.
    case missing
    /// The payload was written by a newer format this app does not understand.
    case unsupportedFormatVersion(Int)
    /// The bytes are not a valid document of the expected type.
    case corrupt(String)
}

/// Encodes and decodes `VersionedPayload` values as
/// `{"formatVersion": 1, "payload": {...}}`.
///
/// Decoding never modifies the stored bytes. Callers keep the original `Data` when
/// decoding fails and must not write over it, so an unreadable document survives until
/// an app version that understands it.
nonisolated enum PayloadCoding {
    static func encode<Payload: VersionedPayload>(_ payload: Payload) throws -> Data {
        let encoder = JSONEncoder()
        // Sorted keys make the output deterministic, so identical values produce
        // identical bytes and fixtures can be compared byte for byte.
        encoder.outputFormatting = [.sortedKeys]
        // Dates are seconds since 2001-01-01 (Foundation's reference date) as a Double:
        // exact, unlike ISO 8601 strings, which drop fractions of a second. Set
        // explicitly because it is part of the format.
        encoder.dateEncodingStrategy = .deferredToDate
        return try encoder.encode(
            Envelope(formatVersion: Payload.currentFormatVersion, payload: payload))
    }

    static func decode<Payload: VersionedPayload>(
        _ type: Payload.Type, from data: Data?
    ) throws(PayloadError) -> Payload {
        guard let data, !data.isEmpty else { throw .missing }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        let header: Header
        do {
            header = try decoder.decode(Header.self, from: data)
        } catch {
            throw .corrupt("No format version: \(error)")
        }
        guard (1...Payload.currentFormatVersion).contains(header.formatVersion) else {
            throw .unsupportedFormatVersion(header.formatVersion)
        }
        // Only version 1 exists. A later version adds a `switch` on
        // `header.formatVersion` here that decodes the old shape and converts it.
        do {
            return try decoder.decode(Envelope<Payload>.self, from: data).payload
        } catch {
            throw .corrupt("\(error)")
        }
    }

    private struct Header: Decodable {
        let formatVersion: Int
    }

    private struct Envelope<Payload: Codable>: Codable {
        let formatVersion: Int
        let payload: Payload
    }
}

nonisolated extension WorkoutContent: VersionedPayload {
    static let currentFormatVersion = 1
}

nonisolated extension WorkoutSnapshot: VersionedPayload {
    static let currentFormatVersion = 1
}

// MARK: - Enum coding with explicit discriminators
//
// Enums with associated values are encoded by hand as `{"type": "<name>", ...}`. The
// synthesized encoding would derive keys from case and parameter names, so renaming a
// case in Swift would silently change the stored format. Unknown `type` values throw
// instead of being guessed.

nonisolated private enum DiscriminatorKey: String, CodingKey {
    case type
}

nonisolated private func unknownType(
    _ type: String, of name: String, in decoder: any Decoder
) -> DecodingError {
    .dataCorrupted(
        .init(codingPath: decoder.codingPath, debugDescription: "Unknown \(name) type '\(type)'"))
}

nonisolated extension WorkoutContent: Codable {
    private enum CodingKeys: String, CodingKey {
        case endurance, strength, general
    }

    init(from decoder: any Decoder) throws {
        let type = try decoder.container(keyedBy: DiscriminatorKey.self)
            .decode(String.self, forKey: .type)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch type {
        case "endurance":
            self = .endurance(try container.decode(EnduranceWorkout.self, forKey: .endurance))
        case "strength":
            self = .strength(try container.decode(StrengthWorkout.self, forKey: .strength))
        case "general":
            self = .general(try container.decode(GeneralWorkout.self, forKey: .general))
        default:
            throw unknownType(type, of: "workout content", in: decoder)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var discriminator = encoder.container(keyedBy: DiscriminatorKey.self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .endurance(let workout):
            try discriminator.encode("endurance", forKey: .type)
            try container.encode(workout, forKey: .endurance)
        case .strength(let workout):
            try discriminator.encode("strength", forKey: .type)
            try container.encode(workout, forKey: .strength)
        case .general(let workout):
            try discriminator.encode("general", forKey: .type)
            try container.encode(workout, forKey: .general)
        }
    }
}

nonisolated extension EnduranceBlock: Codable {
    private enum CodingKeys: String, CodingKey {
        case step
        case repeatBlock = "repeat"
    }

    init(from decoder: any Decoder) throws {
        let type = try decoder.container(keyedBy: DiscriminatorKey.self)
            .decode(String.self, forKey: .type)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch type {
        case "step":
            self = .step(try container.decode(WorkoutStep.self, forKey: .step))
        case "repeat":
            self = .repeated(try container.decode(RepeatBlock.self, forKey: .repeatBlock))
        default:
            throw unknownType(type, of: "endurance block", in: decoder)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var discriminator = encoder.container(keyedBy: DiscriminatorKey.self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .step(let step):
            try discriminator.encode("step", forKey: .type)
            try container.encode(step, forKey: .step)
        case .repeated(let block):
            try discriminator.encode("repeat", forKey: .type)
            try container.encode(block, forKey: .repeatBlock)
        }
    }
}

nonisolated extension StepGoal: Codable {
    private enum CodingKeys: String, CodingKey {
        case seconds, meters
    }

    init(from decoder: any Decoder) throws {
        let type = try decoder.container(keyedBy: DiscriminatorKey.self)
            .decode(String.self, forKey: .type)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch type {
        case "time": self = .time(seconds: try container.decode(Double.self, forKey: .seconds))
        case "distance":
            self = .distance(meters: try container.decode(Double.self, forKey: .meters))
        case "open": self = .open
        default: throw unknownType(type, of: "step goal", in: decoder)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var discriminator = encoder.container(keyedBy: DiscriminatorKey.self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .time(let seconds):
            try discriminator.encode("time", forKey: .type)
            try container.encode(seconds, forKey: .seconds)
        case .distance(let meters):
            try discriminator.encode("distance", forKey: .type)
            try container.encode(meters, forKey: .meters)
        case .open:
            try discriminator.encode("open", forKey: .type)
        }
    }
}

nonisolated extension IntensityTarget: Codable {
    private enum CodingKeys: String, CodingKey {
        case zone
        case fastestSecondsPerKilometer, slowestSecondsPerKilometer
        case lowWatts, highWatts
    }

    init(from decoder: any Decoder) throws {
        let type = try decoder.container(keyedBy: DiscriminatorKey.self)
            .decode(String.self, forKey: .type)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch type {
        case "heartRateZone":
            self = .heartRateZone(try container.decode(Int.self, forKey: .zone))
        case "pace":
            self = .pace(
                fastestSecondsPerKilometer: try container.decode(
                    Double.self, forKey: .fastestSecondsPerKilometer),
                slowestSecondsPerKilometer: try container.decode(
                    Double.self, forKey: .slowestSecondsPerKilometer))
        case "power":
            self = .power(
                lowWatts: try container.decode(Int.self, forKey: .lowWatts),
                highWatts: try container.decode(Int.self, forKey: .highWatts))
        default:
            throw unknownType(type, of: "intensity target", in: decoder)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var discriminator = encoder.container(keyedBy: DiscriminatorKey.self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .heartRateZone(let zone):
            try discriminator.encode("heartRateZone", forKey: .type)
            try container.encode(zone, forKey: .zone)
        case .pace(let fastest, let slowest):
            try discriminator.encode("pace", forKey: .type)
            try container.encode(fastest, forKey: .fastestSecondsPerKilometer)
            try container.encode(slowest, forKey: .slowestSecondsPerKilometer)
        case .power(let low, let high):
            try discriminator.encode("power", forKey: .type)
            try container.encode(low, forKey: .lowWatts)
            try container.encode(high, forKey: .highWatts)
        }
    }
}
