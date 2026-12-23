import Foundation
import Testing
@testable import LaneScoutCore

private func player(_ champ: String, _ team: String, _ pos: String, id: String? = nil) -> LivePlayer {
    LivePlayer(championName: champ, position: pos, team: team, riotId: id ?? "P\(champ)#EUNE")
}
private func snapshot(mine: String = "MIDDLE", enemies: [String]) -> LiveSnapshot {
    let names = ["Garen", "Vi", "Zed", "Jinx", "Lulu"]
    return LiveSnapshot(activeRiotId: "Eu#EUNE",
        players: [player("Ahri", "ORDER", mine, id: "Eu#EUNE")]
            + zip(names, enemies).map { player($0, "CHAOS", $1) })
}
private let standard = ["TOP", "JUNGLE", "MIDDLE", "BOTTOM", "UTILITY"]

@Suite struct OpponentTests {
    @Test func findsLaneOpponent() {
        let l = OpponentFinder.lineup(from: snapshot(enemies: standard))
        #expect(l?.opponent?.championName == "Zed")
        #expect(l?.others.count == 4)
    }
    @Test func missingDuplicateOrNoRolesFallBackToEveryone() {
        for s in [snapshot(enemies: ["TOP", "JUNGLE", "", "BOTTOM", "UTILITY"]),
                  snapshot(enemies: ["TOP", "MIDDLE", "MIDDLE", "BOTTOM", "UTILITY"]),
                  snapshot(mine: "", enemies: ["", "", "", "", ""]),
                  snapshot(mine: "NONE", enemies: ["NONE", "TOP", "", "", ""])] {
            let l = OpponentFinder.lineup(from: s)
            #expect(l != nil && l?.opponent == nil)
            #expect(l?.enemies.count == 5)
        }
    }
    @Test func spectatorIsIgnored() {
        let s = snapshot(enemies: standard)
        #expect(OpponentFinder.lineup(from: LiveSnapshot(activeRiotId: "X#1", players: s.players)) == nil)
    }
    @Test func hiddenPlayersHaveNoIdentity() {
        #expect(player("Zed", "CHAOS", "", id: "").visibleIdentity == nil)
        #expect(player("Zed", "CHAOS", "", id: "Zed").visibleIdentity == nil)
        #expect(player("Zed", "CHAOS", "", id: "Zed#EUNE").visibleIdentity == nil)
        #expect(player("Zed", "CHAOS", "", id: "Ana Ion#123").visibleIdentity?.name == "Ana Ion")
    }
    @Test func trackerLifecycle() {
        var t = MatchTracker(missesToEnd: 2)
        #expect(t.ingest(nil) == .none)
        guard case .changed = t.ingest(snapshot(enemies: standard)) else { Issue.record("no start"); return }
        #expect(t.ingest(snapshot(enemies: standard)) == .none)
        #expect(t.ingest(nil) == .none)
        #expect(t.ingest(nil) == .ended)
        #expect(t.ingest(nil) == .none)
    }
    @Test func decodesGamePayload() throws {
        let json = #"[{"championName":"吴","rawChampionName":"game_character_displayname_MonkeyKing","isBot":false,"position":"TOP","team":"ORDER","riotId":"A#B","level":1}]"#
        let p = try JSONDecoder().decode([LivePlayer].self, from: Data(json.utf8))
        #expect(p[0].championAlias == "MonkeyKing")
    }
}

