package gr.carpool.app.flutter

import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "gr.carpool.app/links"
    private var links: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        links = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        links?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialLink") {
                result.success(intent?.data?.toString())
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gr.carpool.app/voice")
            .setMethodCallHandler { call, result ->
                if (call.method == "greek") {
                    hasGreekOnDevice(this) { result.success(it) }
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.data?.toString()?.let { links?.invokeMethod("onLink", it) }
    }
}
