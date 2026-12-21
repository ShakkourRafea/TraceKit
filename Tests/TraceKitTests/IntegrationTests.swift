import Foundation
import TraceKit
import XCTest

private final class Stub: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let response = HTTPURLResponse(
      url: request.url!, statusCode: 202, httpVersion: nil, headerFields: ["Set-Cookie": "secret"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(
      self, didLoad: Data(#"{"nested":[{"customerID":"secret","ok":true}]}"#.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@MainActor final class IntegrationTests: XCTestCase {
  private var session: URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Stub.self]
    return URLSession(configuration: config)
  }
  private var request: URLRequest {
    URLRequest(url: URL(string: "https://example.test/secret?token=secret")!)
  }
  func testSessionAndRules() async throws {
    let inspector = Inspector(
      session: session, captureJSON: true,
      policy: .init(allowedHosts: ["EXAMPLE.TEST"], additionalSensitiveKeys: ["customerId"]))
    let (data, _) = try await inspector.data(for: request)
    let trace = try XCTUnwrap(inspector.traces.first)
    XCTAssertEqual(trace.status, 202)
    XCTAssertEqual(trace.bytes, data.count)
    XCTAssertFalse(trace.summary.contains("secret"))
    XCTAssertFalse(trace.responseHeaders.contains("secret"))
    XCTAssertFalse(trace.responseBody.contains("secret"))
    XCTAssertTrue(trace.responseBody.contains("ok"))
  }
  func testExcludedHostStillRuns() async throws {
    let inspector = Inspector(policy: .init(allowedHosts: ["other.test"]))
    let (_, response) = try await session.data(for: request, inspecting: inspector)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 202)
    XCTAssertTrue(inspector.traces.isEmpty)
  }
  func testMetricsExcludeContent() async throws {
    let inspector = Inspector(captureJSON: true, policy: .init(includePath: true))
    _ = try await session.data(for: request, inspecting: inspector)
    let report = inspector.reportJSON()
    XCTAssertFalse(report.contains("example.test"))
    XCTAssertFalse(report.contains("secret"))
    XCTAssertFalse(report.contains("customerID"))
    let metrics = try JSONSerialization.jsonObject(with: Data(report.utf8)) as? [[String: Any]]
    XCTAssertEqual(metrics?.first?["status"] as? Int, 202)
  }
  func testUpload() async throws {
    let inspector = Inspector(captureJSON: true)
    var req = request
    req.httpMethod = "POST"
    let payload = Data(#"{"payload":"secret"}"#.utf8)
    _ = try await session.upload(for: req, from: payload, inspecting: inspector)
    XCTAssertEqual(inspector.traces.first?.status, 202)
    XCTAssertFalse(inspector.traces[0].requestBody.contains("secret"))
  }
  func testConcurrentRequests() async throws {
    let inspector = Inspector(limit: 20, policy: .init(includePath: true))
    let jobs = (1...50).map { i in
      Task {
        let req = URLRequest(url: URL(string: "https://example.test/\(i)")!)
        _ = try await inspector.measure(req) { r in
          try await Task.sleep(nanoseconds: UInt64(51 - i) * 100000)
          return (
            Data(count: i),
            HTTPURLResponse(url: r.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
          )
        }
      }
    }
    for job in jobs { try await job.value }
    XCTAssertEqual(inspector.traces.count, 20)
    XCTAssertEqual(Set(inspector.traces.map(\.id)).count, 20)
    for row in inspector.traces {
      XCTAssertFalse(row.pending)
      XCTAssertEqual(row.endpoint, "example.test/\(row.bytes)")
    }
  }
  func testCancellation() async {
    let inspector = Inspector()
    let job = Task {
      try await inspector.measure(request) { _ in
        try await Task.sleep(nanoseconds: 5_000_000_000)
        throw URLError(.timedOut)
      }
    }
    await Task.yield()
    job.cancel()
    do {
      _ = try await job.value
      XCTFail()
    } catch { XCTAssertTrue(error is CancellationError) }
    XCTAssertEqual(inspector.traces.first?.failure, "Cancelled")
  }
}
