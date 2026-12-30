import PDFKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// MARK: - Pure Native Local Multi-Format Knowledge Base View (MD / TXT / PDF / Word / Excel / PPT / Images)

struct WikiNativeView: View {
    @ObservedObject var wiki: LocalWikiStore
    @ObservedObject var hub: InkordHubManager
    var onToast: (String) -> Void
    var onOpenAccount: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    @Binding var pendingNewNote: Bool
    var onNotesChanged: () -> Void = {}

    @State private var selectedFolder: String = "全部"
    @State private var searchText: String = ""
    @State private var showNewNote = false
    @State private var showFileImporter = false
    @State private var showBackupImporter = false
    @State private var exportURL: URL?
    @State private var showShareExport = false
    @State private var showAddFolderAlert = false
    @State private var newFolderName = ""
    @State private var renamingFolder: String? = nil
    @State private var renameFolderInput = ""

    private var filteredNotes: [WikiNote] {
        selectedFolder == "全部"
            ? wiki.notes
            : wiki.notes.filter { $0.folder == selectedFolder }
    }

    private var searchHits: [WikiSearchHit] {
        wiki.search(query: searchText, limit: 40)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Permanently pinned slim search bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("搜索标题、格式（PDF/Word…）、标签或正文", text: $searchText)
                        .font(.footnote)
                        .textFieldStyle(.plain)
                        .submitLabel(.search)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .padding(.bottom, 4)
                .background(Color(.systemGroupedBackground))

                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    folderBar
                }

