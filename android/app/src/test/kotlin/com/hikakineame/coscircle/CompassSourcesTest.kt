package com.hikakineame.coscircle

import org.junit.Assert.*
import org.junit.Test

class CompassSourcesTest {
    private fun good(provider:String,error:Double?,bearing:Double=90.0,time:Long=0)=
        CompassSample(provider,time,CompassReading(bearing,error,"camera"),error,3,"")
    @Test fun badPrimaryDoesNotHideAnIndependentlyPreciseGeomagneticSource() {
        val sources=CompassSources()
        sources.update(CompassSample("rotation",0,null,60.0,3,"interference"),0)
        val result=sources.update(good("geomagnetic",12.0),0)
        assertEquals("geomagnetic",result.sample!!.provider)
        assertEquals(12.0,result.sample!!.error!!,0.001)
    }
    @Test fun unknownAccuracyCannotBypassAnExplicitBadEstimate() {
        val sources=CompassSources()
        sources.update(CompassSample("rotation",0,null,60.0,3,"interference"),0)
        assertNull(sources.update(good("geomagnetic",null),0).sample)
    }
    @Test fun unknownHighConfidenceWorksWhenNoSourceReportsBadAccuracy() {
        assertNotNull(CompassSources().update(good("geomagnetic",null),0).sample)
    }
    @Test fun sensorEventOrderDoesNotFlickerBackToTheBadPrimary() {
        val sources=CompassSources();sources.update(good("geomagnetic",10.0),0)
        assertEquals("geomagnetic",sources.update(CompassSample("rotation",1,null,60.0,3,"interference"),1).sample!!.provider)
    }
    @Test fun staleOrFutureCandidatesNeverRemainVisible() {
        val sources=CompassSources();sources.update(good("geomagnetic",10.0),0)
        assertNull(sources.select(2_000_000_001L).sample)
        assertNull(sources.update(good("geomagnetic",10.0,time=100),99).sample)
    }
    @Test fun contradictoryTrustedSourcesHideRatherThanJumpDirection() {
        val sources=CompassSources();sources.update(good("rotation",10.0,0.0),0)
        val result=sources.update(good("geomagnetic",10.0,180.0),0)
        assertNull(result.sample);assertEquals("conflicting_sources",result.issue)
    }
    @Test fun northWrapIsNotAConflict() {
        val sources=CompassSources();sources.update(good("rotation",10.0,359.0),0)
        assertNotNull(sources.update(good("geomagnetic",12.0,1.0),0).sample)
    }
    @Test fun stoppingOrLosingAccuracyRemovesTheLastArrow() {
        val sources=CompassSources();sources.update(good("geomagnetic",10.0),0)
        assertNull(sources.invalidate("geomagnetic",1).sample)
        sources.reset();assertNull(sources.select(2).sample)
    }
}
