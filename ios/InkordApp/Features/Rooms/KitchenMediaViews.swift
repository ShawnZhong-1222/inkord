import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - 6. Dish Vector Art Cover, Lightbox & Camera Picker

struct DishArtCoverView: View {
    let dish: LocalKitchenDish
    var size: CGFloat = 58
    var cornerRadius: CGFloat = 12

    private var style: (colors: [Color], symbol: String) {
        switch dish.category {
        case "荤菜":
            return ([Color(red: 0.90, green: 0.36, blue: 0.22), Color(red: 0.68, green: 0.18, blue: 0.14)], "flame.fill")
        case "素菜":
            return ([Color(red: 0.22, green: 0.68, blue: 0.42), Color(red: 0.12, green: 0.48, blue: 0.30)], "leaf.fill")
        case "汤羹":
            return ([Color(red: 0.94, green: 0.64, blue: 0.20), Color(red: 0.78, green: 0.42, blue: 0.12)], "cup.and.saucer.fill")
        case "主食":
            return ([Color(red: 0.84, green: 0.56, blue: 0.24), Color(red: 0.62, green: 0.36, blue: 0.14)], "takeoutbag.and.cup.and.straw.fill")
        case "甜品饮品":
            return ([Color(red: 0.86, green: 0.38, blue: 0.58), Color(red: 0.62, green: 0.20, blue: 0.44)], "birthday.cake.fill")
        case "夜宵":
            return ([Color(red: 0.34, green: 0.38, blue: 0.68), Color(red: 0.18, green: 0.20, blue: 0.42)], "moon.stars.fill")
        default:
            return ([Color(red: 0.92, green: 0.48, blue: 0.20), Color(red: 0.74, green: 0.28, blue: 0.12)], "frying.pan.fill")
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: style.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 2) {
                Image(systemName: style.symbol)
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                if size >= 52 {
                    Text(String(dish.name.prefix(2)))
                        .font(.system(size: max(9, size * 0.17), weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(StudioPixelShape())
    }
}

struct DishPhotoLightboxView: View {
    let dish: LocalKitchenDish
    let onReplacePhoto: () -> Void
    let onTakePhoto: () -> Void
    var onEditDish: () -> Void = {}
    var onAddToCart: () -> Void = {}
    var onAddGroceries: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    private var ingredientItems: [String] {
        KitchenShoppingListBuilder.buildGroceryItems(from: [dish])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Hero Photo / Vector Art Cover + Quick Photo Actions
                    VStack(spacing: 10) {
                        if let b64 = dish.imageBase64, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .frame(maxHeight: 280)
                                .clipShape(StudioPixelShape())
                        } else {
                            DishArtCoverView(dish: dish, size: 170, cornerRadius: 24)
                            Text("暂未上传实拍成品图，可直接拍照或从相册选图")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 10) {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onTakePhoto() }
                                } label: {
                                    Label("现场拍照", systemImage: "camera.fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(StudioOutlineButtonStyle())
                                .tint(.primary)
                            }

                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onReplacePhoto() }
                            } label: {
                                Label(dish.imageBase64 == nil ? "相册选图" : "更换封面图", systemImage: "photo.on.rectangle")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(StudioOutlineButtonStyle())
                            .tint(.primary)
                        }
                    }
                    .padding(14)
                    .studioTile()

                    // Title + Quick Actions Bar
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(dish.name)
                                .font(.title2.bold())
                            Text(dish.category)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.08), in: StudioPixelShape())
                            if dish.favorite {
                                Image(systemName: "heart.fill")
                                    .font(.caption)
                                    .foregroundStyle(.pink)
                            }
                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Button {
                                onAddToCart()
                                dismiss()
                            } label: {
                                Label("加入点菜", systemImage: "plus.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(InkPrimaryButtonStyle(compact: true))

                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onEditDish() }
                            } label: {
                                Label("编辑食谱", systemImage: "pencil")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(StudioOutlineButtonStyle())
                            .tint(.primary)
                        }
                    }
                    .padding(14)
                    .studioTile()

                    // Section 1: Required Ingredients
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("所需食材", systemImage: "basket.fill")
                                .font(.headline)
                            Spacer()
                            if !ingredientItems.isEmpty {
                                Button {
                                    onAddGroceries()
                                } label: {
                                    Label("加入买菜清单", systemImage: "cart.badge.plus")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(StudioOutlineButtonStyle())
                                .tint(.primary)
                            }
                        }

                        if ingredientItems.isEmpty {
                            Text("暂未填写所需食材，可点上方「编辑食谱」手动补充，或直接让「墨序 AI」帮你补全。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 7)], alignment: .leading, spacing: 7) {
                                ForEach(ingredientItems, id: \.self) { item in
                                    Text(item)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.primary.opacity(0.06), in: StudioPixelShape())
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .studioTile()

                    // Section 2: Complete Step-by-Step Recipe
                    VStack(alignment: .leading, spacing: 10) {
                        Label("完整食谱与做法", systemImage: "book.pages.fill")
                            .font(.headline)

                        let cleanNotes = dish.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        if cleanNotes.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("这道菜还没有记录完整食谱步骤。")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("你可以点上方「编辑食谱」填写，或在「AI」页直接说：帮我把「\(dish.name)」的完整食谱写进小厨房。")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        } else {
                            AgentMarkdownView(text: cleanNotes)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .studioTile()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .background(Color.studioFloor)
            .navigationTitle(dish.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct CameraImagePicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraImagePicker
        init(parent: CameraImagePicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
