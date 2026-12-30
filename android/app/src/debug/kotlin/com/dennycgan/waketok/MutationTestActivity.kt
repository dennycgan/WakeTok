package com.dennycgan.waketok

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.util.Size
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.dennycgan.waketok.mutation.LibraryReader
import com.dennycgan.waketok.mutation.LockRules
import com.dennycgan.waketok.mutation.MediaRow
import com.dennycgan.waketok.mutation.MoveTarget
import com.dennycgan.waketok.mutation.MutationEngine
import com.dennycgan.waketok.mutation.MutationScreen
import com.dennycgan.waketok.mutation.Outcome
import com.dennycgan.waketok.mutation.Result
import com.dennycgan.waketok.mutation.Step
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Cap A5.0 test page. Debug builds only. Every change of a file starts from a
 * button here; nothing in the starting intent is read.
 */
internal class MutationTestActivity : Activity(), MutationScreen {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var engine: MutationEngine
    private lateinit var scroll: ScrollView
    private lateinit var resultBanner: TextView
    private lateinit var selectedName: TextView
    private lateinit var status: TextView
    private lateinit var progressText: TextView
    private lateinit var log: TextView
    private lateinit var idField: EditText
    private lateinit var targetField: EditText
    private lateinit var stopButton: Button
    private lateinit var folders: LinearLayout
    private lateinit var list: LinearLayout
    /** Null = none; "WRITING" = after first copy block (not a journal step); else a Step name. */
    private var stopLabel: String? = null
    private var systemBoxes = 0
    private var answer: CompletableDeferred<Boolean>? = null
    private var held: CompletableDeferred<Unit>? = null
    private var permissionStartedMs = 0L
    /** Screen-only name for the chosen item. Never written to the log. */
    private var chosenDisplayName: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        engine = MutationEngine(this, this)
        setContentView(buildPage())
        askForPermissions()
    }

    // Leaving in the middle of an operation would lose the answer of the system box.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        moveTaskToBack(true)
    }

    private fun buildPage(): View {
        val page = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        resultBanner =
            TextView(this).apply {
                text = "Ready"
                textSize = 28f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                setPadding(24, 32, 24, 32)
                setBackgroundColor(0xFFE8E8E8.toInt())
            }.also(page::addView)
        selectedName =
            TextView(this).apply {
                text = "Selected: (none)"
                textSize = 18f
                typeface = Typeface.DEFAULT_BOLD
                setPadding(16, 8, 16, 8)
            }.also(page::addView)
        status = TextView(this).also(page::addView)
        idField = EditText(this).apply { hint = "volume:id"; setSingleLine() }.also(page::addView)
        targetField =
            EditText(this).apply {
                hint = "Tap a folder below (or volume:Path/)"
                setSingleLine()
            }.also(page::addView)
        // Actions stay above the lists so a finger can reach them without scrolling.
        row(page, button("MOVE") { move() }, button("COPY") { copy() }, button("DELETE") { confirmDelete() })
        stopButton = button("STOP: NONE") { nextStop() }
        row(page, stopButton)
        row(
            page,
            button("CANCEL") { engine.cancel() },
            button("CONTINUE") { held?.complete(Unit) },
            button("FINISH") { run("FINISH", null) { engine.finishInterrupted() } },
        )
        row(page, button("LOCK AGAIN") { lockAgain() }, button("PROBE") { probe() })
        row(page, button("FAVOURITE") { favourite() }, button("REFRESH") { refresh() })
        progressText = TextView(this).also(page::addView)
        log = TextView(this).apply { setTextIsSelectable(true); maxLines = 8 }.also(page::addView)
        // Items above Folders so a chosen file is not buried under ~60 folders.
        TextView(this).apply { text = "Items"; setTypeface(typeface, Typeface.BOLD) }.also(page::addView)
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.also(page::addView)
        TextView(this).apply { text = "Folders"; setTypeface(typeface, Typeface.BOLD) }.also(page::addView)
        folders = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.also(page::addView)
        scroll = ScrollView(this).apply { addView(page); fitsSystemWindows = true }
        return scroll
    }

    private fun button(name: String, onTap: () -> Unit) =
        Button(this).apply { text = name; isAllCaps = false; setOnClickListener { onTap() } }

    private fun row(page: LinearLayout, vararg buttons: Button) {
        val row = LinearLayout(this)
        for (item in buttons) row.addView(item, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        page.addView(row)
    }

    private fun askForPermissions() {
        val wanted =
            buildList {
                if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.S_V2) add(Manifest.permission.READ_EXTERNAL_STORAGE)
                if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q) add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                add(Manifest.permission.ACCESS_MEDIA_LOCATION)
            }
        val missing = wanted.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        say("PERMISSIONS missing=${missing.map { it.substringAfterLast('.') }} legacy=${legacy()}")
        if (missing.isEmpty()) {
            open()
        } else {
            permissionStartedMs = SystemClock.elapsedRealtime()
            requestPermissions(missing.toTypedArray(), PERMISSIONS)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSIONS) return
        val waited = SystemClock.elapsedRealtime() - permissionStartedMs
        val granted = grantResults.count { it == PackageManager.PERMISSION_GRANTED }
        say("PERMISSIONS granted=$granted of=${permissions.size} waitedMs=$waited legacy=${legacy()}")
        if (granted == permissions.size && permissions.isNotEmpty()) open()
    }

    private fun legacy() = Build.VERSION.SDK_INT == Build.VERSION_CODES.Q && Environment.isExternalStorageLegacy()

    private fun open() {
        scope.launch {
            try {
                val lock = engine.ensureLock()
                say("LOCK count=${lock.lockedCount} maxId=${lock.maxId} at=${lock.lockedAtSec} volumes=${lock.volumes.size}")
            } catch (error: Exception) {
                say("LOCK_FAILED ${error.javaClass.simpleName}")
            }
            refresh()
        }
    }

    private fun refresh() {
        scope.launch {
            val started = SystemClock.elapsedRealtime()
            val (summary, movable, folderRows, ms) =
                withContext(Dispatchers.IO) {
                    val rows = engine.reader.mediaRows()
                    val answers = engine.writer.refusalsForDisplay(rows)
                    val free = answers.filter { it.second == null }.map { it.first }
                    val lock = runCatching { engine.lock() }.getOrNull()
                    val unfinished = runCatching { engine.unfinished() }.getOrNull()
                    val elapsed = SystemClock.elapsedRealtime() - started
                    val text =
                        "Locked ${lock?.lockedCount ?: "-"} items. Now ${rows.size} items, ${free.size} may be changed." +
                            " Unfinished: ${unfinished?.let { "${it.kind} ${it.step}" } ?: "none"}" +
                            " ${elapsed}ms"
                    Quadruple(text, free, folderChoices(rows), elapsed)
                }
            status.text = summary
            say("STATE $summary")
            showList(movable)
            showFolders(folderRows)
        }
    }

    private fun folderChoices(rows: List<MediaRow>): List<MoveTarget> {
        val fromMedia =
            rows.mapNotNull { row ->
                val path = row.relativePath?.trim('/')?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
                MoveTarget(row.id.volumeName, "$path/")
            }
        val forced =
            engine.reader.volumes().flatMap { volume ->
                listOf(
                    MoveTarget(volume, "DCIM/WakeTokTest/"),
                    MoveTarget(volume, "Pictures/WakeTokTest/"),
                    MoveTarget(volume, "Movies/WakeTokTest/"),
                )
            }
        return (fromMedia + forced)
            .distinctBy { "${it.volume}\u0000${it.relativePath.lowercase()}" }
            .sortedWith(compareBy({ it.volume }, { it.relativePath.lowercase() }))
    }

    private fun showFolders(targets: List<MoveTarget>) {
        folders.removeAllViews()
        for (target in targets) {
            val label = "${storageLabel(target.volume)} · ${target.relativePath.trimEnd('/')}"
            val pick =
                Button(this).apply {
                    text = label
                    isAllCaps = false
                    gravity = Gravity.START or Gravity.CENTER_VERTICAL
                    setOnClickListener {
                        targetField.setText("${target.volume}:${target.relativePath}")
                        say("TARGET $label")
                        scrollToTop()
                    }
                }
            folders.addView(pick)
        }
    }

    private fun storageLabel(volume: String): String =
        if (volume == "external_primary" || volume == "primary") "Internal" else "SD ($volume)"

    private fun showList(rows: List<MediaRow>) {
        list.removeAllViews()
        for (item in rows) {
            val line = LinearLayout(this)
            val picture = ImageView(this)
            val label =
                TextView(this).apply {
                    text = "${item.id.encode()}\n${item.relativePath}${item.displayName}"
                    // So a tap on the text or thumbnail always selects, not only the row padding.
                    isClickable = true
                    setOnClickListener { selectItem(item) }
                }
            picture.isClickable = true
            picture.setOnClickListener { selectItem(item) }
            line.addView(picture, LinearLayout.LayoutParams(THUMBNAIL, THUMBNAIL))
            line.addView(label)
            line.isClickable = true
            line.setOnClickListener { selectItem(item) }
            list.addView(line)
            scope.launch {
                val image =
                    withContext(Dispatchers.IO) {
                        runCatching {
                            contentResolver.loadThumbnail(engine.reader.uriOf(item), Size(THUMBNAIL, THUMBNAIL), null)
                        }.getOrNull()
                    }
                picture.setImageBitmap(image)
            }
        }
    }

    private fun selectItem(item: MediaRow) {
        idField.setText(item.id.encode())
        idField.clearFocus()
        chosenDisplayName = item.displayName ?: item.id.encode()
        // Name stays on screen only — never logged.
        selectedName.text = "Selected: ${chosenDisplayName}"
        scrollToTop()
    }

    private fun scrollToTop() {
        scroll.post { scroll.smoothScrollTo(0, 0) }
    }

    private fun move() {
        val id = chosenId() ?: return
        val target = chosenTarget() ?: return
        if (id.volumeName != target.volume) {
            warnWrong("MOVE needs the same storage. Use COPY for a different volume.")
            return
        }
        run("MOVE", id) { engine.moveWithinStorage(id, target) }
    }

    private fun copy() {
        val id = chosenId() ?: return
        val target = chosenTarget() ?: return
        if (id.volumeName == target.volume) {
            warnWrong("COPY needs a different storage. Use MOVE on the same volume.")
            return
        }
        run("COPY", id) { engine.copyThenDelete(id, target) }
    }

    private fun warnWrong(message: String) {
        resultBanner.text = "WRONG · $message"
        say("WARN $message")
        AlertDialog.Builder(this)
            .setTitle("Wrong action")
            .setMessage(message)
            .setPositiveButton("OK", null)
            .show()
    }

    private fun favourite() {
        val id = chosenId() ?: return
        run("FAVOURITE", id) { engine.makeFavourite(id) }
    }

    private fun confirmDelete() {
        val id = chosenId() ?: return
        val name = chosenDisplayName ?: id.encode()
        AlertDialog.Builder(this)
            .setTitle("Delete permanently?")
            .setMessage("Delete \"$name\" permanently? This item will be removed from your phone. You can't undo this.")
            .setNegativeButton("Cancel") { _, _ ->
                resultBanner.text = "CANCELLED"
                say("RESULT op=DELETE outcome=APP_CANCEL")
            }
            .setPositiveButton("Delete permanently") { _, _ -> run("DELETE", id) { engine.deletePermanently(id) } }
            .setCancelable(false)
            .show()
    }

    private fun lockAgain() {
        scope.launch {
            val lock = runCatching { engine.lockAgain() }.getOrNull()
            say(if (lock == null) "LOCK_AGAIN refused" else "LOCK_AGAIN count=${lock.lockedCount} maxId=${lock.maxId}")
            refresh()
        }
    }

    /** Asks the lock about every item and changes nothing. */
    private fun probe() {
        scope.launch {
            val started = SystemClock.elapsedRealtime()
            val (answers, ms) =
                withContext(Dispatchers.IO) {
                    val rows = engine.reader.mediaRows()
                    val list = engine.writer.refusalsForDisplay(rows)
                    list to (SystemClock.elapsedRealtime() - started)
                }
            for ((row, rule) in answers) {
                if (rule == null) say("PROBE id=${row.id.encode()} rule=ALLOWED")
            }
            val groups = answers.groupingBy { it.second?.name ?: "ALLOWED" }.eachCount()
            say("PROBE_DONE total=${answers.size} ${ms}ms $groups")
            resultBanner.text = "PROBE · ${answers.size} items · ${ms}ms"
        }
    }

    private fun nextStop() {
        val all = listOf<String?>(null, "WRITING") + STOPS.map { it.name }
        stopLabel = all[(all.indexOf(stopLabel) + 1) % all.size]
        stopButton.text = "STOP: ${stopLabel ?: "NONE"}"
    }

    private suspend fun holdIf(label: String) {
        withContext(Dispatchers.Main) {
            if (stopLabel != label) return@withContext
            val waiting = CompletableDeferred<Unit>()
            held = waiting
            say("HELD $label")
            waiting.await()
        }
    }

    private fun run(name: String, id: MediaId?, block: suspend () -> Outcome) {
        scope.launch {
            systemBoxes = 0
            resultBanner.text = "Working…"
            val before = id?.let { describe(it) }
            val outcome = block()
            val after = (outcome.newId ?: id)?.let { describe(it) }
            resultBanner.text = bannerFor(outcome)
            say(
                "RESULT op=$name outcome=${outcome.result} reason=${outcome.reason} boxes=$systemBoxes " +
                    "newId=${outcome.newId?.encode()}\n  before $before\n  after  $after",
            )
            refresh()
        }
    }

    private fun bannerFor(outcome: Outcome): String =
        when (outcome.result) {
            Result.MOVED -> "SUCCESS · moved${outcome.finalName?.let { " · $it" } ?: ""}"
            Result.DELETED -> "SUCCESS · deleted"
            Result.CANCELLED -> "CANCELLED"
            Result.REFUSED -> "REFUSED · ${outcome.reason}"
            Result.FAILED -> "FAILED · ${outcome.reason}"
            Result.KEPT_BOTH -> "BOTH KEPT · ${outcome.reason}"
            Result.CLEANED -> "CLEANED · ${outcome.reason}"
        }

    private suspend fun describe(id: MediaId): String =
        withContext(Dispatchers.IO) {
            val reader = engine.reader
            val row = reader.row(id) ?: return@withContext "id=${id.encode()} NO_ROW"
            val disk = runCatching { reader.disk(row.path) }.getOrNull()
            val hash = runCatching { reader.openOriginal(row).use { LibraryReader.sha256(it) } }.getOrNull()
            // Names of the owner's own files stay out of the log.
            val place = if (LockRules.isInTestFolder(row.path)) "${row.relativePath}${row.displayName}" else "(hidden)"
            "id=${id.encode()} size=${disk?.size} rowSize=${row.size} sha=$hash mtime=${disk?.modifiedSec} " +
                "rowMtime=${row.modifiedSec} taken=${row.takenMs} location=${reader.hasLocation(row)} " +
                "fav=${row.favourite} mime=${row.mimeType} place=$place"
        }

    private fun chosenId(): MediaId? =
        MediaId.parse(idField.text.toString().trim()).also { if (it == null) say("No valid id") }

    private fun chosenTarget(): MoveTarget? {
        val text = targetField.text.toString().trim()
        val split = text.indexOf(':')
        if (split <= 0 || split == text.lastIndex) {
            say("No valid target")
            resultBanner.text = "FAILED · no target"
            return null
        }
        return MoveTarget(text.substring(0, split), text.substring(split + 1).trim('/') + "/")
    }

    override suspend fun confirm(request: PendingIntent): Boolean =
        withContext(Dispatchers.Main) {
            val waiting = CompletableDeferred<Boolean>()
            answer = waiting
            systemBoxes++
            say("SYSTEM_BOX shown=$systemBoxes")
            startIntentSenderForResult(request.intentSender, SYSTEM_BOX, null, 0, 0, 0)
            waiting.await()
        }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SYSTEM_BOX) return
        say("SYSTEM_BOX result=$resultCode")
        answer?.complete(resultCode == RESULT_OK)
    }

    override suspend fun reached(step: Step) {
        withContext(Dispatchers.Main) {
            say("STEP $step")
        }
        holdIf(step.name)
    }

    override suspend fun afterFirstBlock() {
        withContext(Dispatchers.Main) { say("WRITING first block") }
        holdIf("WRITING")
    }

    override fun progress(done: Long, total: Long) {
        Log.i(TAG, "PROGRESS $done of $total")
        runOnUiThread { progressText.text = "$done of $total" }
    }

    private fun say(text: String) {
        Log.i(TAG, text)
        if (Looper.myLooper() == Looper.getMainLooper()) {
            log.text = (text + "\n" + log.text).take(LOG_LENGTH)
        } else {
            runOnUiThread { log.text = (text + "\n" + log.text).take(LOG_LENGTH) }
        }
    }

    private data class Quadruple<A, B, C, D>(val first: A, val second: B, val third: C, val fourth: D)

    private companion object {
        const val TAG = "WakeTokMutation"
        const val PERMISSIONS = 1
        const val SYSTEM_BOX = 2
        const val THUMBNAIL = 96
        const val LOG_LENGTH = 2000
        val STOPS =
            listOf(
                Step.NAME_RESERVED,
                Step.PATH_CHANGED,
                Step.COPIED,
                Step.READY_TO_PUBLISH,
                Step.PUBLISHED,
                Step.ORIGINAL_DELETED,
            )
    }
}
