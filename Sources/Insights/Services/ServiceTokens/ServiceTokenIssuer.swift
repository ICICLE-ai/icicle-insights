import Fluent
import JWT
import Vapor

import struct Foundation.Date
import struct Foundation.UUID

/// Mints, lists, and revokes webhook tokens: metrics tokens for one resource, and the sign-ins token.
///
/// The single home for all three, so a token created from the CLI and one created from the
/// dashboard cannot drift apart: `ServiceTokenController` and `ServiceTokenCommand` are both
/// thin wrappers over this.
struct ServiceTokenIssuer: Sendable {
  let db: any Database
  let keys: JWTKeyCollection
  /// The `kid` to sign with. Retired keys stay registered on `keys` for verification, so tokens
  /// issued before a rotation keep working until they expire.
  let activeKid: String

  /// Long enough that reissuing is rare, short enough that a forgotten deployment's token
  /// eventually lapses on its own.
  static let defaultLifetimeInDays = 90

  /// A freshly minted token and the record that makes it revocable.
  ///
  /// `token` is returned exactly once, here. Nothing persists it, and no route can read it back.
  struct Issued: Sendable {
    let token: String
    let record: ServiceToken
  }

  /// Issues a metrics token bound to one resource.
  ///
  /// Any live token already held by that resource is revoked in the same transaction, so a
  /// resource never has two working credentials and a replaced token cannot be left behind.
  ///
  /// - Throws: `Abort(.badRequest)` when the resource does not exist, is not a service, or the
  ///   label is blank.
  func mint(
    resourceID: Resource.IDValue,
    label: String,
    lifetimeInDays: Int? = nil,
  ) async throws -> Issued {
    let (label, days) = try prepare(label: label, lifetimeInDays: lifetimeInDays)

    guard let resource = try await Resource.find(resourceID, on: db) else {
      throw Abort(.badRequest, reason: "Resource with ID: \(resourceID), not found.")
    }
    guard resource.type == .service else {
      throw Abort(
        .badRequest,
        reason: "Service tokens can only be minted for resources of type 'service'.",
      )
    }

    return try await issue(purpose: .metrics, resourceID: resourceID, label: label, days: days) {
      $0.filter(\.$resource.$id == resourceID).filter(\.$purpose == .metrics)
    }
  }

  /// Issues the sign-ins token, which posts the portal's daily counts and belongs to no resource.
  ///
  /// One at a time, like a resource's metrics token: the previous sign-ins token is revoked in
  /// the same transaction, so replacing it never leaves two working.
  ///
  /// - Throws: `Abort(.badRequest)` when the label is blank.
  func mintSignIns(label: String, lifetimeInDays: Int? = nil) async throws -> Issued {
    let (label, days) = try prepare(label: label, lifetimeInDays: lifetimeInDays)
    return try await issue(purpose: .logins, resourceID: nil, label: label, days: days) {
      $0.filter(\.$purpose == .logins)
    }
  }

  /// Checks the keyset, label and lifetime every token needs.
  private func prepare(label: String, lifetimeInDays: Int?) throws -> (String, Int) {
    // Empty means the application booted without a keyset — see `installEmptyServiceTokenKeys`.
    // Checked here rather than left to the signer, which would fail on an unregistered `kid` with
    // an error that says nothing about the missing setup step.
    guard !activeKid.isEmpty else {
      throw Abort(
        .serviceUnavailable,
        reason: "No signing keyset. Run `service-token init-key`, then restart.",
      )
    }
    let label = try requireNonBlank(label, "label")
    let days = try requireInRange(
      lifetimeInDays ?? Self.defaultLifetimeInDays, 1...365, "expiresInDays")
    return (label, days)
  }

  /// Signs a token, then records it and revokes the ones it replaces in one transaction.
  private func issue(
    purpose: ServiceTokenPurpose,
    resourceID: Resource.IDValue?,
    label: String,
    days: Int,
    superseding: @escaping @Sendable (QueryBuilder<ServiceToken>) -> QueryBuilder<ServiceToken>,
  ) async throws -> Issued {
    let jti = UUID()
    let expiresAt = Date().addingTimeInterval(Double(days) * 86_400)

    let token = try await keys.sign(
      WebhookToken(
        issuer: .init(value: WebhookToken.issuerValue),
        tokenID: .init(value: jti.uuidString),
        issuedAt: .init(value: Date()),
        expiration: .init(value: expiresAt),
        resourceID: resourceID,
        purpose: purpose,
      ),
      kid: .init(string: activeKid),
    )

    let record = ServiceToken(
      jti: jti,
      resourceID: resourceID,
      purpose: purpose,
      label: label,
      expiresAt: expiresAt,
    )

    // Revoking the predecessor and creating the replacement must not half-happen: one leaves no
    // working token, the other leaves two. Two sign-ins issues at once both pass the revoke step;
    // the index allowing one live sign-ins token refuses the second insert, answered as a 409.
    try await conflictOnUniqueViolation("Another token was issued at the same moment. Try again.") {
      try await issueTransaction(record: record, superseding: superseding)
    }

    return Issued(token: token, record: record)
  }

  /// Revokes the tokens `record` replaces and creates it, in one transaction.
  private func issueTransaction(
    record: ServiceToken,
    superseding: @escaping @Sendable (QueryBuilder<ServiceToken>) -> QueryBuilder<ServiceToken>,
  ) async throws {
    try await db.transaction { db in
      let superseded = try await superseding(ServiceToken.query(on: db))
        .filter(\.$revokedAt == nil)
        .all()

      let now = Date()
      for token in superseded {
        token.revokedAt = now
        try await token.save(on: db)
      }

      try await record.create(on: db)
    }
  }

  /// Withdraws a token. Takes effect on its next request — the lookup is live, not cached.
  ///
  /// - Returns: The revoked record, or nil when no such token exists.
  @discardableResult
  func revoke(id: ServiceToken.IDValue) async throws -> ServiceToken? {
    guard let record = try await ServiceToken.find(id, on: db) else { return nil }

    // Revoking twice is not an error, but it should not move the timestamp: the first one is
    // when access actually stopped.
    if record.revokedAt == nil {
      record.revokedAt = Date()
      try await record.save(on: db)
    }

    return record
  }

  /// Withdraws a token by its `jti`, which is what the CLI and the token itself expose.
  @discardableResult
  func revoke(jti: UUID) async throws -> ServiceToken? {
    guard
      let record = try await ServiceToken.query(on: db).filter(\.$jti == jti).first()
    else {
      return nil
    }

    return try await revoke(id: try record.requireID())
  }

  /// Every token ever issued, newest first. Revoked and expired records are kept deliberately —
  /// they are the audit trail of what was issued and when it stopped working.
  func list() async throws -> [ServiceToken] {
    try await ServiceToken.query(on: db)
      .sort(\.$createdAt, .descending)
      .all()
  }
}
