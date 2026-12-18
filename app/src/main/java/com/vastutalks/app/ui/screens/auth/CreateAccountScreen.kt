package com.vastutalks.app.ui.screens.auth

import androidx.compose.ui.text.withStyle
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.Email
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.LocationOn
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.PhoneAndroid
import androidx.compose.material.icons.outlined.WorkspacePremium
import com.vastutalks.app.ui.components.CompassMark
import com.vastutalks.app.ui.components.DarkScreenStatusBar
import com.vastutalks.app.ui.components.NightHero
import com.vastutalks.app.ui.components.SecureNote
import com.vastutalks.app.ui.components.SquareIconButton
import com.vastutalks.app.ui.theme.CardBorder
import com.vastutalks.app.ui.theme.TextBody
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.TextSecondary
import com.vastutalks.app.ui.theme.VastuPrimarySoft
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.Email
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.Support
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import kotlinx.coroutines.launch
import androidx.lifecycle.repeatOnLifecycle
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vastutalks.app.data.model.ExpertProfile
import com.vastutalks.app.data.model.UserRole
import com.vastutalks.app.ui.theme.TextHint
import com.vastutalks.app.ui.components.keepAboveKeyboard
import androidx.compose.material.icons.filled.Close
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.vastutalks.app.data.repository.ExpertDetails
import com.vastutalks.app.ui.components.GradientButton
import com.vastutalks.app.ui.components.ProfilePhotoEditor
import com.vastutalks.app.ui.components.VastuTextField
import com.vastutalks.app.ui.theme.AuthGradient
import com.vastutalks.app.ui.theme.VastuPrimary

