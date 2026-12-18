#import "VirtualScreen.h"
#import <Foundation/Foundation.h>
@protocol ScreenBrightnessHUD
- (void)showImage:(long long)image onDisplayID:(unsigned int)screen priority:(unsigned int)priority
    msecUntilFade:(unsigned int)milliseconds filledChiclets:(unsigned int)filled
    totalChiclets:(unsigned int)total locked:(BOOL)locked;
@end
