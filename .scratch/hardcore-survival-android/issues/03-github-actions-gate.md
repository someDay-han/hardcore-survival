# 03: GitHub Actions 测试/导出门禁

**What to build:** 每次提交都能在 GitHub Actions 的免费额度里跑完测试并导出 AAB；失败可见、产物可下载。

**Blocked by:** 02: 无头测试框架接入

**Status:** ready-for-agent

- [ ] push / PR 触发测试 job 与导出 job
- [ ] 测试或导出失败时工作流红色且非零退出
- [ ] 成功时 AAB 作为构建产物可下载
- [ ] action 版本已固定，公开仓库额度内零现金成本
