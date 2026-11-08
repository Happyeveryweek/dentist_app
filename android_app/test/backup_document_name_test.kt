package com.example.dentist_app

import java.io.IOException

/** 用现有 Kotlin 编译器运行；不依赖设备、真实备份或额外测试库。 */
fun main() {
    val directory = "vnd.android.document/directory"
    check(checkedBackupDocumentName("replica_20261107_164500", directory, true) == "replica_20261107_164500")
    for ((name, mime) in listOf(
        "replica_20261107_164500.sqlite" to "application/octet-stream",
        "replica_20261107_164500.sqlite.manifest.json" to "application/json",
        "replica_20261107_164500.sqlite.meta.json" to "application/octet-stream"
    )) {
        check(checkedBackupDocumentName(name, mime, false) == name)
        expectRejected { checkedBackupDocumentName(name, mime, true) }
    }
    expectRejected { checkedBackupDocumentName(null, directory, false) }
    expectRejected { checkedBackupDocumentName("", directory, false) }
    expectRejected { checkedBackupDocumentName("folder", null, true) }
    println("10 backup document name checks passed")
}

private fun expectRejected(action: () -> Unit) {
    try {
        action()
        error("应拒绝无效文档类型或名称")
    } catch (_: IOException) {
        // 目录检查仍必须拒绝普通文件；普通文件检查必须允许 SQLite 和 JSON。
    }
}
