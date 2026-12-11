import Fluent
import FluentPostgresDriver
import Foundation
import Vapor

/// Years a client may supply for a release or an expiration date. Wide enough for any real
/// value, narrow enough to catch a typo'd or defaulted year.
let supportedYears = 1970...2100

/// Validates that an integer is zero or greater.
/// - Returns: The unchanged validated value.
/// - Throws: `Abort(.badRequest)` when the value is negative.
func requireNonNegative(_ value: Int, _ field: String) throws -> Int {
  guard value >= 0 else {
    throw Abort(.badRequest, reason: "'\(field)' must be greater than or equal to 0.")
  }
  return value
}

/// Validates that a finite floating-point value is zero or greater.
/// - Returns: The unchanged validated value.
/// - Throws: `Abort(.badRequest)` when the value is negative or non-finite.
func requireNonNegative(_ value: Double, _ field: String) throws -> Double {
  guard value >= 0 else {
    throw Abort(.badRequest, reason: "'\(field)' must be greater than or equal to 0.")
  }
  return value
}

/// Trims surrounding whitespace and rejects an empty result.
/// - Returns: The normalized, nonblank string.
/// - Throws: `Abort(.badRequest)` when no non-whitespace content remains.
func requireNonBlank(_ value: String, _ field: String) throws -> String {
  let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !trimmed.isEmpty else {
    throw Abort(.badRequest, reason: "'\(field)' must not be empty.")
  }
  return trimmed
}

/// Validates that an integer lies inside an inclusive range.
/// - Returns: The unchanged validated value.
/// - Throws: `Abort(.badRequest)` when the value falls outside `range`.
func requireInRange(_ value: Int, _ range: ClosedRange<Int>, _ field: String) throws -> Int {
  guard range.contains(value) else {
    throw Abort(
      .badRequest,
      reason: "'\(field)' must be between \(range.lowerBound) and \(range.upperBound).",
    )
  }
  return value
}

/// Validates that a metric type is one a client may write.
///
/// The `*AllTime` types are derived: `MetricController` folds every accepted reading into its
/// counterpart, so a client writing one directly would be competing with the server for the same
/// row. The next sweep then either overwrites the hand-entered figure or accumulates on top of
/// it, and the divergence is silent — the total simply reads wrong forever.
/// - Returns: The unchanged recordable type.
/// - Throws: `Abort(.unprocessableEntity)` when the type is a derived all-time total.
func requireRecordable(_ type: MetricType) throws -> MetricType {
  guard !type.isAllTime else {
    throw Abort(
      .unprocessableEntity,
      reason:
        "'\(type.rawValue)' is a derived total maintained by the server. Record its collected "
        + "counterpart instead; the all-time figure updates automatically.",
    )
  }
  return type
}

/// Constructs a strict UTC calendar date and rejects normalized invalid dates.
///
/// `DateComponents.isValidDate` round-trips through the calendar, which is what rejects
/// February 30 and the month-13 rollover that `Calendar.date(from:)` silently normalizes.
/// - Returns: The requested date at midnight UTC.
/// - Throws: `Abort(.badRequest)` when the components do not form a real date.
func requireCalendarDate(year: Int, month: Int, day: Int = 1, _ field: String) throws -> Date {
  var components = DateComponents()
  components.calendar = Calendar(identifier: .gregorian)
  components.year = year
  components.month = month
  components.day = day

  guard components.isValidDate, let date = components.date else {
    throw Abort(.badRequest, reason: "'\(field)' is not a valid date.")
  }
  return date
}

/// Parses a strict `YYYY-MM-DD` calendar date as that day's midnight UTC.
/// - Returns: The day at midnight UTC.
/// - Throws: `Abort(.badRequest)` for any other shape, or a date that does not exist.
func requireDay(_ value: String, _ field: String) throws -> Date {
  guard let day = UTCDay.parse(value) else {
    throw Abort(.badRequest, reason: "'\(field)' must be a date in the form YYYY-MM-DD.")
  }
  return day
}

/// Validates an inclusive range of UTC days: `from` not after `to`, and at most `maxDays` apart.
///
/// Bounded because every day in the range is a row the database generates and a point the
/// response carries, per metric type or per resource, so an unbounded span is an unbounded query.
/// - Throws: `Abort(.badRequest)` naming whichever condition failed.
func requireDayRange(from: Date, to: Date, maxDays: Int) throws {
  guard from <= to else {
    throw Abort(.badRequest, reason: "'from' must be on or before 'to'.")
  }
  let span = UTCDay.calendar.dateComponents([.day], from: from, to: to).day ?? 0
  guard span <= maxDays else {
    throw Abort(
      .badRequest,
      reason: "'from' and 'to' may be at most \(maxDays) days apart; these are \(span).",
    )
  }
}

/// Validates that a date is later than the current instant.
/// - Returns: The unchanged future date.
/// - Throws: `Abort(.badRequest)` when the date is now or in the past.
func requireFuture(_ date: Date, _ field: String) throws -> Date {
  guard date > Date() else {
    throw Abort(.badRequest, reason: "'\(field)' must be in the future.")
  }
  return date
}

/// Runs `operation`, translating a database constraint violation into `409 Conflict`.
///
/// FluentPostgresDriver maps the SQLSTATE 23xxx integrity-violation codes onto
/// `DatabaseError.isConstraintFailure`, so this stays driver-agnostic.
///
/// Non-constraint errors pass through unchanged, so an infrastructure failure is never presented
/// to the caller as though they had sent a conflicting request.
func conflictOnConstraintFailure<T>(
  _ reason: String,
  _ operation: () async throws -> T,
) async throws -> T {
  do {
    return try await operation()
  } catch let error as any DatabaseError where error.isConstraintFailure {
    throw Abort(.conflict, reason: reason)
  }
}

/// Runs `operation`, translating only a unique-key violation into `409 Conflict`.
///
/// For a conflict that means "someone else got there first; retry". The broader
/// ``conflictOnConstraintFailure`` also catches check violations, which no retry can fix: the
/// sign-in webhook told Tapis to retry on 409, so a name the database's check refused was
/// resent forever.
func conflictOnUniqueViolation<T>(
  _ reason: String,
  _ operation: () async throws -> T,
) async throws -> T {
  do {
    return try await operation()
  } catch let error as PSQLError where error.serverInfo?[.sqlState] == "23505" {
    throw Abort(.conflict, reason: reason)
  }
}
