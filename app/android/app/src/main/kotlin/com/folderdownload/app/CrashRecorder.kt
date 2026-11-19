package com.folderdownload.app

import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * §16.2: 기본 예외 처리기를 감싸 `logs/native_crash.txt`를 남기고 원래 처리기를
 * 호출한다. 폴더는 Flutter의 getApplicationSupportDirectory()와 같은 filesDir이다.
 */
object CrashRecorder {
    private const val maxStackChars = 8000

    @Volatile
    private var installed = false

    fun install(logDir: File) {
        if (installed) return
        installed = true
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                write(logDir, thread, error)
            } catch (_: Throwable) {
                // 기록 실패는 원래 처리기를 막지 않는다.
            }
            previous?.uncaughtException(thread, error)
        }
    }

    private fun write(logDir: File, thread: Thread, error: Throwable) {
        logDir.mkdirs()
        val stack = StringWriter().also { writer ->
            error.printStackTrace(PrintWriter(writer))
        }.toString()
        val text = buildString {
            append("ts: ").append(utcNow()).append('\n')
            append("thread: ").append(thread.name).append('\n')
            append("exception: ").append(error.javaClass.name).append('\n')
            append("message: ").append(error.message ?: "").append('\n')
            append("stack:\n")
            append(if (stack.length <= maxStackChars) stack else stack.substring(0, maxStackChars))
        }
        File(logDir, "native_crash.txt").writeText(text)
    }

    private fun utcNow(): String {
        val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        return format.format(Date())
    }
}
