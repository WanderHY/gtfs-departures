# GTFS 站点发车查询库

把静态公交时刻表读入一次，按站点 ID、运营日期和起始时间取接下来的班次。适用于站牌班次列表、夜班车查询，以及节假日发车计划核对。返回线路、行程、目的地方向、站序、计划发车时间和上车方式。

## 运行三个样例

安装 MoonBit 和 Node.js，在本目录执行。示例是自编的最小公交网络。

```sh
moon update
moon run cmd/main -- examples/demo A 20261207 08:00:00
moon run cmd/main -- examples/demo A 20261207 23:00:00
moon run cmd/main -- examples/demo A 20261208 00:00:00
```

| 查询 | 预期结果 |
| --- | --- |
| 12 月 7 日工作日，08:00 起 | A 站返回 `day` 和 `night`，包含恰在 08:00 发车的班次。 |
| 同一运营日，23:00 起 | 只返回 `night`，时间为 `24:15:00`，对应次日凌晨。 |
| 12 月 8 日临时调整 | 常规服务停运，返回临时加开的 `special`，09:30 发车。 |

命令行读取解压后的 GTFS 文件夹，输出最多 10 条 JSON 记录。已知站点当日没有可上车班次时返回空数组。站点未知、参数或数据错误时，诊断写入标准错误，退出码为 2。

## 在 MoonBit 中使用

将本模块作为本地工作区依赖，在调用包的 `moon.pkg` 中导入 `"WanderHY/gtfs-departures" @gtfs`。调用者提供文件名到已解码 UTF-8 文本的映射；库本身无需访问文件系统。

```moonbit
fn next_two(files : Map[String, String]) -> Array[@gtfs.Departure] raise @gtfs.FeedError {
  let timetable = @gtfs.load(files)
  timetable.departures("A", "20261207", "23:00:00", route_id="R1", limit=2)
}
```

输入包括 `stops.txt`、`trips.txt`、`stop_times.txt`，以及 `calendar.txt` 和 `calendar_dates.txt` 中至少一份。日期例外覆盖每周日历，也支持只用日期例外列出运营日。传入完整文件映射，以便检测按发车间隔运营的班次。

## 查询约定

- 按 GTFS **运营日**查询。要取前一运营日在次日凌晨的夜班，传入前一运营日和 `24:xx:xx`。接口接受时刻表时间，墙上时钟或 UTC 的转换由调用者处理。
- 按精确 `stop_id` 查询，保留 ID 前导零。同一行程多次经过同一站可返回多条。相同时刻按 `trip_id`、数值站序排序。建表时按站排序，查询时二分定位起始时刻，再筛选运营服务和线路。
- `pickup_type=1` 的站次排除；2 和 3 随结果返回，分别表示须电话预约或与司机协调。缺少发车时间的站次跳过。已知站点可以有零条发车记录。
- 首版支持静态、定点、已列出发车时间的班次。提供含班次的 `frequencies.txt` 或按需服务时间窗时返回错误。实时延误、父站聚合、缺失时间插值和换乘规划不在本版范围。加载器校验查询所需字段、引用和关键记录；完整线路几何及全 feed 合规性需另行验证。

## 验证与来源

```sh
moon fmt --check
moon check --deny-warn
moon test --deny-warn
moon build --release --deny-warn
python scripts/check_cli.py
```

库测试覆盖跨午夜、节假日加停班、只有日期例外、星期与日期边界、重复停靠、预约上车、线路过滤和错误输入。CLI 测试用 Python 标准库的公历日期独立核对整月班次，并验证真实目录读取与退出码。

模块及自编样例采用 Apache-2.0。CSV 解码复用 Wayfarer，CLI 文件读取使用 moonbitlang/x。日历处理、站点索引与查询由本项目实现。[GTFS Schedule 规范](https://gtfs.org/documentation/schedule/reference/) · [Wayfarer 0.1.0](https://mooncakes.io/docs/2515050242/wayfarer@0.1.0) · [moonbitlang/x](https://github.com/moonbitlang/x)
