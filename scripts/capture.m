// Lets the debug build photograph its own windows, which needs no Screen Recording permission.
// Loaded by screenshots.sh. Not part of the app.
#import <AppKit/AppKit.h>
#import <dlfcn.h>

__attribute__((constructor)) static void start(void) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:1.8 repeats:NO block:^(NSTimer *t) {
        CGImageRef (*capture)(CGRect, CFArrayRef, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImageFromArray");
        NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
        CFMutableArrayRef own = CFArrayCreateMutable(NULL, 0, NULL);
        CGRect area = CGRectNull;
        for (NSDictionary *w in windows) {
            if ([w[(id)kCGWindowOwnerPID] intValue] != getpid() || [w[(id)kCGWindowLayer] intValue] == 25 && [w[(id)kCGWindowBounds][@"Height"] intValue] < 50) continue;
            CGRect bounds;
            CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)w[(id)kCGWindowBounds], &bounds);
            CFArrayAppendValue(own, (void *)(uintptr_t)[w[(id)kCGWindowNumber] unsignedIntValue]);
            fprintf(stderr, "window %s layer %d\n", NSStringFromRect(bounds).UTF8String, [w[(id)kCGWindowLayer] intValue]);
            area = bounds;  // front to back: the last one is the backdrop
        }
        // With no window of ours, the call would photograph the desktop instead.
        CGImageRef image = capture && CFArrayGetCount(own) > 0 ? capture(area, own, 1 << 3) : NULL;
        NSData *png = image ? [[[NSBitmapImageRep alloc] initWithCGImage:image] representationUsingType:NSBitmapImageFileTypePNG properties:@{}] : nil;
        [png writeToFile:@(getenv("SHOT")) atomically:YES];
        exit(png ? 0 : 1);
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
