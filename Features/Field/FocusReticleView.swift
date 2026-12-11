import UIKit

/// The square that springs in where a tap set focus and exposure, then fades away on its own.
final class FocusReticleView: UIView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 74, height: 74))
        layer.borderColor = DesignSystem.Color.accent.cgColor
        layer.borderWidth = 1.5
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        isUserInteractionEnabled = false
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Brings the reticle to the front of its superview at `point`, springs it in and fades it out.
    func flash(at point: CGPoint) {
        superview?.bringSubviewToFront(self)
        center = point
        layer.removeAllAnimations()
        alpha = 1
        transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.5) {
            self.transform = .identity
        }
        UIView.animate(withDuration: 0.3, delay: 0.7, options: []) {
            self.alpha = 0
        }
    }
}
