package com.vastutalks.app.ui.components

import androidx.compose.ui.text.withStyle
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import com.vastutalks.app.ui.theme.InputFill
import com.vastutalks.app.ui.theme.TextHint
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.VastuPrimary
import com.vastutalks.app.ui.theme.Poppins
import androidx.compose.foundation.layout.size
import androidx.compose.ui.unit.sp

@Composable
fun VastuTextField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    leadingIcon: ImageVector?,
    modifier: Modifier = Modifier,
    isPassword: Boolean = false,
    keyboardType: KeyboardType = KeyboardType.Text,
    passwordVisible: Boolean = false,
    onTogglePasswordVisibility: (() -> Unit)? = null,
    /** Above 1, the field grows to fit (for longer text like a bio) instead of a single line. */
    minLines: Int = 1,
    /** Adds the design's red " *" after the placeholder. */
    required: Boolean = false,
    /** Small grey text at the end of the field, e.g. "yrs". */
    suffix: String? = null
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = (if (minLines > 1) modifier.fillMaxWidth() else modifier.fillMaxWidth().height(52.dp)).keepAboveKeyboard(),
        placeholder = {
            Text(
                androidx.compose.ui.text.buildAnnotatedString {
                    append(placeholder)
                    if (required) withStyle(androidx.compose.ui.text.SpanStyle(color = androidx.compose.ui.graphics.Color(0xFFE53E3E), fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold)) { append(" *") }
                },
                color = TextHint, fontSize = 14.sp, maxLines = if (minLines > 1) minLines + 1 else 1,
                overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
            )
        },
        suffix = suffix?.let { { Text(it, fontSize = 12.sp, color = androidx.compose.ui.graphics.Color(0xFF5B6475)) } },
        leadingIcon = if (leadingIcon == null) null else {
            { Icon(leadingIcon, contentDescription = null, tint = TextHint, modifier = Modifier.size(18.dp)) }
        },
        trailingIcon = {
            if (isPassword && onTogglePasswordVisibility != null) {
                IconButton(onClick = onTogglePasswordVisibility) {
                    Icon(
                        imageVector = if (passwordVisible) Icons.Filled.VisibilityOff else Icons.Filled.Visibility,
                        contentDescription = if (passwordVisible) "Hide password" else "Show password",
                        tint = TextHint
                    )
                }
            }
        },
        visualTransformation = if (isPassword && !passwordVisible) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = keyboardType),
        singleLine = minLines <= 1,
        textStyle = androidx.compose.ui.text.TextStyle(fontFamily = Poppins, fontSize = 14.sp),
        minLines = minLines,
        shape = RoundedCornerShape(14.dp),
        colors = OutlinedTextFieldDefaults.colors(
            // Explicit, so the text stays readable whatever the phone's theme.
            focusedTextColor = TextPrimary,
            unfocusedTextColor = TextPrimary,
            unfocusedContainerColor = InputFill,
            focusedContainerColor = InputFill,
            unfocusedBorderColor = InputFill,
            focusedBorderColor = VastuPrimary.copy(alpha = 0.4f)
        )
    )
}
