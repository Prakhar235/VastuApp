package com.vastutalks.app.ui.screens.home

import androidx.compose.foundation.border
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.outlined.AccountBalanceWallet
import androidx.compose.material.icons.outlined.Videocam
import com.vastutalks.app.data.model.SampleShop
import com.vastutalks.app.ui.components.DesignToast
import com.vastutalks.app.ui.theme.StarGold
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.material.icons.outlined.Call
import androidx.compose.material.icons.outlined.CropFree
import androidx.compose.ui.text.withStyle
import com.vastutalks.app.ui.components.AiOrb
import com.vastutalks.app.ui.components.DesignCard
import com.vastutalks.app.ui.components.OutlineButton
import com.vastutalks.app.ui.components.PrimaryButton
import com.vastutalks.app.ui.components.SquareIconButton
import com.vastutalks.app.ui.components.UnderlineTabs
import com.vastutalks.app.ui.theme.CardBorder
import com.vastutalks.app.ui.theme.Poppins
import com.vastutalks.app.ui.theme.TextBody
import com.vastutalks.app.ui.theme.TextHint
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.VastuCoral
import com.vastutalks.app.ui.theme.VastuPrimarySoft
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.filled.Close
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Chat
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.filled.Info
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Switch
import androidx.compose.material3.TextButton
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.viewmodel.compose.viewModel
import coil.compose.AsyncImage
import com.vastutalks.app.call.IncomingCallAlerts
import com.vastutalks.app.data.call.AgoraCallManager
import com.vastutalks.app.data.call.CallConnectionState
import com.vastutalks.app.data.call.TokenRepository
import com.vastutalks.app.ui.components.ProfileAvatar
import com.vastutalks.app.ui.components.ProfilePhotoEditor
import com.vastutalks.app.ui.components.PostCard
import com.vastutalks.app.ui.components.VastuTextField
import com.vastutalks.app.data.model.CallRequest
import com.vastutalks.app.data.model.CallRequestStatus
import com.vastutalks.app.data.model.AnanyaAgent
import com.vastutalks.app.data.model.CallPricing
import com.vastutalks.app.data.model.Post
import com.vastutalks.app.data.model.sortedForDirectory
import com.vastutalks.app.data.model.CallType
import com.vastutalks.app.data.model.ExpertProfile
import com.vastutalks.app.data.model.UserRole
import com.vastutalks.app.data.model.expertDisplayExtrasFor
import com.vastutalks.app.data.repository.CallSignalingRepository
import com.vastutalks.app.ui.theme.Danger
import com.vastutalks.app.ui.theme.OnlineGreen
import com.vastutalks.app.ui.theme.Success
import com.vastutalks.app.ui.theme.SurfaceLight
import com.vastutalks.app.ui.theme.TextSecondary
import com.vastutalks.app.ui.theme.VastuPrimary
import com.vastutalks.app.ui.theme.VastuPrimaryDark
import com.vastutalks.app.ui.theme.VastuSaffron
import com.vastutalks.app.ui.theme.WalletGold
import kotlinx.coroutines.launch

