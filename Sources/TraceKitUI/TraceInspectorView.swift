import SwiftUI
import TraceKit

private final class Controls: ObservableObject {
  @Published var filter = "All"
  @Published var search = ""
  @Published var confirm = false
}

/// Present in a sheet or host in a UIHostingController. Own the inspector outside the view.
@MainActor public struct TraceInspectorView: View {
  @ObservedObject private var kit: Inspector
  private let title: String
  private let action: (() -> Void)?
  private let repeatScenario: ((Trace) -> Void)?
  public init(
    _ inspector: Inspector, title: String = "Network", scenarios: (() -> Void)? = nil,
    repeatScenario: ((Trace) -> Void)? = nil
  ) {
    self.kit = inspector
    self.title = title
    self.action = scenarios
    self.repeatScenario = repeatScenario
  }
  @StateObject private var ui = Controls()
  var rows: [Trace] {
    kit.traces.filter {
      (ui.filter == "All" || (ui.filter == "Failed" ? $0.failed : ($0.milliseconds ?? 0) >= 1000))
        && (ui.search.isEmpty || $0.summary.localizedCaseInsensitiveContains(ui.search))
    }
  }
  public var body: some View {
    NavigationStack {
      List {
        Section {
          VStack(spacing: 20) {
            HStack {
              Label(
                kit.recording ? "Recording" : "Paused",
                systemImage: kit.recording ? "waveform" : "pause.fill"
              ).foregroundStyle(.mint)
              Spacer()
              Text("TRACEKIT  /  02").font(.caption.monospaced().bold())
            }
            HStack {
              metric("Requests", kit.traces.count)
              metric("Failed", kit.traces.filter(\.failed).count)
              metric("In flight", kit.traces.filter(\.pending).count)
            }
            if let action {
              Button {
                ui.filter = "All"
                ui.search = ""
                action()
              } label: {
                Label("Run scenarios", systemImage: "play.fill").bold().frame(maxWidth: .infinity)
              }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black).controlSize(
                .large)
            }
          }.padding(18).foregroundStyle(.white)
        }.listRowInsets(EdgeInsets()).listRowBackground(Color(red: 0.04, green: 0.10, blue: 0.19))
        Section {
          Picker("Filter", selection: $ui.filter) {
            ForEach(["All", "Failed", "Slow"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
          if rows.isEmpty {
            Text(
              ui.filter == "Slow"
                ? "No completed requests over 1 second."
                : "No matching requests."
            ).foregroundStyle(.secondary)
          }
          ForEach(rows) { row in
            NavigationLink {
              Details(kit: kit, original: row, run: repeatScenario)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                HStack {
                  Text(row.method).foregroundStyle(.blue)
                  Text(row.result).foregroundStyle(row.failed ? Color.red : Color.green)
                  Spacer()
                  if let ms = row.milliseconds {
                    Text("\(ms) ms").foregroundStyle(.secondary)
                  } else {
                    ProgressView()
                  }
                }.font(.subheadline.monospaced().bold())
                Text(row.endpoint).font(.callout).lineLimit(2)
              }.padding(.vertical, 4)
            }
          }
        }
      }
      .navigationTitle(title)
      .searchable(text: $ui.search, prompt: "Path, method or status")
      .toolbar {
        ShareLink(item: kit.reportJSON()) {
          Label("Share metrics", systemImage: "square.and.arrow.up")
        }.disabled(kit.traces.isEmpty)
        Button(kit.recording ? "Pause" : "Resume") { kit.recording.toggle() }
        Button {
          ui.confirm = true
        } label: {
          Label("Clear history", systemImage: "trash")
        }
      }
      .confirmationDialog("Clear history?", isPresented: $ui.confirm) {
        Button("Clear all traces", role: .destructive) { kit.clear() }
      }

    }
  }
  func metric(_ title: String, _ value: Int) -> some View {
    VStack(alignment: .leading) {
      Text("\(value)").font(.largeTitle.bold().monospacedDigit())
      Text(title).font(.caption).foregroundStyle(.white.opacity(0.8))
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct Details: View {
  @ObservedObject var kit: Inspector
  let original: Trace
  let run: ((Trace) -> Void)?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let row = kit.traces.first { $0.id == original.id } ?? original
    List {
      if kit.traces.contains(where: { $0.id == original.id }) {
        Section("Overview") {
          Text(row.summary).bold()
          Text(row.started.formatted(date: .abbreviated, time: .standard))
          if !row.pending {
            ShareLink(item: row.summary) {
              Label("Share summary", systemImage: "square.and.arrow.up")
            }
          }
          if let run {
            Button("Run scenario again") {
              run(row)
              dismiss()
            }.disabled(!kit.recording || row.pending)
          }
        }
        block("Request headers", row.requestHeaders)
        block("Request body", row.requestBody)
        block("Response headers", row.responseHeaders)
        block("Response body", row.responseBody)
      } else {
        Text("This trace is no longer in history.")
      }
    }.navigationTitle(row.result).textSelection(.enabled)
  }
  func block(_ title: String, _ value: String) -> some View {
    Section(title) { Text(value.isEmpty ? "—" : value).font(.footnote.monospaced()) }
  }
}
