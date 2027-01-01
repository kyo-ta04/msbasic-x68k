# MS-BASIC for X68K Rev.7 (R2.13 base)

Human68k版 MS-BASIC。インタプリタ・バイトコードコンパイラ・
実行系の三点セットを、X68000 / Human68k の `.X` として
配布する。バナー等の短い表示は「MS-BASIC X68K」。

Microsoft 公式 BASIC M6502 8K VER 1.1（MIT ライセンスで
公開されたもの）を MC68000 へ移植し、拡張した派生作品で、
Microsoft の製品ではない。インタプリタのバナーに残る
`COPYRIGHT 1977 BY MICROSOFT CO.` は由来の表示である。

## 同梱物

- `MSBASIC.X`（26,540 B）— インタプリタ。起動すると
  `129024 BYTES FREE`。終了は `SYSTEM` または Ctrl-Z
- `BXCOMP.X`（64,106 B）— BASIC プログラムを MBC2
  ユニット（`.UNT`）へコンパイルする。使い方は
  `BXCOMP.X SRC.BAS OUT.UNT`（引数なしでは SOURCE /
  OUTPUT の2問）
- `RVM.X`（33,174 B）— ユニット実行系。
  `RVM.X 名前.UNT` で実行し、終了コードは
  0=END / 1=LOAD ERROR / 2=異常停止。既定は無言で、
  `-v` でバナーとユニット情報を表示する
- `BXCOMP.BAS` / `BXCOMP.UNT` — コンパイラの BASIC
  ソースと、そのコンパイル済みユニット
- `ASCIIART.BAS` — サンプルプログラム
- `x68k/MANUAL.md` — インタプリタの使い方と仕様の要点
- `x68k/`、`redesign/` — ソース一式とビルドスクリプト

まず試すなら、インタプリタでサンプルを読み込んで実行する。

```
MSBASIC.X
LOAD "ASCIIART"
RUN
```

コンパイルして実行する場合は次のとおり。

```
BXCOMP.X ASCIIART.BAS ASCIIART.UNT
RVM.X ASCIIART.UNT
```

## 言語仕様の要点

- プログラムテキストは ASCII のみ、CRLF 正規形。
  1行は255字まで
- 文字列の上限は 65,535 文字。変数名は8文字まで
- DOS ファイル入出力: `LOAD` / `SAVE` / `FILES` / `KILL`、
  `OPEN` / `CLOSE` / `PRINT#` / `INPUT#` /
  `LINE INPUT#` / `WRITE#` / `EOF` / `INPUT$`。
  ファイル名は文字列式をそのまま Human68k パスとして渡す。
  `LOAD` のみ拡張子なし名に `.BAS` フォールバックがある
- `IF` の偽は行末まで飛ばし、`ELSE` は行末まで実行する
  （古典 MS-BASIC の形）。`IF` / `WHILE` の文字列条件は
  常に偽
- `FOR` は入口で範囲を判定し、空のループは本体を実行しない
- ユニット形式は MBC2。旧形式（MBC1）のユニットは
  LOAD ERROR になるため再生成が必要

詳細は `x68k/MANUAL.md` を参照。

## ビルド

ソースからビルドするには HAS060.X / HLK.X と、それらを
動かす run68（または実機 Human68k 環境）が要る。
HAS/HLK 本体は同梱していない。

```
cd x68k
python3 build_x68k.py          # MSBASIC.X
python3 build_x68k.py rvm      # RVM.X
python3 build_x68k.py bxcomp   # BXCOMP.X
```

道具の置き場所は環境変数 `X68K_TOOLS`
（既定 `~/workspace/x68k-tools/bin`）。
`build_x68k.py` は `../redesign/parts/` のコア部品を
無変更で読み、config / entry / machine / banner / file の
部品だけを `x68k/` 側のものに差し替えて連結し、
HAS060.X → HLK.X でアセンブル・リンクする。
`BXCOMP.BAS` は `python3 make_bxcomp.py` が
`../redesign/rvm/bcomp.bas` から生成する。

## 確認状態

作者は実機 X68000 を持っていない。確認はすべて
エミュレータ上である。

- run68x（Windows）/ WebX68k / XM6 TypeG で
  インタプリタ・コンパイラ・実行系の動作を確認済み
  （Rev.6 まで）
- Rev.7 は Linux run68 でバナー表示・ASCIIART 実行・
  BXCOMP 生成ユニットのバイト一致・RVM `-v` 表示を、
  XM6 TypeG でバナー表示・ASCIIART.BAS の LOAD/RUN を
  確認済み。Windows run68x でもバナー表示・ASCIIART.BAS の
  LOAD/RUN・READY. 復帰を確認済み（いずれも 2027-01-01）

WebX68k で使う場合、同梱システムディスクは書き込みが
保存されないため作業ドライブを別に用意すること。
また WebX68k のフロッピーディスクイメージ上では、
BXCOMP の長時間実行（自己コンパイル等）で
「ディスクが入っていません」等のエラーが出ることを
実測している。原因は未確定で、ハードディスクイメージ
上では発生していない。長時間の作業は HDD イメージを
推奨する。

## 履歴

- Rev.1（R2.8 base、2026-12-15）— Human68k版初版。
  インタプリタ、DOS ファイル入出力、RVM、BXCOMP
- Rev.2（R2.9 base）— 2ndリデザイン新コアへ追随
- Rev.3（R2.10 base）— 整理段へ追随
- Rev.4（R2.11 base）— 変数スロット8バイト整形へ追随
- Rev.5（R2.12 / R2.12a base）— 文字列上限 65,535 文字、
  ユニット形式 MBC2 化、潜在バグ修正
- Rev.6（2026-12-21）— halfling68k 互換確認で見つかった
  自側バグ2件の修正
- Rev.7（R2.13 base、2027-01-01）— CHRGET インライン化
  （旗艦実測 ASCIIART -3.5%）。意味論・トークン・
  ユニット形式は不変。バイナリ名を
  MSBASIC.X / RVM.X / BXCOMP.X に統一し、独立
  リポジトリで公開

## ライセンス

MIT License（`LICENSE` 参照）。由来と商標に関する
注意は `NOTICE` にまとめた。
