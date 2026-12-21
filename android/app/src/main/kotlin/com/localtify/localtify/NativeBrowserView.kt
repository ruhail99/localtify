package com.localtify.localtify

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.view.View
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt

@SuppressLint("SetJavaScriptEnabled")
class NativeBrowserView(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    args: Map<*, *>?,
) : PlatformView, MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "com.localtify/browser_view_$viewId")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val adBlocker = AdBlocker.getInstance(context)
    private val blockedCount = AtomicInteger(0)

    @Volatile
    private var adBlockEnabled: Boolean = (args?.get("adBlockEnabled") as? Boolean) ?: true

    @Volatile
    private var currentPageHost: String = ""

    @Volatile
    private var lastReportedBlockedCount: Int = 0

    private val blockedEmitScheduled = AtomicBoolean(false)

    @Volatile
    private var disposed: Boolean = false

    private val blockedEmitRunnable = Runnable {
        blockedEmitScheduled.set(false)
        val current = blockedCount.get()
        if (!disposed && current != lastReportedBlockedCount) {
            lastReportedBlockedCount = current
            channel.invokeMethod("onBlockedCountChanged", mapOf("count" to current))
        }
    }

    private val density: Float = context.resources.displayMetrics.density
    private val hideThresholdPx: Int = (48f * density).roundToInt().coerceAtLeast(48)
    private val topSnapThresholdPx: Int = (12f * density).roundToInt().coerceAtLeast(12)
    private val hideMinScrollPx: Int = (72f * density).roundToInt().coerceAtLeast(72)
    private val minScrollableToHidePx: Int = (260f * density).roundToInt().coerceAtLeast(260)
    private val scrollToTopThresholdPx: Int = (220f * density).roundToInt().coerceAtLeast(220)
    private val toggleCooldownMs: Long = 350L
    private val resizeIgnoreWindowMs: Long = 350L

    private var scrollAccum: Int = 0
    private var lastChromeHidden: Boolean = false
    private var lastShowScrollToTop: Boolean = false
    private var lastChromeToggleAtMs: Long = 0L
    private var lastResizeAtMs: Long = 0L

    private val topSettlementCheck = Runnable {
        if (!disposed && lastChromeHidden && webView.scrollY <= topSnapThresholdPx) {
            lastChromeHidden = false
            lastShowScrollToTop = false
            scrollAccum = 0
            lastChromeToggleAtMs = android.os.SystemClock.uptimeMillis()
            emitChromeState(hidden = false, showScrollToTop = false)
        }
    }

    private val webView: WebView = object : WebView(context) {
        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            super.onSizeChanged(w, h, oldw, oldh)
            if (oldh != 0 && h != oldh) {
                lastResizeAtMs = android.os.SystemClock.uptimeMillis()
                scrollAccum = 0
                mainHandler.removeCallbacks(topSettlementCheck)
                mainHandler.postDelayed(topSettlementCheck, resizeIgnoreWindowMs + 20L)
            }
        }

        override fun onScrollChanged(l: Int, t: Int, oldl: Int, oldt: Int) {
            super.onScrollChanged(l, t, oldl, oldt)
            val scrollablePx =
                (computeVerticalScrollRange() - computeVerticalScrollExtent()).coerceAtLeast(0)
            handleScrollChanged(t, oldt, scrollablePx)
        }
    }.apply {
        val bg = (args?.get("backgroundColor") as? Number)?.toInt() ?: Color.parseColor("#121212")
        setBackgroundColor(bg)
        settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(true)
            mediaPlaybackRequiresUserGesture = true
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            builtInZoomControls = true
            displayZoomControls = false
            loadWithOverviewMode = true
            useWideViewPort = true
        }

        webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?,
            ): WebResourceResponse? {
                if (!adBlockEnabled || request == null) return null
                // Never block top-level documents explicitly loaded by the user.
                if (request.isForMainFrame) return null
                val url = request.url?.toString() ?: return null
                if (adBlocker.shouldBlockUrl(url, currentPageHost)) {
                    recordBlocked()
                    return adBlocker.emptyResponseFor(url)
                }
                return null
            }

            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean {
                val uri = request?.url ?: return true
                val scheme = uri.scheme?.lowercase(Locale.ROOT) ?: return true
                if (scheme != "http" && scheme != "https" && scheme != "about" &&
                    scheme != "data" && scheme != "blob"
                ) {
                    return true
                }
                if (adBlockEnabled && adBlocker.shouldBlockUrl(uri.toString(), currentPageHost)) {
                    recordBlocked()
                    return true
                }
                return false
            }

            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                super.onPageStarted(view, url, favicon)
                val safeUrl = url ?: ""
                currentPageHost = extractHost(safeUrl)
                resetBlockedCount()
                resetChromeState(forceEmit = true)
                if (!disposed) {
                    channel.invokeMethod(
                        "onPageStarted",
                        navPayload(view, safeUrl),
                    )
                }
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                val safeUrl = url ?: ""
                currentPageHost = extractHost(safeUrl)
                if (adBlockEnabled && view != null) {
                    view.evaluateJavascript(AdBlocker.COSMETIC_CSS_JS, null)
                }
                if (!disposed) {
                    channel.invokeMethod(
                        "onPageFinished",
                        navPayload(view, safeUrl),
                    )
                }
            }

            override fun doUpdateVisitedHistory(view: WebView?, url: String?, isReload: Boolean) {
                super.doUpdateVisitedHistory(view, url, isReload)
                val safeUrl = url ?: ""
                if (safeUrl.isEmpty() || safeUrl == "about:blank") return
                currentPageHost = extractHost(safeUrl)
                if (!disposed) {
                    channel.invokeMethod(
                        "onUrlChanged",
                        navPayload(view, safeUrl),
                    )
                }
            }
        }

        webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                super.onProgressChanged(view, newProgress)
                if (!disposed) {
                    channel.invokeMethod(
                        "onProgressChanged",
                        mapOf("progress" to newProgress),
                    )
                }
            }

            override fun onCreateWindow(
                view: WebView?,
                isDialog: Boolean,
                isUserGesture: Boolean,
                resultMsg: Message?,
            ): Boolean {
                // Swallow programmatic popups; allow genuine user taps on non-ad target="_blank" links
                // to open in the same WebView instead of spawning hidden popup tabs.
                if (view == null) return false
                val hit = view.hitTestResult
                val extra = hit?.extra
                if (isUserGesture && !extra.isNullOrBlank() &&
                    (extra.startsWith("http://") || extra.startsWith("https://"))
                ) {
                    if (adBlockEnabled && adBlocker.shouldBlockUrl(extra, currentPageHost)) {
                        recordBlocked()
                        return false
                    }
                    view.loadUrl(extra)
                    return false
                }
                if (adBlockEnabled) {
                    recordBlocked()
                }
                return false
            }
        }
    }

    init {
        channel.setMethodCallHandler(this)
        val initialUrl = (args?.get("initialUrl") as? String)?.trim()
        if (!initialUrl.isNullOrEmpty() && isHttpUrl(initialUrl)) {
            currentPageHost = extractHost(initialUrl)
            webView.loadUrl(initialUrl)
        }
    }

    override fun getView(): View = webView

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadUrl" -> {
                val url = call.argument<String>("url")?.trim()
                if (!url.isNullOrEmpty() && isHttpUrl(url)) {
                    currentPageHost = extractHost(url)
                    webView.loadUrl(url)
                    result.success(true)
                } else {
                    result.success(false)
                }
            }

            "goBack" -> {
                if (webView.canGoBack()) {
                    webView.goBack()
                    result.success(true)
                } else {
                    result.success(false)
                }
            }

            "goForward" -> {
                if (webView.canGoForward()) {
                    webView.goForward()
                    result.success(true)
                } else {
                    result.success(false)
                }
            }

            "reload" -> {
                webView.reload()
                result.success(true)
            }

            "stopLoading" -> {
                webView.stopLoading()
                result.success(true)
            }

            "getCurrentUrl" -> {
                result.success(webView.url)
            }

            "setAdBlockEnabled" -> {
                adBlockEnabled = call.argument<Boolean>("enabled") ?: true
                if (!adBlockEnabled) {
                    resetBlockedCount()
                }
                result.success(true)
            }

            "scrollToTop" -> {
                webView.scrollTo(0, 0)
                resetChromeState(forceEmit = true)
                result.success(true)
            }

            "setChromeHidden" -> {
                val hidden = call.argument<Boolean>("hidden") ?: false
                lastChromeHidden = hidden
                scrollAccum = 0
                lastChromeToggleAtMs = android.os.SystemClock.uptimeMillis()
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    override fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        mainHandler.removeCallbacksAndMessages(null)
        webView.stopLoading()
        webView.destroy()
    }

    private fun navPayload(view: WebView?, url: String): Map<String, Any> = mapOf(
        "url" to url,
        "canGoBack" to (view?.canGoBack() ?: false),
        "canGoForward" to (view?.canGoForward() ?: false),
    )

    private fun resetBlockedCount() {
        blockedCount.set(0)
        lastReportedBlockedCount = 0
        blockedEmitScheduled.set(false)
        mainHandler.removeCallbacks(blockedEmitRunnable)
        mainHandler.post {
            if (!disposed) {
                channel.invokeMethod("onBlockedCountChanged", mapOf("count" to 0))
            }
        }
    }

    private fun recordBlocked() {
        val next = blockedCount.incrementAndGet()
        if (next == 1 && !disposed) {
            mainHandler.post {
                if (!disposed && blockedCount.get() >= 1) {
                    val current = blockedCount.get()
                    lastReportedBlockedCount = current
                    channel.invokeMethod("onBlockedCountChanged", mapOf("count" to current))
                }
            }
            return
        }
        if (blockedEmitScheduled.compareAndSet(false, true)) {
            mainHandler.postDelayed(blockedEmitRunnable, 250L)
        }
    }

    private fun handleScrollChanged(scrollY: Int, oldScrollY: Int, scrollablePx: Int) {
        if (disposed) return
        val dy = scrollY - oldScrollY
        val showTop = scrollY > scrollToTopThresholdPx
        val now = android.os.SystemClock.uptimeMillis()
        var hidden = lastChromeHidden

        // Ignore scroll/clamp events triggered while the outer app bars animate WebView height.
        if (now - lastResizeAtMs >= resizeIgnoreWindowMs) {
            if (scrollY <= topSnapThresholdPx) {
                if (hidden) {
                    hidden = false
                    lastChromeToggleAtMs = now
                }
                scrollAccum = 0
            } else if (!hidden && dy > 0 && now - lastChromeToggleAtMs >= toggleCooldownMs) {
                if (scrollablePx > minScrollableToHidePx) {
                    scrollAccum += dy
                    if (scrollAccum >= hideThresholdPx && scrollY > hideMinScrollPx) {
                        hidden = true
                        scrollAccum = 0
                        lastChromeToggleAtMs = now
                    }
                }
            } else if (!hidden && dy < 0) {
                scrollAccum = 0
            }
        }

        if (hidden != lastChromeHidden || showTop != lastShowScrollToTop) {
            lastChromeHidden = hidden
            lastShowScrollToTop = showTop
            emitChromeState(hidden, showTop)
        }
    }

    private fun resetChromeState(forceEmit: Boolean) {
        val changed = lastChromeHidden || lastShowScrollToTop
        scrollAccum = 0
        lastChromeHidden = false
        lastShowScrollToTop = false
        lastChromeToggleAtMs = android.os.SystemClock.uptimeMillis()
        if (forceEmit || changed) {
            emitChromeState(hidden = false, showScrollToTop = false)
        }
    }

    private fun emitChromeState(hidden: Boolean, showScrollToTop: Boolean) {
        mainHandler.post {
            if (!disposed) {
                channel.invokeMethod(
                    "onChromeVisibilityChanged",
                    mapOf(
                        "hidden" to hidden,
                        "showScrollToTop" to showScrollToTop,
                    ),
                )
            }
        }
    }

    private fun isHttpUrl(url: String): Boolean {
        val lower = url.lowercase(Locale.ROOT)
        return lower.startsWith("http://") || lower.startsWith("https://")
    }

    private fun extractHost(url: String): String {
        return try {
            Uri.parse(url).host?.lowercase(Locale.ROOT)?.trimEnd('.') ?: ""
        } catch (_: Exception) {
            ""
        }
    }
}
