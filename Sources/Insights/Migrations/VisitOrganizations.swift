import Fluent
import FluentSQL
import SQLKit

/// Counts visits per organization, and adds `organizations`, the administrators' names for
/// email domains.
///
/// Rows counted before this have no organization. Signed-in ones become `unknown` rather than
/// being guessed at; anonymous ones stay empty, as every anonymous row will.
struct VisitOrganizations: AsyncMigration {
  /// Adds the column, widens the daily key to include it, and creates `organizations`. One
  /// transaction, so a failed step leaves the old key in place.
  func prepare(on database: any Database) async throws {
    try await database.transaction { try await apply(on: $0) }
  }

  private func apply(on database: any Database) async throws {
    try await database.schema("organizations")
      .id()
      .field("domain", .string, .required)
      .field("name", .string, .required)
      .field("type", .string, .required)
      .field("created_at", .datetime)
      .field("updated_at", .datetime)
      .unique(on: "domain")
      .create()

    guard let sql = database as? any SQLDatabase else { return }
    let types = OrganizationType.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    let fixed = [VisitOrganization.tacc, VisitOrganization.personal, VisitOrganization.unknown]
      .map { "'\($0)'" }.joined(separator: ", ")
    // Same shape `VisitOrganization.isDomain` accepts, so nothing else can be stored as text.
    let domain = "^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$"

    try await sql.raw(
      """
      ALTER TABLE organizations
        ADD CONSTRAINT organizations_domain_check
          CHECK (domain ~ '\(unsafeRaw: domain)' AND length(domain) <= 253),
        ADD CONSTRAINT organizations_name_check CHECK (length(btrim(name)) BETWEEN 1 AND 200),
        ADD CONSTRAINT organizations_type_check CHECK (type IN (\(unsafeRaw: types)))
      """
    ).run()

    try await sql.raw(
      "ALTER TABLE service_visit_daily ADD COLUMN organization text NOT NULL DEFAULT ''"
    ).run()
    try await sql.raw(
      """
      UPDATE service_visit_daily SET organization = \(bind: VisitOrganization.unknown)
      WHERE audience = \(bind: VisitAudience.signedIn.rawValue)
      """
    ).run()
    try await sql.raw(
      """
      ALTER TABLE service_visit_daily
        ADD CONSTRAINT service_visit_daily_organization_check CHECK (
          (audience = 'anonymous' AND organization = '')
          OR (audience = 'signed_in' AND (organization IN (\(unsafeRaw: fixed))
            OR (organization ~ '\(unsafeRaw: domain)' AND length(organization) <= 253))))
      """
    ).run()

    // Fluent named the old key after its columns, and PostgreSQL cut that name at 63 bytes, so
    // it is looked up rather than spelled out.
    try await sql.raw(
      """
      DO $$
      DECLARE old text;
      BEGIN
        SELECT conname INTO old FROM pg_constraint
        WHERE conrelid = 'service_visit_daily'::regclass AND contype = 'u';
        EXECUTE format('ALTER TABLE service_visit_daily DROP CONSTRAINT %I', old);
      END $$
      """
    ).run()
    try await sql.raw(
      """
      ALTER TABLE service_visit_daily ADD CONSTRAINT service_visit_daily_key
        UNIQUE (service_id, day, event, audience, organization)
      """
    ).run()
  }

  /// Folds every organization back together and drops `organizations`.
  ///
  /// One transaction, and no temporary table: a pooled connection would not see another's.
  func revert(on database: any Database) async throws {
    try await database.transaction { db in
      guard let sql = db as? any SQLDatabase else { return }
      try await sql.raw(
        """
        ALTER TABLE service_visit_daily
          DROP CONSTRAINT service_visit_daily_key,
          DROP CONSTRAINT service_visit_daily_organization_check
        """
      ).run()
      try await sql.raw(
        """
        WITH split AS (
          DELETE FROM service_visit_daily RETURNING service_id, day, event, audience, count
        )
        INSERT INTO service_visit_daily (id, service_id, day, event, audience, count)
        SELECT gen_random_uuid(), service_id, day, event, audience, sum(count)
        FROM split GROUP BY service_id, day, event, audience
        """
      ).run()
      try await sql.raw(
        """
        ALTER TABLE service_visit_daily
          DROP COLUMN organization,
          ADD CONSTRAINT service_visit_daily_key UNIQUE (service_id, day, event, audience)
        """
      ).run()
      try await db.schema("organizations").delete()
    }
  }
}
