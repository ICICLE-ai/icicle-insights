import Fluent

import struct Foundation.Date
import struct Foundation.UUID

/// The revocable half of a webhook credential.
///
/// The credential itself is a signed JWT held by the deployed service; it carries the resource
/// binding and the expiry, both tamper-proof. This row exists for the one thing a signature
/// cannot express: a token already handed out has no way to learn it was cancelled. Matching
/// `jti` against a live row on every request is what makes revocation immediate.
///
/// Deliberately holds no credential — only a random identifier and metadata — so nothing secret
/// enters the database this API already serves.
///
/// A token has one purpose. A metrics token belongs to one resource and posts only for it. A
/// sign-ins token belongs to none: sign-ins describe the portal as a whole, and the only route it
/// reaches is `POST /api/logins`.
final class ServiceToken: Model, @unchecked Sendable {
  static let schema = "service_tokens"

  @ID(key: .id)
  var id: UUID?

  @Field(key: "jti")
  /// Matches the `jti` claim of the issued JWT. Unique, and the lookup key on every request.
  var jti: UUID

  @OptionalParent(key: "resource_id")
  /// The only resource a metrics token may post for. Nil for a sign-ins token.
  var resource: Resource?

  @Field(key: "purpose")
  /// What the token may post. The database requires a resource exactly when this is `metrics`.
  var purpose: ServiceTokenPurpose

  @Field(key: "label")
  /// Operator-chosen name identifying the deployment, e.g. `prod-inference`.
  var label: String

  @Field(key: "expires_at")
  /// Mirrors the token's `exp` claim. The claim is what verification enforces; this copy exists
  /// so an operator can see what is about to lapse without decoding anything.
  var expiresAt: Date

  @OptionalField(key: "revoked_at")
  /// Set to withdraw the token. Non-nil means the next request carrying it is refused.
  var revokedAt: Date?

  @Timestamp(key: "created_at", on: .create)
  var createdAt: Date?

  init() {}

  /// Creates the record accompanying a freshly minted token.
  init(
    id: UUID? = nil,
    jti: UUID,
    resourceID: Resource.IDValue?,
    purpose: ServiceTokenPurpose = .metrics,
    label: String,
    expiresAt: Date,
    revokedAt: Date? = nil,
  ) {
    self.id = id
    self.jti = jti
    $resource.id = resourceID
    self.purpose = purpose
    self.label = label
    self.expiresAt = expiresAt
    self.revokedAt = revokedAt
  }

  /// Whether the token is still usable, ignoring expiry — the signature already enforces that.
  var isLive: Bool {
    revokedAt == nil
  }
}

/// What a service token may post.
///
/// Stored as text with a check, like `LoginSourceKind`, so adding a purpose needs no enum
/// migration.
enum ServiceTokenPurpose: String, Codable, CaseIterable, Sendable {
  /// Metrics and releases for the one resource the token belongs to.
  case metrics
  /// The portal's daily sign-in counts, which belong to no resource.
  case logins
}
