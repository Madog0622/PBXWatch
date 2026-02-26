import Foundation
import SwiftUI

@MainActor
final class APIClient: ObservableObject {
    @Published var token: String? = nil
    @Published var pbxList: [PBX] = []
    @Published var activePbxId: String? = nil
    @Published var status: Status? = nil
    @Published var trunks: [Trunk] = []
    @Published var sips: [Sip] = []
    @Published var calls: [Call] = []
    @Published var extensionsList: [ExtensionItem] = []
    @Published var recordings: [Recording] = []
    @Published var alerts: [AlertItem] = []
    @Published var errorMessage: String? = nil
    @Published var lastStatusRefresh: Date? = nil
    @Published var isLoadingPBX = false
    @Published var isLoadingStatus = false
    @Published var isLoadingCalls = false
    @Published var isLoadingExtensions = false
    @Published var isLoadingRecordings = false
    @Published var isLoadingAlerts = false

    private var apiBase: String

    private let tokenService = "PBXWatch"
    private let tokenAccount = "authToken"
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
        let jsonDecoder = JSONDecoder()
        jsonDecoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder = jsonDecoder
        let jsonEncoder = JSONEncoder()
        jsonEncoder.keyEncodingStrategy = .convertToSnakeCase
        encoder = jsonEncoder
        let storedBase = UserDefaults.standard.string(forKey: "apiBase")
        apiBase = APIClient.normalizeBaseURL(storedBase ?? "https://api.pbxwatch.com")
        token = KeychainHelper.read(service: tokenService, account: tokenAccount)
    }

    private func makeURL(_ path: String) -> URL? {
        URL(string: apiBase + path)
    }

    var baseURLString: String {
        apiBase
    }

    func updateBaseURL(_ value: String) {
        let normalized = APIClient.normalizeBaseURL(value)
        apiBase = normalized
        UserDefaults.standard.set(normalized, forKey: "apiBase")
    }

    private static func normalizeBaseURL(_ value: String) -> String {
        var trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            trimmed = "https://api.pbxwatch.com"
        }
        if trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    private func perform(_ req: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw APIClientError.invalidResponse
            }
            guard (200...299).contains(http.statusCode) else {
                let message = extractErrorMessage(from: data)
                throw APIClientError.http(status: http.statusCode, message: message)
            }
            return (data, http.statusCode)
        } catch let urlError as URLError {
            throw APIClientError.network(urlError)
        } catch let apiError as APIClientError {
            throw apiError
        } catch {
            throw APIClientError.unknown(error)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data, status: Int, context: String) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
#if DEBUG
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8 body>"
            print("Decode failed (\(context)) HTTP \(status): \(error). Body: \(body)")
