package gr.carpool.app.flutter

import android.content.Context
import android.content.Intent
import android.os.Build
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

/**
 * Whether this phone recognises Greek by itself. Without its own recogniser the
 * speech would go to a server, so then the answer is no. Asks for nothing.
 */
fun hasGreekOnDevice(context: Context, answer: (Boolean) -> Unit) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        !SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
    ) {
        answer(false)
        return
    }
    // Before Android 13 the languages cannot be asked; the first listen says.
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
        answer(true)
        return
    }
    val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "el-GR")
    var answered = false
    fun done(greek: Boolean) {
        if (answered) return
        answered = true
        recognizer.destroy()
        answer(greek)
    }
    recognizer.checkRecognitionSupport(
        intent,
        context.mainExecutor,
        object : RecognitionSupportCallback {
            override fun onSupportResult(support: RecognitionSupport) =
                done(support.installedOnDeviceLanguages.any { it.startsWith("el") })

            // It may refuse to say before the microphone is allowed.
            override fun onError(error: Int) = done(true)
        },
    )
}
