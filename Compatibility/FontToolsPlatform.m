#import "FontToolsPlatform.h"

#import "WebKit/WebKit.h"
#import "../GTK4AdwaitaView.h"

#ifdef GTK4_NATIVE_WEBKIT
#include <webkit/webkit.h>
#endif

NSString * const WKErrorDomain = @"WKErrorDomain";

@implementation WKNavigation
@end

@implementation WKNavigationAction
@end

@implementation WKUserScript
- (instancetype)initWithSource:(NSString *)source
                 injectionTime:(WKUserScriptInjectionTime)injectionTime
              forMainFrameOnly:(BOOL)forMainFrameOnly {
    if ((self = [super init])) {
        _source = [source copy];
        _injectionTime = injectionTime;
        _forMainFrameOnly = forMainFrameOnly;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    return self;	// Immutable.
}
@end

@interface WKScriptMessage ()
@property (nonatomic, readwrite) id body;
@property (nonatomic, readwrite, weak) WKWebView *webView;
@property (nonatomic, readwrite, copy) NSString *name;
@end

@implementation WKScriptMessage
@end

@interface WKWebView ()
- (void)addUserScript:(WKUserScript *)script;
- (void)removeAllUserScripts;
- (void)addScriptMessageHandlerNamed:(NSString *)name;
- (void)removeScriptMessageHandlerNamed:(NSString *)name;
@end

/* The controller keeps its scripts and handlers, and gives them to the
   WebKitGTK view of each web view that uses it, now and when it makes one. */
@interface WKUserContentController ()
- (void)addWebView:(WKWebView *)webView;
- (id<WKScriptMessageHandler>)handlerNamed:(NSString *)name;
@end

@implementation WKUserContentController {
    NSMutableArray<WKUserScript *> *_scripts;
    NSMutableDictionary<NSString *, id<WKScriptMessageHandler>> *_handlers;
    NSHashTable *_webViews;
}

- (instancetype)init {
    if ((self = [super init])) {
        _scripts = [NSMutableArray array];
        _handlers = [NSMutableDictionary dictionary];
        _webViews = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (void)addWebView:(WKWebView *)webView {
    [_webViews addObject:webView];
    for (WKUserScript *script in _scripts) [webView addUserScript:script];
    for (NSString *name in _handlers) [webView addScriptMessageHandlerNamed:name];
}

- (id<WKScriptMessageHandler>)handlerNamed:(NSString *)name {
    return name ? _handlers[name] : nil;
}

- (NSArray<WKUserScript *> *)userScripts {
    return [_scripts copy];
}

- (void)addUserScript:(WKUserScript *)userScript {
    if (!userScript) return;
    [_scripts addObject:userScript];
    for (WKWebView *webView in [_webViews allObjects]) [webView addUserScript:userScript];
}

- (void)removeAllUserScripts {
    [_scripts removeAllObjects];
    for (WKWebView *webView in [_webViews allObjects]) [webView removeAllUserScripts];
}

- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)scriptMessageHandler name:(NSString *)name {
    if (!scriptMessageHandler || !name) return;
    if (_handlers[name]) {
        [NSException raise:NSInvalidArgumentException format:@"There is already a script message handler named %@", name];
    }
    // WebKit keeps its handlers, as here.
    _handlers[name] = scriptMessageHandler;
    for (WKWebView *webView in [_webViews allObjects]) [webView addScriptMessageHandlerNamed:name];
}

- (void)removeScriptMessageHandlerForName:(NSString *)name {
    if (!name || !_handlers[name]) return;
    [_handlers removeObjectForKey:name];
    for (WKWebView *webView in [_webViews allObjects]) [webView removeScriptMessageHandlerNamed:name];
}

- (void)removeAllScriptMessageHandlers {
    for (NSString *name in [_handlers allKeys]) [self removeScriptMessageHandlerForName:name];
}
@end

@interface WKWebView ()
- (void)applyPreferences;
@end

@implementation WKPreferences {
    NSHashTable *_webViews;
}

- (instancetype)init {
    if ((self = [super init])) {
        _javaScriptEnabled = YES;
        _webViews = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (void)addWebView:(WKWebView *)webView {
    [_webViews addObject:webView];
}

- (void)setJavaScriptEnabled:(BOOL)flag {
    _javaScriptEnabled = flag;
    for (WKWebView *webView in [_webViews allObjects]) [webView applyPreferences];
}
@end

@implementation WKWebViewConfiguration
- (instancetype)init {
    if ((self = [super init])) {
        _preferences = [WKPreferences new];
        _userContentController = [WKUserContentController new];
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    WKWebViewConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.preferences = _preferences;
    copy.userContentController = _userContentController;	// Shared, as WebKit's is.
    return copy;
}
@end

@interface WKWebView () <GTK4AdwaitaCustomView>
#ifdef GTK4_NATIVE_WEBKIT
- (void)loadChanged:(WebKitLoadEvent)event;
- (void)loadFailed:(WebKitLoadEvent)event error:(GError *)error;
#else
- (void)openSpecification:(id)sender;
#endif
@end

#ifdef GTK4_NATIVE_WEBKIT
static void loadChanged(WebKitWebView *view, WebKitLoadEvent event, gpointer data) {
    [(__bridge WKWebView *)data loadChanged:event];
}

static gboolean loadFailed(WebKitWebView *view, WebKitLoadEvent event, gchar *uri, GError *error, gpointer data) {
    [(__bridge WKWebView *)data loadFailed:event error:error];
    return FALSE;
}

static NSError *errorFromGError(GError *error, NSInteger code) {
    NSString *message = error && error->message ? @(error->message) : @"The operation failed.";
    return [NSError errorWithDomain:WKErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: message}];
}

static id objectFromJSCValue(JSCValue *value, NSError **error) {
    if (!value || jsc_value_is_undefined(value) || jsc_value_is_null(value)) return nil;
    if (jsc_value_is_boolean(value)) return @((BOOL)jsc_value_to_boolean(value));
    if (jsc_value_is_number(value)) return @(jsc_value_to_double(value));
    if (jsc_value_is_string(value)) {
        char *string = jsc_value_to_string(value);
        NSString *result = string ? @(string) : nil;
        g_free(string);
        return result;
    }
    char *json = jsc_value_to_json(value, 0);
    id result = nil;
    if (json) {
        NSData *data = [NSData dataWithBytes:json length:strlen(json)];
        result = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:NULL];
        g_free(json);
    }
    if (!result && error) {
        *error = [NSError errorWithDomain:WKErrorDomain code:WKErrorJavaScriptResultTypeIsUnsupported
            userInfo:@{NSLocalizedDescriptionKey: @"JavaScript execution returned a result of an unsupported type"}];
    }
    return result;
}

/* A script message channel of a web view, the data of its signal handler. */
@interface GTK4WKMessageChannel : NSObject {
@public
    __weak WKWebView *webView;
    NSString *name;
}
@end

@implementation GTK4WKMessageChannel
@end

static void releaseChannel(gpointer data, GClosure *closure) {
    GTK4WKMessageChannel *channel = (__bridge_transfer GTK4WKMessageChannel *)data;
    (void)channel;
}

static void scriptMessageReceived(WebKitUserContentManager *manager, JSCValue *value, gpointer data) {
    GTK4WKMessageChannel *channel = (__bridge GTK4WKMessageChannel *)data;
    WKWebView *webView = channel->webView;
    WKUserContentController *controller = webView.configuration.userContentController;
    id<WKScriptMessageHandler> handler = [controller handlerNamed:channel->name];
    if (!handler) return;
    WKScriptMessage *message = [WKScriptMessage new];
    message.body = objectFromJSCValue(value, NULL);
    message.webView = webView;
    message.name = channel->name;
    [handler userContentController:controller didReceiveScriptMessage:message];
}

static void javaScriptFinished(GObject *object, GAsyncResult *asyncResult, gpointer data) {
    void (^handler)(id, NSError *) = (__bridge_transfer void (^)(id, NSError *))data;
    GError *gError = NULL;
    JSCValue *value = webkit_web_view_evaluate_javascript_finish(WEBKIT_WEB_VIEW(object), asyncResult, &gError);
    id result = nil;
    NSError *error = nil;
    if (gError) {
        BOOL exception = gError->domain == WEBKIT_JAVASCRIPT_ERROR;
        error = errorFromGError(gError, exception ? WKErrorJavaScriptExceptionOccurred : WKErrorUnknown);
        g_error_free(gError);
    } else {
        result = objectFromJSCValue(value, &error);
    }
    if (value) g_object_unref(value);
    if (handler) handler(result, error);
}
#else
static void openBrowser(GtkButton *button, gpointer data) {
    [(__bridge WKWebView *)data openSpecification:nil];
}
static void releaseBrowser(gpointer data) { id owner = (__bridge_transfer id)data; (void)owner; }
#endif

/* A JavaScript completion handler to call from the run loop. */
@interface GTK4WKCompletion : NSObject {
@public
    void (^handler)(id, NSError *);
    NSError *error;
}
- (void)fire;
@end

@implementation GTK4WKCompletion
- (void)fire { handler(nil, error); }
@end

@implementation WKWebView {
    WKWebViewConfiguration *_configuration;
    NSURLRequest *_request;
    NSString *_html;
    NSURL *_baseURL;
    WKNavigation *_pendingNavigation;	// Asked for, not yet started.
    WKNavigation *_navigation;		// Started, not yet finished.
    BOOL _transparent;			// The page has no background.
#ifdef GTK4_NATIVE_WEBKIT
    WebKitWebView *_webView;
#else
    GtkWidget *_openButton;
#endif
}

- (instancetype)initWithFrame:(NSRect)frame configuration:(WKWebViewConfiguration *)configuration {
    if ((self = [super initWithFrame:frame])) _configuration = [configuration copy];
    return self;
}

- (WKWebViewConfiguration *)configuration {
    if (!_configuration) _configuration = [WKWebViewConfiguration new];
    return _configuration;
}

- (void)applyPreferences {
    WKPreferences *preferences = self.configuration.preferences;
    [preferences addWebView:self];
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView) {
        WebKitSettings *settings = webkit_web_view_get_settings(_webView);
        // Page scripts only: scripts the app evaluates run either way, as on macOS.
        webkit_settings_set_enable_javascript_markup(settings, preferences == nil || preferences.javaScriptEnabled);
    }
#endif
}

- (void)addUserScript:(WKUserScript *)script {
#ifdef GTK4_NATIVE_WEBKIT
    if (!_webView) return;
    WebKitUserScript *userScript = webkit_user_script_new(script.source.UTF8String ?: "",
        script.isForMainFrameOnly ? WEBKIT_USER_CONTENT_INJECT_TOP_FRAME : WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES,
        script.injectionTime == WKUserScriptInjectionTimeAtDocumentStart
            ? WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START : WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END,
        NULL, NULL);
    webkit_user_content_manager_add_script(webkit_web_view_get_user_content_manager(_webView), userScript);
    webkit_user_script_unref(userScript);
#endif
}

- (void)removeAllUserScripts {
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView) webkit_user_content_manager_remove_all_scripts(webkit_web_view_get_user_content_manager(_webView));
#endif
}

- (void)addScriptMessageHandlerNamed:(NSString *)name {
#ifdef GTK4_NATIVE_WEBKIT
    if (!_webView) return;
    WebKitUserContentManager *manager = webkit_web_view_get_user_content_manager(_webView);
    GTK4WKMessageChannel *channel = [GTK4WKMessageChannel new];
    channel->webView = self;
    channel->name = [name copy];
    NSString *signal = [@"script-message-received::" stringByAppendingString:name];
    g_signal_connect_data(manager, signal.UTF8String, G_CALLBACK(scriptMessageReceived),
        (__bridge_retained void *)channel, releaseChannel, 0);
    webkit_user_content_manager_register_script_message_handler(manager, name.UTF8String, NULL);
#endif
}

- (void)removeScriptMessageHandlerNamed:(NSString *)name {
#ifdef GTK4_NATIVE_WEBKIT
    if (!_webView) return;
    WebKitUserContentManager *manager = webkit_web_view_get_user_content_manager(_webView);
    webkit_user_content_manager_unregister_script_message_handler(manager, name.UTF8String, NULL);
    guint signal = g_signal_lookup("script-message-received", G_OBJECT_TYPE(manager));
    GQuark detail = g_quark_from_string(name.UTF8String);
    g_signal_handlers_disconnect_matched(manager, G_SIGNAL_MATCH_ID | G_SIGNAL_MATCH_DETAIL | G_SIGNAL_MATCH_FUNC,
        signal, detail, NULL, G_CALLBACK(scriptMessageReceived), NULL);
#endif
}

- (NSURL *)URL {
#ifdef GTK4_NATIVE_WEBKIT
    const char *uri = _webView ? webkit_web_view_get_uri(_webView) : NULL;
    if (uri && *uri) return [NSURL URLWithString:@(uri)];
#endif
    return _request.URL ?: _baseURL;
}

- (NSString *)title {
#ifdef GTK4_NATIVE_WEBKIT
    const char *title = _webView ? webkit_web_view_get_title(_webView) : NULL;
    if (title) return @(title);
#endif
    return nil;
}

- (BOOL)isLoading {
#ifdef GTK4_NATIVE_WEBKIT
    return _webView && webkit_web_view_is_loading(_webView);
#else
    return NO;
#endif
}

- (void)applyLoad {
#ifdef GTK4_NATIVE_WEBKIT
    if (!_webView) return;
    if (_html != nil) {
        webkit_web_view_load_html(_webView, _html.UTF8String, _baseURL.absoluteString.UTF8String);
    } else if (_request != nil) {
        WebKitURIRequest *request = webkit_uri_request_new(_request.URL.absoluteString.UTF8String);
        SoupMessageHeaders *headers = webkit_uri_request_get_http_headers(request);
        if (headers) {
            NSDictionary<NSString *, NSString *> *fields = _request.allHTTPHeaderFields;
            for (NSString *name in fields) {
                soup_message_headers_replace(headers, name.UTF8String, fields[name].UTF8String);
            }
        }
        webkit_web_view_load_request(_webView, request);
        g_object_unref(request);
    }
#else
    if (_openButton) gtk_widget_set_sensitive(_openButton, [_request.URL.scheme isEqualToString:@"https"]);
#endif
}

#ifdef GTK4_NATIVE_WEBKIT
- (void)loadChanged:(WebKitLoadEvent)event {
    id<WKNavigationDelegate> delegate = self.navigationDelegate;
    if (event == WEBKIT_LOAD_STARTED) {
        // A load the page started itself, such as a followed link, gets its own navigation.
        _navigation = _pendingNavigation ?: [WKNavigation new];
        _pendingNavigation = nil;
    }
    WKNavigation *navigation = _navigation;
    if (event == WEBKIT_LOAD_STARTED) {
        if ([delegate respondsToSelector:@selector(webView:didStartProvisionalNavigation:)])
            [delegate webView:self didStartProvisionalNavigation:navigation];
    } else if (event == WEBKIT_LOAD_COMMITTED) {
        if ([delegate respondsToSelector:@selector(webView:didCommitNavigation:)])
            [delegate webView:self didCommitNavigation:navigation];
    } else if (event == WEBKIT_LOAD_FINISHED) {
        // After load-failed, WebKitGTK still reports the load as finished.
        _navigation = nil;
        if (navigation && [delegate respondsToSelector:@selector(webView:didFinishNavigation:)])
            [delegate webView:self didFinishNavigation:navigation];
    }
}

- (void)loadFailed:(WebKitLoadEvent)event error:(GError *)gError {
    id<WKNavigationDelegate> delegate = self.navigationDelegate;
    WKNavigation *navigation = _navigation;
    NSError *error = errorFromGError(gError, WKErrorUnknown);
    _navigation = nil;
    if (event == WEBKIT_LOAD_COMMITTED) {
        if ([delegate respondsToSelector:@selector(webView:didFailNavigation:withError:)])
            [delegate webView:self didFailNavigation:navigation withError:error];
    } else if ([delegate respondsToSelector:@selector(webView:didFailProvisionalNavigation:withError:)]) {
        [delegate webView:self didFailProvisionalNavigation:navigation withError:error];
    }
}

- (void)forgetWebView {
    if (!_webView) return;
    g_signal_handlers_disconnect_matched(webkit_web_view_get_user_content_manager(_webView), G_SIGNAL_MATCH_FUNC,
        0, 0, NULL, G_CALLBACK(scriptMessageReceived), NULL);
    g_signal_handlers_disconnect_by_data(_webView, (__bridge void *)self);
    g_object_remove_weak_pointer(G_OBJECT(_webView), (gpointer *)&_webView);
    _webView = NULL;
}
#endif

- (GtkWidget *)gtk4NativeWidget {
#ifdef GTK4_NATIVE_WEBKIT
    [self forgetWebView];
    GtkWidget *widget = webkit_web_view_new();
    _webView = WEBKIT_WEB_VIEW(widget);
    g_object_add_weak_pointer(G_OBJECT(widget), (gpointer *)&_webView);
    g_signal_connect(widget, "load-changed", G_CALLBACK(loadChanged), (__bridge void *)self);
    g_signal_connect(widget, "load-failed", G_CALLBACK(loadFailed), (__bridge void *)self);
    [self.configuration.userContentController addWebView:self];
    [self applyPreferences];
    [self setDrawsBackground:!_transparent];
    [self applyLoad];
    return widget;
#else
    if (_openButton) g_object_remove_weak_pointer(G_OBJECT(_openButton),(gpointer *)&_openButton);
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL,0);
    GtkWidget *label = gtk_label_new("Embedded web content requires WebKitGTK.");
    gtk_widget_set_halign(label, GTK_ALIGN_START);
    gtk_widget_set_margin_start(label, 12);
    gtk_widget_set_margin_top(label, 12);
    gtk_box_append(GTK_BOX(box), label);
    _openButton = gtk_button_new_with_label("Open in browser");
    g_object_add_weak_pointer(G_OBJECT(_openButton),(gpointer *)&_openButton);
    gtk_widget_set_halign(_openButton,GTK_ALIGN_START);
    gtk_widget_set_valign(_openButton,GTK_ALIGN_START);
    gtk_widget_set_margin_start(_openButton,12);
    gtk_widget_set_margin_top(_openButton,12);
    gtk_widget_set_margin_end(_openButton,12);
    gtk_widget_set_margin_bottom(_openButton,12);
    [self applyLoad];
    g_object_set_data_full(G_OBJECT(box),"appkit-specification-owner",(__bridge_retained void *)self,releaseBrowser);
    g_signal_connect(_openButton,"clicked",G_CALLBACK(openBrowser),(__bridge void *)self);
    gtk_box_append(GTK_BOX(box),_openButton);
    return box;
#endif
}

