//
//  UIView+PositionSnapshot.swift
//  AltStore
//

@preconcurrency import UIKit

@MainActor
struct ViewPositionSnapshot
{
    private var entries = [(view: UIView, center: CGPoint)]()
    
    init(roots: [UIView])
    {
        for root in roots
        {
            self.collect(root)
        }
    }
    
    private mutating func collect(_ view: UIView)
    {
        self.entries.append((view, view.center))
        
        for subview in view.subviews
        {
            self.collect(subview)
        }
    }
    
    func animateToCurrent(label: String, duration: TimeInterval = 0.35)
    {
        var moved = [(view: UIView, final: CGAffineTransform)]()
        
        for (view, oldCenter) in self.entries where view.window != nil
        {
            let dx = oldCenter.x - view.center.x
            let dy = oldCenter.y - view.center.y
            guard abs(dx) > 0.5 || abs(dy) > 0.5, abs(dx) < 4000, abs(dy) < 4000 else { continue }
            
            let final = view.transform
            view.transform = final.concatenating(CGAffineTransform(translationX: dx, y: dy))
            moved.append((view, final))
        }
        
        let maxDx = moved.map { abs($0.view.transform.tx) }.max() ?? 0
        debugLog("[SidebarAnimation] \(label): tracked \(self.entries.count) views, \(moved.count) moved, largest slide \(Int(maxDx)) pt")
        guard !moved.isEmpty else { return }
        
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
            for (view, final) in moved
            {
                view.transform = final
            }
        }
    }
}

extension UICollectionView
{
    /// Visible cells plus visible headers and footers.
    var visibleLayoutRoots: [UIView]
    {
        return self.visibleCells
            + self.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader)
            + self.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionFooter)
    }
}

extension UITableView
{
    /// Visible cells plus table header/footer and the section headers and footers.
    var visibleLayoutRoots: [UIView]
    {
        var roots: [UIView] = self.visibleCells
        
        if let header = self.tableHeaderView { roots.append(header) }
        if let footer = self.tableFooterView { roots.append(footer) }
        
        for section in 0 ..< self.numberOfSections
        {
            if let header = self.headerView(forSection: section) { roots.append(header) }
            if let footer = self.footerView(forSection: section) { roots.append(footer) }
        }
        
        return roots
    }
}
