import Vapor

import struct Foundation.Date

/// `POST /api/resources/{resourceID}/logins`: one completed UTC day of sign-in counts.
struct LoginDayReport: Content {
  /// `YYYY-MM-DD`, UTC. Must be a completed day: before today, and at most two years back.
  var day: String
  /// Every source with at least one sign-in that day. Empty means nobody signed in.
  var sources: [LoginSourceCount]
}

/// One source's counts within a ``LoginDayReport``.
struct LoginSourceCount: Content {
  var kind: LoginSourceKind
  /// What the source is called: *TACC*, *Ohio State University*, *ORCID*. 1–200 characters.
  var name: String
  /// Sign-ins that day, at least one.
  var logins: Int
  /// Distinct people who signed in that day, from one to `logins`.
  var uniqueUsers: Int
}

/// The reply to an accepted ``LoginDayReport``: what is now stored for that day.
struct LoginDayReceipt: Content {
  var day: String
  /// Sources stored for the day.
  var sources: Int
  /// Sign-ins across those sources.
  var logins: Int
}

/// How `GET /api/insights/logins` splits its series.
enum LoginGrouping: String, Codable, CaseIterable, Sendable {
  /// One series per ``LoginSourceKind``.
  case kind
  /// One series per named source, with small ones folded into `other`.
  case source
}

/// `GET /api/insights/logins`: daily sign-ins over a range, split by kind or by source.
struct LoginSeries: Content {
  /// `YYYY-MM-DD`, the first day of the range.
  var from: String
  /// `YYYY-MM-DD`, the last day of the range, inclusive.
  var to: String
  var groupBy: LoginGrouping
  /// Days Tapis reported, ascending. A day missing here is unknown, not zero.
  var reportedDays: [String]
  /// Largest first by sign-ins over the range, with `other` always last.
  var groups: [LoginGroup]
}

/// One line of a ``LoginSeries``.
struct LoginGroup: Content {
  /// The kind's raw value, `kind:name` for a source, or `other`.
  var key: String
  /// The source's name, or the kind's raw value when grouping by kind. Empty for `other`.
  var name: String
  /// The kind, absent for `other`, which mixes kinds.
  var kind: LoginSourceKind?
  /// Sign-ins over the range.
  var logins: Int
  /// One point per reported day, zero where this group had none.
  var points: [LoginPoint]
}

/// One reported day of a ``LoginGroup``.
struct LoginPoint: Content, Equatable {
  /// `YYYY-MM-DD`, UTC.
  var t: String
  var logins: Int
  /// The sum of each source's distinct people. Someone who used two sources that day is
  /// counted in both, so a group's figure can exceed the people behind it.
  var uniqueUsers: Int
}

/// `GET /api/admin/logins`: where sign-in counts may be posted.
struct LoginSettings: Content {
  /// The resource from `LOGIN_RESOURCE_ID`, or nil when it is unset and every post is refused.
  var resourceID: UUID?
}
