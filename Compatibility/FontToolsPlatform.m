#import "FontToolsPlatform.h"

@implementation NSString (GTK4FontToolsEncoding)
- (BOOL)getBytes:(void *)buffer maxLength:(NSUInteger)maxLength usedLength:(NSUInteger *)usedLength encoding:(NSStringEncoding)encoding options:(NSUInteger)options range:(NSRange)range remainingRange:(NSRange *)remainingRange
{
    NSRange consumed = range;
    NSData *data = [[self substringWithRange:consumed] dataUsingEncoding:encoding allowLossyConversion:(options & 1) != 0];
    while (consumed.length && data.length > maxLength) {
        NSRange last = [self rangeOfComposedCharacterSequenceAtIndex:NSMaxRange(consumed) - 1];
        consumed.length = last.location - range.location;
        data = [[self substringWithRange:consumed] dataUsingEncoding:encoding allowLossyConversion:(options & 1) != 0];
    }
    if (!data) {
        if (usedLength) *usedLength = 0;
        if (remainingRange) *remainingRange = range;
        return NO;
    }
    if (buffer) memcpy(buffer, data.bytes, data.length);
    if (usedLength) *usedLength = data.length;
    if (remainingRange) *remainingRange = NSMakeRange(NSMaxRange(consumed), NSMaxRange(range) - NSMaxRange(consumed));
    return consumed.length > 0 || range.length == 0;
}
@end

#import "WebKit/WebKit.h"
#import "../GTK4AdwaitaView.h"

#ifdef GTK4_NATIVE_WEBKIT
#include <webkit/webkit.h>
#endif

@interface WKWebView () <GTK4AdwaitaCustomView>
#ifndef GTK4_NATIVE_WEBKIT
- (void)openSpecification:(id)sender;
#endif
@end

#ifndef GTK4_NATIVE_WEBKIT
static void openBrowser(GtkButton *button, gpointer data) {
    [(__bridge WKWebView *)data openSpecification:nil];
}
static void releaseBrowser(gpointer data) { id owner = (__bridge_transfer id)data; (void)owner; }
#endif

@implementation WKWebView {
    NSURLRequest *_request;
    NSString *_html;
    NSURL *_baseURL;
#ifdef GTK4_NATIVE_WEBKIT
    WebKitWebView *_webView;
#else
    GtkWidget *_openButton;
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

- (GtkWidget *)gtk4NativeWidget {
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView) g_object_remove_weak_pointer(G_OBJECT(_webView), (gpointer *)&_webView);
    GtkWidget *widget = webkit_web_view_new();
    _webView = WEBKIT_WEB_VIEW(widget);
    g_object_add_weak_pointer(G_OBJECT(widget), (gpointer *)&_webView);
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

- (void)loadHTMLString:(NSString *)string baseURL:(NSURL *)baseURL {
    _request = nil;
    _html = [string copy];
    _baseURL = [baseURL copy];
    [self applyLoad];
}

- (void)loadRequest:(NSURLRequest *)request {
    if (request.URL.absoluteString.length == 0) return;
    NSString *method = request.HTTPMethod ?: @"GET";
    if (![method isEqualToString:@"GET"] || request.HTTPBody.length || request.HTTPBodyStream) {
        NSLog(@"WKWebView: only GET requests without a body are supported.");
        return;
    }
    _request = [request copy];
    _html = nil;
    _baseURL = nil;
    [self applyLoad];
}

#ifndef GTK4_NATIVE_WEBKIT
- (void)openSpecification:(id)sender {
    NSURL *url = _request.URL;
    if ([url.scheme isEqualToString:@"https"]) [[NSWorkspace sharedWorkspace] openURL:url];
}
#endif

- (void)dealloc {
#ifdef GTK4_NATIVE_WEBKIT
    if (_webView) g_object_remove_weak_pointer(G_OBJECT(_webView), (gpointer *)&_webView);
#else
    if (_openButton) g_object_remove_weak_pointer(G_OBJECT(_openButton),(gpointer *)&_openButton);
#endif
}
@end
