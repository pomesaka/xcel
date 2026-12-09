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
