import Foundation

/// Un jucător așa cum îl raportează jocul, prin Live Client Data API.
public struct LivePlayer: Decodable, Sendable, Equatable {
    public let championName: String
    public let rawChampionName: String
    public let isBot: Bool
    public let position: String
    public let team: String
    public let riotId: String

    enum CodingKeys: String, CodingKey {
        case championName, rawChampionName, isBot, position, team, riotId
    }

    public init(championName: String, rawChampionName: String = "", isBot: Bool = false,
                position: String = "", team: String, riotId: String) {
        self.championName = championName
        self.rawChampionName = rawChampionName
        self.isBot = isBot
        self.position = position
        self.team = team
        self.riotId = riotId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        championName = try c.decode(String.self, forKey: .championName)
        team = try c.decode(String.self, forKey: .team)
        rawChampionName = try c.decodeIfPresent(String.self, forKey: .rawChampionName) ?? ""
        isBot = try c.decodeIfPresent(Bool.self, forKey: .isBot) ?? false
        position = try c.decodeIfPresent(String.self, forKey: .position) ?? ""
        riotId = try c.decodeIfPresent(String.self, forKey: .riotId) ?? ""
    }

    /// Numele și tagul, sau nil dacă jocul nu arată un Riot ID real.
    /// Un nume identic cu al campionului este tratat ca ascuns, ca să nu identificăm pe nimeni din greșeală.
    public var visibleIdentity: (name: String, tag: String)? {
        guard !isBot, let hash = riotId.lastIndex(of: "#") else { return nil }
        let name = String(riotId[..<hash]).trimmingCharacters(in: .whitespaces)
        let tag = String(riotId[riotId.index(after: hash)...]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !tag.isEmpty,
              name.caseInsensitiveCompare(championName) != .orderedSame else { return nil }
        return (name, tag)
    }

    /// Identificator independent de limba jocului, ex. "MonkeyKing".
    public var championAlias: String {
        guard let last = rawChampionName.split(separator: "_").last else { return championName }
        return String(last)
    }
}

public struct LiveSnapshot: Sendable, Equatable {
    public let activeRiotId: String
    public let players: [LivePlayer]
    public init(activeRiotId: String, players: [LivePlayer]) {
        self.activeRiotId = activeRiotId
        self.players = players
    }
}

/// Citește exclusiv API-ul local pe care îl deschide jocul.
public final class LiveClient: Sendable {
    public static let defaultURL = URL(string: "https://127.0.0.1:2999")!
    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL = LiveClient.defaultURL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.connectionProxyDictionary = [:]
        session = URLSession(configuration: config, delegate: LoopbackTrust(), delegateQueue: nil)
    }

    /// nil înseamnă că nu există un meci pregătit.
    public func snapshot() async -> LiveSnapshot? {
        do {
            let players = try await get([LivePlayer].self, "liveclientdata/playerlist")
            guard !players.isEmpty else { return nil }
            let me = try await get(String.self, "liveclientdata/activeplayername")
            return me.isEmpty ? nil : LiveSnapshot(activeRiotId: me, players: players)
        } catch {
            return nil
        }
    }

    private func get<T: Decodable>(_ type: T.Type, _ path: String) async throws -> T {
        let (data, response) = try await session.data(from: baseURL.appendingPathComponent(path))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(type, from: data)
    }
}

/// Jocul folosește un certificat self-signed. Îl acceptăm doar pentru 127.0.0.1:2999.
private final class LoopbackTrust: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.host == "127.0.0.1", space.port == 2999,
              let trust = space.serverTrust else { return (.performDefaultHandling, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }
}
