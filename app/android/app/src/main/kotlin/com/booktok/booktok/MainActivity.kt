package com.booktok.booktok

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Ícones do app: cada um é um <activity-alias> no AndroidManifest; só um fica ligado.
    private val icons = listOf("a", "b", "c", "d")

    private fun alias(key: String) = ComponentName(packageName, "$packageName.Icon${key.uppercase()}")

    private fun currentIcon(): String = icons.firstOrNull { key ->
        when (packageManager.getComponentEnabledSetting(alias(key))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> key == "a"
            else -> false
        }
    } ?: "a"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lido/app_icon").setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> result.success(currentIcon())
                "set" -> {
                    val key = call.arguments as? String
                    if (key == null || key !in icons) {
                        result.error("bad_icon", "Ícone desconhecido: $key", null)
                    } else {
                        // Liga o novo antes de desligar os outros, para o app nunca ficar sem ícone.
                        packageManager.setComponentEnabledSetting(
                            alias(key), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                        for (other in icons) if (other != key) {
                            packageManager.setComponentEnabledSetting(
                                alias(other), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                        }
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
