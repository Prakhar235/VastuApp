package com.vastutalks.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vastutalks.app.data.billing.PlayBilling
import com.vastutalks.app.data.billing.Wallet
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.TextSecondary
import com.vastutalks.app.ui.theme.VastuIndigo
import com.vastutalks.app.ui.theme.VastuPrimary
import kotlinx.coroutines.launch

/**
 * The design's "Add Credits" sheet, paying through Google Play. Shared by
 * Profile and by chats/calls that run out of balance. [message] is shown
 * above the packs (e.g. "Your free minutes are used up").
 */
@Composable
fun AddMoneySheet(onDismiss: () -> Unit, message: String? = null) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var amount by remember { mutableIntStateOf(1000) }
    var opening by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val startBalance = remember { Wallet.balance }
    // Close once the money lands.
    LaunchedEffect(Wallet.balance) { if (Wallet.balance > startBalance) onDismiss() }

    DesignSheet(onDismiss = onDismiss) {
        SheetHeader("Add Credits", onClose = onDismiss, gradientTitle = true)
        if (message != null) {
            Text(message, fontSize = 12.5.sp, color = TextSecondary, modifier = Modifier.padding(top = 10.dp))
        }
        Column(Modifier.padding(top = 21.dp, bottom = 21.dp), verticalArrangement = Arrangement.spacedBy(10.5.dp)) {
            Wallet.topUps.forEach { (value, bonus) ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(Brush.horizontalGradient(listOf(Color(0xFFFAF5FF), Color(0xFFEEF2FF))))
                        .border(2.dp, if (amount == value) VastuPrimary else Color(0xFFE9D5FF), RoundedCornerShape(14.dp))
                        .clickable { amount = value }
                        .padding(horizontal = 21.dp, vertical = 17.5.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(Modifier.weight(1f)) {
                        Text("₹$value", fontSize = 17.5.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
                        if (bonus > 0) Text("+ ₹$bonus bonus", fontSize = 10.5.sp, color = Color(0xFF51CF66), fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 3.5.dp))
                    }
                    Icon(Icons.Filled.ChevronRight, null, tint = VastuPrimary, modifier = Modifier.size(20.dp))
                }
            }
        }
        error?.let {
            Text(it, fontSize = 12.sp, color = Color(0xFFDC2626), textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(bottom = 10.dp))
        }
        val busy = opening || PlayBilling.confirming
        Box(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(Brush.horizontalGradient(listOf(VastuPrimary, VastuIndigo)))
                .clickable(enabled = !busy) {
                    val activity = context.findActivity() ?: return@clickable
                    opening = true
                    error = null
                    scope.launch {
                        error = PlayBilling.buy(activity, amount)
                        opening = false
                    }
                }
                .padding(vertical = 14.dp),
            contentAlignment = Alignment.Center
        ) {
            if (busy) CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
            else Text("Proceed to Payment", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        }
        Text(
            "Paid securely through Google Play",
            fontSize = 11.sp,
            color = TextSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(top = 10.dp)
        )
    }
}

private tailrec fun android.content.Context.findActivity(): android.app.Activity? = when (this) {
    is android.app.Activity -> this
    is android.content.ContextWrapper -> baseContext.findActivity()
    else -> null
}
