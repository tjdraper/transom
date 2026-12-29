package presence

/*
#cgo CFLAGS: -x objective-c -fobjc-arc
#cgo LDFLAGS: -framework Foundation -framework LocalAuthentication
#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>

static void *transom_new_question(void) {
	return (__bridge_retained void *)[[LAContext alloc] init];
}

// Returns once the person has answered, or the question is withdrawn.
static int transom_ask(void *question, const char *reason) {
	@autoreleasepool {
		LAContext *context = (__bridge LAContext *)question;
		dispatch_semaphore_t answered = dispatch_semaphore_create(0);
		__block int isConfirmed = 0;
		[context evaluatePolicy:LAPolicyDeviceOwnerAuthentication
		        localizedReason:[NSString stringWithUTF8String:reason]
		                  reply:^(BOOL success, NSError *error) {
			isConfirmed = success ? 1 : 0;
			dispatch_semaphore_signal(answered);
		}];
		dispatch_semaphore_wait(answered, DISPATCH_TIME_FOREVER);
		return isConfirmed;
	}
}

static void transom_withdraw(void *question) {
	@autoreleasepool {
		[(__bridge LAContext *)question invalidate];
	}
}

static void transom_free_question(void *question) {
	CFRelease(question);
}
*/
import "C"

import (
	"context"
	"log/slog"
	"time"
	"unsafe"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	// answeringTakes is how long the question stays on the screen.
	answeringTakes = 2 * time.Minute

	// asking ends macOS's own sentence, which starts with what is asking.
	asking = "let a new device read and change files on this Mac"
)

// Screen has macOS ask for Touch ID or the account's password on the Mac's own screen.
type Screen struct {
	// ask reports whether the person confirmed, and stops asking when ctx is cancelled.
	ask  func(ctx context.Context) bool
	log  *slog.Logger
	turn chan struct{}
}

// New asks on the Mac's own screen.
func New(_ string, log *slog.Logger) *Screen {
	return &Screen{ask: askPerson, log: log, turn: make(chan struct{}, 1)}
}

// Kind is always the system's own.
func (s *Screen) Kind(context.Context) string {
	return System
}

// Prove asks the person, one question at a time.
func (s *Screen) Prove(ctx context.Context, given protocol.Presence) *protocol.Error {
	if given.Kind != System {
		return protocol.PresenceFailed()
	}
	select {
	case s.turn <- struct{}{}:
		defer func() { <-s.turn }()
	case <-ctx.Done():
		return protocol.Cancelled()
	}
	asked, stop := context.WithTimeout(ctx, answeringTakes)
	defer stop()
	if !s.ask(asked) {
		s.log.Warn("nobody confirmed on the Mac's screen")
		return protocol.PresenceFailed()
	}
	return nil
}

// Change refuses, since a Mac has no pairing password.
func (s *Screen) Change(context.Context, string, string) *protocol.Error {
	return protocol.NoPairingPassword()
}

func askPerson(ctx context.Context) bool {
	question := C.transom_new_question()
	defer C.transom_free_question(question)
	withdrawn := make(chan struct{})
	stop := context.AfterFunc(ctx, func() {
		defer close(withdrawn)
		C.transom_withdraw(question)
	})
	reason := C.CString(asking)
	defer C.free(unsafe.Pointer(reason))
	isConfirmed := C.transom_ask(question, reason) == 1
	if !stop() {
		// It still uses the question.
		<-withdrawn
	}
	return isConfirmed && ctx.Err() == nil
}
