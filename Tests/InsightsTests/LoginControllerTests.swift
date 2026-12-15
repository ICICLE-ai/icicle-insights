import Fluent
import Foundation
import Testing
import VaporTesting

@testable import Insights

@Suite("Login Controller", .serialized)
struct LoginControllerTests {
  /// A completed day, `daysAgo` before today, as `YYYY-MM-DD`.
  private func day(_ daysAgo: Int) -> String {
    let today = UTCDay.start(of: Date())
    return UTCDay.string(
      from: UTCDay.calendar.date(byAdding: .day, value: -daysAgo, to: today)!)
  }

  private func count(
    _ kind: LoginSourceKind, _ name: String, _ logins: Int, _ uniqueUsers: Int
  ) -> LoginSourceCount {
    .init(kind: kind, name: name, logins: logins, uniqueUsers: uniqueUsers)
  }

  /// The sign-ins token, which belongs to no resource.
  private func signInsToken(on app: Application) async throws -> String {
    try await issueSignInsToken(on: app).token
  }

  private func post(
    _ report: LoginDayReport, token: String, on app: Application,
    expect status: HTTPStatus = .ok,
  ) async throws {
    try await app.testing().test(
      .POST,
      "api/logins",
      headers: bearer(token),
      beforeRequest: { req in try req.content.encode(report) },
      afterResponse: { res async throws in #expect(res.status == status) },
    )
  }

  // MARK: - Webhook

  @Test
  func `A post stores the day and answers with its totals`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      let report = LoginDayReport(
        day: day(1),
        sources: [
          count(.tacc, "TACC", 20, 14), count(.institution, " Ohio State University ", 9, 7),
        ]
      )

      try await app.testing().test(
        .POST,
        "api/logins",
        headers: bearer(token),
        beforeRequest: { req in try req.content.encode(report) },
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let receipt = try res.content.decode(LoginDayReceipt.self)
          #expect(receipt.sources == 2)
          #expect(receipt.logins == 29)
        },
      )

