# TraceKit

**Inspect HTTP requests inside your Swift app.** See which endpoint failed, how long it took, and what the server returned without leaving the screen you’re debugging.

[![CI](https://github.com/ShakkourRafea/TraceKit/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ShakkourRafea/TraceKit/actions/workflows/ci.yml) [![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](Package.swift) [![License](https://img.shields.io/badge/License-MIT-1565C0)](LICENSE)

<p align="center">
  <a href="Media/overview.png"><img src="Media/overview.png" width="30%" alt="Trace Lab activity, request timings and status codes"></a>
  <a href="Media/details.png"><img src="Media/details.png" width="30%" alt="Login request with masked password and a 401 response"></a>
  <a href="Media/dark.png"><img src="Media/dark.png" width="30%" alt="Trace Lab in dark mode"></a>
</p>

**[Watch the 19-second iPhone demo](Media/TraceLab.mp4)** · [Scenarios](Media/scenarios.png) · [Try Trace Lab](#try-trace-lab) · [Install](#install) · [Privacy](#capture-boundaries) · [Releases](https://github.com/ShakkourRafea/TraceKit/releases)

## Try Trace Lab

Open [TraceLab.xcodeproj](Demo/TraceLab.xcodeproj) from a local checkout, select an iPhone simulator and press **⌘R**. Six simulated requests start automatically. No backend or API key is required.

1. Select **Failed** and open **POST /login**. Compare the masked password with the server’s 401 response.
2. Choose **Run scenarios → Run all 15 scenarios**. Compare a 429 response with a timeout. One has a server response and the other has none.
3. Select **Slow** to find the three-second inventory request. Search for **cart** to inspect a PATCH payload and replay the simulation.

The optional live GET contacts jsonplaceholder.typicode.com. All 15 simulations run locally. The screenshots and recording show the demo on the main branch. The published 0.2.0 package has the earlier visual design.

## How it works

| Component | Responsibility |
| --- | --- |
| [TraceKit](Sources/TraceKit) | Instruments selected async calls, preserves the caller’s response and errors, and stores a bounded in-memory history. |
| [TraceKitUI](Sources/TraceKitUI) | Observes the inspector, filters traffic and displays request details in SwiftUI or a UIKit hosting controller. |
| [Trace Lab](Demo/TraceLab.swift) | Injects simulated responses, latency and failures through the same transport interface used by a real app. |

Each request receives a UUID before its transport begins. A completion updates only the matching entry. If the user clears history while calls are in flight, those entries stay cleared. The [concurrency test](Tests/TraceKitTests/IntegrationTests.swift) runs 50 calls against a 20-entry limit and checks each retained response against its original route.

## Install

Requires Swift 5.9+, iOS 16+ or macOS 13+. No third-party dependencies.

In Xcode choose File → Add Package Dependencies and paste `https://github.com/ShakkourRafea/TraceKit.git`. Select version 0.2.0 or later within the 0.2 series. For a Swift package manifest, add this dependency.

```swift
.package(url: "https://github.com/ShakkourRafea/TraceKit.git", .upToNextMinor(from: "0.2.0"))
```

For a local checkout, choose File → Add Package Dependencies → Add Local. Select the **TraceKit** folder containing Package.swift. Add TraceKit to your app target and include TraceKitUI if you want the screen. Keep the package outside your app's source folders.

Keep one inspector per network client. The example below restricts capture to your API hostname. Replace api.example.com with your own host.

```swift
import Foundation
#if DEBUG
import TraceKit
import TraceKitUI
#endif

@MainActor
final class APIClient {
    let session: URLSession
    #if DEBUG
    let inspector = Inspector(
        limit: 100,
        policy: CapturePolicy(allowedHosts: ["api.example.com"])
    )
    #endif

    init(session: URLSession = .shared) { self.session = session }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        #if DEBUG
        return try await session.data(for: request, inspecting: inspector)
        #else
        return try await session.data(for: request)
        #endif
    }
}
```

In your SwiftUI debug menu, present the same instance used by the client.

```swift
#if DEBUG
.sheet(isPresented: $showNetwork) {
    TraceInspectorView(client.inspector)
}
#endif
```

In UIKit, present the inspector from a view controller with SwiftUI imported.

```swift
#if DEBUG
present(UIHostingController(rootView: TraceInspectorView(client.inspector)), animated: true)
#endif
```

## Other integration options

Choose a single capture point per call to avoid duplicate rows.

- Wrap a configured session with `let inspector = Inspector(session: session)`, then call `try await inspector.data(for: request)`.
- Upload with `try await session.upload(for: request, fromFile: fileURL, inspecting: inspector)`. Use `from: data` for in-memory uploads. Upload bodies are omitted.
- Wrap a custom async client with `try await inspector.measure(request) { req in try await client.send(req) }`. The closure must return Data and URLResponse. Do not wrap a client that already records the same request.
- Observe `inspector.$traces` from Combine. Set `recording = false` to pause new entries. Call `clear()` to remove existing entries, including pending ones. Neither action cancels the network call.

## Capture boundaries

Only explicitly instrumented calls appear. TraceKit does not install a global interceptor. It shows the initial request and final response, without intermediate redirects, wire-level headers, DNS or TLS timings. Duration covers the async transport. Byte counts reflect returned Data. HTTP errors remain ordinary responses and transport errors propagate unchanged.

The default history holds the 100 newest requests in memory. Older requests can be evicted while pending. The host remains visible. Paths are hidden unless includePath is true. Query values are always omitted. Host matching is exact and case insensitive. Excluded requests still run. The allowlist checks the initial URL only.

JSON previews are off by default. Enabling captureJSON allows previews of JSON objects and arrays up to 16 KiB, capped at 4096 output bytes. Common sensitive keys are masked recursively. Add your own through additionalSensitiveKeys. Masking can miss secrets in text or unexpected fields. Header names and selected content metadata remain visible. Use test data and keep inspection in debug builds.

The toolbar shares JSON metrics for the entire retained history, excluding URLs, headers and bodies. A single trace summary includes its visible endpoint. Review summaries before sharing. There is no automatic export.

## Verify the package

Run `swift test` in this directory on macOS. The tests exercise a URLSession with a local URLProtocol stub, concurrent eviction, cancellation, uploads, filtering, masking, pause, clearing and export.

Run `cd Examples/Consumer && swift run Consumer` for a separate Swift package that imports both public products, creates the inspector screen and checks an offline HTTP result. The iOS demo uses the same public API.

## Continuous integration and releases

GitHub Actions runs the test suite, the independent consumer and a Release build of Trace Lab for the iOS simulator on pull requests, pushes to main and version tags. For a release, commit notes in `Releases/vX.Y.Z.md`, wait for main to pass, then push the matching annotated tag. The publish job checks the tag and notes before creating a GitHub Release. Swift Package Manager resolves versions from Git tags.

## License

[MIT](LICENSE) © Rafea Shakkour