@Composable
fun HomeScreen(
    onNotificationsClick: () -> Unit,
    onProfileClick: () -> Unit = {},
    onCallExpert: (expertId: String, expertName: String, callType: CallType) -> Unit = { _, _, _ -> },
    onAcceptIncomingCall: (channelName: String, callType: CallType, peerName: String) -> Unit = { _, _, _ -> },
    onExpertCardClick: (expertId: String, expertName: String) -> Unit = { _, _ -> },
    onCallAgent: () -> Unit = {},
    onChatAgent: () -> Unit = {},
    onScanHome: () -> Unit = {},
    onCreatePost: () -> Unit = {},
    onOpenPost: (postId: String) -> Unit = {},
    onChatExpert: (expertId: String, expertName: String) -> Unit = { _, _ -> },
    onOpenChats: () -> Unit = {},
    onSignOut: () -> Unit = {},
    homeViewModel: HomeViewModel = viewModel()
) {
    val uiState by homeViewModel.uiState.collectAsState()
    val context = LocalContext.current

    val notificationPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { /* no-op: if denied, calls and post activity just won't show a system notification (still in the app's list) */ }

    // Everyone gets notifications now: experts for calls, likes and comments;
    // users when an expert replies to their comment.
    LaunchedEffect(uiState.role) {
        if (uiState.role != null &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    var showNotifications by remember { mutableStateOf(false) }
    if (uiState.role == UserRole.VASTU_EXPERT && uiState.myExpertProfile?.pendingReview == true) {
        // Not approved yet: no Partner app (and hidden from users) until the team reviews them.
        val me = uiState.myExpertProfile!!
        val at = me.createdAtMillis.takeIf { it > 0 } ?: System.currentTimeMillis()
        LaunchedEffect(me.uid) { com.vastutalks.app.ui.screens.auth.PendingApplication.save(context, me.uid, at, me.name) }
        ExpertUnderReview(at, onSignOut)
        return
    }
    if (uiState.role == UserRole.VASTU_EXPERT) {
        // Approved: this phone no longer has an application waiting.
        uiState.myExpertProfile?.uid?.let { uid ->
            LaunchedEffect(uid) { com.vastutalks.app.ui.screens.auth.PendingApplication.clear(context, uid) }
        }
        // Experts get the Partner app (design: "Expert App").
        com.vastutalks.app.ui.screens.expert.ExpertAppScreen(
            me = uiState.myExpertProfile,
            posts = uiState.posts,
            history = uiState.callHistory,
            incomingCall = uiState.incomingCall,
            unreadNotifications = uiState.unreadNotifications,
            unreadMessages = uiState.unreadMessages,
            pendingPhoto = uiState.pendingPhoto,
            photoError = uiState.photoError,
            onPhotoPicked = homeViewModel::updatePhoto,
            onSaveDetails = homeViewModel::updateDetails,
            onOnlineChange = homeViewModel::setOnline,
            onOpenNotifications = { showNotifications = true },
            onOpenChats = onOpenChats,
            onWriteArticle = onCreatePost,
            onOpenPost = onOpenPost,
            onAccepted = { channelName, callType, peerName -> onAcceptIncomingCall(channelName, callType, peerName) },
            onDecline = { homeViewModel.declineIncomingCall() },
            onSignOut = onSignOut
        )
        if (showNotifications) {
            com.vastutalks.app.ui.screens.post.NotificationsSheet(onDismiss = { showNotifications = false }, onOpenPost = onOpenPost, onOpenExpert = onExpertCardClick)
        }
        return
    }
    Box(Modifier.fillMaxSize()) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(SurfaceLight)
            .navigationBarsPadding()
    ) {
        // Top bar: menu (profile), greeting, wallet (or messages for experts) and notifications.
        val firstName = remember {
            com.google.firebase.auth.FirebaseAuth.getInstance().currentUser?.displayName
                ?.trim()?.substringBefore(' ')?.ifBlank { null } ?: "there"
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(start = 20.dp, end = 20.dp, top = 10.dp, bottom = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            SquareIconButton(Icons.Filled.Menu, "Menu", onProfileClick)
            Column(modifier = Modifier.weight(1f).padding(start = 12.dp)) {
                Text("Namaste,", fontSize = 11.5.sp, color = TextSecondary)
                Text(
                    firstName,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                    color = TextPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (uiState.role == UserRole.NORMAL_USER) {
                // Wallet balance pill (sample wallet, see SampleShop) — opens Profile.
                Row(
                    Modifier
                        .height(36.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color.White)
                        .border(1.dp, CardBorder, RoundedCornerShape(999.dp))
                        .clickable(onClick = onProfileClick)
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(Icons.Outlined.AccountBalanceWallet, null, tint = VastuPrimary, modifier = Modifier.size(15.dp))
                    Text(" " + SampleShop.balanceText, color = VastuPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                }
            } else {
                // Experts reply to users from their chat list.
                Box {
                    SquareIconButton(Icons.AutoMirrored.Outlined.Chat, "Messages", onOpenChats)
                    if (uiState.unreadMessages > 0) CountBadge(uiState.unreadMessages, Modifier.align(Alignment.TopEnd))
                }
            }
            Box(Modifier.width(8.dp))
            SquareIconButton(
                Icons.Outlined.Notifications, "Notifications", { showNotifications = true },
                badge = uiState.unreadNotifications > 0
            )
        }

        when (uiState.role) {
            null -> Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = VastuPrimary)
            }
            UserRole.VASTU_EXPERT -> {}
            UserRole.NORMAL_USER -> NormalUserHome(
                liveExperts = uiState.experts.sortedForDirectory(uiState.nowMillis),
                now = uiState.nowMillis,
                posts = uiState.posts,
                likedPostIds = uiState.likedPostIds,
                onLike = homeViewModel::toggleLike,
                onOpenPost = onOpenPost,
                expertsError = uiState.expertsError,
                onCallExpert = onCallExpert,
                onExpertCardClick = onExpertCardClick,
                onScanHome = onScanHome,
                onChatAgent = onChatAgent,
                onChatExpert = onChatExpert
            )
        }
    }
    if (showNotifications) {
        com.vastutalks.app.ui.screens.post.NotificationsSheet(onDismiss = { showNotifications = false }, onOpenPost = onOpenPost, onOpenExpert = onExpertCardClick)
    }
    }
}

@Composable
internal fun NormalUserHome(
    liveExperts: List<ExpertProfile>,
    now: Long,
    posts: List<Post>,
    likedPostIds: Set<String>,
    onLike: (String) -> Unit,
    onOpenPost: (String) -> Unit,
    expertsError: String?,
    onCallExpert: (expertId: String, expertName: String, callType: CallType) -> Unit,
    onExpertCardClick: (expertId: String, expertName: String) -> Unit,
    onScanHome: () -> Unit,
    onChatAgent: () -> Unit,
    onChatExpert: (expertId: String, expertName: String) -> Unit
) {
    var selectedTab by remember { mutableStateOf(HomeTab.EXPERTS) }
    var category by remember { mutableStateOf(HOME_CATEGORIES.first()) }
    var toast by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(toast) { if (toast != null) { kotlinx.coroutines.delay(1800); toast = null } }
    var preSessionFor by remember { mutableStateOf<ExpertProfile?>(null) }
    /** The sheet is for a chat rather than a video call. */
    var preSessionChat by remember { mutableStateOf(false) }
    val context = androidx.compose.ui.platform.LocalContext.current

    val shownExperts = liveExperts.filter { category.matches(it) }
    // "Top rated & most loved": the six best by (placeholder) rating, then reviews.
    val topRated = remember(liveExperts, com.vastutalks.app.data.model.ExpertStats.stats.toMap()) {
        liveExperts.sortedWith(
            compareByDescending<ExpertProfile> { expertDisplayExtrasFor(it.uid).rating }
                .thenByDescending { expertDisplayExtrasFor(it.uid).reviewCount }
        ).take(6)
    }

    Box(Modifier.fillMaxSize()) {
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp)) {
            item { AnayraCard(onScan = onScanHome, onChat = onChatAgent) }
            item { TrustBanner() }
            item {
                UnderlineTabs(
                    labels = listOf("Experts", "Posts", "Vastu Store"),
                    selected = selectedTab.ordinal,
                    onSelect = { selectedTab = HomeTab.entries[it] },
                    modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 18.dp)
                )
            }

            when (selectedTab) {
                HomeTab.EXPERTS -> {
                    if (topRated.isNotEmpty()) {
                        item {
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .padding(start = 20.dp, end = 20.dp, top = 20.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("Top rated & most loved", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, modifier = Modifier.weight(1f))
                                StatusLegend()
                            }
                        }
                        item {
                            LazyRow(
                                contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 14.dp, bottom = 2.dp),
                                horizontalArrangement = Arrangement.spacedBy(18.dp)
                            ) {
                                items(topRated, key = { it.uid }) { expert ->
                                    TopRatedItem(expert, now) { onExpertCardClick(expert.uid, expert.name) }
                                }
                            }
                        }
                    }
                    item {
                        LazyRow(
                            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 4.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            items(HOME_CATEGORIES) { c -> FilterChip(c.label, c == category) { category = c } }
                        }
                    }
                    when {
                        expertsError != null -> item {
                            Text("Couldn't load experts: $expertsError", fontSize = 12.5.sp, color = Danger, modifier = Modifier.padding(20.dp))
                        }
                        shownExperts.isEmpty() -> item {
                            Text(
                                if (liveExperts.isNotEmpty()) "No experts match your search." else "No experts have joined yet. Check back soon.",
                                fontSize = 12.5.sp,
                                color = TextSecondary,
                                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                                modifier = Modifier.fillMaxWidth().padding(horizontal = 30.dp, vertical = 30.dp)
                            )
                        }
                        else -> items(shownExperts, key = { it.uid }) { expert ->
                            ExpertRow(
                                expert = expert,
                                now = now,
                                onOpen = { onExpertCardClick(expert.uid, expert.name) },
                                onCall = { preSessionChat = false; preSessionFor = expert },
                                onChat = { preSessionChat = true; preSessionFor = expert },
                                onToast = { toast = it }
                            )
                        }
                    }
                }
                HomeTab.STORE -> item { VastuStore(onToast = { toast = it }) }
                HomeTab.POSTS -> {
                    if (posts.isEmpty()) {
                        item {
                            Text(
                                "No posts yet. Tips and updates from Vastu experts will show up here.",
                                fontSize = 12.5.sp,
                                color = TextSecondary,
                                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                                modifier = Modifier.fillMaxWidth().padding(30.dp)
                            )
                        }
                    } else {
                        item { Box(Modifier.height(2.dp)) }
                        items(posts, key = { it.id }) { post ->
                            PostCard(
                                post,
                                liked = post.id in likedPostIds,
                                onLikeClick = { onLike(post.id) },
                                onOpen = { onOpenPost(post.id) },
                                onAuthorClick = { onExpertCardClick(post.authorUid, post.authorName) },
                                following = post.authorUid in SampleShop.following,
                                onFollowClick = { SampleShop.toggleFollow(post.authorUid) },
                                modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 14.dp)
                            )
                        }
                    }
                }
            }
        }
        preSessionFor?.let { expert ->
            com.vastutalks.app.ui.components.PreSessionSheet(
                expert = expert,
                now = now,
                video = !preSessionChat,
                onDismiss = { preSessionFor = null },
                onStart = { share ->
                    preSessionFor = null
                    if (preSessionChat) onChatExpert(expert.uid, expert.name)
                    else startExpertCall(context, share) { onCallExpert(expert.uid, expert.name, CallType.VIDEO) }
                },
                onSeeOnline = { selectedTab = HomeTab.EXPERTS },
                onToast = { toast = it }
            )
        }
        toast?.let { DesignToast(it, Modifier.align(Alignment.TopCenter).padding(top = 14.dp)) }
    }
}

