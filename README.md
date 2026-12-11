# GTFS 站点发车查询库

把静态公交时刻表读入一次，按站点 ID、运营日期和指定时刻查询下一班或上一班车。适用于站牌班次列表、夜班车查询，以及节假日发车计划核对。返回线路、行程、目的地方向、站序、计划发车时间和上车方式。

## 运行样例

安装 MoonBit 和 Node.js 24，克隆仓库后在根目录执行。示例是自编的最小公交网络。另有[节庆接驳的三个验收场景](examples/README.md)，覆盖指定方向、预约上车和仅在活动日提供的夜班。

```sh
moon update
moon run cmd/main -- examples/demo A 20261207 08:00:00
moon run cmd/main -- examples/demo A 20261207 23:00:00
moon run cmd/main -- examples/demo A 20261208 00:00:00
moon run cmd/main -- examples/demo CENTRAL 20261207 08:00:00
```

| 查询 | 预期结果 |
| --- | --- |
| 12 月 7 日工作日，08:00 起 | A 站返回 `day` 和 `night`，包含恰在 08:00 发车的班次。 |
| 同一运营日，23:00 起 | 只返回 `night`，时间为 `24:15:00`，对应次日凌晨。 |
| 12 月 8 日临时调整 | 常规服务停运，返回临时加开的 `special`，09:30 发车。 |
| 查询整站 CENTRAL | 合并两个站台的发车，依次返回 08:00 的 A、08:05 的 A2 和 24:15 的 A。每条结果保留实际站台 ID。 |

命令行读取解压后的 GTFS 文件夹，默认最多输出 10 条 JSON 记录。以下命令取 CENTRAL 站 08:00 起、08:05 前，R1 线路最早的常规上车班次，结果为 A 站台的 `day`。

```sh
moon run cmd/main -- examples/demo CENTRAL 20261207 08:00:00 --route R1 --until 08:05:00 --regular-only --limit 1
```

起始时刻包含在结果中，结束时刻排除。线路 ID 以 `--` 开头时，用 `--route=ID` 传入。已知站点当日没有符合条件的班次时返回空数组。站点未知、参数或数据错误时，诊断写入标准错误，退出码为 2。

## 从站名找到发车站台

只知道站名时，可以先在仓库源码中运行：

```sh
moon run cmd/main -- examples/festival --find-stop "Festival Hall"
moon run cmd/main -- examples/festival H 20261212 24:00:00
```

第一条返回整站 ID `H`，第二条用这个 ID 查到 F1 站台 24:05 的 `night`。搜索 `platform` 会列出 F1 和 F2，同时给出站台号和所属车站。库入口为 `timetable.find_stops(query)`，支持按站名片段查找或按原始 ID 精确查找。精确 ID 优先，其次为完整站名，再次为部分站名；同级按 ID 排列。结果包括车站和站台，无匹配时返回空数组。

## 查上一班和末班车

已知站名时，可在一次调用中查询班次，省去手动抄写 ID。例如下面的命令查到 F1 站台 24:05 的夜班：

```sh
moon run cmd/main -- examples/festival "Festival Hall" 20261212 24:10:00 --by-name --previous --limit 1
```

库调用可先用 `timetable.resolve_stop(query)` 取得站点。精确 ID、完整站名和站名片段按此顺序匹配；最高优先级有多个候选时，查询会提示候选 ID。例如搜索 `platform` 会匹配 F1 和 F2，此时可用 `--find-stop` 查看候选详情。

节庆接驳站 H 有两个站台。要查活动结束时最近一班无需预约的车，在仓库源码中运行：

```sh
moon run cmd/main -- examples/festival H 20261212 24:10:00 --previous --regular-only --limit 1
```

结果是线路 `007` 的 `night`，计划次日凌晨 00:05 从 F1 站台发车。把查询时刻改为 `24:04:59`，结果变为 F2 站台的 `west`（23:55）。要查某条线路某一方向的末班车，追加 `--route F --direction 0`，并将查询时刻设到该运营日所有班次之后，例如 `99:59:59`。

MoonBit 调用使用 `previous=true`。结果包含恰在指定时刻发车的班次，按站牌顺序倒序返回；只查询传入的运营日。`--until` 用于正向查询。此功能在 GitHub 源码中提供，Mooncakes 0.1.0 使用原有正向查询接口。

## 按线路与方向查询

要给站牌分方向显示，先选线路再选方向。下面的查询返回 08:00 的 `day`，乘客看到的线路号为 `1`，目的地为 `Riverside`。示例接驳车 `shuttle` 的方向留空，只在省略方向条件时参与查询。

```sh
moon run cmd/main -- examples/demo CENTRAL 20261207 08:00:00 --route R1 --direction 0 --limit 1
```

