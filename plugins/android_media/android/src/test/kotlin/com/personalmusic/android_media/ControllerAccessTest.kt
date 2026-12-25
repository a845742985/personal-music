package com.personalmusic.android_media

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ControllerAccessTest {
    private val app = "com.personalmusic.personal_music"

    @Test
    fun ownPackageIsAllowed() {
        assertTrue(ControllerAccess.isAllowed(app, isTrusted = false, appPackage = app))
    }

    @Test
    fun trustedSystemControllerIsAllowed() {
        assertTrue(
            ControllerAccess.isAllowed(
                "com.android.systemui",
                isTrusted = true,
                appPackage = app,
            ),
        )
    }

    @Test
    fun otherUntrustedPackageIsRejected() {
        assertFalse(
            ControllerAccess.isAllowed(
                "com.example.other",
                isTrusted = false,
                appPackage = app,
            ),
        )
    }

    @Test
    fun unknownPackageIsRejectedUnlessTrusted() {
        assertFalse(ControllerAccess.isAllowed(null, isTrusted = false, appPackage = app))
        assertTrue(ControllerAccess.isAllowed(null, isTrusted = true, appPackage = app))
    }
}
