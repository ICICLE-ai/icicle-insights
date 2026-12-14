/// Finds a domain's registrable part with the Public Suffix List.
///
/// A visitor at `smatteo.pv.it` belongs to San Matteo, and `pv.it` is only the province of Pavia.
/// A short hand-kept list of second-level labels used to stand in for this. It missed regional
/// suffixes such as Italy's provinces and Canada's provinces, so every institution under one was
/// counted as a single organization named after the suffix. The list itself is generated into
/// ``rules`` by `scripts/update-public-suffixes.sh`, so it is compiled in and cannot go missing at
/// boot the way a bundled resource could.
enum PublicSuffix {
  /// The parsed rules. Built once, on first use.
  private static let parsed: (exact: Set<String>, wildcard: Set<String>, exception: Set<String>) = {
    var exact = Set<String>()
    var wildcard = Set<String>()
    var exception = Set<String>()
    for line in rules.split(separator: "\n") {
      let rule = line.drop(while: { $0 == " " })
      if rule.hasPrefix("!") {
        exception.insert(String(rule.dropFirst()))
      } else if rule.hasPrefix("*.") {
        wildcard.insert(String(rule.dropFirst(2)))
      } else if !rule.isEmpty {
        exact.insert(String(rule))
      }
    }
    return (exact, wildcard, exception)
  }()

  /// The registrable domain of a lowercase `domain`: its public suffix plus one more label.
  ///
  /// Returns nil when the domain is itself a public suffix, such as `pv.it`, because then it
  /// names no single organization. A top-level domain the list does not know counts as a
  /// suffix of one label, as the list's own algorithm prescribes.
  static func registrable(_ domain: String) -> String? {
    let labels = domain.split(separator: ".").map(String.init)
    guard labels.count >= 2 else { return nil }
    let table = parsed

    // The longest matching rule wins, and an exception beats a wildcard over the same name.
    // Exceptions win only at equal or shorter length; no current ICANN rule tells the difference.
    var suffixLength = 1
    for start in 0..<labels.count {
      let candidate = labels[start...].joined(separator: ".")
      let length = labels.count - start
      if table.exception.contains(candidate) {
        suffixLength = length - 1
        break
      }
      if table.exact.contains(candidate) {
        suffixLength = length
        break
      }
      if start + 1 < labels.count,
        table.wildcard.contains(labels[(start + 1)...].joined(separator: "."))
      {
        suffixLength = length
        break
      }
    }

    guard labels.count > suffixLength else { return nil }
    return labels.suffix(suffixLength + 1).joined(separator: ".")
  }
}
