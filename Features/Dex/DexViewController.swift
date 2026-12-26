import CoreLocation
import LivingDexCore
import MidgarCore
import MidgarOffersUI
import UIKit

/// The Dex — the heart of the game. Two modes:
/// • **Nearby**: your Regional Dex — every species that occurs near you, as
///   fillable slots (locked silhouettes you reveal by catching), with completion.
/// • **Caught**: your lifetime collection, searchable and sortable.
final class DexViewController: UIViewController, UICollectionViewDelegate, UISearchResultsUpdating {
    private enum Section { case main }
    private enum Mode: Int { case nearby, caught }

    private let segmented = UISegmentedControl(items: [String(localized: "Nearby"), String(localized: "Caught")])
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, DexTile>!
    private weak var headerView: DexHeaderView?
    private let refreshControl = UIRefreshControl()

    private enum RegionState { case idle, loading, loaded, failed }
    private var mode: Mode = .nearby
    private var caught: [DexEntry] = []
    private var regional: [RegionSpecies] = []
    private var observer: AnyObject?
    private var regionState: RegionState = .idle
    private var lastRegionCell: RegionCell?
    private var displayedTileCount = 0

    private var sort: Sort = .recent
    private var realmFilter: Realm?
    private var caughtFilter: CaughtFilter = .all
    private var query: String = ""
    private var searchWork: DispatchWorkItem?
    private lazy var locationManager = CLLocationManager()
    private var awaitingRegionFix = false
    private var searchItem: UIBarButtonItem!
    private var modeItem: UIBarButtonItem!
    private var catchItem: UIBarButtonItem!
    private var readingItems: [UIBarButtonItem] = []

    private enum Sort: String, CaseIterable {
        case recent = "Recent", name = "A–Z", rarity = "Rarity"

        var displayName: String {
            switch self {
            case .recent: return String(localized: "Recent")
            case .name: return String(localized: "A–Z")
            case .rarity: return String(localized: "Rarity")
            }
        }
    }
    private enum CaughtFilter: CaseIterable {
        case all, caught, uncaught
        var title: String {
            switch self {
            case .all: return String(localized: "All")
            case .caught: return String(localized: "Caught")
            case .uncaught: return String(localized: "Not caught")
            }
        }
    }

    /// Coarse ~0.5° location bucket — matches RegionStore's per-cell cache so a
    /// re-appearance in the same area is a no-op and travel triggers a refetch.
    private struct RegionCell: Equatable { let x: Int; let y: Int }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        segmented.selectedSegmentIndex = 0
        segmented.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        #if DEBUG
        if ["caught", "reveal", "search"].contains(DemoSeeder.route) { segmented.selectedSegmentIndex = 1; mode = .caught }
        #endif