@Composable
fun CreateAccountScreen(
    onBack: () -> Unit,
    onAccountCreated: () -> Unit,
    onOpenTerms: () -> Unit,
    onOpenPrivacyPolicy: () -> Unit,
    /** Opened from the Partner app's "Apply": start on the Vastu Expert role. */
    startAsExpert: Boolean = false,
    authViewModel: AuthViewModel = viewModel()
) {
    var fullName by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var mobile by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var passwordVisible by remember { mutableStateOf(false) }
    var confirmPasswordVisible by remember { mutableStateOf(false) }
    var agreedToTerms by remember { mutableStateOf(false) }
    var selectedRole by remember { mutableStateOf(if (startAsExpert) UserRole.VASTU_EXPERT else UserRole.NORMAL_USER) }
    var photo by remember { mutableStateOf<android.graphics.Bitmap?>(null) }
    // Expert-only: the details shown on their card and profile.
    // An expert can pick several specialties; stored joined as one string (see ExpertProfile.specialties).
    var specialties by remember { mutableStateOf(listOf<String>()) }
    var experience by remember { mutableStateOf("") }
    var city by remember { mutableStateOf("") }
    var bio by remember { mutableStateOf("") }
    var chatFee by remember { mutableStateOf("") }
    var videoFee by remember { mutableStateOf("") }

    val uiState by authViewModel.uiState.collectAsState()
    val phoneStep by authViewModel.phoneStep.collectAsState()
    val phoneError by authViewModel.phoneError.collectAsState()
    val emailStep by authViewModel.emailStep.collectAsState()
    val emailError by authViewModel.emailError.collectAsState()
    // Leaving sign-up half-way must not leave a half-made session behind.
    val leave = {
        authViewModel.abandonSignUp()
        onBack()
    }
    androidx.activity.compose.BackHandler { leave() }

    var errorText by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(uiState.errorMessage) {
        if (uiState.errorMessage != null) {
            errorText = uiState.errorMessage
            authViewModel.clearError()
        }
    }

    val isExpert = selectedRole == UserRole.VASTU_EXPERT
    val context = androidx.compose.ui.platform.LocalContext.current
    /** An expert's application went through: show the "Request submitted" dialog. */
    var submitted by remember { mutableStateOf(false) }
    /** When the expert applied; set, the form shows the design's "Application under review" countdown. */
    // Applied earlier from this phone and not approved yet: they can't apply
    // again, and the countdown runs on from that last request.
    var reviewAt by remember { mutableStateOf(PendingApplication.load(context)?.atMillis) }
    val showSubmitted = { if (reviewAt == null) reviewAt = System.currentTimeMillis(); submitted = true }
    /** Expert role with an application already in review: the form is replaced by the review status. */
    val locked = isExpert && reviewAt != null
    val formScroll = rememberScrollState()
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    // Everything still missing, so the user knows why the button is disabled.
    val missing = buildList {
        if (isExpert && photo == null) add("profile photo")
        if (fullName.isBlank()) add("name")
        if (!email.contains('@')) add("email")
        if (phoneStep !is PhoneStep.Verified) add("verified mobile number")
        // Debug test number: no phone session to verify an email on.
        else if (email.contains('@') && !isTestSignupPhone(normalizeIndianPhone(mobile)) &&
            (emailStep as? EmailStep.Verified)?.email?.equals(email.trim(), ignoreCase = true) != true
        ) add("verified email")
        if (isExpert) {
            if (specialties.isEmpty()) add("specialty")
            if ((experience.toIntOrNull() ?: 0) < 1) add("years of experience (at least 1)")
            if (city.isBlank()) add("city")
            if (bio.trim().length < 20) add("about you")
            if ((chatFee.toIntOrNull() ?: 0) < ExpertProfile.MIN_RATE) add("chat fee")
            if ((videoFee.toIntOrNull() ?: 0) < ExpertProfile.MIN_RATE) add("video call fee")
        }
        if (password.length < 6) add("password (6+ characters)")
        else if (password != confirmPassword) add("matching passwords")
        if (!agreedToTerms) add("agree to the Terms")
    }
    val canSubmit = missing.isEmpty()

    DarkScreenStatusBar()
    Box(Modifier.fillMaxSize()) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.White)
            .imePadding()
            .verticalScroll(formScroll)
    ) {
        NightHero(Modifier.fillMaxWidth()) {
            Column(Modifier.statusBarsPadding().padding(start = 22.dp, end = 22.dp, top = 12.dp, bottom = 42.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    SquareIconButton(
                        Icons.Filled.ChevronLeft, "Back", leave,
                        size = 36.dp, tint = Color.White,
                        background = Color.White.copy(alpha = 0.1f),
                        borderColor = Color.White.copy(alpha = 0.18f)
                    )
                    Row(Modifier.weight(1f), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                        CompassMark(15.dp)
                        Text("Vastu Talks", color = Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 7.dp))
                    }
                    Box(Modifier.size(36.dp))
                }
                Text(
                    "Create your account",
                    color = Color.White,
                    fontSize = 24.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(top = 22.dp, bottom = 6.dp)
                )
                Text(
                    if (isExpert) "Share your Vastu expertise and consult clients across India." else "Get AI Vastu insights and guidance from certified experts.",
                    color = Color.White.copy(alpha = 0.75f),
                    fontSize = 12.5.sp
                )
            }
        }

        Column(
            modifier = Modifier
                .offset(y = (-20).dp)
                .clip(RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp))
                .background(Color.White)
                .navigationBarsPadding()
                .padding(start = 22.dp, end = 22.dp, top = 22.dp, bottom = 4.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            reviewAt?.let { if (isExpert) ApplicationUnderReviewCard(it) }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                RoleCard(
                    title = "User",
                    sub = "Seek guidance",
                    icon = Icons.Outlined.Home,
                    selected = selectedRole == UserRole.NORMAL_USER,
                    modifier = Modifier.weight(1f)
                ) { selectedRole = UserRole.NORMAL_USER }
                RoleCard(
                    title = "Vastu Expert",
                    sub = "Offer consultations",
                    icon = Icons.Outlined.WorkspacePremium,
                    selected = selectedRole == UserRole.VASTU_EXPERT,
                    modifier = Modifier.weight(1f)
                ) { selectedRole = UserRole.VASTU_EXPERT }
            }

            if (locked) {
                val name = remember { PendingApplication.load(context)?.name.orEmpty() }
                Text(
                    (if (name.isNotBlank()) "$name, your" else "Your") +
                        " expert application has been sent. You can't send another one while it's being reviewed. " +
                        "We'll let you know once it's approved, then sign in from the Partner app.",
                    fontSize = 12.5.sp, lineHeight = 19.sp, color = TextBody
                )
                GradientButton(
                    text = "Application under review",
                    onClick = { submitted = true }
                )
            } else {
                // Experts need a photo for their card in the directory.
                if (isExpert) Row(verticalAlignment = Alignment.CenterVertically) {
                    ProfilePhotoEditor(
                        photo = "",
                        name = fullName,
                        size = 64.dp,
                        picked = photo,
                        onPicked = { photo = it }
                    )
                    Column(Modifier.padding(start = 14.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(
                            androidx.compose.ui.text.buildAnnotatedString {
                                append(if (photo != null) "Change profile photo" else "Add your profile photo")
                                if (photo == null) withStyle(androidx.compose.ui.text.SpanStyle(color = RequiredRed, fontWeight = FontWeight.SemiBold)) { append(" *") }
                            },
                            fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary
                        )
                        if (photo != null) Text(
                            "Remove photo", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFFC53030),
                            modifier = Modifier.clickable { photo = null }
                        ) else Text("A clear photo of your face. Clients see it on your profile.", fontSize = 12.sp, lineHeight = 17.sp, color = Color(0xFF5B6475))
                    }
                }
                Text(
                    androidx.compose.ui.text.buildAnnotatedString {
                        append("Fields marked ")
                        withStyle(androidx.compose.ui.text.SpanStyle(color = RequiredRed, fontWeight = FontWeight.SemiBold)) { append("*") }
                        append(" are required")
                    },
                    fontSize = 12.sp, color = Color(0xFF5B6475)
                )

                VastuTextField(value = fullName, onValueChange = { fullName = it }, placeholder = "Full name", leadingIcon = Icons.Outlined.Person, required = true)
                EmailVerifyField(
                    email = email,
                    onEmailChange = {
                        if (emailStep !is EmailStep.Idle) authViewModel.resetEmail()
                        email = it
                    },
                    step = emailStep,
                    error = emailError,
                    onSend = { authViewModel.verifyEmail(email, password, confirmPassword, fullName) },
                    onCheck = { authViewModel.checkEmailVerified() },
                    onEdit = authViewModel::resetEmail
                )
                MobileVerifyField(
                    mobile = mobile,
                    onMobileChange = {
                        if (phoneStep !is PhoneStep.Idle) authViewModel.resetPhone()
                        mobile = it
                    },
                    step = phoneStep,
                    error = phoneError,
                    onSend = { context.findActivity()?.let { authViewModel.sendPhoneCode(it, mobile) } },
                    onVerifyCode = authViewModel::verifyPhoneCode,
                    onEdit = authViewModel::resetPhone,
                    // The email is saved on this number's account: changing the number would lose it.
                    canEdit = emailStep is EmailStep.Idle
                )
                Column {
                    VastuTextField(
                        value = password,
                        onValueChange = { password = it },
                        placeholder = "Password",
                        leadingIcon = Icons.Outlined.Lock,
                        isPassword = true,
                        passwordVisible = passwordVisible,
                        onTogglePasswordVisibility = { passwordVisible = !passwordVisible },
                        required = true
                    )
                    PasswordRules(password, Modifier.padding(start = 2.dp, end = 2.dp, top = 8.dp))
                }
                Column {
                    VastuTextField(
                        value = confirmPassword,
                        onValueChange = { confirmPassword = it },
                        placeholder = "Confirm password",
                        leadingIcon = Icons.Outlined.Lock,
                        isPassword = true,
                        passwordVisible = confirmPasswordVisible,
                        onTogglePasswordVisibility = { confirmPasswordVisible = !confirmPasswordVisible },
                        required = true
                    )
                    if (confirmPassword.isNotEmpty() && password != confirmPassword) {
                        Text("Passwords do not match", fontSize = 11.sp, color = Color(0xFFE53E3E), modifier = Modifier.padding(start = 4.dp, top = 6.dp))
                    }
                }

                if (isExpert) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 4.dp)) {
                        Text("EXPERT DETAILS", color = VastuPrimary, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.4.sp)
                        Box(Modifier.padding(start = 10.dp).weight(1f).height(1.dp).background(Color(0xFFEFEFF4)))
                    }
                    Text(
                        androidx.compose.ui.text.buildAnnotatedString {
                            append("Your specialties: pick all that apply")
                            withStyle(androidx.compose.ui.text.SpanStyle(color = RequiredRed, fontWeight = FontWeight.SemiBold)) { append(" *") }
                        },
                        fontSize = 11.5.sp, color = TextSecondary
                    )
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        EXPERT_SPECIALTIES.forEach { (label, option) ->
                            val selected = option in specialties
                            Text(
                                label,
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (selected) VastuPrimary else TextBody,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(if (selected) VastuPrimarySoft else Color.White)
                                    .border(1.dp, if (selected) VastuPrimary else CardBorder, RoundedCornerShape(999.dp))
                                    .clickable { specialties = if (selected) specialties - option else specialties + option }
                                    .padding(horizontal = 12.dp, vertical = 8.dp)
                            )
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        VastuTextField(
                            value = experience,
                            // Digits only, no leading zeros, at most 2 (as in the design).
                            onValueChange = { experience = it.filter(Char::isDigit).trimStart('0').take(2).ifEmpty { if (it.any(Char::isDigit)) "0" else "" } },
                            placeholder = "Experience",
                            leadingIcon = Icons.Outlined.WorkspacePremium,
                            keyboardType = KeyboardType.Number,
                            modifier = Modifier.weight(1f),
                            required = true,
                            suffix = "yrs"
                        )
                        VastuTextField(
                            value = city,
                            onValueChange = { city = it },
                            placeholder = "City",
                            leadingIcon = Icons.Outlined.LocationOn,
                            modifier = Modifier.weight(1f),
                            required = true
                        )
                    }
                    if (experience.isNotEmpty() && (experience.toIntOrNull() ?: 0) < 1) {
                        Text("Experience must be at least 1 year", fontSize = 12.sp, color = Color(0xFFC53030), modifier = Modifier.padding(start = 4.dp).offset(y = (-4).dp))
                    }
                    VastuTextField(
                        value = bio,
                        onValueChange = { bio = it.take(400) },
                        placeholder = "About you: experience, approach and what you help clients with",
                        leadingIcon = Icons.Outlined.Info,
                        minLines = 3,
                        required = true
                    )
                    ConsultationFees(chatFee, { chatFee = it }, videoFee, { videoFee = it })
                    Text("We review every expert profile within 24 working hours before it goes live.", fontSize = 11.sp, color = TextSecondary, lineHeight = 16.sp)
                }

                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        Modifier
                            .size(20.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .background(if (agreedToTerms) VastuPrimary else Color.White)
                            .border(1.5.dp, if (agreedToTerms) VastuPrimary else Color(0xFFCBD5E0), RoundedCornerShape(6.dp))
                            .clickable { agreedToTerms = !agreedToTerms },
                        contentAlignment = Alignment.Center
                    ) {
                        if (agreedToTerms) Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(13.dp))
                    }
                    Text("I agree to the ", fontSize = 11.5.sp, color = TextSecondary, modifier = Modifier.padding(start = 10.dp).clickable { agreedToTerms = !agreedToTerms })
                    Text("Terms", fontSize = 11.5.sp, color = VastuPrimary, fontWeight = FontWeight.SemiBold, modifier = Modifier.clickable { onOpenTerms() })
                    Text(" and ", fontSize = 11.5.sp, color = TextSecondary)
                    Text("Privacy Policy", fontSize = 11.5.sp, color = VastuPrimary, fontWeight = FontWeight.SemiBold, modifier = Modifier.clickable { onOpenPrivacyPolicy() })
                    Text(" *", fontSize = 11.5.sp, color = RequiredRed, fontWeight = FontWeight.SemiBold)
                }

                if (errorText != null) {
                    Text(text = errorText ?: "", fontSize = 12.sp, color = Color(0xFFE53E3E))
                }

                GradientButton(
                    text = if (isExpert) "Apply as Expert" else "Create Account",
                    enabled = canSubmit,
                    isLoading = uiState.isLoading,
                    onClick = {
                        errorText = null
                        authViewModel.signUp(
                            fullName = fullName,
                            email = email,
                            password = password,
                            role = selectedRole,
                            phone = mobile,
                            photo = photo,
                            expert = if (isExpert) ExpertDetails(
                                ExpertProfile.joinSpecialties(EXPERT_SPECIALTIES.map { it.second }.filter { it in specialties }), experience.toInt(), city.trim(), bio.trim(),
                                chatRatePerMin = chatFee.toInt().coerceIn(ExpertProfile.MIN_RATE, ExpertProfile.MAX_RATE),
                                videoRatePerMin = videoFee.toInt().coerceIn(ExpertProfile.MIN_RATE, ExpertProfile.MAX_RATE)
                            ) else null,
                            onSuccess = {
                                // The application now exists: remember it so this phone can't send another.
                                if (isExpert) {
                                    val now = System.currentTimeMillis()
                                    com.google.firebase.auth.FirebaseAuth.getInstance().currentUser?.uid?.let {
                                        PendingApplication.save(context, it, now, fullName.trim())
                                    }
                                    reviewAt = now
                                }
                                // The email was verified on the form, so the account is ready.
                                if (isExpert) showSubmitted() else onAccountCreated()
                            }
                        )
                    }
                )
                if (!canSubmit && isExpert) {
                    Text(
                        "Still needed: " + missing.joinToString(", "),
                        fontSize = 11.5.sp,
                        color = TextSecondary,
                    )
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                Text("Already have an account? ", color = TextSecondary, fontSize = 12.5.sp)
                Text("Sign in", color = VastuPrimary, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.clickable { leave() })
            }
            SecureNote(Modifier.padding(bottom = 16.dp))
        }
    }
    // "Got it" (or ✕) closes the dialog and, as in the design, stays on the form
    // scrolled to the top, where the "Application under review" countdown shows.
    // The account can't be used until it's approved, so sign it out now.
    reviewAt?.let { at ->
        if (submitted) ApplicationSubmitted(submittedAt = at, onDone = {
            submitted = false
            authViewModel.signOut()
            scope.launch { formScroll.animateScrollTo(0) }
        })
    }
    }
}

