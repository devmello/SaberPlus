package com.adilhanney.saber

import android.app.Activity
import android.app.StatusBarManager
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Quick note (fork feature): the native side of
 * lib/data/quick_note/quick_note.dart.
 *
 * Added to the engines of [MainActivity] (new notes from the launcher
 * shortcuts and the Quick note tile, the notes role and tile settings)
 * and [QuickNoteActivity] (closing the note).
 */
class QuickNotePlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.NewIntentListener,
    PluginRegistry.ActivityResultListener {

    companion object {
        const val CHANNEL = "com.adilhanney.saber/quick_note"

        /** Opens a new note in [MainActivity]. */
        const val ACTION_NEW_NOTE = "com.adilhanney.saber.action.NEW_NOTE"

        /** Opens a new infinite canvas in [MainActivity]. */
        const val ACTION_NEW_INFINITE_CANVAS =
            "com.adilhanney.saber.action.NEW_INFINITE_CANVAS"

        private const val REQUEST_NOTES_ROLE = 0x5ab3

        /** The name Dart uses for a new note [Intent], or null. */
        fun noteTypeOf(intent: Intent?): String? = when (intent?.action) {
            ACTION_NEW_NOTE -> "newNote"
            ACTION_NEW_INFINITE_CANVAS -> "newInfiniteCanvas"
            else -> null
        }

        private fun roleManager(context: Context): RoleManager? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                context.getSystemService(RoleManager::class.java)
            } else {
                null
            }

        private fun isNotesRoleAvailable(context: Context): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                roleManager(context)?.isRoleAvailable(RoleManager.ROLE_NOTES) == true

        private fun isNotesRoleHeld(context: Context): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                roleManager(context)?.isRoleHeld(RoleManager.ROLE_NOTES) == true
    }

    private var channel: MethodChannel? = null
    private var binding: ActivityPluginBinding? = null

    /** A new note that Dart hasn't opened yet. */
    private var pendingNote: String? = null

    private var notesRoleResult: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        attach(binding)
        val intent = binding.activity.intent
        // Don't open another note when the app is reopened from recents
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
            pendingNote = noteTypeOf(intent)
        }
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        attach(binding)

    override fun onDetachedFromActivityForConfigChanges() = detach()

    override fun onDetachedFromActivity() = detach()

    private fun attach(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addOnNewIntentListener(this)
        binding.addActivityResultListener(this)
    }

    private fun detach() {
        binding?.removeOnNewIntentListener(this)
        binding?.removeActivityResultListener(this)
        binding = null
    }

    override fun onNewIntent(intent: Intent): Boolean {
        pendingNote = noteTypeOf(intent) ?: return false
        channel?.invokeMethod("notePending", null)
        return true
    }

    /** Asks Dart to save the note and close [QuickNoteActivity]. */
    fun close() {
        channel?.invokeMethod("close", null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val activity = binding?.activity
        when (call.method) {
            "takePendingNote" -> {
                result.success(pendingNote)
                pendingNote = null
            }
            "getStatus" -> result.success(
                mapOf(
                    "notesRoleAvailable" to (activity != null && isNotesRoleAvailable(activity)),
                    "notesRoleHeld" to (activity != null && isNotesRoleHeld(activity)),
                    "canAddTile" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU),
                )
            )
            "requestNotesRole" -> requestNotesRole(activity, result)
            "addTile" -> addTile(activity, result)
            else -> result.notImplemented()
        }
    }

    /** Asks the user to make Saber the default notes app (Android 14+). */
    private fun requestNotesRole(activity: Activity?, result: MethodChannel.Result) {
        if (activity == null || !isNotesRoleAvailable(activity)) return result.success(false)
        if (isNotesRoleHeld(activity)) return result.success(true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return result.success(false)

        val intent = roleManager(activity)?.createRequestRoleIntent(RoleManager.ROLE_NOTES)
            ?: return result.success(false)
        notesRoleResult?.success(false)
        notesRoleResult = result
        activity.startActivityForResult(intent, REQUEST_NOTES_ROLE)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_NOTES_ROLE) return false
        notesRoleResult?.success(resultCode == Activity.RESULT_OK)
        notesRoleResult = null
        return true
    }

    /** Asks the user to add the Quick note tile to Quick Settings (Android 13+). */
    private fun addTile(activity: Activity?, result: MethodChannel.Result) {
        if (activity == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return result.success(false)
        }
        val statusBarManager = activity.getSystemService(StatusBarManager::class.java)
            ?: return result.success(false)
        statusBarManager.requestAddTileService(
            ComponentName(activity, QuickNoteTileService::class.java),
            activity.getString(R.string.quick_note_tile_label),
            Icon.createWithResource(activity, R.drawable.ic_quick_note),
            activity.mainExecutor,
        ) { code ->
            result.success(
                code == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED ||
                    code == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED
            )
        }
    }
}
