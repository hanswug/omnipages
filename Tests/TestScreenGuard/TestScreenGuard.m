// SPDX-License-Identifier: GPL-2.0-only
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>

#import "TestScreenGuard.h"

static int refusedAlerts;
static char lastAlert[512];

int omni_test_guard_refused_alerts(void) { return refusedAlerts; }
const char *omni_test_guard_last_alert(void) { return lastAlert; }

static void record(NSAlert *alert) {
    refusedAlerts += 1;
    strlcpy(lastAlert, alert.messageText.UTF8String ?: "", sizeof(lastAlert));
    fprintf(stderr, "TestScreenGuard: kept an alert off the screen: %s\n", lastAlert);
}

static void replace(Class type, SEL selector, id block) {
    Method method = class_getInstanceMethod(type, selector);
    if (method) method_setImplementation(method, imp_implementationWithBlock(block));
}

// What the app asked for is kept and handed back to it; what the window server gets is
// "transparent and click-through".
static const char wantedAlpha, wantedIgnores;
static void (*setAlpha)(id, SEL, CGFloat);
static void (*setIgnores)(id, SEL, BOOL);
static CGFloat (*getAlpha)(id, SEL);
static BOOL (*getIgnores)(id, SEL);

static void hide(NSWindow *window) {
    setAlpha(window, @selector(setAlphaValue:), 0);
    setIgnores(window, @selector(setIgnoresMouseEvents:), YES);
}

double omni_test_guard_real_alpha(void *window) {
    return getAlpha((__bridge id)window, @selector(alphaValue));
}

int omni_test_guard_really_ignores_mouse(void *window) {
    return getIgnores((__bridge id)window, @selector(ignoresMouseEvents));
}

static void installValues(void) {
    Method alpha = class_getInstanceMethod(NSWindow.class, @selector(setAlphaValue:));
    Method ignores = class_getInstanceMethod(NSWindow.class, @selector(setIgnoresMouseEvents:));
    setAlpha = (void (*)(id, SEL, CGFloat))method_getImplementation(alpha);
    setIgnores = (void (*)(id, SEL, BOOL))method_getImplementation(ignores);
    getAlpha = (CGFloat (*)(id, SEL))class_getMethodImplementation(NSWindow.class, @selector(alphaValue));
    getIgnores = (BOOL (*)(id, SEL))class_getMethodImplementation(NSWindow.class, @selector(ignoresMouseEvents));
    replace(NSWindow.class, @selector(setAlphaValue:), ^(NSWindow *window, CGFloat value) {
        objc_setAssociatedObject(window, &wantedAlpha, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        setAlpha(window, @selector(setAlphaValue:), 0);
    });
    replace(NSWindow.class, @selector(alphaValue), ^CGFloat(NSWindow *window) {
        NSNumber *value = objc_getAssociatedObject(window, &wantedAlpha);
        return value ? value.doubleValue : 1;
    });
    replace(NSWindow.class, @selector(setIgnoresMouseEvents:), ^(NSWindow *window, BOOL value) {
        objc_setAssociatedObject(window, &wantedIgnores, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        setIgnores(window, @selector(setIgnoresMouseEvents:), YES);
    });
    replace(NSWindow.class, @selector(ignoresMouseEvents), ^BOOL(NSWindow *window) {
        return [objc_getAssociatedObject(window, &wantedIgnores) boolValue];
    });
}

static void hideBeforeOrdering(SEL selector) {
    Method method = class_getInstanceMethod(NSWindow.class, selector);
    void (*original)(id, SEL, id) = (void (*)(id, SEL, id))method_getImplementation(method);
    replace(NSWindow.class, selector, ^(NSWindow *window, id sender) {
        hide(window);
        original(window, selector, sender);
    });
}

__attribute__((constructor)) static void install(void) {
    installValues();
    hideBeforeOrdering(@selector(orderFront:));
    hideBeforeOrdering(@selector(orderBack:));
    hideBeforeOrdering(@selector(makeKeyAndOrderFront:));

    Method regardless = class_getInstanceMethod(NSWindow.class, @selector(orderFrontRegardless));
    void (*orderRegardless)(id, SEL) = (void (*)(id, SEL))method_getImplementation(regardless);
    replace(NSWindow.class, @selector(orderFrontRegardless), ^(NSWindow *window) {
        hide(window);
        orderRegardless(window, @selector(orderFrontRegardless));
    });

    Method relative = class_getInstanceMethod(NSWindow.class, @selector(orderWindow:relativeTo:));
    void (*order)(id, SEL, NSWindowOrderingMode, NSInteger) =
        (void (*)(id, SEL, NSWindowOrderingMode, NSInteger))method_getImplementation(relative);
    replace(NSWindow.class, @selector(orderWindow:relativeTo:),
            ^(NSWindow *window, NSWindowOrderingMode mode, NSInteger other) {
        if (mode != NSWindowOut) hide(window);
        order(window, @selector(orderWindow:relativeTo:), mode, other);
    });

    replace(NSAlert.class, @selector(runModal), ^NSModalResponse(NSAlert *alert) {
        record(alert);
        return NSAlertSecondButtonReturn;
    });
    replace(NSAlert.class, @selector(beginSheetModalForWindow:completionHandler:),
            ^(NSAlert *alert, NSWindow *window, void (^handler)(NSModalResponse)) {
        record(alert);
        if (handler) handler(NSAlertSecondButtonReturn);
    });

    replace(NSApplication.class, @selector(activate), ^(NSApplication *app) {});
    replace(NSApplication.class, @selector(activateIgnoringOtherApps:), ^(NSApplication *app, BOOL flag) {});
}
