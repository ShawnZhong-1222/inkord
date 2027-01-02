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

// MARK: - Tab 5: Pure Local-First Kitchen (1:1 Matched with iOS KitchenNativeView)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun KitchenScreen(repo: InkordRepository) {
    val scope = rememberCoroutineScope()
    var subTab by remember { mutableIntStateOf(0) } // 0=点菜, 1=餐单, 2=许愿
    var selectedCat by remember { mutableStateOf("全部") }
    var onlyFav by remember { mutableStateOf(false) }
    var dishSearch by remember { mutableStateOf("") }
    val cart = remember { mutableStateMapOf<String, Int>() }
    var showCheckout by remember { mutableStateOf(false) }
    var showAddDish by remember { mutableStateOf(false) }
    var editingDish by remember { mutableStateOf<KitchenDish?>(null) }
    var newDishName by remember { mutableStateOf("") }
    var newDishCat by remember { mutableStateOf("家常菜") }
    var newDishIng by remember { mutableStateOf("") }
    var newDishNote by remember { mutableStateOf("") }
    var newDishImgB64 by remember { mutableStateOf<String?>(null) }
    var newWishTitle by remember { mutableStateOf("") }
    var newWishNote by remember { mutableStateOf("") }
    var orderMeal by remember { mutableStateOf("晚餐") }
    var orderNote by remember { mutableStateOf("") }
    var reviewingOrder by remember { mutableStateOf<KitchenOrder?>(null) }
    var reviewReply by remember { mutableStateOf("") }
    var reviewRating by remember { mutableIntStateOf(5) }
    var previewingDish by remember { mutableStateOf<KitchenDish?>(null) }
    var replaceTargetDish by remember { mutableStateOf<KitchenDish?>(null) }
    LaunchedEffect(repo.studioPanel, repo.studioRequest) {
        when (repo.consumeStudioSection(InkTab.KITCHEN)) {
            "menu" -> subTab = 0
            "orders" -> subTab = 1
            "wishes" -> subTab = 2
            else -> Unit
        }
    }

    val dishPhotoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) newDishImgB64 = repo.compressUriToBase64(uri, maxSide = 480, quality = 75)
    }
    val replacePhotoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        val target = replaceTargetDish
        if (uri != null && target != null) {
            val b64 = repo.compressUriToBase64(uri, maxSide = 480, quality = 75)
            if (b64 != null) {
                repo.upsertDish(target.id, target.name, target.category, target.ingredients, target.notes, target.favorite, b64)
                if (repo.isLoggedIn && repo.activeFamily != null && repo.familyKitchenSync) {
                    scope.launch { InkordHubApi.syncFamilyAll(repo) }
                }
                repo.showToast("已更新「${target.name}」封面图")
            }
            replaceTargetDish = null
        }
    }

    fun exportGroceries(dishes: List<KitchenDish>) {
        val items = AndroidKitchenGroceryBuilder.buildGroceryItems(dishes)
        if (items.isEmpty()) { repo.showToast("所选菜品暂未填写食材"); return }
        val added = repo.addGroceryItemsToReminders(items, "采购清单")
        repo.showToast(if (added > 0) "已将 $added 项食材加入「采购清单」提醒" else "所需食材已在「采购清单」中")
    }

    val cartTotal = cart.values.sum()
    val filteredDishes = repo.kitchenDishes.filter { d ->
        (selectedCat == "全部" || d.category == selectedCat) &&
            (!onlyFav || d.favorite) &&
            (dishSearch.isBlank() || "${d.name} ${d.ingredients} ${d.notes}".contains(dishSearch.trim(), ignoreCase = true))
    }

    fun triggerFamilySync() {
        if (repo.isLoggedIn && repo.activeFamily != null && repo.familyKitchenSync) {
            scope.launch { InkordHubApi.syncFamilyAll(repo) }
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        Column(modifier = Modifier.fillMaxSize()) {
            CenterAlignedTopAppBar(
                title = { Text("小厨房", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                navigationIcon = { AccountAvatarButton(repo) },
                actions = {
                    if (subTab == 0) {
                        IconButton(onClick = {
                            val pick = filteredDishes.randomOrNull()
                            if (pick != null) {
                                cart[pick.id] = (cart[pick.id] ?: 0) + 1
                                repo.showToast("随机推荐：已将「${pick.name}」加入已选")
                            }
                        }) { Icon(Icons.Outlined.Casino, contentDescription = "随机推荐") }
                        IconButton(onClick = {
                            editingDish = null; newDishName = ""; newDishCat = "家常菜"; newDishIng = ""; newDishNote = ""; newDishImgB64 = null; showAddDish = true
                        }) { Icon(Icons.Filled.Add, contentDescription = "新增菜品") }
                    }
                    IconButton(onClick = { repo.showGlobalSettings = true }) { Icon(Icons.Outlined.Settings, contentDescription = "设置") }
                }
            )

            InkSegmentedControl(
                items = listOf("点菜 (${repo.kitchenDishes.size})", "餐单 (${repo.kitchenOrders.size})", "许愿 (${repo.kitchenWishes.count { !it.done }})"),
                selectedIndex = subTab,
                onSelect = { subTab = it },
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 6.dp)
            )

            repo.activeFamily?.takeIf { repo.isLoggedIn && repo.familyKitchenSync }?.let { fam ->
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Box(modifier = Modifier.size(7.dp).clip(StudioPixel).background(if (repo.isRealtimeConnected) Color(0xFF22C55E) else Color(0xFFF59E0B)))
                    Text("与「${fam.name}」${if (repo.isRealtimeConnected) "实时共享中" else "共享小厨房"}（${fam.members.size}人）", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                    TextButton(onClick = { scope.launch { InkordHubApi.syncFamilyAll(repo); repo.showToast("已同步家庭小厨房") } }, contentPadding = PaddingValues(horizontal = 6.dp)) { Text("同步", fontSize = 11.sp) }
                }
            }

            when (subTab) {
                0 -> {
                    OutlinedTextField(
                        value = dishSearch,
                        onValueChange = { dishSearch = it },
                        placeholder = { Text("搜菜名或食材…", fontSize = 13.sp) },
                        singleLine = true,
                        shape = StudioPixel,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 4.dp)
                    )
                    Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(selected = selectedCat == "全部", onClick = { selectedCat = "全部" }, label = { Text("全部", fontSize = 12.sp) })
                        FilterChip(selected = onlyFav, onClick = { onlyFav = !onlyFav }, label = { Text("收藏", fontSize = 12.sp) })
                        InkordRepository.kitchenCategories.forEach { c -> FilterChip(selected = selectedCat == c, onClick = { selectedCat = c }, label = { Text(c, fontSize = 12.sp) }) }
                    }
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 6.dp, bottom = if (cartTotal > 0) 90.dp else 24.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        items(filteredDishes, key = { it.id }) { dish ->
                            val qty = cart[dish.id] ?: 0
                            Row(
                                modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.surface).padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Box(modifier = Modifier.clickable { previewingDish = dish }) {
                                    DishThumbnail(dish)
                                }
                                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Text(dish.name, fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1)
                                        Text(dish.category, fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f)).padding(horizontal = 6.dp, vertical = 2.dp))
                                    }
                                    if (dish.ingredients.isNotBlank()) Text("食材：${dish.ingredients}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
                                }
                                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Icon(
                                        if (dish.favorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                                        contentDescription = "收藏",
                                        tint = if (dish.favorite) Color(0xFFEC4899) else MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.size(18.dp).clickable { repo.toggleDishFavorite(dish.id); triggerFamilySync() }
                                    )
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        if (qty > 0) {
                                            Icon(Icons.Outlined.RemoveCircleOutline, contentDescription = "减", modifier = Modifier.size(22.dp).clickable { if (qty <= 1) cart.remove(dish.id) else cart[dish.id] = qty - 1 })
                                            Text("$qty", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                        }
                                        Icon(Icons.Filled.AddCircle, contentDescription = "加", modifier = Modifier.size(22.dp).clickable { cart[dish.id] = qty + 1 })
                                    }
                                }
                            }
                        }
                    }
                }
                1 -> LazyColumn(contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (repo.kitchenOrders.isEmpty()) {
                        item { Text("还没有点过餐单，去「点菜」选几道想吃的菜吧。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp)) }
                    } else {
                        items(repo.kitchenOrders, key = { it.id }) { ord ->
                            val st = ord.statusEnum
                            InkGroupCard {
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                                    Text("${ord.day} · ${ord.meal}  by ${ord.orderedBy}", fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
                                    TextButton(onClick = {
                                        val matched = ord.items.mapNotNull { it -> repo.kitchenDishes.firstOrNull { d -> d.id == it.dishId || d.name == it.name } }
                                        exportGroceries(matched)
                                    }, contentPadding = PaddingValues(horizontal = 6.dp)) { Text("买菜清单", fontSize = 11.sp) }
                                    Text(st.label, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF22C55E),
                                        modifier = Modifier.clip(StudioPixel).background(Color(0x2222C55E)).padding(horizontal = 8.dp, vertical = 3.dp))
                                }
                                ord.items.forEach { it ->
                                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text("• ${it.name}", fontSize = 14.sp)
                                        Text("×${it.qty}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                                if (ord.note.isNotBlank()) Text("备注：${ord.note}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                if (ord.rating > 0 || ord.chefReply.isNotBlank()) {
                                    Row(modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f)).padding(8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        if (ord.rating > 0) Text("★".repeat(ord.rating), color = Color(0xFFF97316), fontSize = 12.sp)
                                        if (ord.chefReply.isNotBlank()) Text(ord.chefReply, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    if (st.nextKey != null && st.nextAction != null) {
                                        Button(onClick = { repo.updateOrderStatus(ord.id, st.nextKey); triggerFamilySync() }, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) { Text(st.nextAction, fontSize = 12.sp) }
                                    }
                                    if (st == KitchenStatus.DONE || st == KitchenStatus.READY) {
                                        OutlinedButton(onClick = { reviewingOrder = ord; reviewReply = ord.chefReply; reviewRating = if (ord.rating > 0) ord.rating else 5 }, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)) {
                                            Text(if (ord.rating > 0) "修改评价" else "餐后留言", fontSize = 12.sp)
                                        }
                                    }
                                    Spacer(Modifier.weight(1f))
                                    TextButton(onClick = { repo.deleteOrder(ord.id); triggerFamilySync() }) { Text("删除", fontSize = 12.sp, color = Color(0xFFEF4444)) }
                                }
                            }
                        }
                    }
                }
                2 -> LazyColumn(contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    item {
                        InkGroupCard {
                            Text("想吃什么？许个愿", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            OutlinedTextField(value = newWishTitle, onValueChange = { newWishTitle = it }, placeholder = { Text("例如：周末想吃潮汕牛肉火锅") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                OutlinedTextField(value = newWishNote, onValueChange = { newWishNote = it }, placeholder = { Text("口味备注（可选）", fontSize = 12.sp) }, singleLine = true, modifier = Modifier.weight(1f))
                                Button(onClick = { repo.addWish(newWishTitle, newWishNote); newWishTitle = ""; newWishNote = ""; triggerFamilySync() }, enabled = newWishTitle.isNotBlank()) { Text("许愿") }
                            }
                        }
                    }
                    item {
                        InkGroupCard {
                            if (repo.kitchenWishes.isEmpty()) {
                                Text("还没有心愿菜，在上面写下最近馋的菜吧。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                repo.kitchenWishes.forEachIndexed { idx, w ->
                                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                        Checkbox(checked = w.done, onCheckedChange = { repo.toggleWish(w.id); triggerFamilySync() })
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(w.title, fontSize = 14.sp, textDecoration = if (w.done) TextDecoration.LineThrough else TextDecoration.None)
                                            Text(listOf(w.author, w.note).filter { it.isNotBlank() }.joinToString(" · "), fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        }
                                        if (!w.done) {
                                            OutlinedButton(onClick = {
                                                repo.upsertDish(null, w.title, "家常菜", "", w.note, false)
                                                repo.toggleWish(w.id)
                                                triggerFamilySync()
                                                repo.showToast("已上架到菜单")
                                            }, contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)) { Text("上架", fontSize = 11.sp) }
                                        }
                                        IconButton(onClick = { repo.deleteWish(w.id); triggerFamilySync() }) { Icon(Icons.Outlined.Close, contentDescription = "删除", modifier = Modifier.size(16.dp)) }
                                    }
                                    if (idx < repo.kitchenWishes.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                }
                            }
                        }
                    }
                }
            }
        }

        if (subTab == 0 && cartTotal > 0) {
            Surface(
                shape = StudioPixel,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)
            ) {
                Row(modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("已选 $cartTotal 道菜", color = MaterialTheme.colorScheme.onPrimary, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    IconButton(onClick = {
                        val picked = cart.keys.mapNotNull { id -> repo.kitchenDishes.firstOrNull { it.id == id } }
                        exportGroceries(picked)
                    }) { Icon(Icons.Outlined.ShoppingCart, contentDescription = "生成买菜清单", tint = MaterialTheme.colorScheme.onPrimary) }
                    TextButton(onClick = { cart.clear() }) { Text("清空", color = MaterialTheme.colorScheme.onPrimary) }
                    Button(
                        onClick = { showCheckout = true },
                        colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.onPrimary, contentColor = MaterialTheme.colorScheme.primary),
                        shape = StudioPixel
                    ) { Text("去下单", fontWeight = FontWeight.Bold) }
                }
            }
        }
    }

    if (showCheckout) {
        AlertDialog(
            onDismissRequest = { showCheckout = false },
            title = { Text("确认餐单") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    InkSegmentedControl(InkordRepository.mealSlots, InkordRepository.mealSlots.indexOf(orderMeal).coerceAtLeast(0), onSelect = { orderMeal = InkordRepository.mealSlots[it] })
                    OutlinedTextField(value = orderNote, onValueChange = { orderNote = it }, label = { Text("口味备注（少辣/晚点开饭）") }, singleLine = true)
                }
            },
            confirmButton = {
                Button(onClick = {
                    val items = cart.mapNotNull { (id, qty) -> repo.kitchenDishes.firstOrNull { it.id == id }?.let { KitchenOrderItem(it.id, it.name, qty) } }
                    repo.placeOrder(InkFmt.todayString(), orderMeal, items, orderNote)
                    cart.clear(); orderNote = ""; showCheckout = false; subTab = 1
                    triggerFamilySync()
                    repo.showToast("已下单 $orderMeal 餐单")
                }) { Text("确认下单") }
            },
            dismissButton = { TextButton(onClick = { showCheckout = false }) { Text("取消") } }
        )
    }

    if (showAddDish) {
        AlertDialog(
            onDismissRequest = { showAddDish = false; editingDish = null },
            title = { Text(if (editingDish == null) "新增菜品" else "编辑菜品与食谱") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = newDishName, onValueChange = { newDishName = it }, label = { Text("菜名（必填）") }, singleLine = true)
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        InkordRepository.kitchenCategories.forEach { c -> FilterChip(selected = newDishCat == c, onClick = { newDishCat = c }, label = { Text(c, fontSize = 12.sp) }) }
                    }
                    OutlinedTextField(value = newDishIng, onValueChange = { newDishIng = it }, label = { Text("所需食材（顿号分隔）") }, minLines = 2, maxLines = 4)
                    OutlinedTextField(value = newDishNote, onValueChange = { newDishNote = it }, label = { Text("完整食谱与制作步骤（支持 Markdown）") }, minLines = 5, maxLines = 12)
                    TextButton(onClick = {
                        newDishNote = if (newDishNote.isBlank()) AndroidKitchenRecipeTemplate.standardMarkdown
                        else "$newDishNote\n\n${AndroidKitchenRecipeTemplate.standardMarkdown}"
                    }) { Text("套用墨序通用食谱模版", fontSize = 12.sp) }
                    OutlinedButton(onClick = { dishPhotoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                        Icon(Icons.Outlined.Photo, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(if (newDishImgB64 == null) "选一张成品封面图（可选）" else "已选封面图 ✓")
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    val target = editingDish
                    repo.upsertDish(target?.id, newDishName, newDishCat, newDishIng, newDishNote, target?.favorite ?: false, newDishImgB64)
                    editingDish = null; newDishName = ""; newDishIng = ""; newDishNote = ""; newDishImgB64 = null; showAddDish = false
                    triggerFamilySync()
                    repo.showToast(if (target == null) "已添加菜品" else "已更新菜谱")
                }, enabled = newDishName.isNotBlank()) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { showAddDish = false; editingDish = null }) { Text("取消") } }
        )
    }

    reviewingOrder?.let { ord ->
        AlertDialog(
            onDismissRequest = { reviewingOrder = null },
            title = { Text("餐后评价") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        (1..5).forEach { star ->
                            FilterChip(selected = reviewRating == star, onClick = { reviewRating = star }, label = { Text("${star}★") })
                        }
                    }
                    OutlinedTextField(value = reviewReply, onValueChange = { reviewReply = it }, label = { Text("夸夸大厨或记录下次改进点…") })
                }
            },
            confirmButton = {
                Button(onClick = {
                    repo.updateOrderFeedback(ord.id, reviewReply, reviewRating)
                    reviewingOrder = null
                    triggerFamilySync()
                    repo.showToast("已保存餐后评价")
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { reviewingOrder = null }) { Text("取消") } }
        )
    }
    previewingDish?.let { dish ->
        val latest = repo.kitchenDishes.firstOrNull { it.id == dish.id } ?: dish
        DishPhotoLightboxDialog(
            dish = latest,
            onReplacePhoto = {
                replaceTargetDish = latest
                replacePhotoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            },
            onEditDish = {
                editingDish = latest
                newDishName = latest.name
                newDishCat = latest.category
                newDishIng = latest.ingredients
                newDishNote = latest.notes
                newDishImgB64 = latest.imageBase64
                showAddDish = true
            },
            onAddToCart = {
                cart[latest.id] = (cart[latest.id] ?: 0) + 1
                repo.showToast("已将「${latest.name}」加入已选")
            },
            onAddGroceries = {
                exportGroceries(listOf(latest))
            },
            onDismiss = { previewingDish = null }
        )
    }
}

@Composable
private fun DishThumbnail(dish: KitchenDish) {
    val bmp = remember(dish.imageBase64) {
        dish.imageBase64?.let { b64 ->
            runCatching {
                val bytes = Base64.decode(b64, Base64.DEFAULT)
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            }.getOrNull()
        }
    }
    if (bmp != null) {
        Image(bitmap = bmp.asImageBitmap(), contentDescription = dish.name, contentScale = ContentScale.Crop, modifier = Modifier.size(60.dp).clip(StudioPixel))
    } else {
        DishArtCover(dish = dish, sizeDp = 60, cornerDp = 12)
    }
}
