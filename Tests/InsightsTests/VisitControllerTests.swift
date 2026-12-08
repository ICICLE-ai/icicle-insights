import Fluent
import Foundation
import Testing
import VaporTesting

@testable import Insights

@Suite("Visit Controller", .serialized)
struct VisitControllerTests {
  private let portal = "https://icicleai.tapis.io"

  /// The app with the portal listed as a visit origin.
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
    _ service: String, event: VisitEvent = .opened, token: String? = nil,
    origin: String? = "https://icicleai.tapis.io", address: String = "203.0.113.7",
    on app: Application, expect status: HTTPStatus = .noContent,
  ) async throws {
    var headers: HTTPHeaders = ["X-Forwarded-For": address]
    if let origin { headers.add(name: .origin, value: origin) }
    if let token { headers.add(name: .authorization, value: "Bearer \(token)") }
    try await app.testing().test(
      .POST, "api/visits", headers: headers,
      beforeRequest: { req in try req.content.encode(VisitReport(service: service, event: event)) },
      afterResponse: { res async throws in #expect(res.status == status) },
    )
  }

  private func counts(on app: Application) async throws -> [String: Int] {
    var result: [String: Int] = [:]
    for row in try await ServiceVisitDaily.query(on: app.db).all() {
      result["\(row.event.rawValue)/\(row.audience.rawValue)", default: 0] += row.count
    }
    return result
  }

  // MARK: - Beacon

  @Test
  func `A signed-in user is counted once per service and day`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)
      let ada = try await signTapisToken(on: app, username: "ada")
      let grace = try await signTapisToken(on: app, username: "grace")

      try await visit("smart-labeler", token: ada, on: app)
      try await visit("smart-labeler", token: ada, on: app)
      try await visit("smart-labeler", token: ada, address: "198.51.100.1", on: app)
      try await visit("smart-labeler", token: grace, on: app)
      try await visit("smart-labeler", event: .used, token: ada, on: app)

      #expect(try await counts(on: app) == ["opened/signed_in": 2, "used/signed_in": 1])
    }
  }

  @Test
  func `An administrator's visit is counted but not recorded as a change`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)

      try await visit("smart-labeler", token: app.adminToken, on: app)

      let counted = try await counts(on: app)
      #expect(counted == ["opened/signed_in": 1])
      #expect(try await AdminAuditEvent.query(on: app.db).count() == 0)
    }
  }

  @Test
  func `Signed out, only a public service counts, once per address`() async throws {
    try await withVisitsApp { app in
      try await listService("insights", isPublic: true, on: app)
      try await listService("smart-labeler", on: app)

      try await visit("insights", on: app)
      try await visit("insights", on: app)
      try await visit("insights", address: "198.51.100.1", on: app)
      try await visit("smart-labeler", on: app, expect: .unauthorized)

      #expect(try await counts(on: app) == ["opened/anonymous": 2])
    }
  }

  @Test
  func `A forged token is never counted as signed in`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)
      let forged = try await signTapisToken(on: app, username: "ada", key: TestKeys.foreignPEM)

      try await visit("smart-labeler", token: forged, on: app, expect: .unauthorized)
      #expect(try await counts(on: app).isEmpty)
    }
  }

  @Test
  func `Another website or a missing origin is refused`() async throws {
    try await withVisitsApp { app in
      try await listService("insights", isPublic: true, on: app)

      try await visit("insights", origin: "https://evil.example", on: app, expect: .forbidden)
      try await visit("insights", origin: nil, on: app, expect: .forbidden)
      #expect(try await counts(on: app).isEmpty)
    }
  }

  @Test(arguments: ["unlisted", "Smart-Labeler", "smart--labeler", "<script>", ""])
  func `Unlisted or malformed services are refused`(service: String) async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", isPublic: true, on: app)
      try await visit(service, on: app, expect: .badRequest)
      #expect(try await counts(on: app).isEmpty)
    }
  }

  @Test
  func `The dashboard's own origin is accepted without listing it`() async throws {
    try await withInsightsApp { app in
      try await listService("insights", isPublic: true, on: app)
      try await app.testing().test(
        .POST, "api/visits",
        headers: [
          "Origin": "https://insights.pods.icicleai.tapis.io",
          "Host": "insights.pods.icicleai.tapis.io",
          "X-Forwarded-For": "203.0.113.7",
        ],
        beforeRequest: { req in try req.content.encode(VisitReport(service: "insights")) },
        afterResponse: { res async throws in #expect(res.status == .noContent) },
      )
    }
  }

  // MARK: - Read and list

  @Test
  func `The series zero-fills from the day a service was listed`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)
      let ada = try await signTapisToken(on: app, username: "ada")
      try await visit("smart-labeler", token: ada, on: app)

      let today = UTCDay.string(from: Date())
      try await app.testing().test(
        .GET, "api/insights/visits",
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let series = try res.content.decode(VisitSeries.self)
          let service = try #require(series.services.first)
          // Listed today, so today is its only known day.
          #expect(service.points.map(\.t) == [today])
          #expect(service.totals.openedSignedIn == 1)
        },
      )
    }
  }

  @Test
  func `Only admins edit the list, and a visited service cannot be removed`() async throws {
    try await withVisitsApp { app in
      let write = PortalService.Write(portalID: "feast", name: "FEAST", isPublic: false)
      try await app.testing().test(
        .POST, "api/portal-services", headers: app.userAuth,
        beforeRequest: { req in try req.content.encode(write) },
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )

      var created: PortalService.Public?
      try await app.testing().test(
        .POST, "api/portal-services", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(write) },
        afterResponse: { res async throws in
          #expect(res.status == .created)
          created = try res.content.decode(PortalService.Public.self)
        },
      )
      let id = try #require(created?.id)

      let ada = try await signTapisToken(on: app, username: "ada")
      try await visit("feast", token: ada, on: app)

      try await app.testing().test(
        .DELETE, "api/portal-services/\(id)", headers: app.adminAuth,
        afterResponse: { res async throws in #expect(res.status == .conflict) },
      )
    }
  }

  @Test
  func `An import adds and renames services by portal id, keeping resource links`() async throws {
    try await withVisitsApp { app in
      let account = try await makeAccount(on: app.db)
      let resource = try await makeResource(on: app.db, accountID: try account.requireID())
      let labeler = PortalService(
        portalID: "smart-labeler", name: "Old name", resourceID: try resource.requireID(),
        isPublic: false)
      try await labeler.create(on: app.db)
      // Read back, not taken from `labeler`: PostgreSQL keeps microseconds, and on Linux the
      // in-memory `Date` is finer, so the two never compare equal.
      let createdAt = try #require(
        try await PortalService.find(labeler.requireID(), on: app.db)?.createdAt)

      let list: [PortalService.ImportEntry] = [
        .init(portalID: "smart-labeler", name: "Smart Labeler", isPublic: false),
        .init(portalID: "training-catalog", name: "Training Catalog", isPublic: true),
      ]
      try await app.testing().test(
        .POST, "api/portal-services/import", headers: app.userAuth,
        beforeRequest: { req in try req.content.encode(list) },
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )
      try await app.testing().test(
        .POST, "api/portal-services/import", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(list) },
        afterResponse: { res async throws in
          #expect(try res.content.decode(PortalServiceImport.self).imported == 2)
        },
      )

      let stored = try await PortalService.query(on: app.db).sort(\.$portalID).all()
      #expect(stored.map(\.portalID) == ["smart-labeler", "training-catalog"])
      #expect(stored.map(\.name) == ["Smart Labeler", "Training Catalog"])
      #expect(stored.first?.$resource.id == (try resource.requireID()))
      #expect(stored.first?.createdAt == createdAt)
      #expect(stored.last?.isPublic == true)
    }
  }

  /// A name of 150 letters, each with a combining accent: 150 characters, 300 code points.
  static let accentedName = String(repeating: "e\u{0301}", count: 150)

  @Test(arguments: [
    ("Smart Labeler", "Smart Labeler", "Entry 2: 'portalID' must be"),
    ("feast", "FEAST again", "Entry 2: 'feast' is also entry 1."),
    (
      "smart-labeler", VisitControllerTests.accentedName,
      "Entry 2: 'name' must be at most 200 characters."
    ),
  ])
  func `An import with a bad entry names it and changes nothing`(
    portalID: String, name: String, reason: String
  ) async throws {
    try await withVisitsApp { app in
      let list: [PortalService.ImportEntry] = [
        .init(portalID: "feast", name: "FEAST", isPublic: false),
        .init(portalID: portalID, name: name, isPublic: false),
      ]
      try await app.testing().test(
        .POST, "api/portal-services/import", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(list) },
        afterResponse: { res async throws in
          #expect(res.status == .badRequest)
          #expect(res.body.string.contains(reason))
        },
      )
      #expect(try await PortalService.query(on: app.db).count() == 0)
    }
  }

  @Test
  func `Adding a service with a name over the limit is a 400, not a conflict`() async throws {
    try await withVisitsApp { app in
      try await app.testing().test(
        .POST, "api/portal-services", headers: app.adminAuth,
        beforeRequest: { req in
          try req.content.encode(
            PortalService.Write(portalID: "feast", name: Self.accentedName, isPublic: false))
        },
        afterResponse: { res async throws in
          #expect(res.status == .badRequest)
          #expect(res.body.string.contains("at most 200 characters"))
        },
      )
    }
  }

  @Test
  func `Activity shows which services visits reach, for admins only`() async throws {
    try await withVisitsApp { app in
      try await listService("insights", isPublic: true, on: app)
      try await listService("smart-labeler", on: app)
      try await visit(
        "insights", token: try await signTapisToken(on: app, username: "ada"), on: app)
      try await visit(
        "insights", event: .used, token: try await signTapisToken(on: app, username: "ada"),
        on: app)
      try await visit("insights", on: app)

      try await app.testing().test(
        .GET, "api/portal-services/activity", headers: app.userAuth,
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )
      try await app.testing().test(
        .GET, "api/portal-services/activity", headers: app.adminAuth,
        afterResponse: { res async throws in
          let rows = try res.content.decode([PortalServiceActivity].self)
          #expect(rows.map(\.portalID) == ["insights", "smart-labeler"])
          #expect(rows[0].lastVisitDay == UTCDay.string(from: Date()))
          // Signed in and signed out together: the question is whether visits arrive at all.
          #expect(rows[0].todayOpened == 2)
          #expect(rows[0].todayUsed == 1)
          #expect(rows[1].lastVisitDay == nil)
          #expect(rows[1].todayOpened == 0)
        },
      )
    }
  }
}
