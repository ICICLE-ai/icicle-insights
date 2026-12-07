import Fluent
import SQLKit

/// Adds the three tables that hold daily portal sign-in counts by source.
///
/// - `login_sources`: one row per kind and name, such as *institution, Ohio State University*.
/// - `login_source_daily`: one row per resource, day and source, with the counts.
/// - `login_days`: one row per resource and day Tapis has reported, so a quiet day reads as zero
///   and a missing one as unknown.
///
/// The counts are checked in the database as well as by the webhook, so no other path can store a
/// day with more people than sign-ins. Additive, like every migration after `FirstMigration`.
struct PortalLogins: AsyncMigration {
  /// Creates the tables, their unique keys and their checks.
  func prepare(on database: any Database) async throws {
    // Text with a check, not an enum: see `LoginSourceKind`.
    try await database.schema("login_sources")
      .id()
      .field("kind", .string, .required)
      .field("name", .string, .required)
      .field("created_at", .datetime)
      .unique(on: "kind", "name")
      .create()

    // Cascade from the resource, like `metric_daily_totals`: the counts mean nothing without it.
    // Restrict from the source: a source in use is never deleted from under its counts.
    // The unique key is also the read path's index, by resource then day.
    try await database.schema("login_source_daily")
      .id()
      .field("resource_id", .uuid, .required, .references("resources", "id", onDelete: .cascade))
      .field(
        "source_id", .uuid, .required, .references("login_sources", "id", onDelete: .restrict)
      )
      .field("day", .date, .required)
      .field("logins", .int, .required)
      .field("unique_users", .int, .required)
      .field("created_at", .datetime)
      .unique(on: "resource_id", "day", "source_id")
      .create()

    try await database.schema("login_days")
      .id()
      .field("resource_id", .uuid, .required, .references("resources", "id", onDelete: .cascade))
      .field("day", .date, .required)
      .field("reported_at", .datetime, .required)
      .unique(on: "resource_id", "day")
      .create()

    guard let sql = database as? any SQLDatabase else { return }
    let kinds = LoginSourceKind.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    try await sql.raw(
      """
      ALTER TABLE login_sources
        ADD CONSTRAINT login_sources_kind_check CHECK (kind IN (\(unsafeRaw: kinds))),
        ADD CONSTRAINT login_sources_name_check CHECK (length(btrim(name)) BETWEEN 1 AND 200)
      """
    ).run()
    try await sql.raw(
      """
      ALTER TABLE login_source_daily
        ADD CONSTRAINT login_source_daily_counts_check
          CHECK (logins >= 1 AND unique_users >= 1 AND unique_users <= logins)
      """
    ).run()
  }

  /// Drops the tables. The counts in them cannot be rebuilt; Tapis would have to resend them.
  func revert(on database: any Database) async throws {
    try await database.schema("login_days").delete()
    try await database.schema("login_source_daily").delete()
    try await database.schema("login_sources").delete()
  }
}