/** Fills in what "Share my Anayra report" sends, then starts the call. */
internal fun startExpertCall(context: android.content.Context, share: Boolean, start: () -> Unit) {
    if (!share) { com.vastutalks.app.data.model.PendingShare.report = ""; start(); return }
    kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.Dispatchers.Main).launch {
        com.vastutalks.app.data.model.PendingShare.report = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            com.vastutalks.app.data.ai.AgentChatStore(context).sharedSummary().orEmpty()
        }
        start()
    }
}

private enum class HomeTab { EXPERTS, POSTS, STORE }

/** The design's green promise under Anayra's card. */
@Composable
private fun TrustBanner() {
    Row(
        Modifier
            .padding(start = 20.dp, end = 20.dp, top = 12.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFFECFDF5))
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(Icons.Outlined.VerifiedUser, null, tint = Color(0xFF15803D), modifier = Modifier.size(18.dp))
        Column(Modifier.padding(start = 10.dp)) {
            Text("Practical remedies, never fear-based predictions.", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF14532D), lineHeight = 17.sp)
            Text("Every expert is verified: ID, certificates and a test consultation.", fontSize = 12.sp, color = Color(0xFF166534), lineHeight = 17.sp, modifier = Modifier.padding(top = 1.dp))
        }
    }
}

