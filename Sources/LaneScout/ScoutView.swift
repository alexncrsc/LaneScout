import LaneScoutCore
import SwiftUI

private enum Theme {
    static let background = Color(red: 0.075, green: 0.082, blue: 0.098)
    static let text = Color(white: 0.94)
    static let dim = Color(white: 0.60)
    static let line = Color(white: 1, opacity: 0.09)
    static let accent = Color(red: 0.91, green: 0.72, blue: 0.40)
}

private func number(_ value: Double?) -> String {
    value.map { String(format: "%.1f", locale: Locale(identifier: "en_US"), $0) } ?? "—"
}
private func percent(_ value: Int?) -> String { value.map { "\($0)%" } ?? "—" }

struct ScoutView: View {
    @ObservedObject var model: AppModel
    var openSettings: () -> Void
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !model.hasKey || model.keyRejected { keyNotice }
            if let lineup = model.lineup {
                if let opponent = lineup.opponent {
                    OpponentCard(report: model.report(opponent), icon: model.icons[opponent.championName])
                    if model.showAll { rows(lineup.others) }
                    Button(action: model.expand) {
                        Text(model.showAll ? "Only my opponent" : "All enemies")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
                } else {
                    rows(lineup.others)
                }
            }
        }
        .frame(width: 320)
        .background(Theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.dim).frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Hide window")
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.top, 7)
    }

    private var title: String {
        let names = ["TOP": "Top", "JUNGLE": "Jungle", "MIDDLE": "Mid", "BOTTOM": "Bot", "UTILITY": "Support"]
        guard let role = model.lineup?.role, let name = names[role] else { return "Enemy team" }
        return "Your \(name) opponent"
    }

    private var keyNotice: some View {
        Button(action: openSettings) {
            Text(model.hasKey ? "Riot rejected the API key. Open Settings." : "Add your Riot API key in Settings.")
                .font(.system(size: 12)).foregroundStyle(Theme.accent)
                .padding(.horizontal, 14).padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func rows(_ players: [LivePlayer]) -> some View {
        VStack(spacing: 0) {
            ForEach(players.map(model.report)) { report in
                EnemyRow(report: report, icon: model.icons[report.champion])
                    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
            }
        }.padding(.top, 6)
    }
}

private struct ChampionIcon: View {
    let image: NSImage?
    let size: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().interpolation(.high) } else { Theme.line }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size / 6))
        .accessibilityHidden(true)
    }
}

private func identity(_ report: PlayerReport) -> String {
    switch report.kind {
    case .player: report.riotId
    case .hidden: "Hidden"
    case .bot: "Bot"
    }
}

private func rankText(_ report: PlayerReport) -> String {
    switch report.rank {
    case .loading: "Loading…"
    case .failed: report.error == .notFound ? "Profile not found" : "Rank unavailable"
    case .missing: report.kind == .player ? "Unranked" : "—"
    case .value(let r): "\(r.title), \(r.leaguePoints) LP" + (r.isFlex ? " (Flex)" : "")
    }
}

private struct OpponentCard: View {
    let report: PlayerReport
    let icon: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ChampionIcon(image: icon, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.champion).font(.system(size: 18, weight: .semibold))
                    Text(identity(report)).font(.system(size: 12)).foregroundStyle(Theme.dim)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(report.mastery.value.map(String.init) ?? "—")
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text("mastery").font(.system(size: 11)).foregroundStyle(Theme.dim)
                }
            }
            if report.kind == .player {
                HStack(alignment: .firstTextBaseline) {
                    Text(rankText(report)).font(.system(size: 14, weight: .medium))
                    Spacer()
                    if let r = report.rank.value {
                        Text("\(percent(r.winrate)) win (\(r.games))")
                            .font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                }
                recent
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 14)
    }

    @ViewBuilder private var recent: some View {
        switch report.recent {
        case .loading: note("Loading recent games…")
        case .missing: note("No recent games")
        case .failed: note(report.error == .rateLimited ? "Riot API limit reached" : "Games unavailable")
        case .value(let s):
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 6) {
                GridRow {
                    Text("").frame(maxWidth: .infinity)
                    Text("Games"); Text("KDA"); Text("Win")
                }.font(.system(size: 11)).foregroundStyle(Theme.dim)
                line(s.rankedOnly ? "Recent ranked" : "All modes", s.overall, Theme.text)
                line("On \(report.champion)", s.onChampion, Theme.accent)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Theme.dim)
    }

    private func line(_ label: String, _ s: StatLine, _ color: Color) -> some View {
        GridRow {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(s.games)")
            Text(number(s.kda)).fontWeight(.semibold).foregroundStyle(color)
            Text(percent(s.winrate)).fontWeight(.semibold).foregroundStyle(color)
        }.font(.system(size: 14))
    }
}

private struct EnemyRow: View {
    let report: PlayerReport
    let icon: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            ChampionIcon(image: icon, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(report.champion).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if let m = report.mastery.value {
                        Text("M\(m)").font(.system(size: 11)).foregroundStyle(Theme.accent)
                            .accessibilityLabel("Mastery \(m)")
                    }
                }
                Text(report.kind == .player ? rankText(report) : identity(report))
                    .font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(1)
            }
            Spacer(minLength: 4)
            if report.kind == .player {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(number(report.recent.value?.overall.kda)) KDA").font(.system(size: 13, weight: .medium))
                    Text("\(percent(report.recent.value?.overall.winrate)) win")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim)
                }
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 14).padding(.vertical, 8)
        .help(identity(report))
    }
}
