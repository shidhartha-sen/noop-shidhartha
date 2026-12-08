package com.noop.analytics

/**
 * The Effort detail's two zone rows, folded from a day's six Edwards zone buckets
 * ([StrainScorer.dayZoneMinutes]): "zones 1-3" is light-to-moderate time, "zones 4-5" hard time. Time below
 * zone 1 is in neither. Stored per day under the computed device ID as [LOW_KEY] / [HIGH_KEY].
 * Byte-identical to the Swift twin `HRZoneSplit`.
 */
object HRZoneSplit {
    const val LOW_KEY = "hr_zone_1_3_min"
    const val HIGH_KEY = "hr_zone_4_5_min"

    /** Minutes in zones 1-3 and 4-5, or null when the day has no zones or the list is not six buckets. */
    fun split(zones: List<Double>?): Pair<Double, Double>? {
        if (zones == null || zones.size != 6) return null
        return Pair(zones[1] + zones[2] + zones[3], zones[4] + zones[5])
    }
}
