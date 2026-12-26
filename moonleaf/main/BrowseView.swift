//
//  BrowseView.swift
//  moonleaf
//
//  Copyright © 2026 naomisphere. All rights reserved.
//

import SwiftUI
import Combine
import AVKit

struct BrowseView: View {
    @StateObject private var WHServ = WHService()
    @StateObject private var pexelsServ = PexelsService()
    @State private var searchQuery = ""
    @State private var chosen_sorting: WHSort = .date_added
    @State private var chosen_order: WHOrder = .desc
    @State private var chosen_toprange: WHTopRange = .oneMonth
    @State private var chosen_color: String? = nil
    @State private var chosen_purity: WHPurityStatus = .sfw
    @State private var chosen_categ: WHCategory = .all
    @State private var chosen_prov: Set<WallpaperProvider> = [.wallhaven]
    @State private var selectedResolution: ResolutionFilter = .all
    @State private var activeResolutionFilter: ResolutionFilter = .all
    @State private var selectedRatio: AspectRatioFilter = .all
    @State private var activeRatioFilter: AspectRatioFilter = .all
    @State private var currentPage = 1
    @State private var showFilters = false
    @State private var isLoading = false
    @State private var showAPIKeyAlert = false
    @State private var apiKey = ""
    @State private var pexelsAPIKey: String = ""
    @State private var showPexelsKeyAlert = false
    @State private var pexelsKeyError = false
    @State private var showWHKeyAlert = false
    @State private var whKeyInput = ""
    @State private var whKeyError = false

    // minimum resolution; sent to wallhaven as `atleast`, applied locally for pexels
    enum ResolutionFilter: String, CaseIterable {
        case all = "All"
        case hd = "HD"
        case fullHd = "Full HD"
        case wqhd = "WQHD"
        case uhd4k = "4K UHD"
        case uhd5k = "5K"
        case uhd6k = "6K"
        case uhd8k = "8K"

        var displayName: String {
            switch self {
            case .all: return NSLocalizedString("filter_resolution_all", comment: "All")
            case .hd: return "HD (720p+)"
            case .fullHd: return "Full HD (1080p+)"
            case .wqhd: return "WQHD (1440p+)"
            case .uhd4k: return "4K (3840×2160+)"
            case .uhd5k: return "5K (5120×2880+)"
            case .uhd6k: return "6K (6016×3384+)"
            case .uhd8k: return "8K (7680×4320+)"
            }
        }

        var minSize: (w: Int, h: Int)? {
            switch self {
            case .all: return nil
            case .hd: return (1280, 720)
            case .fullHd: return (1920, 1080)
            case .wqhd: return (2560, 1440)
            case .uhd4k: return (3840, 2160)
            case .uhd5k: return (5120, 2880)
            case .uhd6k: return (6016, 3384)
            case .uhd8k: return (7680, 4320)
            }
        }

        var atleast: String? {
            guard let s = minSize else { return nil }
            return "\(s.w)x\(s.h)"
        }

        // orientation-agnostic so portrait images qualify too
        func matches(width: Int, height: Int) -> Bool {
            guard let s = minSize else { return true }
            return max(width, height) >= s.w && min(width, height) >= s.h
        }
    }

    // sent to wallhaven as `ratios`, applied locally for pexels
    enum AspectRatioFilter: String, CaseIterable {
        case all = "all"
        case landscape = "landscape"
        case portrait = "portrait"
        case r16x9 = "16x9"
        case r16x10 = "16x10"
        case r21x9 = "21x9"
        case r32x9 = "32x9"
        case r4x3 = "4x3"
        case r3x2 = "3x2"
        case r1x1 = "1x1"
        case r9x16 = "9x16"

        var displayName: String {
            switch self {
            case .all: return NSLocalizedString("filter_resolution_all", comment: "All")
            case .landscape: return NSLocalizedString("ratio_landscape", comment: "All Wide")
            case .portrait: return NSLocalizedString("ratio_portrait", comment: "All Portrait")
            case .r16x9: return "16:9"
            case .r16x10: return "16:10 (MacBook)"
            case .r21x9: return "21:9 (" + NSLocalizedString("ratio_ultrawide", comment: "Ultrawide") + ")"
            case .r32x9: return "32:9 (" + NSLocalizedString("ratio_super_ultrawide", comment: "Super Ultrawide") + ")"
            case .r4x3: return "4:3"
            case .r3x2: return "3:2"
            case .r1x1: return "1:1"
            case .r9x16: return "9:16 (" + NSLocalizedString("ratio_phone", comment: "Phone") + ")"
            }
        }

        var ratios: String? { self == .all ? nil : rawValue }

        func matches(width: Int, height: Int) -> Bool {
            guard width > 0, height > 0 else { return true }
            let r = Double(width) / Double(height)
            switch self {
            case .all: return true
            case .landscape: return r > 1.0
            case .portrait: return r < 1.0
            default:
                let parts = rawValue.split(separator: "x").compactMap { Double($0) }
                guard parts.count == 2 else { return true }
                return abs(r - parts[0] / parts[1]) / (parts[0] / parts[1]) < 0.03
            }
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 8)
            
            if isLoading {
                loadingView
            } else if filteredWallpapers.isEmpty {
                emptyStateView
            } else {
                contentView
            }

