package io.github.antonudovychenko.bugreport.core

/**
 * Marks the shared logic that the library's two UIs — Compose in `bugreport` and SwiftUI in the
 * `BugReportUI` Swift package — are built on. It is public so both can reach it, not so apps call
 * it: it changes whenever a UI needs it to. Use `BugReportHost` (Compose) or `.bugReportHost`
 * (SwiftUI) instead.
 */
@RequiresOptIn(
    message = "Shared logic behind the library's UIs; it may change without notice. Use BugReportHost instead.",
    level = RequiresOptIn.Level.ERROR,
)
@Retention(AnnotationRetention.BINARY)
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY, AnnotationTarget.TYPEALIAS)
public annotation class InternalBugReportApi
