package com.noop.lift

import com.noop.ui.UnitFormatter
import com.noop.ui.UnitSystem
import java.util.Locale

/**
 * Number and unit formatting for the Lift Log. Twin of Swift `LiftFormat`. Weight is always stored in
 * kilograms; only display and typed input are converted, through one constant in both directions, so a
 * typed 225 lb reads back as 225 lb.
 */
object LiftFormat {
    /** A typed weight in the user's unit, as the kilograms that get stored. */
    fun kilograms(value: Double, system: UnitSystem): Double =
        if (system == UnitSystem.IMPERIAL) value / UnitFormatter.POUNDS_PER_KILOGRAM else value

    /** Stored kilograms in the user's unit. */
    fun display(kg: Double, system: UnitSystem): Double =
        if (system == UnitSystem.IMPERIAL) kg * UnitFormatter.POUNDS_PER_KILOGRAM else kg

    /** Up to two decimals and no trailing noise: 8.0 is "8", 12.25 is "12.25". */
    fun trim(value: Double): String {
        val rounded = Math.round(value * 100) / 100.0
        if (rounded == Math.rint(rounded) && Math.abs(rounded) < 1e9) return rounded.toLong().toString()
        return String.format(Locale.US, "%.2f", rounded).trimEnd('0').trimEnd('.')
    }

    /** A typed number, with a point or a comma. Null for anything else. */
    fun number(text: String): Double? = text.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() }

    /** A rest as the sheet writes it: "05:00". */
    fun rest(seconds: Int): String = String.format(Locale.US, "%02d:%02d", seconds / 60, seconds % 60)

    /** A running clock: "00:04", and "1:02:09" past the hour. */
    fun clock(seconds: Int): String {
        val s = maxOf(0, seconds)
        return if (s < 3600) rest(s) else String.format(Locale.US, "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    /** A typed rest in seconds: "1:30", "130" (1:30, the keypad's way) or "45". Null for anything else. */
    fun restSeconds(text: String): Int? {
        val digits = text.filter { it != ':' }.trim()
        if (digits.isEmpty() || digits.length > 4 || digits.any { !it.isDigit() }) return null
        val number = digits.toInt()
        return minOf(number / 100 * 60 + number % 100, 3600)
    }
}
