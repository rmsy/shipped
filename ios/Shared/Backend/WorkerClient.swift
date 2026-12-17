// WorkerClient.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Worker's HTTP client: attaches App Check to every call, sends the
/// contract's bodies and maps its error body to `WorkerError`. One file per
/// group of calls extends it.
public struct WorkerClient: Sendable {
    /// Sends a request and gives back the answer. `URLSession` outside tests.
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public let baseURL: URL
    /// Attaches App Check to a request.
    public let authorizer: RequestAuthorizer?
    let transport: Transport

    /// `authorizer` attaches App Check; the app passes Firebase's. Without
    /// it every call is refused with `appCheckFailed`.
    public init(baseURL: URL, authorizer: RequestAuthorizer? = nil,
                transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }) {
        self.baseURL = baseURL
        self.authorizer = authorizer
        self.transport = transport
    }

    /// How long the account and device calls wait for an answer.
    static let callTimeout: TimeInterval = 20

    /// A request to `path` on the Worker, carrying `linkKeys` in their
    /// header and `body` encoded as the contract says.
    func request(_ method: String, _ path: String, linkKeys: [LinkKey] = [],
                 timeout: TimeInterval = callTimeout) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: timeout)
        request.httpMethod = method
        if !linkKeys.isEmpty {
            request.setLinkKeys(linkKeys)
        }
        return request
    }

    func request<Body: Encodable>(_ method: String, _ path: String, body: Body, linkKeys: [LinkKey] = [],
                                  timeout: TimeInterval = callTimeout) throws -> URLRequest {
        var request = request(method, path, linkKeys: linkKeys, timeout: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try ContractCoding.wireEncoder().encode(body)
        return request
    }

    /// Sends `request` with App Check and returns the body of a 2xx answer.
    /// Any other answer throws `WorkerError.worker`, with the Worker's error
    /// body (or `internal` when it sent none); no answer throws
    /// `.unreachable`.
    func send(_ request: URLRequest) async throws -> Data {
        var request = request
        await authorizer?(&request)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw WorkerError.unreachable
        }
        return try Self.answer(data, response)
    }

    /// The body of a 2xx answer, or the error it carries.
    static func answer(_ data: Data, _ response: URLResponse) throws -> Data {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw WorkerError.unreachable }
        guard !(200..<300).contains(status) else { return data }
        let body = (try? ContractCoding.decoder().decode(ErrorBody.self, from: data)) ?? ErrorBody(code: .internal)
        throw WorkerError.worker(body, status: status)
    }
}

/// A failed call: the Worker's error body, or no answer at all.
public enum WorkerError: Error, Equatable {
    case worker(ErrorBody, status: Int)
    case unreachable

    /// The contract's error code, when the Worker answered.
    public var code: ErrorCode? {
        if case .worker(let body, _) = self { return body.code }
        return nil
    }

    /// How long the Worker asked to wait before trying again, if it did.
    public var retryAfter: TimeInterval? {
        if case .worker(let body, _) = self, let seconds = body.retryAfter { return TimeInterval(seconds) }
        return nil
    }
}

extension URLRequest {
    /// Puts the link keys in their header, separated by commas. They never
    /// go in the URL.
    mutating func setLinkKeys(_ keys: [LinkKey]) {
        setValue(keys.map(\.rawValue).joined(separator: ","), forHTTPHeaderField: LogResponse.linkKeysHeader)
    }
}
