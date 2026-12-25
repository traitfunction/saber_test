package com.adilhanney.saber

import android.annotation.SuppressLint
import android.app.Dialog
import android.content.Intent
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.print.PdfPrint
import android.print.PrintAttributes
import android.provider.OpenableColumns
import android.view.Gravity
import android.view.ViewGroup
import android.view.Window
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val HTML_CHANNEL = "com.adilhanney.saber/html_to_pdf"
        private const val INCOMING_FILE_CHANNEL = "com.adilhanney.saber/incoming_file"
        private const val JS_PLUGIN_CHANNEL = "com.adilhanney.saber/js_plugin"
    }

    private var activeWebView: WebView? = null
    private var activePluginDialog: Dialog? = null
    private var incomingFileChannel: MethodChannel? = null
    private var jsPluginChannel: MethodChannel? = null
    private var pendingIncomingFile: Map<String, String>? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent.getIntExtra("org.chromium.chrome.extra.TASK_ID", -1) == this.taskId) {
            this.finish()
            intent.addFlags(FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
        }
        super.onCreate(savedInstanceState)

        WindowCompat.setDecorFitsSystemWindows(window, false)

        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.isAppearanceLightNavigationBars = true

        handleIncomingFileIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingFileIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        incomingFileChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            INCOMING_FILE_CHANNEL
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "consumePendingFile") {
                    val pending = pendingIncomingFile
                    pendingIncomingFile = null
                    result.success(pending)
                } else {
                    result.notImplemented()
                }
            }
        }

        jsPluginChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            JS_PLUGIN_CHANNEL
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "openPluginDialog") {
                    val title = call.argument<String>("title") ?: "插件"
                    val html = call.argument<String>("html") ?: ""
                    mainHandler.post {
                        openPluginDialog(title, html)
                        result.success(true)
                    }
                } else if (call.method == "closePluginDialog") {
                    mainHandler.post {
                        dismissPluginDialog()
                        result.success(true)
                    }
                } else {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HTML_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "convertHtmlToPdf") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val htmlContent = call.argument<String>("htmlContent")
                val baseUrl = call.argument<String>("baseUrl")
                val outputPdfPath = call.argument<String>("outputPdfPath")
                val headingJs = call.argument<String>("headingJs") ?: ""

                if (htmlContent == null || outputPdfPath == null) {
                    result.error("BAD_ARGS", "Missing htmlContent or outputPdfPath", null)
                    return@setMethodCallHandler
                }

                mainHandler.post {
                    convertHtmlToPdf(htmlContent, baseUrl, outputPdfPath, headingJs, result)
                }
            }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun convertHtmlToPdf(
        htmlContent: String,
        baseUrl: String?,
        outputPdfPath: String,
        headingJs: String,
        result: MethodChannel.Result,
    ) {
        val completed = AtomicBoolean(false)
        val printStarted = AtomicBoolean(false)

        cleanupWebView()
        val webView = WebView(this)
        activeWebView = webView

        fun finishError(code: String, message: String) {
            if (!completed.compareAndSet(false, true)) return
            mainHandler.post {
                cleanupWebView()
                result.error(code, message, null)
            }
        }

        fun finishSuccess(pdfPath: String, headingsJson: String) {
            if (!completed.compareAndSet(false, true)) return
            mainHandler.post {
                cleanupWebView()
                result.success(
                    mapOf(
                        "pdfPath" to pdfPath,
                        "headingsJson" to headingsJson,
                    )
                )
            }
        }

        fun startPrint(headingsJson: String) {
            if (!printStarted.compareAndSet(false, true)) return
            if (completed.get()) return
            mainHandler.post {
                try {
                    val attributes = PrintAttributes.Builder()
                        .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                        .setResolution(PrintAttributes.Resolution("pdf", "pdf", 300, 300))
                        .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                        .build()
                    val adapter = webView.createPrintDocumentAdapter("SaberHtmlNote")
                    PdfPrint(attributes).print(
                        adapter,
                        File(outputPdfPath),
                        object : PdfPrint.Callback {
                            override fun onSuccess(filePath: String) {
                                finishSuccess(filePath, headingsJson)
                            }

                            override fun onError(message: String) {
                                finishError("PRINT_ERROR", message)
                            }
                        }
                    )
                } catch (e: Exception) {
                    finishError("PRINT_EXCEPTION", e.message ?: "Unknown print error")
                }
            }
        }

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = true
            allowContentAccess = true
            builtInZoomControls = false
            useWideViewPort = true
            loadWithOverviewMode = true
        }

        // Fallback safety timeout so a hanging external font/script never blocks forever.
        val hardTimeout = Runnable { startPrint("[]") }
        mainHandler.postDelayed(hardTimeout, 12000)

        webView.addJavascriptInterface(
            object {
                @JavascriptInterface
                fun onReady(headingsJson: String?) {
                    mainHandler.removeCallbacks(hardTimeout)
                    startPrint(headingsJson ?: "[]")
                }
            },
            "SaberHtmlBridge"
        )

        webView.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                if (headingJs.isNotBlank()) {
                    view?.evaluateJavascript(headingJs, null)
                } else {
                    mainHandler.removeCallbacks(hardTimeout)
                    startPrint("[]")
                }
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?,
            ) {
                if (request?.isForMainFrame == true) {
                    mainHandler.removeCallbacks(hardTimeout)
                    finishError("WEBVIEW_ERROR", error?.description?.toString() ?: "Failed to load HTML")
                }
            }
        }

        val resolvedBase = if (baseUrl.isNullOrBlank()) "about:blank" else baseUrl
        webView.loadDataWithBaseURL(resolvedBase, htmlContent, "text/html", "UTF-8", null)
    }

    private fun handleIncomingFileIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        val uri: Uri? = when (action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            else -> null
        }
        if (uri == null) return
        val scheme = uri.scheme?.lowercase() ?: return
        if (scheme != "content" && scheme != "file") return

        val mimeType = intent.type ?: contentResolver.getType(uri) ?: ""
        Thread {
            try {
                val displayName = resolveDisplayName(uri, mimeType)
                val incomingDir = File(cacheDir, "incoming").apply { mkdirs() }
                val targetFile = File(incomingDir, displayName)
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(targetFile).use { output ->
                        input.copyTo(output)
                    }
                } ?: return@Thread

                if (!targetFile.exists() || targetFile.length() == 0L) return@Thread
                val payload = mapOf(
                    "path" to targetFile.absolutePath,
                    "mimeType" to mimeType,
                    "name" to displayName,
                )
                mainHandler.post {
                    val channel = incomingFileChannel
                    if (channel != null) {
                        channel.invokeMethod("onIncomingFile", payload)
                    } else {
                        pendingIncomingFile = payload
                    }
                }
            } catch (_: Exception) {
            }
        }.start()
    }

    private fun resolveDisplayName(uri: Uri, mimeType: String): String {
        var name: String? = null
        if (uri.scheme == "content") {
            try {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) name = cursor.getString(idx)
                    }
                }
            } catch (_: Exception) {
            }
        }
        if (name.isNullOrBlank()) {
            name = uri.lastPathSegment?.substringAfterLast('/')
        }
        var safe = (name ?: "imported_${System.currentTimeMillis()}")
            .replace(Regex("[\\\\/:*?\"<>|]"), "_")
            .trim()
        if (safe.isEmpty()) safe = "imported_${System.currentTimeMillis()}"

        val lower = safe.lowercase()
        val hasKnownExt = lower.endsWith(".pdf") ||
            lower.endsWith(".html") ||
            lower.endsWith(".htm") ||
            lower.endsWith(".sbn") ||
            lower.endsWith(".sbn2") ||
            lower.endsWith(".sba")
        if (!hasKnownExt) {
            when {
                mimeType.contains("pdf", ignoreCase = true) -> safe += ".pdf"
                mimeType.contains("html", ignoreCase = true) -> safe += ".html"
            }
        }
        return safe
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun openPluginDialog(title: String, html: String) {
        dismissPluginDialog()

        val dialog = Dialog(this).apply {
            requestWindowFeature(Window.FEATURE_NO_TITLE)
            setCanceledOnTouchOutside(false)
        }
        val webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            @Suppress("DEPRECATION")
            settings.allowFileAccessFromFileURLs = false
            @Suppress("DEPRECATION")
            settings.allowUniversalAccessFromFileURLs = false
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    view?.evaluateJavascript(
                        """
                        window.SaberAPI = window.SaberAPI || {
                          insertImage: function(dataUrl, w, h) {
                            SaberPluginBridge.insertImage(String(dataUrl || ''), Number(w || 0), Number(h || 0));
                          },
                          addBookmark: function(label) {
                            SaberPluginBridge.addBookmark(String(label || '插件书签'));
                          },
                          toast: function(msg) {
                            SaberPluginBridge.toast(String(msg || ''));
                          },
                          close: function() {
                            SaberPluginBridge.close();
                          }
                        };
                        """.trimIndent(),
                        null
                    )
                }
            }
            addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun insertImage(dataUrl: String, width: Double, height: Double) {
                        mainHandler.post {
                            jsPluginChannel?.invokeMethod(
                                "pluginAction",
                                mapOf(
                                    "action" to "insertImage",
                                    "dataUrl" to dataUrl,
                                    "width" to width,
                                    "height" to height,
                                )
                            )
                            dismissPluginDialog()
                        }
                    }

                    @JavascriptInterface
                    fun addBookmark(label: String) {
                        mainHandler.post {
                            jsPluginChannel?.invokeMethod(
                                "pluginAction",
                                mapOf("action" to "addBookmark", "label" to label)
                            )
                        }
                    }

                    @JavascriptInterface
                    fun toast(message: String) {
                        mainHandler.post {
                            jsPluginChannel?.invokeMethod(
                                "pluginAction",
                                mapOf("action" to "toast", "message" to message)
                            )
                        }
                    }

                    @JavascriptInterface
                    fun close() {
                        mainHandler.post { dismissPluginDialog() }
                    }
                },
                "SaberPluginBridge"
            )
        }

        val density = resources.displayMetrics.density
        val padH = (18 * density).toInt()
        val padV = (12 * density).toInt()
        val radius = 20 * density

        val headerText = TextView(this).apply {
            text = title
            textSize = 15.5f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setTextColor(Color.parseColor("#0F172A"))
        }

        val closeBtn = TextView(this).apply {
            text = "✕"
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#475569"))
            val btnSize = (36 * density).toInt()
            layoutParams = LinearLayout.LayoutParams(btnSize, btnSize)
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#E2E8F0"))
            }
            setOnClickListener { dismissPluginDialog() }
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(padH, padV, (12 * density).toInt(), padV)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F1F5F9"))
                cornerRadii = floatArrayOf(radius, radius, radius, radius, 0f, 0f, 0f, 0f)
            }
            addView(
                headerText,
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            )
            addView(closeBtn)
        }

        val dm = resources.displayMetrics
        val dialogW = (dm.widthPixels * 0.72).toInt().coerceIn(
            (320 * density).toInt().coerceAtMost(dm.widthPixels - (32 * density).toInt()),
            (580 * density).toInt(),
        )
        val webViewH = (dm.heightPixels * 0.50).toInt().coerceIn(
            (280 * density).toInt(),
            (520 * density).toInt(),
        )

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            clipToOutline = true
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadius = radius
            }
            addView(
                header,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                )
            )
            addView(
                webView,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    webViewH,
                )
            )
        }

        dialog.setContentView(root)
        dialog.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            setLayout(dialogW, ViewGroup.LayoutParams.WRAP_CONTENT)
            setDimAmount(0.32f)
        }
        dialog.setOnDismissListener {
            try {
                webView.stopLoading()
                webView.removeJavascriptInterface("SaberPluginBridge")
                webView.destroy()
            } catch (_: Exception) {
            }
            if (activePluginDialog === dialog) activePluginDialog = null
        }

        activePluginDialog = dialog
        dialog.show()
        val bridgeScript = """
            <script>
            window.SaberAPI = window.SaberAPI || {
              insertImage: function(dataUrl, w, h) {
                SaberPluginBridge.insertImage(String(dataUrl || ''), Number(w || 0), Number(h || 0));
              },
              addBookmark: function(label) {
                SaberPluginBridge.addBookmark(String(label || '插件书签'));
              },
              toast: function(msg) {
                SaberPluginBridge.toast(String(msg || ''));
              },
              close: function() {
                SaberPluginBridge.close();
              }
            };
            </script>
        """.trimIndent()
        val injectedHtml = if (html.contains("<head>", ignoreCase = true)) {
            html.replaceFirst(Regex("<head>", RegexOption.IGNORE_CASE), "<head>$bridgeScript")
        } else {
            bridgeScript + html
        }
        webView.loadDataWithBaseURL("https://saber.local/", injectedHtml, "text/html", "UTF-8", null)
    }

    private fun dismissPluginDialog() {
        val dlg = activePluginDialog ?: return
        activePluginDialog = null
        try {
            dlg.dismiss()
        } catch (_: Exception) {
        }
    }

    private fun cleanupWebView() {
        val view = activeWebView ?: return
        activeWebView = null
        try {
            view.stopLoading()
            view.removeJavascriptInterface("SaberHtmlBridge")
            view.destroy()
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        dismissPluginDialog()
        cleanupWebView()
        super.onDestroy()
    }
}
