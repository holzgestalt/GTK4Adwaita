#pragma once
#import <AppKit/AppKit.h>
// The GTK4Adwaita SDK supplies the part of WebKit's API that embedded web
// views use.  With WebKitGTK the view shows the page; without it, it offers
// to open the page in the browser.

@class WKWebView;

extern NSString * const WKErrorDomain;

typedef NS_ENUM(NSInteger, WKErrorCode) {
    WKErrorUnknown = 1,
    WKErrorWebContentProcessTerminated = 2,
    WKErrorWebViewInvalidated = 3,
    WKErrorJavaScriptExceptionOccurred = 4,
    WKErrorJavaScriptResultTypeIsUnsupported = 5,
};

/** Identifies one page load; passed to the navigation delegate. */
@interface WKNavigation : NSObject
@end

typedef NS_ENUM(NSInteger, WKNavigationType) {
    WKNavigationTypeLinkActivated,
    WKNavigationTypeFormSubmitted,
    WKNavigationTypeBackForward,
    WKNavigationTypeReload,
    WKNavigationTypeFormResubmitted,
    WKNavigationTypeOther = -1,
};

typedef NS_ENUM(NSInteger, WKNavigationActionPolicy) {
    WKNavigationActionPolicyCancel,
    WKNavigationActionPolicyAllow,
};

// What a page asks to load, for the navigation delegate to decide on.
@interface WKNavigationAction : NSObject
@property (nonatomic, readonly, copy) NSURLRequest *request;
@property (nonatomic, readonly) WKNavigationType navigationType;
@end

typedef NS_ENUM(NSInteger, WKUserScriptInjectionTime) {
    WKUserScriptInjectionTimeAtDocumentStart,
    WKUserScriptInjectionTimeAtDocumentEnd,
};

@interface WKUserScript : NSObject <NSCopying>
- (instancetype)initWithSource:(NSString *)source
                 injectionTime:(WKUserScriptInjectionTime)injectionTime
              forMainFrameOnly:(BOOL)forMainFrameOnly;
@property (nonatomic, readonly, copy) NSString *source;
@property (nonatomic, readonly) WKUserScriptInjectionTime injectionTime;
@property (nonatomic, readonly, getter=isForMainFrameOnly) BOOL forMainFrameOnly;
@end

@class WKUserContentController;

// A message a page sent with window.webkit.messageHandlers.<name>.postMessage().
@interface WKScriptMessage : NSObject
@property (nonatomic, readonly) id body;
@property (nonatomic, readonly, weak) WKWebView *webView;
@property (nonatomic, readonly, copy) NSString *name;
@end

@protocol WKScriptMessageHandler <NSObject>
- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message;
@end

// The scripts the app adds to its pages and the handlers of their messages.
// With WebKitGTK, the pages run the scripts and send their messages to the
// handlers.
@interface WKUserContentController : NSObject
@property (nonatomic, readonly, copy) NSArray<WKUserScript *> *userScripts;
- (void)addUserScript:(WKUserScript *)userScript;
- (void)removeAllUserScripts;
- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)scriptMessageHandler name:(NSString *)name;
- (void)removeScriptMessageHandlerForName:(NSString *)name;
- (void)removeAllScriptMessageHandlers;
@end

@interface WKPreferences : NSObject
/** Whether the page's own scripts run.  As on macOS, scripts passed to
 * -evaluateJavaScript:completionHandler: run either way.  Default: YES. */
@property (nonatomic) BOOL javaScriptEnabled;
@end

@interface WKWebViewConfiguration : NSObject <NSCopying>
@property (nonatomic, strong) WKPreferences *preferences;
@property (nonatomic, strong) WKUserContentController *userContentController;
@end

@protocol WKNavigationDelegate <NSObject>
@optional
- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation;
- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation;
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation;
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error;
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error;
// Not asked yet: pages load what they link to.
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler;
@end

@interface WKWebView : NSView
- (instancetype)initWithFrame:(NSRect)frame configuration:(WKWebViewConfiguration *)configuration;

/** The view's configuration.  Changing its preferences changes the view. */
@property (nonatomic, readonly, copy) WKWebViewConfiguration *configuration;
@property (nonatomic, weak) id<WKNavigationDelegate> navigationDelegate;
/** The address of the page shown, or of the request being loaded. */
@property (nonatomic, readonly, copy) NSURL *URL;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, getter=isLoading) BOOL loading;

- (WKNavigation *)loadHTMLString:(NSString *)string baseURL:(NSURL *)baseURL;
- (WKNavigation *)loadRequest:(NSURLRequest *)request;

/** Runs script in the page and calls completionHandler on the main thread
 * with its result: an NSString, NSNumber, NSArray, NSDictionary or nil.
 * Without WebKitGTK it fails with WKErrorUnknown. */
- (void)evaluateJavaScript:(NSString *)javaScriptString
         completionHandler:(void (^)(id result, NSError *error))completionHandler;
- (void)stopLoading;
@end
