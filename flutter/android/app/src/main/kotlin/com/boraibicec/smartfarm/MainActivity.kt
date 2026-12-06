package com.boraibicec.smartfarm

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.PatternMatcher
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// ต่อ Wi-Fi ของกล่อง (SmartFarm-xxxxxx) ให้เองโดยไม่ต้องเข้า "ตั้งค่า"
/// ใช้ WifiNetworkSpecifier (Android 10+) ระบบจะถามผู้ใช้หนึ่งครั้ง
/// ผลลัพธ์: joined | cancelled | unsupported | failed
class MainActivity : FlutterActivity() {
    private var callback: ConnectivityManager.NetworkCallback? = null

    private fun cm(): ConnectivityManager =
        getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smartfarm/boxwifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "join" -> join(
                        call.argument<String>("prefix") ?: "SmartFarm-",
                        call.argument<String>("password") ?: "",
                        result,
                    )
                    "leave" -> {
                        leave()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun join(prefix: String, password: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success("unsupported")
            return
        }
        leave()
        var replied = false
        fun reply(value: String) {
            if (replied) return
            replied = true
            runOnUiThread { result.success(value) }
        }
        try {
            val spec = WifiNetworkSpecifier.Builder()
                .setSsidPattern(PatternMatcher(prefix, PatternMatcher.PATTERN_PREFIX))
                .setWpa2Passphrase(password)
                .build()
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .setNetworkSpecifier(spec)
                .build()
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    // ให้การเชื่อมต่อของแอปทั้งหมดไปทางกล่องจนกว่าจะเรียก leave
                    cm().bindProcessToNetwork(network)
                    reply("joined")
                }

                override fun onUnavailable() {
                    reply("cancelled")
                }
            }
            callback = cb
            cm().requestNetwork(request, cb, 60_000)
        } catch (e: SecurityException) {
            reply("failed")
        } catch (e: Exception) {
            reply("failed")
        }
    }

    private fun leave() {
        try {
            cm().bindProcessToNetwork(null)
        } catch (_: Exception) {
        }
        callback?.let {
            try {
                cm().unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        callback = null
    }

    override fun onDestroy() {
        leave()
        super.onDestroy()
    }
}
