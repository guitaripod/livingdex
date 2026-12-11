import AVFoundation
import Combine
import LivingDexCore
import MidgarCore
import UIKit

/// The camera-first "Field" — the app's home. Live preview fills the screen; a
/// Liquid Glass HUD floats the capture control, status, torch, and zoom. One tap
/// runs the spot → identify → collect loop (delegated to `CaptureFlow`) and
/// reveals a minted card; pinch zooms, tap focuses.
final class FieldViewController: UIViewController {
    private let camera = CameraController()
    private let store = CollectionStore.shared
    private let narrator = NarratorService.shared
    private let captureFlow = CaptureFlow.live()

    private let statusChip = GlassChipView()
    private let captureButton = CaptureButton()
    private let permissionView = CameraPermissionView()
    private let torchButton = GlassIconButton()
    private let photosButton = GlassIconButton()
    private let creditsButton = GlassCreditsButton()
    private let zoomChip = GlassChipView()
    private let loadingView = CameraLoadingView()
    private var cancellables = Set<AnyCancellable>()
    private var creditsKnown = false
    private var photoHint: FieldHintView?
    private lazy var photoImporter = PhotoImporter(
        onImage: { [weak self] image in self?.identifyImported(image) },
        onBegin: { [weak self] in self?.statusChip.setText(String(localized: "Opening photo…")) },
        onFailure: { [weak self] in self?.report(String(localized: "Couldn't open that photo — try another")) })

    private var directionMonitor: AnyObject?
    private var tallHUDConstraints: [NSLayoutConstraint] = []
    private var wideHUDConstraints: [NSLayoutConstraint] = []
    private var isWideHUD = false
    private var isBarPresent = false
    private var captureBottom: NSLayoutConstraint!
    private var creditsItem: UIBarButtonItem!

    private var pinchGesture: UIPinchGestureRecognizer!
    private var focusTapGesture: UITapGestureRecognizer!

    private var isBusy = false
    private var didRequestPermission = false
    private var cameraStarted = false
    private var cameraReady = false
    private var isPreviewRevealed = false
    private var isSessionStopped = false

    /// Backstop reveal if no frame arrives within the window (interruption, device
    /// contention) — better to drop the cover than strand the user on it.
    private var revealTimeout: DispatchWorkItem?
    /// Debounced teardown so a quick tab-away/return doesn't cold-start (and
    /// re-cover) the camera on every switch.
    private var pendingStop: DispatchWorkItem?
    private static let stopDebounce: TimeInterval = 0.75
    private static let revealTimeoutSeconds: TimeInterval = 2.0

    private var currentUserZoom: CGFloat = 1
    private var pinchStartZoom: CGFloat = 1
    private var torchOn = false
    private var zoomChipHide: DispatchWorkItem?

    override func viewDidLoad() {
        super.viewDidLoad()
        MidgarLog.info("field view loaded", category: .capture)
        view.backgroundColor = .black
        camera.previewLayer.opacity = 0
        view.layer.addSublayer(camera.previewLayer)
        registerForBarPresence()

        loadingView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(loadingView)

        setupHUD()
        setupGestures()
        configureSideBar()
        observeCredits()
        observeModelRegion()

        camera.onFirstFrame = { [weak self] in self?.revealPreview() }
        camera.onInterrupted = { [weak self] in self?.handleInterruption() }
        observeCameraDirection()

        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification, object: nil)

