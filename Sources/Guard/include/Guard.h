#import <Foundation/Foundation.h>
/// Runs something that may raise an Objective-C exception, which Swift cannot catch. Gives the reason if it did, or nil.
NSString *_Nullable attempt(void (NS_NOESCAPE ^_Nonnull work)(void));
