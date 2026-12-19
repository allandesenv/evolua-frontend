package com.example.evolua_frontend

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import net.zetetic.database.DatabaseErrorHandler
import net.zetetic.database.sqlcipher.SQLiteDatabase
import java.io.File
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Unwired private storage boundary. One serial worker and one live session
 * per channel. No arbitrary SQL, file paths, credentials in logs or network.
 * The caller must authorize the profile and supply an unwrapped random DEK.
 */
class PrivateStoreChannel(context: Context, messenger: BinaryMessenger) {
    private val app = context.applicationContext
    private val channel = MethodChannel(messenger, "evolua/private_store_v1")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val preserveFile = DatabaseErrorHandler { _, _ -> }
    private var database: SQLiteDatabase? = null
    private var session: String? = null
    private var libraryLoaded = false
    private val identifier = Regex("[A-Za-z0-9_-]{1,128}")

    init {
        channel.setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value = dispatch(call)
                    main.post { result.success(value) }
                } catch (error: Exception) {
                    val code = if (error is StoreFailure) error.code else "STORE_OPERATION_FAILED"
                    trace("STORE_FAILURE_" + code)
                    main.post { result.error(code, "Private storage operation rejected", null) }
                } catch (_: LinkageError) {
                    main.post { result.error("STORE_UNAVAILABLE", "Private storage unavailable", null) }
                }
            }
        }
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        worker.execute { closeCurrent() }
        worker.shutdown()
    }

    private class StoreFailure(val code: String) : Exception()
    private fun requireStore(condition: Boolean, code: String) {
        if (!condition) throw StoreFailure(code)
    }

    private fun id(value: Any?): String {
        requireStore(value is String && identifier.matches(value), "INVALID_ID")
        return value as String
    }

    private fun longValue(value: Any?): Long {
        requireStore(value is Int || value is Long, "INVALID_NUMBER")
        val number = (value as Number).toLong()
        requireStore(number >= 0L, "INVALID_NUMBER")
        return number
    }

    private fun text(value: Any?): String {
        requireStore(value is String && value.isNotEmpty() && value.length <= 16384, "INVALID_BODY")
        val body = value as String
        requireStore(body.toByteArray(Charsets.UTF_8).size <= 65536, "INVALID_BODY")
        return body
    }

    private fun root(): File {
        val parent = app.noBackupFilesDir.canonicalFile
        val root = File(parent, "evolua-private-v1")
        if (!root.exists()) root.mkdir()
        requireStore(root.isDirectory && root.canonicalFile == root.absoluteFile, "STORE_PATH_INVALID")
        return root
    }

    private fun closeCurrent() {
        val current = database
        database = null
        session = null
        current?.close()
    }

    private fun trace(stage: String) {
        if (BuildConfig.DEBUG && BuildConfig.EVP_PRIVATE_CORE_ENABLED) {
            android.util.Log.i("EVP_QA", stage)
        }
    }

    private fun open(profile: String, key: ByteArray, create: Boolean): String {
        requireStore(database == null, "SESSION_ALREADY_OPEN")
        requireStore(key.size == 32, "INVALID_KEY")
        if (!libraryLoaded) {
            System.loadLibrary("sqlcipher")
            libraryLoaded = true
        }
        val directory = File(root(), profile)
        requireStore(directory.canonicalFile == directory.absoluteFile, "STORE_PATH_INVALID")
        if (create) {
            // mkdir is exclusive: never open or replace an existing profile.
            requireStore(directory.mkdir(), "PROFILE_ALREADY_EXISTS")
        } else {
            requireStore(directory.isDirectory, "PROFILE_MISSING")
        }
        val file = File(directory, "private.db")
        requireStore(file.canonicalFile == file.absoluteFile, "STORE_PATH_INVALID")
        requireStore(if (create) !file.exists() else file.isFile, "DATABASE_STATE_INVALID")
        val flags = if (create) SQLiteDatabase.CREATE_IF_NECESSARY else SQLiteDatabase.OPEN_READWRITE
        val nativeKey = key.copyOf()
        var db: SQLiteDatabase? = null
        try {
            trace("DATABASE_OPEN_BEGIN")
            val opened = SQLiteDatabase.openDatabase(file.absolutePath, nativeKey, null, flags, preserveFile, null)
            db = opened
            trace("DATABASE_OPEN_PASS")
            if (create) {
                opened.beginTransaction()
                try {
                    opened.execSQL("CREATE TABLE private_meta(singleton INTEGER PRIMARY KEY CHECK(singleton=1), profile_id TEXT NOT NULL)")
                    opened.execSQL("INSERT INTO private_meta(singleton,profile_id) VALUES(1,?)", arrayOf<Any>(profile))
                    opened.execSQL("CREATE TABLE private_records(id TEXT PRIMARY KEY NOT NULL, created_at INTEGER NOT NULL CHECK(created_at>=0), body TEXT NOT NULL)")
                    opened.execSQL("CREATE INDEX private_records_order ON private_records(created_at DESC,id DESC)")
                    opened.execSQL("PRAGMA user_version = 1")
                    opened.setTransactionSuccessful()
                } finally { opened.endTransaction() }
            }
            trace("SCHEMA_CHECK_BEGIN")
            requireStore(opened.version == 1, "SCHEMA_UNSUPPORTED")
            opened.rawQuery("SELECT profile_id FROM private_meta WHERE singleton=1", emptyArray<String>()).use { cursor ->
                requireStore(cursor.moveToFirst() && cursor.getString(0) == profile && !cursor.moveToNext(), "PROFILE_MISMATCH")
            }
            trace("PROFILE_CHECK_PASS")
            // Derived index: retain schema v1 and existing payloads unchanged.
            opened.beginTransaction()
            try {
                opened.execSQL("CREATE TABLE IF NOT EXISTS private_record_types(id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL, created_at INTEGER NOT NULL)")
                opened.execSQL("CREATE INDEX IF NOT EXISTS private_record_types_order ON private_record_types(kind,created_at DESC,id DESC)")
                opened.rawQuery("SELECT r.id,r.created_at,r.body FROM private_records r LEFT JOIN private_record_types t ON r.id=t.id WHERE t.id IS NULL", emptyArray<String>()).use { cursor ->
                    while (cursor.moveToNext()) {
                        indexRecord(opened, cursor.getString(0), cursor.getLong(1), cursor.getString(2))
                    }
                }
                opened.setTransactionSuccessful()
            } finally { opened.endTransaction() }
            trace("INDEX_CHECK_PASS")
            val handle = UUID.randomUUID().toString()
            database = opened
            session = handle
            db = null
            return handle
        } finally {
            nativeKey.fill(0)
            db?.close()
            // Interrupted creation may leave a partial profile; fail closed.
            // Recovery/removal must be an explicit later operation.
        }
    }

    private fun active(call: MethodCall): SQLiteDatabase {
        val handle = call.argument<String>("session")
        val current = database
        requireStore(current != null && session != null && session == handle, "SESSION_INVALID")
        return current!!
    }

    private fun indexRecord(db: SQLiteDatabase, id: String, time: Long, body: String) {
        val kind = try {
            val value = JSONObject(body)
            val candidate = value.opt("type")
            if (candidate is String && identifier.matches(candidate)) candidate else "_opaque"
        } catch (_: org.json.JSONException) { "_opaque" }
        db.execSQL("INSERT INTO private_record_types(id,kind,created_at) VALUES(?,?,?)", arrayOf<Any>(id, kind, time))
    }

    private fun insert(call: MethodCall, reconcile: Boolean = false): Int {
        val db = active(call)
        val rows = call.argument<List<*>>("records")
        requireStore(rows != null && rows.size in 1..100, "INVALID_BATCH")
        val validated = rows!!.map {
            requireStore(it is Map<*, *>, "INVALID_RECORD")
            val row = it as Map<*, *>
            Triple(id(row["id"]), longValue(row["createdAt"]), text(row["body"]))
        }
        db.beginTransaction()
        try {
            for ((id, time, body) in validated) {
                if (reconcile) {
                    val exists = db.rawQuery(
                        "SELECT created_at,body FROM private_records WHERE id=?",
                        arrayOf(id)
                    ).use { cursor ->
                        if (!cursor.moveToFirst()) false else {
                            requireStore(cursor.getLong(0) == time && cursor.getString(1) == body, "IMPORT_CONFLICT")
                            true
                        }
                    }
                    if (exists) continue
                }
                db.execSQL("INSERT INTO private_records(id,created_at,body) VALUES(?,?,?)", arrayOf<Any>(id, time, body))
                indexRecord(db, id, time, body)
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
        return validated.size
    }

    private fun page(call: MethodCall): List<Map<String, Any>> {
        val db = active(call)
        val limit = longValue(call.argument<Any>("limit"))
        requireStore(limit in 1L..100L, "INVALID_LIMIT")
        val beforeTime = call.argument<Any>("beforeTime")
        val beforeId = call.argument<Any>("beforeId")
        requireStore((beforeTime == null) == (beforeId == null), "INVALID_CURSOR")
        val kind = call.argument<Any>("kind")?.let { id(it) }
        val sql = if (kind != null) {
            val base = "SELECT r.id,r.created_at,r.body FROM private_record_types t JOIN private_records r ON r.id=t.id WHERE t.kind=?"
            if (beforeTime == null) "$base ORDER BY t.created_at DESC,t.id DESC LIMIT ?"
            else "$base AND (t.created_at < ? OR (t.created_at = ? AND t.id < ?)) ORDER BY t.created_at DESC,t.id DESC LIMIT ?"
        } else if (beforeTime == null) {
            "SELECT id,created_at,body FROM private_records ORDER BY created_at DESC,id DESC LIMIT ?"
        } else {
            "SELECT id,created_at,body FROM private_records WHERE created_at < ? OR (created_at = ? AND id < ?) ORDER BY created_at DESC,id DESC LIMIT ?"
        }
        val args = if (beforeTime == null) arrayOf(limit.toString()) else {
            val time = longValue(beforeTime).toString()
            arrayOf(time, time, id(beforeId), limit.toString())
        }
        val queryArgs = if (kind == null) args else arrayOf(kind, *args)
        val result = mutableListOf<Map<String, Any>>()
        db.rawQuery(sql, queryArgs).use { cursor ->
            while (cursor.moveToNext()) {
                result.add(mapOf("id" to cursor.getString(0), "createdAt" to cursor.getLong(1), "body" to cursor.getString(2)))
            }
        }
        return result
    }

    private fun dispatch(call: MethodCall): Any? = when (call.method) {
        "create", "open" -> {
            val key = call.argument<ByteArray>("key") ?: throw StoreFailure("INVALID_KEY")
            try { open(id(call.argument<Any>("profile")), key, call.method == "create") }
            finally { key.fill(0) }
        }
        "insertBatch" -> insert(call)
        "reconcileBatch" -> insert(call, reconcile = true)
        "page" -> page(call)
        "close" -> { active(call); closeCurrent(); null }
        else -> throw StoreFailure("METHOD_UNSUPPORTED")
    }
}
