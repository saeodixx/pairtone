package dev.phototogether.photo_together

import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var waiting: MethodChannel.Result? = null
    private var left = false

    /// 앱 위에 브라우저를 띄운다. 로그인을 마치면 돌아온 주소를, 그냥 닫으면 null을 준다
    private fun openLogin(url: String, result: MethodChannel.Result) {
        waiting?.success(null)
        waiting = result
        left = false
        back = { finishLogin(it) }
        // 이 값이 있으면 크롬 같은 브라우저가 앱 위에 얇은 창으로 뜬다
        val tab = Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).putExtras(tab))
        } catch (e: ActivityNotFoundException) {
            waiting = null
            result.error("browser", null, null)
        }
    }

    private fun finishLogin(url: String?) {
        waiting?.success(url)
        waiting = null
        // 위에 떠 있는 브라우저 창을 닫는다
        startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
    }

    override fun onPause() {
        super.onPause()
        left = true
    }

    override fun onResume() {
        super.onResume()
        val was = waiting ?: return
        if (!left) return
        window.decorView.postDelayed({
            if (waiting === was) {
                waiting = null
                was.success(null)
            }
        }, 500)
    }

    override fun onDestroy() {
        if (isFinishing) back = null
        super.onDestroy()
    }

    companion object {
        var back: ((String?) -> Unit)? = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pairtone/login").setMethodCallHandler { call, result ->
            if (call.method == "open") openLogin(call.arguments as String, result) else result.notImplemented()
        }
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