/**
 * The design's "Request submitted" dialog after an expert applies, with the
 * time left of the 24 working hours the team takes to review them.
 */
@Composable
fun ApplicationSubmitted(submittedAt: Long, onDone: () -> Unit) {
    androidx.activity.compose.BackHandler(onBack = onDone)
    val leftLabel = reviewTimeLeft(submittedAt).label
    Box(
        Modifier
            .fillMaxSize()
            .background(Color(0x8C0F0B2E))
            .clickable(enabled = false) {}
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(24.dp))
                .background(Color.White)
        ) {
            Column(
                Modifier.padding(start = 22.dp, end = 22.dp, top = 28.dp, bottom = 22.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(Modifier.size(68.dp).clip(CircleShape).background(Color(0xFFECFDF5)), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(48.dp).clip(CircleShape).background(Color(0xFF10B981)), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(24.dp))
                    }
                }
                Text("Request submitted", fontSize = 19.sp, fontWeight = FontWeight.Bold, color = TextPrimary, modifier = Modifier.padding(top = 18.dp))
                Text(
                    androidx.compose.ui.text.buildAnnotatedString {
                        append("Your request has been submitted and will be reviewed by our internal team. We’ll get back to you within ")
                        pushStyle(androidx.compose.ui.text.SpanStyle(fontWeight = FontWeight.Bold, color = TextPrimary)); append("24 working hours"); pop()
                        append(".")
                    },
                    fontSize = 13.sp, lineHeight = 21.sp, color = TextBody, textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                    modifier = Modifier.padding(top = 10.dp)
                )
                Row(
                    Modifier
                        .padding(top = 16.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color(0xFFF7F5FF))
                        .padding(horizontal = 12.dp, vertical = 9.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(Icons.Outlined.Schedule, null, tint = Color(0xFF5B4BD6), modifier = Modifier.size(14.dp))
                    Text(" Status: Under review · $leftLabel left", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF5B4BD6))
                }
                Box(
                    Modifier
                        .padding(top = 20.dp)
                        .fillMaxWidth()
                        .height(50.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(VastuPrimary)
                        .clickable(onClick = onDone),
                    contentAlignment = Alignment.Center
                ) {
                    Text("Got it", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            Box(
                Modifier
                    .align(Alignment.TopEnd)
                    .padding(12.dp)
                    .size(40.dp)
                    .clip(CircleShape)
                    .background(Color(0xFFF1F1F6))
                    .clickable(onClick = onDone),
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Filled.Close, "Close", tint = Color(0xFF334155), modifier = Modifier.size(18.dp))
            }
        }
    }
}

