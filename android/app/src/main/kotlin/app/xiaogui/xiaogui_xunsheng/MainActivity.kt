package app.xiaogui.xiaogui_xunsheng

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var permissionResult: MethodChannel.Result? = null
    private var eventSink: EventChannel.EventSink? = null
    private lateinit var analyzer: SoundAnalyzer

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        analyzer = SoundAnalyzer(applicationContext) { frame ->
            mainHandler.post { eventSink?.success(frame) }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCapabilities" -> result.success(analyzer.capabilities())
                    "requestMicrophonePermission" -> requestMicrophonePermission(result)
                    "start" -> {
                        val target = call.argument<Double>("targetFrequency")
                        analyzer.start(target)
                        result.success(null)
                    }
                    "setTargetFrequency" -> {
                        analyzer.setTargetFrequency(call.argument<Double>("targetFrequency"))
                        result.success(null)
                    }
                    "stop" -> {
                        analyzer.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    override fun onDestroy() {
        analyzer.stop()
        super.onDestroy()
    }

    private fun requestMicrophonePermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        permissionResult = result
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_RECORD_AUDIO)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_RECORD_AUDIO) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            permissionResult?.success(granted)
            permissionResult = null
        }
    }

    companion object {
        private const val METHOD_CHANNEL = "xiaogui_xunsheng/audio"
        private const val EVENT_CHANNEL = "xiaogui_xunsheng/audio_frames"
        private const val REQUEST_RECORD_AUDIO = 8142
    }
}

