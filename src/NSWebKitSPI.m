/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Foundation methods WebKit and JavaScriptCore call without checking that they exist:
// one public API Darling lacked (-[NSData initWithBytesNoCopy:length:deallocator:]) and
// private ones declared in WebKit's open source (Source/WebKit/Platform/spi/Cocoa/
// FoundationSPI.h, Source/WebCore/PAL/pal/spi/cocoa/*.h).

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>

// MARK: - NSData with a deallocator block

// The block and length a data object's bytes are given back with, kept by the allocator
// that CFData frees the bytes with.
struct DeallocatorInfo {
    void (^deallocator)(void *bytes, NSUInteger length);
    NSUInteger length;
};

static void deallocatorInfoRelease(const void *info) {
    struct DeallocatorInfo *d = (struct DeallocatorInfo *) info;
    [d->deallocator release];
    free(d);
}

static void deallocatorDeallocate(void *ptr, void *info) {
    struct DeallocatorInfo *d = (struct DeallocatorInfo *) info;
    if (d->deallocator != nil)
        d->deallocator(ptr, d->length);
}

static void *deallocatorAllocate(CFIndex size, CFOptionFlags hint, void *info) {
    return NULL;
}

@implementation NSData (NSDataDeallocator)

// macOS 10.9: data over bytes that are not copied; when the data goes away, deallocator
// is called with the bytes and length (nil: the bytes are left alone).
- (instancetype) initWithBytesNoCopy: (void *) bytes length: (NSUInteger) length deallocator: (void (^)(void *bytes, NSUInteger length)) deallocator {
    if (deallocator == nil)
        return [self initWithBytesNoCopy: bytes length: length freeWhenDone: NO];

    struct DeallocatorInfo *info = malloc(sizeof(*info));
    info->deallocator = [deallocator copy];
    info->length = length;
    CFAllocatorContext context = {
        .version = 0,
        .info = info,
        .release = deallocatorInfoRelease,
        .allocate = deallocatorAllocate,
        .deallocate = deallocatorDeallocate,
    };
    CFAllocatorRef allocator = CFAllocatorCreate(kCFAllocatorDefault, &context);
    BOOL isMutable = [self isKindOfClass: [NSMutableData class]];
    [self release];
    CFDataRef data = CFDataCreateWithBytesNoCopy(kCFAllocatorDefault, bytes, (CFIndex) length, allocator);
    CFRelease(allocator);
    if (isMutable && data != NULL) {
        // A mutable data owns growable storage: the bytes are copied and given back now.
        CFMutableDataRef copy = CFDataCreateMutableCopy(kCFAllocatorDefault, 0, data);
        CFRelease(data);
        return (id) copy;
    }
    return (id) data;
}

@end

// MARK: - Private methods

@implementation NSArray (WebKitSPI)

// The array without the objects that are in other (compared with -isEqual:), in order.
- (NSArray *) arrayByExcludingObjectsInArray: (NSArray *) other {
    if ([other count] == 0)
        return [[self copy] autorelease];
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [self count]];
    for (id object in self) {
        if (![other containsObject: object])
            [result addObject: object];
    }
    return result;
}

@end

@implementation NSLocale (WebKitSPI)

// The language the device is set to: the user's first preferred language.
+ (NSString *) _deviceLanguage {
    NSString *language = [[NSLocale preferredLanguages] firstObject];
    return language != nil ? language : @"en";
}

@end

@implementation NSUndoManager (WebKitSPI)

// AppKit's end-of-event hook, which closes the undo group the event opened; WebCore calls
// it to close a group early. Darling's undo manager closes event groups itself when the
// run loop finishes the event, so there is nothing to do here.
- (void) _processEndOfEventNotification: (NSNotification *) notification {
}

@end
