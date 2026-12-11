import Foundation

/// One reading of the aircon from the website.
struct FCUSettings: Equatable {
    var status: Int?
    var setpoint: Double?
    var temp: Double?
    var lighting: Int?
    var speed: Int?
    var mode: Int?      // 1 off, 2 cooling, 3 fan only
    var enable: Int?    // 1 means cooling is allowed

    /// The server sometimes says "Success" but leaves readings out.
    var isComplete: Bool {
        setpoint != nil && lighting != nil && speed != nil && mode != nil && enable != nil
    }

    var modeName: String {
        switch mode {
        case 1: return "Off"
        case 2: return "Cooling"
        case 3: return "Fan Only"
        default: return "Unknown"
        }
    }
}

enum APIError: Error, LocalizedError {
    case invalidToken(String)
    case network(String)
    case server(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .invalidToken(let m): return "Login token not working (\(m))"
        case .network(let m): return "Could not reach the aircon server (\(m))"
        case .server(let c, let m): return "Server error \(c) \(m)"
        case .badResponse: return "The server sent something unexpected"
        }
    }
}

/// Talks to the HKUST aircon website's API with a login token.
struct AirconAPI {
    static let endpoint = URL(string: "https://w5.ab.ust.hk/njggt/api/app/prepaid/fcu-settings")!
    let token: String

    private func request(method: String, body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: Self.endpoint)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return req
    }

    private func send(_ req: URLRequest) async throws -> [String: Any] {
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: req)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: result.0)) as? [String: Any] else {
            throw APIError.badResponse
        }
        let meta = obj["meta"] as? [String: Any]
        let code = (meta?["code"] as? NSNumber)?.intValue ?? -1
        let message = meta?["message"] as? String ?? ""
        if code == 4031 || code == 4032 { throw APIError.invalidToken(message) }
        guard code == 200 else { throw APIError.server(code, message) }
        return obj
    }

    /// Reads the current settings. The server sometimes answers with a 500
    /// error or a broken reply for a few seconds, mostly just after a change,
    /// so those and incomplete readings are tried again a few times before giving up.
    func read(attempts: Int = 3) async throws -> FCUSettings {
        var attempt = 1
        while true {
            do {
                let s = try await readOnce()
                if s.isComplete || attempt >= attempts { return s }
            } catch APIError.invalidToken(let m) {
                throw APIError.invalidToken(m)
            } catch {
                if attempt >= attempts { throw error }
            }
            attempt += 1
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func readOnce() async throws -> FCUSettings {
        let obj = try await send(request(method: "GET"))
        let f = ((obj["data"] as? [String: Any])?["fcu_settings"] as? [String: Any]) ?? [:]
        func int(_ k: String) -> Int? { (f[k] as? NSNumber)?.intValue }
        func dbl(_ k: String) -> Double? { (f[k] as? NSNumber)?.doubleValue }
        return FCUSettings(status: int("Status"), setpoint: dbl("Setpoint"), temp: dbl("Temp"),
                           lighting: int("Lighting"), speed: int("Speed"), mode: int("Mode"),
                           enable: int("Enable"))
    }

    /// Sends a full set of settings. The website only accepts all of them at once.
    func write(lights: Int, mode: Int, setpoint: Double, fan: Int) async throws {
        let payload: [String: Any] = ["fcu_settings": [
            "isLightingOn": lights,
            "mode": mode,
            "temperature": setpoint,
            "fanSpeed": fan
        ]]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await send(request(method: "POST", body: body))
    }
}