#endif
            throw error
        }
    }

    private func extractErrorMessage(from data: Data) -> String? {
        if let payload = try? decoder.decode(APIErrorPayload.self, from: data) {
            return payload.message ?? payload.error ?? payload.detail
        }
        if let raw = String(data: data, encoding: .utf8) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed.count <= 200 {
                return trimmed
            }
        }
        return nil
    }

    private func setError(_ error: Error, context: String) {
        let apiError = (error as? APIClientError) ?? APIClientError.unknown(error)
        if case let .http(status, _) = apiError, status == 401 {
            logout()
            errorMessage = "Session expired. Please sign in again."
            return
        }
        var message = context
        if case let .http(status, _) = apiError {
            message += " (HTTP \(status))"
        }
        if let detail = apiError.userMessage {
            message += " " + detail
        }
        if let detail = apiError.detailMessage {
            message += " (" + detail + ")"
        }
        errorMessage = message
    }

    private func clearError() {
        errorMessage = nil
    }

    func register(email: String, password: String) async -> Bool {
        await auth(path: "/auth/register", email: email, password: password)
    }

    func login(email: String, password: String) async -> Bool {
        await auth(path: "/auth/login", email: email, password: password)
    }

    private func auth(path: String, email: String, password: String) async -> Bool {
        guard let url = makeURL(path) else {
            errorMessage = "Invalid server URL."
            return false
        }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try encoder.encode(["email": email, "password": password])
            let (data, status) = try await perform(req)
            let res = try decode(AuthResponse.self, from: data, status: status, context: "auth")
            let accessToken = res.accessToken ?? res.token ?? res.access_token
            guard let accessToken else {
                throw APIClientError.http(status: status, message: "Missing access token")
            }
            token = accessToken
            KeychainHelper.save(accessToken, service: tokenService, account: tokenAccount)
            clearError()
            await loadPBX()
            return true
        } catch {
            setError(error, context: "Authentication failed.")
            return false
        }
    }

    func loadPBX() async {
        guard let token, let url = makeURL("/pbx") else { return }
        isLoadingPBX = true
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, status) = try await perform(req)
            let list = try decode([PBX].self, from: data, status: status, context: "pbx list")
            pbxList = list
            if activePbxId == nil, let first = list.first {
                activePbxId = first.id
            }
            clearError()
        } catch {
            setError(error, context: "Failed to load PBX list.")
        }
        isLoadingPBX = false
    }

    func addPBX(name: String, host: String, port: Int, username: String, password: String) async -> PBX? {
        guard let token, let url = makeURL("/pbx") else { return nil }
        do {
            struct AddPbxRequest: Encodable {
                let name: String
                let host: String
                let port: Int
                let username: String
                let password: String
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try encoder.encode(
                AddPbxRequest(name: name, host: host, port: port, username: username, password: password)
            )
            let (data, status) = try await perform(req)
            let created = (try? decode(PBX.self, from: data, status: status, context: "pbx create"))
            await loadPBX()
            clearError()
            if let created {
                return created
            }
            return pbxList.first(where: {
                $0.name == name && $0.host == host && $0.port == port && $0.username == username
            })
        } catch {
            setError(error, context: "Failed to add PBX.")
            return nil
        }
    }

    func updatePBX(id: String, name: String, host: String, port: Int, username: String, password: String?) async -> Bool {
        guard let token, let url = makeURL("/pbx/\(id)") else { return false }
        do {
            var body: [String: Any] = [
                "name": name,
                "host": host,
                "port": port,
                "username": username
            ]
            if let password { body["password"] = password }
            var req = URLRequest(url: url)
            req.httpMethod = "PUT"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            _ = try await perform(req)
            await loadPBX()
            clearError()
            return true
        } catch {
            setError(error, context: "Failed to update PBX.")
            return false
        }
    }

    func deletePBX(id: String) async -> Bool {
        guard let token, let url = makeURL("/pbx/\(id)") else { return false }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try await perform(req)
            await loadPBX()
            clearError()
            return true
        } catch {
            setError(error, context: "Failed to delete PBX.")
            return false
        }
    }

    func loadStatus() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/status") else { return }
        isLoadingStatus = true
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            status = try decode(Status.self, from: data, status: statusCode, context: "status")
            lastStatusRefresh = Date()
            clearError()
        } catch {
            setError(error, context: "Failed to load status.")
        }
        isLoadingStatus = false
    }

    func startPairing(pbxId: String) async -> PairingStartResponse? {
        guard let token, let url = makeURL("/pbx/pair/start") else { return nil }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try encoder.encode(["pbxId": pbxId])
            let (data, statusCode) = try await perform(req)
            let res = try decode(PairingStartResponse.self, from: data, status: statusCode, context: "pair start")
            clearError()
            return res
        } catch {
            setError(error, context: "Failed to start pairing.")
            return nil
        }
    }

    func safeReload() async -> Bool {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/control/reload") else { return false }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try await perform(req)
            clearError()
            return true
        } catch {
            setError(error, context: "Failed to reload PBX.")
            return false
        }
    }

    func loadTrunks() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/trunks") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            trunks = try decode([Trunk].self, from: data, status: statusCode, context: "trunks")
            clearError()
        } catch {
            setError(error, context: "Failed to load trunks.")
        }
    }

    func loadSips() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/sips") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            sips = try decode([Sip].self, from: data, status: statusCode, context: "sips")
            clearError()
        } catch {
            setError(error, context: "Failed to load SIPs.")
        }
    }

    func loadCalls() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/calls") else { return }
        isLoadingCalls = true
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            calls = []
            if let array = try? decode([JSONValue].self, from: data, status: statusCode, context: "calls") {
                calls = array.compactMap { Call(raw: $0) }
            }
            clearError()
        } catch {
            setError(error, context: "Failed to load calls.")
        }
        isLoadingCalls = false
    }

    func loadExtensions() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/extensions") else { return }
        isLoadingExtensions = true
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            extensionsList = []
            if let array = try? decode([JSONValue].self, from: data, status: statusCode, context: "extensions") {
                extensionsList = array.compactMap { ExtensionItem(raw: $0) }
            }
            clearError()
        } catch {
            setError(error, context: "Failed to load extensions.")
        }
        isLoadingExtensions = false
    }

    func setForwarding(extensionId: String, enabled: Bool) async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/extensions/forwarding") else { return }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "extension": extensionId,
                "enabled": enabled
            ])
            _ = try await perform(req)
            clearError()
        } catch {
            setError(error, context: "Forwarding update failed.")
        }
    }

    func loadRecordings() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/recordings") else { return }
        isLoadingRecordings = true
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            recordings = []
            if let array = try? decode([JSONValue].self, from: data, status: statusCode, context: "recordings") {
                recordings = array.compactMap { Recording(raw: $0) }
            }
            clearError()
        } catch {
            setError(error, context: "Failed to load recordings.")
        }
        isLoadingRecordings = false
    }

    func loadAlerts() async {
        guard let token, let activePbxId, let url = makeURL("/pbx/\(activePbxId)/alerts") else { return }
        isLoadingAlerts = true
        do {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, statusCode) = try await perform(req)
            alerts = try decode([AlertItem].self, from: data, status: statusCode, context: "alerts")
            clearError()
        } catch {
            setError(error, context: "Failed to load alerts.")
        }
        isLoadingAlerts = false
    }

    func logout() {
        token = nil
        pbxList = []
        activePbxId = nil
        status = nil
        trunks = []
        sips = []
        calls = []
        extensionsList = []
        recordings = []
        alerts = []
        errorMessage = nil
        lastStatusRefresh = nil
        KeychainHelper.delete(service: tokenService, account: tokenAccount)
    }
}