        NSLayoutConstraint.activate([
            loadingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            loadingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            loadingView.topAnchor.constraint(equalTo: view.topAnchor),
            loadingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyBarPresence()
        applyTabBarInset()
        camera.previewLayer.frame = view.bounds
        let wide = view.bounds.width > view.bounds.height
        if wide != isWideHUD { applyHUDLayout(wide: wide) }
    }

    /// Lifts the tall HUD's shutter above a tab bar that floats along the bottom, so the app's
    /// primary control is never half-hidden behind the glass.
    private func applyTabBarInset() {
        guard !isBarPresent, let tabBar = tabBarController?.tabBar, !tabBar.isHidden else {
            captureBottom?.constant = -DesignSystem.Spacing.l
            return
        }
        let frame = tabBar.convert(tabBar.bounds, to: view)
        let obstruction = max(0, view.bounds.maxY - frame.minY)
        let extra = max(0, obstruction - view.safeAreaInsets.bottom)
        captureBottom?.constant = -(DesignSystem.Spacing.l + extra)
    }

    /// Follows the bar moving between a side edge and a horizontal bar while the camera runs.
    private func registerForBarPresence() {
        #if canImport(UIKit, _version: 9127.0.85)
        if #available(iOS 27.1, *) {
            registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
                (controller: FieldViewController, _: UITraitCollection) in
                MainActor.assumeIsolated { controller.applyBarPresence() }
            }
        }
        #endif
    }

    /// In a landscape window the capture control docks to the trailing edge, centred
    /// vertically, with the photo picker under it and the zoom readout beside it, and the
    /// status chip leads from the credits chip. Nothing sits on the vertical centre line, so
    /// no control lands on a fold, and every control stays reachable in both layouts.
    private func applyHUDLayout(wide: Bool) {
        isWideHUD = wide
        NSLayoutConstraint.deactivate(wide ? tallHUDConstraints : wideHUDConstraints)
        NSLayoutConstraint.activate(wide ? wideHUDConstraints : tallHUDConstraints)
    }

    /// Shows the loading cover as the Field appears, then starts the camera only
    /// when the app is already `.active`. Starting while the scene is still
    /// `foregroundInactive` (the case during launch) makes AVFoundation interrupt
    /// the session with `videoDeviceNotAvailableInBackground` — frames flow for a
    /// beat, then freeze for seconds until the app finally activates. So on a cold
    /// launch we wait for `didBecomeActive`; a warm tab-return (already active)
    /// starts immediately. A pending debounced stop is cancelled so a quick
    /// tab-away/return keeps the live preview.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        #if DEBUG
        if DemoSeeder.showsFieldBackdrop {
            presentDemoField()
            return
        }
        #endif
        Haptics.prepare()
        pendingStop?.cancel()
        pendingStop = nil
        guard CameraController.authorizationStatus() == .authorized else { return }
        LocationProvider.shared.requestAuthorization()
        if UIApplication.shared.applicationState == .active {
            resumeCameraIfNeeded()
        } else if !isPreviewRevealed {
            beginPreviewCover()
        }
    }

    /// The permission prompt (and its denied/gate handling) waits for the view to
    /// fully settle so the system alert never fires mid-transition, and so a
    /// first-run user isn't prompted behind onboarding.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("field", feature: true)
        #if DEBUG
        if DemoSeeder.showsFieldBackdrop { return }
        if DemoSeeder.route == "sample" { runDemoSample() }
        #endif
        guard !didRequestPermission else { return }
        didRequestPermission = true
        WelcomeOffer.afterOffer { [weak self] in
            switch CameraController.authorizationStatus() {
            case .authorized:
                LocationProvider.shared.requestAuthorization()
            case .notDetermined:
                self?.requestCameraAccess()
            default:
                self?.showPermissionGate()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if torchOn { toggleTorch() }
        cancelRevealTimeout()
        scheduleDebouncedStop()
    }

    /// The camera can only run when the app is `.active`, so this is the correct
    /// moment to (re)start on a cold launch and to recover after the app returns
    /// from the background — but only while the Field is actually on screen.
    @objc private func appDidBecomeActive() {
        #if DEBUG
        if DemoSeeder.showsFieldBackdrop { return }
        #endif
        guard isViewLoaded, view.window != nil,
              CameraController.authorizationStatus() == .authorized else { return }
        pendingStop?.cancel()
        pendingStop = nil
        resumeCameraIfNeeded()
    }

    /// The system reclaims the camera when the app leaves the active state; tear
    /// down immediately (no debounce) and re-cover so the next activation reveals
    /// cleanly rather than flashing a stale frame.
    @objc private func appWillResignActive() {
        cancelRevealTimeout()
        if isPreviewRevealed { beginPreviewCover() }
        camera.stop()
        isSessionStopped = true
    }

    /// A live-session interruption (phone call, Control Center camera, or a
    /// launch-time background window) froze the feed — hold the loading cover and
    /// stop the reveal timeout so we never cross-fade to a frozen frame.
    /// `CameraController` re-arms `onFirstFrame`, so the reveal fires when frames
    /// actually resume.
    private func handleInterruption() {
        cancelRevealTimeout()
        beginPreviewCover()
    }

    /// On the Duo the display showing the preview can face the opposite way to the camera in
    /// use, so a monitor follows which cameras look away from it and the camera moves with the
    /// person between displays. Earlier systems have one display and keep the single camera.
    private func observeCameraDirection() {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *) else { return }
        let camera = camera
        camera.onDeviceChanged = { [weak self] in
            Task { @MainActor in self?.cameraDidSwitch() }
        }
        directionMonitor = CameraDirectionMonitor(
            view: view,
            activeDeviceID: { camera.activeDeviceID },
            onReplacement: { camera.switchDevice(toDeviceWithID: $0) })
        #endif
    }

    private func reevaluateCameraDirection() {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *), let monitor = directionMonitor as? CameraDirectionMonitor else { return }
        monitor.reevaluate()
        #endif
    }

    /// Resets the controls that belong to the camera that was just replaced.
    private func cameraDidSwitch() {
        guard isPreviewRevealed else { return }
        configureCameraControls()
    }

    // MARK: Setup

    /// Hidden until a live session reveals the preview: on a cold, not-yet-authorized launch these must
    /// not sit tappable above the loading cover or permission dialog (a tap would run capture against a dead camera).
    private func setupHUD() {
        statusChip.translatesAutoresizingMaskIntoConstraints = false
        statusChip.setText(String(localized: "Point at anything alive"))
        statusChip.isHidden = true
        view.addSubview(statusChip)

        captureButton.translatesAutoresizingMaskIntoConstraints = false
        captureButton.isHidden = true
        captureButton.addTarget(self, action: #selector(didTapCapture), for: .touchUpInside)
        view.addSubview(captureButton)

        torchButton.translatesAutoresizingMaskIntoConstraints = false
        torchButton.isHidden = true
        torchButton.setSymbol("flashlight.off.fill")
        torchButton.accessibilityLabel = String(localized: "Torch off")
        torchButton.addTarget(self, action: #selector(didTapTorch), for: .touchUpInside)
        view.addSubview(torchButton)

        photosButton.translatesAutoresizingMaskIntoConstraints = false
        photosButton.isHidden = true
        photosButton.setSymbol("photo.on.rectangle")
        photosButton.accessibilityLabel = String(localized: "Identify a photo")
        view.addSubview(photosButton)

        creditsButton.translatesAutoresizingMaskIntoConstraints = false
        creditsButton.isHidden = true
        creditsButton.addTarget(self, action: #selector(didTapCredits), for: .touchUpInside)
        view.addSubview(creditsButton)

        zoomChip.translatesAutoresizingMaskIntoConstraints = false
        zoomChip.isHidden = true
        view.addSubview(zoomChip)

        permissionView.translatesAutoresizingMaskIntoConstraints = false
        permissionView.isHidden = true
        permissionView.onAction = {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
        view.addSubview(permissionView)

        let statusCentering = statusChip.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        statusCentering.priority = .defaultHigh
        captureBottom = captureButton.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -DesignSystem.Spacing.l)
        tallHUDConstraints = [
            statusCentering,
            photosButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: DesignSystem.Spacing.l),
            photosButton.centerYAnchor.constraint(equalTo: captureButton.centerYAnchor),
            captureButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            captureBottom,
            zoomChip.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            zoomChip.bottomAnchor.constraint(equalTo: captureButton.topAnchor, constant: -DesignSystem.Spacing.m),
        ]
        let statusLeading = statusChip.leadingAnchor.constraint(equalTo: creditsButton.trailingAnchor, constant: DesignSystem.Spacing.s)
        statusLeading.priority = .defaultHigh
        wideHUDConstraints = [
            statusLeading,
            captureButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -DesignSystem.Spacing.l),
            captureButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            photosButton.centerXAnchor.constraint(equalTo: captureButton.centerXAnchor),
            photosButton.topAnchor.constraint(equalTo: captureButton.bottomAnchor, constant: DesignSystem.Spacing.l),
            zoomChip.trailingAnchor.constraint(equalTo: captureButton.leadingAnchor, constant: -DesignSystem.Spacing.m),
            zoomChip.centerYAnchor.constraint(equalTo: captureButton.centerYAnchor),
        ]
        NSLayoutConstraint.activate(tallHUDConstraints)
        NSLayoutConstraint.activate([
            statusChip.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: DesignSystem.Spacing.m),
            statusChip.leadingAnchor.constraint(greaterThanOrEqualTo: creditsButton.trailingAnchor, constant: DesignSystem.Spacing.s),
            statusChip.trailingAnchor.constraint(lessThanOrEqualTo: torchButton.leadingAnchor, constant: -DesignSystem.Spacing.s),

            creditsButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: DesignSystem.Spacing.m),
            creditsButton.centerYAnchor.constraint(equalTo: statusChip.centerYAnchor),

            photosButton.widthAnchor.constraint(equalToConstant: 52),
            photosButton.heightAnchor.constraint(equalToConstant: 52),

            torchButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -DesignSystem.Spacing.m),
            torchButton.centerYAnchor.constraint(equalTo: statusChip.centerYAnchor),
            torchButton.widthAnchor.constraint(equalToConstant: 44),
            torchButton.heightAnchor.constraint(equalToConstant: 44),

            captureButton.widthAnchor.constraint(equalToConstant: 76),
            captureButton.heightAnchor.constraint(equalToConstant: 76),

            permissionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            permissionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            permissionView.topAnchor.constraint(equalTo: view.topAnchor),
            permissionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// With a vertical bar the camera's controls live in it: the wallet at the top, and the two
    /// ways to catch something without aiming at the foot beside the shutter, which stays a ring on
    /// the canvas for the thumb. A horizontal bar keeps the whole HUD on the photo instead.
    private func configureSideBar() {
        let photoItem = UIBarButtonItem(
            title: String(localized: "Photo"), image: UIImage(systemName: "photo.on.rectangle"),
            primaryAction: UIAction { [weak self] _ in self?.chooseFromLibrary() })
        let sampleItem = UIBarButtonItem(
            title: String(localized: "Sample"), image: UIImage(systemName: "sparkles"),
            primaryAction: UIAction { [weak self] _ in self?.trySample() })
        toolbarItems = [photoItem, sampleItem]
        creditsItem = UIBarButtonItem(
            title: String(localized: "Credits"), image: UIImage(systemName: "sparkles.rectangle.stack"),
            primaryAction: UIAction { [weak self] _ in self?.didTapCredits() })
        creditsItem.accessibilityLabel = String(localized: "Identifications")
        navigationItem.rightBarButtonItem = creditsItem
    }

    /// Moves the wallet and the photo button into the bar when the window has one, and back onto the
    /// canvas when it does not, so neither control is ever drawn twice.
    private func applyBarPresence() {
        let vertical = VerticalBar.isPresent(in: traitCollection)
        guard vertical != isBarPresent else { return }
        isBarPresent = vertical
        if isPreviewRevealed {
            dismissGates()
        } else {
            photosButton.isHidden = true
            creditsButton.isHidden = true
        }
    }

    private func setupGestures() {
        pinchGesture = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch))
        pinchGesture.delegate = self
        pinchGesture.isEnabled = false
        view.addGestureRecognizer(pinchGesture)

        focusTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleFocusTap))
        focusTapGesture.delegate = self
        focusTapGesture.isEnabled = false
        view.addGestureRecognizer(focusTapGesture)
    }

    // MARK: Camera lifecycle

    private func requestCameraAccess() {
        Task { @MainActor in
            let granted = await CameraController.requestAccess()
            if granted {
                permissionView.isHidden = true
                startCamera()
            } else {
                showPermissionGate()
            }
        }
    }

    /// Recovers when returning to the tab: a still-running session (quick switch,
    /// debounced stop cancelled) is already live and needs nothing; a stopped one
    /// re-covers and restarts, revealing on its next first frame; an unattached one
    /// re-configures so the "unavailable" gate is never permanent.
    private func resumeCameraIfNeeded() {
        if !cameraStarted || !cameraReady {
            startCamera()
        } else if isSessionStopped {
            beginPreviewCover()
            camera.start()
            armRevealTimeout()
        }
    }

    /// Configures + starts the session, then waits for the first real frame (or the
    /// timeout) to reveal — the preview is never shown while it is still black.
    private func startCamera() {
        cameraStarted = true
        isSessionStopped = false
        beginPreviewCover()
        Task { @MainActor in
            let ready = await camera.configureAndStart()
            cameraReady = ready
            if ready {
                reevaluateCameraDirection()
                armRevealTimeout()
            } else {
                showCameraUnavailable()
            }
        }
    }

    /// Restores the opaque loading cover and hides the HUD ahead of a (re)start, so
    /// the reveal cross-fade always animates from a clean loading state.
    private func beginPreviewCover() {
        isPreviewRevealed = false
        loadingView.isHidden = false
        loadingView.alpha = 1
        loadingView.startBreathing()
        camera.previewLayer.opacity = 0
        captureButton.isHidden = true
        statusChip.isHidden = true
        torchButton.isHidden = true
        photosButton.isHidden = true
        creditsButton.isHidden = true
        zoomChip.isHidden = true
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Camera loading"))
    }

    /// Cross-fades the live preview in and dismisses the loading cover the instant
    /// real pixels land (driven by `CameraController.onFirstFrame`), or on the
    /// backstop timeout. Idempotent per presentation.
    private func revealPreview() {
        guard !isPreviewRevealed else { return }
        isPreviewRevealed = true
        cancelRevealTimeout()
        dismissGates()
        configureCameraControls()

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.3
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        camera.previewLayer.opacity = 1
        camera.previewLayer.add(fade, forKey: "reveal")

        UIView.animate(withDuration: 0.3) {
            self.loadingView.alpha = 0
        } completion: { _ in
            self.loadingView.isHidden = true
            self.loadingView.stopBreathing()
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Camera ready"))
        }
        Haptics.tap()
        scheduleFirstRunHint()
    }

    /// The first time the HUD appears after onboarding, points out the photo button — for the player
    /// with nothing in reach — once, a moment after the camera settles.
    private func scheduleFirstRunHint() {
        guard AppSettings.hasOnboarded, !AppSettings.hasSeenFieldHint, photoHint == nil,
              ModelFeatureVisibility.current.showsLibraryIdentification else { return }
        AppSettings.hasSeenFieldHint = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self, !self.photosButton.isHidden, self.presentedViewController == nil else { return }
            let hint = FieldHintView(text: String(localized: "Nothing to point at? Pick a photo or try a sample.")) { [weak self] in
                self?.photoHint = nil
            }
            hint.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(hint)
            NSLayoutConstraint.activate([
                hint.leadingAnchor.constraint(equalTo: self.photosButton.leadingAnchor, constant: -4),
                hint.bottomAnchor.constraint(equalTo: self.photosButton.topAnchor, constant: -4),
                hint.widthAnchor.constraint(lessThanOrEqualToConstant: 270),
                hint.trailingAnchor.constraint(lessThanOrEqualTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -DesignSystem.Spacing.m),
            ])
            self.photoHint = hint
            hint.show()
        }
    }

    private func armRevealTimeout() {
        cancelRevealTimeout()
        let work = DispatchWorkItem { [weak self] in
            MidgarLog.notice("preview reveal timed out — no first frame", category: .capture)
            self?.revealPreview()
        }
        revealTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealTimeoutSeconds, execute: work)
    }

    private func cancelRevealTimeout() {
        revealTimeout?.cancel()
        revealTimeout = nil
    }

    private func scheduleDebouncedStop() {
        pendingStop?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.isSessionStopped = true
            self.camera.stop()
        }
        pendingStop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.stopDebounce, execute: work)
    }

    private func dismissGates() {
        let visibility = ModelFeatureVisibility.current
        permissionView.isHidden = true
        captureButton.isHidden = !visibility.showsCloudIdentification
        statusChip.isHidden = false
        photosButton.isHidden = isBarPresent
        creditsButton.isHidden = isBarPresent || !creditsKnown || !visibility.showsCredits
    }

    /// Enables the live controls once a device is confirmed attached — driven by
    /// the real configuration result, never a timer.
    private func configureCameraControls() {
        currentUserZoom = 1
        torchOn = false
        torchButton.setActive(false)
        torchButton.setSymbol("flashlight.off.fill")
        torchButton.accessibilityLabel = String(localized: "Torch off")
        torchButton.isHidden = !camera.hasTorch
        pinchGesture.isEnabled = true
        focusTapGesture.isEnabled = true
    }

    private func showPermissionGate() {
        permissionView.configure(.denied)
        presentGate()
    }

    private func showCameraUnavailable() {
        permissionView.configure(.unavailable)
        presentGate()
    }

    private func presentGate() {
        cancelRevealTimeout()
        loadingView.isHidden = true
        loadingView.stopBreathing()
        permissionView.isHidden = false
        captureButton.isHidden = true
        statusChip.isHidden = true
        torchButton.isHidden = true
        photosButton.isHidden = true
        creditsButton.isHidden = true
        zoomChip.isHidden = true
        pinchGesture.isEnabled = false
        focusTapGesture.isEnabled = false
    }

    // MARK: Live controls

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinchStartZoom = currentUserZoom
        case .changed:
            let proposed = pinchStartZoom * gesture.scale
            let clamped = min(max(proposed, camera.minUserZoom), camera.maxUserZoom)
            currentUserZoom = clamped
            camera.setUserZoom(clamped)
            showZoomChip(clamped)
        case .ended, .cancelled, .failed:
            scheduleZoomChipHide()
        default:
            break
        }
    }

    @objc private func handleFocusTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: view)
        let devicePoint = camera.previewLayer.captureDevicePointConverted(fromLayerPoint: point)
        camera.focusAndExpose(atDevicePoint: devicePoint)
        showFocusReticle(at: point)
        Haptics.tap()
    }

    @objc private func didTapTorch() {
        toggleTorch()
        Haptics.tap()
    }

    private func toggleTorch() {
        torchOn.toggle()
        camera.setTorch(torchOn)
        torchButton.setActive(torchOn)
        torchButton.setSymbol(torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
        torchButton.accessibilityLabel = torchOn ? String(localized: "Torch on") : String(localized: "Torch off")
    }

    private func showZoomChip(_ factor: CGFloat) {
        zoomChipHide?.cancel()
        zoomChip.isHidden = false
        zoomChip.setText(String(format: "%.1f×", locale: .current, factor), animated: false)
    }

    private func scheduleZoomChipHide() {
        let work = DispatchWorkItem { [weak self] in self?.zoomChip.isHidden = true }
        zoomChipHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func showFocusReticle(at point: CGPoint) {
        let reticle = focusReticle
        view.bringSubviewToFront(reticle)
        reticle.center = point
        reticle.layer.removeAllAnimations()
        reticle.alpha = 1
        reticle.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.5) {
            reticle.transform = .identity
        }
        UIView.animate(withDuration: 0.3, delay: 0.7, options: []) {
            reticle.alpha = 0
        }
    }

    private lazy var focusReticle: UIView = {
        let reticle = UIView(frame: CGRect(x: 0, y: 0, width: 74, height: 74))
        reticle.layer.borderColor = DesignSystem.Color.accent.cgColor
        reticle.layer.borderWidth = 1.5
        reticle.layer.cornerRadius = 6
        reticle.layer.cornerCurve = .continuous
        reticle.isUserInteractionEnabled = false
        reticle.alpha = 0
        view.addSubview(reticle)
        return reticle
    }()

    // MARK: Capture

    @objc private func didTapCapture() {
        photoHint?.dismiss()
        guard !isBusy else { return }
        CloudConsent.ensure(from: self) { [weak self] in self?.captureFromCamera() }
    }

    private func captureFromCamera() {
        guard !isBusy else { return }
        beginIdentifying()
        Haptics.shutter()

        Task { @MainActor in
            let data = await camera.capture()
            guard let data, let image = UIImage(data: data) else {
                Haptics.failure()
                finishCapture(reset: String(localized: "Couldn't capture — try again"))
                return
            }
            await process(image, context: LocationProvider.shared.currentContext(), persist: true)
        }
    }

    private func chooseFromLibrary() {
        photoHint?.dismiss()
        guard !isBusy else { return }
        photoImporter.present(from: self)
    }

    private func trySample() {
        photoHint?.dismiss()
        guard !isBusy else { return }
        guard let sample = SampleLibrary.next() else {
            report(String(localized: "Couldn't load the sample — try again"))
            return
        }
        beginIdentifying()
        Task { @MainActor in
            let flow = captureFlow.identifying(with: KnownSpeciesIdentifier(candidate: sample.species.candidate))
            async let outcome = flow.run(image: sample.image, context: CaptureContext(), persist: false)
            try? await Task.sleep(for: Self.sampleBeat)
            await render(outcome, spentCredit: false)
        }
    }

    /// The least time a sample spends identifying, so the scan reads as a scan even when its answer is already known.
    private static let sampleBeat: Duration = .milliseconds(1100)

    /// Runs a library photo through the same pipeline as a live capture. It carries no
    /// location, so its rarity is judged against worldwide sightings.
    private func identifyImported(_ image: UIImage) {
        guard !isBusy else { return }
        CloudConsent.ensure(from: self) { [weak self] in
            guard let self, !self.isBusy else { return }
            self.beginIdentifying()
            Task { @MainActor in await self.process(image, context: CaptureContext(), persist: true) }
        }
    }

    private func beginIdentifying() {
        isBusy = true
        captureButton.setCapturing(true)
        statusChip.setText(String(localized: "Identifying…"))
    }

    /// Renders the outcome of the capture pipeline. All decisions and side effects
    /// happen inside `CaptureFlow.run`; the view controller only surfaces state.
    private func process(_ image: UIImage, context: CaptureContext, persist: Bool) async {
        await render(await captureFlow.run(image: image, context: context, persist: persist), spentCredit: true)
    }

    /// Shows what a capture came to. `spentCredit` is false for a sample, which never reaches mako, so the meter
    /// needs no new read.
    private func render(_ outcome: CaptureOutcome, spentCredit: Bool) async {
        if spentCredit { await refreshCredits(after: outcome) }
        switch outcome {
        case let .identifyFailed(error):
            Haptics.failure()
            Self.reportFailure(error)
            let shortfall = error.creditShortfall
            finishCapture(reset: Self.message(for: error), isFailure: shortfall == nil)
            if let shortfall { promptGoProForCredits(shortfall: shortfall) }
        case .lowConfidence:
            Haptics.failure()
            finishCapture(reset: Self.lowConfidenceMessage)
        case .unresolvedSpecies:
            Haptics.failure()
            finishCapture(reset: String(localized: "Couldn't confirm that species — try a clearer shot"))
        case .saveFailed:
            Haptics.failure()
            MidgarLog.failure(.storage, .unknown, "catch not saved", category: .capture)
            finishCapture(reset: String(localized: "Couldn't save that catch — try again"))
        case let .minted(capture):
            MidgarLog.info(
                "captured \(capture.sighting.commonName) new=\(capture.isNew) saved=\(capture.saved)", category: .capture)
            presentCard(
                for: capture.sighting, image: capture.image, isNew: capture.isNew, progress: capture.progress,
                caption: capture.saved ? nil : String(localized: "Sample photo — not added to your Dex"),
                saved: capture.saved)
            finishCapture(reset: ModelFeatureVisibility.current.idleStatus, isFailure: false)
            if capture.saved {
                narrate(capture.candidate, sightingId: capture.sighting.id, grounding: capture.grounding)
            }
        }
    }

    /// An identification spends a credit on the server whatever it finds, so the meter is
    /// re-read after every attempt that reached the backend; an offline attempt cost nothing.
    private func refreshCredits(after outcome: CaptureOutcome) async {
        if case .identifyFailed(.offline) = outcome { return }
        await CreditsModel.shared.refresh()
    }

    /// Opens the paywall the instant an identification is refused for want of credits: Pro for unlimited
    /// identifications, or credits from the store it links to (the paywall passes the shortfall on). No alert in
    /// between, which only cost a tap at the moment the player wants to keep going. Silent for a Pro player, who
    /// should never hit this.
    private func promptGoProForCredits(shortfall: Int) {
        guard !ProAccess.shared.isPro, presentedViewController == nil else { return }
        PaywallPresenter.present(
            from: self, reason: String(localized: "You've used your free identifications."), shortfall: shortfall,
            placement: .limit)
    }

    private static let lowConfidenceMessage = String(localized: "No clear living thing — get closer")

    /// Distinct, honest recovery copy per identification failure — an offline user
    /// or one out of credits is never told their photo was simply bad.
    /// Logs an identification that broke as a failure the person saw, which also holds a rating ask back for a while. Running out of credits, a frame with nothing in it and a region without model features are no breakage.
    private static func reportFailure(_ error: IdentifyError) {
        switch error {
        case .offline:
            MidgarLog.failure(.network, .offline, "identification failed: offline", category: .capture)
        case .serverError:
            MidgarLog.failure(.ai, .server, "identification failed: server error", category: .capture)
        case .creditsExhausted, .noSpecies, .unavailableInRegion:
            return
        }
    }

    private static func message(for error: IdentifyError) -> String {
        switch error {
        case .offline: return String(localized: "You're offline — reconnect and try again")
        case .creditsExhausted: return String(localized: "Out of identifications — add credits or go Pro")
        case .serverError: return String(localized: "Identification hiccup — try again in a moment")
        case .noSpecies: return lowConfidenceMessage
        case .unavailableInRegion: return MidgarModelRegion.unavailableMessage
        }
    }

    /// Fills the Pokédex entry in the background (on-device model first, cloud
    /// fallback), grounded in the Worker fact-sheet. Never blocks the capture loop.
    private func narrate(_ candidate: SpeciesCandidate, sightingId: String, grounding: String?) {
        Task.detached { [narrator, store] in
            guard let entry = await narrator.entry(for: candidate, grounding: grounding) else { return }
            do {
                try store.setNarration(sightingId: sightingId, entry: entry)
            } catch {
                MidgarLog.error("persist narration failed: \(error)", category: .persistence)
            }
        }
    }

    private func presentCard(
        for sighting: Sighting, image: UIImage, isNew: Bool, progress: ProgressEvent?, caption: String? = nil,
        saved: Bool = false
    ) {
        let card = CardRevealViewController(
            sighting: sighting, image: image, isNewDexEntry: isNew, progress: progress, caption: caption)
        card.onDismiss = { [weak self, weak card] in
            guard let self else { return }
            ReviewPrompt.noteCatch(
                saved: saved, isNew: isNew, leveledUp: progress?.leveledUpTo != nil, shared: card?.sharedCatch ?? false,
                on: self)
            CatchOffer.offerIfDue(over: self)
        }
        card.modalPresentationStyle = .overFullScreen
        card.modalTransitionStyle = .crossDissolve
        present(card, animated: true)
    }

    private func finishCapture(reset text: String, isFailure: Bool = true) {
        isBusy = false
        captureButton.setCapturing(false)
        if isFailure {
            report(text)
        } else {
            statusChip.setText(text)
        }
    }

    /// Says something to the player: in the status chip while the live HUD is up, or in an
    /// alert when the camera gate hides it (a photo can be identified without the camera).
    /// Never stacks on another presentation.
    private func report(_ text: String) {
        guard statusChip.isHidden else {
            statusChip.setText(text)
            return
        }
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    /// Follows Midgar's model-region answer for the life of the Field, so the cloud controls and the credits meter go the
    /// moment the models stop working here, and come back when they work again.
    private func observeModelRegion() {
        ModelRegionModel.shared.modelsAvailablePublisher
            .sink { [weak self] _ in self?.applyModelAvailability() }
            .store(in: &cancellables)
    }

    /// Offers the photo library only where the models work, and shows the idle line the answer calls for. Once the
    /// preview is up, the capture control and the credits meter follow the answer as well.
    private func applyModelAvailability() {
        let visibility = ModelFeatureVisibility.current
        photosButton.menu = PhotoSourceMenu.make(
            includesLibrary: visibility.showsLibraryIdentification,
            onLibrary: { [weak self] in self?.chooseFromLibrary() },
            onSample: { [weak self] in self?.trySample() })
        photosButton.accessibilityHint = visibility.showsLibraryIdentification
            ? String(localized: "Choose a photo from your library or try a sample") : nil
        permissionView.setPhotoActions(
            includesLibrary: visibility.showsLibraryIdentification,
            onLibrary: { [weak self] in self?.chooseFromLibrary() },
            onSample: { [weak self] in self?.trySample() })
        if !isBusy {
            statusChip.setText(visibility.idleStatus)
        }
        if isPreviewRevealed {
            dismissGates()
        }
    }

    // MARK: Credits

    /// Keeps the HUD meter in step with the wallet and the Pro entitlement; it stays
    /// hidden until the balance is genuinely known so it never shows a made-up zero.
    private func observeCredits() {
        Publishers.CombineLatest(
            CreditsModel.shared.knownBalancePublisher, ProAccess.shared.entitlementPublisher
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] balance, isPro in
            guard let self else { return }
            #if DEBUG
            if DemoSeeder.showsFieldBackdrop { return }
            #endif
            self.creditsKnown = isPro || balance != nil
            self.creditsButton.configure(balance: balance ?? 0, isPro: isPro)
            self.creditsItem.title = isPro
                ? String(localized: "Pro") : (balance.map(String.init) ?? String(localized: "Credits"))
            self.creditsItem.image = UIImage(
                systemName: isPro ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack")
            self.creditsItem.badge = isPro ? nil : balance.map { .count(max(0, $0)) }
            if !self.captureButton.isHidden {
                self.creditsButton.isHidden = self.isBarPresent || !self.creditsKnown
            }
        }
        .store(in: &cancellables)
    }

    @objc private func didTapCredits() {
        Haptics.tap()
        if ProAccess.shared.isPro {
            UIApplication.shared.open(ProAccess.shared.manageSubscriptionsURL)
        } else {
            PaywallPresenter.present(from: self, reason: String(localized: "Every identification uses a credit."))
        }
    }
}

extension FieldViewController: UIGestureRecognizerDelegate {
    /// Keeps focus taps off the HUD controls (capture ring, torch, photos, credits, permission gate)
    /// so tapping a button never also drops a focus reticle behind it.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === focusTapGesture, let touched = touch.view else { return true }
        return !touched.isDescendant(of: captureButton)
            && !touched.isDescendant(of: torchButton)
            && !touched.isDescendant(of: photosButton)
            && !touched.isDescendant(of: creditsButton)
            && !touched.isDescendant(of: zoomChip)
            && !touched.isDescendant(of: permissionView)
    }
}

