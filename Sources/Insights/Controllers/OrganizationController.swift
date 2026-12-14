import Fluent
import SQLKit
import Vapor
import VaporToOpenAPI

import struct Foundation.UUID

/// Which organizations open and use each portal service, and the administrators' names for them.
///
/// Visits keep only the email domain of a signed-in visitor (see ``VisitOrganization``). This
/// controller names those domains and reads the counts back by organization.
///
/// A small organization's count can point at one person: "1 visit from a five-person company"
/// is nearly a name. So the public breakdown moves every day on which fewer than
/// ``minimumPublicCount`` people from an organization opened or used a service into one
/// "Other organizations" row. Administrators see every row.
struct OrganizationController: RouteCollection {
  /// Below this many people on one day, for one service and event, an organization's visits are
  /// merged for public readers.
  static let minimumPublicCount = 5

  /// Most organizations one import may carry. Enough for a researched list, small enough to keep
  /// the request bounded.
  static let maximumImport = 2000

  /// Mounts the public breakdown and the administrators' organization list.
  func boot(routes: any RoutesBuilder) throws {
    routes.grouped("insights", "visits").get("organizations", use: breakdown)
      .openAPI(
        tags: "Insights",
        summary: "Signed-in visits per organization",
        description:
          "Days on which fewer than \(Self.minimumPublicCount) people from an organization "
          + "opened or used a service are merged into one row, except for administrators.",
        query: .type(BreakdownQuery.self),
        response: .type(VisitOrganizationBreakdown.self)
      )

    let admin = routes.grouped("organizations").grouped(Require.admin)
    admin.get(use: index)
      .openAPI(
        tags: "Visits", summary: "List named organizations",
        response: .type([Organization.Public].self), auth: .bearer())
    admin.get("unclassified", use: unclassified)
      .openAPI(
        tags: "Visits", summary: "Domains with visits but no organization yet",
        response: .type([UnclassifiedDomain].self), auth: .bearer())
    admin.post(use: create)
      .openAPI(
        tags: "Visits", summary: "Name an organization",
        body: .type(Organization.Write.self), response: .type(Organization.Public.self),
        statusCode: 201, auth: .bearer())
    admin.on(.POST, "import", body: .collect(maxSize: "512kb"), use: importMany)
      .openAPI(
        tags: "Visits", summary: "Add or replace many organizations by domain",
        body: .type([Organization.Write].self), response: .type(OrganizationImport.self),
        auth: .bearer())
    admin.put(":organizationID", use: update)
      .openAPI(
        tags: "Visits", summary: "Replace an organization's name and type",
        body: .type(Organization.Write.self), response: .type(Organization.Public.self),
        auth: .bearer())
    admin.delete(":organizationID", use: delete)
      .openAPI(
        tags: "Visits", summary: "Forget an organization's name", statusCode: 204, auth: .bearer())
  }

  /// Parameters of `GET /insights/visits/organizations`.
  struct BreakdownQuery: Content {
    /// First day, `YYYY-MM-DD`, UTC. Defaults to 90 days before `to`.
    var from: String?
    /// Last day, inclusive, `YYYY-MM-DD`, UTC. Defaults to today.
    var to: String?
    /// Only this service, by its portal id.
    var service: String?
  }

  // MARK: - Breakdown

  /// One summed count, as the breakdown query returns it.
  private struct Row: Decodable {
    var organization: String
    var portalID: String
    var name: String
    var event: String
    var count: Int
  }

