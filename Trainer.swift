import SwiftUI

// MARK: - The moving figure

/// A side-on pose. x and y run from 0 to 1, the floor is at 0.93.
/// Elbows and knees are worked out, so arms and legs always keep their length.
struct Pose {
    var neck: CGPoint
    var hip: CGPoint
    var hand: CGPoint
    var foot: CGPoint
    var hand2: CGPoint? = nil
    var foot2: CGPoint? = nil

    static func mix(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
        func m(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t) }
        return Pose(neck: m(a.neck, b.neck), hip: m(a.hip, b.hip), hand: m(a.hand, b.hand), foot: m(a.foot, b.foot),
                    hand2: m(a.hand2 ?? a.hand, b.hand2 ?? b.hand), foot2: m(a.foot2 ?? a.foot, b.foot2 ?? b.foot))
    }
}

private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

struct Exercise: Identifiable {
    var id: String
    var name: String
    var cue: String
    var reps: Int
    var most: Int
    var weight = 0          // starting dumbbell weight in lb, 0 means none
    var seconds = false     // hold for seconds instead of counting reps
    var tempo = 2.6         // seconds for one full movement
    var from: Pose
    var to: Pose

    static let all: [Exercise] = [
        Exercise(id: "pushup", name: "Push-ups", cue: "Straight line from head to heels. Knees down is fine.", reps: 10, most: 17,
                 from: Pose(neck: p(0.73, 0.70), hip: p(0.505, 0.785), hand: p(0.74, 0.92), foot: p(0.187, 0.9)),
                 to: Pose(neck: p(0.755, 0.84), hip: p(0.52, 0.865), hand: p(0.74, 0.92), foot: p(0.187, 0.9))),
        Exercise(id: "squat", name: "Goblet squat", cue: "Hold one dumbbell at your chest. Sit back, heels down.", reps: 10, most: 16, weight: 8, tempo: 3,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.59, 0.42), foot: p(0.5, 0.92)),
                 to: Pose(neck: p(0.5, 0.53), hip: p(0.38, 0.75), hand: p(0.6, 0.61), foot: p(0.5, 0.92))),
        Exercise(id: "curl", name: "Arm curls", cue: "Elbows stay by your sides. Lower slowly.", reps: 10, most: 16, weight: 5,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.52, 0.555), foot: p(0.5, 0.92)),
                 to: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.61, 0.385), foot: p(0.5, 0.92))),
        Exercise(id: "press", name: "Shoulder press", cue: "Push straight up. Don't lean back.", reps: 8, most: 14, weight: 5,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.58, 0.29), foot: p(0.5, 0.92)),
                 to: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.515, 0.115), foot: p(0.5, 0.92))),
        Exercise(id: "row", name: "Bent-over row", cue: "Flat back. Pull your elbows to the ceiling.", reps: 10, most: 16, weight: 8,
                 from: Pose(neck: p(0.62, 0.47), hip: p(0.42, 0.6), hand: p(0.63, 0.69), foot: p(0.46, 0.92)),
                 to: Pose(neck: p(0.62, 0.47), hip: p(0.42, 0.6), hand: p(0.55, 0.57), foot: p(0.46, 0.92))),
        Exercise(id: "hinge", name: "Dumbbell hinge", cue: "Push your hips back. Keep your back flat.", reps: 10, most: 15, weight: 8, tempo: 3,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.54, 0.55), foot: p(0.5, 0.92)),
                 to: Pose(neck: p(0.62, 0.47), hip: p(0.41, 0.6), hand: p(0.57, 0.68), foot: p(0.5, 0.92))),
        Exercise(id: "split", name: "Split squat", cue: "Straight down, then up. Swap legs halfway.", reps: 8, most: 14, tempo: 3,
                 from: Pose(neck: p(0.5, 0.37), hip: p(0.5, 0.62), hand: p(0.5, 0.58), foot: p(0.62, 0.92), foot2: p(0.38, 0.92)),
                 to: Pose(neck: p(0.5, 0.51), hip: p(0.5, 0.76), hand: p(0.5, 0.72), foot: p(0.63, 0.92), foot2: p(0.36, 0.92))),
        Exercise(id: "bridge", name: "Glute bridge", cue: "Push through your heels. Pause at the top.", reps: 12, most: 18,
                 from: Pose(neck: p(0.29, 0.88), hip: p(0.54, 0.88), hand: p(0.5, 0.92), foot: p(0.73, 0.92)),
                 to: Pose(neck: p(0.3, 0.88), hip: p(0.53, 0.755), hand: p(0.5, 0.92), foot: p(0.73, 0.92))),
        Exercise(id: "plank", name: "Plank", cue: "Elbows under shoulders. Keep breathing.", reps: 20, most: 45, seconds: true, tempo: 4,
                 from: Pose(neck: p(0.7, 0.795), hip: p(0.46, 0.825), hand: p(0.81, 0.915), foot: p(0.14, 0.9)),
                 to: Pose(neck: p(0.7, 0.785), hip: p(0.46, 0.812), hand: p(0.81, 0.915), foot: p(0.14, 0.9))),
        Exercise(id: "march", name: "High knees, slow", cue: "Stand tall. Lift one knee, then the other.", reps: 20, most: 30, tempo: 1.8,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.6, 0.46), foot: p(0.5, 0.92), hand2: p(0.42, 0.53), foot2: p(0.6, 0.74)),
                 to: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.42, 0.53), foot: p(0.6, 0.74), hand2: p(0.6, 0.46), foot2: p(0.5, 0.92))),
        Exercise(id: "toes", name: "Toe reach", cue: "Soft knees. Reach down and let your head hang.", reps: 30, most: 40, seconds: true, tempo: 6,
                 from: Pose(neck: p(0.6, 0.5), hip: p(0.45, 0.6), hand: p(0.62, 0.7), foot: p(0.5, 0.92)),
                 to: Pose(neck: p(0.63, 0.69), hip: p(0.45, 0.6), hand: p(0.6, 0.88), foot: p(0.5, 0.92))),
        Exercise(id: "reach", name: "Overhead reach", cue: "Breathe in, reach up. Breathe out, relax.", reps: 30, most: 40, seconds: true, tempo: 5,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.54, 0.55), foot: p(0.5, 0.92)),
                 to: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.52, 0.115), foot: p(0.5, 0.92))),
    ]
    static func get(_ id: String) -> Exercise { all.first { $0.id == id } ?? all[0] }
}

