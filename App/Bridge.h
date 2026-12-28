#include <sys/ioctl.h>

// ioctl takes a variable argument list, which Swift can't call.
static inline int bytesWaiting(int fd) {
    int count = 0;
    return ioctl(fd, FIONREAD, &count) == 0 ? count : 0;
}