private class SoundAnalyzer(
    private val context: Context,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    @Volatile
    private var running = false

    @Volatile
    private var targetFrequency: Double? = null

    private var worker: Thread? = null
    private var smoothedTargetEnergy = 0.0
    private var smoothedNoiseEnergy = 0.0
    private val targetHistory = ArrayDeque<Double>()
    private val peakMemory = DoubleArray(FFT_SIZE / 2)
    private var currentChannelCount = 1

    fun start(target: Double?) {
        targetFrequency = target
        if (running) return
        running = true
        worker = thread(name = "xiaogui-sound-analyzer", start = true) {
            runAnalyzer()
        }
    }

    fun setTargetFrequency(frequency: Double?) {
        targetFrequency = frequency
        if (frequency == null) {
            targetHistory.clear()
            smoothedTargetEnergy = 0.0
        }
    }

    fun stop() {
        running = false
        worker?.interrupt()
        worker = null
    }

    fun capabilities(): Map<String, Any?> {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val inputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
        val microphones = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                audioManager.microphones
            } catch (_: Exception) {
                emptyList()
            }
        } else {
            emptyList()
        }
        val details = mutableListOf<String>()
        inputDevices.take(6).forEach { device ->
            details.add("${device.productName ?: "输入设备"} · ${device.typeName()}")
        }
        val preferredChannels = supportedChannelCount()
        return mapOf(
            "inputDeviceCount" to inputDevices.size,
            "microphoneCount" to microphones.size,
            "supportsUnprocessed" to supportsUnprocessedAudio(),
            "channelCount" to preferredChannels,
            "details" to details,
        )
    }

    private fun runAnalyzer() {
        val recorder = createRecorder()
        if (recorder == null) {
            emit(errorFrame("没有可用的麦克风输入。"))
            running = false
            return
        }
        currentChannelCount = max(1, recorder.channelCount)
        val buffer = ShortArray(FFT_SIZE * currentChannelCount)
        val mono = DoubleArray(FFT_SIZE)
        val perChannelTarget = DoubleArray(max(2, currentChannelCount))
        try {
            recorder.startRecording()
            while (running) {
                val read = recorder.read(buffer, 0, buffer.size)
                if (read <= 0) continue
                val framesRead = min(FFT_SIZE, read / currentChannelCount)
                for (i in 0 until framesRead) {
                    var sum = 0.0
                    for (ch in 0 until currentChannelCount) {
                        sum += buffer[i * currentChannelCount + ch] / 32768.0
                    }
                    val sample = sum / currentChannelCount
                    val window = 0.5 - 0.5 * cos(2.0 * PI * i / (FFT_SIZE - 1))
                    mono[i] = sample * window
                }
                for (i in framesRead until FFT_SIZE) mono[i] = 0.0
                val magnitudes = fftMagnitudes(mono)
                updatePeakMemory(magnitudes)
                val spectrum = displaySpectrum(magnitudes)
                val peaks = recommendPeaks(magnitudes)
                val target = targetFrequency
                val targetEnergy = if (target != null) bandEnergy(magnitudes, target) else 0.0
                val noiseEnergy = broadNoiseEnergy(magnitudes, target)
                smoothedTargetEnergy = smooth(smoothedTargetEnergy, targetEnergy, 0.18)
                smoothedNoiseEnergy = smooth(smoothedNoiseEnergy, noiseEnergy, 0.08)
                updateHistory(smoothedTargetEnergy)
                val trend = targetTrend(target, smoothedTargetEnergy, smoothedNoiseEnergy)
                val directionBias = if (target != null && currentChannelCount > 1) {
                    estimateChannelBias(buffer, framesRead, target, perChannelTarget)
                } else {
                    0.0
                }
                emit(
                    mapOf(
                        "sampleRate" to SAMPLE_RATE,
                        "channelCount" to currentChannelCount,
                        "spectrum" to spectrum,
                        "peaks" to peaks,
                        "targetFrequency" to target,
                        "targetEnergy" to normalizedEnergy(smoothedTargetEnergy),
                        "noiseEnergy" to normalizedEnergy(smoothedNoiseEnergy),
                        "snr" to snrDb(smoothedTargetEnergy, smoothedNoiseEnergy),
                        "trend" to trend,
                        "confidence" to confidence(smoothedTargetEnergy, smoothedNoiseEnergy, trend),
                        "directionBias" to directionBias,
                        "microphoneSummary" to microphoneSummary(),
                        "message" to messageFor(trend, currentChannelCount),
                    ),
                )
            }
        } catch (error: SecurityException) {
            emit(errorFrame("麦克风权限不可用。"))
        } catch (error: Exception) {
            emit(errorFrame("声音分析中断：${error.message ?: "未知错误"}"))
        } finally {
            try {
                recorder.stop()
            } catch (_: Exception) {
            }
            recorder.release()
            running = false
        }
    }

    private fun createRecorder(): AudioRecord? {
        val sourceOrder = if (supportsUnprocessedAudio()) {
            listOf(MediaRecorder.AudioSource.UNPROCESSED, MediaRecorder.AudioSource.MIC)
        } else {
            listOf(MediaRecorder.AudioSource.MIC)
        }
        val channelMasks = listOf(AudioFormat.CHANNEL_IN_STEREO, AudioFormat.CHANNEL_IN_MONO)
        for (source in sourceOrder) {
            for (mask in channelMasks) {
                val minBuffer = AudioRecord.getMinBufferSize(
                    SAMPLE_RATE,
                    mask,
                    AudioFormat.ENCODING_PCM_16BIT,
                )
                if (minBuffer <= 0) continue
                val channelCount = if (mask == AudioFormat.CHANNEL_IN_STEREO) 2 else 1
                val bufferBytes = max(minBuffer, FFT_SIZE * channelCount * 2 * 4)
                try {
                    val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        AudioRecord.Builder()
                            .setAudioSource(source)
                            .setAudioFormat(
                                AudioFormat.Builder()
                                    .setSampleRate(SAMPLE_RATE)
                                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                    .setChannelMask(mask)
                                    .build(),
                            )
                            .setBufferSizeInBytes(bufferBytes)
                            .build()
                    } else {
                        @Suppress("DEPRECATION")
                        AudioRecord(
                            source,
                            SAMPLE_RATE,
                            mask,
                            AudioFormat.ENCODING_PCM_16BIT,
                            bufferBytes,
                        )
                    }
                    if (recorder.state == AudioRecord.STATE_INITIALIZED) {
                        return recorder
                    }
                    recorder.release()
                } catch (_: Exception) {
                }
            }
        }
        return null
    }

    private fun supportedChannelCount(): Int {
        val stereo = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_STEREO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        return if (stereo > 0) 2 else 1
    }

    private fun supportsUnprocessedAudio(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return false
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return audioManager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"
    }

    private fun updatePeakMemory(magnitudes: DoubleArray) {
        for (i in magnitudes.indices) {
            peakMemory[i] = smooth(peakMemory[i], magnitudes[i], 0.12)
        }
    }

    private fun recommendPeaks(magnitudes: DoubleArray): List<Map<String, Any?>> {
        val candidates = mutableListOf<PeakCandidate>()
        val minBin = frequencyToBin(80.0)
        val maxBin = min(frequencyToBin(10000.0), magnitudes.lastIndex - 1)
        for (i in minBin + 2 until maxBin - 2) {
            val value = peakMemory[i]
            if (value < 0.0004) continue
            val localMax = value > peakMemory[i - 1] &&
                value > peakMemory[i + 1] &&
                value > peakMemory[i - 2] &&
                value > peakMemory[i + 2]
            if (!localMax) continue
            val frequency = binToFrequency(i)
            val floor = localFloor(peakMemory, i)
            val prominence = value / max(0.000001, floor)
            if (prominence < 2.2) continue
            val stability = (1.0 - abs(magnitudes[i] - value) / max(value, 0.000001)).coerceIn(0.0, 1.0)
            val score = prominence * 0.65 + stability * 1.4 + log10(1.0 + value * 200.0)
            candidates.add(PeakCandidate(frequency, value, stability, score))
        }
        return candidates
            .sortedByDescending { it.score }
            .take(4)
            .mapIndexed { index, peak ->
                mapOf(
                    "frequency" to peak.frequency,
                    "energy" to normalizedEnergy(peak.energy),
                    "stability" to peak.stability,
                    "label" to labelForPeak(index, peak.frequency),
                )
            }
    }

    private fun displaySpectrum(magnitudes: DoubleArray): List<Double> {
        val minLog = ln(40.0)
        val maxLog = ln(10000.0)
        return List(SPECTRUM_BUCKETS) { bucket ->
            val startFreq = kotlin.math.exp(minLog + (maxLog - minLog) * bucket / SPECTRUM_BUCKETS)
            val endFreq = kotlin.math.exp(minLog + (maxLog - minLog) * (bucket + 1) / SPECTRUM_BUCKETS)
            val startBin = frequencyToBin(startFreq).coerceIn(1, magnitudes.lastIndex)
            val endBin = frequencyToBin(endFreq).coerceIn(startBin, magnitudes.lastIndex)
            var maxValue = 0.0
            for (bin in startBin..endBin) {
                maxValue = max(maxValue, peakMemory[bin])
            }
            (log10(1.0 + maxValue * 250.0) / 2.2).coerceIn(0.0, 1.0)
        }
    }

    private fun bandEnergy(magnitudes: DoubleArray, frequency: Double): Double {
        val width = max(35.0, frequency * 0.055)
        val start = frequencyToBin(frequency - width).coerceIn(1, magnitudes.lastIndex)
        val end = frequencyToBin(frequency + width).coerceIn(start, magnitudes.lastIndex)
        var energy = 0.0
        for (bin in start..end) {
            energy += magnitudes[bin].pow(2.0)
        }
        return sqrt(energy / max(1, end - start + 1))
    }

    private fun broadNoiseEnergy(magnitudes: DoubleArray, target: Double?): Double {
        val start = frequencyToBin(80.0)
        val end = frequencyToBin(10000.0).coerceAtMost(magnitudes.lastIndex)
        val skipStart = target?.let { frequencyToBin(it - max(80.0, it * 0.11)) } ?: -1
        val skipEnd = target?.let { frequencyToBin(it + max(80.0, it * 0.11)) } ?: -1
        var energy = 0.0
        var count = 0
        for (bin in start..end) {
            if (bin in skipStart..skipEnd) continue
            energy += magnitudes[bin].pow(2.0)
            count += 1
        }
        return sqrt(energy / max(1, count))
    }

    private fun estimateChannelBias(
        buffer: ShortArray,
        framesRead: Int,
        target: Double,
        scratch: DoubleArray,
    ): Double {
        if (currentChannelCount < 2) return 0.0
        val samples = DoubleArray(FFT_SIZE)
        for (ch in 0 until min(2, currentChannelCount)) {
            for (i in 0 until framesRead) {
                val window = 0.5 - 0.5 * cos(2.0 * PI * i / (FFT_SIZE - 1))
                samples[i] = buffer[i * currentChannelCount + ch] / 32768.0 * window
            }
            for (i in framesRead until FFT_SIZE) samples[i] = 0.0
            scratch[ch] = bandEnergy(fftMagnitudes(samples), target)
        }
        val left = scratch[0]
        val right = scratch[1]
        return ((right - left) / max(0.000001, right + left)).coerceIn(-1.0, 1.0)
    }

    private fun targetTrend(target: Double?, current: Double, noise: Double): String {
        if (target == null) return "idle"
        if (current < max(0.00035, noise * 1.18)) return "lost"
        if (targetHistory.size < 10) return "steady"
        val old = targetHistory.take(max(3, targetHistory.size / 3)).average()
        val delta = (current - old) / max(old, 0.000001)
        return when {
            delta > 0.16 -> "closer"
            delta < -0.14 -> "farther"
            else -> "steady"
        }
    }

    private fun updateHistory(value: Double) {
        targetHistory.addLast(value)
        while (targetHistory.size > 45) targetHistory.removeFirst()
    }

    private fun confidence(target: Double, noise: Double, trend: String): Double {
        if (trend == "idle") return 0.0
        if (trend == "lost") return 0.08
        val snr = snrDb(target, noise)
        val energy = normalizedEnergy(target)
        return (energy * 0.55 + (snr / 18.0).coerceIn(0.0, 1.0) * 0.45).coerceIn(0.05, 1.0)
    }

    private fun messageFor(trend: String, channelCount: Int): String {
        val channelNote = if (channelCount > 1) " 双通道差异仅作实验参考。" else ""
        return when (trend) {
            "closer" -> "目标频段正在变强，沿这个方向慢慢靠近。$channelNote"
            "farther" -> "目标频段变弱了，退回刚才更强的位置试试。$channelNote"
            "lost" -> "目标声音被盖住或停了，保持安静后再移动。"
            "steady" -> "变化还不明显，横向慢慢扫一小段距离。$channelNote"
            else -> "选择一个推荐频率后，小龟会只追踪那个频段。"
        }
    }

    private fun microphoneSummary(): String {
        val caps = capabilities()
        val channels = if (currentChannelCount > 1) "${currentChannelCount} 通道输入" else "单通道输入"
        val exposed = caps["microphoneCount"] as Int
        return if (currentChannelCount > 1) {
            "$channels；系统暴露 $exposed 个物理麦克风信息，方向判断仍受机型处理影响。"
        } else {
            "$channels；当前设备没有给出可分离多麦克风流，按目标频段冷热趋势寻找。"
        }
    }

    private fun errorFrame(message: String): Map<String, Any?> {
        return mapOf(
            "sampleRate" to SAMPLE_RATE,
            "channelCount" to 1,
            "spectrum" to emptyList<Double>(),
            "peaks" to emptyList<Map<String, Any?>>(),
            "targetFrequency" to targetFrequency,
            "targetEnergy" to 0.0,
            "noiseEnergy" to 0.0,
            "snr" to 0.0,
            "trend" to "lost",
            "confidence" to 0.0,
            "directionBias" to 0.0,
            "microphoneSummary" to "麦克风不可用",
            "message" to message,
        )
    }

    private fun fftMagnitudes(samples: DoubleArray): DoubleArray {
        val real = samples.copyOf()
        val imag = DoubleArray(samples.size)
        fft(real, imag)
        return DoubleArray(samples.size / 2) { i ->
            hypot(real[i], imag[i]) / samples.size
        }
    }

    private fun fft(real: DoubleArray, imag: DoubleArray) {
        val n = real.size
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j xor bit
            if (i < j) {
                val tempReal = real[i]
                real[i] = real[j]
                real[j] = tempReal
                val tempImag = imag[i]
                imag[i] = imag[j]
                imag[j] = tempImag
            }
        }
        var len = 2
        while (len <= n) {
            val angle = -2.0 * PI / len
            val wLenReal = cos(angle)
            val wLenImag = sin(angle)
            var i = 0
            while (i < n) {
                var wReal = 1.0
                var wImag = 0.0
                for (k in 0 until len / 2) {
                    val evenReal = real[i + k]
                    val evenImag = imag[i + k]
                    val oddReal = real[i + k + len / 2] * wReal - imag[i + k + len / 2] * wImag
                    val oddImag = real[i + k + len / 2] * wImag + imag[i + k + len / 2] * wReal
                    real[i + k] = evenReal + oddReal
                    imag[i + k] = evenImag + oddImag
                    real[i + k + len / 2] = evenReal - oddReal
                    imag[i + k + len / 2] = evenImag - oddImag
                    val nextReal = wReal * wLenReal - wImag * wLenImag
                    wImag = wReal * wLenImag + wImag * wLenReal
                    wReal = nextReal
                }
                i += len
            }
            len = len shl 1
        }
    }

    private fun localFloor(values: DoubleArray, center: Int): Double {
        var sum = 0.0
        var count = 0
        val start = max(1, center - 24)
        val end = min(values.lastIndex, center + 24)
        for (i in start..end) {
            if (abs(i - center) <= 2) continue
            sum += values[i]
            count += 1
        }
        return sum / max(1, count)
    }

    private fun frequencyToBin(frequency: Double): Int {
        return (frequency / SAMPLE_RATE * FFT_SIZE).toInt().coerceIn(1, FFT_SIZE / 2 - 1)
    }

    private fun binToFrequency(bin: Int): Double {
        return bin * SAMPLE_RATE.toDouble() / FFT_SIZE
    }

    private fun normalizedEnergy(value: Double): Double {
        return (log10(1.0 + value * 420.0) / 2.4).coerceIn(0.0, 1.0)
    }

    private fun snrDb(target: Double, noise: Double): Double {
        return 20.0 * log10(max(target, 0.000001) / max(noise, 0.000001))
    }

    private fun smooth(previous: Double, next: Double, alpha: Double): Double {
        return previous * (1.0 - alpha) + next * alpha
    }

    private fun labelForPeak(index: Int, frequency: Double): String {
        if (frequency < 140) return "低频嗡声"
        if (frequency > 2500) return "高频滴声"
        return "推荐 ${index + 1}"
    }

    private data class PeakCandidate(
        val frequency: Double,
        val energy: Double,
        val stability: Double,
        val score: Double,
    )

    companion object {
        private const val SAMPLE_RATE = 44100
        private const val FFT_SIZE = 2048
        private const val SPECTRUM_BUCKETS = 96
    }
}

private fun AudioDeviceInfo.typeName(): String {
    return when (type) {
        AudioDeviceInfo.TYPE_BUILTIN_MIC -> "内置麦克风"
        AudioDeviceInfo.TYPE_WIRED_HEADSET -> "有线耳机麦克风"
        AudioDeviceInfo.TYPE_USB_DEVICE -> "USB 音频"
        AudioDeviceInfo.TYPE_USB_HEADSET -> "USB 耳机麦克风"
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "蓝牙通话麦克风"
        else -> "输入类型 $type"
    }
}
