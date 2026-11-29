package com.tgfn.scratch

import android.os.Bundle
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity

class MainActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val view = TextView(this).apply {
            text = "com.tgfn.scratch — Release build OK"
            textSize = 18f
            setPadding(48, 96, 48, 96)
        }
        setContentView(view)
    }
}
