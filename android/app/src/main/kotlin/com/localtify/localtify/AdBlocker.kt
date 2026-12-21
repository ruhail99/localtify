package com.localtify.localtify

import android.content.Context
import android.net.Uri
import android.webkit.WebResourceResponse
import java.io.ByteArrayInputStream
import java.util.Locale

class AdBlocker private constructor(private val blockedDomains: Set<String>) {
    companion object {
        private const val ASSET_FILE = "adblock_hosts.txt"

        @Volatile
        private var instance: AdBlocker? = null

        fun getInstance(context: Context): AdBlocker {
            return instance ?: synchronized(this) {
                instance ?: load(context.applicationContext).also { instance = it }
            }
        }

        private fun load(context: Context): AdBlocker {
            val domains = HashSet<String>(512)
            try {
                context.assets.open(ASSET_FILE).bufferedReader(Charsets.UTF_8).useLines { lines ->
                    for (raw in lines) {
                        val line = raw.trim().lowercase(Locale.ROOT)
                        if (line.isEmpty() || line.startsWith("#")) continue
                        val host = line
                            .removePrefix("0.0.0.0 ")
                            .removePrefix("127.0.0.1 ")
                            .removePrefix("||")
                            .substringBefore('^')
                            .substringBefore('/')
                            .trim()
                        if (host.isNotEmpty() && host.contains('.')) {
                            domains.add(host)
                        }
                    }
                }
            } catch (_: Exception) {
                // Keep empty blocklist rather than crashing WebView creation.
            }
            return AdBlocker(domains)
        }

        /**
         * Minimal cosmetic CSS hiding common third-party ad slots without touching media players.
         */
        const val COSMETIC_CSS_JS: String = """
            (function() {
              if (document.getElementById('localtify-adblock-style')) return;
              var s = document.createElement('style');
              s.id = 'localtify-adblock-style';
              s.textContent = [
                'ins.adsbygoogle',
                '[id^="google_ads_iframe"]',
                '[id^="div-gpt-ad"]',
                '[data-ad-slot]',
                '[data-ad-client]',
                'iframe[src*="doubleclick.net"]',
                'iframe[src*="googlesyndication.com"]',
                'iframe[src*="exoclick.com"]',
                'iframe[src*="juicyads.com"]',
                'iframe[src*="popads.net"]',
                'iframe[src*="adsterra.com"]',
                '.taboola-widget',
                '[id^="taboola-"]',
                '.OUTBRAIN',
                '[data-widget-id^="FMS_"]'
              ].join(',') + ' { display: none !important; visibility: hidden !important; height: 0 !important; min-height: 0 !important; }';
              (document.head || document.documentElement).appendChild(s);
            })();
        """
    }

    private val thirdPartyAdSubdomainPrefixes = listOf(
        "adservice.",
        "adserver.",
        "pagead.",
        "pagead2.",
        "popads.",
        "popunder.",
        "ads.",
    )

    fun shouldBlockUrl(rawUrl: String?, pageHost: String = ""): Boolean {
        if (rawUrl.isNullOrBlank()) return false
        val uri = try {
            Uri.parse(rawUrl)
        } catch (_: Exception) {
            return false
        }
        val scheme = uri.scheme?.lowercase(Locale.ROOT) ?: return false
        if (scheme != "http" && scheme != "https") return false
        val host = uri.host?.lowercase(Locale.ROOT)?.trimEnd('.') ?: return false
        return shouldBlockHost(host, pageHost.lowercase(Locale.ROOT).trimEnd('.'))
    }

    fun shouldBlockHost(rawHost: String, pageHost: String = ""): Boolean {
        val host = rawHost.lowercase(Locale.ROOT).trimEnd('.')
        if (host.isEmpty()) return false

        // Exact or parent-domain match against the bundled blocklist.
        var candidate = host
        while (true) {
            if (blockedDomains.contains(candidate)) {
                return true
            }
            val dot = candidate.indexOf('.')
            if (dot < 0 || dot >= candidate.length - 1) break
            candidate = candidate.substring(dot + 1)
        }

        // Heuristic prefix check strictly for third-party requests so first-party assets stay intact.
        if (pageHost.isNotEmpty() && !isSameSite(host, pageHost)) {
            for (prefix in thirdPartyAdSubdomainPrefixes) {
                if (host.startsWith(prefix)) return true
            }
        }
        return false
    }

    fun emptyResponseFor(url: String?): WebResourceResponse {
        val lower = (url ?: "").lowercase(Locale.ROOT).substringBefore('?')
        val mime = when {
            lower.endsWith(".js") -> "application/javascript"
            lower.endsWith(".css") -> "text/css"
            lower.endsWith(".json") -> "application/json"
            else -> "text/plain"
        }
        return WebResourceResponse(
            mime,
            "utf-8",
            200,
            "OK",
            mapOf("Access-Control-Allow-Origin" to "*"),
            ByteArrayInputStream(ByteArray(0)),
        )
    }

    private fun isSameSite(a: String, b: String): Boolean {
        if (a == b) return true
        return a.endsWith(".$b") || b.endsWith(".$a")
    }
}
