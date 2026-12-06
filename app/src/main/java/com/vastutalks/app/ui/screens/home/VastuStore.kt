package com.vastutalks.app.ui.screens.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.VastuPrimary

private data class StoreProduct(val name: String, val tag: String, val price: String, val img: String)

/** The design's catalogue. Ordering isn't open yet, so prices are shown but nothing can be bought. */
private val PRODUCTS = listOf(
    StoreProduct("Brass Vastu Pyramid", "Energy balance", "₹899", "pyramid"),
    StoreProduct("Vastu Compass", "Direction finder", "₹1,299", "compass"),
    StoreProduct("Crystal Tortoise", "Prosperity", "₹649", "tortoise"),
    StoreProduct("Copper Sun Wall Decor", "East wall", "₹1,799", "sun decor"),
    StoreProduct("Rock Salt Lamp", "Purifies aura", "₹999", "salt lamp"),
    StoreProduct("Seven Horses Frame", "Success", "₹1,499", "frame"),
)

/** "Vastu Store" tab on Home: search, then the product grid, with ordering marked "Coming soon". */
@Composable
internal fun VastuStore(onToast: (String) -> Unit) {
    var query by remember { mutableStateOf("") }
    val shown = PRODUCTS.filter { (it.name + " " + it.tag).contains(query.trim(), ignoreCase = true) }
    Column {
        Row(
            Modifier
                .padding(start = 20.dp, end = 20.dp, top = 14.dp)
                .fillMaxWidth()
                .height(46.dp)
                .clip(RoundedCornerShape(14.dp))
                .background(Color.White)
                .border(1.dp, Color(0xFFECECF3), RoundedCornerShape(14.dp))
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(Icons.Outlined.Search, null, tint = Color(0xFF64748B), modifier = Modifier.size(18.dp))
            Box(Modifier.weight(1f).padding(start = 10.dp)) {
                if (query.isEmpty()) Text("Search Vastu products", fontSize = 13.sp, color = Color(0xFF64748B))
                BasicTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    textStyle = TextStyle(fontSize = 13.sp, color = TextPrimary),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (query.isNotEmpty()) {
                Icon(Icons.Filled.Close, "Clear", tint = Color(0xFF64748B), modifier = Modifier.size(18.dp).clickable { query = "" })
            }
        }
        Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 16.dp)) {
            Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Vastu essentials", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, modifier = Modifier.weight(1f))
                Icon(Icons.Outlined.ShoppingCart, null, tint = VastuPrimary, modifier = Modifier.size(15.dp))
                Text(" Coming soon", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = VastuPrimary)
            }
            shown.chunked(2).forEach { pair ->
                Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    pair.forEach { p -> ProductCard(p, Modifier.weight(1f)) { onToast("Ordering opens soon — ${p.name} will be available then") } }
                    if (pair.size == 1) Box(Modifier.weight(1f))
                }
            }
            if (shown.isEmpty()) {
                Text(
                    "No products match “${query.trim()}”",
                    fontSize = 12.5.sp,
                    color = Color(0xFF5B6475),
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(top = 24.dp)
                )
            }
        }
    }
}

@Composable
private fun ProductCard(p: StoreProduct, modifier: Modifier, onAdd: () -> Unit) {
    Column(
        modifier
            .clip(RoundedCornerShape(16.dp))
            .background(Color.White)
            .border(1.dp, Color(0xFFECECF3), RoundedCornerShape(16.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        // The design's striped image placeholder with the product's label.
        Box(
            Modifier
                .fillMaxWidth()
                .height(110.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(Color(0xFFF1EFF8))
                .drawBehind {
                    val step = 16.dp.toPx()
                    var x = -size.height
                    while (x < size.width) {
                        drawLine(Color(0xFFE9E6F3), Offset(x, size.height), Offset(x + size.height, 0f), strokeWidth = 8.dp.toPx() / 1.41f)
                        x += step
                    }
                },
            contentAlignment = Alignment.Center
        ) {
            Text(p.img, fontSize = 12.sp, color = Color(0xFF8B85A8), fontFamily = FontFamily.Monospace)
        }
        Column {
            Text(p.name, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(p.tag, fontSize = 12.sp, color = Color(0xFF64748B), modifier = Modifier.padding(top = 2.dp))
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(p.price, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = TextPrimary, modifier = Modifier.weight(1f))
            Box(
                Modifier.size(30.dp).clip(CircleShape).background(Color(0xFF1A202C)).clickable(onClick = onAdd),
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Filled.Add, "Add to cart", tint = Color.White, modifier = Modifier.size(16.dp))
            }
        }
    }
}
