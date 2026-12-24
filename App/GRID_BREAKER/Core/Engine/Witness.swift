import Foundation

/// Watches one game on BREACH rules and writes down what counts for the rap sheet. It only reads what the
/// engine reports, so it can never change a run. Works on its own copy of the sheet; the save merges it
/// back when something was filed and when the game ends.
struct Witness: Sendable {
    /// What kind of game it is. Some charges would be a gift in a job that is built around them.
    enum Kind: Sendable, Equatable { case breach(modifiers: Int), daily, protocolRun, job }

    let kind: Kind
    private(set) var sheet: RapSheet
    private var linesOnCore = 0

    init(_ kind: Kind, sheet: RapSheet) {
        self.kind = kind
        self.sheet = sheet
    }

    private var isRun: Bool { kind != .job }
    /// A core that only counts damage.
    private var isPlain: Bool { kind != .job && kind != .protocolRun }

    mutating func restart() { linesOnCore = 0 }

    /// `before`: the state the events happened in. Returns what was filed because of them.
    mutating func see(_ events: [BreachEvent], before: BreachSnapshot, after: BreachSnapshot, on date: Date) -> [Charge] {
        guard !events.isEmpty else { return [] }
        for event in events { see(event, before, after) }
        if isRun {
            sheet.raise(.fevers, to: after.stats.fevers)
            if after.stats.fevers >= Tally.breachRush { sheet.raise(.feverRush, to: 1) }
            sheet.raise(.clutchesInRun, to: after.stats.clutches)
            sheet.raise(.cutsInRun, to: after.stats.cuts)
        } else if after.stats.fevers > 0 {
            sheet.raise(.fevers, to: 1)
        }
        return sheet.settle(on: date)
    }

    private mutating func see(_ event: BreachEvent, _ before: BreachSnapshot, _ after: BreachSnapshot) {
        switch event {
        case let .detonated(blast):
            linesOnCore += 1
            sheet.add(blast.count, to: .links)
            sheet.raise(.line, to: blast.count)
            if blast.circuit { sheet.add(1, to: .loops) }
            if blast.clutch { sheet.add(1, to: .clutches) }
            if blast.circuit && blast.clutch { sheet.raise(.showOff, to: 1) }
            if isPlain { sheet.raise(.burned, to: blast.burned.count) }
        case .ghosted:
            sheet.raise(.saves, to: 1)
        case .breached where isRun:
            sheet.add(1, to: .cores)
            if isPlain && linesOnCore == 1 { sheet.raise(.oneLine, to: 1) }
            if before.ram < 1 { sheet.raise(.lastSecond, to: 1) }
        case let .layerStarted(layer):
            linesOnCore = 0
            guard case let .breach(modifiers) = kind else { break }
            sheet.raise(.layer, to: layer)
            if after.stats.cuts == 0 { sheet.raise(.cleanLayer, to: layer) }
            if modifiers > 0 { sheet.raise(.handicapLayer, to: layer) }
            if modifiers == RunModifier.allCases.count { sheet.raise(.strippedLayer, to: layer) }
        default:
            break
        }
    }
}
