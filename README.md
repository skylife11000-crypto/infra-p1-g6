# infra-p1 — 校园门户网站高可用集群部署

本仓库为《openEuler 企业级应用实践课程设计》**选题一（校园门户网站高可用集群部署）**的工程配置、自动化脚本与文档交付仓库（覆盖全部必做项 `P1–P14` 及全部加分项 `E1–E5`）。

## 目录结构

```text
infra-p1/
├── conf/           # 各节点服务配置文件（BIND / Nginx / Keepalived / PHP-FPM / MySQL / rsyslog / Prometheus）
├── scripts/        # 基线初始化、分步部署、巡检、备份恢复与核验脚本
├── docs/           # 01–08 通用交付文档及专项交付物（Markdown 源文档）
└── evidence/       # 现场实测截图、原始日志片段与压测/计时原始输出（按 P/E 编号归档）
```

## 提交规范

每完成一个阶段或功能项提交一次，提交信息包含功能编号，例如：
- `feat(base): 完成环境规划与基线初始化脚本`
- `feat(P1-P2): 完成 BIND 正反向解析与主从区域传送`
- `feat(P8): 完成 Keepalived VIP 主备切换`
- `feat(E1): 完成双 VIP 双活负载均衡配置`

## 通用环境约束

- 网段：`192.168.100.0/24`，网关：`192.168.100.1`
- 域名后缀：节点内部 FQDN 统一 `<角色><序号>.lab.local`；业务域名 `www.portal.edu.cn`
- 运维账号：统一 `ops`（`sudo` 提权），禁止 `root` 远程 SSH 登录
- 时间同步：`chronyd` 指向内网时间源（`192.168.100.11`），节点偏差 `<= 1 s`
- 软件源：仅使用内网离线本地 YUM 源，禁用全部公网源

## 业务阶段入口

- 门户域名 `www.portal.edu.cn`，主 VIP `192.168.100.100`。双活入口 `dual.portal.edu.cn`。Windows 宿主机可用 `curl.exe --noproxy "*" --resolve www.portal.edu.cn:443:192.168.100.100 --cacert evidence/E05/lab-ca.crt https://www.portal.edu.cn/` 验证；浏览器演示可使用本组公开 CA。来宾继续使用隔离网段。
- Prometheus 看板为 `http://192.168.100.11:9090/consoles/portal.html`，仅在实验网络开放。
- 顺序与独立复现参考 `docs/部署复现顺序.md`，验收口径和原始证据见 `docs/00-项目验收自检清单.md`。任务书与阶段性 Word、PPT 归档以工作区的 `deliverables/` 为准。

## 最终冻结版升级摘要（2026-12-25）

- **一体化门户与同域监控**：门户顶栏新增「运行监控」（`https://www.portal.edu.cn/monitor/`），同时保留 `http://192.168.100.11:9090/consoles/portal.html` 带外独立通道；入口 Nginx 仅精确反代 `/monitor/`，其余 `/monitor/*`（含 `/monitor/api/`）统一返回 `403`。
- **实时故障可视化与边界校验**：全 7 节点启用 `node_exporter --collector.systemd`，4 秒探针新增双 VIP 归属、Web 6 次动态分流占比、读库路由与 `dns01` 本地 Stratum 10 `chronyc tracking` 实测指标；看板通过 18 项边界用例与 7 机全绿零误告警验证。
- **跨 Web 签名反馈回执**：`POST /feedback` 下发 60 秒 HMAC-SHA256 签名 Cookie（`portal_receipt`）并保持 `303 Location: /?sent=1`，无 Cookie 直接访问 `/?sent=1` 仍读 `replica` 且不显示成功提示。
- **答辩交付与冻结快照**：答辩材料升级为 38 页 PPT（含 19 项原文配图及最新实机故障对比页），7 台虚拟机统一冻结于冷快照 `snap-final-20261224-final`。
