/*
 * scratch-am-socket: client của máy chủ `am` nằm trong app scratch.
 * Port sang C từ termux-am-socket (termux-am.cpp), Copyright (C) 2021 Tarek Sander, GPL-3.0-only.
 *
 * Gửi một chuỗi lệnh (argv[1]) qua socket UNIX; nhận lại "mã_thoát\0stdout\0stderr".
 * Biên dịch: -DSOCKET_PATH='"/data/data/com.tgfn.scratch/files/apps/scratch-am/am.sock"'
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#ifndef SOCKET_PATH
#error "SOCKET_PATH chưa được định nghĩa"
#endif

static void send_all(int fd, const char *p, size_t n) {
    while (n > 0) {
        ssize_t r = send(fd, p, n, MSG_NOSIGNAL);
        if (r < 0) {
            if (errno == EINTR) continue;
            perror("scratch-am-socket: ghi socket lỗi");
            exit(1);
        }
        p += r;
        n -= (size_t)r;
    }
}

int main(int argc, char *argv[]) {
    if (argc > 2) {
        fprintf(stderr, "scratch-am-socket chỉ nhận 1 đối số, nhận được %d\n", argc - 1);
        return 1;
    }
    struct sockaddr_un adr;
    memset(&adr, 0, sizeof(adr));
    adr.sun_family = AF_UNIX;
    if (strlen(SOCKET_PATH) >= sizeof(adr.sun_path)) {
        fprintf(stderr, "Đường dẫn socket \"%s\" quá dài\n", SOCKET_PATH);
        return 1;
    }
    strncpy(adr.sun_path, SOCKET_PATH, sizeof(adr.sun_path) - 1);

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) { perror("Không tạo được socket"); return 1; }
    if (connect(fd, (struct sockaddr *)&adr, sizeof(adr)) < 0) {
        perror("Không kết nối được tới ứng dụng scratch (app đã chạy chưa?)");
        close(fd);
        return 1;
    }
    if (argc == 2) send_all(fd, argv[1], strlen(argv[1]));
    shutdown(fd, SHUT_WR);

    size_t cap = 4096, len = 0;
    char *buf = malloc(cap);
    if (!buf) { close(fd); return 1; }
    for (;;) {
        if (len == cap) {
            cap *= 2;
            char *nb = realloc(buf, cap);
            if (!nb) { free(buf); close(fd); return 1; }
            buf = nb;
        }
        ssize_t r = recv(fd, buf + len, cap - len, 0);
        if (r < 0) {
            if (errno == EINTR) continue;
            perror("Đọc socket lỗi");
            close(fd);
            return 1;
        }
        if (r == 0) break;
        len += (size_t)r;
    }
    close(fd);

    /* mã_thoát \0 stdout \0 stderr */
    char *p1 = memchr(buf, '\0', len);
    if (!p1) {
        fprintf(stderr, "Phản hồi từ ứng dụng không hợp lệ\n");
        return 1;
    }
    char code[16];
    size_t cl = (size_t)(p1 - buf);
    if (cl == 0 || cl >= sizeof(code)) {
        fprintf(stderr, "Mã thoát không hợp lệ\n");
        return 1;
    }
    memcpy(code, buf, cl);
    code[cl] = '\0';
    char *end;
    long rc = strtol(code, &end, 10);
    if (*end != '\0' || rc < 0 || rc > 255) {
        fprintf(stderr, "Mã thoát \"%s\" không phải số trong 0-255\n", code);
        return 1;
    }
    char *out = p1 + 1;
    size_t rest = len - cl - 1;
    char *p2 = memchr(out, '\0', rest);
    size_t ol = p2 ? (size_t)(p2 - out) : rest;
    fwrite(out, 1, ol, stdout);
    if (p2) fwrite(p2 + 1, 1, rest - ol - 1, stderr);
    fflush(stdout);
    fflush(stderr);
    free(buf);
    return (int)rc;
}