            if chosen_prov.contains(.pexels) {
                Button(action: {
                    if let url = URL(string: "https://www.pexels.com") {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    Text("Photos provided by Pexels")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear {
            loadPexelsAPIKey()
            WHServ.loadAPIKey()
            if WHServ.wallpapers.isEmpty && pexelsServ.videos.isEmpty {
                loadWallpapers()
            }
        }
        .alert("Pexels API Key", isPresented: $showPexelsKeyAlert) {
            TextField("Enter API Key", text: $apiKey)
            Button("Save") {
                let keyToTry = apiKey
                pexelsServ.validateAPIKey(keyToTry) { isValid in
                    DispatchQueue.main.async {
                        if isValid {
                            pexelsAPIKey = keyToTry
                            savePexelsAPIKey(keyToTry)
                            pexelsServ.setAPIKey(keyToTry)
                            chosen_prov.insert(.pexels)
                            apiKey = ""
                            loadWallpapers()
                        } else {
                            pexelsKeyError = true
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                apiKey = ""
            }
        } message: {
            Text("Get a free API key from pexels.com")
        }
        .alert("Invalid API Key", isPresented: $pexelsKeyError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("The API key you entered appeared to be invalid. Please check and try again.")
        }
        .alert(NSLocalizedString("settings_api_key", comment: "Wallhaven API Key"), isPresented: $showWHKeyAlert) {
            TextField(NSLocalizedString("settings_enter_api_key", comment: "Enter API Key"), text: $whKeyInput)
            Button(NSLocalizedString("browse_save", comment: "Save")) {
                let keyToTry = whKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                WHServ.validateAPIKey(keyToTry) { isValid in
                    DispatchQueue.main.async {
                        whKeyInput = ""
                        if isValid {
                            WHServ.saveAPIKey(keyToTry)
                            currentPage = 1
                            loadWallpapers()
                        } else {
                            whKeyError = true
                        }
                    }
                }
            }
            Button(NSLocalizedString("browse_cancel", comment: "Cancel"), role: .cancel) {
                whKeyInput = ""
                chosen_purity = .sfw
                loadWallpapers()
            }
        } message: {
            Text(NSLocalizedString("browse_wh_key_needed", comment: "Wallhaven API key needed for NSFW"))
        }
        .alert(NSLocalizedString("settings_invalid_api_key", comment: "Invalid API key"), isPresented: $whKeyError) {
            Button("OK", role: .cancel) {
                chosen_purity = .sfw
                loadWallpapers()
            }
        } message: {
            Text(NSLocalizedString("browse_wh_key_rejected", comment: "Wallhaven rejected the API key"))
        }
    }

    private func loadPexelsAPIKey() {
        let configDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/moonleaf")
        let keyFile = configDir.appendingPathComponent("pexels_api_key.txt")
        
        do {
            pexelsAPIKey = try String(contentsOf: keyFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            pexelsServ.setAPIKey(pexelsAPIKey)
        } catch {
            pexelsAPIKey = ""
        }
    }
    
    private func savePexelsAPIKey(_ key: String) {
        let configDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/moonleaf")
        let keyFile = configDir.appendingPathComponent("pexels_api_key.txt")
        
        do {
            try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
            try key.write(to: keyFile, atomically: true, encoding: .utf8)
        } catch {
        }
    }
    
    private var searchBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(Font(font_loader.regular(size: 14)))
                
                TextField(NSLocalizedString("browse_search_placeholder", comment: "Search wallpapers..."), text: $searchQuery)
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(Font(font_loader.regular(size: 14)))
                    .onSubmit {
                        currentPage = 1
                        loadWallpapers()
                    }
                
                if !searchQuery.isEmpty {
                    Button(action: {
                        searchQuery = ""
                        currentPage = 1
                        loadWallpapers()
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(.primary.opacity(0.1), lineWidth: 1)
                    }
            }
            
            Button(action: {
                showFilters.toggle()
            }) {
                Image(systemName: "slider.horizontal.3")
                    .font(Font(font_loader.regular(size: 14)))
                    .foregroundColor(.primary)
                    .padding(10)
                    .background {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(.regularMaterial)
                            .overlay {
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(.primary.opacity(0.1), lineWidth: 1)
                            }
                    }
            }
            .buttonStyle(PlainButtonStyle())
            .popover(isPresented: $showFilters) {
                filtersView
                    .labelsHidden()
                    .frame(width: 440)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(20)
            }
        }
    }
    
    private var filtersView: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(NSLocalizedString("browse_filters", comment: "Filters"))
                .font(Font(font_loader.bold(size: 16)))
            
            VStack(alignment: .leading, spacing: 12) {
                Text(NSLocalizedString("browse_provider", comment: "Source"))
                    .font(Font(font_loader.regular(size: 12)))
                    .foregroundColor(.secondary)
                
                HStack(spacing: 8) {
                    ForEach(WallpaperProvider.allCases, id: \.self) { provider in
                        providerToggle(provider: provider)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            
            if chosen_prov.contains(.wallhaven) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(NSLocalizedString("browse_category", comment: "Category"))
                        .font(Font(font_loader.regular(size: 12)))
                        .foregroundColor(.secondary)
                    
                    Picker("", selection: $chosen_categ) {
                        ForEach(WHCategory.allCases, id: \.self) { category in
                            Text(category.displayName).tag(category)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text(NSLocalizedString("browse_purity", comment: "Purity"))
                        .font(Font(font_loader.regular(size: 12)))
                        .foregroundColor(.secondary)
                    
                    Picker("", selection: $chosen_purity) {
                        ForEach(WHPurityStatus.allCases, id: \.self) { purity in
                            Text(purity.displayName).tag(purity)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                }
            }
            
            VStack(alignment: .leading, spacing: 12) {
                Text(NSLocalizedString("browse_resolution", comment: "Resolution"))
                    .font(Font(font_loader.regular(size: 12)))
                    .foregroundColor(.secondary)
                
                Picker("", selection: $selectedResolution) {
                    ForEach(ResolutionFilter.allCases, id: \.self) { resolution in
                        Text(resolution.displayName).tag(resolution)
                    }
                }
                .pickerStyle(MenuPickerStyle())
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(NSLocalizedString("browse_aspect_ratio", comment: "Aspect Ratio"))
                    .font(Font(font_loader.regular(size: 12)))
                    .foregroundColor(.secondary)

                Picker("", selection: $selectedRatio) {
                    ForEach(AspectRatioFilter.allCases, id: \.self) { ratio in
                        Text(ratio.displayName).tag(ratio)
                    }
                }
                .pickerStyle(MenuPickerStyle())
            }
            
            VStack(alignment: .leading, spacing: 12) {
                Text(NSLocalizedString("browse_sort", comment: "Sort by"))
                    .font(Font(font_loader.regular(size: 12)))
                    .foregroundColor(.secondary)
                
                Picker("", selection: $chosen_sorting) {
                    ForEach(WHSort.allCases, id: \.self) { sorting in
                        Text(sorting.displayName).tag(sorting)
                    }
                }
                .pickerStyle(MenuPickerStyle())
                
                Picker("", selection: $chosen_order) {
                    Text(NSLocalizedString("browse_desc", comment: "Descending")).tag(WHOrder.desc)
                    Text(NSLocalizedString("browse_asc", comment: "Ascending")).tag(WHOrder.asc)
                }
                .pickerStyle(SegmentedPickerStyle())
                
                if chosen_sorting == .toplist {
                    Picker("", selection: $chosen_toprange) {
                        ForEach(WHTopRange.allCases, id: \.self) { range in
                            Text(range.displayName).tag(range)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                }
            }
            
            if chosen_prov.contains(.wallhaven) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(NSLocalizedString("browse_color", comment: "Colour"))
                        .font(Font(font_loader.regular(size: 12)))
                        .foregroundColor(.secondary)
                    colorSwatches
                }
            }
            
            Button(action: {
                activeResolutionFilter = selectedResolution
                activeRatioFilter = selectedRatio
                currentPage = 1
                showFilters = false
                if chosen_prov.contains(.wallhaven) && chosen_purity.requiresAPIKey && !WHServ.hasAPIKey {
                    showWHKeyAlert = true
                } else {
                    loadWallpapers()
                }
            }) {
                Text(NSLocalizedString("browse_apply", comment: "Apply Filters"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
    }
    
    private var colorSwatches: some View {
        let options: [String?] = [nil] + WHColors.palette
        let rows = stride(from: 0, to: options.count, by: 10).map {
            Array(options[$0..<min($0 + 10, options.count)])
        }
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(rows[r].indices, id: \.self) { i in
                        colorSwatch(rows[r][i])
                    }
                }
            }
        }
    }
    
    private func colorSwatch(_ hex: String?) -> some View {
        let selected = chosen_color == hex
        return Button(action: { chosen_color = hex }) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(hex.map { WHColors.color($0) } ?? Color.clear)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(.primary.opacity(0.2), lineWidth: 1)
                    }
                if hex == nil {
                    Image(systemName: "nosign")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                if selected {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.accentColor, lineWidth: 3)
                }
            }
            .frame(width: 34, height: 26)
        }
        .buttonStyle(PlainButtonStyle())
        .help(hex.map { "#\($0)" } ?? NSLocalizedString("browse_color_any", comment: "Any colour"))
    }
    
    private func providerToggle(provider: WallpaperProvider) -> some View {
        Toggle(isOn: Binding(
            get: { chosen_prov.contains(provider) },
            set: { isSelected in
                if isSelected {
                    if provider == .pexels && pexelsAPIKey.isEmpty {
                        showPexelsKeyAlert = true
                    } else {
                        chosen_prov.insert(provider)
                    }
                } else {
                    chosen_prov.remove(provider)
                }
            }
        )) {
            HStack(spacing: 6) {
                Image(systemName: provider.icon)
                    .font(Font(font_loader.regular(size: 11)))
                Text(provider.displayName)
                    .font(Font(font_loader.regular(size: 11)))
            }
        }
        .toggleStyle(CBToggle())
    }
    
    private var contentView: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 3), spacing: 20) {
                ForEach(filteredWallpapers) { wallpaper in
                    BrowseWallpaperCard(item: wallpaper)
                        .onAppear {
                            if wallpaper.id == filteredWallpapers.last?.id {
                                loadNextPage()
                            }
                        }
                }
            }
            .padding(24)
        }
    }
    
    private var filteredWallpapers: [AnyWallpaper] {
        var items: [AnyWallpaper] = []
        if chosen_prov.contains(.wallhaven) {
            items.append(contentsOf: WHServ.wallpapers)
        }
        if chosen_prov.contains(.pexels) {
            items.append(contentsOf: pexelsServ.videos)
        }
        return items.filter { item in
            activeResolutionFilter.matches(width: item.width, height: item.height)
                && activeRatioFilter.matches(width: item.width, height: item.height)
        }
    }
    
    private var loadingView: some View {
        VStack(spacing: 20) {
            ProgressView()
                .scaleEffect(1.2)
            Text(NSLocalizedString("browse_loading", comment: "Loading wallpapers..."))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle")
                .font(Font(font_loader.regular(size: 48)))
                .foregroundColor(.secondary)
            Text(NSLocalizedString("browse_no_results", comment: "No wallpapers found"))
                .font(Font(font_loader.regular(size: 16)))
            Text(NSLocalizedString("browse_try_search", comment: "Try adjusting your search or filters"))
                .font(Font(font_loader.regular(size: 14)))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private func loadWallpapers() {
        isLoading = true
        let group = DispatchGroup()
        
        if chosen_prov.contains(.wallhaven) {
            group.enter()
            WHServ.searchWallpapers(
                query: searchQuery.isEmpty ? nil : searchQuery,
                sorting: chosen_sorting,
                order: chosen_order,
                purity: chosen_purity,
                category: chosen_categ,
                atleast: activeResolutionFilter.atleast,
                ratios: activeRatioFilter.ratios,
                topRange: chosen_sorting == .toplist ? chosen_toprange : nil,
                colors: chosen_color,
                page: currentPage
            ) {
                group.leave()
            }
        } else {
            WHServ.wallpapers = []
        }
        
        if chosen_prov.contains(.pexels) {
            if !pexelsAPIKey.isEmpty {
                group.enter()
                pexelsServ.searchVideos(
                    query: searchQuery.isEmpty ? "nature" : searchQuery,
                    page: currentPage,
                    perPage: 24
                ) {
                    group.leave()
                }
            } else {
                pexelsServ.videos = []
            }
        } else {
            pexelsServ.videos = []
        }
        
        group.notify(queue: .main) {
            isLoading = false
        }
    }
    
    private func loadNextPage() {
        currentPage += 1
        if chosen_prov.contains(.wallhaven) {
            WHServ.loadMoreWallpapers(
                query: searchQuery.isEmpty ? nil : searchQuery,
                sorting: chosen_sorting,
                order: chosen_order,
                purity: chosen_purity,
                category: chosen_categ,
                atleast: activeResolutionFilter.atleast,
                ratios: activeRatioFilter.ratios,
                topRange: chosen_sorting == .toplist ? chosen_toprange : nil,
                colors: chosen_color,
                page: currentPage
            )
        }
        if chosen_prov.contains(.pexels) && !pexelsAPIKey.isEmpty {
            pexelsServ.loadMoreVideos(
                query: searchQuery.isEmpty ? "nature" : searchQuery,
                page: currentPage,
                perPage: 24
            )
        }
    }
}

struct CBToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                .foregroundColor(configuration.isOn ? .blue : .secondary)
                .onTapGesture { configuration.isOn.toggle() }
        }
    }
}

protocol WallpaperItem: Identifiable {
    var id: String { get }
    var width: Int { get }
    var height: Int { get }
    var previewURL: URL? { get }
    var downloadURL: URL? { get }
    var isVideo: Bool { get }
    var authorName: String? { get }
    var authorURL: URL? { get }
    var itemURL: URL? { get }
}

struct AnyWallpaper: Identifiable {
    let id: String
    let width: Int
    let height: Int
    let previewURL: URL?
    let downloadURL: URL?
    let isVideo: Bool
    let authorName: String?
    let authorURL: URL?
    let itemURL: URL?
    let provider: WallpaperProvider
    private let original: any WallpaperItem
    
    init<T: WallpaperItem>(_ item: T, provider: WallpaperProvider) {
        self.id = item.id
        self.width = item.width
        self.height = item.height
        self.previewURL = item.previewURL
        self.downloadURL = item.downloadURL
        self.isVideo = item.isVideo
        self.authorName = item.authorName
        self.authorURL = item.authorURL
        self.itemURL = item.itemURL
        self.provider = provider
        self.original = item
    }
}

extension WHWallpaper: WallpaperItem {
    var width: Int { dimension_x }
    var height: Int { dimension_y }
    var previewURL: URL? { URL(string: thumbs.large) }
    var downloadURL: URL? { URL(string: path) }
    var isVideo: Bool { false }
    var authorName: String? { nil }
    var authorURL: URL? { nil }
    var itemURL: URL? { URL(string: url) }
}

struct BrowseWallpaperCard: View {
    let item: AnyWallpaper
    @State private var image: NSImage?
    @State private var isLoading = true
    @State private var isHovered = false
    @State private var isDownloading = false
    @State private var isDownloaded = false
    @State private var downloadProgress: Double = 0
    @State private var downloadTask: URLSessionDownloadTask?
    @State private var progressObservation: NSKeyValueObservation?
    @State private var imageTask: URLSessionDataTask?
    @State private var player: AVPlayer?
    @State private var playerLayer: AVPlayerLayer?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let image = image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 200)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .frame(height: 200)
                    
                    if isLoading {
                        ProgressView()
                    }
                }
                
