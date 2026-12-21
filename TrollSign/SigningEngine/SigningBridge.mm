//
//  SigningBridge.mm
//  TrollSign
//  Created by nayefss16
//

#import "SigningBridge.h"

#include "common.h"
#include "bundle.h"
#include "macho.h"
#include "openssl.h"
#include "archive.h"

#if __has_include(<OpenSSL/pem.h>)
#include <OpenSSL/pem.h>
#include <OpenSSL/pkcs12.h>
#include <OpenSSL/err.h>
#include <OpenSSL/provider.h>
#include <OpenSSL/x509.h>
#include <OpenSSL/x509v3.h>
#include <OpenSSL/evp.h>
#include <OpenSSL/rsa.h>
#else
#include <openssl/pem.h>
#include <openssl/pkcs12.h>
#include <openssl/err.h>
#include <openssl/provider.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>
#include <openssl/evp.h>
#include <openssl/rsa.h>
#endif

static dispatch_queue_t SigningSerialQueue(void) {
    static dispatch_queue_t queue = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.trollsign.signing.serial", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

static NSString *CleanEngineErrorString(const std::string &raw, NSString *fallback) {
    if (raw.empty()) {
        return fallback;
    }
    NSString *str = [NSString stringWithUTF8String:raw.c_str()];
    if (!str) {
        return fallback;
    }
    str = [str stringByReplacingOccurrencesOfString:@">>> " withString:@""];
    str = [str stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return str.length > 0 ? str : fallback;
}

static NSString *LastOpenSSLError(NSString *fallback) {
    unsigned long code = ERR_get_error();
    if (code == 0) {
        return fallback;
    }
    char buf[256] = { 0 };
    ERR_error_string_n(code, buf, sizeof(buf));
    ERR_clear_error();
    NSString *msg = [NSString stringWithUTF8String:buf];
    return msg.length > 0 ? msg : fallback;
}

@implementation SigningBridge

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
               completion:(SigningCompletionHandler)completion {
    dispatch_async(SigningSerialQueue(), ^{
        NSString *errorText = nil;
        BOOL ok = [self signSynchronouslyWithInputPath:inputPath
                                            outputPath:outputPath
                                               p12Path:p12Path
                                   mobileProvisionPath:mobileProvisionPath
                                              password:password
                                              bundleID:bundleID
                                           displayName:displayName
                                         bundleVersion:bundleVersion
                                             dylibPath:dylibPath
                                           forceResign:forceResign
                                       removeProvision:removeProvision
                                          errorMessage:&errorText];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(ok, errorText);
        });
    });
}

