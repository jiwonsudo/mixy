# LAME 3.100

MP3 encoder library, from <https://lame.sourceforge.io>
(`lame-3.100.tar.gz`, SHA-256 `ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e`).

Licensed under the GNU Library General Public License, see `COPYING`. It is separate from the MITNC-1.0-licensed
Mixy code and is built as its own dynamic framework, `LAME.framework`, so it can be replaced.

`libmp3lame/`, `lame.h`, `COPYING` and `LICENSE` are unmodified. Only `config.h`, `module/` and this file were
added for building on iOS. The command-line tools, decoder and x86 assembly are left out.
