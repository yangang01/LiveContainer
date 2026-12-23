//
//  LCMultitaskSettingView.swift
//  LiveContainer
//
//  Created by s s on 2026/3/21.
//

import SwiftUI

struct LCMultitaskSettingView: View {
    @AppStorage("LCLaunchMultitaskMaximized") var launchMultitaskMaximized = false
    @AppStorage("LCMultitaskBottomWindowBar", store: LCUtils.appGroupUserDefault) var bottomWindowBar = false
    @AppStorage("LCAutoEndPiP", store: LCUtils.appGroupUserDefault) var autoEndPiP = false
    @AppStorage("LCSkipTerminatedScreen", store: LCUtils.appGroupUserDefault) var skipTerminatedScreen = false
    @AppStorage("LCRestartTerminatedApp", store: LCUtils.appGroupUserDefault) var restartTerminatedApp = false
    @AppStorage("LCMaxOneAppOnStage", store: LCUtils.appGroupUserDefault) var onlyOneAppOnStage = false
    @AppStorage("LCRedirectURLToHost", store: LCUtils.appGroupUserDefault) var redirectURLToHost = false
    
    var body: some View {
        List {
            Section {
                Toggle(isOn: $launchMultitaskMaximized) {
                    Text("lc.settings.launchMultitaskMaximized".loc)
                }
                if launchMultitaskMaximized {
                    Toggle(isOn: $onlyOneAppOnStage) {
                        Text("lc.settings.onlyOneAppOnStage".loc)
                    }
                }
                Toggle(isOn: $autoEndPiP) {
                    Text("lc.settings.autoEndPiP".loc)
                }
                Toggle(isOn: $skipTerminatedScreen) {
                    Text("lc.settings.skipTerminatedScreen".loc)
                }
                if skipTerminatedScreen {
                    Toggle(isOn: $restartTerminatedApp) {
                        Text("lc.settings.restartTerminatedApp".loc)
                    }
                }
                Toggle(isOn: $bottomWindowBar) {
                    Text("lc.settings.bottomWindowBar".loc)
                }
                Toggle(isOn: $redirectURLToHost) {
                    Text("lc.settings.redirectURLToHost".loc)
                }
            }
        }
        .navigationTitle("lc.appBanner.multitask".loc)
        .navigationBarTitleDisplayMode(.inline)
    }
}
