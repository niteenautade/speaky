#import <Foundation/Foundation.h>
#import "AppSettings.h"

NS_ASSUME_NONNULL_BEGIN

/// Real-time DC-blocking filter + adaptive speech AGC for quiet microphones.
@interface AudioGainProcessor : NSObject

@property (nonatomic, assign) MicGainMode mode;

- (instancetype)initWithMode:(MicGainMode)mode;
- (void)reset;
- (NSData *)processFloat32Data:(NSData *)pcmData;

@end

NS_ASSUME_NONNULL_END