- (WKNavigation *)loadHTMLString:(NSString *)string baseURL:(NSURL *)baseURL {
    _request = nil;
    _html = [string copy];
    _baseURL = [baseURL copy];
    WKNavigation *navigation = [WKNavigation new];
    _pendingNavigation = navigation;
    [self applyLoad];
    return navigation;
}

- (WKNavigation *)loadRequest:(NSURLRequest *)request {
    if (request.URL.absoluteString.length == 0) return nil;
    NSString *method = request.HTTPMethod ?: @"GET";
    if (![method isEqualToString:@"GET"] || request.HTTPBody.length || request.HTTPBodyStream) {
        NSLog(@"WKWebView: only GET requests without a body are supported.");
        return nil;
    }
    _request = [request copy];
    _html = nil;
    _baseURL = nil;
    WKNavigation *navigation = [WKNavigation new];
    _pendingNavigation = navigation;
    [self applyLoad];
    return navigation;
}

- (void)stopLoading {
    _pendingNavigation = nil;
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView) webkit_web_view_stop_loading(_webView);
#endif
}

// macOS's web views take this key, though they don't declare it.
- (BOOL)drawsBackground {
    return !_transparent;
}

- (void)setDrawsBackground:(BOOL)flag {
    _transparent = !flag;
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView && _transparent) {
        GdkRGBA clear = { 0, 0, 0, 0 };
        webkit_web_view_set_background_color(_webView, &clear);
    }
