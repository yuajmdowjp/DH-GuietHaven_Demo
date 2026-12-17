import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case insecureTransportRequired
    case invalidRoomCode
    case invalidResponse(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "無效的後端 API 位址"
        case .insecureTransportRequired: return "遠端連線僅允許 HTTPS（本機 127.0.0.1 / localhost 僅供除錯使用）"
        case .invalidRoomCode: return "無效的 4 位數自習室房號"
        case .invalidResponse(let code): return "伺服器回應錯誤 (HTTP \(code))"
        }
    }
}

final class AbyssGazeAPIClient {
    private let session: URLSession
    var baseURLString: String
    var sessionToken: String?
    var roomMemberToken: String?

    init(baseURLString: String = "http://127.0.0.1:8000", session: URLSession = .shared) {
        self.baseURLString = baseURLString
        self.session = session
    }

    private func endpointURL(path: String) throws -> URL {
        guard let base = AbyssBackendEndpointPolicy.validatedHTTPBaseURL(from: baseURLString) else {
            let lowered = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lowered.hasPrefix("http://") {
                throw APIError.insecureTransportRequired
            }
            throw APIError.invalidURL
        }
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let existingPath = components?.path == "/" ? "" : (components?.path ?? "")
        components?.path = "\(existingPath)\(normalizedPath)"
        components?.query = nil
        components?.fragment = nil
        guard let finalURL = components?.url else {
            throw APIError.invalidURL
        }
        return finalURL
    }

    func checkHealth() async -> Bool {
        guard let url = try? endpointURL(path: "/health") else { return false }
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
        let res: SessionStartResponse = try await post(path: "/api/v1/sessions/start", body: payload)
        if let tok = res.sessionToken {
            sessionToken = tok
        }
        return res
    }

    func sendTelemetry(_ payload: GazeTelemetryRequest) async throws -> GazeTelemetryResponse {
        try await post(path: "/api/v1/telemetry/gaze", body: payload, bearerToken: sessionToken)
    }

    func verifyUnlock(_ payload: UnlockChallengeRequest) async throws -> UnlockChallengeResponse {
        try await post(path: "/api/v1/intervention/unlock", body: payload, bearerToken: sessionToken)
    }

    func endSession(sessionId: String) async throws -> SessionSummaryResponse {
        guard AbyssBackendEndpointPolicy.isValidSessionIdentifier(sessionId) else {
            throw APIError.invalidURL
        }
        return try await postEmpty(path: "/api/v1/sessions/\(sessionId)/end", bearerToken: sessionToken)
    }

    func createRoom(_ payload: RoomCreateRequest) async throws -> CoFocusRoomResponse {
        let res: CoFocusRoomResponse = try await post(path: "/api/v1/rooms/create", body: payload)
        guard AbyssRoomCodePolicy.isValid(res.roomCode) else {
            throw APIError.invalidRoomCode
        }
        if let tok = res.memberToken {
            roomMemberToken = tok
        }
        return res
    }

    func joinRoom(code: String, payload: RoomJoinRequest) async throws -> CoFocusRoomResponse {
        guard AbyssRoomCodePolicy.isValid(code) else {
            throw APIError.invalidRoomCode
        }
        let res: CoFocusRoomResponse = try await post(path: "/api/v1/rooms/\(code)/join", body: payload)
        guard AbyssRoomCodePolicy.isValid(res.roomCode) else {
            throw APIError.invalidRoomCode
        }
        if let tok = res.memberToken {
            roomMemberToken = tok
        }
        return res
    }

    func startRoomSync(code: String, payload: RoomSyncStartRequest) async throws -> CoFocusRoomResponse {
        guard AbyssRoomCodePolicy.isValid(code) else { throw APIError.invalidRoomCode }
        return try await post(path: "/api/v1/rooms/\(code)/start", body: payload, bearerToken: roomMemberToken)
    }

    func sendRoomHeartbeat(code: String, payload: RoomHeartbeatRequest) async throws -> CoFocusRoomResponse {
        guard AbyssRoomCodePolicy.isValid(code) else { throw APIError.invalidRoomCode }
        return try await post(path: "/api/v1/rooms/\(code)/heartbeat", body: payload, bearerToken: roomMemberToken)
    }

    func nudgeRoomMember(code: String, payload: RoomNudgeRequest) async throws -> RoomNudgeResponse {
        guard AbyssRoomCodePolicy.isValid(code) else { throw APIError.invalidRoomCode }
        return try await post(path: "/api/v1/rooms/\(code)/nudge", body: payload, bearerToken: roomMemberToken)
    }

    func cheerRoomMember(code: String, payload: RoomCheerRequest) async throws -> RoomCheerResponse {
        guard AbyssRoomCodePolicy.isValid(code) else { throw APIError.invalidRoomCode }
        return try await post(path: "/api/v1/rooms/\(code)/cheer", body: payload, bearerToken: roomMemberToken)
    }

    func leaveRoom(code: String) async throws {
        guard AbyssRoomCodePolicy.isValid(code) else { throw APIError.invalidRoomCode }
        let url = try endpointURL(path: "/api/v1/rooms/\(code)/leave")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 2.5
        if let tok = roomMemberToken {
            request.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw APIError.invalidResponse(code)
        }
    }

    func fetchSummary(sessionId: String) async throws -> SessionSummaryResponse {
        guard AbyssBackendEndpointPolicy.isValidSessionIdentifier(sessionId) else {
            throw APIError.invalidURL
        }
        let url = try endpointURL(path: "/api/v1/sessions/\(sessionId)/summary")
        var request = URLRequest(url: url)
        request.timeoutInterval = 3.0
        if let tok = sessionToken {
            request.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw APIError.invalidResponse(code)
        }
        return try JSONDecoder().decode(SessionSummaryResponse.self, from: data)
    }

    private func post<Req: Encodable, Res: Decodable>(
        path: String,
        body: Req,
        bearerToken: String? = nil
    ) async throws -> Res {
        let url = try endpointURL(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 3.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw APIError.invalidResponse(code)
        }
        return try JSONDecoder().decode(Res.self, from: data)
    }

    private func postEmpty<Res: Decodable>(path: String, bearerToken: String?) async throws -> Res {
        let url = try endpointURL(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 2.5
        if let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw APIError.invalidResponse(code)
        }
        return try JSONDecoder().decode(Res.self, from: data)
    }
}
