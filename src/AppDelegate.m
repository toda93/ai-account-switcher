//
//  AppDelegate.m
//  AntigravitySwitcher
//

#import "AppDelegate.h"
#import "SwitcherController.h"

@interface AppDelegate ()
@property (nonatomic, strong) NSTimer *autoCheckTimer;
@property (nonatomic, strong) NSWindowController *detachedWindowController;
@property (nonatomic, strong) NSMenuItem *currentAccountMenuItem;
@property (nonatomic, strong) NSMenuItem *ideStatusMenuItem;
@property (nonatomic, strong) NSDate *lastAutoCheckDate;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    // 1. Setup Status Bar Item
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSStatusBarButton *button = self.statusItem.button;
    if (button) {
        button.title = @" AI";
        if (@available(macOS 11.0, *)) {
            NSImage *symbol = [NSImage imageWithSystemSymbolName:@"person.2.circle" accessibilityDescription:@"AI Account Switcher"];
            if (symbol) {
                [symbol setTemplate:YES];
                button.image = symbol;
                button.imagePosition = NSImageLeft;
                button.title = @" AI";
            }
        }
        button.target = self;
        button.action = @selector(statusItemClicked:);
        [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
    }

    // 2. Setup Controller Event Forwarding
    __weak typeof(self) weakSelf = self;
    [SwitcherController sharedController].eventHandler = ^(NSString *eventName, NSDictionary *data) {
        [weakSelf emitEventToWeb:eventName data:data];
        if ([eventName isEqualToString:@"accountsChanged"] || [eventName isEqualToString:@"oauthFinished"]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf rebuildQuickMenu];
            });
        }
    };

    // 3. Setup Menus & WebView
    [self setupMainMenu];
    [self setupQuickMenu];
    [self setupWebViewAndPopover];

    // Restore LAN Sync / Cloudflare Tunnel if previously enabled
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [[SwitcherController sharedController] restoreSavedSyncServices];
    });

    // 4. Periodic Auto-Check Quota & Auto-Import Timer (every 15s)
    self.autoCheckTimer = [NSTimer scheduledTimerWithTimeInterval:15.0
                                                            target:self
                                                          selector:@selector(checkAutoQuotaTick)
                                                          userInfo:nil
                                                           repeats:YES];
}

- (void)setupMainMenu {
    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"MainMenu"];

    NSMenuItem *appMenuItem = [[NSMenuItem alloc] initWithTitle:@"AntigravitySwitcher" action:nil keyEquivalent:@""];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"AntigravitySwitcher"];
    [appMenu addItemWithTitle:@"Hide Antigravity Switcher" action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Quit Antigravity Switcher" action:@selector(quitApp) keyEquivalent:@"q"];
    [appMenuItem setSubmenu:appMenu];
    [mainMenu addItem:appMenuItem];

    NSMenuItem *editMenuItem = [[NSMenuItem alloc] initWithTitle:@"Edit" action:nil keyEquivalent:@""];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenuItem setSubmenu:editMenu];
    [mainMenu addItem:editMenuItem];

    [NSApp setMainMenu:mainMenu];
}

- (void)setupQuickMenu {
    self.quickMenu = [[NSMenu alloc] initWithTitle:@"AntigravitySwitcher"];
    [self rebuildQuickMenu];
}

