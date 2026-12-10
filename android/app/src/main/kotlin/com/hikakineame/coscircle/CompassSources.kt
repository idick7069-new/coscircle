package com.hikakineame.coscircle

import kotlin.math.abs
import kotlin.math.max

internal data class CompassSample(
    val provider: String,
    val atNanos: Long,
    val reading: CompassReading?,
    val error: Double?,
    val confidence: Int,
    val issue: String,
)
internal data class CompassSelection(val sample: CompassSample?, val issue: String, val error: Double? = null)

/** Fresh, independently qualified sources; an unknown estimate cannot bypass an explicit bad one. */
internal class CompassSources {
    private val samples = mutableMapOf<String, CompassSample>()
    fun reset() = samples.clear()
    fun quality(): List<Map<String,Any?>> = samples.values.map { s -> mapOf(
        "provider" to s.provider,"accuracy" to s.error?.takeIf{it.isFinite() && it>=0},
        "confidence" to s.confidence,"qualified" to (s.reading!=null),"issue" to s.issue) }

    fun update(sample: CompassSample, nowNanos: Long): CompassSelection {
        samples[sample.provider] = sample
        return select(nowNanos)
    }
    fun invalidate(provider: String, nowNanos: Long): CompassSelection {
        val previous = samples[provider]
        samples[provider] = if (previous == null) CompassSample(provider,nowNanos,null,null,0,"calibrating")
            else previous.copy(reading=null,confidence=0,issue="calibrating")
        return select(nowNanos)
    }
    fun select(nowNanos: Long): CompassSelection {
        samples.entries.removeAll { (_,s) -> nowNanos - s.atNanos !in 0..2_000_000_000L }
        val candidates=samples.values.filter { s ->
            s.reading != null && s.confidence in 2..3 &&
                (s.error?.let { it.isFinite() && it in 0.0..MAX_COMPASS_ERROR_DEGREES } ?: (s.confidence==3))
        }
        val bounded=candidates.filter { it.error!=null }
        val explicitBad=samples.values.firstOrNull { it.error?.let { e -> !e.isFinite() || e<0 || e>MAX_COMPASS_ERROR_DEGREES } == true }
        val qualified=if(bounded.isNotEmpty())bounded else if(explicitBad==null)candidates else emptyList()
        for(i in qualified.indices) for(j in i+1 until qualified.size) {
            val a=qualified[i];val b=qualified[j]
            val delta=abs((a.reading!!.degrees-b.reading!!.degrees+540)%360-180)
            if(delta>max(45.0,(a.error?:25.0)+(b.error?:25.0)))return CompassSelection(null,"conflicting_sources")
        }
        val best=qualified.minWithOrNull(compareBy<CompassSample> { it.error?:Double.POSITIVE_INFINITY }.thenByDescending { it.atNanos })
        if(best!=null)return CompassSelection(best,"")
        if(explicitBad!=null)return CompassSelection(null,"interference",explicitBad.error)
        return CompassSelection(null,samples.values.maxByOrNull { it.atNanos }?.issue?:"initializing")
    }
}
