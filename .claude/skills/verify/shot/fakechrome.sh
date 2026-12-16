#!/bin/sh
# covers: none
# 撮影のページを開かず、結果を返さない Chrome の代わり。自分の PID を $FAKE_PIDFILE に書いて眠る。
echo $$ > "$FAKE_PIDFILE"
exec sleep 120
