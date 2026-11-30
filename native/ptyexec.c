/*
 * ptyexec - chạy một chương trình với stdout/stderr nối vào một PTY (terminal ảo) và
 * PTY đó là terminal điều khiển của nó. stdin của chương trình là một pipe thường.
 *
 * Nhờ vậy:
 *   - chương trình thấy isatty(1) == true nên tự bật màu (ls --color, grep --color...);
 *   - Ctrl+C thật sự tạo SIGINT cho cả nhóm tiến trình foreground (qua line discipline);
 *   - shell vẫn đọc lệnh từ pipe nên chạy KHÔNG tương tác (không prompt, không line-editing),
 *     giữ nguyên cách app hoạt động từ trước.
 *
 * Cách tạo PTY dựa trên termux-app (terminal-emulator/src/main/jni/termux.c),
 * giấy phép Apache 2.0: https://www.apache.org/licenses/LICENSE-2.0
 *
 * Dùng:  ptyexec [-r hàng] [-c cột] -- chương_trình [đối_số...]
 *
 * Luồng stdin của ptyexec (từ app) gồm byte dữ liệu thường, chuyển nguyên cho stdin của
 * chương trình, xen kẽ các khung điều khiển bắt đầu bằng byte 0x00:
 *   00 00        một byte 0x00 dữ liệu
 *   00 'C' <b>   ghi byte <b> vào PTY như thể gõ phím (vd 0x03 = Ctrl+C -> SIGINT)
 *   00 'W' <hàng> ';' <cột> ';'   đổi kích thước cửa sổ (số thập phân ASCII)
 *   00 'D'       đóng stdin của chương trình (EOF)
 * stdout của ptyexec là toàn bộ output PTY. Mã thoát = mã thoát của chương trình.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#include <dirent.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

#ifndef _POSIX_VDISABLE
#define _POSIX_VDISABLE 0
#endif

static int full_write(int fd, const char *buf, size_t n)
{
    while (n > 0) {
        ssize_t w = write(fd, buf, n);
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        buf += w;
        n -= (size_t) w;
    }
    return 0;
}

static void set_winsize(int fd, int rows, int cols)
{
    struct winsize sz;
    memset(&sz, 0, sizeof sz);
    sz.ws_row = (unsigned short) rows;
    sz.ws_col = (unsigned short) cols;
    ioctl(fd, TIOCSWINSZ, &sz);
}

static void die(const char *what)
{
    fprintf(stderr, "ptyexec: %s: %s\n", what, strerror(errno));
    exit(125);
}

/* Bộ đệm dữ liệu chờ ghi vào stdin của con. */
static char outbuf[8192];
static size_t outlen = 0;
static int child_stdin = -1; /* đầu ghi của pipe; -1 nếu đã đóng */

static void flush_child_stdin(void)
{
    if (outlen > 0 && child_stdin >= 0) {
        if (full_write(child_stdin, outbuf, outlen) < 0) {
            close(child_stdin);
            child_stdin = -1;
        }
    }
    outlen = 0;
}

static void put_data(char b)
{
    if (outlen == sizeof outbuf) flush_child_stdin();
    outbuf[outlen++] = b;
}

static void close_child_stdin(void)
{
    flush_child_stdin();
    if (child_stdin >= 0) {
        close(child_stdin);
        child_stdin = -1;
    }
}