                if item.isVideo {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title)
                                .foregroundColor(.white)
                                .shadow(radius: 2)
                        }
                        Spacer()
                    }
                    .padding(8)
                }
                
                if isHovered {
                    VStack {
                        HStack {
                            Spacer()
                            downloadButton
                        }
                        Spacer()
                        if item.provider == .pexels {
                            HStack {
                                if let author = item.authorName, let url = item.authorURL {
                                    Button(action: { NSWorkspace.shared.open(url) }) {
                                        Text("Photo by \(author)")
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundColor(.white.opacity(0.8))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(Color.black.opacity(0.4)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                                Button(action: { if let url = item.itemURL { NSWorkspace.shared.open(url) } }) {
                                    Text("on Pexels")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundColor(.white.opacity(0.8))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(Color.black.opacity(0.4)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(8)
                }

                if isDownloading {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.2), lineWidth: 3)
                        
                        Circle()
                            .trim(from: 0, to: max(0.05, downloadProgress))
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.black.opacity(0.4)))
                }
            }
            .frame(height: 200)
            .cornerRadius(12)
            
            Text(item.id)
                .font(Font(font_loader.regular(size: 12)))
                .lineLimit(1)
            
            Text("\(item.width)x\(item.height)")
                .font(Font(font_loader.regular(size: 10)))
                .foregroundColor(.secondary)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.2)) {
                isHovered = hovering
            }
        }
        .onAppear {
            loadPreview()
            checkIfDownloaded()
        }
        .onDisappear {
            downloadTask?.cancel()
            progressObservation?.invalidate()
            imageTask?.cancel()
        }
    }
    
    private var downloadButton: some View {
        Button(action: {
            if !isDownloaded {
                downloadWallpaper()
            }
        }) {
            ZStack {
                if isDownloaded {
                    Image(systemName: "checkmark.circle.fill")
                        .font(Font(font_loader.regular(size: 20)))
                        .foregroundColor(.green)
                } else if isDownloading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .brightness(1)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(Font(font_loader.regular(size: 20)))
                        .foregroundColor(.white)
                }
            }
            .padding(8)
            .background(Circle().fill(Color.black.opacity(0.6)))
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(isDownloading || isDownloaded)
    }

    private func checkIfDownloaded() {
        guard let downloadURL = item.downloadURL else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let wpStorageDir = home.appendingPathComponent(".local/share/paper/wallpaper")
        let fileName = "\(item.id)-\(downloadURL.lastPathComponent)"
        let destinationURL = wpStorageDir.appendingPathComponent(fileName)
        
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            isDownloaded = true
        }
    }
    
    private func loadPreview() {
        guard let previewURL = item.previewURL else {
            isLoading = false
            return
        }
        
        let cacheKey = previewURL.absoluteString as NSString
        if let cachedImage = ThumbnailCache.shared.getImage(forKey: cacheKey as String) {
            self.image = cachedImage
            self.isLoading = false
            return
        }
        
        imageTask = URLSession.shared.dataTask(with: previewURL) { data, response, error in
            if let error = error {
                DispatchQueue.main.async {
                    self.isLoading = false
                }
                return
            }
            
            guard let data = data, let nsImage = NSImage(data: data) else {
                DispatchQueue.main.async {
                    self.isLoading = false
                }
                return
            }
            
            ThumbnailCache.shared.setImage(nsImage, forKey: cacheKey as String)
            
            DispatchQueue.main.async {
                self.image = nsImage
                self.isLoading = false
            }
        }
        imageTask?.resume()
    }
    
    private func downloadWallpaper(retryCount: Int = 0) {
        guard let downloadURL = item.downloadURL else { return }
        
        let home = FileManager.default.homeDirectoryForCurrentUser
        let wpStorageDir = home.appendingPathComponent(".local/share/paper/wallpaper")
        
        do {
            try FileManager.default.createDirectory(at: wpStorageDir, withIntermediateDirectories: true)
            
            let fileName = "\(item.id)-\(downloadURL.lastPathComponent)"
            let destinationURL = wpStorageDir.appendingPathComponent(fileName)
            
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                isDownloaded = true
                return
            }
            
            isDownloading = true
            downloadProgress = 0
            
            downloadTask = URLSession.shared.downloadTask(with: downloadURL) { tempURL, response, error in
                DispatchQueue.main.async {
                    self.isDownloading = false
                    self.progressObservation?.invalidate()
                    self.progressObservation = nil
                }
                
                if let error = error {
                    if retryCount < 2 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            self.downloadWallpaper(retryCount: retryCount + 1)
                        }
                    }
                    return
                }
                
                guard let tempURL = tempURL else {
                    return
                }
                
                do {
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try? FileManager.default.removeItem(at: destinationURL)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: destinationURL)
                    
                    DispatchQueue.main.async {
                        self.isDownloaded = true
                        NotificationCenter.default.post(
                            name: NSNotification.Name("WallpaperDownloadCompleted"),
                            object: nil
                        )
                    }
                } catch {
                }
            }
            
            progressObservation = downloadTask?.progress.observe(\.fractionCompleted) { progress, _ in
                DispatchQueue.main.async {
                    self.downloadProgress = progress.fractionCompleted
                }
            }
            
            downloadTask?.resume()
            
        } catch {
            isDownloading = false
            downloadProgress = 0
        }
    }
}