每条结果的 `route_label` 优先使用线路短名（如 `007`），缺失时取长名，两者均缺失时显示原始 `route_id`。线路筛选始终使用原始 ID。方向编号 `0`、`1` 的含义由数据提供方按线路定义，显示目的地使用 `headsign`。设计参考了 OpenTripPlanner 的线路命名和 Transitland 发车记录的方向字段。[OpenTripPlanner Route](https://docs.opentripplanner.org/api/dev-2.x/graphql-gtfs/types/Route) · [Transitland Departures](https://www.transit.land/documentation/rest-api/departures)

## 在 MoonBit 中使用

在独立 MoonBit 项目中执行 `moon add WanderHY/gtfs-departures@0.1.0`，再在调用包的 `moon.pkg` 中导入 `"WanderHY/gtfs-departures" @gtfs`。也可将源码作为本地工作区依赖。调用者提供文件名到已解码 UTF-8 文本的映射；库本身无需访问文件系统。

```moonbit
fn next_two(files : Map[String, String]) -> Array[@gtfs.Departure] raise @gtfs.FeedError {
  let timetable = @gtfs.load(files)
  timetable.departures("A", "20261207", "23:00:00", route_id="R1", limit=2)
}
```

查询返回的每条记录都有实际站台 ID。调用 `timetable.stop_info(id)` 可取站名、站台号及上级站 ID；未知 ID 返回 `None`。调用 `timetable.active_service_ids("20261208")` 可获取当天启用的全部服务 ID，示例数据返回 `["EX"]`。

输入包括 `stops.txt`、`trips.txt`、`stop_times.txt`，以及 `calendar.txt` 和 `calendar_dates.txt` 中至少一份。日期例外覆盖每周日历，也支持只用日期例外列出运营日。传入完整文件映射，以便检测按发车间隔运营的班次。提供 `routes.txt` 时会验证行程引用的线路；同一站次同时给出到站与发车时间时会检查先后顺序。

## 查询约定

- 当站点或整站的全部可上车班次使用同一个 `service_id` 时，查询只需检查一次该运营日历。周历、临时加班和停班例外照常生效；混合多个服务的车站按班次核对。

- 导入错误会指出源文件。若记录字段数不对，诊断给出这条记录开始的物理行、实际和期望的字段数；若引号未闭合，诊断指向起始引号的行列。带换行的引号字段也按源文件的物理行计数。

- 定点站次使用 `stop_id`。固定站台记录同时填写了按需区域 `location_id` 或站组 `location_group_id` 时，加载器会指出源行和冲突字段。这两列留空时，仍可正常查询该站台。[GTFS 站次位置约束](https://gtfs.org/documentation/schedule/reference/#stop_timestxt)

- 每条结果保留原始 `timepoint`。值为 `0` 表示估算时间，站牌可显示“约 08:05”；`1` 表示精确的计划时间；空值表示该行未标注。整份数据均未标注时，规范约定按精确计划时间处理。[GTFS stop_times.txt](https://gtfs.org/documentation/schedule/reference/#stop_timestxt)
- 加载时按同一行程的数值站序核对所有已填写的到发时刻，包括仅下车站、仅填写到站时间的站次，以及中间隔有空白时刻的站次。相邻站允许同一时刻。时间倒退会报告源行、行程和站序；CSV 文件行可以乱序。

- 按 GTFS **运营日**查询。要取前一运营日在次日凌晨的夜班，传入前一运营日和 `24:xx:xx`。接口接受时刻表时间，墙上时钟或 UTC 的转换由调用者处理。
- 用站台 ID 查询单个站台，用车站 ID（`location_type=1`）汇总其直接下属站台。入口、通道节点和站台内上车区域不会产生额外班次。同一行程多次停靠会保留各自站序。站台关系参考 [Transitland 的层级说明](https://www.transit.land/documentation/concepts/stops) 和 [GTFS stops.txt 规范](https://gtfs.org/documentation/schedule/reference/#stopstxt)。
- 加载时为每个站台及所属车站建立有序索引，整站索引额外保存归属该站的发车记录引用。查询按时间二分定位，经过服务日及线路筛选后再取前 N 条。时间相同则按 `trip_id` 和数值站序排序。
- `pickup_type=1` 的站次排除；2 和 3 随结果返回，分别表示须电话预约或与司机协调。缺少发车时间的站次跳过。已知站点可以有零条发车记录。
- 支持静态、定点、已列出发车时间的班次。提供含班次的 `frequencies.txt` 或按需服务时间窗时返回错误。实时延误、缺失时间插值和换乘规划不在本版范围。加载器校验查询所需字段、站点层级和关键记录；完整线路几何及全 feed 合规性需另行验证。

## 验证与来源

```sh
moon fmt --check
moon check --deny-warn
moon test --deny-warn
moon build --release --deny-warn
python scripts/check_cli.py
python scripts/check_package.py
```

使用 Python 3.10 或更新版本执行上述脚本。要核对注册表中实际分发的版本，执行 `python scripts/check_package.py --registry`。脚本在临时项目中安装、调用库，并运行发行包里的常规站牌和节庆夜班样例。

库测试覆盖跨午夜、节假日加停班、只有日期例外、星期与日期边界、重复停靠、预约上车、整站排序、线路过滤和错误输入。CLI 测试用 Python 标准库的公历日期独立核对整月，并将两个站台的结果合并排序，与整站查询逐项对照。发行包测试解压本地 ZIP，在独立模块中导入库，并用包内示例运行 CLI。

模块及自编样例采用 Apache-2.0。CSV 解码复用 Wayfarer，CLI 文件读取使用 moonbitlang/x。日历处理、站点索引与查询由本项目实现。[GTFS Schedule 规范](https://gtfs.org/documentation/schedule/reference/) · [Wayfarer 0.1.0](https://mooncakes.io/docs/2515050242/wayfarer@0.1.0) · [moonbitlang/x](https://github.com/moonbitlang/x)
