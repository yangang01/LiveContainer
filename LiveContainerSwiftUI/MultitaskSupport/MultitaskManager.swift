//
//  MultitaskManager.swift
//  LiveContainer
//
//  Created by s s on 2026/3/20.
//

import Combine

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

    @objc class func registerMultitaskContainer(container: String) {
        shared.usingMultitaskContainers.insert(container)
    }

    @objc class func unregisterMultitaskContainer(container: String) {
        shared.usingMultitaskContainers.remove(container)
    }

    @objc class func isUsing(container: String) -> Bool {
        shared.usingMultitaskContainers.contains(container)
    }

    @objc class func isMultitasking() -> Bool {
        !shared.usingMultitaskContainers.isEmpty
    }
}
