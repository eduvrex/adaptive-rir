//
//  SplitTemplates.swift
//  AdaptiveRIR
//
//  Split catalog and plan-day generation. A split is a sequence of day
//  focuses (upper, lower, push, …). The builder places the chosen core lifts
//  on compatible days, pairs them with variation lifts, then fills each day's
//  accessory needs from the library.
//

import Foundation

// MARK: - Day Focus

enum DayFocus: String, Codable, CaseIterable {
    case fullBody, upper, lower, push, pull, legs, chest, back, shoulders, arms
    /// SBS sheet layout: a core lift plus variations, titled by the lift.
    case lift

    var title: String {
        switch self {
        case .fullBody: return "Full Body"
        case .upper: return "Upper"
        case .lower: return "Lower"
        case .push: return "Push"
        case .pull: return "Pull"
        case .legs: return "Legs"
        case .chest: return "Chest"
        case .back: return "Back"
        case .shoulders: return "Shoulders"
        case .arms: return "Arms"
        case .lift: return "Day"
        }
    }

    /// Core lifts that belong on this kind of day.
    var coreLifts: [CoreLift] {
        switch self {
        case .fullBody, .lift: return CoreLift.allCases
        case .upper, .push: return [.bench, .overheadPress]
        case .lower, .legs: return [.squat, .deadlift]
        case .pull, .back: return [.deadlift]
        case .chest: return [.bench]
        case .shoulders: return [.overheadPress]
        case .arms: return []
        }
    }

    /// Accessory work this day should cover, in order.
    var accessoryNeeds: [AccessoryNeed] {
        switch self {
        case .fullBody: return [.horizontalPull, .hamstrings, .sideDelts, .abs]
        case .upper: return [.verticalPull, .horizontalPull, .sideDelts, .biceps, .triceps]
        case .lower: return [.hamstrings, .quads, .calves, .abs]
        case .push: return [.chest, .sideDelts, .triceps]
        case .pull: return [.verticalPull, .horizontalPull, .rearDelts, .biceps]
        case .legs: return [.quads, .hamstrings, .calves, .abs]
        case .chest: return [.chest, .chest, .triceps]
        case .back: return [.verticalPull, .horizontalPull, .rearDelts]
        case .shoulders: return [.sideDelts, .rearDelts, .traps]
        case .arms: return [.biceps, .triceps, .biceps, .triceps, .forearms]
        case .lift: return [.horizontalPull, .verticalPull, .sideDelts, .triceps, .biceps, .abs]
        }
    }
}

// MARK: - Accessory Needs

/// A movement/muscle the split wants covered, with preferred exercises in
/// order. Repeated needs across the week cycle through the list so two Upper
/// days don't repeat the same pick.
enum AccessoryNeed: Hashable {
    case horizontalPull, verticalPull, chest, sideDelts, rearDelts, biceps, triceps
    case quads, hamstrings, glutes, calves, abs, traps, forearms

    var picks: [String] {
        switch self {
        case .horizontalPull: return ["seated-cable-row", "chest-supported-row", "dumbbell-row", "machine-row", "barbell-row"]
        case .verticalPull: return ["lat-pulldown", "pull-up", "neutral-grip-pulldown", "chin-up"]
        case .chest: return ["incline-dumbbell-press", "cable-fly", "dumbbell-bench-press", "pec-deck", "machine-chest-press"]
        case .sideDelts: return ["dumbbell-lateral-raise", "cable-lateral-raise", "machine-lateral-raise"]
        case .rearDelts: return ["face-pull", "rear-delt-fly", "reverse-pec-deck"]
        case .biceps: return ["ez-bar-curl", "incline-dumbbell-curl", "hammer-curl", "cable-curl", "preacher-curl"]
        case .triceps: return ["tricep-pushdown", "overhead-cable-extension", "skull-crusher", "overhead-dumbbell-extension"]
        case .quads: return ["leg-press", "hack-squat", "leg-extension", "bulgarian-split-squat"]
        case .hamstrings: return ["lying-leg-curl", "romanian-deadlift", "seated-leg-curl", "dumbbell-rdl"]
        case .glutes: return ["hip-thrust", "cable-kickback", "machine-hip-thrust"]
        case .calves: return ["standing-calf-raise", "seated-calf-raise"]
        case .abs: return ["cable-crunch", "hanging-leg-raise", "ab-wheel"]
        case .traps: return ["barbell-shrug", "dumbbell-shrug"]
        case .forearms: return ["wrist-curl", "reverse-curl"]
        }
    }
}

// MARK: - Ready-made days

/// One day of a ready-made plan, with exact slots instead of generated ones.
struct PresetDay: Hashable {
    let title: String
    let slots: [PresetSlot]
}

struct PresetSlot: Hashable {
    let exerciseID: String
    var role: SlotRole = .accessory
    var sets: Int = 3   // accessories only; percent-based slots use the week table
}

// MARK: - Split Template