@Suite struct StatsTests {
    private func match(_ k: Int, _ d: Int, _ a: Int, win: Bool, champ: Int = 1, duration: Int = 1800, remake: Bool = false) -> MatchRecord {
        MatchRecord(info: .init(gameDuration: duration, participants: [
            .init(puuid: "me", championId: champ, kills: k, deaths: d, assists: a, win: win, gameEndedInEarlySurrender: remake)]))
    }
    @Test func aggregatesAndSkipsRemakes() {
        let s = RecentStats(matches: [match(5, 2, 5, win: true), match(1, 3, 4, win: false, champ: 2),
                                      match(9, 0, 9, win: true, duration: 120), match(9, 0, 9, win: true, remake: true)],
                            puuid: "me", championId: 1, rankedOnly: true)
        #expect(s.overall.games == 2 && s.overall.kda == 3 && s.overall.winrate == 50)
        #expect(s.onChampion.games == 1 && s.onChampion.kda == 5)
    }
    @Test func zeroDeathsAndNoGames() {
        #expect(StatLine(games: 1, kills: 4, assists: 3).kda == 7)
        #expect(StatLine().kda == nil && StatLine().winrate == nil)
    }
    @Test func prefersSoloRank() {
        let flex = RankEntry(queueType: "RANKED_FLEX_SR", tier: "GOLD", rank: "I", leaguePoints: 1, wins: 1, losses: 1)
        let solo = RankEntry(queueType: "RANKED_SOLO_5x5", tier: "MASTER", rank: "I", leaguePoints: 1, wins: 1, losses: 1)
        #expect(RankEntry.best([flex, solo]) == solo)
        #expect(RankEntry.best([flex]) == flex)
        #expect(RankEntry.best([]) == nil)
        #expect(solo.title == "Master" && flex.title == "Gold I")
    }
}

final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (URL) -> (Int, [String: String], String) = { _ in (500, [:], "") }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (code, headers, body) = Self.handler(request.url!)
        let r = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct APITests {
    private func api() -> RiotAPI {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StubProtocol.self]
        return RiotAPI(key: "test", configuration: c)
    }
    @Test func mapsErrors() async {
        StubProtocol.handler = { _ in (403, [:], "") }
        await #expect(throws: RiotError.invalidKey) { try await api().rank(puuid: "x") }
        StubProtocol.handler = { _ in (404, [:], "") }
        await #expect(throws: RiotError.notFound) { try await api().puuid(name: "a", tag: "b") }
    }
    @Test func missingMasteryAndUnranked() async throws {
        StubProtocol.handler = { _ in (404, [:], "") }
        #expect(try await api().masteryLevel(puuid: "x", championId: 1) == nil)
        StubProtocol.handler = { _ in (200, [:], "[]") }
        #expect(try await api().rank(puuid: "x") == nil)
    }
    @Test func retriesAfter429() async throws {
        nonisolated(unsafe) var calls = 0
        StubProtocol.handler = { _ in calls += 1; return calls == 1 ? (429, ["Retry-After": "1"], "") : (200, [:], "[]") }
        let start = Date()
        _ = try await api().rank(puuid: "x")
        #expect(calls == 2 && Date().timeIntervalSince(start) >= 0.9)
    }
    @Test func fallsBackToAllQueues() async throws {
        StubProtocol.handler = { url in
            if url.absoluteString.contains("type=ranked") { return (200, [:], "[]") }
            if url.path.hasSuffix("/ids") { return (200, [:], #"["EUN1_1"]"#) }
            return (200, [:], #"{"info":{"gameDuration":1500,"participants":[{"puuid":"x","championId":1,"kills":2,"deaths":1,"assists":2,"win":true}]}}"#)
        }
        let s = try await api().recentStats(puuid: "x", championId: 1)
        #expect(!s.rankedOnly && s.overall.games == 1 && s.overall.kda == 4)
    }
    @Test func escapesNames() { #expect(RiotAPI.escape("Ștefan /x") == "%C8%98tefan%20%2Fx") }
    @Test func limiterWaits() {
        var l = RateLimiter()
        l.limits = RateLimiter.parse("2:10")!
        let t = Date()
        #expect(l.reserve(now: t) == 0 && l.reserve(now: t) == 0)
        #expect(l.reserve(now: t) > 9)
        #expect(l.reserve(now: t.addingTimeInterval(10.1)) == 0)
    }
}
