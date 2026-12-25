package com.personalmusic.android_media

/**
 * Pure policy for MediaSession controller connections.
 *
 * Allowed: the app's own controller and platform-trusted controllers (system
 * notification/lock-screen/media-button integration). Other third-party apps
 * are rejected even though the service is exported for system discovery.
 */
internal object ControllerAccess {
    fun isAllowed(controllerPackage: String?, isTrusted: Boolean, appPackage: String): Boolean =
        isTrusted || (controllerPackage != null && controllerPackage == appPackage)
}