struct SplitTemplate: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let days: [DayFocus]
    /// Exact days for a ready-made plan; nil means generate from `days`.
    var preset: [PresetDay]? = nil

    var daysPerWeek: Int { days.count }

    /// "Upper A", "Upper B" … when a focus repeats; plain title otherwise.
    var dayTitles: [String] {
        if let preset { return preset.map(\.title) }
        let letters = ["A", "B", "C", "D", "E", "F"]
        var seen: [DayFocus: Int] = [:]
        return days.map { focus in
            let index = seen[focus, default: 0]
            seen[focus] = index + 1
            let repeats = days.filter { $0 == focus }.count > 1
            return repeats ? "\(focus.title) \(letters[min(index, letters.count - 1)])" : focus.title
        }
    }
}

enum SplitCatalog {

    static let all: [SplitTemplate] = [
        SplitTemplate(id: "classic-2", name: "Classic ×2", summary: "The SBS sheet layout: two core lifts plus variations per day.", days: [.lift, .lift]),
        SplitTemplate(id: "classic-3", name: "Classic ×3", summary: "The SBS sheet layout: a core lift and variations each day.", days: [.lift, .lift, .lift]),
        SplitTemplate(id: "classic-4", name: "Classic ×4", summary: "The SBS sheet layout: one core lift per day with two variations.", days: [.lift, .lift, .lift, .lift]),
        SplitTemplate(id: "classic-5", name: "Classic ×5", summary: "The SBS sheet layout plus a variations-only fifth day.", days: [.lift, .lift, .lift, .lift, .lift]),
        SplitTemplate(id: "classic-6", name: "Classic ×6", summary: "The SBS sheet layout spread over six shorter days.", days: [.lift, .lift, .lift, .lift, .lift, .lift]),
        SplitTemplate(id: "full-body-2", name: "Full Body ×2", summary: "Two dense sessions. Every core lift once a week.", days: [.fullBody, .fullBody]),
        SplitTemplate(id: "full-body-3", name: "Full Body ×3", summary: "Three full-body days. Core lifts plus a variation every session.", days: [.fullBody, .fullBody, .fullBody]),
        SplitTemplate(id: "ppl-3", name: "Push / Pull / Legs", summary: "One push, one pull, one leg day. Deadlift lives on pull day.", days: [.push, .pull, .legs]),
        SplitTemplate(id: "upper-lower-4", name: "Upper / Lower ×2", summary: "The classic four-day layout. Every lift gets its own day.", days: [.upper, .lower, .upper, .lower]),
        SplitTemplate(id: "ul-ppl-5", name: "Upper / Lower + PPL", summary: "An upper-lower pair followed by push, pull, legs. Five days with room for variations.", days: [.upper, .lower, .push, .pull, .legs]),
        SplitTemplate(id: "body-part-5", name: "Body Part Split", summary: "Chest, back, legs, shoulders, arms. One muscle group per day, core lifts on their home day.", days: [.chest, .back, .legs, .shoulders, .arms]),
        SplitTemplate(id: "ppl-6", name: "Push / Pull / Legs ×2", summary: "High frequency. Six days, every muscle twice.", days: [.push, .pull, .legs, .push, .pull, .legs]),
    ]

    /// Ready-made weeks, listed above the generated splits.
    static let presets: [SplitTemplate] = [
        SplitTemplate(
            id: "arms-chest-5", name: "Arms & Chest",
            summary: "All four lifts on last-set RIR, everything else two hard sets. Arms get their own day; legs get one short one.",
            days: [.chest, .back, .legs, .shoulders, .arms],
            preset: [
                PresetDay(title: "Chest", slots: [
                    PresetSlot(exerciseID: CoreLift.bench.exerciseID, role: .main),
                    PresetSlot(exerciseID: "incline-barbell-press", role: .auxiliary),
                    PresetSlot(exerciseID: "pec-deck", sets: 2),
                    PresetSlot(exerciseID: "tricep-pushdown", sets: 2),
                ]),
                PresetDay(title: "Back", slots: [
                    PresetSlot(exerciseID: CoreLift.deadlift.exerciseID, role: .main),
                    PresetSlot(exerciseID: "lat-pulldown", sets: 2),
                    PresetSlot(exerciseID: "seated-cable-row", sets: 2),
                    PresetSlot(exerciseID: "face-pull", sets: 2),
                    PresetSlot(exerciseID: "bayesian-cable-curl", sets: 2),
                ]),
                PresetDay(title: "Legs", slots: [
                    PresetSlot(exerciseID: CoreLift.squat.exerciseID, role: .main),
                    PresetSlot(exerciseID: "lying-leg-curl", sets: 2),
                    PresetSlot(exerciseID: "standing-calf-raise", sets: 2),
                ]),
                PresetDay(title: "Shoulders", slots: [
                    PresetSlot(exerciseID: CoreLift.overheadPress.exerciseID, role: .main),
                    PresetSlot(exerciseID: "cable-lateral-raise", sets: 2),
                    PresetSlot(exerciseID: "rear-delt-fly", sets: 2),
                    PresetSlot(exerciseID: "reverse-curl", sets: 2),
                ]),
                PresetDay(title: "Arms", slots: [
                    PresetSlot(exerciseID: "preacher-curl", sets: 2),
                    PresetSlot(exerciseID: "overhead-cable-extension", sets: 2),
                    PresetSlot(exerciseID: "incline-dumbbell-curl", sets: 2),
                    PresetSlot(exerciseID: "skull-crusher", sets: 2),
                    PresetSlot(exerciseID: "hammer-curl", sets: 2),
                ]),
            ]
        ),
    ]

