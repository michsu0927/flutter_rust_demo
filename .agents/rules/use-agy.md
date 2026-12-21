When the user prompt starts with or explicitly mentions "用 agy" or "use agy":
1. Do NOT use `view_file` or `grep_search` directly in the main session.
2. You MUST execute the `agy` CLI via `run_command` in the terminal (e.g., `agy ...`) to delegate the analysis/task, and only summarize the stdout output.
