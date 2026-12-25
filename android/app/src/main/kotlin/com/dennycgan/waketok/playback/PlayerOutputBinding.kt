package com.dennycgan.waketok.playback

// The player thread owns both references. releaseTexture schedules the actual Flutter
// release on main. During a switch either output could still be in use until attach returns.
internal class PlayerOutputBinding<P : Any, T : Any>(
    private val createPlayer: () -> P,
    private val attach: (P, T) -> Unit,
    private val releasePlayer: (P) -> Unit,
    private val releaseTexture: (T, Long) -> Unit,
) {
    var player: P? = null
        private set
    private var texture: T? = null

    fun bind(next: T, ticket: Long): P {
        val previous = texture
        texture = next
        val active = try {
            val active = player ?: createPlayer().also { player = it }
            attach(active, next)
            active
        } catch (error: Exception) {
            discard(ticket)
            previous?.let { releaseTexture(it, ticket) }
            throw error
        }
        previous?.let { releaseTexture(it, ticket) }
        return active
    }

    fun discard(ticket: Long, retainFrame: Boolean = false) {
        player?.let(releasePlayer)
        player = null
        if (!retainFrame) releaseDetached(ticket)
    }

    fun releaseDetached(ticket: Long) {
        texture?.let { releaseTexture(it, ticket) }
        texture = null
    }
}
