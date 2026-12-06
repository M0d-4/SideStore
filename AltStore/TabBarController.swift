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
    private var badgeObservations = [NSKeyValueObservation]()
    private var sidebarTabsByIdentifier = [String: AnyObject]()
    private var rootNavigationControllers = [UINavigationController]()
    private var lastSidebarShowing: Bool?
    private var sidebarOpenedAtLaunch = false
    private var originalTitleModes = [ObjectIdentifier: UINavigationItem.LargeTitleDisplayMode]()
    
    /// Experimental: the system only lets users drag-reorder sidebar rows that live inside a `UITabGroup`
    /// with `allowsReordering`. The cost is that the tab bar layout then shows one "SideStore" tab (with a menu)
    /// plus Settings, instead of five tabs. Set to false to go back to five flat tabs.
    private static let usesSidebarTabGroup = true
    private static let usesUITabs = true
    
    /// Bisecting the floating tab bar's selector glitch: set to false to stop touching the title modes entirely.
    private static let centersTitlesInSidebar = true
    private static let tabGroupCrashedKey = "SideStore.tabGroupCrashed"
    private static let tabGroupAttemptKey = "SideStore.tabGroupAttemptInProgress"
    private static let tabGroupNoticeKey = "SideStore.tabGroupNoticePending"
    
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
    
    override func viewWillAppear(_ animated: Bool)
    {
        super.viewWillAppear(animated)
        self.showSidebarOnLaunchIfPossible()
    }
    
    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        self.updateTitleCentering()
    }
    
    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        debugLog("[TabBarController] viewDidAppear() — TabBarController is now visible")
        
        _viewDidAppear = true
        
        self.showSidebarOnLaunchIfPossible()
        
        if UserDefaults.standard.bool(forKey: Self.tabGroupNoticeKey), self.presentedViewController == nil
        {
            UserDefaults.standard.set(false, forKey: Self.tabGroupNoticeKey)
            
            let alert = UIAlertController(title: "Sidebar tab group disabled",
                                          message: "Building the grouped sidebar crashed SideStore on the last launch, so it was switched off and flat tabs are used. Drag-to-reorder in the sidebar is unavailable.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            self.present(alert, animated: true)
        }
        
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
        guard Self.usesUITabs, #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad,
              let navigationControllers = self.viewControllers, navigationControllers.count == Tab.allCases.count
        else { return }
        
        // Asset icons and the SF Symbol used for Browse have different intrinsic sizes, which indents that row's label.
        // Redraw every icon into one canvas so the sidebar rows line up.
        let iconSize = CGSize(width: 24, height: 24)
        
        let tabs = Tab.allCases.map { tab -> UITab in
            let viewController = navigationControllers[tab.rawValue]
            return UITab(title: viewController.tabBarItem.title ?? viewController.title ?? "",
                         image: Self.normalizedIcon(viewController.tabBarItem.image, size: iconSize),
                         identifier: tab.identifier) { _ in viewController }
        }
        
        // Let users hide tabs from "Edit" in the sidebar or the tab bar. Settings stays, so it can't be locked out of.
        for tab in Tab.allCases
        {
            tabs[tab.rawValue].allowsHiding = (tab != .settings)
        }
        
        self.rootNavigationControllers = navigationControllers.compactMap { $0 as? UINavigationController }
        for tab in tabs { self.sidebarTabsByIdentifier[tab.identifier] = tab }
        
        self.mode = .tabSidebar
        self.customizationIdentifier = "SideStore.MainTabs"
        
        // An attempt flag that is still set means the previous launch died while building the grouped tabs.
        // This does not depend on any exception handler, so it also works when another one is installed.
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Self.tabGroupAttemptKey)
        {
            defaults.set(true, forKey: Self.tabGroupCrashedKey)
            defaults.set(true, forKey: Self.tabGroupNoticeKey)
            defaults.set(false, forKey: Self.tabGroupAttemptKey)
        }
        
        if Self.usesSidebarTabGroup, !defaults.bool(forKey: Self.tabGroupCrashedKey)
        {
            defaults.set(true, forKey: Self.tabGroupAttemptKey)
            defaults.synchronize()
            
            let reorderable = Tab.allCases.filter { $0 != .settings }.map { tabs[$0.rawValue] }
            let group = UITabGroup(title: "SideStore",
                                   image: UIImage(systemName: "square.grid.2x2"),
                                   identifier: "group.main",
                                   children: reorderable)
            group.allowsReordering = true
            group.selectedChild = tabs[Tab.news.rawValue]
            self.sidebarTabsByIdentifier[group.identifier] = group
            self.tabs = [group, tabs[Tab.settings.rawValue]]
            
            defaults.set(false, forKey: Self.tabGroupAttemptKey)
        }
        else
        {
            self.tabs = tabs
        }
        
        // The My Apps update badge is set on the navigation controller's tabBarItem, which UITab does not read.
        // Mirror every item's badge onto its UITab so the sidebar and the floating tab bar show it too.
        self.badgeObservations = Tab.allCases.compactMap { tab -> NSKeyValueObservation? in
            let tabBarItem: UITabBarItem? = navigationControllers[tab.rawValue].tabBarItem
            guard let tabBarItem else { return nil }
            
            let uiTab = tabs[tab.rawValue]
            return tabBarItem.observe(\.badgeValue, options: [.initial, .new]) { [weak uiTab] item, _ in
                DispatchQueue.main.async { uiTab?.badgeValue = item.badgeValue }
            }
        }
        self.selectedTab = tabs[Tab.news.rawValue]
        self.showSidebarOnLaunchIfPossible()
        #endif
    }
    
    func showSidebarOnLaunchIfPossible()
    {
        #if os(iOS)
        guard !self.sidebarOpenedAtLaunch, #available(iOS 18.0, *), self.sidebarTabsActive else { return }
        
        UIView.performWithoutAnimation {
            self.sidebar.isHidden = false
            self.view.layoutIfNeeded()
        }
        
        if !self.sidebar.isHidden
        {
            self.sidebarOpenedAtLaunch = true
        }
        #endif
    }
    
    /// Large titles hang at the leading edge, which in the sidebar layout is far from the visible area's center.
    /// Use inline (centered) titles while the sidebar is showing and restore each screen's own mode otherwise.
    func updateTitleCentering()
    {
        guard Self.centersTitlesInSidebar, UIDevice.current.userInterfaceIdiom == .pad, !self.rootNavigationControllers.isEmpty else { return }
        
        let sidebarShowing = (self.selectedViewController?.viewIfLoaded?.safeAreaInsets.left ?? 0) > 50
        
        // Changing the title mode during the tab bar's own layout makes the floating tab bar's selector jump.
        // Apply only on a real change, and on the next run loop turn instead of inside this layout pass.
        guard sidebarShowing != self.lastSidebarShowing else { return }
        self.lastSidebarShowing = sidebarShowing
        
        DispatchQueue.main.async { [weak self] in
            self?.applyTitleModes(sidebarShowing: sidebarShowing)
        }
    }
    
    func applyTitleModes(sidebarShowing: Bool)
    {
        for navigationController in self.rootNavigationControllers
        {
            guard let root = navigationController.viewControllers.first else { continue }
            let key = ObjectIdentifier(root)
            
            if self.originalTitleModes[key] == nil
            {
                self.originalTitleModes[key] = root.navigationItem.largeTitleDisplayMode
            }
            
            let desired: UINavigationItem.LargeTitleDisplayMode = sidebarShowing ? .never : (self.originalTitleModes[key] ?? .automatic)
            if root.navigationItem.largeTitleDisplayMode != desired
            {
                root.navigationItem.largeTitleDisplayMode = desired
            }
        }
    }
    
    static func normalizedIcon(_ image: UIImage?, size: CGSize) -> UIImage?
    {
        guard let image, image.size.width > 0, image.size.height > 0 else { return image }
        
        let scale = min(size.width / image.size.width, size.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (size.width - drawSize.width) / 2, y: (size.height - drawSize.height) / 2)
        
        let format = UIGraphicsImageRendererFormat.preferred()
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let rendered = renderer.image { _ in
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: origin, size: drawSize))
        }
        
        return rendered.withRenderingMode(.alwaysTemplate)
    }
    
    /// Identity-based selection when `UITab`s are in use (indices are not stable with the sidebar), index-based otherwise.
    private func select(_ tab: Tab)
    {
        #if os(iOS)
        if #available(iOS 18.0, *), self.sidebarTabsActive,
           let match = self.sidebarTabsByIdentifier[tab.identifier] as? UITab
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
            return Self.usesUITabs && UIDevice.current.userInterfaceIdiom == .pad && !self.tabs.isEmpty
        }
        #endif
        return false
    }
}