/** The design's category chips, matched against the expert's specialty. */
private data class HomeCategory(val label: String, val keywords: List<String>) {
    fun matches(e: ExpertProfile): Boolean =
        keywords.isEmpty() || keywords.any { it in e.specialty.lowercase() }
}

private val HOME_CATEGORIES = listOf(
    HomeCategory("All", emptyList()),
    HomeCategory("Home", listOf("residential", "home", "interior", "feng")),
    HomeCategory("Office", listOf("commercial", "office", "industrial")),
    HomeCategory("Astrology", listOf("astrology", "spiritual")),
    HomeCategory("Land", listOf("plot", "land", "traditional", "temple")),
)

/** Likes shown beside the rating: "0" until calls are rated, "1.6k" from a thousand up. */
internal fun likesLabel(likes: Int): String =
    if (likes < 1000) "$likes" else String.format(java.util.Locale.US, "%.1fk", likes / 1000.0)

/** Round photo with status dot, first name, then ★ rating and ♥ likes. */
@Composable
private fun TopRatedItem(expert: ExpertProfile, now: Long, onOpen: () -> Unit) {
    val extras = expertDisplayExtrasFor(expert.uid)
    Column(
        Modifier
            .width(64.dp)
            .clickable(onClick = onOpen),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Box(Modifier.size(60.dp)) {
            ProfileAvatar(expert.photo, expert.name, size = 60.dp, shape = CircleShape)
            StatusDot(directoryDotColor(expert, now), Modifier.align(Alignment.BottomEnd).offset((-2).dp, (-2).dp), size = 12.dp)
        }
        Text(
            expert.name.removePrefix("Dr. ").substringBefore(' '),
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = TextPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 6.dp)
        )
        Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Star, null, tint = StarGold, modifier = Modifier.size(9.dp))
            Text(" ${extras.ratingLabel}", fontSize = 10.sp, color = TextSecondary, maxLines = 1)
            Box(Modifier.width(6.dp))
            Icon(Icons.Filled.Favorite, null, tint = Color(0xFFF87171), modifier = Modifier.size(9.dp))
            Text(" ${likesLabel(extras.likes)}", fontSize = 10.sp, color = TextSecondary, maxLines = 1)
        }
    }
}

