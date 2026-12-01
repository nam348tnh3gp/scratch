/* getgrent/setgrent/endgrent và getpwent/setpwent/endpwent chỉ có từ Android API 26: NDK API 24 không khai báo
 * và libc không export. Termux vá thẳng sysroot NDK bằng stub rỗng (file ndk-patches/NDK_VERSION/grp.h.patch);
 * ở đây chèn bằng -include. Hệ quả: bash completion không gợi ý tên nhóm/người dùng, vốn vô nghĩa trên Android.
 * LƯU Ý: không viết chuỗi sao-gạch-chéo (đóng comment) vào đây, nó sẽ kết thúc comment sớm. */
#ifndef SCRATCH_COMPAT_GRP_H
#define SCRATCH_COMPAT_GRP_H
#include <grp.h>
#include <pwd.h>
#if defined(__ANDROID__) && __ANDROID_API__ < 26
static inline void setgrent(void) {}
static inline struct group *getgrent(void) { return (struct group *)0; }
static inline void endgrent(void) {}
static inline void setpwent(void) {}
static inline struct passwd *getpwent(void) { return (struct passwd *)0; }
static inline void endpwent(void) {}
#endif
#endif
