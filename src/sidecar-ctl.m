#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

static const unsigned long long kSidecarFlagWiFiP2P = 0x200ULL;

@interface SidecarDevice : NSObject
@property (readonly) NSString *name;
@property (readonly) NSString *model;
@property (readonly) NSUUID *identifier;
@property (readonly) NSUInteger status;
@end

@interface SidecarDisplayManager : NSObject
+ (instancetype)sharedManager;
- (NSArray<SidecarDevice *> *)devices;
- (NSArray<SidecarDevice *> *)connectedDevices;
- (void)connectToDevice:(SidecarDevice *)device completion:(void (^)(NSError *error))completion;
- (void)disconnectFromDevice:(SidecarDevice *)device completion:(void (^)(NSError *error))completion;
@end

static BOOL isScreenLockedOrOffConsole(void) {
    CFDictionaryRef session = CGSessionCopyCurrentDictionary();
    if (!session) {
        return YES;
    }
    BOOL locked = NO;
    CFBooleanRef lockedVal = CFDictionaryGetValue(session, CFSTR("CGSSessionScreenIsLocked"));
    if (lockedVal && CFGetTypeID(lockedVal) == CFBooleanGetTypeID() && CFBooleanGetValue(lockedVal)) {
        locked = YES;
    }
    CFBooleanRef onConsole = CFDictionaryGetValue(session, kCGSessionOnConsoleKey);
    if (onConsole && CFGetTypeID(onConsole) == CFBooleanGetTypeID() && !CFBooleanGetValue(onConsole)) {
        locked = YES;
    }
    CFRelease(session);
    return locked;
}

static BOOL isMainDisplayAsleep(void) {
    return CGDisplayIsAsleep(CGMainDisplayID()) != 0;
}

static SidecarDevice *findDeviceInArray(NSArray<SidecarDevice *> *arr, NSString *uuidFilter) {
    if (arr.count == 0) return nil;
    if (!uuidFilter || uuidFilter.length == 0) {
        return arr.firstObject;
    }
    for (SidecarDevice *d in arr) {
        if ([d.identifier.UUIDString caseInsensitiveCompare:uuidFilter] == NSOrderedSame) {
            return d;
        }
    }
    return nil;
}

static void pumpRunLoop(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([[NSDate date] compare:until] == NSOrderedAscending) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:until];
    }
}

