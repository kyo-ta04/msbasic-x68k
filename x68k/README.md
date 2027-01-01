# MS-BASIC for X68K Rev.7 (R2.13 base)

Human68k版。命名は 64K 版の前例（R2.9-64KB REV.1）に倣う（Kyo, 2026-12-15）。
Rev.2 は R2.9「2ndリデザイン」新コアへの追随（2026-12-17）。
Rev.3 は R2.10「整理段」への追随（2026-12-17、Kyo 承認）。
Rev.4 は R2.11 packed スロット8バイト整形への追随
（2026-12-18、Kyo 承認）。
Rev.5 は R2.12 整理段への追随（2026-12-18、Kyo 承認）。
同日 R2.12a 潜在バグ修正（SUBBUF ガード等）へ基底を更新
（Rev は据え置き、バナー基底表記のみ R2.12a base）。
Rev.6 は halfling68k 上の互換確認で見つかった自側バグ2件の修正
（2026-12-21）。入口ラッパーの CLR.L 行分割（USP 4バイトずれによる
メモリ漏れ）と MONCOUT のゼロ拡張（_PUTCHAR 仕様 $0000〜$00FF への
適合）。意味論・トークン・unit 形式は不変、各バイナリ +6B。
Rev.7 は R2.13「R3準備段」への追随（2027-01-01）。CHRGET/CHRGOT を
ホットパス8箇所にインライン化し、旗艦実測で ASCIIART -3.5%。
意味論・トークン・unit 形式は不変、各バイナリ +104B。
公開リポジトリ msbasic-x68k 向けにバイナリ名を
MSBASIC.X / RVM.X / BXCOMP.X に統一した。
**文字列 255 文字上限を撤廃（上限 65,535 文字、意味論変更）**し、
**unit 形式を MBC1 → MBC2 へ変更した。旧 unit は無効で
LOAD ERROR になるため、既存 unit は全て再生成が必要**
（同梱 BXCOMP.UNT は MBC2 版）。MKF$/CVF は packed 5B 形式を維持。
1 行 255 字仕様は維持。トークン $FE は拡張接頭として予約宣言。
サイズは MSBASIC.X 26,540 B / RVM.X 33,174 B / BXCOMP.X 64,106 B。
USR ABI は FAC 新配置（+0..+3 仮数、+4 指数、+5 FACOV、+6 符号）で
破壊的変更（shim なし）。旧配置前提のユーザ機械語ルーチンは互換でない。
これが Rev を上げる根拠。IF/WHILE の文字列条件は常に偽（仕様）。
正式名は「MS-BASIC for X68K」、バナー等の短い表示は「MS-BASIC X68K」。
Microsoft 公式 BASIC M6502 8K VER 1.1（MIT）からの派生で、
Microsoft の製品ではない。

R2.13 インタプリタを Human68k の .X にしたもの。コア部品は
`../redesign/parts/` を無変更で読み、config / entry / machine /
file の4部品だけ差し替える（`build_x68k.py` が連結して
HAS060.X → HLK.X）。旗艦イメージ rd-c の pin には触らない。

- `MSBASIC.X` — ビルド済み成果物（そのまま run68x /
  実機で実行可。リダイレクト入力はスクリプトとして読み、
  EOF で終了。Ctrl-Z でも終了）
- 段取り①インタプリタ単体、②DOSファイルI/O
  （LOAD/SAVE、FILES/KILL、OPEN/CLOSE/PRINT#/INPUT#/
  LINE INPUT#/WRITE#/EOF/INPUT$）まで完了
- `RVM.X` — バイトコード実行系（段取り③a）。`RVM.X 名前.UNT` で
  MBC2 ユニットを DOS ファイルから読んで実行。終了コードは
  0=END / 1=LOAD ERROR / 2=異常停止。ビルドは
  `python3 build_x68k.py rvm`（無指定はインタプリタ）
- ビルドには HAS060.X / HLK.X / run68 が要る。
  置き場所は環境変数 `X68K_TOOLS`（既定
  `~/workspace/x68k-tools/bin`）
- `BXCOMP.BAS` — Human68k 向け BCOMP（段取り③b）。
  `make_bxcomp.py` が旗艦マスター `../redesign/rvm/bcomp.bas`
  から尾部差し替えのみで生成。インタプリタで LOAD/RUN するか、
  同梱 `BXCOMP.UNT` を `RVM.X BXCOMP.UNT` で実行。
  SOURCE / OUTPUT (.UNT) を聞いてくる

HAS/HLK 本体は同梱しない（道具として各自用意）。

## WebX68k で使う場合

同梱システムディスク human302.xdf は固定エントリで、書き込んだ
内容は保存されない。A: は起動専用にし、FDD1 にブランクイメージを
作って B: を作業ドライブにすること。
ただし B: でも BXCOMP 自己コンパイルでは「ディスクが入って
いません」「ディスクの管理領域が破壊されています」が出ることを
2026-12-16 に実測しており、原因は未確定（切り分け中）。
