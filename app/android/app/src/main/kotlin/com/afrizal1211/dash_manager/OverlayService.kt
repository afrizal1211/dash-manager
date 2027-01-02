package com.afrizal1211.dash_manager

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.WindowInsets
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * The floating gaming overlay: Default, RTSS and Chart styles drawn by one
 * foreground service with plain views over other apps.
 *
 * The numbers come from the daemon over its socket, the same way the Flutter
 * UI gets them, so neither this service nor the app ever needs root. The
 * service reports its real state ([runningService], [windowAttached]) instead
 * of trusting the saved switch: a disabled or dead service can never leave
 * the UI claiming the pill is on, and a sticky system restart never revives
 * a pill the user turned off.
 */
class OverlayService : Service() {
    companion object {
        const val ACTION_START = "com.afrizal1211.dashmanager.OVERLAY_START"
        const val ACTION_STOP = "com.afrizal1211.dashmanager.OVERLAY_STOP"
        const val ACTION_SET_VISIBLE = "com.afrizal1211.dashmanager.OVERLAY_SET_VISIBLE"

        /** Legacy metric keys, kept for channel backward compatibility. */
        val ALL_METRICS: List<String> = listOf("fps", "cpu", "gpu", "temp", "battery")

        private const val CHANNEL_ID = "overlay"
        private const val NOTIFICATION_ID = 41

        /**
         * Whether this service instance exists right now. Set in [onCreate],
         * cleared in [onDestroy]; the single source of truth for "running".
         */
        @Volatile
        var runningService: Boolean = false
            private set

        /** Whether the overlay window is currently attached to the window manager. */
        @Volatile
        var windowAttached: Boolean = false
            private set

        /** Temporary hide (not persisted): the window stays attached but GONE. */
        @Volatile
        var tempHidden: Boolean = false

        fun isRunning(): Boolean = runningService

        fun isWindowAttached(): Boolean = windowAttached

        /** Whether the system will let this app draw over other apps. */
        fun canDraw(context: Context): Boolean = Settings.canDrawOverlays(context)

        /** Whether the user preference says the overlay should run. */
        fun isEnabled(context: Context): Boolean =
            context.getSharedPreferences("dash_manager", Context.MODE_PRIVATE)
                .getBoolean("overlay_enabled", false)

        fun remember(context: Context, enabled: Boolean) {
            context.getSharedPreferences("dash_manager", Context.MODE_PRIVATE)
                .edit().putBoolean("overlay_enabled", enabled).apply()
        }

        fun loadConfig(context: Context): OverlayConfig = OverlayConfigStore.load(context)

        fun saveConfig(context: Context, config: OverlayConfig) {
            OverlayConfigStore.save(context, config)
        }

        /** Legacy coarse metrics for this config (older builds/channels). */
        fun selectedMetrics(context: Context): Set<String> =
            OverlayConfig.toLegacy(loadConfig(context))

        fun defaultMetrics(): Set<String> = ALL_METRICS.toSet()

        fun rememberMetrics(context: Context, metrics: Set<String>) {
            val current = loadConfig(context)
            val migrated = OverlayConfig.fromLegacy(metrics).copy(
                style = current.style,
                showFrameTime = current.showFrameTime,
                showApi = current.showApi,
                showAvgFps = current.showAvgFps,
                fpsColor = current.fpsColor,
                frameColor = current.frameColor,
                textScalePercent = current.textScalePercent,
                backgroundOpacityPercent = current.backgroundOpacityPercent,
                intervalMs = current.intervalMs,
                chartSeconds = current.chartSeconds,
                position = current.position,
                posXpx = current.posXpx,
                posYpx = current.posYpx,
                expanded = current.expanded,
            )
            saveConfig(context, migrated)
        }

        /**
         * Start or stop the service to match [enabled].
         * @return true when the start/stop request was dispatched.
         */
        fun apply(context: Context, enabled: Boolean): Boolean {
            val intent = Intent(context, OverlayService::class.java).setAction(
                if (enabled) ACTION_START else ACTION_STOP,
            )
            return try {
                if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (error: Exception) {
                false
            }
        }

        /** Temporarily hide or show the window without stopping the service. */
        fun setTemporarilyHidden(context: Context, hidden: Boolean): Boolean {
            if (!isRunning() || !isEnabled(context)) return false
            tempHidden = hidden
            val intent = Intent(context, OverlayService::class.java)
                .setAction(ACTION_SET_VISIBLE)
                .putExtra("visible", !hidden)
            return try {
                context.startService(intent)
                true
            } catch (error: Exception) {
                // The flag above is read again on the next sample tick, so a
                // refused wake-up intent only delays the change by one tick.
                true
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var window: WindowManager? = null
    private var root: LinearLayout? = null
    private var rootParams: WindowManager.LayoutParams? = null
    private var compactView: TextView? = null
    private var contentView: LinearLayout? = null
    private var chartView: ChartView? = null
    private var cpuGauge: GaugeView? = null
    private var gpuGauge: GaugeView? = null

    /** Segment key -> its value TextView, updated in place every tick. */
    private val views = mutableMapOf<String, TextView>()

    /** Row key -> (container, segment keys); rows hide when fully unavailable. */
    private val rows = mutableMapOf<String, Pair<View, List<String>>>()
    private val alwaysShowRows = mutableSetOf("fps")

    /** Bounded FPS history for charts/averages; null entries are gaps. */
    private val history = OverlayHistory()
    private var frameExpiresMs: Long? = null

    private var currentConfig: OverlayConfig = OverlayConfig()
    private var running = false
    private var sampleInFlight = false
    private var lastTapMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        runningService = true
        createChannel()
        startForeground(NOTIFICATION_ID, buildNotification())
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                remember(this, false)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SET_VISIBLE -> {
                tempHidden = intent.getBooleanExtra("visible", true).not()
                refreshVisibility()
                return if (isEnabled(this)) START_STICKY else START_NOT_STICKY
            }
        }
        // A null intent is a sticky system restart. Only a pill the user
        // still wants may come back; anything else stays stopped instead of
        // resurrecting a window the UI reports as off.
        if (!isEnabled(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!canDraw(this)) {
            // Without the permission addView throws and the user sees nothing
            // but a crash: stop and leave the switch honest instead.
            remember(this, false)
            stopSelf()
            return START_NOT_STICKY
        }
        val config = loadConfig(this)
        if (!running) {
            running = true
            rebuild(config)
            handler.post(sample)
        } else if (config.hierarchySignature() != currentConfig.hierarchySignature()) {
            rebuild(config)
        } else {
            currentConfig = config
            applyPosition(config)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        runningService = false
        tempHidden = false
        windowAttached = false
        handler.removeCallbacks(sample)
        root?.let { view -> runCatching { window?.removeView(view) } }
        root = null
        views.clear()
        rows.clear()
        super.onDestroy()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Orientation change: presets recompute, custom positions re-clamp.
        applyPosition(currentConfig)
    }

    // ------------------------------------------------------------------ setup

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Performance overlay",
                NotificationManager.IMPORTANCE_LOW,
            ),
        )
    }

    private fun buildNotification(): Notification {
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("Dash Manager overlay")
            .setContentText("Showing performance while you use other apps")
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics,
    ).roundToInt()

    private fun parseColor(value: String, fallback: Int): Int =
        runCatching { Color.parseColor(value) }.getOrElse { fallback }

    private fun sp(value: Float): Float = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_SP,
        value * currentConfig.textScalePercent / 100f,
        resources.displayMetrics,
    )

