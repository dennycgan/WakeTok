package com.dennycgan.waketok.playback

internal enum class PlaybackFailure(val wire: String) {
    UNAVAILABLE("assetUnavailable"), UNAUTHORIZED("unauthorized"), UNSUPPORTED("unsupportedMedia"),
    CANCELLED("operationCancelled"), UNKNOWN("unknown"),
}

internal enum class Phase { IDLE, LOADING, PLAYING, PAUSED, WAITING_FOR_MEDIA }

internal data class Sample(
    val position: Long = 0,
    val duration: Long? = null,
    val playing: Boolean = false,
    val buffering: Boolean = false,
)

internal data class Geometry(
    val texture: Long, val width: Int, val height: Int, val ratio: Float, val rotation: Int,
)

internal typealias Completion = (PlaybackFailure?) -> Unit

internal interface PlaybackOutput {
    fun prepare(ticket: Long, asset: String, position: Long, muted: Boolean, rate: Float)
    fun stop()
    fun play(ticket: Long, rewindIfNeeded: Boolean)
    fun pause(ticket: Long)
    fun seek(ticket: Long, serial: Long, position: Long)
    fun volume(muted: Boolean)
    fun speed(rate: Float)
}

internal interface PlaybackEvents {
    fun runtime(asset: String?, index: Long, phase: Phase, sample: Sample)
    fun surface(asset: String?, geometry: Geometry?)
    fun visible(asset: String, index: Long, epoch: Long)
    fun systemStop(asset: String)
}

