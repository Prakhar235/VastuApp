package com.vastutalks.app.ui.screens.chat

import androidx.compose.material.icons.outlined.Flag
import androidx.compose.material.icons.outlined.ThumbUp
import androidx.compose.material.icons.outlined.ThumbDown
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.filled.ThumbDown
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.text.style.TextAlign
import com.vastutalks.app.data.ai.AgentLanguagePref
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.offset
import androidx.compose.animation.core.animateFloat
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.outlined.AccountBalanceWallet
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.PhotoCamera
import androidx.compose.material.icons.outlined.PhotoLibrary
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.ui.draw.alpha
import com.vastutalks.app.ui.theme.TextHint
import com.vastutalks.app.ui.theme.TextSecondary
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.vastutalks.app.ui.components.LightAgentTones
import com.vastutalks.app.ui.components.LocalAgentTones
import com.vastutalks.app.ui.components.softWashBackground
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.VastuPrimary
import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material.icons.outlined.EditNote
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import com.vastutalks.app.data.ai.AgentChatStore
import com.vastutalks.app.data.ai.AgentMode
import com.vastutalks.app.data.ai.AgentTurn
import com.vastutalks.app.data.ai.PhotoFacing
import com.vastutalks.app.data.ai.RoomScanHandoff
import com.vastutalks.app.data.ai.tr
import com.vastutalks.app.data.ai.VastuAgent
import com.vastutalks.app.data.model.AnanyaAgent
import com.vastutalks.app.ui.components.AgentChatMessage
import com.vastutalks.app.ui.components.AgentChatPage
import com.vastutalks.app.ui.components.AgentHeader
import com.vastutalks.app.ui.components.AgentHeaderButton
import com.vastutalks.app.ui.components.agentScreenBackground
import com.vastutalks.app.ui.components.CallTones
import com.vastutalks.app.ui.components.CapturedPhoto
import com.vastutalks.app.ui.components.CapturedVideo
import com.vastutalks.app.data.net.Connectivity
import com.vastutalks.app.ui.components.ChatSender
import com.vastutalks.app.ui.components.DarkScreenStatusBar
import com.vastutalks.app.ui.components.PhotoReviewSheet
import com.vastutalks.app.ui.components.ShareMediaActions
import com.vastutalks.app.ui.components.VideoReviewSheet
import com.vastutalks.app.ui.components.rememberPhotoCapture
import com.vastutalks.app.ui.components.rememberPhotoPicker
import com.vastutalks.app.ui.components.rememberVideoCapture
import com.vastutalks.app.ui.theme.OnlineGreen
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * The text chat with Ananya: the same agent as the call (VastuAgent in
 * [AgentMode.CHAT], so she writes fuller answers instead of speaking),
 * in English or Hindi (the switch in the header). A photo shared here —
 * from the camera or the gallery — comes back marked up with a numbered
 * list of what she found; a room scan (RoomScanScreen) arrives through
 * [RoomScanHandoff] with its marked photo and read.
 *
 * The chat is saved on the phone (AgentChatStore) as it goes, and picked
 * up again next time — both the messages and what the model remembers —
 * until the user starts a new chat.
 */
class AgentChatViewModel(application: Application) : AndroidViewModel(application) {
    private val store = AgentChatStore(application)
    private var agent = VastuAgent(AgentMode.CHAT)
    private val turnLock = Mutex()
    /** Bumped by [startNewChat], so a reply still on its way to the old chat is dropped. */
    private var chatGeneration = 0
    private var savedMarkable: List<Bitmap> = emptyList()
    private var nextId = 0
    val messages = mutableStateListOf<AgentChatMessage>()
    var pendingTurns by mutableIntStateOf(0)
        private set
    var input by mutableStateOf("")
    /** False until the saved chat has been read, so nothing typed gets mixed into it. */
    var isLoaded by mutableStateOf(false)
        private set

    init {
        viewModelScope.launch {
            val saved = withContext(Dispatchers.IO) { store.load() }
            if (saved != null && saved.messages.isNotEmpty()) {
                show(saved)
                isLoaded = true
                // Questions she never got to (the chat was closed while offline): answer them now.
                saved.messages.takeLastWhile { it.sender == ChatSender.USER && it.image == null }
                    .forEach { m -> ask(m.text) { agent.reply(m.text) } }
            } else {
                isLoaded = true
                ask { agent.greet() }
            }
            RoomScanHandoff.pending.filterNotNull().collect { RoomScanHandoff.take()?.let(::addRoomScan) }
        }
        // A call started from this chat added to it: pick that up for when they come back.
        viewModelScope.launch {
            AgentChatStore.callSaves.drop(1).collect {
                val saved = withContext(Dispatchers.IO) { store.load() } ?: return@collect
                turnLock.withLock {
                    chatGeneration++ // drop a reply still on its way to the chat as it was
                    show(saved)
                }
            }
        }
    }

    private fun show(saved: AgentChatStore.Saved) {
        messages.clear()
        messages.addAll(saved.messages)
        nextId = (saved.messages.maxOfOrNull { it.id } ?: -1) + 1
        agent.restore(saved.history, saved.markable)
        savedMarkable = agent.markableImages
    }

    /** Puts a finished room scan into the chat and into her memory of it. */
    private fun addRoomScan(scan: RoomScanHandoff.Scan) {
        val generation = chatGeneration
        viewModelScope.launch {
            turnLock.withLock {
                if (generation != chatGeneration) return@withLock
                agent.attachRoomScan(scan.walls, scan.analysis)
                val first = scan.walls.first().bitmap
                val scale = 480f / maxOf(first.width, first.height)
                add(
                    tr("I scanned my ${scan.analysis.room.lowercase()} with a video", "मैंने वीडियो से अपना ${scan.analysis.room} स्कैन किया"),
                    ChatSender.USER,
                    Bitmap.createScaledBitmap(first, (first.width * scale).toInt(), (first.height * scale).toInt(), true)
                )
                val photo = scan.analysis.findings.firstOrNull()?.photo ?: 0
                val reportId = nextId
                store.saveReport(reportId, scan.walls, scan.analysis)
                add(scan.analysis.asText(), ChatSender.AGENT, scan.analysis.markedPhoto(scan.walls, photo), hasReport = true)
            }
        }
    }

    /** Clears the chat (on screen and on the phone) and has her greet afresh. */
    fun startNewChat() {
        chatGeneration++
        store.clear()
        messages.clear()
        nextId = 0
        savedMarkable = emptyList()
        agent = VastuAgent(AgentMode.CHAT)
        ask { agent.greet() }
    }

    private fun add(text: String, sender: ChatSender, image: Bitmap? = null, hasReport: Boolean = false, sources: List<String> = emptyList(), question: String = "") {
        messages.add(AgentChatMessage(nextId++, text, sender, image?.asImageBitmap(), hasReport, sources = sources, question = question))
        save()
    }

    /** Thumbs up/down or "reported" per reply, by message id (this visit only). */
    var feedback by mutableStateOf(emptyMap<Int, String>())
        private set

    fun toggleFeedback(messageId: Int, value: String) {
        feedback = if (feedback[messageId] == value) feedback - messageId else feedback + (messageId to value)
    }

