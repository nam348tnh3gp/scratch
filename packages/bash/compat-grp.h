/* setgrent/getgrent/endgrent chỉ có từ Android API 26; NDK API 24 không khai báo và libc không export.
 * Stub rỗng (không có nhóm nào): chỉ làm mất gợi ý tên nhóm của bash completion, vốn vô nghĩa trên Android. */
#ifndef SCRATCH_COMPAT_GRP_H
#define SCRATCH_COMPAT_GRP_H
#include <grp.h>
#if defined(__ANDROID__) && __ANDROID_API__ < 26
static inline void setgrent(void) {}
static inline struct group *getgrent(void) { return (struct group *)0; }
static inline void endgrent(void) {}
#endif
#endif
