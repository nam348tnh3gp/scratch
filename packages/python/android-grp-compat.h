/* Tương đương grp.h.patch trong ndk-patches của Termux: bionic chỉ có getgrent/setgrent/endgrent từ API 26.
 * Termux vá thẳng sysroot NDK bằng các hàm static trả về rỗng; ở đây nạp bằng -include khi biên dịch Python.
 * QUAN TRỌNG: tệp này KHÔNG được #include header hệ thống nào. Nó được nạp trước pyconfig.h, nên nếu kéo theo
 * <grp.h>/<sys/cdefs.h> thì cờ _GNU_SOURCE của Python đến quá trễ và strerror_r bị khai báo kiểu XSI (int)
 * thay vì GNU (char *), làm Python/fileutils.c lỗi biên dịch. */
#ifndef SCRATCH_ANDROID_GRP_COMPAT_H
#define SCRATCH_ANDROID_GRP_COMPAT_H
#if defined(__ANDROID__) && __ANDROID_API__ < 26
struct group;
static inline struct group *getgrent(void) { return 0; }
static inline void setgrent(void) {}
static inline void endgrent(void) {}
#endif
#endif