    static func splits(daysPerWeek: Int) -> [SplitTemplate] {
        all.filter { $0.daysPerWeek == daysPerWeek }
    }

    static let frequencies: [Int] = Array(Set(all.map(\.daysPerWeek))).sorted()

    // MARK: - Day generation

    /// Build editable plan days: core lifts placed on compatible days,
    /// variation lifts as auxiliaries, accessories from each day's needs.
    static func planDays(split: SplitTemplate, coreLifts: [CoreLift]) -> [PlanDay] {
        if let preset = split.preset { return presetDays(preset, coreLifts: coreLifts) }
        let titles = split.dayTitles
        var mains: [[CoreLift]] = Array(repeating: [], count: split.days.count)

        // 1. Place core lifts: squat and deadlift first so they land on
        //    different days, then the presses.
        let order: [CoreLift] = [.squat, .deadlift, .bench, .overheadPress].filter(coreLifts.contains)
        for lift in order {
            let compatible = split.days.indices.filter { split.days[$0].coreLifts.contains(lift) }
            let candidates = compatible.isEmpty ? Array(split.days.indices) : compatible
            if let index = candidates.min(by: { mains[$0].count < mains[$1].count }) {
                mains[index].append(lift)
            }
        }

        // 2. Variation lifts: round-robin across the chosen lifts' families,
        //    preferring a parent that isn't already a main on that day.
        var pool: [(exerciseID: String, parent: CoreLift)] = []
        let families = order.map { lift in lift.variations.map { (exerciseID: $0.exerciseID, parent: lift) } }
        for i in 0..<(families.map(\.count).max() ?? 0) {
            for family in families where i < family.count { pool.append(family[i]) }
        }
        var usedVariations = Set<String>()
        func takeVariation(for index: Int, avoiding parents: [CoreLift]) -> (exerciseID: String, parent: CoreLift)? {
            let focus = split.days[index]
            let fitting = pool.filter { focus.coreLifts.contains($0.parent) && !usedVariations.contains($0.exerciseID) }
            let pick = fitting.first { !parents.contains($0.parent) } ?? fitting.first
            if let pick { usedVariations.insert(pick.exerciseID) }
            return pick
        }

        // 3. Accessories cycle through each need's preferred picks.
        var needCounters: [AccessoryNeed: Int] = [:]
        func takeAccessory(_ need: AccessoryNeed) -> String {
            let picks = need.picks
            let index = needCounters[need, default: 0]
            needCounters[need] = index + 1
            return picks[index % picks.count]
        }

        return split.days.indices.map { index in
            var slots: [ExerciseSlot?] = mains[index].map { slot(for: $0.exerciseID, role: .main) }

            let auxiliaryCount = mains[index].count >= 2 ? 1 : 2
            var dayParents = mains[index]
            for _ in 0..<auxiliaryCount {
                if let pick = takeVariation(for: index, avoiding: dayParents) {
                    slots.append(slot(for: pick.exerciseID, role: .auxiliary))
                    dayParents.append(pick.parent)
                }
            }

            // Accessories: fill to 4–6 exercises per day, cycling the needs list.
            var needs = split.days[index].accessoryNeeds
            if split.days[index] == .lift, !needs.isEmpty {
                // Rotate so consecutive classic days cover different accessory work.
                let shift = (index * 2) % needs.count
                needs = Array(needs[shift...] + needs[..<shift])
            }
            let wanted = max(4, min(6, slots.count + needs.count))
            var needIndex = 0
            while slots.count < wanted, !needs.isEmpty {
                slots.append(slot(for: takeAccessory(needs[needIndex % needs.count]), role: .accessory))
                needIndex += 1
            }

            var title = titles[index]
            if split.days[index] == .lift {
                title = mains[index].count == 1 ? "\(mains[index][0].title) Day" : "Day \(index + 1)"
            }
            return PlanDay(title: title, slots: slots.compactMap { $0 })
        }
    }

    /// A preset's days as editable plan days, dropping percent-based slots
    /// whose core lift wasn't chosen.
    private static func presetDays(_ preset: [PresetDay], coreLifts: [CoreLift]) -> [PlanDay] {
        preset.map { day in
            PlanDay(title: day.title, slots: day.slots.compactMap { item in
                if item.role != .accessory {
                    guard let parent = CoreLift.parent(of: item.exerciseID), coreLifts.contains(parent) else { return nil }
                }
                guard var built = slot(for: item.exerciseID, role: item.role) else { return nil }
                built.sets = item.sets
                return built
            })
        }
    }

    static func slot(for exerciseID: String, role: SlotRole) -> ExerciseSlot? {
        guard let def = ExerciseLibrary.find(exerciseID) else { return nil }
        return ExerciseSlot(exerciseID: def.id, exerciseName: def.name, role: role,
                            repLow: def.defaultRepLow, repHigh: def.defaultRepHigh, sets: 3)
    }
}
