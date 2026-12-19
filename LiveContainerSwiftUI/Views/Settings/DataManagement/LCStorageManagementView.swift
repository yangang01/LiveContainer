import Foundation
import SwiftUI

struct LCStorageManagementView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @StateObject private var model = LCStorageManagementModel()
    @State private var refreshed: Bool = false
    @State private var pendingDelete: LCStorageRemainder?
    @State private var deleteError: String?

    var body: some View {
        Form {
            LCStorageSummarySection(
                breakdown: model.breakdown,
                isCalculating: model.isCalculating,
                errorInfo: model.errorInfo
            )
            LCInstalledAppsSection(breakdown: model.breakdown)
            if let remaining = model.breakdown?.remainingContainers, !remaining.isEmpty {
                Section("lc.storage.remaining".loc) {
                    ForEach(remaining) { item in
                        let inUse = isContainerProtected(item)
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.name)
                                Text([item.owner, ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            if inUse {
                                Spacer()
                                Text("lc.storage.inUse".loc)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !inUse {
                                Button(role: .destructive) {
                                    pendingDelete = item
                                } label: {
                                    Label("lc.common.delete".loc, systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("lc.settings.storageManagement".loc)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "lc.storage.deleteRemainder".loc,
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            if let item = pendingDelete {
                Button("lc.common.delete".loc, role: .destructive) {
                    Task { await deleteRemainder(item) }
                }
            }
        } message: {
            if let item = pendingDelete {
                Text(item.name)
            }
        }
        .alert("lc.common.error".loc, isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
            Button("lc.common.ok".loc, role: .cancel) { deleteError = nil }
        } message: {
            Text(deleteError ?? "")
        }
        .task {
            if !refreshed {
                await refresh()
                refreshed = true
            }

        }
    }

    private func isContainerProtected(_ item: LCStorageRemainder) -> Bool {
        let folder = item.id.lastPathComponent
        return item.owner != nil
            || sharedModel.isContainerBound(folder)
            || MultitaskManager.isUsing(container: folder)
            || LCSharedUtils.getContainerUsingLCScheme(withFolderName: folder) != nil
    }

    private func deleteRemainder(_ item: LCStorageRemainder) async {
        guard !isContainerProtected(item) else { return }
        do {
            try FileManager.default.removeItem(at: item.id)
            LCUtils.removeAppKeychain(dataUUID: item.id.lastPathComponent)
            sharedModel.appDataFolderNames.removeAll { $0 == item.id.lastPathComponent }
            await refresh()
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func refresh() async {
        await model.refresh(apps: sharedModel.apps, hiddenApps: sharedModel.hiddenApps)
    }
}
