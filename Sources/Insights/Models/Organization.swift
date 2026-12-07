import Fluent

import struct Foundation.Date
import struct Foundation.UUID

/// What kind of institution an organization is, for grouping visits.
enum OrganizationType: String, Codable, CaseIterable, Sendable {
  case academia
  case nationalLab = "national_lab"
  case industry
  case government
  case nonprofit
  case other
}

/// An email domain an administrator has named and classified, such as `osu.edu` for The Ohio
/// State University, academia.
///
/// Visits store only the domain, never a name. This table turns domains into organizations when
/// they are read, so classifying a domain later relabels its whole history.
final class Organization: Model, @unchecked Sendable {
  static let schema = "organizations"

  @ID(key: .id)
  var id: UUID?

  /// The registrable domain, as ``VisitOrganization/key(forUsername:)`` produces it.
  @Field(key: "domain")
  var domain: String

  @Field(key: "name")
  var name: String

  @Field(key: "type")
  var type: OrganizationType

  @Timestamp(key: "created_at", on: .create)
  var createdAt: Date?

  @Timestamp(key: "updated_at", on: .update)
  var updatedAt: Date?

  init() {}

  init(id: UUID? = nil, domain: String, name: String, type: OrganizationType) {
    self.id = id
    self.domain = domain
    self.name = name
    self.type = type
  }
}

/// Turns a verified Tapis username into the organization key a visit is counted under.
///
/// Users who sign in through their institution have usernames like `ada@osu.edu`, and the
/// domain is vouched for by that institution's sign-in. Accounts TACC issues have no `@`, so
/// they count under TACC itself. Only the key is kept; the name before the `@` is dropped here.
enum VisitOrganization {
  /// An account TACC issued, shown as the Texas Advanced Computing Center.
  static let tacc = "tacc"
  /// A sign-in provider anyone can use, such as Google, GitHub or ORCID. It names no
  /// organization. These visits are still stored but left out of every read, so the figures
  /// come back if the decision changes.
  static let provider = "provider"
  /// A username whose domain is not a well-formed domain name.
  static let unknown = "unknown"
  /// Organizations too small to show publicly, merged in the breakdown. Never stored.
  static let other = "other"

  /// Providers anyone can sign up with. A visit from one says nothing about an institution.
  ///
  /// Google, GitHub and ORCID are the tenant's own sign-in options, slated for removal. Common
  /// mail providers are here too, because an address there is no institution either.
  static let providerDomains: Set<String> = [
    "aol.com", "github.com", "gmail.com", "google.com", "googlemail.com", "hotmail.com",
    "icloud.com", "live.com", "me.com", "msn.com", "orcid.org", "outlook.com", "proton.me",
    "protonmail.com", "yahoo.com",
  ]

  /// The same providers when a username names them without a top-level domain, as in
  /// `ada@github`. Which form Tapis uses for each is not confirmed, so both are covered.
  static let providerNames: Set<String> = ["github", "gmail", "google", "orcid"]

  /// Second-level labels under which a country's institutions register, as in `ox.ac.uk`.
  ///
  /// A short list instead of the full public suffix list: it covers the academic and government
  /// patterns ICICLE's users come from, and an odd case only means a less collapsed domain.
  static let secondLevels: Set<String> = [
    "ac", "co", "com", "edu", "go", "gov", "mil", "ne", "net", "nic", "or", "org",
  ]

  /// The key for `username`: its registrable domain, or one of the fixed keys above.
  static func key(forUsername username: String) -> String {
    guard let at = username.lastIndex(of: "@") else { return tacc }
    let domain = username[username.index(after: at)...].lowercased()
    if providerNames.contains(domain) { return provider }
    guard isDomain(domain) else { return unknown }

    let labels = domain.split(separator: ".")
    let keep =
      labels.count > 2 && labels[labels.count - 1].count == 2
        && secondLevels.contains(String(labels[labels.count - 2])) ? 3 : 2
    let registrable = labels.suffix(keep).joined(separator: ".")
    return providerDomains.contains(registrable) ? provider : registrable
  }

  /// True for a lowercase domain of at least two labels of letters, digits and hyphens.
  static func isDomain(_ value: String) -> Bool {
    let labels = value.split(separator: ".", omittingEmptySubsequences: false)
    return (3...253).contains(value.count) && labels.count >= 2
      && labels.allSatisfy { label in
        (1...63).contains(label.count) && label.first != "-" && label.last != "-"
          && label.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-"
          }
      }
  }
}
