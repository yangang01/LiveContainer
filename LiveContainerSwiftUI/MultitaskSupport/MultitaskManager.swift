//
//  MultitaskManager.swift
//  LiveContainer
//
//  Created by s s on 2026/3/20.
//

import Combine
import Foundation

extension Notification.Name {
    static let endMultitaskSession = Notification.Name("LCEndMultitaskSession")
}

enum MultitaskMode : Int {
    case virtualWindow = 0
    case nativeWindow = 1
}

@objc class MultitaskManager: NSObject, ObservableObject {
    static let shared = MultitaskManager()
    @Published private var usingMultitaskContainers: Set<String> = []
    private static let openSessionKey = "LCMultitaskSessionHadRunningTasks"
    private var hasEndedSessionNotice = false

    override init() {
        super.init()
        hasEndedSessionNotice = UserDefaults.standard.bool(forKey: Self.openSessionKey)
        UserDefaults.standard.removeObject(forKey: Self.openSessionKey)
    }

    func consumeEndedSessionNotice() -> Bool {
        defer { hasEndedSessionNotice = false }
        return hasEndedSessionNotice && usingMultitaskContainers.isEmpty
    }

    @objc class func registerMultitaskContainer(container: String) {
        let manager = shared
        let wasEmpty = manager.usingMultitaskContainers.isEmpty
        manager.usingMultitaskContainers.insert(container)
        if wasEmpty { UserDefaults.standard.set(true, forKey: openSessionKey) }
    }

    @objc class func unregisterMultitaskContainer(container: String) {
        let manager = shared
        if manager.usingMultitaskContainers.remove(container) != nil,
           manager.usingMultitaskContainers.isEmpty {
            UserDefaults.standard.removeObject(forKey: openSessionKey)
        }
    }

    @objc class func isUsing(container: String) -> Bool {
        shared.usingMultitaskContainers.contains(container)
    }

    @objc class func isMultitasking() -> Bool {
        !shared.usingMultitaskContainers.isEmpty
    }
}
