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
    /// Passes through `mid` halfway, for arms that swing around instead of going straight
    static func mix(_ a: Pose, _ mid: Pose?, _ b: Pose, _ t: Double) -> Pose {
        guard let mid else { return mix(a, b, t) }
        return t < 0.5 ? mix(a, mid, t * 2) : mix(mid, b, t * 2 - 1)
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
    var mid: Pose? = nil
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
        Exercise(id: "crunch", name: "Crunches", cue: "Hands on your thighs. Curl your shoulders up, lower back stays down.", reps: 12, most: 20,
                 from: Pose(neck: p(0.29, 0.88), hip: p(0.54, 0.88), hand: p(0.48, 0.82), foot: p(0.73, 0.92)),
                 to: Pose(neck: p(0.322, 0.758), hip: p(0.54, 0.88), hand: p(0.535, 0.765), foot: p(0.73, 0.92))),
        Exercise(id: "jacks", name: "Jumping jacks", cue: "Land softly. Step side to side if you need it quiet.", reps: 20, most: 40, tempo: 1.2,
                 from: Pose(neck: p(0.5, 0.335), hip: p(0.5, 0.585), hand: p(0.56, 0.55), foot: p(0.51, 0.92), hand2: p(0.44, 0.55), foot2: p(0.49, 0.92)),
                 mid: Pose(neck: p(0.5, 0.32), hip: p(0.5, 0.57), hand: p(0.715, 0.34), foot: p(0.57, 0.895), hand2: p(0.285, 0.34), foot2: p(0.43, 0.895)),
                 to: Pose(neck: p(0.5, 0.36), hip: p(0.5, 0.61), hand: p(0.59, 0.155), foot: p(0.635, 0.92), hand2: p(0.41, 0.155), foot2: p(0.365, 0.92))),
    ]
    static func get(_ id: String) -> Exercise { all.first { $0.id == id } ?? all[0] }
}

