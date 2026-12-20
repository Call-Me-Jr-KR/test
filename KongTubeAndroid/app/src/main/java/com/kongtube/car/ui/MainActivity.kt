package com.kongtube.car.ui

import android.Manifest
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.speech.RecognizerIntent
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.CheckBox
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.kongtube.car.KongTubeApp
import com.kongtube.car.R
import com.kongtube.car.core.MusicCategory
import com.kongtube.car.core.RepeatMode
import com.kongtube.car.core.VideoTrack
import com.kongtube.car.core.YouTubeAuthService
import com.kongtube.car.core.YouTubeSearchService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.util.Locale

class MainActivity : AppCompatActivity() {

    private enum class Tab { HOME, PLAYLISTS, QUEUE, SETTINGS }

    private val app get() = KongTubeApp.instance
    private val player get() = app.player
    private val library get() = app.library
    private val settings get() = app.settings

    private val uiScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var feedJob: Job? = null

    private var activeTab: Tab = Tab.HOME
    private var selectedCategory: MusicCategory = MusicCategory.FOR_YOU
    private var isSearchMode: Boolean = false
    private var activeQuery: String = ""
    private var homeTracks: List<VideoTrack> = emptyList()
    private var isFullscreen: Boolean = false
    private var isSeeking: Boolean = false

    private lateinit var playerPanel: LinearLayout
    private lateinit var mediaStageContainer: FrameLayout
    private lateinit var webViewHost: FrameLayout
    private lateinit var imgAudioArtwork: ImageView
    private lateinit var progressLoading: ProgressBar
    private lateinit var btnAudioMode: TextView
    private lateinit var btnFullscreen: TextView
    private lateinit var sponsorUndoBar: LinearLayout
    private lateinit var txtSponsorInfo: TextView
    private lateinit var btnSponsorUndo: TextView
    private lateinit var controlsBlock: LinearLayout
    private lateinit var txtNowTitle: TextView
    private lateinit var txtNowChannel: TextView
    private lateinit var btnSaveHeart: TextView
    private lateinit var btnSpeed: TextView
    private lateinit var txtTimeCur: TextView
    private lateinit var txtTimeDur: TextView
    private lateinit var seekBar: SeekBar
    private lateinit var btnShuffle: TextView
    private lateinit var btnPrev: TextView
    private lateinit var btnPlayPause: TextView
    private lateinit var btnNext: TextView
    private lateinit var btnRepeat: TextView

    private lateinit var browserPanel: LinearLayout
    private lateinit var tabHome: TextView
    private lateinit var tabPlaylists: TextView
    private lateinit var tabQueue: TextView
    private lateinit var tabSettings: TextView
    private lateinit var searchRow: LinearLayout
    private lateinit var editSearch: EditText
    private lateinit var btnVoiceSearch: TextView
    private lateinit var btnSearchGo: TextView
    private lateinit var chipsScroll: View
    private lateinit var chipsContainer: LinearLayout
    private lateinit var playlistActionsRow: LinearLayout
    private lateinit var btnPlayAll: TextView
    private lateinit var btnImportPl: TextView
    private lateinit var btnNewPl: TextView
    private lateinit var listWrapper: FrameLayout
    private lateinit var recyclerTracks: RecyclerView
    private lateinit var progressList: ProgressBar
    private lateinit var txtEmpty: TextView

    private lateinit var settingsPanel: ScrollView
    private lateinit var txtAccountStatus: TextView
    private lateinit var btnGoogleAuth: TextView
    private lateinit var chkSponsorBlock: CheckBox
    private lateinit var chkKeepScreenOn: CheckBox
    private lateinit var chkAudioOnly: CheckBox
    private lateinit var btnClearCache: TextView
    private lateinit var txtAppVersion: TextView

    private lateinit var adapter: TrackAdapter