+ (BOOL)signSynchronouslyWithInputPath:(NSString *)inputPath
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
                          errorMessage:(NSString * _Nullable * _Nullable)errorMessage {
    ZLog::SetLogLever(ZLog::E_INFO);
    ZLog::BeginErrorCapture();

    std::string strInput = inputPath ? [inputPath fileSystemRepresentation] : "";
    std::string strOutput = outputPath ? [outputPath fileSystemRepresentation] : "";
    std::string strP12 = p12Path ? [p12Path fileSystemRepresentation] : "";
    std::string strProv = mobileProvisionPath ? [mobileProvisionPath fileSystemRepresentation] : "";
    std::string strPass = password ? [password UTF8String] : "";
    std::string strBundleId = (bundleID.length > 0) ? [bundleID UTF8String] : "";
    std::string strDisplayName = (displayName.length > 0) ? [displayName UTF8String] : "";
    std::string strBundleVersion = (bundleVersion.length > 0) ? [bundleVersion UTF8String] : "";

    std::vector<std::string> arrDylibs;
    std::vector<std::string> arrRemoveDylibs;
    if (dylibPath.length > 0) {
        std::string strDylib = [dylibPath fileSystemRepresentation];
        if (!ZFile::IsFileExists(strDylib.c_str())) {
            std::string captured = ZLog::EndErrorCapture();
            if (errorMessage) {
                *errorMessage = [NSString stringWithFormat:@"Dylib file not found at %@", dylibPath];
            }
            return NO;
        }
        ZMachO dylibMachO;
        if (!dylibMachO.Init(strDylib.c_str())) {
            std::string captured = ZLog::EndErrorCapture();
            if (errorMessage) {
                *errorMessage = CleanEngineErrorString(captured, @"Invalid dylib file (not a valid Mach-O binary).");
            }
            return NO;
        }
        arrDylibs.push_back(strDylib);
    }

    if (strInput.empty() || !ZFile::IsFileExists(strInput.c_str())) {
        std::string captured = ZLog::EndErrorCapture();
        if (errorMessage) {
            *errorMessage = CleanEngineErrorString(captured, @"Input IPA or app bundle does not exist.");
        }
        return NO;
    }

    if (strP12.empty() || !ZFile::IsFileExists(strP12.c_str())) {
        std::string captured = ZLog::EndErrorCapture();
        if (errorMessage) {
            *errorMessage = CleanEngineErrorString(captured, @"Certificate (.p12) file is missing.");
        }
        return NO;
    }

    if (strProv.empty() || !ZFile::IsFileExists(strProv.c_str())) {
        std::string captured = ZLog::EndErrorCapture();
        if (errorMessage) {
            *errorMessage = CleanEngineErrorString(captured, @"Provisioning profile (.mobileprovision) file is missing.");
        }
        return NO;
    }

    ZSignAsset asset;
    if (!asset.Init("", strP12, strProv, "", strPass, false, true, false)) {
        std::string captured = ZLog::EndErrorCapture();
        if (errorMessage) {
            *errorMessage = CleanEngineErrorString(captured, @"Failed to initialize signing certificate. Check your .p12 password and provisioning profile.");
        }
        return NO;
    }

    bool bZipFile = ZFile::IsZipFile(strInput.c_str());
    bool bTempFolder = false;
    std::string strFolder = strInput;

    if (bZipFile) {
        NSString *tempWorkDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                 [NSString stringWithFormat:@"sign_work_%@", NSUUID.UUID.UUIDString]];
        strFolder = [tempWorkDir fileSystemRepresentation];
        bTempFolder = true;

        if (!Zip::Extract(strInput.c_str(), strFolder.c_str())) {
            ZFile::RemoveFolder(strFolder.c_str());
            std::string captured = ZLog::EndErrorCapture();
            if (errorMessage) {
                *errorMessage = CleanEngineErrorString(captured, @"Failed to extract IPA archive.");
            }
            return NO;
        }
    }

    ZBundle bundle;
    bool bEnableCache = !bTempFolder && !forceResign;
    bool bForce = forceResign || bTempFolder;
    bool bWeakInject = true;

    bool bSigned = bundle.SignFolder(&asset,
                                     strFolder,
                                     strBundleId,
                                     strBundleVersion,
                                     strDisplayName,
                                     arrDylibs,
                                     arrRemoveDylibs,
                                     bForce,
                                     bWeakInject,
                                     bEnableCache,
                                     removeProvision);

    bool bResult = bSigned;
    if (bSigned && !strOutput.empty()) {
        size_t pos = bundle.m_strAppFolder.rfind("Payload");
        if (pos != std::string::npos && pos > 0) {
            std::string strBaseFolder = bundle.m_strAppFolder.substr(0, pos - 1);
            ZFile::RemoveFile(strOutput.c_str());
            if (!Zip::Archive(strBaseFolder.c_str(), strOutput.c_str(), 1)) {
                ZLog::Error(">>> Failed to archive signed IPA.\n");
                bResult = false;
            }
        } else {
            ZLog::Error(">>> Could not locate Payload directory inside extracted IPA.\n");
            bResult = false;
        }
    }

    if (bTempFolder) {
        ZFile::RemoveFolder(strFolder.c_str());
    }

    std::string captured = ZLog::EndErrorCapture();
    if (!bResult && errorMessage) {
        *errorMessage = CleanEngineErrorString(captured, @"Code signing failed.");
    }
    return bResult ? YES : NO;
}

+ (BOOL)validateP12AtPath:(NSString *)p12Path
                 password:(NSString *)password
             errorMessage:(NSString * _Nullable * _Nullable)errorMessage {
    if (p12Path.length == 0) {
        if (errorMessage) *errorMessage = @"No .p12 file configured.";
        return NO;
    }

    OSSL_PROVIDER_load(NULL, "default");
    OSSL_PROVIDER_load(NULL, "legacy");

    const char *cPath = [p12Path fileSystemRepresentation];
    const char *cPass = password ? [password UTF8String] : "";

    BIO *bio = BIO_new_file(cPath, "rb");
    if (!bio) {
        if (errorMessage) *errorMessage = @"Unable to open .p12 file.";
        return NO;
    }

    PKCS12 *p12 = d2i_PKCS12_bio(bio, NULL);
    BIO_free(bio);
    if (!p12) {
        if (errorMessage) *errorMessage = LastOpenSSLError(@"File is not a valid PKCS#12 (.p12) archive.");
        return NO;
    }

    EVP_PKEY *pkey = NULL;
    X509 *cert = NULL;
    STACK_OF(X509) *ca = NULL;
    int parsed = PKCS12_parse(p12, cPass, &pkey, &cert, &ca);
    PKCS12_free(p12);

    if (ca) {
        sk_X509_pop_free(ca, X509_free);
    }
    BOOL valid = (parsed == 1 && pkey != NULL);
    if (pkey) EVP_PKEY_free(pkey);
    if (cert) X509_free(cert);

    if (!valid && errorMessage) {
        *errorMessage = LastOpenSSLError(@"Invalid .p12 password or corrupted certificate.");
    }
    return valid;
}