int main(int argc, char **argv)
{
    int rows = 24, cols = 80, i = 1;
    for (; i < argc; i++) {
        if (strcmp(argv[i], "--") == 0) { i++; break; }
        if (strcmp(argv[i], "-r") == 0 && i + 1 < argc) rows = atoi(argv[++i]);
        else if (strcmp(argv[i], "-c") == 0 && i + 1 < argc) cols = atoi(argv[++i]);
        else break;
    }
    if (i >= argc) {
        fprintf(stderr, "usage: ptyexec [-r rows] [-c cols] -- prog [args...]\n");
        return 2;
    }
    char **prog = argv + i;
    if (rows < 1) rows = 24;
    if (cols < 1) cols = 80;

    signal(SIGPIPE, SIG_IGN);

    int master = open("/dev/ptmx", O_RDWR | O_CLOEXEC);
    if (master < 0) die("open /dev/ptmx");
    char slave_name[64];
    if (grantpt(master) || unlockpt(master) || ptsname_r(master, slave_name, sizeof slave_name))
        die("grantpt/unlockpt/ptsname_r");

    /* UTF-8, tắt flow control (Ctrl+S làm treo output), tắt echo (app tự in lệnh),
     * tắt Ctrl+Z và Ctrl+\ (shell không có job control nên sẽ đứng luôn). */
    struct termios tios;
    if (tcgetattr(master, &tios) == 0) {
        tios.c_iflag |= IUTF8;
        tios.c_iflag &= ~(IXON | IXOFF);
        tios.c_lflag &= ~(ECHO | ECHOE | ECHOK | ECHONL);
        tios.c_cc[VSUSP] = _POSIX_VDISABLE;
        tios.c_cc[VQUIT] = _POSIX_VDISABLE;
        tcsetattr(master, TCSANOW, &tios);
    }
    set_winsize(master, rows, cols);

    int cin[2];
    if (pipe(cin) < 0) die("pipe");

    pid_t pid = fork();
    if (pid < 0) die("fork");

    if (pid == 0) {
        /* Con: bỏ chặn mọi signal mà tiến trình Java của Android có thể đã chặn. */
        sigset_t all;
        sigfillset(&all);
        sigprocmask(SIG_UNBLOCK, &all, NULL);
        signal(SIGPIPE, SIG_DFL);

        close(master);
        close(cin[1]);
        setsid();

        /* Mở slave sau setsid() mà không có O_NOCTTY: nó thành terminal điều khiển. */
        int pts = open(slave_name, O_RDWR);
        if (pts < 0) _exit(126);
#ifdef TIOCSCTTY
        ioctl(pts, TIOCSCTTY, 0); /* nếu chưa tự thành ctty; lỗi thì bỏ qua */
#endif
        dup2(cin[0], 0);
        dup2(pts, 1);
        dup2(pts, 2);

        DIR *self_dir = opendir("/proc/self/fd");
        if (self_dir != NULL) {
            int self_fd = dirfd(self_dir);
            struct dirent *entry;
            while ((entry = readdir(self_dir)) != NULL) {
                int fd = atoi(entry->d_name);
                if (fd > 2 && fd != self_fd) close(fd);
            }
            closedir(self_dir);
        }

        execv(prog[0], prog);
        fprintf(stderr, "ptyexec: exec(\"%s\"): %s\n", prog[0], strerror(errno));
        _exit(127);
    }

    /* Cha */
    close(cin[0]);
    child_stdin = cin[1];
    fcntl(child_stdin, F_SETFD, FD_CLOEXEC);

    enum { S_DATA, S_ESC, S_CTRL, S_WIN } state = S_DATA;
    int win_vals[2] = {0, 0}, win_n = 0, win_cur = 0;

    int in_open = 1;      /* stdin của ptyexec (từ app) còn mở */
    int master_open = 1;  /* còn đọc được output PTY (EIO khi mọi slave đã đóng) */
    int child_exited = 0;
    int status = 0;
    int kill_ticks = -1;  /* đếm ngược tới SIGKILL sau khi app đóng kết nối */
    char buf[4096];

    for (;;) {
        struct pollfd fds[2];
        fds[0].fd = master_open ? master : -1;
        fds[0].events = POLLIN;
        fds[1].fd = in_open ? 0 : -1;
        fds[1].events = POLLIN;

        int pr = poll(fds, 2, 100);
        if (pr < 0 && errno != EINTR) break;

        /* Output PTY -> app */
        if (pr > 0 && (fds[0].revents & (POLLIN | POLLHUP | POLLERR))) {
            ssize_t n = read(master, buf, sizeof buf);
            if (n > 0) {
                if (full_write(1, buf, (size_t) n) < 0) {
                    /* App đã đóng đầu đọc. */
                    in_open = 0;
                    close_child_stdin();
                    kill(-pid, SIGHUP);
                    if (kill_ticks < 0) kill_ticks = 20;
                }
            } else if (n == 0 || (n < 0 && errno != EINTR && errno != EAGAIN)) {
                master_open = 0; /* EIO: không còn slave nào; chờ waitpid báo con thoát */
            }
        }

        /* App -> (dữ liệu | khung điều khiển) */
        if (pr > 0 && in_open && (fds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
            ssize_t n = read(0, buf, sizeof buf);
            if (n < 0 && (errno == EINTR || errno == EAGAIN)) {
                /* bị ngắt giữa chừng: thử lại ở vòng poll sau */
            } else if (n <= 0) {
                /* App đóng: kết thúc phiên. */
                in_open = 0;
                close_child_stdin();
                kill(-pid, SIGHUP);
                if (kill_ticks < 0) kill_ticks = 20; /* ~2 giây */
            } else {
                for (ssize_t k = 0; k < n; k++) {
                    unsigned char b = (unsigned char) buf[k];
                    switch (state) {
                    case S_DATA:
                        if (b == 0) state = S_ESC;
                        else put_data((char) b);
                        break;
                    case S_ESC:
                        if (b == 0) { put_data(0); state = S_DATA; }
                        else if (b == 'C') { flush_child_stdin(); state = S_CTRL; }
                        else if (b == 'W') { flush_child_stdin(); win_n = 0; win_cur = 0; state = S_WIN; }
                        else if (b == 'D') { close_child_stdin(); state = S_DATA; }
                        else state = S_DATA;
                        break;
                    case S_CTRL: {
                        char c = (char) b;
                        full_write(master, &c, 1);
                        state = S_DATA;
                        break;
                    }
                    case S_WIN:
                        if (b >= '0' && b <= '9') {
                            win_cur = win_cur * 10 + (b - '0');
                            if (win_cur > 10000) win_cur = 10000;
                        } else if (b == ';') {
                            win_vals[win_n++] = win_cur;
                            win_cur = 0;
                            if (win_n == 2) {
                                if (win_vals[0] > 0 && win_vals[1] > 0)
                                    set_winsize(master, win_vals[0], win_vals[1]);
                                state = S_DATA;
                            }
                        } else {
                            state = S_DATA;
                        }
                        break;
                    }
                }
                flush_child_stdin();
            }
        }

        if (!child_exited) {
            pid_t w = waitpid(pid, &status, WNOHANG);
            if (w == pid) child_exited = 1;
        }

        if (kill_ticks > 0) kill_ticks--;
        if (kill_ticks == 0 && !child_exited) {
            kill(-pid, SIGKILL);
            kill_ticks = -1;
        }

        if (child_exited) break;
    }

    /* Lấy nốt output còn lại trong PTY (không chặn). */
    {
        int fl = fcntl(master, F_GETFL);
        if (fl >= 0) fcntl(master, F_SETFL, fl | O_NONBLOCK);
        for (;;) {
            ssize_t n = read(master, buf, sizeof buf);
            if (n <= 0) break;
            if (full_write(1, buf, (size_t) n) < 0) break;
        }
    }

    /* Dọn các tiến trình nền còn sót trong phiên. */
    kill(-pid, SIGHUP);

    if (!child_exited) waitpid(pid, &status, 0);
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 1;
}
