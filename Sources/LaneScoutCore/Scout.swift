import Foundation

public enum Field<Value: Sendable>: Sendable {
    case loading, missing, failed, value(Value)
    public var value: Value? { if case .value(let v) = self { return v } else { return nil } }
    public var isLoading: Bool { if case .loading = self { return true } else { return false } }
}

public struct PlayerReport: Sendable, Identifiable {
    public enum Kind: Sendable { case player, hidden, bot }
    public let id: String
    public let champion: String
    public let riotId: String
    public let kind: Kind
    public var iconURL: URL?
    public var rank: Field<RankEntry> = .loading
    public var mastery: Field<Int> = .loading
    public var recent: Field<RecentStats> = .loading
    public var error: RiotError?

    public init(player: LivePlayer) {
        id = "\(player.team)|\(player.championName)|\(player.riotId)"
        champion = player.championName
        kind = player.isBot ? .bot : (player.visibleIdentity == nil ? .hidden : .player)
        riotId = kind == .player ? player.riotId : ""
        if kind != .player { rank = .missing; mastery = .missing; recent = .missing }
    }

    mutating func fail(_ error: Error) {
        self.error = error as? RiotError ?? self.error
        if rank.isLoading { rank = .failed }
        if mastery.isLoading { mastery = .failed }
        if recent.isLoading { recent = .failed }
    }
}

/// Lista publică de campioni din Data Dragon.
public actor ChampionCatalog {
    private struct List: Decodable {
        struct Champion: Decodable { let id: String; let key: String }
        let data: [String: Champion]
    }
    private let base = "https://ddragon.leagueoflegends.com"
    private var version = ""
    private var champions: [String: (id: String, key: Int)] = [:]

    public init() {}

    public func find(_ alias: String) async -> (key: Int, icon: URL?)? {
        if champions.isEmpty { await load() }
        guard let c = champions[alias.lowercased()] else { return nil }
        return (c.key, URL(string: "\(base)/cdn/\(version)/img/champion/\(c.id).png"))
    }

    private func load() async {
        guard let versions = try? await fetch([String].self, "\(base)/api/versions.json"),
              let latest = versions.first,
              let list = try? await fetch(List.self, "\(base)/cdn/\(latest)/data/en_US/champion.json")
        else { return }
        version = latest
        for c in list.data.values { if let key = Int(c.key) { champions[c.id.lowercased()] = (c.id, key) } }
    }

    private func fetch<T: Decodable>(_ type: T.Type, _ url: String) async throws -> T {
        let (data, _) = try await URLSession.shared.data(from: URL(string: url)!)
        return try JSONDecoder().decode(type, from: data)
    }
}

public struct Scout: Sendable {
    private let api: RiotAPI
    private let catalog: ChampionCatalog

    public init(api: RiotAPI, catalog: ChampionCatalog) { self.api = api; self.catalog = catalog }

    /// Trimite raportul de fiecare dată când apare o informație nouă.
    public func load(_ player: LivePlayer, update: @MainActor @Sendable (PlayerReport) -> Void) async {
        var report = PlayerReport(player: player)
        let champion = await catalog.find(player.championAlias)
        report.iconURL = champion?.icon
        await update(report)
        guard let identity = player.visibleIdentity else { return }

        do {
            let puuid = try await api.puuid(name: identity.name, tag: identity.tag)

            do { report.rank = try await api.rank(puuid: puuid).map { .value($0) } ?? .missing }
            catch { report.rank = .failed; report.error = error as? RiotError }
            await update(report)

            if let champion {
                do { report.mastery = try await api.masteryLevel(puuid: puuid, championId: champion.key)
                    .map { .value($0) } ?? .missing }
                catch { report.mastery = .failed; report.error = error as? RiotError }
            } else {
                report.mastery = .failed
            }
            await update(report)

            let recent = try await api.recentStats(puuid: puuid, championId: champion?.key)
            report.recent = recent.overall.games > 0 ? .value(recent) : .missing
        } catch {
            report.fail(error)
        }
        if !Task.isCancelled { await update(report) }
    }
}
