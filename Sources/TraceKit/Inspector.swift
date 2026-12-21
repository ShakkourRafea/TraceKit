import Combine
import Foundation

public struct Trace: Identifiable, Sendable {
  public let id = UUID()
  public let started = Date()
  public let method, endpoint, requestHeaders, requestBody: String
  public internal(set) var status: Int?
  public internal(set) var milliseconds: Int?
  public internal(set) var failure: String?
  public internal(set) var responseHeaders = ""
  public internal(set) var responseBody = ""
  public internal(set) var bytes = 0
  public var pending: Bool { milliseconds == nil }
  public var failed: Bool { failure != nil || (status ?? 0) >= 400 }
  public var result: String { status.map(String.init) ?? failure ?? "Running" }
  public var summary: String {
    "\(method) \(endpoint)\n\(result) • \(milliseconds ?? 0) ms • \(bytes) bytes"
  }
}

@MainActor
public final class Inspector: ObservableObject {
  public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
  @Published public private(set) var traces: [Trace] = []
  @Published public var recording = true
  public var captureJSON: Bool
  private let policy: CapturePolicy
  private let limit: Int
  private let transport: Transport

  public init(
    limit: Int = 100, captureJSON: Bool = false,
    policy: CapturePolicy = .init(),
    transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }
  ) {
    self.policy = policy
    self.limit = max(1, limit)
    self.captureJSON = captureJSON
    self.transport = transport
  }

  public func clear() { traces.removeAll() }

  /// Preserves URLSession semantics, including returning HTTP errors to the caller.
  public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
    try await execute(request, transport: transport)
  }

  func execute(_ request: URLRequest, upload: Bool = false, transport: Transport) async throws -> (
    Data, URLResponse
  ) {
    guard recording && policy.allows(request) else { return try await transport(request) }
    let preview = captureJSON
    let url = request.url
    let endpoint =
      (url?.host ?? "") + (policy.includePath ? (url?.percentEncodedPathForTrace ?? "") : "/…")
      + (url?.query == nil ? "" : "?[hidden]")
    let entry = Trace(
      method: request.httpMethod ?? "GET", endpoint: endpoint,
      requestHeaders: headers(request.allHTTPHeaderFields ?? [:]),
      requestBody: upload
        ? "Upload • preview hidden"
        : (request.httpBodyStream != nil
          ? "Stream • preview hidden" : body(request.httpBody, enabled: preview)))
    traces = [entry] + traces.prefix(limit - 1)
    let start = DispatchTime.now().uptimeNanoseconds
    func finish(_ update: (inout Trace) -> Void) {
      guard let index = traces.firstIndex(where: { $0.id == entry.id }) else { return }
      var item = entry
      item.milliseconds = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
      update(&item)
      traces[index] = item
    }
    do {
      let (data, response) = try await transport(request)
      finish {
        if let http = response as? HTTPURLResponse {
          $0.status = http.statusCode
          $0.responseHeaders = headers(http.allHeaderFields)
        } else {
          $0.failure = "Non-HTTP"
        }
        $0.bytes = data.count
        $0.responseBody = body(data, enabled: preview)
      }
      return (data, response)
    } catch {
      finish {
        switch (error as? URLError)?.code {
        case .timedOut: $0.failure = "Timeout"
        case .notConnectedToInternet: $0.failure = "Offline"
        case .cancelled: $0.failure = "Cancelled"
        default:
          $0.failure = error is CancellationError ? "Cancelled" : "Error \((error as NSError).code)"
        }
      }
      throw error
    }
  }

  private func headers(_ values: [AnyHashable: Any]) -> String {
    values.prefix(64).map { key, value in
      let name = String(describing: key)
      let safe = ["accept", "content-type", "content-length", "retry-after"].contains(
        name.lowercased())
      return
        "\(name.prefix(96)): \(safe ? String(String(describing: value).prefix(256)) : "[hidden]")"
    }.sorted().joined(separator: "\n")
  }

  private func body(_ data: Data?, enabled: Bool) -> String {
    guard let data, !data.isEmpty else { return "Empty" }
    guard enabled, data.count <= 16384,
      let object = try? JSONSerialization.jsonObject(with: data)
    else {
      return "\(data.count) bytes • preview hidden"
    }
    func mask(_ object: Any, depth: Int = 0) -> Any {
      guard depth < 16 else { return "[hidden]" }
      if let array = object as? [Any] { return array.map { mask($0, depth: depth + 1) } }
      guard let dict = object as? [String: Any] else { return object }
      var result = [String: Any]()
      for (key, value) in dict {
        let name = key.lowercased().filter(\.isLetter)
        let hidden =
          [
            "pass", "token", "secret", "auth", "key", "cookie", "email", "phone", "session",
            "credit",
            "card", "pin",
            "jwt", "bearer", "credential", "signature", "otp", "ssn",
          ].contains { name.contains($0) }
          || policy.additionalSensitiveKeys.contains {
            $0.caseInsensitiveCompare(key) == .orderedSame
          }
        result[key] = hidden ? "[hidden]" : mask(value, depth: depth + 1)
      }
      return result
    }
    guard
      let json = try? JSONSerialization.data(
        withJSONObject: mask(object), options: [.prettyPrinted, .sortedKeys])
    else { return "Hidden" }
    return String(decoding: json.prefix(4096), as: UTF8.self) + (json.count > 4096 ? "\n…" : "")
  }
}

extension URL {
  fileprivate var percentEncodedPathForTrace: String {
    URLComponents(url: self, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
  }
}
