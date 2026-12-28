#pragma once

#include <CoreServices/CoreServices.h>

typedef struct {
	FSEventStreamRef stream;
	dispatch_queue_t queue;
} transom_tree_watch;

transom_tree_watch *transom_watch_tree(const char *root, double latency, uintptr_t handle);
void transom_stop_watching_tree(transom_tree_watch *watch);
