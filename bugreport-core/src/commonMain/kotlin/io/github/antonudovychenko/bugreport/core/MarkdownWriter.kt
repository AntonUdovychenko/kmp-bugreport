package io.github.antonudovychenko.bugreport.core

/** A paragraph's list kind. */
@InternalBugReportApi
public enum class MarkdownList { None, Bulleted, Numbered }

/** A stretch of text with one set of styles. [link] is the URL when the stretch is a link. */
@InternalBugReportApi
public class MarkdownRun(
    public val text: String,
    public val bold: Boolean = false,
    public val italic: Boolean = false,
    public val strikethrough: Boolean = false,
    public val code: Boolean = false,
    public val link: String? = null,
) {
    internal fun sameStyle(other: MarkdownRun): Boolean =
        bold == other.bold && italic == other.italic && strikethrough == other.strikethrough &&
            code == other.code && link == other.link
}

/** One line of the description: its runs, without the list marker. */
@InternalBugReportApi
public class MarkdownParagraph(public val runs: List<MarkdownRun>, public val list: MarkdownList = MarkdownList.None)

/**
 * Writes a styled description as the Markdown a [io.github.antonudovychenko.bugreport.BugReport]
 * carries, with the same syntax the Compose editor produces: `**bold**`, `*italic*`,
 * `~~strikethrough~~`, `` `code` ``, `[text](url)`, `- ` and `1. ` lists.
 */
@InternalBugReportApi
public object MarkdownWriter {

    public fun markdown(paragraphs: List<MarkdownParagraph>): String {
        var number = 0
        return paragraphs.joinToString("\n") { paragraph ->
            number = if (paragraph.list == MarkdownList.Numbered) number + 1 else 0
            val marker = when (paragraph.list) {
                MarkdownList.None -> ""
                MarkdownList.Bulleted -> "- "
                MarkdownList.Numbered -> "$number. "
            }
            marker + merge(paragraph.runs).joinToString("") { it.toMarkdown() }
        }
    }

    /** The same text with the formatting removed; list items keep a `•` or their number. */
    public fun plainText(paragraphs: List<MarkdownParagraph>): String {
        var number = 0
        return paragraphs.joinToString("\n") { paragraph ->
            number = if (paragraph.list == MarkdownList.Numbered) number + 1 else 0
            val marker = when (paragraph.list) {
                MarkdownList.None -> ""
                MarkdownList.Bulleted -> "• "
                MarkdownList.Numbered -> "$number. "
            }
            marker + paragraph.runs.joinToString("") { it.text }
        }
    }

    private fun merge(runs: List<MarkdownRun>): List<MarkdownRun> {
        val merged = mutableListOf<MarkdownRun>()
        runs.filter { it.text.isNotEmpty() }.forEach { run ->
            val last = merged.lastOrNull()
            if (last != null && last.sameStyle(run)) {
                merged[merged.lastIndex] = MarkdownRun(last.text + run.text, run.bold, run.italic, run.strikethrough, run.code, run.link)
            } else {
                merged += run
            }
        }
        return merged
    }

    private fun MarkdownRun.toMarkdown(): String {
        // Emphasis must hug the text: "** bold**" is not bold. Spaces move outside the markers.
        val leading = text.takeWhile(Char::isWhitespace)
        val trailing = text.drop(leading.length).takeLastWhile(Char::isWhitespace)
        val core = text.substring(leading.length, text.length - trailing.length)
        if (core.isEmpty()) return text

        var inner = if (code) "`$core`" else core
        if (!code) {
            val markers = buildString {
                if (bold) append("**")
                if (italic) append("*")
                if (strikethrough) append("~~")
            }
            inner = markers + inner + markers.reversed()
        }
        if (link != null) inner = "[$inner]($link)"
        return leading + inner + trailing
    }
}
