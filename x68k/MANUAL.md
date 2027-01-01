# MS-BASIC for X68K Rev.7 (R2.13 base) — インタプリタまとめ

Human68k版インタプリタ `MSBASIC.X`（26,540B）の
使い方と、旗艦 R2.13 との違い。言語仕様・トークン・意味論は
R2.13 と同一（文字列上限 65,535 文字、unit 形式 MBC2）（FOR 入口チェック、IF spec A、IF/WHILE 文字列条件は
常に偽、プログラムテキスト
ASCII のみ・CRLF 正規形）。Microsoft 公式 BASIC M6502 8K
VER 1.1（MIT）からの派生で、Microsoft の製品ではない。

## 起動

- `MSBASIC.X` — 対話モード。直接モードが顔
  （A> シェルは持ち込まない。Human68k のシェルは DOS 自身）
- リダイレクト入力（`msbasic68k-x68k.x < PROG.BAS`）は
  スクリプトとして読み、EOF で終了
- `-s` スクリプト強制、`-i` 対話強制
- 終了は `SYSTEM`、または Ctrl-Z
- BYTES FREE 129024
- 注意: run68x 上では RUN 中の Ctrl-C は run68.exe ごと
  終了する（Windows コンソール Ctrl-C が入力に届かないため）

## ファイル文（DOS ファイル）

ファイル名は文字列式をそのまま Human68k パスとして渡す。
数値スロット形式・A:/B: スロット帯解釈は無い（ドライブ
レターは DOS のものが通る）。LOAD のみ拡張子なし名に
.BAS フォールバック（SAVE/OPEN は明示のまま）。

- `LOAD "名前"` / `SAVE "名前"` — SAVE は CRLF 正規形、
  LOAD→SAVE バイト一致。不在 LOAD は ?FC でプログラム無傷。
  LF のみ・空行・末尾改行なしも LOAD 可
- `FILES` / `FILES "パターン"` — 名前24桁＋サイズ、
  ディレクトリは `<DIR>`、不一致は ?FC
- `KILL "名前"` — 不一致は ?FC
- `OPEN "名前" FOR INPUT|OUTPUT|APPEND AS #n`（n=1〜3）
  APPEND は無ければ新規作成。重複 OPEN は ?FC
- `CLOSE` / `CLOSE #n` — 未 OPEN を閉じてもエラーにしない。
  NEW / RUN / CLEAR で全チャネルが閉じる
- `PRINT #n,...` / `WRITE #n,...` / `INPUT #n,...` /
  `LINE INPUT #n,文字列変数`
- `EOF(n)` — CRLF の後でも正確。`INPUT$(n,#ch)` — EOF で短縮

## 旗艦 R2.13 との違い

- 配置は .bss ラベル＋HLK 再配置（絶対アドレス前提なし）。
  FNTAB と LBLTAB は分離（旗艦の $18000 共有は継承しない）
- テープ／スロット／名前表／シェル窓は無し。DOS コール直結
- RENUM / AUTO / EDIT / DELETE は実部品のまま使える
- USR ABI は Rev.2 で破壊的変更: FAC 新配置
  （+0..+3 仮数、+4 指数、+5 FACOV、+6 符号、shim なし）。
  旧配置前提のユーザ機械語ルーチンは互換でない
- Rev.4（R2.11 base）で変数スロットが FAC 像形8バイトに
  変更（+0..+3 仮数/int32/記述子アドレス、+4 指数/長さ、
  +5 拡張0、+6 符号、+7 型コード 0=FP / 1=INT / $FF=文字列）。
  VARPTR 経由でスロットを直接読むルーチンは旧 packed
  5バイト前提では互換でない（shim なし）
- Rev.5（R2.12 base）で文字列上限を 255 → 65,535 文字へ
  撤廃・拡大（意味論変更。1 行 255 字仕様は維持）、
  unit 形式を MBC1 → MBC2 へ変更（旧 unit は LOAD ERROR、
  再生成必須）。MKF$/CVF は packed 5B 形式を維持。
  トークン $FE は拡張接頭として予約宣言
- R2.12a base（Rev.5 据え置き）で SUBBUF ガード追加:
  配列次元 16 以上は `?BS`、添字入れ子 9 段以上は `?OM`
  （修正前は静かにワークスペースを壊した）。スロット系
  ガード2件は Human68k には無い（ファイル面は DOS 側）
