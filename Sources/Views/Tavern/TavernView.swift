import SwiftUI
import UniformTypeIdentifiers

/// 角色酒馆：角色列表 + 我的故事 + 人设 + 角色卡导入
struct TavernView: View {
    @EnvironmentObject var state: AppState
    @State private var characters: [RPCharacter] = []
    @State private var conversations: [RPConversation] = []
    @State private var loading = false
    @State private var errorText: String?

    @State private var selectedCharacter: RPCharacter?
    @State private var editingCharacter: RPCharacter?
    @State private var showPersona = false
    @State private var showImporter = false
    @State private var importWorking = false
    @State private var activeConvId: Int?
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    personaCard
                    myStories
                    characterSection
                }
                .padding(16)
            }
            .background(Theme.lightBackground(for: state.site))
            .navigationTitle("角色酒馆")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showImporter = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .disabled(importWorking)
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .onAppear { Task { await load() } }
            .sheet(item: $selectedCharacter) { char in
                CharacterDetailSheet(character: char) { convId in
                    selectedCharacter = nil
                    activeConvId = convId
                    Task { await load() }
                }
            }
            .sheet(isPresented: $showPersona) { PersonaSheet() }
            .sheet(item: $editingCharacter, onDismiss: { Task { await load() } }) { char in
                CharacterEditSheet(character: char) { msg in
                    toast = msg
                }
            }
            .overlay(alignment: .top) {
                if let toast {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.thinMaterial, in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .padding(.top, 8)
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [UTType.image, UTType.json],
                          allowsMultipleSelection: false) { result in
                handleImport(result)
            }
            .background(
                NavigationLink(
                    isActive: Binding(get: { activeConvId != nil },
                                      set: { if !$0 { activeConvId = nil } }),
                    destination: {
                        if let id = activeConvId {
                            RPChatView(conversationId: id, onExit: { activeConvId = nil })
                        } else {
                            EmptyView()
                        }
                    },
                    label: { EmptyView() }
                )
                .hidden()
            )
        }
    }

    // MARK: - 人设卡

    private var personaCard: some View {
        Button { showPersona = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 26))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Color.brandGradient))
                VStack(alignment: .leading, spacing: 3) {
                    Text("我的扮演人设")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("设定你在故事里的名字和身份，角色会用它来称呼你")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressableStyle(scale: 0.97))
    }

    // MARK: - 我的故事

    @ViewBuilder private var myStories: some View {
        if !conversations.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("我的故事").font(.headline)
                ForEach(conversations) { conv in
                    Button {
                        activeConvId = conv.id
                    } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: conv.avatarURL, fallback: "🎭", size: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(conv.title ?? "未命名故事")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(conv.charName ?? "")
                                    Text(Conversation.dateFormatter.string(
                                        from: Date(timeIntervalSince1970: TimeInterval(conv.updatedAt ?? conv.createdAt ?? 0))))
                                }
                                .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if conv.generating == 1 {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .contextMenu {
                        Button(role: .destructive) {
                            deleteConversation(conv)
                        } label: {
                            Label("删除故事", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    // MARK: - 角色列表

    @ViewBuilder private var characterSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("角色卡").font(.headline)
            if loading && characters.isEmpty {
                ProgressView("加载角色中…").frame(maxWidth: .infinity).padding(.vertical, 40)
            } else if characters.isEmpty {
                VStack(spacing: 8) {
                    Text("🎭").font(.system(size: 40))
                    Text(errorText ?? "还没有角色，点右上角导入 SillyTavern 角色卡")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(characters) { char in
                        CharacterCard(character: char)
                            .onTapGesture { selectedCharacter = char }
                            .contextMenu {
                                if (char.userId ?? 0) > 0 {
                                    Button {
                                        editingCharacter = char
                                    } label: {
                                        Label("编辑角色", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        deleteCharacter(char)
                                    } label: {
                                        Label("删除角色", systemImage: "trash")
                                    }
                                } else {
                                    Text("内置角色不可编辑")
                                }
                            }
                    }
                }
            }
        }
    }

    // MARK: - 数据

    private func load() async {
        loading = true
        defer { loading = false }
        async let chars = APIClient.shared.rpCharacters()
        async let convs = APIClient.shared.rpConversations()
        characters = (try? await chars) ?? characters
        conversations = (try? await convs) ?? conversations
        if characters.isEmpty, let e = errorText { _ = e }
    }

    private func deleteConversation(_ conv: RPConversation) {
        conversations.removeAll { $0.id == conv.id }
        Task { try? await APIClient.shared.rpDeleteConversation(conv.id) }
    }

    private func deleteCharacter(_ char: RPCharacter) {
        characters.removeAll { $0.id == char.id }
        Task {
            do {
                try await APIClient.shared.rpCharacterDelete(char.id)
                withAnimation { toast = "角色已删除" }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { toast = nil }
            } catch {
                await load()
                withAnimation { toast = (error as? APIError)?.message ?? "删除失败" }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { toast = nil }
            }
        }
    }

    // MARK: - 角色卡导入

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result, let url = urls.first else { return }
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        importWorking = true
        Task {
            defer { importWorking = false }
            do {
                let data = try Data(contentsOf: url)
                let mime = url.pathExtension.lowercased() == "json" ? "application/json" : "image/png"
                let dataUrl = "data:\(mime);base64," + data.base64EncodedString()
                try await APIClient.shared.rpImportCard(filename: url.lastPathComponent, dataUrl: dataUrl)
                await load()
                withAnimation { toast = "✅ 导入成功" }
            } catch {
                withAnimation { toast = "❌ \((error as? APIError)?.message ?? "导入失败")" }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { toast = nil }
        }
    }
}

// MARK: - 角色卡片

struct CharacterCard: View {
    let character: RPCharacter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedAsyncImage(url: character.avatarURL) { img in
                GeometryReader { geo in
                    img.resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            } placeholder: {
                ZStack {
                    Rectangle().fill(Color.brandGradient.opacity(0.25))
                    Text("🎭").font(.system(size: 34))
                }
                .frame(height: 130)
            }
            .frame(height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            Text(character.name ?? "未命名")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)

            if !character.tagText.isEmpty {
                Text(character.tagText)
                    .font(.caption2)
                    .foregroundStyle(Color.brandSecondary)
                    .lineLimit(1)
            }

            Text(character.description ?? "")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 角色详情

struct CharacterDetailSheet: View {
    let character: RPCharacter
    var onCreated: (Int) -> Void

    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        CachedAsyncImage(url: character.avatarURL) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            ZStack {
                                Rectangle().fill(Color.brandGradient.opacity(0.25))
                                Text("🎭").font(.system(size: 30))
                            }
                        }
                        .frame(width: 84, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 18))

                        VStack(alignment: .leading, spacing: 6) {
                            Text(character.name ?? "未命名")
                                .font(.title3.weight(.bold))
                            if let creator = character.creator, !creator.isEmpty {
                                Text("作者：\(creator)").font(.caption).foregroundStyle(.secondary)
                            }
                            if !character.tagText.isEmpty {
                                Text(character.tagText)
                                    .font(.caption)
                                    .foregroundStyle(Color.brandSecondary)
                            }
                        }
                        Spacer()
                    }

                    if let desc = character.description, !desc.isEmpty {
                        sectionCard(title: "角色介绍", icon: "book.fill", text: desc)
                    }
                    if let p = character.personality, !p.isEmpty {
                        sectionCard(title: "性格", icon: "face.smiling", text: p)
                    }
                    if let s = character.scenario, !s.isEmpty {
                        sectionCard(title: "场景", icon: "theatermasks.fill", text: s)
                    }
                    if let w = character.worldtreeName, !w.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "globe.asia.australia.fill")
                                .foregroundStyle(Color.brandCyan)
                            Text("世界书：\(w)（\(character.worldtreeNodes ?? 0) 条目）")
                                .font(.caption)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }

                    Button(action: startStory) {
                        HStack {
                            if working { ProgressView().tint(.white) }
                            Text(working ? "正在开启…" : "🎬 开始新的故事")
                        }
                    }
                    .buttonStyle(GradientButtonStyle(disabled: working))
                    .disabled(working)

                    if let errorText {
                        Text(errorText).font(.footnote).foregroundStyle(.orange)
                    }
                }
                .padding(18)
            }
            .navigationTitle("角色详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private func sectionCard(title: String, icon: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.brandSecondary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func startStory() {
        working = true
        errorText = nil
        Task {
            do {
                let convId = try await APIClient.shared.rpCreateConversation(
                    characterId: character.id, model: state.defaultChat)
                working = false
                dismiss()
                onCreated(convId)
            } catch {
                working = false
                errorText = (error as? APIError)?.message ?? "创建会话失败"
            }
        }
    }
}

