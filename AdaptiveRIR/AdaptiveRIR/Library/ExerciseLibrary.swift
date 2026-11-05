//
//  ExerciseLibrary.swift
//  AdaptiveRIR
//
//  Muscle groups, equipment, movement patterns, and the seeded exercise
//  catalog the plan builder draws from.
//

import Foundation

// MARK: - Muscle Groups

enum MuscleGroup: String, Codable, CaseIterable, Identifiable, Hashable {
    case chest, back, traps
    case frontDelts = "front_delts", sideDelts = "side_delts", rearDelts = "rear_delts"
    case biceps, triceps, forearms
    case quads, hamstrings, glutes, calves, abs

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chest: return "Chest"
        case .back: return "Back"
        case .traps: return "Traps"
        case .frontDelts: return "Front Delts"
        case .sideDelts: return "Side Delts"
        case .rearDelts: return "Rear Delts"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Forearms"
        case .quads: return "Quads"
        case .hamstrings: return "Hamstrings"
        case .glutes: return "Glutes"
        case .calves: return "Calves"
        case .abs: return "Abs"
        }
    }

    var shortName: String {
        switch self {
        case .frontDelts: return "F. Delts"
        case .sideDelts: return "S. Delts"
        case .rearDelts: return "R. Delts"
        case .hamstrings: return "Hams"
        default: return displayName
        }
    }
}

// MARK: - Equipment / Pattern / Mechanic

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell, dumbbell, cable, machine, bodyweight, smith, ezBar = "ez_bar", kettlebell, trapBar = "trap_bar", safetyBar = "safety_bar"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .barbell: return "Barbell"
        case .dumbbell: return "Dumbbell"
        case .cable: return "Cable"
        case .machine: return "Machine"
        case .bodyweight: return "Bodyweight"
        case .smith: return "Smith Machine"
        case .ezBar: return "EZ Bar"
        case .kettlebell: return "Kettlebell"
        case .trapBar: return "Trap Bar"
        case .safetyBar: return "Safety Bar"
        }
    }
}

enum MovementPattern: String, Codable, CaseIterable {
    case horizontalPush = "horizontal_push"
    case inclinePush = "incline_push"
    case verticalPush = "vertical_push"
    case horizontalPull = "horizontal_pull"
    case verticalPull = "vertical_pull"
    case squat, hinge, lunge, isolation, core, carry
}

enum Mechanic: String, Codable {
    case compound, isolation
}

// MARK: - Exercise Definition

struct ExerciseDefinition: Identifiable, Codable, Hashable {
    /// Stable slug for built-ins (e.g. "barbell-bench-press"); UUID string for custom exercises.
    var id: String
    var name: String
    var primaryMuscles: [MuscleGroup]
    var secondaryMuscles: [MuscleGroup]
    var equipment: Equipment
    var pattern: MovementPattern
    var mechanic: Mechanic
    /// Sensible default rep range for accessory work.
    var defaultRepLow: Int
    var defaultRepHigh: Int
    var isCustom: Bool = false
    var notes: String = ""

    /// How many "effective sets" one set of this exercise contributes to a muscle.
    func volumeContribution(to muscle: MuscleGroup) -> Double {
        if primaryMuscles.contains(muscle) { return 1.0 }
        if secondaryMuscles.contains(muscle) { return 0.5 }
        return 0
    }
}

// MARK: - Seeded Catalog

enum ExerciseLibrary {

    private static func ex(
        _ id: String, _ name: String,
        p: [MuscleGroup], s: [MuscleGroup] = [],
        eq: Equipment, pat: MovementPattern, mech: Mechanic = .compound,
        reps: ClosedRange<Int> = 8...12
    ) -> ExerciseDefinition {
        ExerciseDefinition(
            id: id, name: name, primaryMuscles: p, secondaryMuscles: s,
            equipment: eq, pattern: pat, mechanic: mech,
            defaultRepLow: reps.lowerBound, defaultRepHigh: reps.upperBound
        )
    }

    static let all: [ExerciseDefinition] = squatFamily + benchFamily + deadliftFamily + pressFamily
        + chest + back + shoulders + arms + legs + core

    // Core-lift families: competition lifts and the variations the engine
    // can run on percentages (see CoreLift.variations).

