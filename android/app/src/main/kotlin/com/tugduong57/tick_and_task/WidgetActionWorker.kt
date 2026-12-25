package com.tugduong57.tick_and_task

import android.content.Context
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.work.BackoffPolicy
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import java.util.concurrent.TimeUnit

/**
 * Runs widget actions (`calday`, `calmonth`, `caltoday`, `calrefresh`, `tick`,
 * `addtask`, `daynote`, `daynotedel`) in Dart reliably.
 *
 * Write actions (`tick`, `addtask`, `daynote`, `daynotedel`) are queued in
 * SharedPreferences until Dart confirms completion, so temporary engine
 * failures or OS throttling never silently drop user data.
 */
class WidgetActionWorker(
    context: Context,
    workerParams: WorkerParameters,
) : CoroutineWorker(context, workerParams) {

    override suspend fun doWork(): Result {
        val uriString = inputData.getString(KEY_URI) ?: return Result.success()
        val isWrite = isWriteAction(uriString)
        if (isWrite) {
            PendingQueue.add(applicationContext, uriString)
        }

        // Drain any earlier failed write actions first so ordering is preserved.
        val pending = PendingQueue.list(applicationContext)
        for (queued in pending) {
            val ok = WidgetEngineHost.runAction(applicationContext, queued)
            if (ok) {
                PendingQueue.remove(applicationContext, queued)
            } else {
                return if (runAttemptCount < MAX_RETRY_ATTEMPTS) Result.retry() else Result.failure()
            }
        }

        if (!isWrite) {
            val ok = WidgetEngineHost.runAction(applicationContext, uriString)
            if (!ok && runAttemptCount < 1) return Result.retry()
        }
        return Result.success()
    }

    companion object {
        private const val KEY_URI = "uri"
        private const val UNIQUE_NAME = "tick_and_task.widget_action"
        private const val MAX_RETRY_ATTEMPTS = 5
        private val WRITE_HOSTS = setOf("tick", "setstatus", "reschedule", "addtask", "daynote", "daynotedel")

        private fun isWriteAction(uriString: String): Boolean {
            val host = try {
                Uri.parse(uriString).host
            } catch (_: Exception) {
                null
            }
            return host in WRITE_HOSTS
        }

        fun enqueue(context: Context, uriString: String) {
            val data = Data.Builder().putString(KEY_URI, uriString).build()
            val builder = OneTimeWorkRequestBuilder<WidgetActionWorker>()
                .setInputData(data)
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.SECONDS)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
            }
            WorkManager.getInstance(context.applicationContext)
                .enqueueUniqueWork(
                    UNIQUE_NAME,
                    ExistingWorkPolicy.APPEND_OR_REPLACE,
                    builder.build(),
                )
        }
    }
}

private object PendingQueue {
    private const val PREFS = "tick_and_task_widget_queue"
    private const val KEY = "pending_uris"
    private const val MAX_ITEMS = 40

    @Synchronized
    fun list(context: Context): List<String> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
            ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            List(arr.length()) { arr.optString(it) }.filter { it.isNotEmpty() }
        } catch (_: Exception) {
            emptyList()
        }
    }

    @Synchronized
    fun add(context: Context, uri: String) {
        val current = list(context).toMutableList()
        if (current.contains(uri)) return
        current.add(uri)
        while (current.size > MAX_ITEMS) current.removeAt(0)
        save(context, current)
    }

    @Synchronized
    fun remove(context: Context, uri: String) {
        val current = list(context).toMutableList()
        if (current.remove(uri)) save(context, current)
    }

    private fun save(context: Context, items: List<String>) {
        val arr = JSONArray()
        items.forEach { arr.put(it) }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, arr.toString())
            .commit()
    }
}

private object WidgetEngineHost {
    private const val TAG = "WidgetActionWorker"
    private const val CHANNEL = "tick_and_task/widget_bg"
    private const val ENTRYPOINT = "widgetBackgroundMain"

    private val mutex = Mutex()
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var ready: CompletableDeferred<Boolean>? = null

    suspend fun runAction(context: Context, uriString: String): Boolean = mutex.withLock {
        withContext(Dispatchers.Main) {
            val activeChannel = ensureReady(context) ?: return@withContext false
            if (invokeHandle(activeChannel, uriString)) return@withContext true

            // Recover once if the cached engine died or became unresponsive.
            disposeLocked()
            val rebuilt = ensureReady(context) ?: return@withContext false
            invokeHandle(rebuilt, uriString)
        }
    }

    private suspend fun ensureReady(context: Context): MethodChannel? {
        val existingChannel = channel
        val existingReady = ready
        if (engine != null && existingChannel != null && existingReady?.isCompleted == true) {
            return existingChannel
        }
        disposeLocked()

        return try {
            val loader = FlutterInjector.instance().flutterLoader()
            if (!loader.initialized()) {
                loader.startInitialization(context)
            }
            loader.ensureInitializationComplete(context, null)

            val readyDeferred = CompletableDeferred<Boolean>()
            val newEngine = FlutterEngine(context)
            val newChannel = MethodChannel(newEngine.dartExecutor.binaryMessenger, CHANNEL)
            newChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        readyDeferred.complete(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
            engine = newEngine
            channel = newChannel
            ready = readyDeferred

            newEngine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), ENTRYPOINT),
            )

            val initialized = withTimeoutOrNull(15_000L) { readyDeferred.await() } == true
            if (!initialized) {
                Log.e(TAG, "Timed out waiting for $ENTRYPOINT ready signal")
                disposeLocked()
                null
            } else {
                newChannel
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start $ENTRYPOINT FlutterEngine", e)
            disposeLocked()
            null
        }
    }

    private suspend fun invokeHandle(ch: MethodChannel, uriString: String): Boolean {
        val done = CompletableDeferred<Boolean>()
        try {
            ch.invokeMethod(
                "handle",
                uriString,
                object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        done.complete(true)
                    }

                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                        Log.e(TAG, "Dart widget action error [$errorCode]: $errorMessage")
                        done.complete(false)
                    }

                    override fun notImplemented() {
                        Log.e(TAG, "Dart widgetBackgroundMain did not handle 'handle'")
                        done.complete(false)
                    }
                },
            )
        } catch (e: Exception) {
            Log.e(TAG, "MethodChannel invoke failed", e)
            return false
        }
        return withTimeoutOrNull(25_000L) { done.await() } == true
    }

    private fun disposeLocked() {
        try {
            channel?.setMethodCallHandler(null)
        } catch (_: Exception) {
        }
        try {
            engine?.destroy()
        } catch (_: Exception) {
        }
        channel = null
        ready = null
        engine = null
    }
}