- (void)rebuildQuickMenu {
    [self.quickMenu removeAllItems];
    NSDictionary *res = [[SwitcherController sharedController] listAccounts];
    NSArray *accounts = res[@"accounts"];
    NSString *currentId = res[@"current_account_id"];
    BOOL ideRunning = [res[@"ide_running"] boolValue];

    NSString *activeEmail = @"None";
    for (NSDictionary *acc in accounts) {
        if ([acc[@"id"] isEqual:currentId]) {
            activeEmail = acc[@"email"] ?: @"Unknown";
            break;
        }
    }

    NSMenuItem *headerItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"Active: %@", activeEmail] action:nil keyEquivalent:@""];
    [headerItem setEnabled:NO];
    [self.quickMenu addItem:headerItem];

    NSMenuItem *ideItem = [[NSMenuItem alloc] initWithTitle:(ideRunning ? @"Antigravity: Running" : @"Antigravity: Stopped") action:nil keyEquivalent:@""];
    [ideItem setEnabled:NO];
    [self.quickMenu addItem:ideItem];

    if (accounts.count > 0) {
        [self.quickMenu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *switchHeader = [[NSMenuItem alloc] initWithTitle:@"Quick Switch" action:nil keyEquivalent:@""];
        [switchHeader setEnabled:NO];
        [self.quickMenu addItem:switchHeader];

        for (NSDictionary *acc in accounts) {
            NSString *email = acc[@"email"] ?: @"";
            NSString *label = acc[@"label"];
            NSString *title = (label && ![label isKindOfClass:[NSNull class]] && label.length > 0)
                ? [NSString stringWithFormat:@"%@ (%@)", email, label]
                : email;
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(quickSwitchAccount:) keyEquivalent:@""];
            item.target = self;
            item.representedObject = acc[@"id"];
            if ([acc[@"id"] isEqual:currentId]) {
                item.state = NSControlStateValueOn;
            }
            [self.quickMenu addItem:item];
        }
    }

    [self.quickMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *openWinItem = [[NSMenuItem alloc] initWithTitle:@"Open Window" action:@selector(openDetachedWindow) keyEquivalent:@"o"];
    openWinItem.target = self;
    [self.quickMenu addItem:openWinItem];

    NSMenuItem *refreshAllItem = [[NSMenuItem alloc] initWithTitle:@"Refresh All Quota" action:@selector(quickRefreshAll) keyEquivalent:@"r"];
    refreshAllItem.target = self;
    [self.quickMenu addItem:refreshAllItem];

    NSMenuItem *reloadUiItem = [[NSMenuItem alloc] initWithTitle:@"Reload UI" action:@selector(recreateWebView) keyEquivalent:@""];
    reloadUiItem.target = self;
    [self.quickMenu addItem:reloadUiItem];

    [self.quickMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit Antigravity Switcher" action:@selector(quitApp) keyEquivalent:@"q"];
    quitItem.target = self;
    [self.quickMenu addItem:quitItem];
}

- (WKWebView *)buildConfiguredWebView {
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    [config.userContentController addScriptMessageHandler:self name:@"antigravityBridge"];
    [config.preferences setValue:@YES forKey:@"developerExtrasEnabled"];

    WKWebView *wv = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 480, 620) configuration:config];
    wv.navigationDelegate = self;
    wv.UIDelegate = self;
    wv.wantsLayer = YES;
    wv.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    return wv;
}

- (void)recreateWebView {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.webView) {
            [self.webView.configuration.userContentController removeScriptMessageHandlerForName:@"antigravityBridge"];
            self.webView.navigationDelegate = nil;
            self.webView.UIDelegate = nil;
        }
        self.webView = [self buildConfiguredWebView];
        if (self.detachedWindowController && self.detachedWindowController.window.isVisible) {
            self.detachedWindowController.window.contentView = self.webView;
        } else if (self.popover && self.popover.contentViewController) {
            self.popover.contentViewController.view = self.webView;
        }
        [self loadBundledWebUI];
    });
}

- (void)setupWebViewAndPopover {
    self.webView = [self buildConfiguredWebView];
    [self loadBundledWebUI];

    NSViewController *vc = [[NSViewController alloc] init];
    vc.view = self.webView;

    self.popover = [[NSPopover alloc] init];
    self.popover.contentSize = NSMakeSize(480, 620);
    self.popover.behavior = NSPopoverBehaviorTransient;
    self.popover.animates = YES;
    self.popover.contentViewController = vc;
}

- (void)loadBundledWebUI {
    NSString *webPath = [[NSBundle mainBundle].resourcePath stringByAppendingPathComponent:@"web"];
    NSString *indexPath = [webPath stringByAppendingPathComponent:@"index.html"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:indexPath]) {
        NSString *cwd = [[NSFileManager defaultManager] currentDirectoryPath];
        webPath = [cwd stringByAppendingPathComponent:@"web"];
        indexPath = [webPath stringByAppendingPathComponent:@"index.html"];
    }
    NSURL *indexURL = [NSURL fileURLWithPath:indexPath];
    NSURL *webDirURL = [NSURL fileURLWithPath:webPath];
    [self.webView loadFileURL:indexURL allowingReadAccessToURL:webDirURL];
}

- (void)statusItemClicked:(id)sender {
    NSEvent *event = [NSApp currentEvent];
    if (event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl)) {
        [self rebuildQuickMenu];
        self.statusItem.menu = self.quickMenu;
        [self.statusItem.button performClick:nil];
        self.statusItem.menu = nil;
    } else {
        [self togglePopover:sender];
    }
}

