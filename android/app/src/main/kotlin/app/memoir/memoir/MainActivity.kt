package app.memoir.memoir

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.UserNotAuthenticatedException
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
import java.security.UnrecoverableKeyException
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL_NAME = "app.memoir.journal/biometric_crypto"
        private const val BIO_KEY_ALIAS = "memoir_bio_wrap_key_v1"
        private const val CRED_KEY_ALIAS = "memoir_cred_wrap_key_v1"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val MODE_STRONG_CRYPTO = "strong_crypto"
        private const val MODE_COMBINED_CRYPTO = "combined_crypto"
        private const val MODE_CRED_TIMED = "cred_timed"
        private const val CRED_VALIDITY_SECONDS = 15
        private const val CONFIRM_CREDENTIAL_REQUEST_CODE = 41902
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private var activePrompt: BiometricPrompt? = null
    private var activeSafeResult: SafeResult? = null
    private var pendingPromptAction: (() -> Unit)? = null
    private var pendingTimeoutRunnable: Runnable? = null
    private var pendingCredentialCallback: ((Boolean) -> Unit)? = null

    private class SafeResult(private val raw: MethodChannel.Result) {
        private val settled = AtomicBoolean(false)

        fun isSettled(): Boolean = settled.get()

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

    override fun onStop() {
        super.onStop()
        // Only cancel a queued prompt that never started showing. Do NOT cancel an active prompt
        // or ConfirmDeviceCredentialActivity here, because device credential prompts legitimately
        // move MainActivity to onStop() while the user enters their phone PIN/pattern/password.
        if (pendingPromptAction != null && pendingCredentialCallback == null) {
            cancelPendingQueueOnly("Authentication cancelled while app moved to background.")
        }
    }

    override fun onDestroy() {
        if (!isChangingConfigurations) {
            pendingCredentialCallback = null
            cancelPendingAndActivePrompt("Activity closed.")
        }
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == CONFIRM_CREDENTIAL_REQUEST_CODE) {
            val cb = pendingCredentialCallback
            pendingCredentialCallback = null
            cb?.invoke(resultCode == Activity.RESULT_OK)
        }
    }

    private fun isReadyForPrompt(): Boolean {
        return lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) &&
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

    private fun cancelPendingQueueOnly(reason: String) {
        pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingTimeoutRunnable = null
        pendingPromptAction = null
        if (activePrompt == null) {
            activeSafeResult?.error("CANCELLED", reason)
            activeSafeResult = null
        }
    }

    private fun cancelPendingAndActivePrompt(reason: String) {
        pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingTimeoutRunnable = null
        pendingPromptAction = null
        val promptToCancel = activePrompt
        val resultToCancel = activeSafeResult
        activePrompt = null
        activeSafeResult = null
        try {
            promptToCancel?.cancelAuthentication()
        } catch (_: Exception) {}
        resultToCancel?.error("CANCELLED", reason)
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, rawResult ->
                when (call.method) {
                    "checkSupport" -> handleCheckSupport(SafeResult(rawResult))
                    "getAuthCapabilities" -> {
                        val caps = queryCapabilities()
                        rawResult.success(
                            mapOf(
                                "strongBiometric" to caps.hasStrongBiometric,
                                "weakBiometric" to caps.hasWeakBiometric,
                                "deviceCredential" to caps.hasDeviceCredential,
                            )
                        )
                    }
                    "hasBiometricKey" -> {
                        val mode = call.argument<String>("mode")
                        val exists = when (mode) {
                            MODE_CRED_TIMED -> loadKey(CRED_KEY_ALIAS) != null
                            MODE_STRONG_CRYPTO, MODE_COMBINED_CRYPTO -> loadKey(BIO_KEY_ALIAS) != null
                            else -> loadKey(BIO_KEY_ALIAS) != null || loadKey(CRED_KEY_ALIAS) != null
                        }
                        rawResult.success(exists)
                    }
                    "enrollBiometric" -> handleEnroll(call, SafeResult(rawResult))
                    "unlockWithBiometric" -> handleUnlock(call, SafeResult(rawResult))
                    "clearBiometricKey" -> {
                        deleteKey(BIO_KEY_ALIAS)
                        deleteKey(CRED_KEY_ALIAS)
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

    private data class AuthCapabilities(
        val hasStrongBiometric: Boolean,
        val hasWeakBiometric: Boolean,
        val hasDeviceCredential: Boolean,
        val canEnrollBiometric: Boolean,
    )

    private fun queryCapabilities(): AuthCapabilities {
        val manager = BiometricManager.from(this)
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val isDeviceSecure = keyguard?.isDeviceSecure == true

        val strongStatus = manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        val weakStatus = manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)

        val hasStrong = strongStatus == BiometricManager.BIOMETRIC_SUCCESS
        val hasWeak = weakStatus == BiometricManager.BIOMETRIC_SUCCESS
        val hasCredential = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            manager.canAuthenticate(BiometricManager.Authenticators.DEVICE_CREDENTIAL) ==
                BiometricManager.BIOMETRIC_SUCCESS || isDeviceSecure
        } else {
            isDeviceSecure
        }
        val canEnrollBio =
            strongStatus == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED ||
                weakStatus == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED

        return AuthCapabilities(
            hasStrongBiometric = hasStrong,
            hasWeakBiometric = hasWeak,
            hasDeviceCredential = hasCredential,
            canEnrollBiometric = canEnrollBio,
        )
    }

    private fun handleCheckSupport(result: SafeResult) {
        val caps = queryCapabilities()
        when {
            caps.hasStrongBiometric || caps.hasDeviceCredential -> result.success("available")
            caps.canEnrollBiometric -> result.success("notEnrolled")
            else -> result.success("unavailable")
        }
    }

    private fun handleEnroll(call: MethodCall, result: SafeResult) {
        val mek = call.argument<ByteArray>("mek")
        if (mek == null || mek.size != 32) {
            result.error("INVALID_ARG", "Master key payload missing.")
            return
        }
        val requestedMode = call.argument<String>("mode")

        runWhenForeground(result) {
            val caps = queryCapabilities()
            if (!caps.hasStrongBiometric && !caps.hasDeviceCredential) {
                mek.fill(0)
                result.error("UNAVAILABLE", "No device lock or biometrics configured.")
                return@runWhenForeground
            }

            if (requestedMode == MODE_CRED_TIMED) {
                if (!caps.hasDeviceCredential) {
                    mek.fill(0)
                    result.error("UNAVAILABLE", "No device screen lock configured.")
                    return@runWhenForeground
                }
                enrollCredentialTimed(mek, caps, result)
                return@runWhenForeground
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && caps.hasStrongBiometric) {
                val useCombined = caps.hasDeviceCredential
                enrollCryptoMode(
                    mek = mek,
                    mode = if (useCombined) MODE_COMBINED_CRYPTO else MODE_STRONG_CRYPTO,
                    allowDeviceCredential = useCombined,
                    caps = caps,
                    result = result,
                    onCryptoFailure = {
                        if (caps.hasDeviceCredential) {
                            enrollCredentialTimed(mek, caps, result)
                        } else {
                            mek.fill(0)
                            result.error("BIO_ENROLL_ERROR", "Biometric enrollment failed.")
                        }
                    },
                )
            } else if (caps.hasStrongBiometric) {
                // API 24-29: CryptoObject cannot combine with DEVICE_CREDENTIAL.
                // Offer negative button to switch directly to device credential enrollment if available.
                enrollCryptoMode(
                    mek = mek,
                    mode = MODE_STRONG_CRYPTO,
                    allowDeviceCredential = false,
                    caps = caps,
                    result = result,
                    negativeButtonText = if (caps.hasDeviceCredential) "Use Device Lock" else "Cancel",
                    onNegativeButton = if (caps.hasDeviceCredential) {
                        { enrollCredentialTimed(mek, caps, result) }
                    } else {
                        null
                    },
                    onCryptoFailure = {
                        if (caps.hasDeviceCredential) {
                            enrollCredentialTimed(mek, caps, result)
                        } else {
                            mek.fill(0)
                            result.error("BIO_ENROLL_ERROR", "Biometric enrollment failed.")
                        }
                    },
                )
            } else {
                // Only device credential (or weak biometrics + device credential) is available.
                enrollCredentialTimed(mek, caps, result)
            }
        }
    }

    private fun enrollCryptoMode(
        mek: ByteArray,
        mode: String,
        allowDeviceCredential: Boolean,
        caps: AuthCapabilities,
        result: SafeResult,
        negativeButtonText: String = "Cancel",
        onNegativeButton: (() -> Unit)? = null,
        onCryptoFailure: () -> Unit,
    ) {
        try {
            deleteKey(BIO_KEY_ALIAS)
            val secretKey = generateBioKey(allowDeviceCredential = allowDeviceCredential)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, secretKey)

            val allowedAuthenticators = if (allowDeviceCredential && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            } else {
                BiometricManager.Authenticators.BIOMETRIC_STRONG
            }

            showCryptoPrompt(
                title = "Enable Unlock Protection",
                subtitle = if (allowDeviceCredential) {
                    "Confirm with fingerprint or device lock to protect your MEMOIR vault key"
                } else {
                    "Confirm with fingerprint to protect your MEMOIR vault key"
                },
                allowedAuthenticators = allowedAuthenticators,
                negativeButtonText = negativeButtonText,
                cipher = cipher,
                safeResult = result,
                onSuccess = { authCipher ->
                    val encrypted = authCipher.doFinal(mek)
                    mek.fill(0)
                    result.success(
                        mapOf(
                            "mode" to mode,
                            "iv" to Base64.encodeToString(authCipher.iv, Base64.NO_WRAP),
                            "cipherText" to Base64.encodeToString(encrypted, Base64.NO_WRAP),
                        )
                    )
                },
                onError = { errorCode, code, message ->
                    if (errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON && onNegativeButton != null) {
                        mainHandler.post { onNegativeButton() }
                    } else if (code == "CRYPTO_ERROR" ||
                        errorCode == BiometricPrompt.ERROR_HW_UNAVAILABLE ||
                        errorCode == BiometricPrompt.ERROR_UNABLE_TO_PROCESS
                    ) {
                        mainHandler.post { onCryptoFailure() }
                    } else {
                        mek.fill(0)
                        result.error(code, message)
                    }
                },
            )
        } catch (_: Exception) {
            onCryptoFailure()
        }
    }

    private fun enrollCredentialTimed(
        mek: ByteArray,
        caps: AuthCapabilities,
        result: SafeResult,
    ) {
        try {
            deleteKey(CRED_KEY_ALIAS)
            val credKey = generateCredKey()
            val encryptMek: () -> Unit = {
                try {
                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.ENCRYPT_MODE, credKey)
                    val encrypted = cipher.doFinal(mek)
                    mek.fill(0)
                    result.success(
                        mapOf(
                            "mode" to MODE_CRED_TIMED,
                            "iv" to Base64.encodeToString(cipher.iv, Base64.NO_WRAP),
                            "cipherText" to Base64.encodeToString(encrypted, Base64.NO_WRAP),
                        )
                    )
                } catch (e: UserNotAuthenticatedException) {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                        launchConfirmCredentialFallback(result) { confirmed ->
                            if (!confirmed) {
                                mek.fill(0)
                                result.error("CANCELLED", "Device lock verification was cancelled.")
                            } else {
                                try {
                                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                                    cipher.init(Cipher.ENCRYPT_MODE, credKey)
                                    val encrypted = cipher.doFinal(mek)
                                    mek.fill(0)
                                    result.success(
                                        mapOf(
                                            "mode" to MODE_CRED_TIMED,
                                            "iv" to Base64.encodeToString(cipher.iv, Base64.NO_WRAP),
                                            "cipherText" to Base64.encodeToString(encrypted, Base64.NO_WRAP),
                                        )
                                    )
                                } catch (inner: Exception) {
                                    mek.fill(0)
                                    result.error(
                                        "BIO_ENROLL_ERROR",
                                        inner.localizedMessage ?: "Device credential enrollment failed.",
                                    )
                                }
                            }
                        }
                    } else {
                        mek.fill(0)
                        result.error(
                            "BIO_ENROLL_ERROR",
                            e.localizedMessage ?: "Device credential enrollment failed.",
                        )
                    }
                } catch (e: Exception) {
                    mek.fill(0)
                    result.error(
                        "BIO_ENROLL_ERROR",
                        e.localizedMessage ?: "Device credential enrollment failed.",
                    )
                }
            }

            showCredentialPrompt(
                title = "Enable Device Lock",
                subtitle = "Confirm your device PIN, pattern, password, or biometrics",
                caps = caps,
                safeResult = result,
                onSuccess = encryptMek,
                onError = { _, code, message ->
                    mek.fill(0)
                    result.error(code, message)
                },
            )
        } catch (e: Exception) {
            mek.fill(0)
            result.error("BIO_ENROLL_ERROR", e.localizedMessage ?: "Device credential enrollment failed.")
        }
    }

    private fun handleUnlock(call: MethodCall, result: SafeResult) {
        val ivB64 = call.argument<String>("iv")
        val ctB64 = call.argument<String>("cipherText")
        val mode = call.argument<String>("mode") ?: MODE_STRONG_CRYPTO
        if (ivB64.isNullOrEmpty() || ctB64.isNullOrEmpty()) {
            result.error("INVALID_ARG", "Missing biometric cipher payload.")
            return
        }

        val iv: ByteArray
        val cipherText: ByteArray
        try {
            iv = Base64.decode(ivB64, Base64.NO_WRAP)
            cipherText = Base64.decode(ctB64, Base64.NO_WRAP)
        } catch (_: IllegalArgumentException) {
            result.error("KEY_INVALIDATED", "Stored biometric payload is malformed.")
            return
        }

        runWhenForeground(result) {
            if (mode == MODE_CRED_TIMED) {
                unlockCredentialTimed(iv, cipherText, result)
            } else {
                unlockCryptoMode(iv, cipherText, mode, result)
            }
        }
    }

    private fun unlockCryptoMode(
        iv: ByteArray,
        cipherText: ByteArray,
        mode: String,
        result: SafeResult,
    ) {
        try {
            val secretKey = loadKey(BIO_KEY_ALIAS)
            if (secretKey == null) {
                result.error("KEY_INVALIDATED", "Biometric key not found.")
                return
            }
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(128, iv))

            val useCombined =
                mode == MODE_COMBINED_CRYPTO && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
            val allowedAuthenticators = if (useCombined) {
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            } else {
                BiometricManager.Authenticators.BIOMETRIC_STRONG
            }

            showCryptoPrompt(
                title = "Unlock MEMOIR",
                subtitle = if (useCombined) {
                    "Use fingerprint or device lock to access your journal"
                } else {
                    "Confirm your identity to access your journal"
                },
                allowedAuthenticators = allowedAuthenticators,
                negativeButtonText = "Use Password",
                cipher = cipher,
                safeResult = result,
                onSuccess = { authCipher ->
                    val decrypted = authCipher.doFinal(cipherText)
                    result.success(decrypted)
                },
                onError = { _, code, message ->
                    result.error(code, message)
                },
            )
        } catch (_: KeyPermanentlyInvalidatedException) {
            deleteKey(BIO_KEY_ALIAS)
            result.error("KEY_INVALIDATED", "Device biometrics changed.")
        } catch (_: InvalidKeyException) {
            deleteKey(BIO_KEY_ALIAS)
            result.error("KEY_INVALIDATED", "Biometric key is no longer valid.")
        } catch (_: UnrecoverableKeyException) {
            deleteKey(BIO_KEY_ALIAS)
            result.error("KEY_INVALIDATED", "Biometric key could not be recovered.")
        } catch (e: Exception) {
            result.error("BIO_UNLOCK_ERROR", e.localizedMessage ?: "Biometric unlock failed.")
        }
    }

    private fun unlockCredentialTimed(
        iv: ByteArray,
        cipherText: ByteArray,
        result: SafeResult,
    ) {
        try {
            val secretKey = loadKey(CRED_KEY_ALIAS)
            if (secretKey == null) {
                result.error("KEY_INVALIDATED", "Device lock key not found.")
                return
            }
            val caps = queryCapabilities()
            if (!caps.hasDeviceCredential && !caps.hasStrongBiometric) {
                result.error("UNAVAILABLE", "Device lock is no longer configured.")
                return
            }

            val decryptMek: () -> Unit = {
                try {
                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(128, iv))
                    val decrypted = cipher.doFinal(cipherText)
                    result.success(decrypted)
                } catch (e: UserNotAuthenticatedException) {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                        launchConfirmCredentialFallback(result) { confirmed ->
                            if (!confirmed) {
                                result.error("CANCELLED", "Authentication cancelled.")
                            } else {
                                try {
                                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                                    cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(128, iv))
                                    val decrypted = cipher.doFinal(cipherText)
                                    result.success(decrypted)
                                } catch (inner: Exception) {
                                    result.error(
                                        "BIO_UNLOCK_ERROR",
                                        inner.localizedMessage ?: "Device unlock failed.",
                                    )
                                }
                            }
                        }
                    } else {
                        result.error(
                            "BIO_UNLOCK_ERROR",
                            e.localizedMessage ?: "Device verification did not authorize key.",
                        )
                    }
                } catch (_: KeyPermanentlyInvalidatedException) {
                    deleteKey(CRED_KEY_ALIAS)
                    result.error("KEY_INVALIDATED", "Device security credentials changed.")
                } catch (_: InvalidKeyException) {
                    deleteKey(CRED_KEY_ALIAS)
                    result.error("KEY_INVALIDATED", "Device lock key is no longer valid.")
                } catch (_: UnrecoverableKeyException) {
                    deleteKey(CRED_KEY_ALIAS)
                    result.error("KEY_INVALIDATED", "Device lock key could not be recovered.")
                } catch (e: Exception) {
                    result.error("BIO_UNLOCK_ERROR", e.localizedMessage ?: "Device unlock failed.")
                }
            }

            showCredentialPrompt(
                title = "Unlock MEMOIR",
                subtitle = "Confirm your device PIN, pattern, password, or biometrics",
                caps = caps,
                safeResult = result,
                onSuccess = decryptMek,
                onError = { _, code, message ->
                    result.error(code, message)
                },
            )
        } catch (e: Exception) {
            result.error("BIO_UNLOCK_ERROR", e.localizedMessage ?: "Device unlock failed.")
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
                if (activeSafeResult === result) {
                    activeSafeResult = null
                }
                result.error("CANCELLED", "App not in foreground for biometric prompt.")
            }
        }
        pendingTimeoutRunnable = timeout
        mainHandler.postDelayed(timeout, 2500)
    }

    private fun showCryptoPrompt(
        title: String,
        subtitle: String,
        allowedAuthenticators: Int,
        negativeButtonText: String,
        cipher: Cipher,
        safeResult: SafeResult,
        onSuccess: (Cipher) -> Unit,
        onError: (Int, String, String) -> Unit,
    ) {
        val executor = ContextCompat.getMainExecutor(this)
        lateinit var prompt: BiometricPrompt
        prompt = BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    if (activePrompt === prompt) activePrompt = null
                    if (activeSafeResult === safeResult) activeSafeResult = null
                    val authedCipher = authResult.cryptoObject?.cipher
                    if (authedCipher != null) {
                        try {
                            onSuccess(authedCipher)
                        } catch (e: Exception) {
                            onError(
                                BiometricPrompt.ERROR_UNABLE_TO_PROCESS,
                                "CRYPTO_ERROR",
                                e.localizedMessage ?: "Cipher operation failed.",
                            )
                        }
                    } else {
                        onError(
                            BiometricPrompt.ERROR_UNABLE_TO_PROCESS,
                            "CRYPTO_ERROR",
                            "Missing authenticated cipher object.",
                        )
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    if (activePrompt === prompt) activePrompt = null
                    if (activeSafeResult === safeResult) activeSafeResult = null
                    onError(errorCode, mapPromptErrorCode(errorCode), errString.toString())
                }
            }
        )

        activePrompt = prompt
        activeSafeResult = safeResult

        val builder = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setAllowedAuthenticators(allowedAuthenticators)
        if ((allowedAuthenticators and BiometricManager.Authenticators.DEVICE_CREDENTIAL) == 0) {
            builder.setNegativeButtonText(negativeButtonText)
        }
        prompt.authenticate(builder.build(), BiometricPrompt.CryptoObject(cipher))
    }

    private fun showCredentialPrompt(
        title: String,
        subtitle: String,
        caps: AuthCapabilities,
        safeResult: SafeResult,
        onSuccess: () -> Unit,
        onError: (Int, String, String) -> Unit,
    ) {
        val allowedAuthenticators = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (caps.hasStrongBiometric) {
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            } else {
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
            }
        } else {
            // androidx.biometric 1.1.0 requires BIOMETRIC_WEAK | DEVICE_CREDENTIAL on API < 30.
            BiometricManager.Authenticators.BIOMETRIC_WEAK or
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
        }

        val executor = ContextCompat.getMainExecutor(this)
        lateinit var prompt: BiometricPrompt
        prompt = BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    if (activePrompt === prompt) activePrompt = null
                    if (activeSafeResult === safeResult) activeSafeResult = null
                    onSuccess()
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    if (activePrompt === prompt) activePrompt = null
                    if (activeSafeResult === safeResult) activeSafeResult = null
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R &&
                        (errorCode == BiometricPrompt.ERROR_HW_UNAVAILABLE ||
                            errorCode == BiometricPrompt.ERROR_NO_BIOMETRICS) &&
                        caps.hasDeviceCredential
                    ) {
                        launchConfirmCredentialFallback(safeResult) { confirmed ->
                            if (confirmed) {
                                onSuccess()
                            } else {
                                onError(
                                    BiometricPrompt.ERROR_USER_CANCELED,
                                    "CANCELLED",
                                    "Authentication cancelled.",
                                )
                            }
                        }
                        return
                    }
                    onError(errorCode, mapPromptErrorCode(errorCode), errString.toString())
                }
            }
        )

        activePrompt = prompt
        activeSafeResult = safeResult

        try {
            val info = BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)
                .setAllowedAuthenticators(allowedAuthenticators)
                .build()
            prompt.authenticate(info)
        } catch (_: Exception) {
            if (activePrompt === prompt) activePrompt = null
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R && caps.hasDeviceCredential) {
                launchConfirmCredentialFallback(safeResult) { confirmed ->
                    if (confirmed) {
                        onSuccess()
                    } else {
                        onError(
                            BiometricPrompt.ERROR_USER_CANCELED,
                            "CANCELLED",
                            "Authentication cancelled.",
                        )
                    }
                }
            } else {
                if (activeSafeResult === safeResult) activeSafeResult = null
                onError(
                    BiometricPrompt.ERROR_UNABLE_TO_PROCESS,
                    "AUTH_ERROR",
                    "Could not open device authentication prompt.",
                )
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun launchConfirmCredentialFallback(
        safeResult: SafeResult,
        callback: (Boolean) -> Unit,
    ) {
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val intent = keyguard?.createConfirmDeviceCredentialIntent(
            "Unlock MEMOIR",
            "Confirm your device PIN, pattern, or password",
        )
        if (intent == null) {
            if (activeSafeResult === safeResult) activeSafeResult = null
            callback(false)
            return
        }
        activeSafeResult = safeResult
        pendingCredentialCallback = { confirmed ->
            if (activeSafeResult === safeResult) activeSafeResult = null
            callback(confirmed)
        }
        startActivityForResult(intent, CONFIRM_CREDENTIAL_REQUEST_CODE)
    }

    private fun mapPromptErrorCode(errorCode: Int): String {
        return when (errorCode) {
            BiometricPrompt.ERROR_USER_CANCELED,
            BiometricPrompt.ERROR_NEGATIVE_BUTTON,
            BiometricPrompt.ERROR_CANCELED -> "CANCELLED"
            BiometricPrompt.ERROR_NO_BIOMETRICS,
            BiometricPrompt.ERROR_NO_DEVICE_CREDENTIAL -> "KEY_INVALIDATED"
            else -> "AUTH_ERROR"
        }
    }

    private fun generateBioKey(allowDeviceCredential: Boolean): SecretKey {
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val builder = KeyGenParameterSpec.Builder(
            BIO_KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val authTypes = if (allowDeviceCredential) {
                KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL
            } else {
                KeyProperties.AUTH_BIOMETRIC_STRONG
            }
            builder.setUserAuthenticationParameters(0, authTypes)
        }
        keyGenerator.init(builder.build())
        return keyGenerator.generateKey()
    }

    private fun generateCredKey(): SecretKey {
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val buildSpec: (Boolean) -> KeyGenParameterSpec = { allowBoth ->
            val builder = KeyGenParameterSpec.Builder(
                CRED_KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(false)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val authTypes = if (allowBoth) {
                    KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL
                } else {
                    KeyProperties.AUTH_DEVICE_CREDENTIAL
                }
                builder.setUserAuthenticationParameters(CRED_VALIDITY_SECONDS, authTypes)
            } else {
                @Suppress("DEPRECATION")
                builder.setUserAuthenticationValidityDurationSeconds(CRED_VALIDITY_SECONDS)
            }
            builder.build()
        }

        try {
            keyGenerator.init(buildSpec(true))
        } catch (e: Exception) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                keyGenerator.init(buildSpec(false))
            } else {
                throw e
            }
        }
        return keyGenerator.generateKey()
    }

    private fun loadKey(alias: String): SecretKey? {
        return try {
            val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            ks.getKey(alias, null) as? SecretKey
        } catch (_: Exception) {
            null
        }
    }

    private fun deleteKey(alias: String) {
        try {
            val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            if (ks.containsAlias(alias)) {
                ks.deleteEntry(alias)
            }
        } catch (_: Exception) {}
    }
}
