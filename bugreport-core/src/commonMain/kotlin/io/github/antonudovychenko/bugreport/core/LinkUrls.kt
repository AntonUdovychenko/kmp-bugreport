package io.github.antonudovychenko.bugreport.core

/** Adds `https://` to a scheme-less URL so "example.com" becomes a working link. */
@InternalBugReportApi
public fun normalizeLinkUrl(url: String): String {
    val trimmed = url.trim()
    return if ("://" in trimmed || trimmed.startsWith("mailto:")) trimmed else "https://$trimmed"
}
