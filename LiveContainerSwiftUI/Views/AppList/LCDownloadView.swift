//
//  LCDownloadView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2025/1/22.
//

import SwiftUI

public final class DownloadHelper : ObservableObject {
    @Published var downloadProgress : Float = 0.0
    @Published var downloadedSize : Int64 = 0
    @Published var totalSize : Int64 = 0
    @Published var isDownloading = false
    @Published var cancelled = false
    private var downloadTask: URLSessionDownloadTask?
    private var activeRequest: UUID?
    private var continuation: CheckedContinuation<Void, Error>?

    @MainActor
    func download(url: URL, to: URL, replaceActive: Bool = false) async throws {
        if activeRequest != nil {
            if replaceActive {
                cancel()
            } else {
                throw NSError(
                    domain: "com.livecontainer.download",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "lc.download.alreadyInProgress".loc]
                )
            }
        }
        let id = UUID()
        activeRequest = id
        cancelled = false
        downloadProgress = 0
        downloadedSize = 0
        totalSize = 0
        isDownloading = true
        try await withCheckedThrowingContinuation { c in
            continuation = c
            let config = URLSessionConfiguration.background(withIdentifier: "com.livecontainer.download.\(id)")
            let delegate = DownloadDelegate(progressCallback: { progress, downloaded, total in
                guard self.activeRequest == id else { return }
                self.downloadProgress = progress
                self.downloadedSize = downloaded
                self.totalSize = total
            }, completeCallback: { location, error in
                guard self.activeRequest == id else { return }
                do {
                    if let error { throw error }
                    guard let location else { throw URLError(.badServerResponse) }
                    try FileManager.default.moveItem(at: location, to: to)
                    self.finish(.success(()))
                } catch {
                    self.finish(.failure(error))
                }
            })
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: .main)
            downloadTask = session.downloadTask(with: url)
            downloadTask?.resume()
            session.finishTasksAndInvalidate()
        }
    }

    @MainActor private func finish(_ result: Result<Void, Error>) {
        let waiting = continuation
        continuation = nil
        activeRequest = nil
        downloadTask = nil
        isDownloading = false
        waiting?.resume(with: result)
    }

    @MainActor func cancel() {
        cancelled = true
        downloadTask?.cancel()
        finish(.failure(CancellationError()))
    }

}

class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    let progressCallback: (Float, Int64, Int64) -> Void
    let completeCallback: (URL?, Error?) -> Void

    init(progressCallback: @escaping (Float, Int64, Int64) -> Void,
         completeCallback: @escaping (URL?, Error?) -> Void) {
        self.progressCallback = progressCallback
        self.completeCallback = completeCallback
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        // Expected size is -1 when the server sends no
        // Content-Length; report -1 (indeterminate) instead of a
        // negative fraction the UI would have to guess at.
        let progress: Float = totalBytesExpectedToWrite > 0
            ? Float(totalBytesWritten) / Float(totalBytesExpectedToWrite)
            : -1
        progressCallback(progress, totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let httpResponse = downloadTask.response as? HTTPURLResponse {
            let statusCode = httpResponse.statusCode

            // Check if the status code is in the 2xx range
            if (200...299).contains(statusCode) {
                completeCallback(location, nil)
            } else {
                completeCallback(location, NSError(domain: "", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP Error: \(statusCode)"]))
            }
        } else {
            completeCallback(location, NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"]))
        }
        

    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            completeCallback(nil, error)
        } else {

        }
    }
}

