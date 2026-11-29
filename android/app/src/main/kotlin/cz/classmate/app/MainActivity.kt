package cz.classmate.app

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // aplikace dá widgetu na ploše vědět, že má nová data
        MethodChannel(messenger, "classmate/widget").setMethodCallHandler { call, result ->
            if (call.method == "update") {
                ClassmateWidget.updateAll(applicationContext)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        // aktualizace: stažený balíček se předá systémové instalaci (Android se zeptá na potvrzení)
        MethodChannel(messenger, "classmate/update").setMethodCallHandler { call, result ->
            if (call.method == "installApk") {
                try {
                    val file = File(call.argument<String>("path")!!)
                    val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                    val intent = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }
}
