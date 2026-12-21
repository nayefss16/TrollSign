//
//  ZSignBridge.h
//  TrollSign
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^ZSignCompletionHandler)(BOOL success, NSString * _Nullable errorMessage);

@interface ZSignBridge : NSObject

/// Signs an `.ipa` file or `.app` bundle directory asynchronously on a background queue.
/// - Parameters:
///   - inputPath: Path to an `.ipa` archive or an extracted `.app` directory (or folder containing `Payload/*.app`).
///   - outputPath: Destination path for the signed `.ipa` archive (optional if signing a folder in-place).
///   - p12Path: Path to the `.p12` certificate / private key file.
///   - mobileProvisionPath: Path to the `.mobileprovision` file.
///   - password: Password for the `.p12` file (pass empty string if none).
///   - bundleID: Optional override for `CFBundleIdentifier`.
///   - displayName: Optional override for `CFBundleDisplayName`.
///   - bundleVersion: Optional override for `CFBundleShortVersionString` / `CFBundleVersion`.
///   - dylibPath: Optional path to a `.dylib` file to inject into the main binary.
///   - forceResign: When YES, forces re-signing all binaries without reusing signature cache.
///   - removeProvision: When YES, strips `embedded.mobileprovision` after signing.
///   - completion: Invoked on the main queue with `(success, errorMessage)`.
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
               completion:(ZSignCompletionHandler)completion
NS_SWIFT_NAME(sign(withInputPath:outputPath:p12Path:mobileProvisionPath:password:bundleID:displayName:bundleVersion:dylibPath:forceResign:removeProvision:completion:));

/// Validates that a `.p12` file can be unlocked with the provided password via OpenSSL.
+ (BOOL)validateP12AtPath:(NSString *)p12Path
                 password:(NSString *)password
             errorMessage:(NSString * _Nullable * _Nullable)errorMessage
NS_SWIFT_NAME(validateP12(atPath:password:errorMessage:));

/// Generates a local self-signed RSA-2048 TLS certificate and private key in PEM format using OpenSSL.
+ (BOOL)generateSelfSignedCertificateToCertPath:(NSString *)certPath
                                        keyPath:(NSString *)keyPath
                                     commonName:(NSString *)commonName
                                   errorMessage:(NSString * _Nullable * _Nullable)errorMessage
NS_SWIFT_NAME(generateSelfSignedCertificate(toCertPath:keyPath:commonName:errorMessage:));

@end

NS_ASSUME_NONNULL_END
