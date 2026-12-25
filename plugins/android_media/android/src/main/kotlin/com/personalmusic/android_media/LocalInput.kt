package com.personalmusic.android_media

/** 本机媒体输入类型；只做字符串判定，便于在 JVM 单测中覆盖。 */
internal enum class LocalInputKind { FILE_PATH, FILE_URI, CONTENT_URI, UNSUPPORTED }

internal object LocalInputParser {
    private val schemePattern = Regex("^([a-zA-Z][a-zA-Z0-9+.-]*):")

    /** 返回 null 表示输入为空。 */
    fun kindOf(raw: String): LocalInputKind? {
        val text = raw.trim()
        if (text.isEmpty()) return null
        val scheme = schemePattern.find(text)?.groupValues?.get(1)?.lowercase()
        return when (scheme) {
            null -> LocalInputKind.FILE_PATH
            "file" -> LocalInputKind.FILE_URI
            "content" -> LocalInputKind.CONTENT_URI
            else -> LocalInputKind.UNSUPPORTED
        }
    }
}

/** 输入非法/文件不存在等可预期错误，映射为 FlutterError 的 code/message。 */
internal class MediaInputException(val code: String, message: String) : Exception(message)
