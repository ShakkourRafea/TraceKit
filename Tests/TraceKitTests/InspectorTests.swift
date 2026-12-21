import TraceKit
import XCTest

private func fixture(_ request: URLRequest) async throws -> (Data, URLResponse) {
  let response = HTTPURLResponse(
    url: request.url!, statusCode: 401, httpVersion: nil, headerFields: ["Set-Cookie": "private"])!
  return (Data(#"{"items":[{"access_token":"private","count":2}]}"#.utf8), response)
}
@MainActor final class InspectorTests: XCTestCase {
  let request = URLRequest(url: URL(string: "https://demo.test/orders?token=private")!)
  func testMaskedPreviewAndOriginalPayload() async throws {
    let kit = Inspector(captureJSON: true) { try await fixture($0) }
    var req = request
    req.setValue("private", forHTTPHeaderField: "Authorization")
    req.httpBody = Data(#"{"password":"private"}"#.utf8)
    let (data, _) = try await kit.data(for: req)
    let item = try XCTUnwrap(kit.traces.first)
    XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("private"))
    XCTAssertTrue(item.failed)
    XCTAssertEqual(item.status, 401)
    XCTAssertTrue(item.responseBody.contains("count"))
    for field in [
      item.requestBody, item.responseBody, item.requestHeaders, item.responseHeaders, item.summary,
    ] {
      XCTAssertFalse(field.contains("private"))
    }
  }
  func testBoundedHistoryAndPause() async throws {
    let kit = Inspector(limit: 1) { try await fixture($0) }
    _ = try await kit.data(for: request)
    _ = try await kit.data(for: request)
    XCTAssertEqual(kit.traces.count, 1)
    XCTAssertFalse(kit.traces[0].responseBody.contains("count"))
    kit.clear()
    kit.recording = false
    let (_, response) = try await kit.data(for: request)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 401)
    XCTAssertTrue(kit.traces.isEmpty)
  }
  func testErrorPropagation() async {
    let kit = Inspector { _ in throw URLError(.timedOut) }
    do {
      _ = try await kit.data(for: request)
      XCTFail()
    } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
    XCTAssertEqual(kit.traces.first?.failure, "Timeout")
  }
  func testClearDuringRequest() async throws {
    let kit = Inspector { req in
      try await Task.sleep(nanoseconds: 30_000_000)
      return try await fixture(req)
    }
    let task = Task { try await kit.data(for: request) }
    while kit.traces.isEmpty { await Task.yield() }
    kit.clear()
    _ = try await task.value
    XCTAssertTrue(kit.traces.isEmpty)
  }
}