/** Anayra, the AI Vastu guide: scan the home, or ask her in chat. */
@Composable
private fun AnayraCard(onScan: () -> Unit, onChat: () -> Unit) {
    DesignCard(
        Modifier
            .fillMaxWidth()
            .padding(start = 20.dp, end = 20.dp, top = 16.dp),
        radius = 20.dp
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            AiOrb(48.dp, ringWidth = 2.5.dp, iconSize = 22.dp)
            Column(Modifier.weight(1f).padding(start = 12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(AnanyaAgent.NAME, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
                    Text(
                        "AI",
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        color = VastuPrimary,
                        letterSpacing = 0.4.sp,
                        modifier = Modifier
                            .padding(start = 6.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .background(VastuPrimarySoft)
                            .padding(horizontal = 6.dp, vertical = 2.dp)
                    )
                }
                Text(
                    androidx.compose.ui.text.buildAnnotatedString {
                        append("Your Vastu guide · ")
                        withStyle(androidx.compose.ui.text.SpanStyle(color = Success, fontWeight = FontWeight.SemiBold)) { append("10 min free") }
                    },
                    fontSize = 11.5.sp,
                    color = TextSecondary,
                    modifier = Modifier.padding(top = 2.dp)
                )
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PrimaryButton("Scan home", onScan, Modifier.weight(1f), icon = Icons.Outlined.CropFree, height = 44.dp, radius = 12.dp, fontSize = 12.5.sp, iconSize = 15.dp)
            OutlineButton(
                "Ask ${AnanyaAgent.NAME}", onChat, Modifier.weight(1f),
                icon = Icons.AutoMirrored.Outlined.Chat, height = 44.dp, borderColor = CardBorder, radius = 12.dp, fontSize = 12.5.sp, iconSize = 15.dp
            )
        }
    }
}

@Composable
private fun FilterChip(label: String, selected: Boolean, onClick: () -> Unit) {
    Text(
        label,
        fontSize = 12.sp,
        fontWeight = FontWeight.SemiBold,
        color = if (selected) Color.White else TextBody,
        modifier = Modifier
            .height(30.dp)
            .clip(RoundedCornerShape(999.dp))
            .background(if (selected) TextPrimary else Color(0xFFEEEEF4))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp)
    )
}

@Composable
private fun StatusLegend() {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        listOf("Online" to OnlineGreen, "Offline" to TextHint).forEach { (label, color) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(6.dp).clip(CircleShape).background(color))
                Text(" $label", fontSize = 10.5.sp, color = TextHint)
            }
        }
    }
}