- (void)togglePopover:(id)sender {
    if (self.detachedWindowController && self.detachedWindowController.window.isVisible) {
        [self.detachedWindowController.window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        return;
    }
    if (self.popover.isShown) {
        [self.popover performClose:sender];
    } else {
        NSStatusBarButton *button = self.statusItem.button;
        if (button) {
            [self.popover showRelativeToRect:button.bounds ofView:button preferredEdge:NSRectEdgeMinY];
            [NSApp activateIgnoringOtherApps:YES];
        }
        [self emitEventToWeb:@"popoverOpened" data:@{}];
        // Health-check WebContent process in case macOS Jetsam killed it under memory pressure
        __weak typeof(self) weakSelf = self;
        [self.webView evaluateJavaScript:@"!!(document.body && document.body.children.length)"
                       completionHandler:^(id result, NSError *error) {
            if (error || ![result boolValue]) {
                [weakSelf recreateWebView];
            }
        }];
    }
}

- (void)showDashboard {
    if (self.detachedWindowController && self.detachedWindowController.window.isVisible) {
        [self.detachedWindowController.window makeKeyAndOrderFront:nil];
    } else if (!self.popover.isShown && self.statusItem.button) {
        [self.popover showRelativeToRect:self.statusItem.button.bounds ofView:self.statusItem.button preferredEdge:NSRectEdgeMinY];
    }
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)openDetachedWindow {
    if (self.popover.isShown) {
        [self.popover performClose:nil];
    }

    if (!self.detachedWindowController) {
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 960, 680)
                                                       styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable)
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        window.title = @"AI Account Switcher";
        [window setMinSize:NSMakeSize(520, 520)];
        [window center];
        window.releasedWhenClosed = NO;

        [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification
                                                          object:window
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            if (self.popover.contentViewController && self.webView) {
                self.popover.contentViewController.view = self.webView;
            }
        }];

        self.detachedWindowController = [[NSWindowController alloc] initWithWindow:window];
    }

    self.detachedWindowController.window.contentView = self.webView;
    [self.detachedWindowController showWindow:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self emitEventToWeb:@"popoverOpened" data:@{}];
}

- (void)quickSwitchAccount:(NSMenuItem *)sender {
    NSString *accountId = sender.representedObject;
    if (!accountId) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [[SwitcherController sharedController] switchToAccount:accountId];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self rebuildQuickMenu];
            [self emitEventToWeb:@"accountsChanged" data:@{}];
        });
    });
}

- (void)quickRefreshAll {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [[SwitcherController sharedController] refreshAllAccounts];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self emitEventToWeb:@"accountsChanged" data:@{}];
        });
    });
}

- (void)checkAutoQuotaTick {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if ([[SwitcherController sharedController] autoImportIfNewSession]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self rebuildQuickMenu];
                [self emitEventToWeb:@"accountsChanged" data:@{}];
            });
        }
    });

    NSDictionary *settings = [[SwitcherController sharedController] getSettings];
    if (![settings[@"auto_check_quota"] boolValue]) return;

    NSInteger intervalMinutes = [settings[@"auto_check_interval_minutes"] integerValue];
    if (intervalMinutes < 1) intervalMinutes = 1;

    if (!self.lastAutoCheckDate || [[NSDate date] timeIntervalSinceDate:self.lastAutoCheckDate] >= intervalMinutes * 60.0) {
        self.lastAutoCheckDate = [NSDate date];
        [self quickRefreshAll];
    }
}

