package io.github.antonudovychenko.bugreport

/** How [BugReportHost] presents the report form; see [BugReportConfig.displayMode]. */
public enum class BugReportDisplayMode {
    /** A centred, rounded popup over the dimmed app. A tap beside it does not close it. */
    Dialog,

    /** A screen that covers the whole window, under the system bars, like the image editor. */
    FullScreen,
}
