---
name: agy-delegate
description: 當需要進行大量檔案修改、程式碼實作、腳本撰寫或除錯迴圈時，由 Antigravity App 負責產出計畫，並自動呼叫本機 agy CLI（走付費 API Key）執行具體實作以節省帳號配額。
---

# 執行規範（App 規劃 + agy CLI 自動外包執行）

1. **規劃階段（由目前 App 執行）**：
   - 快速分析需求並將具體修改步驟、目標檔案與驗收標準寫入專案根目錄的 `.agy_task.md`。
   - **禁止**在 App 內直接大量改寫程式碼或反覆執行測試指令。

2. **自動外包執行（呼叫本機 `agy` CLI）**：
   - 寫好 `.agy_task.md` 後，直接透過終端機工具執行以下指令，將實作交給使用付費 API Key 的 `agy` CLI：
     ```powershell
     agy -p "請完整閱讀並執行 .agy_task.md 中的所有開發與修改任務，完成後執行相關測試驗證，最後更新狀態並刪除 .agy_task.md。" --yolo
     ```

3. **驗收階段（回到 App 完成）**：
   - 等待 `agy` 指令結束後，使用 `git diff` 或 `git status` 快速檢查變更結果是否符合預期，並向使用者摘要回報（不自動執行 `git push`）。