    /**
     * "Report this answer": goes to the team (Firestore answerReports). A
     * reply reported as harmful gets Anayra's safety note straight after it.
     */
    fun reportAnswer(messageId: Int, reason: String, note: String) {
        val message = messages.firstOrNull { it.id == messageId } ?: return
        feedback = feedback + (messageId to "reported")
        val uid = com.google.firebase.auth.FirebaseAuth.getInstance().currentUser?.uid
        if (uid != null) {
            com.google.firebase.firestore.FirebaseFirestore.getInstance().collection("answerReports").add(
                mapOf(
                    "uid" to uid,
                    "reason" to reason,
                    "note" to note.take(900),
                    "question" to message.question.take(1000),
                    "answer" to message.text.take(5000),
                    "language" to if (AgentLanguagePref.isHindi) "hi" else "en",
                    "createdAt" to com.google.firebase.firestore.FieldValue.serverTimestamp()
                )
            ).addOnFailureListener { android.util.Log.w("AgentChat", "Couldn't send the report", it) }
        }
        if (reason == "harm") {
            add(
                tr(
                    "Thanks for flagging that. Please don’t make any structural or electrical changes based on my earlier answer. Check with a qualified engineer before any such change. A verified Vastu expert can also review your home with you.",
                    "इसे बताने के लिए धन्यवाद। मेरे पिछले जवाब के आधार पर कोई भी ढाँचागत या बिजली से जुड़ा बदलाव न करें। ऐसे किसी भी बदलाव से पहले किसी योग्य इंजीनियर से सलाह लें। एक सत्यापित वास्तु विशेषज्ञ भी आपके घर की समीक्षा कर सकते हैं।"
                ),
                ChatSender.AGENT
            )
        }
    }

    /** Replies whose web search is running, and ones where it found nothing. */
    var searchingLinks by mutableStateOf(emptySet<Int>())
        private set
    var noLinksFound by mutableStateOf(emptySet<Int>())
        private set

    /** "Show web sources": searches the web for pages backing up that reply and puts them under it. */
    fun showWebLinks(messageId: Int) {
        val message = messages.firstOrNull { it.id == messageId } ?: return
        if (messageId in searchingLinks || message.question.isBlank()) return
        val generation = chatGeneration
        searchingLinks = searchingLinks + messageId
        noLinksFound = noLinksFound - messageId
        viewModelScope.launch {
            val links = try { agent.findWebLinks(message.question, message.text) } finally { searchingLinks = searchingLinks - messageId }
            if (generation != chatGeneration) return@launch
            val index = messages.indexOfFirst { it.id == messageId }
            if (index < 0) return@launch
            if (links.isEmpty()) { noLinksFound = noLinksFound + messageId; return@launch }
            messages[index] = messages[index].copy(links = links)
            save()
        }
    }

    private fun save() {
        val images = agent.markableImages
        if (images !== savedMarkable) {
            store.saveMarkable(images)
            savedMarkable = images
        }
        store.save(messages, agent.exportHistory(), images.size)
    }

    /** Every new reply, for the screen to read aloud as well as show. */
    private val _spokenReplies = kotlinx.coroutines.flow.MutableSharedFlow<String>(extraBufferCapacity = 4)
    val spokenReplies: kotlinx.coroutines.flow.SharedFlow<String> = _spokenReplies

    /** True while a question is held back because there's no internet. */
    var waitingForInternet by mutableStateOf(false)
        private set

    /**
     * Runs one agent turn at a time, posting her reply (and marked photo) to
     * the chat. Every reply is also handed to [spokenReplies] to be read aloud.
     * [question] is kept with the reply for its "Show web sources" search.
     */
    private fun ask(question: String? = null, request: suspend () -> AgentTurn) {
        val generation = chatGeneration
        pendingTurns++
        viewModelScope.launch {
            try {
                turnLock.withLock {
                    if (generation != chatGeneration) return@withLock
                    // Offline: keep the question and answer it when the internet is back (the greeting has a canned one).
                    // Stops waiting if the chat is started afresh, so its greeting isn't held up.
                    while (question != null && !Connectivity.online.value && generation == chatGeneration) {
                        waitingForInternet = true
                        kotlinx.coroutines.delay(500)
                    }
                    waitingForInternet = false
                    if (generation != chatGeneration) return@withLock
                    val turn = request()
                    if (generation == chatGeneration) {
                        add(turn.chatText, ChatSender.AGENT, turn.markedPhoto, sources = turn.sources, question = question.orEmpty())
                        _spokenReplies.tryEmit(turn.chatText)
                    }
                }
            } finally {
                pendingTurns--
            }
        }
    }

    fun sendTyped() {
        val text = input.trim()
        if (text.isEmpty() || !isLoaded) return
        input = ""
        send(text)
    }

    private fun send(text: String) {
        add(text, ChatSender.USER)
        ask(text) { agent.reply(text) }
    }

    /** True while a recorded voice note is being turned into text. */
    var transcribing by mutableStateOf(false)
        private set

    /**
     * Turns a recorded voice note (16 kHz WAV) into text and sends it.
     */
    fun sendVoice(wav: ByteArray, onFail: (String) -> Unit) {
        if (!isLoaded) return
        transcribing = true
        viewModelScope.launch {
            val text = try { agent.transcribe(wav) } finally { transcribing = false }
            if (text.isNullOrBlank()) onFail(tr("Couldn't catch that — try again.", "सुनाई नहीं दिया — फिर से बोलें।"))
            else send(text.trim())
        }
    }

    /** The full room report saved with a scan message, for its score card. */
    suspend fun loadReport(messageId: Int) = withContext(Dispatchers.IO) { store.loadReport(messageId) }

    fun sendPhoto(photo: Bitmap, question: String, facing: PhotoFacing?) {
        if (!isLoaded) return
        postMedia(photo, question.ifBlank { defaultQuestion() } + (facing?.let { tr(" · camera facing ${it.direction.label}", " · कैमरा ${it.direction.label} की ओर") } ?: ""))
        ask(question.ifBlank { defaultQuestion() }) { agent.reviewPhoto(photo, question, facing) }
    }

    fun sendVideo(video: CapturedVideo, question: String, facing: PhotoFacing?) {
        if (!isLoaded) return
        postMedia(
            video.frames.first(),
            tr("Video (${maxOf(1, video.durationMs / 1000)}s): ", "वीडियो (${maxOf(1, video.durationMs / 1000)} सेकंड): ") + question.ifBlank { defaultQuestion() } +
                (facing?.let { tr(" · started facing ${it.direction.label}", " · शुरुआत ${it.direction.label} की ओर") } ?: "")
        )
        ask(question.ifBlank { defaultQuestion() }) { agent.reviewVideo(video.frames, video.durationMs, question, facing) }
    }

    private fun postMedia(preview: Bitmap, caption: String) {
        val scale = 480f / maxOf(preview.width, preview.height)
        add(caption, ChatSender.USER, Bitmap.createScaledBitmap(preview, (preview.width * scale).toInt(), (preview.height * scale).toInt(), true))
    }

    private fun defaultQuestion() = tr("What does Vastu say about this space?", "इस जगह के बारे में वास्तु क्या कहता है?")
}

