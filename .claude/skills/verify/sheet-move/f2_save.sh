#!/bin/bash
# covers: src/xlsx/sheets.mbt, src/xlsx/write.mbt, src/xlsx/sheet.mbt, cmd/xcel-serve/sheets.mbt, src/core/sheets.mbt
# 並べ替えて xcel save した ms.xlsx の workbook.xml（<sheet> の順、localSheetId、activeTab、firstSheet）を見る。
# 使い方: f2_save.sh <ビルドした木> <ブックのフォルダ（ms.xlsx を作り直した直後）> <ポート>。サーバーは ms.xlsx を開いて動いていること
set -u
TREE=$1; DIR=$2; PORT=$3
X=$TREE/_build/native/release/build/cmd/xcel/xcel.exe
cd "$DIR"
fail=0
ok() { if [ "$1" = "$2" ]; then echo "OK   $3 ($1)"; else echo "NG   $3: got [$1] want [$2]"; fail=1; fi; }
wb() { unzip -p ms.xlsx xl/workbook.xml; }
echo "--- 元"
wb | rg -o '<workbookView[^>]*>|<sheet [^>]*>|<definedName [^>]*>[^<]*'
# 並び: Sheet1 Sheet2 Sheet3 Sheet4 Sheet5 Sheet6 Hid
XCEL_PORT=$PORT "$X" move-sheet ms.xlsx Hid 1 | jq -c '{from_index,to_index,sheets}'
XCEL_PORT=$PORT "$X" move-sheet ms.xlsx Sheet3 7 | jq -c '{from_index,to_index,sheets}'
# 並び: Hid Sheet1 Sheet2 Sheet4 Sheet5 Sheet6 Sheet3 → Print_Area(Sheet3) 6、LocalN(Hid) 0、activeTab(Sheet4) 3、firstSheet(Sheet2) 2
XCEL_PORT=$PORT "$X" save ms.xlsx | jq -c .
echo "--- 保存した後"
wb | rg -o '<workbookView[^>]*>|<sheet [^>]*>|<definedName [^>]*>[^<]*'
ok "$(wb | rg -o '<sheet name="[^"]*"' | sed 's/<sheet name=//' | tr -d '"' | tr '\n' ' ')" "Hid Sheet1 Sheet2 Sheet4 Sheet5 Sheet6 Sheet3 " "<sheet> の順"
ok "$(wb | rg -o 'localSheetId="[0-9]+">Sheet3' )" 'localSheetId="6">Sheet3' "Print_Area は Sheet3（6）"
ok "$(wb | rg -o 'name="LocalN" localSheetId="[0-9]+"')" 'name="LocalN" localSheetId="0"' "LocalN は Hid（0）"
ok "$(wb | rg -o 'activeTab="[0-9]+"')" 'activeTab="3"' "activeTab は Sheet4（3）"
ok "$(wb | rg -o 'firstSheet="[0-9]+"')" 'firstSheet="2"' "firstSheet は Sheet2（2）"
echo "--- <sheet> の r:id とシートの部品が同じ中身か（Sheet3 の A1 は 3）"
rid=$(wb | rg -o '<sheet name="Sheet3"[^>]*r:id="(rId[0-9]+)"' -r '$1')
tgt=$(unzip -p ms.xlsx xl/_rels/workbook.xml.rels | rg -o "Id=\"$rid\"[^>]*Target=\"([^\"]*)\"" -r '$1')
echo "Sheet3 → $rid → $tgt: $(unzip -p ms.xlsx xl/$tgt | rg -o '<v>[^<]*</v>')"
echo "--- 式"
unzip -p ms.xlsx xl/worksheets/sheet1.xml | rg -o '<f>[^<]*</f><v>[^<]*</v>'
"$X" read ms.xlsx --sheet Sheet1 --range A1:A8 2>&1 | head -c 800; echo
exit $fail