#if DEBUG
extension FieldViewController {
    /// DEBUG-only: stands a photograph in for the live camera feed so the Field HUD can be
    /// recorded and screenshotted on a simulator, which has no camera.
    fileprivate func presentDemoField() {
        guard let backdrop = DemoSeeder.fieldBackdrop() else { return }
        let imageView = UIImageView(image: backdrop)
        imageView.contentMode = .scaleAspectFill
        imageView.frame = view.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(imageView, at: 0)
        revealDemoHUD()
    }

    /// DEBUG-only: runs one bundled sample through the real pipeline shortly after launch,
    /// so identification can be verified end to end on a device without touching the screen.
    fileprivate func runDemoSample() {
        AppSettings.hasAcceptedCloudAI = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            trySample()
        }
    }

    private func revealDemoHUD() {
        isPreviewRevealed = true
        loadingView.isHidden = true
        permissionView.isHidden = true
        dismissGates()
        torchButton.setSymbol("flashlight.off.fill")
        torchButton.isHidden = false
        creditsKnown = true
        creditsButton.configure(balance: 27, isPro: false)
        creditsItem.title = "27"
        creditsItem.badge = .count(27)
        creditsButton.isHidden = false
        if ProcessInfo.processInfo.environment["LIVINGDEX_DEMO_HINT"] != nil {
            AppSettings.hasSeenFieldHint = false
            scheduleFirstRunHint()
        }
    }
}
#endif
