import PhotosUI
import SwiftUI
import UIKit

// MARK: - Tab 5: Pure Local-First Native Kitchen View (With Optional Family Sync)

struct KitchenNativeView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var kitchen: LocalKitchenStore
    @ObservedObject var hub: InkordHubManager

    private enum KitchenSubTab: String, CaseIterable, Identifiable {
        case menu = "点菜"
        case orders = "餐单"
        case wishes = "许愿"
        var id: String { rawValue }
    }

    @State private var subTab: KitchenSubTab = .menu
    @State private var selectedCategory: String = "全部"
    @State private var onlyFavorites: Bool = false
    @State private var searchText: String = ""
    @State private var cart: [String: Int] = [:] // dishId -> qty

    // Order checkout sheet
    @State private var showOrderSheet = false
    @State private var orderDay: Date = Date()
    @State private var orderMeal: String = "晚餐"
    @State private var orderNote: String = ""

    // Dish editor sheet
    @State private var showDishEditor = false
    @State private var editingDish: LocalKitchenDish? = nil
    @State private var dishName = ""
    @State private var dishCategory = "家常菜"
    @State private var dishIngredients = ""
    @State private var dishNotes = ""
    @State private var dishFav = false
    @State private var dishPhotoItem: PhotosPickerItem? = nil
    @State private var dishImageBase64: String? = nil

    // Wish & review & photo lightbox
    @State private var newWishTitle = ""
    @State private var newWishNote = ""
    @State private var randomPickDish: LocalKitchenDish? = nil
    @State private var reviewingOrder: LocalKitchenOrder? = nil
    @State private var reviewReply = ""
    @State private var reviewRating = 5
    @State private var previewingDish: LocalKitchenDish? = nil
    @State private var cameraTargetDish: LocalKitchenDish? = nil
    @State private var showCameraPicker = false
    @State private var quickReplaceTargetDish: LocalKitchenDish? = nil
    @State private var showQuickPhotoPicker = false
    @State private var quickPhotoItem: PhotosPickerItem? = nil

    private func consumeStudioSection() {
        guard engine.studioPanel == .kitchen, let section = engine.pendingKitchenSection else { return }
        engine.pendingKitchenSection = nil
        switch section {
        case "menu": subTab = .menu
        case "orders": subTab = .orders
        case "wishes": subTab = .wishes
        default: break
        }
    }

    private var filteredDishes: [LocalKitchenDish] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return kitchen.dishes.filter { d in
            if selectedCategory != "全部" && d.category != selectedCategory { return false }
            if onlyFavorites && !d.favorite { return false }
            if !q.isEmpty {
                let hay = "\(d.name) \(d.category) \(d.ingredients) \(d.notes)".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    private var cartTotalCount: Int {
        cart.values.reduce(0, +)
    }

    private var cartItems: [LocalKitchenOrderItem] {
        cart.compactMap { dishId, qty -> LocalKitchenOrderItem? in
            guard qty > 0, let dish = kitchen.dishes.first(where: { $0.id == dishId }) else { return nil }
            return LocalKitchenOrderItem(dishId: dish.id, name: dish.name, qty: qty)
        }.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    Picker("小厨房分页", selection: $subTab) {
                        ForEach(KitchenSubTab.allCases) { tab in
                            Text(tabLabel(tab)).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    if let fam = hub.activeFamily, hub.familyKitchenSyncEnabled {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(hub.isRealtimeConnected ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text("与「\(fam.name)」\(hub.isRealtimeConnected ? "实时共享中" : "共享小厨房")（\(fam.members.count) 人）")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                Task { await hub.syncFamilyKitchen(kitchen: kitchen, engine: engine) }
                            } label: {
                                Label(hub.isSyncing ? "同步中" : "同步", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.caption2.weight(.semibold))
                            }
                            .disabled(hub.isSyncing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                    }

                    switch subTab {
                    case .menu: menuContent
                    case .orders: ordersContent
                    case .wishes: wishesContent
                    }
                }
                .background(Color(.systemGroupedBackground))

                if subTab == .menu && cartTotalCount > 0 {
                    cartFloatingBar
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: cartTotalCount)
            .navigationTitle("小厨房")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        engine.openAccountCenter()
                    } label: {
                        AccountToolbarAvatar(hub: hub)
                    }
                    .accessibilityLabel("登录中心")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if subTab == .menu {
                        Button {
                            if let pick = kitchen.randomDish(category: selectedCategory) {
                                randomPickDish = pick
                            } else {
                                engine.showToast("当前分类暂无菜品")
                            }
                        } label: {
                            Image(systemName: "dice")
                        }
                        .accessibilityLabel("随机推荐一道菜")

                        Button {
                            openDishEditor(nil)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("新增菜品")
                    }

                    Button {
                        engine.openGlobalSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("全局设置")
                }
            }
            .onAppear { consumeStudioSection() }
            .onChange(of: engine.pendingKitchenSection) { _, _ in consumeStudioSection() }
            .onChange(of: engine.studioPanel) { _, _ in consumeStudioSection() }
            .sheet(isPresented: $showOrderSheet) { checkoutSheet }
            .sheet(isPresented: $showDishEditor) { dishEditorSheet }
            .sheet(item: $reviewingOrder) { ord in reviewSheet(ord) }
            .sheet(item: $previewingDish) { dish in
                let latest = kitchen.dishes.first(where: { $0.id == dish.id }) ?? dish
                DishPhotoLightboxView(
                    dish: latest,
                    onReplacePhoto: {
                        quickReplaceTargetDish = latest
                        showQuickPhotoPicker = true
                    },
                    onTakePhoto: {
                        cameraTargetDish = latest
                        showCameraPicker = true
                    },
                    onEditDish: {
                        openDishEditor(latest)
                    },
                    onAddToCart: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        cart[latest.id, default: 0] += 1
                        engine.showToast("已将「\(latest.name)」加入已选")
                    },
                    onAddGroceries: {
                        exportGroceriesForDishes([latest])
                    }
                )
            }
            .sheet(isPresented: $showCameraPicker) {
                CameraImagePicker { img in
                    if let target = cameraTargetDish, let b64 = compressDishImage(img) {
                        kitchen.upsertDish(
                            id: target.id,
                            name: target.name,
                            category: target.category,
                            ingredients: target.ingredients,
                            notes: target.notes,
                            favorite: target.favorite,
                            imageBase64: b64
                        )
                        syncKitchenIfEnabled()
                        engine.showToast("已更新「\(target.name)」封面图")
                    }
                }
            }
            .photosPicker(isPresented: $showQuickPhotoPicker, selection: $quickPhotoItem, matching: .images)
            .onChange(of: quickPhotoItem) { _, newItem in
                guard let newItem, let target = quickReplaceTargetDish else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data),
                       let b64 = compressDishImage(img) {
                        await MainActor.run {
                            kitchen.upsertDish(
                                id: target.id,
                                name: target.name,
                                category: target.category,
                                ingredients: target.ingredients,
                                notes: target.notes,
                                favorite: target.favorite,
                                imageBase64: b64
                            )
                            syncKitchenIfEnabled()
                            engine.showToast("已更新「\(target.name)」封面图")
                            quickPhotoItem = nil
                        }
                    }
                }
            }
            .alert("今天就吃这道？", isPresented: Binding(
                get: { randomPickDish != nil },
                set: { if !$0 { randomPickDish = nil } }
            )) {
                Button("加入已选") {
                    if let d = randomPickDish {
                        cart[d.id, default: 0] += 1
                    }
                    randomPickDish = nil
                }
                Button("再抽一次") {
                    randomPickDish = kitchen.randomDish(category: selectedCategory)
                }
                Button("取消", role: .cancel) { randomPickDish = nil }
            } message: {
                if let d = randomPickDish {
                    Text("\(d.name)（\(d.category)）\n\(d.ingredients.isEmpty ? d.notes : d.ingredients)")
                }
            }
        }
    }

    private func tabLabel(_ tab: KitchenSubTab) -> String {
        switch tab {
        case .menu: return "点菜 (\(kitchen.dishes.count))"
        case .orders:
            let active = kitchen.orders.filter { $0.status != "done" && $0.status != "cancelled" }.count
            return active > 0 ? "餐单 (\(active))" : "餐单"
        case .wishes:
            let open = kitchen.wishes.filter { !$0.done }.count
            return open > 0 ? "许愿 (\(open))" : "许愿"
        }
    }

    // MARK: - 1. Menu & Ordering

    private var menuContent: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("搜菜名或食材…", text: $searchText)
                        .font(.subheadline)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        categoryChip("全部")
                        Button {
                            onlyFavorites.toggle()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: onlyFavorites ? "heart.fill" : "heart")
                                    .font(.caption2)
                                Text("收藏")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .foregroundStyle(onlyFavorites ? Color.white : Color.primary)
                            .background(onlyFavorites ? Color.pink : Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        ForEach(kitchen.categories, id: \.self) { cat in
                            categoryChip(cat)
                        }
                    }
                }

                if filteredDishes.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "fork.knife.circle")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary)
                        Text("还没有符合条件的菜品")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Button("添加一道私房菜") { openDishEditor(nil) }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredDishes) { dish in
                            dishCard(dish)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, cartTotalCount > 0 ? 84 : 24)
        }
        .refreshable {
            if hub.isLoggedIn && hub.activeFamily != nil && hub.familyKitchenSyncEnabled {
                await hub.syncFamilyKitchen(kitchen: kitchen, engine: engine)
            }
        }
    }

    private func categoryChip(_ title: String) -> some View {
        let active = selectedCategory == title
        return Button(title) {
            selectedCategory = title
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
        .background(active ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
        .buttonStyle(.plain)
    }

    private func dishCard(_ dish: LocalKitchenDish) -> some View {
        let qty = cart[dish.id] ?? 0
        return HStack(spacing: 12) {
            dishThumbnail(dish)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(dish.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(dish.category)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                if !dish.ingredients.isEmpty {
                    Text("食材：\(dish.ingredients)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if !dish.notes.isEmpty {
                    Text(dish.notes)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 8) {
                Button {
                    kitchen.toggleFavorite(dishId: dish.id)
                    syncKitchenIfEnabled()
                } label: {
                    Image(systemName: dish.favorite ? "heart.fill" : "heart")
                        .font(.subheadline)
                        .foregroundStyle(dish.favorite ? Color.pink : Color.secondary)
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    if qty > 0 {
                        Button {
                            if qty <= 1 { cart.removeValue(forKey: dish.id) } else { cart[dish.id] = qty - 1 }
                        } label: {
                            Image(systemName: "minus.circle")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        Text("\(qty)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        cart[dish.id, default: 0] += 1
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .contextMenu {
            Button {
                openDishEditor(dish)
            } label: {
                Label("编辑菜品", systemImage: "pencil")
            }
            Button(role: .destructive) {
                cart.removeValue(forKey: dish.id)
                kitchen.deleteDish(id: dish.id)
                syncKitchenIfEnabled()
            } label: {
                Label("删除菜品", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func dishThumbnail(_ dish: LocalKitchenDish) -> some View {
        Button {
            previewingDish = dish
        } label: {
            if let b64 = dish.imageBase64, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                DishArtCoverView(dish: dish, size: 60, cornerRadius: 12)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看或更换\(dish.name)图片")
    }

    private func compressDishImage(_ img: UIImage) -> String? {
        let maxSide: CGFloat = 480
        let scale = min(1.0, maxSide / max(img.size.width, img.size.height))
        let sz = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        let rendered = UIGraphicsImageRenderer(size: sz).image { _ in
            img.draw(in: CGRect(origin: .zero, size: sz))
        }
        return rendered.jpegData(compressionQuality: 0.75)?.base64EncodedString()
    }

    private func exportGroceriesForDishes(_ dishes: [LocalKitchenDish]) {
        let items = KitchenShoppingListBuilder.buildGroceryItems(from: dishes)
        guard !items.isEmpty else {
            engine.showToast("所选菜品暂未填写食材，可先编辑补充")
            return
        }
        let added = engine.addGroceryItemsToReminders(items, listName: "采购清单")
        if added > 0 {
            engine.showToast("已将 \(added) 项食材加入「采购清单」提醒")
        } else {
            engine.showToast("所需食材已在「采购清单」提醒中")
        }
    }

    private var cartFloatingBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("已选 \(cartTotalCount) 道菜")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color(.systemBackground))
                Text(cartItems.map { $0.qty > 1 ? "\($0.name)×\($0.qty)" : $0.name }.joined(separator: "、"))
                    .font(.caption2)
                    .foregroundStyle(Color(.systemBackground).opacity(0.8))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                let pickedDishes = cart.keys.compactMap { id in kitchen.dishes.first(where: { $0.id == id }) }
                exportGroceriesForDishes(pickedDishes)
            } label: {
                Image(systemName: "cart.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(.systemBackground).opacity(0.9))
            }
            .accessibilityLabel("生成买菜清单")

            Button("清空") {
                cart.removeAll()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(.systemBackground).opacity(0.85))

            Button("去下单") {
                orderDay = Date()
                orderNote = ""
                showOrderSheet = true
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color(.systemBackground), in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Color.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
    }

    // MARK: - 2. Orders

    private var ordersContent: some View {
        ScrollView {
            VStack(spacing: 12) {
                if kitchen.orders.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "list.clipboard")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary)
                        Text("还没有点过餐单")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("去「点菜」选几道想吃的菜，下单后可以记录接单、做饭、开饭和餐后评价。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                } else {
                    ForEach(kitchen.orders) { order in
                        orderCard(order)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
        .refreshable {
            if hub.isLoggedIn && hub.activeFamily != nil && hub.familyKitchenSyncEnabled {
                await hub.syncFamilyKitchen(kitchen: kitchen, engine: engine)
            }
        }
    }

    private func orderCard(_ order: LocalKitchenOrder) -> some View {
        let st = order.statusEnum
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(order.day) · \(order.meal)")
                    .font(.subheadline.weight(.bold))
                if !order.orderedBy.isEmpty {
                    Text("by \(order.orderedBy)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let matched = order.items.compactMap { it in kitchen.dishes.first(where: { $0.id == it.dishId || $0.name == it.name }) }
                    exportGroceriesForDishes(matched)
                } label: {
                    Label("买菜清单", systemImage: "cart.badge.plus")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.primary)

                Text(st.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(st.badgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(st.badgeColor.opacity(0.14), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(order.items) { it in
                    HStack {
                        Text("• \(it.name)")
                            .font(.subheadline)
                        Spacer()
                        Text("×\(it.qty)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !order.note.isEmpty {
                Text("备注：\(order.note)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if order.rating > 0 || !order.chefReply.isEmpty {
                HStack(spacing: 6) {
                    if order.rating > 0 {
                        Text(String(repeating: "★", count: order.rating))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if !order.chefReply.isEmpty {
                        Text(order.chefReply)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 8) {
                if let next = st.nextStatus, let label = st.nextActionLabel {
                    Button(label) {
                        kitchen.updateOrderStatus(id: order.id, to: next)
                        engine.refreshLocalWidgetSummary()
                        syncKitchenIfEnabled()
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                }

                if st == .done || st == .ready {
                    Button(order.rating > 0 ? "修改评价" : "餐后留言") {
                        reviewingOrder = order
                        reviewReply = order.chefReply
                        reviewRating = order.rating > 0 ? order.rating : 5
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(.primary)
                }

                Spacer()

                if st == .pending || st == .accepted {
                    Button("取消", role: .destructive) {
                        kitchen.updateOrderStatus(id: order.id, to: .cancelled)
                        engine.refreshLocalWidgetSummary()
                        syncKitchenIfEnabled()
                    }
                    .font(.caption)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contextMenu {
            Button(role: .destructive) {
                kitchen.deleteOrder(id: order.id)
                engine.refreshLocalWidgetSummary()
                syncKitchenIfEnabled()
            } label: {
                Label("删除记录", systemImage: "trash")
            }
        }
    }

    // MARK: - 3. Wishes

    private var wishesContent: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("想吃什么？许个愿")
                        .font(.subheadline.weight(.bold))
                    TextField("例如：周末想吃潮汕牛肉火锅", text: $newWishTitle)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    HStack(spacing: 8) {
                        TextField("补充口味或食材备注（可选）", text: $newWishNote)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        Button("许愿") {
                            let author = hub.currentUser?.displayName ?? "我"
                            if kitchen.addWish(title: newWishTitle, note: newWishNote, author: author) != nil {
                                newWishTitle = ""
                                newWishNote = ""
                                syncKitchenIfEnabled()
                                engine.showToast("已加入许愿池")
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(InkPrimaryButtonStyle(compact: true))
                        .disabled(newWishTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                if kitchen.wishes.isEmpty {
                    Text("还没有心愿菜，在上面写下最近馋的菜吧。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 24)
                } else {
                    VStack(spacing: 0) {
                        ForEach(kitchen.wishes) { wish in
                            HStack(spacing: 10) {
                                Button {
                                    kitchen.toggleWish(id: wish.id)
                                    syncKitchenIfEnabled()
                                } label: {
                                    Image(systemName: wish.done ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(wish.done ? .green : .primary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(wish.title)
                                        .font(.subheadline.weight(.medium))
                                        .strikethrough(wish.done)
                                        .foregroundStyle(wish.done ? .secondary : .primary)
                                    let sub = [wish.author, wish.note].filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !sub.isEmpty {
                                        Text(sub).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if !wish.done {
                                    Button("上架") {
                                        _ = kitchen.upsertDish(name: wish.title, category: "家常菜", ingredients: "", notes: wish.note)
                                        kitchen.toggleWish(id: wish.id)
                                        syncKitchenIfEnabled()
                                        engine.showToast("已将「\(wish.title)」上架到菜单")
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .tint(.primary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .contextMenu {
                                Button(role: .destructive) {
                                    kitchen.deleteWish(id: wish.id)
                                    syncKitchenIfEnabled()
                                } label: {
                                    Label("删除心愿", systemImage: "trash")
                                }
                            }
                            if wish.id != kitchen.wishes.last?.id { Divider().padding(.leading, 46) }
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    // MARK: - Sheets

    private var checkoutSheet: some View {
        NavigationStack {
            Form {
                Section("用餐安排") {
                    DatePicker("用餐日期", selection: $orderDay, displayedComponents: .date)
                    Picker("餐次", selection: $orderMeal) {
                        ForEach(LocalKitchenStore.mealSlots, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField("口味备注（如少辣、晚点开饭）", text: $orderNote)
                }

                Section("已选菜品 (\(cartTotalCount) 道)") {
                    ForEach(cartItems) { it in
                        HStack {
                            Text(it.name)
                            Spacer()
                            Text("×\(it.qty)").foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button {
                        let dayStr = InkordFmt.todayString(orderDay)
                        let author = hub.currentUser?.displayName ?? "我"
                        if kitchen.placeOrder(day: dayStr, meal: orderMeal, items: cartItems, note: orderNote, orderedBy: author) != nil {
                            cart.removeAll()
                            showOrderSheet = false
                            subTab = .orders
                            engine.refreshLocalWidgetSummary()
                            syncKitchenIfEnabled()
                            engine.showToast("已下单 \(orderMeal) 餐单")
                        }
                    } label: {
                        Text("确认下单")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InkPrimaryButtonStyle())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("确认餐单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showOrderSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func openDishEditor(_ dish: LocalKitchenDish?) {
        editingDish = dish
        dishName = dish?.name ?? ""
        dishCategory = dish?.category ?? "家常菜"
        dishIngredients = dish?.ingredients ?? ""
        dishNotes = dish?.notes ?? ""
        dishFav = dish?.favorite ?? false
        dishImageBase64 = dish?.imageBase64
        dishPhotoItem = nil
        showDishEditor = true
    }

    private var dishEditorSheet: some View {
        NavigationStack {
            Form {
                Section("菜品信息") {
                    TextField("菜名（必填）", text: $dishName)
                    Picker("分类", selection: $dishCategory) {
                        ForEach(kitchen.categories, id: \.self) { c in
                            Text(c).tag(c)
                        }
                    }
                    Toggle("加入收藏", isOn: $dishFav)
                }

                Section {
                    TextField("所需食材（顿号分隔，如 番茄2个、鸡蛋3个）", text: $dishIngredients, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("完整食谱与制作步骤（支持 Markdown 标题/列表/表格）", text: $dishNotes, axis: .vertical)
                        .lineLimit(5...14)
                    Button {
                        if dishNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            dishNotes = KitchenRecipeTemplate.standardMarkdown
                        } else {
                            dishNotes += "\n\n" + KitchenRecipeTemplate.standardMarkdown
                        }
                    } label: {
                        Label("套用墨序通用食谱模版", systemImage: "doc.text")
                            .font(.caption.weight(.semibold))
                    }
                } header: {
                    Text("所需食材与完整食谱")
                }

                Section("成品封面图（本地压缩保存）") {
                    HStack(spacing: 12) {
                        if let b64 = dishImageBase64, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        PhotosPicker(selection: $dishPhotoItem, matching: .images) {
                            Label(dishImageBase64 == nil ? "从相册选一张图" : "更换封面图", systemImage: "photo")
                        }
                        .onChange(of: dishPhotoItem) { _, newItem in
                            guard let newItem else { return }
                            Task {
                                if let raw = try? await newItem.loadTransferable(type: Data.self),
                                   let uiImg = UIImage(data: raw) {
                                    let thumb = resizeThumbnail(uiImg, maxSide: 320)
                                    if let jpeg = thumb.jpegData(compressionQuality: 0.65) {
                                        await MainActor.run {
                                            dishImageBase64 = jpeg.base64EncodedString()
                                        }
                                    }
                                }
                            }
                        }
                        Spacer()
                        if dishImageBase64 != nil {
                            Button("清除", role: .destructive) { dishImageBase64 = nil }
                                .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle(editingDish == nil ? "新增菜品" : "编辑菜品")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showDishEditor = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        _ = kitchen.upsertDish(
                            id: editingDish?.id,
                            name: dishName,
                            category: dishCategory,
                            ingredients: dishIngredients,
                            notes: dishNotes,
                            favorite: dishFav,
                            imageBase64: dishImageBase64
                        )
                        showDishEditor = false
                        syncKitchenIfEnabled()
                        engine.showToast(editingDish == nil ? "已添加菜品" : "已更新菜品")
                    }
                    .disabled(dishName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func reviewSheet(_ order: LocalKitchenOrder) -> some View {
        NavigationStack {
            Form {
                Section("打分") {
                    Picker("满意度", selection: $reviewRating) {
                        ForEach(1...5, id: \.self) { star in
                            Text(String(repeating: "★", count: star)).tag(star)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("餐后留言") {
                    TextField("夸夸大厨或记录下次改进点…", text: $reviewReply, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("餐后评价")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { reviewingOrder = nil } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        kitchen.updateOrderFeedback(id: order.id, reply: reviewReply, rating: reviewRating)
                        reviewingOrder = nil
                        syncKitchenIfEnabled()
                        engine.showToast("已保存餐后评价")
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func resizeThumbnail(_ img: UIImage, maxSide: CGFloat) -> UIImage {
        let scale = min(1.0, maxSide / max(img.size.width, img.size.height))
        let sz = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        return UIGraphicsImageRenderer(size: sz).image { _ in
            img.draw(in: CGRect(origin: .zero, size: sz))
        }
    }

    private func syncKitchenIfEnabled() {
        guard hub.isLoggedIn, hub.activeFamily != nil, hub.familyKitchenSyncEnabled else { return }
        Task { await hub.syncFamilyKitchen(kitchen: kitchen, engine: engine, silent: true) }
    }
}