  @Sendable
  /// Signed-in opens and uses per organization, each with the services behind them.
  ///
  /// Anonymous visits have no organization and are left out. So are sign-ins through Google,
  /// GitHub or ORCID, as everywhere visits are read.
  func breakdown(req: Request) async throws -> VisitOrganizationBreakdown {
    let query = try req.query.decode(BreakdownQuery.self)
    let scope = try InsightsController.scope(
      .init(from: query.from, to: query.to, platform: nil, resourceID: nil))
    let service = try query.service.map(VisitController.requirePortalID)
    guard let sql = req.db as? any SQLDatabase else {
      throw Abort(.internalServerError, reason: "Visits need an SQL database.")
    }

    let grouped = req.auth.get(TapisUser.self)?.isAdmin != true
    let filter: SQLQueryString = service.map { "AND s.portal_id = \(bind: $0)" } ?? ""
    // For the public, a daily row under the threshold counts toward "Other organizations".
    // Thresholding the range's sum instead let one person who visited on five days be named,
    // and sliding `from` a day at a time then dated each visit. A daily row counts distinct
    // people, so every number left under a name comes from days with enough people behind it.
    let small: SQLQueryString =
      grouped ? "d.count < \(bind: Self.minimumPublicCount)" : "false"
    let rows = try await sql.raw(
      """
      SELECT CASE WHEN \(small) THEN \(bind: VisitOrganization.other) ELSE d.organization END
          AS organization,
        s.portal_id AS "portalID", s.name, d.event, sum(d.count)::bigint AS count
      FROM service_visit_daily d JOIN portal_services s ON s.id = d.service_id
      WHERE d.audience = \(bind: VisitAudience.signedIn.rawValue)
        AND d.organization <> \(bind: VisitOrganization.provider)
        AND d.day BETWEEN \(bind: scope.fromDay)::date AND \(bind: scope.toDay)::date
        \(filter)
      GROUP BY 1, s.portal_id, s.name, d.event
      """
    ).all(decoding: Row.self)

    let named = Dictionary(
      try await Organization.query(on: req.db).all().map { ($0.domain, $0) },
      uniquingKeysWith: { first, _ in first })

    var byOrganization: [String: [String: VisitOrganizationService]] = [:]
    for row in rows {
      var entry =
        byOrganization[row.organization]?[row.portalID]
        ?? VisitOrganizationService(portalID: row.portalID, name: row.name, opened: 0, used: 0)
      if row.event == VisitEvent.used.rawValue {
        entry.used += row.count
      } else {
        entry.opened += row.count
      }
      byOrganization[row.organization, default: [:]][row.portalID] = entry
    }

    let shown = byOrganization.map { key, services in
      key == VisitOrganization.other
        ? Self.count(
          key: key, name: "Other organizations", kind: "grouped",
          services: Array(services.values))
        : Self.count(key: key, organization: named[key], services: Array(services.values))
    }
    // Built from the rows as shown, so the merged visits stay under "grouped". Totals by type
    // taken before merging gave a small organization away whenever few share its type.
    let kinds = Dictionary(grouping: shown, by: \.kind).map { kind, members in
      VisitKindCount(
        kind: kind, opened: members.reduce(0) { $0 + $1.opened },
        used: members.reduce(0) { $0 + $1.used })
    }

    return VisitOrganizationBreakdown(
      from: scope.fromDay,
      to: scope.toDay,
      service: service,
      grouped: grouped,
      minimumPublicCount: Self.minimumPublicCount,
      organizations: shown.sorted {
        // The merged row goes last whatever its size, so it never reads as the leader.
        ($0.kind != "grouped" ? 1 : 0, $0.opened, $1.name)
          > ($1.kind != "grouped" ? 1 : 0, $1.opened, $0.name)
      },
      kinds: kinds.sorted { ($0.opened, $1.kind) > ($1.opened, $0.kind) },
    )
  }

  /// One organization's row, labelled from its name when an administrator gave one.
  private static func count(
    key: String, organization: Organization?, services: [VisitOrganizationService]
  ) -> VisitOrganizationCount {
    let (name, kind): (String, String) =
      switch key {
      // A research center at UT Austin, so typed like any university.
      case VisitOrganization.tacc:
        ("Texas Advanced Computing Center", OrganizationType.academia.rawValue)
      case VisitOrganization.unknown: ("Unknown", "unclassified")
      default: (organization?.name ?? key, organization?.type.rawValue ?? "unclassified")
      }
    return count(key: key, name: name, kind: kind, services: services)
  }

  private static func count(
    key: String, name: String, kind: String, services: [VisitOrganizationService]
  ) -> VisitOrganizationCount {
    VisitOrganizationCount(
      key: key,
      name: name,
      kind: kind,
      opened: services.reduce(0) { $0 + $1.opened },
      used: services.reduce(0) { $0 + $1.used },
      services: services.sorted { ($0.opened, $1.name) > ($1.opened, $0.name) },
    )
  }

  // MARK: - Organization list

  @Sendable
  /// Every named organization, by name.
  func index(req: Request) async throws -> [Organization.Public] {
    try await Organization.query(on: req.db).sort(\.$name).all().map { try $0.toPublic() }
  }

  @Sendable
  /// Domains that visits came from but nobody has named yet, most visited first.
  ///
  /// The to-do list for classifying: each answer here is one row to add.
  func unclassified(req: Request) async throws -> [UnclassifiedDomain] {
    guard let sql = req.db as? any SQLDatabase else {
      throw Abort(.internalServerError, reason: "Visits need an SQL database.")
    }
    return try await sql.raw(
      """
      SELECT d.organization AS domain, sum(d.count)::bigint AS visits
      FROM service_visit_daily d LEFT JOIN organizations o ON o.domain = d.organization
      WHERE o.id IS NULL AND d.organization LIKE '%.%'
      GROUP BY d.organization
      ORDER BY visits DESC, domain
      """
    ).all(decoding: UnclassifiedDomain.self)
  }

