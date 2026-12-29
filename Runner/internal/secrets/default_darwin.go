package secrets

/*
#cgo LDFLAGS: -framework Security -framework CoreFoundation
#include <Security/Security.h>
#include <stdlib.h>
#include <string.h>

// Returns NULL for an account that isn't UTF-8.
static CFMutableDictionaryRef transom_secret(const char *account) {
	CFStringRef name = CFStringCreateWithCString(NULL, account, kCFStringEncodingUTF8);
	if (name == NULL) {
		return NULL;
	}
	CFMutableDictionaryRef item =
	    CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFDictionarySetValue(item, kSecClass, kSecClassGenericPassword);
	CFDictionarySetValue(item, kSecAttrService, CFSTR("Transom"));
	CFDictionarySetValue(item, kSecAttrAccount, name);
	CFRelease(name);
	return item;
}

static OSStatus transom_load_secret(const char *account, void **bytes, long *length) {
	CFMutableDictionaryRef item = transom_secret(account);
	if (item == NULL) {
		return errSecParam;
	}
	CFDictionarySetValue(item, kSecReturnData, kCFBooleanTrue);
	CFTypeRef found = NULL;
	OSStatus status = SecItemCopyMatching(item, &found);
	CFRelease(item);
	if (status != errSecSuccess) {
		return status;
	}
	*length = CFDataGetLength(found);
	*bytes = malloc(*length + 1);
	memcpy(*bytes, CFDataGetBytePtr(found), *length);
	CFRelease(found);
	return status;
}

static OSStatus transom_add_secret(const char *account, const void *bytes, long length) {
	CFMutableDictionaryRef item = transom_secret(account);
	if (item == NULL) {
		return errSecParam;
	}
	CFDataRef secret = CFDataCreate(NULL, bytes, length);
	CFDictionarySetValue(item, kSecValueData, secret);
	CFRelease(secret);
	OSStatus status = SecItemAdd(item, NULL);
	CFRelease(item);
	return status;
}

static OSStatus transom_delete_secret(const char *account) {
	CFMutableDictionaryRef item = transom_secret(account);
	if (item == NULL) {
		return errSecParam;
	}
	OSStatus status = SecItemDelete(item);
	CFRelease(item);
	return status;
}
*/
import "C"

import (
	"errors"
	"fmt"
	"unsafe"
)

const (
	errSecSuccess      = 0
	errSecItemNotFound = -25300
)

// For is where a program keeps the keys that go with its data folder. Each folder has its own, so a
// runner started on another one is another runner.
func For(dataFolder string) Store {
	return keychain{prefix: dataFolder + "/"}
}

type keychain struct {
	prefix string
}

func (k keychain) Load(name string) ([]byte, error) {
	account := C.CString(k.prefix + name)
	defer C.free(unsafe.Pointer(account))
	var bytes unsafe.Pointer
	var length C.long
	status := int(C.transom_load_secret(account, &bytes, &length)) //nolint:gocritic // dupSubExpr: it is in what cgo writes for this call.
	switch status {
	case errSecSuccess:
		defer C.free(bytes)
		return C.GoBytes(bytes, C.int(length)), nil
	case errSecItemNotFound:
		return nil, ErrNone
	default:
		return nil, fmt.Errorf("the Keychain refused to give a key, error %d", status)
	}
}

func (k keychain) Save(name string, secret []byte) error {
	if len(secret) == 0 {
		return errors.New("there's no key to keep")
	}
	if err := k.Delete(name); err != nil {
		return err
	}
	account := C.CString(k.prefix + name)
	defer C.free(unsafe.Pointer(account))
	if status := C.transom_add_secret(account, unsafe.Pointer(&secret[0]), C.long(len(secret))); status != errSecSuccess {
		return fmt.Errorf("the Keychain refused to keep a key, error %d", int(status))
	}
	return nil
}

func (k keychain) Delete(name string) error {
	account := C.CString(k.prefix + name)
	defer C.free(unsafe.Pointer(account))
	if status := C.transom_delete_secret(account); status != errSecSuccess && status != errSecItemNotFound {
		return fmt.Errorf("the Keychain refused to delete a key, error %d", int(status))
	}
	return nil
}
