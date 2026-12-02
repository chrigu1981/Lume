import SwiftUI

extension HomeView {
    /// Apple TV separates live channels from VOD. Each block keeps the viewer's
    /// enabled rails and their chosen order, including watchlists and history.
    @ViewBuilder
    var homeRows: some View {
        #if os(tvOS)
            ForEach(HomeContentKind.allCases) { kind in
                VStack(alignment: .leading, spacing: 24) {
                    Label(kind.title, systemImage: kind.systemImage)
                        .font(.system(size: 30, weight: .bold))
                        .padding(.horizontal)
                        .accessibilityAddTraits(.isHeader)
                    if hasContent(for: kind) {
                        ForEach(HomeLayoutSettings.resolve(orderRaw: sectionOrderRaw)) { section in
                            homeRow(for: section, kind: kind)
                        }
                    } else {
                        emptyGroup(for: kind)
                    }
                }
                .padding(.top, 12)
            }
        #else
            ForEach(HomeLayoutSettings.resolve(orderRaw: sectionOrderRaw)) { section in
                homeRow(for: section)
            }
        #endif
    }

    #if os(tvOS)
        private func emptyGroup(for kind: HomeContentKind) -> some View {
            Button {
                switch kind {
                case .live: router.selectedTab = .liveTV
                case .series: router.selectedTab = .series
                case .movie: router.selectedTab = .movies
                }
            } label: {
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Watch something or mark titles as favorites and they'll show up here.")
                            .font(.system(size: 22)).foregroundStyle(.secondary)
                        Text("Open Library").font(.system(size: 22, weight: .semibold))
                    }
                    Spacer()
                    Image(systemName: "chevron.forward")
                }
            }
            .buttonStyle(TVSettingsRowButtonStyle())
            .padding(.horizontal)
        }
    #endif

    private func hasContent(for kind: HomeContentKind) -> Bool {
        HomeLayoutSettings.resolve(orderRaw: sectionOrderRaw).contains { section in
            guard isSectionEnabled(section) else { return false }
            if section == .sports { return kind == .live && sportsRailHasContent }
            if section == .forYou, kind != .live, !recommendationsLoaded { return true }
            return items(for: section).contains { $0.contentKind == kind }
        }
    }

    private func items(for section: HomeSection) -> [HomeMediaItem] {
        switch section {
        case .recentlyWatched: recentlyWatched
        case .favorites: favorites
        case .forYou: recommendations
        case .trendingMovies: trendingMovies
        case .trendingSeries: trendingSeries
        case .traktWatchlist, .simklWatchlist, .mdblistWatchlist:
            HomeWatchlistSource(section: section).flatMap { watchlists[$0] } ?? []
        case .sports, .downloads: []
        }
    }

    @ViewBuilder
    private func homeRow(for section: HomeSection, kind: HomeContentKind? = nil) -> some View {
        if isSectionEnabled(section) {
            let filtered = items(for: section).filter { kind == nil || $0.contentKind == kind }
            switch section {
            case .recentlyWatched:
                rail("Recently Watched", filtered, onRemove: removeFromRecentlyWatched)
            case .favorites:
                rail("Favorites", filtered)
            case .forYou:
                forYouRow(filtered, kind: kind)
            case .trendingMovies:
                rail("Trending Movies", filtered)
            case .trendingSeries:
                rail("Trending Series", filtered)
            case .traktWatchlist, .simklWatchlist, .mdblistWatchlist:
                if let source = HomeWatchlistSource(section: section) {
                    rail(source.rowTitle, filtered)
                }
            case .sports:
                sportsRow(kind: kind)
            case .downloads:
                HomeDownloadsRow(seriesResume: seriesResume, animationNamespace: animationNamespace, onSeeAll: showAllDownloads)
            }
        }
    }

    @ViewBuilder
    private func forYouRow(_ items: [HomeMediaItem], kind: HomeContentKind?) -> some View {
        if kind != .live, kind == nil || !items.isEmpty || !recommendationsLoaded {
            ForYouRow(
                items: items,
                seriesResume: seriesResume,
                isLoading: !recommendationsLoaded,
                onPlayLive: playChannel,
                onVote: vote,
                animationNamespace: animationNamespace
            )
        }
    }

    @ViewBuilder
    private func sportsRow(kind: HomeContentKind?) -> some View {
        if kind == nil || kind == .live { SportsHomeRail(isSyncBusy: isSyncBusy) }
    }

    @ViewBuilder
    private func rail(
        _ title: LocalizedStringKey,
        _ items: [HomeMediaItem],
        onRemove: ((HomeMediaItem) -> Void)? = nil
    ) -> some View {
        if !items.isEmpty {
            HomeRow(
                title: title,
                items: items,
                seriesResume: seriesResume,
                onPlayLive: playChannel,
                onRemove: onRemove,
                onStartMultiView: startMultiView,
                animationNamespace: animationNamespace
            )
        }
    }
}
