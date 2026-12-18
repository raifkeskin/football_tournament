package com.ligmasasi.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.function.Consumer

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Bilinen Android davranışı: uygulama kurulumdan sonra yükleyicideki
        // "Aç" ile başlatılıp arka plana alınırsa, simgeden açıldığında yeni
        // bir kopya oluşur ve uygulama baştan (açılış ekranı) başlar. Zaten
        // çalışan bir görev varsa bu yeni kopyayı kapatıp mevcut olana dön.
        if (!isTaskRoot &&
            intent?.hasCategory(Intent.CATEGORY_LAUNCHER) == true &&
            intent?.action == Intent.ACTION_MAIN
        ) {
            super.onCreate(savedInstanceState)
            finish()
            return
        }
        super.onCreate(savedInstanceState)
        createSoundChannels()
    }

    // Bildirim sesleri: Android 8+ sesi kanal belirler. send-push bildirim
    // türüne göre kanalı seçer (gol / maç başladı / devre ve maç sonucu);
    // diğerleri varsayılan kanalda telefonun sesiyle gelir. Kullanıcı her
    // kanalın sesini telefon ayarlarından değiştirebilir ya da kapatabilir.
    private fun createSoundChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java) ?: return
        // Ses denemesi sürümünden kalan kanallar.
        for (i in 1..9) nm.deleteNotificationChannel("ses_deneme_$i")
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        listOf(
            Triple("lm_gol", "Goller", R.raw.lm_gol),
            Triple("lm_mac_basladi", "Maç başlangıcı", R.raw.lm_mac_basladi),
            Triple("lm_ilk_yari", "İlk yarı sonucu", R.raw.lm_ilk_yari),
            Triple("lm_mac_sonu", "Maç sonucu", R.raw.lm_mac_sonu),
        ).forEach { (id, name, res) ->
            val ch = NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH)
            ch.setSound(Uri.parse("android.resource://$packageName/$res"), attrs)
            nm.createNotificationChannel(ch)
        }
    }

    // Video ekranlarında ekran kaydı engeli (Dart: CaptureGuard). Android
    // 15+: kayıt fark edilir, Dart videoyu durdurup örter (ekran görüntüsü
    // serbest). Android 14 ve altı: kayıt fark edilemez; video ekranı
    // açıkken FLAG_SECURE (kayıt ve ekran görüntüsü siyah).
    private var captureChannel: MethodChannel? = null
    private var recordingCallback: Consumer<Int>? = null

    private fun setCaptureGuard(on: Boolean): Boolean {
        if (Build.VERSION.SDK_INT >= 35) {
            val wm = windowManager
            recordingCallback?.let { wm.removeScreenRecordingCallback(it) }
            recordingCallback = null
            if (!on) return false
            val cb = Consumer<Int> { state ->
                runOnUiThread {
                    captureChannel?.invokeMethod(
                        "captured",
                        state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE,
                    )
                }
            }
            recordingCallback = cb
            return wm.addScreenRecordingCallback(mainExecutor, cb) ==
                WindowManager.SCREEN_RECORDING_STATE_VISIBLE
        }
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        return false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "ligmasasi/capture"
        ).also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method == "guard") {
                    try {
                        result.success(setCaptureGuard(call.arguments == true))
                    } catch (e: Exception) {
                        result.success(false)
                    }
                } else {
                    result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ligmasasi/instagram")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isInstalled" -> result.success(igInstalled())
                    "share" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val story = call.argument<Boolean>("story") ?: false
                        val appId = call.argument<String>("appId")
                        val video = call.argument<Boolean>("video") ?: false
                        if (bytes == null) {
                            result.error("args", "Görsel yok", null)
                        } else {
                            result.success(shareToInstagram(bytes, story, appId, video))
                        }
                    }
                    "shareMany" -> {
                        val list = call.argument<List<ByteArray>>("images")
                        if (list.isNullOrEmpty()) {
                            result.error("args", "Görsel yok", null)
                        } else {
                            result.success(shareManyToInstagram(list))
                        }
                    }
                    "whatsapp" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("args", "Video yok", null)
                        } else {
                            val asVideo = call.argument<Boolean>("asVideo") ?: false
                            result.success(shareVideoToWhatsApp(bytes, asVideo))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // Kimlik doğrulama: NFC kapalıysa telefonun NFC ayarını açar.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ligmasasi/nfc")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openSettings" -> result.success(openNfcSettings())
                    else -> result.notImplemented()
                }
            }
    }

    private fun openNfcSettings(): Boolean {
        for (action in listOf(Settings.ACTION_NFC_SETTINGS, Settings.ACTION_WIRELESS_SETTINGS)) {
            try {
                startActivity(Intent(action))
                return true
            } catch (_: ActivityNotFoundException) {
            }
        }
        return false
    }

    private fun igInstalled(): Boolean = try {
        packageManager.getPackageInfo(IG, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    // Afişi (ya da gol kesiti MP4'ünü) Instagram'ın hikâye düzenleyicisinde ya
    // da gönderi ekranında açar. Paylaşım Instagram'da o an açık olan hesaptan
    // yapılır.
    private fun shareToInstagram(
        bytes: ByteArray,
        story: Boolean,
        appId: String?,
        video: Boolean = false,
    ): Boolean {
        val dir = File(cacheDir, "ig_share").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val mime = if (video) "video/mp4" else "image/png"
        val file = File(dir, "${if (video) "gol" else "afis"}_${System.currentTimeMillis()}.${if (video) "mp4" else "png"}")
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(this, "$packageName.igshare", file)
        grantUriPermission(IG, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)

        val intent = if (story) {
            Intent("com.instagram.share.ADD_TO_STORY").apply {
                setDataAndType(uri, mime)
                if (!appId.isNullOrBlank()) putExtra("source_application", appId)
            }
        } else {
            Intent(Intent.ACTION_SEND).apply {
                type = mime
                putExtra(Intent.EXTRA_STREAM, uri)
            }
        }
        intent.setPackage(IG)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)

        if (!story) {
            // Instagram'ın gönderi (feed) ekranı; bulunamazsa Instagram kendi
            // seçim ekranını (gönderi / hikâye / mesaj) gösterir.
            val feed = packageManager.queryIntentActivities(intent, 0).firstOrNull {
                it.activityInfo.name.endsWith(".ShareHandlerActivity")
            }
            if (feed != null) intent.setClassName(IG, feed.activityInfo.name)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    // Birden çok görseli (afiş + maç fotoğrafları, en çok 10) Instagram'ın
    // gönderi (feed) ekranında çoklu gönderi olarak açar; sıra listedeki
    // sıradır. Hikâye / Reels / mesaj ekranlarına gönderilmez: çoklu görseli
    // alan bir gönderi ekranı yoksa açmadan "none" döner (uygulama galeri
    // yoluna geçer). Açıldıysa "feed".
    private fun shareManyToInstagram(images: List<ByteArray>): String {
        val dir = File(cacheDir, "ig_share").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val stamp = System.currentTimeMillis()
        val uris = ArrayList<Uri>()
        images.take(10).forEachIndexed { i, bytes ->
            // PNG imzası: afiş PNG, fotoğraflar JPEG.
            val png = bytes.size > 4 && bytes[0] == 0x89.toByte() && bytes[1] == 0x50.toByte()
            val file = File(dir, "gonderi_${stamp}_${i + 1}.${if (png) "png" else "jpg"}")
            file.writeBytes(bytes)
            val uri = FileProvider.getUriForFile(this, "$packageName.igshare", file)
            grantUriPermission(IG, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            uris.add(uri)
        }
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "image/*"
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            setPackage(IG)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val skip = listOf("story", "reel", "clips", "direct", "thread", "message", "chat")
        val targets = packageManager.queryIntentActivities(intent, 0)
            .map { it.activityInfo.name }
            .filter { name -> skip.none { name.lowercase().contains(it) } }
        val feed = targets.firstOrNull { it.endsWith(".ShareHandlerActivity") }
            ?: targets.firstOrNull()
            ?: return "none"
        intent.setClassName(IG, feed)
        return try {
            startActivity(intent)
            "feed"
        } catch (_: ActivityNotFoundException) {
            "none"
        }
    }

    // Gol videosunu WhatsApp'ta BELGE olarak açar: video türüyle gönderilince
    // WhatsApp yeniden sıkıştırıp kaliteyi düşürüyor; belge olarak dosya
    // olduğu gibi gider. WhatsApp yoksa WhatsApp Business; ikisi de yoksa false.
    // asVideo: yatay kesit VİDEO olarak gider (WhatsApp önizlemesi açılır,
    // kullanıcı HD seçebilir).
    private fun shareVideoToWhatsApp(bytes: ByteArray, asVideo: Boolean = false): Boolean {
        val dir = File(cacheDir, "ig_share").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, "gol_${System.currentTimeMillis()}.mp4")
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(this, "$packageName.igshare", file)
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = if (asVideo) "video/mp4" else "application/octet-stream"
                putExtra(Intent.EXTRA_STREAM, uri)
                setPackage(pkg)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try {
                grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: IllegalArgumentException) {
            }
        }
        return false
    }

    companion object {
        private const val IG = "com.instagram.android"
    }
}