+ (BOOL)generateSelfSignedCertificateToCertPath:(NSString *)certPath
                                        keyPath:(NSString *)keyPath
                                     commonName:(NSString *)commonName
                                   errorMessage:(NSString * _Nullable * _Nullable)errorMessage {
    OSSL_PROVIDER_load(NULL, "default");

    EVP_PKEY *pkey = EVP_RSA_gen(2048);
    if (!pkey) {
        if (errorMessage) *errorMessage = LastOpenSSLError(@"Failed to generate RSA-2048 key.");
        return NO;
    }

    X509 *x509 = X509_new();
    if (!x509) {
        EVP_PKEY_free(pkey);
        if (errorMessage) *errorMessage = @"Failed to allocate X509 certificate.";
        return NO;
    }

    X509_set_version(x509, 2);
    ASN1_INTEGER_set(X509_get_serialNumber(x509), (long)(arc4random() & 0x7FFFFFFF));
    X509_gmtime_adj(X509_getm_notBefore(x509), -86400L);
    X509_gmtime_adj(X509_getm_notAfter(x509), 31536000L * 2L);
    X509_set_pubkey(x509, pkey);

    X509_NAME *name = X509_get_subject_name(x509);
    const char *cn = (commonName.length > 0) ? [commonName UTF8String] : "localhost";
    X509_NAME_add_entry_by_txt(name, "C", MBSTRING_ASC, (const unsigned char *)"US", -1, -1, 0);
    X509_NAME_add_entry_by_txt(name, "O", MBSTRING_ASC, (const unsigned char *)"TrollSign Local", -1, -1, 0);
    X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)cn, -1, -1, 0);
    X509_set_issuer_name(x509, name);

    X509V3_CTX ctx;
    X509V3_set_ctx_nodb(&ctx);
    X509V3_set_ctx(&ctx, x509, x509, NULL, NULL, 0);

    NSString *sanValue = [NSString stringWithFormat:@"DNS:localhost,DNS:%@,IP:127.0.0.1", commonName.length > 0 ? commonName : @"localhost"];
    X509_EXTENSION *sanExt = X509V3_EXT_conf_nid(NULL, &ctx, NID_subject_alt_name, [sanValue UTF8String]);
    if (sanExt) {
        X509_add_ext(x509, sanExt, -1);
        X509_EXTENSION_free(sanExt);
    }

    if (X509_sign(x509, pkey, EVP_sha256()) == 0) {
        X509_free(x509);
        EVP_PKEY_free(pkey);
        if (errorMessage) *errorMessage = LastOpenSSLError(@"Failed to sign local TLS certificate.");
        return NO;
    }

    BIO *certBio = BIO_new_file([certPath fileSystemRepresentation], "wb");
    BIO *keyBio = BIO_new_file([keyPath fileSystemRepresentation], "wb");
    if (!certBio || !keyBio) {
        if (certBio) BIO_free(certBio);
        if (keyBio) BIO_free(keyBio);
        X509_free(x509);
        EVP_PKEY_free(pkey);
        if (errorMessage) *errorMessage = @"Failed to open PEM output files for writing.";
        return NO;
    }

    BOOL ok = (PEM_write_bio_X509(certBio, x509) == 1) &&
              (PEM_write_bio_PrivateKey(keyBio, pkey, NULL, NULL, 0, NULL, NULL) == 1);

    BIO_free(certBio);
    BIO_free(keyBio);
    X509_free(x509);
    EVP_PKEY_free(pkey);

    if (!ok && errorMessage) {
        *errorMessage = LastOpenSSLError(@"Failed to write TLS PEM files.");
    }
    return ok;
}

@end
