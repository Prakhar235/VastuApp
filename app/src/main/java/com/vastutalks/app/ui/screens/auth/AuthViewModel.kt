package com.vastutalks.app.ui.screens.auth

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.vastutalks.app.data.model.UserRole
import com.vastutalks.app.data.repository.AuthRepository
import com.vastutalks.app.data.repository.ExpertDetails
import com.vastutalks.app.data.repository.ProfilePhotos
import com.vastutalks.app.data.repository.UserRepository
import com.google.firebase.FirebaseException
import com.google.firebase.FirebaseTooManyRequestsException
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.PhoneAuthCredential
import com.google.firebase.auth.PhoneAuthOptions
import com.google.firebase.auth.PhoneAuthProvider
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Where the sign-up mobile number is in verification. */
sealed interface PhoneStep {
    data object Idle : PhoneStep
    data object Sending : PhoneStep
    /** SMS sent; waiting for the 6-digit code. */
    data class CodeSent(val phone: String, val checking: Boolean = false) : PhoneStep
    data class Verified(val phone: String) : PhoneStep
}

/** Where the sign-up email is in verification (an emailed link, checked inline like the mobile). */
sealed interface EmailStep {
    data object Idle : EmailStep
    data object Sending : EmailStep
    /** Link sent; waiting for it to be opened. */
    data class LinkSent(val email: String) : EmailStep
    data class Verified(val email: String) : EmailStep
}

/** "98765 43210", "+91 98765 43210" or "919876543210" → "+919876543210"; null if it isn't a usable number. */
/**
 * Debug builds only: a mobile number that skips the SMS code and the
 * "already registered" check, so sign-up can be tested end to end again and
 * again (each run makes a fresh email/password account). Release builds never
 * accept it.
 */
const val TEST_SIGNUP_PHONE = "+919999999999"
fun isTestSignupPhone(phone: String?): Boolean =
    com.vastutalks.app.BuildConfig.DEBUG && phone == TEST_SIGNUP_PHONE

fun normalizeIndianPhone(input: String): String? {
    val digits = input.filter(Char::isDigit)
    return when {
        input.trim().startsWith("+") && digits.length in 10..15 -> "+$digits"
        digits.length == 10 -> "+91$digits"
        digits.length == 12 && digits.startsWith("91") -> "+$digits"
        digits.length == 11 && digits.startsWith("0") -> "+91${digits.drop(1)}"
        else -> null
    }
}

data class AuthUiState(
    val isLoading: Boolean = false,
    val errorMessage: String? = null
)

/**
 * Shared by SignInScreen and CreateAccountScreen. One instance per screen
 * (Compose's default viewModel() scopes it to the NavHost back-stack entry),
 * so each screen gets its own isLoading/error state.
 */