    private fun textView(
        text: String,
        sizeSp: Float,
        color: Int,
        bold: Boolean = false,
    ): TextView = TextView(this).apply {
        this.text = text
        setTextSize(TypedValue.COMPLEX_UNIT_PX, sp(sizeSp))
        setTextColor(color)
        maxLines = 1
        if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        setPadding(0, 0, dp(6), 0)
    }

    private fun pillBackground(): GradientDrawable = GradientDrawable().apply {
        cornerRadius = dp(14).toFloat()
        setColor(Color.argb((currentConfig.backgroundOpacityPercent * 255 / 100f).roundToInt(), 0x12, 0x12, 0x1A))
        setStroke(dp(1), Color.parseColor("#4A4458"))
    }

    // ------------------------------------------------------------- positioning

    private fun windowType(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

    private fun safeArea(): Rect {
        val metrics = getSystemService(WindowManager::class.java).currentWindowMetrics
        val insets = metrics.windowInsets.getInsets(
            WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
        )
        return Rect(metrics.bounds).apply {
            inset(insets.left, insets.top, insets.right, insets.bottom)
        }
    }

    private fun clampedPosition(x: Int, y: Int): Pair<Int, Int> {
        val area = safeArea()
        return OverlayBounds.clamp(x, y, root?.width ?: 0, root?.height ?: 0, area.width(), area.height())
    }

    private fun newParams(cfg: OverlayConfig): WindowManager.LayoutParams =
        WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            windowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).also { applyGravity(it, cfg) }

