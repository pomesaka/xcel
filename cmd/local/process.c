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
