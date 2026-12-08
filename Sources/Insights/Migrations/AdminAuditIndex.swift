import Fluent
import SQLKit

/// Indexes `admin_audit_events` by time, newest first, which is the only order it is read in.
///
/// The table has no retention, so without this every read of the change log sorts all of it.
struct AdminAuditIndex: AsyncMigration {
  func prepare(on database: any Database) async throws {
    guard let sql = database as? any SQLDatabase else { return }
    try await sql.raw(
      """
      CREATE INDEX idx_admin_audit_events_created_at
        ON admin_audit_events (created_at DESC)
      """
    ).run()
  }

  func revert(on database: any Database) async throws {
    guard let sql = database as? any SQLDatabase else { return }
    try await sql.raw("DROP INDEX IF EXISTS idx_admin_audit_events_created_at").run()
  }
}
