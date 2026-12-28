// 標準ライブラリに、自分の PID と、ほかのプロセスが生きているかを見る口が無いので足す。
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <unistd.h>

int32_t xcel_getpid(void) { return (int32_t)getpid(); }

// pid のプロセスがあれば 1。kill(pid, 0) はシグナルを送らずに確かめる。EPERM は、ほかの利用者のプロセスがある。
int32_t xcel_pid_alive(int32_t pid) {
  if (pid <= 0) {
    return 0;
  }
  return kill((pid_t)pid, 0) == 0 || errno == EPERM;
}

// 古い中身で動いているプロセスを見分けるための口（process_stale）。macOS のほかでは読めないとして -1 を返す。
#ifdef __APPLE__
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>

// pid のプロセスが起動した時刻（エポックからのマイクロ秒）。読めなければ -1。
int64_t xcel_proc_start_us(int32_t pid) {
  if (pid <= 0) {
    return -1;
  }
  struct kinfo_proc kp;
  size_t len = sizeof kp;
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
  if (sysctl(mib, 4, &kp, &len, NULL, 0) != 0 || len == 0) {
    return -1;
  }
  return (int64_t)kp.kp_proc.p_starttime.tv_sec * 1000000 +
         kp.kp_proc.p_starttime.tv_usec;
}

// pid のプロセスを exec したときのパス（exec に渡した形。symlink はたどらない）を buf に写し、長さを返す。
// 読めないか cap に収まらなければ -1。KERN_PROCARGS2 の中身は、argc（int）の後ろに exec のパスと NUL が続く。
int32_t xcel_proc_exec_path(int32_t pid, uint8_t *buf, int32_t cap) {
  if (pid <= 0) {
    return -1;
  }
  int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
  size_t size = 0;
  if (sysctl(mib, 3, NULL, &size, NULL, 0) != 0 || size <= sizeof(int)) {
    return -1;
  }
  char *args = malloc(size);
  if (args == NULL) {
    return -1;
  }
  int32_t n = -1;
  if (sysctl(mib, 3, args, &size, NULL, 0) == 0 && size > sizeof(int)) {
    size_t len = strnlen(args + sizeof(int), size - sizeof(int));
    if (len > 0 && len < (size_t)cap) {
      memcpy(buf, args + sizeof(int), len);
      n = (int32_t)len;
    }
  }
  free(args);
  return n;
}

// NUL で終わるパスのファイル（symlink はたどる）の更新時刻（エポックからのマイクロ秒）。読めなければ -1。
int64_t xcel_file_mtime_us(const uint8_t *path) {
  struct stat st;
  if (stat((const char *)path, &st) != 0) {
    return -1;
  }
  return (int64_t)st.st_mtimespec.tv_sec * 1000000 +
         st.st_mtimespec.tv_nsec / 1000;
}
#else
int64_t xcel_proc_start_us(int32_t pid) { (void)pid; return -1; }
int32_t xcel_proc_exec_path(int32_t pid, uint8_t *buf, int32_t cap) {
  (void)pid; (void)buf; (void)cap; return -1;
}
int64_t xcel_file_mtime_us(const uint8_t *path) { (void)path; return -1; }
#endif

// ビルドの印（build.mbt）のための口。
#include <fcntl.h>
#include <limits.h>
#ifndef __APPLE__
#include <stdlib.h>
#include <string.h>
#endif
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

// このプロセスの実行ファイルのパスを、symlink をたどった絶対パスにして buf に写し、長さを返す。読めないか cap に
// 収まらなければ -1。
int32_t xcel_self_exe(uint8_t *buf, int32_t cap) {
  char raw[PATH_MAX];
#ifdef __APPLE__
  uint32_t size = sizeof raw;
  if (_NSGetExecutablePath(raw, &size) != 0) {
    return -1;
  }
#else
  strcpy(raw, "/proc/self/exe");
#endif
  char real[PATH_MAX];
  if (realpath(raw, real) == NULL) {
    return -1;
  }
  size_t len = strlen(real);
  if (len == 0 || len >= (size_t)cap) {
    return -1;
  }
  memcpy(buf, real, len);
  return (int32_t)len;
}

// NUL で終わるパスのファイルの中身の FNV-1a（64 ビット）を、16 桁の 16 進で out に書く。読めなければ -1、書けたら 0。
// WHY C で数える: xcel-serve の実行ファイルは数 MB あり、書き込みのたびに CLI が数えるので速さが要る。
int32_t xcel_file_fnv64(const uint8_t *path, uint8_t *out) {
  int fd = open((const char *)path, O_RDONLY);
  if (fd < 0) {
    return -1;
  }
  uint64_t h = 0xcbf29ce484222325ULL;
  unsigned char chunk[65536];
  for (;;) {
    ssize_t n = read(fd, chunk, sizeof chunk);
    if (n < 0) {
      if (errno == EINTR) {
        continue;
      }
      close(fd);
      return -1;
    }
    if (n == 0) {
      break;
    }
    for (ssize_t i = 0; i < n; i++) {
      h ^= chunk[i];
      h *= 0x100000001b3ULL;
    }
  }
  close(fd);
  static const char hex[] = "0123456789abcdef";
  for (int i = 0; i < 16; i++) {
    out[15 - i] = (uint8_t)hex[(h >> (i * 4)) & 0xf];
  }
  return 0;
}
