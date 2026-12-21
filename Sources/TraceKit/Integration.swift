import Foundation

/// Capture rules apply to the initial request only. A nil allowlist permits every HTTP(S) host.
public struct CapturePolicy: Sendable {
  public var allowedHosts: Set<String>?
  public var includePath: Bool
  public var additionalSensitiveKeys: Set<String>
  public init(
    allowedHosts: Set<String>? = nil, includePath: Bool = false,
    additionalSensitiveKeys: Set<String> = []
  ) {
    self.allowedHosts = allowedHosts
    self.includePath = includePath
    self.additionalSensitiveKeys = additionalSensitiveKeys
  }
  func allows(_ request: URLRequest) -> Bool {
    guard let url = request.url, let scheme = url.scheme?.lowercased(),
      ["https", "http"].contains(scheme), let host = url.host
    else { return false }
    return allowedHosts?.contains(where: { $0.lowercased() == host.lowercased() }) ?? true
  }
}

extension Inspector {
  /// Reuse an existing session, including its configuration, cookies and delegate.
  public convenience init(
    session: URLSession, limit: Int = 100, captureJSON: Bool = false,
    policy: CapturePolicy = .init()
  ) {
    self.init(limit: limit, captureJSON: captureJSON, policy: policy) {
      try await session.data(for: $0)
    }
  }

  /// Wrap an existing async transport. The operation runs exactly once, even if capture is paused.
  public func measure(_ request: URLRequest, operation: @escaping Transport) async throws -> (
    Data, URLResponse
  ) {
    try await execute(request, transport: operation)
  }

  /// Export diagnostics without URLs, headers, bodies, or raw error messages.
  public func reportJSON() -> String {
    struct Metric: Encodable {
      let method: String
      let status: Int?
      let milliseconds: Int?
      let bytes: Int
      let outcome: String
    }
    let standard = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS", "CONNECT", "TRACE"]
    let metrics = traces.map {
      Metric(
        method: standard.contains($0.method) ? $0.method : "OTHER", status: $0.status,
        milliseconds: $0.milliseconds, bytes: $0.bytes,
        outcome: $0.pending ? "pending" : ($0.failure ?? ($0.failed ? "httpError" : "success")))
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(metrics) else { return "[]" }
    return String(decoding: data, as: UTF8.self)
  }
}

extension URLSession {
  public func data(for request: URLRequest, inspecting inspector: Inspector) async throws -> (
    Data, URLResponse
  ) {
    try await inspector.measure(request) { try await self.data(for: $0) }
  }

  /// Upload contents are excluded from previews.
  public func upload(for request: URLRequest, from data: Data, inspecting inspector: Inspector)
    async throws -> (Data, URLResponse)
  {
    var metadata = request
    metadata.httpBody = nil
    return try await inspector.execute(metadata, upload: true) { _ in
      try await self.upload(for: request, from: data)
    }
  }
  public func upload(
    for request: URLRequest, fromFile fileURL: URL, inspecting inspector: Inspector
  ) async throws -> (Data, URLResponse) {
    var metadata = request
    metadata.httpBody = nil
    return try await inspector.execute(metadata, upload: true) { _ in
      try await self.upload(for: request, fromFile: fileURL)
    }
  }
}
