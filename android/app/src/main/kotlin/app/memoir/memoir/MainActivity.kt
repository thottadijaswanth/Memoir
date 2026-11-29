package app.memoir.memoir

import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.annotation.NonNull
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.InvalidKeyException
import java.security.KeyStore
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "app.memoir.journal/biometric_crypto"
    private val keyAlias = "memoir_bio_wrap_key_v1"
    private val androidKeyStore = "AndroidKeyStore"
    private val mainHandler = Handler(Looper.getMainLooper())

    private var activePrompt: BiometricPrompt? = null
    private var activeSafeResult: SafeResult? = null
    private var pendingPromptAction: (() -> Unit)? = null
    private var pendingTimeoutRunnable: Runnable? = null

    private class SafeResult(private val raw: MethodChannel.Result) {
        private val settled = AtomicBoolean(false)

        fun success(value: Any?) {
            if (settled.compareAndSet(false, true)) {
                raw.success(value)
            }
        }

        fun error(code: String, message: String?) {
            if (settled.compareAndSet(false, true)) {
                raw.error(code, message, null)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Protect journal content from appearing in Android Recents thumbnails by default.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun onResume() {
        super.onResume()
        tryRunPendingPrompt()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            tryRunPendingPrompt()
        }
    }

    override fun onStop() {
        super.onStop()
        cancelPendingAndActivePrompt("Authentication cancelled while app moved to background.")
    }

    override fun onDestroy() {
        cancelPendingAndActivePrompt("Activity closed.")
        super.onDestroy()
    }

    private fun isReadyForPrompt(): Boolean {
        return lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) &&
            hasWindowFocus() &&
            !isFinishing &&
            !isDestroyed
    }

    private fun tryRunPendingPrompt() {
        val action = pendingPromptAction ?: return
        if (!isReadyForPrompt()) return
        pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingTimeoutRunnable = null
        pendingPromptAction = null
        mainHandler.post { action.invoke() }
    }

    private fun cancelPendingAndActivePrompt(reason: String) {
        pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingTimeoutRunnable = null
        pendingPromptAction = null
        try {
            activePrompt?.cancelAuthentication()
        } catch (_: Exception) {}
        activePrompt = null
        activeSafeResult?.error("CANCELLED", reason)
        activeSafeResult = null
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, rawResult ->
                when (call.method) {
                    "checkSupport" -> handleCheckSupport(SafeResult(rawResult))
                    "hasBiometricKey" -> rawResult.success(loadBiometricKey() != null)
                    "enrollBiometric" -> handleEnroll(call, SafeResult(rawResult))
                    "unlockWithBiometric" -> handleUnlock(call, SafeResult(rawResult))
                    "clearBiometricKey" -> {
                        deleteKey()
                        rawResult.success(null)
                    }
                    "setScreenSecurity" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        rawResult.success(null)
                    }
                    else -> rawResult.notImplemented()
                }
            }
    }

    private fun handleCheckSupport(result: SafeResult) {
        val manager = BiometricManager.from(this)
        when (manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)) {
            BiometricManager.BIOMETRIC_SUCCESS -> result.success("available")
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> result.success("notEnrolled")
            else -> result.success("unavailable")
        }
    }

    private fun handleEnroll(call: MethodCall, result: SafeResult) {
        val mek = call.argument<ByteArray>("mek")
        if (mek == null || mek.size != 32) {
            result.error("INVALID_ARG", "Master key payload missing.")
            return
        }
        runWhenForeground(result) {
            try {
                deleteKey()
                val secretKey = generateBiometricKey()
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.ENCRYPT_MODE, secretKey)

                showPrompt(
                    title = "Enable Biometric Unlock",
                    subtitle = "Protect your MEMOIR vault key with device biometrics",
                    cipher = cipher,
                    safeResult = result,
                    onSuccess = { authCipher ->
                        val encrypted = authCipher.doFinal(mek)
                        mek.fill(0)
                        result.success(
                            mapOf(
                                "iv" to Base64.encodeToString(authCipher.iv, Base64.NO_WRAP),
                                "cipherText" to Base64.encodeToString(encrypted, Base64.NO_WRAP),
                            )
                        )
                    },
                    onError = { code, message ->
                        mek.fill(0)
                        result.error(code, message)
                    }
                )
            } catch (e: Exception) {
                mek.fill(0)
                result.error("BIO_ENROLL_ERROR", e.localizedMessage ?: "Biometric enrollment failed.")
            }
        }
    }

    private fun handleUnlock(call: MethodCall, result: SafeResult) {
        val ivB64 = call.argument<String>("iv")
        val ctB64 = call.argument<String>("cipherText")
        if (ivB64 == null || ctB64 == null) {
            result.error("INVALID_ARG", "Missing biometric cipher payload.")
            return
        }
        runWhenForeground(result) {
            try {
                val secretKey = loadBiometricKey()
                if (secretKey == null) {
                    result.error("KEY_INVALIDATED", "Biometric key not found.")
                    return@runWhenForeground
                }
                val iv = Base64.decode(ivB64, Base64.NO_WRAP)
                val cipherText = Base64.decode(ctB64, Base64.NO_WRAP)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(128, iv))

                showPrompt(
                    title = "Unlock MEMOIR",
                    subtitle = "Confirm your identity to access your journal",
                    cipher = cipher,
                    safeResult = result,
                    onSuccess = { authCipher ->
                        val decrypted = authCipher.doFinal(cipherText)
                        result.success(decrypted)
                    },
                    onError = { code, message ->
                        result.error(code, message)
                    }
                )
            } catch (e: KeyPermanentlyInvalidatedException) {
                deleteKey()
                result.error("KEY_INVALIDATED", "Device biometrics changed.")
            } catch (e: InvalidKeyException) {
                deleteKey()
                result.error("KEY_INVALIDATED", "Biometric key is no longer valid.")
            } catch (e: Exception) {
                result.error("BIO_UNLOCK_ERROR", e.localizedMessage ?: "Biometric unlock failed.")
            }
        }
    }

    private fun runWhenForeground(result: SafeResult, action: () -> Unit) {
        cancelPendingAndActivePrompt("Superseded by a new biometric request.")
        activeSafeResult = result

        if (isReadyForPrompt()) {
            action()
            return
        }

        pendingPromptAction = action
        val timeout = Runnable {
            if (pendingPromptAction != null) {
                pendingPromptAction = null
                activeSafeResult?.error("CANCELLED", "App not in foreground for biometric prompt.")
                activeSafeResult = null
            }
        }
        pendingTimeoutRunnable = timeout
        mainHandler.postDelayed(timeout, 2500)
    }

    private fun showPrompt(
        title: String,
        subtitle: String,
        cipher: Cipher,
        safeResult: SafeResult,
        onSuccess: (Cipher) -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val executor = ContextCompat.getMainExecutor(this)
        val prompt = BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    activePrompt = null
                    activeSafeResult = null
                    val authedCipher = authResult.cryptoObject?.cipher
                    if (authedCipher != null) {
                        try {
                            onSuccess(authedCipher)
                        } catch (e: Exception) {
                            onError("CRYPTO_ERROR", e.localizedMessage ?: "Cipher operation failed.")
                        }
                    } else {
                        onError("CRYPTO_ERROR", "Missing authenticated cipher object.")
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    activePrompt = null
                    activeSafeResult = null
                    if (errorCode == BiometricPrompt.ERROR_USER_CANCELED ||
                        errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON ||
                        errorCode == BiometricPrompt.ERROR_CANCELED
                    ) {
                        onError("CANCELLED", errString.toString())
                    } else {
                        onError("AUTH_ERROR", errString.toString())
                    }
                }
            }
        )

        activePrompt = prompt
        activeSafeResult = safeResult

        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setNegativeButtonText("Use Password")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()

        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    private fun generateBiometricKey(): SecretKey {
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, androidKeyStore)
        val builder = KeyGenParameterSpec.Builder(
            keyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        }
        keyGenerator.init(builder.build())
        return keyGenerator.generateKey()
    }

    private fun loadBiometricKey(): SecretKey? {
        val ks = KeyStore.getInstance(androidKeyStore).apply { load(null) }
        return ks.getKey(keyAlias, null) as? SecretKey
    }

    private fun deleteKey() {
        try {
            val ks = KeyStore.getInstance(androidKeyStore).apply { load(null) }
            if (ks.containsAlias(keyAlias)) {
                ks.deleteEntry(keyAlias)
            }
        } catch (_: Exception) {}
    }
}
