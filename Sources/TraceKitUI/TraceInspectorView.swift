import SwiftUI
import TraceKit

private final class Controls: ObservableObject {
  @Published var filter = "All"
  @Published var search = ""
  @Published var confirm = false
  @Published var path: [UUID] = []
}

extension Trace {
  fileprivate var tint: Color { pending ? .blue : failed ? .red : .green }
  fileprivate var route: String {
    guard let slash = endpoint.firstIndex(of: "/") else { return "/" }
    return String(endpoint[slash...])
  }
  fileprivate var host: String { String(endpoint.prefix { $0 != "/" }) }
  fileprivate var duration: String {
    guard let ms = milliseconds else { return "Running" }
    return ms < 1000 ? "\(ms) ms" : String(format: "%.2f s", Double(ms) / 1000)
  }
  fileprivate var symbol: String {
    pending ? "clock.fill" : failed ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
  }
}

/// Present in a sheet or host in a UIHostingController. Own the inspector outside the view.
@MainActor public struct TraceInspectorView: View {
  @ObservedObject private var kit: Inspector
  private let title: String
  private let action: (() -> Void)?
  private let repeatScenario: ((Trace) -> Void)?
  @StateObject private var ui = Controls()
  public init(
    _ inspector: Inspector, title: String = "Network", scenarios: (() -> Void)? = nil,
    repeatScenario: ((Trace) -> Void)? = nil
  ) {
    kit = inspector
    self.title = title
    action = scenarios
    self.repeatScenario = repeatScenario
  }
  private var rows: [Trace] {
    kit.traces.filter {
      (ui.filter == "All" || (ui.filter == "Failed" ? $0.failed : ($0.milliseconds ?? 0) >= 1000))
        && (ui.search.isEmpty || $0.summary.localizedCaseInsensitiveContains(ui.search))
    }
  }
  public var body: some View {
    NavigationStack(path: $ui.path) {
      List {
        Section { overview }
        Section {
          Picker("Filter", selection: $ui.filter) {
            ForEach(["All", "Failed", "Slow"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
          if rows.isEmpty {
            VStack(spacing: 8) {
              Image(systemName: "tray").font(.title).foregroundStyle(.secondary)
              Text(ui.filter == "Slow" ? "No requests over one second" : "No matching requests")
                .font(.headline)
              Text(
                kit.recording
                  ? "Try a different filter or send a request."
                  : "Resume recording to capture new requests."
              ).font(.subheadline).foregroundStyle(.secondary)
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 20)
          }
          ForEach(rows) { row in
            NavigationLink(value: row.id) { RequestRow(row: row) }
          }
        }
      }
      #if os(iOS)
        .listStyle(.insetGrouped)
      #endif
      .navigationTitle(title)
      .navigationDestination(for: UUID.self) { id in Details(kit: kit, id: id, run: repeatScenario)
      }
      .searchable(text: $ui.search, prompt: "Path, method or status")
      .toolbar {
        Button {
          kit.recording.toggle()
        } label: {
          Label(
            kit.recording ? "Pause" : "Resume",
            systemImage: kit.recording ? "pause.fill" : "play.fill")
        }
        Menu {
          ShareLink(item: kit.reportJSON()) {
            Label("Share metrics", systemImage: "square.and.arrow.up")
          }
          Button(role: .destructive) {
            ui.confirm = true
          } label: {
            Label("Clear history", systemImage: "trash")
          }
        } label: {
          Label("More", systemImage: "ellipsis")
        }.disabled(kit.traces.isEmpty)
      }
      .confirmationDialog("Clear history?", isPresented: $ui.confirm) {
        Button("Clear all traces", role: .destructive) { kit.clear() }
      }
    }
  }
  private var overview: some View {
    let times = kit.traces.compactMap(\.milliseconds).sorted()
    let mid = times.count / 2
    let median = times.isEmpty ? "—" : "\( (times[mid]+times[(times.count-1)/2])/2 )"
    return VStack(spacing: 18) {
      HStack {
        Label("Activity", systemImage: "waveform.path.ecg").font(.headline).foregroundStyle(.blue)
        Spacer()
        HStack(spacing: 6) {
          Circle().fill(kit.recording ? Color.green : Color.orange).frame(width: 8, height: 8)
          Text(kit.recording ? "Recording" : "Paused").font(.subheadline).foregroundStyle(
            .secondary)
        }
      }
      HStack(spacing: 10) {
        metric("Requests", "\(kit.traces.count)", .primary)
        metric("Failed", "\(kit.traces.filter(\.failed).count)", .red)
        metric("Median ms", median, .blue)
      }
      if let action {
        Button {
          ui.filter = "All"
          ui.search = ""
          action()
        } label: {
          Label("Run scenarios", systemImage: "play.fill").font(.headline).frame(
            maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).clipShape(Capsule()).controlSize(.large).tint(
          .blue)
      }
    }.padding(.vertical, 8)
  }
  private func metric(_ title: String, _ value: String, _ tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(value).font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
        .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.5)
      Text(title).font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct RequestRow: View {
  let row: Trace
  var body: some View {
    HStack(spacing: 12) {
      VStack(spacing: 4) {
        if row.pending {
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: row.symbol).font(.title3)
        }
        Text(row.result).font(.caption.bold().monospacedDigit()).minimumScaleFactor(0.65).lineLimit(
          1)
      }.foregroundStyle(row.tint).frame(width: 54, height: 54).background(
        row.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
      VStack(alignment: .leading, spacing: 6) {
        Text(row.route).font(.body.weight(.semibold)).lineLimit(1).truncationMode(.middle)
        HStack(spacing: 6) {
          Text(row.method).font(.caption.bold()).foregroundStyle(.blue)
          Text(row.host).lineLimit(1)
        }.font(.caption).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      Text(row.duration).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
    }.padding(.vertical, 5)
  }
}

private struct Details: View {
  @ObservedObject var kit: Inspector
  let id: UUID
  let run: ((Trace) -> Void)?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    List {
      if let row = kit.traces.first(where: { $0.id == id }) {
        Section {
          RequestRow(row: row)
          LabeledContent("Received", value: "\(row.bytes) bytes")
          LabeledContent("Started", value: row.started.formatted(date: .omitted, time: .standard))
        }
        block("Request body", row.requestBody)
        block("Response body", row.responseBody)
        block("Request headers", row.requestHeaders)
        block("Response headers", row.responseHeaders)
        Section {
          if let run {
            Button {
              run(row)
              dismiss()
            } label: {
              Label("Run scenario again", systemImage: "arrow.clockwise")
            }.disabled(!kit.recording || row.pending)
          }
          if !row.pending {
            ShareLink(item: row.summary) {
              Label("Share summary", systemImage: "square.and.arrow.up")
            }
          }
        }
      } else {
        Text("This trace is no longer in history.")
      }
    }.navigationTitle("Request").textSelection(.enabled)
  }
  private func block(_ title: String, _ value: String) -> some View {
    Section(title) {
      Text(value.isEmpty ? "—" : value).font(.footnote.monospaced()).padding(.vertical, 5)
    }
  }
}
