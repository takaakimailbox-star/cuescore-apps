import Foundation
import SwiftUI

/// Typed state that the bridge reads from the existing Web engine (`window.__polysciasState()`).
/// Only plain data crosses the bridge: no DOM geometry, no styles. Every dedicated SwiftUI screen
/// renders from these values; routes without a dedicated screen are shown by the legacy WebView.
struct PolysciasAppState: Decodable, Equatable {
    /// home | players | history | settings | setup | score | legacy
    var route: String
    var legacyReason: String?
    var home: PolysciasHomeSnapshot
    var players: PolysciasPlayersPayload?
    var history: PolysciasHistoryPayload?
    var settings: PolysciasSettingsPayload?
    var setup: PolysciasSetupPayload?
    var score: PolysciasScorePayload?
    var toast: PolysciasToastPayload?
    /// Debug builds only: the Web engine's own visible order, used to verify the Swift ports at runtime.
    var oracle: PolysciasOraclePayload?

    static let initial = PolysciasAppState(
        route: "home", legacyReason: nil, home: .empty, players: nil, history: nil,
        settings: nil, setup: nil, score: nil, toast: nil, oracle: nil
    )
}

struct PolysciasToastPayload: Decodable, Equatable {
    var title: String
    var message: String
}

struct PolysciasOraclePayload: Decodable, Equatable {
    var playerOrder: [String]?
    var historyIds: [String]?
}

// MARK: - Players

struct PolysciasPlayersPayload: Decodable, Equatable {
    struct Labels: Decodable, Equatable {
        var title: String
        var searchPlaceholder: String
        var count: String
        var addAccessibility: String
        var primaryBadge: String
        var emptyLine1: String
        var emptyLine2: String
        var emptyNoMatch: String
        /// Templates with `\u{1}` in place of the player name.
        var rowInfoAccessibility: String
        var rowEditAccessibility: String
    }

    var isPro: Bool
    var players: [PolysciasPlayer]
    /// nil when unchanged since the previous state (the model keeps the last list).
    var records: [PolysciasRecordSummary]?
    var labels: Labels
}

// MARK: - History

struct PolysciasHistoryPayload: Decodable, Equatable {
    struct Labels: Decodable, Equatable {
        var title: String
        var receive: String
        var receiveAccessibility: String
        var filterAccessibility: String
        var all: String
        var count: String
        var emptyLine1: String
        var emptyLine2: String
        var emptyForFilter: String
        var loadMoreTemplate: String
        var hiddenPastTitle: String?
        var hiddenPastBody: String?
        var hiddenPastAction: String?
        var hiddenPastAccessibility: String?
    }

    var isPro: Bool
    var selectedDiscipline: String
    var receiveVisible: Bool
    var hiddenPastCount: Int
    var players: [PolysciasPlayer]
    var records: [PolysciasRecordSummary]?
    var labels: Labels
}

// MARK: - Settings

struct PolysciasSettingsPayload: Decodable, Equatable {
    struct Plan: Decodable, Equatable {
        var sectionTitle: String
        var accessibility: String
        var label: String
        var status: String
        var actionLabel: String
        var actionEnabled: Bool
    }

    struct DataRow: Decodable, Equatable, Identifiable {
        var action: String
        var title: String
        var subtitle: String
        var proBadge: String?
        var disabled: Bool
        var id: String { action }
    }

    struct InfoRow: Decodable, Equatable, Identifiable {
        var kind: String
        var title: String
        var id: String { kind }
    }

    var title: String
    var plan: Plan
    var dataTitle: String
    var dataRows: [DataRow]
    var infoTitle: String
    var infoRows: [InfoRow]
    var legalNote: String?
    var copyright: String
}

// MARK: - Match setup

struct PolysciasSetupPayload: Decodable, Equatable {
    struct Player: Decodable, Equatable {
        var slot: Int
        var badge: String
        var name: String
        var displayName: String
        var isEmpty: Bool
        var avatarSource: String
        var selectAccessibility: String
        var goalLabel: String
        var goalDisplay: String
        var goalValue: Int?
        var jpaSkill: Int?
        var jpaTarget: String?
        var goalAccessibility: String
    }

    struct ShotClock: Decodable, Equatable {
        var title: String
        var subtitle: String
        var enabled: Bool
        var baseLabel: String
        var extLabel: String
        var base: Int
        var ext: Int
        var unit: String
        var bases: [Int]
        var exts: [Int]
    }

