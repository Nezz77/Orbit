#import <ScreenSaver/ScreenSaver.h>
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
        Class cls = bundle.principalClass;
        if (!cls || ![cls isSubclassOfClass:ScreenSaverView.class]) return 1;
        ScreenSaverView *view = [[cls alloc] initWithFrame:NSMakeRect(0,0,320,180) isPreview:YES];
        if (!view || !view.isPreview || view.subviews.count == 0) return 2;
        [view startAnimation];
        [view stopAnimation];
        printf("PASS  Load the signed OrbitDrift.saver bundle and instantiate its preview\n");
    }
    return 0;
}