private const val REVIEW_MILLIS = 24 * 60 * 60 * 1000L

private class ReviewTimeLeft(val label: String, val fraction: Float)

/** Ticks every second: what's left of the 24 h review that started at [submittedAt]. */
@Composable
private fun reviewTimeLeft(submittedAt: Long): ReviewTimeLeft {
    var now by remember { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(submittedAt) {
        while (true) {
            kotlinx.coroutines.delay(1_000)
            now = System.currentTimeMillis()
        }
    }
    val leftMs = (submittedAt + REVIEW_MILLIS - now).coerceIn(0, REVIEW_MILLIS)
    val left = leftMs / 1000
    return ReviewTimeLeft(
        "%dh %02dm %02ds".format(left / 3600, left % 3600 / 60, left % 60),
        1f - leftMs.toFloat() / REVIEW_MILLIS
    )
}

/**
 * The design's "Application under review" card: the time left of the 24
 * working hours, a progress bar, and when they applied / can expect a reply.
 */
@Composable
fun ApplicationUnderReviewCard(submittedAt: Long, modifier: Modifier = Modifier) {
    val t = reviewTimeLeft(submittedAt)
    val india = java.util.Locale("en", "IN")
    val time = java.text.SimpleDateFormat("h:mm a", india)
    val day = java.text.SimpleDateFormat("EEE, d MMM", india)
    val at = java.util.Date(submittedAt)
    val by = java.util.Date(submittedAt + REVIEW_MILLIS)
    val sameDay = android.text.format.DateUtils.isToday(submittedAt)
    Column(
        modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(Brush.linearGradient(listOf(Color(0xFFF7F5FF), Color(0xFFFFF7ED))))
            .border(1.dp, Color(0xFFE4DDFE), RoundedCornerShape(16.dp))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(38.dp).clip(RoundedCornerShape(12.dp)).background(VastuPrimary), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.Schedule, null, tint = Color.White, modifier = Modifier.size(18.dp))
            }
            Column(Modifier.padding(start = 10.dp)) {
                Text("Application under review", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
                Text("Our team will get back to you within 24 working hours.", fontSize = 12.sp, lineHeight = 17.sp, color = TextBody, modifier = Modifier.padding(top = 1.dp))
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.Bottom) {
            Text(t.label, fontSize = 22.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
            Text("remaining", fontSize = 12.sp, color = TextBody, modifier = Modifier.padding(bottom = 3.dp))
        }
        Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(Color(0xFFE9E5FB))) {
            Box(
                Modifier
                    .fillMaxWidth(t.fraction.coerceAtLeast(0.02f))
                    .height(6.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(Brush.horizontalGradient(listOf(VastuPrimary, Color(0xFFA855F7))))
            )
        }
        Text(
            "Submitted ${if (sameDay) "today" else day.format(at)}, ${time.format(at).lowercase()} · Expect a reply by ${day.format(by)}, ${time.format(by).lowercase()}",
            fontSize = 12.sp, lineHeight = 18.sp, color = TextBody
        )
    }
}

/**
 * The design's "Your consultation fee" card: what clients pay per minute for
 * a chat and a video call, what the expert keeps after the platform fee, and
 * the platform-fee note.
 */
@Composable
internal fun ConsultationFees(chat: String, onChat: (String) -> Unit, video: String, onVideo: (String) -> Unit) {
    val share = com.vastutalks.app.data.billing.Wallet.expertSharePercent.coerceIn(0, 100)
    val fee = 100 - share
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .border(1.dp, Color(0xFFECECF3), RoundedCornerShape(16.dp))
            .background(Color.White)
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Column {
            Text("Your consultation fee", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
            Text(
                "The price clients pay per minute. Set any amount; there is no minimum or maximum.",
                fontSize = 12.sp, color = Color(0xFF5B6475), lineHeight = 17.sp, modifier = Modifier.padding(top = 2.dp)
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            FeeField("Chat", "e.g. 30", chat, onChat, share, Modifier.weight(1f))
            FeeField("Video call", "e.g. 40", video, onVideo, share, Modifier.weight(1f))
        }
        Row(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(Color(0xFFFFFBEB))
                .border(1.dp, Color(0xFFFDE68A), RoundedCornerShape(12.dp))
                .padding(12.dp)
        ) {
            Icon(Icons.Filled.Info, null, tint = Color(0xFFB45309), modifier = Modifier.padding(top = 1.dp).size(18.dp))
            Column(Modifier.padding(start = 10.dp)) {
                Text("$fee% platform fee is deducted from your earnings", fontSize = 12.5.sp, fontWeight = FontWeight.Bold, color = Color(0xFF78350F), lineHeight = 17.sp)
                Text(
                    "You receive $share% of every paid session. Set your price with this in mind. Example: if you charge ₹40/min, you earn ${rupeesLabel(40 * share / 100.0)}/min.",
                    fontSize = 12.sp, color = Color(0xFF78350F), lineHeight = 18.sp, modifier = Modifier.padding(top = 3.dp)
                )
            }
        }
    }
}

@Composable
private fun FeeField(label: String, hint: String, value: String, onChange: (String) -> Unit, sharePercent: Int, modifier: Modifier) {
    val n = value.toIntOrNull() ?: 0
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            androidx.compose.ui.text.buildAnnotatedString {
                append(label)
                withStyle(androidx.compose.ui.text.SpanStyle(color = RequiredRed, fontWeight = FontWeight.SemiBold)) { append(" *") }
            },
            fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF334155)
        )
        Row(
            Modifier
                .fillMaxWidth()
                .height(50.dp)
                .clip(RoundedCornerShape(14.dp))
                .background(Color(0xFFF6F6F9))
                .border(1.dp, if (n > 0) Color(0xFFC4B5FD) else Color.Transparent, RoundedCornerShape(14.dp))
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("₹", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF334155))
            Box(Modifier.weight(1f).padding(start = 6.dp), contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) Text(hint, fontSize = 14.sp, color = TextHint)
                androidx.compose.foundation.text.BasicTextField(
                    value = value,
                    onValueChange = { onChange(it.filter(Char::isDigit).trimStart('0').take(5)) },
                    singleLine = true,
                    textStyle = androidx.compose.ui.text.TextStyle(fontSize = 14.sp, color = TextPrimary),
                    keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth().keepAboveKeyboard().semantics { contentDescription = "$label fee in rupees per minute" }
                )
            }
            Text("/min", fontSize = 12.sp, color = Color(0xFF5B6475))
        }
        Text(
            if (n > 0) "You earn ${rupeesLabel(n * sharePercent / 100.0)}/min after ${100 - sharePercent}%" else "Client pays this per minute",
            fontSize = 12.sp, lineHeight = 17.sp, color = if (n > 0) Color(0xFF15803D) else Color(0xFF5B6475)
        )
    }
}

