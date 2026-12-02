package bo.cao.ficha_medica_vacas

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// 1. Canal "vetlink/descargas": guarda los reportes directo en Descargas y los abre con la app del celular.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vetlink/descargas").setMethodCallHandler { llamada, resultado ->
            when (llamada.method) {
                "guardar" -> {
                    // 1.1. Antes de Android 10 no hay MediaStore de Descargas: la app usa el diálogo del sistema.
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        resultado.success(null)
                    } else {
                        try {
                            resultado.success(
                                guardarEnDescargas(
                                    llamada.argument<String>("nombre")!!,
                                    llamada.argument<String>("mime")!!,
                                    llamada.argument<ByteArray>("bytes")!!,
                                ),
                            )
                        } catch (e: Exception) {
                            resultado.error("guardar", e.message, null)
                        }
                    }
                }
                "abrir" -> resultado.success(
                    abrir(Uri.parse(llamada.argument<String>("uri")!!), llamada.argument<String>("mime")!!),
                )
                else -> resultado.notImplemented()
            }
        }
    }

    // 2. Android 10 o superior: sin permisos. El archivo queda oculto hasta terminar de escribirse,
    //    así nunca aparece un reporte vacío si algo falla a mitad de camino.
    private fun guardarEnDescargas(nombre: String, mime: String, bytes: ByteArray): String {
        val resolver = contentResolver
        val valores = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, nombre)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/VetLink")
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, valores)
            ?: throw IllegalStateException("No se pudo crear el archivo en Descargas")
        try {
            resolver.openOutputStream(uri)!!.use { it.write(bytes) }
            valores.clear()
            valores.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, valores, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return uri.toString()
    }

    // 3. Abre el archivo con el visor de PDF o la app de hojas de cálculo del celular.
    private fun abrir(uri: Uri, mime: String): Boolean = try {
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        true
    } catch (e: ActivityNotFoundException) {
        false
    }
}
