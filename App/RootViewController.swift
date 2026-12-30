import UIKit

/// The app's tab shell. The Field (camera-first capture) tab is the default —
/// the app opens ready to catch. Bar backgrounds are left default so iOS 26
/// keeps its Liquid Glass.
final class RootViewController: UITabBarController, UITabBarControllerDelegate {
    /// Game Center authentication briefly steals foreground (it can present a
    /// sign-in sheet), which the running capture session reports as
    /// `videoDeviceNotAvailableInBackground` — a multi-second freeze right on the
    /// camera-first launch. So it is deferred until the user first leaves Field,
    /// where no live preview is on screen to interrupt.
    private var didAuthenticateGameCenter = false

    init() {
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self

        let field = FieldViewController()
        field.tabBarItem = UITabBarItem(
            title: String(localized: "Field"), image: UIImage(systemName: "camera.viewfinder"), selectedImage: nil)
        let fieldNav = ChromeNavigationController(rootViewController: field)
        fieldNav.keepsNavigationBarHidden = true
        fieldNav.setNavigationBarHidden(true, animated: false)
        fieldNav.tabBarItem = field.tabBarItem

        viewControllers = [
            fieldNav,
            wrap(DexViewController(), title: String(localized: "Dex"), symbol: "square.grid.2x2.fill"),
            wrap(ProfileViewController(), title: String(localized: "Profile"), symbol: "person.crop.circle.fill"),
        ]
    }

    private var didPresentDatabaseNotice = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        presentDatabaseNoticeIfNeeded()
        #if DEBUG
        guard DemoSeeder.isEnabled, !didOpenDemoRoute else { return }
        didOpenDemoRoute = true
        DemoSeeder.openRoute(on: self)
        #endif
    }

    /// Says once, over whatever screen is up, that this session runs on a replacement store: an
    /// empty-looking Dex with no word would read as lost data.
    private func presentDatabaseNoticeIfNeeded() {
        guard !didPresentDatabaseNotice, DatabaseManager.shared.replacedStore else { return }
        didPresentDatabaseNotice = true
        let alert = UIAlertController(
            title: String(localized: "Couldn't open your Dex"),
            message: String(localized: "A fresh Dex was started. Your previous collection was kept in a backup on this device — contact support to get it back."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    #if DEBUG
    private var didOpenDemoRoute = false
    #endif

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        guard !didAuthenticateGameCenter, selectedIndex != 0 else { return }
        didAuthenticateGameCenter = true
        GameCenterService.shared.authenticate()
    }

    private func wrap(_ vc: UIViewController, title: String, symbol: String) -> UINavigationController {
        vc.title = title
        vc.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), selectedImage: nil)
        let nav = ChromeNavigationController(rootViewController: vc)
        nav.navigationBar.prefersLargeTitles = true
        return nav
    }
}
