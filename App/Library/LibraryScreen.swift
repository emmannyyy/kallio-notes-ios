import Combine
import SwiftUI
import XoppSync

/// Documents, folders, search, and the local-only badge. Replaces the plain grid.
struct LibraryScreen: View {
    var model: AppModel
    var cloudChrome: LibraryCloudChrome?
    @State private var store = LibraryStore.shared
    @State private var cloud = CloudSession.shared
    @State private var sidebarOpen = false
    @State private var newFolder = false
    @State private var folderName = ""
    @State private var moving: [String] = []
    @State private var coverRefresh = 0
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
        }
        .onAppear { store.reload() }
        .onChange(of: model.notebooks.count) { _, _ in store.reload() }
        .onReceive(NotificationCenter.default.publisher(for: .xournalCoverUpdated)) { _ in
            coverRefresh += 1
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
    }

    private var createRow: some View {
        HStack(spacing: 12) {
            Button("New blank") { model.newBlank() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("new-blank")
            Button("New from PDF") { model.newFromPDF() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("new-from-pdf")
            Button("Import") { model.importFile() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("import-xopp")
            Menu("New") {
                Button("New folder") {
                    folderName = ""
                    newFolder = true
                }
            }
            .accessibilityIdentifier("new-menu")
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
                CloudStatusChip(label: cloud.label, title: cloud.title, tappable: cloud.tappable) {
                    cloud.saveToCloud()
                }
            }
            HStack(spacing: 8) {
                TextField("Search", text: Binding(get: { store.query }, set: { store.query = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Search")
                Button(store.viewMode == .grid ? "List view" : "Grid view") {
                    store.setView(store.viewMode == .grid ? .list : .grid)
                }
                .accessibilityLabel(store.viewMode == .grid ? "List view" : "Grid view")
                Button(store.selecting ? "Done" : "Select") {
                    store.selecting.toggle()
                    store.selection.removeAll()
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
    }

    @ViewBuilder
    private var content: some View {
        let folders = store.shownFolders
        let notes = store.shownNotebooks
        if store.viewMode == .grid {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 16)], spacing: 16) {
                ForEach(folders, id: \.id) { folder in
                    FolderCard(
                        folder: folder,
                        count: folderItemCount(folderId: folder.id, folders: store.folders, notebooks: store.notebooks),
                        scheme: scheme
                    ) {
                        store.openFolder(folder.id)
                    }
                }
                ForEach(notes, id: \.id) { note in
                    card(note)
                }
            }
            .accessibilityIdentifier("library-grid")
        } else {
            LazyVStack(spacing: 8) {
                ForEach(folders, id: \.id) { folder in
                    FolderCard(
                        folder: folder,
                        count: folderItemCount(folderId: folder.id, folders: store.folders, notebooks: store.notebooks),
                        scheme: scheme
                    ) {
                        store.openFolder(folder.id)
                    }
                }
                ForEach(notes, id: \.id) { note in
                    card(note)
                }
            }
            .accessibilityIdentifier("library-list")
        }
    }

    private func card(_ note: NotebookMeta) -> some View {
        NotebookCard(
            notebook: note,
            layout: store.viewMode,
            scheme: scheme,
            refresh: coverRefresh,
            selected: store.selection.contains(note.id),
            onOpen: {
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
                else { store.deleteForever([note.id]) }
            },
            onRestore: { store.restore([note.id]) }
        )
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
