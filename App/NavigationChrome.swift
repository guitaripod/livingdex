import UIKit

/// Whether the system draws a window's bars down one side edge rather than across its top and
/// bottom, which an iPhone Duo does on its outer display and on its inner display held sideways.
///
/// Read from the traits every time, never from the device, because one window gains and loses the
/// bar by folding, turning or sharing the screen.
enum VerticalBar {
    static func isPresent(in traits: UITraitCollection?) -> Bool {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *), let traits else { return false }
        return traits.verticalBarEdge == .leading || traits.verticalBarEdge == .trailing
        #else
        return false
        #endif
    }
}

/// A tab's navigation stack that keeps the top screen's own one-press actions at the foot of a
/// vertical bar and keeps the toolbar out of an ordinary iPhone's layout, where it would cost a
/// row of the screen for actions the bar already holds.
final class ChromeNavigationController: UINavigationController {
    /// A camera-first screen draws to the edges and wants no navigation bar of its own; while a
    /// vertical bar exists the (empty) navigation bar still has to be present, because UIKit places
    /// the screen's toolbar at the foot of the bar only when the bar's top group exists.
    var keepsNavigationBarHidden = false

    private var isToolbarShown: Bool?

    override func viewDidLoad() {
        super.viewDidLoad()
        #if canImport(UIKit, _version: 9127.0.85)
        if #available(iOS 27.1, *) {
            registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
                (controller: ChromeNavigationController, _: UITraitCollection) in
                MainActor.assumeIsolated { controller.applyChrome() }
            }
        }
        #endif
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyChrome()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyChrome()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        applyChrome()
    }

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        super.pushViewController(viewController, animated: animated)
        applyChrome()
    }

    @discardableResult
    override func popViewController(animated: Bool) -> UIViewController? {
        let popped = super.popViewController(animated: animated)
        applyChrome()
        return popped
    }

    override func popToRootViewController(animated: Bool) -> [UIViewController]? {
        let popped = super.popToRootViewController(animated: animated)
        applyChrome()
        return popped
    }

    /// Shows the toolbar only while the window has a vertical bar and the top screen put a one-press
    /// action in it; a horizontal toolbar would push the content up for actions the tab bar repeats.
    private func applyChrome() {
        let vertical = VerticalBar.isPresent(in: traitCollection)
        if keepsNavigationBarHidden {
            setNavigationBarHidden(!vertical, animated: false)
        }
        let wantsToolbar = vertical && !(topViewController?.toolbarItems ?? []).isEmpty
        guard wantsToolbar != isToolbarShown else { return }
        isToolbarShown = wantsToolbar
        setToolbarHidden(!wantsToolbar, animated: false)
    }
}