/// 跨页面跳转酒馆会话的轻量路由（保留备用）
enum RPRoute {
    static var openConversation: Int = 0
}

// MARK: - 人设编辑

struct PersonaSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var desc = ""
    @State private var loading = true
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("名字（角色如何称呼你）") {
                    TextField("例：小明", text: $name)
                }
                Section("人设描述（身份 / 背景 / 口癖等）") {
                    TextField("例：高中生，喜欢天文，说话温柔", text: $desc, axis: .vertical)
                        .lineLimit(3...8)
                }
                if let errorText {
                    Section { Text(errorText).font(.footnote).foregroundStyle(.red) }
                }
            }
            .navigationTitle("我的扮演人设")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "保存中" : "保存") {
                        saving = true
                        errorText = nil
                        Task {
                            do {
                                try await APIClient.shared.rpSavePersona(name: name, description: desc)
                                saving = false
                                dismiss()
                            } catch {
                                saving = false
                                errorText = (error as? APIError)?.message ?? "保存失败"
                            }
                        }
                    }
                    .disabled(saving)
                }
            }
            .task {
                if let p = try? await APIClient.shared.rpPersona() {
                    name = p.name ?? ""
                    desc = p.description ?? ""
                }
                loading = false
            }
        }
    }
}

// MARK: - 角色卡编辑

