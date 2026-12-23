#include <stdio.h>

int main(void)
{
#if defined(__aarch64__)
    puts("ARM64 probe passed");
#elif defined(__x86_64__)
    puts("x86_64 probe passed");
#else
#error Unsupported probe architecture
#endif
    return 0;
}
