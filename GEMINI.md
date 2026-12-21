# 專案開發規範與 Agent 行為準則

## 1. Swarm 開發標準作業程序 (SOP)
凡是在本專案使用 `/swarm` 執行功能開發或重構任務時，除非使用者另有明確指定，否則一律自動遵循以下 4 個階段：

1. **分支準備**：確認目前位於最新的 `main` 分支，並從 `main` 建立新分支（**命名格式統一為 `feature/<任務簡稱>`**，例如 `feature/enforce-pr-workflow`）。**嚴禁直接在 `main` 分支執行 Commit 或 Push。**
2. **平行開發**：將任務拆解為獨立模組，指派多名 Worker 在各自隔離的 Git Worktree 中平行實作核心程式碼、設定檔讀取模組與對應的自動化單元測試。
3. **驗證與審查**：所有 Worker 完成後，指派 Verifier 載入 `/code-review-gate` 進行逐行程式碼審查並實際執行所有測試；若審查發現問題或測試未通過，打回給對應 Worker 修正直到全綠（All Green）。
4. **合併與版控交付**：審查通過並整合 Worktree 變更後，在 `feature/<任務簡稱>` 分支上依照 `/git-release-flow` 規範產生標準 Commit 訊息並完成 Commit。**嚴禁直接推送或直接合併至 `main`；所有變更一律透過推送 `feature/` 分支並建立 Pull Request (PR) 合併回 `main`。在執行 `git push` 或建立 PR 前，必須暫停並向使用者展示變更摘要與指令，等待確認後才可推送與建立 PR。**

## 2. 程式碼與測試基本要求
- 所有新增的功能模組與 API 端點都必須附帶可執行的單元測試。
- 禁止在未通過 `/code-review-gate` 或測試未全綠的情況下合併分支或執行 Commit。
- 嚴禁任何變更（含功能、重構、設定與文件）直接 Commit 或 Push 至 `main`，一律走 `feature/<任務簡稱>` 分支與 PR 流程。
