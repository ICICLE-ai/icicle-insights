import Fluent
import Foundation
import SQLKit
import Testing
import VaporTesting

@testable import Insights

@Suite("Organization Controller", .serialized)
struct OrganizationControllerTests {
  private let portal = "https://icicleai.tapis.io"

  private func withVisitsApp(_ test: (Application) async throws -> Void) async throws {
    try await withInsightsApp(setUp: { $0.visitOrigins = [portal] }, test)
  }

  @discardableResult
  private func listService(
    _ portalID: String, isPublic: Bool = false, on app: Application
  ) async throws -> PortalService {
    let service = PortalService(portalID: portalID, name: portalID, isPublic: isPublic)
    try await service.create(on: app.db)
    return service
  }

  private func visit(
    _ service: String, token: String? = nil, on app: Application,
    expect status: HTTPStatus = .noContent
  ) async throws {
    var headers: HTTPHeaders = ["X-Forwarded-For": "203.0.113.7", "Origin": portal]
    if let token { headers.add(name: .authorization, value: "Bearer \(token)") }
    try await app.testing().test(
      .POST, "api/visits", headers: headers,
      beforeRequest: { req in try req.content.encode(VisitReport(service: service)) },
      afterResponse: { res async throws in #expect(res.status == status) },
    )
  }

  /// Writes a day's signed-in opens for one organization directly, as many visitors would.
  private func seed(
    _ service: PortalService, organization: String, opened: Int, daysAgo: Int = 0,
    on app: Application
  ) async throws {
    let sql = try #require(app.db as? any SQLDatabase)
    let day = UTCDay.string(from: Date().addingTimeInterval(Double(-daysAgo) * 86_400))
    try await sql.raw(
      """
      INSERT INTO service_visit_daily (id, service_id, day, event, audience, organization, count)
      VALUES (\(bind: UUID()), \(bind: try service.requireID()),
        \(bind: day)::date, 'opened', 'signed_in',
        \(bind: organization), \(bind: opened))
      """
    ).run()
  }

  private func breakdown(
    headers: HTTPHeaders = [:], on app: Application
  ) async throws -> VisitOrganizationBreakdown {
    var result: VisitOrganizationBreakdown?
    try await app.testing().test(
      .GET, "api/insights/visits/organizations", headers: headers,
      afterResponse: { res async throws in
        #expect(res.status == .ok)
        result = try res.content.decode(VisitOrganizationBreakdown.self)
      },
    )
    return try #require(result)
  }

  // MARK: - Keys

  @Test(arguments: [
    ("ada", "tacc"),
    ("ada@osu.edu", "osu.edu"),
    ("ada@cse.OSU.edu", "osu.edu"),
    ("alan@cs.ox.ac.uk", "ox.ac.uk"),
    // Regional suffixes the old two-letter heuristic missed, from the Public Suffix List.
    ("x@smatteo.pv.it", "smatteo.pv.it"),
    ("x@ward.smatteo.pv.it", "smatteo.pv.it"),
    ("x@ualberta.ab.ca", "ualberta.ab.ca"),
    // A bare public suffix names no single organization.
    ("x@pv.it", "unknown"),
    ("x@ab.ca", "unknown"),
    ("x@edu.au", "unknown"),
    ("x@co.uk", "unknown"),
    // A wildcard parent that is not itself a rule is an ordinary domain under `jp`.
    ("x@kawasaki.jp", "kawasaki.jp"),
    // An exception (`!city.kawasaki.jp`) under a wildcard (`*.kawasaki.jp`).
    ("x@a.city.kawasaki.jp", "city.kawasaki.jp"),
    // A wildcard (`*.sch.uk`) under a two-label suffix.
    ("x@school.lea.sch.uk", "school.lea.sch.uk"),
    // A deep exact rule, as US school districts register under.
    ("x@school.k12.oh.us", "school.k12.oh.us"),
    // A wildcard rule (`*.ck`) and its exception (`!www.ck`).
    ("x@foo.bar.ck", "foo.bar.ck"),
    ("x@a.www.ck", "www.ck"),
    // A top-level domain the list does not know counts as a one-label suffix.
    ("x@dept.example.notarealtld", "example.notarealtld"),
    ("grace@ornl.gov", "ornl.gov"),
    ("someone@gmail.com", "provider"),
    ("someone@mail.googlemail.com", "provider"),
    ("someone@github.com", "provider"),
    ("someone@github", "provider"),
    ("0000-0002-1825-0097@orcid.org", "provider"),
    ("x@localhost", "unknown"),
    ("x@osu.edu'; DROP TABLE organizations; --", "unknown"),
    ("x@-bad.edu", "unknown"),
  ])
  func `A username becomes its organization key`(username: String, key: String) {
    #expect(VisitOrganization.key(forUsername: username) == key)
  }

  @Test
  func `A visit records only the visitor's domain`() async throws {
    try await withVisitsApp { app in
      try await listService("insights", isPublic: true, on: app)
      for username in ["ada@osu.edu", "grace@cse.osu.edu", "linus"] {
        try await visit(
          "insights", token: try await signTapisToken(on: app, username: username), on: app)
      }
      try await visit("insights", on: app)

      let rows = try await ServiceVisitDaily.query(on: app.db).all()
      let byOrganization = Dictionary(grouping: rows, by: \.organization)
        .mapValues { $0.reduce(0) { $0 + $1.count } }
      #expect(byOrganization == ["osu.edu": 2, "tacc": 1, "": 1])
    }
  }

  // MARK: - Breakdown

  @Test
  func `The public breakdown merges small organizations, administrators see all`() async throws {
    try await withVisitsApp { app in
      let labeler = try await listService("smart-labeler", on: app)
      try await seed(labeler, organization: "osu.edu", opened: 6, on: app)
      try await seed(labeler, organization: "smallco.com", opened: 1, on: app)
      try await seed(labeler, organization: "tacc", opened: 2, on: app)
      // Google, GitHub and ORCID sign-ins are left out of every view, however many there are.
      try await seed(labeler, organization: "provider", opened: 9, on: app)
      try await Organization(domain: "osu.edu", name: "Ohio State", type: .academia)
        .create(on: app.db)

      let publicView = try await breakdown(on: app)
      #expect(publicView.grouped)
      #expect(publicView.organizations.map(\.name) == ["Ohio State", "Other organizations"])
      #expect(publicView.organizations.map(\.opened) == [6, 3])
      #expect(!publicView.organizations.contains { $0.key == "smallco.com" })
      let kinds = Dictionary(uniqueKeysWithValues: publicView.kinds.map { ($0.kind, $0.opened) })
      // Taken after the merge: SmallCo's 1 and TACC's 2 are under "grouped", not their types.
      #expect(kinds == ["academia": 6, "grouped": 3])

      let adminView = try await breakdown(headers: app.adminAuth, on: app)
      #expect(!adminView.grouped)
      #expect(adminView.organizations.map(\.key) == ["osu.edu", "tacc", "smallco.com"])
      #expect(adminView.organizations[1].name == "Texas Advanced Computing Center")
      #expect(adminView.organizations.first?.services.first?.portalID == "smart-labeler")
    }
  }

  @Test
  func `One person visiting on many days is never named in public`() async throws {
    try await withVisitsApp { app in
      let labeler = try await listService("smart-labeler", on: app)
      // One person from TinyCo, five separate days: five in the range, but never five people.
      for daysAgo in 0..<5 {
        try await seed(labeler, organization: "tinyco.com", opened: 1, daysAgo: daysAgo, on: app)
      }
      try await seed(labeler, organization: "osu.edu", opened: 5, daysAgo: 1, on: app)

      let publicView = try await breakdown(on: app)
      #expect(publicView.organizations.map(\.key) == ["osu.edu", "other"])
      #expect(publicView.organizations.map(\.opened) == [5, 5])

      let adminView = try await breakdown(headers: app.adminAuth, on: app)
      #expect(adminView.organizations.first { $0.key == "tinyco.com" }?.opened == 5)
    }
  }

  @Test
  func `Provider sign-ins are left out of the service totals too`() async throws {
    try await withVisitsApp { app in
      let labeler = try await listService("smart-labeler", on: app)
      try await seed(labeler, organization: "osu.edu", opened: 4, on: app)
      try await seed(labeler, organization: "provider", opened: 7, on: app)

      try await app.testing().test(
        .GET, "api/insights/visits",
        afterResponse: { res async throws in
          let series = try res.content.decode(VisitSeries.self)
          #expect(series.services.first?.totals.openedSignedIn == 4)
        },
      )
    }
  }

  // MARK: - Organization list

  @Test
  func `Imports normalize domains, replace by domain and refuse providers and suffixes`() async throws {
    try await withVisitsApp { app in
      let first: [Organization.Write] = [
        .init(domain: "cse.osu.edu", name: "OSU", type: .academia),
        .init(domain: "ornl.gov", name: "Oak Ridge", type: .nationalLab),
      ]
      try await app.testing().test(
        .POST, "api/organizations/import", headers: app.userAuth,
        beforeRequest: { req in try req.content.encode(first) },
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )
      try await app.testing().test(
        .POST, "api/organizations/import", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(first) },
        afterResponse: { res async throws in
          #expect(try res.content.decode(OrganizationImport.self).imported == 2)
        },
      )
      let renamed: [Organization.Write] = [
        .init(domain: "osu.edu", name: "The Ohio State University", type: .academia)
      ]
      try await app.testing().test(
        .POST, "api/organizations/import", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(renamed) },
        afterResponse: { res async throws in #expect(res.status == .ok) },
      )
      let provider: [Organization.Write] = [.init(domain: "github.com", name: "G", type: .other)]
      try await app.testing().test(
        .POST, "api/organizations/import", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(provider) },
        afterResponse: { res async throws in #expect(res.status == .badRequest) },
      )

      // A public suffix is a region, not an organization, so it cannot be named.
      let suffix: [Organization.Write] = [.init(domain: "pv.it", name: "Pavia", type: .other)]
      try await app.testing().test(
        .POST, "api/organizations/import", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(suffix) },
        afterResponse: { res async throws in
          #expect(res.status == .badRequest)
          #expect(res.body.string.contains("'pv.it' is a public suffix"))
        },
      )

      let stored = try await Organization.query(on: app.db).sort(\.$domain).all()
      #expect(stored.map(\.domain) == ["ornl.gov", "osu.edu"])
      #expect(stored.last?.name == "The Ohio State University")
    }
  }

  @Test
  func `Unclassified lists visited domains that have no name yet`() async throws {
    try await withVisitsApp { app in
      let labeler = try await listService("smart-labeler", on: app)
      try await seed(labeler, organization: "osu.edu", opened: 3, on: app)
      try await seed(labeler, organization: "anl.gov", opened: 1, on: app)
      try await seed(labeler, organization: "tacc", opened: 9, on: app)
      try await Organization(domain: "osu.edu", name: "OSU", type: .academia).create(on: app.db)

      try await app.testing().test(
        .GET, "api/organizations/unclassified", headers: app.adminAuth,
        afterResponse: { res async throws in
          let domains = try res.content.decode([UnclassifiedDomain].self)
          #expect(domains.map(\.domain) == ["anl.gov"])
        },
      )
    }
  }
}
