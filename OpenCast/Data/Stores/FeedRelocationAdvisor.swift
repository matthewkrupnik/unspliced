import Foundation
import OpenCastCore

struct FeedRelocationAdvisor {
    enum Verdict: Equatable {
        case clearSuggestion
        case none
        case suggest(URL)
    }

    /// Redirects are routinely CDN noise, so one divergence never suggests a move.
    static let redirectDivergenceThreshold = 3

    private var redirectDivergenceByFeedURL: [String: (targetCanonicalURL: String, count: Int)] = [:]
    private var httpsUpgradeProbedFeedURLs: Set<String> = []

    mutating func recordRedirect(feedURLString: String, finalURL: URL?) -> Verdict {
        guard let finalURL,
              let subscribedHost = URL(string: feedURLString)?.host?.lowercased(),
              let finalHost = finalURL.host?.lowercased()
        else {
            return .none
        }
        guard finalHost != subscribedHost else {
            redirectDivergenceByFeedURL[feedURLString] = nil
            return .clearSuggestion
        }

        let targetCanonicalURL = URLCanonicalizer.canonicalString(for: finalURL)
        var divergence = redirectDivergenceByFeedURL[feedURLString] ?? (targetCanonicalURL, 0)
        if divergence.targetCanonicalURL == targetCanonicalURL {
            divergence.count += 1
        } else {
            divergence = (targetCanonicalURL, 1)
        }
        redirectDivergenceByFeedURL[feedURLString] = divergence
        return divergence.count >= Self.redirectDivergenceThreshold ? .suggest(finalURL) : .none
    }

    /// True when `newFeedURL` is the https feed's own address over http. Following it would only
    /// bounce, since the https upgrade probe brings the subscription straight back.
    static func isHTTPSDowngrade(from feedURLString: String, to newFeedURL: URL) -> Bool {
        guard let feedURL = URL(string: feedURLString),
              feedURL.scheme?.lowercased() == "https",
              newFeedURL.scheme?.lowercased() == "http"
        else {
            return false
        }
        // `URLCanonicalizer` keeps explicit default ports, which name the same address here.
        func canonicalHTTPSString(_ url: URL, defaultPort: Int) -> String? {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.scheme = "https"
            if components?.port == defaultPort {
                components?.port = nil
            }
            return components?.url.map(URLCanonicalizer.canonicalString(for:))
        }
        guard let feedAddress = canonicalHTTPSString(feedURL, defaultPort: 443) else {
            return false
        }
        return canonicalHTTPSString(newFeedURL, defaultPort: 80) == feedAddress
    }

    /// Test-and-mark: true exactly once per feed per launch.
    mutating func shouldProbeHTTPSUpgrade(_ feedURLString: String) -> Bool {
        httpsUpgradeProbedFeedURLs.insert(feedURLString).inserted
    }

    mutating func clearDivergence(_ feedURLString: String) {
        redirectDivergenceByFeedURL[feedURLString] = nil
    }
}
