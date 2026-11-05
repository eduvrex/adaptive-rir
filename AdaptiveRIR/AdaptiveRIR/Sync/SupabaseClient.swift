//
//  SupabaseClient.swift
//  AdaptiveRIR
//
//  Minimal Supabase client over URLSession: GoTrue email auth + PostgREST
//  reads/writes. No SDK dependency; the schema is plain SQL with RLS, so any
//  future client (web app) talks to the same tables.
//

import Foundation

struct SupabaseSession: Codable {
    var accessToken: String
    var refreshToken: String
    var userID: String
    var expiresAt: Date
}

enum SupabaseError: LocalizedError {
    case notConfigured
    case notSignedIn
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Cloud backup isn't configured in this build."
        case .notSignedIn: return "Sign in to sync."
        case .http(let code, let message): return "Supabase error \(code): \(message)"
        }
    }
}

final class SupabaseClient {

    static let shared = SupabaseClient()

    private static let sessionKey = "supabase.session"

    // Build-time configuration: set SupabaseURL and SupabaseAnonKey in
    // Info.plist. Leave them empty and the app runs fully offline with no
    // account UI.
    let projectURL: String = (Bundle.main.infoDictionary?["SupabaseURL"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let anonKey: String = (Bundle.main.infoDictionary?["SupabaseAnonKey"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

    var session: SupabaseSession? {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.sessionKey) else { return nil }
            return try? JSONDecoder().decode(SupabaseSession.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.sessionKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.sessionKey)
            }
        }
    }

    var isConfigured: Bool { !projectURL.isEmpty && !anonKey.isEmpty }
    var isSignedIn: Bool { session != nil }

    // MARK: - Auth

    func signUp(email: String, password: String) async throws {
        _ = try await authRequest(path: "auth/v1/signup", body: ["email": email, "password": password])
    }

    func signIn(email: String, password: String) async throws {
        let json = try await authRequest(path: "auth/v1/token?grant_type=password", body: ["email": email, "password": password])
        try storeSession(from: json)
    }

    func signOut() {
        session = nil
    }

    /// Permanently delete the signed-in account and its rows (App Store
    /// guideline 5.1.1). Backed by the `delete_own_account` SQL function.
    func deleteAccount() async throws {
        try await refreshIfNeeded()
        guard let session, let url = URL(string: "\(projectURL)/rest/v1/rpc/delete_own_account") else {
            throw SupabaseError.notSignedIn
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw SupabaseError.http(status, String(data: data, encoding: .utf8) ?? "delete failed")
        }
        signOut()
    }

    private func refreshIfNeeded() async throws {
        guard let current = session else { throw SupabaseError.notSignedIn }
        guard current.expiresAt.timeIntervalSinceNow < 60 else { return }
        let json = try await authRequest(
            path: "auth/v1/token?grant_type=refresh_token",
            body: ["refresh_token": current.refreshToken]
        )
        try storeSession(from: json)
    }

    private func storeSession(from json: [String: Any]) throws {
        guard let accessToken = json["access_token"] as? String,
              let refreshToken = json["refresh_token"] as? String,
              let expiresIn = json["expires_in"] as? Double,
              let user = json["user"] as? [String: Any],
              let userID = user["id"] as? String else {
            throw SupabaseError.http(200, "Unexpected auth response")
        }
        session = SupabaseSession(
            accessToken: accessToken,
            refreshToken: refreshToken,
            userID: userID,
            expiresAt: Date().addingTimeInterval(expiresIn)
        )
    }

    private func authRequest(path: String, body: [String: Any]) async throws -> [String: Any] {
        guard isConfigured, let url = URL(string: "\(projectURL)/\(path)") else { throw SupabaseError.notConfigured }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(status) else {
            let message = (json["msg"] as? String)
                ?? (json["error_description"] as? String)
                ?? (json["message"] as? String)
                ?? String(data: data, encoding: .utf8) ?? "unknown"
            throw SupabaseError.http(status, message)
        }
        return json
    }

    // MARK: - PostgREST

    /// Upsert rows into a table (on id conflict, merge).
    func upsert(table: String, rows: [[String: Any]]) async throws {
        guard !rows.isEmpty else { return }
        try await refreshIfNeeded()
        guard let session, let url = URL(string: "\(projectURL)/rest/v1/\(table)?on_conflict=id") else {
            throw SupabaseError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONSerialization.data(withJSONObject: rows)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw SupabaseError.http(status, String(data: data, encoding: .utf8) ?? "upsert failed")
        }
    }

    /// Fetch rows updated after a given timestamp.
    func fetch(table: String, since: Date?) async throws -> [[String: Any]] {
        try await refreshIfNeeded()
        guard let session else { throw SupabaseError.notSignedIn }

        var query = "select=*"
        if let since {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            query += "&updated_at=gt.\(formatter.string(from: since))"
        }
        guard let url = URL(string: "\(projectURL)/rest/v1/\(table)?\(query)") else {
            throw SupabaseError.notConfigured
        }

        var request = URLRequest(url: url)
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw SupabaseError.http(status, String(data: data, encoding: .utf8) ?? "fetch failed")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }
}
