package com.adilhanney.saber

import android.annotation.SuppressLint
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.print.PdfPrint
import android.print.PrintAttributes
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val HTML_CHANNEL = "com.adilhanney.saber/html_to_pdf"
    }

    private var activeWebView: WebView? = null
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
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
        cleanupWebView()
        super.onDestroy()
    }
}
