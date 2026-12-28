//  PhotoGrid+Touch.swift — the wall's fingers: the pinch and its spring, taps, sliding over photos to select them, the long press's menu.

import Photos
import SwiftUI
import UIKit

extension PhotoGridController {
    // MARK: - the pinch

    @objc func pinched(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began:
            guard lattice.count > 0 else { return }
            scroll.panGestureRecognizer.isEnabled = false       // two fingers scroll too
            scroll.setContentOffset(scroll.contentOffset, animated: false)
            if link == nil { measure() }
            let p = g.location(in: scroll)
            lattice.begin(at: p)
            (fingers, scale, floor) = (p, g.scale, header.view.frame.maxY)
            expectLarger(at: p)
            keepTime()
        case .changed:
            guard let p = fingers else { return }
            guard g.numberOfTouches > 1 else { return letGo(speed(g)) }      // one finger has gone
            let now = g.location(in: scroll), columns = lattice.columns
            lattice.pinch(by: g.scale / scale, from: p, to: now)
            (fingers, scale, moved) = (now, g.scale, CACurrentMediaTime())
            if lattice.columns != columns {
                var still = lattice
                expect(at: within(still.letGo(at: now, speed: 0) - (now.y - scroll.contentOffset.y)))
            }
        default:
            letGo(speed(g))
        }
    }

    /// In logarithms a second. The recognizer still tells the last one of fingers that have come to a stop.
    func speed(_ g: UIPinchGestureRecognizer) -> CGFloat {
        CACurrentMediaTime() - moved < 0.08 ? min(max(g.velocity / max(g.scale, 0.01), -8), 8) : 0
    }

    /// The page is put where the wall will be at rest, at once and without anything moving, so that it can be scrolled while the
    /// wall still comes to it.
    func letGo(_ speed: CGFloat) {
        guard let p = fingers else { return }
        fingers = nil
        let y = scroll.contentOffset.y, rest = lattice.letGo(at: p, speed: speed)
        level = PhotoGrid.levels[lattice.stops.firstIndex(of: lattice.columns) ?? 0]
        scroll.contentSize = CGSize(width: lattice.width, height: lattice.top + lattice.height)
        let next = within(rest - (p.y - y))
        lattice.move(by: next - y)
        (floor, floorSpeed) = (floor + next - y, 0)
        scroll.contentOffset.y = next
        scroll.panGestureRecognizer.isEnabled = true
        released = CACurrentMediaTime()
        expect(at: next)
        layout()        // with the page, not a frame after it
    }

    func keepTime() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        (link, ticked) = (l, CACurrentMediaTime())
    }

    @objc func tick(_ l: CADisplayLink) {
        let dt = min(max(l.targetTimestamp - ticked, 0), 0.05)
        ticked = l.targetTimestamp
        // The old arrangement stays under pictures that are still to come, for a while.
        var waits = fingers == nil && l.timestamp - released < 1.5
            && tiles.values.contains { $0.key.columns == lattice.columns && !$0.solid }
        if fingers == nil {
            WallLattice.spring(&floor, &floorSpeed, to: lattice.top, dt)
            waits = waits || (abs(floor - lattice.top) > 0.3 && floor > scroll.contentOffset.y)
        }
        if !lattice.step(dt, free: fingers == nil, keep: waits) { stop() }
        layout()
    }

    /// At rest, wherever the wall was.
    func stop() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        if fingers != nil {
            fingers = nil
            scroll.panGestureRecognizer.isEnabled = true
            pinch.isEnabled = false
            pinch.isEnabled = true
        }
        lattice.rest()
        laid = 0..<0
        if case .album(_, let images) = grid.photos { images.stopCachingImagesForAllAssets() }
        // Now, not as the fingers let go: the whole page is drawn anew for it, and that would hold the wall up on its way.
        if grid.level != level { DispatchQueue.main.async { [self] in if grid.level != level { grid.level = level } } }
    }

    /// VoiceOver's zoom: a stop finer or coarser, round a tile.
    func zoom(_ step: Int, at p: CGPoint) -> Bool {
        guard fingers == nil, let i = lattice.stops.firstIndex(of: lattice.columns), lattice.stops.indices.contains(i + step) else { return false }
        if link == nil { measure() }
        lattice.begin(at: p)
        lattice.pinch(by: lattice.pitch(lattice.stops[i + step]) / lattice.pitch, from: p, to: p)
        (fingers, floor) = (p, header.view.frame.maxY)
        keepTime()
        letGo(0)
        return true
    }

    // MARK: - touches

    func activate(_ photo: Int) {
        guard photo < grid.photos.count else { return }
        guard let viewer = grid.viewer, case .kept(let photos) = grid.photos else { return grid.tap(photo) }
        guard presentedViewController == nil else { return }
        let opened = OpenedPhoto(photos[photo].id) { [weak self] in self?.tile(of: $0, whole: $1) }
        let page = UIHostingController(rootView: viewer(opened).modifier(LabWindowWidth()).dynamicTypeSize(...DynamicTypeSize.accessibility2))
        page.view.backgroundColor = .clear
        page.overrideUserInterfaceStyle = .dark
        page.modalPresentationStyle = .overFullScreen       // the wall shows behind it on the way back
        page.modalPresentationCapturesStatusBarAppearance = true
        page.transitioningDelegate = opened
        present(page, animated: true)
    }

    func tile(of id: UUID, whole: Bool) -> PhotoTile? {
        guard case .kept(let photos) = grid.photos, let i = photos.firstIndex(where: { $0.id == id }) else { return nil }
        reveal(i, whole: whole)
        return tiles[PhotoTile.Key(columns: lattice.columns, photo: i)]
    }

    func words(_ photo: Int) -> (label: String, value: String) { photo < grid.photos.count ? grid.words(photo) : ("", "") }
    func menu(_ photo: Int) -> UIMenu? {
        guard photo < grid.photos.count, let tile = tiles[PhotoTile.Key(columns: lattice.columns, photo: photo)] else { return nil }
        return grid.menu(photo, tile.convert(tile.bounds, to: nil))
    }

    @objc func tapped(_ g: UITapGestureRecognizer) {
        if let i = lattice.photo(at: g.location(in: scroll)) { activate(i) }
    }

    /// Slide across the wall to select, as in Photos: a pan that starts sideways selects at once, one that starts up or down is
    /// the scroll view's.
    @objc func slid(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            guard let i = lattice.photo(at: start, nearest: true) else { return }
            run = (i, i)
            grid.slide?(i, i, true)
            let l = CADisplayLink(target: self, selector: #selector(slideOn))
            l.add(to: .main, forMode: .common)
            edgeLink = l
            reach()
        case .changed:
            reach()
        default:
            run = nil
            edgeLink?.invalidate()
            edgeLink = nil
        }
    }

    func reach() {
        guard let run, let i = lattice.photo(at: slide.location(in: scroll), nearest: true), i != run.to else { return }
        self.run = (run.from, i)
        grid.slide?(run.from, i, false)
    }

    /// Near an edge of what is seen of the wall (the selection's actions lie over its foot): on that way, faster the closer the
    /// finger, and select on.
    @objc func slideOn(_ l: CADisplayLink) {
        let y = slide.location(in: scroll).y - scroll.contentOffset.y, band: CGFloat = 80
        let top = scroll.adjustedContentInset.top, bottom = window - scroll.adjustedContentInset.bottom
        var speed: CGFloat = 0
        if y < top + band { speed = -(top + band - y) / band } else if y > bottom - band { speed = (y - (bottom - band)) / band }
        guard speed != 0 else { return }
        let next = within(scroll.contentOffset.y + speed * 840 * (l.targetTimestamp - l.timestamp))
        guard next != scroll.contentOffset.y else { return }
        scroll.contentOffset.y = next
        reach()
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if g === pinch { return true }
        if touch.view?.isDescendant(of: header.view) == true { return false }
        if g === slide { start = touch.location(in: scroll) }
        return g !== tap || !scroll.isDecelerating      // that touch stops the page
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === slide else { return true }
        let v = slide.velocity(in: scroll)
        return abs(v.x) > abs(v.y)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        g === slide && other === scroll.panGestureRecognizer
    }

    /// The first finger may have begun to scroll when the second comes down.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        g === pinch && other === scroll.panGestureRecognizer
    }

    // MARK: - the long press's menu

    func tile(of c: UIContextMenuConfiguration) -> PhotoTile? {
        (c.identifier as? NSNumber).flatMap { tiles[PhotoTile.Key(columns: lattice.columns, photo: $0.intValue)] }
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard link == nil, pinch.numberOfTouches < 2, let i = lattice.photo(at: location), let menu = menu(i) else { return nil }
        return UIContextMenuConfiguration(identifier: i as NSNumber, previewProvider: nil) { _ in menu }
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration c: UIContextMenuConfiguration,
                                highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? { preview(c) }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration c: UIContextMenuConfiguration,
                                dismissalPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? { preview(c) }

    func preview(_ c: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let tile = tile(of: c), tile.window != nil else { return nil }
        let look = UIPreviewParameters()
        look.backgroundColor = .clear
        look.visiblePath = UIBezierPath(roundedRect: tile.bounds, cornerRadius: tile.layer.cornerRadius)
        return UITargetedPreview(view: tile, parameters: look)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willPerformPreviewActionForMenuWith c: UIContextMenuConfiguration,
                                animator: any UIContextMenuInteractionCommitAnimating) {
        guard let i = tile(of: c)?.key.photo else { return }
        // The system grows the menu's picture into the page, at once: its completion comes a second after the menu has gone.
        animator.preferredCommitStyle = .pop
        animator.addAnimations { [weak self] in self?.activate(i) }
    }
}
