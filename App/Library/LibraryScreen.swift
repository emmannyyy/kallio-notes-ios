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
                    LibrarySidebar(store: store, scheme: scheme) {
                        sidebarOpen = false
                    }
                    .overlay(alignment: .trailing) { Rectangle().fill(LibraryPalette.line(scheme)).frame(width: 1) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    topBar(collapsed: collapsed)
                    createRow
                    LandingView(model: model, cloud: cloudChrome)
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

    private var createRow: some View {
        HStack(spacing: 12) {
            Menu {
                Button("Notebook from a PDF") { model.newFromPDF() }
                    .accessibilityIdentifier("new-from-pdf")
                Button("Blank notebook") { showBlankSheet = true }
                    .accessibilityIdentifier("new-blank")
                Button("Whiteboard") { model.newWhiteboard() }
                    .accessibilityIdentifier("new-whiteboard")
                Button("Notebook from photos") { showPhotosSheet = true }
                    .accessibilityIdentifier("new-from-photos")
                Divider()
                Button("New folder") {
                    folderName = ""
                    newFolder = true
                }
                .accessibilityIdentifier("new-folder")
            } label: {
                Label("New", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("new-notebook")
            Menu {
                Button("Import from Xournal++") {
                    showImportXournal = true
                }
                .accessibilityIdentifier("import-xournalpp")
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("library-more")
        }
        .padding(.horizontal, 16)
    }

    private func topBar(collapsed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if collapsed {
                    Button("Show sidebar") { sidebarOpen = true }
                        .accessibilityLabel("Show sidebar")
                }
                crumbs
                Spacer()
                if !model.tabs.isEmpty {
                    Button {
                        model.returnToEditor()
                    } label: {
                        Label(
                            model.tabs.count == 1 ? "Open tab" : "Open tabs (\(model.tabs.count))",
                            systemImage: "rectangle.stack"
                        )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("return-to-editor")
                }
                Button("Settings") { onSettings() }
                    .accessibilityIdentifier("open-settings")
                CloudStatusChip(label: cloud.label, title: cloud.title, tappable: cloud.tappable) {
                    cloud.saveToCloud()
                }
            }
            HStack(spacing: 8) {
                TextField("Search", text: Binding(get: { store.query }, set: { store.query = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Search")
                Menu("Sort") {
                    Button("Modified") { store.sort = .modified }
                    Button("Name") { store.sort = .name }
                    Button("Created") { store.sort = .created }
                }
                .accessibilityIdentifier("sort-menu")
                Button(store.viewMode == .grid ? "List view" : "Grid view") {
                    store.setView(store.viewMode == .grid ? .list : .grid)
                }
                .accessibilityLabel(store.viewMode == .grid ? "List view" : "Grid view")
                Button(store.selecting ? "Done" : "Select") {
                    store.selecting.toggle()
                    store.selection.removeAll()
                }
                if store.selecting, !store.selection.isEmpty {
                    Button("Star") { store.setStarred(Array(store.selection), true) }
                        .accessibilityIdentifier("bulk-star")
                    Button("Move") { moving = Array(store.selection) }
                        .accessibilityIdentifier("bulk-move")
                    Button("Trash") { store.trash(Array(store.selection)) }
                        .accessibilityIdentifier("bulk-trash")
                }
                if ProcessInfo.processInfo.arguments.contains("-xwAccountSwitch") {
                    Button("Switch account") {
                        model.applyAccount("dddddddd-dddd-4ddd-8ddd-dddddddddddd")
                    }
                    .accessibilityIdentifier("switch-preview-account")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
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