/** ₹30 or ₹22.5, like the design's rounding to two decimals. */
private fun rupeesLabel(amount: Double): String {
    val rounded = Math.round(amount * 100) / 100.0
    return "₹" + if (rounded % 1.0 == 0.0) rounded.toLong().toString() else rounded.toString()
}

/** The specialties an expert can pick at sign-up (shown on their card and profile). */
internal val RequiredRed = Color(0xFFE53E3E)

/** The design's password hint and its three rules, each ticked green once met. */
@Composable
private fun PasswordRules(password: String, modifier: Modifier = Modifier) {
    val rules = listOf(
        "At least 6 characters" to (password.length >= 6),
        "Mix letters and numbers (recommended)" to (password.any(Char::isLetter) && password.any(Char::isDigit)),
        "Add a capital letter or symbol (recommended)" to (password.any(Char::isUpperCase) || password.any { !it.isLetterOrDigit() })
    )
    Column(modifier, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Text("Create a strong password that you don’t use for other apps.", fontSize = 12.sp, lineHeight = 17.sp, color = Color(0xFF5B6475))
        rules.forEach { (text, ok) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(16.dp).clip(CircleShape).background(if (ok) Color(0xFF22C55E) else Color(0xFFCBD5E1)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(10.dp))
                }
                Text(text, fontSize = 12.sp, lineHeight = 17.sp, color = if (ok) Color(0xFF15803D) else Color(0xFF5B6475), modifier = Modifier.padding(start = 6.dp))
            }
        }
    }
}

