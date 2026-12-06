#!/usr/bin/env bash
# ECMA-376 第 5 版の XML Schema（Part 4 の Transitional と、Part 2 の Open Packaging Conventions）を取得し、
# ~/.cache/xcel/ecma-376/ に展開する。scripts/xlsx-validate.py が使う。すでにあれば何もしない。
# OPC の coreProperties の XSD がネットから読む Dublin Core と xml.xsd も取り、catalog.xml で手元の写しへ振り替える
# （xmllint に XML_CATALOG_FILES で渡し、--nonet で動かす）。
#   scripts/fetch-ecma-xsd.sh
# 置き場は環境変数 XCEL_ECMA_XSD_DIR で変えられる。出力は展開した先のパス 1 行。
#
# WHY リポジトリに入れない: 配布の zip の中の XSD にもPDF の冒頭にもライセンスの文が無く、2016 年版に Ecma のどの著作権の
# 表示が当たるかを確かめていない（https://ecma-international.org/policies/by-ipr/ecma-text-copyright-policy/）。
# 中身は zip のハッシュで固定する。
set -euo pipefail

dir="${XCEL_ECMA_XSD_DIR:-$HOME/.cache/xcel/ecma-376}"
if [ -f "$dir/transitional/sml.xsd" ] && [ -f "$dir/opc/opc-relationships.xsd" ] && [ -f "$dir/catalog.xml" ]; then
  echo "$dir"
  exit 0
fi

base="https://ecma-international.org/wp-content/uploads"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# fetch <配布の zip の名前> <sha256> <中の zip の名前> <中の zip の sha256> <展開する先>
fetch() {
  local outer="$1" outer_sum="$2" inner="$3" inner_sum="$4" dest="$5"
  curl -sSfL -o "$tmp/$outer" "$base/$outer"
  echo "$outer_sum  $tmp/$outer" | shasum -a 256 -c --quiet -
  unzip -q -o "$tmp/$outer" "$inner" -d "$tmp"
  echo "$inner_sum  $tmp/$inner" | shasum -a 256 -c --quiet -
  mkdir -p "$dest"
  unzip -q -o "$tmp/$inner" -d "$dest"
}

fetch ECMA-376-4_5th_edition_december_2016.zip \
  bd25da1109f73762356596918bf5ff8b74a1331642dba5f1c1d1dfc6bed34ecd \
  OfficeOpenXML-XMLSchema-Transitional.zip \
  d34187520749998af306faf1b730e568b0ca6d88ad24638a407c0a9bb4ca04fc \
  "$dir/transitional"
fetch ECMA-376-2_5th_edition_december_2021.zip \
  1d489dc491168ea1f9e9a59063acc8dd5f02b4ad1d21aa7ec19ba9a58d020c70 \
  OpenPackagingConventions-XMLSchema.zip \
  e5a0a7c1f43ac8b8f66d850f48545c2ead09f6d632bb8539fab79962c7fd55df \
  "$dir/opc"

# get <URL> <sha256> : URL のファイルを $dir/ext/ に置く
mkdir -p "$dir/ext"
get() {
  local name
  name="$(basename "$1")"
  curl -sSfL -o "$tmp/$name" "$1"
  echo "$2  $tmp/$name" | shasum -a 256 -c --quiet -
  mv "$tmp/$name" "$dir/ext/$name"
}
dc="http://dublincore.org/schemas/xmls/qdc/2003/04/02"
get "$dc/dc.xsd" bc1d454db1bb20dfb1867a3fe0cf007775fc4afa33a5df425c12d854f049f1f6
get "$dc/dcterms.xsd" 6328c8b574c166f8ebc28d07231e6ee47121e9791689b70c3afa665f22099fed
get "$dc/dcmitype.xsd" 4980845d0bedcf45e707fa64eb47492ae4f95ac4ae42f5c3c68b58c0bc9e8e49
get http://www.w3.org/2001/03/xml.xsd 0ed94db44402526e7a683424d0bd4b65e5bc50e65d9b9a762b11b30bae06d0c8
cat >"$dir/catalog.xml" <<CATALOG
<?xml version="1.0"?>
<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">
  <rewriteURI uriStartString="$dc/" rewritePrefix="file://$dir/ext/"/>
  <rewriteSystem systemIdStartString="$dc/" rewritePrefix="file://$dir/ext/"/>
  <uri name="http://www.w3.org/2001/03/xml.xsd" uri="file://$dir/ext/xml.xsd"/>
  <system systemId="http://www.w3.org/2001/03/xml.xsd" uri="file://$dir/ext/xml.xsd"/>
</catalog>
CATALOG
echo "$dir"
