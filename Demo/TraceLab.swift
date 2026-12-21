import SwiftUI
import TraceKit
import TraceKitUI

enum Scenario: String, CaseIterable {
  case browse = "List products"
  case create = "Create order"
  case update = "Replace profile"
  case edit = "Edit cart"
  case remove = "Delete item"
  case head = "Headers only"
  case login = "Masked credentials"
  case missing = "Missing product"
  case quota = "Rate limit"
  case crash = "Server error"
  case slow = "Slow response"
  case offline = "Offline"
  case timeout = "Timeout"
  case cancel = "Cancel request"
  case binary = "Binary file"
  case live = "Live HTTPS"
  var spec: (String, String, Int, String) {
    switch self {
    case .browse:
      return (
        "GET", "products?page=1", 200,
        #"[{"name":"Studio Headphones","price":179},{"name":"USB Hub","price":39}]"#
      )
    case .create: return ("POST", "orders", 201, #"{"order":482,"state":"confirmed"}"#)
    case .update: return ("PUT", "profile", 200, #"{"saved":true}"#)
    case .edit: return ("PATCH", "cart", 200, #"{"quantity":2}"#)
    case .remove: return ("DELETE", "items/12", 204, "")
    case .head: return ("HEAD", "health", 200, "")
    case .login: return ("POST", "login", 401, #"{"error":"Invalid credentials"}"#)
    case .missing: return ("GET", "products/404", 404, #"{"error":"Product not found"}"#)
    case .quota: return ("GET", "reports", 429, #"{"retry_in":30}"#)
    case .crash: return ("GET", "billing", 500, #"{"error":"Service unavailable"}"#)
    case .slow: return ("GET", "inventory", 200, #"{"available":18}"#)
    case .binary: return ("GET", "files/2", 200, "")
    case .live: return ("GET", "todos/1", 200, "")
    default: return ("GET", String(describing: self).lowercased(), 0, "")
    }
  }
  var request: URLRequest {
    let base = self == .live ? "https://jsonplaceholder.typicode.com/" : "https://demo.test/"
    var req = URLRequest(url: URL(string: base + spec.1)!, timeoutInterval: 10)
    req.httpMethod = spec.0
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    let payload: String
    switch self {
    case .create: payload = #"{"product":12,"quantity":1}"#
    case .update: payload = #"{"name":"Alex","email":"demo@example.com"}"#
    case .edit: payload = #"{"quantity":2}"#
    case .login:
      req.setValue("Bearer demo-only", forHTTPHeaderField: "Authorization")
      payload = #"{"user":"guest","password":"example"}"#
    default: return req
    }
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = Data(payload.utf8)
    return req
  }
  static func send(_ req: URLRequest) async throws -> (Data, URLResponse) {
    guard let url = req.url else { throw URLError(.badURL) }
    if url == live.request.url { return try await URLSession.shared.data(for: req) }
    guard let sample = allCases.first(where: { $0.request.url == url }) else {
      throw URLError(.unsupportedURL)
    }
    try await Task.sleep(
      nanoseconds: sample == .slow || sample == .cancel
        ? 3_000_000_000 : UInt64.random(in: 100...650) * 1_000_000)
    if sample == .offline { throw URLError(.notConnectedToInternet) }
    if sample == .timeout { throw URLError(.timedOut) }
    var fields = [
      "Content-Type": sample == .binary ? "application/octet-stream" : "application/json"
    ]
    if sample == .quota { fields["Retry-After"] = "30" }
    let response = HTTPURLResponse(
      url: url, statusCode: sample.spec.2, httpVersion: "HTTP/1.1", headerFields: fields)!
    return (
      sample == .binary ? Data(repeating: 0xff, count: 8192) : Data(sample.spec.3.utf8), response
    )
  }
}

@main struct TraceLab: App {
  var body: some Scene { WindowGroup { Dashboard() } }
}

private final class Controls: ObservableObject {
  @Published var showLab = false
  @Published var seeded = false
}

struct Dashboard: View {
  @StateObject private var kit = Inspector(captureJSON: true, policy: .init(includePath: true)) {
    try await Scenario.send($0)
  }
  @StateObject private var ui = Controls()
  func run(_ sample: Scenario) {
    let task = Task { _ = try? await kit.data(for: sample.request) }
    if sample == .cancel {
      Task {
        try? await Task.sleep(nanoseconds: 180_000_000)
        task.cancel()
      }
    }
  }
  var body: some View {
    TraceInspectorView(
      kit, title: "Trace Lab", scenarios: { ui.showLab = true },
      repeatScenario: { row in
        if let item = Scenario.allCases.first(where: {
          row.endpoint
            == (($0.request.url?.host ?? "") + "/" + $0.spec.1.components(separatedBy: "?")[0]
              + ($0.request.url?.query == nil ? "" : "?[hidden]"))
        }) {
          run(item)
        }
      }
    )
    .onAppear {
      guard !ui.seeded else { return }
      ui.seeded = true
      [Scenario.missing, .slow, .edit, .create, .login, .browse].forEach(run)
    }
    .sheet(isPresented: $ui.showLab) {
      NavigationStack {
        List {
          if !kit.recording { Button("Resume recording") { kit.recording = true } }
          Section {
            Button {
              Scenario.allCases.dropLast().forEach(run)
              reset()
            } label: {
              Label("Run all 15 scenarios", systemImage: "play.circle.fill").font(.headline).frame(
                maxWidth: .infinity
              ).padding(.vertical, 6)
            }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
              .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
          } footer: {
            Text("Runs in parallel on this device. No internet required.")
          }
          .disabled(!kit.recording)
          group(
            "HTTP errors", [.login, .missing, .quota, .crash], "exclamationmark.triangle.fill",
            .orange)
          group(
            "Network conditions", [.slow, .offline, .timeout, .cancel], "waveform.path.ecg", .purple
          )
          group(
            "Requests", [.browse, .create, .update, .edit, .remove, .head, .binary],
            "arrow.up.arrow.down", .blue)
          Section("External • jsonplaceholder.typicode.com") {
            Button("Send live GET /todos/1") {
              run(.live)
              reset()
            }.disabled(!kit.recording)
          }
        }.navigationTitle("Scenarios").toolbar { Button("Done") { ui.showLab = false } }
      }
    }
  }
  func group(_ title: String, _ items: [Scenario], _ symbol: String, _ color: Color) -> some View {
    Section(title) {
      ForEach(items, id: \.self) { item in
        Button {
          run(item)
          reset()
        } label: {
          HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline.bold()).foregroundStyle(.white)
              .frame(width: 30, height: 30).background(
                color.gradient, in: RoundedRectangle(cornerRadius: 8))
            Text(item.rawValue).foregroundStyle(.primary)
            Spacer()
            Text(item.spec.2 >= 400 ? String(item.spec.2) : item.spec.0).font(
              .caption.monospaced().bold()
            ).foregroundStyle(.secondary)
          }.padding(.vertical, 2)
        }.buttonStyle(.plain)
      }
    }.disabled(!kit.recording)
  }
  func reset() {
    ui.showLab = false
  }
}