internal val EXPERT_SPECIALTIES = listOf(
    "Residential" to "Residential Vastu",
    "Commercial" to "Commercial Vastu",
    "Industrial" to "Industrial Vastu",
    "Astrology" to "Astrology & Vastu",
    "Interior" to "Interior Vastu",
    "Plot & Land" to "Plot & Land Vastu",
)

@Composable
private fun RoleCard(
    title: String,
    sub: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Box(
        modifier
            .clip(RoundedCornerShape(16.dp))
            .background(if (selected) Color(0xFFF7F5FF) else Color.White)
            .border(1.5.dp, if (selected) VastuPrimary else CardBorder, RoundedCornerShape(16.dp))
            .clickable { onClick() }
            .padding(14.dp)
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(
                Modifier
                    .size(34.dp)
                    .clip(RoundedCornerShape(11.dp))
                    .background(if (selected) VastuPrimary else Color(0xFFF3F0FF)),
                contentAlignment = Alignment.Center
            ) {
                Icon(icon, null, tint = if (selected) Color.White else VastuPrimary, modifier = Modifier.size(17.dp))
            }
            Column {
                Text(title, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
                Text(sub, fontSize = 10.5.sp, color = TextSecondary, modifier = Modifier.padding(top = 2.dp))
            }
        }
        Box(
            Modifier
                .align(Alignment.TopEnd)
                .size(18.dp)
                .clip(CircleShape)
                .background(if (selected) VastuPrimary else Color.White)
                .border(1.5.dp, if (selected) VastuPrimary else Color(0xFFCBD5E0), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            if (selected) Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(11.dp))
        }
    }
}