enum WallpaperProvider: String, CaseIterable {
    case wallhaven = "wallhaven"
    case pexels = "pexels"
    
    var displayName: String {
        switch self {
        case .wallhaven: return "Wallhaven"
        case .pexels: return "Pexels"
        }
    }
    
    var icon: String {
        switch self {
        case .wallhaven: return "globe"
        case .pexels: return "video"
        }
    }
}

class WHService: ObservableObject {
    @Published var wallpapers: [AnyWallpaper] = []
    private let baseURL = "https://wallhaven.cc/api/v1/search"
    private var currentSeed: String?
    private var apiKey: String = ""
    
    func loadAPIKey() {
        let keyFile = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/macpaper/WH_API_KEY")
        if FileManager.default.fileExists(atPath: keyFile.path),
           let key = try? String(contentsOf: keyFile) {
            apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var hasAPIKey: Bool { !apiKey.isEmpty }

    func validateAPIKey(_ key: String, completion: @escaping (Bool) -> Void) {
        var request = URLRequest(url: URL(string: "https://wallhaven.cc/api/v1/settings")!)
        request.addValue(key, forHTTPHeaderField: "X-API-Key")
        URLSession.shared.dataTask(with: request) { _, response, _ in
            completion((response as? HTTPURLResponse)?.statusCode == 200)
        }.resume()
    }

    func saveAPIKey(_ key: String) {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/macpaper")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let keyFile = dir.appendingPathComponent("WH_API_KEY")
        try? key.write(to: keyFile, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFile.path)
        apiKey = key
    }

    
    func searchWallpapers(
        query: String? = nil,
        sorting: WHSort = .date_added,
        order: WHOrder = .desc,
        purity: WHPurityStatus = .sfw,
        category: WHCategory = .all,
        atleast: String? = nil,
        ratios: String? = nil,
        topRange: WHTopRange? = nil,
        colors: String? = nil,
        page: Int = 1,
        completion: (() -> Void)? = nil
    ) {
        var components = URLComponents(string: baseURL)!
        var queryItems: [URLQueryItem] = []
        
        if let query = query, !query.isEmpty {
            queryItems.append(URLQueryItem(name: "q", value: query))
        }
        
        queryItems.append(URLQueryItem(name: "sorting", value: sorting.rawValue))
        queryItems.append(URLQueryItem(name: "order", value: order.rawValue))
        queryItems.append(URLQueryItem(name: "purity", value: purity.rawValue))
        queryItems.append(URLQueryItem(name: "categories", value: category.rawValue))
        if let atleast = atleast {
            queryItems.append(URLQueryItem(name: "atleast", value: atleast))
        }
        if let ratios = ratios {
            queryItems.append(URLQueryItem(name: "ratios", value: ratios))
        }
        if let topRange = topRange {
            queryItems.append(URLQueryItem(name: "topRange", value: topRange.rawValue))
        }
        if let colors = colors {
            queryItems.append(URLQueryItem(name: "colors", value: colors))
        }
        queryItems.append(URLQueryItem(name: "page", value: "\(page)"))
        
        if sorting == .random, let seed = currentSeed {
            queryItems.append(URLQueryItem(name: "seed", value: seed))
        }
        
        components.queryItems = queryItems
        
        guard let url = components.url else { return }
        
        var request = URLRequest(url: url)
        if !apiKey.isEmpty {
            request.addValue(apiKey, forHTTPHeaderField: "X-API-Key")
        }
        
        URLSession.shared.dataTask(with: request) { data, _, error in
            defer { completion?() }
            
            if let _ = error {
                return
            }
            
            guard let data = data else { return }
            
            do {
                let response = try JSONDecoder().decode(WHResponse.self, from: data)
                DispatchQueue.main.async {
                    self.wallpapers = response.data.map { AnyWallpaper($0, provider: .wallhaven) }
                    if let seed = response.meta.seed {
                        self.currentSeed = seed
                    }
                }
            } catch {
                print("while decoding response: \(error)")
            }
        }.resume()
    }
    
    func loadMoreWallpapers(
        query: String? = nil,
        sorting: WHSort = .date_added,
        order: WHOrder = .desc,
        purity: WHPurityStatus = .sfw,
        category: WHCategory = .all,
        atleast: String? = nil,
        ratios: String? = nil,
        topRange: WHTopRange? = nil,
        colors: String? = nil,
        page: Int
    ) {
        var components = URLComponents(string: baseURL)!
        var queryItems: [URLQueryItem] = []
        
        if let query = query, !query.isEmpty {
            queryItems.append(URLQueryItem(name: "q", value: query))
        }
        
        queryItems.append(URLQueryItem(name: "sorting", value: sorting.rawValue))
        queryItems.append(URLQueryItem(name: "order", value: order.rawValue))
        queryItems.append(URLQueryItem(name: "purity", value: purity.rawValue))
        queryItems.append(URLQueryItem(name: "categories", value: category.rawValue))
        if let atleast = atleast {
            queryItems.append(URLQueryItem(name: "atleast", value: atleast))
        }
        if let ratios = ratios {
            queryItems.append(URLQueryItem(name: "ratios", value: ratios))
        }
        if let topRange = topRange {
            queryItems.append(URLQueryItem(name: "topRange", value: topRange.rawValue))
        }
        if let colors = colors {
            queryItems.append(URLQueryItem(name: "colors", value: colors))
        }
        queryItems.append(URLQueryItem(name: "page", value: "\(page)"))
        
        if sorting == .random, let seed = currentSeed {
            queryItems.append(URLQueryItem(name: "seed", value: seed))
        }
        
        components.queryItems = queryItems
        
        guard let url = components.url else { return }
        
        var request = URLRequest(url: url)
        if !apiKey.isEmpty {
            request.addValue(apiKey, forHTTPHeaderField: "X-API-Key")
        }
        
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let _ = error {
                return
            }
            
            guard let data = data else { return }
            
            do {
                let response = try JSONDecoder().decode(WHResponse.self, from: data)
                DispatchQueue.main.async {
                    self.wallpapers.append(contentsOf: response.data.map { AnyWallpaper($0, provider: .wallhaven) })
                    if let seed = response.meta.seed {
                        self.currentSeed = seed
                    }
                }
            } catch {
                print("while decoding response: \(error)")
            }
        }.resume()
    }
}

class PexelsService: ObservableObject {
    @Published var videos: [AnyWallpaper] = []
    private let baseURL = "https://api.pexels.com/v1/videos"
    private var apiKey: String = ""
    private var nextPageURL: String?
    