  @Sendable
  /// Names one organization. Its past visits take the name too.
  func create(req: Request) async throws -> Response {
    let input = try Self.validate(try req.content.decode(Organization.Write.self))
    let organization = Organization(domain: input.domain, name: input.name, type: input.type)
    try await conflictOnConstraintFailure("'\(input.domain)' is already named.") {
      try await organization.create(on: req.db)
    }
    return try await organization.toPublic().encodeResponse(status: .created, for: req)
  }

  @Sendable
  /// Adds or replaces organizations by domain, all or none.
  ///
  /// For a researched list: re-importing a corrected list updates the rows already there.
  func importMany(req: Request) async throws -> OrganizationImport {
    let inputs = try req.content.decode([Organization.Write].self)
    guard inputs.count <= Self.maximumImport else {
      throw Abort(
        .badRequest, reason: "Import at most \(Self.maximumImport) organizations at a time.")
    }
    // Later entries win, so a list that names a domain twice behaves like two imports in order.
    var byDomain: [String: Organization.Write] = [:]
    for (index, input) in inputs.enumerated() {
      do {
        let valid = try Self.validate(input)
        byDomain[valid.domain] = valid
      } catch let error as Abort {
        throw Abort(.badRequest, reason: "Entry \(index + 1): \(error.reason)")
      }
    }

    // Sorted so two imports at once lock shared rows in the same order and cannot deadlock.
    let entries = byDomain.values.sorted { $0.domain < $1.domain }
    try await req.db.transaction { db in
      guard let sql = db as? any SQLDatabase else {
        throw Abort(.internalServerError, reason: "Organizations need an SQL database.")
      }
      for input in entries {
        try await sql.raw(
          """
          INSERT INTO organizations (id, domain, name, type, created_at, updated_at)
          VALUES (\(bind: UUID()), \(bind: input.domain), \(bind: input.name),
            \(bind: input.type.rawValue), now(), now())
          ON CONFLICT (domain) DO UPDATE
          SET name = excluded.name, type = excluded.type, updated_at = now()
          """
        ).run()
      }
    }
    return OrganizationImport(imported: byDomain.count)
  }

  @Sendable
  /// Replaces an organization's name and type. Its domain never changes.
  func update(req: Request) async throws -> Organization.Public {
    let organization = try await Self.find(req)
    let input = try req.content.decode(Organization.Write.self)
    organization.name = try Self.requireName(input.name)
    organization.type = input.type
    try await organization.save(on: req.db)
    return try organization.toPublic()
  }

  @Sendable
  /// Forgets a name. Visits are untouched and show the bare domain again.
  func delete(req: Request) async throws -> HTTPStatus {
    try await Self.find(req).delete(on: req.db)
    return .noContent
  }

  private static func find(_ req: Request) async throws -> Organization {
    guard
      let organization = try await Organization.find(
        req.parameters.get("organizationID"), on: req.db)
    else { throw Abort(.notFound) }
    return organization
  }

  /// Checks a name and reduces the domain to the form visits are counted under.
  ///
  /// `cse.osu.edu` becomes `osu.edu`, because that is all a visit from it records. A sign-in
  /// provider such as `github.com` is refused: it names no organization. So is a bare public
  /// suffix such as `pv.it`, a region under which many organizations register.
  static func validate(_ input: Organization.Write) throws -> Organization.Write {
    let domain = input.domain.trimmingCharacters(in: .whitespaces).lowercased()
    let key = VisitOrganization.key(forUsername: "_@\(domain)")
    guard VisitOrganization.isDomain(key) else {
      let reason =
        if key == VisitOrganization.provider {
          "'\(domain)' is a sign-in provider, not an organization."
        } else if VisitOrganization.isDomain(domain) {
          "'\(domain)' is a public suffix, not a single organization."
        } else {
          "'domain' must be a domain name, such as osu.edu."
        }
      throw Abort(.badRequest, reason: reason)
    }
    return Organization.Write(domain: key, name: try requireName(input.name), type: input.type)
  }

  /// A nonblank name of at most 200 characters, the limit the table also enforces.
  static func requireName(_ value: String) throws -> String {
    let name = try requireNonBlank(value, "name")
    guard name.count <= 200 else {
      throw Abort(.badRequest, reason: "'name' must be at most 200 characters.")
    }
    return name
  }
}
