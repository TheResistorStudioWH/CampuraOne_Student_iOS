import Foundation

@main
struct APIConfigurationChecks {
    static func main() throws {
        func rejects(_ value: String?, _ label: String) {
            do {
                _ = try APIConfig.normalizedBaseURL(value)
                preconditionFailure("Accepted invalid school URL: \(label)")
            } catch { }
        }

        func accepts(_ value: String, as expected: String) throws {
            let actual = try APIConfig.normalizedBaseURL(value)
            precondition(actual == expected, "Unexpected normalized URL: \(actual)")
        }

        try accepts("https://school.example.edu", as: "https://school.example.edu")
        try accepts("HTTPS://School.Example.EDU/", as: "https://school.example.edu")
        try accepts(" https://school.example.edu/ ", as: "https://school.example.edu")
        try accepts("https://school.example.edu:8443", as: "https://school.example.edu:8443")
        try accepts("https://school.example.edu:443", as: "https://school.example.edu")

        rejects(nil, "missing")
        rejects("", "empty")
        rejects("   ", "whitespace")
        rejects("http://school.example.edu", "HTTP")
        rejects("school.example.edu", "missing scheme")
        rejects("https://user:password@school.example.edu", "credentials")
        rejects("https://school.example.edu/api", "path")
        rejects("https://school.example.edu?schoolID=1", "query")
        rejects("https://school.example.edu?", "empty query")
        rejects("https://school.example.edu#fragment", "fragment")
        rejects("https://school.example.edu#", "empty fragment")
        rejects("https:///api", "missing host")
        rejects("https://school.example.edu:", "empty port")
        rejects("https://school.example.edu:0", "zero port")
        rejects("https://school.example.edu:65536", "out-of-range port")
        rejects("https://school.example.edu /", "embedded whitespace")
        rejects("https://school.example.edu\\api", "backslash path")

        let school = try APIConfig.normalizedBaseURL("https://school.example.edu")
        precondition(APIConfig.tokenBelongsToBaseURL(
            "header.payload.signature", origin: school, baseURL: school
        ))
        precondition(!APIConfig.tokenBelongsToBaseURL(
            "header.payload.signature", origin: "https://old-school.example.edu", baseURL: school
        ))
        precondition(!APIConfig.tokenBelongsToBaseURL(nil, origin: school, baseURL: school))
        precondition(!APIConfig.tokenBelongsToBaseURL("", origin: school, baseURL: school))
        precondition(!APIConfig.tokenBelongsToBaseURL(
            "header.payload.signature", origin: school, baseURL: ""
        ))
        precondition(APIConfig.api_download(APIConfig.DLPath.school, baseURL: school)
            == school + "/api/download/school_profile.php")
        print("PASS: school API base URL configuration and token origin binding")
    }
}
