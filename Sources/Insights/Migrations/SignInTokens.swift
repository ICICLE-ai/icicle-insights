import Fluent
import SQLKit

/// Lets a service token post sign-ins without belonging to any resource.
///
/// Sign-ins were first filed under a portal resource named by `LOGIN_RESOURCE_ID`, only because
/// every token had to belong to one. That forced an administrator to invent a resource for the
/// portal, which the sweep then tried to collect from GitHub and failed on every time. Sign-ins
/// describe the portal as a whole, so they now belong to no resource, and the token that posts
/// them is a kind of its own.
///
/// - `service_tokens.purpose`: `metrics` (bound to one resource, as before) or `logins`.
/// - The sign-in tables lose `resource_id`; a day is unique on its own.
///
/// The sign-in tables are emptied first. No deployment had received a sign-in when this shipped,
/// and rows from several resources could not collapse onto one day without breaking its key.
struct SignInTokens: AsyncMigration {
  func prepare(on database: any Database) async throws {
    guard let sql = database as? any SQLDatabase else { return }
    let purposes = ServiceTokenPurpose.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    try await sql.raw(
      """
      ALTER TABLE service_tokens
        ADD COLUMN purpose text NOT NULL DEFAULT 'metrics',
        ALTER COLUMN resource_id DROP NOT NULL,
        ADD CONSTRAINT service_tokens_purpose_check CHECK (purpose IN (\(unsafeRaw: purposes))),
        ADD CONSTRAINT service_tokens_resource_check
          CHECK ((purpose = 'metrics') = (resource_id IS NOT NULL))
      """
    ).run()

    try await sql.raw("TRUNCATE login_source_daily, login_days").run()
    // Dropping the column drops the unique keys that included it.
    try await sql.raw(
      """
      ALTER TABLE login_source_daily
        DROP COLUMN resource_id,
        ADD CONSTRAINT login_source_daily_day_source_key UNIQUE (day, source_id)
      """
    ).run()
    try await sql.raw(
      """
      ALTER TABLE login_days
        DROP COLUMN resource_id,
        ADD CONSTRAINT login_days_day_key UNIQUE (day)
      """
    ).run()
  }

  /// Restores the resource columns, empty. Sign-in tokens and counts cannot be given a resource
  /// they never had, so both are deleted.
  func revert(on database: any Database) async throws {
    guard let sql = database as? any SQLDatabase else { return }
    try await sql.raw("TRUNCATE login_source_daily, login_days").run()
    for table in ["login_source_daily", "login_days"] {
      try await sql.raw(
        """
        ALTER TABLE \(unsafeRaw: table)
          ADD COLUMN resource_id uuid NOT NULL REFERENCES resources(id) ON DELETE CASCADE
        """
      ).run()
    }
    try await sql.raw(
      """
      ALTER TABLE login_source_daily
        DROP CONSTRAINT login_source_daily_day_source_key,
        ADD UNIQUE (resource_id, day, source_id)
      """
    ).run()
    try await sql.raw(
      "ALTER TABLE login_days DROP CONSTRAINT login_days_day_key, ADD UNIQUE (resource_id, day)"
    ).run()

    try await sql.raw("DELETE FROM service_tokens WHERE purpose <> 'metrics'").run()
    try await sql.raw(
      """
      ALTER TABLE service_tokens
        DROP CONSTRAINT service_tokens_resource_check,
        DROP CONSTRAINT service_tokens_purpose_check,
        DROP COLUMN purpose,
        ALTER COLUMN resource_id SET NOT NULL
      """
    ).run()
  }
}
