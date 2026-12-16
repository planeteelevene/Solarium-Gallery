package com.example.solarium_gallery_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class PiPActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val position = intent.getLongExtra("position", Long.MIN_VALUE)
            .takeIf { it != Long.MIN_VALUE }
        if (intent.action?.startsWith("com.example.solarium_gallery_flutter.MEDIA_") == true) {
            context.startService(Intent(context, SolariumMediaService::class.java).apply {
                action = intent.action
                if (position != null) {
                    putExtra(SolariumMediaService.EXTRA_POSITION_MS, position)
                }
            })
        } else {
            MainActivity.current?.handlePipAction(intent.action, position)
        }
    }
}
