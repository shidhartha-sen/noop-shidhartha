import Foundation
import WhoopStore

/// What the lifting screens show beside an exercise name: its picture, the equipment it uses, and the
/// muscle to start from. Twin of Kotlin `ExerciseLook`.
///
/// An exercise in the strength log is whatever the user typed, so it is matched to the bundled catalog by
/// name or by a common other name for it. A name that matches nothing simply has no picture.
public enum ExerciseLook {
    /// Catalog ids with a picture of their own. A name drawn with other equipment is never shown one of these.
    public static let pictured: Set<String> = [
        "barbell-bench-press-medium-grip", "barbell-deadlift", "barbell-squat", "bent-over-barbell-row",
        "dumbbell-bicep-curl", "leg-press", "plank", "pullups", "romanian-deadlift", "standing-military-press",
        "triceps-pushdown-rope-attachment", "wide-grip-lat-pulldown",
    ]

    /// Everyday names, letters and digits only, for catalog entries with longer ones.
    static let otherNames: [String: String] = [
        "benchpress": "barbell-bench-press-medium-grip", "barbellbenchpress": "barbell-bench-press-medium-grip",
        "flatbenchpress": "barbell-bench-press-medium-grip",
        "deadlift": "barbell-deadlift", "conventionaldeadlift": "barbell-deadlift",
        "squat": "barbell-squat", "backsquat": "barbell-squat", "barbellbacksquat": "barbell-squat",
        "barbellrow": "bent-over-barbell-row", "bentoverrow": "bent-over-barbell-row",
        "bicepcurl": "dumbbell-bicep-curl", "bicepscurl": "dumbbell-bicep-curl", "dumbbellcurl": "dumbbell-bicep-curl",
        "dumbbellbicepscurl": "dumbbell-bicep-curl",
        "pullup": "pullups",
        "rdl": "romanian-deadlift", "barbellromaniandeadlift": "romanian-deadlift",
        "overheadpress": "standing-military-press", "militarypress": "standing-military-press",
        "ohp": "standing-military-press", "barbellshoulderpress": "standing-military-press",
        "standingbarbellshoulderpress": "standing-military-press",
        "tricepspushdown": "triceps-pushdown-rope-attachment", "triceppushdown": "triceps-pushdown-rope-attachment",
        "ropepushdown": "triceps-pushdown-rope-attachment", "cabletricepspushdown": "triceps-pushdown-rope-attachment",
        "latpulldown": "wide-grip-lat-pulldown",
    ]

    /// The catalog entry a typed name means, ignoring case, spaces and punctuation. Nil for any other name.
    /// Twin of Kotlin `ExerciseLook.entry`.
    public static func entry(for name: String, in catalog: [ExerciseCatalog.Entry]) -> ExerciseCatalog.Entry? {
        let typed = ExerciseCatalog.compactForm(name)
        guard !typed.isEmpty else { return nil }
        if let id = otherNames[typed], let known = catalog.first(where: { $0.id == id }) { return known }
        return catalog.first { ExerciseCatalog.compactForm($0.name) == typed }
    }

    /// The muscle a catalog entry works, as the log counts it. Nil where the catalog's word covers several
    /// of the log's muscles ("shoulders"), which the user then picks. Twin of Kotlin `ExerciseLook.muscle`.
    public static func muscle(of entry: ExerciseCatalog.Entry) -> LiftMuscle? {
        switch entry.muscle {
        case "quadriceps": return .quads
        case "abdominals": return .abs
        case "middle back": return .upperBack
        case "lower back": return .lowerBack
        default: return LiftMuscle(rawValue: entry.muscle)
        }
    }
}