@Composable
private fun StatusDot(color: Color, modifier: Modifier = Modifier, size: androidx.compose.ui.unit.Dp = 13.dp) {
    Box(
        modifier
            .size(size)
            .clip(CircleShape)
            .background(SurfaceLight)
            .padding(2.dp)
            .clip(CircleShape)
            .background(color)
    )
}

@Composable
private fun CountBadge(count: Long, modifier: Modifier = Modifier) {
    Box(
        modifier
            .offset(x = 4.dp, y = (-4).dp)
            .size(18.dp)
            .clip(CircleShape)
            .background(Color.White)
            .padding(1.5.dp)
            .clip(CircleShape)
            .background(VastuCoral),
        contentAlignment = Alignment.Center
    ) {
        Text(if (count > 9) "9+" else "$count", color = Color.White, fontSize = 9.sp, fontWeight = FontWeight.Bold)
    }
}

/**
 * One expert in the directory list: photo with status dot, name, specialty,
 * a status pill ("Online" / "Offline · back 10 AM"), ★ rating · rate, then
 * video call and chat — or, while they're offline, "Notify me".
 */
@Composable
private fun ExpertRow(
    expert: ExpertProfile,
    now: Long,
    onOpen: () -> Unit,
    onCall: () -> Unit,
    onChat: () -> Unit,
    onToast: (String) -> Unit
) {
    val extras = expertDisplayExtrasFor(expert.uid)
    val online = expert.isPresentAt(now)
    val busy = online && expert.isBusyAt(now)
    val notified = expert.uid in com.vastutalks.app.data.repository.NotifyWhenOnline.experts
    Column(Modifier.padding(horizontal = 20.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .clickable { onOpen() }
                .padding(vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(Modifier.size(52.dp)) {
                ProfileAvatar(expert.photo, expert.name, size = 52.dp, shape = RoundedCornerShape(14.dp))
                StatusDot(directoryDotColor(expert, now), Modifier.align(Alignment.BottomEnd).offset(2.dp, 2.dp), size = 12.dp)
            }
            Column(Modifier.weight(1f).padding(start = 12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(expert.name, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    Icon(Icons.Filled.Verified, "Verified", tint = VastuPrimary, modifier = Modifier.padding(start = 4.dp).size(14.dp))
                }
                Text(
                    expert.displaySpecialty,
                    fontSize = 12.sp,
                    color = Color(0xFF5B6475),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp)
                )
                val (pillLabel, pillBg, pillFg) = when {
                    busy -> Triple("Busy · back soon", Color(0xFFFEF3C7), Color(0xFFB45309))
                    online -> Triple("Online", Color(0xFFECFDF5), Color(0xFF15803D))
                    else -> Triple("Offline" + (expert.backLabel(now)?.let { " · $it" } ?: ""), Color(0xFFF1F1F5), Color(0xFF4B5563))
                }
                Row(
                    Modifier
                        .padding(top = 4.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(pillBg)
                        .padding(horizontal = 7.dp, vertical = 1.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.size(6.dp).clip(CircleShape).background(directoryDotColor(expert, now)))
                    Text(" $pillLabel", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = pillFg, maxLines = 1)
                }
                Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Star, null, tint = StarGold, modifier = Modifier.size(12.dp))
                    Text(" ${extras.ratingLabel}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
                    Text("  ·  ", fontSize = 12.sp, color = Color(0xFF5B6475))
                    Text(
                        "₹${expert.callRate}/min",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = TextPrimary
                    )
                }
            }
            if (online) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(
                        Modifier
                            .size(42.dp)
                            .clip(CircleShape)
                            .background(Color.White)
                            .border(1.dp, Color(0xFFECECF3), CircleShape)
                            .clickable(enabled = !busy) { onCall() },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(Icons.Outlined.Videocam, "Video call ${expert.name}", tint = if (busy) TextHint else Color(0xFF4A5568), modifier = Modifier.size(18.dp))
                    }
                    Box(
                        Modifier
                            .size(42.dp)
                            .clip(CircleShape)
                            .background(VastuPrimary)
                            .clickable { onChat() },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(Icons.AutoMirrored.Outlined.Chat, "Chat with ${expert.name}", tint = Color.White, modifier = Modifier.size(18.dp))
                    }
                }
            } else {
                Row(
                    Modifier
                        .height(42.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(if (notified) Color(0xFFF3F0FF) else Color.White)
                        .border(1.dp, Color(0xFFDCDCE6), RoundedCornerShape(999.dp))
                        .clickable {
                            val on = com.vastutalks.app.data.repository.NotifyWhenOnline.toggle(expert.uid)
                            onToast(if (on) "We’ll notify you when ${expert.name.split(' ').let { parts -> parts.getOrElse(parts.size - 2) { parts.first() } }} is online" else "Notification off")
                        }
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(Icons.Outlined.Notifications, null, tint = TextPrimary, modifier = Modifier.size(15.dp))
                    Text(" " + if (notified) "Notifying" else "Notify me", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, maxLines = 1)
                }
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(Color(0xFFF0F0F5)))
    }
}

/** The design's two-state dot: green online, grey offline (busy counts as online). */
private fun directoryDotColor(expert: ExpertProfile, now: Long): Color =
    if (expert.isPresentAt(now)) OnlineGreen else TextHint

@Composable
internal fun EditExpertDetailsDialog(
    me: ExpertProfile,
    onDismiss: () -> Unit,
    onSave: (city: String, experienceYears: Int, bio: String, onDone: (String?) -> Unit) -> Unit
) {
    var city by remember { mutableStateOf(me.city) }
    var experience by remember { mutableStateOf(if (me.experienceYears > 0) me.experienceYears.toString() else "") }
    var bio by remember { mutableStateOf(me.bio) }
    var saving by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val canSave = city.isNotBlank() && experience.toIntOrNull() != null && bio.isNotBlank() && !saving

    AlertDialog(
        onDismissRequest = { if (!saving) onDismiss() },
        containerColor = Color.White,
        title = { Text("Edit your details", fontWeight = FontWeight.Bold, color = Color(0xFF2B2B2B)) },
        text = {
            Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                Text("City", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF2B2B2B), modifier = Modifier.padding(bottom = 6.dp))
                VastuTextField(value = city, onValueChange = { city = it }, placeholder = "e.g. Mumbai", leadingIcon = Icons.Filled.LocationOn)
                Text("Years of Experience", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF2B2B2B), modifier = Modifier.padding(top = 14.dp, bottom = 6.dp))
                VastuTextField(
                    value = experience,
                    onValueChange = { experience = it.filter(Char::isDigit).take(2) },
                    placeholder = "e.g. 10",
                    leadingIcon = Icons.Filled.WorkspacePremium,
                    keyboardType = androidx.compose.ui.text.input.KeyboardType.Number
                )
                Text("About You", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF2B2B2B), modifier = Modifier.padding(top = 14.dp, bottom = 6.dp))
                VastuTextField(
                    value = bio,
                    onValueChange = { bio = it.take(400) },
                    placeholder = "Your experience, approach and what you help clients with",
                    leadingIcon = Icons.Filled.Info,
                    minLines = 4
                )
                error?.let { Text(it, color = Danger, fontSize = 12.sp, modifier = Modifier.padding(top = 10.dp)) }
            }
        },
        confirmButton = {
            TextButton(
                enabled = canSave,
                onClick = {
                    saving = true
                    error = null
                    onSave(city, experience.toInt(), bio) { failure ->
                        saving = false
                        if (failure == null) onDismiss() else error = failure
                    }
                }
            ) { Text(if (saving) "Saving…" else "Save", color = if (canSave) VastuPrimary else TextSecondary, fontWeight = FontWeight.Bold) }
        },
        dismissButton = {
            TextButton(enabled = !saving, onClick = onDismiss) { Text("Cancel", color = TextSecondary) }
        }
    )
}

