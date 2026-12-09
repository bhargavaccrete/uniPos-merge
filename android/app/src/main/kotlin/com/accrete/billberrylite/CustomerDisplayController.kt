package com.accrete.billberrylite

import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Customer-facing second screen (e.g. Landi C20 Pro display 2).
 *
 * The cashier engine talks to this over [CHANNEL]: hasDisplay / show / hide /
 * update(map). The customer screen is a second, plugin-free FlutterEngine
 * (Dart entrypoint `customerDisplayMain`) drawn in a [Presentation] window.
 * It is render-only: every value it shows arrives in the forwarded map.
 */
class CustomerDisplayController(
    private val activity: Activity,
    cashierMessenger: BinaryMessenger,
) {
    private val displayManager =
        activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private var engine: FlutterEngine? = null
    private var contentChannel: MethodChannel? = null
    private var presentation: CustomerPresentation? = null

    // What the cashier asked for, kept so a re-plugged screen or a freshly
    // started engine can be brought up to date.
    private var wantShown = false
    private var lastContent: Any? = null
    private var displayReady = false

    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {
            if (wantShown && presentation == null) showOnDisplay()
        }

        override fun onDisplayRemoved(displayId: Int) {
            if (presentation?.display?.displayId == displayId) dismissPresentation()
        }

        override fun onDisplayChanged(displayId: Int) {}
    }

    init {
        MethodChannel(cashierMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasDisplay" -> result.success(findDisplay() != null)
                "show" -> {
                    wantShown = true
                    result.success(showOnDisplay())
                }
                "hide" -> {
                    wantShown = false
                    dismissPresentation()
                    destroyEngine()
                    result.success(true)
                }
                "update" -> {
                    lastContent = withLogoCarried(call.arguments)
                    deliverContent()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        displayManager.registerDisplayListener(displayListener, mainHandler)
    }

    private fun findDisplay(): Display? =
        displayManager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)
            .firstOrNull { it.displayId != Display.DEFAULT_DISPLAY }

    private fun showOnDisplay(): Boolean {
        if (presentation != null) return true
        val display = findDisplay() ?: return false
        if (activity.isFinishing || activity.isDestroyed) return false
        val eng = engine ?: createEngine()
        return try {
            presentation = CustomerPresentation(activity, display, eng).also { it.show() }
            true
        } catch (e: Exception) {
            presentation = null
            false
        }
    }

    private fun createEngine(): FlutterEngine {
        // No plugin registration: the customer UI needs none, and some plugins
        // (notifications, wakelock, Firebase) must not start twice.
        val eng = FlutterEngine(activity.applicationContext, null, false)
        val loader = FlutterInjector.instance().flutterLoader()
        eng.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), ENTRYPOINT)
        )
        val channel = MethodChannel(eng.dartExecutor.binaryMessenger, CONTENT_CHANNEL)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "ready") {
                displayReady = true
                result.success(lastContent)
            } else {
                result.notImplemented()
            }
        }
        contentChannel = channel
        displayReady = false
        engine = eng
        return eng
    }

    // The logo is sent once; later updates omit it, so carry the last one
    // forward and a freshly started customer engine still gets it.
    private fun withLogoCarried(incoming: Any?): Any? {
        val next = incoming as? Map<*, *> ?: return incoming
        if (next["logo"] != null) return next
        val previousLogo = (lastContent as? Map<*, *>)?.get("logo") ?: return next
        return HashMap<Any?, Any?>(next).apply { put("logo", previousLogo) }
    }

    private fun deliverContent() {
        if (!displayReady) return // sent on "ready" instead
        contentChannel?.invokeMethod("update", lastContent)
    }

    private fun dismissPresentation() {
        try {
            presentation?.dismiss()
        } catch (_: Exception) {
        }
        presentation = null
    }

    private fun destroyEngine() {
        engine?.destroy()
        engine = null
        contentChannel = null
        displayReady = false
    }

    fun dispose() {
        displayManager.unregisterDisplayListener(displayListener)
        dismissPresentation()
        destroyEngine()
    }

    private class CustomerPresentation(
        outerContext: Context,
        display: Display,
        private val engine: FlutterEngine,
    ) : Presentation(outerContext, display) {
        private var flutterView: FlutterView? = null

        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            val view = FlutterView(context)
            setContentView(view)
            view.attachToFlutterEngine(engine)
            engine.lifecycleChannel.appIsResumed()
            flutterView = view
        }

        override fun onStop() {
            flutterView?.detachFromFlutterEngine()
            flutterView = null
            super.onStop()
        }
    }

    companion object {
        private const val CHANNEL = "billberry/customer_display"
        private const val CONTENT_CHANNEL = "billberry/customer_display/content"
        private const val ENTRYPOINT = "customerDisplayMain"
    }
}
