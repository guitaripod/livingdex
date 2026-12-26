import MidgarBoardUI
import MidgarPortal
import MidgarUI
import UIKit
import MidgarCore

/// Settings: the Midgar portal card on top of MidgarUI's settings list with Living Dex's sections, hosted as a child
/// so the screen keeps pushing onto the Profile tab's navigation stack. Opened from the Profile tab. Deliberately
/// small, because the game lives in the other tabs: appearance, privacy, purchases, diagnostics, legal and account
/// deletion.
///
/// Rows read their values when built, so a change is shown by building them again with ``refreshList()``.
final class SettingsViewController: UIViewController {
    private lazy var list = MidgarSettingsViewController(
        title: String(localized: "Settings"),
        sections: makeSections(),
        portalCards: [MidgarEntryView(config: LivingDexMidgar.shared.portalConfig), MidgarFeedbackView(appStoreID: LegalLinks.appStoreID)],
        theme: .livingDex
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Settings")
        view.backgroundColor = .systemGroupedBackground
        configureSideBar()
        embedList()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("settings")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshList()
    }

    /// The foot of a vertical bar: the two things people open Settings for, each one press.
    private func configureSideBar() {
        let creditsItem = UIBarButtonItem(
            title: String(localized: "Credits"), image: UIImage(systemName: "heart.text.square"),
            primaryAction: UIAction { [weak self] _ in
                self?.navigationController?.pushViewController(CreditsViewController(), animated: true)
            })
        let logsItem = UIBarButtonItem(
            title: String(localized: "Logs"), image: UIImage(systemName: "square.and.arrow.up"),
            primaryAction: UIAction { [weak self] _ in self?.exportLogs() })
        logsItem.accessibilityLabel = String(localized: "Export logs")
        toolbarItems = [creditsItem, logsItem]
    }

    /// Builds every row again from the current state.
    func refreshList() {
        list.sections = makeSections()
    }

    private func embedList() {
        addChild(list)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(list.view)
        NSLayoutConstraint.activate([
            list.view.topAnchor.constraint(equalTo: view.topAnchor),
            list.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            list.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        list.didMove(toParent: self)
    }
}
