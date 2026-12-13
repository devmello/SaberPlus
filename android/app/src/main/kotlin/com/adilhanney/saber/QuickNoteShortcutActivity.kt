package com.adilhanney.saber

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Quick note (fork feature): the target of the launcher shortcuts in
 * res/xml/shortcuts.xml.
 *
 * Android starts static shortcuts with [Intent.FLAG_ACTIVITY_CLEAR_TASK],
 * which would close a note that's already open, so the shortcuts start this
 * invisible activity in its own task, which passes the request on to
 * [MainActivity] like the Quick note tile does.
 */
class QuickNoteShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(intent.action)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        finish()
    }
}