internal fun expertStatusLabel(expert: ExpertProfile, now: Long): String = when {
    !expert.isPresentAt(now) -> "Offline"
    expert.isBusyAt(now) -> "On another call"
    else -> "Online now"
}

internal fun expertStatusColor(expert: ExpertProfile, now: Long): Color = when {
    !expert.isPresentAt(now) -> TextSecondary
    expert.isBusyAt(now) -> WalletGold
    else -> OnlineGreen
}

@Composable
private fun InfoPill(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String, tint: Color = VastuPrimary) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(10.dp))
            .background(SurfaceLight)
            .padding(horizontal = 8.dp, vertical = 4.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(12.dp))
            Text(" $text", fontSize = 11.sp, color = TextSecondary, fontWeight = FontWeight.SemiBold)
        }
    }
}

/** Shown to an expert who signed in before their application was approved. */
@Composable
private fun ExpertUnderReview(submittedAt: Long, onSignOut: () -> Unit) {
    Box(Modifier.fillMaxSize().background(Color.White).padding(28.dp), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("Application under review", fontSize = 19.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
            Text(
                "Thanks for applying. Our team is reviewing your expert profile and will get back to you within 24 working hours. " +
                    "Clients will see your profile once it's approved.",
                fontSize = 13.sp, lineHeight = 21.sp, color = Color(0xFF5B6475),
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                modifier = Modifier.padding(top = 10.dp)
            )
            com.vastutalks.app.ui.screens.auth.ApplicationUnderReviewCard(submittedAt, Modifier.padding(top = 20.dp))
            Text(
                "Sign out", color = VastuPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(top = 22.dp).clip(RoundedCornerShape(10.dp)).clickable { onSignOut() }.padding(horizontal = 16.dp, vertical = 10.dp)
            )
        }
    }
}
