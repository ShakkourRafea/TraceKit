# TraceKit

[![CI](https://github.com/ShakkourRafea/TraceKit/actions/workflows/ci.yml/badge.svg)](https://github.com/ShakkourRafea/TraceKit/actions/workflows/ci.yml) · [Releases](https://github.com/ShakkourRafea/TraceKit/releases) · [MIT](LICENSE)

Inspect async HTTP traffic inside a Swift app. Use **TraceKit** for capture and **TraceKitUI** for an optional SwiftUI inspector. Works with iOS 16+ and macOS 13+. Swift 5.9 package with no external dependencies.

## Add to an existing app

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

## Run Trace Lab

Open **Demo/TraceLab.xcodeproj**, select TraceLab and an iPhone simulator running iOS 16 or newer, then press Command-R. Keep the parent directory intact. The project references the local package one level up.

## A 60-second demo

1. Five simulated calls start on launch. Open POST /login to see the 401 response and masked credentials.
2. Choose Run scenarios → Run all 15 in parallel. Watch requests finish out of order. Each trace has a UUID so an older response updates its own row.
3. Filter by Failed. Compare a 429 with a Retry-After header to a timeout with no HTTP response. Switch to Slow for the three-second inventory request.
4. Search for cart, inspect the PATCH body, then run it again. Share summary exports only the method, endpoint, outcome, time and size.
5. Optionally send a live GET to jsonplaceholder.typicode.com. All other scenarios use an in-process simulation, including offline, timeout, cancellation, binary data, HEAD, PUT and DELETE.

## Verify the package

Run `swift test` in this directory on macOS. The tests exercise a URLSession with a local URLProtocol stub, concurrent eviction, cancellation, uploads, filtering, masking, pause, clearing and export.

Run `cd Examples/Consumer && swift run Consumer` for a separate Swift package that imports both public products, creates the inspector screen and checks an offline HTTP result. The iOS demo uses the same public API.

## Continuous integration and releases

GitHub Actions runs the test suite, the independent consumer and a Release build of Trace Lab for the iOS simulator on pull requests, pushes to main and version tags. For a release, commit notes in `Releases/vX.Y.Z.md`, wait for main to pass, then push the matching annotated tag. The publish job checks the tag and notes before creating a GitHub Release. Swift Package Manager resolves versions from Git tags.

## License

[MIT](LICENSE) © Rafea Shakkour
