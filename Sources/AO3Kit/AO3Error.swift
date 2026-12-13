import Foundation

public enum AO3Error: Error, LocalizedError, Equatable {
    case http(Int)
    case rateLimited(retryAfter: TimeInterval?)
    /// The work is visible to logged-in users only.
    case restricted
    case notFound
    case parse(String)
    case loginFailed
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .http(let code):
            return "AO3 zwróciło błąd HTTP \(code)."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "AO3 ogranicza liczbę zapytań. Spróbuj ponownie za \(Int(retryAfter)) s."
            }
            return "AO3 ogranicza liczbę zapytań. Spróbuj ponownie za chwilę."
        case .restricted:
            return "Ten utwór jest dostępny tylko dla zalogowanych użytkowników AO3 (decyzja autora)."
        case .notFound:
            return "Nie znaleziono utworu – mógł zostać usunięty lub ukryty."
        case .parse(let detail):
            return "Nie udało się odczytać strony AO3: \(detail)"
        case .loginFailed:
            return "Logowanie nie powiodło się – sprawdź nazwę użytkownika i hasło."
        case .network(let detail):
            return "Błąd sieci: \(detail)"
        }
    }
}
