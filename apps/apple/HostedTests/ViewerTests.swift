import PDFKit
import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// The views of the viewer that move with the fingers. They run inside the app, because only a window lays them out.
@MainActor
struct ViewerTests {
    private let window: UIWindow

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        window.isHidden = false
    }

    private func show(_ view: UIView) {
        let controller = UIViewController()
        window.rootViewController = controller
        view.frame = controller.view.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.addSubview(view)
        window.layoutIfNeeded()
    }

    // MARK: - A photo

    /// A wide photo, which has the size 400 x 200 at rest.
    private func photo() -> ZoomView {
        let frame = ZoomFrame()
        show(frame)
        frame.zoom.show(.sample(width: 2000, height: 1000))
        return frame.zoom
    }

    private func place(of photo: ZoomView) -> CGRect { photo.picture.convert(photo.picture.bounds, to: window) }

    /// The part of the photo at a point of the window, from 0 to 1.
    private func part(of photo: ZoomView, at point: CGPoint) -> CGPoint {
        let place = photo.picture.convert(point, from: window)
        return CGPoint(x: place.x / photo.picture.bounds.width, y: place.y / photo.picture.bounds.height)
    }

    private func isNear(_ point: CGPoint, _ other: CGPoint, by slack: CGFloat = 0.002) -> Bool {
        abs(point.x - other.x) < slack && abs(point.y - other.y) < slack
    }

    @Test
    func aPhotoFitsTheWindowWhateverItsSize() {
        let photo = photo()
        #expect(place(of: photo) == CGRect(x: 0, y: 300, width: 400, height: 200))
        #expect(photo.maximumZoomScale == 8)

        photo.show(.sample(width: 40, height: 20))
        #expect(place(of: photo) == CGRect(x: 0, y: 300, width: 400, height: 200))
        window.isHidden = true
    }

    @Test
    func theSpokenZoomActionsKeepThePhotoWithinItsLimits() {
        let photo = photo()
        defer { window.isHidden = true }
        #expect(photo.isAccessibilityElement)
        #expect(photo.accessibilityTraits.contains([.image, .supportsZoom]))
        let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        for expected: CGFloat in [2, 4, 8, 8] {
            #expect(photo.accessibilityZoomIn(at: center))
            #expect(photo.zoomScale == expected)
        }
        for expected: CGFloat in [4, 2, 1, 1] {
            #expect(photo.accessibilityZoomOut(at: center))
            #expect(photo.zoomScale == expected)
        }
        #expect(!photo.isEnlarged)
    }

    @Test
    func thePointUnderTheFingerStaysInPlace() {
        let photo = photo()
        let place = CGPoint(x: 100, y: 440)
        let before = part(of: photo, at: place)

        photo.zoom(to: ZoomView.doubleTapped, at: photo.convert(place, from: window))

        #expect(photo.isEnlarged)
        #expect(photo.picture.frame.width == 1000)
        #expect(isNear(part(of: photo, at: place), before))
        window.isHidden = true
    }

    /// The top of a wide photo gets as far as it is at rest, and no farther. The photo is not as high as the window.
    @Test
    func eachEdgeGetsAsFarAsItIsAtRest() {
        let photo = photo()
        photo.zoom(to: 3, at: photo.convert(CGPoint(x: 200, y: 400), from: window))
        #expect(photo.picture.frame.height == 600)

        let inset = photo.adjustedContentInset
        #expect(-inset.top == -300)
        #expect(photo.contentSize.height + inset.bottom - photo.bounds.height == 100)
        #expect(-inset.left == 0)
        #expect(photo.contentSize.width + inset.right - photo.bounds.width == 800)
        window.isHidden = true
    }

    /// The sharp picture comes while the fingers move the small one.
    @Test
    func theSharpPictureTakesThePlaceOfTheSmallOne() {
        let photo = photo()
        photo.show(.sample(width: 20, height: 10))
        let place = CGPoint(x: 300, y: 350)
        photo.zoom(to: 4, at: photo.convert(place, from: window))
        let before = part(of: photo, at: place)

        photo.show(.sample(width: 3200, height: 1600))

        #expect(photo.zoomScale == 4)
        #expect(isNear(part(of: photo, at: place), before))
        window.isHidden = true
    }

    @Test
    func anEnlargedPhotoKeepsItsMiddleWhenTheWindowTurns() {
        let photo = photo()
        photo.zoom(to: 4, at: photo.convert(CGPoint(x: 120, y: 420), from: window))
        let before = part(of: photo, at: CGPoint(x: 200, y: 400))

        window.frame = CGRect(x: 0, y: 0, width: 800, height: 400)
        window.layoutIfNeeded()

        #expect(photo.zoomScale == 4)
        #expect(isNear(part(of: photo, at: CGPoint(x: 400, y: 200)), before))
        photo.rest()
        #expect(place(of: photo) == CGRect(x: 0, y: 0, width: 800, height: 400))
        #expect(!photo.isEnlarged)
        window.isHidden = true
    }

    // MARK: - The pages

    private func pager(_ count: Int, start: Int) -> (pager: PagerController, told: () -> [String]) {
        final class Told { var calls: [String] = [] }
        let told = Told()
        let pager = PagerController(count: count, start: start) { _ in UIViewController() }
        pager.onTurn = { told.calls.append("turn \($0)") }
        pager.onRest = { told.calls.append("rest \($0)") }
        window.rootViewController = pager
        window.layoutIfNeeded()
        return (pager, { told.calls })
    }

    private func isInSight(_ index: Int, of pager: PagerController) -> Bool {
        pager.pages[index]?.view.convert(window.bounds, to: window) == window.bounds
    }

    @Test
    func onlyThePageInSightAndItsNeighborsExist() {
        let (pager, told) = pager(9, start: 4)
        #expect(pager.pages.keys.sorted() == [3, 4, 5])
        #expect(isInSight(4, of: pager))
        #expect(pager.pages.filter { !$1.view.accessibilityElementsHidden }.keys.sorted() == [4])

        // A finger moves the pages.
        pager.scroll.contentOffset.x += 0.6 * (window.bounds.width + PagerController.gap)
        #expect(told() == ["turn 5"])
        #expect(pager.pages.keys.sorted() == [4, 5, 6])
        pager.scroll.contentOffset.x = 5 * (window.bounds.width + PagerController.gap)
        pager.scrollViewDidEndDecelerating(pager.scroll)
        #expect(told() == ["turn 5", "rest 5"])
        #expect(isInSight(5, of: pager))

        pager.go(to: 0)
        #expect(pager.pages.keys.sorted() == [0, 1])
        #expect(isInSight(0, of: pager))
        #expect(told().count == 2)
        window.isHidden = true
    }

    @Test
    func thePageStaysWhenTheWindowTurns() {
        let (pager, told) = pager(9, start: 7)
        window.frame = CGRect(x: 0, y: 0, width: 800, height: 400)
        window.layoutIfNeeded()
        #expect(pager.current == 7)
        #expect(isInSight(7, of: pager))
        #expect(told().isEmpty)
        window.isHidden = true
    }

    // MARK: - A PDF

    private func paper(pages: Int = 5) throws -> PaperView {
        let sheet = CGRect(x: 0, y: 0, width: 600, height: 800)
        let data = UIGraphicsPDFRenderer(bounds: sheet).pdfData { context in
            for _ in 0..<pages { context.beginPage() }
        }
        let paper = PaperView(try #require(PDFDocument(data: data)))
        paper.covered = UIEdgeInsets(top: 100, left: 0, bottom: 30, right: 0)
        show(paper)
        return paper
    }

    /// The part of the document at a point of the window: the number of the page, and the place on it from 0 to 1.
    private func part(of paper: PaperView, at point: CGPoint) throws -> (page: Int, place: CGPoint) {
        let point = paper.pdf.convert(point, from: window)
        let page = try #require(paper.pdf.page(for: point, nearest: true))
        let place = paper.pdf.convert(point, to: page)
        return (paper.pdf.document?.index(for: page) ?? -1, CGPoint(x: place.x / 600, y: place.y / 800))
    }

    @Test
    func aPDFStartsBelowTheBarWithItsWholeWidth() throws {
        let paper = try paper()
        let page = try #require(paper.pdf.document?.page(at: 0))
        let frame = paper.pdf.convert(paper.pdf.convert(page.bounds(for: .cropBox), from: page), to: window)
        #expect(abs(frame.minY - 100) < 12)
        #expect(frame.minX >= 0 && frame.maxX <= 400 && frame.width > 380)
        #expect(paper.pdf.maxScaleFactor / paper.pdf.minScaleFactor == 4)
        window.isHidden = true
    }

    @Test
    func aPDFAtTheTopFollowsTheMeasuredBar() throws {
        defer { window.isHidden = true }
        let paper = try paper()
        let page = try #require(paper.pdf.document?.page(at: 0))
        for height: CGFloat in [146, 100] {
            paper.covered.top = height
            paper.layoutIfNeeded()
            let frame = paper.pdf.convert(paper.pdf.convert(page.bounds(for: .cropBox), from: page), to: window)
            #expect(abs(frame.minY - height) < 12)
        }
    }

    @Test
    func aNewBarHeightDoesNotMoveAReaderBackToTheFirstPage() throws {
        defer { window.isHidden = true }
        let paper = try paper()
        paper.scroll?.contentOffset.y = 1500
        let middle = CGPoint(x: 200, y: 400)
        let before = try part(of: paper, at: middle)
        paper.covered.top += 46
        paper.layoutIfNeeded()
        let after = try part(of: paper, at: middle)
        #expect(after.page == before.page && before.page > 1)
        #expect(isNear(after.place, before.place, by: 0.02))
    }

    @Test
    func thePointOfAPDFUnderTheFingerStaysInPlace() throws {
        let paper = try paper()
        let place = CGPoint(x: 300, y: 500)
        let before = try part(of: paper, at: place)

        paper.zoom(at: paper.pdf.convert(place, from: window))

        #expect(abs(paper.pdf.scaleFactor / paper.pdf.minScaleFactor - 2.2) < 0.01)
        let after = try part(of: paper, at: place)
        #expect(after.page == before.page)
        #expect(isNear(after.place, before.place, by: 0.01))
        window.isHidden = true
    }

    @Test
    func aPDFKeepsItsPlaceWhenTheWindowTurns() throws {
        let paper = try paper()
        paper.scroll?.contentOffset.y = 1500
        paper.zoom(at: CGPoint(x: 150, y: 420))
        let before = try part(of: paper, at: CGPoint(x: 200, y: 400))

        window.frame = CGRect(x: 0, y: 0, width: 800, height: 400)
        window.layoutIfNeeded()

        let after = try part(of: paper, at: CGPoint(x: 400, y: 200))
        #expect(after.page == before.page && before.page > 1)
        #expect(isNear(after.place, before.place, by: 0.02))
        #expect(abs(paper.pdf.scaleFactor / paper.pdf.minScaleFactor - 2.2) < 0.01)
        window.isHidden = true
    }
}
