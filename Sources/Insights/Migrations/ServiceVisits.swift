import Fluent
import FluentSQL
import SQLKit

/// Adds `portal_services`, the list of services visits may name, and `service_visit_daily`, the
/// counts.
///
/// No table holds who visited. Deduplication happens in Valkey, under a key that changes daily
/// and expires, so no visitor's identity or fingerprint ever reaches the database or its backups.
/// Additive, like every migration after `FirstMigration`.
struct ServiceVisits: AsyncMigration {
  /// Creates both tables, their keys and checks.
  func prepare(on database: any Database) async throws {
    // A service outlives its catalog resource: deleting the resource only unlinks it.
    try await database.schema("portal_services")
      .id()
      .field("portal_id", .string, .required)
      .field("name", .string, .required)
      .field("resource_id", .uuid, .references("resources", "id", onDelete: .setNull))
      .field("is_public", .bool, .required, .sql(.default(false)))
      .field("created_at", .datetime)
      .field("updated_at", .datetime)
      .unique(on: "portal_id")
      .create()

    // Restrict, not cascade: deleting a service with counts would silently erase its history,
    // so the API answers 409 instead.
    try await database.schema("service_visit_daily")
      .id()
      .field(
        "service_id", .uuid, .required, .references("portal_services", "id", onDelete: .restrict)
      )
      .field("day", .date, .required)
      .field("event", .string, .required)
      .field("audience", .string, .required)
      .field("count", .int, .required)
      .unique(on: "service_id", "day", "event", "audience")
      .create()

    guard let sql = database as? any SQLDatabase else { return }
    let events = VisitEvent.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    let audiences = VisitAudience.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    try await sql.raw(
      """
      ALTER TABLE portal_services
        ADD CONSTRAINT portal_services_portal_id_check
          CHECK (portal_id ~ '^[a-z0-9]+(-[a-z0-9]+)*$' AND length(portal_id) <= 64),
        ADD CONSTRAINT portal_services_name_check CHECK (length(btrim(name)) BETWEEN 1 AND 200)
      """
    ).run()
    try await sql.raw(
      """
      ALTER TABLE service_visit_daily
        ADD CONSTRAINT service_visit_daily_event_check CHECK (event IN (\(unsafeRaw: events))),
        ADD CONSTRAINT service_visit_daily_audience_check
          CHECK (audience IN (\(unsafeRaw: audiences))),
        ADD CONSTRAINT service_visit_daily_count_check CHECK (count >= 1)
      """
    ).run()
  }

  /// Drops both tables. The counts cannot be rebuilt from anything else.
  func revert(on database: any Database) async throws {
    try await database.schema("service_visit_daily").delete()
    try await database.schema("portal_services").delete()
  }
}
