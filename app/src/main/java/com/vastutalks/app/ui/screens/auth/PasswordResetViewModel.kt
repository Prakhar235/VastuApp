package com.vastutalks.app.ui.screens.auth

import android.app.Activity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.google.firebase.FirebaseException
import com.google.firebase.FirebaseTooManyRequestsException
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidCredentialsException
import com.google.firebase.auth.FirebaseAuthWeakPasswordException
import com.google.firebase.auth.PhoneAuthCredential
import com.google.firebase.auth.PhoneAuthOptions
import com.google.firebase.auth.PhoneAuthProvider
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import java.util.concurrent.TimeUnit

/**
 * Forgot password by SMS: the code sent to the account's registered mobile
 * signs into that account (phone and email are linked on one account), the
 * new password is set on it, and then it's signed out again so the person
 * signs in with the new password, as the design's last step says.
 *
 * The expert sign-in's "Mobile OTP" tab uses the same steps: once the code
 * checks out (step NEW_PASSWORD, i.e. "verified") it calls [keepSignedIn].
 */
class PasswordResetViewModel : ViewModel() {
    enum class Step { PHONE, CODE, NEW_PASSWORD, DONE }

    private val auth = FirebaseAuth.getInstance()
    var step by mutableStateOf(Step.PHONE)
        private set
    var phone by mutableStateOf("")
        private set
    var busy by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set

    private var verificationId: String? = null
    private var resendToken: PhoneAuthProvider.ForceResendingToken? = null

    fun clearError() { error = null }

    fun sendCode(activity: Activity, rawPhone: String) {
        val normalized = normalizeIndianPhone(rawPhone) ?: run { error = "Enter a valid 10-digit mobile number."; return }
        val resend = resendToken.takeIf { normalized == phone }
        phone = normalized
        error = null
        busy = true
        val callbacks = object : PhoneAuthProvider.OnVerificationStateChangedCallbacks() {
            override fun onVerificationCompleted(credential: PhoneAuthCredential) = signIn(credential)
            override fun onVerificationFailed(e: FirebaseException) {
                busy = false
                error = when (e) {
                    is FirebaseTooManyRequestsException -> "Too many attempts. Try again later."
                    is FirebaseAuthInvalidCredentialsException -> "That mobile number doesn't look right."
                    else -> e.message ?: "Couldn't send the code."
                }
            }
            override fun onCodeSent(id: String, token: PhoneAuthProvider.ForceResendingToken) {
                verificationId = id
                resendToken = token
                busy = false
                step = Step.CODE
            }
        }
        val options = PhoneAuthOptions.newBuilder(auth)
            .setPhoneNumber(normalized)
            .setTimeout(60L, TimeUnit.SECONDS)
            .setActivity(activity)
            .setCallbacks(callbacks)
            .apply { if (resend != null) setForceResendingToken(resend) }
            .build()
        PhoneAuthProvider.verifyPhoneNumber(options)
    }

    fun verifyCode(code: String) {
        val id = verificationId ?: return
        if (code.length != 6) { error = "Enter the 6-digit code"; return }
        signIn(PhoneAuthProvider.getCredential(id, code))
    }

    private fun signIn(credential: PhoneAuthCredential) {
        busy = true
        error = null
        viewModelScope.launch {
            try {
                val result = auth.signInWithCredential(credential).await()
                val user = result.user
                if (user == null || user.email.isNullOrBlank()) {
                    // No full account has this number: undo the phone-only account that sign-in just made.
                    if (result.additionalUserInfo?.isNewUser == true) runCatching { user?.delete()?.await() }
                    auth.signOut()
                    error = "No account is registered with this mobile number."
                    step = Step.PHONE
                } else {
                    step = Step.NEW_PASSWORD
                }
            } catch (e: Exception) {
                error = if (e is FirebaseAuthInvalidCredentialsException) "That code isn't right. Check the SMS and try again." else e.message ?: "Couldn't verify the code."
            } finally {
                busy = false
            }
        }
    }

    fun setPassword(password: String, confirm: String) {
        if (password.length < 6) { error = "Use at least 6 characters."; return }
        if (password != confirm) { error = "Passwords do not match"; return }
        val user = auth.currentUser ?: run { step = Step.PHONE; return }
        busy = true
        error = null
        viewModelScope.launch {
            try {
                user.updatePassword(password).await()
                auth.signOut()
                step = Step.DONE
            } catch (e: Exception) {
                error = if (e is FirebaseAuthWeakPasswordException) "That password is too weak. Try a longer one." else e.message ?: "Couldn't change the password."
            } finally {
                busy = false
            }
        }
    }

    /** Mobile OTP sign-in: stay signed in to the account the code verified. */
    fun keepSignedIn() { step = Step.DONE }

    /** Back to the number, to change it. */
    fun editNumber() { step = Step.PHONE; error = null }

    /** Left before setting a new password: don't stay signed in through the back door. */
    override fun onCleared() {
        if (step == Step.NEW_PASSWORD) auth.signOut()
    }
}