    func setAPIKey(_ key: String) {
        apiKey = key
    }

    func validateAPIKey(_ key: String, completion: @escaping (Bool) -> Void) {
        var components = URLComponents(string: "\(baseURL)/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: "test"),
            URLQueryItem(name: "per_page", value: "1")
        ]
        guard let url = components.url else { completion(false); return }
        var request = URLRequest(url: url)
        request.addValue(key, forHTTPHeaderField: "Authorization")
        
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200, let data = data {
                do {
                    _ = try JSONDecoder().decode(PexelsSearchResponse.self, from: data)
                    completion(true)
                } catch {
                    completion(false)
                }
            } else {
                completion(false)
            }
        }.resume()
    }
    
    func searchVideos(query: String, page: Int = 1, perPage: Int = 15, completion: (() -> Void)? = nil) {
        guard !apiKey.isEmpty else {
            completion?()
            return
        }
        
        var components = URLComponents(string: "\(baseURL)/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
            URLQueryItem(name: "page", value: "\(page)")
        ]
        
        guard let url = components.url else { return }
        
        var request = URLRequest(url: url)
        request.addValue(apiKey, forHTTPHeaderField: "Authorization")
        
        URLSession.shared.dataTask(with: request) { data, _, error in
            defer { completion?() }
            if let _ = error { return }
            guard let data = data else { return }
            
            do {
                let response = try JSONDecoder().decode(PexelsSearchResponse.self, from: data)
                DispatchQueue.main.async {
                    self.videos = response.videos.map { AnyWallpaper(PexelsVideoWrapper(video: $0), provider: .pexels) }
                    self.nextPageURL = response.next_page
                }
            } catch {
            }
        }.resume()
    }
    