@Composable
fun AgentChatScreen(
    onBack: () -> Unit,
    onScanRoom: () -> Unit = {},
    /** Opens the full room report saved with that chat message. */
    onOpenReport: (messageId: Int) -> Unit = {},
    /** "Ask a verified expert" under a reported answer. */
    onAskExpert: () -> Unit = onBack,
    viewModel: AgentChatViewModel = viewModel()
) {
    var reportingId by remember { mutableStateOf<Int?>(null) }
    val context = LocalContext.current
    var photoToReview by remember { mutableStateOf<CapturedPhoto?>(null) }
    var videoToReview by remember { mutableStateOf<CapturedVideo?>(null) }
    val toast: (String) -> Unit = { android.widget.Toast.makeText(context, it, android.widget.Toast.LENGTH_SHORT).show() }

    val takePhoto = rememberPhotoCapture(onError = toast, onCaptured = { photoToReview = it })
    val pickPhoto = rememberPhotoPicker(onError = toast, onPicked = { photoToReview = it })
    val recordVideo = rememberVideoCapture(onError = toast, onCaptured = { videoToReview = it })

    var attachOpen by remember { mutableStateOf(false) }
    val paid = com.vastutalks.app.data.billing.rememberPaidSession(
        kind = com.vastutalks.app.data.billing.PaidKind.AGENT,
        targetId = "anayra",
        label = "Chat with ${AnanyaAgent.NAME}",
        pauseInBackground = true
    )
    var addMoneyOpen by remember { mutableStateOf(false) }
    val recorder = com.vastutalks.app.ui.components.rememberVoiceRecorder(
        onRecorded = { wav -> viewModel.sendVoice(wav, toast) },
        onTooShort = { toast(tr("Hold on — that was too short. Tap record and speak.", "बहुत छोटा था — रिकॉर्ड दबाकर बोलें।")) }
    )
    val micPermission = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.RequestPermission()
    ) { granted -> if (granted) recorder.start() else toast(tr("Allow the microphone to record your question.", "सवाल रिकॉर्ड करने के लिए माइक की अनुमति दें।")) }
    // Replies to a recorded question are read aloud as well as shown.
    val voice = com.vastutalks.app.ui.components.rememberAgentVoice()
    val sessionStart = remember { System.currentTimeMillis() }
    var disconnectedAt by remember { mutableStateOf<Long?>(null) }
    var lowDismissed by remember { mutableStateOf(false) }
    androidx.compose.runtime.LaunchedEffect(paid.outOfBalance) {
        if (paid.outOfBalance) { voice.stop(); disconnectedAt = System.currentTimeMillis() }
    }
    androidx.compose.runtime.LaunchedEffect(voice) {
        viewModel.spokenReplies.collect { voice.speak(spokenForm(it)) }
    }
    // Stop talking once the user asks something new (typed, photo, prompt…).
    androidx.compose.runtime.LaunchedEffect(voice) {
        androidx.compose.runtime.snapshotFlow { viewModel.messages.lastOrNull() }
            .collect { if (it?.sender == ChatSender.USER) voice.stop() }
    }
    // …or leaves the app.
    val lifecycleOwner = androidx.lifecycle.compose.LocalLifecycleOwner.current
    androidx.compose.runtime.DisposableEffect(lifecycleOwner, voice) {
        val observer = androidx.lifecycle.LifecycleEventObserver { _, event ->
            if (event == androidx.lifecycle.Lifecycle.Event.ON_STOP) voice.stop()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    val startRecording = {
        voice.stop()
        if (androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED) recorder.start()
        else micPermission.launch(android.Manifest.permission.RECORD_AUDIO)
    }

    CompositionLocalProvider(LocalAgentTones provides LightAgentTones) {
    Box(modifier = Modifier.fillMaxSize().softWashBackground()) {
        Column(modifier = Modifier.fillMaxSize().navigationBarsPadding().imePadding()) {
            Box(
                Modifier
                    .fillMaxWidth()
                    .shadow(8.dp, RectangleShape, ambientColor = Color(0x1A000000), spotColor = Color(0x1A000000))
                    .background(Color.White.copy(alpha = 0.8f))
                    .statusBarsPadding()
            ) {
                ChatHeader(onBack = onBack)
            }
            FreeMinutesBar(paid)
            val offline by com.vastutalks.app.ui.components.rememberIsOffline()
            com.vastutalks.app.ui.components.OfflineStrip(
                offline,
                tr("You're offline. ${AnanyaAgent.NAME} will reply when you're back online.", "आप ऑफ़लाइन हैं। ऑनलाइन आते ही ${AnanyaAgent.NAME_HI} जवाब देंगी।")
            )
            Box(Modifier.weight(1f)) {
                DesignAgentChat(
                    viewModel = viewModel,
                    isTyping = viewModel.pendingTurns > 0 && !viewModel.waitingForInternet,
                    recorder = recorder,
                    transcribing = viewModel.transcribing,
                    speaking = voice.isSpeaking,
                    onStopSpeaking = voice::stop,
                    onAttach = { attachOpen = true },
                    onRecord = startRecording,
                    onOpenReport = onOpenReport,
                    onReport = { reportingId = it },
                    onAskExpert = onAskExpert,
                    onToast = toast,
                    modifier = Modifier.fillMaxSize()
                )
                // Out of free minutes and balance: the composer is covered until money is added.
                if (paid.outOfBalance) {
                    OutOfBalanceBar(onAddMoney = { addMoneyOpen = true }, modifier = Modifier.align(Alignment.BottomCenter))
                }
            }
        }

        if (paid.lowBalance && !lowDismissed && !paid.outOfBalance) {
            com.vastutalks.app.ui.components.LowBalanceBanner(
                text = tr("Your balance is running low. Add credits to continue this session.", "आपका बैलेंस कम है। सत्र जारी रखने के लिए क्रेडिट जोड़ें।"),
                onAddCredits = { addMoneyOpen = true },
                onDismiss = { lowDismissed = true },
                modifier = Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 112.dp)
            )
        }
        disconnectedAt?.let { at ->
            com.vastutalks.app.ui.components.SessionEndedDialog(
                call = false,
                durationSeconds = ((at - sessionStart) / 1000).toInt(),
                cost = paid.sessionCost,
                onBack = { disconnectedAt = null; onBack() }
            )
        }

        reportingId?.let { id ->
            ReportAnswerSheet(
                onDismiss = { reportingId = null },
                onSubmit = { reason, note ->
                    reportingId = null
                    viewModel.reportAnswer(id, reason, note)
                    toast(tr("Thanks. Our team will review this answer.", "धन्यवाद, हमारी टीम इस जवाब की जाँच करेगी"))
                }
            )
        }

        if (addMoneyOpen) {
            com.vastutalks.app.ui.components.AddMoneySheet(
                onDismiss = { addMoneyOpen = false },
                message = tr(
                    "Your free minutes for today are used up. Add money to keep chatting with ${AnanyaAgent.NAME} at ₹${paid.ratePerMin}/min.",
                    "आज के मुफ़्त मिनट खत्म हो गए। ${AnanyaAgent.NAME_HI} से बात जारी रखने के लिए पैसे जोड़ें (₹${paid.ratePerMin}/मिनट)।"
                )
            )
        }

        if (attachOpen) {
            AttachSheet(
                onDismiss = { attachOpen = false },
                onPhoto = { attachOpen = false; takePhoto() },
                onVideo = { attachOpen = false; recordVideo() },
                onGallery = { attachOpen = false; pickPhoto() },
                onScanRoom = { attachOpen = false; onScanRoom() }
            )
        }

        photoToReview?.let { photo ->
            PhotoReviewSheet(
                photo = photo,
                agentName = AnanyaAgent.NAME,
                onRetake = { photoToReview = null; takePhoto() },
                onDismiss = { photoToReview = null },
                onSend = { question, facing ->
                    photoToReview = null
                    viewModel.sendPhoto(photo.bitmap, question, facing)
                }
            )
        }

        videoToReview?.let { video ->
            VideoReviewSheet(
                video = video,
                agentName = AnanyaAgent.NAME,
                onRetake = { video.file.delete(); videoToReview = null; recordVideo() },
                onDismiss = { video.file.delete(); videoToReview = null },
                onSend = { question, facing ->
                    videoToReview = null
                    viewModel.sendVideo(video, question, facing)
                    video.file.delete() // only the frames are needed from here on
                }
            )
        }
    }
    }
}