    private fun applyGravity(
        params: WindowManager.LayoutParams,
        cfg: OverlayConfig,
    ) {
        val (side, top) = clampedPosition(dp(12), dp(8))
        val bottom = clampedPosition(0, dp(16)).second
        when (cfg.position) {
            "top_left" -> {
                params.gravity = Gravity.TOP or Gravity.START
                params.x = side
                params.y = top
            }
            "top_right" -> {
                params.gravity = Gravity.TOP or Gravity.END
                params.x = side
                params.y = top
            }
            "bottom_left" -> {
                params.gravity = Gravity.BOTTOM or Gravity.START
                params.x = side
                params.y = bottom
            }
            "bottom_right" -> {
                params.gravity = Gravity.BOTTOM or Gravity.END
                params.x = side
                params.y = bottom
            }
            "bottom_center" -> {
                params.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
                params.x = 0
                params.y = bottom
            }
            "custom" -> {
                val (x, y) = clampedPosition(cfg.posXpx, cfg.posYpx)
                params.gravity = Gravity.TOP or Gravity.LEFT
                params.x = x
                params.y = y
            }
            else -> { // top_center
                params.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                params.x = 0
                params.y = top
            }
        }
    }

    private fun applyPosition(cfg: OverlayConfig) {
        val view = root ?: return
        val params = rootParams ?: return
        applyGravity(params, cfg)
        if (windowAttached) {
            runCatching { window?.updateViewLayout(view, params) }
        }
    }

    // ------------------------------------------------------------------ build