static NSString *sanitizeValue(NSString *s) {
    if (!s) return @"";
    NSString *clean = [s stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    clean = [clean stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    return clean;
}

static int cmdStatus(SidecarDisplayManager *mgr, NSString *uuidFilter) {
    NSArray<SidecarDevice *> *connected = [mgr connectedDevices];
    NSArray<SidecarDevice *> *devices = [mgr devices];
    if (devices.count == 0 && connected.count == 0) {
        pumpRunLoop(0.2);
        connected = [mgr connectedDevices];
        devices = [mgr devices];
    }

    SidecarDevice *connDev = findDeviceInArray(connected, uuidFilter);
    SidecarDevice *availDev = findDeviceInArray(devices, uuidFilter);
    SidecarDevice *dev = connDev ?: availDev;

    unsigned long long st = dev ? (unsigned long long)dev.status : 0ULL;
    BOOL wifiP2P = (st & kSidecarFlagWiFiP2P) != 0;

    printf("LOCKED=%d\n", isScreenLockedOrOffConsole() ? 1 : 0);
    printf("DISPLAY_ASLEEP=%d\n", isMainDisplayAsleep() ? 1 : 0);
    printf("CONNECTED=%d\n", connDev ? 1 : 0);
    printf("DEVICE_FOUND=%d\n", dev ? 1 : 0);
    printf("DEVICE_ID=%s\n", dev ? sanitizeValue(dev.identifier.UUIDString).UTF8String : "");
    printf("DEVICE_NAME=%s\n", dev ? sanitizeValue(dev.name).UTF8String : "");
    printf("DEVICE_MODEL=%s\n", dev ? sanitizeValue(dev.model).UTF8String : "");
    printf("STATUS_HEX=0x%llx\n", st);
    printf("WIFI_P2P=%d\n", wifiP2P ? 1 : 0);
    return 0;
}

static int cmdConnect(SidecarDisplayManager *mgr, NSString *uuidFilter, int waitSeconds, BOOL force) {
    if (findDeviceInArray([mgr connectedDevices], uuidFilter)) {
        printf("ALREADY_CONNECTED\n");
        return 0;
    }

    NSDate *waitDeadline = [NSDate dateWithTimeIntervalSinceNow:(NSTimeInterval)waitSeconds];
    SidecarDevice *target = nil;
    BOOL notifiedWaiting = NO;

    while (YES) {
        if (findDeviceInArray([mgr connectedDevices], uuidFilter)) {
            printf("ALREADY_CONNECTED\n");
            return 0;
        }
        SidecarDevice *cand = findDeviceInArray([mgr devices], uuidFilter);
        if (cand) {
            unsigned long long st = (unsigned long long)cand.status;
            if (force || (st & kSidecarFlagWiFiP2P) != 0) {
                target = cand;
                break;
            }
        }
        if (waitSeconds <= 0 || [[NSDate date] compare:waitDeadline] != NSOrderedAscending) {
            if (!cand) {
                fprintf(stderr, "ERR_NO_DEVICE\n");
                return 2;
            }
            fprintf(stderr, "ERR_NO_WIFIP2P status=0x%llx\n", (unsigned long long)cand.status);
            return 3;
        }
        if (!notifiedWaiting) {
            fprintf(stderr, "%s\n", cand ? "WAITING_WIFIP2P" : "WAITING_DEVICE");
            fflush(stderr);
            notifiedWaiting = YES;
        }
        pumpRunLoop(0.5);
    }

    __block NSError *resultErr = nil;
    __block BOOL done = NO;
    [mgr connectToDevice:target completion:^(NSError *error) {
        resultErr = error;
        done = YES;
    }];

    NSDate *connDeadline = [NSDate dateWithTimeIntervalSinceNow:15.0];
    while (!done && [[NSDate date] compare:connDeadline] == NSOrderedAscending) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    }

    if (!done) {
        fprintf(stderr, "ERR_TIMEOUT\n");
        return 5;
    }
    if (resultErr) {
        fprintf(stderr, "ERR_CONNECT domain=%s code=%ld desc=%s\n",
                resultErr.domain.UTF8String,
                (long)resultErr.code,
                sanitizeValue(resultErr.localizedDescription).UTF8String);
        return (resultErr.code == -203) ? 3 : 4;
    }

    pumpRunLoop(0.5);
    printf("CONNECTED %s (%s)\n",
           sanitizeValue(target.name).UTF8String,
           sanitizeValue(target.identifier.UUIDString).UTF8String);
    return 0;
}

static int cmdDisconnect(SidecarDisplayManager *mgr, NSString *uuidFilter) {
    SidecarDevice *target = findDeviceInArray([mgr connectedDevices], uuidFilter);
    if (!target) {
        printf("NOT_CONNECTED\n");
        return 0;
    }

    __block NSError *resultErr = nil;
    __block BOOL done = NO;
    [mgr disconnectFromDevice:target completion:^(NSError *error) {
        resultErr = error;
        done = YES;
    }];

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10.0];
    while (!done && [[NSDate date] compare:deadline] == NSOrderedAscending) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    }

    if (!done) {
        fprintf(stderr, "ERR_TIMEOUT\n");
        return 5;
    }
    if (resultErr) {
        fprintf(stderr, "ERR_DISCONNECT domain=%s code=%ld desc=%s\n",
                resultErr.domain.UTF8String,
                (long)resultErr.code,
                sanitizeValue(resultErr.localizedDescription).UTF8String);
        return 4;
    }

    printf("DISCONNECTED %s\n", sanitizeValue(target.name).UTF8String);
    return 0;
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "Usage: sidecar-ctl <status|connect|disconnect> [--uuid UUID] [--wait SEC] [--force]\n");
            return 1;
        }
        NSString *cmd = [NSString stringWithUTF8String:argv[1]];
        NSString *uuidFilter = nil;
        int waitSeconds = 0;
        BOOL force = NO;

        for (int i = 2; i < argc; i++) {
            NSString *arg = [NSString stringWithUTF8String:argv[i]];
            if ([arg isEqualToString:@"--uuid"] && i + 1 < argc) {
                uuidFilter = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--wait"] && i + 1 < argc) {
                waitSeconds = atoi(argv[++i]);
            } else if ([arg isEqualToString:@"--force"]) {
                force = YES;
            }
        }

        SidecarDisplayManager *mgr = [SidecarDisplayManager sharedManager];
        if (!mgr) {
            fprintf(stderr, "ERR_NO_MANAGER\n");
            return 1;
        }

        if ([cmd isEqualToString:@"status"]) {
            return cmdStatus(mgr, uuidFilter);
        } else if ([cmd isEqualToString:@"connect"]) {
            return cmdConnect(mgr, uuidFilter, waitSeconds, force);
        } else if ([cmd isEqualToString:@"disconnect"]) {
            return cmdDisconnect(mgr, uuidFilter);
        }

        fprintf(stderr, "Unknown command: %s\n", cmd.UTF8String);
        return 1;
    }
}
