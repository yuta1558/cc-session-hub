#import <Cocoa/Cocoa.h>

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, assign) BOOL handledURL;
@end

@implementation AppDelegate

- (void)applicationWillFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    // Wait up to 8.0 seconds for LaunchServices to deliver the openURL event on cold launch.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!self.handledURL) {
            [NSApp terminate:nil];
        }
    });
}

- (void)application:(NSApplication *)application openURLs:(NSArray<NSURL *> *)urls {
    (void)application;
    self.handledURL = YES;

    NSString *hubPath = [NSHomeDirectory() stringByAppendingPathComponent:@".local/bin/cc-hub"];
    for (NSURL *url in urls) {
        NSString *urlString = url.absoluteString;
        if (urlString.length == 0) {
            continue;
        }
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/python3"];
        task.arguments = @[hubPath, @"open-url", urlString];
        NSError *error = nil;
        if ([task launchAndReturnError:&error]) {
            [task waitUntilExit];
        } else {
            NSLog(@"GhosttyClaudeLauncher failed to launch cc-hub: %@", error);
        }
    }

    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    [NSApp terminate:nil];
}

@end

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
