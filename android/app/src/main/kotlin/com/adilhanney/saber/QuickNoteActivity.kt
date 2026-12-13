package com.adilhanney.saber

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Quick note (fork feature): writes one new note, even over the lock screen.
 *
 * Started by Android's notes role ([Intent.ACTION_CREATE_NOTE], e.g. from a
 * stylus button or the lock screen) and by the Quick note tile while the
 * device is locked.
 *
 * It runs its own Flutter engine with only the new note
 * (lib/pages/quick_note/quick_note_app.dart), so other notes, settings and
 * the home screen can't be reached from here.
 * When it's left over the lock screen or the screen turns off,
 * the note is saved and the activity closes,
 * so the next launch over the lock screen starts a new note.
 */
class QuickNoteActivity : FlutterActivity() {
    private val plugin = QuickNotePlugin()
    private val keyguardManager by lazy { getSystemService(KeyguardManager::class.java) }

    /** Whether this was last hidden while the device was unlocked. */
    private var hiddenWhileUnlocked = false

    private val screenOffReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = plugin.close()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) {
            // android:showWhenLocked and android:turnScreenOn need API 27
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        ContextCompat.registerReceiver(
            this,
            screenOffReceiver,
            IntentFilter(Intent.ACTION_SCREEN_OFF),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    /** Tells lib/main.dart to run QuickNoteApp instead of the whole app. */
    override fun getDartEntrypointArgs(): List<String> {
        // Saber is for handwriting, so use the stylus unless asked not to
        val stylusMode = intent.getBooleanExtra(Intent.EXTRA_USE_STYLUS_MODE, true)
        return listOf("--quick-note=" + if (stylusMode) "stylus" else "keyboard")
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(plugin)
        AudioDecoder.register(flutterEngine)
    }

    override fun onRestart() {
        super.onRestart()
        // Shown over the lock screen after being left while unlocked
        // (it was saved when hidden): start again with a new note.
        if (hiddenWhileUnlocked && keyguardManager.isKeyguardLocked) recreate()
    }

    override fun onStop() {
        super.onStop()
        if (isChangingConfigurations || isFinishing) return
        hiddenWhileUnlocked = !keyguardManager.isKeyguardLocked
        if (!hiddenWhileUnlocked) plugin.close()
    }

    override fun onDestroy() {
        unregisterReceiver(screenOffReceiver)
        super.onDestroy()
    }
}
