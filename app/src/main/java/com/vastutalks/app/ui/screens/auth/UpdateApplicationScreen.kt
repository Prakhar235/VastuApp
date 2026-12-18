package com.vastutalks.app.ui.screens.auth

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.outlined.Email
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.LocationOn
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.WorkspacePremium
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.vastutalks.app.data.model.ExpertProfile
import com.vastutalks.app.data.repository.ProfilePhotos
import com.vastutalks.app.ui.components.CompassMark
import com.vastutalks.app.ui.components.DarkScreenStatusBar
import com.vastutalks.app.ui.components.GradientButton
import com.vastutalks.app.ui.components.NightHero
import com.vastutalks.app.ui.components.ProfilePhotoEditor
import com.vastutalks.app.ui.components.SecureNote
import com.vastutalks.app.ui.components.SquareIconButton
import com.vastutalks.app.ui.components.VastuTextField
import com.vastutalks.app.ui.theme.CardBorder
import com.vastutalks.app.ui.theme.TextBody
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.TextSecondary
import com.vastutalks.app.ui.theme.VastuPrimary
import com.vastutalks.app.ui.theme.VastuPrimarySoft
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await

/** What the team asked for, from infoRequests/{id}. */
private data class InfoRequest(val uid: String, val items: List<String>, val message: String, val respondedAtMillis: Long)

private sealed interface Load {
    data object SignIn : Load
    data object Loading : Load
    /** The link isn't for the account that's signed in (or the request is gone). */
    data object WrongAccount : Load
    data class Ready(val request: InfoRequest, val expert: ExpertProfile) : Load
    data object Sent : Load
}

/**
 * Opened from the "Update my application" link in a Request info email
 * (vastutalks://update-application?r=<request id>). The applicant signs in,
 * sees what the team asked for, and gets their application filled in to edit:
 * photo, name, specialties, experience, city, about and fees. Send saves it to
 * their experts/{uid} entry and marks the request answered, which emails the
 * team and puts the application back in the admin console's Pending tab
 * (functions/notifications.js onInfoResponded).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun UpdateApplicationScreen(
    requestId: String,
    onForgotPassword: () -> Unit,
    onDone: () -> Unit,
    authViewModel: AuthViewModel = viewModel()
) {
    val scope = rememberCoroutineScope()
    val db = remember { FirebaseFirestore.getInstance() }
    var state by remember { mutableStateOf<Load>(if (FirebaseAuth.getInstance().currentUser == null) Load.SignIn else Load.Loading) }
    var signedInUid by remember { mutableStateOf(FirebaseAuth.getInstance().currentUser?.uid) }

    // Signed in: fetch the request and the application it's about.
    LaunchedEffect(signedInUid) {
        val uid = signedInUid ?: return@LaunchedEffect
        state = Load.Loading
        state = runCatching {
            val doc = db.collection("infoRequests").document(requestId).get().await()
            if (!doc.exists() || doc.getString("uid") != uid) return@runCatching Load.WrongAccount
            @Suppress("UNCHECKED_CAST")
            val request = InfoRequest(
                uid = uid,
                items = (doc.get("items") as? List<String>).orEmpty(),
                message = doc.getString("message").orEmpty(),
                respondedAtMillis = doc.getLong("respondedAtMillis") ?: 0L
            )
            val expert = db.collection("experts").document(uid).get().await().toObject(ExpertProfile::class.java)
                ?.copy(uid = uid) ?: return@runCatching Load.WrongAccount
            Load.Ready(request, expert)
        }.getOrElse { Load.WrongAccount } // permission denied = someone else's request
    }

    val leave = {
        // Pending applicants aren't kept signed in; approved experts stay signed in.
        val ready = state as? Load.Ready
        if (ready == null || ready.expert.pendingReview || state is Load.Sent) authViewModel.signOut()
        onDone()
    }
    androidx.activity.compose.BackHandler { leave() }

    DarkScreenStatusBar()
    Column(
        Modifier
            .fillMaxSize()
            .background(Color.White)
            .imePadding()
            .verticalScroll(rememberScrollState())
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
                Text("Update your application", color = Color.White, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 22.dp, bottom = 6.dp))
                Text(
                    "Your details are filled in. Change what our team asked for, then send it back for review.",
                    color = Color.White.copy(alpha = 0.75f), fontSize = 12.5.sp
                )
            }
        }
        Column(
            Modifier
                .offset(y = (-20).dp)
                .clip(RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp))
                .background(Color.White)
                .navigationBarsPadding()
                .padding(start = 22.dp, end = 22.dp, top = 22.dp, bottom = 4.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            when (val s = state) {
                Load.SignIn -> SignInPart(authViewModel, onForgotPassword) { signedInUid = FirebaseAuth.getInstance().currentUser?.uid }
                Load.Loading -> Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = VastuPrimary, strokeWidth = 2.5.dp, modifier = Modifier.size(28.dp))
                }
                Load.WrongAccount -> {
                    Text(
                        "This link isn't for the account you're signed in with, or it has expired. Sign in with the email you applied with.",
                        fontSize = 13.sp, lineHeight = 20.sp, color = TextBody
                    )
                    GradientButton(text = "Sign in with another account", onClick = {
                        authViewModel.signOut()
                        signedInUid = null
                        state = Load.SignIn
                    })
                }
                is Load.Ready -> EditPart(s.request, s.expert) { changed ->
                    // Marks the request answered: that's what tells the team (onInfoResponded).
                    db.collection("infoRequests").document(requestId)
                        .update(mapOf("respondedAtMillis" to System.currentTimeMillis(), "changed" to changed)).await()
                    state = Load.Sent
                }
                Load.Sent -> {
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        Box(Modifier.size(64.dp).clip(CircleShape).background(Color(0xFFDCFCE7)), contentAlignment = Alignment.Center) {
                            Icon(Icons.Filled.Check, null, tint = Color(0xFF15803D), modifier = Modifier.size(32.dp))
                        }
                    }
                    Text("Update sent", fontSize = 19.sp, fontWeight = FontWeight.Bold, color = TextPrimary, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                    Text(
                        "Thank you. Our team will review your application again and get back to you within 24 working hours.",
                        fontSize = 13.sp, lineHeight = 20.sp, color = TextSecondary, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth()
                    )
                    GradientButton(text = "Done", onClick = leave)
                }
            }
            SecureNote(Modifier.padding(bottom = 16.dp))
        }
    }
}

/** Email + password, for an applicant who isn't signed in on this phone. */
@Composable
private fun SignInPart(authViewModel: AuthViewModel, onForgotPassword: () -> Unit, onSignedIn: () -> Unit) {
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var visible by remember { mutableStateOf(false) }
    val ui by authViewModel.uiState.collectAsState()
    Text("Sign in with the email and password you applied with.", fontSize = 13.sp, lineHeight = 20.sp, color = TextBody)
    VastuTextField(value = email, onValueChange = { email = it.trim() }, placeholder = "Email", leadingIcon = Icons.Outlined.Email, keyboardType = KeyboardType.Email)
    VastuTextField(
        value = password, onValueChange = { password = it }, placeholder = "Password", leadingIcon = Icons.Outlined.Lock,
        isPassword = true, passwordVisible = visible, onTogglePasswordVisibility = { visible = !visible }
    )
    ui.errorMessage?.let { Text(it, fontSize = 12.sp, color = Color(0xFFC53030)) }
    Text(
        "Forgot password?", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary,
        modifier = Modifier.clickable(onClick = onForgotPassword)
    )
    GradientButton(text = "Sign in", isLoading = ui.isLoading, enabled = email.contains('@') && password.isNotEmpty(), onClick = {
        authViewModel.signIn(email, password, onSuccess = onSignedIn)
    })
}

