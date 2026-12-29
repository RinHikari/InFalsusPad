package com.infalsuspad.v2

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.infalsuspad.v2.engine.TouchEngine
import com.infalsuspad.v2.haptics.PadHaptics
import com.infalsuspad.v2.model.PadSettings
import com.infalsuspad.v2.network.PadTcpServer
import com.infalsuspad.v2.ui.PadScreen
import com.infalsuspad.v2.ui.theme.InFalsusTheme

class MainActivity : ComponentActivity() {
    private lateinit var tcpServer: PadTcpServer
    private lateinit var touchEngine: TouchEngine
    private lateinit var padHaptics: PadHaptics

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        configureFullscreenImmersive()

        val initialSettings = PadSettings.load(this)
        tcpServer = PadTcpServer(port = 23333)
        padHaptics = PadHaptics(this)
        touchEngine = TouchEngine(
            server = tcpServer,
            haptics = padHaptics,
            initialSettings = initialSettings
        )
        tcpServer.start()

        setContent {
            var currentSettings by remember { mutableStateOf(initialSettings) }
            InFalsusTheme(themeMode = currentSettings.themeMode) {
                PadScreen(
                    server = tcpServer,
                    engine = touchEngine,
                    haptics = padHaptics,
                    settings = currentSettings,
                    onSettingsChanged = { next ->
                        currentSettings = next
                        PadSettings.save(this, next)
                    }
                )
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            hideSystemBars()
        }
    }

    override fun onPause() {
        super.onPause()
        touchEngine.clearAllPointers()
    }

    override fun onResume() {
        super.onResume()
        hideSystemBars()
        tcpServer.refreshLocalIps()
    }

    override fun onDestroy() {
        touchEngine.clearAllPointers()
        tcpServer.shutdown()
        super.onDestroy()
    }

    private fun configureFullscreenImmersive() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val attrs = window.attributes
            attrs.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            window.attributes = attrs
        }

        val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        }
        val bestMode = currentDisplay?.supportedModes?.maxByOrNull { it.refreshRate }
        if (bestMode != null) {
            val lp = window.attributes
            lp.preferredDisplayModeId = bestMode.modeId
            window.attributes = lp
        }

        hideSystemBars()
    }

    private fun hideSystemBars() {
        val controller = WindowInsetsControllerCompat(window, window.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
    }
}
