package app.sift.sift


import android.graphics.BitmapFactory
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val index by lazy { MediaIndex(this) }
    private val worker = Executors.newSingleThreadExecutor()
    private val ocr = lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sift/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "freeBytes" -> worker.execute {
                        val free = runCatching { android.os.StatFs(filesDir.path).availableBytes }.getOrNull()
                        runOnUiThread { result.success(free) }
                    }
                    "zone" -> result.success(TimeZone.getDefault().id)
                    "read" -> worker.execute {
                        try {
                            val data = call.arguments as ByteArray
                            val image = BitmapFactory.decodeByteArray(data, 0, data.size)
                            ocr.value.process(InputImage.fromBitmap(image, 0))
                                .addOnSuccessListener { result.success(it.text) }
                                .addOnFailureListener { result.error("ocr", "Cannot read screenshot", null) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("ocr", "Cannot load screenshot", null) }
                        }
                    }
                    "token", "inventory", "details" -> worker.execute {
                        try {
                            val value: Any? = when (call.method) {
                                "token" -> index.token()
                                "inventory" -> index.inventory()
                                else -> index.details(call.arguments<List<String>>()!!)
                            }
                            runOnUiThread { result.success(value) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("query", "Media index unavailable", null) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Some phones hold apps at 60 Hz unless they ask for a faster mode.
    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        runCatching {
            @Suppress("DEPRECATION")
            val screen = windowManager.defaultDisplay
            val now = screen.mode
            val best = screen.supportedModes
                .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            if (best.refreshRate > now.refreshRate + 1) {
                window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
            }
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        if (ocr.isInitialized()) ocr.value.close()
        super.onDestroy()
    }
}