    struct Labels: Decodable, Equatable {
        var newMatch: String
        var back: String
        var swap: String
        var swapAccessibility: String
        var start: String
        var raceTitle: String
        var otherOption: String
        var customTitle: String
        var customPlaceholder: String
        var apply: String
        var cancel: String
        var jpaTargetTemplate: String
    }

    var discipline: String
    var disciplineName: String
    var players: [Player]
    var shotClock: ShotClock?
    var startEnabled: Bool
    var reason: String?
    var labels: Labels
}

// MARK: - Score

struct PolysciasScorePayload: Decodable, Equatable {
    struct Player: Decodable, Equatable {
        var name: String
        var avatarSource: String
        var score: String
        var eightLabel: String?
        var eightLow: Bool?
        var goalLabel: String
        var goal: String
        var active: Bool
    }

    struct Ball: Decodable, Equatable, Identifiable {
        var number: Int
        var used: Bool
        var disabled: Bool
        var accessibility: String
        var id: Int { number }
    }

    struct Action: Decodable, Equatable, Identifiable {
        var id: String
        /// The large text of the 3 Cushion buttons (`<strong>`: "+1", "交代"); nil or empty for the icon buttons.
        var strong: String? = nil
        var label: String
        var disabled: Bool
        var accessibility: String
    }

    /// The public 3 Cushion board (Gate2 native payload): run in play and the innings table (name | INN | name).
    struct ThreeCushionBoard: Decodable, Equatable {
        struct Row: Decodable, Equatable {
            var p1: String
            var inning: String
            var p2: String
            var current: Bool
        }
        var runLabel: String
        var runValue: String
        var head: [String]
        var rows: [Row]
    }

    struct LogItem: Decodable, Equatable {
        /// ball | dead | symbol
        var kind: String
        var number: Int?
        var symbol: String?
    }

    struct LogRow: Decodable, Equatable {
        var rack: Int
        var label: String
        var p1: [LogItem]
        var p2: [LogItem]
        var active: Bool
    }

    struct Status: Decodable, Equatable {
        var rackLabel: String
        var rack: String
        var inningLabel: String
        var inning: String
        var deadLabel: String?
        var dead: String?
    }

    struct BreakPrompt: Decodable, Equatable {
        var illegalEight: Bool?
        var lead: String
        var backAccessibility: String
        var breaker: Int
        var players: [BreakPlayer]
        var balls: [BreakBall]
        var scratchLabel: String
        var scratchOn: Bool
        var pushOutVisible: Bool
        var pushOutLabel: String
        var pushOutOn: Bool
        var saveLabel: String
        var saveEnabled: Bool
    }

    struct BreakPlayer: Decodable, Equatable {
        var slot: Int
        var name: String
        var avatarSource: String
        var selected: Bool
    }

    struct BreakBall: Decodable, Equatable, Identifiable {
        var number: Int
        var selected: Bool
        var disabled: Bool
        var id: Int { number }
    }

    var discipline: String
    var title: String
    var startTime: String
    var backAccessibility: String
    var players: [Player]
    var turnArrowToward: Int
    var status: Status?
    var balls: [Ball]
    var actions: [Action]
    var log: [LogRow]
    var breakPrompt: BreakPrompt?
    var ballColors: [String: String]
    var threeCushion: ThreeCushionBoard? = nil
}

// MARK: - Model

@MainActor
final class PolysciasAppModel: ObservableObject {
    @Published private(set) var state: PolysciasAppState = .initial
    /// Last full record list per screen (the bridge omits unchanged lists).
    @Published private(set) var playerRecords: [PolysciasRecordSummary] = []
    @Published private(set) var historyRecords: [PolysciasRecordSummary] = []

    func update(_ next: PolysciasAppState) {
        if let records = next.players?.records { playerRecords = records }
        if let records = next.history?.records { historyRecords = records }
        var stored = next
        stored.players?.records = nil
        stored.history?.records = nil
        if stored != state { state = stored }
    }

    var hasDedicatedScreen: Bool {
        switch state.route {
        case "home": return true
        case "players": return state.players != nil
        case "history": return state.history != nil
        case "settings": return state.settings != nil
        case "setup": return state.setup != nil
        case "score": return state.score != nil
        default: return false
        }
    }
}

/// Fills a `\u{1}` placeholder template produced by the Web engine's localized catalog.
func polysciasFill(_ template: String, _ value: String) -> String {
    template.replacingOccurrences(of: "\u{1}", with: value)
}
