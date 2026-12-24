import SwiftUI
import UIKit

/// Moves a list that swaps its content, such as for search results, and brings it back afterwards.
///
/// `ScrollViewReader` only aligns whole rows, and does not expand a large title.
@MainActor
final class ListPosition {
    /// More than the subtitle adds to the large title.
    private static let overshoot: CGFloat = 100
    /// What the large title and its subtitle add to the bar.
    private static let largeTitleHeight: CGFloat = 80
    /// Between the bar with buttons only (54) and with a large title (over 100).
    private static let expandedBarHeight: CGFloat = 80

    /// How far a list scrolls until nothing of the large title is left on screen.
    private static let largeTitleTravel: CGFloat = 140

    fileprivate weak var anchor: UIView?
    /// Where the list rests at the top, with the large title.
    private var expandedTop: CGFloat?
    private var saved: (indexPath: IndexPath, distance: CGFloat)?
    private var link: CADisplayLink?
    private var steps: [(UICollectionView) -> Void] = []

    /// Whether scrolling has turned the large title into the small one.
    var isTitleCollapsed: Bool {
        var responder: UIResponder? = anchor
        while let current = responder, !(current is UINavigationController) { responder = current.next }
        guard let bar = (responder as? UINavigationController)?.navigationBar else { return false }
        // The large title sits below the buttons and makes the bar taller.
        return bar.bounds.height < Self.expandedBarHeight
    }

    /// Remembers the row at the top; call before the content changes.
    func save() {
        saved = nil
        guard let list, list.contentOffset.y > Self.top(of: list) + 1 else { return }
        let top = list.contentOffset.y + list.adjustedContentInset.top
        saved = list.indexPathsForVisibleItems
            .compactMap { path in list.layoutAttributesForItem(at: path).map { (path, $0.frame) } }
            .filter { $0.1.maxY > top }
            .min { $0.1.minY < $1.1.minY }
            .map { ($0.0, $0.1.minY - list.contentOffset.y) }
    }

    /// Call after the content changed.
    func scrollToTop() {
        // The title may change height with the content. Once it has, being pulled past the top for one frame
        // makes it count as expanded.
        run([
            { $0.contentOffset.y = Self.top(of: $0) },
            { $0.contentOffset.y = Self.top(of: $0) - Self.overshoot },
            { [weak self] list in
                list.contentOffset.y = Self.top(of: list)
                self?.expandedTop = list.contentOffset.y
            },
        ])
    }

    /// Call when scrolling ends while search keeps the title large. The system finishes a half scrolled
    /// large title only outside search; left alone, it would stop on top of the back button.
    func settleLargeTitle() {
        guard let list, let expandedTop else { return }
        let distance = list.contentOffset.y - expandedTop
        guard distance > 1, distance < Self.largeTitleTravel else { return }
        let lowest = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
        let collapsed = expandedTop + Self.largeTitleTravel
        let target = distance < Self.largeTitleTravel / 2 || collapsed > lowest ? expandedTop : collapsed
        list.setContentOffset(CGPoint(x: list.contentOffset.x, y: target), animated: true)
    }

    /// Call after the content changed back.
    func restore() {
        guard let saved else { return scrollToTop() }
        let align: (UICollectionView) -> Void = { list in
            guard saved.indexPath.section < list.numberOfSections,
                  saved.indexPath.item < list.numberOfItems(inSection: saved.indexPath.section) else { return }
            list.scrollToItem(at: saved.indexPath, at: .top, animated: false)
            list.layoutIfNeeded()
            guard let row = list.layoutAttributesForItem(at: saved.indexPath)?.frame else { return }
            list.contentOffset.y = max(row.minY - saved.distance, Self.top(of: list))
        }
        // Again once the rows around it have their real heights.
        run([align, align, { [weak self] list in
            // Not halfway through the large title, as after a drag that search cut short.
            if list.contentOffset.y < Self.top(of: list) + Self.largeTitleHeight { self?.scrollToTop() }
        }])
    }

    private static func top(of list: UIScrollView) -> CGFloat { -list.adjustedContentInset.top }

    /// One step a frame, each before the frame is drawn.
    private func run(_ steps: [(UICollectionView) -> Void]) {
        self.steps = steps
        guard link == nil else { return }
        link = CADisplayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step() {
        if let list, !steps.isEmpty { steps.removeFirst()(list) } else { steps = [] }
        guard steps.isEmpty else { return }
        link?.invalidate()
        link = nil
    }

    private var list: UICollectionView? {
        var view = anchor?.superview
        while let current = view {
            if let found = Self.firstList(in: current) { return found }
            view = current.superview
        }
        return nil
    }

    private static func firstList(in view: UIView) -> UICollectionView? {
        if let list = view as? UICollectionView { return list }
        for child in view.subviews { if let found = firstList(in: child) { return found } }
        return nil
    }
}

extension View {
    /// Goes on the list that `position` moves.
    func listPosition(_ position: ListPosition) -> some View {
        background(ListAnchor(position: position))
    }
}

private struct ListAnchor: UIViewRepresentable {
    let position: ListPosition

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        position.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