struct Figure: View {
    var exercise: Exercise
    var color: Color = energyColor(100)
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(paused: still)) { clock in
            Canvas { g, size in
                let turn = clock.date.timeIntervalSinceReferenceDate / exercise.tempo
                let t = still ? 1 : (1 - cos(turn * 2 * .pi)) / 2
                draw(&g, size, Pose.mix(exercise.from, exercise.mid, exercise.to, t))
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
        /// A limb that gets thinner towards the end
        func limb(_ a: CGPoint, _ b: CGPoint, _ ra: Double, _ rb: Double, _ c: Color) {
            let p = at(a), q = at(b), r1 = ra * s, r2 = rb * s
            let dx = q.x - p.x, dy = q.y - p.y, d = max(0.001, (dx * dx + dy * dy).squareRoot())
            let nx = -dy / d, ny = dx / d
            var body = Path()
            body.move(to: CGPoint(x: p.x + nx * r1, y: p.y + ny * r1))
            body.addLine(to: CGPoint(x: q.x + nx * r2, y: q.y + ny * r2))
            body.addLine(to: CGPoint(x: q.x - nx * r2, y: q.y - ny * r2))
            body.addLine(to: CGPoint(x: p.x - nx * r1, y: p.y - ny * r1))
            body.closeSubpath()
            g.fill(body, with: .color(c))
            g.fill(Path(ellipseIn: CGRect(x: p.x - r1, y: p.y - r1, width: 2 * r1, height: 2 * r1)), with: .color(c))
            g.fill(Path(ellipseIn: CGRect(x: q.x - r2, y: q.y - r2, width: 2 * r2, height: 2 * r2)), with: .color(c))
        }
        func part(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }

        let faceDown = pose.hip.y > 0.7 && pose.foot.x < 0.3
        func leg(_ foot: CGPoint, _ shade: Double) {
            let knee = joint(pose.hip, foot, 0.17, -1)
            let ankle = part(foot, knee, 0.08)
            limb(pose.hip, knee, 0.043, 0.031, Ink.skin.mix(with: .black, by: shade))
            limb(knee, ankle, 0.031, 0.018, Ink.skin.mix(with: .black, by: shade))
            limb(pose.hip, part(pose.hip, knee, 0.62), 0.046, 0.041, Ink.shorts.mix(with: .black, by: shade))
            let toe = faceDown ? CGPoint(x: foot.x + 0.012, y: foot.y + 0.03) : CGPoint(x: foot.x + 0.05, y: foot.y + 0.012)
            limb(CGPoint(x: foot.x - 0.006, y: foot.y + 0.004), toe, 0.021, 0.016, Color.white.mix(with: .black, by: shade))
        }
        func arm(_ hand: CGPoint, _ shade: Double) {
            let elbow = joint(pose.neck, hand, 0.1125, 1)
            limb(elbow, hand, 0.02, 0.015, Ink.skin.mix(with: .black, by: shade))
            limb(pose.neck, elbow, 0.029, 0.02, Ink.skin.mix(with: .black, by: shade))
            limb(pose.neck, part(pose.neck, elbow, 0.5), 0.032, 0.028, color.mix(with: .black, by: shade + 0.14))
            if exercise.weight > 0 { dumbbell(hand, shade) }
        }
        func dumbbell(_ hand: CGPoint, _ shade: Double) {
            let c = at(hand)
            for (r, tone) in [(0.036, 0.72), (0.026, 0.55), (0.009, 0.1)] {
                g.fill(Path(ellipseIn: CGRect(x: c.x - r * s, y: c.y - r * s, width: 2 * r * s, height: 2 * r * s)), with: .color(Color.white.mix(with: .black, by: min(0.9, tone + shade * 0.4))))
            }
        }

        // Soft shadow on the floor under the body
        let left = min(pose.foot.x, pose.hand.y > 0.8 ? pose.hand.x : pose.hip.x, pose.hip.x) - 0.05
        let right = max(pose.foot.x, pose.hand.y > 0.8 ? pose.hand.x : pose.hip.x, pose.neck.x) + 0.07
        let a = at(CGPoint(x: left, y: 0.945)), b = at(CGPoint(x: right, y: 0.97))
        g.drawLayer { layer in
            layer.addFilter(.blur(radius: 5))
            layer.fill(Path(ellipseIn: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)), with: .color(.black.opacity(0.5)))
        }

        arm(pose.hand2 ?? pose.hand, 0.3)
        leg(pose.foot2 ?? pose.foot, 0.3)
        leg(pose.foot, 0)
        // Head and neck follow the back
        let dx = pose.neck.x - pose.hip.x, dy = pose.neck.y - pose.hip.y
        let d = max(0.001, (dx * dx + dy * dy).squareRoot())
        let up = CGPoint(x: dx / d, y: dy / d)
        let head = CGPoint(x: pose.neck.x + up.x * 0.1, y: pose.neck.y + up.y * 0.1)
        limb(pose.neck, head, 0.021, 0.021, Ink.skin.mix(with: .black, by: 0.12))
        limb(CGPoint(x: head.x - up.x * 0.008, y: head.y - up.y * 0.008), CGPoint(x: head.x + up.x * 0.014, y: head.y + up.y * 0.014), 0.041, 0.046, Ink.skin)
        // Hair sits on the back of the head
        let back = CGPoint(x: up.y, y: -up.x)
        limb(CGPoint(x: head.x + up.x * 0.03 + back.x * 0.012, y: head.y + up.y * 0.03 + back.y * 0.012),
             CGPoint(x: head.x + back.x * 0.026, y: head.y + back.y * 0.026), 0.036, 0.026, Ink.dark)
        limb(pose.neck, pose.hip, 0.05, 0.043, color)
        arm(pose.hand, 0)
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
        if UserDefaults.standard.bool(forKey: "demo"), let one = UserDefaults.standard.string(forKey: "exercise") {
            return Session(title: "Workout", steps: [step(one, sets: 3, d)])
        }
        let resting = d.restDays.contains(weekday)
        if d.energy >= Plan.fullDay {
            // Five moves, about two minutes a set with rest. The last dumbbell move changes from day to day.
            let ids = ["jacks", "pushup", "squat", "crunch", ["row", "curl", "press"][((day % 3) + 3) % 3]]
            return Session(title: "Home workout", steps: ids.map { step($0, sets: resting ? 2 : 3, d) })
        }
        if resting {
            let ids = d.energy < 40 ? ["reach"] : ["reach", "toes", "march"]
            return Session(title: "Rest day stretch", steps: ids.map { step($0, sets: d.energy < 40 ? 2 : 3, d) })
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
