import Foundation

// shortcut: the API on this Mac, which only the simulator reaches; a real phone needs the server's address.
nonisolated let apiBase = "http://localhost:5080"

// Ephemeral, so the health records the API returns are never cached on disk.
nonisolated let apiSession = URLSession(configuration: .ephemeral)

// The server answered with an error; no answer at all comes as a URLError.
nonisolated struct HTTPError: Error {
    let status: Int
}

nonisolated func apiRequest(_ method: String, _ path: String, body: Data? = nil, token: String? = nil) async throws -> Data {
    var request = URLRequest(url: URL(string: apiBase + path)!, timeoutInterval: 30)
    request.httpMethod = method
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let body {
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await apiSession.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else { throw HTTPError(status: status) }
    return data
}
