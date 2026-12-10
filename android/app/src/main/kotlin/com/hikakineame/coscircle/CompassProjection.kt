package com.hikakineame.coscircle

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

internal const val MAX_COMPASS_ERROR_DEGREES = 45.0

internal data class CompassReading(val degrees: Double, val accuracy: Double?, val reference: String)

/** Converts a calibrated magnetic rotation matrix to a horizontal screen/camera bearing. */
internal class CompassProjection {
    private var cameraReference = false

    fun reset() { cameraReference = false }

    fun read(matrix: FloatArray, status: Int, accuracyDegrees: Double?): CompassReading? {
        // Android HIGH may be available even when the optional numerical error is not.
        // Preserve the unknown value instead of inventing a zero-degree error.
        if (status !in 2..3 || (accuracyDegrees == null && status != 3)) return null
        if (accuracyDegrees != null && (!accuracyDegrees.isFinite() || accuracyDegrees < 0 || accuracyDegrees > MAX_COMPASS_ERROR_DEGREES)) return null
        if (!validRotation(matrix)) return null

        val topEast = matrix[1].toDouble()
        val topNorth = matrix[4].toDouble()
        val cameraEast = -matrix[2].toDouble()
        val cameraNorth = -matrix[5].toDouble()
        val cameraHorizontal = hypot(cameraEast,cameraNorth)
        // The rear-camera axis stays meaningful in an upright portrait OR landscape
        // grip. Screen-up alone becomes vertical or points sideways in those poses.
        cameraReference = if (cameraReference) cameraHorizontal > 0.55 else cameraHorizontal > 0.75
        val east = if (cameraReference) cameraEast else topEast
        val north = if (cameraReference) cameraNorth else topNorth
        if (hypot(east, north) < 0.35) return null
        return CompassReading(
            (Math.toDegrees(atan2(east, north)) + 360) % 360,
            accuracyDegrees,
            if (cameraReference) "camera" else "screen",
        )
    }

    private fun validRotation(m: FloatArray): Boolean {
        if (m.size != 9 || m.any { !it.isFinite() }) return false
        for (column in 0..2) {
            val norm = (0..2).sumOf { row -> m[row * 3 + column].toDouble().let { it * it } }
            if (abs(norm - 1) > 0.05) return false
        }
        for (a in 0..2) for (b in (a + 1)..2) {
            val dot = (0..2).sumOf { row -> m[row * 3 + a].toDouble() * m[row * 3 + b] }
            if (abs(dot) > 0.05) return false
        }
        val determinant = m[0] * (m[4] * m[8] - m[5] * m[7]) -
            m[1] * (m[3] * m[8] - m[5] * m[6]) + m[2] * (m[3] * m[7] - m[4] * m[6])
        return abs(determinant - 1) <= 0.05
    }
}
