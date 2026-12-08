import Foundation

/// The Effort detail's two zone rows, folded from a day's six Edwards zone buckets
/// (`StrainScorer.dayZoneMinutes`): "zones 1-3" is light-to-moderate time, "zones 4-5" hard time. Time
/// below zone 1 is in neither. Stored per day under the computed device ID as `lowKey` / `highKey`.
/// Byte-identical to the Kotlin twin `HRZoneSplit`.
public enum HRZoneSplit {
    public static let lowKey = "hr_zone_1_3_min"
    public static let highKey = "hr_zone_4_5_min"

    /// Minutes in zones 1-3 and 4-5, or nil when the day has no zones (the score refused it) or the array is
    /// not the six buckets `dayZoneMinutes` returns.
    public static func split(_ zones: [Double]?) -> (low: Double, high: Double)? {
        guard let z = zones, z.count == 6 else { return nil }
        return (low: z[1] + z[2] + z[3], high: z[4] + z[5])
    }
}
