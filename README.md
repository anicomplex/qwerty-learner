# 轻敲

打字练单词的小软件。Windows 版用 WPF 写，macOS 版用 SwiftUI 写，词库和记录格式相同。

- `data/`：打包好的词库、主题、按键音。两个版本共用。
- `win/`：Windows 版。`dotnet build win/App -c Release -o out`，得到一个 exe，用系统自带的 .NET Framework 4.8 运行。
- `mac/`：macOS 版。`bash mac/build.sh`，得到 `mac/轻敲.app`，需要 macOS 13 或更新。
- `tools/pack.js`：从 Qwerty Learner 的源码生成 `data/`。
- 测试：`dotnet run --project win/Tests -- data/words.pack`；`mac/Tests/run.sh`（Linux）。

## 来源和许可

按 GPL-3.0 发布，全文见 `LICENSE`。
词库、例句、文章和按键音来自 [Qwerty Learner](https://github.com/RealKai42/qwerty-learner)（GPL-3.0），提交 `68571f6310832c4284d024cfad5714bdfedbe91e`。
带编号的例句来自 [Tatoeba](https://tatoeba.org)（CC BY 2.0 FR），编号和作者随例句显示。文章出处见 `data/article-credits.txt`。
Windows 版的图标来自 Tabler Icons（MIT，Paweł Kuna）。

## 自动编译

每次推送后，GitHub Actions 会编译两个版本，成品在对应运行页面底部的 Artifacts 里。配置见 `.github/workflows/build.yml`。
