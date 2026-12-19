package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The bottom bar's tab set, and the one rule about it that nothing enforced (#2218).
 *
 * Promoting Coach to a tab was a four-part change, and the part that nearly shipped wrong was leaving
 * it in the More sheet as well, so one destination would have appeared in two places at once. That is
 * not a thing a reader spots: the two lists sit four hundred lines apart and neither mentions the
 * other. It is exactly a thing a test spots.
 *
 * Pure data, so this runs in the plain-JVM suite. There is no Compose-capable harness in this repo, so
 * nothing here can assert what the bar RENDERS; what it can assert is the rule the rendering depends on.
 */
class BottomBarTabsTest {

    private val barTabs = barLeadingTabs + barTrailingTabs

    /** The bar and the More sheet must be disjoint, which is the invariant the drawer's own note claims. */
    @Test
    fun noBarTabIsAlsoListedInTheMoreSheet() {
        val inDrawer = drawerGroups.flatMap { it.items }.toSet()
        val both = barTabs.map { it.dest }.filter { it in inDrawer }
        assertTrue("a bar tab must not also appear in the More sheet, found $both", both.isEmpty())
    }

    /** Matching iOS 26: Today, Journal, Fitness, then More (which the bar appends itself), with Coach as the
     *  separate island on the right. Sleep is not a tab; it opens from Today. Trends is not a tab either: a
     *  sixth item overflowed the iPhone bar into the system's own More menu, so it moved into More. */
    @Test
    fun theBarCarriesTheSameNamedTabsAsIOS() {
        assertEquals(
            listOf(Destination.Today, Destination.Journal, Destination.Fitness, Destination.Coach),
            barTabs.map { it.dest },
        )
    }

    /** Trends leads the More page: the first row of the first group, Insights, as on iOS. */
    @Test
    fun trendsLeadsTheInsightsGroupInMore() {
        assertEquals("Insights", drawerGroups.first().header)
        assertEquals(Destination.Trends, drawerGroups.first().items.first())
        assertEquals(
            listOf(
                Destination.Trends, Destination.InsightsHub, Destination.Intelligence,
                Destination.Insights, Destination.Explore, Destination.Compare,
            ),
            drawerGroups.first().items,
        )
    }

    /** Every More row reads like a Settings hub row, so every listed destination carries a subtitle line. */
    @Test
    fun everyMoreRowHasASubtitle() {
        val missing = drawerGroups.flatMap { it.items }.filter { moreRowSubtitleRes(it) == null }
        assertTrue("More rows without a subtitle: $missing", missing.isEmpty())
    }

    /** Rest has one screen: every metric tap for it opens Sleep, never the old standalone Rest page. */
    @Test
    fun restOpensTheSleepScreen() {
        assertEquals(Destination.Sleep.route, metricDetailRoute(HERO_REST_METRIC_KEY))
        assertEquals("vital_detail/rhr", metricDetailRoute("rhr"))
        assertEquals("vital_detail/strain", metricDetailRoute("strain"))
    }

    /** Sleep is pushed from Today, so it lights Today in the bar (not More); every other destination keeps
     *  its own slot. */
    @Test
    fun sleepLightsTheTodaySlot() {
        assertEquals(Destination.Today, barSlotOwner(Destination.Sleep))
        assertEquals(Destination.Journal, barSlotOwner(Destination.Journal))
        assertEquals(Destination.Settings, barSlotOwner(Destination.Settings))
    }

    /** A destination cannot occupy two slots; the More slot's selected state derives from this list. */
    @Test
    fun theBarHasNoDuplicateDestinations() {
        assertEquals(barTabs.map { it.dest }.distinct().size, barTabs.size)
    }

    /** Every tab carries a label, so no slot can render an empty word or an empty a11y description. */
    @Test
    fun everyTabHasALabelResource() {
        assertTrue(barTabs.all { it.labelRes != 0 })
    }
}
