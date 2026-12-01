package com.genesis.core.bible

import android.content.Context
import androidx.sqlite.SQLiteConnection
import androidx.sqlite.SQLiteStatement
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import androidx.sqlite.driver.bundled.SQLITE_OPEN_READONLY
import androidx.sqlite.execSQL
import com.genesis.core.domain.bible.VerseId
import com.genesis.core.domain.study.OtherNames

/** A topic from the topical index (Nave's Topical Bible). */
data class TopicSummary(val id: Int, val name: String, val referenceCount: Int)

/** A verse or verse range under a heading (a whole chapter when [isWholeChapter]). */
data class TopicPassage(val start: VerseId, val end: VerseId, val isWholeChapter: Boolean)

/** A heading and the passages under it. Entries nest one level. */
data class TopicEntry(val id: Int, val parentId: Int?, val label: String, val passages: List<TopicPassage>)

data class Topic(
    val summary: TopicSummary,
    val entries: List<TopicEntry>,
    val seeAlso: List<TopicSummary>,
    /** The name or a heading is a translation of Nave's English. */
    val isTranslated: Boolean,
)

/**
 * Topics.sqlite: topic names, headings and verse ids only (never verse
 * text), with the same queries as TopicRepository.swift. CC BY 4.0, see
 * Genesis/Resources/Study/LICENSE.txt.
 *
 * In Spanish and Portuguese, names and headings come from the
 * `translations` table, each falling back to the English; search finds both,
 * accents aside.
 */
class TopicRepository private constructor(private val connection: SQLiteConnection, language: String?) : AutoCloseable {
    private val lock = Any()

    /** "es" or "pt" when the database has that language; null for English. */
    val language: String? = language?.takeIf { it in TRANSLATED && hasTable("translations") }

    /**
     * Topics whose name starts with the text first, then those containing a
     * word that starts with it. Two letters find only a topic of that name
     * ("Fe", "Ur", "Og").
     */
    fun search(text: String, limit: Int = 12): List<TopicSummary> {
        val words = searchWords(text.lowercase())
        val first = words.firstOrNull() ?: return emptyList()
        if (first.length < 2 && words.size == 1) return emptyList()
        val phrase = words.joinToString(" ")
        val escaped = escapeLike(phrase)
        val short = words.size == 1 && first.length < 3
        val starts = if (short) "" else "%"
        val within = if (short) "" else "% "
        val lang = language
        if (lang == null) {
            return query(
                """
                SELECT id, name, reference_count FROM topics
                WHERE reference_count > 0 AND (search_key LIKE ?1 ESCAPE '\' OR search_key LIKE ?2 ESCAPE '\')
                ORDER BY (search_key = ?3) DESC, (search_key LIKE ?1 ESCAPE '\') DESC, reference_count DESC
                LIMIT ?4
                """.trimIndent(),
                escaped + starts, within + escaped + starts, phrase, limit,
                map = ::summary,
            )
        }
        val folded = searchWords(OtherNames.fold(text)).joinToString(" ")
        val foldedEscaped = escapeLike(folded)
        return query(
            """
            SELECT t.id, ${name("tr", "t.name")}, t.reference_count FROM topics t${join("topic", "tr", "t.id")}
            WHERE t.reference_count > 0 AND (t.search_key LIKE ?1 ESCAPE '\' OR t.search_key LIKE ?2 ESCAPE '\'
                OR tr.folded LIKE ?5 ESCAPE '\' OR tr.folded LIKE ?6 ESCAPE '\')
            ORDER BY (t.search_key = ?3 OR tr.folded = ?7) DESC,
                (t.search_key LIKE ?1 ESCAPE '\' OR tr.folded LIKE ?5 ESCAPE '\') DESC, t.reference_count DESC
            LIMIT ?4
            """.trimIndent(),
            escaped + starts, within + escaped + starts, phrase, limit,
            foldedEscaped + starts, within + foldedEscaped + starts, folded,
            map = ::summary,
        )
    }

