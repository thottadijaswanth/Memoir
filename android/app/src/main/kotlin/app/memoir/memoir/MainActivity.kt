package app.memoir.memoir

import android.os.Build
import android.os.Bundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.annotation.NonNull
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "app.memoir.journal/biometric_crypto"
    private val keyAlias = "memoir_bio_wrap_key_v1"
    private val androidKeyStore = "AndroidKeyStore"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Protect journal content from appearing in Android Recents thumbnails by default.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkSupport" -> handleCheckSupport(result)
                    "enrollBiometric" -> handleEnroll(call, result)
                    "unlockWithBiometric" -> handleUnlock(call, result)
                    "clearBiometricKey" -> {
                        deleteKey()
                        result.success(null)
                    }
                    "setScreenSecurity" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleCheckSupport(result: MethodChannel.Result) {
        val manager = BiometricManager.from(this)
        when (manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)) {
            BiometricManager.BIOMETRIC_SUCCESS -> result.success("available")
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> result.success("notEnrolled")
            else -> result.success("unavailable")
        }
    }

    private fun handleEnroll(call: MethodCall, result: MethodChannel.Result) {
        val mek = call.argument<ByteArray>("mek")
        if (mek == null || mek.size != 32) {
            result.error("INVALID_ARG", "Master key payload missing.", null)
            return
        }
        try {
            deleteKey()
            val secretKey = generateBiometricKey()
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, secretKey)

            showPrompt(
                title = "Enable Biometric Unlock",
                subtitle = "Protect your MEMOIR vault key with device biometrics",
                cipher = cipher,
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
                    result.error(code, message, null)
                }
            )
        } catch (e: Exception) {
            mek.fill(0)
            result.error("BIO_ENROLL_ERROR", e.localizedMessage ?: "Biometric enrollment failed.", null)
        }
    }

    private fun handleUnlock(call: MethodCall, result: MethodChannel.Result) {
        val ivB64 = call.argument<String>("iv")
        val ctB64 = call.argument<String>("cipherText")
        if (ivB64 == null || ctB64 == null) {
            result.error("INVALID_ARG", "Missing biometric cipher payload.", null)
            return
        }
        try {
            val secretKey = loadBiometricKey()
            if (secretKey == null) {
                result.error("KEY_INVALIDATED", "Biometric key not found.", null)
                return
            }
            val iv = Base64.decode(ivB64, Base64.NO_WRAP)
            val cipherText = Base64.decode(ctB64, Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(128, iv))

            showPrompt(
                title = "Unlock MEMOIR",
                subtitle = "Confirm your identity to access your journal",
                cipher = cipher,
                onSuccess = { authCipher ->
                    val decrypted = authCipher.doFinal(cipherText)
                    result.success(decrypted)
                },
                onError = { code, message ->
                    result.error(code, message, null)
                }
            )
        } catch (e: KeyPermanentlyInvalidatedException) {
            deleteKey()
            result.error("KEY_INVALIDATED", "Device biometrics changed.", null)
        } catch (e: Exception) {
            result.error("BIO_UNLOCK_ERROR", e.localizedMessage ?: "Biometric unlock failed.", null)
        }
    }

    private fun showPrompt(
        title: String,
        subtitle: String,
        cipher: Cipher,
        onSuccess: (Cipher) -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val executor = ContextCompat.getMainExecutor(this)
        val prompt = BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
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
