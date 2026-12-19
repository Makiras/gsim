// Compile this object without -march=x86-64-v3 and without LTO. The loader
// runs .preinit_array before jemalloc or C++ constructors can use AVX2.
#include <cpuid.h>
#include <unistd.h>

static int supports_v3(void) {
  unsigned a, b, c, d;
  const unsigned features = bit_SSE3 | bit_SSSE3 | bit_CMPXCHG16B | bit_SSE41 |
      bit_SSE42 | bit_POPCNT | bit_FMA | bit_MOVBE | bit_OSXSAVE | bit_AVX | bit_F16C;
  if (!__get_cpuid(1, &a, &b, &c, &d) || (c & features) != features)
    return 0;
  // OSXSAVE is set. Check that the OS actually saves XMM and YMM state.
  if ((__builtin_ia32_xgetbv(0) & 6) != 6)
    return 0;
  const unsigned extended = bit_LAHF_LM | bit_LZCNT;
  if (!__get_cpuid(0x80000001, &a, &b, &c, &d) || (c & extended) != extended)
    return 0;
  const unsigned leaf7 = bit_AVX2 | bit_BMI | bit_BMI2;
  return __get_cpuid_count(7, 0, &a, &b, &c, &d) && (b & leaf7) == leaf7;
}

static void check_cpu(void) {
  if (!supports_v3()) {
    static const char message[] = "gsim requires x86-64-v3 CPU and OS support; build from source on this host.\n";
    write(STDERR_FILENO, message, sizeof(message) - 1);
    _exit(1);
  }
}

__attribute__((used, section(".preinit_array")))
static void (*const preinit)(void) = check_cpu;
