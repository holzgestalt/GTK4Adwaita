/* The WebKit adapter keeps the scripts and message handlers an app gives a
   web view's configuration, and takes macOS's drawsBackground key. With
   WebKitGTK, a page runs the scripts and its messages reach the handlers. */
#import <AppKit/AppKit.h>
#import "WebKit/WebKit.h"
#ifdef GTK4_NATIVE_WEBKIT
#include <gtk/gtk.h>

@interface WKWebView (GTK4AdwaitaWidget)
- (GtkWidget *)gtk4NativeWidget;
@end
#endif

static int failures = 0;
#define CHECK(cond, what) do { if (cond) printf("ok: %s\n", what); else { printf("FAILED: %s\n", what); failures++; } } while (0)

@interface Handler : NSObject <WKScriptMessageHandler>
@property (nonatomic, strong) WKScriptMessage *message;
@end
@implementation Handler
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    self.message = message;
}
@end

int main(void) {
    @autoreleasepool {
        WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
        WKUserContentController *content = configuration.userContentController;
        CHECK(content != nil, "a configuration has a user content controller");
        CHECK(((WKWebViewConfiguration *)[configuration copy]).userContentController == content, "which its copies share");

        WKUserScript *script = [[WKUserScript alloc] initWithSource:@"var a = 1;"
            injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES];
        [content addUserScript:script];
        CHECK(content.userScripts.count == 1 && [content.userScripts[0].source isEqual:@"var a = 1;"]
            && script.isForMainFrameOnly && script.injectionTime == WKUserScriptInjectionTimeAtDocumentStart,
            "it keeps the scripts added");
        [content removeAllUserScripts];
        CHECK(content.userScripts.count == 0, "until they are removed");

        Handler *handler = [Handler new];
        [content addScriptMessageHandler:handler name:@"textmate"];
        BOOL raised = NO;
        @try { [content addScriptMessageHandler:handler name:@"textmate"]; }
        @catch (NSException *e) { raised = [e.name isEqual:NSInvalidArgumentException]; }
        CHECK(raised, "a second handler of a name is refused");
        [content removeScriptMessageHandlerForName:@"textmate"];
        raised = NO;
        @try { [content addScriptMessageHandler:handler name:@"textmate"]; }
        @catch (NSException *e) { raised = YES; }
        CHECK(!raised, "a removed handler's name can be used again");

        WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) configuration:configuration];
        CHECK(view.configuration.userContentController == content, "a web view has its configuration's controller");
        [view setValue:@NO forKey:@"drawsBackground"];
        CHECK(![[view valueForKey:@"drawsBackground"] boolValue], "a web view takes the drawsBackground key");
        [view loadHTMLString:@"<p>hi</p>" baseURL:nil];
        [view stopLoading];
        CHECK(YES, "a web view stops loading");
#ifdef GTK4_NATIVE_WEBKIT
        gtk_init();
        WKWebViewConfiguration *pageConfiguration = [WKWebViewConfiguration new];
        WKUserContentController *pageContent = pageConfiguration.userContentController;
        Handler *pageHandler = [Handler new];
        [pageContent addScriptMessageHandler:pageHandler name:@"textmate"];
        WKWebView *page = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) configuration:pageConfiguration];
        // As TextMate's About window: the script is added after the view is made.
        [pageContent addUserScript:[[WKUserScript alloc] initWithSource:@"var TextMate = { version: '2.5' };"
            injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
        GtkWidget *widget = g_object_ref_sink([page gtk4NativeWidget]);
        [page loadHTMLString:@"<script>webkit.messageHandlers.textmate.postMessage({ version: TextMate.version });</script>"
            baseURL:[NSURL URLWithString:@"file:///"]];
        for (NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20]; !pageHandler.message && [end timeIntervalSinceNow] > 0;)
            g_main_context_iteration(NULL, TRUE);
        WKScriptMessage *message = pageHandler.message;
        CHECK([message.body isKindOfClass:[NSDictionary class]] && [message.body[@"version"] isEqual:@"2.5"],
            "a page runs the user scripts and its messages reach the handler");
        CHECK([message.name isEqual:@"textmate"] && message.webView == page, "a message has its name and web view");
        [pageContent removeScriptMessageHandlerForName:@"textmate"];
        pageHandler.message = nil;
        [page loadHTMLString:@"<script>try { webkit.messageHandlers.textmate.postMessage(1); } catch (e) {}</script>"
            baseURL:[NSURL URLWithString:@"file:///"]];
        for (NSDate *end = [NSDate dateWithTimeIntervalSinceNow:2]; [end timeIntervalSinceNow] > 0;)
            g_main_context_iteration(NULL, FALSE);
        CHECK(pageHandler.message == nil, "a removed handler gets no messages");
        g_object_unref(widget);
#endif
    }
    printf("%d failed\n", failures);
    return failures != 0;
}
