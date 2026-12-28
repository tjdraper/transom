package addresses

/*
#cgo LDFLAGS: -framework SystemConfiguration -framework CoreFoundation
#include <SystemConfiguration/SystemConfiguration.h>
#include <dispatch/dispatch.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct {
	SCDynamicStoreRef store;
	dispatch_queue_t queue;
	int fd;
} transom_address_watch;

// A byte in the pipe is enough, and one that doesn't fit means unread ones are already there.
static void transom_addresses_changed(SCDynamicStoreRef store, CFArrayRef keys, void *info) {
	(void)write(((transom_address_watch *)info)->fd, "", 1);
}

static void transom_nothing(void *info) {}

static void transom_stop_watching_addresses(transom_address_watch *watch) {
	if (watch->store != NULL) {
		SCDynamicStoreSetDispatchQueue(watch->store, NULL);
		// Waits for a callback that's under way, which still uses the watch.
		dispatch_sync_f(watch->queue, NULL, transom_nothing);
		CFRelease(watch->store);
	}
	dispatch_release(watch->queue);
	free(watch);
}

// Returns NULL when it can't watch, with SystemConfiguration's error in failure.
static transom_address_watch *transom_watch_addresses(int fd, int *failure) {
	transom_address_watch *watch = calloc(1, sizeof(*watch));
	watch->fd = fd;
	watch->queue = dispatch_queue_create("transom.addresses", DISPATCH_QUEUE_SERIAL);
	SCDynamicStoreContext context = {0, watch, NULL, NULL, NULL};
	watch->store = SCDynamicStoreCreate(NULL, CFSTR("transom"), transom_addresses_changed, &context);
	// Split in two, since a star and a slash together would end this Go comment.
	const void *names[] = {CFSTR("State:/Network/Interface/.*" "/IPv4"), CFSTR("State:/Network/Interface/.*" "/IPv6")};
	CFArrayRef patterns = CFArrayCreate(NULL, names, 2, &kCFTypeArrayCallBacks);
	int watching = watch->store != NULL && SCDynamicStoreSetNotificationKeys(watch->store, NULL, patterns) &&
	               SCDynamicStoreSetDispatchQueue(watch->store, watch->queue);
	*failure = SCError();
	CFRelease(patterns);
	if (!watching) {
		transom_stop_watching_addresses(watch);
		return NULL;
	}
	return watch;
}
*/
import "C"

import (
	"context"
	"fmt"
	"os"
)

// Watch sends when the computer's addresses change, until ctx is cancelled. It closes the channel
// when it stops. A routing socket would need no cgo, but macOS reports every failed route lookup
// on it, which would wake the runner constantly.
func Watch(ctx context.Context) (<-chan struct{}, error) {
	// The callback writes to a pipe, since a C function defined here can't call into Go.
	announcements, written, err := os.Pipe()
	if err != nil {
		return nil, fmt.Errorf("opening a pipe for address changes: %w", err)
	}
	raw, err := written.SyscallConn()
	if err != nil {
		_, _ = announcements.Close(), written.Close()
		return nil, fmt.Errorf("opening a pipe for address changes: %w", err)
	}
	var watch *C.transom_address_watch
	var failure C.int
	if err := raw.Control(func(fd uintptr) { watch = C.transom_watch_addresses(C.int(fd), &failure) }); err != nil || watch == nil {
		_, _ = announcements.Close(), written.Close()
		return nil, fmt.Errorf("SystemConfiguration refused to watch addresses, error %d", int(failure))
	}
	context.AfterFunc(ctx, func() {
		C.transom_stop_watching_addresses(watch)
		_ = written.Close()
	})
	changes := make(chan struct{}, 1)
	go func() {
		defer close(changes)
		defer func() { _ = announcements.Close() }()
		buffer := make([]byte, 64)
		for {
			if _, err := announcements.Read(buffer); err != nil {
				return
			}
			signal(changes)
		}
	}()
	return changes, nil
}