    static let squatFamily: [ExerciseDefinition] = [
        ex("back-squat", "Back Squat", p: [.quads, .glutes], s: [.hamstrings, .abs], eq: .barbell, pat: .squat, reps: 3...8),
        ex("front-squat", "Front Squat", p: [.quads], s: [.glutes, .abs], eq: .barbell, pat: .squat, reps: 3...8),
        ex("paused-squat", "Paused Squat", p: [.quads, .glutes], s: [.hamstrings, .abs], eq: .barbell, pat: .squat, reps: 3...6),
        ex("tempo-squat", "Tempo Squat", p: [.quads, .glutes], s: [.hamstrings, .abs], eq: .barbell, pat: .squat, reps: 3...6),
        ex("high-bar-squat", "High-Bar Squat", p: [.quads, .glutes], s: [.hamstrings, .abs], eq: .barbell, pat: .squat, reps: 5...10),
        ex("safety-bar-squat", "Safety Bar Squat", p: [.quads, .glutes], s: [.hamstrings, .back], eq: .safetyBar, pat: .squat, reps: 5...8),
        ex("pin-squat", "Pin Squat", p: [.quads, .glutes], s: [.hamstrings], eq: .barbell, pat: .squat, reps: 3...5),
        ex("box-squat", "Box Squat", p: [.quads, .glutes], s: [.hamstrings], eq: .barbell, pat: .squat, reps: 3...6),
    ]

    static let benchFamily: [ExerciseDefinition] = [
        ex("barbell-bench-press", "Barbell Bench Press", p: [.chest], s: [.frontDelts, .triceps], eq: .barbell, pat: .horizontalPush, reps: 5...10),
        ex("incline-barbell-press", "Incline Barbell Press", p: [.chest, .frontDelts], s: [.triceps], eq: .barbell, pat: .inclinePush, reps: 6...10),
        ex("close-grip-bench-press", "Close-Grip Bench Press", p: [.triceps, .chest], s: [.frontDelts], eq: .barbell, pat: .horizontalPush, reps: 6...10),
        ex("spoto-press", "Spoto Press", p: [.chest], s: [.frontDelts, .triceps], eq: .barbell, pat: .horizontalPush, reps: 4...8),
        ex("paused-bench-press", "Paused Bench Press", p: [.chest], s: [.frontDelts, .triceps], eq: .barbell, pat: .horizontalPush, reps: 3...6),
        ex("larsen-press", "Larsen Press", p: [.chest], s: [.frontDelts, .triceps], eq: .barbell, pat: .horizontalPush, reps: 5...8),
        ex("floor-press", "Floor Press", p: [.triceps, .chest], s: [.frontDelts], eq: .barbell, pat: .horizontalPush, reps: 5...8),
        ex("wide-grip-bench-press", "Wide-Grip Bench Press", p: [.chest], s: [.frontDelts, .triceps], eq: .barbell, pat: .horizontalPush, reps: 5...8),
    ]

    static let deadliftFamily: [ExerciseDefinition] = [
        ex("conventional-deadlift", "Conventional Deadlift", p: [.back, .glutes, .hamstrings], s: [.traps, .forearms], eq: .barbell, pat: .hinge, reps: 3...6),
        ex("sumo-deadlift", "Sumo Deadlift", p: [.glutes, .back], s: [.quads, .hamstrings, .traps], eq: .barbell, pat: .hinge, reps: 3...6),
        ex("deficit-deadlift", "Deficit Deadlift", p: [.back, .glutes, .hamstrings], s: [.quads, .traps], eq: .barbell, pat: .hinge, reps: 3...6),
        ex("paused-deadlift", "Paused Deadlift", p: [.back, .glutes, .hamstrings], s: [.traps], eq: .barbell, pat: .hinge, reps: 3...5),
        ex("block-pull", "Block Pull", p: [.back, .glutes], s: [.hamstrings, .traps], eq: .barbell, pat: .hinge, reps: 3...6),
        ex("snatch-grip-deadlift", "Snatch-Grip Deadlift", p: [.back, .hamstrings], s: [.traps, .glutes], eq: .barbell, pat: .hinge, reps: 4...6),
        ex("trap-bar-deadlift", "Trap Bar Deadlift", p: [.quads, .glutes, .back], s: [.hamstrings, .traps], eq: .trapBar, pat: .hinge, reps: 4...8),
    ]

