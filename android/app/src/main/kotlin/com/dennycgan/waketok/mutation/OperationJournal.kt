package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.MediaId

internal enum class OperationKind { MOVE_ROW, MOVE_PATH, COPY, DELETE }

internal enum class Step {
    STARTED,
    NAME_RESERVED,
    PATH_CHANGED,
    TEMP_CREATED,
    COPIED,
    READY_TO_PUBLISH,
    PUBLISHED,
    ORIGINAL_DELETED,
}

/** The one operation that is running or was interrupted. */
internal data class JournalEntry(
    val kind: OperationKind,
    val step: Step,
    val source: MediaId,
    val sourceIsVideo: Boolean,
    val sourcePath: String,
    val sourceSize: Long,
    val sourceModifiedSec: Long,
    /** From the file on disk. Compared exactly; the row only has whole seconds. */
    val sourceModifiedMs: Long,
    val sourceInode: Long,
    val libraryVersion: String,
    val targetPath: String? = null,
    val placeholderInode: Long? = null,
    val temp: MediaId? = null,
) {
    fun toMap(): Map<String, String> =
        buildMap {
            put("kind", kind.name)
            put("step", step.name)
            put("source", source.encode())
            put("sourceIsVideo", sourceIsVideo.toString())
            put("sourcePath", sourcePath)
            put("sourceSize", sourceSize.toString())
            put("sourceModifiedSec", sourceModifiedSec.toString())
            put("sourceModifiedMs", sourceModifiedMs.toString())
            put("sourceInode", sourceInode.toString())
            put("libraryVersion", libraryVersion)
            targetPath?.let { put("targetPath", it) }
            placeholderInode?.let { put("placeholderInode", it.toString()) }
            temp?.let { put("temp", it.encode()) }
        }

    companion object {
        fun fromMap(values: Map<String, String>) =
            JournalEntry(
                kind = OperationKind.valueOf(values.getValue("kind")),
                step = Step.valueOf(values.getValue("step")),
                source = requireNotNull(MediaId.parse(values.getValue("source"))),
                sourceIsVideo = values.getValue("sourceIsVideo").toBooleanStrict(),
                sourcePath = values.getValue("sourcePath"),
                sourceSize = values.getValue("sourceSize").toLong(),
                sourceModifiedSec = values.getValue("sourceModifiedSec").toLong(),
                sourceModifiedMs = values.getValue("sourceModifiedMs").toLong(),
                sourceInode = values.getValue("sourceInode").toLong(),
                libraryVersion = values.getValue("libraryVersion"),
                targetPath = values["targetPath"],
                placeholderInode = values["placeholderInode"]?.toLong(),
                temp = values["temp"]?.let { requireNotNull(MediaId.parse(it)) },
            )
    }
}

/** Each step is on disk before the next one starts. */
internal class OperationJournal(private val records: PrivateRecords) {
    fun read(): JournalEntry? = records.read(NAME)?.let(JournalEntry::fromMap)

    fun save(entry: JournalEntry): JournalEntry {
        records.write(NAME, entry.toMap())
        return entry
    }

    fun clear() = records.remove(NAME)

    private companion object {
        const val NAME = "journal"
    }
}

/** Why an unfinished library update on Android 10 may not be completed. */
internal enum class RepairRule {
    ROW_MISSING,
    ROW_ELSEWHERE,
    TARGET_HAS_ROW,
    TARGET_MISSING,
    TARGET_IS_ANOTHER_FILE,
    SOURCE_STILL_THERE,
}

/** Completing the update changes the row only, never a file. */
internal object RepairRules {
    fun refusal(
        entry: JournalEntry,
        rowPath: String?,
        targetHasRow: Boolean,
        target: DiskFile?,
        sourceExists: Boolean,
    ): RepairRule? {
        if (rowPath == null) return RepairRule.ROW_MISSING
        if (rowPath != entry.sourcePath) return RepairRule.ROW_ELSEWHERE
        if (targetHasRow) return RepairRule.TARGET_HAS_ROW
        if (target == null) return RepairRule.TARGET_MISSING
        if (target.inode != entry.sourceInode || target.size != entry.sourceSize) {
            return RepairRule.TARGET_IS_ANOTHER_FILE
        }
        if (sourceExists) return RepairRule.SOURCE_STILL_THERE
        return null
    }
}
