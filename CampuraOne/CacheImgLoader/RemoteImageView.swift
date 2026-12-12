//
//  UserAvatarView.swift
//  CampuraOne
//
//  Created by LShayc1own on 25/05/2026.
//

import SwiftUI

struct RemoteImageView<Placeholder: View>: View {
    let url: URL?
    var cacheKey: String? = nil
    var contentMode: ContentMode = .fill
    var cornerRadius: CGFloat = 0
    @ViewBuilder var placeholder: () -> Placeholder
    
    @StateObject private var loader = RemoteImageLoader()

    var body: some View {
        let source = RemoteImageLoader.Source(url: url, cacheKey: cacheKey)
        Group {
            if let image = loader.image {
                image
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: source) { await loader.load(source) }
    }
}
