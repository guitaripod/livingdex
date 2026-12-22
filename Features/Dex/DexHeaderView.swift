import LivingDexCore
import UIKit

/// The Dex header: a big count, a caption, and a slim completion bar. Reads as
/// "progress you're making", which is the retention hook of a collection game.
/// Hosted as a boundary supplementary item so the grid scrolls under the nav
/// bar's Liquid Glass and the count/progress scroll away with the content.
final class DexHeaderView: UICollectionReusableView {
    static let elementKind = "DexHeaderView"

    private let modeHolder = UIView()
    private let countLabel = UILabel()
    private let captionLabel = UILabel()
    private let track = UIView()
    private let fill = UIView()
    let realmStrip = RealmStripView()
    private var stripTop: NSLayoutConstraint!
    private var stripHeight: NSLayoutConstraint!
    private var fillWidth: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)

        countLabel.font = .systemFont(ofSize: 30, weight: .heavy)
        countLabel.textColor = .label
        countLabel.adjustsFontSizeToFitWidth = true
        countLabel.minimumScaleFactor = 0.7

        captionLabel.font = .preferredFont(forTextStyle: .subheadline)
        captionLabel.adjustsFontForContentSizeCategory = true
        captionLabel.numberOfLines = 0
        captionLabel.textColor = .secondaryLabel

        track.backgroundColor = .tertiarySystemFill
        track.layer.cornerRadius = 4
        track.clipsToBounds = true
        fill.backgroundColor = DesignSystem.Color.accent
        fill.layer.cornerRadius = 4

        for v in [modeHolder, countLabel, captionLabel, track, realmStrip] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)

        fillWidth = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: 0)
        stripTop = realmStrip.topAnchor.constraint(equalTo: track.bottomAnchor, constant: 16)
        stripHeight = realmStrip.heightAnchor.constraint(equalToConstant: RealmStripView.preferredHeight)
        NSLayoutConstraint.activate([
            modeHolder.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            modeHolder.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            modeHolder.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            modeHolder.heightAnchor.constraint(equalToConstant: 32),

            countLabel.topAnchor.constraint(equalTo: modeHolder.bottomAnchor, constant: 10),
            countLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            countLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),

            captionLabel.topAnchor.constraint(equalTo: countLabel.bottomAnchor, constant: 1),
            captionLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            captionLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),

            track.topAnchor.constraint(equalTo: captionLabel.bottomAnchor, constant: 12),
            track.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            track.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            track.heightAnchor.constraint(equalToConstant: 8),

            stripTop,
            realmStrip.leadingAnchor.constraint(equalTo: leadingAnchor),
            realmStrip.trailingAnchor.constraint(equalTo: trailingAnchor),
            stripHeight,
            realmStrip.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fillWidth,
        ])

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (header: Self, _) in
            guard !header.realmStrip.isHidden else { return }
            header.stripHeight.constant = RealmStripView.preferredHeight
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Puts the Nearby/Caught switch in the header, where the fold of a book pose falls between
    /// columns instead of through the middle of a navigation-bar control.
    func embedModeControl(_ control: UISegmentedControl) {
        guard control.superview !== modeHolder else { return }
        control.translatesAutoresizingMaskIntoConstraints = false
        modeHolder.addSubview(control)
        NSLayoutConstraint.activate([
            control.topAnchor.constraint(equalTo: modeHolder.topAnchor),
            control.leadingAnchor.constraint(equalTo: modeHolder.leadingAnchor),
            control.trailingAnchor.constraint(lessThanOrEqualTo: modeHolder.trailingAnchor),
            control.bottomAnchor.constraint(equalTo: modeHolder.bottomAnchor),
        ])
    }

    func showCompletion(caught: Int, total: Int) {
        let pct = total > 0 ? Int((Double(caught) / Double(total) * 100).rounded()) : 0
        let fraction = "\(caught) / \(total)"
        countLabel.text = fraction
        captionLabel.text = total > 0
            ? String(localized: "Nearby species · \(pct)% complete")
            : String(localized: "Nearby species")
        track.isHidden = false
        setFill(total > 0 ? CGFloat(caught) / CGFloat(total) : 0)
    }

    func showSummary(species: Int, detail: String) {
        let count = "\(species)"
        countLabel.text = count
        captionLabel.text = species == 1
            ? String(localized: "caption.oneSpecies", defaultValue: "species · \(detail)", comment: "Caption under the number 1, so the noun is singular.")
            : String(localized: "species · \(detail)", comment: "Caption under a number other than 1, so the noun is plural.")
        track.isHidden = true
        setFill(0)
    }

    /// The realm medallions, with the active filter highlighted.
    func showRealms(_ entries: [RealmStripView.Entry], selected: Realm?) {
        realmStrip.isHidden = entries.isEmpty
        stripTop.constant = entries.isEmpty ? 0 : 16
        stripHeight.constant = entries.isEmpty ? 0 : RealmStripView.preferredHeight
        realmStrip.configure(entries, selected: selected)
    }

    private func setFill(_ ratio: CGFloat) {
        let clamped = max(0, min(1, ratio))
        fillWidth.isActive = false
        fillWidth = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: max(0.0001, clamped))
        fillWidth.isActive = true
        UIView.animate(withDuration: 0.4, delay: 0, options: .curveEaseOut) { self.layoutIfNeeded() }
    }
}
