#import "GzipDecoder.h"
#import <zlib.h>

static NSString *const kGzipErrorDomain = @"com.tinyasr.handy.gzip";

@implementation GzipDecoder

+ (BOOL)decompressFileAtURL:(NSURL *)sourceURL
                      toURL:(NSURL *)destinationURL
                      error:(NSError **)error {
    NSFileHandle *inHandle = [NSFileHandle fileHandleForReadingFromURL:sourceURL error:error];
    if (!inHandle) return NO;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *parent = [destinationURL URLByDeletingLastPathComponent];
    if (![fm createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:error]) {
        [inHandle closeAndReturnError:nil];
        return NO;
    }
    [fm createFileAtPath:destinationURL.path contents:nil attributes:nil];
    NSFileHandle *outHandle = [NSFileHandle fileHandleForWritingToURL:destinationURL error:error];
    if (!outHandle) {
        [inHandle closeAndReturnError:nil];
        return NO;
    }

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    int initStatus = inflateInit2(&stream, 16 + MAX_WBITS);
    if (initStatus != Z_OK) {
        [inHandle closeAndReturnError:nil];
        [outHandle closeAndReturnError:nil];
        if (error) {
            *error = [NSError errorWithDomain:kGzipErrorDomain code:initStatus userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"zlib inflateInit2 failed (%d)", initStatus]
            }];
        }
        return NO;
    }

    const size_t chunkSize = 64 * 1024;
    uint8_t *outBuf = (uint8_t *)malloc(chunkSize);
    BOOL ok = YES;

    @try {
        while (ok) {
            NSData *chunk = [inHandle readDataUpToLength:chunkSize error:error];
            if (!chunk) {
                ok = NO;
                break;
            }
            if (chunk.length == 0) {
                break;
            }

            stream.next_in = (Bytef *)chunk.bytes;
            stream.avail_in = (uInt)chunk.length;

            BOOL streamEnded = NO;
            while (stream.avail_in > 0) {
                stream.next_out = outBuf;
                stream.avail_out = (uInt)chunkSize;
                int status = inflate(&stream, Z_NO_FLUSH);

                size_t produced = chunkSize - stream.avail_out;
                if (produced > 0) {
                    NSData *outData = [NSData dataWithBytesNoCopy:outBuf length:produced freeWhenDone:NO];
                    if (![outHandle writeData:outData error:error]) {
                        ok = NO;
                        break;
                    }
                }

                if (status == Z_STREAM_END) {
                    streamEnded = YES;
                    break;
                }
                if (status != Z_OK && status != Z_BUF_ERROR) {
                    ok = NO;
                    if (error) {
                        *error = [NSError errorWithDomain:kGzipErrorDomain code:status userInfo:@{
                            NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Corrupt gzip stream (%d)", status]
                        }];
                    }
                    break;
                }
            }
            if (streamEnded) break;
        }
    } @finally {
        free(outBuf);
        inflateEnd(&stream);
        [inHandle closeAndReturnError:nil];
        [outHandle closeAndReturnError:nil];
    }

    return ok;
}

+ (nullable NSData *)decompressData:(NSData *)data error:(NSError **)error {
    if (data.length == 0) return [NSData data];

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    int initStatus = inflateInit2(&stream, 16 + MAX_WBITS);
    if (initStatus != Z_OK) {
        if (error) {
            *error = [NSError errorWithDomain:kGzipErrorDomain code:initStatus userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"zlib inflateInit2 failed (%d)", initStatus]
            }];
        }
        return nil;
    }

    NSMutableData *output = [NSMutableData data];
    const size_t chunkSize = 32 * 1024;
    uint8_t outBuf[32 * 1024];

    stream.next_in = (Bytef *)data.bytes;
    stream.avail_in = (uInt)data.length;

    while (YES) {
        stream.next_out = outBuf;
        stream.avail_out = (uInt)chunkSize;
        int status = inflate(&stream, Z_NO_FLUSH);

        size_t produced = chunkSize - stream.avail_out;
        if (produced > 0) {
            [output appendBytes:outBuf length:produced];
        }
        if (status == Z_STREAM_END) {
            break;
        }
        if (status != Z_OK) {
            inflateEnd(&stream);
            if (error) {
                *error = [NSError errorWithDomain:kGzipErrorDomain code:status userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Corrupt gzip data (%d)", status]
                }];
            }
            return nil;
        }
    }

    inflateEnd(&stream);
    return output;
}

@end
