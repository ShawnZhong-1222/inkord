package com.zhshly01.inkord

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.zIndex
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import java.io.File

// MARK: - Shared pixel studio palette
@Composable
fun InkordTheme(
    appearanceMode: AndroidAppearanceMode = AndroidAppearanceMode.SYSTEM,
    themeStyle: AndroidThemeStyle = AndroidThemeStyle.INK,
    content: @Composable () -> Unit
) {
    val isDark = when (appearanceMode) {
        AndroidAppearanceMode.DARK -> true
        AndroidAppearanceMode.LIGHT -> false
        AndroidAppearanceMode.SYSTEM -> isSystemInDarkTheme()
    }
    MaterialTheme(colorScheme = themeStyle.toColorScheme(isDark),
        shapes = Shapes(extraSmall = RoundedCornerShape(0.dp), small = RoundedCornerShape(0.dp), medium = RoundedCornerShape(0.dp), large = RoundedCornerShape(0.dp), extraLarge = RoundedCornerShape(0.dp)),
        content = content)
}

// Shared pixel room surfaces. Long text and photos remain at native resolution.
val StudioPixel = GenericShape { size, _ ->
    val c = minOf(5f, size.width / 4f, size.height / 4f)
    moveTo(c, 0f); lineTo(size.width-c, 0f); lineTo(size.width-c,c); lineTo(size.width,c)
    lineTo(size.width,size.height-c); lineTo(size.width-c,size.height-c); lineTo(size.width-c,size.height)
    lineTo(c,size.height); lineTo(c,size.height-c); lineTo(0f,size.height-c); lineTo(0f,c); lineTo(c,c); close()
}
fun Modifier.studioBrickPaper(fill: Color, edge: Color): Modifier = drawBehind {
    drawRect(fill)
    val row = 24.dp.toPx(); val col = 64.dp.toPx()
    var y = 0f; var n = 0
    while (y < size.height) {
        drawLine(edge.copy(alpha = 0.13f), Offset(0f,y), Offset(size.width,y), 1.dp.toPx())
        var x = if (n % 2 == 0) 0f else -col/2
        while (x < size.width) {
            drawLine(edge.copy(alpha=0.13f),Offset(x,y),Offset(x,y+row),1.dp.toPx()); x += col
        }
        y += row; n++
    }
}
@Composable
fun StudioGlyph(kind: String, modifier: Modifier = Modifier.size(24.dp)) {
    val ink = MaterialTheme.colorScheme.onSurface
    val rows = when(kind) {
        "today" -> listOf("01100110","11111111","12222221","13333331","13003031","13333331","13003031","11111111")
        "ledger" -> listOf("00111100","01222210","12233221","12322321","12233221","12232221","01222210","00111100")
        "wiki" -> listOf("00000000","01110110","01210121","01210121","01210121","01110110","11111111","11111111")
        "kitchen" -> listOf("00100100","00100100","00000000","11111110","12222211","12222211","01222100","00111000")
        else -> listOf("00111100","01111110","11222211","12033021","12222221","11111111","01000010","01000010")
    }
    Canvas(modifier) {
        val unit = minOf(size.width,size.height)/8
        rows.forEachIndexed { y, row -> row.forEachIndexed { x, v ->
            val c = when(v) { '1' -> ink; '2' -> Color(0xFFD39A51); '3' -> Color(0xFF7DAA75); else -> Color.Transparent }
            if (v != '0') drawRect(c,Offset(x*unit,y*unit),Size(unit,unit))
        } }
    }
}
