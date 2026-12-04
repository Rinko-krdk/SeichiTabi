# M3.0 MapKit iPhone 验证步骤

状态：准备完成，**真机未执行**。SDK 编译、macOS 主机测试及模拟时刻表不证明日本 Transit 覆盖。此前 macOS 公交及步行对照均失败，结论仍为环境／覆盖原因未定。

## 准备独立目标

1. 在 Xcode 创建临时 **iOS App / SwiftUI**，部署目标设为 iOS 26 或更高。删除模板的 App 入口，加入本目录的 [MapKitETAProbe.swift](MapKitETAProbe.swift)，只勾选临时目标，不加入主 App。
2. 选择自己的 Signing Team、唯一 Bundle Identifier，以及连接的实体 iPhone；由开发者运行。无需 Google Key、交通账户或设备定位授权，查询使用固定公共地点坐标。记录 iPhone 型号、iOS、执行日期、网络地区、Wi-Fi／蜂窝条件。
3. 原始 JSON 在页面显示，每次查询自动加入当前页面会话的 JSON Lines，可用 **Export JSON Lines** 导出。**Cancel Query** 取消当前请求；20 秒诊断超时会调用 cancel。导出前不要关闭该临时 App。不要在主项目加入另一个 @main。

## 路线和官方对照

| Probe ID | 地点 | 对照入口 |
|---|---|---|
| kamakura | 長谷駅 → 鎌倉高校前駅 | 先用 walk，确认请求环境有可用步行响应。 |
| tokyo | 秋葉原 → 新宿 | Apple Maps 同端点、同日期和时刻；记录实际采用的交通模式。 |
| kanazawa | 金沢駅 → 兼六園 | [北陆铁道](https://www.hokutetsu.co.jp/en/round)及站牌时刻，确认步行到站与下车后的步行。 |
| himi | 高岡駅 → 雨晴駅 | [JR 高冈站时刻表](https://timetable.jr-odekake.net/station-timetable/2671033001)、[氷見线下行](https://timetable.jr-odekake.net/line-timetable/2837)。 |
| oito | 糸魚川駅 → 南小谷駅 | [JR 大糸线上行](https://timetable.jr-odekake.net/line-timetable/2846)、[增班巴士](https://www.jr-odekake.net/navi/pamphlet/pdf/oito_bus.pdf)。列车、巴士及停运分别记录。 |

本轮核对到 JR 页面列有 2026 年 12 月版本资料；实际执行时重新选择目标日期，核对运行日、临时停运、巴士有效期。这里没有把网页班次写进 App，也没有给出固定的“能赶上”假设。

## 每组实验

1. **对照环境：** kamakura / walk；tokyo / now；再选一个城市路线跑 walkDepart 和 depart，均使用同一未来日本时刻。失败时保留 errorDomain、errorCode，换另一网络重跑对照；不要据此直接判定日本公交不支持。
2. **未来日期：** 对 tokyo、kanazawa 以及一条低频线，选相同当地时分的两个未来日期（尽量含平日／周末），分别跑 depart 和 walkDepart。先核对 requestedTime 的 UTC 与选择的 JST 对应。
3. **指定抵达：** 同路线选 arrive 与 walkArrive，记录 requestedTime、expectedDeparture、expectedArrival、travelSeconds；与 Maps 的“抵达”条件对照，不把请求能编译视为日期确已生效。
4. **班次前后：** 从官方表选一趟运行日有效的班次 T。结合 Maps 的出发地到站步行时间，在**固定出发地点**选两个能赶上／刚错过的出发时刻 D−δ、D+δ（先用 1–2 分钟，再据实调整）。分别跑 depart，不能直接把站台发车时间 T 当作出发地查询时刻 D。
5. **末班：** 选末班之前、之后各一组，记录返回无路线、次日、替代交通或其他模式。返回次日不等于没有结果，应记录抵达日期并与当天截止比较。
6. **控制地图：** 使用 **Open Same Endpoints in Apple Maps**，在 Maps 中手动设置相同方向、日期和 JST 时分。记录 Maps 门到门抵达及官方区间时刻；不要只比较列车行驶时间和 ETA 的门到门总耗时。
7. **重复与取消：** 对有明显差异的一对时刻各复查一次；单独取消一次请求，确认 cancelled 为 true、后续可重新查询。遇限流停止密集查询，记录恢复条件，不通过压测探配额。

每次至少间隔数秒、串行操作。无真实差异的两个 ETA 不能证明日期参数无效；先检查官方表和两个地点的实际接驳差异。

## 预期诊断字段及判读

导出的每行包含 requestID、recordedAt、route、mode、os、origin／destination（纬度在前）、requestedTime、apiInvocations、elapsedSeconds、timeout、cancelled，以及返回字段或错误信息。

- 成功时预期有 returnedTransportType、expectedDeparture、expectedArrival、travelSeconds、distanceMeters。核对模式和非负耗时，以及有日期请求是否获得相容的时间范围。
- 无结果时保留 errorDomain、errorCode、errorDescription；超时或取消也明确标识。SDK 调用数不是 Apple 内部 HTTP 请求数。
- [expectedDepartureDate](https://developer.apple.com/documentation/mapkit/mkdirections/etaresponse/expecteddeparturedate)在指定出发日期时会复制请求日期。**它不是列车发车或上车时刻**。ETA 未暴露的候车、班次和站内步行不要反推或虚构。
- 先确认 walking 对照，再评价 transit；按线路类别分别形成覆盖证据。只有普通城市线路成功，不能据此打开所有低频线的自动校验标记。

建议每个导出文件另附以下人工记录：

~~~text
设备与 iOS：
网络地区／网络类型：
查询线路、方向、请求 JST 日期时刻：
官方时刻表 URL、版次、有效运行日：
对照班次与接驳依据：
Apple Maps 门到门结果：
原始 JSON 文件名／requestID：
与班次前后的差异、重复结果、末班后结果：
~~~

记录齐备后再评估相应线路类别的 departureValidated、arrivalValidated 与采样能力。主 App 当前没有自动启用这些标记。

## 已执行的非覆盖检查

macOS 编译、七个固定样本清单、带日期输入的 dry-run UTC 转换，以及 iPhoneOS SDK 类型检查已通过；未发出 M3 的真实 MapKit 请求。命令示例为未来日期占位，实际运行请选择当时有效日期。

~~~sh
xcrun swiftc -parse-as-library changes/route-planning-redesign/MapKitETAProbe.swift -o /private/tmp/seichitabi-mapkit-m3
/private/tmp/seichitabi-mapkit-m3 --list
/private/tmp/seichitabi-mapkit-m3 --check-links
/private/tmp/seichitabi-mapkit-m3 --dry-run himi walkDepart '2026-12-05T09:00:00+09:00'
/private/tmp/seichitabi-mapkit-m3 --dry-run oito arrive '2026-12-05T17:00:00+09:00'
~~~

本指南要求开发者执行真机步骤；未执行不阻塞供应商无关的 M3 逻辑交付，但不能将 MapKit 覆盖标为已验证。
