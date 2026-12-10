// The ARM64 JIT compiler of RandomX calls __clear_cache, and the iOS SDK has no library that exports it: a program linked with the static
// library of iOS fails with "Undefined symbols ___clear_cache". It is the function of compiler-rt that flushes the instruction cache, and on Apple
// platforms that is sys_icache_invalidate(). The definition is weak, so a library that does export __clear_cache wins.
#include <libkern/OSCacheControl.h>

#include <cstddef>

extern "C" __attribute__((weak, visibility("hidden"))) void __clear_cache(char *begin, char *end) {
  sys_icache_invalidate(begin, static_cast<std::size_t>(end - begin));
}
