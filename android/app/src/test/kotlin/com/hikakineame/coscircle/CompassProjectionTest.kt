package com.hikakineame.coscircle

import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.*
import org.junit.Test

class CompassProjectionTest {
    private fun pose(bearing: Double, tilt: Double): FloatArray {
        val h = Math.toRadians(bearing); val t = Math.toRadians(tilt)
        // Device basis in world coordinates (east, north, up).
        return floatArrayOf(cos(h).toFloat(), (sin(h)*cos(t)).toFloat(), (-sin(h)*sin(t)).toFloat(),
            (-sin(h)).toFloat(), (cos(h)*cos(t)).toFloat(), (-cos(h)*sin(t)).toFloat(),
            0f, sin(t).toFloat(), cos(t).toFloat())
    }
    @Test fun stationaryNormalGripIncludesUprightPhone() {
        for (tilt in listOf(0.0, 35.0, 65.0, 80.0, 90.0)) {
            val reading = CompassProjection().read(pose(75.0,tilt),3,10.0)
            assertNotNull("Stationary normal grip at $tilt degrees must have a heading", reading)
            assertEquals(75.0,reading!!.degrees,0.01)
        }
    }
    @Test fun unavailableNumericalAccuracyUsesHighSensorConfidenceOnly() {
        val reading=CompassProjection().read(pose(0.0,0.0),3,null)
        assertNotNull("Unavailable angular precision must not discard a calibrated HIGH-confidence compass",reading)
        assertNull(reading!!.accuracy)
        assertNull(CompassProjection().read(pose(0.0,0.0),2,null))
        assertNull(CompassProjection().read(pose(0.0,0.0),1,null))
    }
    @Test fun unreliableOrBadReportedAccuracyStillHidesDirection() {
        for(status in listOf(-1,0,1,4)) assertNull(CompassProjection().read(pose(90.0,35.0),status,10.0))
        for(error in listOf(-1.0,46.0,Double.NaN,Double.POSITIVE_INFINITY)) assertNull(CompassProjection().read(pose(90.0,35.0),3,error))
    }
    @Test fun boundedApproximateDirectionPreservesItsRealError() {
        for (error in listOf(30.0, 45.0)) {
            assertEquals(error, CompassProjection().read(pose(90.0,35.0),3,error)!!.accuracy)
        }
    }
    @Test fun northAndWrapAroundAreValidWhileStanding() {
        for (bearing in listOf(0.0, 1.0, 90.0,180.0,270.0,359.0)) {
            val result=CompassProjection().read(pose(bearing,80.0),3,12.0)
            assertNotNull(result);assertEquals(bearing,result!!.degrees,0.01)
        }
    }
    @Test fun uprightGripUsesCameraBearingInEveryScreenRotation() {
        val m=pose(75.0,80.0)
        val screens=listOf(m,
            FloatArray(9){ i -> val row=i/3; when(i%3){0 -> m[row*3+1];1 -> -m[row*3];else -> m[row*3+2]} },
            FloatArray(9){ i -> if(i%3==2)m[i] else -m[i] },
            FloatArray(9){ i -> val row=i/3; when(i%3){0 -> -m[row*3+1];1 -> m[row*3];else -> m[row*3+2]} })
        for(screen in screens){
            val reading=CompassProjection().read(screen,3,10.0)
            assertNotNull(reading);assertEquals(75.0,reading!!.degrees,0.01)
        }
    }
    @Test fun hysteresisAvoidsReferenceSwitchingForSmallGripChanges() {
        val projector=CompassProjection()
        assertEquals("camera",projector.read(pose(80.0,80.0),3,10.0)!!.reference)
        assertEquals("camera",projector.read(pose(80.0,40.0),3,10.0)!!.reference)
        assertEquals("screen",projector.read(pose(80.0,20.0),3,10.0)!!.reference)
        assertEquals("screen",projector.read(pose(80.0,40.0),3,10.0)!!.reference)
        projector.reset()
        assertEquals("screen",projector.read(pose(80.0,0.0),3,10.0)!!.reference)
    }
    @Test fun malformedMatricesCannotProduceAHeading() {
        for(matrix in listOf(FloatArray(9),FloatArray(9){Float.NaN},FloatArray(8))) {
            assertNull(CompassProjection().read(matrix,3,10.0))
        }
    }
}