#endif
}

- (void)evaluateJavaScript:(NSString *)javaScriptString
         completionHandler:(void (^)(id result, NSError *error))completionHandler {
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView) {
        const char *script = javaScriptString.UTF8String ?: "";
        webkit_web_view_evaluate_javascript(_webView, script, -1, NULL, NULL, NULL, javaScriptFinished,
            (__bridge_retained void *)[completionHandler copy]);
        return;
    }
#endif
    if (!completionHandler) return;
    NSError *error = [NSError errorWithDomain:WKErrorDomain code:WKErrorUnknown
        userInfo:@{NSLocalizedDescriptionKey: @"This web view cannot run JavaScript without WebKitGTK."}];
    // Called later from the run loop, as WebKit does.
    GTK4WKCompletion *completion = [GTK4WKCompletion new];
    completion->handler = [completionHandler copy];
    completion->error = error;
    [completion performSelector:@selector(fire) withObject:nil afterDelay:0];
}

#ifndef GTK4_NATIVE_WEBKIT
- (void)openSpecification:(id)sender {
    NSURL *url = _request.URL;
    if ([url.scheme isEqualToString:@"https"]) [[NSWorkspace sharedWorkspace] openURL:url];
}
#endif

- (void)dealloc {
#ifdef GTK4_NATIVE_WEBKIT
    [self forgetWebView];
#else
    if (_openButton) g_object_remove_weak_pointer(G_OBJECT(_openButton),(gpointer *)&_openButton);
#endif
}
@end
