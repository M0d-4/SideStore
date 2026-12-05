//
//  UIView+ContentMargins.swift
//  AltStore
//

@preconcurrency import UIKit

extension UIView
{
    func applyHorizontalMargins(from reference: UIView)
    {
        self.insetsLayoutMarginsFromSafeArea = false
        self.preservesSuperviewLayoutMargins = false
        self.layoutMargins.left = reference.layoutMargins.left
        self.layoutMargins.right = reference.layoutMargins.right
        
        if let cell = self as? UICollectionViewCell
        {
            cell.contentView.insetsLayoutMarginsFromSafeArea = false
        }
    }
}