/** The application, filled in, with what the team asked for at the top. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun EditPart(
    request: InfoRequest,
    expert: ExpertProfile,
    onSaved: suspend (changed: List<String>) -> Unit
) {
    val scope = rememberCoroutineScope()
    var photo by remember { mutableStateOf<Bitmap?>(null) }
    var name by remember { mutableStateOf(expert.name) }
    var specialties by remember { mutableStateOf(expert.specialties) }
    var experience by remember { mutableStateOf(expert.experienceYears.takeIf { it > 0 }?.toString().orEmpty()) }
    var city by remember { mutableStateOf(expert.city) }
    var bio by remember { mutableStateOf(expert.bio) }
    var chatFee by remember { mutableStateOf(expert.chatRatePerMin.takeIf { it > 0 }?.toString().orEmpty()) }
    var videoFee by remember { mutableStateOf(expert.videoRatePerMin.takeIf { it > 0 }?.toString().orEmpty()) }
    var sending by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    // What the team asked for.
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Color(0xFFEFF6FF))
            .border(1.dp, Color(0xFFBFDBFE), RoundedCornerShape(16.dp)).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text("Our team asked for", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF1E3A8A))
        request.items.forEach { item ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(6.dp).clip(CircleShape).background(Color(0xFF1D6FE0)))
                Text(item, fontSize = 13.sp, color = Color(0xFF1E3A8A), fontWeight = FontWeight.Medium, modifier = Modifier.padding(start = 8.dp))
            }
        }
        if (request.message.isNotBlank()) Text(request.message, fontSize = 12.5.sp, lineHeight = 19.sp, color = Color(0xFF334155))
        if (request.respondedAtMillis > 0) Text("You already sent an update. You can send another one.", fontSize = 12.sp, color = Color(0xFF5B6475))
    }

    Row(verticalAlignment = Alignment.CenterVertically) {
        ProfilePhotoEditor(photo = expert.photo, name = name, size = 64.dp, picked = photo, onPicked = { photo = it })
        Column(Modifier.padding(start = 14.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text("Change profile photo", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary)
            Text("A clear photo of your face. Clients see it on your profile.", fontSize = 12.sp, lineHeight = 17.sp, color = Color(0xFF5B6475))
        }
    }
    VastuTextField(value = name, onValueChange = { name = it }, placeholder = "Full name", leadingIcon = Icons.Outlined.Person, required = true)

    Text(
        buildAnnotatedString {
            append("Your specialties: pick all that apply")
            withStyle(SpanStyle(color = RequiredRed, fontWeight = FontWeight.SemiBold)) { append(" *") }
        },
        fontSize = 11.5.sp, color = TextSecondary
    )
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        EXPERT_SPECIALTIES.forEach { (label, option) ->
            val selected = option in specialties
            Text(
                label, fontSize = 11.5.sp, fontWeight = FontWeight.Medium,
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
            onValueChange = { experience = it.filter(Char::isDigit).trimStart('0').take(2).ifEmpty { if (it.any(Char::isDigit)) "0" else "" } },
            placeholder = "Experience", leadingIcon = Icons.Outlined.WorkspacePremium, keyboardType = KeyboardType.Number,
            modifier = Modifier.weight(1f), required = true, suffix = "yrs"
        )
        VastuTextField(value = city, onValueChange = { city = it }, placeholder = "City", leadingIcon = Icons.Outlined.LocationOn, modifier = Modifier.weight(1f), required = true)
    }
    if (experience.isNotEmpty() && (experience.toIntOrNull() ?: 0) < 1) {
        Text("Experience must be at least 1 year", fontSize = 12.sp, color = Color(0xFFC53030), modifier = Modifier.padding(start = 4.dp))
    }
    VastuTextField(
        value = bio, onValueChange = { bio = it.take(400) },
        placeholder = "About you: experience, approach and what you help clients with",
        leadingIcon = Icons.Outlined.Info, minLines = 3, required = true
    )
    ConsultationFees(chatFee, { chatFee = it }, videoFee, { videoFee = it })

    val missing = buildList {
        if (name.isBlank()) add("name")
        if (specialties.isEmpty()) add("specialty")
        if ((experience.toIntOrNull() ?: 0) < 1) add("years of experience (at least 1)")
        if (city.isBlank()) add("city")
        if (bio.trim().length < 20) add("about you")
        if ((chatFee.toIntOrNull() ?: 0) < ExpertProfile.MIN_RATE) add("chat fee")
        if ((videoFee.toIntOrNull() ?: 0) < ExpertProfile.MIN_RATE) add("video call fee")
    }
    error?.let { Text(it, fontSize = 12.sp, color = Color(0xFFC53030)) }
    GradientButton(text = "Send updated details", enabled = missing.isEmpty() && !sending, isLoading = sending, onClick = {
        val spec = ExpertProfile.joinSpecialties(EXPERT_SPECIALTIES.map { it.second }.filter { it in specialties })
        val exp = experience.toInt()
        val chat = chatFee.toInt().coerceIn(ExpertProfile.MIN_RATE, ExpertProfile.MAX_RATE)
        val video = videoFee.toInt().coerceIn(ExpertProfile.MIN_RATE, ExpertProfile.MAX_RATE)
        // Plain words for the team: what this update changed.
        val changed = buildList {
            if (photo != null) add("profile photo")
            if (name.trim() != expert.name) add("name")
            if (spec != expert.specialty) add("specialties")
            if (exp != expert.experienceYears) add("experience")
            if (city.trim() != expert.city) add("city")
            if (bio.trim() != expert.bio) add("about")
            if (chat != expert.chatRatePerMin || video != expert.videoRatePerMin) add("fees")
        }
        sending = true
        error = null
        scope.launch {
            try {
                val encoded = photo?.let { kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { ProfilePhotos.encode(it) } }
                val db = FirebaseFirestore.getInstance()
                val fields = mutableMapOf<String, Any>(
                    "name" to name.trim(), "specialty" to spec, "experienceYears" to exp, "city" to city.trim(),
                    "bio" to bio.trim(), "chatRatePerMin" to chat, "videoRatePerMin" to video
                )
                encoded?.let { fields["photo"] = it }
                db.collection("experts").document(expert.uid).update(fields as Map<String, Any>).await()
                db.collection("users").document(expert.uid)
                    .update(buildMap<String, Any> { put("name", name.trim()); encoded?.let { put("photo", it) } }).await()
                onSaved(changed)
            } catch (e: Exception) {
                error = "Couldn't send your update: ${e.message}"
            } finally {
                sending = false
            }
        }
    })
    if (missing.isNotEmpty()) Text("Still needed: " + missing.joinToString(", "), fontSize = 11.5.sp, color = TextSecondary)
}