      #expect(try await LoginSourceDaily.query(on: app.db).count() == 2)
      #expect(try await LoginDay.query(on: app.db).count() == 1)
      // Trimmed before it became a source's identity.
      #expect(
        try await LoginSource.query(on: app.db).filter(\.$name == "Ohio State University").count()
          == 1)
    }
  }

  @Test
  func `Resending a day replaces it rather than adding to it`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      let first = LoginDayReport(
        day: day(1), sources: [count(.tacc, "TACC", 20, 14), count(.social, "ORCID", 3, 2)])
      let second = LoginDayReport(day: day(1), sources: [count(.tacc, "TACC", 22, 15)])

      try await post(first, token: token, on: app)
      try await post(first, token: token, on: app)
      try await post(second, token: token, on: app)

      let rows = try await LoginSourceDaily.query(on: app.db).all()
      #expect(rows.count == 1)
      #expect(rows.first?.logins == 22)
      #expect(try await LoginDay.query(on: app.db).count() == 1)
      // Sources outlive the days that named them.
      #expect(try await LoginSource.query(on: app.db).count() == 2)
    }
  }

  @Test
  func `An empty day is recorded as reported`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      try await post(.init(day: day(2), sources: []), token: token, on: app)

      #expect(try await LoginSourceDaily.query(on: app.db).count() == 0)
      #expect(try await LoginDay.query(on: app.db).count() == 1)
    }
  }

  @Test
  func `A metrics token cannot post sign-ins`() async throws {
    try await withInsightsApp { app in
      let account = try await makeAccount(on: app.db, name: "team")
      let service = try await makeResource(
        on: app.db, accountID: try account.requireID(), name: "team", type: .service)
      // A valid credential, but issued to report one resource: sign-ins would let it put any
      // text on the public chart.
      let token = try await issueWebhookToken(on: app, resourceID: try service.requireID()).token

      try await post(
        .init(day: day(1), sources: [count(.institution, "Anything at all", 99_999, 99_999)]),
        token: token, on: app, expect: .forbidden)
      #expect(try await LoginDay.query(on: app.db).count() == 0)
    }
  }

  @Test
  func `A sign-ins token cannot post metrics`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      let account = try await makeAccount(on: app.db, name: "team")
      let service = try await makeResource(
        on: app.db, accountID: try account.requireID(), name: "team", type: .service)

      try await app.testing().test(
        .POST, "api/resources/\(try service.requireID())/metrics",
        headers: bearer(token),
        beforeRequest: { req in try req.content.encode(["metrics": [String]()]) },
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )
    }
  }

  @Test
  func `An anonymous post is refused`() async throws {
    try await withInsightsApp { app in
      try await app.testing().test(
        .POST, "api/logins",
        beforeRequest: { req in
          try req.content.encode(LoginDayReport(day: day(1), sources: []))
        },
        afterResponse: { res async throws in #expect(res.status == .unauthorized) },
      )
      #expect(try await LoginDay.query(on: app.db).count() == 0)
    }
  }

  @Test
  func `Issuing a sign-ins token revokes the previous one`() async throws {
    try await withInsightsApp { app in
      let first = try await issueSignInsToken(on: app)
      let second = try await issueSignInsToken(on: app)

      try await post(
        .init(day: day(1), sources: []), token: first.token, on: app, expect: .unauthorized)
      try await post(.init(day: day(1), sources: []), token: second.token, on: app)
      #expect(first.record.$resource.id == nil)
    }
  }

  @Test
  func `An administrator may post sign-ins`() async throws {
    try await withInsightsApp { app in
      try await app.testing().test(
        .POST, "api/logins", headers: app.adminAuth,
        beforeRequest: { req in
          try req.content.encode(LoginDayReport(day: day(1), sources: []))
        },
        afterResponse: { res async throws in #expect(res.status == .ok) },
      )
      #expect(try await LoginDay.query(on: app.db).count() == 1)
    }
  }

  @Test
  func `An expired sign-ins token is refused`() async throws {
    try await withInsightsApp { app in
      // Expiry is in the signed token, so the record alone cannot make it lapse.
      let jti = UUID()
      try await ServiceToken(
        jti: jti, resourceID: nil, purpose: .logins, label: "lapsed",
        expiresAt: Date().addingTimeInterval(-60)
      ).create(on: app.db)
      let token = try await signWebhookToken(
        resourceID: nil, purpose: .logins, jti: jti, expires: Date().addingTimeInterval(-60))

      try await post(
        .init(day: day(1), sources: []), token: token, on: app, expect: .unauthorized)
      #expect(try await LoginDay.query(on: app.db).count() == 0)
    }
  }

  @Test
  func `The database refuses a second live sign-ins token`() async throws {
    try await withInsightsApp { app in
      _ = try await issueSignInsToken(on: app)
      // Inserted directly, as a second issue racing the first would, past the revoke step.
      let racing = ServiceToken(
        jti: UUID(), resourceID: nil, purpose: .logins, label: "racing",
        expiresAt: Date().addingTimeInterval(86_400))
      await #expect(throws: (any Error).self) { try await racing.create(on: app.db) }
    }
  }

  @Test
  func `A name too long for the database is a 400, not a retry`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      // 150 characters as a reader counts them, 300 code points as PostgreSQL does.
      let name = String(repeating: "e\u{0301}", count: 150)
      try await post(
        .init(day: day(1), sources: [count(.institution, name, 5, 5)]),
        token: token, on: app, expect: .badRequest)
    }
  }

  @Test(arguments: [
    // Today is not over yet.
    LoginDayReport(day: UTCDay.string(from: Date()), sources: []),
    // Not a strict day.
    LoginDayReport(day: "2026-9-1", sources: []),
    // More people than sign-ins.
    LoginDayReport(
      day: "2026-01-01",
      sources: [.init(kind: .tacc, name: "TACC", logins: 2, uniqueUsers: 3)]),
    // A source with no sign-ins belongs out of the post.
    LoginDayReport(
      day: "2026-01-01",
      sources: [.init(kind: .tacc, name: "TACC", logins: 0, uniqueUsers: 0)]),
    // The same source twice.
    LoginDayReport(
      day: "2026-01-01",
      sources: [
        .init(kind: .social, name: "ORCID", logins: 1, uniqueUsers: 1),
        .init(kind: .social, name: "ORCID ", logins: 1, uniqueUsers: 1),
      ]),
    // A blank name.
    LoginDayReport(
      day: "2026-01-01", sources: [.init(kind: .institution, name: "  ", logins: 1, uniqueUsers: 1)]
    ),
    // A zero-width space, which would show as a blank name on the public chart.
    LoginDayReport(
      day: "2026-01-01",
      sources: [.init(kind: .institution, name: "Oh\u{200B}io", logins: 1, uniqueUsers: 1)]),
    // A direction override, which would show a reversed name.
    LoginDayReport(
      day: "2026-01-01",
      sources: [.init(kind: .institution, name: "\u{202E}ytisrevinU", logins: 1, uniqueUsers: 1)]),
    // More sign-ins than any real day, enough to overflow a sum.
    LoginDayReport(
      day: "2026-01-01",
      sources: [.init(kind: .tacc, name: "TACC", logins: Int.max / 2, uniqueUsers: 1)]),
  ])
  func `Validation refuses reports that break the rules`(report: LoginDayReport) throws {
    #expect(throws: Abort.self) {
      _ = try LoginController.validate(
        report, now: UTCDay.parse("2026-12-07")!.addingTimeInterval(3600))
    }
  }

  @Test
  func `Validation refuses a day older than two years`() throws {
    #expect(throws: Abort.self) {
      _ = try LoginController.validate(
        .init(day: "2024-12-01", sources: []), now: UTCDay.parse("2026-12-07")!)
    }
  }

  // MARK: - Series

  @Test
  func `The series fills reported days with zero and leaves the rest out`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      try await post(
        .init(day: day(3), sources: [count(.tacc, "TACC", 20, 14)]),
        token: token, on: app)
      try await post(.init(day: day(2), sources: []), token: token, on: app)

      try await app.testing().test(
        .GET, "api/insights/logins?from=\(day(5))&to=\(day(0))",
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let series = try res.content.decode(LoginSeries.self)
          #expect(series.reportedDays == [day(3), day(2)])
          let tacc = try #require(series.groups.first)
          #expect(tacc.key == "tacc")
          #expect(tacc.points.map(\.logins) == [20, 0])
        },
      )
    }
  }

  @Test
  func `By source, small sources fold into other, and sign-in providers are left out`()
    async throws
  {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      try await post(
        .init(
          day: day(1),
          sources: [
            count(.tacc, "TACC", 20, 14),
            count(.institution, "Tiny College", 2, 1),
            count(.social, "ORCID", 6, 4),
          ]),
        token: token, on: app)

      try await app.testing().test(
        .GET, "api/insights/logins?from=\(day(3))&groupBy=source",
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let series = try res.content.decode(LoginSeries.self)
          #expect(series.groups.map(\.key) == ["tacc:TACC", "other"])
          let other = try #require(series.groups.last)
          // Tiny College's 2. ORCID's 6 are left out, not folded in.
          #expect(other.logins == 2)
          #expect(other.kind == nil)
          #expect(other.name.isEmpty)
          // Neither small source's name reaches the response.
          #expect(!series.groups.contains { $0.name == "Tiny College" || $0.name == "ORCID" })
        },
      )
    }
  }
}

