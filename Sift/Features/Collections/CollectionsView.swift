import SwiftUI
import SwiftData

struct CollectionsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router

    @Query(sort: \SiftCollection.updatedAt, order: .reverse) private var collections: [SiftCollection]

    @State private var path = NavigationPath()
    @State private var showCreate = false
    @State private var editingCollection: SiftCollection?
    @State private var draftName = ""
    @State private var draftIcon = "folder.fill"

    private let icons = ["folder.fill", "bookmark.fill", "star.fill", "heart.fill", "briefcase.fill", "mappin.and.ellipse", "cart.fill", "airplane"]

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if collections.isEmpty {
                    EmptyStateView(
                        title: "No collections",
                        message: "Group related tasks into collections like Applications, Places, or Watch later.",
                        systemImage: "square.grid.2x2",
                        actionTitle: "Create collection",
                        action: { showCreate = true }
                    )
                } else {
                    List {
                        ForEach(collections, id: \.id) { collection in
                            NavigationLink(value: collection.id) {
                                HStack(spacing: Theme.Spacing.sm) {
                                    Image(systemName: collection.iconName ?? "folder.fill")
                                        .foregroundStyle(Theme.Colors.accent)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(collection.name)
                                            .font(Theme.Typography.headline)
                                        Text("\(collection.taskCount) tasks")
                                            .font(Theme.Typography.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .accessibilityLabel("\(collection.name), \(collection.taskCount) tasks")
                            }
                            .swipeActions {
                                Button("Edit") {
                                    editingCollection = collection
                                    draftName = collection.name
                                    draftIcon = collection.iconName ?? "folder.fill"
                                }
                                .tint(.blue)
                                Button("Delete", role: .destructive) {
                                    deleteCollection(collection)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Collections")
            .navigationDestination(for: UUID.self) { id in
                if let collection = collections.first(where: { $0.id == id }) {
                    CollectionDetailView(collection: collection)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        draftName = ""
                        draftIcon = "folder.fill"
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Create collection")
                }
            }
            .sheet(isPresented: $showCreate) {
                NavigationStack {
                    collectionEditor(title: "New Collection") {
                        createCollection()
                    }
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: Binding(
                get: { editingCollection != nil },
                set: { if !$0 { editingCollection = nil } }
            )) {
                NavigationStack {
                    collectionEditor(title: "Edit Collection") {
                        if let collection = editingCollection {
                            collection.name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                            collection.iconName = draftIcon
                            collection.updatedAt = .now
                            try? modelContext.save()
                        }
                        editingCollection = nil
                    }
                }
                .presentationDetents([.medium])
            }
            .onAppear {
                if let id = router.collectionToOpen {
                    path.append(id)
                    router.collectionToOpen = nil
                }
            }
            .onChange(of: router.collectionToOpen) { _, id in
                guard let id else { return }
                path.append(id)
                router.collectionToOpen = nil
            }
        }
    }

    private func collectionEditor(title: String, onSave: @escaping () -> Void) -> some View {
        Form {
            TextField("Name", text: $draftName)
            Section("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: Theme.Spacing.sm) {
                    ForEach(icons, id: \.self) { icon in
                        Button {
                            draftIcon = icon
                        } label: {
                            Image(systemName: icon)
                                .font(.title2)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(draftIcon == icon ? Theme.Colors.accent.opacity(0.15) : Theme.Colors.secondaryFill, in: RoundedRectangle(cornerRadius: Theme.Radius.sm))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(icon)
                        .accessibilityAddTraits(draftIcon == icon ? .isSelected : [])
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    showCreate = false
                    editingCollection = nil
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    onSave()
                    showCreate = false
                }
                .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func createCollection() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let collection = SiftCollection(name: name, iconName: draftIcon)
        modelContext.insert(collection)
        try? modelContext.save()
    }

    private func deleteCollection(_ collection: SiftCollection) {
        // Memberships cascade; tasks remain.
        modelContext.delete(collection)
        try? modelContext.save()
    }
}
