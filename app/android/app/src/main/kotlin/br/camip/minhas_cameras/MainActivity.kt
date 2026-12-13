package br.camip.minhas_cameras

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // abre o instalador do Android com o APK que o app baixou e conferiu
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "odavyycam/atualizar").setMethodCallHandler { call, result ->
            try {
                val uri = FileProvider.getUriForFile(this, "$packageName.atualizacao", File(call.arguments as String))
                startActivity(
                    Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                result.success(null)
            } catch (e: Exception) {
                result.error("instalar", e.message, null)
            }
        }
    }
}
