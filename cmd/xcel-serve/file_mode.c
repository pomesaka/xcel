// 標準ライブラリの @fs は chmod を持つが、今の mode を読む口を持たない。保存でファイルの権限を保つために stat だけを足す。
#include <stdint.h>
#include <sys/stat.h>
#include "moonbit.h"

// path は末尾に NUL を付けた UTF-8。権限の 12 bit を返す。読めなければ -1。
int32_t xcel_file_mode(moonbit_bytes_t path) {
  struct stat st;
  if (stat((const char *)path, &st) != 0) {
    return -1;
  }
  return (int32_t)(st.st_mode & 07777);
}