    private val loginLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        uiScope.launch {
            val ok = YouTubeAuthService.refreshAuthState()
            refreshAccountUI()
            rebuildChips()
            if (ok) {
                showToast("เข้าสู่ระบบ YouTube เรียบร้อยแล้ว")
                if (activeTab == Tab.HOME) loadHomeFeed()
            }
        }
    }

    private val voiceLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
        val spoken = res.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        if (!spoken.isNullOrBlank()) {
            editSearch.setText(spoken)
            submitSearch(spoken)
        }
    }

    private val notifPermLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        bindViews()
        setupListeners()
        applyKeepScreenOn()
        requestNotifPermissionIfNeeded()

        // Attach persistent WebView from Application singleton (never reloads on background/switch!)
        player.engine.attachTo(webViewHost)
        player.onStateChanged = { renderPlayerState() }
        player.onToast = { showToast(it) }
        library.onChanged = {
            if (activeTab == Tab.PLAYLISTS) renderCurrentTab()
            renderPlayerState()
        }

        val verName = runCatching { packageManager.getPackageInfo(packageName, 0).versionName }.getOrDefault("1.0")
        txtAppVersion.text = "KONG_TUBE Android (Car Edition) v$verName"

        uiScope.launch {
            YouTubeAuthService.refreshAuthState()
            refreshAccountUI()
            rebuildChips()
            renderCurrentTab()
            loadHomeFeed()
        }
        renderPlayerState()
    }

    override fun onResume() {
        super.onResume()
        player.engine.attachTo(webViewHost)
        renderPlayerState()
    }

    override fun onDestroy() {
        if (player.onStateChanged != null) player.onStateChanged = null
        if (player.onToast != null) player.onToast = null
        player.engine.detachFrom(webViewHost)
        uiScope.cancel()
        super.onDestroy()
    }

    private fun bindViews() {
        playerPanel = findViewById(R.id.playerPanel)
        mediaStageContainer = findViewById(R.id.mediaStageContainer)
        webViewHost = findViewById(R.id.webViewHost)
        imgAudioArtwork = findViewById(R.id.imgAudioArtwork)
        progressLoading = findViewById(R.id.progressLoading)
        btnAudioMode = findViewById(R.id.btnAudioMode)
        btnFullscreen = findViewById(R.id.btnFullscreen)
        sponsorUndoBar = findViewById(R.id.sponsorUndoBar)
        txtSponsorInfo = findViewById(R.id.txtSponsorInfo)
        btnSponsorUndo = findViewById(R.id.btnSponsorUndo)
        controlsBlock = findViewById(R.id.controlsBlock)
        txtNowTitle = findViewById(R.id.txtNowTitle)
        txtNowChannel = findViewById(R.id.txtNowChannel)
        btnSaveHeart = findViewById(R.id.btnSaveHeart)
        btnSpeed = findViewById(R.id.btnSpeed)
        txtTimeCur = findViewById(R.id.txtTimeCur)
        txtTimeDur = findViewById(R.id.txtTimeDur)
        seekBar = findViewById(R.id.seekBar)
        btnShuffle = findViewById(R.id.btnShuffle)
        btnPrev = findViewById(R.id.btnPrev)
        btnPlayPause = findViewById(R.id.btnPlayPause)
        btnNext = findViewById(R.id.btnNext)
        btnRepeat = findViewById(R.id.btnRepeat)

        browserPanel = findViewById(R.id.browserPanel)
        tabHome = findViewById(R.id.tabHome)
        tabPlaylists = findViewById(R.id.tabPlaylists)
        tabQueue = findViewById(R.id.tabQueue)
        tabSettings = findViewById(R.id.tabSettings)
        searchRow = findViewById(R.id.searchRow)
        editSearch = findViewById(R.id.editSearch)
        btnVoiceSearch = findViewById(R.id.btnVoiceSearch)
        btnSearchGo = findViewById(R.id.btnSearchGo)
        chipsScroll = findViewById(R.id.chipsScroll)
        chipsContainer = findViewById(R.id.chipsContainer)
        playlistActionsRow = findViewById(R.id.playlistActionsRow)
        btnPlayAll = findViewById(R.id.btnPlayAll)
        btnImportPl = findViewById(R.id.btnImportPl)
        btnNewPl = findViewById(R.id.btnNewPl)
        listWrapper = findViewById(R.id.listWrapper)
        recyclerTracks = findViewById(R.id.recyclerTracks)
        progressList = findViewById(R.id.progressList)
        txtEmpty = findViewById(R.id.txtEmpty)

        settingsPanel = findViewById(R.id.settingsPanel)
        txtAccountStatus = findViewById(R.id.txtAccountStatus)
        btnGoogleAuth = findViewById(R.id.btnGoogleAuth)
        chkSponsorBlock = findViewById(R.id.chkSponsorBlock)
        chkKeepScreenOn = findViewById(R.id.chkKeepScreenOn)
        chkAudioOnly = findViewById(R.id.chkAudioOnly)
        btnClearCache = findViewById(R.id.btnClearCache)
        txtAppVersion = findViewById(R.id.txtAppVersion)

        adapter = TrackAdapter(
            onTapTrack = { track, pos -> handleTapTrack(track, pos) },
            onActionTrack = { track, pos -> handleActionTrack(track, pos) }
        )
        recyclerTracks.layoutManager = LinearLayoutManager(this)
        recyclerTracks.adapter = adapter
    }

    private fun setupListeners() {
        btnPlayPause.setOnClickListener { player.togglePlayPause() }
        btnNext.setOnClickListener { player.playNext() }
        btnPrev.setOnClickListener { player.playPrevious() }
        btnShuffle.setOnClickListener { player.toggleShuffle() }
        btnRepeat.setOnClickListener { player.cycleRepeatMode() }
        btnSaveHeart.setOnClickListener { player.toggleSaveCurrentTrack() }
        btnSponsorUndo.setOnClickListener { player.undoLastSponsorSkip() }

        btnAudioMode.setOnClickListener {
            settings.audioOnlyMode = !settings.audioOnlyMode
            chkAudioOnly.isChecked = settings.audioOnlyMode
            renderPlayerState()
        }

        btnFullscreen.setOnClickListener { toggleFullscreen() }

        btnSpeed.setOnClickListener {
            val speeds = listOf(0.75, 1.0, 1.25, 1.5, 1.75, 2.0)
            val idx = speeds.indexOfFirst { kotlin.math.abs(it - settings.playbackSpeed) < 0.05 }
            val next = speeds[(idx + 1) % speeds.size]
            player.setSpeed(next)
            showToast("ความเร็วการเล่น: ${String.format(Locale.US, "%.2gx", next)}")
        }

        seekBar.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(sb: SeekBar?, progress: Int, fromUser: Boolean) {
                if (fromUser && player.duration > 0) {
                    val target = (progress / 1000.0) * player.duration
                    txtTimeCur.text = formatTime(target)
                }
            }

            override fun onStartTrackingTouch(sb: SeekBar?) {
                isSeeking = true
            }

            override fun onStopTrackingTouch(sb: SeekBar?) {
                isSeeking = false
                if (player.duration > 0 && sb != null) {
                    player.seek((sb.progress / 1000.0) * player.duration)
                }
            }
        })

        tabHome.setOnClickListener { switchTab(Tab.HOME) }
        tabPlaylists.setOnClickListener { switchTab(Tab.PLAYLISTS) }
        tabQueue.setOnClickListener { switchTab(Tab.QUEUE) }
        tabSettings.setOnClickListener { switchTab(Tab.SETTINGS) }

        btnSearchGo.setOnClickListener { submitSearch(editSearch.text.toString()) }
        editSearch.setOnEditorActionListener { _, actionId, event ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH || event?.keyCode == KeyEvent.KEYCODE_ENTER) {
                submitSearch(editSearch.text.toString())
                true
            } else {
                false
            }
        }

        btnVoiceSearch.setOnClickListener {
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "th-TH")
                putExtra(RecognizerIntent.EXTRA_PROMPT, "พูดชื่อเพลงหรือศิลปินที่ต้องการฟัง...")
            }
            runCatching { voiceLauncher.launch(intent) }.onFailure {
                showToast("จอรถเครื่องนี้ไม่มีระบบค้นหาด้วยเสียง Google")
            }
        }

        btnPlayAll.setOnClickListener { player.playPlaylist(library.activePlaylist, 0) }
        btnNewPl.setOnClickListener { showCreatePlaylistDialog() }
        btnImportPl.setOnClickListener { showImportYouTubePlaylistDialog() }

        chkSponsorBlock.isChecked = settings.sponsorBlockEnabled
        chkSponsorBlock.setOnCheckedChangeListener { _, checked ->
            settings.sponsorBlockEnabled = checked
        }

        chkKeepScreenOn.isChecked = settings.keepScreenOn
        chkKeepScreenOn.setOnCheckedChangeListener { _, checked ->
            settings.keepScreenOn = checked
            applyKeepScreenOn()
        }

        chkAudioOnly.isChecked = settings.audioOnlyMode
        chkAudioOnly.setOnCheckedChangeListener { _, checked ->
            settings.audioOnlyMode = checked
            renderPlayerState()
        }

        btnGoogleAuth.setOnClickListener {
            if (YouTubeAuthService.isSignedIn) {
                AlertDialog.Builder(this)
                    .setTitle("ออกจากระบบ YouTube?")
                    .setPositiveButton("ออกจากระบบ") { _, _ ->
                        YouTubeAuthService.signOut()
                        refreshAccountUI()
                        rebuildChips()
                        showToast("ออกจากระบบแล้ว")
                    }
                    .setNegativeButton("ยกเลิก", null)
                    .show()
            } else {
                loginLauncher.launch(Intent(this, GoogleLoginActivity::class.java))
            }
        }

        btnClearCache.setOnClickListener {
            player.engine.clearCache()
            showToast("ล้างแคชเรียบร้อยแล้ว")
        }
    }

    private fun toggleFullscreen() {
        isFullscreen = !isFullscreen
        browserPanel.visibility = if (isFullscreen) View.GONE else View.VISIBLE
        controlsBlock.visibility = if (isFullscreen) View.GONE else View.VISIBLE
        btnFullscreen.text = if (isFullscreen) "✕ ย่อจอ" else "⛶ เต็มจอ"

        val lp = playerPanel.layoutParams as LinearLayout.LayoutParams
        val stageLp = mediaStageContainer.layoutParams as LinearLayout.LayoutParams
        if (isFullscreen) {
            lp.width = ViewGroup.LayoutParams.MATCH_PARENT
            lp.height = ViewGroup.LayoutParams.MATCH_PARENT
            lp.weight = 1f
            playerPanel.setPadding(0, 0, 0, 0)
            stageLp.height = ViewGroup.LayoutParams.MATCH_PARENT
            stageLp.weight = 1f
        } else {
            val isLand = resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
            val pad = (10 * resources.displayMetrics.density).toInt()
            playerPanel.setPadding(pad, pad, pad, pad)
            if (isLand) {
                lp.width = 0
                lp.height = ViewGroup.LayoutParams.MATCH_PARENT
                lp.weight = 52f
                stageLp.height = 0
                stageLp.weight = 1f
            } else {
                lp.width = ViewGroup.LayoutParams.MATCH_PARENT
                lp.height = ViewGroup.LayoutParams.WRAP_CONTENT
                lp.weight = 0f
                stageLp.height = (210 * resources.displayMetrics.density).toInt()
                stageLp.weight = 0f
            }
        }
        playerPanel.layoutParams = lp
        mediaStageContainer.layoutParams = stageLp

        val controller = WindowCompat.getInsetsController(window, window.decorView)
        if (isFullscreen) {
            controller.hide(WindowInsetsCompat.Type.systemBars())
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        } else {
            controller.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    private fun switchTab(tab: Tab) {
        activeTab = tab
        tabHome.setBackgroundResource(if (tab == Tab.HOME) R.drawable.bg_pill_crimson else R.drawable.bg_pill)
        tabPlaylists.setBackgroundResource(if (tab == Tab.PLAYLISTS) R.drawable.bg_pill_crimson else R.drawable.bg_pill)
        tabQueue.setBackgroundResource(if (tab == Tab.QUEUE) R.drawable.bg_pill_crimson else R.drawable.bg_pill)
        tabSettings.setBackgroundResource(if (tab == Tab.SETTINGS) R.drawable.bg_pill_crimson else R.drawable.bg_pill)

        searchRow.visibility = if (tab == Tab.HOME) View.VISIBLE else View.GONE
        chipsScroll.visibility = if (tab == Tab.HOME || tab == Tab.PLAYLISTS) View.VISIBLE else View.GONE
        playlistActionsRow.visibility = if (tab == Tab.PLAYLISTS) View.VISIBLE else View.GONE
        listWrapper.visibility = if (tab == Tab.SETTINGS) View.GONE else View.VISIBLE
        settingsPanel.visibility = if (tab == Tab.SETTINGS) View.VISIBLE else View.GONE

        rebuildChips()
        renderCurrentTab()
    }

    private fun rebuildChips() {
        chipsContainer.removeAllViews()
        val density = resources.displayMetrics.density
        val padH = (12 * density).toInt()
        val padV = (7 * density).toInt()
        val marginEnd = (7 * density).toInt()

        if (activeTab == Tab.HOME) {
            val cats = MusicCategory.categories(YouTubeAuthService.isSignedIn)
            for (cat in cats) {
                val active = !isSearchMode && selectedCategory.id == cat.id
                val tv = TextView(this).apply {
                    text = cat.title
                    textSize = 12.5f
                    setPadding(padH, padV, padH, padV)
                    setTextColor(if (active) Color.BLACK else Color.WHITE)
                    setBackgroundResource(if (active) R.drawable.bg_pill_white else R.drawable.bg_pill)
                    layoutParams = LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT
                    ).apply { rightMargin = marginEnd }
                    setOnClickListener {
                        selectedCategory = cat
                        isSearchMode = false
                        activeQuery = ""
                        editSearch.setText("")
                        rebuildChips()
                        loadHomeFeed()
                    }
                }
                chipsContainer.addView(tv)
            }
        } else if (activeTab == Tab.PLAYLISTS) {
            for (pl in library.playlists) {
                val selected = pl.id == library.activePlaylist.id
                val tv = TextView(this).apply {
                    text = "${pl.name} (${pl.tracks.size})"
                    textSize = 12.5f
                    setPadding(padH, padV, padH, padV)
                    setTextColor(Color.WHITE)
                    setBackgroundResource(if (selected) R.drawable.bg_pill_crimson else R.drawable.bg_pill)
                    layoutParams = LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT
                    ).apply { rightMargin = marginEnd }
                    setOnClickListener {
                        library.selectPlaylist(pl.id)
                        rebuildChips()
                        renderCurrentTab()
                    }
                }
                chipsContainer.addView(tv)
            }
        }
    }

    private fun renderCurrentTab() {
        val curId = player.currentTrack?.id
        when (activeTab) {
            Tab.HOME -> {
                adapter.submit(homeTracks, curId, TrackAdapter.ActionStyle.ENQUEUE)
                txtEmpty.visibility = if (homeTracks.isEmpty() && progressList.visibility != View.VISIBLE) View.VISIBLE else View.GONE
                if (homeTracks.isEmpty()) {
                    if (!isSearchMode && !YouTubeAuthService.isSignedIn) {
                        txtEmpty.text = "แตะที่นี่เพื่อเข้าสู่ระบบบัญชี Google / YouTube\nเพื่อดึงเพลง วิดีโอ การติดตาม และเพลย์ลิสต์ของคุณ"
                        txtEmpty.setOnClickListener {
                            loginLauncher.launch(Intent(this, GoogleLoginActivity::class.java))
                        }
                    } else {
                        txtEmpty.text = "ไม่พบรายการเพลง — ลองค้นหาหรือเปลี่ยนหมวด"
                        txtEmpty.setOnClickListener(null)
                    }
                }
            }
            Tab.PLAYLISTS -> {
                val list = library.activePlaylist.tracks
                adapter.submit(list, curId, TrackAdapter.ActionStyle.REMOVE)
                txtEmpty.visibility = if (list.isEmpty()) View.VISIBLE else View.GONE
                txtEmpty.text = "ยังไม่มีเพลงใน \"${library.activePlaylist.name}\"\nกดปุ่มหัวใจ ♥ หรือนำเข้าลิงก์เพลย์ลิสต์ YouTube"
            }
            Tab.QUEUE -> {
                val list = player.upNextQueue
                adapter.submit(list, curId, TrackAdapter.ActionStyle.REMOVE)
                txtEmpty.visibility = if (list.isEmpty()) View.VISIBLE else View.GONE
                txtEmpty.text = "ยังไม่มีเพลงในคิวถัดไป\nเปิดเพลงใดก็ได้ ระบบจะจัดคิวเพลงต่อเนื่องให้อัตโนมัติ"
            }
            Tab.SETTINGS -> {
                refreshAccountUI()
            }
        }
    }

    private fun renderPlayerState() {
        val cur = player.currentTrack
        txtNowTitle.text = cur?.title ?: "KONG_TUBE Car — แตะเลือกเพลง"
        txtNowChannel.text = cur?.channel?.ifEmpty { "YouTube" } ?: "พร้อมเล่นเพลงและวิดีโอไร้โฆษณา"
        btnPlayPause.text = if (player.isPlaying) "⏸" else "▶"
        progressLoading.visibility = if (player.isLoading) View.VISIBLE else View.GONE

        val audioOnly = settings.audioOnlyMode
        btnAudioMode.text = if (audioOnly) "🎧 ฟังเสียง" else "📺 วิดีโอ"
        imgAudioArtwork.visibility = if (audioOnly) View.VISIBLE else View.GONE
        if (audioOnly && player.currentArtwork != null) {
            imgAudioArtwork.setImageBitmap(player.currentArtwork)
        }

        val saved = cur != null && library.isSaved(cur.id)
        btnSaveHeart.text = if (saved) "♥" else "♡"
        btnSpeed.text = String.format(Locale.US, "%.2gx", settings.playbackSpeed)

        btnShuffle.setBackgroundResource(if (settings.shuffleEnabled) R.drawable.bg_pill_crimson else R.drawable.bg_pill)
        btnRepeat.text = when (settings.repeatMode) {
            RepeatMode.OFF -> "🔁"
            RepeatMode.ALL -> "🔁"
            RepeatMode.ONE -> "🔂"
        }
        btnRepeat.setBackgroundResource(
            if (settings.repeatMode == RepeatMode.OFF) R.drawable.bg_pill else R.drawable.bg_pill_crimson
        )

        if (!isSeeking) {
            val dur = player.duration
            val pos = player.currentTime
            txtTimeCur.text = formatTime(pos)
            txtTimeDur.text = if (cur?.isLive == true) "LIVE" else formatTime(dur)
            seekBar.progress = if (dur > 0) ((pos / dur) * 1000.0).toInt().coerceIn(0, 1000) else 0
        }

        val skipped = player.lastSkippedSegment
        if (skipped != null) {
            sponsorUndoBar.visibility = View.VISIBLE
            txtSponsorInfo.text = "⚡ ข้าม${skipped.thaiLabel}แล้ว"
        } else {
            sponsorUndoBar.visibility = View.GONE
        }

        tabQueue.text = if (player.upNextQueue.isEmpty()) "คิวเพลง" else "คิว (${player.upNextQueue.size})"
        adapter.setActiveId(cur?.id)
        if (activeTab == Tab.QUEUE) {
            adapter.submit(player.upNextQueue, cur?.id, TrackAdapter.ActionStyle.REMOVE)
        }
    }

    private fun handleTapTrack(track: VideoTrack, position: Int) {
        when (activeTab) {
            Tab.HOME -> player.playTrack(track)
            Tab.PLAYLISTS -> player.playPlaylist(library.activePlaylist, position)
            Tab.QUEUE -> player.playFromQueue(track)
            Tab.SETTINGS -> {}
        }
    }

    private fun handleActionTrack(track: VideoTrack, position: Int) {
        when (activeTab) {
            Tab.HOME -> player.enqueueNext(track)
            Tab.PLAYLISTS -> {
                library.removeTrackFromActive(track.id)
                renderCurrentTab()
            }
            Tab.QUEUE -> {
                if (position in player.upNextQueue.indices) {
                    player.upNextQueue.removeAt(position)
                    renderCurrentTab()
                    renderPlayerState()
                }
            }
            Tab.SETTINGS -> {}
        }
    }

    private fun submitSearch(raw: String) {
        hideKeyboard()
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) {
            isSearchMode = false
            activeQuery = ""
            rebuildChips()
            loadHomeFeed()
            return
        }
        val lower = trimmed.lowercase()
        if (lower.contains("youtube.com/") || lower.contains("youtu.be/")) {
            val pid = YouTubeSearchService.extractPlaylistId(trimmed)
            if (pid != null) {
                val vid = YouTubeSearchService.extractVideoId(trimmed)
                player.playYouTubePlaylist(pid, startVideoId = vid)
                return
            }
            val vid = YouTubeSearchService.extractVideoId(trimmed)
            if (vid != null) {
                player.playTrack(VideoTrack(vid, "YouTube Video", "YouTube"))
                return
            }
        }
        isSearchMode = true
        activeQuery = trimmed
        rebuildChips()
        loadHomeFeed()
    }

    private fun loadHomeFeed() {
        feedJob?.cancel()
        progressList.visibility = View.VISIBLE
        txtEmpty.visibility = View.GONE
        feedJob = uiScope.launch {
            val result = runCatching {
                if (isSearchMode) {
                    YouTubeSearchService.search(activeQuery)
                } else {
                    when (selectedCategory.type) {
                        MusicCategory.Type.FOR_YOU -> {
                            if (YouTubeAuthService.isSignedIn) {
                                val f = YouTubeSearchService.fetchBrowseFeed("FEwhat_to_watch")
                                if (f.isNotEmpty()) f else YouTubeSearchService.fetchLocalPersonalizedFeed(library.recentTracks)
                            } else {
                                YouTubeSearchService.fetchLocalPersonalizedFeed(library.recentTracks)
                            }
                        }
                        MusicCategory.Type.YT_SUBS ->
                            if (YouTubeAuthService.isSignedIn) YouTubeSearchService.fetchBrowseFeed("FEsubscriptions") else emptyList()
                        MusicCategory.Type.YT_LIBRARY ->
                            if (YouTubeAuthService.isSignedIn) YouTubeSearchService.fetchBrowseFeed("FElibrary") else emptyList()
                        MusicCategory.Type.YT_LIKED ->
                            if (YouTubeAuthService.isSignedIn) YouTubeSearchService.fetchBrowseFeed("VLLL") else emptyList()
                        MusicCategory.Type.YT_HISTORY ->
                            if (YouTubeAuthService.isSignedIn) YouTubeSearchService.fetchBrowseFeed("FEhistory") else emptyList()
                        MusicCategory.Type.YT_WATCH_LATER ->
                            if (YouTubeAuthService.isSignedIn) YouTubeSearchService.fetchBrowseFeed("VLWL") else emptyList()
                    }
                }
            }.getOrElse {
                showToast("โหลดรายการไม่สำเร็จ กรุณาเช็กอินเทอร์เน็ต")
                emptyList()
            }
            progressList.visibility = View.GONE
            homeTracks = result
            if (activeTab == Tab.HOME) renderCurrentTab()
        }
    }

    private fun showCreatePlaylistDialog() {
        val input = EditText(this).apply { hint = "ชื่อเพลย์ลิสต์ (เช่น เพลงขับรถ)" }
        AlertDialog.Builder(this)
            .setTitle("สร้างเพลย์ลิสต์ใหม่")
            .setView(input)
            .setPositiveButton("สร้าง") { _, _ ->
                library.createPlaylist(input.text.toString())
                rebuildChips()
                renderCurrentTab()
            }
            .setNegativeButton("ยกเลิก", null)
            .show()
    }

    private fun showImportYouTubePlaylistDialog() {
        val input = EditText(this).apply { hint = "วางลิงก์เพลย์ลิสต์ YouTube" }
        AlertDialog.Builder(this)
            .setTitle("นำเข้าเพลย์ลิสต์ YouTube")
            .setView(input)
            .setPositiveButton("นำเข้า") { _, _ ->
                val pid = YouTubeSearchService.extractPlaylistId(input.text.toString())
                if (pid == null) {
                    showToast("ลิงก์เพลย์ลิสต์ไม่ถูกต้อง")
                    return@setPositiveButton
                }
                showToast("กำลังดึงรายการเพลง...")
                uiScope.launch {
                    val (title, list) = YouTubeSearchService.fetchPlaylistTracks(pid)
                    if (list.isEmpty()) {
                        showToast("ดึงเพลงไม่สำเร็จ (อาจตั้งเป็น Private)")
                    } else {
                        library.createPlaylist(title, list)
                        rebuildChips()
                        renderCurrentTab()
                        showToast("นำเข้า \"$title\" (${list.size} เพลง) แล้ว!")
                    }
                }
            }
            .setNegativeButton("ยกเลิก", null)
            .show()
    }

    private fun refreshAccountUI() {
        if (YouTubeAuthService.isSignedIn) {
            val name = YouTubeAuthService.accountName.ifEmpty { "บัญชี YouTube" }
            txtAccountStatus.text = "เชื่อมต่อแล้ว: $name"
            btnGoogleAuth.text = "ออกจากระบบบัญชี Google / YouTube"
            btnGoogleAuth.setBackgroundResource(R.drawable.bg_pill)
        } else {
            txtAccountStatus.text = "บัญชี Google / YouTube: ยังไม่ได้เข้าสู่ระบบ"
            btnGoogleAuth.text = "เข้าสู่ระบบบัญชี Google / YouTube"
            btnGoogleAuth.setBackgroundResource(R.drawable.bg_pill_crimson)
        }
    }

    private fun applyKeepScreenOn() {
        if (settings.keepScreenOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    private fun requestNotifPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
    }

    private fun hideKeyboard() {
        val imm = getSystemService(INPUT_METHOD_SERVICE) as? InputMethodManager
        currentFocus?.let { imm?.hideSoftInputFromWindow(it.windowToken, 0) }
    }

    private fun formatTime(sec: Double): String {
        if (!sec.isFinite() || sec < 0) return "0:00"
        val total = sec.toInt()
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
        else String.format(Locale.US, "%d:%02d", m, s)
    }

    private fun showToast(msg: String) {
        Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
    }
}
