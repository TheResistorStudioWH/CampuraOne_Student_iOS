//
//  RemoteImageLoader.swift
//  CampuraOne
//
//  Created by LShayc1own on 25/05/2026.
//

import SwiftUI
import Alamofire
import Combine

@MainActor
final class RemoteImageLoader: ObservableObject {
    
    struct Source: Equatable {
        let url: URL?
        let cacheKey: String?
    }

    @Published private(set) var image: Image?
    private var source: Source?

    func load(_ source: Source) async {
        guard !Task.isCancelled else { return }
        if self.source != source {
            self.source = source
            if image != nil { image = nil }
        }
        guard image == nil, let url = source.url else { return }
        #if DEBUG
        if PreviewAPI.isEnabled {
            image = PreviewAPI.localImage(url: url.absoluteString).map { Image(uiImage: $0) }
            return
        }
        #endif
        let cache = RemoteImageCache.shared
        let key = source.cacheKey ?? url.absoluteString
        let loaded: UIImage?
        if let cached = await cache.image(for: key, url: url) {
            loaded = cached
        } else {
            guard !Task.isCancelled else { return }
            do {
                let data = try await AF.request(url)
                    .validate(statusCode: 200..<300)
                    .serializingData(automaticallyCancelling: true).value
                try Task.checkCancellation()
                loaded = await cache.store(data, for: key, url: url)
            } catch {
                // Keep the existing placeholder. A later appearance can retry.
                return
            }
        }
        guard !Task.isCancelled, self.source == source, let loaded else { return }
        withAnimation { image = Image(uiImage: loaded) }
    }
}

// 兼容旧代码：之前头像专用的 AvatarLoader 现在指向通用图片加载器。
typealias AvatarLoader = RemoteImageLoader
