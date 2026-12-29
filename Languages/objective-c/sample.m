// A sample of Objective-C, for the tests.
#import <Foundation/Foundation.h>
#import "Order.h"
@import UIKit;

#define ORDER_LIMIT 64
#define ORDLog(fmt, ...) NSLog((@"[orders] " fmt), ##__VA_ARGS__)

typedef enum : NSInteger {
    OrderStateOpen,
    OrderStatePaid = 1 << 2,
} OrderState;

typedef void (^OrderHandler)(BOOL done, NSError * _Nullable error);
static NSString * const OrderDomain = @"orders";

@class Customer;

@protocol Priced <NSObject>
@required
- (double)total;
@optional
- (void)reprice;
@end

@interface Order : NSObject <Priced, NSCopying> {
    @private
    NSUInteger _count;
}

@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, weak, nullable) Customer *customer;
@property (class, nonatomic, getter=isReady) BOOL ready;
@property (nonatomic, weak) IBOutlet UILabel *label API_AVAILABLE(ios(17.0));

- (instancetype)initWithIdentifier:(NSString *)identifier NS_DESIGNATED_INITIALIZER;
+ (nullable instancetype)orderNamed:(NSString *)name count:(NSUInteger)count;

@end

@interface Order (Printing)
- (void)printWithCompletion:(OrderHandler)completion;
@end

#pragma mark - Implementation

@implementation Order

@synthesize identifier = _identifier;

- (instancetype)initWithIdentifier:(NSString *)identifier {
    if ((self = [super init])) {
        _identifier = [identifier copy];
    }
    return self;
}

+ (instancetype)orderNamed:(NSString *)name count:(NSUInteger)count {
    Order *order = [[self alloc] initWithIdentifier:name];
    order->_count = MIN(count, ORDER_LIMIT);
    return order;
}

- (double)total {
    /* Literals of every kind */
    NSArray<NSNumber *> *prices = @[@1, @2.5f, @(3 * 4), @YES, @'x'];
    NSDictionary *names = @{@"first": prices[0], @"rate": @(M_PI)};
    char letter = '\n';
    double sum = 0x1Fu + .5e-3;

    BOOL (^isLarge)(double) = ^BOOL(double amount) { return amount >= 100.0; };
    for (NSNumber *price in prices) {
        sum += price.doubleValue;
    }
    ORDLog(@"%@ has %lu\t%.2f", names[@"first"], (unsigned long)_count, sum);
    return sum > 0 ? sum : -1;
}

- (void)printWithCompletion:(OrderHandler)completion {
    __weak typeof(self) weakSelf = self;
    __block NSInteger tries = 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.customer == nil) return;
        @synchronized (strongSelf) {
            tries++;
        }
    });

    @autoreleasepool {
        SEL action = @selector(initWithIdentifier:);
        Protocol *priced = @protocol(Priced);
        const char *type = @encode(NSRange);
        NSAssert([self respondsToSelector:action], @"%s %@", type, priced);
    }

    @try {
        @throw [NSException exceptionWithName:OrderDomain reason:nil userInfo:nil];
    } @catch (NSException *exception) {
        completion(NO, NULL);
    } @finally {
        Order.ready = YES;
    }

    if (@available(iOS 17.0, macOS 14.0, *)) {
        id<Priced> item = self;
        Class kind = [item class];
    }
}

@end
