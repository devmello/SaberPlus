package com.adilhanney.saber

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick note (fork feature): the "Quick note" Quick Settings tile.
 *
 * Opens a new note in the app, or only a new note ([QuickNoteActivity])
 * while the device is locked.
 */
class QuickNoteTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        val intent = if (isLocked) {
            Intent(this, QuickNoteActivity::class.java)
        } else {
            Intent(this, MainActivity::class.java).setAction(QuickNotePlugin.ACTION_NEW_NOTE)
        }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    this,
                    0,
                    intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
