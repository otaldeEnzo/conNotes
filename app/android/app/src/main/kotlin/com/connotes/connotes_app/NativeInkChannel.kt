package com.connotes.connotes_app

import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.vision.digitalink.DigitalInkRecognition
import com.google.mlkit.vision.digitalink.DigitalInkRecognitionModel
import com.google.mlkit.vision.digitalink.DigitalInkRecognitionModelIdentifier
import com.google.mlkit.vision.digitalink.DigitalInkRecognizer
import com.google.mlkit.vision.digitalink.DigitalInkRecognizerOptions
import com.google.mlkit.vision.digitalink.Ink
import com.google.mlkit.vision.digitalink.RecognitionContext
import com.google.mlkit.vision.digitalink.WritingArea
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ConcurrentHashMap

class NativeInkChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL_NAME = "connotes/native_ink"
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val recognizers = ConcurrentHashMap<String, DigitalInkRecognizer>()
    private val remoteModelManager = RemoteModelManager.getInstance()

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "recognizeStrokes" -> handleRecognizeStrokes(call, result)
            "ensureModelDownloaded" -> handleEnsureModelDownloaded(call, result)
            else -> result.notImplemented()
        }
    }

    private fun resolveModel(languageTag: String): DigitalInkRecognitionModel? {
        val candidates = listOf(languageTag, "pt-BR", "pt", "en-US", "en")
        for (tag in candidates) {
            try {
                val identifier = DigitalInkRecognitionModelIdentifier.fromLanguageTag(tag)
                if (identifier != null) {
                    return DigitalInkRecognitionModel.builder(identifier).build()
                }
            } catch (_: Exception) {
            }
        }
        return null
    }

    private fun handleEnsureModelDownloaded(call: MethodCall, result: MethodChannel.Result) {
        val languageTag = (call.argument<String>("languageTag") ?: "pt").trim()
        val model = resolveModel(languageTag)
        if (model == null) {
            result.success(false)
            return
        }
        remoteModelManager.isModelDownloaded(model)
            .addOnSuccessListener { downloaded ->
                if (downloaded) {
                    result.success(true)
                } else {
                    val conditions = DownloadConditions.Builder().build()
                    remoteModelManager.download(model, conditions)
                        .addOnSuccessListener { result.success(true) }
                        .addOnFailureListener { result.success(false) }
                }
            }
            .addOnFailureListener { result.success(false) }
    }

    private fun handleRecognizeStrokes(call: MethodCall, result: MethodChannel.Result) {
        val rawStrokes = call.argument<List<*>>("strokes")
        if (rawStrokes.isNullOrEmpty()) {
            result.success(null)
            return
        }
        val cellWidth = (call.argument<Number>("cellWidth")?.toFloat() ?: 120f).coerceAtLeast(16f)
        val cellHeight = (call.argument<Number>("cellHeight")?.toFloat() ?: 40f).coerceAtLeast(16f)
        val languageTag = (call.argument<String>("languageTag") ?: "pt").trim()

        val inkBuilder = Ink.builder()
        var timestamp = 0L
        var hasPoints = false

        for (rawStroke in rawStrokes) {
            val points = rawStroke as? List<*> ?: continue
            if (points.isEmpty()) continue
            val strokeBuilder = Ink.Stroke.builder()
            for (rawPt in points) {
                val coords = rawPt as? List<*> ?: continue
                if (coords.size < 2) continue
                val x = (coords[0] as? Number)?.toFloat() ?: continue
                val y = (coords[1] as? Number)?.toFloat() ?: continue
                timestamp += 16L
                strokeBuilder.addPoint(Ink.Point.create(x, y, timestamp))
                hasPoints = true
            }
            val builtStroke = strokeBuilder.build()
            if (builtStroke.points.isNotEmpty()) {
                inkBuilder.addStroke(builtStroke)
            }
            timestamp += 64L
        }

        if (!hasPoints) {
            result.success(null)
            return
        }

        val model = resolveModel(languageTag)
        if (model == null) {
            result.success(null)
            return
        }

        val ink = inkBuilder.build()
        val recognitionContext = RecognitionContext.builder()
            .setPreContext("")
            .setWritingArea(WritingArea(cellWidth, cellHeight))
            .build()

        remoteModelManager.isModelDownloaded(model)
            .addOnSuccessListener { downloaded ->
                if (!downloaded) {
                    // Trigger background download so subsequent strokes use ML Kit seamlessly.
                    val conditions = DownloadConditions.Builder().build()
                    remoteModelManager.download(model, conditions)
                    result.success(null)
                    return@addOnSuccessListener
                }

                val recognizer = recognizers.computeIfAbsent(languageTag) {
                    DigitalInkRecognition.getClient(
                        DigitalInkRecognizerOptions.builder(model).build()
                    )
                }

                recognizer.recognize(ink, recognitionContext)
                    .addOnSuccessListener { recognitionResult ->
                        val candidates = recognitionResult.candidates
                            .map { it.text.trim() }
                            .filter { it.isNotEmpty() }
                            .distinct()
                        result.success(
                            mapOf(
                                "candidates" to candidates,
                                "engine" to "android_mlkit_ink"
                            )
                        )
                    }
                    .addOnFailureListener {
                        result.success(null)
                    }
            }
            .addOnFailureListener {
                result.success(null)
            }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        for (recognizer in recognizers.values) {
            try {
                recognizer.close()
            } catch (_: Exception) {
            }
        }
        recognizers.clear()
    }
}
