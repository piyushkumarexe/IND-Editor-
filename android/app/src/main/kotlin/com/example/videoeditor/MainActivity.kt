package com.example.videoeditor

import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate

class MainActivity : FlutterActivity() {
    private val exportChannelName = "capcut/export_gallery"
    private val appInfoChannelName = "capcut/app_info"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, exportChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveVideoToGallery" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val displayName = call.argument<String>("displayName") ?: "capcut_export_${System.currentTimeMillis()}.mp4"
                    if (sourcePath.isNullOrBlank()) {
                        result.error("missing_source", "Missing source export path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val response = saveVideoToGallery(sourcePath, displayName)
                        result.success(response)
                    } catch (error: Exception) {
                        result.error("gallery_save_failed", error.message ?: "Failed to save video to gallery", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appInfoChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "getSignatureInfo" -> {
                    try {
                        result.success(getSignatureInfo())
                    } catch (error: Exception) {
                        result.error("signature_info_failed", error.message ?: "Failed to read app signature", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getSignatureInfo(): Map<String, Any?> {
        val packageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
        }

        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageInfo.signingInfo?.apkContentsSigners?.toList().orEmpty()
        } else {
            @Suppress("DEPRECATION")
            packageInfo.signatures?.toList().orEmpty()
        }

        val signature = signatures.firstOrNull()
            ?: throw IllegalStateException("No APK signing certificate found")
        val certFactory = CertificateFactory.getInstance("X509")
        val certificate = certFactory.generateCertificate(signature.toByteArray().inputStream()) as X509Certificate
        val encoded = certificate.encoded

        return mapOf(
            "packageName" to packageName,
            "sha1" to fingerprint(encoded, "SHA-1"),
            "sha256" to fingerprint(encoded, "SHA-256"),
            "subject" to certificate.subjectDN.toString(),
            "issuer" to certificate.issuerDN.toString(),
            "versionName" to packageInfo.versionName,
            "versionCode" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) packageInfo.longVersionCode else @Suppress("DEPRECATION") packageInfo.versionCode.toLong()
        )
    }

    private fun fingerprint(bytes: ByteArray, algorithm: String): String {
        return MessageDigest.getInstance(algorithm)
            .digest(bytes)
            .joinToString(":") { "%02X".format(it) }
    }

    private fun saveVideoToGallery(sourcePath: String, displayName: String): Map<String, Any?> {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists() || sourceFile.length() <= 0L) {
            throw IllegalArgumentException("Exported file does not exist or is empty: $sourcePath")
        }

        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            saveVideoWithMediaStore(sourceFile, displayName)
        } else {
            saveVideoLegacy(sourceFile, displayName)
        }
    }

    private fun saveVideoWithMediaStore(sourceFile: File, displayName: String): Map<String, Any?> {
        val resolver = applicationContext.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, sanitizeDisplayName(displayName))
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/IND Editor")
            put(MediaStore.Video.Media.IS_PENDING, 1)
            put(MediaStore.Video.Media.SIZE, sourceFile.length())
            put(MediaStore.Video.Media.DATE_ADDED, System.currentTimeMillis() / 1000)
        }

        val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("MediaStore insert returned null")

        try {
            resolver.openOutputStream(uri)?.use { output ->
                FileInputStream(sourceFile).use { input -> input.copyTo(output) }
            } ?: throw IllegalStateException("Unable to open MediaStore output stream")

            val completedValues = ContentValues().apply {
                put(MediaStore.Video.Media.IS_PENDING, 0)
                put(MediaStore.Video.Media.SIZE, sourceFile.length())
            }
            resolver.update(uri, completedValues, null, null)
            return mapOf(
                "uri" to uri.toString(),
                "path" to "Movies/IND Editor/${sanitizeDisplayName(displayName)}",
                "bytes" to sourceFile.length(),
                "verified" to true
            )
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }

    private fun saveVideoLegacy(sourceFile: File, displayName: String): Map<String, Any?> {
        val moviesDir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES), "IND Editor")
        if (!moviesDir.exists() && !moviesDir.mkdirs()) {
            throw IllegalStateException("Unable to create Movies/IND Editor directory")
        }

        val destination = File(moviesDir, sanitizeDisplayName(displayName))
        FileInputStream(sourceFile).use { input ->
            FileOutputStream(destination).use { output -> input.copyTo(output) }
        }
        if (!destination.exists() || destination.length() != sourceFile.length()) {
            throw IllegalStateException("Gallery save verification failed")
        }

        MediaScannerConnection.scanFile(
            applicationContext,
            arrayOf(destination.absolutePath),
            arrayOf("video/mp4"),
            null
        )

        return mapOf(
            "uri" to Uri.fromFile(destination).toString(),
            "path" to destination.absolutePath,
            "bytes" to destination.length(),
            "verified" to true
        )
    }

    private fun sanitizeDisplayName(name: String): String {
        val cleaned = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
        return if (cleaned.lowercase().endsWith(".mp4")) cleaned else "$cleaned.mp4"
    }
}
