import Foundation

public enum RiotError: Error, Equatable, Sendable {
    case invalidKey, notFound, rateLimited, server(Int), network
}

/// Fereastră glisantă; limitele inițiale sunt cele ale cheii de development,
/// apoi se folosesc cele din headerele Riot.
struct RateLimiter {
    var limits: [(count: Int, seconds: Double)] = [(20, 1), (100, 120)]
    var blockedUntil = Date.distantPast
    private var sent: [Date] = []

    /// 0 dacă apelul a fost rezervat, altfel câte secunde trebuie așteptat.
    mutating func reserve(now: Date = Date()) -> TimeInterval {
        if blockedUntil > now { return blockedUntil.timeIntervalSince(now) }
        let longest = limits.map(\.seconds).max() ?? 0
        sent.removeAll { now.timeIntervalSince($0) >= longest }
        var wait = 0.0
        for limit in limits {
            let recent = sent.filter { now.timeIntervalSince($0) < limit.seconds }
            if recent.count >= limit.count {
                let freeing = recent[recent.count - limit.count]
                wait = max(wait, limit.seconds - now.timeIntervalSince(freeing) + 0.05)
            }
        }
        if wait == 0 { sent.append(now) }
        return wait
    }

    static func parse(_ header: String) -> [(count: Int, seconds: Double)]? {
        let parsed = header.split(separator: ",").compactMap { part -> (count: Int, seconds: Double)? in
            let n = part.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return n.count == 2 && n[0] > 0 && n[1] > 0 ? (n[0], Double(n[1])) : nil
        }
        return parsed.isEmpty ? nil : parsed
    }
}

public actor RiotAPI {
    public struct Endpoints: Sendable {
        public var platform: URL
        public var region: URL
        public init(platform: URL, region: URL) { self.platform = platform; self.region = region }
        public static let eune = Endpoints(platform: URL(string: "https://eun1.api.riotgames.com")!,
                                           region: URL(string: "https://europe.api.riotgames.com")!)
    }

    private struct Account: Decodable { let puuid: String }
    private struct Mastery: Decodable { let championLevel: Int }

    private let key: String
    private let endpoints: Endpoints
    private let session: URLSession
    private let cacheFolder: URL?
    private var limiters: [URL: RateLimiter] = [:]
    private var puuids: [String: String] = [:]
    private var ranks: [String: (date: Date, entry: RankEntry?)] = [:]

    public init(key: String, endpoints: Endpoints = .eune, cacheFolder: URL? = nil,
                configuration: URLSessionConfiguration = .ephemeral) {
        self.key = key
        self.endpoints = endpoints
        self.cacheFolder = cacheFolder
        configuration.timeoutIntervalForRequest = 10
        session = URLSession(configuration: configuration)
        if let cacheFolder {
            try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        }
    }

    public func validateKey() async throws {
        _ = try await data(endpoints.platform, "/lol/status/v4/platform-data")
    }

    public func puuid(name: String, tag: String) async throws -> String {
        let id = "\(name)#\(tag)".lowercased()
        if let known = puuids[id] { return known }
        let path = "/riot/account/v1/accounts/by-riot-id/\(Self.escape(name))/\(Self.escape(tag))"
        let account: Account = try await get(endpoints.region, path)
        puuids[id] = account.puuid
        return account.puuid
    }

    public func rank(puuid: String) async throws -> RankEntry? {
        if let hit = ranks[puuid], Date().timeIntervalSince(hit.date) < 1800 { return hit.entry }
        let entries: [RankEntry] = try await get(endpoints.platform, "/lol/league/v4/entries/by-puuid/\(puuid)")
        let best = RankEntry.best(entries)
        ranks[puuid] = (Date(), best)
        return best
    }

    public func masteryLevel(puuid: String, championId: Int) async throws -> Int? {
        do {
            let path = "/lol/champion-mastery/v4/champion-masteries/by-puuid/\(puuid)/by-champion/\(championId)"
            let mastery: Mastery = try await get(endpoints.platform, path)
            return mastery.championLevel
        } catch RiotError.notFound {
            return nil
        }
    }

    public func recentStats(puuid: String, championId: Int?) async throws -> RecentStats {
        let base = "/lol/match/v5/matches/by-puuid/\(puuid)/ids?start=0&count=10"
        var ids: [String] = try await get(endpoints.region, base + "&type=ranked")
        let ranked = !ids.isEmpty
        if !ranked { ids = try await get(endpoints.region, base) }

        var matches: [MatchRecord] = []
        var firstError: Error?
        await withTaskGroup(of: Result<MatchRecord, Error>.self) { group in
            for id in ids {
                group.addTask {
                    do { return .success(try await self.match(id, containing: puuid)) }
                    catch { return .failure(error) }
                }
            }
            for await result in group {
                switch result {
                case .success(let match): matches.append(match)
                case .failure(let error): firstError = firstError ?? error
                }
            }
        }
        if matches.isEmpty, let firstError { throw firstError }
        return RecentStats(matches: matches, puuid: puuid, championId: championId, rankedOnly: ranked)
    }

    /// PUUID-urile diferă între chei, așa că un fișier fără jucătorul căutat este ignorat.
    private func match(_ id: String, containing puuid: String) async throws -> MatchRecord {
        let safe = id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        let file = safe ? cacheFolder?.appendingPathComponent("\(id).json") : nil
        if let file, let data = try? Data(contentsOf: file),
           let cached = try? JSONDecoder().decode(MatchRecord.self, from: data),
           cached.info.participants.contains(where: { $0.puuid == puuid }) {
            return cached
        }
        let match: MatchRecord = try await get(endpoints.region, "/lol/match/v5/matches/\(Self.escape(id))")
        if let file { try? JSONEncoder().encode(match).write(to: file, options: .atomic) }
        return match
    }

    // MARK: HTTP

    private func get<T: Decodable>(_ base: URL, _ path: String) async throws -> T {
        let body = try await data(base, path)
        do { return try JSONDecoder().decode(T.self, from: body) } catch { throw RiotError.server(200) }
    }

    private func data(_ base: URL, _ path: String) async throws -> Data {
        guard let url = URL(string: base.absoluteString + path) else { throw RiotError.notFound }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "X-Riot-Token")

        for _ in 0..<3 {
            while true {
                let wait = limiters[base, default: RateLimiter()].reserve()
                if wait <= 0 { break }
                try await Task.sleep(for: .seconds(wait))
            }
            let body: Data, response: URLResponse
            do { (body, response) = try await session.data(for: request) } catch {
                if Task.isCancelled { throw CancellationError() }
                throw RiotError.network
            }
            guard let http = response as? HTTPURLResponse else { throw RiotError.network }
            if let header = http.value(forHTTPHeaderField: "X-App-Rate-Limit"),
               let limits = RateLimiter.parse(header) {
                limiters[base, default: RateLimiter()].limits = limits
            }
            switch http.statusCode {
            case 200: return body
            case 401, 403: throw RiotError.invalidKey
            case 404: throw RiotError.notFound
            case 429:
                let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 2
                limiters[base, default: RateLimiter()].blockedUntil = Date().addingTimeInterval(seconds)
            default: throw RiotError.server(http.statusCode)
            }
        }
        throw RiotError.rateLimited
    }

    static func escape(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
