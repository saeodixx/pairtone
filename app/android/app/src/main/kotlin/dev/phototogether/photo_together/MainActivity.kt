package dev.phototogether.photo_together

import android.graphics.Rect
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 화면 끝의 손잡이를 밀 때 폰의 '뒤로 가기' 제스처가 먼저 먹지 않게 그 자리만 뺀다
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pairtone/edge").setMethodCallHandler { call, result ->
            if (call.method != "keep") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val at = call.arguments as? List<*>
                window.decorView.systemGestureExclusionRects = if (at == null) emptyList() else {
                    val (left, top, right, bottom) = at.map { (it as Number).toInt() }
                    listOf(Rect(left, top, right, bottom))
                }
            }
            result.success(null)
        }
    }
}
