import Foundation

public struct Lineup: Sendable, Equatable {
    /// nil când oponentul de lane nu poate fi stabilit sigur.
    public let opponent: LivePlayer?
    public let others: [LivePlayer]
    public let role: String?
    public var enemies: [LivePlayer] { (opponent.map { [$0] } ?? []) + others }
}

public enum OpponentFinder {
    static let roles: Set<String> = ["TOP", "JUNGLE", "MIDDLE", "BOTTOM", "UTILITY"]

    /// nil dacă jucătorul local nu e în listă (ex. spectator) sau nu există inamici.
    public static func lineup(from snapshot: LiveSnapshot) -> Lineup? {
        guard let me = snapshot.players.first(where: {
            !$0.riotId.isEmpty && $0.riotId.caseInsensitiveCompare(snapshot.activeRiotId) == .orderedSame
        }) else { return nil }
        let enemies = snapshot.players.filter { $0.team != me.team }
        guard !enemies.isEmpty else { return nil }

        let role = me.position.uppercased()
        let candidates = enemies.indices.filter { enemies[$0].position.uppercased() == role }
        guard roles.contains(role), candidates.count == 1 else {
            return Lineup(opponent: nil, others: enemies, role: nil)
        }
        var others = enemies
        let opponent = others.remove(at: candidates[0])
        return Lineup(opponent: opponent, others: others, role: role)
    }
}

/// Transformă citirile periodice în evenimente de început, schimbare și final.
public struct MatchTracker: Sendable {
    public enum Event: Sendable, Equatable { case none, changed(Lineup), ended }
    private var current: Lineup?
    private var misses = 0
    private let missesToEnd: Int

    public init(missesToEnd: Int = 3) { self.missesToEnd = missesToEnd }

    public mutating func ingest(_ snapshot: LiveSnapshot?) -> Event {
        guard let snapshot, let lineup = OpponentFinder.lineup(from: snapshot) else {
            guard current != nil else { return .none }
            misses += 1
            guard misses >= missesToEnd else { return .none }
            current = nil
            misses = 0
            return .ended
        }
        misses = 0
        guard lineup != current else { return .none }
        current = lineup
        return .changed(lineup)
    }
}