// All entry points, including tagged replies from the player, run on the host thread.
internal class PlaybackSession(
    private val output: PlaybackOutput,
    private val events: PlaybackEvents,
    private val afterSeekTimeout: (() -> Unit) -> Unit,
) {
    private enum class Status { LOADING, READY, NEEDS_RECOVERY, RECOVERING, RECOVERY_FAILED }

    private class Item(val asset: String, var index: Long, var ticket: Long) {
        var status = Status.LOADING
        val loads = mutableListOf<Completion>()
        var sample = Sample()
        var geometry: Geometry? = null
        var frame = false
        var notified = false
        var wantsPlay = false
        var fromCurrent = false
    }

    private var nextTicket = 0L
    private var current: Item? = null
    private var navigation: Pair<String, Long>? = null
    private var foreground = true
    private var muted = false
    private var suppressed = false
    private var rate = 1f
    private var seekSerial = 0L
    private var seekCallback: Completion? = null
    var epoch = 0L
        private set

    fun owns(ticket: Long) = current?.ticket == ticket

    fun load(asset: String, index: Long, done: Completion) {
        val old = current
        if (old?.asset == asset && old.status == Status.LOADING) {
            old.index = index
            old.loads.add(done)
            return
        }
        abandon()
        val item = Item(asset, index, ++nextTicket)
        current = item
        item.loads.add(done)
        events.surface(null, null)
        emit()
        output.prepare(item.ticket, asset, 0, muted || suppressed, rate)
    }

    private fun abandon() {
        val old = current
        current = null
        finishSeek(PlaybackFailure.CANCELLED)
        old?.finishLoads(PlaybackFailure.CANCELLED)
    }

    private fun Item.finishLoads(error: PlaybackFailure?) {
        val callbacks = loads.toList()
        loads.clear()
        callbacks.forEach { it(error) }
    }

    fun cancel(asset: String) {
        if (current?.asset == asset && current?.status == Status.LOADING) reset()
    }

    private fun reset() {
        abandon()
        output.stop()
        events.surface(null, null)
        emit()
    }

    fun clear() {
        epoch++
        navigation = null
        suppressed = false
        reset()
    }

    fun dispose() = clear()

    fun position(asset: String, index: Long) {
        current?.takeIf { it.asset == asset }?.index = index
    }

    fun intent(asset: String, arm: Boolean, clear: Boolean) {
        val key = asset to epoch
        if (arm) navigation = key
        if (clear && current?.asset == asset && navigation == key) navigation = null
    }

    fun ready(ticket: Long, sample: Sample) {
        val item = current?.takeIf { it.ticket == ticket } ?: return
        if (item.status != Status.LOADING && item.status != Status.RECOVERING) return
        item.sample = sample
        item.status = Status.READY
        item.finishLoads(null)
        emit()
        if (item.wantsPlay && foreground) start(item)
    }

    fun geometry(ticket: Long, geometry: Geometry) {
        val item = current?.takeIf { it.ticket == ticket } ?: return
        val firstGeometry = item.geometry == null
        item.geometry = geometry
        events.surface(item.asset, geometry)
        if (firstGeometry) reveal(item)
    }

    fun firstFrame(ticket: Long) {
        val item = current?.takeIf { it.ticket == ticket } ?: return
        if (item.frame) return
        item.frame = true
        reveal(item)
    }

    fun notifySurface(asset: String) {
        val item = current?.takeIf { it.asset == asset } ?: return
        item.notified = true
        reveal(item)
    }

    private fun reveal(item: Item) {
        if (item.geometry != null && item.frame && item.notified) {
            events.visible(item.asset, item.index, epoch)
        }
    }

    fun play(fromCurrent: Boolean) {
        val item = current ?: return
        if (!foreground) return
        item.wantsPlay = true
        item.fromCurrent = fromCurrent
        when (item.status) {
            Status.READY -> start(item)
            Status.NEEDS_RECOVERY, Status.RECOVERY_FAILED -> recover(item)
            else -> Unit
        }
    }

    private fun start(item: Item) {
        val rewind = !item.fromCurrent && navigation == (item.asset to epoch)
        if (rewind) navigation = null
        output.play(item.ticket, rewind)
    }

    fun pause() {
        val item = current ?: return
        item.wantsPlay = false
        output.pause(item.ticket)
        emit()
    }

    fun lifecycle(started: Boolean) {
        foreground = started
        if (!started) pause()
        else current?.takeIf { it.status == Status.NEEDS_RECOVERY }?.let(::recover)
    }

    fun failed(ticket: Long, failure: PlaybackFailure, sample: Sample?) {
        val item = current?.takeIf { it.ticket == ticket } ?: return
        if (item.status == Status.LOADING) {
            item.finishLoads(failure)
            reset()
            return
        }
        if (item.status != Status.READY && item.status != Status.RECOVERING) return
        val recovering = item.status == Status.RECOVERING
        if (recovering) {
            output.stop()
            events.surface(null, null)
        }
        if (!recovering && sample != null) item.sample = sample
        val notifyStop = foreground && (item.wantsPlay || recovering)
        item.ticket = ++nextTicket
        item.wantsPlay = false
        item.status = if (recovering) Status.RECOVERY_FAILED else Status.NEEDS_RECOVERY
        finishSeek(PlaybackFailure.CANCELLED)
        emit()
        if (notifyStop) events.systemStop(item.asset)
    }

    private fun recover(item: Item) {
        item.ticket = ++nextTicket
        item.status = Status.RECOVERING
        item.geometry = null
        item.frame = false
        emit()
        output.prepare(item.ticket, item.asset, item.sample.position, muted || suppressed, rate)
    }

    fun observe(ticket: Long, sample: Sample) {
        val item = current?.takeIf { it.ticket == ticket && it.status == Status.READY } ?: return
        item.sample = sample
        emit()
    }

    private fun emit() {
        val item = current
        val phase = when {
            item == null -> Phase.IDLE
            item.status == Status.LOADING || item.status == Status.RECOVERING -> Phase.LOADING
            item.wantsPlay && item.sample.buffering -> Phase.WAITING_FOR_MEDIA
            item.wantsPlay && item.sample.playing -> Phase.PLAYING
            else -> Phase.PAUSED
        }
        events.runtime(item?.asset, item?.index ?: 0, phase, item?.sample ?: Sample())
    }

    fun seek(position: Long, done: Completion) {
        finishSeek(PlaybackFailure.CANCELLED)
        val item = current
        if (item == null) {
            done(null)
            return
        }
        val target = position.coerceAtLeast(0)
        if (item.status == Status.NEEDS_RECOVERY || item.status == Status.RECOVERY_FAILED) {
            item.sample = item.sample.copy(position = target)
            // A prior navigation rewind must not supersede this explicit recovery position.
            if (navigation == (item.asset to epoch)) navigation = null
            recover(item)
            done(null)
            return
        }
        val serial = ++seekSerial
        seekCallback = done
        output.seek(item.ticket, serial, target)
        afterSeekTimeout { seekDone(item.ticket, serial) }
    }

    fun seekDone(ticket: Long, serial: Long) {
        if (!owns(ticket) || serial != seekSerial || seekCallback == null) return
        finishSeek(null)
        emit()
    }

    private fun finishSeek(error: PlaybackFailure?) {
        val callback = seekCallback
        seekCallback = null
        callback?.invoke(error)
    }

    fun mute(value: Boolean) {
        muted = value
        output.volume(muted || suppressed)
    }

    fun suppress(value: Boolean) {
        suppressed = value
        output.volume(muted || suppressed)
    }

    fun setRate(value: Float) {
        if (!value.isFinite() || value <= 0) return
        rate = value
        output.speed(value)
    }
}

internal fun needsRewind(armed: Boolean, position: Long, hasPlayed: Boolean) =
    armed && (position != 0L || hasPlayed)