    private fun rebuild(cfg: OverlayConfig) {
        currentConfig = cfg
        views.clear()
        rows.clear()
        chartView = null
        cpuGauge = null
        gpuGauge = null

        root?.let { view -> if (windowAttached) runCatching { window?.removeView(view) } }
        windowAttached = false

        val newRoot = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = pillBackground()
        }
        newRoot.addOnLayoutChangeListener { view, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
            if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) {
                view.post {
                    if (root === view && running) applyPosition(currentConfig)
                }
            }
        }
        compactView = textView("-- FPS", 12f, Color.WHITE, bold = true).apply {
            visibility = if (cfg.expanded) View.GONE else View.VISIBLE
        }
        newRoot.addView(compactView)
        contentView = when (cfg.style) {
            "rtss" -> buildRtss(cfg)
            "chart" -> buildChart(cfg)
            else -> buildDefault(cfg, includeFpsLine = true)
        }.apply { visibility = if (cfg.expanded) View.VISIBLE else View.GONE }
        newRoot.addView(contentView)
        newRoot.setOnTouchListener(DragListener(newRoot))

        root = newRoot
        rootParams = newParams(cfg)
        window = getSystemService(WindowManager::class.java)
        window?.addView(newRoot, rootParams)
        windowAttached = true
        refreshVisibility()
    }

    private fun refreshVisibility() {
        root?.visibility = if (tempHidden) View.GONE else View.VISIBLE
    }

    private fun applyExpandedVisibility() {
        val expanded = currentConfig.expanded
        compactView?.visibility = if (expanded) View.GONE else View.VISIBLE
        contentView?.visibility = if (expanded) View.VISIBLE else View.GONE
    }

    /** One labelled line of segments; segments are registered by key. */
    private fun makeRow(
        key: String,
        label: String?,
        labelColor: Int,
        segments: List<String>,
        colorFor: (String) -> Int,
        sizeFor: (String) -> Float = { 11f },
        labelWidthDp: Int = 34,
    ): LinearLayout {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        if (label != null) {
            val labelView = textView(label, 11f, labelColor, bold = true)
            labelView.layoutParams = LinearLayout.LayoutParams(
                dp((labelWidthDp * currentConfig.textScalePercent / 100f).roundToInt()), WRAP(),
            )
            row.addView(labelView)
        }
        for (segment in segments) {
            val view = textView("--", sizeFor(segment), colorFor(segment),
                bold = segment == "fps")
            views[segment] = view
            row.addView(view)
        }
        rows[key] = row to segments
        return row
    }

    private fun WRAP(): Int = LinearLayout.LayoutParams.WRAP_CONTENT

    private val cyan = Color.parseColor("#7DD7FC")
    private val white = Color.parseColor("#F2F2F7")
    private val muted = Color.parseColor("#9B97AD")

    private fun fpsFamilySegments(cfg: OverlayConfig): List<String> {
        val segments = mutableListOf<String>()
        if (cfg.fpsEnabled) segments.add("fps")
        if (cfg.showApi) segments.add("api")
        if (cfg.showFrameTime) segments.add("frametime")
        if (cfg.showAvgFps) segments.add("avg")
        return segments
    }

    private fun fpsColorFor(cfg: OverlayConfig): (String) -> Int = { segment ->
        when (segment) {
            "fps" -> parseColor(cfg.fpsColor, Color.parseColor("#4ADE80"))
            "frametime" -> parseColor(cfg.frameColor, Color.parseColor("#FFA940"))
            "api" -> muted
            else -> white
        }
    }

    private fun metricRow(
        cfg: OverlayConfig,
        rowKey: String,
        label: String,
        labelColor: Int,
        keys: List<String>,
    ): LinearLayout? {
        val present = keys.filter { it in cfg.metrics }
        if (present.isEmpty()) return null
        return makeRow(rowKey, label, labelColor, present, { white })
    }

    /** Style A: grouped lines, cyan labels, FPS first. */
    private fun buildDefault(cfg: OverlayConfig, includeFpsLine: Boolean): LinearLayout {
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        if (includeFpsLine && cfg.fpsEnabled) {
            column.addView(
                makeRow(
                    "fps", "FPS", cyan,
                    fpsFamilySegments(cfg),
                    fpsColorFor(cfg),
                    sizeFor = { segment -> if (segment == "fps") 13f else 11f },
                ),
            )
        }
        metricRow(cfg, "cpu", "CPU", cyan, listOf("cpu_temp", "cpu_util", "cpu_freq", "cpu_cluster"))
            ?.let(column::addView)
        metricRow(cfg, "gpu", "GPU", cyan, listOf("gpu_temp", "gpu_util", "gpu_freq"))
            ?.let(column::addView)
        metricRow(cfg, "npu", "NPU", cyan, listOf("npu_temp"))
            ?.let(column::addView)
        metricRow(cfg, "soc", "SOC", cyan, listOf("soc_temp", "hottest"))
            ?.let(column::addView)
        metricRow(
            cfg, "bat", "BAT", cyan,
            listOf("bat_temp", "bat_percent", "bat_power", "bat_current"),
        )?.let(column::addView)
        metricRow(cfg, "ram", "RAM", cyan, listOf("ram_used", "ram_avail", "ram_percent"))
            ?.let(column::addView)
        metricRow(cfg, "swap", "SWP", cyan, listOf("swap_used"))
            ?.let(column::addView)
        return column
    }

    /** Style B: RTSS-like aligned label/value rows. */
    private fun buildRtss(cfg: OverlayConfig): LinearLayout {
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        column.addView(
            textView("MT6991", 11f, white, bold = true).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                setPadding(0, 0, 0, dp(4))
            },
        )
        fun rtssRow(
            key: String,
            label: String,
            labelColor: Int,
            keys: List<String>,
            colorFor: (String) -> Int = { white },
        ) {
            val present = keys.filter { it in cfg.metrics || it in fpsFamilySegments(cfg) }
            if (present.isEmpty()) return
            column.addView(
                makeRow(key, label, labelColor, present, colorFor, labelWidthDp = 48),
            )
        }
        rtssRow("gpu", "GPU", Color.parseColor("#7CE38B"), listOf("gpu_temp", "gpu_util", "gpu_freq"))
        rtssRow("npu", "NPU", Color.parseColor("#C39BFF"), listOf("npu_temp"))
        rtssRow(
            "cpu", "CPU", Color.parseColor("#59BCFF"),
            listOf("cpu_temp", "cpu_util", "cpu_freq", "cpu_cluster"),
        )
        rtssRow("soc", "SOC", Color.parseColor("#59BCFF"), listOf("soc_temp", "hottest"))
        rtssRow(
            "bat", "BAT", Color.parseColor("#FFD166"),
            listOf("bat_temp", "bat_percent", "bat_power", "bat_current"),
        )
        rtssRow("ram", "RAM", Color.parseColor("#FF7AD9"), listOf("ram_used", "ram_avail", "ram_percent"))
        rtssRow("swap", "SWP", Color.parseColor("#FF7AD9"), listOf("swap_used"))
        if (cfg.fpsEnabled) {
            rtssRow(
                "fps", "FPS", Color.parseColor("#FF7A7A"),
                fpsFamilySegments(cfg),
                fpsColorFor(cfg),
            )
        }
        return column
    }

    /** Style C: FPS header, live chart, telemetry lines, CPU/GPU gauges. */
    private fun buildChart(cfg: OverlayConfig): LinearLayout {
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        if (cfg.fpsEnabled) {
            val fpsView = textView("-- FPS", 18f, parseColor(cfg.fpsColor, Color.GREEN), bold = true)
            views["fps"] = fpsView
            header.addView(fpsView)
        }
        val side = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val sideSegments = fpsFamilySegments(cfg).filter { it != "fps" }
        for (segment in sideSegments) {
            val view = textView("--", 11f, fpsColorFor(cfg)(segment))
            views[segment] = view
            side.addView(view)
        }
        if (sideSegments.isNotEmpty()) {
            rows["fps_side"] = side to sideSegments
            header.addView(side)
        }
        column.addView(header)

        chartView = ChartView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                dp(220), dp(56),
            ).apply { topMargin = dp(4); bottomMargin = dp(4) }
        }
        column.addView(chartView)

        // Reuse the Default telemetry lines under the chart.
        column.addView(buildDefault(cfg, includeFpsLine = false))

        val gauges = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        if ("cpu_util" in cfg.metrics) {
            cpuGauge = GaugeView(this, "CPU", Color.parseColor("#59BCFF"))
            rows["gauge_cpu"] = cpuGauge!! to listOf("cpu_util")
            gauges.addView(cpuGauge)
        }
        if ("gpu_util" in cfg.metrics) {
            gpuGauge = GaugeView(this, "GPU", Color.parseColor("#7CE38B"))
            rows["gauge_gpu"] = gpuGauge!! to listOf("gpu_util")
            gauges.addView(gpuGauge)
        }
        if (cpuGauge != null || gpuGauge != null) column.addView(gauges)
        return column
    }

    // ------------------------------------------------------------------ views

    /** A bounded FPS line chart; gaps (null samples) break the line. */
    private inner class ChartView(context: Context) : View(context) {
        private var data: List<Double?> = emptyList()
        private var ceiling: Int? = null
        private var lineColor: Int = Color.parseColor("#4ADE80")
        private val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeWidth = dp(2).toFloat()
            style = Paint.Style.STROKE
            strokeJoin = Paint.Join.ROUND
            strokeCap = Paint.Cap.ROUND
        }
        private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#554A63")
            strokeWidth = dp(1).toFloat()
        }
        private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = muted
            textSize = sp(11f)
            textAlign = Paint.Align.CENTER
        }

        fun setData(samples: List<Double?>, ceilingFps: Int?, color: Int) {
            data = samples
            ceiling = ceilingFps
            lineColor = color
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            val valid = data.filterNotNull()
            if (valid.size < 2) {
                canvas.drawText("Waiting for FPS…", w / 2, h / 2, textPaint)
                return
            }
            val maxY = maxOf((ceiling ?: 0).toDouble(), valid.maxOrNull() ?: 0.0, 60.0).toFloat()
            canvas.drawLine(0f, h - dp(1), w, h - dp(1), gridPaint)
            val ceilingValue = ceiling
            if (ceilingValue != null && ceilingValue > 0) {
                val y = h - (ceilingValue / maxY) * h
                canvas.drawLine(0f, y, w, y, gridPaint)
            }
            linePaint.color = lineColor
            val path = android.graphics.Path()
            var penDown = false
            data.forEachIndexed { index, sample ->
                if (sample == null) {
                    penDown = false
                    return@forEachIndexed
                }
                val x = if (data.size <= 1) w / 2 else index.toFloat() / (data.size - 1) * w
                val y = h - (sample.toFloat() / maxY) * h * 0.92f - dp(2)
                if (!penDown) {
                    path.moveTo(x, y)
                    penDown = true
                } else {
                    path.lineTo(x, y)
                }
            }
            canvas.drawPath(path, linePaint)
        }
    }

    /** Circular utilization gauge with the percentage in the middle. */
    private inner class GaugeView(
        context: Context,
        private val label: String,
        private val color: Int,
    ) : View(context) {
        private var percent: Int? = null
        private val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = dp(5).toFloat()
            color = Color.parseColor("#554A63")
        }
        private val arcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = dp(5).toFloat()
            strokeCap = Paint.Cap.ROUND
            this.color = color
        }
        private val valuePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = white
            textAlign = Paint.Align.CENTER
            textSize = sp(13f)
            isFakeBoldText = true
        }
        private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = muted
            textAlign = Paint.Align.CENTER
            textSize = sp(10f)
        }

        fun setPercent(value: Int?) {
            percent = value
            invalidate()
        }

        override fun onMeasure(widthSpec: Int, heightSpec: Int) {
            val scale = currentConfig.textScalePercent / 100f
            setMeasuredDimension(dp((64 * scale).roundToInt()), dp((72 * scale).roundToInt()))
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = width / 2f
            val radius = (width - dp(10)) / 2f
            val box = RectF(cx - radius, cy - radius, cx + radius, cy + radius)
            canvas.drawArc(box, 0f, 360f, false, trackPaint)
            val value = percent
            if (value != null) {
                canvas.drawArc(box, -90f, (value.coerceIn(0, 100) / 100f) * 360f, false, arcPaint)
                canvas.drawText("$value%", cx, cy + dp(4), valuePaint)
            }
            canvas.drawText(label, cx, height - dp(4).toFloat(), labelPaint)
        }
    }

    // --------------------------------------------------------------- dragging

    private inner class DragListener(private val host: View) : View.OnTouchListener {
        private var downRawX = 0f
        private var downRawY = 0f
        private var grabOffsetX = 0f
        private var grabOffsetY = 0f
        private var startLeft = 0
        private var startTop = 0
        private var converted = false
        private var moved = false

        override fun onTouch(view: View, event: MotionEvent): Boolean {
            val params = rootParams ?: return false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downRawX = event.rawX
                    downRawY = event.rawY
                    val location = IntArray(2)
                    host.getLocationOnScreen(location)
                    val area = safeArea()
                    startLeft = location[0] - area.left
                    startTop = location[1] - area.top
                    grabOffsetX = event.rawX - location[0]
                    grabOffsetY = event.rawY - location[1]
                    converted = false
                    moved = false
                    return true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downRawX
                    val dy = event.rawY - downRawY
                    if (!moved && abs(dx) + abs(dy) > dp(8)) moved = true
                    if (!moved) return true
                    if (!converted) {
                        params.gravity = Gravity.TOP or Gravity.LEFT
                        converted = true
                    }
                    val (x, y) = clampedPosition((startLeft + dx).roundToInt(), (startTop + dy).roundToInt())
                    params.x = x
                    params.y = y
                    runCatching { window?.updateViewLayout(host, params) }
                    return true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (!moved) {
                        onTap()
                        return true
                    }
                    snapToEdge(host, params)
                    val placed = currentConfig.copy(
                        position = "custom",
                        posXpx = params.x,
                        posYpx = params.y,
                    )
                    currentConfig = placed
                    saveConfig(this@OverlayService, placed)
                    return true
                }
            }
            return false
        }

        private fun snapToEdge(host: View, params: WindowManager.LayoutParams) {
            val area = safeArea()
            val width = host.width
            val height = host.height
            // Coordinates are relative to the window's inset parent.
            if (params.x < dp(28)) params.x = dp(8)
            if (params.x + width > area.width() - dp(28)) {
                params.x = (area.width() - width - dp(8)).coerceAtLeast(0)
            }
            if (params.y < dp(40)) params.y = dp(8)
            if (params.y + height > area.height() - dp(28)) {
                params.y = (area.height() - height - dp(8)).coerceAtLeast(0)
            }
            val (x, y) = clampedPosition(params.x, params.y)
            params.x = x
            params.y = y
            runCatching { window?.updateViewLayout(host, params) }
        }

        private fun onTap() {
            val now = System.currentTimeMillis()
            val isDoubleTap = now - lastTapMs in 1..350
            lastTapMs = now
            if (isDoubleTap) {
                openApp()
                return
            }
            val toggled = currentConfig.copy(expanded = !currentConfig.expanded)
            currentConfig = toggled
            saveConfig(this@OverlayService, toggled)
            applyExpandedVisibility()
            requestLayoutAfterToggle()
        }

        private fun requestLayoutAfterToggle() {
            // Position may need re-clamping after expand/collapse; the next
            // tick sees the same hierarchy signature (loading config now
            // matches currentConfig) and reapplies the position.
            rootParams?.let { params -> root?.let { runCatching { window?.updateViewLayout(it, params) } } }
        }

        private fun openApp() {
            val intent = Intent(this@OverlayService, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { startActivity(intent) }
        }
    }

    // ---------------------------------------------------------------- sampling

    private val sample = object : Runnable {
        override fun run() {
            if (!running) return
            val cfg = loadConfig(this@OverlayService)
            if (!isEnabled(this@OverlayService)) {
                stopSelf()
                return
            }
            if (cfg.hierarchySignature() != currentConfig.hierarchySignature()) {
                rebuild(cfg)
            } else if (
                cfg.position != currentConfig.position ||
                cfg.posXpx != currentConfig.posXpx ||
                cfg.posYpx != currentConfig.posYpx
            ) {
                // Position-only change (Settings or a drag): move, do not rebuild.
                val preserved = cfg
                currentConfig = preserved
                applyPosition(preserved)
            } else {
                currentConfig = cfg
            }
            refreshVisibility()

            val needFps = cfg.fpsEnabled || cfg.style == "chart"
            val needMetrics = cfg.expanded && cfg.metrics.isNotEmpty()
            if (frameExpiresMs?.let { android.os.SystemClock.elapsedRealtime() >= it } == true) {
                render("", "", cfg)
                frameExpiresMs = null
            }
            if ((needFps || needMetrics) && !sampleInFlight) {
                sampleInFlight = true
                Thread {
                    val metricsAnswer = if (needMetrics) DaemonChannel.exchange("GET metrics") else ""
                    val requestedAt = android.os.SystemClock.elapsedRealtime()
                    val fpsAnswer = if (needFps) DaemonChannel.exchange("GET fps.active") else ""
                    handler.post {
                        sampleInFlight = false
                        if (running && isEnabled(this@OverlayService) &&
                            cfg == loadConfig(this@OverlayService)
                        ) render(metricsAnswer, fpsAnswer, cfg,
                            android.os.SystemClock.elapsedRealtime() - requestedAt)
                    }
                }.start()
            } else if (!cfg.expanded && !needFps) {
                handler.post { render("", "", cfg) }
            }
            handler.postDelayed(this, cfg.intervalMs)
        }
    }

    private fun body(answer: String): JSONObject? {
        if (!answer.startsWith("OK ")) return null
        return runCatching { JSONObject(answer.substring(3)) }.getOrNull()
    }

    private fun intOrNull(obj: JSONObject?, key: String): Int? {
        if (obj == null || !obj.has(key) || obj.isNull(key)) return null
        return obj.optInt(key)
    }

    private fun longOrNull(obj: JSONObject?, key: String): Long? {
        if (obj == null || !obj.has(key) || obj.isNull(key)) return null
        return obj.optLong(key)
    }

    private fun doubleOrNull(obj: JSONObject?, key: String): Double? {
        if (obj == null || !obj.has(key) || obj.isNull(key)) return null
        return obj.optDouble(key)
    }

    private fun stringOrNull(obj: JSONObject?, key: String): String? {
        if (obj == null || !obj.has(key) || obj.isNull(key)) return null
        return obj.optString(key).takeIf { it.isNotBlank() }
    }

    private fun render(metricsAnswer: String, fpsAnswer: String, cfg: OverlayConfig, elapsedMs: Long = 0) {
        val metrics = body(metricsAnswer)
        val fps = body(fpsAnswer)
        refreshVisibility()

        val measurement = fps?.optJSONObject("measurement")
        val packageName = stringOrNull(measurement, "package")
        val source = stringOrNull(measurement, "source") ?: history.source
        val presentation = source == "surfaceflinger_presentation"
        val rate = if (presentation) OverlayFormat.presentationFps(
            source, stringOrNull(measurement, "status"), packageName,
            stringOrNull(measurement, "access"), measurement?.opt("fps") as? Number,
            measurement?.opt("meanPresentIntervalMs") as? Number,
            measurement?.opt("frameAgeMs") as? Number, elapsedMs,
        ) else OverlayFormat.foregroundFps(
            stringOrNull(measurement, "source"),
            stringOrNull(measurement, "status"),
            packageName,
            measurement?.opt("fps") as? Number,
            measurement?.opt("readAtUnixMs") as? Number,
        )?.toDouble()
        val interval = if (rate != null && presentation) doubleOrNull(measurement, "meanPresentIntervalMs") else null
        frameExpiresMs = if (rate != null && presentation) {
            android.os.SystemClock.elapsedRealtime() +
                (2000.0 - (doubleOrNull(measurement, "frameAgeMs") ?: 2000.0) - elapsedMs).toLong()
        } else null
        frameExpiresMs?.let { deadline ->
            handler.postDelayed({
                if (running && frameExpiresMs == deadline) {
                    render("", "", loadConfig(this@OverlayService))
                }
            }, (deadline - android.os.SystemClock.elapsedRealtime()).coerceAtLeast(0))
        }
        if (fpsAnswer.isNotEmpty() || cfg.style == "chart") {
            val capacity = ((cfg.chartSeconds * 1000L) / cfg.intervalMs).toInt().coerceIn(10, 240)
            history.add(packageName, source, rate, capacity, measurement != null)
        }
        val validHistory = history.samples.filterNotNull()
        val average = if (rate != null && validHistory.size >= 2) {
            validHistory.average()
        } else {
            null
        }
        val renderer = stringOrNull(fps, "renderer") ?: stringOrNull(fps, "api")

        val sourceLabel = when (source) {
            "surfaceflinger_presentation" -> "SF root"
            "fpsgo_scheduler" -> "FPSGO"
            else -> "unknown source"
        }
        val texts = formatSegments(metrics, rate, renderer, average, cfg, sourceLabel, interval)

        for ((key, view) in views) {
            view.text = texts[key] ?: "--"
            // API/frame/avg are optional annotations: when the daemon has no
            // reading for them they are hidden, never shown as a fake "--".
            view.visibility =
                if (texts[key] == null && key in setOf("api", "frametime", "avg")) {
                    View.GONE
                } else {
                    View.VISIBLE
                }
        }
        for ((rowKey, entry) in rows) {
            val (container, segments) = entry
            val anyAvailable = segments.any { texts[it] != null }
            container.visibility =
                if (anyAvailable || rowKey in alwaysShowRows) View.VISIBLE else View.GONE
        }
        chartView?.setData(
            history.samples.toList(),
            intOrNull(fps, "ceiling"),
            parseColor(cfg.fpsColor, Color.parseColor("#4ADE80")),
        )
        cpuGauge?.setPercent(intOrNull(metrics, "cpuPercent"))
        gpuGauge?.setPercent(intOrNull(metrics, "gpuLoadPercent"))
        compactView?.text = when {
            !cfg.fpsEnabled -> "DM"
            rate != null -> "${OverlayFormat.rateText(rate)} FPS · $sourceLabel"
            else -> "-- FPS · $sourceLabel"
        }
    }

    private fun formatSegments(
        metrics: JSONObject?,
        rate: Double?,
        renderer: String?,
        average: Double?,
        cfg: OverlayConfig,
        sourceLabel: String,
        presentInterval: Double?,
    ): Map<String, String?> {
        val out = mutableMapOf<String, String?>()
        // The Default style already labels the row "FPS", so its value is
        // the bare number; RTSS/Chart spell the unit out in the value.
        out["fps"] = rate?.let {
            val value = OverlayFormat.rateText(it)
            if (cfg.style == "default") "$value · $sourceLabel" else "$value FPS · $sourceLabel"
        } ?: "-- · $sourceLabel"
        out["frametime"] = presentInterval?.let {
            String.format(java.util.Locale.US, "%.2fms present", it)
        } ?: rate?.let { OverlayFormat.estimatedFrameMs(it.toInt()) }
        out["api"] = renderer
        out["avg"] = average?.let { "AVG ${OverlayFormat.rateText(it)}" }

        out["cpu_util"] = intOrNull(metrics, "cpuPercent")?.let { OverlayFormat.percent(it) }
        out["cpu_temp"] = intOrNull(metrics, "cpuTempC")?.let { OverlayFormat.tempC(it) }
        out["gpu_util"] = intOrNull(metrics, "gpuLoadPercent")?.let { OverlayFormat.percent(it) }
        out["gpu_temp"] = intOrNull(metrics, "gpuTempC")?.let { OverlayFormat.tempC(it) }
        out["gpu_freq"] = intOrNull(metrics, "gpuHz")?.let { OverlayFormat.mhzFromHz(it) }
        out["npu_temp"] = intOrNull(metrics, "npuTempC")?.let { OverlayFormat.tempC(it) }
        out["soc_temp"] = intOrNull(metrics, "socTempC")?.let { OverlayFormat.tempC(it) }
        out["hottest"] = intOrNull(metrics, "hottestC")?.let { "HOT ${OverlayFormat.tempC(it)}" }
        out["bat_temp"] = doubleOrNull(metrics, "batteryTempC")?.let { OverlayFormat.tempC(it) }
        out["bat_percent"] = intOrNull(metrics, "batteryPercent")?.let { OverlayFormat.percent(it) }
        out["bat_power"] = intOrNull(metrics, "batteryPowerMW")?.let { OverlayFormat.wattsFromMw(it) }
        out["bat_current"] = intOrNull(metrics, "batteryCurrentUA")?.let { OverlayFormat.maFromUa(it) }
        out["ram_used"] = intOrNull(metrics, "ramUsedKB")?.let { OverlayFormat.gbFromKb(it) }
        out["ram_avail"] = intOrNull(metrics, "memAvailableKB")?.let { OverlayFormat.gbFromKb(it) }
        out["ram_percent"] = intOrNull(metrics, "memUsedPercent")?.let { OverlayFormat.percent(it) }
        val swapTotal = longOrNull(metrics, "swapTotalKB")
        out["swap_used"] = if (swapTotal == null || swapTotal == 0L) {
            null
        } else {
            intOrNull(metrics, "swapUsedKB")?.let { used ->
                val base = OverlayFormat.gbFromKb(used)
                intOrNull(metrics, "swapUsedPercent")?.let { "$base ($it%)" } ?: base
            }
        }

        val clusters = metrics?.optJSONArray("clusters")
        var maxKhz: Int? = null
        val clusterParts = mutableListOf<String>()
        if (clusters != null) {
            for (index in 0 until clusters.length()) {
                val cluster = clusters.optJSONObject(index) ?: continue
                val khz = intOrNull(cluster, "curKHz") ?: continue
                if (maxKhz == null || khz > maxKhz!!) maxKhz = khz
                val policy = cluster.optInt("policy", -1)
                if (policy >= 0) clusterParts.add("$policy:${khz / 1000}")
            }
        }
        out["cpu_freq"] = maxKhz?.let { OverlayFormat.mhzFromKhz(it) }
        out["cpu_cluster"] = if (clusterParts.isEmpty()) null else {
            (clusterParts.joinToString(" ") + "MHz")
        }
        return out
    }
}
