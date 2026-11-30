import LivingDexCore
import UIKit

/// The newest catches, under the profile hero on a wide canvas: what the person did last, one
/// press from its card, and the thing that fills the half of the screen the hero alone leaves empty.
final class RecentCatchesView: UIView {
    private let titleLabel = UILabel()
    private let stack = UIStackView()
    private static let visibleCount = 4

    var onSelect: ((DexEntry) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        titleLabel.text = String(localized: "Recent catches")
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .secondaryLabel
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(stack)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),

            stack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Rebuilds the shelf for the collection's newest entries, keeping the space rather than
    /// growing into the screen when the player has caught a lot.
    func show(_ entries: [DexEntry]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        isHidden = entries.isEmpty
        for entry in entries.prefix(Self.visibleCount) {
            stack.addArrangedSubview(row(for: entry))
        }
    }

    private func row(for entry: DexEntry) -> UIControl {
        let row = CatchesRow()
        row.configure(entry)
        row.addAction(UIAction { [weak self] _ in self?.onSelect?(entry) }, for: .touchUpInside)
        return row
    }
}

/// One catch: its photograph, name, rarity and when it was caught, on a filled card that reads
/// as a button.
private final class CatchesRow: UIControl {
    private let photo = UIImageView()
    private let name = UILabel()
    private let detail = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let card = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)

        card.isUserInteractionEnabled = false
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)

        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.layer.cornerRadius = 10
        photo.layer.cornerCurve = .continuous
        photo.translatesAutoresizingMaskIntoConstraints = false
        addSubview(photo)

        name.font = .preferredFont(forTextStyle: .subheadline)
        name.adjustsFontForContentSizeCategory = true
        name.textColor = .label
        name.numberOfLines = 2
        name.translatesAutoresizingMaskIntoConstraints = false
        addSubview(name)

        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 1
        detail.translatesAutoresizingMaskIntoConstraints = false
        addSubview(detail)

        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        addSubview(chevron)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),

            photo.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            photo.centerYAnchor.constraint(equalTo: centerYAnchor),
            photo.widthAnchor.constraint(equalToConstant: 40),
            photo.heightAnchor.constraint(equalToConstant: 40),

            name.leadingAnchor.constraint(equalTo: photo.trailingAnchor, constant: 12),
            name.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            name.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -8),

            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1),
            detail.trailingAnchor.constraint(equalTo: name.trailingAnchor),
            detail.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),

            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),

            heightAnchor.constraint(equalToConstant: 72),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.12) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            }
        }
    }

    func configure(_ entry: DexEntry) {
        name.text = entry.commonName
        if let image = ImageStore.load(entry.bestImagePath) {
            photo.image = image
            photo.backgroundColor = .tertiarySystemFill
        } else {
            photo.image = nil
            photo.backgroundColor = entry.rarity.color.withAlphaComponent(0.25)
        }
        detail.text = String(
            localized: "\(entry.rarity.title) · \(caughtText(for: entry.lastCaughtAt))")
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "\(entry.commonName), \(entry.rarity.title)")
        accessibilityTraits = .button
    }

    /// How long ago the catch happened, in the player's own language and units.
    private func caughtText(for date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
