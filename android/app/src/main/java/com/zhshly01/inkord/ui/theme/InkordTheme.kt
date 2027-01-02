package com.zhshly01.inkord

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Image
import androidx.compose.ui.draw.scale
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

enum class AndroidPixelAvatar(
    val id: String,
    val label: String,
    val bgHex: Long,
    val rows: List<String>,
    val palette: Map<Char, Long>
) {
    INK_CAT(
        "ink_cat", "墨猫", 0xFF3B2E26,
        listOf("01000010","01100110","01111110","11211211","11133111","01111110","00144100","01111110"),
        mapOf('1' to 0xFF1B1512, '2' to 0xFFFBBF24, '3' to 0xFFF472B6, '4' to 0xFFE7D8C5)
    ),
    SHIBA(
        "shiba", "柴犬", 0xFF4A3520,
        listOf("01100110","01411410","11111111","12311321","12222221","12233221","01222210","00111100"),
        mapOf('1' to 0xFFC97B36, '2' to 0xFFFFF3DC, '3' to 0xFF2B2016, '4' to 0xFFF4A261)
    ),
    PANDA(
        "panda", "熊猫", 0xFF2C3A32,
        listOf("01100110","11222211","12222221","12122121","12322321","01211210","00222200","01122110"),
        mapOf('1' to 0xFF1C1917, '2' to 0xFFFAF7F2, '3' to 0xFFF472B6)
    ),
    FOX(
        "fox", "赤狐", 0xFF4C291E,
        listOf("11000011","14100141","11111111","11311311","12211221","01233210","00122100","01122110"),
        mapOf('1' to 0xFFD95B26, '2' to 0xFFFFF4E0, '3' to 0xFF2B2016, '4' to 0xFFF59E47)
    ),
    FROG(
        "frog", "青蛙", 0xFF243B2C,
        listOf("01100110","12311321","11111111","11111111","14111141","11333311","01222210","00111100"),
        mapOf('1' to 0xFF4CA65B, '2' to 0xFF9BE39E, '3' to 0xFF1C241D, '4' to 0xFFF472B6)
    ),
    BUNNY(
        "bunny", "兔兔", 0xFF4A3644,
        listOf("01200210","01200210","01111110","11311311","11122111","01111110","00111100","01111110"),
        mapOf('1' to 0xFFFAF3E6, '2' to 0xFFF9A8D4, '3' to 0xFF2B2016)
    ),
    XIAOMO(
        "xiaomo", "小墨", 0xFF3B2E26,
        listOf("00111100","01111110","11222211","12433421","12222221","11111111","01000010","01000010"),
        mapOf('1' to 0xFF2B2016, '2' to 0xFFD39A51, '3' to 0xFF7DAA75, '4' to 0xFF1C140D)
    ),
    INITIALS(
        "initials", "首字", 0xFF855022,
        emptyList(),
        emptyMap()
    );

    companion object {
        fun fromId(raw: String): AndroidPixelAvatar =
            entries.firstOrNull { it.id == raw } ?: INK_CAT
    }
}

@Composable
fun PixelAvatarBox(
    avatar: AndroidPixelAvatar,
    initial: String = "墨",
    modifier: Modifier = Modifier.size(34.dp),
    borderColor: Color = MaterialTheme.colorScheme.outline
) {
    val bg = if (avatar == AndroidPixelAvatar.INITIALS) MaterialTheme.colorScheme.primary else Color(avatar.bgHex)
    Box(
        modifier = modifier
            .clip(StudioPixel)
            .background(bg)
            .border(1.5.dp, borderColor, StudioPixel),
        contentAlignment = Alignment.Center
    ) {
        if (avatar == AndroidPixelAvatar.INITIALS) {
            Text(
                initial.take(1).ifBlank { "墨" }.uppercase(),
                color = MaterialTheme.colorScheme.onPrimary,
                fontWeight = FontWeight.Bold,
                fontSize = 14.sp
            )
        } else {
            Canvas(Modifier.fillMaxSize().padding(3.dp)) {
                val u = minOf(size.width, size.height) / 8f
                avatar.rows.forEachIndexed { y, row ->
                    row.forEachIndexed { x, ch ->
                        val hex = avatar.palette[ch]
                        if (hex != null) {
                            drawRect(Color(hex), Offset(x * u, y * u), Size(u + 0.6f, u + 0.6f))
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun PixelAvatarPickerRow(
    selected: AndroidPixelAvatar,
    initial: String = "墨",
    onSelect: (AndroidPixelAvatar) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        AndroidPixelAvatar.entries.forEach { item ->
            val isSelected = item == selected
            val scale by animateFloatAsState(
                targetValue = if (isSelected) 1.07f else 1f,
                animationSpec = spring(dampingRatio = 0.72f, stiffness = 500f),
                label = "avatarScale"
            )
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(3.dp),
                modifier = Modifier
                    .scale(scale)
                    .clickable { onSelect(item) }
                    .padding(vertical = 2.dp)
            ) {
                PixelAvatarBox(
                    avatar = item,
                    initial = initial,
                    modifier = Modifier.size(42.dp),
                    borderColor = if (isSelected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline
                )
                Text(
                    item.label,
                    fontSize = 10.sp,
                    fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                    color = if (isSelected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}
