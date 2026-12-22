package io.github.antonudovychenko.bugreport.core

import kotlin.test.Test
import kotlin.test.assertEquals

class BugReportTextsTest {
    @Test
    fun theFirstTranslatedLanguageWins() {
        assertEquals("Report a bug", BugReportTexts.forLanguages(emptyList()).title)
        assertEquals(BugReportTexts.English, BugReportTexts.forLanguages(listOf("fr-FR", "en-GB", "de-DE")))
        val german = BugReportTexts.forLanguages(listOf("fr-FR", "de-AT"))
        assertEquals(german, BugReportTexts.forLanguages(listOf("de")))
        assertEquals(true, german.title != BugReportTexts.English.title)
    }

    @Test
    fun everyResourceLanguageIsThere() {
        assertEquals(listOf("", "cs", "de", "pl", "uk"), BugReportTexts.languages)
    }

    @Test
    fun escapesAreResolved() {
        assertEquals(false, BugReportTexts.English.sendFailed.contains("\\'"))
    }
}
