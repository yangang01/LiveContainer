//
//  LCMultitaskSettingView.swift
//  LiveContainer
//
//  Created by s s on 2026/3/21.
//

import SwiftUI

struct LCMultitaskSettingView: View {
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("LCLaunchInMultitaskMode") var launchInMultitaskMode = false
    @AppStorage("LCSkipTerminatedScreen", store: LCUtils.appGroupUserDefault) var skipTerminatedScreen = false
    @AppStorage("LCRestartTerminatedApp", store: LCUtils.appGroupUserDefault) var restartTerminatedApp = false
    @AppStorage("LCDockWidth", store: LCUtils.appGroupUserDefault) var dockWidth: Double = 80
    @AppStorage("LCHideCollapsedDock", store: LCUtils.appGroupUserDefault) var hideCollapsedDock: Bool = false
    @AppStorage("LCAutoHideDockAfterSwitch", store: LCUtils.appGroupUserDefault) var autoHideDockAfterSwitch: Bool = false
    @AppStorage("LCAutoTuckInLandscape", store: LCUtils.appGroupUserDefault) var autoTuckInLandscape: Bool = false
    @AppStorage("LCAutoHideDockMode", store: LCUtils.appGroupUserDefault) var autoHideDockMode: String = "tuck"
    @AppStorage("LCAutoHideDockDelay", store: LCUtils.appGroupUserDefault) var autoHideDockDelay: Double = 0
    @AppStorage("LCDockHapticLevel", store: LCUtils.appGroupUserDefault) var dockHapticLevel: String = "light"
    @AppStorage("LCDockSortOrder", store: LCUtils.appGroupUserDefault) var dockSortOrder: String = "launch"
    @AppStorage("LCRedirectURLToHost", store: LCUtils.appGroupUserDefault) var redirectURLToHost = false
    
    var body: some View {
        List {
            Section {
                if(UIApplication.shared.supportsMultipleScenes) {
                    Picker(selection: $multitaskMode) {
                        Text("lc.settings.multitaskMode.virtualWindow".loc).tag(MultitaskMode.virtualWindow)
                        Text("lc.settings.multitaskMode.nativeWindow".loc).tag(MultitaskMode.nativeWindow)
                    } label: {
                        Text("lc.settings.multitaskMode".loc)
                    }
                }
                Toggle(isOn: $launchInMultitaskMode) {
                    Text("lc.settings.autoLaunchInMultitaskMode".loc)
                }
                .onChange(of: launchInMultitaskMode) { enabled in
                    if !enabled {
                        NotificationCenter.default.post(name: .endMultitaskSession, object: nil)
                    }
                }
                
                if multitaskMode == .virtualWindow {
                    Toggle(isOn: $skipTerminatedScreen) {
                        Text("lc.settings.skipTerminatedScreen".loc)
                    }
                    if skipTerminatedScreen {
                        Toggle(isOn: $restartTerminatedApp) {
                            Text("lc.settings.restartTerminatedApp".loc)
                        }
                    }
                    Toggle(isOn: $redirectURLToHost) {
                        Text("lc.settings.redirectURLToHost".loc)
                    }

                }
            } footer: {
                if multitaskMode == .virtualWindow {
                    Text("lc.settings.multitaskBehaviorFooter".loc)
                }
            }
            
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("lc.settings.dockWidth".loc)
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(Int(dockWidth))px")
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                    Slider(value: $dockWidth, in: 20...120) {
                        Text("lc.settings.dockWidth".loc)
                    }
                    .tint(.accentColor)
                }
                .padding(.vertical, 4)

                Toggle(isOn: $hideCollapsedDock) {
                    Text("lc.settings.hideCollapsedDock".loc)
                }

                Toggle(isOn: $autoTuckInLandscape) {
                    Text("lc.settings.autoTuckInLandscape".loc)
                }

                Picker(selection: $dockSortOrder) {
                    Text("lc.settings.dockSortOrder.launch".loc).tag("launch")
                    Text("lc.settings.dockSortOrder.mru".loc).tag("mru")
                } label: {
                    Text("lc.settings.dockSortOrder".loc)
                }

                Picker(selection: $dockHapticLevel) {
                    Text("lc.settings.dockHapticLevel.off".loc).tag("off")
                    Text("lc.settings.dockHapticLevel.light".loc).tag("light")
                    Text("lc.settings.dockHapticLevel.medium".loc).tag("medium")
                } label: {
                    Text("lc.settings.dockHapticLevel".loc)
                }

                Toggle(isOn: $autoHideDockAfterSwitch) {
                    Text("lc.settings.autoHideDockAfterSwitch".loc)
                }

                if autoHideDockAfterSwitch {
                    Picker(selection: $autoHideDockMode) {
                        Text("lc.settings.autoHideDockMode.tuck".loc).tag("tuck")
                        Text("lc.settings.autoHideDockMode.collapse".loc).tag("collapse")
                    } label: {
                        Text("lc.settings.autoHideDockMode".loc)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("lc.settings.autoHideDockDelay".loc)
                                .foregroundColor(.primary)
                            Spacer()
                            Text(autoHideDockDelay < 0.5 ? "lc.settings.autoHideDockDelay.immediate".loc : String(format: "%.0fs", autoHideDockDelay))
                                .foregroundColor(.secondary)
                                .font(.caption)
                        }
                        Slider(value: $autoHideDockDelay, in: 0...30, step: 1) {
                            Text("lc.settings.autoHideDockDelay".loc)
                        }
                        .tint(.accentColor)
                    }
                    .padding(.vertical, 4)
                }
            } footer: {
                Text("lc.settings.dockBehaviorFooter".loc)
            }
        }
        .navigationTitle("lc.appBanner.multitask".loc)
        .navigationBarTitleDisplayMode(.inline)
    }
}
