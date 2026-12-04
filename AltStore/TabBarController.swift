//
//  TabBarController.swift
//  AltStore
//
//  Created by Riley Testut on 9/19/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit

extension TabBarController
{
    private enum Tab: Int, CaseIterable
    {
        case news
        case sources
        case browse
        case myApps
        case settings
        
        var identifier: String
        {
            switch self
            {
            case .news: return "news"
            case .sources: return "sources"
            case .browse: return "browse"
            case .myApps: return "myApps"
            case .settings: return "settings"
            }
        }
    }
}

final class TabBarController: UITabBarController
{
    private var initialSegue: (identifier: String, sender: Any?)?
    
    private var _viewDidAppear = false
    
    private var sourcesViewController: SourcesViewController!
    
    required init?(coder aDecoder: NSCoder)
    {
        super.init(coder: aDecoder)
        
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.importApp(_:)), name: AppDelegate.importAppDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.presentSources(_:)), name: AppDelegate.addSourceDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.openErrorLog(_:)), name: ToastView.openErrorLogNotification, object: nil)
    }
    
    override func viewDidLoad() 
    {
        super.viewDidLoad()
        debugLog("[TabBarController] viewDidLoad()")
        
        let browseNavigationController = self.viewControllers![Tab.browse.rawValue] as! UINavigationController
        browseNavigationController.tabBarItem.image = UIImage(systemName: "bag")
        
        let sourcesNavigationController = self.viewControllers![Tab.sources.rawValue] as! UINavigationController
        self.sourcesViewController = sourcesNavigationController.viewControllers.first as? SourcesViewController
        
        self.configureSidebarIfNeeded()
    }
    
    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        debugLog("[TabBarController] viewDidAppear() — TabBarController is now visible")
        
        _viewDidAppear = true
        
        if let (identifier, sender) = self.initialSegue
        {
            self.initialSegue = nil
            self.performSegue(withIdentifier: identifier, sender: sender)
        }
    }
    
    override func performSegue(withIdentifier identifier: String, sender: Any?)
    {
        guard _viewDidAppear else {
            self.initialSegue = (identifier, sender)
            return
        }
        
        super.performSegue(withIdentifier: identifier, sender: sender)
    }
}

extension TabBarController
{
    @objc func presentSources(_ sender: Any)
    {
        if let presentedViewController = self.presentedViewController
        {
            presentedViewController.dismiss(animated: true) {
                self.presentSources(sender)
            }
            
            return
        }
                
        if let notification = (sender as? Notification), let sourceURL = notification.userInfo?[AppDelegate.addSourceDeepLinkURLKey] as? URL
        {
            self.sourcesViewController?.deepLinkSourceURL = sourceURL
        }
        
        self.select(.sources)
    }
}

private extension TabBarController
{
    @objc func importApp(_ notification: Notification)
    {
        self.select(.myApps)
    }

    @objc func openErrorLog(_ notification: Notification)
    {
        self.select(.settings)
    }
    
    /// iPad on iOS 18+: rebuild the storyboard tabs as `UITab`s so the system offers the sidebar.
    /// The existing navigation controllers are reused as-is, so deep links and per-tab state keep working.
    /// iPhone and iPad on iOS 17 and earlier keep the regular tab bar.
    func configureSidebarIfNeeded()
    {
        #if os(iOS)
        guard #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad,
              let navigationControllers = self.viewControllers, navigationControllers.count == Tab.allCases.count
        else { return }
        
        let tabs = Tab.allCases.map { tab -> UITab in
            let viewController = navigationControllers[tab.rawValue]
            return UITab(title: viewController.tabBarItem.title ?? viewController.title ?? "",
                         image: viewController.tabBarItem.image,
                         identifier: tab.identifier) { _ in viewController }
        }
        
        self.mode = .tabSidebar
        self.tabs = tabs
        self.selectedTab = tabs[Tab.news.rawValue]
        #endif
    }
    
    /// Identity-based selection when `UITab`s are in use (indices are not stable with the sidebar), index-based otherwise.
    private func select(_ tab: Tab)
    {
        #if os(iOS)
        if #available(iOS 18.0, *), self.sidebarTabsActive,
           let match = self.tabs.first(where: { $0.identifier == tab.identifier })
        {
            self.selectedTab = match
            return
        }
        #endif
        
        self.selectedIndex = tab.rawValue
    }
    
    var sidebarTabsActive: Bool
    {
        #if os(iOS)
        if #available(iOS 18.0, *)
        {
            return UIDevice.current.userInterfaceIdiom == .pad && !self.tabs.isEmpty
        }
        #endif
        return false
    }
}
