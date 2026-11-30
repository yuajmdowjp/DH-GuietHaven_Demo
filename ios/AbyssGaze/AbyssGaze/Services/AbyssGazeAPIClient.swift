import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case invalidResponse(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "無效的後端 API 位址"
        case .invalidResponse(let code): return "伺服器回應錯誤 (HTTP \(code))"
        }
    }
}

final class AbyssGazeAPIClient {
    private let session: URLSession
    var baseURLString: String

    init(baseURLString: String = "http://127.0.0.1:8000", session: URLSession = .shared) {
        self.baseURLString = baseURLString
        self.session = session
    }

    func checkHealth() async -> Bool {
        guard let url = URL(string: "\(baseURLString)/health") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2.0
        do {
            let (_, response) = try await session.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func startSession(_ payload: SessionStartRequest) async throws -> SessionStartResponse {
        try await post(path: "/api/v1/sessions/start", body: payload)
    }

    func sendTelemetry(_ payload: GazeTelemetryRequest) async throws -> GazeTelemetryResponse {
        try await post(path: "/api/v1/telemetry/gaze", body: payload)
    }

    func verifyUnlock(_ payload: UnlockChallengeRequest) async throws -> UnlockChallengeResponse {
        try await post(path: "/api/v1/intervention/unlock", body: payload)
    }

    func fetchSummary(sessionId: String) async throws -> SessionSummaryResponse {
        guard let url = URL(string: "\(baseURLString)/api/v1/sessions/\(sessionId)/summary") else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3.0
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw APIError.invalidResponse(code)
        }
        return try JSONDecoder().decode(SessionSummaryResponse.self, from: data)
    }

    private func post<Req: Encodable, Res: Decodable>(path: String, body: Req) async throws -> Res {
        guard let url = URL(string: "\(baseURLString)\(path)") else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 3.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw APIError.invalidResponse(code)
        }
        return try JSONDecoder().decode(Res.self, from: data)
    }
}
