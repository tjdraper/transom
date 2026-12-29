#pragma once

#if __has_include(<swift/bridging>)
#include <swift/bridging>
#define TRANSOM_SHARED_REFERENCE(retain, release) SWIFT_SHARED_REFERENCE(retain, release)
#define TRANSOM_RETURNS_RETAINED SWIFT_RETURNS_RETAINED
#define TRANSOM_INDEPENDENT_VALUE SWIFT_RETURNS_INDEPENDENT_VALUE
#else
#define TRANSOM_SHARED_REFERENCE(retain, release)
#define TRANSOM_RETURNS_RETAINED
#define TRANSOM_INDEPENDENT_VALUE
#endif