    static let pressFamily: [ExerciseDefinition] = [
        ex("overhead-press", "Overhead Press", p: [.frontDelts], s: [.sideDelts, .triceps], eq: .barbell, pat: .verticalPush, reps: 5...10),
        ex("push-press", "Push Press", p: [.frontDelts], s: [.sideDelts, .triceps, .quads], eq: .barbell, pat: .verticalPush, reps: 3...6),
        ex("seated-barbell-press", "Seated Barbell Press", p: [.frontDelts], s: [.sideDelts, .triceps], eq: .barbell, pat: .verticalPush, reps: 5...8),
        ex("z-press", "Z Press", p: [.frontDelts], s: [.sideDelts, .triceps, .abs], eq: .barbell, pat: .verticalPush, reps: 5...8),
        ex("pin-press", "Pin Press", p: [.frontDelts], s: [.triceps], eq: .barbell, pat: .verticalPush, reps: 3...6),
    ]

    static let chest: [ExerciseDefinition] = [
        ex("dumbbell-bench-press", "Dumbbell Bench Press", p: [.chest], s: [.frontDelts, .triceps], eq: .dumbbell, pat: .horizontalPush, reps: 8...12),
        ex("incline-dumbbell-press", "Incline Dumbbell Press", p: [.chest, .frontDelts], s: [.triceps], eq: .dumbbell, pat: .inclinePush, reps: 8...12),
        ex("decline-dumbbell-press", "Decline Dumbbell Press", p: [.chest], s: [.triceps], eq: .dumbbell, pat: .horizontalPush, reps: 8...12),
        ex("machine-chest-press", "Machine Chest Press", p: [.chest], s: [.frontDelts, .triceps], eq: .machine, pat: .horizontalPush, reps: 8...15),
        ex("smith-incline-press", "Smith Incline Press", p: [.chest, .frontDelts], s: [.triceps], eq: .smith, pat: .inclinePush, reps: 8...12),
        ex("cable-fly", "Cable Fly", p: [.chest], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("low-to-high-cable-fly", "Low-to-High Cable Fly", p: [.chest], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("dumbbell-fly", "Dumbbell Fly", p: [.chest], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("pec-deck", "Pec Deck", p: [.chest], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("chest-dip", "Chest Dip", p: [.chest, .triceps], s: [.frontDelts], eq: .bodyweight, pat: .horizontalPush, reps: 8...12),
        ex("push-up", "Push-Up", p: [.chest], s: [.frontDelts, .triceps], eq: .bodyweight, pat: .horizontalPush, reps: 10...20),
        ex("deficit-push-up", "Deficit Push-Up", p: [.chest], s: [.frontDelts, .triceps], eq: .bodyweight, pat: .horizontalPush, reps: 10...20),
        ex("dumbbell-pullover", "Dumbbell Pullover", p: [.chest, .back], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...15),
    ]

    static let back: [ExerciseDefinition] = [
        ex("barbell-row", "Barbell Row", p: [.back], s: [.rearDelts, .biceps, .forearms], eq: .barbell, pat: .horizontalPull, reps: 6...10),
        ex("pendlay-row", "Pendlay Row", p: [.back], s: [.rearDelts, .biceps], eq: .barbell, pat: .horizontalPull, reps: 6...8),
        ex("dumbbell-row", "Dumbbell Row", p: [.back], s: [.rearDelts, .biceps, .forearms], eq: .dumbbell, pat: .horizontalPull, reps: 8...12),
        ex("kroc-row", "Kroc Row", p: [.back], s: [.biceps, .forearms, .traps], eq: .dumbbell, pat: .horizontalPull, reps: 12...20),
        ex("chest-supported-row", "Chest-Supported Row", p: [.back], s: [.rearDelts, .biceps], eq: .dumbbell, pat: .horizontalPull, reps: 8...12),
        ex("meadows-row", "Meadows Row", p: [.back], s: [.rearDelts, .biceps], eq: .barbell, pat: .horizontalPull, reps: 8...12),
        ex("t-bar-row", "T-Bar Row", p: [.back], s: [.rearDelts, .biceps], eq: .machine, pat: .horizontalPull, reps: 8...12),
        ex("seated-cable-row", "Seated Cable Row", p: [.back], s: [.rearDelts, .biceps], eq: .cable, pat: .horizontalPull, reps: 8...12),
        ex("machine-row", "Machine Row", p: [.back], s: [.rearDelts, .biceps], eq: .machine, pat: .horizontalPull, reps: 8...15),
        ex("pull-up", "Pull-Up", p: [.back], s: [.biceps, .forearms], eq: .bodyweight, pat: .verticalPull, reps: 6...12),
        ex("chin-up", "Chin-Up", p: [.back, .biceps], s: [.forearms], eq: .bodyweight, pat: .verticalPull, reps: 6...12),
        ex("lat-pulldown", "Lat Pulldown", p: [.back], s: [.biceps], eq: .cable, pat: .verticalPull, reps: 8...12),
        ex("neutral-grip-pulldown", "Neutral-Grip Pulldown", p: [.back], s: [.biceps], eq: .cable, pat: .verticalPull, reps: 8...12),
        ex("single-arm-pulldown", "Single-Arm Pulldown", p: [.back], s: [.biceps], eq: .cable, pat: .verticalPull, reps: 10...15),
        ex("straight-arm-pulldown", "Straight-Arm Pulldown", p: [.back], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("back-extension", "Back Extension", p: [.back, .glutes], s: [.hamstrings], eq: .bodyweight, pat: .hinge, mech: .isolation, reps: 10...15),
        ex("reverse-hyper", "Reverse Hyper", p: [.glutes, .back], s: [.hamstrings], eq: .machine, pat: .hinge, mech: .isolation, reps: 10...15),
        ex("barbell-shrug", "Barbell Shrug", p: [.traps], s: [.forearms], eq: .barbell, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("dumbbell-shrug", "Dumbbell Shrug", p: [.traps], s: [.forearms], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("farmers-carry", "Farmer's Carry", p: [.forearms, .traps], s: [.abs], eq: .dumbbell, pat: .carry, reps: 1...1),
    ]

    static let shoulders: [ExerciseDefinition] = [
        ex("seated-dumbbell-press", "Seated Dumbbell Press", p: [.frontDelts], s: [.sideDelts, .triceps], eq: .dumbbell, pat: .verticalPush, reps: 8...12),
        ex("arnold-press", "Arnold Press", p: [.frontDelts, .sideDelts], s: [.triceps], eq: .dumbbell, pat: .verticalPush, reps: 8...12),
        ex("machine-shoulder-press", "Machine Shoulder Press", p: [.frontDelts], s: [.sideDelts, .triceps], eq: .machine, pat: .verticalPush, reps: 8...15),
        ex("landmine-press", "Landmine Press", p: [.frontDelts, .chest], s: [.triceps], eq: .barbell, pat: .verticalPush, reps: 8...12),
        ex("dumbbell-lateral-raise", "Dumbbell Lateral Raise", p: [.sideDelts], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...20),
        ex("cable-lateral-raise", "Cable Lateral Raise", p: [.sideDelts], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...20),
        ex("machine-lateral-raise", "Machine Lateral Raise", p: [.sideDelts], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...20),
        ex("face-pull", "Face Pull", p: [.rearDelts], s: [.traps], eq: .cable, pat: .isolation, mech: .isolation, reps: 12...20),
        ex("rear-delt-fly", "Rear Delt Fly", p: [.rearDelts], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 12...20),
        ex("reverse-pec-deck", "Reverse Pec Deck", p: [.rearDelts], eq: .machine, pat: .isolation, mech: .isolation, reps: 12...20),
        ex("upright-row", "Upright Row", p: [.sideDelts, .traps], eq: .barbell, pat: .verticalPull, reps: 10...15),
        ex("front-raise", "Front Raise", p: [.frontDelts], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...15),
    ]

    static let arms: [ExerciseDefinition] = [
        ex("barbell-curl", "Barbell Curl", p: [.biceps], s: [.forearms], eq: .barbell, pat: .isolation, mech: .isolation, reps: 8...12),
        ex("ez-bar-curl", "EZ-Bar Curl", p: [.biceps], s: [.forearms], eq: .ezBar, pat: .isolation, mech: .isolation, reps: 8...12),
        ex("dumbbell-curl", "Dumbbell Curl", p: [.biceps], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 8...15),
        ex("incline-dumbbell-curl", "Incline Dumbbell Curl", p: [.biceps], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 8...15),
        ex("hammer-curl", "Hammer Curl", p: [.biceps, .forearms], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 8...15),
        ex("preacher-curl", "Preacher Curl", p: [.biceps], eq: .ezBar, pat: .isolation, mech: .isolation, reps: 8...12),
        ex("cable-curl", "Cable Curl", p: [.biceps], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("bayesian-cable-curl", "Bayesian Cable Curl", p: [.biceps], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("machine-curl", "Machine Curl", p: [.biceps], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("tricep-pushdown", "Tricep Pushdown", p: [.triceps], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("rope-pushdown", "Rope Pushdown", p: [.triceps], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("overhead-cable-extension", "Overhead Cable Extension", p: [.triceps], eq: .cable, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("skull-crusher", "Skull Crusher", p: [.triceps], eq: .ezBar, pat: .isolation, mech: .isolation, reps: 8...12),
        ex("overhead-dumbbell-extension", "Overhead Dumbbell Extension", p: [.triceps], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("jm-press", "JM Press", p: [.triceps], s: [.chest], eq: .barbell, pat: .horizontalPush, reps: 8...12),
        ex("tricep-dip", "Tricep Dip", p: [.triceps], s: [.chest, .frontDelts], eq: .bodyweight, pat: .horizontalPush, reps: 8...12),
        ex("wrist-curl", "Wrist Curl", p: [.forearms], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 15...20),
        ex("reverse-curl", "Reverse Curl", p: [.forearms, .biceps], eq: .ezBar, pat: .isolation, mech: .isolation, reps: 10...15),
    ]

    static let legs: [ExerciseDefinition] = [
        ex("smith-squat", "Smith Machine Squat", p: [.quads, .glutes], eq: .smith, pat: .squat, reps: 8...12),
        ex("hack-squat", "Hack Squat", p: [.quads], s: [.glutes], eq: .machine, pat: .squat, reps: 8...12),
        ex("pendulum-squat", "Pendulum Squat", p: [.quads], s: [.glutes], eq: .machine, pat: .squat, reps: 8...12),
        ex("leg-press", "Leg Press", p: [.quads, .glutes], s: [.hamstrings], eq: .machine, pat: .squat, reps: 8...15),
        ex("belt-squat", "Belt Squat", p: [.quads, .glutes], eq: .machine, pat: .squat, reps: 8...12),
        ex("bulgarian-split-squat", "Bulgarian Split Squat", p: [.quads, .glutes], s: [.hamstrings], eq: .dumbbell, pat: .lunge, reps: 8...12),
        ex("walking-lunge", "Walking Lunge", p: [.quads, .glutes], s: [.hamstrings], eq: .dumbbell, pat: .lunge, reps: 10...15),
        ex("reverse-lunge", "Reverse Lunge", p: [.quads, .glutes], s: [.hamstrings], eq: .dumbbell, pat: .lunge, reps: 8...12),
        ex("step-up", "Step-Up", p: [.quads, .glutes], eq: .dumbbell, pat: .lunge, reps: 8...12),
        ex("goblet-squat", "Goblet Squat", p: [.quads, .glutes], eq: .dumbbell, pat: .squat, reps: 10...15),
        ex("leg-extension", "Leg Extension", p: [.quads], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("sissy-squat", "Sissy Squat", p: [.quads], eq: .bodyweight, pat: .isolation, mech: .isolation, reps: 8...15),
        ex("romanian-deadlift", "Romanian Deadlift", p: [.hamstrings, .glutes], s: [.back, .forearms], eq: .barbell, pat: .hinge, reps: 6...10),
        ex("dumbbell-rdl", "Dumbbell RDL", p: [.hamstrings, .glutes], s: [.back], eq: .dumbbell, pat: .hinge, reps: 8...12),
        ex("stiff-leg-deadlift", "Stiff-Leg Deadlift", p: [.hamstrings], s: [.glutes, .back], eq: .barbell, pat: .hinge, reps: 6...10),
        ex("good-morning", "Good Morning", p: [.hamstrings, .glutes], s: [.back], eq: .barbell, pat: .hinge, reps: 8...12),
        ex("lying-leg-curl", "Lying Leg Curl", p: [.hamstrings], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("seated-leg-curl", "Seated Leg Curl", p: [.hamstrings], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("nordic-curl", "Nordic Curl", p: [.hamstrings], eq: .bodyweight, pat: .isolation, mech: .isolation, reps: 5...10),
        ex("glute-ham-raise", "Glute Ham Raise", p: [.hamstrings, .glutes], eq: .bodyweight, pat: .isolation, reps: 8...12),
        ex("cable-pull-through", "Cable Pull-Through", p: [.glutes, .hamstrings], eq: .cable, pat: .hinge, mech: .isolation, reps: 12...15),
        ex("kettlebell-swing", "Kettlebell Swing", p: [.glutes, .hamstrings], s: [.back], eq: .kettlebell, pat: .hinge, reps: 12...20),
        ex("hip-thrust", "Hip Thrust", p: [.glutes], s: [.hamstrings], eq: .barbell, pat: .hinge, reps: 8...12),
        ex("machine-hip-thrust", "Machine Hip Thrust", p: [.glutes], s: [.hamstrings], eq: .machine, pat: .hinge, reps: 8...15),
        ex("cable-kickback", "Cable Kickback", p: [.glutes], eq: .cable, pat: .isolation, mech: .isolation, reps: 12...20),
        ex("hip-abduction-machine", "Hip Abduction Machine", p: [.glutes], eq: .machine, pat: .isolation, mech: .isolation, reps: 12...20),
        ex("hip-adduction-machine", "Hip Adduction Machine", p: [.glutes], eq: .machine, pat: .isolation, mech: .isolation, reps: 12...20),
        ex("standing-calf-raise", "Standing Calf Raise", p: [.calves], eq: .machine, pat: .isolation, mech: .isolation, reps: 8...15),
        ex("seated-calf-raise", "Seated Calf Raise", p: [.calves], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...20),
        ex("leg-press-calf-raise", "Leg Press Calf Raise", p: [.calves], eq: .machine, pat: .isolation, mech: .isolation, reps: 10...15),
        ex("single-leg-calf-raise", "Single-Leg Calf Raise", p: [.calves], eq: .dumbbell, pat: .isolation, mech: .isolation, reps: 10...15),
    ]

    static let core: [ExerciseDefinition] = [
        ex("ab-wheel", "Ab Wheel Rollout", p: [.abs], eq: .bodyweight, pat: .core, mech: .isolation, reps: 8...15),
        ex("cable-crunch", "Cable Crunch", p: [.abs], eq: .cable, pat: .core, mech: .isolation, reps: 10...15),
        ex("hanging-leg-raise", "Hanging Leg Raise", p: [.abs], s: [.forearms], eq: .bodyweight, pat: .core, mech: .isolation, reps: 8...15),
        ex("hanging-knee-raise", "Hanging Knee Raise", p: [.abs], s: [.forearms], eq: .bodyweight, pat: .core, mech: .isolation, reps: 10...15),
        ex("machine-crunch", "Machine Crunch", p: [.abs], eq: .machine, pat: .core, mech: .isolation, reps: 10...15),
        ex("decline-sit-up", "Decline Sit-Up", p: [.abs], eq: .bodyweight, pat: .core, mech: .isolation, reps: 10...15),
        ex("plank", "Plank", p: [.abs], eq: .bodyweight, pat: .core, mech: .isolation, reps: 1...1),
        ex("side-plank", "Side Plank", p: [.abs], eq: .bodyweight, pat: .core, mech: .isolation, reps: 1...1),
        ex("pallof-press", "Pallof Press", p: [.abs], eq: .cable, pat: .core, mech: .isolation, reps: 10...15),
        ex("dead-bug", "Dead Bug", p: [.abs], eq: .bodyweight, pat: .core, mech: .isolation, reps: 8...12),
    ]

    // MARK: - Lookup

    private static let byID: [String: ExerciseDefinition] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func find(_ id: String) -> ExerciseDefinition? { byID[id] }

    /// Best-effort match from a legacy free-text exercise name to a library entry.
    static func findByName(_ name: String) -> ExerciseDefinition? {
        let normalized = name.lowercased().trimmingCharacters(in: .whitespaces)
        return all.first { $0.name.lowercased() == normalized }
    }
}
