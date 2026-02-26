import Foundation

struct AuthResponse: Codable {
    let accessToken: String?
    let refreshToken: String?
    let token: String?
    let access_token: String?

    enum CodingKeys: String, CodingKey {
        case accessToken
        case refreshToken
        case token
        case access_token
    }
}

struct PairingStartResponse: Codable {
    let pairingCode: String
    let expiresAt: String?
}

struct PBX: Codable, Identifiable {
    let id: String
    let name: String
    let host: String
    let port: Int
    let username: String

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case host
        case port
        case username
    }
}

struct Status: Codable {
    let id: String?
    let pbxId: String?
    let connected: Bool?
    let agentLastSeen: String?
    let agentVersion: String?
    let statusJson: JSONValue?
}

struct Trunk: Codable, Identifiable {
    let id: String
    let name: String
    let status: String
    let latencyMs: Int?
}

struct Sip: Codable, Identifiable {
    let endpoint: String
    let status: String
    let ip: String?
    let lastSeen: String?

    var id: String { endpoint }
}

struct Call: Identifiable {
    let id: String
    let summary: String
    let raw: JSONValue

    init(raw: JSONValue) {
        self.raw = raw
        let rawId = raw.lookupString(keys: ["id", "uuid", "callId"]) ?? UUID().uuidString
        id = rawId
        let from = raw.lookupString(keys: ["from", "caller", "src"]) ?? "Unknown"
        let to = raw.lookupString(keys: ["to", "destination", "dst"]) ?? "Unknown"
        let state = raw.lookupString(keys: ["state", "status"]) ?? "unknown"
        summary = "\(from) → \(to) (\(state))"
    }
}

struct ExtensionItem: Identifiable {
    let id: String
    let summary: String
    let raw: JSONValue

    init(raw: JSONValue) {
        self.raw = raw
        let rawId = raw.lookupString(keys: ["id", "extension", "ext", "extensionNumber"]) ?? UUID().uuidString
        id = rawId
        let ext = raw.lookupString(keys: ["extension", "ext", "extensionNumber"]) ?? "Unknown"
        let status = raw.lookupString(keys: ["status", "state"]) ?? "unknown"
        summary = "Ext \(ext) (\(status))"
    }
}

struct Recording: Identifiable {
    let id: String
    let summary: String
    let raw: JSONValue

    init(raw: JSONValue) {
        self.raw = raw
        let rawId = raw.lookupString(keys: ["id", "recordingId", "uuid"]) ?? UUID().uuidString
        id = rawId
        let name = raw.lookupString(keys: ["name", "filename", "path"]) ?? "Recording"
        let created = raw.lookupString(keys: ["createdAt", "timestamp", "date"]) ?? "Unknown time"
        summary = "\(name) • \(created)"
    }
}

struct AlertItem: Codable, Identifiable {
    let id: String
    let severity: String
    let message: String
    let createdAt: String
}

enum JSONValue: Codable, Equatable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: DynamicCodingKeys.self) {
            var obj: [String: JSONValue] = [:]
            for key in container.allKeys {
                obj[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
            }
            self = .object(obj)
            return
        }
        if var arrayContainer = try? decoder.unkeyedContainer() {
            var arr: [JSONValue] = []
            while !arrayContainer.isAtEnd {
                let value = try arrayContainer.decode(JSONValue.self)
                arr.append(value)
            }
            self = .array(arr)
            return
        }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            self = .null
        } else if let b = try? single.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? single.decode(Double.self) {
            self = .number(n)
        } else if let s = try? single.decode(String.self) {
            self = .string(s)
        } else {
            throw DecodingError.typeMismatch(
                JSONValue.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported JSON value")
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .object(let obj):
            var container = encoder.container(keyedBy: DynamicCodingKeys.self)
            for (k, v) in obj {
                try container.encode(v, forKey: DynamicCodingKeys(stringValue: k))
            }
        case .array(let arr):
            var container = encoder.unkeyedContainer()
            for v in arr {
                try container.encode(v)
            }
        case .string(let s):
            var container = encoder.singleValueContainer()
            try container.encode(s)
        case .number(let n):
            var container = encoder.singleValueContainer()
            try container.encode(n)
        case .bool(let b):
            var container = encoder.singleValueContainer()
            try container.encode(b)
        case .null:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        }
    }

    func lookupString(keys: [String]) -> String? {
        if case .object(let obj) = self {
            for key in keys {
                if let value = obj[key], case .string(let str) = value {
                    return str
                }
                if let value = obj[key], case .number(let num) = value {
                    return String(num)
                }
            }
        }
        return nil
    }

    func toAny() -> Any {
        switch self {
        case .object(let obj):
            return obj.mapValues { $0.toAny() }
        case .array(let arr):
            return arr.map { $0.toAny() }
        case .string(let s):
            return s
        case .number(let n):
            return n
        case .bool(let b):
            return b
        case .null:
            return NSNull()
        }
    }

    func prettyPrinted() -> String {
        let anyValue = toAny()
        if JSONSerialization.isValidJSONObject(anyValue),
           let data = try? JSONSerialization.data(withJSONObject: anyValue, options: [.prettyPrinted]),
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        return String(describing: anyValue)
    }
}

struct DynamicCodingKeys: CodingKey {
    var stringValue: String
    init(stringValue: String) { self.stringValue = stringValue }
    var intValue: Int? { nil }
    init?(intValue: Int) { nil }
}

struct APIErrorPayload: Codable {
    let error: String?
    let message: String?
    let detail: String?
}

enum APIClientError: LocalizedError {
    case invalidResponse
    case http(status: Int, message: String?)
    case network(URLError)
    case unknown(Error)

    var userMessage: String? {
        switch self {
        case .invalidResponse:
            return "Invalid server response."
        case .http(let status, _):
            if status == 401 { return "Unauthorized." }
            if status == 403 { return "Forbidden." }
            if status == 404 { return "Not found." }
            if status >= 500 { return "Server error." }
            return "Request failed."
        case .network:
            return "Check your connection and try again."
        case .unknown:
            return "Something went wrong."
        }
    }

    var detailMessage: String? {
        switch self {
        case .http(_, let message):
            return message
        case .network(let err):
            return err.localizedDescription
        case .unknown(let err):
            return err.localizedDescription
        case .invalidResponse:
            return nil
        }
    }

    var errorDescription: String? {
        userMessage
    }
}