- (void)quitApp {
    [[SwitcherController sharedController] stopCloudflareTunnel];
    [NSApp terminate:nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [[SwitcherController sharedController] stopCloudflareTunnel];
}

#pragma mark - WKScriptMessageHandler

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.name isEqualToString:@"antigravityBridge"] || ![message.body isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSDictionary *body = (NSDictionary *)message.body;
    NSString *action = body[@"action"];
    NSString *callId = body[@"callId"];
    if (!action || !callId) return;

    if ([action isEqualToString:@"detachWindow"]) {
        [self openDetachedWindow];
        [self sendResponseToWeb:callId data:@{@"success": @YES}];
        return;
    }

    if ([action isEqualToString:@"reloadWebView"]) {
        [self.webView reloadFromOrigin];
        [self sendResponseToWeb:callId data:@{@"success": @YES}];
        return;
    }

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        SwitcherController *ctrl = [SwitcherController sharedController];
        NSDictionary *result = @{@"success": @NO, @"error": @"Unknown action"};

        if ([action isEqualToString:@"listAccounts"]) {
            result = [ctrl listAccounts];
        } else if ([action isEqualToString:@"importCurrentSession"]) {
            result = [ctrl importCurrentSession];
        } else if ([action isEqualToString:@"refreshAccount"]) {
            result = [ctrl refreshAccount:body[@"accountId"] ?: @""];
        } else if ([action isEqualToString:@"refreshAllAccounts"]) {
            result = [ctrl refreshAllAccounts];
        } else if ([action isEqualToString:@"switchAccount"]) {
            result = [ctrl switchToAccount:body[@"accountId"] ?: @""];
        } else if ([action isEqualToString:@"deleteAccount"]) {
            result = [ctrl deleteAccount:body[@"accountId"] ?: @""];
        } else if ([action isEqualToString:@"updateAccountMeta"]) {
            NSInteger prio = body[@"priority"] ? [body[@"priority"] integerValue] : 3;
            result = [ctrl updateAccountMeta:body[@"accountId"] ?: @""
                                       label:body[@"label"]
                                 isProtected:[body[@"protected"] boolValue]
                                    priority:prio
                                tierOverride:body[@"tierOverride"]];
        } else if ([action isEqualToString:@"relaunchAntigravity"]) {
            result = [ctrl relaunchAntigravity];
        } else if ([action isEqualToString:@"smartSwitch"]) {
            result = [ctrl smartSwitch];
        } else if ([action isEqualToString:@"getSettings"]) {
            result = [ctrl getSettings];
        } else if ([action isEqualToString:@"saveSettings"]) {
            result = [ctrl saveSettings:body[@"settings"] ?: @{}];
        } else if ([action isEqualToString:@"openExternalUrl"]) {
            result = [ctrl openExternalUrl:body[@"url"] ?: @""];
        } else if ([action isEqualToString:@"openAppSupportFolder"]) {
            result = [ctrl openAppSupportFolder];
        } else if ([action isEqualToString:@"getLanSyncStatus"]) {
            result = [ctrl getLanSyncStatus];
        } else if ([action isEqualToString:@"setLanSyncEnabled"]) {
            result = [ctrl setLanSyncEnabled:[body[@"enabled"] boolValue]
                                        port:[body[@"port"] integerValue]
                               regeneratePin:[body[@"regeneratePin"] boolValue]];
        } else if ([action isEqualToString:@"setCloudflareTunnelEnabled"]) {
            result = [ctrl setCloudflareTunnelEnabled:[body[@"enabled"] boolValue]];
        } else if ([action isEqualToString:@"loginCloudflare"]) {
            result = [ctrl loginCloudflare];
        } else if ([action isEqualToString:@"syncFromLanPeer"]) {
            result = [ctrl syncFromLanPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @""];
        } else if ([action isEqualToString:@"updateAppFromLanPeer"]) {
            result = [ctrl updateAppFromLanPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @""];
        } else if ([action isEqualToString:@"checkGitHubUpdate"]) {
            result = [ctrl checkGitHubUpdate];
        } else if ([action isEqualToString:@"updateAppFromGitHub"]) {
            result = [ctrl updateAppFromGitHub:body[@"repo"] ?: @""];
        } else if ([action isEqualToString:@"listLocalSkills"]) {
            result = [ctrl listLocalSkills];
        } else if ([action isEqualToString:@"openSkillsFolder"]) {
            result = [ctrl openSkillsFolder:body[@"skillName"] ?: @""];
        } else if ([action isEqualToString:@"compareSkillsWithPeer"]) {
            result = [ctrl compareSkillsWithPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @""];
        } else if ([action isEqualToString:@"applySkillsSyncWithPeer"]) {
            NSDictionary *resolutions = [body[@"resolutions"] isKindOfClass:[NSDictionary class]] ? body[@"resolutions"] : @{};
            result = [ctrl applySkillsSyncWithPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @"" resolutions:resolutions];
        } else if ([action isEqualToString:@"listChatGPTAccounts"]) {
            result = [ctrl listChatGPTAccounts];
        } else if ([action isEqualToString:@"importCurrentChatGPTSession"]) {
            result = [ctrl importCurrentChatGPTSession];
        } else if ([action isEqualToString:@"prepareNewChatGPTLogin"]) {
            result = [ctrl prepareNewChatGPTLogin];
        } else if ([action isEqualToString:@"refreshChatGPTAccount"]) {
            result = [ctrl refreshChatGPTAccount:body[@"accountId"] ?: @""];
        } else if ([action isEqualToString:@"refreshAllChatGPTAccounts"]) {
            result = [ctrl refreshAllChatGPTAccounts];
        } else if ([action isEqualToString:@"switchChatGPTAccount"]) {
            result = [ctrl switchToChatGPTAccount:body[@"accountId"] ?: @""];
        } else if ([action isEqualToString:@"deleteChatGPTAccount"]) {
            result = [ctrl deleteChatGPTAccount:body[@"accountId"] ?: @""];
        } else if ([action isEqualToString:@"updateChatGPTAccountMeta"]) {
            result = [ctrl updateChatGPTAccountMeta:body[@"accountId"] ?: @""
                                              label:body[@"label"]
                                        isProtected:[body[@"protected"] boolValue]];
        } else if ([action isEqualToString:@"relaunchChatGPT"]) {
            result = [ctrl relaunchChatGPT];
        } else if ([action isEqualToString:@"syncChatGPTFromLanPeer"]) {
            result = [ctrl syncChatGPTFromLanPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @""];
        } else if ([action isEqualToString:@"listLocalChatGPTSkills"]) {
            result = [ctrl listLocalChatGPTSkills];
        } else if ([action isEqualToString:@"openChatGPTSkillsFolder"]) {
            result = [ctrl openChatGPTSkillsFolder:body[@"skillName"] ?: @""];
        } else if ([action isEqualToString:@"compareChatGPTSkillsWithPeer"]) {
            result = [ctrl compareChatGPTSkillsWithPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @""];
        } else if ([action isEqualToString:@"applyChatGPTSkillsSyncWithPeer"]) {
            NSDictionary *resolutions = [body[@"resolutions"] isKindOfClass:[NSDictionary class]] ? body[@"resolutions"] : @{};
            result = [ctrl applyChatGPTSkillsSyncWithPeer:body[@"host"] ?: @"" pin:body[@"pin"] ?: @"" resolutions:resolutions];
        }

        [self sendResponseToWeb:callId data:result];
    });
}

