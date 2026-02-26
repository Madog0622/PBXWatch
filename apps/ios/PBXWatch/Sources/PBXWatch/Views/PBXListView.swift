import SwiftUI

struct PBXListView: View {
    @EnvironmentObject var api: APIClient
    @Binding var showAdd: Bool
    @State private var showManage = false

    var body: some View {
        Card("PBX") {
            if api.isLoadingPBX {
                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
            } else if api.pbxList.isEmpty {
                EmptyState(title: "No PBX Connected", subtitle: "Add a PBX to start monitoring.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if api.pbxList.count <= 3 {
                        Picker("PBX", selection: Binding(
                            get: { api.activePbxId ?? "" },
                            set: { newValue in
                                api.activePbxId = newValue
                                Task {
                                    await api.loadStatus()
                                    await api.loadCalls()
                                    await api.loadExtensions()
                                    await api.loadRecordings()
                                }
                            })
                        ) {
                            ForEach(api.pbxList) { pbx in
                                Text(pbx.name).tag(pbx.id)
                            }
                        }
                        .pickerStyle(.segmented)
                    } else {
                        Picker("PBX", selection: Binding(
                            get: { api.activePbxId ?? "" },
                            set: { newValue in
                                api.activePbxId = newValue
                                Task {
                                    await api.loadStatus()
                                    await api.loadCalls()
                                    await api.loadExtensions()
                                    await api.loadRecordings()
                                }
                            })
                        ) {
                            ForEach(api.pbxList) { pbx in
                                Text(pbx.name).tag(pbx.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    if let active = api.pbxList.first(where: { $0.id == api.activePbxId }) {
                        Text("\(active.username)@\(active.host):\(active.port)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            HStack {
                Button("Add PBX") { showAdd = true }
                    .buttonStyle(.bordered)
                Button("Manage") { showManage = true }
                    .buttonStyle(.bordered)
            }
        }
        .sheet(isPresented: $showManage) {
            PBXManageView()
        }
    }
}
