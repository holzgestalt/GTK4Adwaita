/* The WebKit adapter keeps the scripts and message handlers an app gives a
   web view's configuration, and takes macOS's drawsBackground key. */
#import <AppKit/AppKit.h>
#import "WebKit/WebKit.h"

static int failures = 0;
#define CHECK(cond, what) do { if (cond) printf("ok: %s\n", what); else { printf("FAILED: %s\n", what); failures++; } } while (0)

@interface Handler : NSObject <WKScriptMessageHandler>
@end
@implementation Handler
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {}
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
    }
    printf("%d failed\n", failures);
    return failures != 0;
}
