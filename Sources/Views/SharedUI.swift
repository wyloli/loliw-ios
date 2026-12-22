import SwiftUI
import UIKit

/// 点击任意区域收起键盘（不影响原有点击）
extension View {
    func hideKeyboardOnTap() -> some View {
        simultaneousGesture(
            TapGesture().onEnded {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                to: nil, from: nil, for: nil)
            }
        )
    }
}

/// 全屏翻页查看器：左右滑动查看上一张 / 下一张
struct ImagePagerViewer: View {
    struct Item: Identifiable {
        let id: String
        let url: URL
        var caption: String? = nil
        var meta: String? = nil
        var onDelete: (() -> Void)? = nil
        var onRegenerate: (() -> Void)? = nil
    }

    let items: [Item]
    @Binding var index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    CachedAsyncImage(url: item.url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView().tint(.white)
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .always : .never))

            // 底部信息条
            if items.indices.contains(index) {
                let item = items[index]
                VStack {
                    Spacer()
                    if item.caption != nil || item.meta != nil || item.onDelete != nil {
                        VStack(spacing: 8) {
                            if let caption = item.caption, !caption.isEmpty {
                                Text(caption)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.9))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            HStack {
                                if let meta = item.meta {
                                    Text(meta)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.5))
                                }
                                Spacer()
                                Button {
                                    saveCurrent()
                                } label: {
                                    Image(systemName: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(PressableStyle(scale: 0.85))
                                if let regen = item.onRegenerate {
                                    Button {
                                        regen()
                                    } label: {
                                        Image(systemName: "arrow.2.squarepath")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    .buttonStyle(PressableStyle(scale: 0.85))
                                }
                                if let del = item.onDelete {
                                    Button {
                                        del()
                                        if items.count <= 1 { dismiss() }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 15))
                                            .foregroundStyle(.white.opacity(0.85))
                                    }
                                    .buttonStyle(PressableStyle(scale: 0.85))
                                }
                            }
                        }
                        .padding(14)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                        .padding(16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 12) {
                if items.indices.contains(index) {
                    Text("\(index + 1)/\(items.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(PressableStyle(scale: 0.88))
            }
            .padding(.trailing, 16)
            .padding(.top, 60)
        }
        .onChange(of: index) { _ in saved = false }
    }

    private func saveCurrent() {
        guard items.indices.contains(index) else { return }
        Task {
            if let img = await ImageCache.shared.image(for: items[index].url) {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                saved = true
            }
        }
    }
}

/// 全屏大图查看器：捏合缩放、拖拽关闭
struct ImageFullScreenViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false
    @State private var dragOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CachedAsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                ProgressView().tint(.white)
            }
            .offset(dragOffset)
            .gesture(
                DragGesture()
                    .onChanged { v in
                        dragOffset = CGSize(width: v.translation.width * 0.5,
                                            height: v.translation.height * 0.5)
                    }
                    .onEnded { v in
                        if abs(v.translation.height) > 140 {
                            dismiss()
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                dragOffset = .zero
                            }
                        }
                    }
            )
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 12) {
                Button {
                    saveToPhotos()
                } label: {
                    Image(systemName: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(PressableStyle(scale: 0.88))

                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(PressableStyle(scale: 0.88))
            }
            .padding(.trailing, 16)
            .padding(.top, 60)
        }
    }

    private func saveToPhotos() {
        Task {
            if let img = await ImageCache.shared.image(for: url) {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                saved = true
            }
        }
    }
}