/** Anayra's square avatar from the design: violet gradient tile with the compass mark. */
@Composable
internal fun AnayraAvatar(size: androidx.compose.ui.unit.Dp, radius: androidx.compose.ui.unit.Dp = 14.dp) {
    Box(
        Modifier
            .size(size)
            .shadow(6.dp, RoundedCornerShape(radius))
            .clip(RoundedCornerShape(radius))
            .background(Brush.linearGradient(listOf(Color(0xFFC084FC), Color(0xFF4F46E5)))),
        contentAlignment = Alignment.Center
    ) {
        com.vastutalks.app.ui.components.CompassMark(size * 0.62f)
    }
}

/** Back, Anayra · Online, then the EN | हिं toggle. (Voice is a recorded note in the composer, not a live call.) */
@Composable
internal fun ChatHeader(onBack: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 17.5.dp, vertical = 10.5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(34.dp).clip(CircleShape).clickable(onClick = onBack), contentAlignment = Alignment.Center) {
            Icon(Icons.Filled.ChevronLeft, contentDescription = tr("Back", "वापस"), tint = TextPrimary, modifier = Modifier.size(24.dp))
        }
        Box(Modifier.padding(start = 6.dp)) {
            AnayraAvatar(38.5.dp)
            Box(
                Modifier
                    .align(Alignment.BottomEnd)
                    .size(14.dp)
                    .clip(CircleShape)
                    .background(Color.White)
                    .padding(2.5.dp)
                    .clip(CircleShape)
                    .background(Color(0xFF10B981))
            )
        }
        Column(Modifier.weight(1f).padding(start = 10.5.dp)) {
            Text(tr(AnanyaAgent.NAME, AnanyaAgent.NAME_HI), fontSize = 12.25.sp, fontWeight = FontWeight.Bold, color = TextPrimary, maxLines = 1)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(5.25.dp).clip(CircleShape).background(Color(0xFF51CF66)))
                Text(tr(" Online", " ऑनलाइन"), fontSize = 10.5.sp, color = TextSecondary, fontWeight = FontWeight.Medium)
            }
        }
        com.vastutalks.app.ui.components.DesignLangToggle(Modifier.padding(start = 8.dp))
    }
}

/**
 * The design's dark bar under the header: time in this chat, the free
 * minutes left today counting down (then the per-minute rate and what this
 * chat has cost), the wallet balance and a progress bar. Charges happen on
 * the server, see [com.vastutalks.app.data.billing.rememberPaidSession].
 */