- (NSString *)safeJsonStringFromObject:(NSDictionary *)data {
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:data ?: @{} options:0 error:nil];
    NSMutableString *jsonString = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding].mutableCopy ?: [@"{}" mutableCopy];
    [jsonString replaceOccurrencesOfString:@"\u2028" withString:@"\\u2028" options:0 range:NSMakeRange(0, jsonString.length)];
    [jsonString replaceOccurrencesOfString:@"\u2029" withString:@"\\u2029" options:0 range:NSMakeRange(0, jsonString.length)];
    return jsonString;
}

- (void)sendResponseToWeb:(NSString *)callId data:(NSDictionary *)data {
    NSString *jsonString = [self safeJsonStringFromObject:data];
    NSString *js = [NSString stringWithFormat:@"window.__onAntigravityResponse && window.__onAntigravityResponse('%@', %@);", callId, jsonString];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.webView evaluateJavaScript:js completionHandler:^(id result, NSError *error) {
            if (error) {
                NSLog(@"JS bridge eval error for %@: %@", callId, error);
                NSString *fallback = [NSString stringWithFormat:@"window.__onAntigravityResponse && window.__onAntigravityResponse('%@', {\"success\":false,\"error\":\"JS bridge error\"});", callId];
                [self.webView evaluateJavaScript:fallback completionHandler:nil];
            }
        }];
    });
}

- (void)emitEventToWeb:(NSString *)eventName data:(NSDictionary *)data {
    NSString *jsonString = [self safeJsonStringFromObject:data];
    NSString *js = [NSString stringWithFormat:@"window.__onAntigravityEvent && window.__onAntigravityEvent('%@', %@);", eventName, jsonString];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.webView evaluateJavaScript:js completionHandler:nil];
    });
}

#pragma mark - WKNavigationDelegate

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self recreateWebView];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    NSLog(@"WebView provisional navigation failed: %@", error);
}

#pragma mark - WKUIDelegate

- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"AI Account Switcher";
    alert.informativeText = message;
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
    completionHandler();
}

@end
