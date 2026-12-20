package com.kongtube.car

import android.app.Application
import com.kongtube.car.core.AppSettings
import com.kongtube.car.core.LibraryStore
import com.kongtube.car.engine.PlayerController

class KongTubeApp : Application() {
    companion object {
        lateinit var instance: KongTubeApp
            private set
    }

    lateinit var settings: AppSettings
        private set
    lateinit var library: LibraryStore
        private set
    lateinit var player: PlayerController
        private set

    override fun onCreate() {
        super.onCreate()
        instance = this
        settings = AppSettings(this)
        library = LibraryStore(this)
        player = PlayerController(this, settings, library)
    }
}