    func loadMoreVideos(query: String, page: Int, perPage: Int = 15) {
        guard !apiKey.isEmpty else { return }
        
        var components = URLComponents(string: "\(baseURL)/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
            URLQueryItem(name: "page", value: "\(page)")
        ]
        
        guard let url = components.url else { return }
        
        var request = URLRequest(url: url)
        request.addValue(apiKey, forHTTPHeaderField: "Authorization")
        
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let _ = error { return }
            guard let data = data else { return }
            
            do {
                let response = try JSONDecoder().decode(PexelsSearchResponse.self, from: data)
                DispatchQueue.main.async {
                    self.videos.append(contentsOf: response.videos.map { AnyWallpaper(PexelsVideoWrapper(video: $0), provider: .pexels) })
                    self.nextPageURL = response.next_page
                }
            } catch {
            }
        }.resume()
    }
}

struct PexelsVideoWrapper: WallpaperItem {
    let video: PexelsVideo
    
    var id: String { String(video.id) }
    var width: Int { video.width }
    var height: Int { video.height }
    var previewURL: URL? { URL(string: video.image) }
    var downloadURL: URL? {
        let sorted = video.video_files.sorted { 
            ($0.width ?? 0) * ($0.height ?? 0) > ($1.width ?? 0) * ($1.height ?? 0) 
        }
        if let best = sorted.first, let url = URL(string: best.link) {
            return url
        }
        return nil
    }
    var isVideo: Bool { true }
    var authorName: String? { video.user?.name }
    var authorURL: URL? { video.user?.url != nil ? URL(string: video.user!.url!) : nil }
    var itemURL: URL? { video.url != nil ? URL(string: video.url!) : nil }
}

