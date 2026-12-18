package com.vastutalks.app.data.repository

import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidCredentialsException
import com.google.firebase.auth.FirebaseAuthInvalidUserException
import com.google.firebase.auth.FirebaseAuthUserCollisionException
import com.google.firebase.auth.FirebaseAuthWeakPasswordException
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.FirebaseTooManyRequestsException
import com.google.firebase.auth.EmailAuthProvider
import com.google.firebase.auth.PhoneAuthCredential
import kotlinx.coroutines.tasks.await

/**
 * Thin wrapper around FirebaseAuth's email/password APIs.
 *
 * Kept deliberately small and framework-free (no Compose/ViewModel imports)
 * so it's easy to unit test or swap out later.
 */
/**
 * Accounts made since phone + email verification was added sign up through
 * a verified number, so they carry the "phone" provider. Those must also
 * confirm their email before using the app; older accounts are left as they are.
 */
fun FirebaseUser.needsEmailVerification(): Boolean =
    !isEmailVerified && providerData.any { it.providerId == "phone" }

class AuthRepository(
    private val firebaseAuth: FirebaseAuth = FirebaseAuth.getInstance()
) {

    /** Null when nobody is signed in. */
    val currentUser: FirebaseUser?
        get() = firebaseAuth.currentUser

    suspend fun signIn(email: String, password: String): Result<FirebaseUser> {
        return try {
            val result = firebaseAuth.signInWithEmailAndPassword(email.trim(), password).await()
            val user = result.user ?: return Result.failure(IllegalStateException("Sign-in returned no user"))
            Result.success(user)
        } catch (e: Exception) {
            Result.failure(mapAuthError(e))
        }
    }

    suspend fun signUp(email: String, password: String, displayName: String): Result<FirebaseUser> {
        return try {
            val result = firebaseAuth.createUserWithEmailAndPassword(email.trim(), password).await()
            val user = result.user ?: return Result.failure(IllegalStateException("Sign-up returned no user"))

            // Best-effort — if setting the display name fails, we still treat
            // account creation as successful since the auth account exists.
            runCatching {
                val profileUpdate = com.google.firebase.auth.UserProfileChangeRequest.Builder()
                    .setDisplayName(displayName.trim())
                    .build()
                user.updateProfile(profileUpdate).await()
            }

            Result.success(user)
        } catch (e: Exception) {
            Result.failure(mapAuthError(e))
        }
    }

    /**
     * Signs in with a verified phone [credential]. Sign-up starts here: the
     * number is checked first, then [linkEmail] adds the email and password
     * to the same account. A number that already belongs to a full account
     * (one with an email) is turned away instead of signing into it.
     */
    suspend fun signInWithPhone(credential: PhoneAuthCredential): Result<FirebaseUser> {
        return try {
            val user = firebaseAuth.signInWithCredential(credential).await().user
                ?: return Result.failure(IllegalStateException("Phone sign-in returned no user"))
            // An email but no profile is a sign-up left half-way (email added, never
            // submitted): let them carry on with it.
            if (!user.email.isNullOrBlank() && hasProfile(user.uid)) {
                firebaseAuth.signOut()
                return Result.failure(Exception("This mobile number is already registered. Sign in instead."))
            }
            Result.success(user)
        } catch (e: Exception) {
            Result.failure(mapPhoneError(e))
        }
    }

    private suspend fun hasProfile(uid: String): Boolean =
        runCatching {
            com.google.firebase.firestore.FirebaseFirestore.getInstance()
                .collection("users").document(uid).get().await().exists()
        }.getOrDefault(true)

    /**
     * Sign-up's inline email check, on the phone-verified account that's signed
     * in: adds [email] + [password] to it and emails a verification link. If an
     * email was added before, a different one gets a link that switches the
     * account over to it once opened. True if [email] is already verified.
     */
    suspend fun startEmailVerification(email: String, password: String, displayName: String): Result<Boolean> {
        val user = firebaseAuth.currentUser
            ?: return Result.failure(IllegalStateException("Verify your mobile number first."))
        val wanted = email.trim()
        return try {
            when {
                user.email.equals(wanted, ignoreCase = true) -> {
                    runCatching { user.reload().await() }
                    if (firebaseAuth.currentUser?.isEmailVerified == true) return Result.success(true)
                    user.sendEmailVerification().await()
                }
                user.email.isNullOrBlank() -> {
                    val linked = linkEmail(wanted, password, displayName).getOrThrow()
                    if (linked.isEmailVerified) return Result.success(true)
                }
                else -> user.verifyBeforeUpdateEmail(wanted).await()
            }
            Result.success(false)
        } catch (e: Exception) {
            Result.failure(
                if (e is FirebaseTooManyRequestsException) Exception("Too many emails sent. Wait a few minutes and try again.")
                else mapAuthError(e)
            )
        }
    }

    /** Re-fetches the account; true once the link for [email] has been opened. */
    suspend fun isEmailVerified(email: String): Boolean {
        val user = firebaseAuth.currentUser ?: return false
        runCatching { user.reload().await() }
        val now = firebaseAuth.currentUser ?: return false
        return now.isEmailVerified && now.email.equals(email.trim(), ignoreCase = true)
    }

    /** Sets the sign-in password and name on the account made during sign-up. */
    suspend fun finishSignUp(password: String, displayName: String): Result<FirebaseUser> {
        val user = firebaseAuth.currentUser ?: return Result.failure(IllegalStateException("Verify your mobile number first."))
        return try {
            user.updatePassword(password).await()
            runCatching {
                user.updateProfile(
                    com.google.firebase.auth.UserProfileChangeRequest.Builder().setDisplayName(displayName.trim()).build()
                ).await()
            }
            Result.success(user)
        } catch (e: Exception) {
            Result.failure(mapAuthError(e))
        }
    }

    /** Best-effort verification email to the signed-in user. */
    suspend fun sendEmailVerification() {
        runCatching { firebaseAuth.currentUser?.sendEmailVerification()?.await() }
    }

    /** Adds email + password to the phone-verified account that's signed in, then emails a verification link. */
    suspend fun linkEmail(email: String, password: String, displayName: String): Result<FirebaseUser> {
        val user = firebaseAuth.currentUser
            ?: return Result.failure(IllegalStateException("Verify your mobile number first."))
        return try {
            val linked = user.linkWithCredential(EmailAuthProvider.getCredential(email.trim(), password)).await().user ?: user
            runCatching {
                val profileUpdate = com.google.firebase.auth.UserProfileChangeRequest.Builder()
                    .setDisplayName(displayName.trim())
                    .build()
                linked.updateProfile(profileUpdate).await()
            }
            runCatching { linked.sendEmailVerification().await() }
            Result.success(linked)
        } catch (e: Exception) {
            Result.failure(mapAuthError(e))
        }
    }

    suspend fun resendEmailVerification(): Result<Unit> {
        val user = firebaseAuth.currentUser ?: return Result.failure(IllegalStateException("Not signed in"))
        return try {
            user.sendEmailVerification().await()
            Result.success(Unit)
        } catch (e: Exception) {
            Result.failure(if (e is FirebaseTooManyRequestsException) Exception("Too many emails sent. Wait a few minutes and try again.") else mapAuthError(e))
        }
    }

    /** Re-fetches the account from Firebase; true once the email link has been opened. */
    suspend fun refreshEmailVerified(): Boolean {
        val user = firebaseAuth.currentUser ?: return false
        runCatching { user.reload().await() }
        return firebaseAuth.currentUser?.isEmailVerified == true
    }

    /** Emails a password-reset link to [email]. */
    suspend fun sendPasswordReset(email: String): Result<Unit> {
        return try {
            firebaseAuth.sendPasswordResetEmail(email.trim()).await()
            Result.success(Unit)
        } catch (e: Exception) {
            Result.failure(mapAuthError(e))
        }
    }

    fun signOut() {
        firebaseAuth.signOut()
    }

    private fun mapPhoneError(e: Exception): Exception {
        val message = when (e) {
            is FirebaseAuthInvalidCredentialsException -> "That code is incorrect or has expired."
            is FirebaseTooManyRequestsException -> "Too many attempts. Please try again later."
            else -> e.message ?: "Couldn't verify the number. Please try again."
        }
        return Exception(message, e)
    }

    /** Turns Firebase's exception types into short, user-facing messages. */
    private fun mapAuthError(e: Exception): Exception {
        val message = when (e) {
            is FirebaseAuthInvalidUserException -> "No account found with that email."
            is FirebaseAuthInvalidCredentialsException -> "Incorrect email or password."
            is FirebaseAuthUserCollisionException -> "An account with that email already exists."
            is FirebaseAuthWeakPasswordException -> "Password is too weak. Use at least 6 characters."
            else -> e.message ?: "Something went wrong. Please try again."
        }
        return Exception(message, e)
    }
}