private tailrec fun android.content.Context.findActivity(): android.app.Activity? = when (this) {
    is android.app.Activity -> this
    is android.content.ContextWrapper -> baseContext.findActivity()
    else -> null
}

private val VerifiedGreen = Color(0xFF16A34A)

/**
 * The design's mobile field with its inline Verify step: tap Verify, a
 * 6-digit SMS code is sent (Android often reads it in by itself), and
 * once it checks out the field locks and shows "Verified".
 */
@Composable
private fun MobileVerifyField(
    mobile: String,
    onMobileChange: (String) -> Unit,
    step: PhoneStep,
    error: String?,
    onSend: () -> Unit,
    onVerifyCode: (String) -> Unit,
    onEdit: () -> Unit,
    canEdit: Boolean = true
) {
    val verified = step is PhoneStep.Verified
    val sent = step as? PhoneStep.CodeSent
    var code by remember(sent?.phone) { mutableStateOf("") }
    val canSend = normalizeIndianPhone(mobile) != null && step is PhoneStep.Idle

    Column {
        Box {
            VastuTextField(
                value = mobile,
                onValueChange = { if (!verified) onMobileChange(it.filter { c -> c.isDigit() || c == '+' || c == ' ' }.take(16)) },
                placeholder = "Mobile number",
                leadingIcon = Icons.Outlined.PhoneAndroid,
                keyboardType = KeyboardType.Phone,
                required = true
            )
            Row(Modifier.align(Alignment.CenterEnd).padding(end = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                when {
                    verified -> {
                        Icon(Icons.Filled.Check, null, tint = VerifiedGreen, modifier = Modifier.size(14.dp))
                        Text(" Verified", color = VerifiedGreen, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(end = if (canEdit) 0.dp else 6.dp))
                        if (canEdit) Text(
                            "Edit", color = VastuPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.padding(start = 10.dp).clickable(onClick = onEdit)
                        )
                    }
                    step is PhoneStep.Sending -> androidx.compose.material3.CircularProgressIndicator(
                        color = VastuPrimary, strokeWidth = 2.dp, modifier = Modifier.padding(end = 8.dp).size(18.dp)
                    )
                    sent != null -> Text(
                        "Edit", color = VastuPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(end = 6.dp).clickable(onClick = onEdit)
                    )
                    else -> Text(
                        "Verify",
                        color = Color.White,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .height(32.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .background(VastuPrimary.copy(alpha = if (canSend) 1f else 0.45f))
                            .clickable(enabled = canSend, onClick = onSend)
                            .padding(horizontal = 12.dp, vertical = 7.dp)
                    )
                }
            }
        }

        if (sent != null) {
            Column(
                Modifier
                    .padding(top = 10.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(Color(0xFFF7F5FF))
                    .border(1.dp, Color(0xFFE9E5FF), RoundedCornerShape(14.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(30.dp).clip(CircleShape).background(VastuPrimary), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Phone, null, tint = Color.White, modifier = Modifier.size(15.dp))
                    }
                    Column(Modifier.padding(start = 10.dp)) {
                        Text("Code sent by SMS", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
                        Text("Enter the 6-digit code sent to ${sent.phone}", fontSize = 10.5.sp, color = TextSecondary, modifier = Modifier.padding(top = 1.dp))
                    }
                }
                OtpBoxes(code = code, onChange = {
                    code = it
                    if (it.length == 6 && !sent.checking) onVerifyCode(it)
                })
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "Resend code", color = VastuPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f).clickable(enabled = !sent.checking, onClick = onSend)
                    )
                    Box(
                        Modifier
                            .height(36.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(VastuPrimary.copy(alpha = if (code.length == 6) 1f else 0.45f))
                            .clickable(enabled = code.length == 6 && !sent.checking) { onVerifyCode(code) }
                            .padding(horizontal = 18.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        if (sent.checking) androidx.compose.material3.CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                        else Text("Verify", color = Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
        if (error != null) {
            Text(error, fontSize = 11.sp, color = Color(0xFFE53E3E), modifier = Modifier.padding(start = 4.dp, top = 6.dp))
        }
    }
}

/**
 * The email field with an inline Verify step, like the mobile's: tap Verify
 * and a link is emailed; once it's opened (checked every few seconds, and on
 * "I've opened it") the field shows "Verified". The application is only sent
 * after that.
 */
@Composable
private fun EmailVerifyField(
    email: String,
    onEmailChange: (String) -> Unit,
    step: EmailStep,
    error: String?,
    onSend: () -> Unit,
    onCheck: suspend () -> Unit,
    onEdit: () -> Unit
) {
    val verified = step is EmailStep.Verified
    val sent = step as? EmailStep.LinkSent
    val canSend = email.contains('@') && step is EmailStep.Idle
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var checking by remember { mutableStateOf(false) }
    val lifecycle = androidx.lifecycle.compose.LocalLifecycleOwner.current.lifecycle

    // Coming back from the mail app is enough: keep checking while the link is out.
    if (sent != null) LaunchedEffect(sent.email) {
        lifecycle.repeatOnLifecycle(androidx.lifecycle.Lifecycle.State.RESUMED) {
            while (true) {
                onCheck()
                kotlinx.coroutines.delay(4_000)
            }
        }
    }

    Column {
        Box {
            VastuTextField(
                value = email,
                onValueChange = { if (!verified && sent == null) onEmailChange(it.trim()) },
                placeholder = "Email",
                leadingIcon = Icons.Outlined.Email,
                keyboardType = KeyboardType.Email,
                required = true
            )
            Row(Modifier.align(Alignment.CenterEnd).padding(end = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                when {
                    verified -> {
                        Icon(Icons.Filled.Check, null, tint = VerifiedGreen, modifier = Modifier.size(14.dp))
                        Text(" Verified", color = VerifiedGreen, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold)
                        Text(
                            "Edit", color = VastuPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.padding(start = 10.dp).clickable(onClick = onEdit)
                        )
                    }
                    step is EmailStep.Sending -> androidx.compose.material3.CircularProgressIndicator(
                        color = VastuPrimary, strokeWidth = 2.dp, modifier = Modifier.padding(end = 8.dp).size(18.dp)
                    )
                    sent != null -> Text(
                        "Edit", color = VastuPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(end = 6.dp).clickable(onClick = onEdit)
                    )
                    else -> Text(
                        "Verify",
                        color = Color.White,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .height(32.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .background(VastuPrimary.copy(alpha = if (canSend) 1f else 0.45f))
                            .clickable(enabled = canSend, onClick = onSend)
                            .padding(horizontal = 12.dp, vertical = 7.dp)
                    )
                }
            }
        }

        if (sent != null) {
            Column(
                Modifier
                    .padding(top = 10.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(Color(0xFFF7F5FF))
                    .border(1.dp, Color(0xFFE9E5FF), RoundedCornerShape(14.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(30.dp).clip(CircleShape).background(VastuPrimary), contentAlignment = Alignment.Center) {
                        Icon(Icons.Outlined.Email, null, tint = Color.White, modifier = Modifier.size(15.dp))
                    }
                    Column(Modifier.padding(start = 10.dp)) {
                        Text("Check your email", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
                        Text(
                            "Open the link we sent to ${sent.email}, then come back. Check spam if it's not there.",
                            fontSize = 10.5.sp, color = TextSecondary, lineHeight = 14.sp, modifier = Modifier.padding(top = 1.dp)
                        )
                    }
                }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "Resend link", color = VastuPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f).clickable(onClick = onSend)
                    )
                    Box(
                        Modifier
                            .height(36.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(VastuPrimary)
                            .clickable(enabled = !checking) {
                                scope.launch { checking = true; onCheck(); checking = false }
                            }
                            .padding(horizontal = 18.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        if (checking) androidx.compose.material3.CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                        else Text("I've opened it", color = Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
        if (error != null) {
            Text(error, fontSize = 11.sp, color = Color(0xFFE53E3E), modifier = Modifier.padding(start = 4.dp, top = 6.dp))
        }
    }
}

/** Six digit boxes over one hidden text field, so paste and SMS-code autofill work. */
@Composable
internal fun OtpBoxes(code: String, onChange: (String) -> Unit) {
    val focus = remember { androidx.compose.ui.focus.FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    androidx.compose.foundation.text.BasicTextField(
        value = code,
        onValueChange = { onChange(it.filter(Char::isDigit).take(6)) },
        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
        modifier = Modifier.fillMaxWidth().focusRequester(focus),
        decorationBox = {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                repeat(6) { i ->
                    val active = i == code.length
                    Box(
                        Modifier
                            .weight(1f)
                            .height(44.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color.White)
                            .border(if (active) 1.5.dp else 1.dp, if (active) VastuPrimary else Color(0xFFE9E5FF), RoundedCornerShape(10.dp)),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(code.getOrNull(i)?.toString().orEmpty(), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
                    }
                }
            }
        }
    )
}
