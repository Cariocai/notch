import Foundation

struct UpdateInfo: Decodable {
    let version: String
    let build: Int
    let url: String
    let notes: String?
}

/// 轻量更新检查：GET 一个 JSON 更新源，比较 CFBundleShortVersionString。
/// 更新源 URL 存在 UserDefaults（设置里可填），未配置时不检查。
enum UpdateChecker {
    static let urlKey = "updateFeedURL"

    static var feedURL: String {
        get { UserDefaults.standard.string(forKey: urlKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: urlKey) }
    }

    private static let lastPromptKey = "updateLastPromptDay"

    /// 同一天只提示一次，避免每次启动都弹。
    static var shouldPromptToday: Bool {
        let today = Int(Date().timeIntervalSince1970 / 86400)
        let last = UserDefaults.standard.integer(forKey: lastPromptKey)
        return last != today
    }

    static func markPrompted() {
        let today = Int(Date().timeIntervalSince1970 / 86400)
        UserDefaults.standard.set(today, forKey: lastPromptKey)
    }

    static func check(completion: @escaping (Result<UpdateInfo?, Error>) -> Void) {
        guard let feed = URL(string: feedURL), !feedURL.isEmpty else {
            completion(.success(nil))
            return
        }
        URLSession.shared.dataTask(with: feed) { data, _, error in
            if let error { completion(.failure(error)); return }
            guard let data,
                  let info = try? JSONDecoder().decode(UpdateInfo.self, from: data) else {
                completion(.success(nil))
                return
            }
            let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
            if Self.isNewer(info.version, than: current) {
                completion(.success(info))
            } else {
                completion(.success(nil))
            }
        }.resume()
    }

    private static func isNewer(_ a: String, than b: String) -> Bool {
        let av = a.split(separator: ".").compactMap { Int($0) }
        let bv = b.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(av.count, bv.count) {
            let x = i < av.count ? av[i] : 0
            let y = i < bv.count ? bv[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
