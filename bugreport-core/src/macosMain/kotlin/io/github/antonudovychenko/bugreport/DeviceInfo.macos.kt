package io.github.antonudovychenko.bugreport

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.alloc
import kotlinx.cinterop.allocArray
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.cinterop.toKString
import kotlinx.cinterop.value
import kotlinx.cinterop.ByteVar
import kotlinx.cinterop.useContents
import platform.Foundation.NSProcessInfo
import platform.posix.size_tVar
import platform.darwin.sysctlbyname

/** A native (not JVM) Mac app, e.g. one using the SwiftUI UI: "macOS 26.1 (Mac16,1)". */
@OptIn(ExperimentalForeignApi::class)
internal actual fun currentDeviceInfo(): DeviceInfo {
    val version = NSProcessInfo.processInfo.operatingSystemVersion.useContents {
        listOf(majorVersion, minorVersion, patchVersion).let { (major, minor, patch) ->
            if (patch == 0L) "$major.$minor" else "$major.$minor.$patch"
        }
    }
    return DeviceInfo(
        platform = BugReportPlatform.Desktop,
        operatingSystem = "macOS",
        osVersion = version,
        model = hardwareModel(),
    )
}

@OptIn(ExperimentalForeignApi::class)
private fun hardwareModel(): String? = memScoped {
    val size = alloc<size_tVar>()
    if (sysctlbyname("hw.model", null, size.ptr, null, 0u) != 0 || size.value == 0uL) return@memScoped null
    val buffer = allocArray<ByteVar>(size.value.toInt())
    if (sysctlbyname("hw.model", buffer, size.ptr, null, 0u) != 0) return@memScoped null
    buffer.toKString().takeIf(String::isNotBlank)
}
