package app.vinyltone.lab

import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.media.AudioManager
import android.media.session.*
import android.service.notification.NotificationListenerService
import android.view.KeyEvent

// Required by Android for active-session access. Do not inspect notifications.
class SessionAccess : NotificationListenerService() {
    companion object { var update: (() -> Unit)? = null }
    override fun onListenerConnected() { update?.invoke() }
    override fun onListenerDisconnected() { update?.invoke() }
}

class NowPlaying(private val context:Context, private val changed:()->Unit) {
    private val manager=context.getSystemService(MediaSessionManager::class.java)
    private val component=ComponentName(context,SessionAccess::class.java)
    private val listener=MediaSessionManager.OnActiveSessionsChangedListener { select(it.orEmpty()) }
    private var controller: MediaController?=null
    private var running=false
    private var listening=false
    private val callback=object:MediaController.Callback(){
        override fun onPlaybackStateChanged(state:PlaybackState?){
            playing=state?.state==PlaybackState.STATE_PLAYING
            changed()
        }
        override fun onSessionDestroyed()=reload()
    }
    fun tokenFor(pkg:String?) = controller?.takeIf { granted && it.packageName == pkg }?.sessionToken
    val connected get() = controller != null
    var playing=false
    var granted=false
        private set
    var preferred:String?=null
        set(value) { if (value!=field) { field=value; if(running) reload() } }
    private fun reload(){
        if(!running) return
        granted=context.getSystemService(NotificationManager::class.java)
            .isNotificationListenerAccessGranted(component)
        if(!granted){ select(emptyList()); return }
        runCatching {
            if(!listening) {
                manager.addOnActiveSessionsChangedListener(listener,component)
                listening=true
            }
            select(manager.getActiveSessions(component))
        }.onFailure { select(emptyList()) }
    }
    fun start(){
        running=true
        SessionAccess.update={ reload() }
        reload()
    }
    fun stop(){
        running=false
        SessionAccess.update=null
        if(listening) manager.removeOnActiveSessionsChangedListener(listener)
        listening=false
        controller?.unregisterCallback(callback)
        controller=null
        playing=false
    }
    private fun select(all:List<MediaController>){
        if(!running) return
        controller?.unregisterCallback(callback)
        val players=all.filter { it.packageName!=context.packageName }
        controller=players.firstOrNull { it.packageName==preferred }
            ?: players.firstOrNull { it.playbackState?.state==PlaybackState.STATE_PLAYING } ?: players.firstOrNull()
        controller?.registerCallback(callback)
        playing=controller?.playbackState?.state==PlaybackState.STATE_PLAYING
        changed()
    }
    fun command(direction:Int){
        val controls=controller?.transportControls
        if(controls!=null) {
            when(direction){
                -1->controls.skipToPrevious()
                1->controls.skipToNext()
                else->if(playing) controls.pause() else controls.play()
            }
        } else {
            val audio=context.getSystemService(AudioManager::class.java)
            val code=when(direction){ -1->88; 1->87; else->85 }
            for(action in 0..1) audio.dispatchMediaKeyEvent(KeyEvent(action,code))
        }
    }
}
