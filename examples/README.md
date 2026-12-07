# 节庆接驳验收样例

在项目根目录执行。自编数据位于 `examples/festival`，仅通过 `calendar_dates.txt` 开行 2026 年 12 月 12 日这一个运营日。

| 使用者与任务 | 命令（接在 `moon run cmd/main -- examples/festival` 后） | 预期 JSON 结果 |
| --- | --- | --- |
| 场馆乘客查看向西的下一班 | `H 20261212 23:45:00 --route F --direction 1 --limit 1` | 仅 `west`，线路 `007`，站台 `F2`，23:55 开往 West Gate。 |
| 夜班值班员查看无需预约的向东班车 | `H 20261212 23:45:00 --route F --direction 0 --regular-only` | 仅 `night`，在 `F1` 于 `24:05:00` 发车。去掉常规上车筛选还会返回 23:50 须电话预约的 `early`。 |
| 排班员核对活动次日 | `H 20261213 00:00:00` | 空数组，退出 0。凌晨 00:05 的班车属于前一运营日。 |

以上断言在 `python scripts/check_cli.py` 中逐条核对。常规周历和临时停班另见 [demo 数据](demo/)。
