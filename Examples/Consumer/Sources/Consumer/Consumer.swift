import Foundation
import TraceKit
import TraceKitUI

/// Standalone smoke test. The custom transport keeps it offline.
@main struct Consumer {
  @MainActor static func main() async throws {
    let inspector = Inspector(policy: .init(allowedHosts: ["example.test"])) { request in
      let response = HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
      return (Data("hello".utf8), response)
    }
    let screen = TraceInspectorView(inspector)
    let (data, _) = try await inspector.data(
      for: URLRequest(url: URL(string: "https://example.test/items")!))
    precondition(data == Data("hello".utf8) && inspector.traces.first?.status == 200)
    withExtendedLifetime(screen) { print(inspector.reportJSON()) }
  }
}