struct Figure: View {
    var exercise: Exercise
    var color: Color = .white
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(paused: still)) { clock in
            Canvas { g, size in
                let turn = clock.date.timeIntervalSinceReferenceDate / exercise.tempo
                let t = still ? 1 : (1 - cos(turn * 2 * .pi)) / 2
                draw(&g, size, Pose.mix(exercise.from, exercise.to, t))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Moving figure showing \(exercise.name)")
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ pose: Pose) {
        let s = min(size.width, size.height)
        func at(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * s + (size.width - s) / 2, y: q.y * s) }
        /// Finds the elbow or knee between two points
        func joint(_ a: CGPoint, _ b: CGPoint, _ part: Double, _ side: Double) -> CGPoint {
            let dx = b.x - a.x, dy = b.y - a.y
            let d = max(0.001, (dx * dx + dy * dy).squareRoot())
            let half = min(d / 2, part)
            let h = max(0, part * part - half * half).squareRoot() * side
            return CGPoint(x: (a.x + b.x) / 2 - dy / d * h, y: (a.y + b.y) / 2 + dx / d * h)
        }
        func line(_ pts: [CGPoint], _ width: Double, _ c: Color) {
            var path = Path()
            path.addLines(pts.map(at))
            g.stroke(path, with: .color(c), style: StrokeStyle(lineWidth: width * s, lineCap: .round, lineJoin: .round))
        }
        func dumbbell(_ hand: CGPoint) {
            let c = at(hand), r = s * 0.034
            g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
            g.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.4, y: c.y - r * 0.4, width: r * 0.8, height: r * 0.8)), with: .color(.black.opacity(0.55)))
        }

        var floor = Path()
        floor.move(to: at(CGPoint(x: 0.06, y: 0.955)))
        floor.addLine(to: at(CGPoint(x: 0.94, y: 0.955)))
        g.stroke(floor, with: .color(color.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

        let far = color.opacity(0.42)
        let foot2 = pose.foot2 ?? pose.foot, hand2 = pose.hand2 ?? pose.hand
        line([pose.neck, joint(pose.neck, hand2, 0.1125, 1), hand2], 0.036, far)
        line([pose.hip, joint(pose.hip, foot2, 0.17, -1), foot2], 0.046, far)
        line([pose.hip, joint(pose.hip, pose.foot, 0.17, -1), pose.foot], 0.05, color)
        line([pose.neck, pose.hip], 0.066, color)
        // Head sits in line with the back
        let dx = pose.neck.x - pose.hip.x, dy = pose.neck.y - pose.hip.y
        let d = max(0.001, (dx * dx + dy * dy).squareRoot())
        let head = at(CGPoint(x: pose.neck.x + dx / d * 0.095, y: pose.neck.y + dy / d * 0.095)), r = s * 0.052
        g.fill(Path(ellipseIn: CGRect(x: head.x - r, y: head.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
        // A dark edge keeps the near arm readable in front of the body
        let arm = [pose.neck, joint(pose.neck, pose.hand, 0.1125, 1), pose.hand]
        line(arm, 0.056, .black.opacity(0.45))
        line(arm, 0.038, color)
        if exercise.weight > 0 { dumbbell(pose.hand) }
    }
}

// MARK: - Choosing the workout

struct Step: Identifiable {
    var id: String { exercise.id }
    var exercise: Exercise
    var sets: Int
    var reps: Int
    var weight: Int
    var amount: String { exercise.seconds ? "\(reps) sec" : "\(reps)" }
}

struct Session {
    var title: String
    var steps: [Step]
    var summary: String {
        steps.count == 1 ? "\(steps[0].amount) \(steps[0].exercise.name.lowercased())" : steps.prefix(3).map(\.exercise.name).joined(separator: ", ")
    }
}

enum Trainer {
    /// Sunday first. With the usual rest days, the same main muscles never work hard two days in a row.
    private static let week: [(String, [String])] = [
        ("Core and legs", ["split", "plank", "bridge", "march", "squat"]),
        ("Push day", ["pushup", "press", "plank", "march", "curl"]),
        ("Leg day", ["squat", "hinge", "split", "bridge", "march"]),
        ("Core", ["plank", "bridge", "march", "pushup", "curl"]),
        ("Pull day", ["row", "curl", "plank", "march", "reach"]),
        ("Core and legs", ["split", "squat", "plank", "march", "bridge"]),
        ("Push and pull", ["pushup", "row", "press", "curl", "plank"]),
    ]

    static func session(_ d: SavedData, day: Int) -> Session {
        let weekday = Day.weekday(day)
        if d.restDays.contains(weekday) {
            let ids = d.energy < 40 ? ["reach"] : ["reach", "toes", "march"]
            return Session(title: "Rest day stretch", steps: ids.map { step($0, sets: 1, d) })
        }
        if d.energy < 28 {
            return Session(title: "Tiny workout", steps: [step("curl", sets: 1, d)])
        }
        // About two minutes a set with rest, never more than 15 sets.
        let sets = min(15, max(3, Plan.workout(d.energy) / 2))
        let (title, ids) = week[weekday - 1]
        let count = min(ids.count, max(2, Int((Double(sets) / 3).rounded(.up))))
        let steps = ids.prefix(count).enumerated().map { i, id in
            step(id, sets: sets / count + (i < sets % count ? 1 : 0), d)
        }
        return Session(title: title, steps: steps)
    }

    private static func step(_ id: String, sets: Int, _ d: SavedData) -> Step {
        let e = Exercise.get(id)
        let level = d.levels[id] ?? 0
        let reps = min(e.most, max(e.seconds ? 10 : 5, e.reps + level * (e.seconds ? 5 : 1)))
        // More reps come first. A little more weight only after several easy workouts.
        let weight = e.weight == 0 ? 0 : min(d.maxWeight, e.weight + max(0, level - 4) / 2)
        return Step(exercise: e, sets: max(1, sets), reps: reps, weight: weight)
    }

    /// -1 hard, 0 good, +1 easy
    static func learn(_ d: inout SavedData, _ ids: [String], _ change: Int) {
        for id in ids { d.levels[id] = min(12, max(-5, (d.levels[id] ?? 0) + change)) }
    }
}
