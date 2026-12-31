#import "TextInjector.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <CoreGraphics/CoreGraphics.h>
#import <unistd.h>

@implementation TextInjector

+ (void)insertText:(NSString *)text mode:(TextInsertMode)mode {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return;

    switch (mode) {
        case TextInsertModeDirectTyping:
            [self typeDirectly:trimmed];
            break;
        case TextInsertModeClipboardPaste:
            [self pasteViaClipboard:trimmed];
            break;
    }
}

+ (void)typeDirectly:(NSString *)text {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    if (!source) return;

    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
    for (NSUInteger lineIdx = 0; lineIdx < lines.count; lineIdx++) {
        NSString *line = lines[lineIdx];
        NSUInteger len = line.length;
        NSUInteger offset = 0;
        const NSUInteger chunkSize = 16;

        while (offset < len) {
            NSUInteger count = MIN(chunkSize, len - offset);
            UniChar buf[16];
            [line getCharacters:buf range:NSMakeRange(offset, count)];

            CGEventRef down = CGEventCreateKeyboardEvent(source, 0, true);
            CGEventRef up = CGEventCreateKeyboardEvent(source, 0, false);
            if (down && up) {
                CGEventSetFlags(down, 0);
                CGEventSetFlags(up, 0);
                CGEventKeyboardSetUnicodeString(down, count, buf);
                CGEventKeyboardSetUnicodeString(up, count, buf);
                CGEventPost(kCGHIDEventTap, down);
                CGEventPost(kCGHIDEventTap, up);
            }
            if (down) CFRelease(down);
            if (up) CFRelease(up);

            offset += count;
            if (offset < len) {
                usleep(1200);
            }
        }

        if (lineIdx + 1 < lines.count) {
            [self postKeyWithSource:source keyCode:(CGKeyCode)kVK_Return flags:0];
            usleep(1200);
        }
    }

    CFRelease(source);
}

+ (void)pasteViaClipboard:(NSString *)text {
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    NSString *previousString = [pb stringForType:NSPasteboardTypeString];
    NSInteger beforeCount = pb.changeCount;

    [pb clearContents];
    [pb setString:text forType:NSPasteboardTypeString];
    NSInteger ourCount = pb.changeCount;

    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    if (source) {
        [self postKeyWithSource:source keyCode:(CGKeyCode)kVK_ANSI_V flags:kCGEventFlagMaskCommand];
        CFRelease(source);
    }

    if (previousString && beforeCount != ourCount) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (pb.changeCount == ourCount) {
                [pb clearContents];
                [pb setString:previousString forType:NSPasteboardTypeString];
            }
        });
    }
}

+ (void)postKeyWithSource:(CGEventSourceRef)source keyCode:(CGKeyCode)keyCode flags:(CGEventFlags)flags {
    CGEventRef down = CGEventCreateKeyboardEvent(source, keyCode, true);
    CGEventRef up = CGEventCreateKeyboardEvent(source, keyCode, false);
    if (down && up) {
        CGEventSetFlags(down, flags);
        CGEventSetFlags(up, flags);
        CGEventPost(kCGHIDEventTap, down);
        CGEventPost(kCGHIDEventTap, up);
    }
    if (down) CFRelease(down);
    if (up) CFRelease(up);
}

@end
