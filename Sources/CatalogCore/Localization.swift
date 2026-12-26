import Foundation

/// Resolves which localized metadata slice a storefront should render.
///
/// Fallback chain, in order:
/// 1. Exact locale match ("ar-EG" → "ar-EG")
/// 2. Same language, any region ("ar-EG" → "ar-SA"), preferring the
///    developer's primary locale when it shares the language
/// 3. The primary locale
/// 4. The first slice, so a listing is never rendered blank
///
/// The chain is deterministic: ties break on locale tag, never on the order
/// slices happened to arrive in a submission payload.
public enum MetadataResolver {
    public static func resolve(
        for listing: AppListing,
        requestedLocale: String
    ) -> LocalizedMetadata? {
        guard !listing.metadata.isEmpty else { return nil }
        let requested = normalize(requestedLocale)

        if let exact = listing.metadata.first(where: { normalize($0.locale) == requested }) {
            return exact
        }

        let language = languageCode(of: requested)
        let sameLanguage = listing.metadata
            .filter { languageCode(of: normalize($0.locale)) == language }
            .sorted { $0.locale < $1.locale }
        if let primary = sameLanguage.first(where: {
            normalize($0.locale) == normalize(listing.primaryLocale)
        }) {
            return primary
        }
        if let first = sameLanguage.first {
            return first
        }

        if let primary = listing.metadata.first(where: {
            normalize($0.locale) == normalize(listing.primaryLocale)
        }) {
            return primary
        }

        return listing.metadata.sorted { $0.locale < $1.locale }.first
    }

    /// "en_US" and "EN-us" both normalize to "en-us" for comparison.
    static func normalize(_ locale: String) -> String {
        locale.replacingOccurrences(of: "_", with: "-").lowercased()
    }

    static func languageCode(of normalizedLocale: String) -> String {
        String(normalizedLocale.split(separator: "-").first ?? "")
    }
}