- コンパイラは `BXCOMP.X SRC.BAS OUT.UNT`（1行、引数なしは
  SOURCE/OUTPUT の2問）。BXCOMP.BAS をインタプリタで
  LOAD/RUN してもよい。ユニット実行は
  `RVM.X 名前.UNT`（終了コード 0/1/2）。
  RVM.X のユニット名以降の引数は INPUT に先行投入される

## 構成

コア部品は `../redesign/parts/` を無変更で読み、config /
entry / machine / banner / file の差し替え部品だけが
このフォルダにある。ビルドは `python3 build_x68k.py`
（HAS060.X / HLK.X / run68 が要る。置き場所は環境変数
`X68K_TOOLS`）。旗艦 rd-c pin 30122/32370。

## 確認状態

- Linux run68: Rev.7（R2.13 base）バナー表示・129024 BYTES FREE・
  インタプリタ ASCIIART 絵柄・BXCOMP DONE 267 CODE BYTES で
  生成 unit が asciiart.unit（329/682B）とバイト一致・
  RVM -v バナーと RVM UNIT 329/682B を確認（2027-01-01。
  エミュレータ確認であり実機確認ではない。Linux run68 では
  コンパイル済み ASCIIART の絵柄行が落ちる既知現象あり）
- XM6 TypeG: Rev.7 バナー表示・129024 BYTES FREE・
  ASCIIART.BAS の LOAD/RUN で絵柄表示を確認
  （2027-01-01、Kyo スクリーンショット。エミュレータ
  確認であり実機確認ではない）
- Windows run68x: Rev.7 バナー表示・129024 BYTES FREE・
  ASCIIART.BAS の LOAD/RUN で絵柄表示と READY. 復帰を確認
  （2027-01-01、Kyo スクリーンショット。エミュレータ
  確認であり実機確認ではない）

### 過去の確認（Rev.5 時点、2026-12-18）

- Linux run68: Rev.5（R2.12a base）バナー表示・
  LEN(SPACE$(300)) = 300・添字入れ子 9 段 `?OM` を確認
  （エミュレータ確認であり実機確認ではない）
- Linux run68: Rev.5（R2.12 base）バナー表示・
  SPACE$(300)・400 文字文字列・RVM ASCIIART 絵柄・
  BXCOMP 生成 unit が asciiart.unit（329/682B、MBC2）と
  バイト一致を確認。Windows run68x/XM6 確認は未実施
  （エミュレータ確認であり実機確認ではない）
- Linux run68: Rev.4（R2.11 base）バナー表示・
  129024 BYTES FREE・SGN(5)=1・VARPTR スロット +7 型コード
  （FP=0 / INT=1）・ASCIIART golden 一致
  （インタプリタ／RVM 無言・-v とも、RVM UNIT 321/A63D）・
  BXCOMP DONE 267 CODE BYTES で生成 unit が既存
  asciiart.unit とバイト一致を確認。Windows run68x/XM6
  確認は未実施（エミュレータ確認であり実機確認ではない）
- Linux run68: Rev.3（R2.10 base）バナー表示・
  SGN(5)=1・70000 AND 3=0・ASCIIART golden 一致
  （インタプリタ／RVM -v とも）・BXCOMP DONE 267 で
  生成 unit が既存 asciiart.unit とバイト一致を確認。
  Windows run68x/XM6 確認は未実施
  （エミュレータ確認であり実機確認ではない）
- Linux run68: R2.9追随後（Rev.2）、起動・ASCIIART golden
  一致・BXCOMP unit バイト一致・INPUT/MKI$/SGN プローブ・
  ファイルI/O往復を確認

- Linux run68: 起動・ASCIIART golden 一致・LOAD/SAVE 往復・
  FILES/KILL・チャネル一式・BXCOMP で ASCIIART ユニット
  バイト一致
- Windows kg68k/run68x v2.3.3: リダイレクト実行、対話、
  SAVE/NEW/LOAD/RUN、FILES ワイルドカード、KILL、
  チャネル書き読みを確認済み
- Windows: RVM.X＋BXCOMP 確認済み（2026-12-15）。実機は無し