    fun topic(id: Int): Topic? {
        val header = query(
            "SELECT t.id, ${name("tr", "t.name")}, t.reference_count, ${isTranslated("tr")} FROM topics t${join("topic", "tr", "t.id")} WHERE t.id = ?",
            id,
        ) { summary(it) to (it.getLong(3) != 0L) }.firstOrNull() ?: return null
        val passages = mutableMapOf<Int, MutableList<TopicPassage>>()
        query(
            "SELECT r.entry_id, r.start_verse, r.end_verse, r.whole_chapter FROM refs r JOIN entries e ON e.id = r.entry_id WHERE e.topic_id = ? ORDER BY r.entry_id, r.sort",
            id,
        ) {
            passages.getOrPut(it.getLong(0).toInt()) { mutableListOf() }
                .add(TopicPassage(VerseId(it.getLong(1).toInt()), VerseId(it.getLong(2).toInt()), it.getLong(3) != 0L))
        }
        var translatedHeadings = false
        val entries = query(
            "SELECT e.id, e.parent_id, ${name("tr", "e.label")}, ${isTranslated("tr")} FROM entries e${join("entry", "tr", "e.id")} WHERE e.topic_id = ? ORDER BY e.sort",
            id,
        ) {
            translatedHeadings = translatedHeadings || it.getLong(3) != 0L
            val entryId = it.getLong(0).toInt()
            TopicEntry(entryId, if (it.isNull(1)) null else it.getLong(1).toInt(), it.getText(2), passages[entryId].orEmpty())
        }
        val seeAlso = query(
            "SELECT t.id, ${name("tr", "t.name")}, t.reference_count FROM see_also s JOIN topics t ON t.id = s.target_id${join("topic", "tr", "t.id")} WHERE s.topic_id = ? ORDER BY 2",
            id,
            map = ::summary,
        )
        return Topic(header.first, entries, seeAlso, header.second || translatedHeadings)
    }

    override fun close() = synchronized(lock) { connection.close() }

    /** " LEFT JOIN translations …" in Spanish or Portuguese, or "". The language is one of [TRANSLATED], never free text. */
    private fun join(kind: String, alias: String, id: String): String =
        language?.let { " LEFT JOIN translations $alias ON $alias.lang = '$it' AND $alias.kind = '$kind' AND $alias.key = $id" } ?: ""

    private fun name(alias: String, english: String): String =
        if (language == null) english else "COALESCE(NULLIF($alias.text, ''), $english)"

    private fun isTranslated(alias: String): String = if (language == null) "0" else "COALESCE($alias.text, '') <> ''"

    private fun summary(row: SQLiteStatement) = TopicSummary(row.getLong(0).toInt(), row.getText(1), row.getLong(2).toInt())

    private fun hasTable(name: String): Boolean =
        query("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", name) { true }.isNotEmpty()

    private fun <T> query(sql: String, vararg arguments: Any, map: (SQLiteStatement) -> T): List<T> = synchronized(lock) {
        connection.prepare(sql).use { statement ->
            arguments.forEachIndexed { index, value ->
                when (value) {
                    is Int -> statement.bindLong(index + 1, value.toLong())
                    is Long -> statement.bindLong(index + 1, value)
                    else -> statement.bindText(index + 1, value.toString())
                }
            }
            buildList { while (statement.step()) add(map(statement)) }
        }
    }

    companion object {
        /** Languages Topics.sqlite has names for. Only these reach the SQL. */
        val TRANSLATED = setOf("es", "pt")

        /** Apostrophes dropped ("Lord's" and "Lords" alike), then split on anything that isn't a letter or digit. */
        fun searchWords(text: String): List<String> =
            text.replace("’", "").replace("'", "").split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }

        fun escapeLike(text: String): String = text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")

        /** The bundled database in the app's language ("en", "es", "pt"). */
        fun open(context: Context, language: String?): TopicRepository {
            val connection = BundledSQLiteDriver().open(BundledFiles.file(context, "Topics.sqlite").path, SQLITE_OPEN_READONLY)
            connection.execSQL("PRAGMA query_only = ON")
            return TopicRepository(connection, language)
        }
    }
}
