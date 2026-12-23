import Foundation

public struct MatchParticipant: Codable, Sendable, Equatable {
    public let puuid: String
    public let championId: Int
    public let kills: Int
    public let deaths: Int
    public let assists: Int
    public let win: Bool
    public let gameEndedInEarlySurrender: Bool?
}

public struct MatchRecord: Codable, Sendable, Equatable {
    public struct Info: Codable, Sendable, Equatable {
        public let gameDuration: Int
        public let participants: [MatchParticipant]
    }
    public let info: Info

    var isRemake: Bool {
        info.gameDuration < 300 || info.participants.contains { $0.gameEndedInEarlySurrender == true }
    }
}

public struct StatLine: Sendable, Equatable {
    public var games = 0, wins = 0, kills = 0, deaths = 0, assists = 0

    public init(games: Int = 0, wins: Int = 0, kills: Int = 0, deaths: Int = 0, assists: Int = 0) {
        self.games = games; self.wins = wins
        self.kills = kills; self.deaths = deaths; self.assists = assists
    }

    public var kda: Double? { games == 0 ? nil : Double(kills + assists) / Double(max(1, deaths)) }
    public var winrate: Int? { Self.percent(wins: wins, games: games) }

    public static func percent(wins: Int, games: Int) -> Int? {
        games == 0 ? nil : Int((Double(wins) / Double(games) * 100).rounded())
    }

    mutating func add(_ p: MatchParticipant) {
        games += 1
        if p.win { wins += 1 }
        kills += p.kills; deaths += p.deaths; assists += p.assists
    }
}

public struct RecentStats: Sendable, Equatable {
    public let overall: StatLine
    public let onChampion: StatLine
    public let rankedOnly: Bool

    public init(overall: StatLine, onChampion: StatLine, rankedOnly: Bool) {
        self.overall = overall; self.onChampion = onChampion; self.rankedOnly = rankedOnly
    }

    public init(matches: [MatchRecord], puuid: String, championId: Int?, rankedOnly: Bool) {
        var all = StatLine(), champ = StatLine()
        for match in matches where !match.isRemake {
            guard let p = match.info.participants.first(where: { $0.puuid == puuid }) else { continue }
            all.add(p)
            if p.championId == championId { champ.add(p) }
        }
        self.init(overall: all, onChampion: champ, rankedOnly: rankedOnly)
    }
}

public struct RankEntry: Decodable, Sendable, Equatable {
    public let queueType: String
    public let tier: String
    public let rank: String
    public let leaguePoints: Int
    public let wins: Int
    public let losses: Int

    public init(queueType: String, tier: String, rank: String, leaguePoints: Int, wins: Int, losses: Int) {
        self.queueType = queueType; self.tier = tier; self.rank = rank
        self.leaguePoints = leaguePoints; self.wins = wins; self.losses = losses
    }

    public var isFlex: Bool { queueType == "RANKED_FLEX_SR" }
    public var games: Int { wins + losses }
    public var winrate: Int? { StatLine.percent(wins: wins, games: games) }
    public var title: String {
        let apex = ["MASTER", "GRANDMASTER", "CHALLENGER"].contains(tier)
        return tier.capitalized + (apex ? "" : " \(rank)")
    }

    /// Solo/Duo are prioritate; Flex doar dacă nu există Solo.
    static func best(_ entries: [RankEntry]) -> RankEntry? {
        entries.first { $0.queueType == "RANKED_SOLO_5x5" } ?? entries.first { $0.isFlex }
    }
}
