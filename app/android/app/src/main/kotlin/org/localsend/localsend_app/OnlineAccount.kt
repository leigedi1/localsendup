package org.localsend.localsend_app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.util.UUID
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.net.ssl.HttpsURLConnection

private class OnlineHttpException(val status: Int, message: String) : IllegalStateException(message)

/**
 * Standalone Airhandup account client for Android.
 * Uses separate non-exportable Android Keystore keys for token sealing and request proofs.
 */
class OnlineAccount(context: Context) {
    private val endpoint = "https://local.wole110.me/mobile/v1"
    private var lease = ""
    private var renewAt = 0L
    private val legacy = File(context.applicationContext.filesDir, "online_session.json")
    private val file = AtomicFile(File(context.applicationContext.noBackupFilesDir, "online_session.v2"))
    private val executor = Executors.newSingleThreadExecutor()
    private val store by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }
    private val storageKey by lazy {
        val alias = "localsendup.online.storage.v1"
        (store.getKey(alias, null) as? SecretKey) ?: KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build()
            )
            generateKey()
        }
    }
    private val proofEntry by lazy {
        val alias = "localsendup.online.proof.v1"
        if (!store.containsAlias(alias)) {
            KeyPairGenerator.getInstance("EC", "AndroidKeyStore").apply {
                initialize(
                    KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                        .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                        .setDigests(KeyProperties.DIGEST_SHA256)
                        .build()
                )
            }.generateKeyPair()
        }
        store.getEntry(alias, null) as KeyStore.PrivateKeyEntry
    }

    @Volatile
    private var loaded = false

    @Volatile
    private var token: String = ""

    @Volatile
    private var userJson: JSONObject? = null

    @Synchronized
    private fun ensureLoaded() {
        if (loaded) return
        loaded = true
        File(legacy.parentFile, "online_session.json.tmp").delete()
        load()
    }

    fun runAsync(block: () -> Any?, onSuccess: (Any?) -> Unit, onError: (String) -> Unit) {
        executor.execute {
            try {
                onSuccess(block())
            } catch (e: OnlineHttpException) {
                onError(if (e.status == 401) "unauthorized:401" else "HTTP ${e.status}")
            } catch (e: Exception) {
                onError("network_error")
            }
        }
    }

    private fun b64(bytes: ByteArray): String = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun seal(text: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, storageKey)
        return b64(cipher.iv + cipher.doFinal(text.toByteArray(Charsets.UTF_8)))
    }

    private fun open(text: String): String {
        val bytes = Base64.decode(text, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, storageKey, GCMParameterSpec(128, bytes, 0, 12))
        return String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
    }

    private fun sign(conn: HttpURLConnection, path: String, bearer: String, body: ByteArray) {
        val timestamp = (System.currentTimeMillis() / 1000L).toString()
        val nonce = UUID.randomUUID().toString()
        val sha = MessageDigest.getInstance("SHA-256")
        val message = listOf(
            conn.requestMethod,
            path,
            b64(sha.digest(bearer.toByteArray(Charsets.UTF_8))),
            timestamp,
            nonce,
            b64(sha.digest(body)),
        ).joinToString("\n")
        val sig = Signature.getInstance("SHA256withECDSA").run {
            initSign(proofEntry.privateKey)
            update(message.toByteArray(Charsets.UTF_8))
            sign()
        }
        val prefix = listOf("X", "Airhand").joinToString("-")
        conn.setRequestProperty("$prefix-Key", b64(proofEntry.certificate.publicKey.encoded))
        conn.setRequestProperty("$prefix-Time", timestamp)
        conn.setRequestProperty("$prefix-Nonce", nonce)
        conn.setRequestProperty("$prefix-Proof", b64(sig))
    }

    @Synchronized
    private fun load() {
        val old = !file.baseFile.exists() && legacy.exists()
        if (!old && !file.baseFile.exists()) return
        runCatching {
            val o = if (old) JSONObject(legacy.readText(Charsets.UTF_8))
                    else JSONObject(open(String(file.readFully(), Charsets.UTF_8)))
            if (o.getString("endpoint") != endpoint) {
                // Do not forward a credential issued for a different origin.
                legacy.delete()
                file.delete()
                return
            }
            val saved = if (old) open(o.getString("sealed")) else o.getString("token")
            val user = o.getJSONObject("user")
            require(saved.isNotEmpty())
            if (old) persist(saved, user) else {
                token = saved
                userJson = user
                legacy.delete()
            }
        }.onFailure {
            token = ""
            userJson = null
        }
    }

    @Synchronized
    private fun persist(newToken: String, newUser: JSONObject?) {
        if (newToken != token || newToken.isEmpty()) {
            lease = ""
            renewAt = 0
        }
        if (newToken.isEmpty() || newUser == null) {
            token = ""
            userJson = null
            legacy.delete()
            file.delete()
            return
        }
        val session = JSONObject()
            .put("endpoint", endpoint)
            .put("token", newToken)
            .put("user", newUser)
        val ciphertext = seal(session.toString()).toByteArray(Charsets.UTF_8)
        val stream = file.startWrite()
        try {
            stream.write(ciphertext)
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
        token = newToken
        userJson = newUser
        legacy.delete()
    }

    private fun request(method: String, path: String, body: JSONObject? = null, bearer: String = token, route: Boolean = false): JSONObject {
        val conn = URL("$endpoint$path").openConnection() as HttpsURLConnection
        try {
            conn.requestMethod = method
            conn.instanceFollowRedirects = false
            conn.useCaches = false
            if (route) conn.setRequestProperty("X-Lsu-Route", "1")
            if (path == "/api/localsendup") conn.setRequestProperty("X-Lsu-Lease", lease)
            conn.connectTimeout = 12_000
            conn.readTimeout = 12_000
            conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            if (bearer.isNotEmpty()) conn.setRequestProperty("Authorization", "Bearer $bearer")
            val bytes = body?.toString()?.toByteArray(Charsets.UTF_8) ?: byteArrayOf()
            if (bearer.isNotEmpty() || path == "/api/auth/login" || path == "/api/auth/register") {
                sign(conn, path, bearer, bytes)
            }
            if (body != null) {
                conn.doOutput = true
                conn.outputStream.use { it.write(bytes) }
            }
            val code = conn.responseCode
            if (code !in 200..299) {
                runCatching { conn.errorStream?.close() }
                throw OnlineHttpException(code, "HTTP $code")
            }
            val text = conn.inputStream.bufferedReader(Charsets.UTF_8).use { reader ->
                val chunk = CharArray(4096)
                val result = StringBuilder()
                while (true) {
                    val count = reader.read(chunk)
                    if (count < 0) break
                    require(result.length + count <= 1024 * 1024)
                    result.append(chunk, 0, count)
                }
                result.toString()
            }
            return runCatching { JSONObject(text) }.getOrElse {
                throw OnlineHttpException(code, "服务返回格式异常")
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun statusMap(user: JSONObject?): Map<String, Any?> = mapOf(
        "loggedIn" to (user != null && token.isNotEmpty()),
        "account" to (user?.optLong("id") ?: 0L),
        "username" to (user?.optString("username") ?: ""),
        "email" to (user?.optString("email") ?: ""),
    )

    fun status(): Map<String, Any?> {
        ensureLoaded()
        val currentToken = token
        if (currentToken.isEmpty()) return statusMap(null)
        return try {
            val res = request("GET", "/api/auth/me", null, currentToken)
            val user = res.optJSONObject("user")
            if (user != null && token == currentToken && user.toString() != userJson?.toString()) {
                persist(currentToken, user)
            }
            statusMap(user)
        } catch (e: OnlineHttpException) {
            if (e.status == 401 && token == currentToken) persist("", null)
            statusMap(if (e.status == 401) null else userJson)
        } catch (_: Exception) {
            statusMap(userJson)
        }
    }

    fun login(account: String, password: String): Map<String, Any?> {
        ensureLoaded()
        val body = JSONObject().put("account", account.trim()).put("password", password)
        val res = request("POST", "/api/auth/login", body, "")
        val newToken = res.getString("token")
        val user = res.getJSONObject("user")
        persist(newToken, user)
        return statusMap(user)
    }

    fun register(username: String, password: String, email: String): Map<String, Any?> {
        ensureLoaded()
        val body = JSONObject().put("username", username.trim()).put("password", password)
        if (email.trim().isNotEmpty()) body.put("email", email.trim())
        val res = request("POST", "/api/auth/register", body, "")
        val newToken = res.getString("token")
        val user = res.getJSONObject("user")
        persist(newToken, user)
        return statusMap(user)
    }

    fun logout(): Map<String, Any?> {
        ensureLoaded()
        val currentToken = token
        persist("", null)
        if (currentToken.isNotEmpty()) {
            runCatching { request("POST", "/api/auth/logout", JSONObject(), currentToken) }
        }
        return statusMap(null)
    }

    // Called on the serial account executor. The lease never crosses into Dart.
    fun route(): Map<String, String> {
        ensureLoaded()
        if (token.isEmpty()) throw OnlineHttpException(401, "unauthorized")
        val result = try {
            request("GET", "/api/auth/me", route = true)
        } catch (e: OnlineHttpException) {
            if (e.status == 401) persist("", null)
            throw e
        }
        require(result.getLong("account") == userJson?.getLong("id"))
        val hub = result.getString("hub")
        val pin = result.getString("pin")
        val ttl = result.getInt("ttl")
        val ticket = result.getString("lease")
        require(hub.matches(Regex("[0-9.]{7,15}:[0-9]{1,5}")) && hub.substringAfter(':').toInt() in 1..65535)
        val octets = hub.substringBefore(':').split('.').map { it.toInt() }
        require(octets.size == 4 && octets.all { it in 0..255 })
        val ip = java.net.InetAddress.getByAddress(octets.map { it.toByte() }.toByteArray())
        require(!ip.isAnyLocalAddress && !ip.isLoopbackAddress && !ip.isSiteLocalAddress &&
                !ip.isLinkLocalAddress && !ip.isMulticastAddress)
        require(pin.matches(Regex("[a-fA-F0-9]{64}")) && ttl in 60..600)
        require(ticket.matches(Regex("[0-9]{10}[.][0-9a-f]{64}")))
        lease = ticket
        renewAt = android.os.SystemClock.elapsedRealtime() + (ttl - 30) * 1000L
        return mapOf("hub" to hub, "pin" to pin)
    }

    fun publishOffer(offerJson: String?): String {
        ensureLoaded()
        val currentToken = token
        if (currentToken.isEmpty()) throw OnlineHttpException(401, "未登录")
        val body = JSONObject()
        if (offerJson.isNullOrBlank()) {
            body.put("offer", JSONObject.NULL)
        } else {
            body.put("offer", JSONObject(offerJson))
        }
        return try {
            if (android.os.SystemClock.elapsedRealtime() >= renewAt || lease.isEmpty()) route()
            val res = try {
                request("POST", "/api/localsendup", body, currentToken)
            } catch (e: OnlineHttpException) {
                // A restarted gateway invalidates its old leases before forwarding.
                if (e.status != 428) throw e
                route()
                request("POST", "/api/localsendup", body, currentToken)
            }
            JSONObject()
                .put("account", res.optLong("account", userJson?.optLong("id") ?: 0L))
                .put("peers", res.optJSONArray("peers") ?: JSONArray())
                .toString()
        } catch (e: OnlineHttpException) {
            if (e.status == 401 && token == currentToken) persist("", null)
            throw e
        }
    }
}
