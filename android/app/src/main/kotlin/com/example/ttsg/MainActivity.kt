package com.example.ttsg

import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val channelName = "ttsg/native_tts"
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pendingSpeak: (() -> Unit)? = null
    private var currentResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        tts = TextToSpeech(this, this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = call.argument<String>("text").orEmpty()
                        val locale = call.argument<String>("locale") ?: "en-US"
                        val speed = call.argument<Double>("speed") ?: 1.0
                        speak(text, locale, speed.toFloat(), result)
                    }
                    "stop" -> {
                        tts?.stop()
                        currentResult?.success(null)
                        currentResult = null
                        result.success(null)
                    }
                    "setSpeed" -> {
                        val speed = call.argument<Double>("speed") ?: 1.0
                        tts?.setSpeechRate(speed.toFloat().coerceIn(0.5f, 2.0f))
                        result.success(null)
                    }
                    "configDirectory" -> result.success(filesDir.absolutePath)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onInit(status: Int) {
        ready = status == TextToSpeech.SUCCESS
        pendingSpeak?.invoke()
        pendingSpeak = null
    }

    private fun speak(
        text: String,
        localeTag: String,
        speed: Float,
        result: MethodChannel.Result,
    ) {
        if (!ready) {
            pendingSpeak = { speak(text, localeTag, speed, result) }
            return
        }

        val engine = tts
        if (engine == null) {
            result.error("tts_unavailable", "Android TextToSpeech is unavailable.", null)
            return
        }

        currentResult?.success(null)
        currentResult = result
        engine.stop()
        engine.language = Locale.forLanguageTag(localeTag)
        engine.setSpeechRate(speed.coerceIn(0.5f, 2.0f))

        val utteranceId = "ttsg-${System.nanoTime()}"
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) = Unit

            override fun onDone(doneId: String?) {
                runOnUiThread {
                    currentResult?.success(null)
                    currentResult = null
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(errorId: String?) {
                runOnUiThread {
                    currentResult?.error("tts_error", "Android TextToSpeech failed.", null)
                    currentResult = null
                }
            }
        })

        val status = engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
        if (status == TextToSpeech.ERROR) {
            currentResult = null
            result.error("tts_error", "Android TextToSpeech rejected the text.", null)
        }
    }

    override fun onDestroy() {
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
