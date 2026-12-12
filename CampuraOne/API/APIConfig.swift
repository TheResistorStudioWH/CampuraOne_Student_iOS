//
//  APIConfig.swift
//  CampuraOne
//
//  Created by LShayc1own on 25/05/2026.
//


import Foundation

enum APIConfig {

    enum ConfigurationError: LocalizedError {
        case missingBaseURL
        case invalidBaseURL(String)

        var errorDescription: String? {
            switch self {
            case .missingBaseURL:
                String(localized: "缺少学校服务器地址。请在构建配置中设置 CAMPURA_API_BASE_URL。")
            case .invalidBaseURL(let value):
                String(localized: "学校服务器地址无效：\(String(describing: value))。请使用仅含 HTTPS 域名的根地址。")
            }
        }
    }

    /// Offline previews never contact a school server. This origin is reserved
    /// for preview-only path construction and is not a production fallback.
    static let previewBaseURL = "https://preview.invalid"

    static var isPreviewProcess: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || ProcessInfo.processInfo.arguments.contains("--campura-preview")
            || Bundle.main.bundleIdentifier == "com.LX.CampuraOne.demo"
        #else
        false
        #endif
    }

    /// School-specific builds provide an HTTPS origin through Info.plist.
    /// There is deliberately no fallback to a shared production server.
    static func normalizedBaseURL(_ rawValue: String?) throws -> String {
        guard let rawValue else { throw ConfigurationError.missingBaseURL }
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ConfigurationError.missingBaseURL }
        guard value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              value.rangeOfCharacter(from: .controlCharacters) == nil,
              value.lowercased().hasPrefix("https://") else {
            throw ConfigurationError.invalidBaseURL(value)
        }
        guard var components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw ConfigurationError.invalidBaseURL(value)
        }
        let path = components.path
        guard path.isEmpty || path == "/" else {
            throw ConfigurationError.invalidBaseURL(value)
        }
        if let port = components.port {
            guard (1...65535).contains(port) else {
                throw ConfigurationError.invalidBaseURL(value)
            }
        } else if value.split(separator: "/", omittingEmptySubsequences: false).dropFirst(2).first?.hasSuffix(":") == true {
            throw ConfigurationError.invalidBaseURL(value)
        }
        components.scheme = "https"
        components.host = host.lowercased()
        if components.port == 443 { components.port = nil }
        components.path = ""
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw ConfigurationError.invalidBaseURL(value) }
        return url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func configuredBaseURL(in bundle: Bundle = .main) throws -> String {
        try normalizedBaseURL(bundle.object(forInfoDictionaryKey: "CampuraAPIBaseURL") as? String)
    }

    /// A saved token may only be reused by the exact school origin that issued it.
    static func tokenBelongsToBaseURL(_ token: String?, origin: String?, baseURL: String) -> Bool {
        guard let token, !token.isEmpty, !baseURL.isEmpty else { return false }
        return origin == baseURL
    }

    static var configurationError: ConfigurationError? {
        guard !isPreviewProcess else { return nil }
        do {
            _ = try configuredBaseURL()
            return nil
        } catch {
            return error as? ConfigurationError ?? .invalidBaseURL("")
        }
    }

    /// Live callers are gated by the app configuration screen before reaching
    /// this value. An invalid live configuration therefore yields no origin
    /// instead of silently connecting to another server.
    static var baseURL: String {
        if isPreviewProcess { return previewBaseURL }
        return (try? configuredBaseURL()) ?? ""
    }
    
    static func api_download(_ path: String, baseURL: String? = nil) -> String {
        (baseURL ?? self.baseURL) + "/api/download" + path
    }
    
    static func api_upload(_ path: String) -> String {
        baseURL + "/api/upload" + path
    }
    
    static func api_auth(_ path: String) -> String {
        baseURL + "/api/auth/user/student" + path
    }

    static func api_ai(_ path: String) -> String {
        baseURL + "/api/OnlyAI" + path
    }

    static func api_navigation(_ path: String) -> String {
        baseURL + "/api/navigation" + path
    }

    enum NavigationPath {
        static let plan = "/plan.php"
        static let preferences = "/preferences.php"
        static let feedback = "/feedback.php"
    }

    enum AIPath {
        static let announcementSummary = "/announcement_summary.php"
    }
    
    enum DLPath {
        static let currentUser = "/user_profile.php"
        static let studentProfile = "/student_profile.php"
        
        static let school = "/school_profile.php"
        static let campuses = "/campuses.php"
        static let campusMap = "/campus_map.php"
        static let schoolCalendar = "/school_calendar.php"
        
        static let courseTable = "/course_table.php"
        
        static let shops = "/main_shops.php"
        static let subShops = "/sub_shops.php"
        
        static let products = "/products.php"
        static let productCategories = "/product_categories.php"
        
        static let advertisements = "/advertisements.php"
        static let promotions = "/promotions.php"
        
        static let announcements = "/announcements.php"
        
        static let search = "/search.php"
    }
    
    enum ULPath {
        
    }
    
    enum AuthPath {
        static let login = "/login.php"
    }
}
