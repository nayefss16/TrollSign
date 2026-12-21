//
//  SigningBridge.h
//  TrollSign
//  Created by nayefss16
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^SigningCompletionHandler)(BOOL success, NSString * _Nullable errorMessage);

@interface SigningBridge : NSObject

+ (void)signWithInputPath:(NSString *)inputPath
               outputPath:(nullable NSString *)outputPath
                  p12Path:(NSString *)p12Path
      mobileProvisionPath:(NSString *)mobileProvisionPath
                 password:(NSString *)password
                 bundleID:(nullable NSString *)bundleID
              displayName:(nullable NSString *)displayName
            bundleVersion:(nullable NSString *)bundleVersion
                dylibPath:(nullable NSString *)dylibPath
              forceResign:(BOOL)forceResign
          removeProvision:(BOOL)removeProvision
               completion:(SigningCompletionHandler)completion
NS_SWIFT_NAME(sign(withInputPath:outputPath:p12Path:mobileProvisionPath:password:bundleID:displayName:bundleVersion:dylibPath:forceResign:removeProvision:completion:));

+ (BOOL)validateP12AtPath:(NSString *)p12Path
                 password:(NSString *)password
             errorMessage:(NSString * _Nullable * _Nullable)errorMessage
NS_SWIFT_NAME(validateP12(atPath:password:errorMessage:));

+ (BOOL)generateSelfSignedCertificateToCertPath:(NSString *)certPath
                                        keyPath:(NSString *)keyPath
                                     commonName:(NSString *)commonName
                                   errorMessage:(NSString * _Nullable * _Nullable)errorMessage
NS_SWIFT_NAME(generateSelfSignedCertificate(toCertPath:keyPath:commonName:errorMessage:));

@end

NS_ASSUME_NONNULL_END
