package com.hikakineame.coscircle

import org.junit.Assert.*
import org.junit.Test

class FusedCompassSampleTest {
    @Test fun preciseFusedSourceCanReplaceBadSensorEstimate() {
        val sources = CompassSources()
        sources.update(CompassSample("rotation_vector", 100, null, 90.0, 3, "interference"), 100)
        val selected = sources.update(fusedCompassSample(30.0, 12.0, 100), 100)
        assertEquals("google_fused", selected.sample?.provider)
        assertEquals(12.0, selected.sample?.error)
    }
    @Test fun badUnknownAndInvalidErrorsNeverBecomePrecise() {
        for (error in listOf(90.0, 180.0, -1.0, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertNull(fusedCompassSample(30.0, error, 100).reading)
        }
        for (heading in listOf(-1.0, 360.0, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertNull(fusedCompassSample(heading, 10.0, 100).reading)
        }
    }
    @Test fun staleFusedResultCannotOutliveItsSource() {
        val sources = CompassSources()
        sources.update(fusedCompassSample(30.0, 12.0, 100), 100)
        assertNull(sources.select(2_000_000_101).sample)
        sources.update(fusedCompassSample(30.0, 12.0, 200), 200)
        sources.reset()
        assertNull(sources.select(200).sample)
    }
}
