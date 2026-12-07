import Fluent

import struct Foundation.Date
import struct Foundation.UUID

/// How a person signed in to the ICICLE portal.
///
/// Stored as text with a check constraint rather than a PostgreSQL enum. Tapis may drop the social
/// providers later, and a check constraint is one statement to change. An enum value can never be
/// removed.
///
/// `CaseIterable` makes SwiftOpenAPI emit the allowed values instead of a bare string.
enum LoginSourceKind: String, Codable, CaseIterable, Sendable {
  /// A TACC account, signed in directly.
  case tacc
  /// An institution's identity provider, through Globus.
  case institution
  /// A Globus ID account, through Globus.
  case globusID = "globus_id"
  /// Google, GitHub or ORCID, through Globus.
  case social
}

/// One place people sign in from: a kind and the name Tapis reports for it.
///
/// Created on first sight by the logins webhook and never edited. A source is identified by its
/// kind and name together, because Tapis has no stable identifier to share and the names are what
/// the dashboard shows. Two spellings of one institution are two sources; that is Tapis's to fix
/// at the source, not ours to guess at.
final class LoginSource: Model, @unchecked Sendable {
  static let schema = "login_sources"

  @ID(key: .id)
  var id: UUID?

  @Field(key: "kind")
  var kind: LoginSourceKind

  /// The name as Tapis sent it, trimmed: *TACC*, *Ohio State University*, *ORCID*.
  @Field(key: "name")
  var name: String

  @Timestamp(key: "created_at", on: .create)
  var createdAt: Date?

  init() {}

  init(id: UUID? = nil, kind: LoginSourceKind, name: String) {
    self.id = id
    self.kind = kind
    self.name = name
  }
}

/// One source's counts for one resource on one UTC day.
///
/// A day's rows are replaced as a whole on every post for that day, so a resend corrects rather
/// than adds. Counts only: nothing here can name a person.
final class LoginSourceDaily: Model, @unchecked Sendable {
  static let schema = "login_source_daily"

  @ID(key: .id)
  var id: UUID?

  @Parent(key: "resource_id")
  var resource: Resource

  @Parent(key: "source_id")
  var source: LoginSource

  /// The UTC calendar day, stored as a PostgreSQL `date`.
  @Field(key: "day")
  var day: Date

  /// Sign-ins that day. At least one: a source with none is left out of the post.
  @Field(key: "logins")
  var logins: Int

  /// Distinct people who signed in that day, between one and `logins`.
  @Field(key: "unique_users")
  var uniqueUsers: Int

  @Timestamp(key: "created_at", on: .create)
  var createdAt: Date?

  init() {}

  init(
    id: UUID? = nil, resourceID: Resource.IDValue, sourceID: LoginSource.IDValue, day: Date,
    logins: Int, uniqueUsers: Int,
  ) {
    self.id = id
    $resource.id = resourceID
    $source.id = sourceID
    self.day = day
    self.logins = logins
    self.uniqueUsers = uniqueUsers
  }
}

/// A day Tapis has reported for a resource, with or without any sign-ins.
///
/// What separates a quiet day from a missing one. A day with no `LoginSourceDaily` rows is zero
/// when it has a row here and unknown when it does not, and the dashboard draws the two
/// differently.
final class LoginDay: Model, @unchecked Sendable {
  static let schema = "login_days"

  @ID(key: .id)
  var id: UUID?

  @Parent(key: "resource_id")
  var resource: Resource

  /// The UTC calendar day, stored as a PostgreSQL `date`.
  @Field(key: "day")
  var day: Date

  /// When the latest post for this day arrived.
  @Field(key: "reported_at")
  var reportedAt: Date

  init() {}

  init(id: UUID? = nil, resourceID: Resource.IDValue, day: Date, reportedAt: Date) {
    self.id = id
    $resource.id = resourceID
    self.day = day
    self.reportedAt = reportedAt
  }
}
