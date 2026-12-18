#import "VirtualScreen.h"
#import <CoreGraphics/CoreGraphics.h>

// CoreGraphics 私有接口只在用户主动创建时解析，失败时不改变现有显示配置。
@protocol PHVirtualScreen
- (instancetype)initWithDescriptor:(id)descriptor;
- (CGDirectDisplayID)displayID;
- (BOOL)applySettings:(id)settings;
@end
@protocol PHMode
- (instancetype)initWithWidth:(unsigned)width height:(unsigned)height refreshRate:(double)rate;
@end

NSObject *PHCreateScreen(unsigned width, unsigned height, BOOL retina) {
    @try {
        Class device = NSClassFromString(@"CGVirtualDisplay");
        Class mode = NSClassFromString(@"CGVirtualDisplayMode");
        NSObject *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        NSObject *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        if (!device || !mode || !descriptor || !settings) return nil;
        unsigned scale = retina ? 2 : 1;
        [descriptor setValuesForKeysWithDictionary:@{
            @"name": @"屏衡虚拟屏", @"vendorID": @0x50484C31, @"productID": @1,
            @"serialNum": @1, @"queue": dispatch_get_main_queue(),
            @"maxPixelsWide": @(width * scale), @"maxPixelsHigh": @(height * scale),
            @"sizeInMillimeters": [NSValue valueWithSize:NSMakeSize(530, 530.0 * height / width)]
        }];
        if ([descriptor respondsToSelector:@selector(setSerialNumber:)])
            [descriptor setValue:@1 forKey:@"serialNumber"];
        id<PHMode> entry = [(id<PHMode>)[mode alloc] initWithWidth:width height:height refreshRate:60];
        if (!entry) return nil;
        [settings setValue:@(retina) forKey:@"hiDPI"];
        [settings setValue:@[entry] forKey:@"modes"];
        id<PHVirtualScreen> screen = [(id<PHVirtualScreen>)[device alloc] initWithDescriptor:descriptor];
        if (![screen applySettings:settings]) return nil;
        return (NSObject *)screen;
    } @catch (NSException *exception) {
        return nil;
    }
}

BOOL PHSelectMode(NSObject *object, unsigned width, unsigned height, BOOL retina) {
    @try {
        id<PHVirtualScreen> screen = (id<PHVirtualScreen>)object;
        unsigned scale = retina ? 2 : 1;
        // 系统可能先挑中同像素数的 1× 模式，仅校正刚创建的虚拟屏。
        CGDirectDisplayID displayID = [screen displayID];
        if (!displayID || CGDisplayVendorNumber(displayID) != 0x50484C31) return NO;
        NSDictionary *options = @{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES};
        NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(displayID, (__bridge CFDictionaryRef)options));
        for (id item in modes) {
            CGDisplayModeRef match = (__bridge CGDisplayModeRef)item;
            if (CGDisplayModeGetWidth(match) == width && CGDisplayModeGetHeight(match) == height &&
                CGDisplayModeGetPixelWidth(match) == width * scale &&
                CGDisplaySetDisplayMode(displayID, match, NULL) == kCGErrorSuccess)
                return YES;
        }
        return NO;
    } @catch (NSException *exception) {
        return NO;
    }
}
