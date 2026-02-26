import SwiftUI

enum PBXFormMode {
    case add
    case edit(PBX)
}

struct PBXFormView: View {
    @EnvironmentObject var api: APIClient
    @Environment(\.dismiss) private var dismiss

    let mode: PBXFormMode

    @State private var name = ""
    @State private var host = ""
    @State private var port = "22"
    @State private var username = "root"
    @State private var password = ""
    @State private var isSaving = false
    @State private var showError = false
    @State private var createdPBX: PBX? = nil
    @State private var showPairing = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("PBX Details")) {
                    TextField("Name", text: $name)
                    TextField("Host/IP", text: $host)
                        .textInputAutocapitalization(.never)
                    TextField("Port", text: $port)
                        .keyboardType(.numberPad)
                    TextField("SSH User", text: $username)
                        .textInputAutocapitalization(.never)
                    SecureField("SSH Password", text: $password)
                }
                Section {
                    Text("Credentials are stored encrypted on the server.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if isSaving {
                    Section {
                        ProgressView()
                    }
                }
                if let err = api.errorMessage, showError {
                    Section {
                        ErrorBanner(message: err)
                    }
                }
            }
            .navigationTitle(modeTitle)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") { Task { await save() } }
                        .disabled(!isValid || isSaving)
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { populate() }
            .sheet(isPresented: $showPairing) {
                if let createdPBX {
                    PBXPairingView(pbx: createdPBX) {
                        dismiss()
                    }
                }
            }
        }
    }

    private var modeTitle: String {
        switch mode {
        case .add: return "Add PBX"
        case .edit: return "Edit PBX"
        }
    }

    private func populate() {
        switch mode {
        case .add:
            break
        case .edit(let pbx):
            name = pbx.name
            host = pbx.host
            port = String(pbx.port)
            username = pbx.username
        }
    }

    private func save() async {
        isSaving = true
        let portValue = Int(port) ?? 22
        var success = false
        switch mode {
        case .add:
            if let pbx = await api.addPBX(name: name, host: host, port: portValue, username: username, password: password) {
                createdPBX = pbx
                api.activePbxId = pbx.id
                success = true
                showPairing = true
            } else {
                success = false
            }
        case .edit(let pbx):
            let pass = password.isEmpty ? nil : password
            success = await api.updatePBX(id: pbx.id, name: name, host: host, port: portValue, username: username, password: pass)
        }
        isSaving = false
        showError = !success
        if success, case .edit = mode {
            dismiss()
        }
    }

    private var isValid: Bool {
        let baseValid = !name.isEmpty && !host.isEmpty && !username.isEmpty
        switch mode {
        case .add:
            return baseValid && !password.isEmpty
        case .edit:
            return baseValid
        }
    }
}