struct PexelsSearchResponse: Codable {
    let page: Int
    let per_page: Int
    let total_results: Int
    let next_page: String?
    let videos: [PexelsVideo]
}

struct PexelsVideo: Codable {
    let id: Int
    let width: Int
    let height: Int
    let url: String?
    let image: String
    let duration: Int?
    let user: PexelsUser?
    let video_files: [PexelsVideoFile]
    let video_pictures: [PexelsVideoPicture]?
}

struct PexelsUser: Codable {
    let id: Int?
    let name: String?
    let url: String?
}

struct PexelsVideoFile: Codable {
    let id: Int
    let quality: String?
    let file_type: String?
    let width: Int?
    let height: Int?
    let link: String
}

struct PexelsVideoPicture: Codable {
    let id: Int?
    let picture: String?
    let nr: Int?
}

struct WHResponse: Codable {
    let data: [WHWallpaper]
    let meta: WHMeta
}

struct WHWallpaper: Codable {
    let id: String
    let url: String
    let short_url: String
    let views: Int
    let favorites: Int
    let source: String
    let purity: String
    let category: String
    let dimension_x: Int
    let dimension_y: Int
    let resolution: String
    let ratio: String
    let file_size: Int
    let file_type: String
    let created_at: String
    let colors: [String]
    let path: String
    let thumbs: WHThumbs
}