struct CharacterEditSheet: View {
    let character: RPCharacter
    var onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var tags = ""
    @State private var desc = ""
    @State private var personality = ""
    @State private var scenario = ""
    @State private var firstMes = ""
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("角色名称", text: $name)
                    TextField("标签（逗号分隔）", text: $tags)
                }
                Section("角色介绍") {
                    TextField("介绍", text: $desc, axis: .vertical).lineLimit(3...8)
                }
                Section("性格") {
                    TextField("性格特点", text: $personality, axis: .vertical).lineLimit(2...6)
                }
                Section("场景") {
                    TextField("故事场景", text: $scenario, axis: .vertical).lineLimit(2...6)
                }
                Section("开场白") {
                    TextField("第一条消息", text: $firstMes, axis: .vertical).lineLimit(2...8)
                }
                if let errorText {
                    Section { Text(errorText).font(.footnote).foregroundStyle(.red) }
                }
            }
            .navigationTitle("编辑角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "保存中…" : "保存") {
                        save()
                    }
                    .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                name = character.name ?? ""
                tags = (character.tags ?? []).joined(separator: ", ")
                desc = character.description ?? ""
                personality = character.personality ?? ""
                scenario = character.scenario ?? ""
                firstMes = character.firstMes ?? ""
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func save() {
        saving = true
        errorText = nil
        var updated = character
        updated.name = name
        updated.description = desc
        updated.personality = personality
        updated.scenario = scenario
        updated.firstMes = firstMes
        updated.tags = tags
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        Task {
            do {
                try await APIClient.shared.rpCharacterSave(updated)
                saving = false
                dismiss()
                onDone("✅ 角色已更新")
            } catch {
                saving = false
                errorText = (error as? APIError)?.message ?? "保存失败"
            }
        }
    }
}
