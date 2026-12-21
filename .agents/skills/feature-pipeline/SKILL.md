---
name: feature-pipeline
description: 啟動 Swarm 平行開發、執行 Code Review 門檻審查並依照 Git 規範完成交付（Push 前需經人類確認）
---

# Feature Pipeline 標準作業流程

當使用者使用 `/feature-pipeline` 提出功能開發或服務建置需求時，請自動啟動 `/swarm` 並嚴格依序執行以下 4 個階段：

## 1. 分支準備 (Branch Setup)
- 確認目前位於最新的 `main` 分支，並從 `main` 建立新功能分支（命名格式統一為 `feature/<任務簡稱>`，例如 `feature/init-service`）。**嚴禁直接在 `main` 分支進行 Commit 或 Push。**

## 2. 平行開發 (Parallel Swarm Execution)
- 拆解任務，指派多名 Worker 在各自隔離的 Git Worktree 中平行進行實作：
  - 主程式進入點與核心業務邏輯（如 API 服務與健康檢查端點）
  - 設定檔讀取與環境變數管理模組
  - 對應的自動化單元測試與整合測試

## 3. 品質審查與驗證 (Verification & Code Review Gate)
- 所有 Worker 完成並匯整變更後，指派 Verifier 載入 `/code-review-gate` 進行逐行程式碼審查。
- Verifier 必須實際在環境中執行所有測試套件。
- 若審查發現問題或測試未通過，必須明確列出原因並打回給對應 Worker 修正，直到審查通過且測試全綠（All Green）。

## 4. 合併與版控交付 (Merge & Git Release Flow)
- 審查通過後，整合並清理暫存的 Worktree 變更至 `feature/<任務簡稱>` 分支。
- 嚴格依照 `/git-release-flow` 規範產生符合標準的 Commit 訊息並完成 Commit。
- **嚴禁直接推送或直接合併至 `main`**：一律推送 `feature/<任務簡稱>` 分支並建立 Pull Request (PR) 合併回 `main`。
- **強制確認閘門 (Human-in-the-loop)**：在執行 `git push` 或建立 Pull Request (PR) **之前**，必須暫停流程，向使用者展示變更摘要與準備執行的指令，等待使用者明確確認後才能推送與建立 PR。