                List {
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if searchHits.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                        } else {
                            Section("匹配结果 (\(searchHits.count))") {
                                ForEach(searchHits) { hit in
                                    NavigationLink {
                                        WikiNoteDetailView(
                                            wiki: wiki,
                                            noteId: hit.note.id,
                                            initialPage: hit.matchedPages.first,
                                            initialQuery: searchText,
                                            onToast: onToast,
                                            onChanged: onNotesChanged
                                        )
                                    } label: {
                                        noteRow(hit.note, snippet: hit.snippet)
                                    }
                                }
                            }
                        }
                    } else if filteredNotes.isEmpty {
                        Section {
                            VStack(spacing: 12) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text("暂无本地笔记或文档")
                                    .font(.headline)
                                Text("支持新建 Markdown 笔记，或导入 PDF、TXT、Word、Excel、PPT、图片等任意文件，离线保存在 iPhone 本机。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                HStack(spacing: 10) {
                                    Button("＋ 新建笔记") {
                                        showNewNote = true
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .buttonStyle(InkPrimaryButtonStyle(compact: true))

                                    Button("导入文件") {
                                        showFileImporter = true
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .tint(.primary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                        }
                    } else {
                        let pinned = filteredNotes.filter(\.pinned)
                        let regular = filteredNotes.filter { !$0.pinned }

                        if !pinned.isEmpty {
                            Section("置顶") {
                                ForEach(pinned) { note in
                                    noteLink(note)
                                }
                            }
                        }

                        if !regular.isEmpty {
                            Section(pinned.isEmpty ? "全部文档与笔记 (\(regular.count))" : "文档与笔记 (\(regular.count))") {
                                ForEach(regular) { note in
                                    noteLink(note)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("知识库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onOpenAccount()
                    } label: {
                        AccountToolbarAvatar(hub: hub)
                    }
                    .accessibilityLabel("个人中心")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showNewNote = true
                        } label: {
                            Label("新建 Markdown 笔记", systemImage: "square.and.pencil")
                        }
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("存入文档（PDF / Word / Excel / PPT / TXT）", systemImage: "doc.badge.plus")
                        }
                        Divider()
                        Button {
                            newFolderName = ""
                            showAddFolderAlert = true
                        } label: {
                            Label("新建知识库分类", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新建或导入")

                    Menu {
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("导入文件（PDF/Word/Excel/PPT/TXT/MD…）", systemImage: "square.and.arrow.down")
                        }
                        Button {
                            prepareExportBackup()
                        } label: {
                            Label("导出笔记文本备份 (.json)", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            showBackupImporter = true
                        } label: {
                            Label("从备份恢复 (.json)", systemImage: "arrow.counterclockwise")
                        }
                        Divider()
                        Button {
                            wiki.reload()
                            onNotesChanged()
                            onToast("已扫描本地知识库目录（共 \(wiki.notes.count) 项）")
                        } label: {
                            Label("扫描本地文件目录", systemImage: "folder.badge.gearshape")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("备份与目录管理")

                    Button {
                        onOpenSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("全局设置")
                }
            }
            .sheet(isPresented: $showNewNote) {
                WikiNoteEditorSheet(
                    wiki: wiki,
                    existingNote: nil,
                    defaultFolder: selectedFolder == "全部" ? "日常" : selectedFolder,
                    onSaved: { saved in
                        onNotesChanged()
                        onToast("已保存「\(saved.title)」")
                    }
                )
            }
            .onAppear {
                if pendingNewNote {
                    pendingNewNote = false
                    showNewNote = true
                }
            }
            .onChange(of: pendingNewNote) { _, shouldOpen in
                if shouldOpen {
                    pendingNewNote = false
                    showNewNote = true
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    let targetFolder = selectedFolder == "全部" ? "文档资料" : selectedFolder
                    let n = wiki.importFiles(urls: urls, folder: targetFolder)
                    onNotesChanged()
                    onToast(n > 0 ? "成功存入 \(n) 个文件到知识库" : "未读取到有效文件")
                case .failure(let err):
                    onToast("导入失败：\(err.localizedDescription)")
                }
            }
            .fileImporter(
                isPresented: $showBackupImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let n = wiki.importBackupJSON(data)
                        onNotesChanged()
                        onToast(n > 0 ? "已从备份恢复 \(n) 篇笔记" : "备份格式无效")
                    }
                case .failure(let err):
                    onToast("读取备份失败：\(err.localizedDescription)")
                }
            }
            .sheet(isPresented: $showShareExport) {
                if let exportURL {
                    NavigationStack {
                        VStack(spacing: 16) {
                            Image(systemName: "externaldrive.badge.checkmark")
                                .font(.system(size: 44))
                            Text("知识库笔记备份已就绪")
                                .font(.headline)
                            Text("可保存到 iPhone「文件」App 或 iCloud Drive，随时一键恢复。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            ShareLink(item: exportURL) {
                                Label("保存或分享备份文件", systemImage: "square.and.arrow.up")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(InkPrimaryButtonStyle())
                            .padding(.top, 8)
                        }
                        .padding(24)
                        .navigationTitle("导出本地知识库")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { showShareExport = false }
                            }
                        }
                    }
                    .presentationDetents([.medium])
                }
            }
            .alert("新建知识库分类", isPresented: $showAddFolderAlert) {
                TextField("分类名称（如 芯片手册 / 工作 / 学习）", text: $newFolderName)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    if let created = wiki.addFolder(newFolderName) {
                        selectedFolder = created
                        onToast("已创建分类「\(created)」")
                    }
                }
            }
            .alert("重命名分类", isPresented: Binding(
                get: { renamingFolder != nil },
                set: { if !$0 { renamingFolder = nil } }
            )) {
                TextField("新分类名称", text: $renameFolderInput)
                Button("取消", role: .cancel) { renamingFolder = nil }
                Button("保存") {
                    if let old = renamingFolder {
                        let next = renameFolderInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !next.isEmpty && next != "全部" {
                            wiki.renameFolder(from: old, to: next)
                            if selectedFolder == old { selectedFolder = next }
                            onToast("已重命名为「\(next)」")
                        }
                    }
                    renamingFolder = nil
                }
            }
        }
    }

    private var folderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                folderChip(name: "全部", count: wiki.notes.count, isCustom: false)
                ForEach(wiki.folders, id: \.self) { folder in
                    let count = wiki.notes.filter { $0.folder == folder }.count
                    folderChip(name: folder, count: count, isCustom: true)
                }
                Button {
                    newFolderName = ""
                    showAddFolderAlert = true
                } label: {
                    Label("分类", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func folderChip(name: String, count: Int, isCustom: Bool) -> some View {
        let active = selectedFolder == name
        return Button {
            selectedFolder = name
        } label: {
            Text("\(name) \(count)")
                .font(.caption.weight(active ? .bold : .medium))
                .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    active ? Color.primary : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if isCustom {
                Button {
                    renamingFolder = name
                    renameFolderInput = name
                } label: {
                    Label("重命名分类", systemImage: "pencil")
                }
                if name != "未分类" {
                    Button(role: .destructive) {
                        wiki.deleteFolder(name)
                        if selectedFolder == name { selectedFolder = "全部" }
                        onToast("已删除分类「\(name)」（内含文件已移至未分类）")
                    } label: {
                        Label("删除分类", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func noteLink(_ note: WikiNote) -> some View {
        NavigationLink {
            WikiNoteDetailView(wiki: wiki, noteId: note.id, onToast: onToast, onChanged: onNotesChanged)
        } label: {
            noteRow(note, snippet: previewText(note))
        }
        .contextMenu {
            Menu {
                ForEach(wiki.folders, id: \.self) { folder in
                    Button {
                        wiki.moveNote(id: note.id, toFolder: folder)
                        onNotesChanged()
                        onToast("已移动到「\(folder)」")
                    } label: {
                        HStack {
                            Text(folder)
                            if note.folder == folder { Image(systemName: "checkmark") }
                        }
                    }
                }
                Divider()
                Button {
                    newFolderName = ""
                    showAddFolderAlert = true
                } label: {
                    Label("新建分类…", systemImage: "folder.badge.plus")
                }
            } label: {
                Label("移动到分类", systemImage: "folder")
            }

            Button {
                wiki.togglePin(id: note.id)
                onNotesChanged()
            } label: {
                Label(note.pinned ? "取消置顶" : "置顶", systemImage: note.pinned ? "pin.slash" : "pin")
            }

            Button(role: .destructive) {
                _ = wiki.deleteNote(id: note.id)
                onNotesChanged()
                onToast("已删除")
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                wiki.togglePin(id: note.id)
                onNotesChanged()
            } label: {
                Label(note.pinned ? "取消置顶" : "置顶", systemImage: note.pinned ? "pin.slash" : "pin")
            }
            .tint(.orange)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                _ = wiki.deleteNote(id: note.id)
                onNotesChanged()
                onToast("已删除")
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func formatColor(for ext: String) -> Color {
        switch ext {
        case "pdf": return .red
        case "doc", "docx": return .blue
        case "xls", "xlsx", "csv": return .green
        case "ppt", "pptx": return .orange
        case "png", "jpg", "jpeg", "heic", "webp": return .purple
        default: return .secondary
        }
    }

    private func noteRow(_ note: WikiNote, snippet: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: note.formatSystemImage)
                .font(.title3)
                .foregroundStyle(formatColor(for: note.resolvedExt))
                .frame(width: 30, height: 30)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if note.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Text(note.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Text(shortDate(note.updatedAt))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !snippet.isEmpty {
                    Text(snippet)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    Text(note.formatBadge)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(note.isBinaryDocument ? formatColor(for: note.resolvedExt) : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (note.isBinaryDocument ? formatColor(for: note.resolvedExt) : Color.primary).opacity(0.10),
                            in: Capsule()
                        )

                    Text(note.folder)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())

                    if !note.formattedFileSize.isEmpty && note.isBinaryDocument {
                        Text(note.formattedFileSize)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    ForEach(note.tags.prefix(2), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func previewText(_ note: WikiNote) -> String {
        if note.isBinaryDocument {
            if !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return note.content
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .prefix(2)
                    .joined(separator: " ")
            }
            return "点击使用苹果 QuickLook 原生预览 · \(note.fileName)"
        }
        return note.content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .prefix(2)
            .joined(separator: " ")
    }

    private func shortDate(_ ms: Int64) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        return String(InkordFmt.todayString(d).dropFirst(5))
    }

    private func prepareExportBackup() {
        guard let data = wiki.exportBackupJSON() else {
            onToast("生成备份失败")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkord-wiki-backup-\(InkordFmt.todayString()).json")
        do {
            try data.write(to: url, options: .atomic)
            exportURL = url
            showShareExport = true
        } catch {
            onToast("写入临时备份失败")
        }
    }
}

// MARK: - Inline Native Document Viewers (PDFKit Direct Reader + WebKit Office/Image Reader + QuickLook)

private struct InlinePDFDocumentView: UIViewRepresentable {
    let url: URL
    let targetPage: Int?
    let searchQuery: String

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.usePageViewController(false)
        view.backgroundColor = UIColor.systemGroupedBackground
        if let doc = PDFDocument(url: url) {
            view.document = doc
            applyNavigation(in: view, doc: doc)
        }
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        guard let doc = uiView.document else { return }
        applyNavigation(in: uiView, doc: doc)
    }

    private func applyNavigation(in view: PDFView, doc: PDFDocument) {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let matches = doc.findString(q, withOptions: [.caseInsensitive])
            view.highlightedSelections = Array(matches.prefix(40))
            if let first = matches.first, targetPage == nil {
                view.go(to: first)
                return
            }
        } else {
            view.highlightedSelections = nil
        }
        if let p = targetPage, p >= 1, p <= doc.pageCount, let page = doc.page(at: p - 1) {
            view.go(to: page)
        }
    }
}

private struct InlineQuickLookView: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        if context.coordinator.url != url {
            context.coordinator.url = url
            uiViewController.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

private struct InlineWebDocumentView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.isOpaque = false
        web.backgroundColor = UIColor.systemGroupedBackground
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct QuickLookPreviewSheet: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

// MARK: - Note / Document Detail View (Direct Inline Body for PDF, Office, Images, TXT & Markdown)

struct WikiNoteDetailView: View {
    @ObservedObject var wiki: LocalWikiStore
    let noteId: String
    var initialPage: Int? = nil
    var initialQuery: String = ""
    var onToast: (String) -> Void
    var onChanged: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var showEditor = false
    @State private var showQuickLook = false
    @State private var showDeleteConfirm = false
    @State private var binaryReaderMode: Int = 0 // 0=原版 QuickLook, 1=手机精排阅读
    @State private var pdfSearchText: String = ""
    @State private var pdfJumpPage: Int? = nil
    @State private var pdfSearchHits: [PDFPageMatch] = []
    @State private var totalPDFPages: Int = 0

    private var note: WikiNote? {
        wiki.notes.first(where: { $0.id == noteId })
    }

    var body: some View {
        Group {
            if let note {
                let fileURL = wiki.fileURL(for: note)
                Group {
                    if note.resolvedExt == "pdf" {
                        // Direct inline full-screen PDF reader + instant in-document keyword search!
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    TextField("在全文 \(totalPDFPages > 0 ? "\(totalPDFPages) 页" : "PDF") 中搜索关键词", text: $pdfSearchText)
                                        .font(.caption)
                                        .textFieldStyle(.plain)
                                        .onSubmit { runPDFSearch(note: note) }
                                    if !pdfSearchText.isEmpty {
                                        Button {
                                            pdfSearchText = ""
                                            pdfSearchHits = []
                                            pdfJumpPage = nil
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                                Button("搜索") {
                                    runPDFSearch(note: note)
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(InkPrimaryButtonStyle(compact: true))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.systemGroupedBackground))

                            if !pdfSearchHits.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        Text("命中 \(pdfSearchHits.count) 页：")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        ForEach(pdfSearchHits, id: \.pageNumber) { hit in
                                            Button("第 \(hit.pageNumber) 页") {
                                                pdfJumpPage = hit.pageNumber
                                            }
                                            .font(.caption2.weight(pdfJumpPage == hit.pageNumber ? .bold : .semibold))
                                            .foregroundStyle(pdfJumpPage == hit.pageNumber ? Color(.systemBackground) : Color.primary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(pdfJumpPage == hit.pageNumber ? Color.primary : Color(.secondarySystemGroupedBackground), in: Capsule())
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 6)
                                }
                                .background(Color(.systemGroupedBackground))
                            }

                            InlinePDFDocumentView(
                                url: fileURL,
                                targetPage: pdfJumpPage ?? initialPage,
                                searchQuery: pdfSearchText
                            )
                        }
                        .onAppear {
                            totalPDFPages = wiki.pdfPageCount(note: note)
                            if !initialQuery.isEmpty && pdfSearchText.isEmpty {
                                pdfSearchText = initialQuery
                                runPDFSearch(note: note)
                            }
                            if let p = initialPage {
                                pdfJumpPage = p
                            }
                        }
                    } else if note.isBinaryDocument {
                        let hasExtractedText = !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        let isImageDoc = ["png", "jpg", "jpeg", "heic", "webp", "gif"].contains(note.resolvedExt)
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Text(note.formatBadge)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                                Text(note.folder)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if !note.formattedFileSize.isEmpty {
                                    Text("· \(note.formattedFileSize)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if hasExtractedText && !isImageDoc {
                                    Picker("模式", selection: $binaryReaderMode) {
                                        Text("原版").tag(0)
                                        Text("阅读").tag(1)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 108)
                                    .controlSize(.mini)
                                }
                                Button("全屏") {
                                    showQuickLook = true
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .tint(.primary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color(.systemGroupedBackground))

                            if binaryReaderMode == 1 && hasExtractedText && !isImageDoc {
                                ScrollView {
                                    MarkdownDocumentView(content: note.content) { _ in }
                                        .padding(14)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                }
                                .background(Color(.systemGroupedBackground))
                            } else if isImageDoc, let img = UIImage(contentsOfFile: fileURL.path) {
                                ScrollView([.horizontal, .vertical]) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: .infinity)
                                        .padding(12)
                                }
                                .background(Color(.systemGroupedBackground))
                            } else {
                                // Native Apple QuickLook inline renderer (proper Word/Excel/PPT pagination, typography & diagrams)
                                InlineQuickLookView(url: fileURL)
                            }
                        }
                    } else {
                        // Structured Markdown / TXT Body
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 8) {
                                        Image(systemName: note.formatSystemImage)
                                            .font(.title3)
                                            .foregroundStyle(.secondary)
                                        Text(note.title)
                                            .font(.title3.bold())
                                    }
                                    HStack(spacing: 8) {
                                        Text(note.formatBadge)
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.08), in: Capsule())
                                        Label(note.folder, systemImage: "folder")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text("· \(note.content.count) 字")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(InkordFmt.todayString(Date(timeIntervalSince1970: Double(note.updatedAt) / 1000.0)))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    if !note.tags.isEmpty {
                                        HStack(spacing: 6) {
                                            ForEach(note.tags, id: \.self) { tag in
                                                Text("#\(tag)")
                                                    .font(.caption2.weight(.medium))
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3)
                                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                            }
                                        }
                                    }
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                                MarkdownDocumentView(content: note.content) { lineIdx in
                                    wiki.toggleChecklistLine(noteId: note.id, lineIndex: lineIdx)
                                    onChanged()
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .background(Color(.systemGroupedBackground))
                    }
                }
                .navigationTitle(note.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .tabBar)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button(note.isBinaryDocument ? "信息" : "编辑") {
                            showEditor = true
                        }
                        .font(.subheadline.weight(.semibold))

                        Menu {
                            if note.isBinaryDocument {
                                Button {
                                    showQuickLook = true
                                } label: {
                                    Label("QuickLook 全屏预览", systemImage: "arrow.up.left.and.arrow.down.right")
                                }
                            }
                            Menu {
                                ForEach(wiki.folders, id: \.self) { folder in
                                    Button {
                                        wiki.moveNote(id: note.id, toFolder: folder)
                                        onChanged()
                                        onToast("已移动到「\(folder)」")
                                    } label: {
                                        HStack {
                                            Text(folder)
                                            if note.folder == folder { Image(systemName: "checkmark") }
                                        }
                                    }
                                }
                            } label: {
                                Label("移动到分类", systemImage: "folder")
                            }
                            Button {
                                wiki.togglePin(id: note.id)
                                onChanged()
                            } label: {
                                Label(note.pinned ? "取消置顶" : "置顶", systemImage: note.pinned ? "pin.slash" : "pin")
                            }
                            ShareLink(item: fileURL) {
                                Label("分享原文件", systemImage: "square.and.arrow.up")
                            }
                            Divider()
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label("删除文件", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .sheet(isPresented: $showQuickLook) {
                    QuickLookPreviewSheet(url: fileURL)
                        .ignoresSafeArea()
                }
                .sheet(isPresented: $showEditor) {
                    WikiNoteEditorSheet(
                        wiki: wiki,
                        existingNote: note,
                        defaultFolder: note.folder,
                        onSaved: { _ in
                            onChanged()
                            onToast("已保存更改")
                        }
                    )
                }
                .alert("确认删除此文件？", isPresented: $showDeleteConfirm) {
                    Button("取消", role: .cancel) {}
                    Button("删除", role: .destructive) {
                        _ = wiki.deleteNote(id: note.id)
                        onChanged()
                        onToast("已删除")
                        dismiss()
                    }
                } message: {
                    Text("本地文件将被移除，无法撤销。")
                }
            } else {
                ContentUnavailableView("文件不存在或已删除", systemImage: "doc.questionmark")
            }
        }
    }

    private func runPDFSearch(note: WikiNote) {
        let q = pdfSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            pdfSearchHits = []
            return
        }
        let hits = wiki.searchFullPDF(note: note, query: q, maxHits: 12)
        pdfSearchHits = hits
        if let first = hits.first {
            pdfJumpPage = first.pageNumber
        } else {
            onToast("全文未搜索到「\(q)」")
        }
    }
}

// MARK: - Lightweight Native Markdown Renderer

private struct MarkdownDocumentView: View {
    let content: String
    let onToggleCheckbox: (Int) -> Void

    private enum Block {
        case heading(level: Int, text: String)
        case checklist(lineIndex: Int, checked: Bool, text: String)
        case bullet(text: String)
        case quote(text: String)
        case codeBlock(String)
        case divider
        case paragraph(String)
    }

    var body: some View {
        let blocks = parseBlocks(content)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                render(block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func render(_ block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            inlineText(text)
                .font(level == 1 ? .title3.bold() : (level == 2 ? .headline : .subheadline.bold()))
                .padding(.top, level == 1 ? 6 : 4)
        case .checklist(let idx, let checked, let text):
            Button {
                onToggleCheckbox(idx)
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.subheadline)
                        .foregroundStyle(checked ? Color.secondary : Color.primary)
                        .padding(.top, 2)
                    inlineText(text)
                        .font(.subheadline)
                        .strikethrough(checked)
                        .foregroundStyle(checked ? Color.secondary : Color.primary)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("•")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                inlineText(text)
                    .font(.subheadline)
            }
        case .quote(let text):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 3)
                inlineText(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        case .codeBlock(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        case .divider:
            Divider().padding(.vertical, 4)
        case .paragraph(let text):
            inlineText(text)
                .font(.subheadline)
                .lineSpacing(3)
        }
    }

    private func inlineText(_ raw: String) -> Text {
        if let attr = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attr)
        }
        return Text(raw)
    }

    private func parseBlocks(_ raw: String) -> [Block] {
        let lines = raw.components(separatedBy: "\n")
        var blocks: [Block] = []
        var inCode = false
        var codeLines: [String] = []

        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    blocks.append(.codeBlock(codeLines.joined(separator: "\n")))
                    codeLines = []
                    inCode = false
                } else {
                    inCode = true
                }
                continue
            }
            if inCode {
                codeLines.append(line)
                continue
            }
            if trimmed.isEmpty { continue }
            if trimmed == "---" || trimmed == "***" {
                blocks.append(.divider)
            } else if trimmed.hasPrefix("### ") {
                blocks.append(.heading(level: 3, text: String(trimmed.dropFirst(4))))
            } else if trimmed.hasPrefix("## ") {
                blocks.append(.heading(level: 2, text: String(trimmed.dropFirst(3))))
            } else if trimmed.hasPrefix("# ") {
                blocks.append(.heading(level: 1, text: String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("- [ ] ") {
                blocks.append(.checklist(lineIndex: i, checked: false, text: String(trimmed.dropFirst(6))))
            } else if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
                blocks.append(.checklist(lineIndex: i, checked: true, text: String(trimmed.dropFirst(6))))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                blocks.append(.bullet(text: String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("> ") {
                blocks.append(.quote(text: String(trimmed.dropFirst(2))))
            } else {
                blocks.append(.paragraph(line))
            }
        }
        if inCode && !codeLines.isEmpty {
            blocks.append(.codeBlock(codeLines.joined(separator: "\n")))
        }
        return blocks
    }
}

// MARK: - Markdown / Attachment Metadata Editor Sheet

struct WikiNoteEditorSheet: View {
    @ObservedObject var wiki: LocalWikiStore
    let existingNote: WikiNote?
    let defaultFolder: String
    var onSaved: (WikiNote) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var folder: String
    @State private var tagsText: String
    @State private var content: String
    @State private var pinned: Bool

    private var isBinary: Bool { existingNote?.isBinaryDocument == true }

    init(wiki: LocalWikiStore, existingNote: WikiNote?, defaultFolder: String, onSaved: @escaping (WikiNote) -> Void) {
        self.wiki = wiki
        self.existingNote = existingNote
        self.defaultFolder = defaultFolder
        self.onSaved = onSaved
        _title = State(initialValue: existingNote?.title ?? "")
        _folder = State(initialValue: existingNote?.folder ?? defaultFolder)
        _tagsText = State(initialValue: existingNote?.tags.joined(separator: ", ") ?? "")
        _content = State(initialValue: existingNote?.content ?? "")
        _pinned = State(initialValue: existingNote?.pinned ?? false)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    TextField(isBinary ? "文档标题" : "笔记标题", text: $title)
                        .font(.headline)
                        .padding(10)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        TextField("文件夹（如 日常 / 文档资料）", text: $folder)
                            .font(.caption)
                            .padding(8)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                        TextField("标签（逗号分隔）", text: $tagsText)
                            .font(.caption)
                            .padding(8)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !isBinary {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                insertChip("# 标题", "\n# ")
                                insertChip("## 小节", "\n## ")
                                insertChip("粗体", "**内容**")
                                insertChip("列表", "\n- ")
                                insertChip("待办", "\n- [ ] ")
                                insertChip("引用", "\n> ")
                                insertChip("代码", "\n```\n\n```\n")
                                insertChip("分割线", "\n---\n")
                            }
                        }
                    } else {
                        Text("下方可补充文档备注/摘要（不影响原始 \(existingNote?.formatBadge ?? "文档") 文件，方便搜索和 AI 检索）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))

                TextEditor(text: $content)
                    .font(.system(.body, design: .default))
                    .padding(.horizontal, 10)
                    .scrollContentBackground(.hidden)
                    .background(Color(.systemBackground))
            }
            .navigationTitle(existingNote == nil ? "新建本地笔记" : (isBinary ? "编辑文档信息" : "编辑笔记"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let parsedTags = tagsText
                            .replacingOccurrences(of: "，", with: ",")
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? LocalWikiDisk.inferTitle(from: content, fallbackFileName: "随手记")
                            : title
                        let saved = wiki.upsertNote(
                            id: existingNote?.id,
                            title: finalTitle,
                            folder: folder,
                            tags: parsedTags,
                            content: content,
                            pinned: pinned
                        )
                        onSaved(saved)
                        dismiss()
                    }
                    .font(.headline)
                }
            }
        }
    }

    private func insertChip(_ label: String, _ snippet: String) -> some View {
        Button(label) {
            content += snippet
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
        .buttonStyle(.plain)
    }
}
