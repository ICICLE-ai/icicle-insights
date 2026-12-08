import Fluent

/// Adds `admin_audit_events`, the record of changes administrators make.
struct AdminAuditEvents: AsyncMigration {
  func prepare(on database: any Database) async throws {
    try await database.schema(AdminAuditEvent.schema)
      .id()
      .field("actor", .string, .required)
      .field("method", .string, .required)
      .field("route", .string, .required)
      .field("path", .string, .required)
      .field("status", .int, .required)
      .field("created_at", .datetime)
      .create()
  }

  func revert(on database: any Database) async throws {
    try await database.schema(AdminAuditEvent.schema).delete()
  }
}