@Composable
internal fun FreeMinutesBar(session: com.vastutalks.app.data.billing.PaidSessionState) {
    val started = remember { System.currentTimeMillis() }
    val elapsed by androidx.compose.runtime.produceState(0) {
        while (true) { value = ((System.currentTimeMillis() - started) / 1000).toInt(); kotlinx.coroutines.delay(1000) }
    }
    val left = session.freeLeftSeconds
    val free = session.isFree
    val rate = session.ratePerMin
    val freeTotal = com.vastutalks.app.data.billing.Wallet.freeSecondsPerDay.coerceAtLeast(1)
    val freeMins = freeTotal / 60
    fun mmss(s: Int) = "%02d:%02d".format(s / 60, s % 60)
    Column(
        Modifier
            .fillMaxWidth()
            .background(Brush.horizontalGradient(listOf(Color(0xFF1A202C), Color(0xFF312E81))))
            .padding(start = 17.5.dp, end = 17.5.dp, top = 10.dp, bottom = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            BarChip(Color.White.copy(alpha = 0.12f)) {
                Icon(Icons.Outlined.Schedule, null, tint = Color.White, modifier = Modifier.size(14.dp))
                Text(" " + mmss(elapsed), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            }
            Box(Modifier.width(8.dp))
            BarChip(if (free) Color(0x2E22C55E) else Color(0x2EFFD93D)) {
                Text(
                    if (free) tr("Free · ${mmss(left)} left", "मुफ़्त · ${mmss(left)} बाकी")
                    else tr("₹$rate/min · ₹${session.sessionCost}", "₹$rate/मिनट · ₹${session.sessionCost}"),
                    color = if (free) Color(0xFF86EFAC) else Color(0xFFFFD93D),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
            }
            Box(Modifier.weight(1f))
            BarChip(Color.White.copy(alpha = 0.2f)) {
                Icon(Icons.Outlined.AccountBalanceWallet, null, tint = Color.White, modifier = Modifier.size(14.dp))
                Text(" " + com.vastutalks.app.data.model.SampleShop.balanceText, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            }
        }
        Box(Modifier.fillMaxWidth().height(4.dp).clip(RoundedCornerShape(2.dp)).background(Color.White.copy(alpha = 0.14f))) {
            Box(
                Modifier
                    .fillMaxWidth(if (free) (left / freeTotal.toFloat()).coerceIn(0f, 1f) else 1f)
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(if (free) Color(0xFF22C55E) else Color(0xFFFFD93D))
            )
        }
        Text(
            if (free) tr("First $freeMins min free each day, then ₹$rate/min from your balance", "हर दिन पहले $freeMins मिनट मुफ़्त, फिर ₹$rate/मिनट आपके बैलेंस से कटेगा")
            else tr("Now charging ₹$rate/min from your balance", "₹$rate/मिनट शुल्क लागू — बैलेंस से कट रहा है"),
            color = Color.White.copy(alpha = 0.7f),
            fontSize = 10.5.sp
        )
    }
}

@Composable
private fun BarChip(background: Color, content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) {
    Row(
        Modifier.clip(RoundedCornerShape(999.dp)).background(background).padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content
    )
}

/** Messages, quick prompts, the listening banner and the composer — styled like the design's chat. */
@Composable
private fun DesignAgentChat(
    viewModel: AgentChatViewModel,
    isTyping: Boolean,
    recorder: com.vastutalks.app.ui.components.VoiceRecorder,
    transcribing: Boolean,
    speaking: Boolean,
    onStopSpeaking: () -> Unit,
    onAttach: () -> Unit,
    onRecord: () -> Unit,
    onOpenReport: (Int) -> Unit,
    onReport: (Int) -> Unit,
    onAskExpert: () -> Unit,
    onToast: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val messages = viewModel.messages
    val listState = androidx.compose.foundation.lazy.rememberLazyListState()
    androidx.compose.runtime.LaunchedEffect(messages.size, isTyping) {
        val last = messages.size - 1 + if (isTyping) 1 else 0
        if (last >= 0) listState.animateScrollToItem(last)
    }
    Column(modifier.fillMaxWidth()) {
        androidx.compose.foundation.lazy.LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(17.5.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            items(messages.size, key = { messages[it].id }) { i ->
                val m = messages[i]
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (m.hasReport) ScoreCard(viewModel, m.id, onRemedies = {
                        viewModel.input = tr("Remedies for the problems in this room", "इस कमरे की समस्याओं के उपाय बताएं"); viewModel.sendTyped()
                    }, onOpenReport = { onOpenReport(m.id) })
                    DesignBubble(m)
                    if (m.sender == ChatSender.AGENT && (m.sources.isNotEmpty() || m.links.isNotEmpty())) {
                        SourcesBlock(
                            m,
                            searching = m.id in viewModel.searchingLinks,
                            noneFound = m.id in viewModel.noLinksFound,
                            onShowWebLinks = { viewModel.showWebLinks(m.id) }
                        )
                    }
                    // Feedback on her real answers (not the greeting or the safety note, which have no question).
                    if (m.sender == ChatSender.AGENT && (m.question.isNotBlank() || m.hasReport)) {
                        AnswerFeedbackRow(
                            state = viewModel.feedback[m.id],
                            onUp = { viewModel.toggleFeedback(m.id, "up") },
                            onDown = {
                                if (viewModel.feedback[m.id] != "down") onToast(tr("Thanks for the feedback", "धन्यवाद, आपकी प्रतिक्रिया मिल गई"))
                                viewModel.toggleFeedback(m.id, "down")
                            },
                            onReport = { onReport(m.id) },
                            onAskExpert = onAskExpert
                        )
                    }
                }
            }
            if (isTyping) item { TypingRow() }
        }

        Column(
            Modifier
                .fillMaxWidth()
                .shadow(10.dp, RectangleShape, ambientColor = Color(0x0D000000), spotColor = Color(0x0D000000))
                .background(Color.White.copy(alpha = 0.8f))
                .padding(vertical = 17.5.dp)
        ) {
            if (!isTyping) {
                androidx.compose.foundation.lazy.LazyRow(
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 17.5.dp),
                    horizontalArrangement = Arrangement.spacedBy(7.dp),
                    modifier = Modifier.padding(bottom = 12.dp)
                ) {
                    val prompts = listOf(
                        tr("Best direction for main door?", "मुख्य दरवाज़े की दिशा?"),
                        tr("Bedroom Vastu tips", "बेडरूम वास्तु टिप्स"),
                        tr("Kitchen placement", "रसोई की जगह"),
                        tr("Home office desk", "होम ऑफिस डेस्क")
                    )
                    items(prompts.size) { i ->
                        Text(
                            prompts[i],
                            color = VastuPrimary,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(Color(0xFFFAF5FF))
                                .border(1.dp, Color(0xFFE9D5FF), RoundedCornerShape(999.dp))
                                .clickable { viewModel.input = prompts[i]; viewModel.sendTyped() }
                                .padding(horizontal = 12.dp, vertical = 7.dp)
                        )
                    }
                }
            }
            if (transcribing) {
                Row(
                    Modifier
                        .padding(start = 17.5.dp, end = 17.5.dp, bottom = 10.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(Color(0xFFFAF5FF))
                        .border(1.dp, Color(0xFFE9D5FF), RoundedCornerShape(14.dp))
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    androidx.compose.material3.CircularProgressIndicator(Modifier.size(14.dp), color = VastuPrimary, strokeWidth = 2.dp)
                    Text(
                        tr("Turning your recording into text…", "आपकी रिकॉर्डिंग को टेक्स्ट में बदल रही हूँ…"),
                        fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary,
                        modifier = Modifier.padding(start = 10.dp)
                    )
                }
            }
            if (recorder.isRecording) RecordingBanner(recorder)
            else if (speaking) SpeakingBanner(onStop = onStopSpeaking)
            Row(Modifier.padding(horizontal = 17.5.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(Color(0xFFF7FAFC))
                        .padding(horizontal = 14.dp, vertical = 10.5.dp)
                ) {
                    if (viewModel.input.isEmpty()) Text(tr("Type or speak your question…", "सवाल लिखें या बोलें…"), color = TextHint, fontSize = 12.25.sp)
                    androidx.compose.foundation.text.BasicTextField(
                        value = viewModel.input,
                        onValueChange = { viewModel.input = it },
                        textStyle = androidx.compose.ui.text.TextStyle(color = TextPrimary, fontSize = 12.25.sp, fontFamily = com.vastutalks.app.ui.theme.Poppins),
                        cursorBrush = androidx.compose.ui.graphics.SolidColor(VastuPrimary),
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Send),
                        keyboardActions = androidx.compose.foundation.text.KeyboardActions(onSend = { viewModel.sendTyped() }),
                        maxLines = 4,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                ComposerButton(Icons.Outlined.PhotoCamera, tr("Camera or upload", "कैमरा या अपलोड"), Color(0xFFF1EFF8), VastuPrimary, onClick = onAttach)
                // Record: tap to start, tap again to stop and send what was said as text.
                val recording = recorder.isRecording
                ComposerButton(
                    if (recording) Icons.Filled.Stop else Icons.Outlined.Mic,
                    if (recording) tr("Stop and send recording", "रिकॉर्डिंग रोकें और भेजें") else tr("Record", "रिकॉर्ड करें"),
                    if (recording) Color(0xFFEF4444) else Color(0xFFF1EFF8),
                    if (recording) Color.White else VastuPrimary,
                    enabled = !transcribing,
                    onClick = { if (recording) recorder.stop() else onRecord() }
                )
                val canSend = viewModel.input.isNotBlank() && !recording
                Box(
                    Modifier
                        .padding(start = 7.dp)
                        .size(39.dp)
                        .shadow(8.dp, RoundedCornerShape(14.dp), spotColor = Color(0x4DA855F7))
                        .clip(RoundedCornerShape(14.dp))
                        .background(Brush.horizontalGradient(listOf(VastuPrimary, Color(0xFF4F46E5))))
                        .alpha(if (canSend) 1f else 0.5f)
                        .clickable(enabled = canSend) { viewModel.sendTyped() },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(Icons.AutoMirrored.Filled.Send, tr("Send", "भेजें"), tint = Color.White, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}

/**
 * The design's red listening strip, shown while a voice note records:
 * live wave bars, the time, discard, and "Tap mic to send".
 */
@Composable
private fun RecordingBanner(recorder: com.vastutalks.app.ui.components.VoiceRecorder) {
    Row(
        Modifier
            .padding(start = 17.5.dp, end = 17.5.dp, bottom = 10.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFFFEF2F2))
            .border(1.dp, Color(0xFFFEE2E2), RoundedCornerShape(14.dp))
            .padding(start = 14.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        WaveBars(level = recorder.level)
        Column(Modifier.weight(1f).padding(start = 12.dp)) {
            Text(
                tr("Recording… ", "रिकॉर्ड हो रहा है… ") + "%d:%02d".format(recorder.seconds / 60, recorder.seconds % 60),
                fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFFB91C1C)
            )
            Text(tr("Tap mic to send", "भेजने के लिए माइक दबाएँ"), fontSize = 10.5.sp, color = Color(0xFFEF4444))
        }
        Box(
            Modifier
                .size(32.dp)
                .clip(CircleShape)
                .clickable(onClickLabel = tr("Discard recording", "रिकॉर्डिंग हटाएं"), onClick = recorder::cancel),
            contentAlignment = Alignment.Center
        ) {
            Icon(Icons.Filled.Close, tr("Discard recording", "रिकॉर्डिंग हटाएं"), tint = Color(0xFFB91C1C), modifier = Modifier.size(18.dp))
        }
    }
}

/** Shown while Anayra reads a reply aloud, with a Stop button. */
@Composable
private fun SpeakingBanner(onStop: () -> Unit) {
    Row(
        Modifier
            .padding(start = 17.5.dp, end = 17.5.dp, bottom = 10.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFFFAF5FF))
            .border(1.dp, Color(0xFFE9D5FF), RoundedCornerShape(14.dp))
            .padding(start = 14.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(Icons.AutoMirrored.Filled.VolumeUp, null, tint = VastuPrimary, modifier = Modifier.size(18.dp))
        Text(
            tr("${AnanyaAgent.NAME} is speaking…", "${AnanyaAgent.NAME} बोल रही हैं…"),
            fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary,
            modifier = Modifier.weight(1f).padding(start = 10.dp)
        )
        Text(
            tr("Stop", "रोकें"),
            fontSize = 12.sp, fontWeight = FontWeight.Bold, color = VastuPrimary,
            modifier = Modifier
                .clip(RoundedCornerShape(10.dp))
                .clickable(onClickLabel = tr("Stop speaking", "बोलना रोकें"), onClick = onStop)
                .padding(horizontal = 12.dp, vertical = 8.dp)
        )
    }
}

/** A chat reply as it should be read out: no markdown, bullets or emoji. */
private fun spokenForm(text: String): String = text
    .replace(Regex("[*#_`]"), "")
    .lines()
    .joinToString("\n") { it.trim().removePrefix("- ").removePrefix("• ").trim() }
    .replace(Regex("[\\p{So}\\p{Cs}]"), "")
    .trim()

@Composable
private fun ComposerButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, bg: Color, tint: Color, enabled: Boolean = true, onClick: () -> Unit) {
    Box(
        Modifier
            .padding(start = 7.dp)
            .size(39.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(bg)
            .alpha(if (enabled) 1f else 0.5f)
            .clickable(enabled = enabled, onClickLabel = label, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, contentDescription = label, tint = tint, modifier = Modifier.size(18.dp))
    }
}

/** Red bars that bounce with the mic level while recording. */
@Composable
private fun WaveBars(level: Float) {
    val t = androidx.compose.animation.core.rememberInfiniteTransition(label = "wave")
    val phase by t.animateFloat(
        0f, 6.2832f,
        androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(900, easing = androidx.compose.animation.core.LinearEasing)),
        label = "phase"
    )
    val loud = (level * 4f).coerceIn(0f, 1f)
    Row(Modifier.height(20.dp), horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
        repeat(14) { i ->
            val k: Float = 0.2f + 0.8f * loud * ((kotlin.math.sin(phase + i * 0.6f) + 1f) / 2f)
            Box(Modifier.width(3.dp).height(20.dp * k).clip(RoundedCornerShape(2.dp)).background(Color(0xFFEF4444)))
        }
    }
}

@Composable
internal fun DesignBubble(m: AgentChatMessage) {
    val mine = m.sender == ChatSender.USER
    val shape = if (mine) RoundedCornerShape(21.dp, 21.dp, 6.dp, 21.dp) else RoundedCornerShape(21.dp, 21.dp, 21.dp, 6.dp)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start) {
        Box(
            Modifier
                .fillMaxWidth(0.75f)
                .wrapContentWidth(if (mine) Alignment.End else Alignment.Start)
                .shadow(8.dp, shape, ambientColor = Color(0x1AA855F7), spotColor = if (mine) Color(0x33A855F7) else Color(0x1AA855F7))
                .clip(shape)
                .then(if (mine) Modifier.background(Brush.linearGradient(listOf(VastuPrimary, Color(0xFF4F46E5)))) else Modifier.background(Color.White))
                .padding(horizontal = 14.dp, vertical = 10.5.dp)
        ) {
            Column {
                com.vastutalks.app.ui.components.MessageBody(m, textSize = 12.25.sp)
                if (m.time > 0) Text(
                    java.text.SimpleDateFormat("HH:mm", java.util.Locale.getDefault()).format(java.util.Date(m.time)),
                    fontSize = 10.5.sp,
                    color = if (mine) Color.White.copy(alpha = 0.7f) else TextSecondary,
                    modifier = Modifier.padding(top = 5.25.dp)
                )
            }
        }
    }
}

@Composable
private fun TypingRow() {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Row(
            Modifier
                .shadow(8.dp, RoundedCornerShape(21.dp, 21.dp, 21.dp, 6.dp), ambientColor = Color(0x1AA855F7), spotColor = Color(0x1AA855F7))
                .clip(RoundedCornerShape(21.dp, 21.dp, 21.dp, 6.dp))
                .background(Color.White)
                .padding(horizontal = 14.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            listOf(Color(0xFFC084FC), Color(0xFFA78BFA), Color(0xFF6366F1)).forEach { Box(Modifier.size(6.dp).clip(CircleShape).background(it)) }
        }
        Text(tr("${AnanyaAgent.NAME} is analysing…", "${AnanyaAgent.NAME_HI} विश्लेषण कर रही है…"), fontSize = 10.5.sp, color = TextSecondary, modifier = Modifier.padding(start = 8.dp))
    }
}

/** The design's "Your Vastu Score" card for a room scan: ring, grade, zone list, Get remedies. */
@Composable
private fun ScoreCard(viewModel: AgentChatViewModel, messageId: Int, onRemedies: () -> Unit, onOpenReport: () -> Unit) {
    val scan by androidx.compose.runtime.produceState<com.vastutalks.app.data.ai.RoomScanHandoff.Scan?>(null, messageId) { value = viewModel.loadReport(messageId) }
    val analysis = scan?.analysis ?: return
    val score = analysis.score.coerceIn(0, 100)
    val grade = when {
        score >= 85 -> tr("Excellent", "उत्कृष्ट")
        score >= 70 -> tr("Good", "अच्छा")
        score >= 50 -> tr("Fair", "ठीक")
        else -> tr("Needs work", "सुधार ज़रूरी")
    }
    val gradeColor = if (score >= 70) Color(0xFF16A34A) else if (score >= 50) Color(0xFFCA8A04) else Color(0xFFE53E3E)
    val zones = analysis.findings.take(4)
    val balanced = analysis.findings.count { it.severity == com.vastutalks.app.data.ai.Severity.GOOD }
    Column(
        Modifier
            .fillMaxWidth()
            .shadow(10.dp, RoundedCornerShape(20.dp), spotColor = Color(0x736C5CE7), ambientColor = Color(0x1A6C5CE7))
            .clip(RoundedCornerShape(20.dp))
            .background(Color.White)
            .border(1.dp, Color(0xFFEFEDF8), RoundedCornerShape(20.dp))
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(76.dp), contentAlignment = Alignment.Center) {
                androidx.compose.foundation.Canvas(Modifier.size(76.dp)) {
                    val stroke = 7.dp.toPx()
                    drawArc(Color(0xFFEEEDF4), 0f, 360f, false, topLeft = androidx.compose.ui.geometry.Offset(stroke / 2, stroke / 2), size = androidx.compose.ui.geometry.Size(size.width - stroke, size.height - stroke), style = androidx.compose.ui.graphics.drawscope.Stroke(stroke))
                    drawArc(VastuPrimary, -90f, 360f * score / 100f, false, topLeft = androidx.compose.ui.geometry.Offset(stroke / 2, stroke / 2), size = androidx.compose.ui.geometry.Size(size.width - stroke, size.height - stroke), style = androidx.compose.ui.graphics.drawscope.Stroke(stroke))
                }
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("$score", fontSize = 21.sp, fontWeight = FontWeight.Bold, color = TextPrimary, lineHeight = 21.sp)
                    Text("/100", fontSize = 9.5.sp, color = TextHint)
                }
            }
            Column(Modifier.weight(1f).padding(start = 14.dp)) {
                Text(tr("Your Vastu Score", "आपका वास्तु स्कोर"), fontSize = 11.sp, color = TextSecondary, fontWeight = FontWeight.Medium)
                Text(grade, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = gradeColor, modifier = Modifier.padding(top = 2.dp))
                Text(
                    tr("$balanced of ${analysis.findings.size} key points balanced", "${analysis.findings.size} में से $balanced मुख्य बिंदु संतुलित"),
                    fontSize = 11.sp, color = TextSecondary, modifier = Modifier.padding(top = 2.dp)
                )
            }
        }
        Column {
            zones.forEach { f ->
                val ok = f.severity == com.vastutalks.app.data.ai.Severity.GOOD
                val c = if (ok) Color(0xFF16A34A) else Color(0xFFE53E3E)
                Box(Modifier.fillMaxWidth().height(1.dp).background(Color(0xFFF3F2F8)))
                Row(Modifier.fillMaxWidth().padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(8.dp).clip(CircleShape).background(c))
                    Column(Modifier.weight(1f).padding(horizontal = 10.dp)) {
                        Text(f.objectName.ifBlank { f.title }, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, maxLines = 1)
                        f.zone?.let { Text(it.label, fontSize = 10.5.sp, color = TextHint, modifier = Modifier.padding(top = 1.dp)) }
                    }
                    Text(if (ok) tr("Balanced", "संतुलित") else tr("Needs remedy", "उपाय ज़रूरी"), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = c)
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(
                Modifier.weight(1f).height(40.dp).clip(RoundedCornerShape(12.dp)).background(VastuPrimary).clickable(onClick = onRemedies),
                contentAlignment = Alignment.Center
            ) { Text(tr("Get remedies", "उपाय देखें"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.SemiBold) }
            Box(
                Modifier.weight(1f).height(40.dp).clip(RoundedCornerShape(12.dp)).background(Color(0xFFF3F0FF)).clickable(onClick = onOpenReport),
                contentAlignment = Alignment.Center
            ) { Text(tr("Full report", "पूरी रिपोर्ट"), color = VastuPrimary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold) }
        }
    }
}

/** "Add photo or video": camera, video, gallery, plus the wall-by-wall room scan; the compass note at the bottom. */
@Composable
private fun AttachSheet(onDismiss: () -> Unit, onPhoto: () -> Unit, onVideo: () -> Unit, onGallery: () -> Unit, onScanRoom: () -> Unit) {
    com.vastutalks.app.ui.components.DesignSheet(
        onDismiss = onDismiss,
        radius = 24.dp,
        scrim = Color(0x730F0B2E),
        contentPadding = 20.dp,
        showHandle = true
    ) {
        Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(tr("Add photo or video", "फ़ोटो या वीडियो जोड़ें"), fontSize = 16.sp, fontWeight = FontWeight.Bold, color = TextPrimary, modifier = Modifier.weight(1f))
            Box(
                Modifier.size(34.dp).clip(CircleShape).background(Color(0xFFF1F1F6)).clickable(onClickLabel = tr("Close", "बंद करें"), onClick = onDismiss),
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Filled.Close, tr("Close", "बंद करें"), tint = Color(0xFF4A5568), modifier = Modifier.size(18.dp))
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AttachOption(Icons.Outlined.PhotoCamera, Color(0xFFF3F0FF), VastuPrimary, tr("Take photo", "फ़ोटो लें"), tr("Open camera and capture a room", "कैमरा खोलें और कमरे की फ़ोटो लें"), onPhoto)
            AttachOption(Icons.Outlined.Videocam, Color(0xFFFEF2F2), Color(0xFFEF4444), tr("Record video", "वीडियो रिकॉर्ड करें"), tr("Walk slowly around the room", "कमरे में धीरे-धीरे घूमें"), onVideo)
            AttachOption(Icons.Outlined.PhotoLibrary, Color(0xFFF0FDF4), Color(0xFF16A34A), tr("Upload from gallery", "गैलरी से अपलोड"), tr("Choose a photo or video", "फ़ोटो या वीडियो चुनें"), onGallery)
            AttachOption(Icons.Outlined.Explore, Color(0xFFFFFBEB), Color(0xFFCA8A04), tr("Scan home", "घर स्कैन करें"), tr("Walk through with a video, then the full report", "वीडियो में घर दिखाएँ, फिर पूरी रिपोर्ट"), onScanRoom)
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color(0xFFF7F7FB)).padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Outlined.Explore, null, tint = VastuPrimary, modifier = Modifier.size(16.dp))
                Text(
                    tr("Direction is detected automatically using your phone’s compass", "आपके फ़ोन के कम्पास से दिशा अपने आप पहचानी जाएगी"),
                    fontSize = 11.sp, color = Color(0xFF4A5568), lineHeight = 15.sp, modifier = Modifier.padding(start = 8.dp)
                )
            }
        }
    }
}

