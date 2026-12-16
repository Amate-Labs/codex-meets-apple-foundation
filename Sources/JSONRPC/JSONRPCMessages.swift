import Foundation

public enum JSONRPCRequestID: Hashable, Codable, Sendable, CustomStringConvertible {
    case integer(Int64)
    case string(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "JSON-RPC request ID must be an integer or string.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .integer(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        }
    }

    public var description: String {
        switch self {
        case .integer(let value):
            return String(value)
        case .string(let value):
            return value
        }
    }

    fileprivate var jsonValue: JSONValue {
        switch self {
        case .integer(let value):
            return .integer(value)
        case .string(let value):
            return .string(value)
        }
    }
}

public struct JSONRPCError: Error, Codable, Equatable, Sendable, LocalizedError {
    public let code: Int
    public let message: String
    public let data: JSONValue?

    public init(code: Int, message: String, data: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    public var errorDescription: String? {
        message.isEmpty ? "Codex rejected the request." : message
    }
}

public struct JSONRPCRequest: Equatable, Sendable {
    public let id: JSONRPCRequestID
    public let method: String
    public let params: JSONValue?

    public init(id: JSONRPCRequestID, method: String, params: JSONValue? = nil) {
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct JSONRPCNotification: Equatable, Sendable {
    public let method: String
    public let params: JSONValue?

    public init(method: String, params: JSONValue? = nil) {
        self.method = method
        self.params = params
    }
}

public enum JSONRPCIncomingMessage: Equatable, Sendable {
    case request(JSONRPCRequest)
    case notification(JSONRPCNotification)
    case response(id: JSONRPCRequestID, result: JSONValue)
    case errorResponse(id: JSONRPCRequestID?, error: JSONRPCError)
}

public enum JSONRPCMessageCodec {
    public static func encodeRequest(id: JSONRPCRequestID, method: String, params: JSONValue?) throws -> String {
        var object: [String: JSONValue] = [
            "jsonrpc": .string("2.0"),
            "id": id.jsonValue,
            "method": .string(method),
        ]
        if let params {
            object["params"] = params
        }
        return try JSONValue.object(object).encodedString()
    }

    public static func encodeNotification(method: String, params: JSONValue?) throws -> String {
        var object: [String: JSONValue] = [
            "jsonrpc": .string("2.0"),
            "method": .string(method),
        ]
        if let params {
            object["params"] = params
        }
        return try JSONValue.object(object).encodedString()
    }

    public static func encodeSuccessResponse(id: JSONRPCRequestID, result: JSONValue) throws -> String {
        try JSONValue.object([
            "jsonrpc": .string("2.0"),
            "id": id.jsonValue,
            "result": result,
        ]).encodedString()
    }

    public static func encodeErrorResponse(id: JSONRPCRequestID, error: JSONRPCError) throws -> String {
        var errorObject: [String: JSONValue] = [
            "code": .integer(Int64(error.code)),
            "message": .string(error.message),
        ]
        if let data = error.data {
            errorObject["data"] = data
        }
        return try JSONValue.object([
            "jsonrpc": .string("2.0"),
            "id": id.jsonValue,
            "error": .object(errorObject),
        ]).encodedString()
    }

    public static func decode(_ text: String) throws -> JSONRPCIncomingMessage {
        let value: JSONValue
        do {
            value = try JSONValue.parse(text)
        } catch {
            throw JSONRPCClientError.protocolViolation("Message is not valid JSON.")
        }

        guard case .object(let object) = value else {
            throw JSONRPCClientError.protocolViolation("Message is not a JSON object.")
        }

        if let methodValue = object["method"] {
            guard case .string(let method) = methodValue else {
                throw JSONRPCClientError.protocolViolation("Request method is not a string.")
            }
            let params = object["params"]
            if let idValue = object["id"], idValue != .null {
                let id = try parseID(idValue)
                return .request(JSONRPCRequest(id: id, method: method, params: params))
            }
            return .notification(JSONRPCNotification(method: method, params: params))
        }

        if let errorValue = object["error"] {
            let id: JSONRPCRequestID?
            if let idValue = object["id"], idValue != .null {
                id = try parseID(idValue)
            } else {
                id = nil
            }
            return .errorResponse(id: id, error: try parseError(errorValue))
        }

        if let result = object["result"] {
            guard let idValue = object["id"], idValue != .null else {
                throw JSONRPCClientError.protocolViolation("Response is missing an id.")
            }
            return .response(id: try parseID(idValue), result: result)
        }

        throw JSONRPCClientError.protocolViolation("Message is neither a request, notification, response, nor error.")
    }

    private static func parseID(_ value: JSONValue) throws -> JSONRPCRequestID {
        switch value {
        case .integer(let integer):
            return .integer(integer)
        case .string(let string):
            return .string(string)
        default:
            throw JSONRPCClientError.protocolViolation("Request id must be an integer or string.")
        }
    }

    private static func parseError(_ value: JSONValue) throws -> JSONRPCError {
        guard case .object(let object) = value else {
            throw JSONRPCClientError.protocolViolation("Error payload is not an object.")
        }
        guard let codeValue = object["code"], case .integer(let code) = codeValue else {
            throw JSONRPCClientError.protocolViolation("Error payload is missing an integer code.")
        }
        guard let messageValue = object["message"], case .string(let message) = messageValue else {
            throw JSONRPCClientError.protocolViolation("Error payload is missing a message.")
        }
        return JSONRPCError(code: Int(code), message: message, data: object["data"])
    }
}