extension LoginControllerTests {
  @Test
  func `By kind, a kind under five people a day folds into other`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      try await post(
        .init(
          day: day(1),
          sources: [
            count(.institution, "The Ohio State University", 30, 12),
            count(.tacc, "TACC", 3, 2),
          ]),
        token: token, on: app)

      try await app.testing().test(
        .GET, "api/insights/logins?from=\(day(3))&groupBy=kind",
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let series = try res.content.decode(LoginSeries.self)
          // TACC is one source, so its kind's 2 people would name it. It folds like a source.
          #expect(series.groups.map(\.key) == ["institution", "other"])
          #expect(series.groups.last?.logins == 3)
          #expect(!series.groups.contains { $0.key == "tacc" })
        },
      )
    }
  }

  @Test
  func `A resent day with different sources replaces the first`() async throws {
    try await withInsightsApp { app in
      let token = try await signInsToken(on: app)
      try await post(
        .init(day: day(1), sources: [count(.tacc, "TACC", 20, 14)]),
        token: token, on: app)
      try await post(
        .init(day: day(1), sources: [count(.institution, "The Ohio State University", 9, 6)]),
        token: token, on: app)

      let rows = try await LoginSourceDaily.query(on: app.db).all()
      #expect(rows.map(\.logins) == [9])
      #expect(try await LoginDay.query(on: app.db).count() == 1)
    }
  }
}

extension LoginDayReport: CustomTestStringConvertible {
  public var testDescription: String { "\(day) with \(sources.count) sources" }
}
