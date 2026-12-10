package com.hikakineame.coscircle

/** Keep the provider's bounded error; never infer quality from a stable angle. */
internal fun fusedCompassSample(degrees: Double, error: Double, atNanos: Long): CompassSample {
    val valid = degrees.isFinite() && degrees >= 0 && degrees < 360 &&
        error.isFinite() && error >= 0 && error <= MAX_COMPASS_ERROR_DEGREES
    return CompassSample(
        "google_fused", atNanos,
        if (valid) CompassReading(degrees, error, "fused") else null,
        error, if (valid) 3 else 0, if (valid) "" else "interference",
    )
}