class AuthViewModel(
    private val authRepository: AuthRepository = AuthRepository(),
    private val userRepository: UserRepository = UserRepository()
) : ViewModel() {

    private val _uiState = MutableStateFlow(AuthUiState())
    val uiState: StateFlow<AuthUiState> = _uiState.asStateFlow()

    private val _phoneStep = MutableStateFlow<PhoneStep>(PhoneStep.Idle)
    val phoneStep: StateFlow<PhoneStep> = _phoneStep.asStateFlow()
    private val _phoneError = MutableStateFlow<String?>(null)
    val phoneError: StateFlow<String?> = _phoneError.asStateFlow()
    private var verificationId: String? = null

    private val _emailStep = MutableStateFlow<EmailStep>(EmailStep.Idle)
    val emailStep: StateFlow<EmailStep> = _emailStep.asStateFlow()
    private val _emailError = MutableStateFlow<String?>(null)
    val emailError: StateFlow<String?> = _emailError.asStateFlow()
    /** Set once the account is saved: leaving the screen then keeps the session. */
    private var signUpDone = false

    /**
     * Emails a verification link for [email]. The password is saved with it, so
     * the mobile must be verified and the password set first.
     */
    fun verifyEmail(email: String, password: String, confirmPassword: String, displayName: String) {
        _emailError.value = null
        val trimmed = email.trim()
        val problem = when {
            !Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$").matches(trimmed) -> "Enter a valid email."
            _phoneStep.value !is PhoneStep.Verified -> "Verify your mobile number first."
            password.length < 6 -> "Set a password (6+ characters) first. It's saved with your email."
            password != confirmPassword -> "Passwords don't match."
            else -> null
        }
        if (problem != null) { _emailError.value = problem; return }
        _emailStep.value = EmailStep.Sending
        viewModelScope.launch {
            authRepository.startEmailVerification(trimmed, password, displayName).fold(
                onSuccess = { verified -> _emailStep.value = if (verified) EmailStep.Verified(trimmed) else EmailStep.LinkSent(trimmed) },
                onFailure = {
                    _emailStep.value = EmailStep.Idle
                    _emailError.value = it.message
                }
            )
        }
    }

    /** Checks whether the emailed link has been opened yet. */
    suspend fun checkEmailVerified() {
        val sent = _emailStep.value as? EmailStep.LinkSent ?: return
        if (authRepository.isEmailVerified(sent.email)) _emailStep.value = EmailStep.Verified(sent.email)
    }

    /** The email was edited: it has to be verified again. */
    fun resetEmail() {
        _emailError.value = null
        _emailStep.value = EmailStep.Idle
    }

    /** Leaving sign-up before it's done: drop the half-made session this screen started. */
    fun abandonSignUp() {
        if (signUpDone) return
        if (_phoneStep.value is PhoneStep.Verified || _emailStep.value !is EmailStep.Idle) authRepository.signOut()
        else resetPhone()
    }
    private var resendToken: PhoneAuthProvider.ForceResendingToken? = null

    /** Texts a code to [rawPhone]. On most phones Android reads the SMS itself and verifies without typing. */
    fun sendPhoneCode(activity: android.app.Activity, rawPhone: String) {
        val phone = normalizeIndianPhone(rawPhone)
        if (phone == null) {
            _phoneError.value = "Enter a valid 10-digit mobile number."
            return
        }
        _phoneError.value = null
        if (isTestSignupPhone(phone)) {
            // Test number: no SMS, no Firebase phone account, never "already registered".
            if (authRepository.currentUser?.email.isNullOrBlank()) authRepository.signOut()
            _phoneStep.value = PhoneStep.Verified(phone)
            return
        }
        val resend = (_phoneStep.value as? PhoneStep.CodeSent)?.takeIf { it.phone == phone }?.let { resendToken }
        _phoneStep.value = PhoneStep.Sending
        val callbacks = object : PhoneAuthProvider.OnVerificationStateChangedCallbacks() {
            override fun onVerificationCompleted(credential: PhoneAuthCredential) {
                // Instant verification or SMS auto-read: no code to type.
                verifyWith(credential, phone)
            }

            override fun onVerificationFailed(e: FirebaseException) {
                _phoneStep.value = PhoneStep.Idle
                _phoneError.value = when (e) {
                    is FirebaseTooManyRequestsException -> "Too many attempts from this device. Please try again later."
                    is com.google.firebase.auth.FirebaseAuthInvalidCredentialsException -> "That mobile number isn't valid."
                    // Also raised when the SMS region policy blocks the number's country.
                    else -> if ((e as? com.google.firebase.auth.FirebaseAuthException)?.errorCode == "ERROR_OPERATION_NOT_ALLOWED")
                        "SMS verification isn't available for this number right now. Please try again later."
                    else e.message ?: "Couldn't send the code. Please try again."
                }
            }

            override fun onCodeSent(id: String, token: PhoneAuthProvider.ForceResendingToken) {
                verificationId = id
                resendToken = token
                _phoneStep.value = PhoneStep.CodeSent(phone)
            }
        }
        val options = PhoneAuthOptions.newBuilder(FirebaseAuth.getInstance())
            .setPhoneNumber(phone)
            .setTimeout(60L, TimeUnit.SECONDS)
            .setActivity(activity)
            .setCallbacks(callbacks)
            .apply { if (resend != null) setForceResendingToken(resend) }
            .build()
        PhoneAuthProvider.verifyPhoneNumber(options)
    }

    /** Checks the 6-digit [code] the user typed. */
    fun verifyPhoneCode(code: String) {
        val step = _phoneStep.value as? PhoneStep.CodeSent ?: return
        val id = verificationId ?: return
        if (code.length != 6) {
            _phoneError.value = "Enter the 6-digit code."
            return
        }
        verifyWith(PhoneAuthProvider.getCredential(id, code), step.phone)
    }

    private fun verifyWith(credential: PhoneAuthCredential, phone: String) {
        _phoneError.value = null
        _phoneStep.value = PhoneStep.CodeSent(phone, checking = true)
        viewModelScope.launch {
            authRepository.signInWithPhone(credential).fold(
                onSuccess = { _phoneStep.value = PhoneStep.Verified(phone) },
                onFailure = {
                    _phoneStep.value = if (verificationId != null) PhoneStep.CodeSent(phone) else PhoneStep.Idle
                    _phoneError.value = it.message
                }
            )
        }
    }

    /** The number was edited (or sign-up abandoned): drop the half-made, phone-only session. */
    fun resetPhone() {
        val user = authRepository.currentUser
        if (user != null && user.email.isNullOrBlank()) authRepository.signOut()
        verificationId = null
        resendToken = null
        _phoneError.value = null
        _phoneStep.value = PhoneStep.Idle
    }

    fun resendEmailVerification(onResult: (String) -> Unit) {
        viewModelScope.launch {
            authRepository.resendEmailVerification().fold(
                onSuccess = { onResult("Verification link sent again.") },
                onFailure = { onResult(it.message ?: "Couldn't send the link.") }
            )
        }
    }

    suspend fun refreshEmailVerified(): Boolean = authRepository.refreshEmailVerified()

    /** Checked by the splash screen to skip Sign In when a session already exists. */
    fun isSignedIn(): Boolean = authRepository.currentUser != null

    fun signIn(email: String, password: String, onSuccess: () -> Unit) {
        if (email.isBlank() || password.isBlank()) {
            _uiState.value = AuthUiState(errorMessage = "Enter both email and password.")
            return
        }

        _uiState.value = AuthUiState(isLoading = true)
        viewModelScope.launch {
            val result = authRepository.signIn(email, password)
            result.fold(
                onSuccess = {
                    _uiState.value = AuthUiState(isLoading = false)
                    onSuccess()
                },
                onFailure = { e ->
                    _uiState.value = AuthUiState(isLoading = false, errorMessage = e.message)
                }
            )
        }
    }

    fun signUp(
        fullName: String,
        email: String,
        password: String,
        role: UserRole,
        phone: String,
        photo: android.graphics.Bitmap?,
        expert: ExpertDetails?,
        onSuccess: () -> Unit
    ) {
        val verified = _phoneStep.value as? PhoneStep.Verified
        if (verified == null) {
            _uiState.value = AuthUiState(errorMessage = "Verify your mobile number first.")
            return
        }
        val test = isTestSignupPhone(verified.phone)
        if (!test && (_emailStep.value as? EmailStep.Verified)?.email?.equals(email.trim(), ignoreCase = true) != true) {
            _uiState.value = AuthUiState(errorMessage = "Verify your email first.")
            return
        }
        _uiState.value = AuthUiState(isLoading = true)
        viewModelScope.launch {
            val authResult = if (test) {
                // Test number: no phone-verified session to link to, so make a plain email account.
                authRepository.signUp(email, password, fullName).onSuccess { authRepository.sendEmailVerification() }
            } else authRepository.finishSignUp(password, fullName)
            val user = authResult.getOrNull()
            if (user == null) {
                _uiState.value = AuthUiState(isLoading = false, errorMessage = authResult.exceptionOrNull()?.message)
                return@launch
            }

            // The Firebase Auth account exists even if this profile write
            // fails, so don't block the user on it — just surface a message
            // if it happens. Worst case they land on Home with a default role.
            val encodedPhoto = photo?.let { withContext(Dispatchers.Default) { ProfilePhotos.encode(it) } }.orEmpty()
            val profileResult = userRepository.createProfileForNewUser(
                user.uid, fullName.trim(), email.trim(), role, verified.phone, encodedPhoto, expert
            )
            signUpDone = true
            _uiState.value = AuthUiState(
                isLoading = false,
                errorMessage = profileResult.exceptionOrNull()?.let {
                    "Account created, but saving your profile failed: ${it.message}"
                }
            )
            onSuccess()
        }
    }

    /** Sends a reset link to [email]; [onResult] gets the message to show. */
    fun sendPasswordReset(email: String, onResult: (String) -> Unit) {
        if (email.isBlank()) {
            onResult("Enter your email above, then tap Forgot password.")
            return
        }
        viewModelScope.launch {
            authRepository.sendPasswordReset(email).fold(
                onSuccess = { onResult("Password reset link sent to ${email.trim()}.") },
                onFailure = { onResult(it.message ?: "Couldn't send the reset link.") }
            )
        }
    }

    /** Emails a reset link; [onDone] gets whether it was sent, and an error message if not. */
    fun requestPasswordReset(email: String, onDone: (sent: Boolean, error: String?) -> Unit) {
        viewModelScope.launch {
            authRepository.sendPasswordReset(email.trim()).fold(
                onSuccess = { onDone(true, null) },
                onFailure = { onDone(false, it.message ?: "Couldn't send the reset link.") }
            )
        }
    }

    fun signOut() {
        authRepository.signOut()
    }

    fun clearError() {
        _uiState.value = _uiState.value.copy(errorMessage = null)
    }
}
