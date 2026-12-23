import AppKit
import LaneScoutCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var lineup: Lineup?
    @Published private(set) var reports: [String: PlayerReport] = [:]
    @Published private(set) var icons: [String: NSImage] = [:]
    @Published private(set) var showAll = false
    @Published private(set) var hasKey = false

    var onVisibility: ((Bool) -> Void)?

    private let catalog = ChampionCatalog()
    private let live: LiveClient
    private let endpoints: RiotAPI.Endpoints
    private var api: RiotAPI?
    private var tracker = MatchTracker()
    private var loading: Task<Void, Never>?
    private var isDemo = false

    init() {
        // Adresele pot fi înlocuite doar cu un server local, pentru teste.
        let env = ProcessInfo.processInfo.environment
        func local(_ name: String) -> URL? {
            guard let url = env[name].flatMap(URL.init(string:)), url.host == "127.0.0.1" else { return nil }
            return url
        }
        live = LiveClient(baseURL: local("LANESCOUT_LIVE_URL") ?? LiveClient.defaultURL)
        if let fake = local("LANESCOUT_RIOT_URL") {
            endpoints = .init(platform: fake, region: fake)
            api = RiotAPI(key: "test", endpoints: endpoints)
            hasKey = true
        } else {
            endpoints = .eune
            if let key = KeychainStore.load() { useKey(key) }
        }
    }

    var keyRejected: Bool { reports.values.contains { $0.error == .invalidKey } }

    // MARK: Cheie

    func saveKey(_ key: String) async -> String? {
        do { try await RiotAPI(key: key, endpoints: endpoints).validateKey() }
        catch RiotError.invalidKey { return "Riot a respins cheia. Verifică dacă a expirat." }
        catch { return "Nu am putut verifica cheia. Încearcă din nou." }
        guard KeychainStore.save(key) else { return "Cheia nu a putut fi salvată în Keychain." }
        useKey(key)
        if !isDemo { reports = [:]; load() }
        return nil
    }

    private func useKey(_ key: String) {
        api = RiotAPI(key: key, endpoints: endpoints, cacheFolder: Self.cacheFolder)
        hasKey = true
    }

    private static let cacheFolder = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LaneScout/matches")

    // MARK: Meci

    func run() async {
        while !Task.isCancelled {
            let event = tracker.ingest(await live.snapshot())
            switch event {
            case .none: break
            case .changed(let new):
                isDemo = false
                let isSameMatch = Set(lineup?.enemies.map(key) ?? []) == Set(new.enemies.map(key))
                if !isSameMatch { reports = [:]; showAll = false }
                lineup = new
                load()
                onVisibility?(true)
            case .ended:
                if !isDemo { clear() }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func expand() {
        showAll.toggle()
        if showAll, !isDemo { load() }
    }

    func key(_ player: LivePlayer) -> String { PlayerReport(player: player).id }

    func report(_ player: LivePlayer) -> PlayerReport {
        reports[key(player)] ?? PlayerReport(player: player)
    }

    /// Oponentul de lane se încarcă primul; ceilalți doar când sunt vizibili.
    private func load() {
        loading?.cancel()
        guard let lineup, let api else { return }
        let players = lineup.opponent == nil || showAll ? lineup.enemies : [lineup.opponent!]
        let scout = Scout(api: api, catalog: catalog)
        loading = Task {
            for player in players {
                if Task.isCancelled { return }
                if let done = reports[key(player)], !done.recent.isLoading, done.error == nil { continue }
                await scout.load(player) { report in
                    guard !Task.isCancelled else { return }
                    self.reports[report.id] = report
                    self.loadIcon(report)
                }
            }
        }
    }

    private func loadIcon(_ report: PlayerReport) {
        guard let url = report.iconURL, icons[report.champion] == nil else { return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data) {
                icons[report.champion] = image
            }
        }
    }

    private func clear() {
        loading?.cancel()
        lineup = nil
        reports = [:]
        showAll = false
        onVisibility?(false)
    }

    // MARK: Demo

    func toggleDemo() {
        if isDemo { isDemo = false; clear(); return }
        guard lineup == nil else { onVisibility?(true); return }
        startDemo()
    }

    func startDemo(laneless: Bool = false) {
        isDemo = true
        let data: [(String, String, String, RankEntry?, Int, StatLine, StatLine)] = [
            ("Ahri", "MIDDLE", "Vulpea Demo#EUNE", .init(queueType: "RANKED_SOLO_5x5", tier: "EMERALD", rank: "II", leaguePoints: 47, wins: 112, losses: 98), 23,
             .init(games: 10, wins: 6, kills: 71, deaths: 42, assists: 68), .init(games: 4, wins: 3, kills: 34, deaths: 14, assists: 29)),
            ("Garen", "TOP", "Exemplu Top#0001", .init(queueType: "RANKED_SOLO_5x5", tier: "PLATINUM", rank: "I", leaguePoints: 12, wins: 64, losses: 70), 11,
             .init(games: 10, wins: 4, kills: 48, deaths: 55, assists: 40), .init(games: 7, wins: 3, kills: 33, deaths: 36, assists: 25)),
            ("Vi", "JUNGLE", "Exemplu Jungle#0002", .init(queueType: "RANKED_FLEX_SR", tier: "GOLD", rank: "III", leaguePoints: 80, wins: 31, losses: 22), 8,
             .init(games: 10, wins: 7, kills: 66, deaths: 39, assists: 92), .init(games: 2, wins: 2, kills: 15, deaths: 6, assists: 21)),
            ("Jinx", "BOTTOM", "Exemplu ADC#0003", nil, 5,
             .init(games: 9, wins: 4, kills: 58, deaths: 61, assists: 50), .init()),
            ("Lulu", "UTILITY", "", nil, 0, .init(), .init()),
        ]
        let players = data.map {
            LivePlayer(championName: $0.0, position: laneless ? "" : $0.1, team: "CHAOS", riotId: $0.2)
        }
        let me = LivePlayer(championName: "Syndra", position: laneless ? "" : "MIDDLE", team: "ORDER", riotId: "Eu#DEMO")
        lineup = OpponentFinder.lineup(from: LiveSnapshot(activeRiotId: "Eu#DEMO", players: [me] + players))
        for (player, d) in zip(players, data) where player.visibleIdentity != nil {
            var r = PlayerReport(player: player)
            r.rank = d.3.map { .value($0) } ?? .missing
            r.mastery = .value(d.4)
            r.recent = .value(.init(overall: d.5, onChampion: d.6, rankedOnly: d.3 != nil))
            reports[r.id] = r
        }
        Task {
            for player in players {
                guard let icon = await catalog.find(player.championAlias)?.icon, isDemo else { continue }
                var r = report(player)
                r.iconURL = icon
                loadIcon(r)
            }
        }
        onVisibility?(true)
    }
}
