import Foundation
import os

enum Log {
    private static let logger = Logger(subsystem: "com.local.notification-island", category: "main")
    static func info(_ msg: String) { logger.info("\(msg, privacy: .public)") }
    static func warn(_ msg: String) { logger.warning("\(msg, privacy: .public)") }
}
