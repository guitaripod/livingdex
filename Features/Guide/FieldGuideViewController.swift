import LivingDexCore
import UIKit
import MidgarCore

/// The in-app Field Guide — an educational hub that explains the whole app and
/// the real science behind it: how catching works, what each realm of life
/// actually *is* (answering "wait, what even is fungi?"), how rarity is earned
/// from real ecology, and where the data comes from. Pure layout over
/// `FieldGuide` content; realm art is the bundled Gemini illustration set.
final class FieldGuideViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let rail = UIView()
    private let railStack = UIStackView()
    private var railWidth: NSLayoutConstraint!
    private var heroView: UIView?
    private var chapterTargets: [(title: String, symbol: String, target: UIView)] = []
    private var shownRailWidth: CGFloat?
    private var column: ScrollColumn?
    private var realmFlow: ColumnFlow?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Field Guide")
        view.backgroundColor = .systemGroupedBackground
        navigationItem.largeTitleDisplayMode = .never
        configureSideBar()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: DesignSystem.Spacing.l, right: 0)

        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = DesignSystem.Spacing.m
        scrollView.addSubview(stack)

        view.addSubview(scrollView)
        view.addSubview(rail)
        rail.isHidden = true
        rail.backgroundColor = .secondarySystemGroupedBackground
        rail.translatesAutoresizingMaskIntoConstraints = false
        railWidth = rail.widthAnchor.constraint(equalToConstant: 0)
        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        rail.addSubview(separator)
        NSLayoutConstraint.activate([
            rail.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            rail.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            rail.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            railWidth,
            separator.topAnchor.constraint(equalTo: rail.topAnchor),
            separator.bottomAnchor.constraint(equalTo: rail.bottomAnchor),
            separator.trailingAnchor.constraint(equalTo: rail.trailingAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),
        ])

        railStack.axis = .vertical
        railStack.alignment = .fill
        railStack.spacing = 6
        railStack.translatesAutoresizingMaskIntoConstraints = false
        rail.addSubview(railStack)
        NSLayoutConstraint.activate([
            railStack.topAnchor.constraint(equalTo: rail.topAnchor, constant: DesignSystem.Spacing.l),
            railStack.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: DesignSystem.Spacing.m),
            railStack.trailingAnchor.constraint(equalTo: rail.trailingAnchor, constant: -DesignSystem.Spacing.m),
            railStack.bottomAnchor.constraint(lessThanOrEqualTo: rail.bottomAnchor, constant: -DesignSystem.Spacing.l),
        ])

        column = ScrollColumn(
            content: stack, in: scrollView, of: view, margin: DesignSystem.Spacing.m,
            maxWidth: AdaptiveLayout.readableColumnWidth + 80, top: DesignSystem.Spacing.m, bottom: 0)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        buildContent()
        buildRailContent()
    }

    /// The foot of a vertical bar: the guide teaches catching, so the one press is a way to put it
    /// into practice. Plain item with a symbol and a title, no menu.
    private func configureSideBar() {
        let catchItem = UIBarButtonItem(
            title: String(localized: "Catch"), image: UIImage(systemName: "camera.fill"),
            primaryAction: UIAction { [weak self] _ in self?.tabBarController?.selectedIndex = 0 })
        toolbarItems = [catchItem]
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("field_guide", feature: true)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        column?.centerOnWindow(safeAreaInsets: shownRailWidth == nil ? view.safeAreaInsets : .zero)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let railWidth = showsRail ? railWidth(for: view) : nil
        let articleLeading = articleLeadingInset(for: railWidth)
        if railWidth != shownRailWidth || articleLeading != column?.leadingInset {
            applyRail(width: railWidth, articleLeading: articleLeading)
        }
        let twoColumns = scrollView.bounds.width >= Self.twoColumnMinimumWidth
        realmFlow?.setColumnCount(twoColumns ? 2 : 1)
    }

    private static let twoColumnMinimumWidth: CGFloat = 640
    private static let railFallbackWidth: CGFloat = 280
    private static let railGap: CGFloat = 20

    /// A rail of chapters only where the window is landscape and wide enough for one beside the
    /// article; a phone-width screen keeps the single readable column.
    private var showsRail: Bool {
        let size = view.bounds.size
        return size.width > size.height && size.width >= 720
    }

    /// The leading panel's width. With a fold, it ends where the fold begins, so the article starts
    /// in the other half and no text is bent across the hinge; flat, it is a fixed sidebar.
    private func railWidth(for view: UIView) -> CGFloat {
        if let fold = activeFoldFrame(in: view) {
            return max(0, fold.minX - view.safeAreaInsets.left - Self.railGap)
        }
        return Self.railFallbackWidth
    }

    private func articleLeadingInset(for width: CGFloat?) -> CGFloat {
        guard width != nil else { return 0 }
        if let fold = activeFoldFrame(in: view) {
            return fold.maxX + Self.railGap - view.safeAreaInsets.left
        }
        return width! + Self.railGap
    }

    /// The fold's physical band while the device is partly closed, or nil when it is flat.
    private func activeFoldFrame(in view: UIView) -> CGRect? {
        guard #available(iOS 27.1, *) else { return nil }
        return view.reservedRegions(kind: .division).first { $0.isActive }?.frame
    }

    /// Shows or hides the chapter rail and moves the article beside it, in one pass so the fold
    /// never shows a frame with both layouts at once.
    private func applyRail(width: CGFloat?, articleLeading: CGFloat) {
        shownRailWidth = width
        rail.isHidden = width == nil
        heroView?.isHidden = width != nil
        railWidth.constant = width ?? 0
        column?.setLeadingInset(articleLeading)
        column?.centerOnWindow(safeAreaInsets: width == nil ? view.safeAreaInsets : .zero)
    }

    private func buildRailContent() {
        let title = UILabel()
        title.text = String(localized: "Field Guide")
        title.font = boldFont(.largeTitle)
        title.numberOfLines = 0

        let intro = UILabel()
        intro.text = FieldGuide.introSubtitle
        intro.font = .preferredFont(forTextStyle: .subheadline)
        intro.adjustsFontForContentSizeCategory = true
        intro.textColor = .secondaryLabel
        intro.numberOfLines = 0

        let contents = UILabel()
        contents.text = String(localized: "Contents").uppercased()
        contents.font = boldFont(.footnote)
        contents.textColor = DesignSystem.Color.accent
        contents.numberOfLines = 0

        railStack.addArrangedSubview(title)
        railStack.addArrangedSubview(intro)
        railStack.setCustomSpacing(DesignSystem.Spacing.l, after: intro)
        railStack.addArrangedSubview(contents)
        for chapter in chapterTargets {
            railStack.addArrangedSubview(chapterButton(chapter))
        }
        railStack.addArrangedSubview(flexibleSpace())
        railStack.addArrangedSubview(catchCard())
    }

    private func chapterButton(_ chapter: (title: String, symbol: String, target: UIView)) -> UIControl {
        var configuration = UIButton.Configuration.plain()
        configuration.title = chapter.title
        configuration.image = UIImage(systemName: chapter.symbol)
        configuration.imagePadding = 10
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.scroll(to: chapter.target)
        })
        button.contentHorizontalAlignment = .leading
        button.titleLabel?.font = boldFont(.subheadline)
        return button
    }

    private func flexibleSpace() -> UIView {
        let space = UIView()
        space.setContentHuggingPriority(.defaultLow, for: .vertical)
        space.heightAnchor.constraint(greaterThanOrEqualToConstant: DesignSystem.Spacing.l).isActive = true
        return space
    }

    /// The guide's one press, at the foot of the rail: read enough, then go find something.
    private func catchCard() -> UIView {
        let symbol = UIImageView(image: UIImage(systemName: "camera.viewfinder"))
        symbol.tintColor = DesignSystem.Color.accent
        symbol.contentMode = .center
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        symbol.setContentHuggingPriority(.required, for: .horizontal)
        symbol.setContentCompressionResistancePriority(.required, for: .horizontal)
        symbol.widthAnchor.constraint(equalToConstant: 26).isActive = true
        symbol.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let title = UILabel()
        title.text = String(localized: "Ready to find these?")
        title.font = boldFont(.subheadline)
        title.numberOfLines = 0
        let body = UILabel()
        body.text = String(localized: "Open the Field and point your camera at something alive.")
        body.font = .preferredFont(forTextStyle: .caption1)
        body.adjustsFontForContentSizeCategory = true
        body.textColor = .secondaryLabel
        body.numberOfLines = 0
        let words = UIStackView(arrangedSubviews: [title, body])
        words.axis = .vertical
        words.spacing = 2
        let row = UIStackView(arrangedSubviews: [symbol, words])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = DesignSystem.Spacing.m
        row.isUserInteractionEnabled = false
        let card = UIControl()
        card.backgroundColor = DesignSystem.Color.accent.withAlphaComponent(0.10)
        card.layer.cornerRadius = DesignSystem.Radius.card
        card.layer.cornerCurve = .continuous
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: DesignSystem.Spacing.m),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: DesignSystem.Spacing.m),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -DesignSystem.Spacing.m),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -DesignSystem.Spacing.m),
        ])
        card.addAction(UIAction { [weak self] _ in self?.tabBarController?.selectedIndex = 0 }, for: .touchUpInside)
        card.isAccessibilityElement = true
        card.accessibilityLabel = String(localized: "Open the Field")
        card.accessibilityTraits = .button
        return card
    }

    private func scroll(to target: UIView) {
        view.layoutIfNeeded()
        let top = scrollView.convert(target.bounds, from: target).minY
        scrollView.setContentOffset(CGPoint(x: 0, y: max(0, top - DesignSystem.Spacing.s)), animated: true)
    }

    #if DEBUG
    /// DEBUG-only: scrolls to the realm cards so the demo can show how they flow into columns.
    func scrollToRealms() {
        view.layoutIfNeeded()
        guard let flow = realmFlow else { return }
        let top = scrollView.convert(flow.bounds, from: flow).minY
        scrollView.setContentOffset(CGPoint(x: 0, y: max(0, top - DesignSystem.Spacing.l)), animated: false)
    }
    #endif

    private func buildContent() {
        let hero = heroHeader()
        heroView = hero
        stack.addArrangedSubview(hero)

        let howItWorks = sectionHeader(String(localized: "How it works"))
        chapterTargets.append((String(localized: "How it works"), "sparkles", howItWorks))
        stack.addArrangedSubview(howItWorks)
        for (index, step) in FieldGuide.visibleSteps(modelsAvailable: ModelFeatureVisibility.current.modelsAvailable).enumerated() {
            stack.addArrangedSubview(stepRow(step, number: index + 1))
        }

        let realms = sectionHeader(String(localized: "The realms of life"))
        chapterTargets.append((String(localized: "The realms of life"), "globe.europe.africa.fill", realms))
        stack.addArrangedSubview(realms)
        stack.addArrangedSubview(captionLabel(String(localized: "Every living thing belongs to one of these great branches. Here's what makes each one what it is.")))
        let flow = ColumnFlow(
            items: FieldGuide.realms.map(realmCard),
            spacing: DesignSystem.Spacing.m, columnGap: AdaptiveLayout.foldGap)
        realmFlow = flow
        stack.addArrangedSubview(flow)

        let rarity = sectionHeader(String(localized: "Rarity"))
        chapterTargets.append((String(localized: "Rarity"), "star.circle.fill", rarity))
        stack.addArrangedSubview(rarity)
        stack.addArrangedSubview(bodyLabel(FieldGuide.rarityIntro))
        stack.addArrangedSubview(rarityCard())

        let goodToKnow = sectionHeader(String(localized: "Good to know"))
        chapterTargets.append((String(localized: "Good to know"), "lightbulb.fill", goodToKnow))
        stack.addArrangedSubview(goodToKnow)
        stack.addArrangedSubview(conceptsCard())

        stack.setCustomSpacing(DesignSystem.Spacing.l, after: hero)
    }

    // MARK: Hero

    private func heroHeader() -> UIView {
        let title = UILabel()
        title.text = FieldGuide.introTitle
        title.font = boldFont(.largeTitle)
        title.numberOfLines = 0

        let subtitle = UILabel()
        subtitle.text = FieldGuide.introSubtitle
        subtitle.font = .preferredFont(forTextStyle: .body)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0

        let column = UIStackView(arrangedSubviews: [title, subtitle])
        column.axis = .vertical
        column.spacing = DesignSystem.Spacing.s
        return column
    }

    // MARK: How it works

    private func stepRow(_ step: FieldGuide.Step, number: Int) -> UIView {
        let badge = UIImageView(image: UIImage(systemName: step.symbol))
        badge.contentMode = .center
        badge.tintColor = DesignSystem.Color.accent
        badge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        badge.backgroundColor = DesignSystem.Color.accent.withAlphaComponent(0.14)
        badge.layer.cornerRadius = 21
        badge.layer.cornerCurve = .continuous
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 42),
            badge.heightAnchor.constraint(equalToConstant: 42),
        ])

        let title = UILabel()
        title.text = String(localized: "\(number). \(step.title)")
        title.font = boldFont(.headline)
        title.numberOfLines = 0

        let body = UILabel()
        body.text = step.body
        body.font = .preferredFont(forTextStyle: .subheadline)
        body.adjustsFontForContentSizeCategory = true
        body.textColor = .secondaryLabel
        body.numberOfLines = 0

        let text = UIStackView(arrangedSubviews: [title, body])
        text.axis = .vertical
        text.spacing = 2

        let row = UIStackView(arrangedSubviews: [badge, text])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = DesignSystem.Spacing.m
        return card(row)
    }

    // MARK: Realm card

    private func realmCard(_ info: FieldGuide.RealmInfo) -> UIView {
        let container = UIView()
        container.backgroundColor = .secondarySystemGroupedBackground
        container.layer.cornerRadius = DesignSystem.Radius.card
        container.layer.cornerCurve = .continuous
        container.clipsToBounds = true

        let image = UIImageView(image: RealmArt.image(named: info.assetName))
        image.translatesAutoresizingMaskIntoConstraints = false
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        image.backgroundColor = UIColor(red: 0.05, green: 0.08, blue: 0.08, alpha: 1)

        let scrim = GradientView()
        scrim.translatesAutoresizingMaskIntoConstraints = false
        scrim.colors = [UIColor.clear, UIColor.black.withAlphaComponent(0.65)]
        scrim.locations = [0.4, 1.0]

        let name = UILabel()
        name.text = info.name
        name.font = boldFont(.title1)
        name.textColor = .white
        name.translatesAutoresizingMaskIntoConstraints = false

        let tagline = UILabel()
        tagline.text = info.tagline
        tagline.font = boldFont(.subheadline)
        tagline.textColor = UIColor(white: 1, alpha: 0.9)
        tagline.translatesAutoresizingMaskIntoConstraints = false

        let glyph = UIImageView(image: UIImage(systemName: DexTile.realmSymbol(info.realm)))
        glyph.tintColor = .white
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        glyph.translatesAutoresizingMaskIntoConstraints = false

        let whatIsIt = bodyLabel(info.whatIsIt)
        let examplesTitle = miniHeader(String(localized: "You might catch"))
        let examples = UIStackView(arrangedSubviews: info.examples.map(bulletRow))
        examples.axis = .vertical
        examples.spacing = 6

        let tip = tipRow(info.catchTip)

        let body = UIStackView(arrangedSubviews: [whatIsIt, examplesTitle, examples, tip])
        body.axis = .vertical
        body.spacing = DesignSystem.Spacing.m
        body.translatesAutoresizingMaskIntoConstraints = false
        body.isLayoutMarginsRelativeArrangement = true
        body.layoutMargins = UIEdgeInsets(
            top: DesignSystem.Spacing.m, left: DesignSystem.Spacing.m,
            bottom: DesignSystem.Spacing.m, right: DesignSystem.Spacing.m)

        container.addSubview(image)
        container.addSubview(scrim)
        container.addSubview(glyph)
        container.addSubview(name)
        container.addSubview(tagline)
        container.addSubview(body)
        container.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            image.topAnchor.constraint(equalTo: container.topAnchor),
            image.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            image.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            image.heightAnchor.constraint(equalTo: image.widthAnchor, multiplier: 0.62),

            scrim.leadingAnchor.constraint(equalTo: image.leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: image.trailingAnchor),
            scrim.bottomAnchor.constraint(equalTo: image.bottomAnchor),
            scrim.heightAnchor.constraint(equalTo: image.heightAnchor, multiplier: 0.6),

            glyph.topAnchor.constraint(equalTo: image.topAnchor, constant: DesignSystem.Spacing.m),
            glyph.trailingAnchor.constraint(equalTo: image.trailingAnchor, constant: -DesignSystem.Spacing.m),

            name.leadingAnchor.constraint(equalTo: image.leadingAnchor, constant: DesignSystem.Spacing.m),
            name.trailingAnchor.constraint(lessThanOrEqualTo: image.trailingAnchor, constant: -DesignSystem.Spacing.m),
            tagline.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            tagline.trailingAnchor.constraint(lessThanOrEqualTo: image.trailingAnchor, constant: -DesignSystem.Spacing.m),
            tagline.bottomAnchor.constraint(equalTo: image.bottomAnchor, constant: -DesignSystem.Spacing.m),
            name.bottomAnchor.constraint(equalTo: tagline.topAnchor, constant: -2),

            body.topAnchor.constraint(equalTo: image.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func tipRow(_ text: String) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: "lightbulb.fill"))
        icon.tintColor = DesignSystem.Color.accent
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: UIFont.preferredFont(forTextStyle: .subheadline),
                .foregroundColor: UIColor.label,
            ])
        label.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = DesignSystem.Spacing.s
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)

        let bg = UIView()
        bg.backgroundColor = DesignSystem.Color.accent.withAlphaComponent(0.10)
        bg.layer.cornerRadius = DesignSystem.Radius.control
        bg.layer.cornerCurve = .continuous
        row.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: bg.topAnchor),
            row.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            row.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            icon.topAnchor.constraint(equalTo: label.topAnchor, constant: 2),
        ])
        return bg
    }

    // MARK: Rarity

    private func rarityCard() -> UIView {
        let rows = FieldGuide.rarityTiers.map(rarityRow)
        let column = UIStackView(arrangedSubviews: rows)
        column.axis = .vertical
        column.spacing = DesignSystem.Spacing.m
        return card(column)
    }

    private func rarityRow(_ info: FieldGuide.RarityInfo) -> UIView {
        let badge = RarityBadge()
        badge.configure(info.rarity)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.translatesAutoresizingMaskIntoConstraints = false

        let meaning = UILabel()
        meaning.text = info.meaning
        meaning.font = .preferredFont(forTextStyle: .subheadline)
        meaning.adjustsFontForContentSizeCategory = true
        meaning.textColor = .secondaryLabel
        meaning.numberOfLines = 0

        let badgeHolder = UIView()
        badgeHolder.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: badgeHolder.topAnchor),
            badge.leadingAnchor.constraint(equalTo: badgeHolder.leadingAnchor),
            badge.trailingAnchor.constraint(lessThanOrEqualTo: badgeHolder.trailingAnchor),
            badge.bottomAnchor.constraint(lessThanOrEqualTo: badgeHolder.bottomAnchor),
            badgeHolder.widthAnchor.constraint(equalToConstant: 104),
        ])

        let row = UIStackView(arrangedSubviews: [badgeHolder, meaning])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = DesignSystem.Spacing.s
        return row
    }

    // MARK: Concepts

    private func conceptsCard() -> UIView {
        var blocks: [UIView] = []
        for (index, concept) in FieldGuide.visibleConcepts(modelsAvailable: ModelFeatureVisibility.current.modelsAvailable).enumerated() {
            if index > 0 { blocks.append(divider()) }
            let title = UILabel()
            title.text = concept.title
            title.font = boldFont(.headline)
            title.numberOfLines = 0
            let body = UILabel()
            body.text = concept.body
            body.font = .preferredFont(forTextStyle: .subheadline)
            body.adjustsFontForContentSizeCategory = true
            body.textColor = .secondaryLabel
            body.numberOfLines = 0
            let block = UIStackView(arrangedSubviews: [title, body])
            block.axis = .vertical
            block.spacing = 4
            blocks.append(block)
        }
        let column = UIStackView(arrangedSubviews: blocks)
        column.axis = .vertical
        column.spacing = DesignSystem.Spacing.m
        return card(column)
    }

    // MARK: Building blocks

    private func card(_ content: UIView) -> UIView {
        let bg = UIView()
        bg.backgroundColor = .secondarySystemGroupedBackground
        bg.layer.cornerRadius = DesignSystem.Radius.card
        bg.layer.cornerCurve = .continuous
        content.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(content)
        let p = DesignSystem.Spacing.m
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: bg.topAnchor, constant: p),
            content.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: p),
            content.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -p),
            content.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -p),
        ])
        return bg
    }

    private func sectionHeader(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text.uppercased()
        label.font = boldFont(.footnote)
        label.textColor = DesignSystem.Color.accent
        label.numberOfLines = 0
        let holder = UIStackView(arrangedSubviews: [label])
        holder.isLayoutMarginsRelativeArrangement = true
        holder.layoutMargins = UIEdgeInsets(top: DesignSystem.Spacing.m, left: 4, bottom: 0, right: 4)
        return holder
    }

    private func miniHeader(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text.uppercased()
        label.font = boldFont(.caption1)
        label.textColor = .tertiaryLabel
        label.numberOfLines = 0
        return label
    }

    private func captionLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        return label
    }

    private func bodyLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .callout)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.numberOfLines = 0
        return label
    }

    private func bulletRow(_ text: String) -> UIView {
        let dot = UILabel()
        dot.text = "•"
        dot.font = boldFont(.subheadline)
        dot.textColor = DesignSystem.Color.accent
        dot.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [dot, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = DesignSystem.Spacing.s
        return row
    }

    private func divider() -> UIView {
        HairlineView()
    }

    private func boldFont(_ style: UIFont.TextStyle) -> UIFont {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
            .withSymbolicTraits(.traitBold) ?? UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
        return UIFont(descriptor: descriptor, size: 0)
    }
}

/// A simple gradient-backed view for the realm-card scrim (a plain layer would
/// need manual frame syncing; this keeps it in Auto Layout).
final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }

    var colors: [UIColor] = [] { didSet { gradient.colors = colors.map(\.cgColor) } }
    var locations: [NSNumber] = [] { didSet { gradient.locations = locations } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
