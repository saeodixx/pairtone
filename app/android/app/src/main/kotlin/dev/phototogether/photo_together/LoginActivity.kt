package dev.phototogether.photo_together

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/// 로그인을 마친 브라우저가 pairtone://login 으로 여는 곳. 화면 없이 앱에 넘기고 끝난다
class LoginActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val back = MainActivity.back
        if (back != null) back(intent.dataString)
        else startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        finish()
    }
}
