package org.localsend.localsend_app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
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
    val endpoint: String = BuildConfig.ONLINE_ENDPOINT.trim().trimEnd('/')
    val hub: String = BuildConfig.ONLINE_HUB.trim()
    val pin: String = BuildConfig.ONLINE_PIN.trim()
    val configured: Boolean get() = endpoint.startsWith("https://") && hub.isNotEmpty()

    private val file = File(context.applicationContext.filesDir, "online_session.json")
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
        load()
    }

    fun runAsync(block: () -> Any?, onSuccess: (Any?) -> Unit, onError: (String) -> Unit) {
        executor.execute {
            try {
                onSuccess(block())
            } catch (e: OnlineHttpException) {
                onError(if (e.status == 401) "unauthorized:${e.message}" else (e.message ?: "HTTP ${e.status}"))
            } catch (e: Exception) {
                onError(e.message ?: "network_error")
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
        if (!configured || !file.exists()) return
        runCatching {
            val o = JSONObject(file.readText(Charsets.UTF_8))
            if (o.optString("endpoint") != endpoint) return
            val sealed = o.optString("sealed")
            if (sealed.isEmpty()) return
            token = open(sealed)
            userJson = o.optJSONObject("user")
        }.onFailure {
            token = ""
            userJson = null
        }
    }

    @Synchronized
    private fun persist(newToken: String, newUser: JSONObject?) {
        token = newToken
        userJson = newUser
        if (newToken.isEmpty() || newUser == null) {
            file.delete()
            return
        }
        val o = JSONObject()
            .put("endpoint", endpoint)
            .put("sealed", seal(newToken))
            .put("user", newUser)
        val tmp = File(file.parentFile, "${file.name}.tmp")
        tmp.writeText(o.toString(), Charsets.UTF_8)
        if (!tmp.renameTo(file)) {
            file.writeText(o.toString(), Charsets.UTF_8)
            tmp.delete()
        }
    }

    private fun request(method: String, path: String, body: JSONObject? = null, bearer: String = token): JSONObject {
        check(configured) { "在线账户服务未配置" }
        val conn = URL("$endpoint$path").openConnection() as HttpsURLConnection
        try {
            conn.requestMethod = method
            conn.instanceFollowRedirects = false
            conn.useCaches = false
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
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            if (code !in 200..299) {
                val msg = runCatching { JSONObject(text).getString("error") }.getOrNull() ?: "请求失败 ($code)"
                throw OnlineHttpException(code, msg)
            }
            return runCatching { JSONObject(text) }.getOrElse {
                throw OnlineHttpException(code, "服务返回格式异常")
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun statusMap(user: JSONObject?): Map<String, Any?> = mapOf(
        "configured" to configured,
        "hub" to hub,
        "pin" to pin,
        "loggedIn" to (user != null && token.isNotEmpty()),
        "account" to (user?.optLong("id") ?: 0L),
        "username" to (user?.optString("username") ?: ""),
        "email" to (user?.optString("email") ?: ""),
    )

    fun status(): Map<String, Any?> {
        ensureLoaded()
        if (!configured) return statusMap(null)
        val currentToken = token
        if (currentToken.isEmpty()) return statusMap(null)
        return try {
            val res = request("GET", "/api/auth/me", null, currentToken)
            val user = res.optJSONObject("user")
            if (user != null && token == currentToken) persist(currentToken, user)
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
        if (currentToken.isNotEmpty() && configured) {
            runCatching { request("POST", "/api/auth/logout", JSONObject(), currentToken) }
        }
        return statusMap(null)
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
            val res = request("POST", "/api/localsendup", body, currentToken)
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
