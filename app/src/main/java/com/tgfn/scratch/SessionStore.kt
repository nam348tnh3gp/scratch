package com.tgfn.scratch

import android.util.Log
import com.tgfn.scratch.terminal.TerminalSession
import com.tgfn.scratch.terminal.TerminalSessionClient

/**
 * Kho các phiên terminal của cả tiến trình (không gắn với activity), để phiên và shell bên trong sống tiếp khi
 * activity bị đóng / app bị vuốt khỏi danh sách gần đây, rồi mở lại app là thấy đủ các tab - như Termux giữ phiên trong service.
 * Chỉ truy cập từ luồng chính (activity và [ScratchService] đều chạy ở luồng chính), nên không cần khoá.
 */
object SessionStore {

    /** Một phiên đang giữ: số hiệu tab, nhãn nút tab và phiên terminal. */
    class Entry(val id: Int, val label: String, val session: TerminalSession)

    val entries = mutableListOf<Entry>()

    /**
     * Số hiệu tab cho phiên mới: số nhỏ nhất chưa có tab nào dùng. Tab đã đóng trả số của nó về kho, nên có bash 1 và bash 3
     * rồi mở tab mới sẽ là bash 2 (trước đây số tăng mãi nên nhảy sang bash 4).
     */
    fun allocateId(): Int {
        var id = 1
        while (entries.any { it.id == id }) id++
        return id
    }

    /**
     * Gợi ý hiện cuối dòng "[Process completed ... - <gợi ý>]" khi một shell thoát: nếu đây là tab cuối cùng thì Enter sẽ
     * đóng cả app (giống Termux), còn không thì Enter chỉ đóng tab đó.
     */
    fun finishHint(session: TerminalSession): String =
        if (entries.size <= 1 && (entries.isEmpty() || entries[0].session === session)) "press Enter to close app"
        else "press Enter"

    /** Tab đang chọn lần cuối, để mở lại đúng tab. */
    var currentId = -1

    /** Kết thúc mọi shell và quên hết phiên (nút Exit, hoặc đóng app khi không có dịch vụ nền giữ tiến trình). */
    fun killAll() {
        entries.forEach { it.session.finishIfRunning() }
        entries.clear()
        currentId = -1
    }

    /** Dùng khi không có activity: phiên vẫn chạy và ghi vào bộ đệm, chỉ không có giao diện để cập nhật. */
    val headlessClient = object : TerminalSessionClient {
        override fun onTextChanged(changedSession: TerminalSession) {}
        override fun onTitleChanged(changedSession: TerminalSession) {}
        override fun onSessionFinished(finishedSession: TerminalSession) {}
        override fun getSessionFinishedHint(finishedSession: TerminalSession): String = finishHint(finishedSession)
        override fun onCopyTextToClipboard(session: TerminalSession, text: String?) {}
        override fun onPasteTextFromClipboard(session: TerminalSession?) {}
        override fun onBell(session: TerminalSession) {}
        override fun onColorsChanged(session: TerminalSession) {}
        override fun onTerminalCursorStateChange(state: Boolean) {}
        override fun setTerminalShellPid(session: TerminalSession, pid: Int) {}
        override fun getTerminalCursorStyle(): Int? = null
        override fun logError(tag: String?, message: String?) { Log.e(tag, message ?: "") }
        override fun logWarn(tag: String?, message: String?) { Log.w(tag, message ?: "") }
        override fun logInfo(tag: String?, message: String?) { Log.i(tag, message ?: "") }
        override fun logDebug(tag: String?, message: String?) { Log.d(tag, message ?: "") }
        override fun logVerbose(tag: String?, message: String?) { Log.v(tag, message ?: "") }
        override fun logStackTraceWithMessage(tag: String?, message: String?, e: Exception?) { Log.e(tag, message ?: "", e) }
        override fun logStackTrace(tag: String?, e: Exception?) { Log.e(tag, "", e) }
    }
}