struct WHThumbs: Codable {
    let large: String
    let original: String
    let small: String
}

struct WHMeta: Codable {
    let current_page: Int
    let last_page: Int
    let per_page: Int
    let total: Int
    let query: String?
    let seed: String?

    private enum CodingKeys: String, CodingKey {
        case current_page, last_page, per_page, total, query, seed
    }

    // authenticated requests return per_page as a string ("24"), and tag
    // searches return query as an object, so decode those leniently
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func flexInt(_ key: CodingKeys) -> Int {
            if let v = try? c.decode(Int.self, forKey: key) { return v }
            if let s = try? c.decode(String.self, forKey: key), let v = Int(s) { return v }
            return 0
        }
        current_page = flexInt(.current_page)
        last_page = flexInt(.last_page)
        per_page = flexInt(.per_page)
        total = flexInt(.total)
        query = try? c.decode(String.self, forKey: .query)
        seed = try? c.decode(String.self, forKey: .seed)
    }
}

enum WHSort: String, CaseIterable {
    case date_added = "date_added"
    case relevance = "relevance"
    case random = "random"
    case views = "views"
    case favorites = "favorites"
    case toplist = "toplist"
    
    var displayName: String {
        switch self {
        case .date_added: return NSLocalizedString("sort_date", comment: "Date Added")
        case .relevance: return NSLocalizedString("sort_relevance", comment: "Relevance")
        case .random: return NSLocalizedString("sort_random", comment: "Random")
        case .views: return NSLocalizedString("sort_views", comment: "Views")
        case .favorites: return NSLocalizedString("sort_favorites", comment: "Favorites")
        case .toplist: return NSLocalizedString("sort_top", comment: "Toplist")
        }
    }
}

// only honoured when sorting == toplist
enum WHTopRange: String, CaseIterable {
    case oneDay = "1d"
    case threeDays = "3d"
    case oneWeek = "1w"
    case oneMonth = "1M"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1y"
    
    var displayName: String {
        switch self {
        case .oneDay: return NSLocalizedString("toprange_1d", comment: "1D")
        case .threeDays: return NSLocalizedString("toprange_3d", comment: "3D")
        case .oneWeek: return NSLocalizedString("toprange_1w", comment: "1W")
        case .oneMonth: return NSLocalizedString("toprange_1m", comment: "1M")
        case .threeMonths: return NSLocalizedString("toprange_3m", comment: "3M")
        case .sixMonths: return NSLocalizedString("toprange_6m", comment: "6M")
        case .oneYear: return NSLocalizedString("toprange_1y", comment: "1Y")
        }
    }
}

// the fixed palette wallhaven's `colors` filter accepts
enum WHColors {
    static let palette = [
        "660000", "990000", "cc0000", "cc3333", "ea4c88", "993399", "663399", "333399", "0066cc",
        "0099cc", "66cccc", "77cc33", "669900", "336600", "666600", "999900", "cccc33", "ffff00",
        "ffcc33", "ff9900", "ff6600", "cc6633", "996633", "663300", "000000", "999999", "cccccc",
        "ffffff", "424153"
    ]
    
    static func color(_ hex: String) -> Color {
        let v = Int(hex, radix: 16) ?? 0
        return Color(red: Double((v >> 16) & 0xff) / 255,
                     green: Double((v >> 8) & 0xff) / 255,
                     blue: Double(v & 0xff) / 255)
    }
}

enum WHOrder: String {
    case desc = "desc"
    case asc = "asc"
}

// wallhaven purity bitmask: sfw / sketchy / nsfw
enum WHPurityStatus: String, CaseIterable {
    case sfw = "100"
    case sketchy = "010"
    case nsfw = "001"
    case sfwSketchy = "110"
    case sketchyNsfw = "011"
    case all = "111"

    var displayName: String {
        switch self {
        case .sfw: return "SFW"
        case .sketchy: return NSLocalizedString("purity_sketchy", comment: "Sketchy")
        case .nsfw: return "NSFW"
        case .sfwSketchy: return "SFW + " + NSLocalizedString("purity_sketchy", comment: "Sketchy")
        case .sketchyNsfw: return NSLocalizedString("purity_sketchy", comment: "Sketchy") + " + NSFW"
        case .all: return NSLocalizedString("purity_all", comment: "All")
        }
    }

    // wallhaven only returns nsfw results for requests carrying an api key
    var requiresAPIKey: Bool { rawValue.hasSuffix("1") }
}

enum WHCategory: String, CaseIterable {
    case general = "100"
    case anime = "010"
    case people = "001"
    case all = "111"
    
    var displayName: String {
        switch self {
        case .general: return NSLocalizedString("category_general", comment: "General")
        case .anime: return NSLocalizedString("category_anime", comment: "Anime")
        case .people: return NSLocalizedString("category_people", comment: "People")
        case .all: return NSLocalizedString("category_all", comment: "All")
        }
    }
}

class ThumbnailCache {
    static let shared = ThumbnailCache()
    private var cache = NSCache<NSString, NSImage>()
    
    private init() {
        cache.countLimit = 100
        cache.totalCostLimit = 100 * 1024 * 1024
    }
    
    func getImage(forKey key: String) -> NSImage? {
        return cache.object(forKey: key as NSString)
    }
    
    func setImage(_ image: NSImage, forKey key: String) {
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }
}