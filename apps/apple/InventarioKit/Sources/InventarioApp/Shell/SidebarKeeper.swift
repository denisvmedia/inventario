import SwiftUI

/// Keeps the tabs of a wide window in its top row until the person asks for the sidebar, and then keeps the sidebar.
///
/// iPadOS shows the sidebar each time an iPad comes to its long side. `defaultAdaptableTabBarPlacement` changes that
/// for an upright one only. This has to be in the page of each tab, because only the page in sight hears that the
/// window changes its size.
struct SidebarKeeper: UIViewControllerRepresentable {
    /// The state that the pages of all tabs share.
    final class Start {
        /// Whether the sidebar was hidden once. From then on it is the person who shows and hides it.
        fileprivate var isDone = false
    }

    final class Keeper: UIViewController {
        private let start: Start

        init(_ start: Start) {
            self.start = start
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            guard !start.isDone, let sidebar = tabBarController?.sidebar else { return }
            start.isDone = true
            sidebar.isHidden = true
        }

        override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            guard let sidebar = tabBarController?.sidebar, let window = view.window else { return }
            let (wasHidden, old) = (sidebar.isHidden, window.bounds.size)
            coordinator.animate { _ in
                // The page also changes its size when the person shows the sidebar.
                if window.bounds.size != old { sidebar.isHidden = wasHidden }
            }
        }
    }

    let start: Start

    func makeUIViewController(context: Context) -> Keeper { Keeper(start) }
    func updateUIViewController(_ controller: Keeper, context: Context) {}
}
