import SwiftUI

/// Keeps the tabs of a wide window in its top row until the person asks for the sidebar, and then keeps the sidebar,
/// also when another inventory opens.
///
/// iPadOS shows the sidebar each time an iPad comes to its long side. `defaultAdaptableTabBarPlacement` changes that
/// for an upright one only. This has to be in the page of each tab, because only the page in sight hears that the
/// window changes its size.
struct SidebarKeeper: UIViewControllerRepresentable {
    /// What the person wants. The pages of all tabs share it, also those of the next inventory, whose tabs are new.
    final class Choice {
        fileprivate var isHidden = true
        /// The one that has got the choice. From then on it is the person who shows and hides it.
        fileprivate weak var sidebar: UITabBarController.Sidebar?
    }

    final class Keeper: UIViewController {
        private let choice: Choice

        init(_ choice: Choice) {
            self.choice = choice
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            guard let sidebar = tabBarController?.sidebar, sidebar !== choice.sidebar else { return }
            choice.sidebar = sidebar
            sidebar.isHidden = choice.isHidden
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let tabs = tabBarController else { return }
            choice.isHidden = tabs.sidebar.isHidden
            // Another inventory brings tabs of its own. UIKit of iOS 26.0 still asks the old ones something when the
            // animation of their sidebar ends, and the app crashes if they are gone by then.
            Task {
                try? await Task.sleep(for: .seconds(3))
                withExtendedLifetime(tabs) {}
            }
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

    let choice: Choice

    func makeUIViewController(context: Context) -> Keeper { Keeper(choice) }
    func updateUIViewController(_ controller: Keeper, context: Context) {}
}
