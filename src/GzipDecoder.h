#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface GzipDecoder : NSObject

+ (BOOL)decompressFileAtURL:(NSURL *)sourceURL
                      toURL:(NSURL *)destinationURL
                      error:(NSError * _Nullable * _Nullable)error;

+ (nullable NSData *)decompressData:(NSData *)data
                              error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
