package com.example.dge_app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Address
import android.location.Geocoder
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.security.MessageDigest
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var microphoneRequest: MethodChannel.Result? = null
    private val microphoneRequestCode = 1847

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dge.app/mobile")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestMicrophone" -> requestMicrophone(result)
                    "androidMapsConfiguration" -> result.success(androidMapsConfiguration())
                    "signingCertificateSha1" -> result.success(signingCertificateSha1())
                    "searchRideAddress" -> searchRideAddress(call.arguments as? String, result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dge.app/email")
            .setMethodCallHandler { call, result ->
                if (call.method != "openInbox") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent.makeMainSelectorActivity(
                        Intent.ACTION_MAIN,
                        Intent.CATEGORY_APP_EMAIL,
                    ))
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun androidMapsConfiguration(): Map<String, Any?> {
        val metadata = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
            .metaData
        return mapOf(
            "mapEnabled" to !metadata?.getString("com.google.android.geo.API_KEY").isNullOrBlank(),
            "ridesKey" to metadata?.getString("com.dge.app.LOCAL_RIDES_KEY"),
        )
    }

    @Suppress("DEPRECATION")
    private fun searchRideAddress(input: String?, result: MethodChannel.Result) {
        val query = input?.trim().orEmpty()
        if (query.length !in 3..200) {
            result.success(emptyList<Any>())
            return
        }
        if (!Geocoder.isPresent()) {
            result.error("geocoder_unavailable", null, null)
            return
        }

        val geocoder = Geocoder(applicationContext)
        fun deliver(addresses: List<Address>) = runOnUiThread {
            result.success(addresses.mapNotNull { address ->
                if (!address.hasLatitude() || !address.hasLongitude()) return@mapNotNull null
                val label = address.getAddressLine(0)?.takeIf { it.isNotBlank() }
                    ?: listOfNotNull(address.featureName, address.locality, address.countryName)
                        .filter { it.isNotBlank() }.distinct().joinToString(", ")
                if (label.isBlank()) return@mapNotNull null
                mapOf(
                    "label" to label,
                    "latitude" to address.latitude,
                    "longitude" to address.longitude,
                )
            }.distinct())
        }
        fun fail() = runOnUiThread { result.error("geocoder_failed", null, null) }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            geocoder.getFromLocationName(query, 6, object : Geocoder.GeocodeListener {
                override fun onGeocode(addresses: MutableList<Address>) = deliver(addresses)
                override fun onError(errorMessage: String?) = fail()
            })
        } else {
            thread(name = "ride-address-search") {
                try {
                    deliver(geocoder.getFromLocationName(query, 6).orEmpty())
                } catch (_: IOException) {
                    fail()
                }
            }
        }
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        val permission = Manifest.permission.RECORD_AUDIO
        when {
            checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED ->
                result.success(true)
            microphoneRequest != null -> result.success(false)
            else -> {
                microphoneRequest = result
                requestPermissions(arrayOf(permission), microphoneRequestCode)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == microphoneRequestCode) {
            microphoneRequest?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            microphoneRequest = null
        }
    }

    @Suppress("DEPRECATION")
    private fun signingCertificateSha1(): String? {
        val signature = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners?.firstOrNull()
        } else {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                .signatures?.firstOrNull()
        } ?: return null
        return MessageDigest.getInstance("SHA-1")
            .digest(signature.toByteArray())
            .joinToString("") { "%02X".format(it) }
    }

}
