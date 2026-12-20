package com.kongtube.car.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.util.LruCache
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.TextView
import androidx.recyclerview.widget.RecyclerView
import com.kongtube.car.R
import com.kongtube.car.core.VideoTrack
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.URL

class TrackAdapter(
    private val onTapTrack: (VideoTrack, Int) -> Unit,
    private val onActionTrack: (VideoTrack, Int) -> Unit
) : RecyclerView.Adapter<TrackAdapter.VH>() {

    enum class ActionStyle { ENQUEUE, REMOVE }

    private val items = mutableListOf<VideoTrack>()
    private var currentTrackId: String? = null
    private var actionStyle: ActionStyle = ActionStyle.ENQUEUE
    private val ioScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    companion object {
        private val thumbCache = LruCache<String, Bitmap>(80)
    }

    fun submit(list: List<VideoTrack>, activeId: String?, style: ActionStyle) {
        items.clear()
        items.addAll(list)
        currentTrackId = activeId
        actionStyle = style
        notifyDataSetChanged()
    }

    fun setActiveId(activeId: String?) {
        if (currentTrackId == activeId) return
        currentTrackId = activeId
        notifyDataSetChanged()
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
        val view = LayoutInflater.from(parent.context).inflate(R.layout.item_track, parent, false)
        return VH(view)
    }

    override fun getItemCount(): Int = items.size

    override fun onBindViewHolder(holder: VH, position: Int) {
        val item = items[position]
        val isActive = !item.isPlaylist && item.id == currentTrackId

        holder.txtTitle.text = item.title
        holder.txtTitle.setTextColor(if (isActive) Color.parseColor("#F9243C") else Color.WHITE)
        holder.txtChannel.text = item.channel.ifEmpty { if (item.isPlaylist) "YouTube Playlist" else "YouTube" }

        if (item.durationText.isNotEmpty()) {
            holder.txtDuration.visibility = View.VISIBLE
            holder.txtDuration.text = item.durationText
            holder.txtDuration.setBackgroundColor(
                if (item.isLive) Color.parseColor("#F9243C") else Color.parseColor("#CC000000")
            )
        } else {
            holder.txtDuration.visibility = View.GONE
        }

        if (item.isPlaylist && actionStyle == ActionStyle.ENQUEUE) {
            holder.btnAction.visibility = View.GONE
        } else {
            holder.btnAction.visibility = View.VISIBLE
            holder.btnAction.text = if (actionStyle == ActionStyle.REMOVE) "✕" else "＋"
        }

        holder.itemView.setOnClickListener { onTapTrack(item, holder.bindingAdapterPosition) }
        holder.btnAction.setOnClickListener { onActionTrack(item, holder.bindingAdapterPosition) }

        val url = item.thumbnailUrl
        holder.imgThumb.tag = url
        holder.imgThumb.setImageBitmap(null)
        if (url.isNotEmpty()) {
            val cached = thumbCache.get(url)
            if (cached != null) {
                holder.imgThumb.setImageBitmap(cached)
            } else {
                ioScope.launch {
                    val bmp = withContext(Dispatchers.IO) {
                        runCatching {
                            URL(url).openStream().use { BitmapFactory.decodeStream(it) }
                        }.getOrNull()
                    }
                    if (bmp != null) {
                        thumbCache.put(url, bmp)
                        if (holder.imgThumb.tag == url) {
                            holder.imgThumb.setImageBitmap(bmp)
                        }
                    }
                }
            }
        }
    }

    class VH(v: View) : RecyclerView.ViewHolder(v) {
        val imgThumb: ImageView = v.findViewById(R.id.imgThumb)
        val txtDuration: TextView = v.findViewById(R.id.txtDuration)
        val txtTitle: TextView = v.findViewById(R.id.txtTitle)
        val txtChannel: TextView = v.findViewById(R.id.txtChannel)
        val btnAction: TextView = v.findViewById(R.id.btnRowAction)
    }
}
