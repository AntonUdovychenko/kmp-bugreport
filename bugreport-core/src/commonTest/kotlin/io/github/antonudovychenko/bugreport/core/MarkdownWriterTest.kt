package io.github.antonudovychenko.bugreport.core

import kotlin.test.Test
import kotlin.test.assertEquals

class MarkdownWriterTest {
    @Test
    fun stylesWrapTheTextAndSpacesStayOutside() {
        val paragraph = MarkdownParagraph(
            listOf(
                MarkdownRun("The "),
                MarkdownRun("save ", bold = true),
                MarkdownRun("button", italic = true, strikethrough = true),
                MarkdownRun(" calls "),
                MarkdownRun("store()", code = true, bold = true),
                MarkdownRun(", see "),
                MarkdownRun("docs", link = "https://example.com"),
            ),
        )

        assertEquals(
            "The **save** *~~button~~* calls `store()`, see [docs](https://example.com)",
            MarkdownWriter.markdown(listOf(paragraph)),
        )
        assertEquals("The save button calls store(), see docs", MarkdownWriter.plainText(listOf(paragraph)))
    }

    @Test
    fun adjacentRunsWithTheSameStyleMerge() {
        val paragraph = MarkdownParagraph(listOf(MarkdownRun("bo", bold = true), MarkdownRun("ld", bold = true)))
        assertEquals("**bold**", MarkdownWriter.markdown(listOf(paragraph)))
    }

    @Test
    fun listsAreNumberedPerRun() {
        val paragraphs = listOf(
            MarkdownParagraph(listOf(MarkdownRun("Steps:"))),
            MarkdownParagraph(listOf(MarkdownRun("Open")), MarkdownList.Numbered),
            MarkdownParagraph(listOf(MarkdownRun("Save")), MarkdownList.Numbered),
            MarkdownParagraph(listOf(MarkdownRun("note")), MarkdownList.Bulleted),
            MarkdownParagraph(listOf(MarkdownRun("Again")), MarkdownList.Numbered),
            MarkdownParagraph(emptyList()),
        )

        assertEquals("Steps:\n1. Open\n2. Save\n- note\n1. Again\n", MarkdownWriter.markdown(paragraphs))
        assertEquals("Steps:\n1. Open\n2. Save\n• note\n1. Again\n", MarkdownWriter.plainText(paragraphs))
    }

    @Test
    fun linksGetASchemeWhenTheyHaveNone() {
        assertEquals("https://example.com", normalizeLinkUrl(" example.com "))
        assertEquals("mailto:a@b.c", normalizeLinkUrl("mailto:a@b.c"))
        assertEquals("ftp://x", normalizeLinkUrl("ftp://x"))
    }
}
