# 轻敲

打字练单词的小软件。Windows 版用 WPF 写，macOS 版用 SwiftUI 写，词库和记录格式相同。

练习方式有跟打、默写、听写（只听发音）、文章、错题本、生词本、每日复习和禅意模式。打过的词第二天进入每日复习，记住了就隔更久再来（第 1、2、4、7、15、30、60 天）。
主题“云母”在 Windows 11 22H2 或更新的系统上用 Mica，在 macOS 上用系统的半透明材质；更旧的 Windows 用普通底色。

- `data/`：打包好的词库、主题、按键音。两个版本共用。
- `win/`：Windows 版。`dotnet build win/App -c Release -o out`，得到一个 exe，用系统自带的 .NET Framework 4.8 运行。
- `mac/`：macOS 版。`bash mac/build.sh`，得到 `mac/轻敲.app`，需要 macOS 13 或更新。
- `tools/pack.js`：从 Qwerty Learner 的源码和 `tools/junyi.tsv` 生成 `data/`。
- 测试：`dotnet run --project win/Tests -- data/words.pack`；`mac/Tests/run.sh`（Linux）。

## 来源和许可

按 GPL-3.0 发布，全文见 `LICENSE`。
词库、例句、文章和按键音来自 [Qwerty Learner](https://github.com/RealKai42/qwerty-learner)（GPL-3.0），提交 `68571f6310832c4284d024cfad5714bdfedbe91e`。
带编号的例句来自 [Tatoeba](https://tatoeba.org)（CC BY 2.0 FR），编号和作者随例句显示。文章出处见 `data/article-credits.txt`。
“专业”里的 7 本词典选自 [菌译](https://github.com/anicomplex/Junyi) 的术语库，提交 `64142c26a8484348eb7c70a8757ca0af53c1a929`，词表在 `tools/junyi.tsv`。这些词条仍按菌译的 [PolyForm Noncommercial 1.0.0](https://github.com/anicomplex/Junyi/blob/main/LICENSE.md) 授权，不在 GPL-3.0 范围内。Required Notice: Copyright 2026 Dragon Jiang (https://github.com/anicomplex/Junyi)
其中一部分音标来自 [ECDICT](https://github.com/skywind3000/ECDICT)（MIT）。
Windows 版的图标来自 Tabler Icons（MIT，Paweł Kuna）。

## 自动编译

每次推送后，GitHub Actions 会编译两个版本，成品在对应运行页面底部的 Artifacts 里。配置见 `.github/workflows/build.yml`。
