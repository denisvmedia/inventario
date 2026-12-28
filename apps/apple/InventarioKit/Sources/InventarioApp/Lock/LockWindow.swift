import SwiftUI
import UIKit

/// What the window of the lock shows.
@Observable
final class LockCurtain {
    enum Face {
        /// Hides the app while it is not in front of the person.
        case cover
        /// Asks for the PIN.
        case lock
    }

    var face = Face.cover
}

/// The window of the lock. It is above everything that the app shows: sheets, questions, the camera, the viewer and the
/// keyboard. All of that stays as it is, and is there again when the lock opens.
final class LockWindow: NSObject {
    /// The highest one that UIKit takes.
    private static let level = UIWindow.Level(10_000_000)

    private let keeper: LockKeeper
    private let window: UIWindow
    private weak var app: UIWindow?
    private let curtain = LockCurtain()
    /// Whether the app is not in front of the person.
    private var isAway = false
    private var isTakingKeyboard = false
    /// Nil while the window is away.
    private var shown: LockCurtain.Face?

    init(over app: UIWindow, in scene: UIWindowScene, keeper: LockKeeper, exit: LockExit) {
        self.keeper = keeper
        self.app = app
        window = UIWindow(windowScene: scene)
        window.windowLevel = Self.level
        super.init()
        window.rootViewController = UIHostingController(
            rootView: LockCurtainView(curtain: curtain, keeper: keeper, exit: exit)
        )
        observe(scene)
        keeper.hasChanged = { [weak self] in self?.update() }
        // The system can throw the scene of an app away that is in the background, and make a new one later. That one
        // can be on its way to the screen already.
        if scene.activationState != .background { keeper.comeBack() }
        update()
        if scene.activationState == .foregroundActive { keeper.begin() }
    }

    /// The notifications come while the system waits for the app, so its picture for the app switcher has the cover.
    private func observe(_ scene: UIWindowScene) {
        let steps: [(Notification.Name, Selector)] = [
            (UIScene.willDeactivateNotification, #selector(willDeactivate)),
            (UIScene.didEnterBackgroundNotification, #selector(didEnterBackground)),
            (UIScene.willEnterForegroundNotification, #selector(willEnterForeground)),
            (UIScene.didActivateNotification, #selector(didActivate))
        ]
        for (name, step) in steps {
            NotificationCenter.default.addObserver(self, selector: step, name: name, object: scene)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(keepKeyboard), name: UIWindow.didBecomeKeyNotification, object: nil
        )
    }

    /// The prompt of Face ID covers only a part of the app, and it is about to say whether the lock opens.
    @objc private func willDeactivate() { if !keeper.isAsking { cover() } }

    @objc private func didEnterBackground() {
        keeper.leave()
        cover()
    }

    @objc private func willEnterForeground() { keeper.comeBack() }

    @objc private func didActivate() {
        keeper.comeBack()
        isAway = false
        update()
        keeper.begin()
    }

    private func cover() {
        isAway = true
        update()
    }

    private func update() {
        show(keeper.lock.isLocked ? .lock : isAway && keeper.isOn ? .cover : nil)
    }

    private func show(_ face: LockCurtain.Face?) {
        guard face != shown else { return }
        let old = shown
        shown = face
        guard let face else { return open(wasLocked: old == .lock) }
        curtain.face = face
        window.layer.removeAllAnimations()
        window.alpha = 1
        window.isUserInteractionEnabled = true
        window.isHidden = false
        // The keyboard is above every window, and its suggestions are about what the person has typed. It goes away
        // when another window is the key window.
        UIView.performWithoutAnimation { window.makeKey() }
        if face == .lock { hideApp() }
        // The picture for the app switcher does not wait for the next frame.
        window.layoutIfNeeded()
        CATransaction.flush()
    }

    /// Neither a finger nor VoiceOver nor a keyboard gets to what is below.
    private func hideApp() {
        app?.alpha = 0
        app?.accessibilityElementsHidden = true
        app?.isUserInteractionEnabled = false
    }

    /// The app answers at once, while the window still fades.
    private func open(wasLocked: Bool) {
        window.isUserInteractionEnabled = false
        if wasLocked, let app {
            app.alpha = 1
            app.accessibilityElementsHidden = false
            app.isUserInteractionEnabled = true
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
        // The field that had the keyboard has it again.
        app?.makeKey()
        UIView.animate(withDuration: 0.2) { [window] in
            window.alpha = 0
        } completion: { [weak self] _ in
            guard let self, shown == nil else { return }
            window.isHidden = true
        }
    }

    /// A window below can take the keyboard while the app starts, or when something in it asks for it.
    @objc private func keepKeyboard(_ news: Notification) {
        guard shown != nil, !isTakingKeyboard, let other = news.object as? UIWindow, other.windowLevel < Self.level
        else { return }
        // This sends the notification again.
        isTakingKeyboard = true
        window.makeKey()
        isTakingKeyboard = false
    }
}

struct LockCurtainView: View {
    let curtain: LockCurtain
    let keeper: LockKeeper
    let exit: LockExit

    var body: some View {
        ZStack {
            switch curtain.face {
            case .cover:
                LockSymbol()
                    .accessibilityElement()
                    .accessibilityIdentifier("lock-cover")
            case .lock:
                LockScreen(keeper: keeper, exit: exit)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("lock-screen")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageBackground()
        .chosenTheme()
    }
}
