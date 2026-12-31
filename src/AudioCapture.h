#import <Foundation/Foundation.h>
#import "AppSettings.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^AudioSamplesCallback)(NSData *pcmFloat32Data, float normalizedLevel);

@interface AudioCapture : NSObject

@property (nonatomic, copy, nullable) NSString *preferredDeviceUID;
@property (nonatomic, assign) MicGainMode micGainMode;

- (BOOL)startWithCallback:(AudioSamplesCallback)callback error:(NSError * _Nullable * _Nullable)error;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