        configureCollectionView()
        configureDataSource()
        configureSearch()
        configureSideBar()
        updateBarButtons()
        startObserving()
        locationManager.delegate = self
        welcomeCampaigns()
    }

    /// Gives a campaign its ribbon over the Dex, never over the Field's camera, and only where Pro has something to
    /// sell.
    private func welcomeCampaigns() {
        MidgarOfferRibbon.attach(to: self, isGoodMoment: { ModelFeatureVisibility.current.presentsPaywall }) { [weak self] _ in
            guard let self else { return }
            PaywallPresenter.present(from: self, placement: .ribbon)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("dex")
        if regionState != .loading { fetchRegion(force: false) }
        #if DEBUG
        if DemoSeeder.route == "card", !didDemoPush, let entry = DemoSeeder.cardEntry(in: caught) {
            didDemoPush = true
            navigationController?.pushViewController(CardDetailViewController(entry: entry), animated: false)
        }
        if let query = DemoSeeder.searchQuery, !didDemoPush {
            didDemoPush = true
            navigationItem.searchController?.searchBar.text = query
            scheduleSearch(query)
        }
        if DemoSeeder.route == "reveal", !didDemoPush {
            didDemoPush = true
            DemoSeeder.presentReveal(from: self)
        }
        #endif
    }

    #if DEBUG
    private var didDemoPush = false
    #endif

    // MARK: Layout

    private func configureCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] _, environment in
            self?.gridSection(in: environment)
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .systemBackground
        collectionView.alwaysBounceVertical = true
        collectionView.register(DexCell.self, forCellWithReuseIdentifier: DexCell.reuseID)
        collectionView.delegate = self
        refreshControl.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private static let gridItemInset: CGFloat = 5
    private static let gridSectionMargin: CGFloat = 8
    private static let cellAspect: CGFloat = 1.09

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        collectionView?.collectionViewLayout.invalidateLayout()
    }

    /// The grid for the width the layout is given. A phone-width space keeps three columns
    /// inside the safe area. Anything wider takes an even count, inset equally on both sides
    /// by the larger safe-area edge so the middle of the grid sits at the middle of the window
    /// and a vertical fold falls between two columns, never through a tile.
    private func gridSection(in environment: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let insets = collectionView.safeAreaInsets
        let width = environment.container.contentSize.width
        let columns = AdaptiveLayout.gridColumnCount(forWidth: width - insets.left - insets.right)
        let wide = columns > AdaptiveLayout.phoneGridColumns
        let sideInset = wide ? max(insets.left, insets.right) + Self.gridSectionMargin : Self.gridSectionMargin  // duo-audit:ignore symmetric about the window centre so the fold falls between columns
        let spanWidth = wide ? width - 2 * sideInset : width - insets.left - insets.right - 2 * Self.gridSectionMargin
        let rowHeight = spanWidth / CGFloat(columns) * Self.cellAspect

        let item = NSCollectionLayoutItem(layoutSize: .init(
            widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .fractionalHeight(1)))
        item.contentInsets = .init(
            top: Self.gridItemInset, leading: Self.gridItemInset, bottom: Self.gridItemInset, trailing: Self.gridItemInset)
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(rowHeight)),
            subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsetsReference = wide ? .none : .safeArea
        section.contentInsets = .init(top: 6, leading: sideInset, bottom: 24, trailing: sideInset)
        let header = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(96)),
            elementKind: DexHeaderView.elementKind, alignment: .top)
        section.boundarySupplementaryItems = [header]
        return section
    }

    private func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource<Section, DexTile>(collectionView: collectionView) {
            cv, indexPath, tile in
            let cell = cv.dequeueReusableCell(withReuseIdentifier: DexCell.reuseID, for: indexPath) as! DexCell
            cell.configure(tile)
            return cell
        }
        let headerRegistration = UICollectionView.SupplementaryRegistration<DexHeaderView>(
            elementKind: DexHeaderView.elementKind
        ) { [weak self] view, _, _ in
            self?.headerView = view
            self?.configureHeaderView(view)
        }
        dataSource.supplementaryViewProvider = { cv, _, indexPath in
            cv.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    private func configureSearch() {
        let searchController = UISearchController(searchResultsController: nil)
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = String(localized: "Search species")
        navigationItem.searchController = searchController
        updateSearchPlacement()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSearchPlacement()
    }

    /// In a vertical bar the search is a button rather than a field, because a field is centred in
    /// the navigation bar and a book pose puts the fold through its middle.
    private func updateSearchPlacement() {
        let placement: UINavigationItem.SearchBarPlacement =
            VerticalBar.isPresent(in: traitCollection) ? .integratedButton : .integrated
        guard navigationItem.preferredSearchBarPlacement != placement else { return }
        navigationItem.preferredSearchBarPlacement = placement
    }

    /// Sort (Caught only) + realm filter + a caught/uncaught filter (Nearby only).
    private func updateBarButtons() {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "line.3.horizontal.decrease.circle"),
            menu: buildFilterMenu())
        item.title = String(localized: "Filter")
        navigationItem.rightBarButtonItems = [item]
        modeItem.title = mode == .nearby ? String(localized: "Caught") : String(localized: "Nearby")
        modeItem.image = UIImage(systemName: mode == .nearby ? "list.bullet.rectangle" : "mappin.and.ellipse")
    }

    /// The foot of a vertical bar: find what the person is looking for, switch rooms, and the one
    /// action this screen exists for. Plain bar items with an icon and a title, never a menu.
    private func configureSideBar() {
        searchItem = UIBarButtonItem(
            title: String(localized: "Search"), image: UIImage(systemName: "magnifyingglass"),
            primaryAction: UIAction { [weak self] _ in self?.focusSearch() })
        modeItem = UIBarButtonItem(
            title: String(localized: "Caught"), image: UIImage(systemName: "list.bullet.rectangle"),
            primaryAction: UIAction { [weak self] _ in self?.toggleMode() })
        catchItem = UIBarButtonItem(
            title: String(localized: "Catch"), image: UIImage(systemName: "camera.fill"),
            primaryAction: UIAction { [weak self] _ in self?.goToField() })
        readingItems = [searchItem, modeItem, catchItem]
        toolbarItems = readingItems
    }

    private func buildFilterMenu() -> UIMenu {
        var children: [UIMenuElement] = []
        if mode == .caught {
            let sortActions = Sort.allCases.map { s in
                UIAction(title: s.displayName, state: sort == s ? .on : .off) { [weak self] _ in
                    self?.view.endEditing(true)
                    self?.sort = s; self?.updateBarButtons(); self?.reload()
                }
            }
            children.append(UIMenu(title: String(localized: "Sort"), options: .displayInline, children: sortActions))
        }
        let realmActions = ([Realm?.none] + Realm.allCases.map { Optional($0) }).map { r in
            UIAction(title: r.map { RealmArt.displayName($0) } ?? String(localized: "All realms"), state: realmFilter == r ? .on : .off) { [weak self] _ in
                self?.view.endEditing(true)
                self?.realmFilter = r; self?.updateBarButtons(); self?.reload()
            }
        }
        children.append(UIMenu(title: String(localized: "Realm"), options: .displayInline, children: realmActions))
        if mode == .nearby {
            let showActions = CaughtFilter.allCases.map { f in
                UIAction(title: f.title, state: caughtFilter == f ? .on : .off) { [weak self] _ in
                    self?.view.endEditing(true)
                    self?.caughtFilter = f; self?.updateBarButtons(); self?.reload()
                }
            }
            children.append(UIMenu(title: String(localized: "Show"), options: .displayInline, children: showActions))
        }
        return UIMenu(children: children)
    }

    private func focusSearch() {
        guard let searchController = navigationItem.searchController else { return }
        view.endEditing(true)
        searchController.isActive = true
        searchController.searchBar.becomeFirstResponder()
    }

    private func toggleMode() {
        view.endEditing(true)
        segmented.selectedSegmentIndex = segmented.selectedSegmentIndex == 0 ? 1 : 0
        modeChanged()
    }

    // MARK: Search

    func updateSearchResults(for searchController: UISearchController) {
        scheduleSearch(searchController.searchBar.text ?? "")
    }

    private func scheduleSearch(_ text: String) {
        searchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.query != text else { return }
                self.query = text
                self.reload(animated: false)
            }
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    // MARK: Data

    private func startObserving() {
        observer = CollectionStore.shared.observeDex { [weak self] entries in
            MainActor.assumeIsolated {
                self?.caught = entries
                self?.reload()
            }
        }
    }

    private func fetchRegion(force: Bool) {
        let ctx = LocationProvider.shared.currentContext()
        guard let lat = ctx.latitude, let lng = ctx.longitude else {
            refreshControl.endRefreshing()
            reload()
            return
        }
        let cell = RegionCell(x: Int((lat / 0.5).rounded(.down)), y: Int((lng / 0.5).rounded(.down)))
        if !force, regionState == .loaded, cell == lastRegionCell {
            refreshControl.endRefreshing()
            return
        }
        if regionState != .loaded { regionState = .loading }
        reload()
        Task { @MainActor in
            if let species = await RegionStore.shared.regionalSpecies(latitude: lat, longitude: lng) {
                regional = species
                regionState = .loaded
                lastRegionCell = cell
            } else if regionState != .loaded {
                regionState = .failed
            }
            refreshControl.endRefreshing()
            reload()
        }
    }

    @objc private func pullToRefresh() {
        Haptics.tap()
        if mode == .nearby {
            fetchRegion(force: true)
        } else {
            refreshControl.endRefreshing()
        }
    }

    @objc private func modeChanged() {
        mode = Mode(rawValue: segmented.selectedSegmentIndex) ?? .nearby
        updateBarButtons()
        reload()
    }

    private func reload(animated: Bool = true) {
        let tiles = (mode == .nearby) ? nearbyTiles() : caughtTiles()
        displayedTileCount = tiles.count
        updateHeader()
        applySnapshot(tiles, animated: animated)
        setNeedsUpdateContentUnavailableConfiguration()
    }

    /// DexTile identity is speciesId; a duplicate id (e.g. a server-sourced Regional payload repeating
    /// a species) would trip the diffable data source's "identical items" assertion, so dedupe defensively.
    private func applySnapshot(_ tiles: [DexTile], animated: Bool) {
        var seen = Set<String>()
        let tiles = tiles.filter { seen.insert($0.speciesId).inserted }
        let previous = dataSource.snapshot()
        let previousById = Dictionary(
            previous.itemIdentifiers.map { ($0.speciesId, $0) }, uniquingKeysWith: { a, _ in a })
        var snapshot = NSDiffableDataSourceSnapshot<Section, DexTile>()
        snapshot.appendSections([.main])
        snapshot.appendItems(tiles, toSection: .main)
        let reconfigured = tiles.filter { tile in
            guard let old = previousById[tile.speciesId] else { return false }
            return !old.contentEquals(tile)
        }
        if !reconfigured.isEmpty { snapshot.reconfigureItems(reconfigured) }
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    private func nearbyTiles() -> [DexTile] {
        let caughtById = Dictionary(caught.map { ($0.speciesId, $0) }, uniquingKeysWith: { a, _ in a })
        let sciById = Dictionary(regional.map { ($0.speciesId, $0.scientificName) }, uniquingKeysWith: { a, _ in a })
        let tiles: [DexTile] = regional.enumerated().map { i, sp in
            if let e = caughtById[sp.speciesId] {
                return DexTile(number: i + 1, speciesId: sp.speciesId, name: e.commonName,
                               imagePath: e.bestImagePath, rarity: e.rarity, realm: e.realm, locked: false)
            }
            return DexTile(number: i + 1, speciesId: sp.speciesId, name: sp.displayName,
                           imagePath: nil, rarity: sp.rarity, realm: sp.realm, locked: true)
        }
        return tiles.filter { tile in
            if let realm = realmFilter, tile.realm != realm { return false }
            switch caughtFilter {
            case .all: break
            case .caught: if tile.locked { return false }
            case .uncaught: if !tile.locked { return false }
            }
            guard !query.isEmpty else { return true }
            if tile.name.localizedCaseInsensitiveContains(query) { return true }
            return sciById[tile.speciesId]?.localizedCaseInsensitiveContains(query) ?? false
        }
    }

    private func caughtTiles() -> [DexTile] {
        var entries = caught
        if let realm = realmFilter { entries = entries.filter { $0.realm == realm } }
        if !query.isEmpty {
            entries = entries.filter {
                $0.commonName.localizedCaseInsensitiveContains(query) ||
                $0.scientificName.localizedCaseInsensitiveContains(query)
            }
        }
        switch sort {
        case .recent: entries.sort { $0.lastCaughtAt > $1.lastCaughtAt }
        case .name: entries.sort { $0.commonName.localizedCaseInsensitiveCompare($1.commonName) == .orderedAscending }
        case .rarity: entries.sort { $0.rarity > $1.rarity }
        }
        return entries.enumerated().map { i, e in
            DexTile(number: i + 1, speciesId: e.speciesId, name: e.commonName,
                    imagePath: e.bestImagePath, rarity: e.rarity, realm: e.realm, locked: false)
        }
    }

    private func updateHeader() {
        if let headerView { configureHeaderView(headerView) }
    }

    private func configureHeaderView(_ header: DexHeaderView) {
        header.embedModeControl(segmented)
        header.realmStrip.onSelect = { [weak self] realm in
            guard let self else { return }
            self.realmFilter = realm
            self.updateBarButtons()
            self.reload()
        }
        if mode == .nearby {
            let caughtIds = Set(caught.map { $0.speciesId })
            let owned = regional.filter { caughtIds.contains($0.speciesId) }.count
            header.showCompletion(caught: owned, total: regional.count)
        } else {
            let rarePlus = caught.filter { $0.rarity >= .rare }.count
            header.showSummary(
                species: caught.count,
                detail: rarePlus == 0 ? String(localized: "your collection") : String(localized: "\(rarePlus) rare or better"))
        }
        header.showRealms(realmEntries(), selected: realmFilter)
    }

    /// One medallion per realm worth showing: the three everyone starts with always, the rarer
    /// realms once they hold something. Nearby counts caught over catchable; Caught counts catches.
    private func realmEntries() -> [RealmStripView.Entry] {
        let caughtIds = Set(caught.map { $0.speciesId })
        func detail(_ realm: Realm) -> (text: String, count: Int) {
            if mode == .nearby {
                let local = regional.filter { $0.realm == realm }
                let owned = local.filter { caughtIds.contains($0.speciesId) }.count
                return ("\(owned)/\(local.count)", local.count)
            }
            let owned = caught.filter { $0.realm == realm }.count
            return ("\(owned)", owned)
        }
        let always: Set<Realm> = [.animals, .plants, .fungi]
        return Realm.allCases.compactMap { realm in
            let info = detail(realm)
            guard always.contains(realm) || info.count > 0 else { return nil }
            return RealmStripView.Entry(realm: realm, detail: info.text)
        }
    }

    // MARK: Empty / loading / error states

    override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
        contentUnavailableConfiguration = unavailableConfiguration()
    }

    private func unavailableConfiguration() -> UIContentUnavailableConfiguration? {
        guard displayedTileCount == 0 else { return nil }
        return mode == .nearby ? nearbyUnavailable() : caughtUnavailable()
    }

    private func nearbyUnavailable() -> UIContentUnavailableConfiguration {
        if LocationProvider.shared.currentContext().latitude == nil {
            switch locationManager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: return .loading()
            default: return locationAccessConfiguration()
            }
        }
        if !query.isEmpty { return .search() }
        switch regionState {
        case .idle, .loading:
            return .loading()
        case .failed:
            return emptyConfiguration(
                symbol: "wifi.slash", title: String(localized: "Can't reach the field guide"),
                subtitle: String(localized: "Check your connection and try again."),
                buttonTitle: String(localized: "Retry"), action: UIAction { [weak self] _ in self?.fetchRegion(force: true) })
        case .loaded:
            if realmFilter != nil || caughtFilter != .all {
                return emptyConfiguration(
                    symbol: "line.3.horizontal.decrease.circle", title: String(localized: "No matches"),
                    subtitle: String(localized: "No nearby species match the current filters."))
            }
            return emptyConfiguration(
                symbol: "leaf", title: String(localized: "Nothing catalogued here yet"),
                subtitle: String(localized: "Catch something nearby to start your Regional Dex."), art: .fungi)
        }
    }

    private func caughtUnavailable() -> UIContentUnavailableConfiguration {
        if !query.isEmpty { return .search() }
        if realmFilter != nil {
            return emptyConfiguration(
                symbol: "line.3.horizontal.decrease.circle", title: String(localized: "No matches"),
                subtitle: String(localized: "No caught species match the current filters."))
        }
        return emptyConfiguration(
            symbol: "camera.viewfinder", title: String(localized: "Your dex is empty"),
            subtitle: String(localized: "Point the camera at anything alive to make your first catch."),
            buttonTitle: String(localized: "Go to Field"), action: UIAction { [weak self] _ in self?.goToField() }, art: .animals)
    }

    private func locationAccessConfiguration() -> UIContentUnavailableConfiguration {
        emptyConfiguration(
            symbol: "location.slash", title: String(localized: "Location access needed"),
            subtitle: String(localized: "Turn on location to reveal the species living near you — your Regional Dex."),
            buttonTitle: String(localized: "Grant Access"), action: UIAction { [weak self] _ in self?.handleLocationAccess() }, art: .plants)
    }

    private func emptyConfiguration(
        symbol: String, title: String, subtitle: String?,
        buttonTitle: String? = nil, action: UIAction? = nil, art: Realm? = nil
    ) -> UIContentUnavailableConfiguration {
        var config = UIContentUnavailableConfiguration.empty()
        if let art, let image = RealmArt.image(for: art) {
            config.image = image
            config.imageProperties.maximumSize = CGSize(width: 150, height: 150)
            config.imageProperties.cornerRadius = 75
        } else {
            config.image = UIImage(systemName: symbol)
        }
        config.text = title
        config.secondaryText = subtitle
        if let buttonTitle, let action {
            var button = UIButton.Configuration.bordered()
            button.title = buttonTitle
            button.baseForegroundColor = DesignSystem.Color.accent
            config.button = button
            config.buttonProperties.primaryAction = action
        }
        return config
    }

    /// Event-driven: the retry is fired by the location delegate the moment authorization is granted
    /// and a fix lands, not on a fixed timer that usually elapses before the user has answered the dialog.
    private func handleLocationAccess() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            awaitingRegionFix = true
            LocationProvider.shared.requestAuthorization()
            locationManager.startUpdatingLocation()
        default:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }

    private func goToField() {
        tabBarController?.selectedIndex = 0
    }

    // MARK: Selection & context menu

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let tile = dataSource.itemIdentifier(for: indexPath) else { return }
        Haptics.tap()
        guard !tile.locked, let entry = caught.first(where: { $0.speciesId == tile.speciesId }) else {
            if tile.locked { showLockedPeek(tile) }
            return
        }
        let detail = CardDetailViewController(entry: entry)
        detail.preferredTransition = .zoom { [weak self] _ in
            guard let self,
                  let indexPath = self.dataSource.indexPath(for: tile),
                  let cell = self.collectionView.cellForItem(at: indexPath) else { return nil }
            return cell
        }
        navigationController?.pushViewController(detail, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first,
              let tile = dataSource.itemIdentifier(for: indexPath), !tile.locked else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let release = UIAction(title: String(localized: "Release"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self?.confirmRelease(speciesId: tile.speciesId, name: tile.name,
                                     sourceView: collectionView.cellForItem(at: indexPath))
            }
            return UIMenu(title: tile.name, children: [release])
        }
    }

    /// Shared confirm-and-release flow, mirroring CardDetailViewController's sheet
    /// so the grid's long-press action never destroys photos in a single tap.
    private func confirmRelease(speciesId: String, name: String, sourceView: UIView?) {
        let alert = UIAlertController(
            title: String(localized: "Release \(name)?"),
            message: String(localized: "This removes it from your dex, along with your photos. It can't be undone."),
            preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: String(localized: "Release"), style: .destructive) { [weak self] _ in
            self?.performRelease(speciesId: speciesId)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = sourceView ?? view
            popover.sourceRect = sourceView?.bounds ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(alert, animated: true)
    }

    private func performRelease(speciesId: String) {
        do {
            try CollectionStore.shared.release(speciesId: speciesId)
            Haptics.tap()
        } catch {
            MidgarLog.error("release failed: \(error.localizedDescription)", category: .persistence)
            let alert = UIAlertController(
                title: String(localized: "Couldn't release"),
                message: String(localized: "Something went wrong releasing that species. Please try again."),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
            present(alert, animated: true)
        }
    }

    private func showLockedPeek(_ tile: DexTile) {
        let alert = UIAlertController(
            title: String(localized: "Not yet caught"),
            message: lockedPeekMessage(for: tile),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "To the Field"), style: .default) { [weak self] _ in
            self?.goToField()
        })
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .cancel))
        present(alert, animated: true)
    }

    /// One full sentence per realm, so each translation can phrase the realm noun in context.
    private func lockedPeekMessage(for tile: DexTile) -> String {
        let rarity = tile.rarity.title.lowercased()
        switch tile.realm {
        case .animals: return String(localized: "A \(rarity) animal lives near you. Find it in the field to add it to your dex.")
        case .plants: return String(localized: "A \(rarity) plant lives near you. Find it in the field to add it to your dex.")
        case .fungi: return String(localized: "A \(rarity) fungus lives near you. Find it in the field to add it to your dex.")
        case .protists: return String(localized: "A \(rarity) protist lives near you. Find it in the field to add it to your dex.")
        case .other: return String(localized: "A \(rarity) organism lives near you. Find it in the field to add it to your dex.")
        }
    }
}

extension DexViewController: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard awaitingRegionFix else { return }
            switch locationManager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                locationManager.startUpdatingLocation()
            case .denied, .restricted:
                awaitingRegionFix = false
                locationManager.stopUpdatingLocation()
                reload()
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let hasFix = !locations.isEmpty
        MainActor.assumeIsolated {
            guard awaitingRegionFix, hasFix else { return }
            awaitingRegionFix = false
            locationManager.stopUpdatingLocation()
            if mode == .nearby { fetchRegion(force: true) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MidgarLog.error("dex location failed: \(error.localizedDescription)", category: .location)
    }
}
