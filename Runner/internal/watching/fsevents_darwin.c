#include "fsevents_darwin.h"
#include "_cgo_export.h"

static void transom_tree_changed(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                                 const FSEventStreamEventFlags *flags, const FSEventStreamEventId *ids) {
	transomTreeChanged((uintptr_t)info, count, (char **)paths, (uint32_t *)flags);
}

static void transom_nothing(void *info) {}

void transom_stop_watching_tree(transom_tree_watch *watch) {
	if (watch->stream != NULL) {
		FSEventStreamStop(watch->stream);
		FSEventStreamInvalidate(watch->stream);
		// Waits for a callback that's under way, which still uses the handle.
		dispatch_sync_f(watch->queue, NULL, transom_nothing);
		FSEventStreamRelease(watch->stream);
	}
	dispatch_release(watch->queue);
	free(watch);
}

transom_tree_watch *transom_watch_tree(const char *root, double latency, uintptr_t handle) {
	transom_tree_watch *watch = calloc(1, sizeof(*watch));
	watch->queue = dispatch_queue_create("transom.files", DISPATCH_QUEUE_SERIAL);
	CFStringRef path = CFStringCreateWithFileSystemRepresentation(NULL, root);
	if (path == NULL) {
		transom_stop_watching_tree(watch);
		return NULL;
	}
	CFArrayRef paths = CFArrayCreate(NULL, (const void **)&path, 1, &kCFTypeArrayCallBacks);
	FSEventStreamContext context = {0, (void *)handle, NULL, NULL, NULL};
	// Without the flag for each file, it names only folders, which is far less to hear during a
	// package install.
	watch->stream = FSEventStreamCreate(NULL, transom_tree_changed, &context, paths, kFSEventStreamEventIdSinceNow,
	                                    latency, kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot);
	CFRelease(paths);
	CFRelease(path);
	if (watch->stream == NULL) {
		transom_stop_watching_tree(watch);
		return NULL;
	}
	FSEventStreamSetDispatchQueue(watch->stream, watch->queue);
	if (!FSEventStreamStart(watch->stream)) {
		transom_stop_watching_tree(watch);
		return NULL;
	}
	return watch;
}
