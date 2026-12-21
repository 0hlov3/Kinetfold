import Foundation
import SwiftData

/// Why a session operation was refused.
nonisolated enum SessionError: Error, Hashable, Sendable {
    /// Only one session can be in progress. Finish or abandon this one first.
    case anotherSessionInProgress(UUID)
    /// The scheduled workout is not planned (skipped or cancelled).
    case notStartable(PlanningStatus)
    /// A rest day cannot be started.
    case notAWorkout
    /// The session is not in progress, so it can no longer change.
    case notInProgress(SessionStatus)
    /// A stored value is invalid, so the session is left alone.
    case invalidStoredValue
}

/// The result of starting a scheduled workout.
nonisolated enum SessionStart {
    case started(WorkoutSession)
    /// The scheduled workout already had a session in progress, for example after the
    /// app was restarted; it is returned instead of starting another one.
    case resumed(WorkoutSession)

    var session: WorkoutSession {
        switch self {
        case .started(let session), .resumed(let session): session
        }
    }
}

extension WorkoutSession {
    var status: SessionStatus? { SessionStatus(rawValue: statusRaw) }
    var activity: ActivityKind? { ActivityKind(rawValue: activityRaw) }
    var day: LocalDate? { LocalDate(dayKey: dayKey) }
    var timeZone: TimeZone? { TimeZone(identifier: timeZoneIdentifier) }

    /// The workout as it was when the session started. Never changes afterwards.
    func snapshot() throws(PayloadError) -> WorkoutSnapshot {
        try PayloadCoding.decode(WorkoutSnapshot.self, from: snapshotData)
    }

    func log() throws(PayloadError) -> SessionLog {
        try PayloadCoding.decode(SessionLog.self, from: logData)
    }

    // MARK: Starting

    /// The session in progress, if any: the one to resume after the app restarts.
    static func inProgress(in context: ModelContext) throws -> WorkoutSession? {
        let inProgress = SessionStatus.inProgress.rawValue
        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.statusRaw == inProgress },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Starts a scheduled workout, or resumes its session if one is already in progress.
    ///
    /// Each attempt is a separate session linked to the same scheduled workout. Starting
    /// again after abandoning, or after completing, creates another attempt; the
    /// calendar status is derived from all of them (see `CalendarStatus`).
    ///
    /// Throws `anotherSessionInProgress` if a different session is running.
    static func start(
        _ scheduled: ScheduledWorkout, at now: Date, in timeZone: TimeZone,
        context: ModelContext
    ) throws -> SessionStart {
        guard let kind = scheduled.kind, let planningStatus = scheduled.planningStatus else {
            throw SessionError.invalidStoredValue
        }
        guard kind == .workout else { throw SessionError.notAWorkout }
        if let running = try inProgress(in: context) {
            guard running.scheduledWorkout?.id == scheduled.id else {
                throw SessionError.anotherSessionInProgress(running.id)
            }
            return .resumed(running)
        }
        guard planningStatus == .planned else { throw SessionError.notStartable(planningStatus) }

        // Freeze a copy of the scheduled workout's own snapshot.
        let snapshot = try scheduled.snapshot()
        return try context.commit {
            let session = try makeSession(snapshot: snapshot, at: now, in: timeZone)
            context.insert(session)
            session.scheduledWorkout = scheduled
            session.template = scheduled.template
            session.sourceTemplateID = scheduled.sourceTemplateID
            return .started(session)
        }
    }

    /// Starts a workout that was not scheduled, with a snapshot of `template`.
    static func startAdHoc(
        _ template: WorkoutTemplate, at now: Date, in timeZone: TimeZone, context: ModelContext
    ) throws -> WorkoutSession {
        if let running = try inProgress(in: context) {
            throw SessionError.anotherSessionInProgress(running.id)
        }
        let snapshot = try template.snapshot()
        return try context.commit {
            let session = try makeSession(snapshot: snapshot, at: now, in: timeZone)
            context.insert(session)
            session.template = template
            session.sourceTemplateID = template.id
            return session
        }
    }

    // MARK: During the session

    /// Changes the log and saves immediately, so nothing is lost if the app is
    /// terminated.
    ///
    /// `change` works on a copy. If it throws, or saving fails, the stored log is
    /// unchanged. If the stored log cannot be read, nothing is written.
    func updateLog(
        now: Date, in context: ModelContext, _ change: (inout SessionLog) throws -> Void
    ) throws {
        try requireInProgress()
        var log = try log()
        try change(&log)
        let data = try PayloadCoding.encode(log)
        try context.commit {
            logData = data
            updatedAt = now
        }
    }

    /// Ends the session as completed. Exercises that were not done keep their state
    /// (pending, deferred, or skipped): a workout can be finished early.
    func finish(at now: Date, in context: ModelContext) throws {
        try end(as: .completed, at: now, in: context)
    }

    /// Ends the session without completing it. The record is kept until the user
    /// deletes it.
    func abandon(at now: Date, in context: ModelContext) throws {
        try end(as: .cancelled, at: now, in: context)
    }

    // MARK: Helpers

    private static func makeSession(
        snapshot: WorkoutSnapshot, at now: Date, in timeZone: TimeZone
    ) throws -> WorkoutSession {
        WorkoutSession(
            startedAt: now, timeZoneIdentifier: timeZone.identifier,
            dayKey: LocalDate(now, in: timeZone).dayKey, title: snapshot.title,
            activityRaw: snapshot.activity.rawValue,
            snapshotData: try PayloadCoding.encode(snapshot),
            logData: try PayloadCoding.encode(SessionLog(for: snapshot.content)))
    }

    private func requireInProgress() throws(SessionError) {
        guard let status else { throw .invalidStoredValue }
        guard status == .inProgress else { throw .notInProgress(status) }
    }

    private func end(as status: SessionStatus, at now: Date, in context: ModelContext) throws {
        try requireInProgress()
        try context.commit {
            statusRaw = status.rawValue
            endedAt = now
            updatedAt = now
        }
    }
}