@Composable
private fun AttachOption(icon: androidx.compose.ui.graphics.vector.ImageVector, iconBg: Color, tint: Color, title: String, sub: String, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .border(1.dp, Color(0xFFEFEDF8), RoundedCornerShape(16.dp))
            .clickable(onClick = onClick)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(44.dp).clip(RoundedCornerShape(14.dp)).background(iconBg), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = tint, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
            Text(title, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
            Text(sub, fontSize = 11.sp, color = TextSecondary, modifier = Modifier.padding(top = 2.dp))
        }
        Icon(Icons.Filled.ChevronRight, null, tint = TextHint, modifier = Modifier.size(18.dp))
    }
}

/** Covers the composer once the free minutes and the wallet have run out. */
@Composable
private fun OutOfBalanceBar(onAddMoney: () -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier
            .fillMaxWidth()
            .background(Color.White)
            .padding(horizontal = 17.5.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            tr("Free minutes used up. Add money to keep chatting.", "मुफ़्त मिनट खत्म। बात जारी रखने के लिए पैसे जोड़ें।"),
            fontSize = 12.5.sp,
            color = Color(0xFF1A202C),
            modifier = Modifier.weight(1f).padding(end = 12.dp)
        )
        Box(
            Modifier
                .clip(RoundedCornerShape(12.dp))
                .background(Brush.horizontalGradient(listOf(Color(0xFF7C3AED), Color(0xFF4F46E5))))
                .clickable(onClick = onAddMoney)
                .padding(horizontal = 16.dp, vertical = 10.dp)
        ) {
            Text(tr("Add money", "पैसे जोड़ें"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

/**
 * "Sources" under one of her replies: the classical texts she named, then
 * "Show web sources", which searches the web on tap and lists the pages
 * found (tap to open). Indented to line up with her bubble.
 */
@Composable
private fun SourcesBlock(m: AgentChatMessage, searching: Boolean, noneFound: Boolean, onShowWebLinks: () -> Unit) {
    val uriHandler = androidx.compose.ui.platform.LocalUriHandler.current
    Column(
        Modifier
            .padding(start = 44.dp, end = 24.dp)
            .offset(y = (-6).dp)
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0xFFFAF5FF))
            .border(1.dp, Color(0xFFE9D5FF), RoundedCornerShape(12.dp))
            .padding(horizontal = 12.dp, vertical = 9.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        Text(tr("Sources", "स्रोत"), fontSize = 10.5.sp, fontWeight = FontWeight.Bold, color = VastuPrimary)
        if (m.sources.isNotEmpty()) {
            Text(m.sources.joinToString(" · "), fontSize = 11.5.sp, color = Color(0xFF4A5568))
        }
        m.links.forEachIndexed { i, link ->
            val host = runCatching { java.net.URI(link.url).host.removePrefix("www.") }.getOrNull().orEmpty()
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(6.dp))
                    .clickable { runCatching { uriHandler.openUri(link.url) } }
                    .padding(vertical = 2.dp),
                verticalAlignment = Alignment.Top
            ) {
                Text("${i + 1}. ", fontSize = 11.5.sp, color = VastuPrimary, fontWeight = FontWeight.SemiBold)
                Column(Modifier.weight(1f)) {
                    Text(
                        link.title,
                        fontSize = 11.5.sp,
                        color = VastuPrimary,
                        fontWeight = FontWeight.Medium,
                        textDecoration = androidx.compose.ui.text.style.TextDecoration.Underline,
                        maxLines = 2,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
                    )
                    if (host.isNotBlank()) Text(host, fontSize = 10.sp, color = Color(0xFF718096))
                }
            }
        }
        if (m.links.isEmpty() && m.question.isNotBlank()) {
            when {
                searching -> Row(verticalAlignment = Alignment.CenterVertically) {
                    androidx.compose.material3.CircularProgressIndicator(color = VastuPrimary, strokeWidth = 1.5.dp, modifier = Modifier.size(12.dp))
                    Text("  " + tr("Searching the web…", "वेब पर खोज रही हूँ…"), fontSize = 11.sp, color = Color(0xFF718096))
                }
                noneFound -> Text(
                    tr("No web pages found. Tap to try again.", "कोई वेब पेज नहीं मिला। फिर से कोशिश करने के लिए टैप करें।"),
                    fontSize = 11.sp, color = Color(0xFF718096),
                    modifier = Modifier.clickable(onClick = onShowWebLinks)
                )
                else -> Text(
                    tr("Show web sources", "वेब स्रोत देखें"),
                    fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary,
                    textDecoration = androidx.compose.ui.text.style.TextDecoration.Underline,
                    modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(onClick = onShowWebLinks).padding(vertical = 2.dp)
                )
            }
        }
    }
}

/** The design's 👍 / 👎 / Report row under each of Anayra's answers; once reported, a note and "Ask a verified expert". */
@Composable
private fun AnswerFeedbackRow(state: String?, onUp: () -> Unit, onDown: () -> Unit, onReport: () -> Unit, onAskExpert: () -> Unit) {
    if (state == "reported") {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 0.dp)) {
            Row(
                Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color(0xFFFFFBEB))
                    .border(1.dp, Color(0xFFFDE68A), RoundedCornerShape(10.dp))
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(androidx.compose.material.icons.Icons.Outlined.Flag, null, tint = Color(0xFF92400E), modifier = Modifier.size(14.dp))
                Text(
                    "  " + tr("Reported · our team will review this answer", "रिपोर्ट किया गया · हमारी टीम इस जवाब की जाँच करेगी"),
                    fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF92400E)
                )
            }
        }
        Text(
            tr("Ask a verified expert", "सत्यापित विशेषज्ञ से पूछें") + " →",
            fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF5B4BD6),
            modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable(onClick = onAskExpert).padding(horizontal = 4.dp, vertical = 8.dp)
        )
        return
    }
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(start = 0.dp)) {
        @Composable
        fun Thumb(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, on: Boolean, onBg: Color, onTint: Color, onClick: () -> Unit) {
            Box(
                Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(if (on) onBg else Color.Transparent).clickable(onClick = onClick),
                contentAlignment = Alignment.Center
            ) { Icon(icon, label, tint = if (on) onTint else Color(0xFF5B6475), modifier = Modifier.size(18.dp)) }
        }
        Thumb(
            if (state == "up") androidx.compose.material.icons.Icons.Filled.ThumbUp else androidx.compose.material.icons.Icons.Outlined.ThumbUp,
            tr("Helpful", "मददगार"), state == "up", Color(0xFFF3F0FF), VastuPrimary, onUp
        )
        Thumb(
            if (state == "down") androidx.compose.material.icons.Icons.Filled.ThumbDown else androidx.compose.material.icons.Icons.Outlined.ThumbDown,
            tr("Not helpful", "मददगार नहीं"), state == "down", Color(0xFFFEF2F2), Color(0xFFC53030), onDown
        )
        Row(
            Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClick = onReport).padding(horizontal = 10.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(androidx.compose.material.icons.Icons.Outlined.Flag, null, tint = Color(0xFF5B6475), modifier = Modifier.size(16.dp))
            Text("  " + tr("Report", "रिपोर्ट करें"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF5B6475))
        }
    }
}

