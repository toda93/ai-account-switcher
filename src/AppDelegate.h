//
//  AppDelegate.h
//  AntigravitySwitcher
//

#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

@interface AppDelegate : NSObject <NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate>

@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) NSMenu *quickMenu;

- (void)togglePopover:(id)sender;
- (void)showDashboard;
- (void)emitEventToWeb:(NSString *)eventName data:(NSDictionary *)data;

@end
