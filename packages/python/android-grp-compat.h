/* Tương đương grp.h.patch trong ndk-patches của Termux: bionic chỉ có getgrent/setgrent/endgrent từ API 26.
 * Termux vá thẳng sysroot NDK bằng các hàm static trả về rỗng; ở đây nạp bằng -include chỉ khi biên dịch Python,
 * không sửa NDK. Với API >= 26 hàm có sẵn nên không định nghĩa lại. */
#ifndef SCRATCH_ANDROID_GRP_COMPAT_H
#define SCRATCH_ANDROID_GRP_COMPAT_H
#if defined(__ANDROID__) && __ANDROID_API__ < 26
#include <grp.h>
static inline struct group *getgrent(void) { return 0; }
static inline void setgrent(void) {}
static inline void endgrent(void) {}
#endif
#endif