/** "What’s wrong with this answer?": a reason (required) and an optional note. */
@Composable
private fun ReportAnswerSheet(onDismiss: () -> Unit, onSubmit: (reason: String, note: String) -> Unit) {
    val reasons = listOf(
        Triple("wrong", tr("Wrong or misleading Vastu advice", "गलत या भ्रामक वास्तु सलाह"), ""),
        Triple("harm", tr("Harmful or unsafe suggestion", "हानिकारक या असुरक्षित सुझाव"), tr("e.g. structural changes, health or money claims", "जैसे ढाँचे में बदलाव, स्वास्थ्य या पैसे से जुड़े दावे")),
        Triple("offensive", tr("Offensive or inappropriate", "आपत्तिजनक या अनुचित"), ""),
        Triple("fear", tr("Fear-based or pressuring", "डराने वाला या दबाव डालने वाला"), ""),
        Triple("irrelevant", tr("Not relevant to my question", "मेरे सवाल से संबंधित नहीं"), ""),
        Triple("other", tr("Something else", "कुछ और"), "")
    )
    var reason by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf("") }
    var hint by remember { mutableStateOf(false) }
    com.vastutalks.app.ui.components.DesignSheet(onDismiss = onDismiss) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.padding(bottom = 16.dp).verticalScroll(androidx.compose.foundation.rememberScrollState())
        ) {
            Text(tr("What’s wrong with this answer?", "इस जवाब में क्या गलत है?"), fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Color(0xFF1A202C))
            Text(
                tr("Your report goes to the Vastu Talks team and helps make Anayra safer.", "आपकी रिपोर्ट वास्तु टॉक्स टीम को जाएगी और अनायरा को सुरक्षित बनाने में मदद करेगी।"),
                fontSize = 12.5.sp, color = Color(0xFF5B6475), lineHeight = 19.sp
            )
            reasons.forEach { (key, label, sub) ->
                val on = reason == key
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(if (on) Color(0xFFF7F5FF) else Color.White)
                        .border(1.5.dp, if (on) VastuPrimary else Color(0xFFE2E8F0), RoundedCornerShape(14.dp))
                        .clickable { reason = key; hint = false }
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        Modifier.size(20.dp).clip(CircleShape).border(2.dp, if (on) VastuPrimary else Color(0xFF64748B), CircleShape),
                        contentAlignment = Alignment.Center
                    ) { if (on) Box(Modifier.size(10.dp).clip(CircleShape).background(VastuPrimary)) }
                    Column(Modifier.padding(start = 12.dp)) {
                        Text(label, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF1A202C))
                        if (sub.isNotEmpty()) Text(sub, fontSize = 12.sp, color = Color(0xFF5B6475))
                    }
                }
            }
            Text(tr("Tell us more (optional)", "और बताएँ (वैकल्पिक)"), fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF1A202C), modifier = Modifier.padding(top = 4.dp))
            androidx.compose.foundation.text.BasicTextField(
                value = note,
                onValueChange = { note = it.take(900) },
                textStyle = androidx.compose.ui.text.TextStyle(fontSize = 13.sp, color = Color(0xFF1A202C)),
                modifier = Modifier
                    .fillMaxWidth()
                    .height(84.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(Color(0xFFFAFAFC))
                    .border(1.dp, Color(0xFFCBD5E1), RoundedCornerShape(14.dp))
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                decorationBox = { inner ->
                    if (note.isEmpty()) Text(tr("What should Anayra have said?", "अनायरा को क्या कहना चाहिए था?"), fontSize = 13.sp, color = Color(0xFF94A3B8))
                    inner()
                }
            )
            if (hint) Text(tr("Choose a reason first", "पहले एक कारण चुनें"), fontSize = 12.sp, color = Color(0xFFDC2626))
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(50.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(if (reason != null) VastuPrimary else Color(0xFFECECF3))
                    .clickable { val r = reason; if (r == null) hint = true else onSubmit(r, note.trim()) },
                contentAlignment = Alignment.Center
            ) {
                Text(tr("Submit report", "रिपोर्ट भेजें"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = if (reason != null) Color.White else Color(0xFF5B6475))
            }
            Text(
                tr("Cancel", "रद्द करें"),
                fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF5B6475), textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(onClick = onDismiss).padding(vertical = 12.dp)
            )
        }
    }
}
