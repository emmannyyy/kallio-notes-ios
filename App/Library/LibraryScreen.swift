import Combine
import SwiftUI
import XoppSync

/// Documents, folders, search, and the local-only badge. Replaces the plain grid.
struct LibraryScreen: View {
    var model: AppModel
    var cloudChrome: LibraryCloudChrome?
    var onSettings: () -> Void = {}
    @State private var store = LibraryStore.shared
    @State private var cloud = CloudSession.shared
    @State private var sidebarOpen = false
    @State private var showImportXournal = false
    @State private var showPhotosSheet = false
    @State private var showBlankSheet = false
    @State private var newFolder = false
    @State private var folderName = ""
    @State private var moving: [String] = []
    @State private var coverRefresh = 0
    @State private var renamingNotebook: NotebookMeta?
    @State private var notebookTitle = ""
    @State private var renamingFolder: FolderMeta?
    @State private var pendingDelete: (ids: [String], title: String)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let collapsed = proxy.size.width < 1100 || (proxy.size.height > proxy.size.width && proxy.size.width < 1400)
            HStack(spacing: 0) {
                if !collapsed || sidebarOpen {
                    LibrarySidebar(store: store, scheme: scheme, collapsible: collapsed, onSettings: onSettings) {
                        sidebarOpen = false
                    }
                    .overlay(alignment: .trailing) { Rectangle().fill(LibraryPalette.line(scheme)).frame(width: 1) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    topBar(collapsed: collapsed, width: proxy.size.width)
                    notices
                    ScrollView {
                        content
                            .padding(.horizontal, 16)
                            .padding(.bottom, 24)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background(LibraryPalette.background(scheme))
            .overlay {
                if showImportXournal {
                    ImportXournalDialog(
                        onChoose: {
                            showImportXournal = false
                            model.importXournalFilesPicker()
                        },
                        onCancel: {
                            showImportXournal = false
                        },
                        onDropFiles: { providers in
                            showImportXournal = false
                            return model.receiveDrop(providers)
                        }
                    )
                }
                if showPhotosSheet {
                    FromPhotosSheet(
                        onChoosePhotos: {
                            showPhotosSheet = false
                            model.newFromPhotos()
                        },
                        onScanCamera: {
                            showPhotosSheet = false
                            model.newFromCameraScan()
                        },
                        onCancel: {
                            showPhotosSheet = false
                        }
                    )
                }
            }
        }
        .onAppear {
            DispatchQueue.main.async { store.reload() }
        }
        .onChange(of: model.notebooks.count) { _, _ in store.reload() }
        .onChange(of: model.libraryEpoch) { _, _ in store.reload() }
        .onReceive(NotificationCenter.default.publisher(for: .xournalCoverUpdated)) { _ in
            coverRefresh += 1
        }
        .sheet(isPresented: $showBlankSheet) {
            BlankNotebookSheet(
                onCreate: { style, orientation in
                    showBlankSheet = false
                    model.newBlank(style: style, orientation: orientation)
                },
                onCancel: { showBlankSheet = false }
            )
        }
        .sheet(isPresented: $newFolder) {
            newFolderSheet
        }
        .sheet(isPresented: Binding(get: { !moving.isEmpty }, set: { if !$0 { moving = [] } })) {
            MoveDialog(folders: store.folders, onMove: { destination in
                store.moveNotebooks(moving, to: destination)
                moving = []
            }, onCancel: { moving = [] })
        }
        .sheet(item: $renamingNotebook) { note in
            renameSheet(title: "Rename notebook", name: $notebookTitle) {
                store.rename(note.id, title: notebookTitle)
            }
        }
        .sheet(item: $renamingFolder) { folder in
            renameSheet(title: "Rename folder", name: $folderName) {
                store.renameFolder(folder.id, name: folderName)
            }
        }
        .confirmationDialog(
            "Delete “\(pendingDelete?.title ?? "this notebook")” forever?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete forever", role: .destructive) {
                if let ids = pendingDelete?.ids { store.deleteForever(ids) }
                pendingDelete = nil
            }
            .accessibilityIdentifier("confirm-delete-forever")
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private func folderCard(_ folder: FolderMeta) -> some View {
        FolderCard(
            folder: folder,
            count: folderItemCount(folderId: folder.id, folders: store.folders, notebooks: store.notebooks),
            scheme: scheme,
            onOpen: { store.openFolder(folder.id) },
            onRename: {
                folderName = folder.name
                renamingFolder = folder
            },
            onDelete: { store.deleteFolder(folder.id) },
            onRecolor: { store.recolorFolder(folder.id, color: $0) },
            onDropNotebooks: { store.moveNotebooks($0, to: folder.id) }
        )
    }

    private var newMenu: some View {
        Menu {
            Button("Notebook from a PDF") { model.newFromPDF() }
                .accessibilityIdentifier("new-from-pdf")
            Button("Blank notebook") { showBlankSheet = true }
                .accessibilityIdentifier("new-blank")
            Button("Whiteboard") { model.newWhiteboard() }
                .accessibilityIdentifier("new-whiteboard")
            Button("From photos") { showPhotosSheet = true }
                .accessibilityIdentifier("new-from-photos")
            Divider()
            Button("New folder") {
                folderName = ""
                newFolder = true
            }
            .accessibilityIdentifier("new-folder")
        } label: {
            HStack(spacing: 4) {
                KallioGlyph(icon: .plus, size: 16)
                Text("New").font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(LibraryPalette.accent(scheme)))
            .contentShape(Capsule())
        }
        .accessibilityLabel("New")
        .accessibilityIdentifier("new-notebook")
    }

    private var moreMenu: some View {
        Menu {
            Button("Import from Xournal++") {
                showImportXournal = true
            }
            .accessibilityIdentifier("import-xournalpp")
        } label: {
            pill { KallioGlyph(icon: .more, size: 18) }
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("library-more")
    }

    /// Outlined 36 pt pill (44 pt hit area) used for the header's secondary controls.
    private func pill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .foregroundStyle(LibraryPalette.text(scheme))
            .padding(.horizontal, 10)
            .frame(minWidth: 36, minHeight: 36)
            .background(Capsule().fill(LibraryPalette.card(scheme)))
            .overlay(Capsule().strokeBorder(LibraryPalette.line(scheme), lineWidth: 1))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    /// One row (UI_SPEC §7): sidebar toggle | title | search | sort | grid/list | Select | + New | More |
    /// account. Narrow widths (phone, Split View) move the search field to its own row.
    private func topBar(collapsed: Bool, width: CGFloat) -> some View {
        let narrow = width < 700
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if collapsed {
                    Button { sidebarOpen.toggle() } label: {
                        KallioGlyph(icon: .sidebar, size: 20)
                            .foregroundStyle(LibraryPalette.text(scheme))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sidebarOpen ? "Hide sidebar" : "Show sidebar")
                    .accessibilityIdentifier("sidebar-toggle")
                }
                crumbs
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if !narrow { searchField.frame(minWidth: 120, idealWidth: 220, maxWidth: 240) }
                if store.selecting, !store.selection.isEmpty {
                    bulkActions
                } else {
                    sortMenu
                    viewToggle
                }
                Button { toggleSelecting() } label: {
                    pill { Text(store.selecting ? "Done" : "Select").font(.subheadline.weight(.medium)) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.selecting ? "Done" : "Select")
                newMenu
                moreMenu
                accountControl
                if !model.tabs.isEmpty {
                    Button { model.returnToEditor() } label: {
                        pill {
                            HStack(spacing: 4) {
                                KallioGlyph(icon: .tabs, size: 18)
                                if model.tabs.count > 1 {
                                    Text("\(model.tabs.count)").font(.subheadline.weight(.semibold))
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.tabs.count == 1 ? "Open tab" : "Open tabs (\(model.tabs.count))")
                    .accessibilityIdentifier("return-to-editor")
                }
                if collapsed && !sidebarOpen {
                    Button { onSettings() } label: {
                        KallioGlyph(icon: .settings, size: 20)
                            .foregroundStyle(LibraryPalette.text(scheme))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("open-settings")
                }
                if ProcessInfo.processInfo.arguments.contains("-xwAccountSwitch") {
                    Button("Switch account") {
                        model.applyAccount("dddddddd-dddd-4ddd-8ddd-dddddddddddd")
                    }
                    .accessibilityIdentifier("switch-preview-account")
                }
            }
            if narrow { searchField }
        }
        .padding(.horizontal, collapsed ? 8 : 16)
        .padding(.top, 10)
    }

    private func toggleSelecting() {
        store.selecting.toggle()
        store.selection.removeAll()
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            KallioGlyph(icon: .search, size: 16)
                .foregroundStyle(LibraryPalette.muted(scheme))
            TextField("Search", text: Binding(get: { store.query }, set: { store.query = $0 }))
                .textFieldStyle(.plain)
                .accessibilityLabel("Search")
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Capsule().fill(LibraryPalette.card(scheme)))
        .overlay(Capsule().strokeBorder(LibraryPalette.line(scheme), lineWidth: 1))
    }

    private var sortMenu: some View {
        Menu {
            Button("Date modified") { store.sort = .modified }
            Button("Name") { store.sort = .name }
            Button("Date created") { store.sort = .created }
        } label: {
            pill { KallioGlyph(icon: .sort, size: 18) }
        }
        .accessibilityLabel("Sort")
        .accessibilityIdentifier("sort-menu")
    }

    private var viewToggle: some View {
        Button {
            store.setView(store.viewMode == .grid ? .list : .grid)
        } label: {
            pill { KallioGlyph(icon: store.viewMode == .grid ? .list : .grid, size: 18) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.viewMode == .grid ? "List view" : "Grid view")
    }

    private var bulkActions: some View {
        HStack(spacing: 6) {
            Button { store.setStarred(Array(store.selection), true) } label: {
                pill { KallioGlyph(icon: .star, size: 18) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Star")
            .accessibilityIdentifier("bulk-star")
            Button { moving = Array(store.selection) } label: {
                pill { Text("Move").font(.subheadline.weight(.medium)) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Move")
            .accessibilityIdentifier("bulk-move")
            Button { store.trash(Array(store.selection)) } label: {
                pill { KallioGlyph(icon: .trash, size: 18) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Trash")
            .accessibilityIdentifier("bulk-trash")
        }
    }

    /// Signed out: a compact Sign in button. Signed in: the cloud status chip. Sign out lives in Settings.
    @ViewBuilder
    private var accountControl: some View {
        if cloudChrome?.showSignIn == true {
            Button { cloudChrome?.onSignIn() } label: {
                pill {
                    HStack(spacing: 4) {
                        KallioGlyph(icon: .cloud, size: 18)
                        Text("Sign in").font(.subheadline.weight(.medium))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sign in with Google")
            .accessibilityIdentifier("sign-in-google")
        } else {
            CloudStatusChip(label: cloud.label, title: cloud.title, tappable: cloud.tappable) {
                cloud.saveToCloud()
            }
        }
    }

    private var crumbs: some View {
        HStack(spacing: 4) {
            ForEach(Array(store.crumbs.enumerated()), id: \.offset) { index, crumb in
                if index > 0 {
                    Text("›").foregroundStyle(LibraryPalette.muted(scheme))
                }
                Button(crumb.name) { store.openCrumb(crumb.id) }
                    .buttonStyle(.plain)
                    .foregroundStyle(LibraryPalette.text(scheme))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Breadcrumb")
    }

    @ViewBuilder
    private var notices: some View {
        if let unavailable = cloudChrome?.unavailable {
            VStack(alignment: .leading, spacing: 8) {
                Text(unavailable)
                if let notice = cloudChrome?.notice { Text(notice) }
                Button("Retry") { cloudChrome?.onRetry() }
                    .accessibilityIdentifier("access-retry")
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("access-unavailable")
        } else if let notice = cloudChrome?.notice {
            Text(notice).padding(.horizontal, 16)
        }
        if let status = store.status, !status.isEmpty {
            Text(status)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("library-status")
        }
    }

    @ViewBuilder
    private var content: some View {
        let folders = store.shownFolders
        let notes = store.shownNotebooks
        if store.viewMode == .grid {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 16)], spacing: 16) {
                ForEach(folders, id: \.id) { folder in
                    folderCard(folder)
                }
                ForEach(notes, id: \.id) { note in
                    card(note)
                }
            }
            .accessibilityIdentifier("library-grid")
        } else {
            LazyVStack(spacing: 8) {
                ForEach(folders, id: \.id) { folder in
                    folderCard(folder)
                }
                ForEach(notes, id: \.id) { note in
                    card(note)
                }
            }
            .accessibilityIdentifier("library-list")
        }
        if folders.isEmpty && notes.isEmpty {
            Text(emptyCopy)
                .foregroundStyle(LibraryPalette.muted(scheme))
                .padding(.top, 24)
                .accessibilityIdentifier("library-empty")
        }
    }

    private var emptyCopy: String {
        if store.section == .trash { return "Trash is empty." }
        if !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No documents match."
        }
        return "Nothing here yet."
    }

    private func card(_ note: NotebookMeta) -> some View {
        NotebookCard(
            notebook: note,
            layout: store.viewMode,
            scheme: scheme,
            refresh: coverRefresh,
            selected: store.selection.contains(note.id),
            onOpen: {
                if note.trashedAt != nil { return }
                if store.selecting {
                    if store.selection.contains(note.id) { store.selection.remove(note.id) }
                    else { store.selection.insert(note.id) }
                } else {
                    model.open(note.id)
                }
            },
            onStar: { store.setStarred([note.id], !note.starred) },
            onMove: { moving = [note.id] },
            onTrash: {
                if note.trashedAt == nil { store.trash([note.id]) }
                else { pendingDelete = ([note.id], note.title) }
            },
            onRestore: { store.restore([note.id]) },
            onRename: {
                notebookTitle = note.title
                renamingNotebook = note
            },
            onDuplicate: { store.duplicate(note.id) },
            onSaveCopy: { store.saveCopy(note.id) }
        )
    }

    private func renameSheet(title: String, name: Binding<String>, save: @escaping () -> Void) -> some View {
        NavigationStack {
            Form {
                TextField("Name", text: name)
                    .accessibilityLabel("Name")
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        renamingNotebook = nil
                        renamingFolder = nil
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        renamingNotebook = nil
                        renamingFolder = nil
                    }
                }
            }
        }
    }

    private var newFolderSheet: some View {
        NavigationStack {
            Form {
                TextField("Folder name", text: $folderName)
                    .accessibilityLabel("Folder name")
            }
            .navigationTitle("New folder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { newFolder = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        store.createFolder(name: folderName)
                        newFolder = false
                    }
                }
            }
        }
        .accessibilityLabel("New folder")
    }
}
