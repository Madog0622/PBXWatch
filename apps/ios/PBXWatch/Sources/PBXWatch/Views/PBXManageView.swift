import SwiftUI

struct PBXManageView: View {
    @EnvironmentObject var api: APIClient
    @State private var editPBX: PBX? = nil
    @State private var showAdd = false
    @State private var showError = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(api.pbxList) { pbx in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pbx.name).font(.headline)
                            Text("\(pbx.username)@\(pbx.host):\(pbx.port)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .swipeActions {
                            Button("Edit") { editPBX = pbx }
                                .tint(.blue)
                            Button(role: .destructive) {
                                Task {
                                    let success = await api.deletePBX(id: pbx.id)
                                    showError = !success
                                }
                            } label: {
                                Text("Delete")
                            }
                        }
                    }
                }
                if let err = api.errorMessage, showError {
                    Section {
                        ErrorBanner(message: err)
                    }
                }
            }
            .navigationTitle("Manage PBXs")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Add") { showAdd = true }
                }
            }
            .sheet(item: $editPBX) { pbx in
                PBXFormView(mode: .edit(pbx))
            }
            .sheet(isPresented: $showAdd) {
                PBXFormView(mode: .add)
            }
        }
    }
}
